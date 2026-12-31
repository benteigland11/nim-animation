## What a fight word stands on. It holds two machines, one clock and one simulation.
## A word reads where the last one really left them, adds what it wants, and moves the
## clock on. Nobody writes a time.
import std/[math,os,strformat,strutils]
import sculpt/[compose,brawl,ragdoll,mocap,jank,wreckage,fightcam]
import ../rematch/fighters
from ../rematch/takes import castOf,Cast
export brawl,ragdoll,fightcam,fighters,mocap

type
  Operator* = object      ## Stands for `camera` in a sentence.
  Player* = ref object
    name*:string
    gt*:bool
    build*:Build
    motion*:Motion
    tones*:seq[Tone]
    fist*:RigSide     ## The one it hits with next.
  Spot* = object
    ## A place on somebody, on the standing machine.
    who*:Player
    limb*:Limb
    at*:Vec3
  Mood* = object
    ## What a feeling does to the picture. Moods add.
    light*,haze*,warmth*,low*,shake*:float32
  Beat* = object
    word*,text*:string
    start*,hit*:float32
    by*:Player
    on*:Spot
    hard*:float32
    air*:bool         ## Meant to miss if the other one moves.
  Shot* = object
    start*:float32
    text*:string
    view*:proc(f:Fight,t,first,past:float32):fightcam.View
  Cut* = object
    take*:RagdollTake
    start*:float32
  Fight* = ref object
    title*:string
    crew*:Cast
    players*:array[2,Player]
    now*:float32
    moves*:seq[proc(p:var FightPlan)]
    beats*:seq[Beat]
    shots*:seq[Shot]
    mood*:Mood
    cuts*:seq[Cut]
    dir:string
    loose:array[2,Jank]
    plates:array[2,Plates]

const plain* = Mood(light:1,haze:1,warmth:1,low:1,shake:1)
func `+`*(a,b:Mood):Mood =
  ## Two feelings at once. Each pulls away from plain by what it is.
  Mood(light:a.light*b.light,haze:a.haze*b.haze,warmth:a.warmth*b.warmth,low:a.low*b.low,shake:a.shake*b.shake)

func flatly*(v:Vec3):Vec3=vec3(v[0],0,v[2])
func yawOf*(way:Vec3):float32=radToDeg(arctan2(way[0],way[2]))
func rightOf*(way:Vec3):Vec3=vec3(way[2],0,-way[0])
func arm*(b:Build):float32 =
  let k=b.bones
  length(k.elbow[starboard]-k.shoulder[starboard])+length(k.wrist[starboard]-k.elbow[starboard])+k.knuckle
func tone*(t,tension,stance:float32):Tone=Tone(t:t,tension:tension,stance:stance)
func still*(x,y,z:float32):Line=line(mark(0,x,y,z,rest))
proc feels*(p:Player,tones:varargs[Tone]) =
  ## How strong it is from here on. Whatever was planned for later is off.
  while p.tones.len>0 and p.tones[^1].t>=tones[0].t:p.tones.setLen p.tones.high
  p.tones.add tones
proc then*(a,b:Motion,at:float32,over=0.3'f32):Motion=hands(a,b,at,at+over)
proc wants*(g:Fighter):Motion=(proc(t:float32):Carry=g.carryAt(t))
func other*(s:RigSide):RigSide=(if s==port:starboard else:port)

proc stance*(p:Player,at,way:Vec3,crouch= -0.3'f32,width=0.35'f32,stagger=0.4'f32):Fighter =
  ## On guard at a place, facing a way. Words take it apart from here.
  let yaw=way.yawOf
  let r=p.build.arm/3
  result=Fighter(bones:p.build.bones)
  result.travel(mark(0,at[0],crouch,at[2],rest))
  result.turn=still(4,yaw,0)
  result.chest=still(8,0,0)
  result.head=still(-6,0,0)
  for s in RigSide:result.guard[s]=still(0.10*r,-0.75*r,1.75*r)
  result.stand(at[0],at[2],yaw,width,stagger)

proc plan(f:Fight,seconds:float32):FightPlan =
  result=ragdollPlan(seconds)
  result.street([-30'f32,-60],[30'f32,60])
  for i,p in f.players:
    result.enlist(p.build,p.motion,p.tones,grip=(if p.gt:1.15'f32 else:0.95'f32),
      reflex=Reflexes(slack:0.07,floor:0.42,recover:0.4))
  for m in f.moves:result.m

proc sofar*(f:Fight,extra=0.02'f32):RagdollTake =
  ## The fight as it stands, simulated from the start.
  f.plan(f.now+extra).bake(f.dir/"so_far")
proc spotOf*(r:RagdollTake,p:Player,t:float32):Vec3 =
  ## The ground a machine stands over.
  let c=r.carryAt(p.build,t)
  let w=p.build.bones.waist
  flatly(c.pelvis.point(w)-c.pelvis.aim(vec3(w[0],0,w[2])))
proc wayOf*(r:RagdollTake,p:Player,t:float32):Vec3=unit(flatly(r.carryAt(p.build,t).pelvis.aim(vec3(0,0,1))))
proc place*(r:RagdollTake,s:Spot,t:float32):Vec3=r.rideAt(s.who.build.id(s.limb),t).point(s.at)
proc foe*(f:Fight,p:Player):Player=(if f.players[0]==p:f.players[1] else:f.players[0])

type Landing* = tuple[joules:float32,at:Vec3,t:float32,part:string,true0:bool] ## true0: on the place it was meant for.
func enough*(b:Beat,at:Spot,hard:float32):float32 =
  ## Joules a blow like this ought to deliver.
  (if at.limb in {shinL,shinR,headBody}:25'f32 else:90'f32)*1000*hard
proc landed*(r:RagdollTake,b:Beat):Landing =
  ## What a blow really did to the machine it was meant for. Zero is a miss.
  for h in r.flashes:
    if h.t<b.hit-0.25 or h.t>b.hit+0.35:continue
    let (x,y)=(h.a,h.b)
    let fist=b.by.build.name & ".fore"
    let foe=b.on.who.build.name & "."
    if (x.len>=fist.len and x[0..<fist.len]==fist and y.len>foe.len and y[0..<foe.len]==foe) or
       (y.len>=fist.len and y[0..<fist.len]==fist and x.len>foe.len and x[0..<foe.len]==foe):
      let part=(if x.startsWith(foe):x else:y)[foe.len..^1]
      let same=part.split('.')[0]==($b.on.limb).split('.')[0]
      # A clean hit on the right place beats a harder one on the wrong place.
      if (same and not result.true0) or (same==result.true0 and h.energy>result.joules):
        result=(h.energy,h.at,h.t,part,same)
type Mark0=object
  now:float32
  moves:int
  beat:Beat
  motion:array[2,Motion]
  tones:array[2,seq[Tone]]
  fist:array[2,RigSide]
proc mark*(f:Fight):Mark0 =
  ## Remember this point, to try something and take it `back`.
  result=Mark0(now:f.now,moves:f.moves.len,beat:f.beats[^1])
  for i,p in f.players:(result.motion[i],result.tones[i],result.fist[i])=(p.motion,p.tones,p.fist)
proc back*(f:Fight,m:Mark0) =
  f.now=m.now
  f.moves.setLen m.moves
  f.beats[^1]=m.beat
  for i,p in f.players:(p.motion,p.tones,p.fist)=(m.motion[i],m.tones[i],m.fist[i])

# ---- What `scene` calls ------------------------------------------------------
proc newFight*(bw,gt:RigidTake,dir:string):Fight =
  createDir dir
  result=Fight(crew:castOf(bw,gt),dir:dir,mood:plain,now:0.35)
  result.players=[Player(name:"breakwater",build:result.crew.bw,fist:starboard),
                  Player(name:"gt",gt:true,build:result.crew.gt,fist:starboard)]
  for i,p in result.players:
    let way=vec3(0,0,(if i==0:1'f32 else: -1'f32))
    p.motion=p.stance(way*(-3.6'f32),way).wants
    p.tones= @[tone(0,1,1)]
proc open*(f:Fight,title:string)=f.title=title
proc player*(f:Fight,name:string):Player =
  for p in f.players:
    if p.name==name:return p
  raise newException(ValueError,"No machine called " & name)
proc begin*(f:Fight,text,word:string)=f.beats.add Beat(word:word,text:text,start:f.now,hit: -1)
proc shoot*(f:Fight,view:proc(f:Fight,t,first,past:float32):fightcam.View) =
  ## The camera does this from now until it is told something else.
  let start=if f.shots.len==0:0'f32 else:f.now
  if f.shots.len>0 and start-f.shots[^1].start<0.2:f.shots.setLen f.shots.high
  f.shots.add Shot(start:start,text:f.beats[^1].text,view:view)
proc close*(f:Fight) =
  let take=f.plan(f.now).bake(f.dir/"fight")
  f.cuts= @[Cut(take:take,start:0)]
  for i,p in f.players:f.loose[i]=take.jank(p.build)

# ---- Reading it back, in the shape Rematch's finishing expects ---------------
func cutAt*(f:Fight,t:float32):int=0
func past*(f:Fight,i:int):float32=f.cuts[i].take.seconds
func spared*(c:Cut):seq[string]= @[]
proc within(f:Fight,t:float32):float32=clamp(t,0'f32,f.past(0))
proc pose*(f:Fight,gt:bool,t:float32):Carry=f.cuts[0].take.carryAt(f.players[ord(gt)].build,f.within(t))
proc centre*(f:Fight,gt:bool,t:float32):Vec3=f.cuts[0].take.centreAt(f.players[ord(gt)].build,f.within(t))
proc hulls*(f:Fight,gt:bool,t:float32):seq[array[8,Vec3]]=f.cuts[0].take.hullsAt(f.players[ord(gt)].build,f.within(t))
func drive*(f:Fight,t:float32):Drive=Drive(beat:9.6,scale:gtScale,live:1,car:moveBy(0,0,0))
proc rattle*(a:var Sculpture,f:Fight,gt:bool,first:int,t:float32) =
  let i=ord(gt)
  a.rattle(first,f.loose[i],f.plates[i],f.within(t))

proc landed*(f:Fight,b:Beat):Landing=f.cuts[0].take.landed(b)
proc report*(f:Fight):string =
  for b in f.beats:
    result.add &"{b.start:5.2f}  {b.text}"
    if b.hit>=0:
      let l=f.landed(b)
      if l.joules<=0:result.add "   -> misses"
      else:
        result.add &"   -> lands on the {l.part} at {l.t:.2f} s with {l.joules/1000:.0f} kJ"
        if b.air:result.add ". It was meant to miss: say `slips` after it"
        elif not l.true0:result.add &". It was meant for the {b.on.limb}"
        elif l.joules<0.5*b.enough(b.on,b.hard):result.add &". Weak for hard = {b.hard:.1f}: they may be too close, or still falling"
    result.add "\n"
