## Distinguish an impulse arriving from the skin from the old cheek drive.
import sculpt/cheeks
import ../../examples/outskirts/cheek_study

const
  surfaceOnly=cheekMaterial(liftMm=0)
  passive=cheekMaterial(liftMm=0,skinDrive=0)
  free=cheekMaterial(liftMm=0,skinMassGrams=0)
static:
  doAssert feedForwardCheeks==cheekMaterial(skinMassGrams=0)
  doAssert not compiles(block:
    const invalid=cheekMaterial(skinMassGrams= -1)
    discard invalid)
for x in [NaN.float32,Inf.float32,-1'f32,6'f32]:
  try:
    discard cheekMaterial(skinMassGrams=x)
    doAssert false
  except ValueError:discard
  try:
    discard cheekMaterial(skinDrive=x)
    doAssert false
  except ValueError:discard

type Load=enum corner,lid,alar
proc probe(actor:CastFace,who:int,load:Load,side:int) =
  func pose(t:Tick):ActingPose =
    # Freeze the entire head and suppress deep traction independently.
    result=attention(actor.role,Tick(0))
    if int64(t) in 2000'i64..16000'i64:
      case load
      of corner:result.body.cornerPull[side]=1
      of lid:result.body.face[[narrowR,narrowL][side]]=0.8
      of alar:result.body.face[[wrinkleR,wrinkleL][side]]=0.8
  let live=actor.bakeCheeks(pose,Tick(0),Tick(30000),surfaceOnly)
  let held=live.cheekStats(Tick(15000))
  let value=held[side]
  doAssert value.travelMm > [0.18'f32,0.055,0.025][ord(load)]
  doAssert value.centreMm[1]>0.01 and held[1-side].travelMm<0.001
  doAssert live.cheekStats(Tick(30000))[side].travelMm<0.002
  doAssert live.cheekStats(Tick(15000))==held
  for control in [passive,free]:
    let off=actor.bakeCheeks(pose,Tick(0),Tick(16000),control)
    doAssert off.cheekStats(Tick(15000))[side].travelMm<0.001
  echo "PASS ",names[who]," ",load," side ",side," pad travel mm ",value.travelMm

proc verify(actor:CastFace,who:int) =
  let live=actor.performance
  let prior=actor.performance(feedForwardCheeks)
  let stopped=live.cheekStats(Tick(24000))
  let baseline=prior.cheekStats(Tick(24000))
  for side,q in stopped:
    doAssert q.centreMm[0] < -0.3 and q.centreMm[0]>baseline[side].centreMm[0]+0.15
    doAssert live.cheekStats(Tick(14000))[side].centreMm[0]>0.3
    doAssert live.cheekStats(Tick(60000))[side].centreMm[1]>0.45
    doAssert live.cheekStats(Tick(118000))[side].travelMm<0.01
  var drift:float32
  for i in -10..600:
    for r in live.cheekStats(Tick(i*200)):
      doAssert r.minRatio>0.94 and r.maxRatio<1.06 and r.travelMm<3.5
      drift=max(drift,abs(r.totalRatio-1))
  doAssert drift<0.002
  let replay=actor.performance
  for t in [Tick(60017),Tick(24517),Tick(0)]:
    doAssert replay.cheekStats(t)==live.cheekStats(t)
  echo "PASS ",names[who]," turn, smile, volume and deterministic replay. Maximum drift ",drift
  for load in Load:
    for side in 0..1:actor.probe(who,load,side)

for who,actor in players:actor.verify(who)
