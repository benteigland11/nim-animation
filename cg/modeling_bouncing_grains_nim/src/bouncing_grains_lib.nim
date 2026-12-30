## Loose grains bouncing on a vibrating, bounded table. Grains thrown by strong
## vibration land in random directions and collect where the table is still.
##
## Coordinate frame: cartesian, right-handed.
## Origin: centre of the table's top surface.
## +X: right along the table (metres). +Z: toward the viewer (metres).
## +Y: up, against gravity (metres).
##
## Vibration is much faster than a time step, so each landing samples a random
## phase from the local peak speed. Collisions in flight are ignored. Resting
## grains form piles on a grid one grain wide and slide when a pile is too steep.
## Deterministic for a given seed. SI units.
import std/math

type
  GrainPhase* = enum resting, flying, lost
  Shake* = object
    speed*: float32             ## Peak vertical speed of the table here, m/s, >= 0.
    acceleration*: float32      ## Peak vertical acceleration here, m/s^2, >= 0.
    downX*, downZ*: float32     ## Unit direction of falling vibration, zero where flat.
    steep*: float32             ## Peak speed lost per metre along that direction, 1/s.
  Obstacle* = object
    x*, z*, radius*: float32    ## Upright cylinder that turns grains away, metres.
  BedSpec* = object
    halfWidth*, halfDepth*: float32 ## Table half sizes, metres.
    radius*: float32            ## Grain radius, metres.
    gravity*: float32           ## m/s^2.
    restitution*: float32       ## Fraction of falling speed kept by a bounce, 0..1.
    scatter*: float32           ## Sideways speed as a fraction of launch speed, 0..1.
    downhill*: float32          ## Bias of a bounce toward stiller table, 0..1.
    reach*: float32             ## Distance over which vibration must fade for full bias, metres.
    floorDrop*: float32         ## Distance below the table where lost grains stop, metres.
  Grain* = object
    x*, y*, z*: float32         ## Centre, metres.
    vx*, vy*, vz*: float32      ## Velocity, m/s.
    phase*: GrainPhase
    spin*: float32              ## Accumulated tumbling, radians.
  GrainBed* = object
    spec*: BedSpec
    grains*: seq[Grain]
    columns, rows: int
    stack: seq[int16]
    cell: seq[int32]
    state: uint64

func bedSpec*(halfWidth = 0.12'f32, halfDepth = 0.12'f32, radius = 0.00035'f32,
              gravity = 9.81'f32, restitution = 0.35'f32, scatter = 0.45'f32,
              downhill = 0.35'f32, reach = 0.02'f32, floorDrop = 0.4'f32): BedSpec =
  for v in [halfWidth, halfDepth, radius, gravity, reach, floorDrop]:
    if not (v > 0 and v < Inf): raise newException(ValueError, "Bed sizes and gravity must be positive")
  for v in [restitution, scatter, downhill]:
    if not (v >= 0 and v <= 1): raise newException(ValueError, "Bounce fractions must be within 0..1")
  BedSpec(halfWidth: halfWidth, halfDepth: halfDepth, radius: radius, gravity: gravity,
          restitution: restitution, scatter: scatter, downhill: downhill, reach: reach,
          floorDrop: floorDrop)

func next(bed: var GrainBed): float32 =
  ## Uniform in [0, 1).
  bed.state = bed.state xor (bed.state shl 13)
  bed.state = bed.state xor (bed.state shr 7)
  bed.state = bed.state xor (bed.state shl 17)
  float32(bed.state shr 40)/16777216'f32

func cellAt(bed: GrainBed, x, z: float32): int =
  let c = clamp(int((x+bed.spec.halfWidth)/(2*bed.spec.radius)), 0, bed.columns-1)
  let r = clamp(int((z+bed.spec.halfDepth)/(2*bed.spec.radius)), 0, bed.rows-1)
  r*bed.columns+c

func layerHeight(bed: GrainBed, layer: int): float32 =
  ## Settled layers nest into the one below.
  bed.spec.radius*(1'f32+1.55'f32*float32(layer))

func settle(bed: var GrainBed, i: int, obstacles: openArray[Obstacle] = []) =
  ## Come to rest here, or roll to a neighbour at least two grains lower.
  ## Grains never roll in under an obstacle.
  let w = bed.columns
  func covered(bed: GrainBed, c, r: int, obstacles: openArray[Obstacle]): bool =
    let x = (float32(c)+0.5'f32)*2*bed.spec.radius-bed.spec.halfWidth
    let z = (float32(r)+0.5'f32)*2*bed.spec.radius-bed.spec.halfDepth
    for o in obstacles:
      if (x-o.x)*(x-o.x)+(z-o.z)*(z-o.z) < (o.radius+bed.spec.radius)*(o.radius+bed.spec.radius): return true
  var at = bed.cellAt(bed.grains[i].x, bed.grains[i].z)
  for _ in 0..<12:
    let c = at mod w
    let r = at div w
    var lowest = at
    let first = int(bed.next()*8)
    for k in 0..<8:
      let step = [[1, 0], [1, 1], [0, 1], [-1, 1], [-1, 0], [-1, -1], [0, -1], [1, -1]][(k+first) and 7]
      let nc = c+step[0]
      let nr = r+step[1]
      if nc < 0 or nr < 0 or nc >= w or nr >= bed.rows: continue
      if bed.stack[nr*w+nc] < bed.stack[lowest] and not bed.covered(nc, nr, obstacles): lowest = nr*w+nc
    if bed.stack[at]-bed.stack[lowest] < 2: break
    at = lowest
    let d = 2*bed.spec.radius
    bed.grains[i].x = (float32(at mod w)+0.15'f32+0.7'f32*bed.next())*d-bed.spec.halfWidth
    bed.grains[i].z = (float32(at div w)+0.15'f32+0.7'f32*bed.next())*d-bed.spec.halfDepth
  bed.grains[i].y = bed.layerHeight(int(bed.stack[at]))
  bed.grains[i].vx = 0
  bed.grains[i].vy = 0
  bed.grains[i].vz = 0
  bed.grains[i].phase = resting
  bed.cell[i] = int32(at)
  inc bed.stack[at]

func scatterGrains*(spec: BedSpec, count: int, seed: uint64, margin = 0.94'f32,
                    obstacles: openArray[Obstacle] = []): GrainBed =
  ## An even random sprinkle, already at rest. Margin is the covered share of each half size.
  if count < 1 or not (margin > 0 and margin <= 1):
    raise newException(ValueError, "Expected grains and a margin within 0..1")
  result = GrainBed(spec: spec, state: seed*0x9E3779B97F4A7C15'u64+0x1234567'u64)
  if result.state == 0: result.state = 1
  result.columns = max(1, int(ceil(spec.halfWidth/spec.radius)))
  result.rows = max(1, int(ceil(spec.halfDepth/spec.radius)))
  result.stack = newSeq[int16](result.columns*result.rows)
  result.cell = newSeq[int32](count)
  result.grains = newSeq[Grain](count)
  for i in 0..<count:
    var x, z: float32
    for attempt in 0..<64:
      x = (2*result.next()-1)*spec.halfWidth*margin
      z = (2*result.next()-1)*spec.halfDepth*margin
      var clear = true
      for o in obstacles:
        if (x-o.x)*(x-o.x)+(z-o.z)*(z-o.z) < (o.radius+spec.radius)*(o.radius+spec.radius): clear = false
      if clear: break
    result.grains[i].x = x
    result.grains[i].z = z
    result.grains[i].spin = result.next()*float32(2*PI)
    result.settle(i)

func lifts(bed: GrainBed, s: Shake): bool =
  ## Whether vibration here throws a grain at least a quarter of its radius.
  ## Smaller hops only shuffle it, so it keeps taking up room in the pile.
  s.acceleration > bed.spec.gravity and s.speed*s.speed > 0.5'f32*bed.spec.gravity*bed.spec.radius

func launch(bed: var GrainBed, i: int, s: Shake, falling: float32) =
  let up = bed.spec.restitution*falling+s.speed*(0.25'f32+0.75'f32*bed.next())
  let angle = float32(2*PI)*bed.next()
  let side = up*bed.spec.scatter*sqrt(bed.next())
  # A grain leaves along the tilted surface normal. The tilt grows with the
  # local slope of the vibration and averages toward the still lines.
  let lean = up*bed.spec.downhill*clamp(s.steep*bed.spec.reach/max(s.speed, 1e-4'f32), 0'f32, 1'f32)
  bed.grains[i].vy = up
  bed.grains[i].vx = side*cos(angle)+lean*s.downX
  bed.grains[i].vz = side*sin(angle)+lean*s.downZ
  bed.grains[i].phase = flying

proc advance*(bed: var GrainBed, seconds: float32, shake: proc(x, z: float32): Shake,
              obstacles: openArray[Obstacle] = [], sweep = 0.15'f32) =
  ## Move every grain by one step. Keep steps at or below about 1/400 second.
  ## An obstacle that moves over resting grains pushes them out at up to sweep m/s.
  if not (seconds > 0 and seconds < 0.1): raise newException(ValueError, "Step outside 0..0.1 seconds")
  if not (sweep >= 0 and sweep < Inf): raise newException(ValueError, "Sweep speed must be finite and not negative")
  let r = bed.spec.radius
  for i in 0..<bed.grains.len:
    var p = bed.grains[i]
    case p.phase
    of lost: discard
    of resting:
      var pushed = false
      for o in obstacles:
        let dx = p.x-o.x
        let dz = p.z-o.z
        let d = sqrt(dx*dx+dz*dz)
        let deep = o.radius+r-d
        if deep > 0.05'f32*r and sweep > 0:
          let go = min(deep, sweep*seconds)
          # A grain exactly on the axis leaves along its own fixed direction.
          let nx = if d > 1e-7'f32: dx/d else: cos(p.spin)
          let nz = if d > 1e-7'f32: dz/d else: sin(p.spin)
          p.x = clamp(p.x+nx*go, -bed.spec.halfWidth, bed.spec.halfWidth)
          p.z = clamp(p.z+nz*go, -bed.spec.halfDepth, bed.spec.halfDepth)
          p.spin += go/r
          pushed = true
      if pushed:
        dec bed.stack[bed.cell[i]]
        bed.grains[i] = p
        bed.settle(i, obstacles)
        continue
      let s = shake(p.x, p.z)
      if s.acceleration <= bed.spec.gravity: continue
      # Buried grains are shielded and only the top of a pile takes off.
      let at = bed.cell[i]
      if p.y+0.5'f32*r < bed.layerHeight(int(bed.stack[at])-1): continue
      if not bed.lifts(s):
        # Shuffle one grain toward stiller table, never up onto a higher pile.
        if bed.next() < s.speed*bed.spec.downhill*seconds/(2*r):
          let x = p.x+2*r*(s.downX+0.8'f32*(bed.next()-0.5'f32))
          let z = p.z+2*r*(s.downZ+0.8'f32*(bed.next()-0.5'f32))
          let to = bed.cellAt(x, z)
          if to != at and bed.stack[to] <= bed.stack[at] and
             abs(x) < bed.spec.halfWidth and abs(z) < bed.spec.halfDepth:
            dec bed.stack[at]
            bed.grains[i].x = x
            bed.grains[i].z = z
            bed.grains[i].y = bed.layerHeight(int(bed.stack[to]))
            bed.grains[i].spin = p.spin+1
            bed.cell[i] = int32(to)
            inc bed.stack[to]
        continue
      if bed.next() > min(1'f32, seconds*180'f32): continue
      dec bed.stack[at]
      bed.launch(i, s, 0)
    of flying:
      p.vy -= bed.spec.gravity*seconds
      p.x += p.vx*seconds
      p.y += p.vy*seconds
      p.z += p.vz*seconds
      p.spin += seconds*(p.vx+p.vz)/r*0.25'f32
      for o in obstacles:
        let dx = p.x-o.x
        let dz = p.z-o.z
        let reach = o.radius+r
        let d = sqrt(dx*dx+dz*dz)
        if d < reach and d > 1e-9'f32:
          let nx = dx/d
          let nz = dz/d
          p.x = o.x+nx*reach
          p.z = o.z+nz*reach
          let into = p.vx*nx+p.vz*nz
          if into < 0:
            p.vx -= 1.4'f32*into*nx
            p.vz -= 1.4'f32*into*nz
      let on = abs(p.x) <= bed.spec.halfWidth and abs(p.z) <= bed.spec.halfDepth
      if not on and p.y < -bed.spec.floorDrop:
        p.y = -bed.spec.floorDrop
        p.phase = lost
        bed.grains[i] = p
        continue
      bed.grains[i] = p
      if on and p.vy < 0 and p.y > -4*r:
        let ground = bed.layerHeight(int(bed.stack[bed.cellAt(p.x, p.z)]))
        if p.y <= ground:
          bed.grains[i].y = ground
          let s = shake(p.x, p.z)
          let buried = bed.stack[bed.cellAt(p.x, p.z)] >= 3
          if bed.lifts(s) and not buried: bed.launch(i, s, -p.vy)
          elif -p.vy*bed.spec.restitution > 0.05'f32:
            bed.grains[i].vy = -p.vy*bed.spec.restitution
            bed.grains[i].vx *= 0.5'f32
            bed.grains[i].vz *= 0.5'f32
          else: bed.settle(i, obstacles)

func counts*(bed: GrainBed): array[GrainPhase, int] =
  ## Grains in each phase.
  for g in bed.grains: inc result[g.phase]
