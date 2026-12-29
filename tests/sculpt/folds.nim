## Opposite cloth panels must retain their ordering and transfer tangential motion.
import std/[os,tempfiles]
import sculpt/dynamics

func table(u,v:float32):Point[Local]=localPoint(u-0.5,0,v-0.5)
func flap(u,v:float32):Point[Local]=localPoint(0.12*u-0.061,0.02,0.12*v-0.053)
func glide(a:Point[Local]):PathFn =
  result=func(t:Tick):Point[Local]=a+localOffset(0.15*int64(t).float32/48000,0,0)

proc samplePair(gap,drag:float32):Simulation =
  var model:System
  let floor=model.cloth(1,1,table)
  for i in 0..1:
    for j in 0..1:
      model.pin(floor.node(i,j),glide(table(i.float32,j.float32)))
  discard model.cloth(2,2,flap,mass=0.001)
  if gap>0:model.selfContact(metres(gap),drag)
  model.simulate(settings(100,14,checkpointSteps=10,maxCheckpoints=5))

let reference=samplePair(0,0).sample(Tick(9600))
doAssert reference.positions[4].y < -0.1
let dry=samplePair(0.003,0)
let wet=samplePair(0.003,0.45)
var contacts:int
var slip,low:float32
low=1
for i in 0..192:
  let f=wet.sample(Tick(i*50))
  for k in 4..<f.positions.len:low=min(low,f.positions[k].y)
  for h in wet.foldContacts(f,metres(0.0032)):
    doAssert h.first<h.second and h.gap>=0.0028 and isFinite(h.point)
    inc contacts
    slip=max(slip,h.slide)
  doAssert wet.diagnose(f).maxPinError==0
let last=wet.sample(Tick(9600))
doAssert low>0.0028 and contacts>0 and slip>0
doAssert last.positions[4].x>dry.sample(Tick(9600)).positions[4].x+0.002
discard wet.sample(Tick(53))
doAssert wet.sample(Tick(9600)).positions==last.positions
echo "PASS sliding, gravity, pins, midpoint contact, replay. Min height ",low," m"

template rejects(body:untyped) =
  block:
    var failed=false
    try:body
    except ValueError:failed=true
    doAssert failed
var bad:System
rejects:bad.selfContact(metres(0))
rejects:bad.selfContact(metres(0.01),NaN.float32)
discard bad.cloth(1,1,table)
discard bad.cloth(1,1,table)
bad.selfContact(metres(0.002))
rejects:discard bad.simulate()
rejects:discard wet.foldContacts(last,metres(-0.1))

let dir=createTempDir("cloth-fold-","-replay")
try:
  let a=samplePair(0.003,0.45)
  a.enableCache(dir,"floor.v1")
  discard a.sample(Tick(9600))
  for cfg in [(0.003'f32,0.45'f32),(0.003'f32,0.35'f32),(0.004'f32,0.45'f32)]:
    let b=samplePair(cfg[0],cfg[1])
    b.enableCache(dir,"floor.v1")
    let f=b.sample(Tick(9600))
    let same=cfg==(0.003'f32,0.45'f32)
    doAssert (b.stats.diskHits>0)==same
    if same:doAssert f.positions==last.positions
finally:removeDir(dir)
echo "PASS invalid inputs and invalidation on thickness or friction changes"
