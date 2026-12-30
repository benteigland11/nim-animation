## Drops of liquid resting on a flat plate, moved by surface tension, gravity
## and vibration. Drops may stretch, split and merge without special handling.
##
## Coordinate frame: cartesian, right-handed.
## Origin: centre of the simulated square patch, on the plate.
## +X: along the grid's columns (metres). +Z: along the grid's rows (metres).
## +Y: liquid height above the plate (metres).
##
## Depth-averaged flow of one height field with full curvature, a thin
## precursor film and a disjoining pressure that sets the contact angle.
## Limits: no overhang, so contact angles stay below 85 degrees. Ripples much
## shorter than the depth run faster than in a full three-dimensional flow.
## SI units: metres, kilograms, seconds, newtons.
import std/math

type
  LiquidSpec* = object
    density*: float64           ## kg/m^3.
    tension*: float64           ## Surface tension, N/m.
    viscosity*: float64         ## Kinematic, m^2/s.
    contactDeg*: float64        ## Resting contact angle, degrees, 10..85.
    gravity*: float64           ## m/s^2.
    drag*: float64              ## Extra loss to the plate and moving rim, 1/s, >= 0.
  Forcing* = object
    ## Fields per cell, filled by the caller. Each is scaled in time by drive().
    lift*: seq[float64]         ## Signed vertical plate acceleration, m/s^2.
    pushX*, pushZ*: seq[float64] ## Steady sideways pull while vibrating, m/s^2.
    restX*, restZ*: seq[float64] ## Sideways pull that is always present, such as a dish, m/s^2.
  Drive* = tuple[lift, push: float64] ## Instantaneous multipliers of lift and push.
  DropField* = object
    spec*: LiquidSpec
    cells*: int                 ## Cells per side.
    size*: float64              ## Patch side, metres.
    film*: float64              ## Precursor thickness, metres.
    height*: seq[float64]       ## Liquid height per cell, metres.
    u, w: seq[float64]          ## Face velocities, m/s.
    pressure, slopeX, slopeZ: seq[float64]
    seconds*: float64
    window: array[4, int]       ## First and last column, first and last row being solved.
  DropMesh* = object
    vertices*, normals*: seq[array[3, float32]]
    triangles*: seq[array[3, int32]]

func liquidSpec*(density = 998.0, tension = 0.072, viscosity = 1.0e-6,
                 contactDeg = 70.0, gravity = 9.81, drag = 0.0): LiquidSpec =
  ## Defaults describe clean water on slightly greasy metal.
  for v in [density, tension, viscosity, gravity]:
    if not (v > 0 and v < Inf): raise newException(ValueError, "Liquid properties must be positive")
  if not (contactDeg >= 10 and contactDeg <= 85): raise newException(ValueError, "Contact angle outside 10..85 degrees")
  if not (drag >= 0 and drag < Inf): raise newException(ValueError, "Drag must be nonnegative")
  LiquidSpec(density: density, tension: tension, viscosity: viscosity,
             contactDeg: contactDeg, gravity: gravity, drag: drag)

func spacing*(field: DropField): float64 = field.size/float64(field.cells)
  ## Width of one cell, metres.

func position*(field: DropField, column, row: int): array[2, float64] =
  ## Centre of a cell as x and z, metres.
  let d = field.spacing
  [(float64(column)+0.5)*d-field.size/2, (float64(row)+0.5)*d-field.size/2]

func dropField*(spec: LiquidSpec, size = 0.016, cells = 96, film = 0.0): DropField =
  ## A dry patch with closed sides. Film zero chooses 0.8 of a cell.
  if cells notin 16..512 or not (size > 0): raise newException(ValueError, "Expected 16..512 cells and a positive size")
  let count = cells*cells
  let thin = if film > 0: film else: 0.8*size/float64(cells)
  result = DropField(spec: spec, cells: cells, size: size, film: thin,
                     u: newSeq[float64](count), w: newSeq[float64](count),
                     pressure: newSeq[float64](count), slopeX: newSeq[float64](count),
                     slopeZ: newSeq[float64](count), height: newSeq[float64](count))
  for h in result.height.mitems: h = thin
  result.window = [0, cells-1, 0, cells-1]

func addDrop*(field: var DropField, x, z, radius, height: float64, stretch = 0.0) =
  ## Add a rounded cap. Stretch lengthens it along X and narrows it along Z.
  if not (radius > 0 and height > 0 and abs(stretch) < 0.9):
    raise newException(ValueError, "Drop needs a positive radius and height")
  for r in 0..<field.cells:
    for c in 0..<field.cells:
      let p = field.position(c, r)
      let a = (p[0]-x)/(radius*(1+stretch))
      let b = (p[1]-z)/(radius/(1+stretch))
      let q = 1-a*a-b*b
      if q > 0: field.height[r*field.cells+c] += height*sqrt(q)

func calmForcing*(field: DropField): Forcing =
  let n = field.cells*field.cells
  Forcing(lift: newSeq[float64](n), pushX: newSeq[float64](n), pushZ: newSeq[float64](n),
          restX: newSeq[float64](n), restZ: newSeq[float64](n))

func stableStep*(field: DropField, tallest: float64): float64 =
  ## Largest safe time step for liquid no deeper than tallest, seconds.
  let d = field.spacing
  0.55*d*d/(4.0*sqrt(field.spec.tension/field.spec.density*tallest))

func volume*(field: DropField): float64 =
  ## Liquid above the precursor film, cubic metres.
  for h in field.height: result += h-field.film
  result *= field.spacing*field.spacing

func trackWet(field: var DropField, margin = 8) =
  ## Solve only around the liquid. The still film elsewhere is left alone.
  ## The window's sides are closed, so volume is conserved as it moves.
  let n = field.cells
  var box = [n, -1, n, -1]
  for r in 0..<n:
    for c in 0..<n:
      if field.height[r*n+c] > 1.3*field.film:
        box[0] = min(box[0], c)
        box[1] = max(box[1], c)
        box[2] = min(box[2], r)
        box[3] = max(box[3], r)
  if box[1] < 0: box = [0, n-1, 0, n-1]
  let next = [max(box[0]-margin, 0), min(box[1]+margin, n-1), max(box[2]-margin, 0), min(box[3]+margin, n-1)]
  if next == field.window: return
  # Faces outside the new window hold no momentum.
  for r in 0..<n:
    for c in 0..<n:
      if c < next[0] or c >= next[1] or r < next[2] or r > next[3]: field.u[r*n+c] = 0
      if c < next[0] or c > next[1] or r < next[2] or r >= next[3]: field.w[r*n+c] = 0
  field.window = next

func step(field: var DropField, dt: float64, forcing: Forcing, drive: Drive) =
  let n = field.cells
  let (c0, c1, r0, r1) = (field.window[0], field.window[1], field.window[2], field.window[3])
  let d = field.spacing
  let inv = 1.0/d
  let s = field.spec.tension/field.spec.density
  let film = field.film
  # Exponents 4 and 3 keep the pull of the plate close to the contact line.
  # The film thickness is the energy minimum.
  let wet = s*(1.0-cos(degToRad(field.spec.contactDeg)))*6.0/film
  # Normalized surface slopes on the right and lower face of each cell.
  for r in r0..r1:
    let up = max(r-1, r0)*n
    let down = min(r+1, r1)*n
    let row = r*n
    for c in c0..c1:
      let left = max(c-1, c0)
      let right = min(c+1, c1)
      let h = field.height[row+c]
      let hr = field.height[row+right]
      let hd = field.height[down+c]
      let gx = (hr-h)*inv
      let gz = (hd-h)*inv
      let tz = 0.25*(field.height[down+c]+field.height[down+right]-field.height[up+c]-field.height[up+right])*inv
      let tx = 0.25*(field.height[row+right]+field.height[down+right]-field.height[row+left]-field.height[down+left])*inv
      field.slopeX[row+c] = gx/sqrt(1.0+gx*gx+tz*tz)
      field.slopeZ[row+c] = gz/sqrt(1.0+gz*gz+tx*tx)
  for r in r0..r1:
    let row = r*n
    for c in c0..c1:
      let i = row+c
      let h = field.height[i]
      let bend = (field.slopeX[i]-(if c > c0: field.slopeX[i-1] else: 0.0)+
                  field.slopeZ[i]-(if r > r0: field.slopeZ[i-n] else: 0.0))*inv
      let q = film/h
      field.pressure[i] = (field.spec.gravity+forcing.lift[i]*drive.lift)*h-s*bend-wet*(q*q*q*(q-1.0))
  let viscous = 3.0*field.spec.viscosity
  for r in r0..r1:
    let row = r*n
    for c in c0..c1:
      let i = row+c
      if c < c1:
        let depth = 0.5*(field.height[i]+field.height[i+1])
        let v = field.u[i]
        let carry = if v > 0: v*(v-(if c > c0: field.u[i-1] else: 0.0)) else: v*((if c+1 < c1: field.u[i+1] else: 0.0)-v)
        let push = 0.5*((forcing.pushX[i]+forcing.pushX[i+1])*drive.push+forcing.restX[i]+forcing.restX[i+1])
        field.u[i] = (v+dt*(push-(field.pressure[i+1]-field.pressure[i])*inv-carry*inv))/(1.0+dt*(viscous/(depth*depth)+field.spec.drag))
      if r < r1:
        let depth = 0.5*(field.height[i]+field.height[i+n])
        let v = field.w[i]
        let carry = if v > 0: v*(v-(if r > r0: field.w[i-n] else: 0.0)) else: v*((if r+1 < r1: field.w[i+n] else: 0.0)-v)
        let push = 0.5*((forcing.pushZ[i]+forcing.pushZ[i+n])*drive.push+forcing.restZ[i]+forcing.restZ[i+n])
        field.w[i] = (v+dt*(push-(field.pressure[i+n]-field.pressure[i])*inv-carry*inv))/(1.0+dt*(viscous/(depth*depth)+field.spec.drag))
  # Flux form conserves volume. Outflow is limited so no cell runs dry.
  let limit = 0.2*d/dt
  for r in r0..r1:
    let row = r*n
    for c in c0..c1:
      let i = row+c
      field.slopeX[i] = 0
      field.slopeZ[i] = 0
      if c < c1:
        let v = clamp(field.u[i], -limit, limit)
        field.slopeX[i] = v*(if v > 0: field.height[i] else: field.height[i+1])
      if r < r1:
        let v = clamp(field.w[i], -limit, limit)
        field.slopeZ[i] = v*(if v > 0: field.height[i] else: field.height[i+n])
  let k = dt*inv
  for r in r0..r1:
    let row = r*n
    for c in c0..c1:
      let i = row+c
      field.height[i] -= k*(field.slopeX[i]-(if c > c0: field.slopeX[i-1] else: 0.0)+
                            field.slopeZ[i]-(if r > r0: field.slopeZ[i-n] else: 0.0))
  field.seconds += dt

proc advance*(field: var DropField, seconds: float64, forcing: Forcing,
              drive: proc(t: float64): Drive = nil) =
  ## Integrate with as many stable steps as needed.
  let count = field.height.len
  for f in [forcing.lift.len, forcing.pushX.len, forcing.pushZ.len, forcing.restX.len, forcing.restZ.len]:
    if f != count: raise newException(ValueError, "Forcing needs one value per cell")
  if not (seconds > 0): raise newException(ValueError, "Advance needs a positive duration")
  let stop = field.seconds+seconds
  while field.seconds < stop-1e-12:
    var tallest = field.film
    for h in field.height: tallest = max(tallest, h)
    if not (tallest < field.size): raise newException(ValueError, "Drop became unstable")
    let dt = field.stableStep(tallest*1.3)
    field.trackWet()
    for _ in 0..<32:
      let now = min(dt, stop-field.seconds)
      if now <= 1e-12: break
      let d = if drive == nil: (lift: 0.0, push: 0.0) else: drive(field.seconds)
      field.step(now, forcing, d)

func drops*(field: DropField, cut = 0.0, smallest = 6): seq[array[3, float64]] =
  ## Separate bodies of liquid as x, z and volume, largest first. Cut defaults to four films.
  let level = if cut > 0: cut else: 4*field.film
  var seen = newSeq[bool](field.height.len)
  for start in 0..<field.height.len:
    if seen[start] or field.height[start] <= level: continue
    var queue = @[start]
    seen[start] = true
    var at = 0
    var x, z, v = 0.0
    while at < queue.len:
      let i = queue[at]
      inc at
      let c = i mod field.cells
      let r = i div field.cells
      let p = field.position(c, r)
      let h = field.height[i]
      x += p[0]*h
      z += p[1]*h
      v += h
      for s in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
        let nc = c+s[0]
        let nr = r+s[1]
        if nc < 0 or nr < 0 or nc >= field.cells or nr >= field.cells: continue
        let j = nr*field.cells+nc
        if not seen[j] and field.height[j] > level:
          seen[j] = true
          queue.add j
    if queue.len < smallest: continue
    let entry = [x/v, z/v, v*field.spacing*field.spacing]
    var place = result.len
    while place > 0 and result[place-1][2] < entry[2]: dec place
    result.insert(entry, place)

func dropMesh*(height: openArray[float64], cells: int, size, cut: float64): DropMesh =
  ## Closed skin of all liquid above cut, lowered so its rim touches the plate.
  ## Rims are clipped between cells, so separate drops yield separate shells.
  if height.len != cells*cells or not (cut > 0): raise newException(ValueError, "Bad height grid or cut")
  let d = size/float64(cells)
  func at(height: openArray[float64], c, r: int): float64 =
    height[clamp(r, 0, cells-1)*cells+clamp(c, 0, cells-1)]
  var owner = newSeq[int32](cells*cells)
  var across, along, corner = newSeq[int32](cells*cells)
  var slopes = newSeq[array[2, float64]](cells*cells)
  for i in 0..<cells*cells:
    slopes[i] = [(height.at(i mod cells+1, i div cells)-height.at(i mod cells-1, i div cells))/(2*d),
                 (height.at(i mod cells, i div cells+1)-height.at(i mod cells, i div cells-1))/(2*d)]
  proc emit(mesh: var DropMesh, x, y, z, sx, sz: float64): int32 =
    let l = sqrt(1+sx*sx+sz*sz)
    mesh.vertices.add [float32(x), float32(y), float32(z)]
    mesh.normals.add [float32(-sx/l), float32(1/l), float32(-sz/l)]
    int32(mesh.vertices.len)
  proc inner(mesh: var DropMesh, owner: var seq[int32], height: openArray[float64], i: int): int32 =
    if owner[i] == 0:
      owner[i] = mesh.emit((float64(i mod cells)+0.5)*d-size/2, height[i]-cut,
                           (float64(i div cells)+0.5)*d-size/2, slopes[i][0], slopes[i][1])
    owner[i]
  proc edge(mesh: var DropMesh, table: var seq[int32], height: openArray[float64], a, b: int): int32 =
    # Tables are keyed by the lower corner of an edge.
    let key = min(a, b)
    if table[key] == 0:
      let t = clamp((cut-height[a])/(height[b]-height[a]), 0.02, 0.98)
      let x = (float64(a mod cells)*(1-t)+float64(b mod cells)*t+0.5)*d-size/2
      let z = (float64(a div cells)*(1-t)+float64(b div cells)*t+0.5)*d-size/2
      table[key] = mesh.emit(x, 0, z, slopes[a][0]*(1-t)+slopes[b][0]*t, slopes[a][1]*(1-t)+slopes[b][1]*t)
    table[key]
  for r in 0..<cells-1:
    for c in 0..<cells-1:
      let i = r*cells+c
      for tri in [[i, i+cells, i+cells+1], [i, i+cells+1, i+1]]:
        var ring: seq[int32]
        for k in 0..2:
          let a = tri[k]
          let b = tri[(k+1) mod 3]
          let ina = height[a] > cut
          if ina: ring.add result.inner(owner, height, a)
          if ina != (height[b] > cut):
            let gap = abs(a-b)
            if gap == 1: ring.add result.edge(across, height, a, b)
            elif gap == cells: ring.add result.edge(along, height, a, b)
            else: ring.add result.edge(corner, height, a, b)
        for k in 2..<ring.len: result.triangles.add [ring[0]-1, ring[k-1]-1, ring[k]-1]
  # The wetted underside closes each shell, wound the other way.
  let top = result.vertices.len
  let faces = result.triangles.len
  for i in 0..<top:
    result.vertices.add [result.vertices[i][0], 0'f32, result.vertices[i][2]]
    result.normals.add [0'f32, -1'f32, 0'f32]
  for i in 0..<faces:
    let t = result.triangles[i]
    result.triangles.add [t[0]+int32(top), t[2]+int32(top), t[1]+int32(top)]
