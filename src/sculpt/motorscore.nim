## A motor score binds antagonists to the same ranges as humanAnatomy.
import std/[macros,math]
import ./bodyplan
export bodyplan

type
  AxisId* = enum bow,bankAxis,twistAxis,shoulderR,shoulderL,elbowR,elbowL,
    hipR,hipL,kneeR,kneeL
  MotorSpec* = object
    limit*:JointRange
    lever*,capacity*,response*,centre*:float64
  MotorScore* = array[AxisId,MotorSpec]
  PullPair* = object
    positive*,negative*,flexN*,extendN*,moment*:float64
  Effort* = object
    strength*,brace*,rise*,release*:float64

const
  axisJoint* = [lumbarFlex,lateralBend,spinalTwist,shoulderFlex,shoulderFlex,
                elbowFlex,elbowFlex,hipFlex,hipFlex,kneeFlex,kneeFlex]
  # Neutral working length in metres, including the tendon.
  rest=0.48
  stroke=0.82*rest*0.45
  slack=0.067

func motorSpec*(limit:JointRange,leverMm,peakNm,frequency:float64):MotorSpec =
  ## The response is the desired undamped angular frequency in rad/s.
  if not (limit.low<limit.high and leverMm in 5.0..70.0 and peakNm in 1.0..800.0 and
          frequency in 4.0..50.0):
    raise newException(ValueError,"Invalid joint motor")
  MotorSpec(limit:limit,lever:leverMm*0.001,capacity:peakNm,response:frequency,
    centre:0.5*(limit.low+limit.high).float64)

func checkedScore*(score:MotorScore):MotorScore =
  for id,m in score:
    if m.lever<=0:raise newException(ValueError,"Missing motor " & $id)
  score

macro motorScore*(plan:typed,body:untyped):untyped =
  ## axial or bilateral joint, moment arm in mm, peak torque in Nm, response in rad/s
  var seen:set[BodyJoint]
  var calls=nnkBracket.newTree()
  for id in AxisId:calls.add newEmptyNode()
  for line in body:
    if line.kind notin {nnkCommand,nnkCall} or line.len!=5:
      error("Expected axial or bilateral joint, leverMm, peakNm, frequency",line)
    var matches=0
    for id in AxisId:
      let j=axisJoint[id.ord]
      if line[1].eqIdent($j):
        if matches==0 and j in seen:error("Duplicate motor",line[1])
        seen.incl j
        inc matches
        let limit=nnkBracketExpr.newTree(newDotExpr(plan,ident"limits"),newLit(j))
        let call=newCall(bindSym"motorSpec",limit,line[2],line[3],line[4])
        call.copyLineInfo(line)
        calls[id.ord]=call
    if matches==0:error("Unsupported motor joint",line[1])
    if not line[0].eqIdent(if matches==2:"bilateral" else:"axial"):
      error("Wrong laterality for this joint",line)
  for j in axisJoint:
    if j notin seen:error("Missing motor " & $j,body)
  result=newCall(bindSym"checkedScore",newCall(bindSym"MotorScore",calls))
  when defined(showMotorExpansion):echo result.repr

const castMotors* = motorScore humanFrame:
  axial lumbarFlex, 52, 235, 18
  axial lateralBend, 48, 172, 19
  axial spinalTwist, 42, 112, 21
  bilateral shoulderFlex, 36, 74, 19
  bilateral elbowFlex, 30, 44, 22
  bilateral hipFlex, 53, 315, 24
  bilateral kneeFlex, 46, 350, 24

func effort*(strength=1.0,brace=0.04,rise=0.015,release=0.024):Effort =
  ## Excitation scaling, common recruitment and activation time constants (s).
  if not (strength in 0.0..1.0 and brace in 0.0..0.5 and rise in 0.003..0.1 and
          release in 0.003..0.2):raise newException(ValueError,"Invalid motor effort")
  Effort(strength:strength,brace:brace,rise:rise,release:release)

func recruit*(m:MotorSpec,old:PullPair,q,requested,dt:float64,e:Effort):PullPair =
  ## An inverse series-spring law sets excitation, never the joint angle.
  ## Opposing paths wrap on a circular pulley. Each shortens by r*dq
  ## when the other lengthens by the same amount.
  if not (dt>0 and dt<=0.01 and e.rise>0 and m.lever>0 and
      abs(q)+abs(requested)<Inf):raise newException(ValueError,"Invalid muscle step")
  let peak=m.capacity/m.lever
  let k=peak/(stroke-slack)
  let disp=m.lever*(q-m.centre)
  let command=clamp(requested/m.capacity,-1.0,1.0)
  for side in 0..1:
    let sign=1.0-2*side.float64
    let stretch= -sign*disp-slack
    let target=clamp(((e.brace+max(0.0,sign*command))*(stroke-slack)-stretch)/stroke,0.0,1.0)*e.strength
    let prior=if side==0:old.positive else:old.negative
    let tau=if target>prior:e.rise else:e.release
    let a=prior+(target-prior)*(1-exp(-dt/tau))
    let path=[[0'f32,0,0],[float32(rest+stretch),0,0]]
    let state=contract(path,rest,0.02,a.float32,0.45,0.18,float32(k*4/3),float32(k*4))
    let force=min(peak,state.tension.float64)
    if side==0:
      result.positive=a
      result.flexN=force
    else:
      result.negative=a
      result.extendN=force
  result.moment=m.lever*(result.flexN-result.extendN)
