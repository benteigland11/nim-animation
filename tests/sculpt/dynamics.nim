## Headless numerical tests. Does not import the renderer.
import std/[math, os, tempfiles, strutils]
import ../../src/sculpt/dynamics

template rejects(body: untyped) =
  block:
    var bad = false
    try: body
    except ValueError: bad = true
    doAssert bad

proc identical(a,b: ParticleFrame): bool =
  if int64(a.time) != int64(b.time) or a.positions.len != b.positions.len or
     a.velocities.len != b.velocities.len: return false
  let size = a.positions.len*sizeof(Vec3)
  equalMem(unsafeAddr a.positions[0],unsafeAddr b.positions[0],size) and
    equalMem(unsafeAddr a.velocities[0],unsafeAddr b.velocities[0],size)

let empty = localOffset(0,0,0)
let free = settings(stepTicks=480, gravity=empty, damping=0, airDensity=0, checkpointSteps=10)
static:
  doAssert not compiles(block:
    var s: System
    discard s.particle(worldPoint(0,0,0)))
  doAssert not compiles(block:
    var s: System
    s.sphereCollider(localPoint(0,0,0),seconds(1)))

block:
  var s: System
  rejects: discard s.simulate()
  rejects: discard s.particle(localPoint(0,0,0),mass=0)
  let p = s.particle(localPoint(0,2,0),velocity=localOffset(2,0,0))
  rejects: discard s.simulate(settings(stepTicks=0))
  rejects: s.connect(p,p)
  rejects: s.sphereCollider(localPoint(0,0,0), metres(0))
  rejects: s.ground(localPoint(0,0,0), empty)
  let sim = s.simulate(settings(stepTicks=480,damping=0))
  s.pin(p) # A later edit to the authoring model cannot change a live simulation.
  let f = sim.sample(Tick(4800))
  doAssert approxEq(f.position(p),localPoint(0.2,2-9.81*0.0001*55,0))
  doAssert approxEq(f.velocities[0].y,-0.981'f32)
  let sub = sim.sample(Tick(5040))
  doAssert approxEq(sub.position(p).x,0.21'f32)
  doAssert sim.sample(Tick(-100)).position(p) == localPoint(0,2,0)
  rejects: discard sim.sample(Tick(high(int64)))
  echo "PASS free flight matches discrete gravity, immutable build and invalid inputs"

block:
  var s: System
  let p = s.particle(localPoint(0,0,0))
  let q = s.particle(localPoint(2,0,0),mass=3)
  s.connect(p,q,restLength=metres(1))
  let f = s.simulate(free).sample(Tick(480))
  doAssert approxEq(f.position(p).x,0.75'f32)
  doAssert approxEq(f.position(q).x,1.75'f32)
  var loose: System
  let a = loose.particle(localPoint(0,0,0))
  let b = loose.particle(localPoint(0.5,0,0),velocity=localOffset(1,0,0))
  loose.pin(a)
  loose.limitSpan(a,b,metres(1))
  let sim = loose.simulate(free)
  doAssert approxEq(sim.sample(Tick(480)).position(b).x,0.51'f32)
  doAssert approxEq(sim.sample(Tick(48000)).position(b).x,1'f32)
  var soft: System
  let fixed = soft.particle(localPoint(0,0,0))
  let head = soft.particle(localPoint(2,0,0))
  soft.pin(fixed)
  soft.connect(fixed,head,compliance=0.0001,restLength=metres(1))
  # alpha/h² = 1. Accumulating lambda leaves a half-metre residual after 10 iterations.
  doAssert approxEq(soft.simulate(free).sample(Tick(480)).position(head).x,1.5'f32)
  echo "PASS mass-weighted constraints, XPBD compliance and slack tethers"

block:
  var s: System
  let p = s.particle(localPoint(-2,0,0),velocity=localOffset(400,0,0))
  s.sphereCollider(localPoint(0,0,0),metres(0.5))
  let sim = s.simulate(free)
  doAssert approxEq(sim.sample(Tick(480)).position(p).x,-0.5'f32)
  var moving: System
  let q = moving.particle(localPoint(0,0,0))
  moving.sphereCollider(func(t:Tick):Point[Local] = localPoint(-2+float32(t)/120,0,0),metres(0.5))
  let dragged = moving.simulate(free).sample(Tick(480))
  doAssert approxEq(dragged.position(q).x,2.5'f32)
  var floor: System
  let ball = floor.particle(localPoint(0,0.01,0),velocity=localOffset(4,-8,0))
  floor.ground(localPoint(0,0,0),friction=0.5)
  let landed = floor.simulate(free).sample(Tick(480))
  doAssert approxEq(landed.position(ball).y,0'f32)
  doAssert approxEq(landed.velocities[0].rawVec3,vec3(2,0,0))
  echo "PASS swept moving and stationary spheres, ground contact and friction"

func flat(u,v:float32): Point[Local] = localPoint(u,v,0)
func drive(t: Tick): Point[Local] =
  localPoint(0,1,0.12*sin(t.float32/1850))
func wind(p: Point[Local], t: Tick): Direction[Local] =
  localOffset(0,0,1.2+sin(t.float32/870+p.x))

block:
  var model: System
  let other = model.particle(localPoint(-1,1,0))
  func posed(u,v:float32): Point[Local] = localPoint(u*1.2,v*0.9,2)
  func velocity(u,v:float32): Direction[Local] = localOffset(v,-u,1)
  func broken(u,v:float32): Direction[Local] = localOffset(0,0,NaN)
  func collapsed(u,v:float32): Point[Local] = localPoint(u,0,2)
  rejects: discard model.cloth(4,2,flat,initial=collapsed)
  rejects: discard model.cloth(4,2,flat,initial=posed,drift=broken)
  doAssert model.count==1 and model.constraintCount==0
  let sheet = model.cloth(4,2,flat,initial=posed,drift=velocity)
  let sim = model.simulate(free,start=Tick(100))
  let initial = sim.sample(Tick(100))
  doAssert initial.position(other)==localPoint(-1,1,0)
  let id = sheet.node(1,1)
  doAssert initial.position(id)==posed(0.25,0.5)
  doAssert initial.velocities[int(id)]==velocity(0.25,0.5)
  let diag = sim.diagnose(initial)
  doAssert diag.triangles==16
  doAssert approxEq(diag.stretchByKind[structural],0.2'f32)
  doAssert approxEq(diag.compressionByKind[structural],0.1'f32)
  doAssert sim.diagnose(sim.sample(Tick(580))).stretchByKind[structural]<0.2
  doAssert identical(initial,sim.sample(Tick(100)))
  echo "PASS moving cloth pose, independent rest lengths and rollback"

block:
  var system: System
  rejects: discard system.cloth(2,2,proc(u,v:float32):Point[Local] = localPoint(0,0,0))
  doAssert system.count == 0 and system.constraintCount == 0
  let base = patch(5,4,flat)
  let skin = system.fabric(base)
  let original = base.vertices[0]
  base.vertices[0] = localPoint(0,0,4)
  system.pin(skin.node(0))
  system.airflow(wind)
  var cfg = free
  cfg.airDensity = 1.225
  let sim = system.simulate(cfg)
  let f = sim.sample(Tick(2400))
  let m = skin.meshAt(f)
  m.validate()
  doAssert m.triangles == base.triangles and m.uv == base.uv
  doAssert m.vertices[0] == original and m.vertices[^1].z > 0
  let before = system.count
  base.triangles.add base.triangles[0]
  rejects: discard system.fabric(base)
  doAssert system.count == before
  echo "PASS arbitrary indexed fabric, airflow, UV preservation and rollback"

var rig: System
let sheet = rig.cloth(9,6,flat)
let rope = rig.strand(8,proc(v:float32):Point[Local] = localPoint(1,-0.05-v,0))
rig.pin(sheet.node(0,6),drive)
rig.pin(sheet.node(9,6))
rig.connect(sheet.node(9,0),rope.node(0))
rig.airflow(wind)
rig.ground(localPoint(0,-1.15,0))
rig.sphereCollider(localPoint(0.4,0.3,-0.22),metres(0.2))
let cfg = settings(stepTicks=200,iterations=8,checkpointSteps=10,maxCheckpoints=4)
let sim = rig.simulate(cfg)
let times = [0,1050,2000,5407,6100,8900,11751,14776,16756,18000]
var baseline: seq[ParticleFrame]
for t in times:
  let f = sim.sample(Tick(t))
  doAssert f.position(sheet.node(0,6)) == drive(Tick(t))
  doAssert sim.diagnose(f).maxPinError == 0
  sheet.meshAt(f).validate()
  doAssert approxEq(sheet.pointAt(f,1,0),f.position(sheet.node(9,0)))
  let cord = rope.curveAt(f)
  doAssert approxEq(cord(0), f.position(rope.node(0)))
  doAssert approxEq(cord(1), f.position(rope.node(8)))
  sweep(cord,0.009,16,6).validate()
  baseline.add f
for i in [8,1,7,3,6,0,9,2,4,5]:
  var f = sim.sample(Tick(times[i]))
  doAssert identical(f,baseline[i])
  f.positions[0] = localPoint(999,0,0)
  doAssert identical(sim.sample(Tick(times[i])),baseline[i])
doAssert sim.stats.checkpoints == 4 and sim.stats.restores > 0
sim.rewind()
doAssert identical(sim.sample(Tick(times[^1])),baseline[^1])
echo "PASS out-of-order seeks, detached snapshots, exact substep pins and replay"

let dir = createTempDir("dynamics-","-cache")
try:
  let first = rig.simulate(cfg)
  first.enableCache(dir,"revision-1")
  doAssert identical(first.sample(Tick(times[^1])),baseline[^1])
  doAssert first.stats.diskWrites == 9
  let warm = rig.simulate(cfg)
  warm.enableCache(dir,"revision-1")
  doAssert identical(warm.sample(Tick(times[8])),baseline[8])
  doAssert warm.stats.diskHits == 1 and warm.stats.steps == 4
  let changed = rig.simulate(cfg)
  changed.enableCache(dir,"revision-2")
  discard changed.sample(Tick(2000))
  doAssert changed.stats.diskHits == 0
  var modified = cfg
  inc modified.iterations
  let edited = rig.simulate(modified)
  edited.enableCache(dir,"revision-1")
  discard edited.sample(Tick(2000))
  doAssert edited.stats.diskHits == 0
  for filename in walkDirRec(dir):
    if filename.endsWith(".cgbake"): writeFile(filename,"damaged")
  let repair = rig.simulate(cfg)
  repair.enableCache(dir,"revision-1")
  doAssert identical(repair.sample(Tick(times[^1])),baseline[^1])
  doAssert repair.stats.corruptions > 0 and repair.stats.diskWrites == 9
  echo "PASS disk seek, invalidation on motion or solver changes, corruption recovery"
finally:
  removeDir(dir)
