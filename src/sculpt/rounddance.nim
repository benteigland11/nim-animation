## Turn around a mark, pivot in place and rejoin the same circular path.
import std/math
import ./procession
export procession

type DanceLanding* = object
  overlap,clearance,roll:float32

func danceLanding*(overlap=0.22'f32,clearance=0.048'f32,roll=0.20'f32):DanceLanding =
  ## Shared support as a fraction of one step, ordinary toe clearance
  ## in local metres and toe-first landing angle in radians.
  if not (overlap in 0.14'f32..0.30'f32 and clearance in 0.025'f32..0.085'f32 and
          roll in 0.1'f32..0.26'f32):
    raise newException(ValueError,"Check dance support, toe clearance and landing angle")
  DanceLanding(overlap:overlap,clearance:clearance,roll:roll)

type RoundDance* = object
  sustained:bool
  landing:DanceLanding
  radius,start,step:float32
  steps,pivot,turns:int

func roundDance*(radius,azimuth,secondsPerStep:float32,steps,pivot,turnSteps:int,
                 landing=danceLanding(),sustained=false):RoundDance =
  ## Radius in world metres. Steps counts the travelling footfalls alone.
  ## Sustained phrasing keeps momentum through long reaches and turns.
  if landing.overlap==0 or steps<12 or pivot<2 or pivot>steps-2 or turnSteps<5 or
     secondsPerStep notin 0.25'f32..0.8'f32 or radius<0.95 or
     not isFinite(radius) or radius*Turn/steps.float32>0.56 or not isFinite(azimuth):
    raise newException(ValueError,"Check the circle, step reach and pivot interval")
  RoundDance(sustained:sustained,landing:landing,radius:radius,start:azimuth,step:secondsPerStep,steps:steps,pivot:pivot,turns:turnSteps)

func phrase(d:RoundDance,q:float32):tuple[pos:Vec3,heading:float32] =
  # Ease into a stationary spot turn without a velocity jump.
  let a=d.pivot.float32
  let b=a+d.turns.float32
  func ramp(u:float32):float32 =
    if u <= -0.5:0'f32 elif u>=0.5:u else:0.5*(u+0.5)^2
  func coast(u:float32):float32 =
    # Integral of smoothstep, matching acceleration at both boundaries.
    let v=clamp(0.5'f32+u*0.5,0'f32,1'f32)
    v*v*v*(2-v)+max(0'f32,u-1)
  let travel=if d.sustained:q-coast(q-a)+coast(q-b) else:q-ramp(q-a)+ramp(q-b)
  # Alternate travelling and closing steps. Both feet take their
  # planted marks from the same arc, even as the ribs open out.
  let cadence=(if d.sustained:0.065 else:0.186)*sin(PI.float32*travel*0.5)
  let angle=d.start+Turn*(travel+cadence)/d.steps.float32
  let spin=if d.sustained:
    (coast((q-a-0.65)/1.6)-coast((q-b+0.65)/1.6))*1.6/(b-a-1.3)
    else:ease(a-0.35,b+0.35,q)
  let opening=ease(0,2,travel)*ease(6,3,travel)
  let facing=0.85*opening-0.38*sin(travel*Turn/6)*ease(a-0.8,a-3,travel)
  (vec3(d.radius*sin(angle),0,d.radius*cos(angle)),angle+Turn*(0.25-spin)+facing)

func countAt(d:RoundDance,t:Tick):float32 =
  # Slow near an extended free leg and recover the time on either side.
  # Each window keeps both endpoints fixed and a positive time derivative.
  let beat=t.int64.float32/(48000*d.step)
  result=beat
  for mark in [d.pivot-3,d.pivot+d.turns div 2,d.pivot+d.turns+2]:
    if mark<2 or mark>d.steps+d.turns-2:continue
    let u=clamp((beat-mark.float32)*0.5,-1'f32,1'f32)
    # Let the spin carry through the high hand. A hard suspension here
    # accelerates the entire skeleton twice within the same turn.
    let depth=if not d.sustained:1.25 elif mark==d.pivot+d.turns div 2:0.10 else:0.48
    result-=depth*u*(1-u*u)^3

func centreAt*(d:RoundDance,t:Tick):Vec3 =
  d.phrase(d.countAt(t)).pos

func accent(q,centre,width:float32):float32 =
  let x=(q-centre)/width
  exp(-x*x)

func armArc(d:RoundDance,q,side:float32):tuple[lift,front,curve:float32] =
  # A rounded low carriage, opening through second position and
  # one high asymmetric arc. Reverse the leading hand on the exit.
  let a=q-d.pivot.float32
  let b=a-d.turns.float32
  let ripple=0.5+0.5*sin(1.14*q+0.93*side)
  let early=accent(q,2.35+0.62*side,1.52)
  let fold=accent(a,-1.05,if d.sustained:1.20 else:0.92)
  let dip=accent(a,-5.65,1.25)
  let offer=accent(a,-3.06,1.48)
  let turn=if d.sustained:ease(-1.55,1.62,a)*ease(1.48,-1.26,b)
           else:ease(-1.1,1.22,a)*ease(1.14,-0.85,b)
  let crest=accent(a,(d.turns div 2).float32,1.66)
  let exit=accent(b,2.28,1.67)
  let low=0.36+0.54*ripple+early*(1.17+0.38*side)
  let reach=low+(1.64-0.53*side-low)*offer
  let unwind=reach+(1.51+0.59*side-reach)*exit
  let raised=1.24+0.31*side+crest*(0.61+0.29*side)
  let bowl=if d.sustained:dip+fold-dip*fold else:max(dip,fold)
  result.lift=(unwind+(0.38-unwind)*bowl)*(1-turn)+raised*turn
  result.front=0.18+0.22*sin(q*0.92+side)+0.59*bowl-0.37*(offer+exit)-0.23*turn
  result.curve=0.18+0.15*(1-ripple)+0.39*bowl+0.11*turn

func passThrough(u:float32):float32 =
  # Integrate smoothstep at either end of a constant-speed pass.
  # Both velocity and acceleration vanish against the fixed mark.
  const width=0.24'f32
  let x=min(u,1-u)
  let v=min(x/width,1'f32)
  let travel=(width*v*v*v*(1-0.5*v)+max(0'f32,x-width))/(1-width)
  if u<0.5:travel else:1-travel

func footwork(d:RoundDance,style:WalkStyle,t:Tick,settle:float32):WalkBeat =
  let q=d.countAt(t)
  let path=d.phrase(q)
  let place=moveBy(path.pos[0],0,path.pos[2])*yaw(radians(path.heading))
  let s=style.stageScale
  let toLocal=inverse(place*stretch(s,s,s)).value
  let pulse=q*Turn/2
  let spin=ease(d.pivot.float32-1,d.pivot.float32+1,q)*
    ease((d.pivot+d.turns+1).float32,(d.pivot+d.turns-1).float32,q)
  let sway=cos(pulse)*(if d.sustained:0.65 else:1.0)
  let before=q-d.pivot.float32
  let after=before-d.turns.float32
  let opening=exp(-(((before+3)/1.3)^2))
  let gather=exp(-(((before+1)/0.87)^2))
  let release=exp(-(((after-2)/1.25)^2))
  let floatBeat=exp(-(((before-(d.turns div 2).float32)/1.28)^2))
  let dip=accent(before,-5.65,1.14)
  let lead=accent(before,-3.37,1.53)-accent(after,1.69,1.46)
  let sweep=sin(0.78*q-0.9)
  var pointe:array[2,float32]
  var soles:array[2,Vec3]
  var headings:array[2,float32]
  let start=0.5'f32+0.5*d.landing.overlap
  let finish=2-start
  let load=1-ease(1-start,start,abs(q-2*floor(q*0.5)-1))
  for i in 0..1:
    let side=2*i.float32-1
    let last=2*floor((q-i.float32)*0.5)+i.float32
    let f=q-last
    let u=if f<=start:0'f32 elif f>=finish:1'f32 else:(f-start)/(finish-start)
    let fromStep=d.phrase(last)
    let toStep=d.phrase(last+2)
    func mark(p:tuple[pos:Vec3,heading:float32]):Vec3 =
      p.pos+vec3(cos(p.heading),0,-sin(p.heading))*(side*0.102*s)
    let travel=passThrough(u)
    let foot=mark(fromStep)*(1-travel)+mark(toStep)*travel
    soles[i]=apply(toLocal,Point[Local](foot)).rawVec3
    let lift=16*(u*(1-u))^2
    let trail=lift*(accent(last+1,d.pivot.float32-3,0.58)+
      accent(last+1,(d.pivot+d.turns+2).float32,0.58))
    let sideStep=lift*accent(last+1,2,1.35)
    # The ball of the shoe takes weight first. Let the heel continue
    # down, then peel it up before the toes leave the ground.
    let roll=d.landing.roll
    pointe[i]=roll*(1.4*ease(start-0.36,start+0.14,f)-0.4*ease(1,finish,f))*
      (1-ease(finish,finish+0.34,f))+0.14*lift*spin+0.36*trail
    soles[i][1]=lift*(d.landing.clearance+0.032*spin+0.056*floatBeat)+0.085*trail+0.082*sideStep
    soles[i][0]+=side*(lift*(0.047+0.072*spin)+0.15*sideStep)
    soles[i][2]-=0.145*lift*spin+(if d.sustained:0.40 else:0.53)*trail
    headings[i]=fromStep.heading+(toStep.heading-fromStep.heading)*travel-path.heading
  # The hips initiate the change of direction. The upper spine
  # continues the arc as the hips are already travelling out of it.
  let stance=Stance(turn:0.247*sin(0.78*q-1.24)-0.18*spin+0.16*gather,
    bank:0.084*sweep-0.146*lead+0.058*floatBeat,
    incline:0.041*cos(q*0.75)+0.16*(opening+release)+0.12*gather-0.086*floatBeat+0.107*dip,
    rounding:0.11*(dip+gather),ribSway:0.024*sin(q*0.78-0.28),
    pelvicTurn:0.086*sin(0.78*q+0.08)+0.046*sin(pulse),pelvicBank:0.045*sway-0.037*lead)
  let mid=(soles[0]+soles[1])*0.5
  result=style.plantedBeat(soles,stance,load,settle,
    back=mid[2],phase=pulse,hang=0.08,pelvisMix=0.5,lateralOffset= -mid[0]-0.044*sway,solePitch=pointe,
    soleHeading=headings,extensionReserve=0.008)
  result.placement=place*result.placement

func danceBeat*(d:RoundDance,style:WalkStyle,t:Tick):WalkBeat =
  let q=d.countAt(t)
  let before=q-d.pivot.float32
  let after=before-d.turns.float32
  let gather=exp(-(((before+1)/0.87)^2))
  let floatBeat=exp(-(((before-(d.turns div 2).float32)/1.28)^2))
  let dip=accent(before,-5.65,1.14)
  # Sample the reach ceiling on a fixed 60 Hz clock. Each window covers
  # the landing. Blend their minima to bend early and extend gradually,
  # independent of shutter time, frame rate and seek order.
  const stride=800'i64
  const longWindow=22
  let n=if d.sustained:longWindow else:16
  let base=t.int64-floorMod(t.int64,stride)
  let fraction=(t.int64-base).float32/stride.float32
  var limit:array[2*longWindow+2,float32]
  for i in 0..2*n+1:
    limit[i]=d.footwork(style,Tick(base+(i-n)*stride),0.008).gait.pelvis[1]
  var height,weight:float32
  for i in 0..n+1:
    var low=limit[i]
    for j in i+1..i+n:low=min(low,limit[j])
    let w=max(0'f32,1-((i.float32-fraction-0.5*n.float32)/(0.5*n.float32))^2)
    let kernel=if d.sustained:w*w else:w
    height+=low*kernel
    weight+=kernel
  let drop=style.thigh+style.shin+ankleHeight-height/weight+0.006
  let plie=if d.sustained:
    0.023+0.006*sin(q*Turn/2-0.36)^2+0.078*dip+0.093*accent(before,-1,1.27)+0.035*exp(-((after/1.09)^2))
    else:0.013+0.016*sin(q*Turn/2-0.36)^2+0.092*dip+0.12*gather+0.042*exp(-((after/0.81)^2))
  # Smooth maximum where the directed plié takes over from the reach limit.
  let blend=max(0'f32,1-abs(drop-plie)/0.032)
  result=d.footwork(style,t,min(0.31'f32,max(drop,plie)+0.008*blend*blend))
  template stance:untyped=result.stance
  var wrists,openingHand:array[2,float32]
  for i in 0..1:
    let side=i.float32*2-1
    # Delays are in seconds, so a slow turn still has responsive hands.
    template sample(lag:float32):untyped=d.armArc(d.countAt(Tick(t.int64-int64(lag*48000))),side)
    let clavicle=sample(-0.055)
    let elbow=sample(0)
    let palm=sample(0.086)
    let fingers=sample(0.163)
    let blade=ease(0.25,2.32,clavicle.lift)
    stance.shoulders[i]=shoulderPose(0.24*blade,0.145*clavicle.front).coupleShoulder(1).
      followShoulder(vec3(0,0,0.54*blade))
    let arc=0.19*sin(0.96*q+side)+0.34*floatBeat-0.44*(gather+dip)
    stance.arms[i]=ArmPose(outward:elbow.lift-0.137,
      carry:palm.lift+arc+0.07,swing:elbow.front,flexion:palm.curve)
    wrists[i]=clamp(1.38*(fingers.lift-palm.lift)+0.25*sin(0.93*q+side),-0.46'f32,0.46'f32)
    openingHand[i]=0.06+0.43*ease(0.34,2.21,fingers.lift)
  result.wristWeight=0.87
  for i in 0..1:
    result.greeting[i]=openingHand[i]
    result.wristPitch[i]=wrists[i]
    for j,x in result.digitFollow[i].mpairs:
      x=(0.17+0.48*(dip+gather))*(0.74+0.23*sin(q-0.23*j.float32))
