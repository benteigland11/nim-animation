import sculpt/[procession,contacts]
from ../../examples/outskirts/lunge_check import sectionAt
from ../../examples/outskirts/layer_check import skinGap
import ../../examples/outskirts/[actions,principals,passage]

template rejects(body:untyped) =
  block:
    var caught=false
    try:body
    except ValueError:caught=true
    doAssert caught

let feet=[vec3(-0.11,0,0),vec3(0.11,0,0)]
rejects:discard soleMark(feet[0],feet[1],1.2)
rejects:discard styles[edrinVale].plantedBeat([feet[0],vec3(0.1,0.06,0)],Stance())
rejects:discard styles[edrinVale].plantedBeat([feet[0],vec3(2,0,0)],Stance())
rejects:discard styles[edrinVale].plantedBeat(feet,Stance(),leftLoad=1.3)

proc check(who:Player) =
  let style=styles[who]
  var previous=blocking(who,Tick(0))
  var low=previous.gait.pelvis[1]
  var high=low
  var clearance,drift,error:float32
  var contacts:array[2,int]
  func path(t:Tick):WalkPose=blocking(who,t).gait
  let take=legPerformance(path,Tick(-14400),Tick(frames*2000))
  for sample in 0..frames*10:
    let t=Tick(sample*200)
    let b=blocking(who,t)
    let tissue=take.sampleLegs(t)
    low=min(low,b.gait.pelvis[1])
    high=max(high,b.gait.pelvis[1])
    doAssert abs(b.gait.legs[0].support+b.gait.legs[1].support-1)<1e-6
    for i,leg in b.gait.legs:
      let last=previous.gait.legs[i]
      error=max(error,max(abs(length(leg.hip-leg.knee)-style.thigh),
                           abs(length(leg.knee-leg.ankle)-style.shin)))
      if not leg.planted:doAssert leg.support==0
      if leg.planted and not last.planted:inc contacts[i]
      for z in [-heelReach,toeReach]:
        let p=localPoint(0,-ankleHeight,z)
        let sole=apply(b.placement*leg.footMount(i==1),p)
        doAssert sole.y >= -1e-6
        clearance=max(clearance,sole.y)
        if leg.planted:
          doAssert abs(sole.y)<1e-6
          if last.planted:
            let before=apply(previous.placement*last.footMount(i==1),p)
            drift=max(drift,length(sole.rawVec3-before.rawVec3))
      for zone in LegRegion:
        let stats=tissue.legStats(i==1,zone)
        doAssert stats.minRatio>0.8 and stats.maxRatio<1.2
        doAssert abs(stats.totalRatio-1)<0.02
    previous=b
  doAssert error<1e-6 and drift<1e-6
  case who
  of edrinVale:doAssert high-low>0.18 and contacts==[0,0]
  of corinDace:
    doAssert contacts==[1,1] and clearance>0.05
    doAssert blocking(who,Tick(100000)).greeting[0]==1
  of avenSolt:doAssert contacts==[2,0] and clearance>0.10
  echo "PASS ",who," landings ",contacts," max slip ",drift," m, bone error ",error,
    " m, pelvis range ",high-low," m"

for who in Player:check(who)

# Evaluate actual sections on the way down and up. A low point can be
# several frames away from maximum knee flexion or shoulder travel.
let rig=rehearsal(avenSolt)
let rest=rig.sectionAt(0)
for n in [0,30,35,39,45,51,57,63,68,76,95]:
  let s=rig.sectionAt(n)
  doAssert s.quad/rest.quad in 0.94'f32..1.06'f32, $n & " " & $s
  doAssert s.trouser-s.quad in 0.01'f32..0.026'f32
  doAssert s.shoulder in 0.040'f32..0.095'f32, $n & " " & $s
  doAssert s.sockRadius in 0.025'f32..0.043'f32
  let t=Tick(n*2000)
  let body=lowerBody(rig.beatAt(t),rig.sampleDrape(t),rig.tissue.sampleLegs(t))
  let clearance=skinGap(body.surface,body.trouserShell)
  doAssert clearance.distance>0, $n & " " & $clearance
echo "PASS lunge sections, shoulder, ankle and trouser clearance"

# Compare the visible upper thigh, where the femur turns into the
# pelvis. The internal tetrahedra alone cannot detect a pinched join.
static:
  const fit=TorsoGrade().fitHips(238,596)
  doAssert fit==TorsoGrade().withHips(hipFit(238,596))
  doAssert not compiles(TorsoGrade().fitHips(12,596))
  doAssert not compiles(TorsoGrade().fitHips(238,20))
rejects:discard hipFit(240,1200)
rejects:discard LowerBody().thighSection(false,100)

var reference:array[2,array[11,float32]]
var prior:array[2,array[11,float32]]
var worst,volumeDrift:float32
for n in 0..<frames:
  let t=Tick(n*2000)
  let d=rig.sampleDrape(t)
  doAssert d.abdomen.minRatio>0.8 and d.abdomen.maxRatio<1.2
  doAssert abs(d.abdomen.totalRatio-1)<0.01
  if n in 45..52:
    var art:Sculpture
    art.addWalker(avenSolt,t,rig)
    doAssert art.surfaceGap("/avenSolt/coat","/avenSolt/trouser0").toFloat32>0.003
  let body=lowerBody(rig.beatAt(t),d,rig.tissue.sampleLegs(t))
  if n==0:
    doAssert abs(d.seatDepth-0.238)<1e-6 and abs(d.thighGirth-0.596)<1e-6
    rejects:discard body.thighSection(false,0)
    rejects:discard body.thighSection(true,500)
  for side in 0..1:
    var volume,restVolume:float32
    for j in 0..10:
      let s=body.thighSection(side==1,float32(100+j*10))
      doAssert s.widthMm in 140'f32..180'f32 and s.depthMm in 185'f32..240'f32
      if n==0:
        reference[side][j]=s.areaCm2
        doAssert abs(s.girthMm-d.thighGirth*1000)<18
      else:
        doAssert abs(s.areaCm2/prior[side][j]-1)<0.03
      prior[side][j]=s.areaCm2
      worst=max(worst,abs(s.areaCm2/reference[side][j]-1))
      let weight=if j in [0,10]:0.5'f32 else:1'f32
      volume+=weight*s.areaCm2
      restVolume+=weight*reference[side][j]
    volumeDrift=max(volumeDrift,abs(volume/restVolume-1))
doAssert worst<0.055 and volumeDrift<0.025
echo "PASS visible proximal thigh area drift ",worst," band volume drift ",volumeDrift
