## A small machine beats a big one, because it never stands where he is swinging.
## Between his legs as a car, under his fist on foot, on to his back, one mistake, and
## then straight through his leg. It only changes shape when the new one wins it something.
## Each beat is planned from where the last one really left both machines.
## World metres, +Z up the avenue, the sun low in -Z.
import std/[math,os,sequtils,strutils]
import sculpt/[compose,brawl,ragdoll,tumblefold,swinground,roadcar,mocap,jank,fightcam]
from sculpt/wreckage import flashes
import ../rematch/fighters
import ./traffic
export fighters,ragdoll,tumblefold,swinground,roadcar,traffic

const
  arena* = [[-12.4'f32,-38],[12.4'f32,100]]  ## Asphalt that can break.
  tonnes* = fighterMass
  racerId* = "gt.racer"  ## The car it folds back into, as his shin meets it.
  home* = 4'f32         ## Where he waits, facing down the avenue at what is coming.
  lane = 0.15'f32
  flatOut = 36'f32
  slam* = 2.60'f32      ## His fists reach the road, a car's length late.
  tailAt = home-4.4'f32 ## The middle of the car at that moment.
  brakeAt* = slam+0.30'f32
  braking* = 1.5'f32    ## Seconds it takes to open, on its claws, turning round as it goes.
  halt* = brakeAt+braking
  dash* = halt+0.5'f32  ## It has stood up. It comes back at him.
  gather = 1.15'f32     ## Seconds of getting up to speed.
  sprint = 17'f32
  pass* = 6.84'f32      ## It goes under his fist, on the camera's side of him,
  dive* = pass-0.45'f32 ## dropping on to its hip as he swings.
  hips* = pass-0.24'f32 ## Steel on asphalt slows it a little,
  claws* = 7.12'f32     ## then it digs in and swings round behind him,
  round* = 8.80'f32     ## and has him in front of it.
  rasp = 4'f32          ## What the slide takes off it, metres a second every second.
  crest* = 10.04'f32    ## Nearly at the top of its jump.
  aloft* = 0.85'f32     ## Seconds from there to his shoulders.
  contact* = crest+aloft-0.25'f32 ## The solver takes both of them.
  landed* = crest+aloft
  handover* = 594/120'f32 ## Frame 119, the cut from open to miss.
  crestAt = home+0.5'f32 ## Where the jump has got to by then, how high, and how much of
  ramming = 26'f32       ## Metres a second it wants to be doing when it reaches his leg.
  crestHigh = 2.108'f32  ## its speed along the road still goes up.
  climbing = 0.62'f32

  struck* = 2.77'f32    ## When his fists really reach the road.

  staring* = 5.8'f32    ## From being a car no more to having seen enough of him.
  refold* = when defined(busy):1.9'f32 else:1.6'f32 ## Folding up to go. Nobody is chasing it, and we get to watch.
  springing* = 0.55'f32   ## In traffic it goes down and springs in the first of that,
  sailing* = 1.15'f32    ## is in the air for so long, and has the rest to come down on its nose.

type
  Cast* = object
    big*:Heavy
    car*:Quick
    bw*,gt*:Build
  Cut* = object
    take*:RagdollTake
    start*:float32
  Bout* = object
    street*:Street     ## Everybody else.
    crew*:Cast
    cuts*:seq[Cut]
    duck*:Fighter      ## Its run at him.
    sprinter*:Fighter  ## Out of the slide, four strides and off the ground.
    flyer:Fighter      ## How it holds itself in the air.
    roll*:Tumble       ## How it came down, and what it was when it stopped.
    leapTo:Vec3        ## Where in the road it would be when it reaches his back.
    down:Fighter       ## How it stands over him at the end.
    caught*,over*,charge*,trip*:float32 ## His hands on it, its flight, his run, his fall.
    swing*:Swing       ## Round the back of the van by its hands, folding as it goes.
    holds:proc(t:float32):Carry {.closure.} ## Its limbs while it does, in the frame that turns.
    fold*,away*,folded*,strike2*,torn*,clear*,still*:float32 ## A car again from folded to clear. It stands by still.
    rest2:Vec3         ## Where it ends.
    launch*:DrivenCar  ## Off its wheels' landing and into his leg, on its own tyres.
    leave*,left*:float32 ## It has seen enough: it starts to fold, and is a car.
    lunge*:Planted     ## How far its body drops forward over its back wheels as it folds to go.
    dives*:Tumble      ## In traffic it jumps, folds in the air as it did off the van, and lands a car.
    tucks:array[2,Carry] ## Its limbs as it left the road, and balled up, in the frame that flies.
    exit*:DrivenCar    ## Round in its own smoke and away up the avenue.
    slider:Fighter     ## Under the fist, and round on its claws. Stands at the origin.
    rested:seq[Ride]   ## Where all of it rides up on a panel that swings lower than its feet.
    face2:float32      ## Its last heading.
    was2:Pose          ## The frame it was lying in when it began to fold.
    out2*:Vec3         ## Its speed when it comes out behind him.
    lying,ball:Carry   ## Its limbs in that frame, as it fell and tucked in.
    after*:RagdollTake  ## What the solver took him over from, when that is not quite the take before it.
    loose:seq[array[2,Jank]]
    plates:array[2,Plates]
  Change* = tuple[start,stop:float32,opening:bool] ## One transformation.

let shake=getEnv("SHAKE","8.9").parseFloat.float32 ## The cab leaves his fist, in the take the rest was worked out from.
let slung=getEnv("SLUNG","8.3").parseFloat.float32 ## When it leaves in the one that is seen,
let regains=getEnv("REGAINS","9.35").parseFloat.float32 ## When he starts back to where he stood. Any sooner and his arm has to swing the long way round.
func numbers(s:string):seq[float32]=(for q in s.split(','):result.add q.parseFloat.float32)
let throwing=getEnv("THROW","8,-6,0.5,0.80,0.15").numbers ## with his chest turned and leaning so far, his hand so far ahead, after so long a heave, holding on so much longer.
let ploughing=getEnv("PLOUGH",(when busy:"0.8" else:"0.9")).parseFloat.float32 ## How well the road holds it when it comes down rolling.
let staying=getEnv("LIFT",(when busy:"1.5" else:"1e6")).parseFloat.float32 ## The most it leaves the road with as it rolls over a corner.
let stilts=getEnv("GIVE",(when busy:"0.06" else:"0.012")).parseFloat.float32 ## The share of it, doors and limbs, that is too thin to hold it up off the road.
let glancing=getEnv("GLANCE",(when busy:"-0.9" else:"0")).parseFloat.float32 ## Metres to the east of the middle of his shin that it aims for.
let vaulting=getEnv("VAULT","0.45,3.0,1,0.75,0").numbers ## It reaches for the van this long after the throw, starts to swing when its hands are so many metres off it, with one hand or both, so far to the near side of the roof.
let swinging=getEnv("SWING","0.95,2.3,6,0.9,1.0").numbers ## It hangs on so long, at arm's length so many metres, shoves off so fast, and shuts in so long.
let scrubbing=getEnv("SCRUB","0.8").parseFloat.float32 ## And how well it holds a van that is knocked sideways on its tyres.
let crouched=getEnv("CROUCH","-0.4,-0.35,-0.4").numbers ## Its hips, down from standing, in metres.
let outBy=getEnv("OUT","-3,-36").numbers ## The gap it leaves by, past the cab on its roof.
let wayBack=getEnv("BACK","0.4,30,1.95").numbers ## Down the street it steers for this x and z first, and after so long for his leg.
proc castOf*(bw,gt:RigidTake):Cast =
  let big=bw.heavy
  let car=gt.quick
  result=Cast(big:big,car:car)
  result.bw=buildFighter("bw",big.bones,proc(a:var Sculpture,c:Carry)=a.emit(big,c),tonnes[0],8.15,3,ankleTorque=fighterStrength[0].leg.torque.float32)
  result.gt=buildFighter("gt",car.bones,(proc(a:var Sculpture,c:Carry)=
    a.emit(car,c,Drive(beat:9.6,scale:gtScale,live:1,car:moveBy(0,0,0)))),tonnes[1],5.3,3.2,ankleTorque=fighterStrength[1].leg.torque.float32)

proc one(x,y,z:float32):Line=line(mark(0,x,y,z,rest))
proc fresh(b:Build,x,z,yaw,crouch:float32,width=0.42'f32,stagger=0.35'f32):Fighter =
  ## A ready stance. Take the lines apart from here.
  result=Fighter(bones:b.bones,idle:0)
  result.travel(mark(0,x,crouch,z,rest))
  result.turn=one(0,yaw,0)
  result.chest=one(10,0,0)
  result.head=one(-4,0,0)
  for s in RigSide:result.guard[s]=one(0.1,-1.0,1.7)
  result.stand(x,z,yaw,width,stagger)
proc wants(f:Fighter):Motion=(proc(t:float32):Carry=f.carryAt(t))
proc moved(c:Carry,by:Pose):Carry =
  result=c
  result.pelvis=by*c.pelvis
  result.chest=by*c.chest
  result.head=by*c.head
  for s in RigSide:
    result.thigh[s]=by*c.thigh[s]
    result.shin[s]=by*c.shin[s]
    result.foot[s]=by*c.foot[s]
    result.arm[s]=by*c.arm[s]
    result.fore[s]=by*c.fore[s]
    result.hand[s]=by*c.hand[s]
proc tone(t,tension,stance:float32):Tone=Tone(t:t,tension:tension,stance:stance)
const beyond = 130'f32 ## How far up the avenue gives way once it has been thrown there.
proc road(p:var FightPlan,far=60'f32)=p.street([-30'f32,-60],[30'f32,(when busy:beyond else:far)])

proc parked(p:var FightPlan,s:Street,after:RagdollTake=nil,upto=0'f32,but:openArray[string]=[]) =
  when busy:p.park(s,after,upto,[-56'f32,beyond-4],26,settled=true,but=but) else:p.park(s,after,upto)
  # The arcade on the west corners.
  for z in [-28'f32,28]:p.prop("wall" & $int(z),vec3(-30,12,z),vec3(27.5,24,25))
  when busy:
    for i,q in pavements:p.prop("pavement" & $i,vec3(q[0],0,q[1]),vec3(q[2],0.40,q[3]))

proc then(a,b:Motion,at:float32,over=0.3'f32):Motion=hands(a,b,at,at+over)

# ---- The car, and the machine on its own boots before the solver has it --------
func avenue*(t:float32):float32 =
  ## The car along the avenue: flat out, then on its claws, then still.
  let u=clamp(t-brakeAt,0'f32,braking)
  tailAt+flatOut*(min(t,brakeAt)-slam)+flatOut*(u-u*u/(2*braking))
func spun*(t:float32):float32 =
  ## Its heading. It goes under him facing away and stops facing his back.
  180*smoothstep(brakeAt+0.08,halt-0.12,t)
let rest0* = avenue(99) ## Where it stops the first time.
func rush(t:float32):float32 =
  ## Metres covered since the first dash began: up to speed, along on its hip, and then
  ## claws in the road until it stops.
  let u=max(0'f32,t-dash)
  let k=min(u,gather)
  result=sprint*k*k/(2*gather)+sprint*max(0'f32,min(t,hips)-dash-gather)
  if t<=hips:return
  let a=min(t,claws)-hips
  result+=sprint*a-rasp*a*a/2
  if t<=claws:return
  let left=sprint-rasp*(claws-hips)
  let long=round-claws
  let b=min(t,round)-claws
  result+=left*(b-b*b/(2*long))
func place(t:float32):Pose=moveBy(lane,0,avenue(t))*spin(0,spun(t),0)
const wide = 4.5'f32 # Metres to the side of him as it goes by.
func across(t:float32):float32=lane+(wide-lane)*smoothstep(dash+0.7,pass-0.35,t)
proc turnedAt():float32=rest0-rush(round) ## Where it is when it has turned round.
func ground(x,z,yaw:float32):Pose=moveBy(x,0,z)*spin(0,yaw,0)
func pace(m:Bout):float32=(m.leapTo[2]-crestAt)/aloft ## Along the road, in the air.
func spring*(m:Bout):float32 =
  ## The instant it leaves the ground, read back from the jump.
  let v=climbing*m.pace
  crest+(v-sqrt(v*v+2*9.81'f32*crestHigh))/9.81'f32
proc loop(m:Bout,t:float32):Pose =
  ## From his fist to his back: past him, round, at him and off the ground.
  if t<round:
    let come=smoothstep(claws-0.05,round,t)
    return ground(wide-(wide-lane)*come,rest0-rush(t),180+180*smoothstep(claws-0.12,round-0.25,t))
  let quick=m.pace
  let off=m.spring
  let start=turnedAt()
  if t<off:
    let far=crestAt+quick*(off-crest)-start
    let long=off-round
    return moveBy(lerp(lane,m.leapTo[0],(off-crest)/aloft*smoothstep(round,off,t)),0,start+far*pow((t-round)/long,quick*long/far))
  let u=t-crest
  let share=min(1.2'f32,u/aloft)
  moveBy(lerp(lane,m.leapTo[0],share),crestHigh+climbing*quick*u-9.81'f32*u*u/2,crestAt+quick*u)

proc passer(c:Cast):Fighter =
  ## World clock. Up out of the skid, at him, and down as he swings.
  result=c.gt.fresh(lane,rest0,180,-0.75,0.35,0.5)
  var path= @[mark(halt-0.3,lane,-0.75,rest0,rest),mark(halt+0.28,lane,-0.32,rest0,rest)]
  for i in 0..28:
    let t=dash+(dive+0.2-dash)*i.float32/28
    let low=smoothstep(dive-0.4,dive,t)
    path.add mark(t,across(t),-0.55-0.30*low,rest0-rush(t))
  result.root=line(path)
  result.turn=line(mark(halt-0.2,6,180,0,rest),mark(dash+0.35,20,180,0),mark(dive-0.3,14,180,0),mark(dive,-8,180,0,rest))
  result.head=line(mark(dive-0.3,-14,0,0,rest),mark(dive,8,0,0,rest))
  var chest= @[mark(halt-0.2,14,0,0,rest),mark(halt+0.3,-2,0,0,rest)]
  var guard:array[RigSide,seq[Mark]]
  for s in RigSide:guard[s]= @[mark(halt-0.2,0.6,-0.9,0.7,rest)]
  var t=dash+0.30
  var side=starboard
  var n=0
  while t<dive+0.1:
    let v=sprint*min(1'f32,(t-dash)/gather)
    let sway=if side==port:1'f32 else: -1'f32
    result.pace(side,t,across(t)-side.outward*0.5,rest0-rush(t)-min(1.05'f32,0.25+v*0.07),180,min(0.40'f32,(if n<2:0.27'f32 else:0.39)),0.5)
    if t<dive-0.2:
      chest.add mark(t,10,-20*sway,0)
      for s in RigSide:guard[s].add mark(t,0.3,-0.7,0.35+0.85*(if s==side: -1'f32 else:1'f32))
    t+=(if n==0:0.30'f32 else:0.26'f32)
    side=if side==port:starboard else:port
    inc n
  chest.add mark(dive,6,-8,0,rest)
  for s in RigSide:guard[s].add mark(dive,0.8,-0.9,0.6,rest)
  result.chest=line(chest)
  for s in RigSide:result.guard[s]=line(guard[s])

proc sliding(c:Cast):Fighter =
  ## World clock. Down on one hip with its boots in front and a hand behind it, then up on
  ## its claws with the other hand in the road, leaning into the turn. `loop` carries it.
  result=c.gt.fresh(0,0,0,-1.9,0.25,0.9)
  result.travel(mark(dive-0.2,0,-1.2,0,rest),mark(hips,0,-2.15,-0.3,rest),mark(claws,0,-2.1,-0.3,rest),mark(claws+0.35,0,-1.55,0),mark(round-0.3,0,-1.25,0,rest))
  result.turn=line(mark(dive-0.2,0,0,0,rest),mark(hips,-42,0,14,rest),mark(claws-0.05,-38,0,16,rest),mark(claws+0.35,12,0,20),mark(round-0.45,20,0,10),mark(round,14,0,0,rest))
  result.chest=line(mark(dive-0.2,8,0,0,rest),mark(hips,14,-22,0,rest),mark(claws-0.05,16,-20,0,rest),mark(claws+0.40,30,18,6),mark(round-0.2,22,0,0,rest))
  result.head=line(mark(dive-0.2,0,0,0,rest),mark(hips,30,10,0,rest),mark(claws,20,20,0,rest),mark(claws+0.35,-20,40,0),mark(round-0.2,-18,0,0,rest))
  result.guard[starboard]=line(mark(dive-0.2,0.5,-0.9,0.6,rest),mark(hips,1.1,-1.7,-0.9,rest),mark(claws,1.1,-1.7,-0.8,rest),mark(claws+0.35,1.0,-2.2,0.9),mark(round-0.4,0.8,-2.2,1.0,rest),mark(round,0.5,-1.0,0.8,rest))
  result.guard[port]=line(mark(dive-0.2,0.5,-0.9,0.6,rest),mark(hips,0.5,-0.2,1.5,rest),mark(claws,0.7,-0.3,1.3,rest),mark(claws+0.4,1.5,0.3,-0.5),mark(round-0.3,0.9,-0.8,0.2,rest),mark(round,0.5,-1.0,0.8,rest))
  let a=result.bones.ankle
  result.pace(port,claws+0.22,a[port][0]-0.75,a[port][2]+0.7,0,0.24,0.15)
  result.pace(starboard,claws+0.40,a[starboard][0]+0.75,a[starboard][2]-0.7,0,0.24,0.15)

proc flying(c:Cast):Fighter =
  ## World clock. Knees up, arms coming over for his collar. It stands at the origin:
  ## `loop` carries it.
  result=c.gt.fresh(0,0,0,-0.75,0.42,0.3)
  result.turn=line(mark(crest,0,0,0,rest),mark(landed+0.1,30,0,0,rest))
  result.chest=line(mark(crest,-8,0,0,rest),mark(landed+0.1,14,0,0,rest))
  result.head=one(-22,0,0)
  for s in RigSide:result.guard[s]=line(mark(crest+0.1,0.5,-0.9,0.2,rest),mark(crest+0.45,0.15,1.2,1.2),mark(landed+0.35,0,-0.2,1.7,rest))

proc sprinting(m:Bout):Fighter =
  ## World clock. Low out of the slide, head down, and everything into the last stride.
  let off=m.spring
  result=m.crew.gt.fresh(lane,turnedAt(),0,-0.95,0.45,0.5)
  var path= @[mark(round-0.3,lane,-1.05,turnedAt(),rest)]
  for i in 0..16:
    let t=round+(off-round)*i.float32/16
    let at=m.loop(t).translationPart
    path.add mark(t,at[0],-0.85+0.35*smoothstep(round,round+0.5,t)-0.12*smoothstep(off-0.26,off-0.10,t)+0.42*smoothstep(off-0.10,off,t),at[2])
  result.root=line(path)
  result.turn=line(mark(round-0.3,14,0,0,rest),mark(round+0.25,28,0,0),mark(off-0.2,18,0,0),mark(off,6,0,0,rest))
  result.head=line(mark(round-0.3,-14,0,0,rest),mark(round+0.3,-22,0,0,rest))
  var chest= @[mark(round-0.3,16,0,0,rest)]
  var guard:array[RigSide,seq[Mark]]
  for s in RigSide:guard[s]= @[mark(round-0.3,0.5,-1.0,0.8,rest)]
  var side=port
  for k in 0..5: # The last two never land. They are what takes its boots off the road.
    let t=off-0.95+k.float32*0.265
    let at=m.loop(t).translationPart
    let sway=if side==port:1'f32 else: -1'f32
    result.pace(side,t,at[0]+side.outward*0.5,at[2]+(if k==3:0.35'f32 else:0.55),0,(if k==0:0.30'f32 else:0.40),0.45)
    chest.add mark(t,10,-20*sway,0)
    for s in RigSide:guard[s].add mark(t,0.3,-0.7,0.35+0.85*(if s==side: -1'f32 else:1'f32))
    side=if side==port:starboard else:port
  result.chest=line(chest)
  for s in RigSide:result.guard[s]=line(guard[s])

func angleTo(heading:float32,way:Vec3):float32 =
  ## Degrees from a heading to a direction, the short way.
  let a=heading*PI.float32/180-arctan2(way[0],way[2])
  arctan2(sin(a),cos(a))*180/PI.float32
func under(x,z,yaw:float32,side:RigSide,ahead=0'f32,apart=1.75'f32):Vec3 =
  ## Where a boot goes for a machine at x, z that faces yaw.
  vec3(x,0,z)+spin(0,yaw,0).point(vec3(side.outward*apart,0,ahead))

proc running(m:Bout,t:float32):Carry =
  ## The GT before the solver has it: opening on its claws, at him, under his fist, and in the air.
  let off=m.spring
  if t<halt:result=m.duck.carryAt(max(t,halt-0.4)).moved(place(t)*(moveBy(lane,0,rest0)*spin(0,180,0)).invert)
  elif t<round:
    result=m.slider.carryAt(t).moved(m.loop(t))
    if t<hips:
      let run=m.duck.carryAt(t)
      let down=result
      result=then((proc(q:float32):Carry=run),(proc(q:float32):Carry=down),dive-0.05,hips-dive+0.02)(t)
    elif t>round-0.3:
      let turned=result
      let set=m.sprinter.carryAt(round).moved(m.loop(t)*m.loop(round).invert)
      result=then((proc(q:float32):Carry=turned),(proc(q:float32):Carry=set),round-0.3,0.28)(t)
  elif t<off:result=m.sprinter.carryAt(t)
  else:
    let air=m.flyer.carryAt(t).moved(m.loop(t))
    let last=m.sprinter.carryAt(off-0.01).moved(m.loop(t)*m.loop(off-0.01).invert)
    result=then((proc(q:float32):Carry=last),(proc(q:float32):Carry=air),off,0.24)(t)
  result=m.crew.gt.asSolved(result) # No seam where the solver takes over.
  if t>dive-0.35 and t<round:
    # It lies on the road, not in it or over it.
    var low=9'f32
    for h in m.crew.gt.hullsOf(result):
      for q in h:low=min(low,q[1])
    let settled=if low<0:smoothstep(dive-0.35,dive-0.2,t) else:smoothstep(dive-0.1,hips,t)
    result=result.moved(moveBy(0,-low*settled*(1-smoothstep(round-0.2,round,t)),0))
  if t>crest and m.cuts.len>2:
    # The solver sets its knees its own way the moment it has them. Get there first.
    let settled=m.cuts[2].take.carryAt(m.crew.gt,0).moved(m.loop(t)*m.loop(contact).invert)
    let own=result
    result=then((proc(q:float32):Carry=own),(proc(q:float32):Carry=settled),crest+0.12,contact-crest-0.14)(t)

const catching=0.16'f32 ## From reaching for the van to having it.
const opening=1.35'f32 ## Seconds the last change takes.
type Folded=tuple[beat,scale,live:float32]
func folding(way:float32):Folded =
  ## Going over, by how far round it is. First it curls up, which is what lets it roll.
  ## The panels swing in while it is on its back, and it stretches out into a car as the
  ## front wheels come down. The last of them shut when the tail lands.
  result.beat=lerp(lerp(5.05'f32,2.62,smoothstep(0.10,0.62,way)),2.3,smoothstep(0.62,1,way))
  result.scale=lerp(gtScale,roadScale,smoothstep(0.12,0.75,way))
  result.live=1-smoothstep(0.42,0.97,way)
proc curled(c:Cast):Carry =
  ## Knees up, head in, about its own hips.
  var f=c.gt.fresh(0,0.3,0,-1.9,0.3,0)
  f.turn=one(30,0,0)
  f.chest=one(80,0,0)
  f.head=one(40,0,0)
  for s in RigSide:f.guard[s]=one(-0.1,-1.3,0.9)
  let q=f.carryAt(0)
  q.moved(q.pelvis.invert)
proc tucking(lying,ball:Carry,way:float32):Carry =
  ## Its limbs in the frame that turns.
  then((proc(q:float32):Carry=lying),(proc(q:float32):Carry=ball),0,0.24)(way)

proc backWheels(m:Bout,t:float32):seq[Vec3]
proc dived(m:var Bout,go,heading:float32):Tumble
proc pose*(m:Bout,gt:bool,t:float32):Carry
proc drive*(m:Bout,t:float32):Drive
proc carAt*(m:Bout,q:Motorist,t:float32):Pose
proc fight*(c:Cast,dir:string,keep=false,until=99'f32):Bout =
  ## `keep` reads the takes the pictures were made from and simulates nothing.
  ## `until` stops early while a beat is being worked out.
  createDir dir
  result.crew=c
  result.street=avenueTraffic(dir,keep)
  # -------- 0. Fists down on empty road. He turns, comes at it, swings, and turns again
  var wall=c.bw.fresh(0,home,180,-0.35,0.68,0.25)
  let s0=slam
  # From the turn on: a run at it, a swing with everything behind it, and his arm in the
  # road to the elbow. He is still getting it out when the car comes back.
  let runs= @[mark(4.6,0,-0.42,home+0.5),mark(5.1,0,-0.40,home+1.7),mark(5.6,0,-0.36,home+3.5),mark(6.1,0,-0.36,home+5.5),mark(6.5,0.1,-0.5,home+7.2),
    mark(pass,0.2,-0.85,home+8.5),mark(7.15,0.3,-1.3,home+10.0),mark(7.5,0.3,-1.95,home+11.0,rest),mark((when busy:shake-0.65 else:9.1),0.3,-1.9,home+11.0,rest),
    mark(9.7,0.1,-0.8,home+11.3),mark(10.4,0,-0.45,home+11.4,rest)]
  let turns= @[mark(4.7,2,4,0,rest),mark(5.6,6,4,0),mark(pass,10,-6,0),mark(7.5,24,-4,0,rest),mark((when busy:shake-0.5 else:9.1),22,-4,0,rest),mark((when busy:shake+0.3 else:9.8),2,4,0),mark(10.5,0,12,0,rest)]
  let bows= @[mark(4.5,8,6,0),mark(5.4,8,12,0),mark(pass-0.55,4,46,0,rest),mark(pass-0.03,36,-40,0),mark(7.5,60,-30,0,rest)] &
    (when busy: @[mark(shake-0.70,58,-10,0,rest),mark(shake-0.35,40,16,0,rest),mark(shake,24,-62,0),mark(shake+0.55,10,6,0),mark(9.7,8,10,0)] else: @[mark(9.0,58,-30,0,rest),mark(9.7,14,10,0)]) & @[mark(10.45,8,56,0,rest)]
  wall.travel(@[mark(0,0,-0.35,home,rest),mark(1.3,0,-0.35,home,rest),mark(s0-0.45,0,-0.15,home+0.3,rest),mark(s0-0.28,0,-0.25,home+0.2),mark(s0,0,-1.15,home-0.3,rest),
    mark(s0+0.35,0,-1.05,home-0.3,rest),mark(3.75,0,-0.40,home)] & runs)
  wall.turn=line(@[mark(s0+0.35,0,180,0,rest),mark(3.7,0,110,0),mark(4.25,0,35,0)] & turns)
  for q in [(port,3.52'f32,115'f32,0'f32,0'f32),(starboard,3.92,60,0.2,0),(port,4.32,12,0.4,0.2),(starboard,4.72,0,0.7,0.2),
      (port,5.12,0,2.2,0.9),(starboard,5.50,0,3.6,0.9),(port,5.88,0,5.1,0.9),(starboard,6.26,0,6.6,0.9),(port,6.62,0,8.0,1.3),
      (starboard,7.08,0,9.6,1.2),(port,7.46,0,10.6,1.6),(starboard,9.55,4,11.0,0.3),(port,9.95,8,11.2,0.5)]:
    let at=under(0,home+q[3],q[2],q[0],q[4])
    wall.pace(q[0],q[1],at[0],at[2],q[2],0.37,0.4)
  wall.chest=line(@[mark(0,3,0,0,rest),mark(1.3,3,0,0,rest),mark(s0-0.45,-22,0,0,rest),mark(s0-0.28,-16,0,0),mark(s0,72,0,0,rest),mark(s0+0.35,66,0,0,rest),
    mark(3.6,14,-24,0)] & bows)
  wall.head=line(mark(0,4,0,0,rest),mark(s0-0.3,18,0,0,rest),mark(s0+0.3,24,0,0,rest),mark(3.6,-4,-40,0),mark(4.6,2,0,0,rest),mark(pass-0.6,8,0,0,rest),
    mark(7.5,-20,0,0,rest),mark(8.6,-14,20,0,rest),mark(9.3,-6,40,0),mark(10.4,-4,48,0,rest))
  var fists:array[RigSide,seq[Mark]]
  fists[starboard]= @[mark(4.8,0.4,-0.9,1.4,rest),mark(pass-0.55,1.4,-0.6,-1.5,rest),mark(pass-0.03,0.4,-1.4,2.4),mark(7.4,-0.2,-2.6,2.2,rest)] &
    (when busy: @[mark(shake-0.70,-0.1,-2.5,2.2,rest),mark(shake-0.35,0.7,-1.1,1.6,rest),mark(shake,-1.5,0.0,2.2),mark(shake+0.5,0.6,-1.2,1.0),mark(9.6,0.6,-1.2,1.0)] else: @[mark(9.0,-0.2,-2.6,2.2,rest),mark(9.6,0.6,-1.2,1.0)]) & @[mark(10.4,1.4,-0.4,-1.0,rest)]
  fists[port]= @[mark(4.8,0.4,-0.9,1.4,rest),mark(pass-0.5,0.2,-0.8,1.7,rest),mark(7.5,0.9,-2.0,1.6,rest),mark(9.1,0.9,-2.0,1.6,rest),mark(9.8,0.5,-1.1,1.2,rest)]
  for s in RigSide:
    wall.guard[s]=line(@[mark(0,0.3,-2.3,0.5,rest),mark(1.3,0.3,-2.3,0.5,rest),mark(s0-0.75,0.1,-0.4,1.7),mark(s0-0.45,-0.35,2.4,-0.4,rest),mark(s0-0.28,-0.35,2.4,0.2),
      mark(s0,-0.7,-1.4,2.6,rest),mark(s0+0.35,-0.6,-1.4,2.5,rest),mark(3.8,0.7,-1.4,1.0)] & fists[s])
  var p=ragdollPlan(min(until+0.02,contact+0.05))
  p.road
  p.enlist(c.bw,wall.wants,[tone(0,1,1)],grip=1.0,reflex=Reflexes(slack:0.04,floor:0.5,recover:0.3))
  for s in RigSide:p.punch(c.bw,s,s0-0.26,s0+0.10,"",vec3(-s.outward*0.45,-0.1,home-5.6),30,1.5e6)
  # A roundhouse where its chest would have been, and on down into the road.
  p.punch(c.bw,starboard,pass-0.28,pass+0.05,"",vec3(3.2,4.2,home+12.0),22,1.2e6)
  when busy:
    # There is a cab where the road was. It is still on his fist when he straightens up, and
    # it goes the way he shakes it.
    let cab=result.street.cars[result.street.named("cab")].rests
    let hood=cab.point(vec3(0,0.30,1.35))
    p.punch(c.bw,starboard,pass+0.10,7.5,"",hood-vec3(0,0.9,0),22,2.2e6)
    p.grab(c.bw,starboard,pass+0.22,shake-0.02,"cab",hood,1.3,16,hold=1.2e6)
  else:p.punch(c.bw,starboard,pass+0.12,8.95,"",vec3(1.2,-0.8,home+15.0),22,2.2e6)
  p.parked result.street
  let a=p.bake(dir/"wait",keep=keep)
  var shown=a
  when busy:
    # What is seen of it: he drives his fist through the bonnet, rips the cab out of the
    # road and slings it back past the small one. A take of its own that ends as the other
    # does, so the rest of the fight is not moved by where a cab lands.
    var sling=wall
    let wound=slung-throwing[3] # Bent double over it, before he heaves.
    sling.travel(@[mark(0,0,-0.35,home,rest),mark(1.3,0,-0.35,home,rest),mark(s0-0.45,0,-0.15,home+0.3,rest),mark(s0-0.28,0,-0.25,home+0.2),mark(s0,0,-1.15,home-0.3,rest),
      mark(s0+0.35,0,-1.05,home-0.3,rest),mark(3.75,0,-0.40,home),mark(4.6,0,-0.42,home+0.5),mark(5.1,0,-0.40,home+1.7),mark(5.6,0,-0.36,home+3.5),mark(6.1,0,-0.36,home+5.5),mark(6.5,0.1,-0.5,home+7.2),
      mark(pass,0.2,-0.85,home+8.5),mark(7.15,0.3,-1.3,home+10.0),mark(7.45,0.3,-1.95,home+11.0,rest),mark(wound,0.3,-1.95,home+11.0,rest),
      mark(slung,0.2,-0.7,home+10.8),mark(slung+0.35,0.2,-0.6,home+10.6,rest),mark(9.7,0.1,-0.7,home+11.3),mark(10.4,0,-0.45,home+11.4,rest)])
    sling.turn=line(mark(s0+0.35,0,180,0,rest),mark(3.7,0,110,0),mark(4.25,0,35,0),mark(4.7,2,4,0,rest),mark(5.6,6,4,0),mark(pass,10,-6,0),mark(7.45,24,-4,0,rest),mark(wound,24,-6,0,rest),mark(slung,-8,throwing[0]*0.4'f32,0),mark(slung+0.3,-4,throwing[0]*0.5'f32,0,rest),mark(10.5,0,12,0,rest))
    sling.chest=line(mark(0,3,0,0,rest),mark(1.3,3,0,0,rest),mark(s0-0.45,-22,0,0,rest),mark(s0-0.28,-16,0,0),mark(s0,72,0,0,rest),mark(s0+0.35,66,0,0,rest),mark(3.6,14,-24,0),mark(4.5,8,6,0),mark(5.4,8,12,0),mark(pass-0.55,4,46,0,rest),mark(pass-0.03,36,-40,0),mark(7.45,62,-30,0,rest),mark(wound,60,-34,0,rest),mark(slung,throwing[1],throwing[0],0),mark(slung+0.2,throwing[1]-14,throwing[0]+10,0,rest),mark(9.7,8,20,0),mark(10.45,8,56,0,rest))
    sling.guard[starboard]=line(mark(0,0.3,-2.3,0.5,rest),mark(1.3,0.3,-2.3,0.5,rest),mark(s0-0.75,0.1,-0.4,1.7),mark(s0-0.45,-0.35,2.4,-0.4,rest),mark(s0-0.28,-0.35,2.4,0.2),
      mark(s0,-0.7,-1.4,2.6,rest),mark(s0+0.35,-0.6,-1.4,2.5,rest),mark(3.8,0.7,-1.4,1.0),mark(4.8,0.4,-0.9,1.4,rest),mark(pass-0.55,1.4,-0.6,-1.5,rest),mark(pass-0.03,0.4,-1.4,2.4),mark(7.4,-0.2,-2.6,2.2,rest),mark(wound,-0.2,-2.6,2.2,rest),
      mark(slung-0.12,0.2,2.0,2.0),mark(slung,0.3,2.9,throwing[2]),mark(slung+0.25,0.5,1.6,-1.8,rest),mark(9.6,0.6,-1.2,1.0),mark(10.4,1.4,-0.4,-1.0,rest))
    var u=ragdollPlan(min(until,contact+3.5)) # Until the cab has slid to a stop.
    u.road
    u.enlist(c.bw,sling.wants,[tone(0,1,1)],grip=1.0,reflex=Reflexes(slack:0.04,floor:0.5,recover:0.3))
    for s in RigSide:u.punch(c.bw,s,s0-0.26,s0+0.10,"",vec3(-s.outward*0.45,-0.1,home-5.6),30,1.5e6)
    u.punch(c.bw,starboard,pass-0.28,pass+0.05,"",vec3(3.2,4.2,home+12.0),22,1.2e6)
    let lid=result.street.cars[result.street.named("cab")].rests.point(vec3(0,0.30,1.35))
    u.punch(c.bw,starboard,pass+0.10,7.42,"",lid-vec3(0,1.1,0),26,3.0e6)
    u.grab(c.bw,starboard,pass+0.22,slung+throwing[4],"cab",lid,1.3,16,hold=3e6)
    u.parked result.street
    shown=u.bake(dir/"sling",keep=keep)
    result.after=a
  # The opening is a take of its own, so the fists can be worked on without moving a
  # single later blow. They meet at the cut, where nobody can see the join.
  let s1=s0-0.2'f32 # Arms this heavy arrive late.
  var smash=wall
  smash.travel(@[mark(0,0,-0.35,home,rest),mark(1.3,0,-0.35,home,rest),mark(s1-0.45,0,-0.15,home+0.3,rest),mark(s1-0.28,0,-0.25,home+0.2),
    mark(s1,0,-2.05,home-0.4,rest),mark(s1+0.55,0,-2.0,home-0.4,rest),mark(3.75,0,-0.40,home)] & runs)
  smash.turn=line(@[mark(s1-0.28,-4,180,0,rest),mark(s1,24,180,0,rest),mark(s1+0.5,22,180,0,rest),mark(3.7,0,110,0),mark(4.25,0,35,0)] & turns)
  smash.chest=line(@[mark(0,3,0,0,rest),mark(1.3,3,0,0,rest),mark(s1-0.45,-22,0,0,rest),mark(s1-0.28,-16,0,0),mark(s1,88,0,0,rest),mark(s1+0.55,84,0,0,rest),
    mark(3.7,14,-24,0)] & bows)
  for s in RigSide:
    smash.guard[s]=line(@[mark(0,0.3,-2.3,0.5,rest),mark(1.3,0.3,-2.3,0.5,rest),mark(s1-0.75,0.1,-0.4,1.7),mark(s1-0.45,-0.35,2.4,-0.4,rest),mark(s1-0.28,-0.35,2.4,0.2),
      mark(s1,-0.7,-2.7,1.2,rest),mark(s1+0.55,-0.7,-2.7,1.2,rest),mark(3.85,0.7,-1.4,1.0)] & fists[s])
  var o=ragdollPlan(min(until+0.02,handover+0.05))
  o.road
  o.enlist(c.bw,smash.wants,[tone(0,1,1),tone(s1-0.35,1,1),tone(s1-0.2,1.5,1),tone(s1+0.4,1.5,1),tone(s1+0.9,1,1)],grip=1.0,reflex=Reflexes(slack:0.04,floor:0.5,recover:0.3))
  for s in RigSide:o.punch(c.bw,s,s1-0.26,s1+0.42,"",vec3(-s.outward*0.45,-0.9,home-3.3),30,2.5e6)
  o.parked result.street
  result.cuts.add Cut(take:o.bake(dir/"slam",keep=keep),start:0)
  result.cuts.add Cut(take:shown.later(handover),start:handover)
  result.duck=c.passer
  result.flyer=c.flying
  result.slider=c.sliding
  let back=a.carryAt(c.bw,min(contact,a.seconds)).pelvis.point(c.bw.bones.waist)
  result.leapTo=vec3(back[0]+0.3,0,back[2]-2.9)
  result.sprinter=result.sprinting
  echo "  it jumps at ",result.spring," from ",result.loop(result.spring).translationPart[2]," at ",result.pace," m/s"
  if until<contact:return

  # From here on it is one take.
  let t0=contact
  const caught=3.50'f32 # His hands close on it.
  var bw:Motion=(proc(t:float32):Carry=wall.carryAt(t+t0))
  let whole=result
  var gt:Motion=(proc(t:float32):Carry=whole.running(t+t0))
  var bwTone= @[tone(0,1,1)]
  var gtTone= @[tone(0,1,1)]
  var moves:seq[proc(p:var FightPlan)]
  let street=result.street
  proc roll(seconds:float32,name:string):RagdollTake =
    var p=ragdollPlan(min(until-t0,seconds))
    p.road(if seconds>caught+0.5:beyond else:60'f32)
    p.enlist(c.bw,bw,bwTone,after=a,since=t0,grip=1.0,reflex=Reflexes(slack:0.05,floor:0.5,recover:0.35))
    p.enlist(c.gt,gt,gtTone,reflex=Reflexes(slack:0.05,floor:0.5,recover:0.35))
    p.parked(street,a,contact)
    for m in moves:p.m
    p.bake(dir/name,keep=keep)
  proc spot(r:RagdollTake,b:Build,t,yaw:float32):Vec3 =
    ## The ground under a machine that faces along the avenue.
    let w=b.bones.waist
    let q=r.carryAt(b,t).pelvis.point(w)
    let k=if abs(yaw)>90: -1'f32 else:1'f32
    vec3(q[0]-w[0]*k,0,q[2]-w[2]*k)
  proc handhold(r:RagdollTake,b:Build,side:RigSide,on:Build,t:float32,parts:openArray[Limb]):tuple[body:string,spot:Vec3,gap:float32] =
    ## Whatever part of the other machine this hand can really get hold of.
    let palm=r.rideAt(b.id(if side==port:foreL else:foreR),t).point(b.palm(side))
    result.gap=1e9
    let boxes=r.hullsAt(on,t)
    for l in parts:
      for i in 0..7:
        for k in i..7: # Corners, edges, faces and the middle.
          let q=(boxes[ord(l)][i]+boxes[ord(l)][k])*0.5
          if length(q-palm)<result.gap:
            result=(on.id(l),r.rideAt(on.id(l),t).invert.point(q),length(q-palm))
  # ------------------------------------------ 1. Out of the air and on to his back
  const h=landed-contact
  block:
    let b=a.spot(c.bw,t0,0)
    var f=c.bw.fresh(b[0],b[2],0,-0.45,0.68,0.25)
    # Eighteen tonnes between the shoulders. He goes down on a knee and a fist.
    f.travel(mark(0,b[0],-0.45,b[2],rest),mark(h,b[0],-0.5,b[2]),mark(h+0.60,b[0]+0.1,-1.75,b[2]+2.2,rest),mark(1.35,b[0]+0.1,-1.7,b[2]+2.2,rest),mark(2.35,b[0],-0.6,b[2]+2.6,rest))
    f.turn=line(mark(h,0,8,0,rest),mark(h+0.6,8,-6,-4,rest),mark(1.25,4,-6,-4,rest),mark(2.25,2,0,0,rest))
    f.chest=line(mark(h,8,50,0,rest),mark(h+0.55,40,-10,0,rest),mark(1.25,26,-14,0,rest),mark(2.35,12,0,0,rest))
    f.head=line(mark(h,-4,44,0,rest),mark(h+0.5,24,0,0,rest),mark(1.25,-14,-30,0,rest))
    f.pace(starboard,h+0.34,b[0]+1.7,b[2]+1.7,0,0.36,0.3)
    f.pace(port,h+0.72,b[0]-1.7,b[2]+3.7,0,0.36,0.3)
    f.pace(starboard,2.15,b[0]+1.7,b[2]+2.2,0,0.5,0.3)
    f.guard[port]=line(mark(h,0.5,-1.1,1.2,rest),mark(h+0.6,0.5,-2.5,1.9,rest),mark(1.3,0.6,-1.4,1.7,rest),mark(1.85,0.6,-1.0,1.5,rest))
    f.guard[starboard]=line(mark(h,1.4,-0.4,-1.0,rest),mark(h+0.6,0.4,-2.4,1.8,rest),mark(1.15,0.4,-2.4,1.8,rest),mark(2.25,0.6,-1.0,1.5,rest))
    bw=bw.then(f.wants,h-0.02,0.14)
    bwTone= @[tone(0,1,1),tone(h,1,1),tone(h+0.04,0.5,0.45),tone(h+0.5,0.8,0.8),tone(h+0.9,1,1)]
    gtTone= @[tone(0,1,0)]
    moves.add proc(p:var FightPlan) =
      for s in RigSide:p.grab(c.gt,s,h-0.20,(if s==starboard:caught+0.1 else:1.30'f32),c.bw.id(pelvisBody),vec3(0.3+s.outward*1.1,6.9,-0.1),1.5,16,hold=1.5e6)
  let up=roll(1.95,"land")

  # ------------------------------ 3. It hammers at his head; he reaches back for it
  const over=4.20'f32 # It is above his head, on its way to the road.
  # What his arms give it, metres a second, some of it lost to his own grip. Down the street,
  # not up: high would only hang.
  let hurl=when busy:(let q=getEnv("HURL","4,1,42").split(',');vec3(q[0].parseFloat.float32,q[1].parseFloat.float32,q[2].parseFloat.float32)) else:vec3(9,-12,47)
  block:
    let b=up.spot(c.bw,1.35,0)
    var f=c.bw.fresh(b[0],b[2],0,-1.7,0.68,0.25)
    # He gets up with it on him, a boot planted behind the load, one arm then both
    # feeling for it.
    f.travel(mark(1.25,b[0],-1.7,b[2],rest),mark(2.15,b[0]-0.1,-0.7,b[2]+0.90),mark(2.75,b[0]-0.3,-0.6,b[2]+0.90),mark(caught,b[0]-0.3,-0.7,b[2]+0.80,rest),
      mark(over-0.2,b[0]-0.3,-0.5,b[2]+1.30),mark(over+0.25,b[0]-0.3,-0.8,b[2]+1.40,rest),mark(over+1.1,b[0]-0.3,-0.45,b[2]+2.60,rest))
    f.pace(starboard,2.05,b[0]+1.7,b[2]-1.00,0,0.38,0.3)
    f.pace(port,2.62,b[0]-1.9,b[2]+1.40,0,0.38,0.3)
    f.pace(starboard,3.15,b[0]+1.4,b[2]-1.60,0,0.38,0.3)
    f.pace(port,4.15,b[0]-2.0,b[2]+3.50,0,0.45,0.35)
    f.pace(starboard,4.80,b[0]+1.4,b[2]+3.70,0,0.42,0.35)
    f.turn=line(mark(1.25,0,-6,-4,rest),mark(2.10,14.0,30,4),mark(2.75,14.0,-28,-4),mark(caught,8.0,0,0,rest),mark(over+0.2,4.0,0,0,rest),mark(over+0.8,2,0,0,rest))
    f.chest=line(mark(1.25,26,-14,0,rest),mark(1.95,22.0,26,6),mark(2.55,22.0,-30,-6),mark(3.10,22.0,14,0),mark(caught,10.0,0,0,rest),mark(caught+0.15,10.0,0,0),mark(over+0.2,30.0,0,0,rest),mark(over+0.9,12,0,0,rest))
    f.head=line(mark(1.25,-14,-30,0,rest),mark(2.15,10,30,0),mark(2.75,14,-30,0),mark(caught,22,0,0,rest),mark(over+0.3,-20,0,0,rest))
    f.guard[port]=line(mark(1.25,0.6,-1.0,1.5,rest),mark(2.25,0.7,0.6,1.0),mark(2.85,0.2,1.9,-0.4),mark(caught,-0.1,2.1,-0.8,rest),mark(over,-0.1,2.3,1.2),mark(over+0.25,0,-0.6,2.6,rest))
    f.guard[starboard]=line(mark(1.25,0.4,-2.4,1.8,rest),mark(2.05,0.7,0.8,0.8),mark(2.45,0.2,2.1,-0.5),mark(caught,-0.1,2.1,-0.8,rest),mark(over,-0.1,2.3,1.2),mark(over+0.25,0,-0.6,2.6,rest))
    bw=bw.then(f.wants,1.35,0.3)
    bwTone.add tone(caught,1.4,1)
    bwTone.add tone(over+0.4,1,1)
    # It rides him: knees in, one hand on his collar, the other a fist.
    let before=gt
    gt=(proc(t:float32):Carry =
      result=before(t))
    gtTone.add tone(caught,1,0)
    gtTone.add tone(caught+0.2,0.35,0)
    moves.add proc(p:var FightPlan) =
      for at in [1.70'f32,2.25,2.80]:
        p.punch(c.gt,port,at-0.20,at+0.06,c.bw.id(chestBody),vec3(0.1,7.0,-0.3),17,1.2e6)
  moves.add proc(p:var FightPlan) =
    for s in RigSide:p.cling(c.gt,s,0.45,caught+0.05,c.bw.id(pelvisBody),vec3(0.3+s.outward*1.3,6.85,-2.3),1.6,hold=1.0e6)
  let ride=roll(caught+0.3,"ride")
  var held:array[RigSide,tuple[body:string,spot:Vec3,gap:float32]]
  held[starboard]=ride.handhold(c.bw,starboard,c.gt,caught-0.05,[chestBody,armR,armL,foreR,foreL,thighL,thighR,shinL,shinR])
  held[port]=ride.handhold(c.bw,port,c.gt,caught-0.05,[chestBody,pelvisBody,armL,thighL,thighR,shinL,shinR])
  for s in RigSide:echo "  he can reach ",held[s].body," at ",held[s].gap
  moves.add proc(p:var FightPlan) =
    for s in RigSide:
      p.grab(c.bw,s,caught-0.45,over-0.02,held[s].body,held[s].spot,1.2,13,hold=3.5e6)
    p.thrust(c.gt,caught+0.12,over-0.1,hurl)
  let rode=roll(6.4,"throw")
  # The moment it meets the road, on its head and shoulders and still going over.
  var thud=over+0.3'f32
  block found:
    while thud<rode.seconds-0.1:
      for h in rode.hullsAt(c.gt,thud):
        for q in h:
          if q[1]<0.12:break found
      thud+=1'f32/120

  block:
    let (a,b)=(rode.centreAt(c.gt,over-0.1),rode.centreAt(c.gt,thud))
    let v=rode.speedAt(c.gt,over-0.05)
    echo "  thrown at ",v," m/s, ",length(b-a)," m to the road in ",thud-over+0.1," s"
  # ---------------- 4. That was his one hit. It never stops turning over: it tucks its
  # limbs in, rolls out of the throw on its own wheels, and leaves in its own smoke
  const
    stalk=5.65'f32     # He finds his balance and goes after it.
  let fold=thud+0.05'f32
  block:
    let b=rode.spot(c.bw,5.25,0)
    var f=c.bw.fresh(b[0],b[2],0,-0.45,0.68,0.3)
    f.chest=line(mark(5.25,12,0,0,rest),mark(6.15,4,10,0,rest),mark(6.95,14,-8,0,rest))
    f.head=line(mark(5.25,-4,0,0,rest),mark(6.35,8,0,0,rest))
    for s in RigSide:f.guard[s]=line(mark(5.25,0.5,-1.6,1.0,rest),mark(6.35,0.7,-1.7,0.6,rest))
    bw=bw.then(f.wants,5.35,0.3)
    gtTone.add tone(over+0.1,0.3,0)

  # ------------------------ 5. He comes to finish it, and it goes through his bad leg
  block:
    let look=roll(max(fold+0.1'f32,stalk+0.05),"look")
    if until<20: # Only this far, to look at.
      result.cuts.add Cut(take:look,start:t0)
      return
    when not busy:
      let b=look.spot(c.bw,stalk,0)
    var before=look     # The take it goes into the change from,
    var since=0'f32     # when that began,
    var loose=fold      # and when it is on its own.
    var closed=fold
    when busy:
      block:
        # The van is going its way. It throws both hands out for the back of the roof, and the
        # ten metres a second it has over the van swing it round the corner of it.
        since=over+vaulting[0]
        let van=result.street.named("van")
        let there=result.street.cars[van].at(t0+since)
        var p=ragdollPlan(vaulting[1]+1.6'f32)
        p.road(beyond)
        p.enlist(c.bw,(proc(t:float32):Carry=bw(t+since)),[tone(0,1,1)],after=look,since=since,grip=1.0,reflex=Reflexes(slack:0.05,floor:0.5,recover:0.35))
        let whole=over+0.95'f32-since # About when its hands get there.
        let q=(proc():Fighter =
          var f=c.gt.fresh(0,0,0,-0.5,0.3,0.2)
          f.travel(mark(0,0,-0.5,0,rest),mark(whole,0,-0.4,0,rest),mark(whole+0.35,0,-1.9,0,rest))
          f.turn=line(mark(0,0,0,0,rest),mark(whole+0.1,0,0,0,rest),mark(whole+0.4,30,0,0,rest))
          f.chest=line(mark(0,-10,0,0,rest),mark(whole,20,0,0,rest),mark(whole+0.4,60,0,0,rest))
          f.head=line(mark(0,-20,0,0,rest),mark(whole+0.1,-10,0,0,rest),mark(whole+0.4,30,0,0,rest))
          for s in RigSide:f.guard[s]=line(mark(0,0.2,0.6,1.4,rest),mark(whole-0.1,0.1,1.2,2.4,rest),mark(whole+0.4,0,0.8,2.2,rest))
          f)()
        p.enlist(c.gt,q.wants,[tone(0,0.3,0),tone(0.12,1.1,0)],after=look,since=since,reflex=Reflexes(slack:0.05,floor:0.7,recover:0.2))
        p.parked(result.street,look,t0+since,but=["van"])
        p.enters(result.street.cars[van],there,result.street.cars[van].speed(t0+since),grip=0.12) # Rolling, until it is dragged off its line.
        let size=result.street.cars[van].body.outside
        proc edge(k:RigSide):Vec3=vec3(vaulting[3]-(if k==port:0'f32 else:0.9),size[1]-1.02'f32,-size[2]/2+0.25) ## The back edge of the roof.
        let hands0=if vaulting[2]>1: @[port,starboard] else: @[port]
        for k in hands0:
          p.grab(c.gt,k,0.04,9,"van",there.point(k.edge),1.0,14,hold=4.0e6)
        let vault=p.bake(dir/"vault",keep=keep)
        # When both hands have it.
        proc gap(t:float32):float32 =
          for k in hands0:
            let palm=vault.rideAt(c.gt.id(if k==port:foreL else:foreR),t).point(c.gt.palm(k))
            let at=vault.bodyAt("van",t).point(k.edge)
            result=max(result,length(palm-at))
        var shut=0'f32
        while shut<vault.seconds-0.1 and shut.gap>vaulting[1]:shut+=1'f32/120
        echo "  it reaches the van at ",t0+since+shut,", ",shut.gap," m off"
        closed=since+shut
        loose=closed
        before=vault
        result.street.cars[van].given(vault,t0+since)
      let fold=loose
      let stalk=max(stalk,loose+0.05'f32)
      let b=before.spot(c.bw,stalk-since,0)
    # Down and folding. The solver gives up its body here, with all the speed it had.
    result.was2=before.carryAt(c.gt,loose-since).pelvis
    const h=1'f32/60
    let whirl=spinBetween(before.carryAt(c.gt,loose-since-h).pelvis,result.was2,h)
    let gone=before.speedAt(c.gt,loose-since)
    result.lying=before.carryAt(c.gt,loose-since).moved(result.was2.invert)
    result.ball=c.curled
    let (lying,ball)=(result.lying,result.ball)
    when busy:
      # Its claws are in the road and its hands are on the van. That whips it round to face
      # the way it came, and it folds as it goes. The van weighs a sixth of it.
      let van=result.street.named("van")
      let had=before.bodyAt("van",loose-since)
      let size=result.street.cars[van].body.outside
      let held=vec3(vaulting[3],size[1]-1.02'f32,-size[2]/2+0.25)
      let load=Held(at:had,velocity:result.street.cars[van].speed(t0+loose-0.02),spin:spinBetween(before.bodyAt("van",loose-since-h),had,h)[1],
        size:size,mass:result.street.cars[van].body.tonnage,grip:held,base:3.6,track:1.74)
      proc hung(at:array[RigSide,Vec3],way:float32):Carry =
        ## Low on its claws, leaning back against the pull, with its hands where they hold.
        var f=c.gt.fresh(0,0,0,-1.35,0.55,0.45)
        f.turn=one(-8,0,0)
        f.chest=one(lerp(34'f32,62,way),0,0)
        f.head=one(-10,0,0)
        let frame=f.torsoAt(0).pelvis
        for s in RigSide:
          let goal=frame.point(at[s])
          f.reaches[s]= @[Reach(start: -2,hit: -1,hold:9,back:10,open:true,goal:proc(t:float32):Vec3=goal)]
        f.carryAt(0).moved(frame.invert)
      proc tucked(way:float32):float32=vaulting[4]*smoothstep(0.42,0.95,way)
      var outline:array[41,seq[Vec3]]
      for i in 0..40:
        var a:Sculpture
        let way=i.float32/40
        let d=way.folding
        let ahead:array[RigSide,Vec3]=[vec3(-0.5,3.2,2.6),vec3(0.5,3.2,2.6)]
        let arms=hung(ahead,way)
        a.emit(c.car,arms.tucking(ball,way.tucked),Drive(beat:d.beat,scale:d.scale,live:d.live,car:moveBy(0,0,0)))
        outline[i]=a.silhouette(give=stilts)
      result.swing=swingRound(t0+loose,result.was2,gone,whirl,tonnes[1],load,swinging[1],swinging[0],b,
        (proc(way:float32):seq[Vec3]=outline[int(way*40+0.5)]),grip=swinging[4],catches=catching,shove=swinging[2],closing=swinging[3])
      proc limbs(swing:Swing,t:float32):Carry =
        let own=swing.roll.at(t).invert
        let tow=swing.tow(min(t,swing.letGo))
        var at:array[RigSide,Vec3]
        for s in RigSide:at[s]=own.point(tow.point(held-vec3((if s==port:0'f32 else:0.8'f32),0,0)))
        let arms=hung(at,swing.roll.roundAt(t))
        let gripped=if t<swing.roll.start+catching:then((proc(q:float32):Carry=lying),(proc(q:float32):Carry=arms),swing.roll.start,catching)(t) else:arms
        gripped.tucking(ball,swing.roll.roundAt(t).tucked)
      let loosely=result.swing
      result.swing.roll.grounded((proc(t:float32):float32 =
        var a:Sculpture
        let d=loosely.roll.roundAt(t).folding
        let at=loosely.roll.at(t)
        a.emit(c.car,loosely.limbs(t).moved(at),Drive(beat:d.beat,scale:d.scale,live:d.live,car:at))
        result=9
        var worst=""
        for p in a.pieces:
          for v in p.mesh.vertices:
            let y=p.toWorld.apply(v).rawVec3[1]
            if y<result:
              result=y
              worst=p.id.string
        if getEnv("LOWS")!="":echo "    low ",t," ",result," ",worst),since=0.12)
      let swing=result.swing
      result.roll=swing.roll
      result.holds=proc(t:float32):Carry=swing.limbs(t)
      result.street.cars[van].wrecks[^1].past=t0+loose # What the solver went on to do to it never happened.
      result.street.cars[van].carried(t0+loose,swing.letGo,proc(t:float32):Pose=swing.tow(t))
      block:
        var s=ragdollPlan(6)
        s.enters(result.street.cars[van],swing.load.at,swing.load.velocity,grip=scrubbing)
        s.masses[s.massOf("van")].spin=[0'f32,swing.load.spin,0]
        # Whatever stands at the kerb over there is in for it as well.
        let was=swing.load.at.translationPart
        var near:seq[int]
        for i,q in result.street.cars:
          let at=q.rests.translationPart
          if i!=van and q.name.startsWith("parked") and hypot(at[0]-was[0],at[2]-was[2])<24:
            near.add i
            s.enters(q,q.rests)
        for i,q in pavements:s.prop("pavement" & $i,vec3(q[0],0,q[1]),vec3(q[2],0.40,q[3]))
        let shove=s.bake(dir/"shove",keep=keep)
        result.street.cars[van].given(shove,swing.letGo)
        for i in near:
          let when0=shove.touched(result.street.cars[i].name)
          if when0<shove.seconds-0.1:
            echo "  it runs into ",result.street.cars[i].name," at ",swing.letGo+when0
            result.street.cars[i].given(shove.later(max(0'f32,when0-0.02)),swing.letGo+max(0'f32,when0-0.02))
        echo "  the van leaves at ",swing.load.velocity," turning ",swing.load.spin,", from ",was," to ",result.street.cars[van].rests.translationPart
      echo "  it takes the van at ",load.velocity,", itself at ",gone," turning ",whirl
      if until<21:
        result.cuts.add Cut(take:look,start:t0)
        result.cuts.add Cut(take:before,start:t0+since)
        (result.fold,result.folded,result.caught,result.over)=(t0+loose,result.roll.stop,t0+caught,t0+over)
        echo "  it is on its wheels at ",result.folded,", leaves at ",result.roll.velocity
        return
    let cars=result.street.cars
    # What it rolls on, for every way it could land.
    when not busy:
     var outline:array[21,seq[Vec3]]
     for i in 0..20:
      var a:Sculpture
      let way=i.float32/20
      let d=way.folding
      a.emit(c.car,lying.tucking(ball,way),Drive(beat:d.beat,scale:d.scale,live:d.live,car:moveBy(0,0,0)))
      outline[i]=a.silhouette(give=stilts)
    let was2=result.was2
    when not busy:
     proc rolls(heading:float32):Tumble =
      ## What the throw gives it, and one light shove of its own at most. Its edges plough
      ## the asphalt, which holds far better than steel sliding on top.
      tumble(t0+fold,was2,gone,whirl,spin(0,heading,0),(proc(way:float32):seq[Vec3]=outline[int(way*20+0.5)]),grip=ploughing,hardest=1.5,lift=staying)
    const longest=5.6'f32 ## Seconds it may take to get back to him.
    proc turns(m:Tumble,heading:float32,left:bool,at:Vec3):DrivePlan =
      ## Out of the roll the engine lights up the tyres. If he is behind it only the back
      ## ones drive, and the power that swings the tail round takes it back at him.
      result=roadCar(tonnes[1],vec3(2.3,1.3,5.5),3.23,1.93,0.42,grip=1.9,allWheels=true)
      result.seconds=longest
      result.lock=55
      let g=m.at(m.stop).translationPart
      result.starts(g,heading,m.velocity)
      if abs(angleTo(heading,at-g))<60:
        when busy: # Outside the one that stopped, then in at his leg.
          result.looks(0,vec3(wayBack[0],0,wayBack[1]))
          result.looks(wayBack[2],vec3(wayBack[0],0,wayBack[1]))
          result.looks(wayBack[2]+0.15'f32,at)
        else:result.looks(0,at)
        result.drives(0,throttle=1,burn=5)
        result.drives(0.12,throttle=1)
      else:
        let aside=g+spin(0,heading,0).aim(vec3(if left:12 else: -12,0,-3))
        result.looks(0,aside)
        result.looks(0.7,aside)
        result.looks(1.1,at)
        result.drives(0,throttle=1,burn=16,swing=0.001)
        result.drives(1.5,throttle=1)
    func reaches(c:DrivenCar,at:Vec3,past:float32):float32 =
      while result<past and length(c.at(result).translationPart-at)>4.2:result+=1'f32/240
    proc clear(c:DrivenCar,past:float32):bool =
      ## On the asphalt, and round the cars that are parked there.
      for i in 0..int(past*30):
        let q=c.at(i.float32/30)
        for x in [-1.15'f32,1.15]:
          for z in [-2.75'f32,2.75]:
            if abs(q.point(vec3(x,0,z))[0])>arena[1][0]-0.3:return false
        for car in cars:
          let there=if car.legs[^1].start<t0+fold and before.has(car.name):before.bodyAt(car.name,before.seconds) else:car.rests
          if (when busy:q.overlaps(vec3(2.3,1.3,5.5),there,car.body.hardPart,0.45)
              else:length(q.translationPart-vec3(there.translationPart[0],0,there.translationPart[2]))<4.4):return false
      true
    let toward=arctan2(was2.translationPart[0]+gone[0]*1.2'f32-b[0],was2.translationPart[2]+gone[2]*1.2'f32-b[2])
    let about=b+vec3(sin(toward),0,cos(toward))*4'f32 # Roughly where it will meet him.
    let trial=dir/("trial" & $getCurrentProcessId()) # Several renders may be choosing at once.
    var heading=0'f32
    var left=false
    when busy: # It let go already facing him.
      let nose=result.roll.at(result.roll.stop).aim(vec3(0,0,1))
      heading=arctan2(nose[0],nose[2])*180/PI.float32
      discard result.roll.turns(heading,left,about).bake(dir/"pick",keep=keep)
    else:
      if keep:
        heading=readDrive(dir/"pick").plan.heading
        result.roll=rolls(heading)
      else:
        # The landing and the way round that get it to him soonest, without balancing on its head.
        var best=99'f32
        for k in 0..35:
          var m:Tumble
          try:m=rolls(k.float32*10)
          except ValueError:continue
          for l in [true,false]:
            let d=m.turns(k.float32*10,l,about).bake(trial)
            let hit=d.reaches(about,longest-0.1)
            if hit>longest-0.2 or not d.clear(hit):continue
            let v=length(d.velocity(hit))
            # Under 12 metres a second his leg stays on. Under twice that nobody believes it came off.
            let score=m.stop-m.start+hit+0.3'f32*max(0'f32,ramming-v)+1.5'f32*max(0'f32,m.hangs-0.15)
            if score<best:
              best=score
              heading=k.float32*10
              left=l
              result.roll=m
        if best>98:
          for car in cars:echo "    ",car.name," ",(if car.legs[^1].start<t0+fold and before.has(car.name):before.bodyAt(car.name,before.seconds) else:car.rests).translationPart
          echo "    it lies about ",was2.translationPart," going ",gone,", he is at ",about
        if best>98:raise newException(ValueError,"There is no way round for it")
        discard result.roll.turns(heading,left,about).bake(dir/"pick")
    let hits=readDrive(dir/"pick").reaches(about,longest-0.1)
    let folded=result.roll.stop-t0
    let meet=folded+hits # About when.
    let charge=meet-1.1'f32
    let lies=result.roll.at(result.roll.stop)
    echo "  it rolls ",result.roll.turned," degrees from ",result.was2.translationPart," to ",lies.translationPart," in ",folded-fold," s, hangs ",result.roll.hangs,", slaps ",result.roll.slaps.len,", leaves at ",length(result.roll.velocity)

    let g=lies.translationPart
    let yaw=arctan2(g[0]-b[0],g[2]-b[2])*180/PI.float32
    let into=unit(vec3(g[0]-b[0],0,g[2]-b[2]))
    let across=vec3(into[2],0,-into[0])
    func run(t:float32):float32 =
      # A few steps on a bad knee. Then forty tonnes get going, slowly.
      let w=max(0'f32,t-stalk)
      let u=max(0'f32,t-charge)
      let k=min(u,1.1'f32)
      1.2'f32*max(0'f32,w-0.2)+4.0'f32*k*k/2.2+4.0'f32*max(0'f32,u-1.1)
    var f=c.bw.fresh(b[0],b[2],yaw,-0.45,0.5,0.3)
    var path= @[mark(stalk-0.2,b[0],-0.55,b[2],rest)]
    var chest= @[mark(stalk-0.2,14,0,0,rest)]
    # Counted back from the blow, so the leg it takes is the one he is standing on.
    func hurry(t:float32):float32=smoothstep(charge-0.2,charge+0.5,t)
    var t=meet-0.20'f32
    var side=starboard
    while t-lerp(0.46,0.40,t.hurry)>stalk+0.36:
      t-=lerp(0.46,0.40,t.hurry)
      side=if side==port:starboard else:port
    while t<meet+0.9:
      let quick=t.hurry
      let at=b+into*(run(t)+min(1.2'f32,0.3+0.35*(run(t+0.1)-run(t-0.1))*5*0.6))+across*(side.outward*1.25)
      f.pace(side,t,at[0],at[2],yaw,lerp(0.40,0.38,quick),lerp(0.3,0.45,quick))
      let q=b+into*run(t)
      # The bad knee gives every time he lands on it.
      path.add mark(t+0.08,q[0],(if side==starboard: -0.80'f32 else: -0.40),q[2])
      chest.add mark(t,lerp(12,16,quick),(if side==port: -14'f32 else:14),(if side==starboard: -7'f32 else:2))
      side=if side==port:starboard else:port
      t+=lerp(0.46,0.40,quick)
    f.travel(path)
    f.turn=line(mark(stalk-0.2,2,0,0,rest),mark(stalk+0.5,4,yaw,0,rest),mark(charge,4,yaw,0,rest),mark(charge+0.6,10,yaw,0,rest))
    f.chest=line(chest)
    f.head=one(-8,0,0)
    for s in RigSide:
      f.guard[s]=line(mark(stalk,0.6,-1.7,0.7,rest),mark(charge,0.6,-1.6,0.8,rest),mark(lerp(charge,meet,0.3),0.5,-1.4,1.0),mark(meet-0.25,-0.2,2.1,-0.1,rest),mark(meet+0.1,-0.5,-1.4,2.2,rest))
    bw=bw.then(f.wants,stalk-0.05,0.3)
    const wary=Reflexes(slack:0.05,floor:0.5,recover:0.35)
    var p=ragdollPlan(min(until-t0-fold,meet+0.7-fold))
    p.road
    p.enlist(c.bw,(proc(t:float32):Carry=bw(t+fold)),[tone(0,1,1)],after=before,since=fold-since,grip=1.0,reflex=wary)
    p.parked(result.street,before,t0+fold)
    let chase=p.bake(dir/"chase",keep=keep)
    result.cuts.add Cut(take:look,start:t0)
    when busy:result.cuts.add Cut(take:before,start:t0+since)
    result.cuts.add Cut(take:chase,start:t0+fold)
    # Where that shin is when the nose of the car gets there.
    proc shin(t:float32):Vec3 =
      result=chase.bodyAt(c.bw.id(shinR),t-fold).translationPart+vec3(glancing,0,0)
      result[1]=0
    # Round in its own smoke, then as much as the tyres will take, square into that shin.
    var given=folded+0.9'f32
    var driven:DrivenCar
    for pass in 0..5:
      driven=result.roll.turns(heading,left,shin(given)).bake((if keep or pass==5:dir/"launch" else:trial),keep=keep)
      # When its nose is there, or the nearest it came if it went by him.
      var nearest=99'f32
      let last=min(folded+driven.seconds,fold+chase.seconds)-0.02
      var t=folded
      while t<last:
        let gap=length(driven.at(t-folded).translationPart-shin(t))
        if gap<nearest:
          nearest=gap
          given=t
        if gap<4.2:break
        t+=1'f32/240
      if pass==5 and nearest>4.3:raise newException(ValueError,"It goes by him, " & $nearest & " m off")
    for ending in [".plan.json",".take.json"]:removeFile(trial & ending)
    # When its nose has come round to him.
    var away=folded
    while away<given and abs(angleTo(driven.heading(away-folded),shin(away)-driven.at(away-folded).translationPart))>25:away+=1'f32/120
    result.launch=driven
    let there=driven.at(given-folded)
    let rushing=driven.velocity(given-folded)
    let bad=illegalMoves((proc(t:float32):Pose=driven.at(t)),0,given-folded,grip=1.9,wheelbase=3.23,length=5.5)
    for q in bad:echo "  the car cheats at ",q.t,": ",q.what
    echo "  he plants for ",meet," and it comes at ",given
    echo "  it is round at ",away-folded," s, meets his leg at ",given-folded," s doing ",length(rushing)," m/s"
    result.fold=t0+fold
    result.folded=t0+folded
    result.away=t0+away
    result.caught=t0+caught
    result.over=t0+over
    result.charge=t0+charge
    result.trip=t0+given+0.02
    result.strike2=t0+given
    if until<t0+given:return
    # In traffic he throws his arms out, goes down flat, and heaves himself up on to his hands.
    # That is all he has left, and it is enough for us to see his face while the other one
    # stands behind him. Limp, he went over on his head, with his face in the road.
    # The numbers came out of a search of 48 falls for the one that ends face up and facing us.
    var stops= @[tone(0,1,1),tone(0.10,1,1),tone(0.20,0.55,0),tone(0.9,0.6,0),tone(1.5,0.25,0),tone(2.2,0.06,0)]
    let onto=b+into*run(given)
    when busy:
      var flat=c.bw.fresh(onto[0],onto[2],yaw,-0.2,0.5,0)
      flat.turn=one(80,yaw,0)
      flat.chest=one(-38.36,0,0)
      flat.head=one(-63.45,0,0)
      for s in RigSide:flat.guard[s]=one(1.34,1.09,2.0)
      bw=bw.then(flat.wants,given+0.03'f32,0.3)
      stops= @[tone(0,1,1),tone(0.10,1,1),tone(0.2,0.44,0.78),tone(1.2,0.44,0.78),tone(2.0,0.96,0),tone(4.0,0.19,0)]
    p=ragdollPlan(min(until-t0-given,15'f32)) # He lies there until it is out of sight.
    p.road
    when busy:
      for s in RigSide:
        let fist=onto+into*6.71'f32+across*(s.outward*1.25'f32)
        p.punch(c.bw,s,0.12,1.14,"",vec3(fist[0],0.4,fist[2]),16,1.5e6)
    p.enlist(c.bw,(proc(t:float32):Carry=bw(t+given)),stops,
      after=chase,since=given-fold,grip=1.0,reflex=Reflexes(slack:0.05,floor:0.4,recover:0.8))
    p.frail(c.bw,shinR,2.0e6)
    p.prop(racerId,vec3(there.translationPart[0],0.68,there.translationPart[2]),vec3(2.1,1.1,5.3),tonnes[1],driven.heading(given-folded),0.12,velocity=vec3(rushing[0],0,rushing[2]))
    p.parked(result.street,chase,t0+given)
    let fall=p.bake(dir/"fall",keep=keep)
    result.cuts.add Cut(take:fall,start:t0+given)
    result.torn=t0+given+fall.tornAt(c.bw,shinR)
    # Out the other side. It opens on its claws while it is still sliding, and turns to look.
    const through=0.50'f32
    result.clear=t0+given+through
    result.still=result.clear+opening
    let came=fall.bodyAt(racerId,through)
    result.out2=(fall.bodyAt(racerId,through+h).translationPart-fall.bodyAt(racerId,through-h).translationPart)*(0.5/h)
    result.out2[1]=0
    let halted=came.translationPart+result.out2*(opening/2)
    let him=fall.centreAt(c.bw,min(fall.seconds,3'f32))
    echo "  his leg goes at ",fall.tornAt(c.bw,shinR),"; it comes out at ",length(result.out2)," m/s"
    result.rest2=vec3(halted[0],0,halted[2])
    result.face2=arctan2(him[0]-halted[0],him[2]-halted[2])*180/PI.float32
    let y=result.face2
    var d=c.gt.fresh(halted[0],halted[2],y,-0.8,0.32,0.45)
    let s1=result.still
    let go=s1+staring
    # How low it is when it opens, and when it folds. Any lower and the panel on its bent leg is in the road.
    let low=when busy:crouched else: @[-0.85'f32,-0.8,-0.85]
    d.travel(mark(s1-0.4,halted[0],low[0],halted[2],rest),mark(s1+0.15,halted[0],low[1],halted[2],rest),mark(s1+0.95,halted[0],-0.06,halted[2],rest),mark(s1+1.6,halted[0],-0.12,halted[2],rest),
      mark(go-0.25,halted[0],-0.12,halted[2],rest),mark(go+0.4,halted[0],low[2],halted[2],rest))
    d.turn=line(mark(s1,8,y,0,rest),mark(s1+0.9,-3,y,3,rest),mark(go-0.25,-3,y,3,rest),mark(go+0.4,8,y,0,rest))
    d.chest=line(mark(s1,16,10,0,rest),mark(s1+0.15,18,10,0,rest),mark(s1+1.0,-5,8,5,rest),mark(s1+1.6,1,8,5,rest),mark(s1+2.2,-4,8,5,rest),mark(s1+3.0,-4,8,5,rest),mark(s1+4.1,5,3,2,rest),mark(s1+5.0,1,3,2,rest),mark(go-0.2,3,3,2,rest),mark(go+0.4,16,10,0,rest))
    d.head=line(mark(s1,-6,0,0,rest),mark(s1+0.7,-10,-6,0,rest),mark(s1+1.3,14,-6,0,rest),mark(s1+3.0,14,-6,0,rest),mark(s1+4.0,19,2,4,rest),mark(go-0.2,19,2,4,rest),mark(go+0.4,-6,0,0,rest))
    d.guard[starboard]=line(mark(s1,0.5,-1.7,1.2,rest),mark(s1+1.0,0.5,-1.9,0.5,rest),mark(go-0.1,0.5,-1.9,0.5,rest),mark(go+0.45,0.5,-1.7,1.2,rest))
    d.guard[port]=one(0.1,-2.4,0.0)
    when busy:
      # Down on its haunches with its arms back, and off the road with everything it has.
      let ahead=spin(0,y,0).aim(vec3(0,0,1))
      let upto=halted+ahead*0.45'f32
      d.travel(mark(s1-0.4,halted[0],low[0],halted[2],rest),mark(s1+0.15,halted[0],low[1],halted[2],rest),mark(s1+0.95,halted[0],-0.06,halted[2],rest),mark(s1+1.6,halted[0],-0.12,halted[2],rest),
        mark(go-0.30,halted[0],-0.12,halted[2],rest),mark(go+0.27,halted[0]-ahead[0]*0.15,-0.75,halted[2]-ahead[2]*0.15,rest),mark(go+springing,upto[0],0.12,upto[2]))
      d.turn=line(mark(s1,8,y,0,rest),mark(s1+0.9,-3,y,3,rest),mark(go-0.30,-3,y,3,rest),mark(go+0.27,16,y,0,rest),mark(go+springing,22,y,0,rest))
      d.chest=line(mark(s1,16,10,0,rest),mark(s1+0.15,18,10,0,rest),mark(s1+1.0,-5,8,5,rest),mark(s1+1.6,1,8,5,rest),mark(s1+2.2,-4,8,5,rest),mark(s1+3.0,-4,8,5,rest),mark(s1+4.1,5,3,2,rest),mark(s1+5.0,1,3,2,rest),mark(go-0.25,3,3,2,rest),mark(go+0.27,30,0,0,rest),mark(go+springing,6,0,0,rest))
      d.guard[starboard]=line(mark(s1,0.5,-1.7,1.2,rest),mark(s1+1.0,0.5,-1.9,0.5,rest),mark(go-0.25,0.5,-1.9,0.5,rest),mark(go+0.27,0.7,-1.6,-1.2,rest),mark(go+springing,0.3,-0.2,2.0,rest))
      d.guard[port]=line(mark(s1,0.1,-2.4,0,rest),mark(go-0.25,0.1,-2.4,0,rest),mark(go+0.27,0.7,-1.6,-1.2,rest),mark(go+springing,0.3,-0.2,2.0,rest))
    result.down=d
    # It has looked long enough. A car again: backs off him, whips round, and is gone.
    result.leave=go
    result.left=go+refold
    var off=roadCar(tonnes[1],vec3(2.3,1.3,5.5),3.23,1.93,0.42,grip=1.9,allWheels=true)
    off.seconds=5.5
    off.lock=55
    # Its back wheels come down under it and take the weight. They stay where they are, and
    # the rest of it goes forward over them.
    when busy:
      result.dives=result.dived(go,y)
      let comes=result.dives.at(result.left)
      off.starts(vec3(comes.translationPart[0],0,comes.translationPart[2]),y,result.dives.velocity)
    else:
      let ahead=spin(0,y,0).aim(vec3(0,0,1))
      var it=result
      it.exit=result.launch # Any drive will do until it has one: these are the moments before.
      result.lunge=planted((proc(t:float32):seq[Vec3]=it.backWheels(t)),go,result.left-0.001'f32,ahead,every=1'f32/60)
      off.starts(result.rest2+ahead*result.lunge.at(result.left),y)
    # His leg is lying two lengths behind it. It backs off across the road, so its nose comes
    # round past us, and goes out by the far end of the leg.
    off.jTurn(y+95,left=true,(when busy:vec3(outBy[0],0,outBy[1]) else:vec3(0,0,-100)),back=1.4,whip=0.2)
    when busy:
      off.looks(4.0,vec3(outBy[0],0,outBy[1]))
      off.looks(4.2,vec3(1.9,0,-140))
    result.exit=off.bake(dir/"exit",keep=keep)
    let driving=result.exit
    for q in illegalMoves((proc(t:float32):Pose=driving.at(t)),0,off.seconds,grip=1.9,wheelbase=3.23,length=5.5):
      echo "  leaving, the car cheats at ",q.t,": ",q.what
    when busy:
      var all:seq[tuple[take:RagdollTake,start,past:float32]]
      for i,k in result.cuts:
        all.add (k.take,k.start,(if i<result.cuts.high:result.cuts[i+1].start else:1e6'f32))
      # The cab goes on tumbling after he has been taken over, in the take he slung it in.
      let own=result.street.named("cab")
      const parked=7.1'f32 # It stands there until his fist is on its way.
      let flung=shown
      result.street.cars[own].given(flung.later(parked),parked)
      result.street.cars[own].wrecks[^1]=(flung.later(contact),contact,flung.seconds)
      for q in result.street.cars.mitems:q.settle(all)
      # From when it is out from under him the solver has a block that slides on, and it is not
      # there. A car that waits in its way, or behind one that does, never felt it.
      var phantom= @[racerId]
      let (final,freed)=(result.cuts[^1],result.clear)
      for f in final.take.flashes(least=1):
        if final.start+f.t<freed:continue
        for (a,b) in [(f.a,f.b),(f.b,f.a)]:
          if a notin phantom or b in phantom:continue
          for q in result.street.cars.mitems:
            if q.name!=b or q.moves or not q.standing(freed):continue
            phantom.add b
            let stood=result.carAt(q,freed)
            q.still=q.still.filterIt(it.start<freed)
            for k in q.still.mitems:k.past=min(k.past,freed)
            q.still.add (start:freed,past:1e9'f32,at:stood)
            echo "  ",b," never felt what slid on out of it"
      # Whatever of it comes down first as it changes shape, all of it rests on that.
      let unrested=result
      proc lowest(t:float32):float32 =
        var a:Sculpture
        a.emit(unrested.crew.car,unrested.pose(true,t),unrested.drive(t))
        result=9
        for p in a.pieces:
          if "/brace" in p.id.string:continue # Those slide up into themselves.
          for v in p.mesh.vertices:result=min(result,p.toWorld.apply(v).rawVec3[1])
      result.rested= @[
        lowest.rides(result.fold-0.12'f32,result.fold+0.16'f32),
        lowest.rides(result.folded-0.6'f32,result.folded-0.001'f32,down=true,ease=0.15),
        lowest.rides(result.clear,result.clear+0.5'f32),
        (when busy:lowest.rides(result.leave-0.1'f32,result.leave+springing+sailing-0.02'f32)
         else:lowest.rides(result.left-0.95'f32,result.left-0.2'f32))]

# ------------------------------------------------------------- Reading it back
proc carAt*(m:Bout,q:Motorist,t:float32):Pose =
  ## Driving, in a crash of its own, or wherever the fight has knocked it.
  for s in q.still:
    if t>=s.start and t<s.past:return s.at
  let last=q.legs[^1]
  var i=0
  for k,c in m.cuts:
    if t>=c.start:i=k
  let c {.cursor.}=m.cuts[i]
  let stopped=if last.start>t and q.legs.len>1:q.legs[^2].stop else:last.stop
  if t<stopped or not c.take.has(q.name):q.at(t) else:c.take.bodyAt(q.name,clamp(t-c.start,0'f32,c.take.seconds))
func cutAt*(m:Bout,t:float32):int =
  for i,c in m.cuts:
    if t>=c.start:result=i
func past*(m:Bout,i:int):float32 =
  ## When a take hands over to the next.
  if i<m.cuts.high:m.cuts[i+1].start else:m.cuts[i].start+m.cuts[i].take.seconds
func alone(m:Bout,t:float32):bool=m.cuts.len<3 or t<contact
func toward(a,b:float32):float32 =
  ## The short way round from one heading to another.
  result=(b-a) mod 360
  if result>180:result-=360
  if result< -180:result+=360
proc racer(m:Bout,t:float32):Pose =
  ## From the roll to its feet: over and over, off the mark on its own tyres, whatever
  ## his leg did to it, and out behind him.
  if t<m.folded:return m.roll.at(t)
  if t<m.strike2 or m.clear<=0:return m.launch.at(t-m.folded)
  # The block digs in a little. The tyres of the car it stands for do not.
  let q=m.cuts[^1].take.bodyAt(racerId,min(t,m.clear)-m.strike2)
  let at=q.translationPart
  let nose=q.point(vec3(0,0,1))-at
  let heading=arctan2(nose[0],nose[2])*180/PI.float32
  let high=max(0'f32,at[1]-0.68)
  if t<m.clear:return moveBy(at[0],high,at[2])*spin(0,heading,0)
  if m.left>0 and t>=m.left:return m.exit.at(t-m.left)
  when busy:
    if m.left>0 and t>m.leave+springing:return m.dives.at(t)
  let k=m.still-m.clear
  let u=min(t-m.clear,k)
  let on=m.out2*(u-u*u/(2*k))
  let forward=if not busy and m.left>0 and t>m.leave:m.lunge.at(t) else:0'f32
  moveBy(at[0]+on[0],high*(1-smoothstep(0,0.3,u)),at[2]+on[2])*spin(0,heading+heading.toward(m.face2)*smoothstep(0.02,k-0.1,u),0)*moveBy(0,0,forward)
proc folding(m:Bout,t:float32):Carry =
  ## Its limbs go with the frame it turns in, until there are none.
  if m.clear>0 and t>=m.clear:
    when busy:
      if m.left>0 and t>m.leave+springing:return m.tucks[0].tucking(m.tucks[1],m.dives.roundAt(t)).moved(m.racer(t))
      if t>=m.still:return m.down.carryAt(t)
    if m.left>0 and t>=m.left:return m.down.carryAt(m.left).moved(m.racer(t)*m.racer(m.still).invert)
    if m.left>0 and t>m.leave:return m.down.carryAt(t).moved(m.racer(t)*m.racer(m.still).invert)
    if t>=m.still:return m.down.carryAt(t)
    return m.down.carryAt(m.still-0.05).moved(m.racer(t)*m.racer(m.still).invert)
  if m.holds!=nil and t<m.folded:return m.holds(t).moved(m.racer(t))
  m.lying.tucking(m.ball,m.roll.roundAt(t)).moved(m.racer(t))
proc towering(m:Bout,t:float32):Carry =
  ## Him, eased into the pose the solver takes him over from. The cab drags him a stride to
  ## his left as it goes. That and this cancel out, so he stays where he stood.
  let c {.cursor.}=m.cuts[m.cutAt(t)]
  result=c.take.carryAt(m.crew.bw,clamp(t-c.start,0'f32,c.take.seconds))
  if m.after!=nil and t>regains and t<contact:
    let there=m.after.carryAt(m.crew.bw,min(t,m.after.seconds))
    let here=result
    result=hands((proc(t:float32):Carry=here),(proc(t:float32):Carry=there),regains,contact)(t)
proc dived(m:var Bout,go,heading:float32):Tumble =
  ## Off its feet at him, up under its own weight, and down on its back wheels first. All it
  ## has to do for the height is push off fast enough to be in the air for `sailing` seconds.
  const step=1'f32/240
  let off=go+springing
  let sprung=m.down.carryAt(off)
  let frame=sprung.pelvis
  m.tucks=[sprung.moved(frame.invert),m.crew.curled]
  let ahead=spin(0,heading,0).aim(vec3(0,0,1))
  let from0=frame.point(vec3(0,2.95,0))
  let quick=3.0'f32 # Metres a second along the road.
  let rise=(0.75'f32-from0[1]+4.905'f32*sailing*sailing)/sailing
  var rounds:seq[float32]
  var frames:seq[Pose]
  for i in 0..int(round((refold-springing)/step)):
    let s=i.float32*step
    let way=min(1'f32,s/sailing)
    # Over on its nose as it tucks, then the nose comes up for the landing and drops after it.
    let past=max(0'f32,s-sailing)
    let nose= -9'f32*smoothstep(0.35,0.95,way)*(1-smoothstep(0,0.17,past))+1.6'f32*sin(min(1'f32,max(0'f32,past-0.17'f32)/0.18'f32)*PI.float32)
    let turned=frame.settle(spin(0,heading,0),smoothstep(0,0.55,way))
    let at=turned.translationPart
    let own=moveBy(-at[0],-at[1],-at[2])*turned*pitch(radians(nose*PI.float32/180))
    let middle=lerp(2.95'f32,0.75'f32,way)
    var place=vec3(from0[0],from0[1]+rise*s-4.905'f32*s*s,from0[2])+ahead*(quick*s)
    place=place-own.aim(vec3(0,middle,0))
    # Its back tyres stand on the road once they reach it, and the front ones follow.
    if s>=sailing:place[1]=max(0'f32,sin(-nose*PI.float32/180))*1.62'f32
    rounds.add way
    frames.add moveBy(place[0],place[1],place[2])*own
  let down=9.81'f32*sailing-rise
  proc wheels(z:float32):Vec3 =
    let q=frames[int(sailing/step)].point(vec3(0,0,z))
    vec3(q[0],0,q[2])
  echo "  it springs at ",rise," m/s, comes down at ",down," on ",wheels(0)
  tracked(off,rounds,frames,@[Slap(t:off+sailing,speed:down,at:wheels(-1.62)),Slap(t:off+sailing+0.17'f32,speed:down*0.55'f32,at:wheels(1.62))],ahead*quick,0)
func riding(m:Bout,t:float32):float32 =
  for r in m.rested:result+=r.at(t)
proc posed(m:Bout,gt:bool,t:float32):Carry =
  if gt and m.alone(t):return m.running(t)
  if gt and m.fold>0 and t>=m.fold:return m.folding(t)
  if not gt:return m.towering(t)
  let c {.cursor.}=m.cuts[m.cutAt(t)]
  c.take.carryAt(m.crew.gt,clamp(t-c.start,0'f32,c.take.seconds))
proc pose*(m:Bout,gt:bool,t:float32):Carry =
  let up=if gt:m.riding(t) else:0'f32
  if up==0:m.posed(gt,t) else:m.posed(gt,t).moved(moveBy(0,up,0))
proc hulls*(m:Bout,gt:bool,t:float32):seq[array[8,Vec3]] =
  let b {.cursor.}=if gt:m.crew.gt else:m.crew.bw
  if gt and (m.alone(t) or m.fold>0 and t>=m.fold):return b.hullsOf(m.pose(true,t))
  if not gt and m.after!=nil and t>regains and t<contact:return b.hullsOf(m.pose(false,t))
  let c {.cursor.}=m.cuts[m.cutAt(t)]
  c.take.hullsAt(b,clamp(t-c.start,0'f32,c.take.seconds))
proc brow*(m:Bout,t:float32):Vec3 =
  ## The middle of his head.
  for q in m.hulls(false,t)[2]:result=result+q*0.125'f32
proc centre*(m:Bout,gt:bool,t:float32):Vec3 =
  let b {.cursor.}=if gt:m.crew.gt else:m.crew.bw
  if gt and t<brakeAt:return vec3(lane,0.75,avenue(t))
  if gt and t>=dive and t<contact:return m.loop(t).point(vec3(0,2.3'f32-1.1'f32*smoothstep(dive,hips,t)*(1-smoothstep(claws,round,t)),0))
  when busy:
    if gt and m.left>0 and t>m.leave and t<m.left:
      let frame=if t>m.leave+springing:m.dives.at(t) else:m.down.carryAt(t).pelvis
      return frame.point(vec3(0,lerp(2.95'f32,0.75,m.dives.roundAt(t)),0))
  if gt and m.fold>0 and t>=m.fold:
    var up=if m.clear>0:smoothstep(m.clear,m.still+1,t) else:0'f32
    if m.left>0:up*=1-smoothstep(m.leave+0.2,m.left,t)
    return m.racer(t).point(vec3(0,lerp(2.3'f32,0.75,m.roll.roundAt(t))+2.2'f32*up,0))
  if gt and m.alone(t):
    for h in m.hulls(true,t)[0..1]:
      for q in h:result=result+q*(1'f32/16)
    return
  let c {.cursor.}=m.cuts[m.cutAt(t)]
  result=c.take.centreAt(b,clamp(t-c.start,0'f32,c.take.seconds))
  if not gt and m.after!=nil and t>regains and t<contact: # Eased over as he is.
    result=result+(m.after.centreAt(b,min(t,m.after.seconds))-result)*smoothstep(regains,contact,t)
func latched(t:float32):float32 =
  ## The car with every panel down, but for the last moment beside a change.
  lerp(2.3'f32,1.25'f32,smoothstep(0,0.24,t))
func shutting(t:float32):float32 =
  ## The end of a fold, by the time left of it. The doors are the last panels home. They
  ## swing down as the wheels take the weight and shut on the last moment. Any faster and
  ## they are open on one frame and gone on the next.
  if t<=0:lerp(1.79'f32,1.25'f32,smoothstep(0,0.12,-t)) else:1.79'f32+0.54'f32*t/0.38'f32
func changes*(m:Bout):seq[Change] =
  ## Every transformation in the fight. Two to stand up, and two to be a car.
  result= @[(brakeAt,halt,true)]
  if m.fold>0:result.add (m.fold,m.folded,false)
  if m.clear>0:result.add (m.clear,m.still,true)
  if m.left>0:result.add (m.leave,m.left,false)
proc drive*(m:Bout,t:float32):Drive =
  ## How far open it is, and where the car it opens from would be.
  let all=m.changes
  var k= -1
  for i,c in all:
    if t>=c.start:k=i
  var open=0'f32
  if k<0:result.beat=latched(all[0].start-t)
  else:
    let c=all[k]
    let u=clamp((t-c.start)/(c.stop-c.start),0'f32,1'f32)
    if c.opening:
      open=u
      result.beat=if u<1:2.3+2.75*u else:min(9.6'f32,5.05+(t-c.stop)*2)
    else: # The same unfolding, run backwards from wherever the last one had got to.
      let top=min(9.6'f32,5.05+(c.start-all[k-1].stop)*2)
      # Armour in, limbs down, then most of the time on the part where every panel is
      # moving, and the last of them home with a snap.
      open=if u<0.12:1'f32 elif u<0.25:lerp(1'f32,0.60,(u-0.12)/0.13)
           elif u<0.88:lerp(0.60'f32,0.08,(u-0.25)/0.63) else:0.08'f32*(1-u)/0.12
      result.beat=if u>=1:latched(min(t-c.stop,(if k<all.high:all[k+1].start-t else:9'f32)))
                  elif u<0.12:lerp(top,5.05,u/0.12)
                  else:2.3+2.75*open
      when busy:
        if k==3 and u<1:
          (result.beat,open)=(lerp(top,5.05'f32,smoothstep(0,springing,t-c.start)),1'f32)
  when busy:result.soles=m.clear>0 and t>=m.clear
  result.scale=roadScale+(gtScale-roadScale)*smoothstep(0.2,1,open)
  result.live=smoothstep(0.13,0.40,open)
  if m.fold>0 and t>=m.fold and t<m.folded:
    let d=m.roll.roundAt(t).folding
    (result.beat,result.scale,result.live)=(d.beat,d.scale,d.live)
  when busy:
    if m.left>0 and t>m.leave+springing and t<m.left:
      let d=m.dives.roundAt(t).folding
      (result.beat,result.scale,result.live)=(d.beat,d.scale,d.live)
  for c in all:
    if not c.opening and t>=(when busy:max(c.start,c.stop-0.5'f32) else:c.start) and t<c.stop+0.2:result.beat=min(result.beat,shutting(c.stop-t))
  if t<dive:
    result.car=place(t)*moveBy(0,0,0.2)
    result.travel=90+avenue(t)
  elif m.fold<=0 or t<m.fold:result.car=m.loop(min(t,crest+aloft))
  else:
    result.car=m.racer(t)
    if t>=m.folded:
      let s=min(t,m.strike2)-m.folded
      result.travel=m.launch.rolled(s)+(if t>m.strike2:length(result.car.translationPart-m.launch.at(s).translationPart) else:0'f32)
      result.steer=m.launch.steer(s)
      if m.left>0 and t>=m.still:
        # Nobody has the wheel while it is on its feet.
        result.steer=if t>=m.left:m.exit.steer(t-m.left) else:lerp(result.steer,m.exit.steer(0),smoothstep(m.leave,m.left,t))
        if t>=m.left:result.travel=result.travel-length(result.car.translationPart-m.launch.at(s).translationPart)+
          length(m.racer(m.left).translationPart-m.launch.at(s).translationPart)+m.exit.rolled(t-m.left)
  let up=m.riding(t)
  if up!=0:result.car=moveBy(0,up,0)*result.car

proc palmAt*(m:Bout,s:RigSide,t:float32):Vec3 =
  ## Where one of its hands is. From `catches` until `swing.letGo` that is on the van.
  m.pose(true,t).fore[s].point(m.crew.gt.palm(s))
func catches*(m:Bout):float32=m.fold+catching

proc backWheels(m:Bout,t:float32):seq[Vec3] =
  ## The road under each back hub, as high as its tyre is, off the drawn machine.
  var a:Sculpture
  a.emit(m.crew.car,m.pose(true,t),m.drive(t))
  for name in ["/wheel_RL/","/wheel_RR/"]:
    var lo=vec3(1e9,1e9,1e9)
    var hi=lo*(-1)
    for p in a.pieces:
      if name in p.id.string:
        for v in p.mesh.vertices:
          let q=p.toWorld.apply(v).rawVec3
          for i in 0..2:
            lo[i]=min(lo[i],q[i])
            hi[i]=max(hi[i],q[i])
    result.add vec3((lo[0]+hi[0])/2,lo[1],(lo[2]+hi[2])/2)
func spared*(c:Cut):seq[string] = ## Too light to break the road.
  for q in c.take.plan.masses:
    if q.mass>0 and q.name!=racerId and q.name[0..2] notin ["bw.","gt."]:result.add q.name
proc shaken*(m:var Bout) =
  ## Loose armour for every take, read once. The solver only has the small one in the third.
  for i,c in m.cuts:m.loose.add [c.take.jank(m.crew.bw),(if i==2 or busy and i==3:c.take.jank(m.crew.gt) else:Jank())]
proc rattle*(a:var Sculpture,m:var Bout,gt:bool,first:int,t:float32) =
  if gt and (t<contact or t>=m.fold):return
  let i=m.cutAt(t)
  let c=m.cuts[i]
  a.rattle(first,m.loose[i][ord(gt)],m.plates[ord(gt)],clamp(t-c.start,0'f32,c.take.seconds))
