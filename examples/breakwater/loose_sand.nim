## Use the same loaded pose for the ground, the camera and the dressed rig.
import std/strutils
import sculpt/[sandbed,loadbank]
import ./[blocking,powerclock,armor,rockers]
export sandbed

const
  handBed* = sandBed(vec3(3.67,0,0.53),159,251,0.020,31,0.48)
  strideBed* = sandBed(vec3(-0.95,0,ankleZ+1.72),177,251,0.034,33,0.65)

func contactTick(mark:Tick):Tick =
  # Round up on the same 240 Hz contact grid as the sound pass.
  for step in story.brace.frame*10..story.rise.frame*10:
    let t=Tick(step*200)
    if int64(mechanismTick(t))>=int64(mark):return t
  raise newException(ValueError,"Bearing never meets the bed")

const
  palmTouch* = contactTick(outrigger.touch)
  palmStop* = Tick(int64(palmTouch)+9*2000)
  chassisStop* = Tick(int64(palmTouch)+14*2000)
  strikeSpeed* = 0.80'f32*approachRun.speed
  approach = brakeRun(approachRun.speed,Tick(49*2000),palmTouch,
                      Tick(6*2000),duneBend,duneStraight)
  handBrake*:SkidBrake = skidBrake(approach,palmTouch,chassisStop,Tick(2*2000),
    Tick(8500),strikeSpeed,outrigger.mark[0],2.47,0.56)
  # The palm turns into the skid and locks five frames before the stop.
  # Leave enough travel in the shoulder for the chassis to pass the wrist.
  handCatch*:SkidCatch = handBrake.skidCatch(palmStop,Tick(2*2000),
    outrigger.mark,16.75'f32*Turn/360)

  toeStrike* = contactTick(gather[port].toe)
  turnStop* = Tick(int64(toeStrike)+6*2000)
  recovery*:TurnCatch = handBrake.turnCatch(palmStop,toeStrike,turnStop,0.32)

checkHandoff(handCatch,recovery,contactTick(outrigger.release),minEntry=0.8,minCarry=0.30)

func inSand*(take:RigidTake,t:Tick):Deployment =
  let source=mechanismTick(t)
  let f=float32(int64(source))/2000
  let palm=0.154*phase(f,float32(int64(outrigger.touch))/2000,79.6)*
    (1-phase(f,float32(int64(outrigger.release))/2000,98))
  let toe=int64(gather[port].toe).float32/2000
  let heel=int64(gather[starboard].heel).float32/2000
  let load=0.062*phase(f,toe,toe+5)+0.053*phase(f,heel,heel+4)
  var grip=handCatch.catchAt(t)
  let turn=recovery.turnAt(t,grip.chassis)
  grip.chassis.angle=turn.angle
  grip.chassis.rate=turn.rate
  take.deploy(source,palm,load,grip,loose=true,toGo=turn.remaining)

# Independent clearances account for the crowned pad and staggered stops.
const
  palmDrive=loadBank([0.034'f32,0.002,0.017,0.053],0.19,0.32,0.145,93,3.6,3120)
  bootDrive=loadBank([0.051'f32,0.024,0.002,0.014,0.044],0.126,0.37,0.088,74,2.9,4480)
  endTick=Tick((filmFrames-1)*2000)

type
  ContactTake* = ref object
    base*:RigidTake
    fingers:LoadReplay[4]
    toes:array[RigSide,LoadReplay[5]]
  Interdune* = object
    hand*,boots*:SandReplay

proc onSand*(take:RigidTake,locked=false):ContactTake =
  result=ContactTake(base:take)
  if locked:return # Leave the same kit installed with all rockers at rest.
  result.fingers=palmDrive.bakeLoad(endTick,proc(t:Tick):array[4,float32]=
    let p=take.inSand(t)
    if p.brace.engaged<0.84:return
    let f=int64(mechanismTick(t)).float32/2000
    for i in 0..3:
      let digit=digitPose(1,f,p.open,p.brace.engaged,i,0,true)
      let pad=p.sides[starboard].fist*digit[2]*moveBy(0,-0.0985,-0.19)
      result[i]= -p.pos(pad)[1])
  for side in RigSide:
    result.toes[side]=bootDrive.bakeLoad(endTick,proc(t:Tick):array[5,float32]=
      let p=take.inSand(t)
      let foot=p.sides[side].foot
      for i in 0..4:
        let pad=foot*moveBy((i.float32-2)*0.161,-1.05,-0.67)
        result[i]= -p.pos(pad)[1])

func inSand*(take:ContactTake,t:Tick):Deployment =
  result=take.base.inSand(t)
  for side in RigSide:
    result.sides[side].contactKit=true
    if take.toes[side]!=nil:result.sides[side].toeLoad=take.toes[side].strokeAt(t)
  if take.fingers!=nil:result.sides[starboard].fingerLoad=take.fingers.strokeAt(t)

proc impressions*(take:ContactTake):Interdune =
  # Sample dressed contacts, including the actual moving rolled guard and
  # shutter rims. The set, loose grains and dust can't stamp themselves.
  proc contacts(t:Tick,hand:bool):seq[SandPress] =
    let p=take.inSand(t)
    if hand and p.brace.engaged<0.8:return
    if not hand and p.lift<=0:return
    var a:Sculpture
    a.dress(p,int64(mechanismTick(t)).float32/2000,rigFrame(t))
    for part in a.pieces:
      let key=string(part.id)
      if hand:
        if "/starboard/claw/" notin key and "/starboard/locker0/" notin key:continue
      elif "/boot/" notin key and "/guard/" notin key:continue
      result.add sandPress(part)
  proc sweep(frame:int):Vec3 =
    let t=Tick(frame*1000)
    if int64(t)>=int64(palmTouch):result=handCatch.catchAt(t).velocity
  result.hand=handBed.bakeSand(filmFrames*2,48,
    proc(f:int):seq[SandPress]=contacts(Tick(f*1000),true),sweep)
  result.boots=strideBed.bakeSand(filmFrames,24,proc(f:int):seq[SandPress]=contacts(Tick(f*2000),false))

proc impressions*(take:RigidTake):Interdune=take.onSand.impressions()
