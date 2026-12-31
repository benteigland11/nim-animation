## Bounded single-scattering medium. Grid nodes store source per metre and
## extinction per metre. Build once per shutter slice, then share read-only.
import std/math
import ./api, ./trace, ./rows
import ../mesh/pbr as pbr

type
  MistField* = proc(p: Point[World], t: Tick): float32 {.nimcall, raises: [], gcsafe.}
  MistShape* = proc(p: Point[World]): float32 {.closure, raises: [], gcsafe.}
    ## A density that carries its own data and moment, such as a cloud over a moving slide.
  Lamp = object
    pos, axis, power: Vec3
    outer, inner, radius: float32
    spot: bool
  Puff = object
    pos, glow: Vec3
    radius, density: float32
  Atmosphere* = object
    low, high, ambient: Vec3
    size: array[3,int]
    step, extinction, albedo: float32
    sunScatter*: float32   ## Optional directional solar single-scattering gain (terrain- + self-shadowed).
    modulation: MistField
    puffField*: MistField  ## Modulate puff extinction and emission together, independently of background mist.
    shape*: MistShape      ## Multiplies the mist's density, on top of `modulation`.
    lamps: seq[Lamp]
    clouds: seq[Puff]
  LightGrid* = object
    low, high, scale: Vec3
    step: float32
    size: array[3,int]
    data: seq[Vec4]
  Transfer* = object
    radiance*: Vec3
    transmission*: float32

func albedo*(a: Atmosphere): float32 = a.albedo

func validColor(c: Vec3): bool =
  isFinite(c) and min(c[0], min(c[1], c[2])) >= 0

func mist*(low, high: Point[World], extinction: float32, ambient: Vec3,
           resolution = [96,48,64], step = metres(0.4), albedo = 0.9'f32,
           modulation: MistField = nil): Atmosphere =
  ## Extinction in inverse metres. Ambient is the surrounding mean radiance.
  let extent = (high-low).rawVec3
  var count = 1
  for i, n in resolution:
    if n < 2 or n > 8388608 div count or not isFinite(extent[i]) or extent[i] < 0.0001:
      raise newException(ValueError, "Invalid mist bounds or grid size (maximum 8M nodes)")
    count *= n
  if not (extinction >= 0 and isFinite(extinction) and validColor(ambient) and
          albedo >= 0 and albedo <= 1 and step.toFloat32 > 0 and
          isFinite(step.toFloat32) and length(extent)/step.toFloat32 <= 8192):
    raise newException(ValueError, "Invalid mist parameters or excessive ray steps")
  Atmosphere(low: low.rawVec3, high: high.rawVec3, size: resolution, ambient: ambient,
    step: step.toFloat32, extinction: extinction, albedo: albedo, modulation: modulation)

proc puff*(a: var Atmosphere, center: Point[World], radius: Metres, density: float32,
           glow = vec3(0,0,0)) =
  ## Compact support, additive extinction. Glow is emission per unit density.
  if a.step == 0 or not (isFinite(center.rawVec3) and isFinite(radius.toFloat32) and
      radius.toFloat32 > 0 and density >= 0 and isFinite(density) and validColor(glow)):
    raise newException(ValueError, "A puff requires bounded mist and valid parameters")
  a.clouds.add Puff(pos: center.rawVec3, radius: radius.toFloat32, density: density, glow: glow)

func lamp(at: Point[World], power: Vec3, radius: Metres): Lamp =
  if not (isFinite(at.rawVec3) and validColor(power) and isFinite(radius.toFloat32) and
          radius.toFloat32 >= 0.0001):
    raise newException(ValueError, "Invalid lamp position, intensity or source radius")
  Lamp(pos: at.rawVec3, power: power, radius: radius.toFloat32)

proc pointLight*(a: var Atmosphere, at: Point[World], power: Vec3, radius = metres(0.1)) =
  ## Linear RGB intensity at unit distance. Radius softens falloff and excludes
  ## the source housing from the end of the shadow ray.
  a.lamps.add lamp(at, power, radius)

proc spotlight*(a: var Atmosphere, at, target: Point[World], power: Vec3,
                halfAngle: Degrees, feather = 0.25'f32, radius = metres(0.1)) =
  let angle = halfAngle.toRadians.toFloat32
  if not (angle > 0.0001 and angle < Turn/4 and feather > 0 and feather <= 1):
    raise newException(ValueError, "Expected a 0..90 degree cone and positive feather <= 1")
  var l = lamp(at,power,radius)
  l.axis = unit((target-at).rawVec3)
  l.outer = cos(angle)
  l.inner = cos(angle*(1-feather))
  l.spot = true
  a.lamps.add l

func bounded*(a: Atmosphere): bool {.inline.} = a.step > 0
func span*(a: Atmosphere): tuple[low, high: Vec3] = (a.low, a.high)  ## The corners of the box it fills.
func lit*(a: Atmosphere): bool {.inline.} = a.lamps.len != 0
func lampLanes*(a: Atmosphere): seq[array[4,Vec4]] =
  ## Every lamp as four GPU lanes: position and radius, axis and outer cone,
  ## power and inner cone, then 1 in the last lane for a spotlight.
  for l in a.lamps:
    result.add [[l.pos[0],l.pos[1],l.pos[2],l.radius],[l.axis[0],l.axis[1],l.axis[2],l.outer],
                [l.power[0],l.power[1],l.power[2],l.inner],[l.spot.float32,0,0,0]]
func hazeBounds*(a: Atmosphere): array[2,Vec4] =
  ## The box that dims light on its way from a lamp, with its extinction.
  [[a.low[0],a.low[1],a.low[2],a.extinction],[a.high[0],a.high[1],a.high[2],0'f32]]
func occupied*(g: LightGrid): bool {.inline.} = g.data.len > 0

func clip(low, high, o, d: Vec3, first, last: var float32): bool {.inline.} =
  for k in 0..2:
    if d[k] == 0:
      if o[k] < low[k] or o[k] > high[k]: return false
    else:
      let inv = 1'f32/d[k]
      let a = (low[k]-o[k])*inv
      let b = (high[k]-o[k])*inv
      first = max(first,min(a,b))
      last = min(last,max(a,b))
      if last <= first: return false
  last > first

proc incident(a: Atmosphere, l: Lamp, world: ptr WorldMesh, p, n: Vec3): DirectionalLight =
  let delta = l.pos-p
  let d2 = dot(delta,delta)
  if d2 < 1e-12 or dot(n,delta) < 0: return
  let dist = sqrt(d2)
  let dir = delta*(1'f32/dist)
  var strength = 1'f32
  if l.spot:
    let c = -dot(dir,l.axis)
    if c <= l.outer: return
    strength = ease(l.outer,l.inner,c)
  if world != nil and dist > l.radius+0.00025'f32 and world.blocked(p,dir,dist-l.radius): return
  # Homogeneous estimate on light paths. Camera paths integrate the actual field.
  var near = 0'f32
  var far = dist
  if a.extinction > 0 and clip(a.low,a.high,p,dir,near,far):
    strength *= exp(-a.extinction*(far-near))
  DirectionalLight(direction: dir, radiance: l.power*(strength/(d2+l.radius*l.radius)))

iterator illumination*(a: Atmosphere, world: ptr WorldMesh, h: Hit): DirectionalLight =
  for l in a.lamps:
    let light = a.incident(l,world,h.pos+h.geomNormal*0.00032'f32,h.geomNormal)
    if light.radiance != default(Vec3): yield light

proc gathered(a: Atmosphere, l: Lamp, world: ptr WorldMesh, p, cell: Vec3): Vec3 =
  ## Lamp light reaching the dust round one node. Close to a lamp, or where a beam is
  ## narrower than the grid, the light changes a lot inside one cell. Reading only its
  ## centre makes the glow flash as a moving lamp crosses the grid, so take the mean.
  let wide = max(cell[0],max(cell[1],cell[2]))
  let delta = p-l.pos
  let dist = length(delta)
  var reach = 2.5'f32*wide
  if l.spot:
    let slope = sqrt(max(0'f32,1-l.outer*l.outer))/l.outer
    let along = dot(delta,l.axis)
    let off = sqrt(max(0'f32,dist*dist-along*along))
    if dist > length(cell) and (off-max(0'f32,along)*slope)*l.outer > length(cell): return
    reach = max(reach,2*wide/slope)
  if l.radius >= wide or dist > reach: return a.incident(l,world,p,default(Vec3)).radiance
  # The start of a beam is far thinner than a cell, so look closer there.
  let n = if l.spot and dist < 2*wide: 20 else: 8
  let side = 2'f32/n.float32
  for i in 0..<n:
    for j in 0..<n:
      for k in 0..<n:
        # Weighted as the grid itself spreads a node between its neighbours.
        let o = vec3((i.float32+0.5'f32)*side-1, (j.float32+0.5'f32)*side-1, (k.float32+0.5'f32)*side-1)
        let w = (1-abs(o[0]))*(1-abs(o[1]))*(1-abs(o[2]))*(side*side*side)
        result = result+a.incident(l,world,p+vec3(o[0]*cell[0],o[1]*cell[1],o[2]*cell[2]),default(Vec3)).radiance*w

type SliceJob = object
  ## A run of z slices for one thread. Slices never touch each other's nodes.
  air: ptr Atmosphere
  grid: ptr LightGrid
  world: ptr WorldMesh
  time: Tick
  axis, radiance: Vec3
  first, past: int
  fault: int  ## 1 bad density, 2 bad puff density, 3 nonfinite volume.

proc sliced(work: proc(j: ptr SliceJob) {.thread, nimcall.}, job: SliceJob, slices, nodes: int): int =
  ## Runs `work` over every slice, on several threads when the grid is worth it.
  let hands = if nodes < 40000: 1 else: min(slices, 12)
  var jobs = newSeq[SliceJob](hands)
  for k in 0..<hands:
    jobs[k] = job
    jobs[k].first = slices*k div hands
    jobs[k].past = slices*(k+1) div hands
  if hands == 1: work(addr jobs[0])
  else:
    # The standing crew: threads hired for each bake never give their scratch memory back.
    let each = addr jobs[0]
    acrossRows(hands, proc(first,past: int) {.gcsafe, raises: [ValueError].} =
      for k in first..<past:
        try: work(cast[ptr SliceJob](cast[uint](each)+uint(k*sizeof(SliceJob))))
        except Exception as e: raise newException(ValueError,"Dust bake: " & e.msg)
    , least = 1)
  for j in jobs:
    if j.fault != 0: return j.fault

proc bakeSlices(j: ptr SliceJob) {.thread, nimcall.} =
  template a: untyped = j.air[]
  template g: untyped = j.grid[]
  let (nx,ny) = (g.size[0],g.size[1])
  var spacing: Vec3
  for k in 0..2: spacing[k] = (a.high[k]-a.low[k])/float32(a.size[k]-1)
  for z in j.first..<j.past:
    for y in 0..<ny:
      for x in 0..<nx:
        let i = (z*ny+y)*nx+x
        let p = a.low+vec3(x.float32*spacing[0], y.float32*spacing[1], z.float32*spacing[2])
        var modulation = if a.modulation == nil: 1'f32 else: a.modulation(Point[World](p),j.time)
        if a.shape != nil: modulation *= a.shape(Point[World](p))
        if modulation < 0 or not isFinite(modulation):
          j.fault = 1
          return
        if a.puffField != nil and g.data[i][3] > 0:
          let weight = a.puffField(Point[World](p),j.time)
          if weight < 0 or not isFinite(weight):
            j.fault = 2
            return
          for k in 0..3: g.data[i][k] *= weight
        let sigma = g.data[i][3]+a.extinction*modulation
        if sigma == 0: continue
        var source = a.ambient
        for l in a.lamps:
          source = source+a.gathered(l,j.world,p,spacing)*(0.5'f32/Turn)
        g.data[i][3] = sigma
        for k in 0..2: g.data[i][k] += source[k]*(sigma*a.albedo)
        if not isFinite(g.data[i]):
          j.fault = 3
          return

proc bake*(a: Atmosphere, world: ptr WorldMesh, time: Tick): LightGrid =
  ## Fills the grid. `modulation`, `puffField` and `shape` are called from several
  ## threads at once, so they may only read what they carry.
  if a.step == 0: return
  result = LightGrid(low: a.low, high: a.high, size: a.size, step: a.step)
  let (nx,ny,nz) = (a.size[0],a.size[1],a.size[2])
  result.data.setLen(nx*ny*nz)
  var spacing: Vec3
  for k in 0..2:
    spacing[k] = (a.high[k]-a.low[k])/float32(a.size[k]-1)
    result.scale[k] = 1'f32/spacing[k]
  template pos(x,y,z: int): Vec3 =
    a.low+vec3(x.float32*spacing[0], y.float32*spacing[1], z.float32*spacing[2])
  for cloud in a.clouds:
    var lo,hi: array[3,int]
    for k in 0..2:
      let center = cloud.pos[k]-a.low[k]
      let bound = float32(a.size[k]-1)
      lo[k] = int(clamp((center-cloud.radius)*result.scale[k],0'f32,bound))
      hi[k] = int(ceil(clamp((center+cloud.radius)*result.scale[k],0'f32,bound)))
    for z in lo[2]..hi[2]:
      for y in lo[1]..hi[1]:
        for x in lo[0]..hi[0]:
          let v = (pos(x,y,z)-cloud.pos)*(1'f32/cloud.radius)
          let f = 1-dot(v,v)
          if f <= 0: continue
          let i = (z*ny+y)*nx+x
          let s = f*f*cloud.density
          result.data[i][3] += s
          for k in 0..2: result.data[i][k] += s*cloud.glow[k]
  let fault = bakeSlices.sliced(SliceJob(air: unsafeAddr a, grid: addr result, world: world, time: time), nz, nx*ny*nz)
  if fault != 0:
    raise newException(ValueError, ["","Invalid density field","Invalid puff density field","Nonfinite volume"][fault])

func blend(a,b: Vec4, t: float32): Vec4 {.inline.} =
  for k in 0..3: result[k] = a[k]+(b[k]-a[k])*t

func lookup(g: LightGrid, p: Vec3): Vec4 {.inline.} =
  var f: Vec3
  var ix: array[3,int]
  for k in 0..2:
    ix[k] = clamp(int(p[k]),0,g.size[k]-2)
    f[k] = clamp(p[k]-float32(ix[k]),0'f32,1'f32)
  let w = g.size[0]
  let i = (ix[2]*g.size[1]+ix[1])*w+ix[0]
  template row(j: int): Vec4 = blend(g.data[j], g.data[j+1], f[0])
  template plane(j: int): Vec4 = blend(row(j),row(j+w),f[1])
  blend(plane(i), plane(i+w*g.size[1]),f[2])

func integrate*(g: LightGrid, eye, unitDir: Vec3, near, far: float32): Transfer =
  ## Map an ordered segment to (added radiance, surviving fraction).
  result.transmission = 1
  var first = near
  var last = far
  if not g.occupied or not clip(g.low,g.high,eye,unitDir,first,last): return
  let count = max(1,int(ceil((last-first)/g.step)))
  let dt = (last-first)/float32(count)
  var p, delta: Vec3
  for k in 0..2:
    p[k] = (eye[k]-g.low[k]+(first+0.5'f32*dt)*unitDir[k])*g.scale[k]
    delta[k] = unitDir[k]*dt*g.scale[k]
  for i in 0..<count:
    let sample = g.lookup(p)
    p = p+delta
    let tau = dt*sample[3]
    if tau <= 0: continue
    let absorb = if tau < 0.001: tau*(1-0.5'f32*tau) else: 1-exp(-tau)
    let weight = result.transmission*absorb/sample[3]
    for k in 0..2: result.radiance[k] += weight*sample[k]
    result.transmission *= 1-absorb
    if result.transmission < 0.000001: break

proc sunSlices(j: ptr SliceJob) {.thread, nimcall.} =
  # Other threads change only RGB, and the march reads only the density.
  template g: untyped = j.grid[]
  let diagonal = length(g.high-g.low)
  let (nx,ny) = (g.size[0],g.size[1])
  for z in j.first..<j.past:
    for y in 0..<ny:
      for x in 0..<nx:
        let i = (z*ny+y)*nx+x
        let sigma = g.data[i][3]
        if sigma <= 1e-6'f32: continue
        let pos = g.low+vec3(x.float32/g.scale[0], y.float32/g.scale[1], z.float32/g.scale[2])
        if j.world != nil and j.world.blocked(pos, j.axis, diagonal): continue
        let weight = sigma*g.integrate(pos,j.axis,0,diagonal).transmission
        for k in 0..2: g.data[i][k] += j.radiance[k]*weight

proc lightFromSun*(g: var LightGrid, towardsSun: Direction[World], radiance: Vec3,
                   world: ptr WorldMesh = nil) =
  ## Add a directional in-scattering source, attenuated through both the 3D scene
  ## geometry (`world`, when non-nil) and the same density field the camera sees.
  ## Radiance includes phase and albedo.
  ## Only RGB changes, so the optical depth is independent of scan order.
  if not g.occupied or not validColor(radiance):
    raise newException(ValueError,"Expected a baked medium and nonnegative light")
  discard sunSlices.sliced(SliceJob(grid: addr g, world: world, axis: unit(towardsSun.rawVec3), radiance: radiance),
                           g.size[2], g.data.len)

proc regrid*(a: var Atmosphere, low, high: Point[World], resolution: array[3,int], step: Metres) =
  ## Refocus the scattering budget for another camera, preserving all emitters.
  var next = mist(low,high,a.extinction,a.ambient,resolution,step,a.albedo,a.modulation)
  next.sunScatter = a.sunScatter
  next.puffField = a.puffField
  next.shape = a.shape
  next.lamps = move(a.lamps)
  next.clouds = move(a.clouds)
  a = move(next)
