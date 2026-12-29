## Included by procession. Right contact is phase zero. Keep angular and
## linear channels separate so clavicles can turn over a translating spine.
from std/strutils import splitLines,split,parseFloat
import ../../cg/modeling_periodic_channel_nim/src/periodic_channel_lib

type
  TrunkLane = enum
    pelvicRoll="bank_deg",hipYaw="turn_deg",girdleRoll="shoulder_deg",
    girdleYaw="yaw_deg",ribSide="rib_x_mm",ribForward="rib_z_mm"
  ArmLane = enum
    upper="upper_deg",bend="elbow_deg",spread="spread_deg",
    carry="carry_deg",travel="forward_ratio"
  SwingSample* = object
    upper*,elbow*,spread*,carry*,forwardRatio*:float32
  StridePosture* = object
    pelvisRoll*,pelvisYaw*,shoulderRoll*,shoulderYaw*,side*,forward*:float32

func compileCycle[Lane:enum](csv:string):array[Lane,PeriodicChannel[401]] {.compileTime.} =
  # The local study contains 400 intervals plus the wrap sample. Validate
  # named columns, units, time order and seam before baking any skeleton.
  var columns:array[Lane,int]
  var values:array[Lane,array[401,float64]]
  var count=0
  for row in csv.splitLines:
    if row.len==0:continue
    let fields=row.split(',')
    if count==0:
      doAssert fields[0]=="phase"
      for lane in Lane:
        columns[lane]=fields.find($lane)
        doAssert columns[lane]>0,"Missing posture column " & $lane
    else:
      doAssert count<=401 and abs(parseFloat(fields[0])-(count-1).float64/400)<1e-6
      for lane in Lane:
        let value=parseFloat(fields[columns[lane]])
        when Lane is TrunkLane:
          values[lane][count-1]=if lane in {ribSide,ribForward}:value*0.001 else:degToRad(value)
        else:
          values[lane][count-1]=if lane==travel:value else:degToRad(value)
    inc count
  doAssert count==402
  for lane in Lane:result[lane]=periodicChannel(values[lane])

const postureLanes=compileCycle[TrunkLane](staticRead("../../evidence/tailoring/balance/reference.csv"))

const armLanes=compileCycle[ArmLane](staticRead("../../evidence/tailoring/arm_motion/reference.csv"))

func swingSample*(phase:float64,left=false):SwingSample =
  ## Same right-heel origin as stridePosture. Angular channels in radians,
  ## forward wrist displacement relative to the socket in arm lengths.
  let t=phase-(if left:0.5 else:0.0)
  template at(lane:ArmLane):float32=sampleCycle(armLanes[lane],t).float32
  SwingSample(upper:at(upper),elbow:at(bend),spread:at(spread),
              carry:at(carry),forwardRatio:at(travel))

func stridePosture*(phase:float64):StridePosture =
  ## Periodic reference in radians and metres, phase in strides. CMU 02_01
  ## as fitted in evidence/tailoring/balance/reference.py. No root travel.
  template at(lane:TrunkLane):float32=sampleCycle(postureLanes[lane],phase).float32
  StridePosture(pelvisRoll:at(pelvicRoll),pelvisYaw:at(hipYaw),
    shoulderRoll:at(girdleRoll),shoulderYaw:at(girdleYaw),
    side:at(ribSide),forward:at(ribForward))

func projectSwing(style:WalkStyle,build:TorsoBuild,sample:SwingSample,strength:float32,smoothPass:bool):ArmPose =
  ## Retarget a walking arm to a measured actor. Preserve relative wrist
  ## travel as the elbow folds, using the two projected bone lengths.
  if strength notin 0'f32..1.2'f32 or sample.forwardRatio notin -1'f32..1'f32 or
      sample.elbow notin 0'f32..2.4'f32 or not isFinite(sample.spread) or not isFinite(sample.carry):
    raise newException(ValueError,"Invalid walking arm target")
  let lengths=build.armLengths(style.grade)
  let upper=1000*lengths[0].float32
  let lower=1000*lengths[1].float32
  let room=build.armRoom(style.grade)
  let bend=0.20+strength*(sample.elbow-0.20)
  let reach=sample.forwardRatio*strength
  # The elbow clears the rib wall. Give the hand room beside the hip,
  # releasing that constraint as the wrist swings clear of the pocket.
  let passing=if smoothPass:1/(1+(reach/0.305)^2)
              else:1-ease(0.055,0.34,abs(reach))
  let elbowX=max(12'f32,room.rib+48)+upper*0.40*max(0'f32,sin(sample.spread))
  let freeX=elbowX+lower*sin(sample.carry)
  let pocket=if smoothPass:max(47'f32,room.hip+49+0.80*style.carriage.room)
             else:max(42'f32,room.hip+47+style.carriage.room)
  let wristX=freeX+passing*max(0'f32,pocket-freeX)
  let spread=arcsin(clamp(elbowX/upper,-0.6'f32,0.6'f32))
  let carry=arcsin(clamp((wristX-elbowX)/lower,-0.6'f32,0.6'f32))
  let a=upper*cos(spread)
  let b=lower*cos(carry)
  let along=a+b*cos(bend)
  let forward=b*sin(bend)
  let radius=sqrt(along*along+forward*forward)
  let angle=arcsin(clamp(reach*(upper+lower)/radius,-1'f32,1'f32))
  # Remove armCenter's rest angles only after solving the physical directions.
  ArmPose(swing:angle-arctan2(forward,along),flexion:bend-0.24,
          outward:spread-0.137,carry:carry+0.054)

func fitSwing*(style:WalkStyle,build:TorsoBuild,sample:SwingSample,strength=1'f32):ArmPose =
  ## Preserve the original measured elbow and wrist target together.
  style.projectSwing(build,sample,strength,false)

func swingChain*(shoulderShare=0.48'f32,elbowDelay=0.036'f32,
                 wristHz=3.9'f32,damping=0.78'f32):SwingChain =
  ## Fraction of excess flexion redistributed to shoulder travel,
  ## elbow trail in seconds, wrist natural frequency and damping ratio.
  if not (shoulderShare in 0'f32..1'f32 and elbowDelay in 0'f32..0.10'f32 and
      wristHz in 2'f32..10'f32 and damping in 0.4'f32..1.5'f32):
    raise newException(ValueError,"Invalid arm swing response")
  SwingChain(shoulderShare:shoulderShare,delay:elbowDelay,hz:wristHz,damping:damping)

func wristResponse*(chain:SwingChain):tuple[omega,damping:float64] =
  (2*PI*chain.hz.float64,chain.damping.float64)

func followThrough*(beat:var WalkBeat,chain:SwingChain,weight=1'f32) =
  ## Opt a directed beat into the same wrist dynamics as locomotion.
  if weight notin 0'f32..1'f32:raise newException(ValueError,"Invalid wrist blend")
  beat.chain=chain
  beat.wristWeight=if chain.hz>0:weight else:0'f32

func swingTarget*(style:WalkStyle,build:TorsoBuild,chain:SwingChain,
                  now,trailing:SwingSample,strength=1'f32):ArmPose =
  ## Fit the present reach to the actor before letting the elbow trail.
  ## Keeping the shoulder independent of the delayed sample allows the
  ## forearm to finish a stroke after the humerus reverses.
  if chain.hz==0:return style.fitSwing(build,now,strength)
  if now.elbow notin 0'f32..2.4'f32 or trailing.elbow notin 0'f32..2.4'f32:
    raise newException(ValueError,"Invalid trailing elbow")
  let rest=0.30'f32
  var proximal=now
  proximal.elbow=now.elbow+chain.shoulderShare*(rest-now.elbow)
  result=style.projectSwing(build,proximal,strength,true)
  result.flexion+=strength*(1-chain.shoulderShare)*(trailing.elbow-now.elbow)

func carryStride*(style:WalkStyle,p:var Stance,g:Gait,phase:float64,weight:float32,armFollow=1'f32,
                  build=TorsoBuild.byCut,shoulderFollow=1'f32,chain=SwingChain(),
                  period=0.52) =
  ## Phase is advanced by supporting and swinging legs on the mechanical
  ## clock. Preserve the balance controller's lateral correction.
  if weight notin 0'f32..1'f32 or armFollow notin 0'f32..1'f32 or
      shoulderFollow notin 0'f32..1'f32 or period notin 0.1..2.0:raise newException(ValueError,"Invalid posture blend")
  if weight==0:return
  let refPose=stridePosture(phase)
  let a=(phase*2*PI).float32
  let arms=style.carriage
  let lead=0.48*arms.lead+0.16*g.lag
  let delay=clamp(arms.lag+g.lag,0'f32,0.16'f32)
  let swing= -cos(a+Turn*lead)
  let trail= -cos(a+Turn*(lead-delay))
  let follow=style.balance.torsoFollow
  let link=if build==TorsoBuild.byCut:0'f32 else:armFollow*shoulderFollow
  template mix(x,v:untyped)=x+=(v-x)*weight
  mix(p.pelvicBank,refPose.pelvisRoll*0.91)
  mix(p.pelvicTurn,refPose.pelvisYaw*0.86)
  # Clavicle advance already rotates the shoulder line. Let most of
  # the relative axial twist come from the pelvis beneath the rib cage.
  mix(p.turn,0.92*refPose.shoulderYaw+0.005*swing*(1+g.twist))
  # Share the turn between the thorax and both mobile sockets. The
  # humerus leads the opposing step and the blade follows its load.
  p.turn+=link*weight*0.026*cos(a)
  let roll=refPose.shoulderRoll*(0.10+0.12*follow)*(1+0.3*g.roll)
  p.bank+=roll*weight
  p.ribSway+=(refPose.side+0.38*roll)*weight
  p.incline+=weight*refPose.forward/0.38
  for i,arm in p.arms.mpairs:
    let side=2*i.float32-1
    let reach= -side*swing
    let arc=min(0.36'f32,style.swing*(0.88+0.54*g.amplitude+side*g.asymmetry))
    mix(arm.swing,arc*reach-0.144)
    mix(arm.flexion,0.084+g.flex-0.066*side*trail)
    mix(arm.outward,0.014+0.011*reach)
    mix(arm.carry,0.092+arms.room/520+0.034*(1-reach*reach))
    if armFollow>0:
      # Advance the motor command slightly to allow time for recruitment.
      # Keep the observed elbow reversal independent of the humerus.
      let at=phase+0.014+0.3*(arms.lead-0.055)
      let sample=swingSample(at,i==1)
      let strength=clamp(style.swing/0.24*(0.90+0.20*g.amplitude+0.25*side*g.asymmetry),
                         0.35'f32,1.12'f32)
      let gain=weight*armFollow
      template followArm(target,value:untyped)=target+=(value-target)*gain
      if build!=TorsoBuild.byCut:
        let delay=chain.delay.float64*(1+g.lag.float64*6)/(2*period)
        let target=style.swingTarget(build,chain,sample,swingSample(at-delay,i==1),strength)
        followArm(arm.swing,target.swing)
        followArm(arm.flexion,target.flexion)
        followArm(arm.outward,target.outward)
        followArm(arm.carry,target.carry)
      else:
        followArm(arm.swing,-0.10+(sample.upper+0.10)*strength)
        followArm(arm.flexion,0.22+0.69*strength*(sample.elbow-0.20)-0.24)
        # Retarget the measured side sweep around this rig's rib cage.
        # The forearm draws inward on the forward pass and clears the thigh
        # at mid-swing. armCenter adds a resting spread and carrying angle.
        let passing=1-ease(0.04,0.31,abs(sample.forwardRatio))
        followArm(arm.outward,max(0.093'f32,0.12+0.42*sample.spread)-0.137)
        followArm(arm.carry,0.054+0.045+0.72*sample.carry+passing*arms.room/550)
    let lift=g.shoulder-0.009*reach+0.005*cos(2*a)
    # armCenter already carries the socket 32 mm per unit of sine.
    # Counter part of that excursion over the fitted clavicle lever.
    let forward=g.reach-0.19*(sin(arm.swing)-sin(-0.144'f32))
    let base=shoulderPose(lift,forward)
    let moving=shoulderPose(g.shoulder+0.005*cos(2*a),g.reach).coupleShoulder(1)
    p.shoulders[i]=p.shoulders[i].blendShoulder(base.blendShoulder(moving,link),weight)

func relaxHands*(beat:var WalkBeat,style:WalkStyle,phase:float64,weight:float32) =
  ## Keep the sleeve as the wrist anchor. Hang is independent of elbow angle.
  if weight notin 0'f32..1'f32 or not (abs(phase)<Inf):
    raise newException(ValueError,"Invalid hand phase")
  beat.hang+=(style.carriage.hang-beat.hang)*weight
  beat.handFollow=weight
  beat.handPhase=(phase*2*PI).float32
