## The fight, played by the sound rigs the two machines already have: Breakwater's
## contacts, hydraulics and diesel, and the GT's V8, servos and locks. A third small rig
## holds what neither owns: armour meeting armour, bodywork folding and a road breaking.
##
## Every joint that moves is played too, from joints.nim: what lets it go, a motor whose
## pitch is its real speed, and the stop. A transformation is played off its real panels.
##
## Library recordings are only ever heard through a rig: slowed for size and cut short.
## Played raw, a hull gong is a gong and a ratchet wrench is a plastic toy. Slowing is what
## makes them big. Filtering their top away instead leaves nothing: they live above 5 kHz.
##
## voices CUES.json DIR writes stereo float stems for mix.py:
##   engines  machines  street   and   blows, the one hit each passage is about
## --action FOLEY_DIR uses the contact-independent movement rig for Underdog.
## It writes truckMotion, gtMotion, engines, v8 and diesel plus the shared beats.
import std/[json,math,os,strutils,tables,algorithm,random,sequtils]
import ../../cg/universal_foley_sampler_nim/src/foley_sampler_lib
import ../../cg/universal_engine_acoustics_nim/src/engine_acoustics_lib as motors
import ../../cg/universal_transform_acoustics_nim/src/transform_acoustics_lib as ta
from ../breakwater/sound_rig import BreakwaterRig
from ../breakwater/truck_engine import RescueV8
from ../ford_gt/apex_sound import ApexGtRig,FordGtV8,addEatonSuperchargerWhine
from ./movement import movement, winch, turbine
from ./joints import HeavyJoints,LightJoints

const rate=48000
bindFoleyCatalog(Atom,staticRead("../../departments/sound-design/foley_lib/catalog.json"))

defineAcousticRig StreetRig, Atom:
  environment:
    ground = surfDryConcrete
    roomWet = 0.05
    roomDecay = 0.24
    roomDampHz = 4200.0
    rangeRefM = 11.0
    rangeOffsetM = 6.5
    duckActuatorsDb = -4.0
    slapbackDelayMs = 84.0
    slapbackWet = 0.05
    distanceWetScale = 0.012
  # Something heavy dragged over asphalt: grit, then stressed plate.
  actuator avGrind, space = msWorldSpeed, speedThreshold = 0.05:
    grain faCafeClothRustleSwish,  rate = 0.36, gain = 0.80, grainSec = 0.26, pitchDepth = 0.26, lpHz = 2600.0, hpHz = 130.0
    grain faCafeClothBrushSoft,    rate = 0.30, gain = 0.70, grainSec = 0.30, pitchDepth = 0.24, lpHz = 1900.0, hpHz = 90.0
    grain faMechHandleCreakClick2, rate = 0.42, gain = 0.34, grainSec = 0.24, pitchDepth = 0.20, lpHz = 2200.0, hpHz = 160.0
  # Armour into armour. A slammed vault, not a struck bell.
  contact evArmour, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    layer faMechHeavyDoorSlam1, rate = 0.38, gain = 1.05, span = 0.30, lpHz = 2600.0
    roundRobin @[faMechHydraulicClunk1, faMechHeavyLockImpact, faMechHydraulicClunk2], rate = 0.46, gain = 0.66, span = 0.22, delay = 0.004, lpHz = 2600.0
    roundRobin @[faMechMetalClang2, faMechMetalClang1, faMechMetalClang4], rate = 0.44, gain = 0.40, span = 0.11, delay = 0.003, hpHz = 140.0, lpHz = 3200.0
    layer faMechHeavyDoorSlam2, rate = 0.46, gain = 0.52, span = 0.20, delay = 0.038, lpHz = 2800.0
    seismic 0.66
  # Lesser knocks while they are locked together.
  contact evKnock, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    roundRobin @[faMechHydraulicClunk2, faMechHeavyLockImpact, faMechHydraulicClunk1], rate = 0.52, gain = 0.62, span = 0.18, lpHz = 2400.0
    layer faMechLatchSlamTight, rate = 0.50, gain = 0.34, span = 0.12, delay = 0.006, lpHz = 2200.0
    seismic 0.26
  # Plate buckling after the hit has landed.
  contact evCrush, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    roundRobin @[faCafeChairCreak2, faMechHandleCreakClick2], rate = 0.40, gain = 0.60, span = 0.24, lpHz = 2600.0, hpHz = 110.0
    layer faMechPneumaticBurst2, rate = 0.42, gain = 0.44, span = 0.16, delay = 0.02, lpHz = 1800.0
    layer faOutdoorsGravelStepCrisp, rate = 0.42, gain = 0.34, span = 0.20, delay = 0.03, lpHz = 2400.0, hpHz = 120.0
  # A road slab letting go, after the stone in fracture-vfx.
  contact evRoad, fromSurface = surfDrySteel, toSurface = surfDryConcrete:
    layer faMechHeavyDoorSlam2, rate = 0.42, gain = 0.82, span = 0.24, lpHz = 2200.0
    layer faOutdoorsGravelStepCrisp, rate = 0.40, gain = 0.95, span = 0.26, delay = 0.010, hpHz = 90.0, lpHz = 2900.0
    layer faOutdoorsGravelStepCrisp, rate = 0.56, gain = 0.52, span = 0.24, delay = 0.085, hpHz = 120.0, lpHz = 2600.0
    layer faOutdoorsThunderRumbleBed, rate = 0.80, gain = 0.70, span = 0.70, delay = 0.012, lpHz = 300.0
    seismic 0.80
  # One slab or lump landing, and the grit that runs out after it.
  contact evStone, fromSurface = surfGravel, toSurface = surfDryConcrete:
    roundRobin @[faOutdoorsGravelStepCrisp, faCafeCafeDoorClose2, faOutdoorsGravelStepCrisp, faCafeCafeDoorClose1], rate = 0.38, gain = 0.80, span = 0.12, lpHz = 1900.0
    layer faCafeWoodKnock2, rate = 0.40, gain = 0.30, span = 0.08, delay = 0.004, lpHz = 1100.0
    seismic 0.16
  contact evGrit, fromSurface = surfGravel, toSurface = surfDryConcrete:
    layer faCafeClothBrushSoft, rate = 0.34, gain = 0.62, span = 0.40, lpHz = 2400.0, hpHz = 130.0
    layer faOutdoorsGravelStepCrisp, rate = 0.50, gain = 0.30, span = 0.30, delay = 0.09, lpHz = 2200.0, hpHz = 150.0
  # Air moved by an arm the size of a lorry.
  contact evSwing, fromSurface = surfAir, toSurface = surfAir:
    layer faCafeClothRustleSwish, rate = 0.46, gain = 0.80, span = 0.34, lpHz = 1300.0, hpHz = 90.0

func lerp(a,b,u:float64):float64=a+(b-a)*u
func dried(rig:AcousticRigSpec,slow=1.0):AcousticRigSpec =
  ## The same machine on a dry street, further off and in the middle of a fight. No
  ## harbour, no splash, no drones, and nothing left to ring.
  result=rig
  result.groundSurface=surfDryConcrete
  result.ambience.setLen 0
  result.roomWet=0.05
  result.slapbackWet=0.05
  for v in result.contacts.mvalues:
    v.splashGain=0
    var kept:seq[ContactLayerSpec]
    for l in v.layers:
      if "gong" in l.atomKeys[0] or "drone" in l.atomKeys[0]:continue
      var k=l
      let small="ratchet" in k.atomKeys[0] or "clang" in k.atomKeys[0] or "bolt" in k.atomKeys[0] or "switch" in k.atomKeys[0]
      if small:
        # Hand tools. Slow them until they could be this big, and keep them behind.
        k.rate*=0.62
        k.gain*=0.70
        k.lpHz=min(5600.0,(if k.lpHz>30:k.lpHz else:5600.0))
        k.hpHz=min(k.hpHz,180.0)
      elif k.lpHz<30 or k.lpHz>6500:k.lpHz=6500
      k.rate*=slow
      if k.spanSec<=0 or k.spanSec>0.34*k.rate/0.44:k.spanSec=0.34*k.rate/0.44
      kept.add k
    v.layers=kept
  for v in result.actuators.mvalues:
    for g in v.grains.mitems:
      if "ratchet" in g.atomKey:
        g.rate*=0.55
        g.lpHz=7500
      g.rate*=slow

const
  Truck=ta.MechSpec(name:"Breakwater",massScale:2.30,metalBrightness:0.80,servoBaseHz:185,servoGain:0.5,ratchetPitchScale:0.9,
    ratchetGain:0,plateGain:0.8,scrapeGain:0.88,pneumaticGain:0.55,subWeight:0.92,morphGain:0.6,roomWet:0,roomDecay:0.28)
  Racer=ta.MechSpec(name:"GT",massScale:1.55,metalBrightness:0.95,servoBaseHz:245,servoGain:0.48,ratchetPitchScale:1,
    ratchetGain:0,plateGain:0.78,scrapeGain:0.82,pneumaticGain:0.56,subWeight:0.96,morphGain:0.6,roomWet:0,roomDecay:0.24)

type
  Stem=foley_sampler_lib.StereoPcm
  Part=object
    ## What one rig is asked to play.
    rig:AcousticRigSpec
    controls,impacts:JsonNode
  Hit=object
    t,weight,d,pan:float64
    kind:string

if paramCount()<2:quit "voices CUES.json DIR [--split | --action FOLEY_DIR]"
let action=paramCount()==4 and paramStr(3)=="--action"
let splitMix=paramCount()==3 and paramStr(3)=="--split"
if paramCount()>2 and not (action or splitMix):quit "Use --split or --action FOLEY_DIR"
let cue=parseFile(paramStr(1))
let fps=cue["fps"].getInt
let frames=cue["frames"].getInt
let size=frames*rate div fps
var dice=initRand(8)

func flat(n:JsonNode):seq[float64] =
  for v in n:result.add v.getFloat
let source=cue["source_s"].flat
proc screen(t:float64):float64 =
  ## When a moment of the fight is on screen.
  if t<=source[0]:return (t-source[0])
  if t>=source[^1]:return (frames-1)/fps+(t-source[^1])
  let k=source.upperBound(t)-1
  (k.float64+(t-source[k])/(source[k+1]-source[k]))/fps.float64
proc pace(i:int):float64 =
  ## Fight seconds per screen second. Under 1 in slow motion.
  let k=clamp(i,1,frames-2)
  (source[k+1]-source[k-1])*fps.float64/2
proc shown(t:float64):bool=t>=source[0] and t<=source[^1]

proc blank():Stem=Stem(sampleRate:rate,left:newSeq[float64](size),right:newSeq[float64](size))
proc add(a:var Stem,b:Stem|motors.StereoPcm|ta.StereoPcm,gain=1.0,start=0) =
  for i in 0..<min(size-start,b.left.len):
    a.left[start+i]+=gain*b.left[i]
    a.right[start+i]+=gain*b.right[i]
proc part(rig:AcousticRigSpec):Part=Part(rig:rig,controls:newJObject(),impacts:newJArray())
func voice(id:string):string=toLowerAscii(id[2]) & id[3..^1] ## evBootPlant is stored as bootPlant.
proc hit(p:var Part,id:string,at,impulse,d,pan:float64) =
  ## At a screen second. The rigs delay by distance. A film hits on the frame.
  let id=id.voice
  doAssert p.rig.contacts.hasKey(id),id
  let tick=int(round((at-d/343)*rate))
  if tick in 0..<size:p.impacts.add %*{"id":id,"tick":tick,"impulse":impulse,"pan":pan/1.35,"distance":d}
proc play(p:Part,bank:FoleyBank,seed:uint64):Stem =
  result=renderAcousticRigStage(p.rig,bank,p.controls,p.impacts,size,rate,baseSeed=seed).pcm

createDir paramStr(2)
proc save(p:Stem,name:string) =
  var pcm=newSeq[array[2,float32]](size)
  for i in 0..<size:pcm[i]=[p.left[i].float32,p.right[i].float32]
  let f=open(paramStr(2)/(name & ".f32"),fmWrite)
  defer:f.close()
  doAssert f.writeBuffer(addr pcm[0],size*8)==size*8

template isolate(name:static[string],pcm:untyped) =
  ## Keep the original four buses unchanged. Soloing the actuator controls also
  ## avoids the contact side-chain, so the mixer can hear the entire stroke.
  if splitMix or action:
    var solo=blank()
    solo.add pcm
    solo.save name

proc motion(p:Part,seed:uint64,bank:FoleyBank):Stem =
  var moving=p
  moving.impacts=newJArray()
  moving.play(bank,seed)

type Body=object
  d,pan,speed:seq[float64]
  joint:Table[string,seq[float64]]
proc body(name:string):Body =
  let b=cue["bodies"][name]
  result=Body(d:b["d"].flat,pan:b["pan"].flat,speed:b["speed"].flat)
  for k in ["trunk","arm.L","arm.R","leg.L","leg.R"]:
    var v=b[k].flat
    for i in 0..<v.len:v[i]=min(5.0,v[i]*pace(i))
    # Hydraulics have inertia. A simulated joint chatters.
    result.joint[k]=v
    for i in 0..<v.len:
      var sum=0.0
      for j in -2..2:sum+=v[clamp(i+j,0,v.high)]
      result.joint[k][i]=sum/5
let big=body("bw")
let small=body("gt")

type Change=object
  a,b:float64 ## Screen seconds.
  opening:bool
  slow:float64
  who:string
var changes:seq[Change]
for c in cue["changes"]:
  let (a,b)=(c["start"].getFloat,c["stop"].getFloat)
  let x=Change(a:a.screen,b:b.screen,opening:c["opening"].getBool,who:c{"who"}.getStr("gt"))
  changes.add x
  changes[^1].slow=clamp((b-a)/max(0.01,x.b-x.a),0.4,1.0)
proc changing(at:float64,who:string):bool =
  for c in changes:
    if c.who==who and at>=c.a-0.05 and at<=c.b+0.02:return true
proc driving(at:float64):bool =
  for e in cue["engines"]:
    if at>=e["start"].getFloat.screen and at<e["stop"].getFloat.screen:return true
proc spot(b:Body,at:float64):tuple[d,pan:float64] =
  let i=clamp(int(at*fps.float64),0,frames-1)
  (b.d[i],b.pan[i])

proc far(d:float64):float64=rigRangeGain(StreetRig,d)

let turning=cue["joints"]
# ---- Contacts, by the joule. A car at 50 km/h carries about 150 000 ----
func force(joules:float64):float64=clamp(pow(joules/2.5e6,0.36),0.0,1.0)
var blow:seq[Hit]
for p in cue["passages"]:
  # The moment the most goes at once, over a twentieth of a second.
  let (a,b)=(p[0].getFloat,p[1].getFloat)
  var best=0.0
  var at:JsonNode
  for c in cue["contacts"]:
    let t=c["t"].getFloat
    if t<=a+0.05 or t>=b:continue
    # Its own claws catching the road belong to the transformation, not over it. The
    # weight of it landing on its back does not, and nor do the other one's fists.
    if c["kind"].getStr=="ground" and t.screen.changing("gt") and
        (c["a"].getStr=="gt.claw" or c["a"].getStr.startsWith("gt.foot") or c["b"].getStr.startsWith("gt.foot")):continue
    var sum=0.0
    for d in cue["contacts"]:
      if d["t"].getFloat-t in 0.0..0.05:sum+=d["energy"].getFloat
    if sum>best:(best,at)=(sum,c)
  if at!=nil:blow.add Hit(t:at["t"].getFloat.screen,weight:best.force,d:at["d"].getFloat,pan:at["pan"].getFloat*0.5,kind:at["kind"].getStr)

if action:
  movement(cue,"bw",paramStr(4),winch,rate).save "truckMotion"
  movement(cue,"gt",paramStr(4),turbine,rate).save "gtMotion"
else:
  var bank=initBank()
  for pack in ["mech","cafe","outdoors","scifi"]:
    for kind,path in walkDir("departments/sound-design/foley_lib"/pack):
      if kind==pcFile and path.endsWith(".wav"):
        bank.loadAtomIntoBank(pack & "/" & splitFile(path).name,path)

  var truck=part(dried(BreakwaterRig))
  var racer=part(dried(ApexGtRig))
  var street=part(StreetRig)
  var accents=ta.StereoPcm(sampleRate:rate,left:newSeq[float64](size),right:newSeq[float64](size))
  var machines=blank()
  # ---- Joints. Everything that turns has something letting it go, driving it and stopping it ----
  let (fine,began)=(turning["rate"].getFloat,turning["first"].getFloat)
  var frame=part(HeavyJoints)
  var limbs=part(LightJoints)
  func motorOf(joint:string):string =
    case joint
    of "waist","hip","shoulder":"haul"
    of "knee","elbow":"ram"
    else:"whir"
  proc idle(who:string,at:float64):bool=who=="gt" and driving(at) or changing(at,who)
  func heft(kind:string):float64=(case kind
    of "haul":1.0
    of "ram":0.8
    else:0.42) ## A hip carries more than a wrist does.
  proc drive(p:var Part,who:string,b:Body,full:float64) =
    ## Each joint has its own motor, `full` radians a second flat out. Fourteen at once are a
    ## roar with nobody in it, so the ear is given the one doing the most work and a hint of
    ## the next. Which one that is changes with the action.
    var names:seq[string]
    var v:seq[seq[float64]]
    for joint,speed in turning["rows"][who]:
      names.add joint
      v.add speed.flat
    let count=v[0].len
    var load=newSeqWith(v.len,newSeq[float64](count))
    for j in 0..<v.len:
      for i in 0..<count:
        let at=(began+i.float64/fine).screen
        let k=clamp(int(at*fps.float64),0,frames-1)
        load[j][i]=if idle(who,at):0.0 else:max(0.0,v[j][i]*pace(k)-0.25)/full
    var lead=newSeqWith(v.len,0.0)
    var rows=newSeqWith(v.len,newJArray())
    for i in 0..<count:
      var (first,second)=(-1,-1)
      for j in 0..<v.len:
        # Whoever is speaking keeps the floor unless clearly beaten.
        let score=load[j][i]*names[j].split('.')[0].motorOf.heft*(1+0.5*lead[j])
        if first<0 or score>load[first][i]*names[first].split('.')[0].motorOf.heft*(1+0.5*lead[first]):(second,first)=(first,j)
        elif second<0 or score>load[second][i]*names[second].split('.')[0].motorOf.heft*(1+0.5*lead[second]):second=j
      for j in 0..<v.len:
        let want=if j==first:1.0 elif j==second:0.45 else:0.0
        lead[j]+=(want-lead[j])*0.22
        if i mod 2==0:
          let at=(began+i.float64/fine).screen
          if at<0 or at>=frames/fps:continue
          let k=clamp(int(at*fps.float64),0,frames-1)
          rows[j].add %*[int(at*rate),3.1*min(1.15,pow(load[j][i],1.25))*lead[j],b.pan[k]/1.35,b.d[k]]
    for j,joint in names:
      let side=if joint.endsWith(".L"):".L" elif joint.endsWith(".R"):".R" else:""
      p.controls[joint.split('.')[0].motorOf & "." & joint.split('.')[0] & side]=rows[j]
  frame.drive("bw",big,4.2)
  limbs.drive("gt",small,5.5)
  block:
    var rows=newJArray()
    for i in 0..<frames:
      rows.add %*[i*rate div fps,(if changing(i/fps,"bw"):0.0 else:1.5*big.joint["trunk"][i]),big.pan[i]/1.35,big.d[i]]
    frame.controls["groan"]=rows
  func apart(events:seq[Hit],gap:float64):seq[Hit] =
    ## Hits closer together than the ear can part become the hardest of them.
    for e in events.sortedByIt(-it.weight):
      block fits:
        for k in result:
          if abs(e.t-k.t)<gap:break fits
        result.add e
    result=result.sortedByIt(it.t)
  for (who,b,gap) in [("bw",big,0.17),("gt",small,0.13)]:
    var going,stopping:seq[Hit]
    for s in cue["strokes"]:
      if s["who"].getStr!=who:continue
      let (start,stop)=(s["start"].getFloat,s["stop"].getFloat)
      let heft=s["joint"].getStr.split('.')[0].motorOf.heft
      if start.shown and not idle(who,start.screen):
        going.add Hit(t:start.screen,weight:heft*min(1.0,s["fastest"].getFloat/5)*min(1.0,s["travel"].getFloat/0.35))
      if stop.shown and not idle(who,stop.screen):
        stopping.add Hit(t:stop.screen,weight:heft*min(1.0,s["hard"].getFloat/3.5))
    for e in going.apart(gap):
      if e.weight<0.22:continue
      let (d,pan)=b.spot(e.t)
      let hard=1.6*pow(e.weight,2)
      if who=="bw":frame.hit("evGo",e.t,hard,d,pan) else:limbs.hit("evGo",e.t,hard,d,pan)
    for e in stopping.apart(gap):
      if e.weight<0.22:continue
      let (d,pan)=b.spot(e.t)
      # The rigs flatten loudness. A soft stop has to stay soft.
      let hard=6*pow(e.weight,2.4)
      if who=="bw":frame.hit("evStop",e.t,hard,d,pan) else:limbs.hit("evStop",e.t,hard,d,pan)
  proc rattle(who:string,at,weight:float64) =
    ## Loose plate answering a blow, each bounce later and lighter than the last.
    let b=if who=="gt":small else:big
    if idle(who,at):return
    var t=at+0.055
    let count=2+int(5*weight)
    for k in 0..<count:
      let (d,pan)=b.spot(t)
      let w=1.3*weight*pow(0.72,k.float64)
      if who=="gt":limbs.hit("evRattle",t,w,d,clamp(pan+dice.rand(-0.2..0.2),-0.8,0.8))
      else:frame.hit("evRattle",t,w,d,clamp(pan+dice.rand(-0.2..0.2),-0.8,0.8))
      t+=dice.rand(0.035..0.075)*(1+0.12*k.float64)

  # ---- A transformation, off its real panels ----
  var gearbox:Stem
  if splitMix:gearbox=blank()
  for n,c in changes:
    let b=if c.who=="gt":small else:big
    let mech=if c.who=="gt":Racer else:Truck
    var p=part(LightJoints)
    # The plates that come home hardest, at their own size, with air between them. Their
    # timing is the model's, so it is uneven the way a real mechanism is.
    var homes:seq[Hit]
    var most=0.0
    for i,l in cue["latches"].getElems:
      let at=l["t"].getFloat.screen
      if at>=c.a and at<=c.b-0.09:
        homes.add Hit(t:at,weight:l["weight"].getFloat,d:l["d"].getFloat*0.8,pan:l["pan"].getFloat,kind: $i)
        most=max(most,homes[^1].weight)
    for e in homes.apart(0.10):
      let l=cue["latches"][parseInt(e.kind)]
      let w=pow(e.weight/most,0.8)
      if l["size"].getFloat>0.9 and w>0.25:p.hit("evPanel",e.t,5.0*w*w,e.d,e.pan)
      else:p.hit("evPin",e.t,1.2*max(0.2,w),e.d,e.pan)
      let run=min(0.42,e.t-l["from"].getFloat.screen)
      if run>0.09 and l["travel"].getFloat>0.5 and w>0.3:
        # The motor that brought it, higher for a smaller plate.
        let hz=420/pow(max(0.3,l["size"].getFloat),0.5)
        ta.addServoSweep(accents,mech,e.t-run,run-0.02,hz*0.8,hz*1.25,clamp(e.pan,-0.9,0.9),0.9*far(e.d),withRatchets=false,seed=uint64(300+int(e.t*1000)))
        ta.addMetalScrape(accents,mech,e.t-0.5*run,0.5*run-0.02,hz*1.6,hz*2.4,clamp(e.pan,-0.9,0.9),0.5*far(e.d),uint64(700+int(e.t*1000)))
    var swarm,plates:array[2,JsonNode]
    for k in 0..1:(swarm[k],plates[k])=(newJArray(),newJArray())
    var (crowd,mass)=(1.0,1.0)
    for q in cue["busy"]:
      let at=q[0].getFloat.screen
      if at>=c.a and at<=c.b+0.02:
        crowd=max(crowd,q[1].getFloat)
        mass=max(mass,q[2].getFloat)
    # Run the small gears and the load-bearing rails independently. Drive the
    # tooth rate from the two activity curves, with silence between changes.
    var tracks:seq[ta.JointTrack]
    if splitMix:
      let center=b.spot((c.a+c.b)/2).pan
      for side in [-1.0,1.0]:
        tracks.add ta.JointTrack(name: (if side<0:"pins" else:"rails"),
          pan:clamp(center+side*0.41,-0.86,0.86),scale:ta.msArmorPanel,
          pitchRatio: (if side<0:2.12 else:1.14),
          samples: @[ta.JointSample(timeSec:0.0,speedRadS:0.0)])
    for q in cue["busy"]:
      let at=q[0].getFloat.screen
      if at<c.a or at>c.b+0.02:continue
      if splitMix and at>c.a:
        for i,peak in [crowd,mass]:
          let load=q[i+1].getFloat/peak
          tracks[i].samples.add ta.JointSample(timeSec:at-c.a,speedRadS:4.6*load*c.slow)
      let k=b.spot(at)
      for side in 0..1:
        let pan=clamp(k.pan+0.35*(2*side-1).float64,-0.8,0.8)/1.35
        swarm[side].add %*[int(at*rate),0.75*pow(q[1].getFloat/crowd,1.6),pan,k.d*0.8]
        plates[side].add %*[int(at*rate),0.95*pow(q[2].getFloat/mass,1.6),pan,k.d*0.8]
    for k in 0..1:
      for (id,rows) in [("swarm",swarm[k]),("plate",plates[k])]:
        if rows.len==0:continue
        let (d,at)=(rows[^1][3].getFloat,rows[^1][0].getInt)
        let whole= %*[[0,0.0,0.0,d],[max(1,int(c.a*rate)-240),0.0,0.0,d]]
        for r in rows:whole.add r
        whole.add %*[at+1200,0.0,0.0,d]
        p.controls[id & (if k==0:".L" else:".R")]=whole
    if splitMix and c.a>=0 and c.a<size/rate:
      for track in tracks.mitems:
        track.samples.add ta.JointSample(timeSec:c.b-c.a+0.03,speedRadS:0)
      var rack=mech
      rack.ratchetGain=0.82
      rack.servoGain=1.12
      rack.plateGain=0.16
      rack.pneumaticGain=0.15
      let pcm=ta.synthesizeFromRigTracks(rack,tracks,c.b-c.a+0.38,rate,seed=2006'u64+n.uint64)
      gearbox.add(pcm,start=round(c.a*rate).int)
    # Then one full stop.
    let (d,pan)=b.spot(c.b)
    p.hit("evPanel",c.b,4.2,d*0.75,pan)
    ta.addSubLock(accents,mech,c.b,pan,far(d)*1.25,uint64(77+n))
    machines.add(p.play(bank,2006'u64+n.uint64),1.45)

  if splitMix:gearbox.save "gears"
  if splitMix:
    isolate("panels",machines)
    isolate("servos",accents)

  # ---- Weight on the road ----
  proc rubble(at,weight,d,pan:float64) =
    ## A few big pieces coming down, each its own size, thinning out.
    street.hit("evGrit",at+0.10,0.5+1.6*weight,d,pan)
    let count=1+int(5*weight)
    var t=at+0.16+0.15*weight
    for i in 0..<count:
      street.hit("evStone",t,(0.10+1.1*weight*dice.rand(1.0)^2),d,clamp(pan+dice.rand(-0.3..0.3),-0.8,0.8))
      t+=(0.10+0.03*i.float64)*dice.rand(0.6..1.7)
  var steps,drags:array[2,seq[Hit]]
  for l in cue["loads"]:
    let (a,b)=(l["start"].getFloat,l["stop"].getFloat)
    if not a.shown:continue
    let w=clamp(pow(l["depth"].getFloat*l["radius"].getFloat/0.55,0.6),0.03,1.0)
    let who=ord(l["who"].getStr=="gt")
    let e=Hit(t:a.screen,weight:w,d:l["d"].getFloat,pan:l["pan"].getFloat)
    if w>0.14:steps[who].add e
    if min(b,source[^1]).screen-a.screen>0.14:
      drags[who].add e
      drags[who][^1].kind= $min(b,source[^1]).screen
  var fallen:seq[Hit]
  for who in 0..1:
    for e in steps[who].apart(0.24):
      if who==0:truck.hit("evPlant",e.t,3.2*e.weight,e.d,e.pan)
      else:racer.hit("evBootPlant",e.t,2.0*e.weight,e.d,e.pan)
      rattle((if who==0:"bw" else:"gt"),e.t,e.weight)
      if e.weight>0.28:fallen.add e
    # One grind however many claws are in the road.
    var rows=newJArray()
    for i in 0..<frames:
      let at=i/fps
      var v=0.0
      var near=(d:12.0,pan:0.0)
      let b=if who==1:small else:big
      near=b.spot(at)
      for e in drags[who]:
        let stop=parseFloat(e.kind)
        if at>=e.t and at<stop:v=max(v,(0.6+2.2*e.weight)*sqrt(1-(at-e.t)/(stop-e.t))*clamp(b.speed[i]/6,0.25,1.2))
      rows.add %*[i*rate div fps,v,near.pan/1.35,near.d]
    street.controls["grind." & (if who==1:"R" else:"L")]=rows
    for e in drags[who].apart(0.35):
      let stop=parseFloat(e.kind)
      ta.addMetalScrape(accents,(if who==1:Racer else:Truck),e.t,min(1.3,stop-e.t),(if who==1:620.0 else:420.0),(if who==1:380.0 else:260.0),
        e.pan,0.55*e.weight.sqrt*far(e.d),uint64(500+int(e.t*100)))
  for e in fallen.apart(0.34):
    street.hit("evRoad",e.t,1.9*e.weight,e.d,e.pan)
    rubble(e.t,e.weight,e.d,e.pan)

  var duel,ground,car:seq[Hit]
  for c in cue["contacts"]:
    let t=c["t"].getFloat
    if not t.shown:continue
    let e=Hit(t:t.screen,weight:c["energy"].getFloat.force,d:c["d"].getFloat,pan:c["pan"].getFloat,kind:c["kind"].getStr)
    case e.kind
    of "duel":duel.add e
    of "car":car.add e
    else:ground.add e
  proc clear(e:Hit):bool =
    ## Leave the big ones to their own stem.
    for b in blow:
      if abs(b.t-e.t)<0.16:return false
    true
  for e in duel.apart(0.13):
    if e.weight<0.12 or not e.clear:continue
    if e.weight<0.27:street.hit("evKnock",e.t,2.2*e.weight,e.d,e.pan)
    else:
      street.hit("evArmour",e.t,3.6*e.weight,e.d,e.pan)
      rattle("bw",e.t,e.weight)
      rattle("gt",e.t+0.02,e.weight)
      if e.weight>0.34:street.hit("evCrush",e.t+0.05,2.4*e.weight,e.d,e.pan)
      if e.weight>0.40:ta.addSubLock(accents,Truck,e.t,e.pan,0.9*e.weight*far(e.d),uint64(e.t*1000))
  for e in ground.apart(0.30):
    if e.weight<0.33 or not e.clear:continue
    street.hit("evArmour",e.t,2.6*e.weight,e.d,e.pan)
    street.hit("evRoad",e.t,1.6*e.weight,e.d,e.pan)
  for e in car.apart(0.22):
    if e.weight<0.12 or not e.clear:continue
    street.hit("evCrush",e.t,3.4*e.weight,e.d,e.pan)
    street.hit("evKnock",e.t,3.0*e.weight,e.d,e.pan)
    ta.addMetalScrape(accents,Truck,e.t+0.03,0.20+0.3*e.weight,680,340,e.pan,1.1*e.weight*far(e.d),uint64(e.t*777))
  # Steel dragged over steel while they are locked together.
  var held:seq[array[2,float64]]
  for e in duel.sortedByIt(it.t):
    if held.len>0 and e.t-held[^1][1]<0.22:held[^1][1]=e.t
    else:held.add [e.t,e.t]
  for h in held:
    if h[1]-h[0]>0.35:
      let (d,pan)=big.spot(h[0])
      ta.addMetalScrape(accents,Truck,h[0]+0.05,min(1.2,h[1]-h[0]),520,360,pan,0.30*far(d),uint64(h[0]*991))
  for s in cue["swings"]:
    let at=(s[0].getFloat+s[1].getFloat).screen
    let (d,pan)=big.spot(at)
    street.hit("evSwing",at-0.36,14*s[2].getFloat^2,d,pan)
  var hold:seq[Hit]
  for g in cue["grips"]:
    if g["t"].getFloat.shown:hold.add Hit(t:g["t"].getFloat.screen,weight:1,d:g["d"].getFloat,pan:g["pan"].getFloat)
  for g in hold.apart(0.2):truck.hit("evCatch",g.t,0.9,g.d,g.pan)
  block: # The last of the road settles round whoever is getting up.
    let end0=cue["ending"].getFloat.screen
    for (late,w) in [(0.7,0.35),(1.6,0.2),(2.3,0.12)]:
      let (d,pan)=small.spot(end0+late)
      street.hit("evStone",end0+late,w,d,-pan)

  block: # Air brakes, once he has stopped working. He goes quiet before the next thing happens.
    var last= -9.0
    for i in 12..<frames-6:
      var (before,after)=(0.0,0.0)
      for v in big.joint.values:
        for k in 1..10:before+=v[i-k]/10
        for k in 0..5:after+=v[i+k]/6
      if before>4.5 and after<2.2 and i/fps-last>1.6 and not changing(i/fps,"bw"):
        last=i/fps
        let (d,pan)=big.spot(last)
        frame.hit("evSigh",last+0.05,1.4,d,pan)
  isolate("haul",frame.motion(404,bank))
  isolate("drive",limbs.motion(808,bank))
  isolate("boots",racer.play(bank,2006))
  machines.add frame.play(bank,404),1.6
  machines.add limbs.play(bank,808),1.7
  machines.add truck.play(bank,371)
  machines.add racer.play(bank,2006),1.25
  machines.add accents
  let road=street.play(bank,911)

  # ---- The one blow each passage is about ----
  var loud=part(StreetRig)
  var deep=ta.StereoPcm(sampleRate:rate,left:newSeq[float64](size),right:newSeq[float64](size))
  for i,b in blow:
    let w=0.6+0.4*b.weight
    loud.hit("evArmour",b.t,7*w,8,b.pan)
    loud.hit("evCrush",b.t+0.045,5*w,8,b.pan)
    loud.hit("evRoad",b.t+0.012,4*w,8,b.pan)
    ta.addSubLock(deep,Truck,b.t,b.pan,1.5*w,uint64(31+i))
    ta.addSubLock(deep,Racer,b.t+0.055,-b.pan,0.7*w,uint64(61+i))
    ta.addMetalScrape(deep,Truck,b.t+0.07,0.42,560,300,b.pan,0.8*w,uint64(91+i))
  var blows=loud.play(bank,1201)
  blows.add deep

  machines.save "machines"
  road.save "street"
  blows.save "blows"

  echo "Played ",frame.impacts.len+limbs.impacts.len," joint sounds, ",truck.impacts.len," big, ",racer.impacts.len," small, ",street.impacts.len," street, ",blow.len," blows, ",changes.len," changes"

# ---- Engines ----
var engines=blank()
proc cut(p:var Stem,a,b,rise,fall:float64) =
  ## Fades to nothing outside a stretch.
  for i in 0..<size:
    let t=i/rate
    let g=clamp((t-a)/rise,0,1)*clamp((b-t)/fall,0,1)
    p.left[i]*=g*g*(3-2*g)
    p.right[i]*=g*g*(3-2*g)
type Tread=tuple[t,slip,rim:float64]
var tread:seq[Tread]
if cue.hasKey("tyres"):
  for q in cue["tyres"]:tread.add (q[0].getFloat.screen,q[1].getFloat,q[2].getFloat)
proc at(rows:seq[Tread],t:float64):Tread =
  for q in rows:
    if q.t<=t:result=q
proc rolls(rows:seq[Tread],t:float64):bool =
  ## Whether it is on its wheels. A film can drive it more than once.
  for i,q in rows:
    if q.t>t:return i>0 and q.t-rows[i-1].t<0.1
for n,e in cue["engines"].getElems:
  # The V8 turns as fast as the wheels say, and pulls when the car is gaining.
  # A film that opens on the car has been hearing it already: sound from a street away is
  # late, and the first frames would be silent.
  let opening=e["start"].getFloat.screen<=0.05
  let a=if opening: -0.6 else:e["start"].getFloat.screen
  let b=e["stop"].getFloat.screen
  let top=e{"top"}.getFloat(24) # The fastest its wheels are heard to turn.
  let tail=0.55
  var perf=DrivePerformance(name:"gt" & $n)
  var track:seq[RetardedPassSample]
  let speed=proc(at:float64):float64 =
    let x=clamp(min(at,b-0.03)*fps.float64,0.0,(frames-1).float64)
    let k=min(x.int,frames-2)
    small.speed[k]+(small.speed[k+1]-small.speed[k])*(x-k.float64)
  # Arriving fast it is in top, and drops a gear when it sees what is waiting.
  const kick=0.75
  var gear=if opening and speed(0)>21:4 elif speed(a+0.02)>21:3 else:1
  for i in 0..int((b+tail-a)*96):
    let t=i/96
    let at=a+t
    var v=speed(at)
    let gain=(speed(at+0.06)-speed(at-0.06))/0.12
    const ratio=[0.0,330.0,215.0,150.0,115.0]
    let shift=gear<4 and v*ratio[gear]>6200
    if shift:inc gear
    let drop=opening and gear==4 and at>=kick
    if drop:gear=3
    let over=at-(b-0.02)
    var spin=if a>0.1:2600*exp(-t*3.2) else:0.0 # Off the line on spinning tyres.
    if tread.rolls(at):
      # Spinning wheels are what the engine is turning, however slowly the car goes.
      v=clamp(tread.at(at).rim,1.0,top)
      spin=0
    let turning=(if over>0:max(850.0,v*ratio[gear])*exp(-over*2.6)+420 else:clamp(v*ratio[gear]+spin,1300,6600))
    let pull=if over>0:0.05 elif opening and at<kick:0.62 elif opening and at<kick+0.09:0.10 elif opening and gain> -3:1.0 elif gain>1.5:0.96 elif gain< -3:0.06 else:0.82
    perf.appendSegment(t,turning+30*sin(4.4*t),pull,gear,shift or drop,shift or drop)
    let k=small.spot(at)
    track.add (t,k.d+max(0.0,-at)*speed(0),k.pan)
  var pcm=synthesizeEngine(FordGtV8,perf,rate,seed=uint64(2005+n))
  pcm.addEatonSuperchargerWhine(perf)
  var pass=renderRetardedPass(pcm,rate,track,refDistM=8.0,distOffsetM=5.5,sourceHeightM=0.4,groundReflection=0.31)
  motors.applyEdgeFades(pass,30,420)
  motors.normalizePeak(pass,0.9)
  # A small engine flat out is torn, not a hum: its firing note is one harmonic of many.
  # Lean on it until the others come up, and take a little of the note itself away.
  for side in [addr pass.left,addr pass.right]:
    var (note,rumble)=(foley_sampler_lib.makeBiquad(foley_sampler_lib.bmBandpass,255,1.1,rate.float64),foley_sampler_lib.makeBiquad(foley_sampler_lib.bmHighpass,42,0.7,rate.float64))
    for x in side[].mitems:
      let thin=x-0.5*foley_sampler_lib.tick(note,x)
      x=foley_sampler_lib.tick(rumble,0.62*thin+0.40*(tanh(4.2*thin+0.5)-tanh(0.5)))
  # True distance keeps the pitch and the timing right and leaves a far car inaudible. A
  # film mixer rides it up: he is who the shot is about. Near the lens nothing changes.
  for i in 0..<pass.left.len:
    let u=i.float64/rate*96
    let k=clamp(u.int,0,track.high-1)
    let d=track[k].distanceM+(track[k+1].distanceM-track[k].distanceM)*clamp(u-k.float64,0,1)
    let ride=pow(max(1.0,(d+5.5)/13.5),0.72)
    pass.left[i]*=ride
    pass.right[i]*=ride
  motors.normalizePeak(pass,0.9)
  if a<0:
    let early=int(-a*rate)
    pass.left.delete(0..<early)
    pass.right.delete(0..<early)
  engines.add(pass,(if opening:1.6 else:1.15),int(max(0.0,a)*rate))
isolate("v8",engines)
if tread.len>0:
  # Rubber letting go of the road and catching it again, hundreds of times a second. The
  # note wanders and breaks up, and the road's own roar is as loud as the squeal.
  var cry=blank()
  let sr=rate.float64
  var (body,edge,roar)=(foley_sampler_lib.makeBiquad(foley_sampler_lib.bmBandpass,860,1.6,sr),foley_sampler_lib.makeBiquad(foley_sampler_lib.bmBandpass,2100,1.1,sr),foley_sampler_lib.makeBiquad(foley_sampler_lib.bmBandpass,420,0.6,sr))
  var turns=[0.0,0.0,0.0,0.0]
  var drift=[0.0,0.0,0.0,0.0]
  var (level,rough)=(0.0,0.0)
  let first=max(0,int(tread[0].t*sr))
  for i in first..<min(size,int((tread[^1].t+0.12)*sr)):
    let now=i.float64/sr
    let slip=if tread.rolls(now):tread.at(now).slip else:0.0
    level+=(clamp((slip-1.5)/7,0.0,1.0)-level)*(1-exp(-1/(sr*0.018)))
    let hiss=dice.rand(2.0)-1
    rough+=(hiss-rough)*0.004
    var saw=0.0
    for k in 0..3:
      drift[k]+=(dice.rand(2.0)-1)*0.0035-drift[k]*0.0006
      turns[k]+=(610.0+37*k.float64+16*min(slip,14.0))*(1+0.06*drift[k])/sr
      turns[k]-=floor(turns[k])
      saw+=(2*turns[k]-1)*0.25
    let grain=saw*(0.55+4*rough)+hiss*0.35
    let v=(foley_sampler_lib.tick(body,grain)*0.9+foley_sampler_lib.tick(edge,grain)*0.35+foley_sampler_lib.tick(roar,hiss)*1.1)*level
    let s=small.spot(now)
    let g=far(s.d)
    cry.left[i]=v*g*(1-0.6*max(0.0,s.pan))
    cry.right[i]=v*g*(1+0.6*min(0.0,s.pan))
  var peak=1e-6
  for i in 0..<size:peak=max(peak,max(abs(cry.left[i]),abs(cry.right[i])))
  engines.add cry,0.5/peak
block: # A diesel ticking over somewhere inside him, working when he does.
  var perf=DrivePerformance(name:"bw")
  var track:seq[RetardedPassSample]
  let stall=if cue.hasKey("stall"):cue["stall"].getFloat.screen else:1e9
  var effort=0.0
  for i in 0..<frames:
    let t=i/fps
    var work=0.0
    for v in big.joint.values:work+=v[i]
    effort+=(clamp(work/9,0.0,1.0)-effort)*0.22
    let dying=if t>stall:exp(-(t-stall)*1.5) else:1.0
    perf.appendSegment(t,max(260.0,(700+1050*effort)*dying),(0.12+0.70*effort)*dying,1)
    track.add (t,big.d[i],big.pan[i])
  let pcm=synthesizeEngine(RescueV8,perf,rate,seed=2026)
  var pass=renderRetardedPass(pcm,rate,track,refDistM=11.0,distOffsetM=6.5,sourceHeightM=1.6,groundReflection=0.3)
  motors.normalizePeak(pass,0.8)
  var under=blank()
  under.add pass
  # He is a body with an engine in it, not a lorry at the kerb.
  var (l,r)=(foley_sampler_lib.makeBiquad(foley_sampler_lib.bmLowpass,1500,0.7,rate.float64),foley_sampler_lib.makeBiquad(foley_sampler_lib.bmLowpass,1500,0.7,rate.float64))
  for i in 0..<size:
    under.left[i]=foley_sampler_lib.tick(l,under.left[i])
    under.right[i]=foley_sampler_lib.tick(r,under.right[i])
  if stall<1e8:under.cut(-1,stall+2.2,0.1,1.6)
  isolate("diesel",under)
  engines.add under,0.5

engines.save "engines"
var beats=newJObject()
beats["blows"]=newJArray()
for b in blow:beats["blows"].add %b.t
beats["changes"]=newJArray()
for c in changes:beats["changes"].add %*[c.a,c.b]
beats["marks"]=newJObject()
for k,t in cue["marks"]:beats["marks"][k]= %t.getFloat.screen
writeFile(paramStr(2)/"beats.json",pretty(beats))
if action:echo "Motion from ",turning["rate"].getFloat," Hz joints and body travel"
