## One free performance per fitted actor. Clothing consumes its tracks later.
import std/[macros,math]
import ./skeletaldynamics
export skeletaldynamics

type
  JointId* {.pure.}=enum
    pelvis, lumbar, ribs, neck,
    clavicleR, bladeR, shoulderR, elbowR, wristR,
    clavicleL, bladeL, shoulderL, elbowL, wristL,
    hipR, kneeR, ankleR, hipL, kneeL, ankleL
  JointTree* = array[JointId,JointId]
  HumanRig* = object
    parents:JointTree
    plan:AnatomyPlan
    motors:MotorScore
  BodyResponse* = proc(t:Tick,beat:WalkBeat):TorsoPose {.closure,noSideEffect.}
  HumanTake* = ref object
    rig:HumanRig
    style*:WalkStyle
    build*:TorsoBuild
    last*:Tick
    motion*:MotionIntent
    torso*:TorsoTrack
    skeleton*:SkeletalTake
    body*:BodyTake
    legs*:LegTake
  HumanSample* = object
    beat*:WalkBeat
    bones*:TrunkBones
    joints*:array[JointId,Vec3]
    offsets*:array[JointId,Vec3]
    hands*:HandAnchors

func jointParent*(rig:HumanRig,id:JointId):JointId=rig.parents[id]

func checkedHuman*(parents:JointTree,plan:AnatomyPlan,score:MotorScore):HumanRig =
  ## Fixed anatomical vocabulary. Explicit dependencies prevent cyclic,
  ## crossed or disconnected chains even in the plain-proc path.
  for j,p in parents:
    let expected=case j
      of JointId.pelvis,JointId.hipR,JointId.hipL:JointId.pelvis
      of JointId.clavicleR,JointId.clavicleL:JointId.ribs
      else:pred(j)
    if p!=expected:raise newException(ValueError,"Invalid parent for " & $j)
  for id,m in score:
    if m.limit!=plan.limits[axisJoint[id.ord]]:
      raise newException(ValueError,"Motor and anatomy ranges differ for " & $id)
  HumanRig(parents:parents,plan:plan.finishPlan,motors:score.checkedScore)

macro humanRig*(plan,score:typed,body:untyped):untyped =
  ## Axial chain first. Paired chains share their first (midline) attachment.
  var tree:JointTree
  var seen:set[JointId]
  for line in body:
    if line.kind notin {nnkCall,nnkCommand} or line.len<3 or
        not (line[0].eqIdent("axial") or line[0].eqIdent("paired")):
      error("Expected axial or paired followed by a chain of joints",line)
    let pair=line[0].eqIdent("paired")
    for side in 0..ord(pair):
      var previous=JointId.pelvis
      for i in 1..<line.len:
        let token=line[i]
        token.expectKind nnkIdent
        let name=token.strVal & (if not pair or i==1:"" elif side==0:"R" else:"L")
        var found=false
        for j in JointId:
          if name != $j:continue
          found=true
          if pair and i==1:
            if j notin seen:error("Declare the axial attachment first",token)
          else:
            if j in seen:error("Joint appears in two chains: " & name,token)
            tree[j]=previous
            seen.incl(j)
          previous=j
        if not found:error("Unknown joint: " & name,token)
  for j in JointId:
    if j notin seen:error("Missing joint: " & $j,body)
  result=newCall(bindSym"checkedHuman",newLit(tree),plan,score)
  result.copyLineInfo(body)
  when defined(showHumanRig):echo result.repr

const fittedHuman* = humanRig(humanFrame,castMotors):
  axial pelvis, lumbar, ribs, neck
  paired ribs, clavicle, blade, shoulder, elbow, wrist
  paired pelvis, hip, knee, ankle

func fittedRig*(plan:AnatomyPlan,score:MotorScore):HumanRig =
  checkedHuman(fittedHuman.parents,plan,score)

proc bakeHuman*(rig:HumanRig,style:WalkStyle,build:TorsoBuild,intent:MotionIntent,
                response:BodyResponse,last:Tick,settings=DriveSettings(),drive=1'f32,
                pinMotion=false):HumanTake =
  ## For a contact-constrained performance, keep the fitted IK and apply
  ## the motors only to tissue recruitment. Free dynamics remain the default.
  if intent==nil or response==nil or int64(last)<=0 or build==TorsoBuild.byCut:
    raise newException(ValueError,"Expected a fitted actor, positive duration and performance")
  result=HumanTake(rig:rig,build:build,style:style,last:last,motion:intent)
  var trunk:RecruitmentTrack
  var upper:ArmRecruitment
  var lower:LegRecruitment
  if settings.mass>0:
    let take=driveSkeleton(style,build,intent,last,settings,rig.motors)
    result.skeleton=take
    if not pinMotion:
      result.motion=func(t:Tick):WalkBeat=take.drivenBeat(t)
    trunk=take.trunkDrive
    upper=take.armRecruitment
    lower=take.legDrive
  let motion=result.motion
  func torso(t:Tick):TorsoPose =
    let beat=motion(t)
    result=response(t,beat)
    result.stance=beat.stance
    for i,leg in beat.gait.legs:result.thighLift[i]=unit(leg.knee-leg.hip)[2]
  func legs(t:Tick):WalkPose=motion(t).gait
  result.torso=torso
  result.legs=bakeLegs(legs,Tick(-14400),last,style.fittedLegs,lower)
  result.body=bakeBody(build,style.grade,torso,last,rig.plan,drive,trunk,upper)

func sampleHuman*(take:HumanTake,t:Tick):HumanSample =
  if int64(t) notin 0'i64..int64(take.last):raise newException(ValueError,"Outside actor take")
  result.beat=take.motion(t)
  result.bones=take.body.bonesAt(t)
  let b=result.bones
  result.joints[JointId.pelvis]=result.beat.gait.pelvis
  result.joints[JointId.lumbar]=b.spine[1]
  result.joints[JointId.ribs]=b.spine[4]
  result.joints[JointId.neck]=b.spine[5]
  for i,leg in result.beat.gait.legs:
    let shoulder=if i==0:JointId.clavicleR else:JointId.clavicleL
    let hip=if i==0:JointId.hipR else:JointId.hipL
    for k,x in [b.clavicles[i],b.blades[i],b.arm[i][0],b.arm[i][1],b.arm[i][2]]:
      result.joints[JointId(ord(shoulder)+k)]=x
    for k,x in [leg.hip,leg.knee,leg.ankle]:
      result.joints[JointId(ord(hip)+k)]=x
  for id,parent in take.rig.parents:
    result.offsets[id]=result.joints[id]-result.joints[parent]
  result.hands=take.body.handAnchors(b)
