## Plant and handle a load. Goals live in the turning shoulder frame.
import std/[macros,math]
import ./human
export human

type
  ActionPhase* = enum reaching,grasping,lifting,turning,holding,lowering,releasing,resting
  BodyAction* = object
    left*:bool
    soles:array[2,Vec3]
    targets:array[2,Vec3]
    weight,twist:float32
    spans:array[ActionPhase,Slice[int]]

func checkTarget(v:Vec3) =
  if not (isFinite(v) and length(v) in 0.35'f32..0.999'f32 and abs(v[0])<0.95):
    raise newException(ValueError,"Wrist target outside arm span")

func solveArmGoal*(build:TorsoBuild,grade:TorsoGrade,delta:Vec3,elbowOut=0'f32):ArmPose =
  ## X outward, Y up, Z forward in fractions of socket-to-wrist span.
  ## Bias the elbow out in radians, keeping the wrist on the original mark.
  checkTarget(delta)
  let links=build.armLengths(grade)
  let spread=arcsin(delta[0].float64)+elbowOut
  if abs(spread) notin 0.0..1.5:raise newException(ValueError,"Invalid elbow spread")
  let span=links[0]+links[1]
  let slope=(delta[0].float64*span-links[0]*sin(spread))/links[1]
  if abs(slope)>=1:raise newException(ValueError,"Outside fitted lateral reach")
  let lower=if elbowOut==0:spread else:arcsin(slope)
  let a=links[0]*(cos(spread)/span)
  let b=links[1]*(cos(lower)/span)
  let c=(delta[1].float64^2+delta[2].float64^2-a*a-b*b)/(2*a*b)
  if c notin -1.0..1.0:raise newException(ValueError,"Outside fitted elbow reach")
  let bend=arccos(c)
  let swing=arctan2(delta[2].float64,-delta[1].float64)-arctan2(b*sin(bend),a+b*cos(bend))
  if humanFrame.restricted(shoulderFlex,swing.float32)!=swing.float32 or
      humanFrame.restricted(elbowFlex,bend.float32)!=bend.float32:
    raise newException(ValueError,"Outside fitted joint limits, shoulder " & $swing & ", elbow " & $bend)
  ArmPose(swing:swing.float32,flexion:bend.float32-0.24,
          carry:lower.float32+0.054,outward:spread.float32-0.137)

func bodyAction*(left:bool,soles:array[2,Vec3],reach,lift:Vec3,weight,twist:float32,
                 spans:array[ActionPhase,Slice[int]]):BodyAction =
  ## Score in 24 fps frames. Weight in newtons and turn in radians.
  for foot in soles:
    if not isFinite(foot) or foot[1]!=0:raise newException(ValueError,"Expected floor marks")
  if soles[0][0]>=soles[1][0] or weight notin 0'f32..100'f32 or abs(twist) notin 0'f32..0.6'f32:
    raise newException(ValueError,"Invalid stance, load or twist")
  for phase,s in spans:
    if s.a<0 or s.b<=s.a or (phase!=reaching and s.a<spans[pred(phase)].b):
      raise newException(ValueError,"Invalid or overlapping phase " & $phase)
  checkTarget(reach)
  checkTarget(lift)
  BodyAction(left:left,soles:soles,targets:[reach,lift],weight:weight,twist:twist,spans:spans)

macro performBody*(left:typed,body:untyped):untyped =
  const names=["plant","reach","grasp","lift","turn","hold","lower","release","rest"]
  var rows:array[9,NimNode]
  for line in body:
    if line.kind notin {nnkCommand,nnkCall}:error("Expected a body action",line)
    let k=names.find(line[0].strVal)
    if k<0:error("Unknown body action",line)
    if rows[k]!=nil:error("Repeated body action",line)
    if line.len!=(if k<=4:3 else:2):error("Wrong number of body action arguments",line)
    rows[k]=line
  for k,row in rows:
    if row==nil:error("Missing " & names[k],body)
  var spans=newNimNode(nnkBracket)
  for k in 1..8:spans.add rows[k][1]
  result=newCall(bindSym"bodyAction",left,newTree(nnkBracket,rows[0][1],rows[0][2]),
    rows[1][2],rows[3][2],rows[2][2],rows[4][2],spans)
  result.copyLineInfo(body)
  when defined(showBodyAction):echo result.repr

func phaseProgress*(a:BodyAction,p:ActionPhase,t:Tick):float32 =
  let s=a.spans[p]
  ease(s.a.float32,s.b.float32,int64(t).float32/2000)

func closureAt*(a:BodyAction,t:Tick):float32 =
  a.phaseProgress(grasping,t)-a.phaseProgress(releasing,t)

func resistance*(a:BodyAction):Resistance =
  result=func(t:Tick):HandForces =
    result[int(a.left)]=vec3(0,-a.weight*a.closureAt(t),0)

func phaseEnd*(a:BodyAction,p:ActionPhase):Tick=Tick(a.spans[p].b*2000)

func actionBeat(a:BodyAction,style:WalkStyle,start,finish:ArmPose,t:Tick):WalkBeat =
  let active=a.phaseProgress(reaching,t)-a.phaseProgress(resting,t)
  let up=a.phaseProgress(lifting,t)-a.phaseProgress(lowering,t)
  let turn=a.twist*(a.phaseProgress(turning,t)-a.phaseProgress(lowering,t))
  let side=int(a.left)
  let weight=(2*side-1).float32*0.09*(active-up)
  var stance=Stance(turn:turn,pelvicTurn:turn*0.24,incline:0.095*active-0.082*up)
  template mix(field:untyped):float32=start.field*(active-up)+finish.field*up
  stance.arms[side]=ArmPose(swing:mix(swing),flexion:mix(flexion),carry:mix(carry),outward:mix(outward))
  stance.arms[1-side]=ArmPose(swing: -0.13*active,flexion:0.11*active,carry:0.09)
  stance.shoulders[side]=shoulderPose(0.15*up,0.18*active-0.12*up).coupleShoulder(1)
  stance.shoulders[1-side]=shoulderPose(0,-0.075*active).coupleShoulder(1)
  style.plantedBeat(a.soles,stance,leftLoad=0.5+weight,drop=0.012+0.026*(active-up),
                    back=0.012*active,hang=0)

func actionTrack*(a:BodyAction,style:WalkStyle,build:TorsoBuild):MotionIntent =
  ## Resolve both joint targets once per casting, before the first motor tick.
  let start=build.solveArmGoal(style.grade,a.targets[0])
  let finish=build.solveArmGoal(style.grade,a.targets[1])
  result=func(t:Tick):WalkBeat=a.actionBeat(style,start,finish,t)
