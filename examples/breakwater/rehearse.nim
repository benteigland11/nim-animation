## A single sound pass at the simulation rate, independent of shutter samples.
## Emits ONLY compile-time typed `BreakwaterRigActuator` & `BreakwaterRigContact` symbols
## declared in `sound_rig.nim` — making video<->audio drift a compile-time error!
import std/[os,json]
import sculpt/foley
import ./loose_sand
from ./deck import deckAt,tailDraw,railSeats,packSeat,ribLocks,edges
from ./appliance import lockerDrives
import ./[blocking,machine,lenses,banks,deployment,powerclock,carriages,sound_rig,fascia,hoist]

let take=machine.machine.readRigid(paramStr(1))
let inspect=paramCount()==3 and paramStr(3)=="pump"
let beats=if inspect:workshop else:story
let wide=paramCount()==3 and paramStr(3) notin ["pump","sand"]
let timeline=if wide:story.plan.singleAngle(masterAngle(paramStr(3))) else:beats.plan
let duration=beats.finish.frame*2000
var stage=soundStage(Tick(duration))
let desert=wide or (paramCount()==3 and paramStr(3)=="sand")
let loaded=if desert:take.onSand() else:nil
var prev=if desert:loaded.inSand(Tick(0)) else:take.deploy(Tick(0))
const dt=machine.machine.stepTicks
for i in 0..<(duration div dt):
  let t=Tick(i*machine.machine.stepTicks)
  let sample=timeline.actionAt(t)
  let previous=timeline.actionAt(Tick((i-1)*dt))
  let screen=int64(sample.aux).float32/2000
  let prior=int64(previous.aux).float32/2000
  let stamp=sample.source
  let before=int64(previous.source).float32/2000
  let f=int64(stamp).float32/2000
  template crosses(mark:float32):bool=before<mark and f>=mark
  let p=if desert:loaded.inSand(t) else:take.deploy(stamp)
  let c=camera(p,f,int64(t).float32/2000,sample.angle,inspect)
  let mic=listener(c.eye,c.aim)
  template drive(id:BreakwaterRigActuator,v:float32,part:Pose) =
    stage.control($id,t,v,mic,Point[World](p.pos(part)))
  template driveSided(side:RigSide,id:BreakwaterRigActuator,v:float32,part:Pose) =
    stage.control(side.sided($id),t,v,mic,Point[World](p.pos(part)))
  template hit(id:BreakwaterRigContact,v:float32,part:Pose) =
    stage.impact($id,t,v,mic,Point[World](p.pos(part)))
  func speed(a,b:Pose):float32 =
    length(a.translationPart-b.translationPart)*(48000'f32/machine.machine.stepTicks.float32)
  proc latch(bank:FoldBank,prior,current:float32,at:Pose) =
    if current<=prior:return
    let a=bank.foldAt(prior)
    for j,leaf in bank.foldAt(current):
      if a[j].progress<1 and leaf.progress>=1:
        hit(evRatchet,if current>=1 and prior<1:0.71'f32 else:0.19'f32,at)
  let hz=48000'f32/dt.float32
  let foot=p.sides[starboard].foot
  let rolling=p.roadState.speed/approachRun.speed
  let throttle=if desert:rolling*(1-phase(f,71,80)) else:
    (1-phase(f,58,76))*(0.32+0.68*rolling-0.14*phase(f,36,43))
  drive(avDiesel,throttle,p.cab)
  drive(avAir,pulse(f,40,46,73)+0.61*pulse(f,117,122,134)+0.56*pulse(f,196,200,221),foot)
  drive(avSuspension,abs(p.squat-prev.squat)*240,p.cab)
  # The listener hears the actual contact speed through the time ramp.
  let roadSpeed=if i==0:p.roadState.speed else:abs(p.roadState.remaining-prev.roadState.remaining)*hz
  let tireSpray=roadSpeed*(0.29+0.11*p.roadState.pressure)
  # Chassis / brace load torsion groan driven by brace load rate + lateral transfer acceleration
  let stressRate = abs(p.brace.load - prev.brace.load) * hz +
                   abs(p.transfer.speed[0] - prev.transfer.speed[0]) * hz
  let stressPart = if p.brace.engaged > 0'f32: p.sides[starboard].fore else: p.cab
  drive(avStress,stressRate+2.4*abs(p.skid.rate),stressPart)
  drive(avBoom,speed(p.cab,prev.cab),p.cab)
  drive(avAnkle,speed(foot,prev.sides[starboard].foot),foot)
  let pump=p.cab*pumpOrigin.shift
  let rise=hoistAt(port,screen).travel
  let lastRise=hoistAt(port,prior).travel
  let beam=pump*moveBy(0,lockY+rise,axisZ)
  # Feed the sampler in strokes per second. A short latch can run
  # harder than the cab even though the shaft moves fewer metres.
  drive(avHoist,abs(rise-lastRise)*hz/pitchY,beam)
  if rise>=pitchY and lastRise<pitchY:hit(evBuffer,1.42,beam)

  for side in RigSide:
    let s=side.signOf
    driveSided(side,avTireSpray,tireSpray,p.sides[side].wheels[1])
    let carriage=pump*gatePose(screen,s)
    let travel=gateOpen(screen,s)+gateKick(screen,s)-gateOpen(prior,s)-gateKick(prior,s)
    driveSided(side,avDoor,abs(travel)*(48000'f32/dt.float32),carriage)
    let bolt=hoistAt(side,screen).withdrawal
    let oldBolt=hoistAt(side,prior).withdrawal
    let position=pump*moveBy(s*(pinTip+bolt),lockY,axisZ)
    driveSided(side,avBolt,abs(bolt-oldBolt)*hz/pinTravel,position)
    if bolt>=pinTravel and oldBolt<pinTravel:hit(evDetent,0.87,position)
    if bolt<=0 and oldBolt>0:hit(evPinSeat,1.38,position)
    if gateOpen(screen,s)>=1 and gateOpen(prior,s)<1:
      hit(evBuffer,1.22,carriage)
    let now=derrick(f,side)
    let last=derrick(before,side)
    let head=p.cab*now.stages[2]*moveBy(0,0,-0.669)
    driveSided(side,avSlide,speed(now.stages[2],last.stages[2]),head)
    if now.unlock>=1 and last.unlock<1:hit(evCatch,0.83,head)
    let aBoom=boomFrame(before,side)
    let bBoom=boomFrame(f,side)
    let equipment=deckAt(side,f)
    if tailDraw.seats(aBoom,bBoom):hit(evRatchet,0.53,equipment.shutters[^1])
    for j,stroke in railSeats:
      if stroke.seats(aBoom,bBoom):hit(evSkinLock,0.55,equipment.trays[j+1])
    for j,r in edges:
      if r.seats(aBoom,bBoom):hit(evFinLock,0.29,equipment.spurs[j])
    for j,r in lockerDrives:
      if r.seats(aBoom,bBoom):
        let carrier=[p.sides[side].fore,p.sides[side].thigh,p.sides[side].shin][j]
        hit(evRatchet,0.47,carrier)
    for j,r in ribLocks:
      if r.seats(aBoom,bBoom):hit(evPinSeat,0.33+0.04*j.float32,equipment.shutters[j])
    if packSeat.seats(aBoom,bBoom):hit(evBuffer,0.93,equipment.trays[0])
    for j,r in telescope:
      if r.seats(aBoom,bBoom):
        hit(evPinSeat,[0.66'f32,0.92,1.25][j],p.cab*now.stages[j])
    for j,r in raiseBoom:
      if r.seats(aBoom,bBoom):
        hit(evBuffer,[1.6'f32,1.92,1.45][j],p.cab*now.bearing)
    if nozzle.seats(aBoom,bBoom):hit(evCatch,0.91,head)
    if dropBoom.seats(aBoom,bBoom):hit(evDetent,1.2,p.cab*now.bearing)
    let local=drives[side]
    let limb=p.sides[side]
    for i,r in glassLift:
      if r.seats(glassFrame(before,s),glassFrame(f,s)):
        hit(evFinLock,0.38,p.cab*moveBy(s*[0.53'f32,1.58,2.19][i],1.34,1.76))
    if glassDock.seats(before,f):hit(evSkinLock,0.64,p.cab*moveBy(s*0.7,1.33,1.24))
    for pipe in local.collars:
      if pipe[^1].seats(before,f):hit(evPinSeat,0.32,p.cab*moveBy(s,1.24,-0.8))
    for row in local.guards:
      if row[^1].seats(before,f):hit(evDetent,0.34,limb.shin)
    if local.mantle.seats(before,f):hit(evCatch,1.83,limb.arm)
    if local.sleeve.seats(before,f):hit(evPinSeat,0.82,limb.fore)
    if local.knee.seats(before,f):hit(evCatch,1.08,limb.thigh)
    if local.shin.seats(before,f):hit(evDetent,0.71,limb.shin)
    for i,r in local.ribs:
      if r.seats(before,f):
        hit(evSkinLock,0.42,p.cab.ribPivot(side,i).shift)
    for j,wheel in p.sides[side].wheels:
      latch(shield,wheelPhase(before,s,j),wheelPhase(f,s,j),wheel)
    let a=conversion(before,side)
    let b=conversion(f,side)
    let glass=p.cab*b.glass.pose
    # The big shutters also vent after the stride. Sample the same
    # stroke as the fitted leaves and stop counting on the first seat
    # so the spring rebound cannot trigger another train of clicks.
    if crosses(drawSeat(s)):
      hit(evSkinLock,0.65,glass)
    elif f<drawSeat(s):
      latch(shutter,shutterAt(prior,before,s),shutterAt(screen,f,s),glass)
    template snap(plan:PanelPeel,base:Pose,level:float32,id:BreakwaterRigContact) =
      if plan.stops(prior,screen):
        hit(id,level,base*plan.pivotAt(seconds(screen/24)).shift)
    for j in 0..7:snap(side.grilleFin(j),carriage,0.13,evFinLock)
    for j in 0..1:snap(side.grilleLock(j),carriage,0.47,evSkinLock)
    for k in NosePart:
      let mount=case k
        of innerPane,outerPane:glass
        of corner:p.cab
        else:p.cab*b.lamp.pose
      snap(side.piece(k),mount,if k==corner:0.89'f32 else:0.36'f32,evSkinLock)
    template clicks(strokes:untyped,mount:Pose,ev:BreakwaterRigContact) =
      for j,k in strokes:
        if k.latched(before,f):
          hit(ev,if j==strokes.high:0.75'f32 else:0.36'f32,mount)
    clicks(canopy[ord(side)],p.cab*moveBy(s*1.15,1,0),evRoofLock)
    clicks(cuffs[ord(side)],p.sides[side].fore,evCuffLock)
    clicks(gills[ord(side)],p.helmet*moveBy(s*0.55,0.4,0),evGillLock)
    template seat(old,new:untyped,mount:Pose,impulse:float32) =
      if new.atDetent and not old.atDetent:hit(evDetent,0.55*impulse,mount*new.pose)
      if old.progress<1 and new.progress>=1:hit(evCatch,impulse,mount*new.pose)
    seat(a.lamp,b.lamp,p.cab,1.74)
    seat(a.hatch,b.hatch,p.cab,0.94)
    seat(a.glass,b.glass,p.cab,1.19)
    seat(a.tank,b.tank,p.sides[side].thigh,1.08)
    let shin=conversion(f-7,side).tank
    seat(conversion(before-7,side).tank,shin,p.sides[side].shin,0.98)
    # Use travel relative to the rail so a seated carriage goes quiet
    # even when its parent is moving.
    template motor(id:BreakwaterRigActuator,k:untyped,span:float32) =
      driveSided(side,id,(b.k.progress-a.k.progress)*(48000'f32/dt.float32)*span,p.cab*b.k.pose)
    motor(avTraverse,lamp,2.8)
    motor(avWindow,glass,1.9)
    motor(avHatch,hatch,2.2)
    let arm=p.sides[side].fist
    if side==starboard and p.brace.planted:
      # The sliding sound stops as the bearing sets. The ram keeps working.
      if desert:
        let slip=if prev.brace.planted:speed(p.body*arm,prev.body*prev.sides[side].fist) else:0'f32
        drive(avPalmDrag,slip*p.skid.drag*0.061,arm)
      driveSided(side,avDrive,speed(p.body*p.sides[side].fore,
        prev.body*prev.sides[side].fore),p.sides[side].fore)
    else:
      driveSided(side,avDrive,speed(arm,prev.sides[side].fist),arm)
    if wheelPhase(before,s,0)==0 and wheelPhase(f,s,0)>0:hit(evRelease,1.4,p.sides[side].wheels[0])
    # Visual-locked spark skids matching runoff.nim verbatim (f72 wheel lock, f118 boot skid)
    if crosses(72):hit(evSparkSkid,1.35,p.sides[side].wheels[0]*moveBy(s*0.09,0.24,0.22))
    if crosses(118):hit(evSparkSkid,1.55,p.sides[side].foot*moveBy(s*0.512,0.045,0.64))
  if p.brace.planted and not prev.brace.planted:
    hit(evPalm,3.8,p.sides[starboard].fist*moveBy(0,-palmHeight,0))
  if prev.brace.planted and not p.brace.planted:
    hit(evUnload,0.85,p.sides[starboard].fore)
  for side in RigSide:
    let shoe=p.sides[side].foot
    let roll=gather[side]
    if int64(previous.source)<int64(roll.toe) and int64(stamp)>=int64(roll.toe):
      hit(evPlant,(if side==port:(if desert:5.5'f32 else:2.9'f32) else:4.2'f32),shoe*toeEdge.shift)
    if int64(previous.source)<int64(roll.heel) and int64(stamp)>=int64(roll.heel):
      hit(evPlant,(if side==port:3.6'f32 else:5.2'f32),shoe*heelEdge.shift)
  for mark in [55'f32,61]:
    if prior<mark and screen>=mark:hit(evCatch,0.85,pump)
  if crosses(85):hit(evCatch,2.2,p.sides[port].arm)
  if crosses(126):hit(evCatch,1.7,p.cab)
  if visorLift.seats(before,f):hit(evBuffer,1.64,p.helmet)
  for stroke in opticIndex:
    if stroke.seats(before,f):hit(evCatch,0.78,p.helmet)
  if crosses(118):hit(evRelease,1.4,foot)
  if crosses(135):hit(evPower,1,p.helmet)
  if crosses(158) or crosses(166):hit(evCatch,1.25,p.sides[starboard].fist)
  if ankleLock.seats(before,f):hit(evPlant,9,foot)
  if crosses(203):hit(evCatch,2.5,p.cab)
  prev=p
createDir(paramStr(2))
writeFile(paramStr(2)/"sounds.json",$stage.cueSheet)
# Publish named ranges and shot boundaries for review & audio audit tools. All intervals are half-open.
var shotsJson = newJArray()
var shotStart = 0
var shotAngle = timeline.actionAt(Tick(0)).angle
for frameIdx in 1 ..< beats.finish.frame:
  let ang = timeline.actionAt(Tick(frameIdx * 2000)).angle
  if ang != shotAngle:
    shotsJson.add %*{"name": $shotAngle, "start": shotStart, "end": frameIdx}
    shotStart = frameIdx
    shotAngle = ang
shotsJson.add %*{"name": $shotAngle, "start": shotStart, "end": beats.finish.frame}

writeFile(paramStr(2)/"edit.json", $(%*{
  "mode": (if inspect:"pump" elif wide:"wide" else:"full"),"fps":24,
  "lift":[beats.brace.frame,beats.upright.frame],
  "grille":[beats.release.frame,beats.brace.frame],
  "marks":[0,beats.brake.frame,beats.brace.frame,beats.press.frame,
           beats.transfer.frame,beats.upright.frame,beats.awake.frame,
           beats.stride.frame,beats.finish.frame-1],
  "shots": shotsJson}))
