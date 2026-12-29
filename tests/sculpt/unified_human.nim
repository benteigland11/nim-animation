import std/math
import sculpt/[bodyaction,anatomyview]
import ../../examples/outskirts/[principals,passage,unified_study]
from ../../examples/outskirts/ensemble import builds

static:
  doAssert not compiles(block:
    const missing=humanRig(humanFrame,castMotors):
      axial pelvis, lumbar, ribs, neck
      paired ribs, clavicle, blade, shoulder, elbow
      paired pelvis, hip, knee, ankle)
  doAssert not compiles(block:
    const duplicate=humanRig(humanFrame,castMotors):
      axial pelvis, lumbar, ribs, neck, pelvis
      paired ribs, clavicle, blade, shoulder, elbow, wrist
      paired pelvis, hip, knee, ankle)
  doAssert not compiles(block:
    const crossed=humanRig(humanFrame,castMotors):
      axial pelvis, lumbar, ribs, neck
      paired neck, clavicle, blade, shoulder, elbow, wrist
      paired pelvis, hip, knee, ankle)
  doAssert not compiles(block:
    const bad=performBody(true):
      reach 3..20,vec3(0,-0.15,0.85)
      reach 20..24,vec3(0,-0.15,0.85))
  doAssert not compiles(block:
    const bad=performBody(true):
      plant vec3(-0.12,0,0),vec3(0.12,0,0)
      reach 0..10,vec3(0,0,0.8)
      grasp 9..15,5
      lift 15..20,vec3(0,0.1,0.7)
      turn 20..25,0.1
      hold 25..30
      lower 30..40
      release 40..45
      rest 45..50)
  doAssert not compiles(block:
    const bad=solveArmGoal(TorsoBuild.regular,TorsoGrade(),vec3(0,0,1.01)))
  doAssert int64(transfer.phaseEnd(grasping))==58000
  doAssert transfer.closureAt(Tick(0))==0 and transfer.closureAt(Tick(120000))==1

block:
  var wrong=castMotors
  wrong[AxisId.elbowL].limit=jointRange(0,140)
  var rejected=false
  try:discard fittedRig(humanFrame,wrong)
  except ValueError:rejected=true
  doAssert rejected

proc exercise(who:Player) =
  let style=styles[who]
  let build=builds[who]
  let links=build.armLengths(style.grade)
  for i in 0..1:
    for goal in [vec3(0.10,-0.54,0.79),vec3(0.10,0.36,0.67)]:
      var stance:Stance
      stance.arms[i]=build.solveArmGoal(style.grade,goal)
      let a=stance.armJoints(build,style.grade,i==1)
      let normed=(a[2]-a[0])*(1/(links[0]+links[1])).float32
      doAssert length(normed-vec3((2*i-1).float32*goal[0],goal[1],goal[2]))<1e-6
  let actor=rehearse(who)
  doAssert actor.wardrobe==nil and actor.pants==nil and actor.skeleton!=nil
  let free=actor.free
  let first=free.sampleHuman(Tick(0))
  let reference=free.sampleHuman(Tick(51053))
  var peak,volume:float64
  var topology:seq[array[3,int32]]
  for k in 0..studyLength*5:
    let t=Tick(k*400)
    let pose=free.sampleHuman(t)
    let motor=actor.skeleton.motorFrame(t)
    for joint,parentDelta in pose.offsets:
      let anchor=pose.joints[fittedHuman.jointParent(joint)]
      doAssert length(anchor+parentDelta-pose.joints[joint])<1e-6
    for i,a in pose.bones.arm:
      doAssert pose.hands.wrist[i]==a[2]
      for j in 0..1:doAssert abs(length(a[j+1]-a[j])-links[j])<1e-6
      let leg=pose.beat.gait.legs[i]
      doAssert length(leg.ankle-first.beat.gait.legs[i].ankle)<1e-6
      doAssert abs(length(leg.knee-leg.hip)-style.thigh)<1e-5
      doAssert abs(length(leg.knee-leg.ankle)-style.shin)<1e-5
      doAssert motor.normal[i]>=0
    peak=max(peak,abs(motor.axes[AxisId.elbowL].pulls.moment))
    let stats=actor.actor.bodySample(t).volume
    doAssert stats.minRatio>0.7 and stats.maxRatio<1.3
    volume=max(volume,abs(stats.totalRatio-1))
    if k in [0,145,300,455,599]:
      let role=castList[who].role
      let note=actor.actingAt(t)
      let neck=role.throatSections(note,pose.beat.stance.neckSeat)
      let head=role.perform(note.body.face,1,role.reactionMotion(note.body,note.crown))
      let mounted=head.studyHead(note.body.head,neck)
      mounted.validate()
      doAssert mounted.triangles==head.triangles and mounted.vertices!=head.vertices
      let skin=actor.actor.bodySurface(actor.tissue,t,pose.beat,throat=neck)
      skin.validate()
      if k==0:topology=skin.triangles
      doAssert skin.triangles==topology
  doAssert volume<0.02 and peak>0.1
  doAssert free.sampleHuman(Tick(51053)).joints==reference.joints
  for i,a in reference.bones.arm:
    for j in 0..1:doAssert abs(length(a[j+1]-a[j])-links[j])<1e-6
  echo who," replay, fixed feet, IK, topology. Peak elbow Nm ",peak,", volume drift ",volume

for who in Player:exercise(who)

proc compare() =
  let actor=rehearse(edrinVale)
  let probe=Tick(51053)
  proc skinAtProbe():Mesh =
    let pose=actor.free.sampleHuman(probe)
    actor.actor.bodySurface(actor.tissue,probe,pose.beat)
  let before=skinAtProbe()
  let knit=actor.dressed(streetClothes)
  let suit=actor.dressed()
  doAssert knit.free==suit.free and knit.wardrobe!=suit.wardrobe and knit.pants!=suit.pants
  var cuff,change,sleeveTravel:float32
  var previous,startSleeve:seq[Point[Local]]
  for n in [0,21,29,42,60,88,97,119]:
    let t=Tick(n*2000)
    let grip=carrySphere(transfer.closureAt(t))
    let unloaded=actor.free.sampleHuman(t)
    let a=knit.sampleDrape(t)
    let b=suit.sampleDrape(t)
    doAssert a.garment!=b.garment
    if n==0:
      previous=a.garment
      startSleeve=a.sleevePoints[1]
    for j,v in a.sleevePoints[1]:sleeveTravel=max(sleeveTravel,length((startSleeve[j]-v).rawVec3))
    for j,v in a.garment:change=max(change,length((previous[j]-v).rawVec3))
    var hands:array[2,array[2,Vec3]]
    for j,rig in [knit,suit]:
      let pose=rig.free.sampleHuman(t)
      doAssert pose.joints==unloaded.joints
      doAssert grip.sphereCenter(pose.hands)==grip.sphereCenter(unloaded.hands)
      var art:Sculpture
      art.dressWalker(root(),edrinVale,t,rig,grip=grip)
      var found=0
      for p in art.pieces:
        for i in 0..1:
          if string(p.id)!="/hand" & $i & "/flesh":continue
          inc found
          hands[j][i]=apply(p.toWorld,localPoint(0,0.06,0)).rawVec3
          let pivot=localPoint(0,-0.022,0)
          let wrist=apply(p.toWorld,pivot).rawVec3
          doAssert length(wrist-pose.hands.wrist[i])<1e-6
          let sleeve=apply((if j==0:a else:b).cuffMount(i==1),pivot).rawVec3
          cuff=max(cuff,length(sleeve-wrist))
      doAssert found==2
    doAssert hands[0]==hands[1]
  doAssert skinAtProbe().vertices==before.vertices
  echo "Two fittings, identical hands and prop. Peak cuff gap mm ",cuff*1000,", torso travel mm ",change*1000,", sleeve travel mm ",sleeveTravel*1000
  doAssert cuff<0.020 and change>0.01 and sleeveTravel>0.5

compare()
