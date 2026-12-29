## Finger actuation. The cast and collision chains use the same anatomical
## axes, stops, bind pose and three segments per digit.
import std/[math, macros]
import ./handrig, ./dynamics
export handrig

type
  Digit* = enum thumb, index, middle, ring, little
  FingerBend* = object
    root*,mid*,tip*:JointAngles
  BendPlan* = array[Digit,FingerBend]
  FingerAngles* = array[21,float32]
  FingerLoads* = array[21,HingeSample]
  FingerMotor* = object
    inertia*,stiffness*,damping*:float32
  FingerTuning* = array[5,FingerMotor] # flex 1..3, spread, opposition
  FingerTrack* = proc(t:Tick):array[5,float32] {.closure,noSideEffect.}
  DriveHand* = ref object
    rest:HumanHandPose
    skeleton:SkeletonPose
    travel:FingerAngles
    tuning:FingerTuning
    track:FingerTrack
    levels:int
  DrivenJoints* = object
    axes:array[21,HingeAxis]
    bones:array[15,SolvedBone]
    hand:DriveHand

const
  phalanges = ["thumbMeta","thumbProx","thumbDist","indexProx","indexMid","indexDist",
    "middleProx","middleMid","middleDist","ringProx","ringMid","ringDist",
    "pinkyProx","pinkyMid","pinkyDist"]
  # Effective inertias in kg m², gains in N m/rad and N m s/rad.
  defaultMotors* = [
    FingerMotor(inertia:0.000047,stiffness:1.32,damping:0.013),
    FingerMotor(inertia:0.000009,stiffness:0.56,damping:0.0038),
    FingerMotor(inertia:0.000002,stiffness:0.21,damping:0.0011),
    FingerMotor(inertia:0.00005,stiffness:1.65,damping:0.015),
    FingerMotor(inertia:0.000012,stiffness:0.62,damping:0.0045)]
  rad=PI.float32/180

func bendFinger*(root,mid,tip:float32,spread=0'f32,twist=0'f32):FingerBend =
  ## Final anatomical angles in degrees.
  FingerBend(root:joint(root,spread,twist),mid:joint(mid),tip:joint(tip))

macro fingerPlan*(body:untyped):untyped =
  ## Require exactly one target per digit. All values lower to bendFinger.
  var seen:set[Digit]
  result=nnkBracket.newTree()
  for i in Digit:result.add newEmptyNode()
  for line in body:
    if line.kind notin {nnkCall,nnkCommand} or line.len notin 4..6:
      error("Expected digit root, middle, tip [, spread [, twist]]",line)
    var found=false
    for d in Digit:
      if line[0].eqIdent($d):
        if d in seen:error("Repeated finger " & $d,line)
        if line.len==6 and d!=thumb:error("Only the thumb has opposition",line)
        seen.incl d
        found=true
        let call=newCall(bindSym"bendFinger")
        call.copyLineInfo(line)
        for j in 1..<line.len:call.add line[j]
        result[ord(d)]=call
    if not found:error("Unknown finger",line)
  if seen.card!=5:error("Specify thumb, index, middle, ring and little",body)
  result=newCall(bindSym"BendPlan",result)

macro blendDigits(p:var HumanHandPose,plan:BendPlan,weights:array[5,float32]):untyped =
  # Lower each named chain once. The same plan can drive hinges under
  # contact or blend from the current directed pose during free motion.
  result=newStmtList()
  for i,name in phalanges:
    let bone=ident(name)
    let digit=newLit(Digit(i div 3))
    let part=ident(["root","mid","tip"][i mod 3])
    let idx=newLit(i div 3)
    result.add quote do:
      block:
        let target=`plan`[`digit`].`part`
        let w=`weights`[`idx`]
        for field,x,y in fieldPairs(`p`.`bone`,target):
          x+=(y-x)*w

func followDigits*(pose:HumanHandPose,plan:BendPlan,weights:array[5,float32]):HumanHandPose =
  ## Per-digit blend in thumb to little finger order, including spread
  ## and thumb opposition. Resolve joint limits when solving the pose.
  for w in weights:
    if w notin 0'f32..1'f32:raise newException(ValueError,"Invalid digit blend")
  result=pose
  blendDigits(result,plan,weights)

macro rotateDigits(p:var HumanHandPose,angles:FingerAngles):untyped =
  ## Lower the ordered angular vector into statically resolved rig fields.
  result=newStmtList()
  for i,name in phalanges:
    let bone=ident(name)
    result.add quote do:
      `p`.`bone`.flex+=`angles`[`i`]/rad
    if i mod 3==0:
      let j=15+i div 3
      result.add quote do:
        `p`.`bone`.spread+=`angles`[`j`]/rad
  result.add quote do:
    `p`.thumbMeta.twist+=`angles`[20]/rad

func channel(i:int):int =
  if i<15:i div 3 elif i<20:i-15 else:0

func command(hand:DriveHand,i:int):AngleTrack =
  result=func(t:Tick):float32 =
    let k=hand.track(Tick(max(0'i64,int64(t))))[channel(i)]
    if not (k>=0 and k<=1):raise newException(ValueError,"Finger cue outside 0..1")
    hand.travel[i]*k

proc driveHand*(rest:HumanHandPose,plan:BendPlan,track:FingerTrack,
                tuning=defaultMotors,levels=1):DriveHand =
  if track==nil:raise newException(ValueError,"Expected a finger track")
  discard solve(rest,false)
  let bindPose=castHand(rest,levels).skeleton
  result=DriveHand(rest:rest,skeleton:bindPose,tuning:tuning,track:track,levels:levels)
  for i,name in phalanges:
    let b=bindPose.bones[bindPose.findBone(name)]
    let d=plan[Digit(i div 3)]
    let q=[d.root,d.mid,d.tip][i mod 3]
    let l=b.limits
    if not (q.flex in l.flexMin..l.flexMax and q.spread in l.spreadMin..l.spreadMax and
            q.twist in l.twistMin..l.twistMax):
      raise newException(ValueError,"Finger target outside " & name & " limits")
    result.travel[i]=(q.flex-b.flexDeg)*rad
    if i mod 3==0:result.travel[15+i div 3]=(q.spread-b.spreadDeg)*rad
    if i==0:result.travel[20]=(q.twist-b.twistDeg)*rad

proc bindMotors*(system:var System,hand:DriveHand):DrivenJoints =
  result.hand=hand
  for i,name in phalanges:
    let b=hand.skeleton.bones[hand.skeleton.findBone(name)]
    result.bones[i]=b
    let parent=hand.skeleton.bones[b.parent].pose
    let l=b.limits
    template install(idx,kind,vector,lo,hi,zero:untyped) =
      block:
        let m=hand.tuning[kind]
        let h=hingeDrive(m.inertia,m.stiffness,m.damping,(lo-zero)*rad,(hi-zero)*rad)
        let node=system.hingeNode(h,hand.command(idx))
        result.axes[idx]=HingeAxis(id:node,pivot:b.startPos,axis:unit(vector))
    install(i,i mod 3,apply(parent,localOffset(1,0,0)).rawVec3,l.flexMin,l.flexMax,b.flexDeg)
    if i mod 3==0:
      # The thumb has a 68° bind twist. Undo the final Y rotation to
      # recover the Z axis between the flexion and twist rotations.
      let untwisted=b.pose*yaw(radians(-b.twistRad))
      install(15+i div 3,3,apply(untwisted,localOffset(0,0,1)).rawVec3,l.spreadMin,l.spreadMax,b.spreadDeg)
    if i==0:
      install(20,4,apply(b.pose,localOffset(0,1,0)).rawVec3,l.twistMin,l.twistMax,b.twistDeg)

func chainAt*(rig:DrivenJoints,point:Vec3):seq[HingeAxis] =
  ## Associate the pad with the closest phalanx. The heel of the hand
  ## transmits its load to the wrist alone.
  var hit= -1
  var best=1e9'f32
  for i,b in rig.bones:
    let line=b.endPos-b.startPos
    let t=dot(point-b.startPos,line)/dot(line,line)
    if i mod 3==0 and t<0:continue
    let d=length(point-(b.startPos+line*clamp(t,0'f32,1'f32)))
    if d<best and d<max(b.rStart,b.rEnd)+0.007:
      best=d
      hit=i
  if hit<0:return
  let root=hit div 3*3
  result.add rig.axes[root]
  result.add rig.axes[15+hit div 3]
  if root==0:result.add rig.axes[20]
  for i in root+1..hit:result.add rig.axes[i]

func readMotors*(rig:DrivenJoints,sim:Simulation,frame:ParticleFrame):FingerLoads =
  for i,a in rig.axes:result[i]=sim.hingeSample(frame,a.id)

proc bendTargets*(motor:DriveHand):array[5,Mesh] =
  ## Matching endpoint shapes for lightweight, prescribed shots.
  for digit in 0..4:
    var p=motor.rest
    var angles:FingerAngles
    for i,a in motor.travel:
      if channel(i)==digit:angles[i]=a
    rotateDigits(p,angles)
    result[digit]=castHand(p,motor.levels).flesh

proc sampleHand*(rig:DrivenJoints,sim:Simulation,frame:ParticleFrame,
                 samples:var FingerLoads):HandModel =
  var angles:FingerAngles
  samples=rig.readMotors(sim,frame)
  for i,s in samples:angles[i]=s.angle
  var p=rig.hand.rest
  rotateDigits(p,angles)
  castHand(p,rig.hand.levels)
