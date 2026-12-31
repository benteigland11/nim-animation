## Full-length wardrobe performance. Cast faces and tailoring face +Z.
## The existing distance-driven walk uses -Z, so reflect the leg paths
## before mounting them below the fitted torso.
import std/math
import ./dynamics
from ./clayclothes import movementOnly
from ./spread import spread
from ../../cg/modeling_mesh_clearance_nim/src/mesh_clearance_lib import meshClearance
import ../../cg/modeling_mesh_section_nim/src/mesh_section_lib
from ./fingerdrive import followDigits, fingerPlan
import ./legtissue, ./tailoring, ./handrig, ./subtext, ./grasp
export legtissue, tailoring

type
  GaitKind* {.pure.} = enum neutral,loose,proper,slouchy
  Gait* = object
    shape:StepShape
    shorten,pace,drift:float32
    incline,rounding,chin,shoulder,reach,roll,twist:float32
    amplitude,lag,flex,asymmetry:float32
  SwingChain* = object
    ## Direction for an unloaded arm. Zero initialization replays the
    ## original socket-to-wrist fit with a gravity-blended hand.
    shoulderShare,delay,hz,damping:float32
  ArmCarriage* = object
    lead,lag,room,hang:float32
  StepResponse* = object
    ## Coupling gains, relative to the standard scene walk. Timing is in
    ## scene ticks so playback never depends on the camera frame rate.
    shift,turn,counter:float32
    lead,lag:int64
    directed:bool
  WalkStyle* = object
    response:StepResponse
    manner*:Gait
    carriage*:ArmCarriage
    balance*:StrideBalance
    step,offset,swing,lean,eyeRise,scale:float32
    thigh*,shin*:float32
    grade*:TorsoGrade
    shoe*:FootRoll
  WalkBeat* = object
    seated*:bool
    gait*:WalkPose
    stance*:Stance
    placement*:Pose
    lift*:Vec3
    hang,chin:float32
    supportDrive*:float32 ## Blend toward stance height regulation on uneven reach limits.
    handFollow,handPhase:float32
    chain*:SwingChain
    wristWeight*:float32
    digitFollow*:array[2,array[5,float32]]
    wristPitch*:array[2,float32] # bending relative to the solved forearm
    palmUp*:array[2,bool] # supinate an open-handed invitation
    greeting*:array[2,float32] # blend from relaxed fingers to an open palm
    grasp*:array[2,float32] # blend from relaxed fingers to a closed cylindrical power grip

func gait*(kind:GaitKind,posture=1'f32,arms=1'f32,steps=1'f32,rhythm=1'f32):Gait =
  ## Mix each part of a performance from neutral (0) to full (1).
  ## Compile in a const to validate before drape preparation.
  for weight in [posture,arms,steps,rhythm]:
    if weight notin 0'f32..1'f32:raise newException(ValueError,"Gait weights must be in [0,1]")
  # Channels are deltas, so a zero-initialised WalkStyle retains the
  # measured stride. The values are acting choices on this fitted rig.
  case kind
  of neutral:discard
  of loose:
    result=Gait(shape:stepShape(13*steps,3*steps,1+0.34*steps,1+0.24*steps),
      pace: -0.035*rhythm,drift:0.073*rhythm,
      incline:0.014*posture,chin:0.028*posture,shoulder: -0.044*posture,
      reach:0.035*posture,roll:0.64*posture,twist:0.62*posture,
      amplitude:0.37*arms,lag:0.036*arms,flex:0.055*arms,asymmetry:0.12*arms)
  of proper:
    result=Gait(shape:stepShape(-10*steps,-1*steps,1-0.22*steps,1+0.12*steps),
      pace:0.042*rhythm,drift:0.013*rhythm,
      incline: -0.042*posture,chin: -0.046*posture,shoulder:0.026*posture,
      reach: -0.092*posture,roll: -0.55*posture,twist: -0.28*posture,
      amplitude: -0.18*arms,lag: -0.025*arms,flex:0.025*arms)
  of slouchy:
    result=Gait(shape:stepShape(6*steps,8*steps,1-0.04*steps,1-0.34*steps),
      shorten:0.115*steps,pace: -0.195*rhythm,drift:0.061*rhythm,
      incline:0.083*posture,rounding:0.176*posture,chin:0.186*posture,
      shoulder: -0.079*posture,reach:0.155*posture,
      roll:0.13*posture,twist: -0.38*posture,
      amplitude: -0.47*arms,lag:0.045*arms,flex: -0.015*arms,asymmetry: -0.13*arms)

func mixGait*(posture,arms,steps,rhythm:Gait):Gait =
  ## Take each channel from its own checked performance, preserving its weight.
  result=posture
  result.amplitude=arms.amplitude
  result.lag=arms.lag
  result.flex=arms.flex
  result.asymmetry=arms.asymmetry
  result.shape=steps.shape
  result.shorten=steps.shorten
  result.pace=rhythm.pace
  result.drift=rhythm.drift

template gait*(posture,arms,steps,rhythm:static[GaitKind]):Gait =
  ## Lower four named directions into a single, constant performance.
  const combined=mixGait(gait(posture),gait(arms),gait(steps),gait(rhythm))
  combined

func stepResponse*(shift=1'f32,turn=1'f32,counter=1'f32,
                   leadMs=34,lagMs=58):StepResponse =
  ## Shift toward the loaded foot, lead with the advancing hip, then
  ## counterturn through the ribs. Zero gains retain the original capture.
  for gain in [shift,turn,counter]:
    if gain notin 0'f32..1.5'f32:
      raise newException(ValueError,"Expected step response gains from 0 to 1.5")
  if leadMs notin 0..100 or lagMs notin 0..150:
    raise newException(ValueError,"Expected hip lead 0..100 ms and rib lag 0..150 ms")
  StepResponse(directed:true,shift:shift,turn:turn,counter:counter,lead:leadMs*48,lag:lagMs*48)

const naturalTransfer* = stepResponse()

func withStepResponse*(style:WalkStyle,response:StepResponse):WalkStyle =
  ## Set the reading once for all dynamic routes performed by this actor.
  result=style
  if response.directed:result.response=response

func stepDelays*(style:WalkStyle):tuple[lead,lag:int64] =
  ## Hip lead relative to foot advance and rib lag relative to hip lead.
  (style.response.lead,style.response.lag)

func carryWeight*(style:WalkStyle,pose:var Stance,moving,load,advance,follow:float32):float32 =
  ## Return the local lateral hip offset in metres before the leg solve.
  ## Load is signed left minus right force share. Advance and follow are
  ## left minus right foot advance in metres, sampled at the two delays.
  # Drive both sides from signed measurements. The hip leads the foot,
  # the chest resists the turn, and the head travels less than the belt.
  let response=style.response
  let length=style.thigh+style.shin
  let turn=clamp(-advance/(4.4*length),-0.16'f32,0.16'f32)
  let weight=moving*response.shift
  result=0.011*length*load*weight
  pose.ribSway-=result*0.68
  pose.pelvicBank+=(moving*0.05*load-pose.pelvicBank)*0.54*response.shift
  pose.pelvicTurn+=(moving*turn-pose.pelvicTurn)*0.6*response.turn
  pose.turn+=moving*response.counter*style.balance.torsoFollow*
    clamp(follow/(5.5*length),-0.12'f32,0.12'f32)

func withGait*(style:WalkStyle,manner:Gait):WalkStyle =
  ## Replace the performance without changing the actor or the costume.
  result=style
  result.manner=manner

func stepLength*(style:WalkStyle):float32=max(0.30'f32,style.step*(1-style.manner.shorten))*style.scale
func stepWidth*(style:WalkStyle):float32 =
  ## Preferred foot midline spacing in actor-local metres, including gait.
  style.shoe.shoeTrack(style.manner.shape).width

func stageScale*(style:WalkStyle):float32=style.scale

func walkingSpeed*(style:WalkStyle,nominal:float32):float32 =
  ## Optional tempo for time-driven shots. Omit for marks at fixed distances.
  nominal*(1+style.manner.pace)

func armCarriage*(lead=0.055'f32,lag=0.082'f32,room=28'f32,hang=0.53'f32):ArmCarriage =
  ## Lead of the upper arm before opposite heel contact and forearm lag
  ## in fractions of a stride. Room is lateral clearance in mm on the
  ## 266 mm reference sleeve. Retain that angle across actor sizes.
  ## Hang is the fraction of sleeve tilt released at the wrist.
  if not (lead in 0'f32..0.12'f32 and lag in 0'f32..0.16'f32 and
      room in 0'f32..55'f32 and hang in 0'f32..0.85'f32):
    raise newException(ValueError,"Invalid walking arm carriage")
  ArmCarriage(lead:lead,lag:lag,room:room,hang:hang)

const relaxedArms* = armCarriage()

func walkStyle*(step,offset,swing,lean:float32,eyeRise=0.65'f32,scale=1'f32,
                thigh=0.457'f32,shin=0.457'f32,grade=TorsoGrade(),
                shoe=relaxedRoll,carriage=relaxedArms,balance=measuredStride,manner=Gait()):WalkStyle =
  ## Step, eye rise above the hip, thigh and shin in local metres.
  ## Offset in steps, swing and lean in radians. Use the same grade
  ## when preparing the wardrobe for this performer.
  ## Scale affects the whole cast member including their distance per step.
  if not (step in 0.30'f32..0.60'f32 and isFinite(offset) and
      swing in 0'f32..0.43'f32 and lean in -0.04'f32..0.18'f32 and
      eyeRise in 0.59'f32..0.84'f32 and thigh in 0.34'f32..0.52'f32 and
      shin in 0.34'f32..0.52'f32 and scale in 0.80'f32..1.20'f32):
    raise newException(ValueError,"Invalid stride, arm swing or stature")
  WalkStyle(response:naturalTransfer,manner:manner,step:step,offset:offset,swing:swing,lean:lean,eyeRise:eyeRise,scale:scale,thigh:thigh,shin:shin,grade:grade,shoe:shoe,carriage:carriage,balance:balance)

func fittedLegs*(style:WalkStyle,material=naturalLegs):LegMaterial =
  ## Scale the seat and thigh solids from the same measurements as the
  ## outer skin. Reference pad sizes are defined at 230 and 560 mm.
  let fit=style.grade.hipFit
  material.scaledPads(fit.seatDepth/0.230,fit.thighGirth/0.560)

func standingLandmarks*(style:WalkStyle):tuple[eyeHeight,hipHeight,kneeHeight:float32] =
  ## Unscaled rest measurements in mm, independent of gait and wardrobe.
  result.kneeHeight=(ankleHeight+style.shin)*1000
  result.hipHeight=result.kneeHeight+style.thigh*1000
  result.eyeHeight=result.hipHeight+style.eyeRise*1000

func standingFit*(style:WalkStyle,eyeHeight,hipHeight,kneeHeight:float32):WalkStyle =
  ## Local mm with both legs extended, measured from the sole. Lock all
  ## three landmarks together before posing the actor or fitting clothes.
  result=style
  result.shin=kneeHeight*0.001-ankleHeight
  result.thigh=(hipHeight-kneeHeight)*0.001
  result.eyeRise=(eyeHeight-hipHeight)*0.001
  if not (result.shin in 0.34'f32..0.52'f32 and result.thigh in 0.34'f32..0.52'f32 and
      result.eyeRise in 0.59'f32..0.84'f32):
    raise newException(ValueError,"Incompatible standing eye, hip and knee landmarks")

func walkBeat*(style:WalkStyle,distance:float32):WalkBeat =
  ## All degrees of freedom share one absolute path coordinate.
  let s=style.scale
  if s<=0:raise newException(ValueError,"Expected a checked walking style")
  result.placement=moveBy(0,0,distance)*stretch(s,s,s)
  let g=style.manner
  let step=max(0.30'f32,style.step*(1-g.shorten))
  let local=distance/s
  # Bounded phrasing over several steps. The derivative with respect to
  # local travel stays positive. Include the residual in every local joint
  # so drape and tissue see the acceleration and the sole stays planted.
  let count=local/step
  let drift=step*g.drift*(sin(1.37*count)+0.36*sin(2.83*count))
  var w=walking(local+drift,step,style.offset,0,rollToe=true,thigh=style.thigh,
    shin=style.shin,shoe=style.shoe,balance=style.balance,shape=g.shape)
  for leg in w.legs.mitems:
    leg.hip[2]=drift-leg.hip[2]
    leg.knee[2]=drift-leg.knee[2]
    leg.ankle[2]=drift-leg.ankle[2]
    leg.pitch= -leg.pitch
  w.twist= -w.twist
  w.pelvis[2]=drift-w.pelvis[2]
  result.gait=w
  let phase=w.phase
  let arms=style.carriage
  result.hang=arms.hang
  let lag=clamp(arms.lag+g.lag,0'f32,0.16'f32)
  # The right arm peaks ahead of left heel strike at 0.2 revolutions.
  let upperPhase=phase+Turn*(0.05+arms.lead)
  let swing=sin(upperPhase-0.09)
  let rock=cos(phase+0.15)
  let load=cos(phase*2-0.12)
  result.stance=Stance(turn:0.076*swing,bank: -0.023*rock,
    pelvicTurn:w.twist,pelvicBank: -w.tilt,
    incline:style.lean+0.008*load)
  # The capture measures shoulder roll and the centre of the two
  # upper arms relative to the hips. Retain some authored torso turn
  # for the arm swing and keep the head on the performance track.
  let a=phase+0.30*Turn
  let follow=style.balance.torsoFollow
  let shoulderRoll=1.75*cos(a)+0.19*sin(a)-0.27*cos(3*a)+0.26*sin(3*a)
  result.stance.bank+=follow*(degToRad(shoulderRoll)-result.stance.bank)
  result.stance.turn*=1-0.42*follow
  result.stance.incline+=g.incline
  result.stance.rounding=g.rounding
  result.stance.bank*=1+g.roll
  result.stance.turn*=1+g.twist
  result.chin=g.chin*(1+0.07*load)
  for i in 0..1:
    let side=i.float32*2-1
    # The humerus reverses first. Let the forearm unfold on the way
    # back and follow the elbow through the bottom of the arc.
    let lead= -side*sin(upperPhase)
    let trail= -side*sin(upperPhase-Turn*lag)
    # Make room before the fingers pass the thigh. Spread the motion
    # over the whole forearm, carrying less at the ends of the arc.
    let sweep= -side*sin(upperPhase-Turn*lag*0.35)
    # The knee comes forward as the hand goes back. Bias the passing
    # arc on that half of the stride before the wrist can hit the thigh.
    let returning=side*cos(upperPhase-Turn*lag*0.35)
    let room=arms.room*(1-0.46*sweep*sweep)+17+13*max(0'f32,returning)^2
    let bend=0.042+0.030*trail
    result.stance.shoulders[i]=shoulderPose(g.shoulder+0.017*side*rock+0.005*load,g.reach+0.042*lead)
    let arc=min(0.46'f32,style.swing*(1+g.amplitude+side*g.asymmetry))
    result.stance.arms[i]=ArmPose(swing:0.86*arc*lead-0.137,
      bend:bend,flexion:0.035+0.071*trail+g.flex,
      carry:arcsin(room/266),outward:0.030+0.014*lead+0.008*side*rock)
  # Work in a frame travelling at the group's constant velocity. Keep
  # the cyclic weight transfer in the simulation so loose panels lag.
  result.lift=vec3(w.pelvis[0]*0.92,w.pelvis[1]+style.eyeRise-0.003*load,
                   0.013+0.39*style.lean+0.006*sin(phase*2))
  let ribX= -6.02*cos(a)+2.46*sin(a)-0.39*cos(3*a)-0.87*sin(3*a)
  let ribZ=2.95*cos(2*a)-4.79*sin(2*a)+0.70*cos(4*a)-2.04*sin(4*a)
  result.lift[0]+=follow*(0.08*w.pelvis[0]+0.001*ribX)
  result.lift[2]+=w.pelvis[2]+follow*(0.001*ribZ-0.006*sin(phase*2))

  # The waist stays over the solved hips while the chest and neck move.
  result.lift[2]+=0.38*g.incline+0.19*g.rounding
  result.lift[1]-=0.38*g.incline*g.incline+0.055*g.rounding
  result.lift[0]-=0.38*g.roll*degToRad(shoulderRoll)

include ./departure

func soleMark*(start,finish:Vec3,progress:float32,clearance=0.065'f32):Vec3 =
  ## Actor-local ground marks in metres. Drive progress with a smooth
  ## time track, transferring weight before departure and after arrival.
  if not (isFinite(start) and isFinite(finish) and start[1]==0 and finish[1]==0 and
      progress in 0'f32..1'f32 and clearance in 0.001'f32..0.35'f32):
    raise newException(ValueError,"Invalid sole path")
  if progress==0:return start
  if progress==1:return finish
  result=start+(finish-start)*ease(0,1,progress)
  result[1]=4*clearance*progress*(1-progress)

include ./strideposture

func counterSwing*(style:WalkStyle,stance:var Stance,manner:Gait,span,blend:float32) =
  ## Upper body follows signed left-minus-right foot separation in metres.
  let swing=clamp(span/0.52,-1.2'f32,1.2'f32)
  template approach(x,value:untyped)=x+=(value-x)*blend
  approach(stance.incline,style.lean+manner.incline)
  approach(stance.rounding,manner.rounding)
  approach(stance.turn,0.076*swing*(1+manner.twist))
  approach(stance.pelvicTurn,-0.12*swing)
  for i,a in stance.arms.mpairs:
    let side=2*i.float32-1
    let lead= -side*swing
    let arc=min(0.46'f32,style.swing*(1+manner.amplitude+side*manner.asymmetry))
    approach(a.swing,0.86*arc*lead-0.137)
    approach(a.flexion,0.06+0.07*lead+manner.flex)
    approach(a.outward,0.05+0.012*lead)
    approach(a.carry,0.15+0.06*(1-min(1'f32,swing*swing)))
    stance.shoulders[i]=shoulderPose(manner.shoulder*blend,(manner.reach+0.042*lead)*blend)

func plantedBeat*(style:WalkStyle,soles:array[2,Vec3],stance:Stance,
                  leftLoad=0.5'f32,drop=0.008'f32,back=0'f32,phase=0'f32,
                  hang=0.2'f32,pelvisMix=leftLoad,
                  lateralOffset=0'f32,extensionReserve=0.002'f32,
                  solePitch=default(array[2,float32]),soleHeading=default(array[2,float32])):WalkBeat =
  ## Stage an action in place, in the same +Z frame as addStride.
  ## Load sets the support forces. Pelvis travel can lead the landing.
  ## Drop below standing height and backward hip offset are in metres.
  if not (extensionReserve in 0.002'f32..0.06'f32 and style.scale>0 and isFinite(lateralOffset) and leftLoad in 0'f32..1'f32 and drop in 0'f32..0.31'f32 and
      pelvisMix in 0'f32..1'f32 and isFinite(back) and isFinite(phase) and hang in 0'f32..1'f32):
    raise newException(ValueError,"Invalid weight transfer")
  let s=style.scale
  result.placement=stretch(s,s,s)
  result.stance=stance
  result.hang=hang
  let centre=soles[0]*(1-pelvisMix)+soles[1]*pelvisMix
  let pelvis=vec3(centre[0]+lateralOffset,0,centre[2]-back)
  let axis=yaw(radians(stance.pelvicTurn))*roll(radians(stance.pelvicBank))
  let reach=style.thigh+style.shin
  var height=reach+ankleHeight-drop
  var w=WalkPose(phase:phase,twist:stance.pelvicTurn,tilt: -stance.pelvicBank)
  for i,leg in w.legs.mpairs:
    let side=2*i.float32-1
    leg.support=if i==0:1-leftLoad else:leftLoad
    let mark=soles[i]
    if not isFinite(mark) or mark[1]<0 or (mark[1]>0 and leg.support>0):
      raise newException(ValueError,"Expected an unloaded swing foot above the floor")
    # Mark stays in floor space through heel strike and toe release.
    let angle=solePitch[i]
    if angle notin -0.6'f32..1.0'f32:raise newException(ValueError,"Invalid sole pitch")
    let pivot=if angle>0:toeReach else: -heelReach
    let advance=pivot*(1-cos(angle))+ankleHeight*sin(angle)
    leg.pitch=angle
    leg.heading=soleHeading[i]
    if not isFinite(leg.heading):raise newException(ValueError,"Invalid sole heading")
    let toeAxis=leg.heading+side*footSplay
    leg.ankle=mark+vec3(advance*sin(toeAxis),
      ankleHeight*cos(angle)+pivot*sin(angle),advance*cos(toeAxis))
    leg.heelDown=mark[1]==0 and angle<=0
    leg.toeDown=mark[1]==0 and angle>=0
    leg.planted=leg.heelDown and leg.toeDown
    leg.hip=pelvis+apply(axis,Direction[Local](vec3(side*0.089,0,0))).rawVec3
    let d=leg.ankle-leg.hip
    let vertical=reach*reach-d[0]*d[0]-d[2]*d[2]
    if vertical<=0:raise newException(ValueError,"Sole mark beyond leg reach")
    let ceiling=sqrt(vertical)+d[1]-extensionReserve
    let overlap=max(0'f32,0.012-abs(ceiling-height))
    height=min(height,ceiling)-overlap*overlap/0.048
  w.pelvis=pelvis+vec3(0,height,0)
  for i,leg in w.legs.mpairs:
    leg.hip[1]+=height
    let side=i.float32*2-1
    let aim=vec3(0.13*side+0.45*(leg.ankle[0]-leg.hip[0])+0.5*sin(leg.heading),0,1)
    leg.solveKnee(style.thigh,style.shin,aim)
    if leg.knee[1]>=height-0.08:
      raise newException(ValueError,"Knee outside the standing garment range")
  result.gait=w
  result.lift=w.pelvis+stance.shift+vec3(0,style.eyeRise-0.16*stance.incline^2-
    0.055*stance.rounding,0.013)

type FloorSeat* = object
  height:float32
  marks:array[2,Vec3]
  spread:array[2,float32]

func floorSeat*(height:float32,right,left:Vec3,knees=[0.55'f32,0.55'f32]):FloorSeat =
  ## Hip centre and ankle projections, in actor metres. Knees fan out
  ## from the vertical bend plane. Feet and seat stay put through a reach.
  if height notin 0.09'f32..0.26'f32 or right[0]>=left[0]:
    raise newException(ValueError,"Check seated height and lateral foot order")
  for i,p in [right,left]:
    if not isFinite(p) or p[1]!=0 or p[2]<=0 or knees[i] notin 0'f32..1.4'f32:
      raise newException(ValueError,"Expected floor marks ahead of the seat and outward knee angles")
  FloorSeat(height:height,marks:[right,left],spread:knees)

func seatedBeat*(style:WalkStyle,seat:FloorSeat,stance:Stance):WalkBeat =
  ## The seat bears the weight. Keep the shoe pivots flat, without
  ## recruiting the standing balance controller to lift the pelvis.
  if style.thigh<=0 or seat.height<=0:raise newException(ValueError,"Missing fit or seat")
  let s=style.stageScale
  result.placement=stretch(s,s,s)
  result.stance=stance
  result.hang=0.10
  result.seated=true
  let pelvis=vec3(0,seat.height,0)
  result.gait.pelvis=pelvis
  result.gait.twist=stance.pelvicTurn
  result.gait.tilt= -stance.pelvicBank
  let axis=yaw(radians(stance.pelvicTurn))*roll(radians(stance.pelvicBank))
  for i,leg in result.gait.legs.mpairs:
    let side=2*i.float32-1
    leg.hip=pelvis+apply(axis,Direction[Local](vec3(side*0.089,0,0))).rawVec3
    leg.ankle=seat.marks[i]+vec3(0,ankleHeight,0)
    let line=leg.ankle-leg.hip
    leg.heading=arctan2(line[0],line[2])
    leg.toeDown=true
    leg.heelDown=true
    leg.planted=true
    let outwards=vec3(side*cos(leg.heading),0,-side*sin(leg.heading))
    leg.solveKnee(style.thigh,style.shin,
      vec3(0,cos(seat.spread[i]),0)+outwards*sin(seat.spread[i]))
  result.lift=pelvis+stance.shift+vec3(0,style.eyeRise-0.16*stance.incline^2-
    0.055*stance.rounding,0.013)

func carryStep*(beat:WalkBeat,note:ActingPose,build:TorsoBuild):ActingPose =
  result=note
  let d=beat.lift
  let mount=moveBy(d[0],d[1],d[2])
  result.body.collar=mount*note.body.collar
  result.body.head=mount*note.body.head
  if beat.chin!=0:
    let nod=moveBy(0,-0.108,0)*pitch(radians(beat.chin))*moveBy(0,0.108,0)
    result.body.head=mount*nod*note.body.head
  for i in 0..1:result.body.clavicles[i]=beat.stance.shoulderTravel(build,i==1)

func footMount*(leg:LegPose,left:bool):Pose =
  let a=leg.ankle
  moveBy(a[0],a[1],a[2])*yaw(radians(leg.heading+(if left:footSplay else: -footSplay)))*pitch(radians(leg.pitch))

func ridge(q:float32):float32=exp(-q*q)

const
  # Each half of the waist fans out to one leg. The eight remaining
  # edges of each leg run along the same inseam, in opposite directions.
  inseam=8
  legCols=drapeCols+inseam
  legRows=60
  riseRows=20

func pelvisSpace(w:WalkPose):Pose =
  let h=w.pelvis
  moveBy(h[0],h[1],h[2]-0.006)*yaw(radians(w.twist))*roll(radians(-w.tilt))

proc limb(leg:LegPose,side:float32,belt:Pose,frame:TorsoSection,tissue:LegSample):Mesh =
  # A smooth resting envelope around the tibia and femur. The extensor
  # mass peaks farther down the inside of the thigh than the outside.
  let breadth=frame.hipBreadth
  # Allocate the tape length between lateral and sagittal diameters.
  # Keep the lateral allowance inside the arm swing and saddle limits.
  let radius=frame.thighGirth/Turn
  let lateral=0.25*breadth-0.004
  let depth=2*radius-lateral
  result=patch(legCols,legRows,proc(u,t:float32):Point[Local]=
    let v=t*0.875
    let a=Turn*u
    let c=cos(a)
    let s=sin(a)
    # Round the corner between bones so the inside of a bent knee has
    # room for successive rings. Carry the muscle sections in the same
    # frame as the tissue pads. Horizontal sections lose projected depth
    # in proportion to the cosine of the hip angle during a deep lunge.
    let tibia=leg.knee-leg.ankle
    let femur=leg.hip-leg.knee
    const fillet=0.114'f32
    let d=v-0.5
    let arc=clamp((d+fillet)/(2*fillet),0'f32,1'f32)
    let upper=if d<fillet:fillet*arc*arc else:d
    let q=leg.knee+tibia*(2*(d-upper))+femur*(2*upper)
    let tangent=unit(tibia*(1-arc)+femur*arc)
    let up=unit(vec3(0,1,0)*(1-ease(0.10,0.32,v))+tangent*ease(0.10,0.32,v))
    let anterior=unit(cross(vec3(1,0,0),up))
    let transverse=cross(up,anterior)
    let left=side>0
    let muscle=if v<0.5:tissue.tissueShift(left,calfPad,u,2*v)
               else:tissue.tissueShift(left,thighPad,u,2*v-1)
    let haunch=tissue.tissueShift(left,seatPad,u,0.5+(q[1]-leg.hip[1])/0.19)
    let drift=muscle*(1-ease(0.73,0.87,v))+haunch*ease(0.70,0.875,v)
    # Shape the same heads that drive the elastic layer. The tibia
    # stays shallow at the front and the Achilles narrows below soleus.
    let calf=ridge((v-0.305-0.012*s*side)/0.132)
    let thigh=ease(0.495,0.84,v)
    let front=max(0'f32,c)
    let rear=max(0'f32,-c)
    let relief=if v<0.5:muscleDepth(calfPad,left,u,2*v)
               else:muscleDepth(thighPad,left,u,2*v-1)
    let shin=0.0045*ridge((s*side+0.14)/0.34)*front*ridge((v-0.32)/0.15)
    let tendon=0.005*ridge(s/0.37)*rear*ridge((v-0.105)/0.083)
    let ankle=0.005*ridge((v-0.047+0.012*side*s)/0.027)*s*s
    # Let the patella glide around the bisector as the knee flexes.
    # Two condyles keep its width distinct from the tendons above/below.
    let flex=1-dot(unit(tibia),unit(femur))
    let patella=(0.012+0.006*flex)*ridge((v-0.498+0.009*flex)/0.039)*
      ridge(s/0.61)*front
    let condyles=0.008*ridge((v-0.512-0.005*s*side)/0.045)*s*s
    let mass=relief+shin+tendon+ankle+patella+condyles
    let malleolus=0.0035*ease(0.20,0.11,v)
    let rx=0.031+malleolus+0.015*calf+0.013*ease(0.30,0.50,v)+
      (lateral-0.044)*thigh+mass
    let rz=0.038+malleolus+0.014*calf+0.012*ease(0.30,0.50,v)+(depth-0.050)*thigh+mass
    let free=q+transverse*(s*rx)+anterior*(rz*c-0.008*calf)+drift
    let weight=ease(0.739,0.875,v)
    if weight==0:return Point[Local](free)
    let col=int(round(u*legCols))
    let j=if left:col-3*legCols div 4 else:legCols div 4-col
    let dz=clamp((leg.knee[2]-leg.hip[2])*0.115,-0.025'f32,0.025'f32)
    let r=0.25*breadth-0.003
    let x=side*r+s*r
    let endPoint=if abs(j)<=inseam div 2:
        apply(belt,localPoint(0,-0.068,0.011*j.float32)).rawVec3
      else:
        let f=min(1'f32,ease(0.5,1,abs(c))+ease(-0.84,0.35,s*side))
        # Follow the raised front of the thigh into the inguinal fold.
        # Keep the back of the thigh under the seat. Advancing the whole
        # ring with the knee pinches away the gluteal fold in flexion.
        let lift=0.102*max(0'f32,anterior[1])*front*f
        let tuck=0.006*rear*rear
        let half=0.5*(depth+frame.seatDepth*0.46)
        apply(belt,localPoint(x*ease(-0.87,-0.46,s*side),-0.068+lift,
          half*c+dz*f*(0.46*front+0.18*rear)-tuck*f)).rawVec3+drift*f
    if t==1:Point[Local](endPoint) else:Point[Local](free+(endPoint-free)*weight),true)

func rimIndex(col:int):tuple[leg,idx:int] =
  let inside=legCols div 4
  let side=if col<=drapeCols:1 else:0
  let first=if side==1:legCols-inside+inseam div 2 else:inside+inseam div 2
  let along=if side==1:col else:col-drapeCols
  (side,legRows*legCols+(first+along) mod legCols)

const
  legSize=legCols*(legRows+1)
  riseCols=2*drapeCols
  riseSize=riseCols*(riseRows+1)
  seamStart=legRows*legCols+3*legCols div 4-inseam div 2
  riseStart=2*legSize-(inseam+1)
  skinSize=riseStart+riseSize-riseCols

func limbIndex(side,i:int):int =
  if side==0:return i
  if i<seamStart:return legSize+i
  if i<=seamStart+inseam:return legRows*legCols+legCols-(i mod legCols)
  legSize+i-(inseam+1)

func riseIndex(i:int):int =
  if i>=riseCols:return riseStart+i-riseCols
  let (side,k)=rimIndex(i)
  limbIndex(side,k)

# Compile the seam correspondence once. Neither motion nor floating point
# tolerances can change which vertices the two legs and pelvis share.
const
  limbMap=block:
    var indices:array[2,array[legSize,int]]
    for side in 0..1:
      for i in 0..<legSize:indices[side][i]=limbIndex(side,i)
    indices
  riseMap=block:
    var indices:array[riseSize,int]
    for i in 0..<riseSize:indices[i]=riseIndex(i)
    indices
static:
  doAssert riseMap[0]==limbMap[0][legRows*legCols+legCols div 4-inseam div 2]
  doAssert riseMap[drapeCols]==limbMap[0][legRows*legCols+legCols div 4+inseam div 2]

type LowerBody* = object
  ## One indexed surface from the waist to both ankles in actor space.
  surface*:Mesh
  gait:WalkPose

proc weld(skin,panel:Mesh,indices:openArray[int]) =
  for i,k in indices:
    skin.vertices[k]=panel.vertices[i]
    skin.normals[k]=panel.normals[i]
    skin.uv[k]=panel.uv[i]
  for f in panel.triangles:
    skin.triangles.add [indices[f[0]].int32,indices[f[1]].int32,indices[f[2]].int32]

proc fairJoin(skin:Mesh) =
  # Relax across the bifurcation in both directions. Include the shared
  # saddle in the stencil so it cannot leave a horizontal ring on either leg.
  const width=11
  var weights=newSeq[float32](skinSize)
  for j in 0..<width:
    let w=0.53*ease(width.float32,2,j.float32)
    for side in 0..1:
      for i in 0..<legCols:weights[limbMap[side][(legRows-j)*legCols+i]]=w
    for i in 0..<riseCols:weights[riseMap[j*riseCols+i]]=w
  var ring:seq[int]
  var neighbours=newSeq[seq[int]](skinSize)
  for i,w in weights:
    if w>0:ring.add i
  for f in skin.triangles:
    for i in 0..2:
      let k=f[i]
      if weights[k]>0:neighbours[k].add f[(i+1) mod 3]
  var next=newSeq[Vec3](ring.len)
  for pass in 1..20:
    for i,k in ring:
      var sum:Vec3
      for j in neighbours[k]:sum=sum+skin.vertices[j].rawVec3
      let p=skin.vertices[k].rawVec3
      next[i]=p+(sum*(1'f32/neighbours[k].len.float32)-p)*weights[k]
    for i,k in ring:skin.vertices[k]=Point[Local](next[i])

proc rise(frame:TorsoSection,belt:Pose,legs:array[2,Mesh],tissue:LegSample):Mesh =
  if frame.body.len<(waistRow+1)*drapeCols:
    raise newException(ValueError,"Missing fitted waist")
  let tubes=legs
  result=patch(2*drapeCols,riseRows,proc(u,v:float32):Point[Local]=
    let i=int(round(u*2*drapeCols))
    let (leg,idx)=rimIndex(i)
    let bottom=tubes[leg].vertices[idx].rawVec3
    let j=(2*drapeCols-i)
    template waist(col:int):Vec3=frame.body[waistRow*drapeCols+(col mod drapeCols)].rawVec3
    let top=(waist(j div 2)+waist((j+1) div 2))*0.5
    if v==0:return Point[Local](bottom)
    if v==1:return Point[Local](top)
    let a=Turn*u
    let s=sin(a)
    let c=cos(a)
    let back=max(-c,0'f32)
    # Carry the gluteal mass to either side of the sacrum without
    # changing the waist or the welded edges under the pelvis.
    let seat=muscleDepth(seatPad,s>0,u,0.50)
    let half=frame.seatDepth*0.5
    let mid=apply(belt,localPoint((0.5*frame.hipBreadth-0.004+0.25*seat)*s,0,
      (half-0.011)*c-back*(0.011+(0.013+seat)*ridge((abs(s)-0.44)/0.39)))).rawVec3
    let left=tissue.tissueShift(true,seatPad,u,0.5+v*0.5)
    let right=tissue.tissueShift(false,seatPad,u,0.5+v*0.5)
    let drift=right+(left-right)*ease(-0.32,0.32,s)
    let hip=mid+drift
    # Roll the lower end of the gluteals under the seat, while the
    # upper fibres fade into the waist across a longer sloping arc.
    let crest=0.27+0.07*back
    let q=if v<crest:bottom+(hip-bottom)*ease(0,crest,v)
          else:hip+(top-hip)*ease(crest,1,v)
    var pos=q
    pos[1]=bottom[1]+(top[1]-bottom[1])*v
    # Round the lower buttock and carry its upper arc towards the
    # lumbar surface. Keep the shared waist and saddle exactly fixed.
    let dome=sin(PI.float32*v)
    pos[2]-=back*dome*(0.008-0.014*ridge((v-crest)/0.215))
    pos[2]+=0.010*max(0'f32,c)*ridge((v-0.70)/0.21)
    Point[Local](pos),true)

type
  ThighSection* = object
    ## Dimensions on the finished surface perpendicular to the femur.
    areaCm2*,girthMm*,depthMm*,widthMm*:float32
  FemurFrame = object
    origin,down,front,across:Vec3

func thighAxes(leg:LegPose):FemurFrame =
  result.origin=leg.hip
  result.down=unit(leg.knee-leg.hip)
  result.front=unit(cross(result.down,vec3(1,0,0)))
  result.across=cross(result.front,result.down)

func coordinates(axis:FemurFrame,skin:Mesh):seq[Vec3] =
  result=newSeq[Vec3](skin.vertices.len)
  for i,v in skin.vertices:
    let p=v.rawVec3-axis.origin
    result[i]=vec3(dot(p,axis.across),dot(p,axis.down),dot(p,axis.front))

func thighSection*(body:LowerBody,left:bool,belowHipMm:float32):ThighSection =
  ## Measure the complete closed loop around the bone, even where the
  ## original parameter rings turn towards the pelvic seam.
  if body.surface==nil or not (belowHipMm>0 and
      belowHipMm<1000*length(body.gait.legs[int(left)].hip-body.gait.legs[int(left)].knee)):
    raise newException(ValueError,"Expected a station between hip and knee")
  let axis=thighAxes(body.gait.legs[int(left)])
  let cut=enclosingSection(axis.coordinates(body.surface),body.surface.triangles,belowHipMm*0.001)
  if cut.area<=0:raise newException(ValueError,"No closed section through thigh")
  ThighSection(areaCm2:float32(cut.area*1e4),girthMm:float32(cut.perimeter*1000),
    depthMm:float32((cut.maxZ-cut.minZ)*1000),widthMm:float32((cut.maxX-cut.minX)*1000))

proc supportThigh(skin:Mesh,leg:LegPose,side:int,girth:float32) =
  # Integrate the proximal band with Simpson weights. A depth stretch
  # at fixed width scales section area by that same factor. Anchor more
  # of the posterior wall as the femur rises into the front of the hip.
  let axis=thighAxes(leg)
  let local=axis.coordinates(skin)
  let span=length(leg.knee-leg.hip)
  let start=0.235*span
  let step=0.070*span
  var pressure:array[3,float32]
  for j in 0..2:
    let cut=enclosingSection(local,skin.triangles,start+step*j.float32)
    # Mildly elliptical rest profile. Never inflate an open or merged cut.
    # As the thigh rotates clear of the pelvis the oblique saddle
    # leaves this section. Preserve the rounder belly under flexion
    # instead of tapering the area towards the quadriceps.
    let flex=ease(0.49,0.76,axis.front[1])
    let target=girth*girth*((0.076-0.001*j.float32)*(1-flex)+0.0775*flex)
    if cut.area>0:
      pressure[j]=clamp(target/cut.area.float32-1,0'f32,0.24'f32)
  let mean=(pressure[0]+4*pressure[1]+pressure[2])/6
  let anchor=0.046*max(0'f32,axis.front[1])
  for j in 0..<legRows:
    for i in 0..<legCols:
      let k=limbMap[side][j*legCols+i]
      let d=local[k][1]
      let band=ease(0.04*span,start,d)*ease(0.57*span,start+2*step,d)
      if band==0:continue
      let x=clamp((d-start)/step,0'f32,2'f32)
      let delta=pressure[0]*(1-x*0.5)+pressure[2]*x*0.5
      let gain=delta+1.5*(mean-0.5*(pressure[0]+pressure[2]))*x*(2-x)
      let fade=ease(1,0.932,j.float32/legRows)
      let shift=(local[k][2]+anchor)*max(0'f32,gain)*band*fade
      skin.vertices[k]=Point[Local](skin.vertices[k].rawVec3+axis.front*shift)

proc roundSaddle(skin:Mesh,belt:Pose,girth:float32) =
  # A pinched U-turn at the medial saddle can put both neighbouring
  # courses on the same tangent. Roll each side around a small arc
  # measured from the shared crest in the tilted pelvic frame.
  let right=apply(belt,Direction[Local](vec3(1,0,0))).rawVec3
  let up=apply(belt,Direction[Local](vec3(0,1,0))).rawVec3
  let radius=0.12*girth/Turn
  for side in 0..1:
    let lateral=right*(2*side.float32-1)
    for j in -inseam div 2..inseam div 2:
      let col=legCols div 4+side*(legCols div 2)+j
      let crest=skin.vertices[limbMap[side][legRows*legCols+col]].rawVec3
      for row in 1..6:
        let k=limbMap[side][(legRows-row)*legCols+col]
        let p=skin.vertices[k].rawVec3
        let drop=max(0'f32,dot(crest-p,up))
        let h=min(drop,radius)
        let arc=sqrt(h*(2*radius-h))
        let fade=ease(6,2,row.float32)*ease(4.5,2,abs(j).float32)
        let shift=max(0'f32,arc-dot(p-crest,lateral))
        skin.vertices[k]=Point[Local](p+lateral*(fade*shift))

type GlutealForm* = object
  ## Contour in pelvic metres. The inferior attachment follows hip
  ## flexion, while the upper outer fibres lift with stance recruitment.
  radius*,peak*,projection*,fold*,crease*,abduction*:float32

func glutealForm*(frame:TorsoSection,leg:LegPose,left:bool,tissue:LegSample):GlutealForm =
  let load=tissue.headLoad(left)
  let extensor=clamp(load[gluteusMaximus],0'f32,1.4'f32)
  let stabilizer=clamp(load[gluteusMedius],0'f32,1.4'f32)
  let direction=unit(leg.knee-leg.hip)
  let lift=clamp(direction[2],-0.38'f32,0.9'f32)
  let scale=frame.thighGirth/0.56
  let depth=frame.seatDepth/0.23
  GlutealForm(radius:0.25*frame.hipBreadth,peak:0.007+0.006*extensor-0.015*lift,
    projection:0.022*depth+0.004*extensor-0.006*lift,
    fold: -0.078*scale-0.021*lift,crease:0.007*scale*(1-ease(0.12,0.79,lift)),
    abduction:0.004+0.004*stabilizer)

proc shapeSeat(skin:Mesh,belt:Pose,frame:TorsoSection,gait:WalkPose,tissue:LegSample) =
  # The skin is already welded. Evaluate each vertex once, including
  # the saddle shared by both legs. Work in the rotated pelvic frame.
  let back=inverse(belt).value
  let posterior=apply(belt,Direction[Local](vec3(0,0,-1))).rawVec3
  let forms=[frame.glutealForm(gait.legs[0],false,tissue),
             frame.glutealForm(gait.legs[1],true,tissue)]
  let femurs=[thighAxes(gait.legs[0]),thighAxes(gait.legs[1])]
  template shape(k:int,fade:float32) =
    let q=apply(back,skin.vertices[k]).rawVec3
    if q[2] < -0.024:
      let form=forms[int(q[0]>0)]
      let x=abs(q[0])/form.radius
      let y=q[1]
      let reach=ease(0.024,0.083,-q[2])*ease(2,1.46,x)*fade
      let height=y-form.peak+0.018*(0.85-x)
      let bulk=form.projection*ridge((x-0.86)/0.91)*ridge(height/0.091)
      let cap=form.abduction*ridge((x-1.35)/0.45)*ridge((y-0.042)/0.063)
      let medial=0.018*ridge(x/0.25)*ridge((y+0.002)/0.076)
      let insertion=form.fold+0.016*(x-0.78)*(x-0.78)
      let fold=form.crease*ridge((y-insertion)/0.021)*ridge((x-0.71)/0.68)
      # Transfer to the thigh in femur coordinates. A horizontal
      # cutoff would inflate the hamstring when the femur rotates.
      let r=skin.vertices[k].rawVec3
      let d0=dot(r-femurs[0].origin,femurs[0].down)
      let d1=dot(r-femurs[1].origin,femurs[1].down)
      let run=d0+(d1-d0)*ease(-0.025,0.025,q[0])
      let insertionWeight=ease(0.096,0.057,run)
      let depth=reach*(bulk+cap-medial-fold)*insertionWeight
      skin.vertices[k]=Point[Local](skin.vertices[k].rawVec3+posterior*depth)
  for side in 0..1:
    for row in legRows-10..legRows:
      let fade=ease((legRows-10).float32,(legRows-4).float32,row.float32)
      for col in 0..<legCols:
        let k=limbMap[side][row*legCols+col]
        if side==0 or k>=legSize:shape(k,fade)
  for row in 1..<riseRows:
    let fade=ease(riseRows.float32,12,row.float32)
    for col in 0..<riseCols:
      shape(riseMap[row*riseCols+col],fade)

proc lowerBody*(beat:WalkBeat,frame:TorsoSection,tissue=LegSample()):LowerBody =
  if frame.body.len<(waistRow+1)*drapeCols:raise newException(ValueError,"Missing fitted waist")
  let belt=pelvisSpace(beat.gait)
  var legs:array[2,Mesh]
  let skin=Mesh(vertices:newSeq[Point[Local]](skinSize),normals:newSeq[Normal[Local]](skinSize),
                uv:newSeq[array[2,float32]](skinSize),wrapU:true)
  for i,leg in beat.gait.legs:
    legs[i]=limb(leg,i.float32*2-1,belt,frame,tissue)
    skin.weld(legs[i],limbMap[i])
  skin.weld(rise(frame,belt,legs,tissue),riseMap)
  skin.fairJoin()
  skin.roundSaddle(belt,frame.thighGirth)
  for i,leg in beat.gait.legs:skin.supportThigh(leg,i,frame.thighGirth)
  skin.shapeSeat(belt,frame,beat.gait,tissue)
  result.gait=beat.gait
  result.surface=skin.deform(proc(p:Point[Local],u,v:float32):Point[Local]=p)
  let upper=frame.waistForm
  for i in 0..<riseCols:
    let k=riseCols-i
    template top(col:int):Vec3=upper.normals[waistRow*drapeCols+(col mod drapeCols)].rawVec3
    result.surface.normals[riseMap[riseRows*riseCols+i]]=Normal[Local](unit(top(k div 2)+top((k+1) div 2)))

func seatProfile*(body:LowerBody):array[riseRows+1,tuple[right,centre,left:float32]] =
  ## Posterior depth in mm on each course from the leg weld to the
  ## waistband. Sample the centre seam and the same two material lines
  ## on either side in pelvis space, regardless of camera or root travel.
  if body.surface==nil or body.surface.vertices.len!=skinSize:
    raise newException(ValueError,"Expected the welded lower body")
  let local=inverse(pelvisSpace(body.gait)).value
  for row,v in result.mpairs:
    let centre=row*riseCols+riseCols div 2
    template depth(i:int):float32 =
      -1000*apply(local,body.surface.vertices[riseMap[centre+i]]).z
    v=(depth(6),depth(0),depth(-6))

proc lowerBody*(beat:WalkBeat,frame:DrapeFrame,tissue=LegSample()):LowerBody =
  lowerBody(beat,frame.torsoSection,tissue)

include ./bodysurface
include ./legcloth

proc trouserShell*(body:LowerBody):Mesh =
  ## Fit the wool along the continuous body normals. All folds live on
  ## this outer layer. The natural waist remains attached to the torso.
  let skin=body.surface
  if skin==nil:raise newException(ValueError,"Missing lower body")
  var offset=newSeq[Vec3](skinSize)
  for i,leg in body.gait.legs:
    let side=i.float32*2-1
    let flex=1-dot(unit(leg.knee-leg.hip),unit(leg.ankle-leg.knee))
    let axis=unit(leg.knee-leg.ankle)
    for j,k in limbMap[i]:
      let v=(j div legCols).float32/legRows*0.875
      let a=Turn*(j mod legCols).float32/legCols
      let c=cos(a)
      let s=sin(a)
      let knee=ridge((v-0.49)/0.092)*(0.0025+0.009*flex)*(1-0.65*c)
      let cuff=ridge((v-0.061)/0.075)*(0.004+0.008*abs(leg.pitch))
      let waves=knee*sin(v*111+2.8*c+side*s)+cuff*sin(v*112+3*c+1.4*s)
      let crease=0.004*ridge(s/0.11)
      let fold=waves+crease+0.0023*cos(7*a+6*v)+0.0014*sin(13*a-2*v)
      # Take in the outseam where the fingers pass the upper thigh.
      let taper=0.005*ridge((v-0.715)/0.14)*ease(0.36,0.92,s*side)
      let room=0.021-0.006*ease(0.5,0.74,v)-taper
      let free=ease(0.875,0.66,v)*(1-0.8*ease(-0.55,-1,s*side)*ease(0.4,0.70,v))
      # The hem rides up the shin as the knee bends. Finish on a level
      # ring, independent of the shoe pitch, with a slightly turned edge.
      let hem=ease(0.16,0,v)
      let normal=skin.normals[k].rawVec3
      let radial=normal+(vec3(s,0,c)-normal)*hem
      let gap=0.003+free*max(0'f32,room-0.003+fold)
      offset[k]=radial*(gap+0.002*ease(0.015,0,v))+
        axis*((0.030+0.014*min(1'f32,flex))*hem)
  for i,k in riseMap:
    offset[k]=skin.normals[k].rawVec3*(0.003*ease(1,0.58,(i div riseCols).float32/riseRows))
  clearShell(skin,move(offset),Tick(0))

proc panel(shell:Mesh,indices:openArray[int],cols,rows:int):Mesh =
  # Keep the pattern UVs and piece names, including matching seam normals.
  let map= @indices
  result=patch(cols,rows,proc(u,v:float32):Point[Local]=
    shell.vertices[map[int(round(v*rows.float32))*cols+int(round(u*cols.float32))]],true)
  for i,k in indices:result.normals[i]=shell.normals[k]

let
  # Sweep the welt around the same last as the upper. Keep the two
  # plantar contacts at the heel and toe pivots used by the gait solver.
  shoeSole=patch(40,56,proc(u,v:float32):Point[Local]=
    let a=Turn*u
    let c=cos(a)
    let s=sin(a)
    let taper=sqrt(max(0'f32,1-pow(abs(2*v-1),4)))
    let arch=0.007*ease(0.24,0.32,v)*ease(0.56,0.32,v)
    let width=0.055*taper*(0.92+0.08*sin(8*v+2))
    let y=0.5+0.5*s/pow(max(abs(s),1e-6'f32),0.72)
    localPoint(width*c/pow(max(abs(c),1e-6'f32),0.72),
      arch+(0.023-arch)*y-ankleHeight,(heelReach+toeReach)*v-heelReach),true)
  hide=enamel(vec3(0.046,0.025,0.017),0,0.36)
  rubber=enamel(vec3(0.012,0.009,0.008),0,0.65)
  oxford=patch(40,32,proc(u,v:float32):Point[Local]=
    let a=Turn*u
    let z= -0.067+0.264*v
    let taper=sqrt(max(0.0001'f32,1-pow(abs(2*v-1),4)))
    # Steeper leather heel counter, clearing the hem at the instep.
    let h=(0.046+0.036*ease(0.57,0.30,v))*sqrt(max(0'f32,1-pow(abs(2*v-1),12)))
    localPoint(0.052*taper*(0.92+0.08*sin(8*v+2))*cos(a),
      -0.061+h*(0.48+0.52*sin(a)),z),true)
  hosiery=enamel(vec3(0.023,0.026,0.032),0,0.91)

proc ankleSock*(leg:LegPose,left:bool):Mesh =
  ## In shoe space, join the opening of the shoe to the moving shin.
  ## The lower rings stay inside the leather, the upper ones inside the cuff.
  let back=inverse(leg.footMount(left)).value
  let shin=apply(back,Direction[Local](leg.knee-leg.ankle)).rawVec3
  result=patch(40,16,proc(u,v:float32):Point[Local]=
    let a=Turn*u
    let t=(v-0.30)/0.70
    let toe=vec3(0,t*0.114,0)
    let p=toe+(shin*(0.22*t)-toe)*ease(-0.08,0.21,t)
    let width=0.030+0.003*ease(0,1,t)
    Point[Local](p+vec3(width*sin(a),0,(width+0.006)*cos(a))),true)

type ShoeStyle* {.pure.}=enum oxford, trainer, flat

let
  # Low-cut flat on the existing heel and toe pivots. The instep emerges
  # through the opening above the thinner sole.
  flatSole=shoeSole.deform(proc(p:Point[Local],u,v:float32):Point[Local]=
    localPoint(p.x*0.90,(p.y+ankleHeight)*0.54-ankleHeight,p.z))
  flatUpper=oxford.deform(proc(p:Point[Local],u,v:float32):Point[Local]=
    let rim=0.51+0.29*ease(0.32,0.07,v)+0.35*ease(0.59,0.77,v)
    localPoint(p.x*0.91,(p.y+0.061)*rim-0.072,p.z))
  instep=patch(40,36,proc(u,v:float32):Point[Local]=
    let r=sin(v*PI.float32)
    let z=0.044-0.097*cos(v*PI.float32)
    let height=0.022+0.014*ease(0.12,0.025,z)
    localPoint(0.036*r*cos(Turn*u),-0.040+r*height*0.84*sin(Turn*u),z),true)
  foxing=enamel(vec3(0.68,0.65,0.56),0,0.61)
  canvasUpper=oxford.deform(proc(p:Point[Local],u,v:float32):Point[Local]=
    let vamp=ease(0.19,0.45,v)*ease(0.81,0.52,v)
    localPoint(p.x*1.015,p.y+0.013*vamp*max(0'f32,sin(Turn*u)),p.z))
  laces=block:
    var ties:array[5,Mesh]
    for n,tie in ties.mpairs:
      let z=0.054+0.012*n.float32
      let v=(z+0.067)/0.264
      let h=0.046+0.036*ease(0.57,0.30,v)+0.013*ease(0.19,0.45,v)*ease(0.81,0.52,v)
      tie=sweep(proc(t:float32):Point[Local]=
        let x=2*t-1
        localPoint(x*0.029,-0.059+h*(1-0.14*x*x),z+0.002*x),0.0023,16,6)
    ties

proc lowSock(body:LowerBody,i:int,leg:LegPose,bare=false):Mesh =
  # Lift the ribbing from the actual ankle. Extend the bottom into the
  # shoe in foot space, even with a raised heel.
  let foot=leg.footMount(i==1)
  patch(legCols,10,proc(u,v:float32):Point[Local]=
    let col=round(u*legCols).int
    let j=round(v*10).int-4
    let k=limbMap[i][max(j,0)*legCols+col]
    let radius=if bare:0'f32 elif j==5:0.0034'f32 else:0.002'f32
    let top=Point[Local](body.surface.vertices[k].rawVec3+body.surface.normals[k].rawVec3*radius)
    let bottom=apply(foot,localPoint(0.029*sin(u*Turn),-0.042,0.034*cos(u*Turn)))
    lerp(top,bottom,max(0'f32,-j.float32/4)),true)

proc addFootwear*(art:var Sculpture,site:Mount,beat:WalkBeat,upper,sole,sock:Finish,style=ShoeStyle.oxford,exposed=false) =
  for i,leg in beat.gait.legs:
    let foot=site.child("foot" & $i,leg.footMount(i==1))
    if not exposed:art.put(foot,"sock",leg.ankleSock(i==1),sock)
    if style==ShoeStyle.flat:
      art.put(foot,"upper",flatUpper,upper)
      art.put(foot,"sole",flatSole,sole)
      art.put(foot,"instep",instep,sock)
    elif style==ShoeStyle.trainer:
      art.put(foot,"upper",canvasUpper,upper)
      art.put(foot,"sole",shoeSole,foxing)
      for j,tie in laces:art.put(foot,"lace" & $j,tie,foxing)
    else:
      art.put(foot,"upper",oxford,upper)
      art.put(foot,"sole",shoeSole,sole)

proc addSkirtLegs*(art:var Sculpture,site:Mount,beat:WalkBeat,body:LowerBody,
                   shoes,skin:Finish,style:ShoeStyle) =
  # Carry skin well inside the shortest skirt. The solver still sees the
  # entire pelvis and both legs, including the covered courses.
  const lastRow=legRows-3
  for i in 0..1:
    art.put(site,"bareLeg" & $i,body.surface.panel(limbMap[i].toOpenArray(0,(lastRow+1)*legCols-1),
      legCols,lastRow),skin)
    art.put(site,"ankle" & $i,body.lowSock(i,beat.gait.legs[i],style==ShoeStyle.flat),
      if style==ShoeStyle.trainer:foxing elif style==ShoeStyle.flat:skin else:hosiery)
  art.addFootwear(site,beat,shoes,rubber,(if style==ShoeStyle.flat:skin else:hosiery),style,true)

proc foldedLeg(leg:LegPose,form:TorsoSection):Mesh =
  # Seat cut. Transport the cloth around a circular knee rather than
  # intersecting two standing rings on the inside of a deep bend.
  let shin=unit(leg.knee-leg.ankle)
  let thigh=unit(leg.hip-leg.knee)
  let angle=arccos(clamp(dot(shin,thigh),-1'f32,1'f32))
  if angle<0.01:raise newException(ValueError,"Seat cut needs a bent knee")
  let side=unit(cross(thigh,shin))
  let front=unit(cross(side,shin))
  const radius=0.094'f32
  let inset=radius*tan(0.5*angle)
  let start=length(leg.knee-leg.ankle)-inset
  let stop=start+radius*angle
  let extent=stop+length(leg.hip-leg.knee)-inset
  let a=leg.knee-shin*inset
  let b=leg.knee+thigh*inset
  result=patch(48,96,proc(u,v:float32):Point[Local]=
    let d=0.026+(extent-0.026)*v
    let r=clamp((d-start)/radius,0'f32,angle)
    let axis=front*cos(r)+shin*sin(r)
    let c=if d<start:leg.ankle+shin*d
          elif d>stop:b+thigh*(d-stop)
          else:a+radius*(axis-front)
    let x=sin(Turn*u)
    let z=cos(Turn*u)
    let slack=ridge((d-0.08)/0.065)+ridge((d-start)/0.09)*(0.6-0.4*z)
    let fold=0.0048*slack*sin(126*d+4*x+2*z)+0.0016*cos(5*Turn*u+12*d)
    let width=0.061+0.012*ease(0.04,start,d)+
      (form.thighGirth/Turn-0.062)*ease(stop-0.04,extent,d)+fold
    Point[Local](c+side*(x*width)+axis*(z*(width+0.005*max(z,0'f32)))),true)

proc seatedRise(gait:WalkPose,form:TorsoSection):Mesh =
  let belt=pelvisSpace(gait)
  result=patch(drapeCols,22,proc(u,v:float32):Point[Local]=
    let col=(drapeCols-round(u*drapeCols).int) mod drapeCols
    let waist=form.body[waistRow*drapeCols+col].rawVec3
    let bulge=sqrt(max(0'f32,1-(1-v*1.45)^2))
    let p=apply(belt,localPoint((form.hipBreadth*0.5+0.012)*sin(Turn*u)*bulge,
      (v-0.65)*gait.pelvis[1]*1.5,(0.016+form.seatDepth*0.56*cos(Turn*u))*bulge)).rawVec3
    Point[Local](p+(waist-p)*ease(0.54,1,v)),true)

proc addStride*(art:var Sculpture,site:Mount,beat:WalkBeat,frame:DrapeFrame,cloth:Finish,
                tissue=LegSample(),trousers:TrouserTake=nil,t=Tick(0),shoes=hide,skin=enamel(vec3(0.38,0.19,0.116),0,0.7),
                style=ShoeStyle.oxford) =
  if beat.seated:
    let form=frame.torsoSection
    art.put(site,"seat",seatedRise(beat.gait,form),cloth)
    for i,leg in beat.gait.legs:
      art.put(site,"trouser" & $i,foldedLeg(leg,form),cloth)
    art.addFootwear(site,beat,shoes,rubber,hosiery,style)
    return
  let body=lowerBody(beat,frame,tissue)
  let shell=if trousers==nil:body.trouserShell else:trousers.dressedLegs(body,t)
  art.put(site,"seat",shell.panel(riseMap,riseCols,riseRows),cloth)
  let hem=trousers.legLength.hemRow
  for i in 0..1:
    art.put(site,"trouser" & $i,shell.panel(limbMap[i].toOpenArray(hem*legCols,legSize-1),
      legCols,legRows-hem),cloth)
    if hem>0:
      # Continue a couple of skin courses inside the free opening.
      art.put(site,"bareLeg" & $i,body.surface.panel(limbMap[i].toOpenArray(0,(hem+3)*legCols-1),
        legCols,hem+2),skin)
      let edge=patch(legCols,4,proc(u,v:float32):Point[Local]=
        let j=round(u*legCols).int+hem*legCols
        let k=limbMap[i][j]
        let q=lerp(shell.vertices[k],shell.vertices[limbMap[i][j+legCols]],v*0.48)
        Point[Local](q.rawVec3+shell.normals[k].rawVec3*(0.0008+0.0007*sin(PI.float32*v))),true)
      art.put(site,"legHem" & $i,edge,enamel(cloth.base*0.86,0,0.84))
      art.put(site,"ankle" & $i,body.lowSock(i,beat.gait.legs[i],style==ShoeStyle.flat),
        if style==ShoeStyle.trainer:foxing elif style==ShoeStyle.flat:skin else:hosiery)
  art.addFootwear(site,beat,shoes,rubber,(if style==ShoeStyle.flat:skin else:hosiery),style,hem>0)

proc tuckWrist*(skin:Mesh) =
  # The cast includes 86 mm of forearm for bare wrists. Inside a sleeve
  # taper the hidden extension into the socket, leaving the palm intact.
  for v in skin.vertices.mitems:
    let p=v.rawVec3
    if p[1] < -0.013:
      let w=ease(-0.013,-0.042,p[1])
      let k=1-0.89*w
      v=localPoint(p[0]*k,p[1]+w*(-0.032-p[1])*0.96,p[2]*k)

proc bareWrist(skin:Mesh) =
  # The study forearm ends with a 25 mm radius at local y = -22 mm.
  # Continue the cast through the crease, tapering only the overlap
  # inside the forearm. The sleeve tuck would pinch the exposed joint.
  for v in skin.vertices.mitems:
    let p=v.rawVec3
    if p[1]>=0.012:continue
    let r=sqrt(p[0]*p[0]+p[2]*p[2])
    let blend=ease(0.012,-0.018,p[1])
    let inside=ease(-0.026,-0.049,p[1])
    let k=(1+blend*(0.0255/max(r,0.001'f32)-1))*(1-0.90*inside)
    v=localPoint(p[0]*k,max(p[1],-0.049'f32)+min(0'f32,p[1]+0.049)*0.1,p[2]*k)

func clearThigh(wrist:Pose,skin:Mesh,leg:LegPose,side:float32,frame:HandAnchors,skirt:Mesh):Pose =
  # Sweep a conservative trouser section along the femur. A parabolic
  # outer bound releases the wrist smoothly ahead of and behind the leg.
  # Keep the pivot fixed at the anatomical wrist centre.
  let axes=thighAxes(leg)
  let pivot=apply(wrist,localPoint(0,-0.022,0)).rawVec3
  let root=moveBy(pivot[0],pivot[1],pivot[2])
  let back=moveBy(-pivot[0],-pivot[1],-pivot[2])
  # Use the settled fabric as the stop for passive wrist roll. Restrict
  # the query to nearby samples on this side of the skirt.
  var near:seq[Vec3]
  if skirt!=nil:
    for point in skirt.vertices:
      let q=point.rawVec3
      if side*q[0]>0 and abs(q[2]-pivot[2])<0.26 and abs(q[1]-pivot[1])<0.26:
        near.add q
  var angle=0'f32
  result=wrist
  for pass in 0..3:
    var correction=0'f32
    for v in skin.vertices:
      if v.rawVec3[1] < -0.021:continue
      let p=apply(result,v).rawVec3
      let t=clamp(dot(p-leg.hip,axes.down)/length(leg.knee-leg.hip),0'f32,1'f32)
      let axis=leg.hip+(leg.knee-leg.hip)*t
      let z=dot(p-axis,axes.front)
      # Taper the clearance guard along the femur, with room for cloth and
      # tissue displacement. Bound the ellipse by its tangent in z².
      let thigh=ease(0.43,0.90,1-t*0.5)
      let rx=0.076+(0.25*frame.hipBreadth-0.049)*thigh
      let rz=0.091+(frame.thighGirth/PI.float32-0.126)*thigh
      var need=rx*(1-0.5*(z/rz)^2)-side*(p[0]-axis[0])
      for q in near:
        let dy=q[1]-p[1]
        let dz=q[2]-p[2]
        need=max(need,side*(q[0]-p[0])+0.003-15*dy*dy-9*dz*dz)
      correction=max(correction,need/max(0.045'f32,pivot[1]-p[1]))
    if correction<0.0001:break
    angle=min(0.54'f32,angle+correction)
    result=root*roll(radians(side*angle))*back*wrist

func walkingCurl*(beat:WalkBeat,left:bool):float32 =
  ## Finger closure trails arm reversal. Keep planted gestures unchanged.
  let side=if left:1'f32 else: -1'f32
  let old=side*sin(beat.gait.phase-0.28)
  let loose=side*cos(beat.handPhase-0.44)
  old+(loose-old)*beat.handFollow

type HeldSphere* = object
  active,left:bool
  closure:float32
  radius:Metres

func carrySphere*(closure:float32,left=true,radius=metres(0.036)):HeldSphere =
  ## The open palm and the closed grip use the same local attachment.
  if closure notin 0'f32..1'f32:raise newException(ValueError,"Invalid closure")
  discard ballSocket(radius)
  HeldSphere(active:true,left:left,closure:closure,radius:radius)

func sphereCenter*(grip:HeldSphere,frame:HandAnchors,hang=0'f32):Vec3 =
  if not grip.active:raise newException(ValueError,"No sphere to carry")
  let wrist=frame.wristMount(grip.left,hang)
  apply(wrist,Point[Local](-ballSocket(grip.radius).translationPart)).rawVec3

func swingingAxis*(beat:WalkBeat,axis:Vec3,i:int,weight:float32):Vec3 =
  ## Passive wrist response. Let a directed reach take ownership gradually.
  if weight==0:return axis
  let bent=apply(pitch(radians(-beat.wristPitch[i])),Direction[Local](axis)).rawVec3
  unit(axis+(bent-axis)*weight)

func swingingWrist*(beat:WalkBeat,frame:HandAnchors,left=false):Pose =
  ## Unloaded palm frame. Keep the skeletal wrist fixed and blend out
  ## the passive joint for a directed gesture. Grips own their socket.
  let i=int(left)
  let w=beat.wristWeight*(1-beat.greeting[i])
  if w==0:return frame.wristMount(left,beat.hang)
  var palm=frame
  palm.axis[i]=beat.swingingAxis(frame.axis[i],i,w)
  # Small residual hang and axial rotation follow the solved bend.
  # Local +Y passes through the wrist pivot even on the mirrored hand.
  palm.wristMount(left,beat.hang*(1-0.83*w))*
    yaw(radians(w*clamp(-beat.wristPitch[i]*0.82,-0.16'f32,0.16'f32)))

func trailingDigits*(beat:WalkBeat,hand:HumanHandPose,i:int,weight:float32):HumanHandPose =
  ## Each unloaded digit trails the moving palm with its own motor weight.
  if weight==0:return hand
  const relaxed=fingerPlan:
    thumb 22,21,12,0,12
    index 25,35,14,-3
    middle 31,43,19,0
    ring 36,48,22,3
    little 41,53,26,6
  var weights:array[5,float32]
  for j,w in weights.mpairs:w=weight*beat.digitFollow[i][j]
  result=hand.followDigits(relaxed,weights)

proc walkingHands*(art:var Sculpture,site:Mount,beat:WalkBeat,frame:HandAnchors,skin:Finish,
                   grip=HeldSphere(),trouserGuard=true,exposedWrist=false,skirt:Mesh=nil) =
  for i in 0..1:
    if grip.active and grip.left==(i==1):
      let model=ballGrip(grip.closure,grip.radius,levels=1)
      tuckWrist(model.flesh)
      art.addHand(site.child("hand" & $i,frame.wristMount(grip.left,beat.hang)),model,skin)
      continue
    let side=i.float32*2-1
    let curl=beat.walkingCurl(i==1)
    var hand=defaultHumanHandPose()
    hand.thumbMeta=joint(15,0,8)
    hand.thumbProx=joint(14)
    hand.thumbDist=joint(7)
    hand.indexProx=joint(13+3*curl,-7)
    hand.indexMid=joint(20+3*curl)
    hand.indexDist=joint(8)
    hand.middleProx=joint(16+3*curl)
    hand.middleMid=joint(24+3*curl)
    hand.middleDist=joint(10)
    hand.ringProx=joint(18+3*curl,5)
    hand.ringMid=joint(27+3*curl)
    hand.ringDist=joint(12)
    hand.pinkyProx=joint(21+3*curl,11)
    hand.pinkyMid=joint(30+3*curl)
    hand.pinkyDist=joint(14)
    let wave=beat.greeting[i]
    if wave notin 0'f32..1'f32:raise newException(ValueError,"Invalid greeting")
    let hold=beat.grasp[i]
    if hold notin 0'f32..1'f32:raise newException(ValueError,"Invalid grasp")
    # Free fingers follow the palm at different rates. The closed grip
    # above and a fully authored greeting/grasp below retain complete control.
    if beat.wristWeight>0 and wave<1 and hold<1:
      hand=beat.trailingDigits(hand,i,beat.wristWeight*(1-wave)*(1-hold))
    var wrist=beat.swingingWrist(frame,i==1)
    if wave>0:
      let relax=1-wave
      hand.thumbMeta=joint(15*relax,10*wave,8)
      hand.indexProx=joint(13*relax,-7-3*wave)
      hand.indexMid=joint(20*relax)
      hand.middleProx=joint(16*relax)
      hand.middleMid=joint(24*relax)
      hand.ringProx=joint(18*relax,5+2*wave)
      hand.ringMid=joint(27*relax)
      hand.pinkyProx=joint(21*relax,11+4*wave)
      hand.pinkyMid=joint(30*relax)
      wrist=wrist*yaw(radians((if beat.palmUp[i]: -1.46 else:1.46)*wave))
    if hold>0:
      var fist=defaultHumanHandPose()
      fist.thumbMeta=joint(34,-7,35)
      fist.thumbProx=joint(4)
      fist.thumbDist=joint(39)
      fist.indexProx=joint(44,-11,-9)
      fist.indexMid=joint(62)
      fist.indexDist=joint(37)
      fist.middleProx=joint(60,2,-11)
      fist.middleMid=joint(53)
      fist.middleDist=joint(54)
      fist.ringProx=joint(57,9,-6)
      fist.ringMid=joint(40)
      fist.ringDist=joint(56)
      fist.pinkyProx=joint(34,12,-10)
      fist.pinkyMid=joint(42)
      fist.pinkyDist=joint(32)
      for _,a,b in fieldPairs(hand,fist):
        a=joint(a.flex+(b.flex-a.flex)*hold,
                a.spread+(b.spread-a.spread)*hold,
                a.twist+(b.twist-a.twist)*hold)
    let model=castHand(hand,1)
    if not exposedWrist and (trouserGuard or beat.chain.hz==0):tuckWrist(model.flesh)
    else:bareWrist(model.flesh)
    let clear=if trouserGuard or skirt!=nil:clearThigh(wrist,model.flesh,beat.gait.legs[i],side,frame,skirt) else:wrist
    art.addHand(site.child("hand" & $i,clear),model,skin)
