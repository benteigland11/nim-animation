## Molten wax that spills over a candle's rim, runs down its side, cools and sets.
##
## Coordinate frame: cylindrical around the candle axis, right-handed when meshed.
## Origin: centre of the unmelted top face of the candle.
## +X: angle zero (metres). +Y: up along the axis (metres). +Z: angle -90 degrees (metres).
## Depth is measured downward from the top face, so it grows as Y falls.
##
## Each spill is a bead of liquid. It speeds up with size, slows as it cools, and
## pays for the ridge it leaves behind out of its own volume. When too cool to
## move it sets where it stands, as the rounded end of its ridge. Later spills
## keep their heat longer on wax that is already there, so they run further.
## SI units. Total volume is conserved. Deterministic for a given seed.
import std/math

type
  WaxSpec* = object
    radius*: float64       ## Candle radius, metres, > 0.
    length*: float64       ## Modelled length of the side, metres, > 0.
    around*, along*: int   ## Cells around the side and down it, each >= 8.
    runSpeed*: float64     ## Speed of a hot bead of nominal volume, m/s, > 0.
    beadVolume*: float64   ## Nominal bead volume, m^3, > 0.
    coolTime*: float64     ## Seconds for a nominal bead to set on bare wax, > 0.
    trail*: float64        ## Cross-section of the ridge left behind, m^2, > 0.
    width*: float64        ## Gaussian half width of that ridge, metres, > 0.
    wander*: float64       ## Sideways drift as a share of the speed, >= 0.
  Bead* = object
    angle*: float64        ## Radians.
    depth*: float64        ## Metres below the top face.
    volume*: float64       ## Metres cubed.
    heat*: float64         ## 1 as it spills, 0 when set.
    turn: float64
  WaxRun* = object
    spec*: WaxSpec
    solid*: seq[float64]   ## Set wax thickness, metres. Row by row from the top face.
    beads*: seq[Bead]      ## Spills that still move.
    notch*: seq[float64]   ## How far each angle of the rim has melted down, metres.
    seconds*: float64
    seed: uint64
  WaxMesh* = object
    vertices*, normals*: seq[array[3, float64]]
    wet*: seq[float64]     ## 0 for set wax to 1 for liquid, per vertex.
    triangles*: seq[array[3, int]]

func waxSpec*(radius = 0.003, length = 0.05, around = 96, along = 200, runSpeed = 0.02,
              beadVolume = 6.0e-9, coolTime = 2.2, trail = 2.4e-7, width = 0.00046,
              wander = 0.05): WaxSpec =
  for v in [radius, length, runSpeed, beadVolume, coolTime, trail, width]:
    if not (v > 0 and v < Inf): raise newException(ValueError, "Wax measures must be positive")
  if around < 8 or along < 8: raise newException(ValueError, "Wax needs at least eight cells each way")
  if not (wander >= 0 and wander < Inf): raise newException(ValueError, "Wander cannot be negative")
  WaxSpec(radius: radius, length: length, around: around, along: along, runSpeed: runSpeed,
          beadVolume: beadVolume, coolTime: coolTime, trail: trail, width: width, wander: wander)

func newWaxRun*(spec: WaxSpec, seed: uint64 = 1): WaxRun =
  WaxRun(spec: spec, solid: newSeq[float64](spec.around*spec.along),
         notch: newSeq[float64](spec.around), seed: seed*0x9E3779B97F4A7C15'u64+1)

func draw(run: var WaxRun): float64 =
  run.seed = run.seed xor (run.seed shl 13)
  run.seed = run.seed xor (run.seed shr 7)
  run.seed = run.seed xor (run.seed shl 17)
  float64(run.seed shr 11)/9007199254740992.0

func apart(a, b: float64): float64 =
  ## Signed shortest turn from b to a.
  let d = a-b
  d-2*PI*round(d/(2*PI))

func cellArea(spec: WaxSpec): float64 =
  2*PI*spec.radius/float64(spec.around)*spec.length/float64(spec.along)

func lay(spec: WaxSpec, field: var seq[float64], angle, depth, volume, across, up, down: float64) =
  ## Add an exact volume as a smooth lump with its own reach up and down.
  if volume <= 0: return
  let da = 2*PI/float64(spec.around)
  let dz = spec.length/float64(spec.along)
  let reachA = min(spec.around div 2-1, int(ceil(3.2*across/(da*spec.radius)))+1)
  let middle = int(floor(angle/da))
  let first = max(0, int(floor((depth-3.2*up)/dz)))
  let last = min(spec.along-1, int(ceil((depth+3.2*down)/dz)))
  var total = 0.0
  template weight(i, j: int): float64 =
    let x = apart((float64(i)+0.5)*da, angle)*spec.radius/across
    let y = (float64(j)+0.5)*dz-depth
    let q = y/(if y < 0: up else: down)
    exp(-0.5*(x*x+q*q))
  for j in first..last:
    for i in middle-reachA..middle+reachA: total += weight(i, j)
  if total <= 0: return
  let scale = volume/(total*spec.cellArea)
  for j in first..last:
    for i in middle-reachA..middle+reachA:
      field[j*spec.around+floorMod(i, spec.around)] += scale*weight(i, j)

func sample(spec: WaxSpec, field: seq[float64], angle, depth: float64): float64 =
  let x = angle/(2*PI)*float64(spec.around)-0.5
  let y = clamp(depth/spec.length*float64(spec.along)-0.5, 0.0, float64(spec.along-1))
  let i = int(floor(x))
  let j = min(int(y), spec.along-2)
  let u = x-floor(x)
  let v = y-float64(j)
  template at(a, b: int): float64 = field[b*spec.around+floorMod(a, spec.around)]
  (at(i, j)*(1-u)+at(i+1, j)*u)*(1-v)+(at(i, j+1)*(1-u)+at(i+1, j+1)*u)*v

func spill*(run: var WaxRun, angle, volume: float64, bite = 0.0003) =
  ## Send liquid over the rim at an angle. Bite is how far the rim melts down there, metres.
  if not (volume > 0 and volume < Inf and bite >= 0 and bite < Inf and angle in -1e6..1e6):
    raise newException(ValueError, "A spill needs a positive volume")
  run.beads.add Bead(angle: angle, volume: volume, heat: 1, turn: 2*PI*run.draw)
  for i in 0..<run.spec.around:
    let x = apart((float64(i)+0.5)*2*PI/float64(run.spec.around), angle)*run.spec.radius/(2*run.spec.width)
    run.notch[i] += bite*exp(-0.5*x*x)

func shape(spec: WaxSpec, bead: Bead): tuple[across, up, down: float64] =
  # Surface tension keeps a bead about as wide as it needs to be, never a spike.
  # Moving beads are drawn into a tear. Setting ones round off.
  let round = max(cbrt(bead.volume/11), 0.6*spec.width)
  (round, round*(1.5+1.3*clamp(bead.heat, 0.0, 1.0)), round*0.9)

func advance*(run: var WaxRun, seconds: float64) =
  ## Let the beads run and cool. Several beads never share one volume.
  if not (seconds > 0 and seconds < Inf): raise newException(ValueError, "Advance needs a positive duration")
  let spec = run.spec
  let n = max(1, int(ceil(seconds*240)))
  let dt = seconds/float64(n)
  for _ in 0..<n:
    run.seconds += dt
    var k = 0
    while k < run.beads.len:
      var b = run.beads[k]
      let size = max(b.volume, 0.0)/spec.beadVolume
      let under = spec.sample(run.solid, b.angle, b.depth+spec.width)
      let warm = 1+1.2*under/(under+spec.width*0.3)
      b.heat -= dt/(spec.coolTime*warm*pow(max(size, 0.05), 0.4))
      let flow = max(0.0, b.heat)
      let speed = spec.runSpeed*pow(size, 2/3)*flow*flow*(3-2*flow)
      let go = min(speed*dt, max(0.0, spec.length*0.96-b.depth))
      if go > 0:
        let paid = min(b.volume, spec.trail*go)
        spec.lay(run.solid, b.angle, b.depth, paid, spec.width*0.95, spec.width, spec.width)
        b.volume -= paid
        b.depth += go
        # Slide off the flank of an older ridge, and drift a little on bare wax.
        let e = spec.width/spec.radius
        let tilt = (spec.sample(run.solid, b.angle+2*e, b.depth+2*spec.width)-
                    spec.sample(run.solid, b.angle-2*e, b.depth+2*spec.width))/(4*spec.width)
        let drift = spec.wander*sin(b.depth/(5*spec.width)+b.turn)
        b.angle += go/spec.radius*clamp(drift-0.8*tilt, -0.5, 0.5)
      if b.heat <= 0 or b.volume <= spec.beadVolume*0.02 or b.depth >= spec.length*0.96:
        let s = spec.shape(b)
        spec.lay(run.solid, b.angle, b.depth, b.volume, s.across, s.up, s.down)
        run.beads.del k
      else:
        run.beads[k] = b
        inc k

func thickness*(run: WaxRun): seq[float64] =
  ## Set and liquid wax together, metres, row by row from the top face.
  result = run.solid
  for b in run.beads:
    let s = run.spec.shape(b)
    run.spec.lay(result, b.angle, b.depth, b.volume, s.across, s.up, s.down)

func volume*(run: WaxRun): float64 =
  ## All spilt wax, metres cubed.
  for h in run.solid: result += h
  result *= run.spec.cellArea
  for b in run.beads: result += b.volume

func lowest*(run: WaxRun, least = 0.00005): float64 =
  ## Depth reached by wax thicker than least, metres.
  let h = run.thickness
  for i, v in h:
    if v > least: result = max(result, (float64(i div run.spec.around)+0.5)*run.spec.length/float64(run.spec.along))

func waxMesh*(run: WaxRun, pool = 0.0009, lip = 0.0005, melted = 1.0, roundRings = 7, dishRings = 12): WaxMesh =
  ## Side, rounded rim and dished top as one open-bottomed surface facing outward.
  ## Pool is the depth of the dish and lip the rounding of the rim, metres.
  ## Melted is how liquid the dish looks, 0 to 1. RoundRings and dishRings are
  ## the mesh rows across the rounded rim and across the dish.
  let spec = run.spec
  if not (pool >= 0 and lip > 0 and lip < spec.radius and melted in 0.0..1.0 and roundRings > 0 and dishRings > 1):
    raise newException(ValueError, "Invalid rim")
  let h = run.thickness
  let rows = spec.along+roundRings+dishRings
  var liquid = newSeq[float64](spec.around*spec.along)
  for b in run.beads:
    let s = spec.shape(b)
    spec.lay(liquid, b.angle, b.depth, b.volume*b.heat, s.across*1.2, s.up*1.4, s.down*1.2)
  proc put(mesh: var WaxMesh, r, y, angle, wet: float64) =
    mesh.vertices.add [r*cos(angle), y, -r*sin(angle)]
    mesh.wet.add wet
  for row in 0..<rows:
    for i in 0..<spec.around:
      let angle = (float64(i)+0.5)*2*PI/float64(spec.around)
      let top = run.notch[i]
      if row < spec.along:
        # Bottom row first. The side ends where the rounding of the rim starts.
        let j = spec.along-1-row
        let share = (float64(j)+0.5)/float64(spec.along)
        let depth = top+lip+share*(spec.length-lip)
        result.put(spec.radius+spec.sample(h, angle, share*spec.length), -depth, angle,
                   clamp(spec.sample(liquid, angle, share*spec.length)/(spec.width*0.25), 0.0, 1.0))
      elif row < spec.along+roundRings:
        let a = float64(row-spec.along+1)/float64(roundRings)*0.5*PI
        let over = spec.sample(h, angle, 0)
        result.put(spec.radius+over*cos(a)-lip*(1-cos(a)), -top-lip*(1-sin(a)), angle, 0.5*melted*sin(a))
      else:
        let u = float64(row-spec.along-roundRings+1)/float64(dishRings)
        let r = (spec.radius-lip)*(1-u)
        let fall = 1-(1-u)*(1-u)
        # The dish is level at its floor whatever the rim does.
        let floorY = -max(pool, 0.0)
        result.put(r, -top+(floorY+top)*min(1.0, fall*1.35), angle, melted*min(1.0, 0.5+2*u))
  for row in 0..<rows-1:
    for i in 0..<spec.around:
      let a = row*spec.around+i
      let b = row*spec.around+(i+1) mod spec.around
      let c = a+spec.around
      let d = b+spec.around
      result.triangles.add [a, b, d]
      if row < rows-2: result.triangles.add [a, d, c]
  result.normals = newSeq[array[3, float64]](result.vertices.len)
  for t in result.triangles:
    let p = result.vertices[t[0]]
    let q = result.vertices[t[1]]
    let r = result.vertices[t[2]]
    let u = [q[0]-p[0], q[1]-p[1], q[2]-p[2]]
    let v = [r[0]-p[0], r[1]-p[1], r[2]-p[2]]
    let n = [u[1]*v[2]-u[2]*v[1], u[2]*v[0]-u[0]*v[2], u[0]*v[1]-u[1]*v[0]]
    for corner in t:
      for k in 0..2: result.normals[corner][k] += n[k]
  for n in result.normals.mitems:
    let size = sqrt(n[0]*n[0]+n[1]*n[1]+n[2]*n[2])
    if size > 0:
      for k in 0..2: n[k] /= size
    else: n = [0.0, 1.0, 0.0]
