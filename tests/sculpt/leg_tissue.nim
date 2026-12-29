import sculpt/procession
import ../../examples/outskirts/[principals,passage]

func still(t:Tick):WalkPose=steps(edrinVale,Tick(0)).gait

static:
  doAssert not compiles(block:
    const bad=legMaterial(driveMm=11)
    discard bad)
  doAssert not compiles(legPerformance(still,Tick(0),Tick(-1)))

func shifted(x:float32):WalkPose =
  result=still(Tick(0))
  let delta=vec3(x,0,0)
  result.pelvis=result.pelvis+delta
  for leg in result.legs.mitems:
    leg.hip=leg.hip+delta
    leg.knee=leg.knee+delta
    leg.ankle=leg.ankle+delta

func glide(t:Tick):WalkPose=shifted(int64(t).float32/96000)
func stop(t:Tick):WalkPose=shifted(0.04*ease(0.08,0.2,int64(t).float32/48000))

const passive=legMaterial(driveMm=0)
let linear=legPerformance(glide,Tick(0),Tick(12000),passive)
let pulse=legPerformance(stop,Tick(0),Tick(28801),passive)
let loaded=legPerformance(still,Tick(0),Tick(12000))
for zone in LegRegion:
  let lag=pulse.sampleLegs(Tick(9600)).legStats(false,zone).travelMm
  let settled=pulse.sampleLegs(Tick(28801)).legStats(false,zone).travelMm
  echo zone," residual at stop ",lag," mm, settled ",settled," mm"
  doAssert lag>0.05 and settled<0.01
  doAssert loaded.sampleLegs(Tick(12000)).legStats(false,zone).travelMm>0.1
  doAssert loaded.sampleLegs(Tick(12000)).legStats(true,zone).travelMm<0.01
  for n in 0..60:
    doAssert linear.sampleLegs(Tick(200*n)).legStats(false,zone).travelMm<0.01
let stance=loaded.sampleLegs(Tick(12000))
doAssert stance.muscleLoad(true)==default(MuscleLoad)
doAssert stance.muscleLoad(false)[quadriceps]>stance.muscleLoad(false)[hamstrings]
doAssert length(stance.tissueShift(false,thighPad,0,0.5))>
  length(stance.tissueShift(false,thighPad,0.5,0.5))
let mid=pulse.sampleLegs(Tick(9700))
func probe(s:LegSample):Vec3=s.tissueShift(false,calfPad,0.19,0.63)
doAssert length(mid.probe-(pulse.sampleLegs(Tick(9600)).probe+
  pulse.sampleLegs(Tick(9800)).probe)*0.5)<1e-8
doAssert mid.tissueShift(true,thighPad,0,0.5)==mid.tissueShift(true,thighPad,1,0.5)
for v in [0'f32,1]:
  doAssert length(mid.tissueShift(true,thighPad,0.1,v))<1e-7
doAssert mid==pulse.sampleLegs(Tick(9700))
for outside in [-1,28802]:
  try:
    discard pulse.sampleLegs(Tick(outside))
    doAssert false
  except ValueError:discard

proc check(who:Player) =
  func gait(t:Tick):WalkPose=steps(who,t).gait
  let take=legPerformance(gait,Tick(-14400),Tick(frames*2000))
  var low=1'f32
  var high,drift:float32
  var maxLoad:MuscleLoad
  var peaks:array[LegRegion,float32]
  for n in -72..frames*10:
    let sample=take.sampleLegs(Tick(n*200))
    for left in [false,true]:
      let load=sample.muscleLoad(left)
      for group,value in load:
        doAssert value in 0'f32..1'f32
        maxLoad[group]=max(maxLoad[group],value)
      if n<frames*10:
        let upcoming=take.sampleLegs(Tick(n*200+200)).muscleLoad(left)
        let half=take.sampleLegs(Tick(n*200+100)).muscleLoad(left)
        for group in MuscleGroup:
          doAssert abs(half[group]-(load[group]+upcoming[group])*0.5)<1e-6
      for zone in LegRegion:
        let s=sample.legStats(left,zone)
        doAssert s.minRatio>=0.8 and s.maxRatio<=1.2
        doAssert abs(1-s.totalRatio)<0.02 and s.travelMm in 0'f32..20'f32
        low=min(low,s.minRatio)
        high=max(high,s.maxRatio)
        drift=max(drift,abs(1-s.totalRatio))
        peaks[zone]=max(peaks[zone],s.travelMm)
  for load in maxLoad:doAssert load>0.3
  for peak in peaks:doAssert peak>0.5
  echo "PASS ",who," cell ratios ",low,"..",high," drift ",drift," peak mm ",peaks

for who in Player:check(who)

# Mirror in the leg frame, including the oblique path of each head.
const quietInner=naturalLegs.muscleDrive(vastusMedialis,0'f32)
static:
  doAssert quietInner==withStrength(naturalLegs,vastusMedialis,0)
  doAssert not compiles(naturalLegs.muscleDrive(soleus,2'f32))
for zone in LegRegion:
  for j in 0..20:
    for i in 0..24:
      let v=j.float32/20
      let u=i.float32/24
      let mm=muscleDepth(zone,true,u,v)
      doAssert abs(mm-muscleDepth(zone,false,1-u,v))<1e-7
      if j in [0,20]:doAssert mm==0
doAssert muscleDepth(thighPad,true,0.89,0.19)>muscleDepth(thighPad,true,0.89,0.50)
doAssert muscleDepth(thighPad,true,0.17,0.40)>muscleDepth(thighPad,true,0.17,0.19)

# Silence only the lower inside quad. Free tissue should respond most
# strongly next to that head. Other solids keep identical trajectories.
let muted=legPerformance(still,Tick(0),Tick(12000),quietInner).sampleLegs(Tick(12000))
doAssert muted.headLoad(false)[vastusMedialis]==0
doAssert stance.headLoad(false)[vastusMedialis]>0
doAssert muted.headLoad(false)[rectusFemoris]==stance.headLoad(false)[rectusFemoris]
proc delta(u:float32):float32 =
  length(stance.tissueShift(false,thighPad,u,1'f32/6)-
    muted.tissueShift(false,thighPad,u,1'f32/6))
echo "Inner quad influence mm ",delta(0.125)*1000," opposite ",delta(0.625)*1000
doAssert delta(0.125)>0.0002 and delta(0.125)>2*delta(0.625)
for zone in [seatPad,calfPad]:
  doAssert muted.legStats(false,zone)==stance.legStats(false,zone)
doAssert muted.legStats(true,thighPad)==stance.legStats(true,thighPad)
doAssert loaded.sampleLegs(Tick(200)).headLoad(false)[rectusFemoris] <
  loaded.sampleLegs(Tick(1200)).headLoad(false)[rectusFemoris]
for h in MuscleHead:
  let low=loaded.sampleLegs(Tick(200)).headLoad(false)[h]
  let high=loaded.sampleLegs(Tick(400)).headLoad(false)[h]
  doAssert abs(loaded.sampleLegs(Tick(300)).headLoad(false)[h]-0.5*(low+high))<1e-6
echo "PASS regional recruitment, mirror symmetry, selective drive and subframe replay"

let mutedAdductor=legPerformance(still,Tick(0),Tick(12000),
  naturalLegs.muscleDrive(adductorMagnus,0'f32)).sampleLegs(Tick(12000))
doAssert stance.headLoad(false)[adductorMagnus]>0
doAssert mutedAdductor.headLoad(false)[adductorMagnus]==0
doAssert mutedAdductor.headLoad(false)[adductorLongus]==stance.headLoad(false)[adductorLongus]
doAssert length(stance.tissueShift(false,thighPad,0.34,0.66)-
  mutedAdductor.tissueShift(false,thighPad,0.34,0.66))>0.0001
doAssert styles[avenSolt].fittedLegs!=styles[edrinVale].fittedLegs
echo "PASS medial thigh drive and actor-specific rest solids"
