## Compile-Time Verified Actor Blocking, Physical Acting & Prop Ownership (`sculpt/staging`).
##
## Import: `import sculpt/staging` (or via `import sculpt/compose`). All scene times are 48 kHz `Tick`s.
##
## Grammar (`directScene(ActorEnum, PropEnum, ViewEnum):` -> returns `StagePlan[A, P, V]`):
## - Cast & set: `castAt <actor>, <StageRole> [, profile]`, `setHeightFn <fn>`, `prop|bindProp <prop>, <PropSpec>`,
##   `resting <prop>, <vec3> [, width, feel]`, `carries <actor>, <prop> [, grip]`, `reading <lines>`
## - Blocking & acting (call or UFCS `actor.verb ...`): `walkTo <actor>, <mark>`, `picksUp <actor>, <prop>`,
##   `setsDown <actor>, <prop>, <vec3>`, `takesAlong`, `straightens`, `travelsTo`, `notices`, `looksAt`, `nods`, `feels`, `directs`, `exitTo`
## - At rest nobody needs directing: a waiting person stands on one leg more than the other, sways, blinks unevenly
##   and moves their eyes. `holdsStill <actor>` turns that off for a statue, a corpse or someone frozen in fear.
## - Edit & clock: `cutTo <view>`, `cutOnGrip <prop>, <view>`, `pauseFor <secs>`, `untilCue <tick>`, `labelBeat <name>`, `raw:` (`stage`/`builder`)
##
## Quick example:
##   import sculpt/staging
##   type Actor = enum aLead; Prop = enum pMug; View = enum vWide
##   let role = StageRole(style: walkStyle(0.562, 0.21, 0.24, 0.057), build: TorsoBuild.compact, mark: stageMark(vec3(0, 0, 0), 0'f32))
##   let plan = directScene(Actor, Prop, View):
##     castAt aLead, role
##     resting pMug, vec3(0.0, 0.80, 0.45)
##     cutTo vWide
##     pauseFor 0.5
import std/[macros, math]
import ./[bodyacting, stageroute, handling, effects, foley, subtext, grasp, actorplan, prop_affordance]
from ./motion import variation, draw
import ../../cg/universal_human_idle_nim/src/human_idle_lib
export foley
export bodyacting except Vec3f
export stageroute except Vec3f
export effects except Vec3f
export subtext except Vec3f
export actorplan except Vec3f
export prop_affordance except Vec3f

type
  GraspMode* = enum rightHand, leftHand, bothHands, rightHandle, leftHandle, cradleRight, cradleLeft, takeHandle, takeCradle, wrapRight, wrapLeft
  HandlingStyle* {.pure.} = enum instinctive, careful, firm, brisk
  PropFeel* = object
    massKg,breakawayN:float32
    hot,flatSides:bool
  StageMark* = object
    floor*:Vec3
    facing*:float32
  StageRole* = object
    style*:WalkStyle
    build*:TorsoBuild
    mark*:StageMark
    leftDominant*:bool
    routeMode*:RouteMode ## Dynamic by default. Use marked to replay a timed study.
  PropState*[A:enum] = object
    center*:Vec3
    held*:bool
    owner*:A
    grip*:GraspMode
    heading*:float32 ## Yaw for a mug modeled with its handle on -X.
  ActionKind = enum pickingUp, placing, sliding, travelling, sipping
  PassingReach = object
    side,amount,plant:float32
    lead:int64
  Transfer[A:enum;P:enum] = object
    kind:ActionKind
    actor:A
    prop:P
    grip,lead:GraspMode
    manner:HandlingStyle
    first,lock,release,last:int64
    source,target:Vec3
    walking:bool
    reach:PassingReach
    forward:Vec3
    twist:float32  # resting loop relative to the actor’s natural carry
  ActorTrack[P:enum] = object
    role:StageRole
    acting:ActorPlan
    loaded:bool
    paths:seq[tuple[start:int64,path:SceneRoute,startY:float32,dest:StageMark]]
    rests:seq[int64] # arrivals with time to settle before another action
    nods:seq[int64]
    looks:seq[tuple[at:int64,follow:bool,prop:P,point:Vec3]]
    still:bool # no life of its own between cues
    gone:int64
  Ownership[A:enum;P:enum] = object
    casted,busy:set[A]
    placed,held:set[P]
    owners:array[P,A]
  StageHit* = tuple[id:string,at:Tick,point:Vec3,strength:float32]
  ReadingKnot* = tuple[sceneTick,planTick:int64]
  StagePlan*[A:enum;P:enum;V:enum] = object
    readingClock:seq[ReadingKnot]
    actors:array[A,ActorTrack[P]]
    width:array[P,float32]
    feel:array[P,PropFeel]
    initial:array[P,PropState[A]]
    actions:seq[Transfer[A,P]]
    cuts:seq[tuple[at:int64,view:V]]
    hits:seq[StageHit]
    marks:seq[tuple[name:string,at:int64]]
    span:int64
    heightFn*:proc(x,z:float32):float32 {.closure.}
    propSpecs*:array[P,PropSpec]
    hasPropSpec*:array[P,bool]
    propSocketNames*:array[P,string]
  StageBuilder*[A:enum;P:enum;V:enum] = object
    plan:StagePlan[A,P,V]
    ledger:Ownership[A,P]
    profiles:array[A,ActorProfile]
    emotions:array[A,seq[EmotionCue]]
    notes:array[A,seq[DirectionNote]]
    lines:seq[ActorLine[A]]
    stops:array[A,StageMark]
    props:array[P,PropState[A]]
    oriented:set[P]
  StagePose* = object
    visible*:bool
    performance*:PerformanceSample
    forces*:HandForces ## Downward load per hand in newtons.
    blinkPhase,engagement:float32
    body*:WalkBeat
    reach*,closure*:array[2,float32]  ## Arm blend and finger curl are independent.
    cradle*:array[2,float32]          ## Palm-up platter/tray cradle blend in [0, 1].
    idleCurl:array[2,float32] # passive fingers never drive the grip cue
    wrap:array[2,float32]
    handScale:float32
    hook,handYaw:array[2,float32]
    wrists*:array[2,Vec3]  ## World-space IK targets, active at full reach.
    focus*:Vec3
    neckAim:Vec3 # In the walking frame. The eyes retain the live world mark.
    alive:bool
    lids:float32 # blinks of a living actor, in place of the fixed clock
    wander:array[2,float32] # degrees the eyes sit off the mark, to the left and up
    nod*:float32

func propFeel*(massKg:float32,hot=false,breakawayN=0'f32,flatSides=false):PropFeel =
  ## Breakaway is extra resistance at lift-off, e.g. a magnetic base.
  ## Omit feel on an unweighted prop to retain the original take.
  if massKg notin 0.01'f32..12'f32 or breakawayN notin 0'f32..80'f32:
    raise newException(ValueError,"Expected 0.01–12 kg and 0–80 N of breakaway resistance")
  PropFeel(massKg:massKg,hot:hot,breakawayN:breakawayN,flatSides:flatSides)

func resolve(profile:ActorProfile,manner:HandlingStyle):HandlingStyle =
  if manner!=HandlingStyle.instinctive:return manner
  case profile.temperamentOf
  of Temperament.settled:HandlingStyle.careful
  of Temperament.stern:HandlingStyle.firm
  of Temperament.antsy:HandlingStyle.brisk

func seconds48(s:float64):int64 =
  if s notin -86400.0..86400.0:raise newException(ValueError,"Invalid scene interval")
  int64(round(48000*s))

func stageMark*(floor:Vec3,facing:float32,allowElevation=false):StageMark =
  if (not allowElevation and floor[1]!=0) or not isFinite(floor) or not isFinite(facing):
    raise newException(ValueError,"Expected a floor mark and heading in radians")
  StageMark(floor:floor,facing:facing)

func stageMarkAt*(floor:Vec3,facing:float32):StageMark =
  ## Stage mark on an elevated or uneven surface (allows arbitrary finite floor[1]).
  stageMark(floor,facing,allowElevation=true)

func evalGroundY(heightFn:proc(x,z:float32):float32 {.closure.},x,z,fallbackY:float32):float32 =
  if heightFn!=nil:
    {.cast(noSideEffect).}:
      let y=heightFn(x,z)
      if not isFinite(y):
        raise newException(ValueError,"heightFn returned non-finite elevation")
      return y
  fallbackY

func turnFrom(a,b:float32):float32 = arctan2(sin(b-a),cos(b-a))

func openToward*(mark,next:StageMark,opening=0.68'f32):StageMark =
  ## Stop at the same floor point with the feet open toward the next walk.
  ## Limit the turn in radians. A zero limit preserves the original mark.
  let d=next.floor-mark.floor
  if opening notin 0'f32..1.2'f32 or length(vec3(d[0],0'f32,d[2]))<0.0001:
    raise newException(ValueError,"Expected distinct stops and an opening of 0 to 1.2 radians")
  let turn=turnFrom(mark.facing,arctan2(d[0],d[2]))
  stageMark(mark.floor,mark.facing+clamp(turn,-opening,opening),allowElevation=true)

func requireActor[A,P](l:Ownership[A,P],a:A) =
  if a notin l.casted:raise newException(ValueError,"Actor absent: " & $a)
func requireProp[A,P](l:Ownership[A,P],p:P) =
  if p notin l.placed:raise newException(ValueError,"Unknown prop: " & $p)
func admit[A,P](l:var Ownership[A,P],a:A) =
  if a in l.casted:raise newException(ValueError,"Duplicate actor: " & $a)
  l.casted.incl a
func place[A,P](l:var Ownership[A,P],p:P) =
  if p in l.placed:raise newException(ValueError,"Duplicate prop: " & $p)
  l.placed.incl p
func freeProp[A,P](l:Ownership[A,P],p:P) =
  l.requireProp(p)
  if p in l.held:raise newException(ValueError,"Already held: " & $p)
func acquire[A,P](l:var Ownership[A,P],a:A,p:P) =
  l.requireActor(a)
  l.freeProp(p)
  if a in l.busy:raise newException(ValueError,"Hands occupied: " & $a)
  l.held.incl p
  l.busy.incl a
  l.owners[p]=a
func releaseProp[A,P](l:var Ownership[A,P],a:A,p:P) =
  l.requireActor(a)
  if p notin l.held or l.owners[p]!=a:raise newException(ValueError,"Not holding " & $p & ": " & $a)
  l.busy.excl a
  l.held.excl p
func leave[A,P](l:var Ownership[A,P],a:A) =
  l.requireActor(a)
  l.casted.excl a

func castAt*[A,P,V](b:var StageBuilder[A,P,V],a:A,role:StageRole,profile:ActorProfile) =
  if b.plan.span!=0 or role.style.stageScale<=0:raise newException(ValueError,"Cast before action")
  discard stageMark(role.mark.floor,role.mark.facing,allowElevation=true)
  b.ledger.admit(a)
  b.plan.actors[a].role=role
  b.plan.actors[a].still=defined(sculptPristine) or profile.mobilityOf==0
  b.profiles[a]=profile
  b.stops[a]=role.mark
func castAt*[A,P,V](b:var StageBuilder[A,P,V],a:A,role:StageRole) =
  b.castAt(a,role,actorProfile(uint32(ord(a)+1)))
func holdsStill*[A,P,V](b:var StageBuilder[A,P,V],a:A) =
  ## Move this actor only when told to. Otherwise a waiting person rests on one
  ## leg, sways, blinks unevenly and lets the eyes travel over what they watch.
  b.ledger.requireActor(a)
  b.plan.actors[a].still=true
func setHeightFn*[A,P,V](b:var StageBuilder[A,P,V],fn:proc(x,z:float32):float32 {.closure.}) =
  ## Attach an optional surface elevation callback y = fn(x, z) for uneven terrain or platforms.
  b.plan.heightFn=fn
func bindProp*[A,P,V](b:var StageBuilder[A,P,V],item:P,spec:PropSpec,preferredSocket="") =
  ## Bind a typed PropSpec (geometry, safe grip sockets, cavity slosh) to a stage prop.
  validatePropSpec(spec)
  b.plan.propSpecs[item]=spec
  b.plan.hasPropSpec[item]=true
  b.plan.propSocketNames[item]=preferredSocket
  if b.plan.feel[item].massKg==0'f32:
    b.plan.feel[item]=propFeel(
      clamp(spec.massKg,0.01'f32,12'f32),
      hot=spec.hot,
      flatSides=(not spec.hasCavity and not spec.handleTorus.hasHandle)
    )
  if b.plan.width[item]==0'f32:
    let span=if spec.keepOutCyl.r>0'f32:spec.keepOutCyl.r*2'f32 else:spec.boundsSize[0]
    b.plan.width[item]=clamp(span,0.06'f32,0.45'f32)
func mapPlanToScene*(knots: openArray[ReadingKnot], planTick: Tick): Tick =
  let p = max(0'i64, int64(planTick))
  if knots.len == 0:
    return Tick(p)
  if p <= knots[0].planTick:
    return Tick(knots[0].sceneTick)
  for i in 1 ..< knots.len:
    let a = knots[i - 1]
    let b = knots[i]
    if p <= b.planTick:
      let dp = b.planTick - a.planTick
      if dp <= 0'i64:
        return Tick(b.sceneTick)
      let u = float64(p - a.planTick) / float64(dp)
      let s = a.sceneTick + int64(round(u * float64(b.sceneTick - a.sceneTick)))
      return Tick(max(0'i64, s))
  let last = knots[^1]
  Tick(max(0'i64, last.sceneTick + (p - last.planTick)))

func reading*[A,P,V](b:var StageBuilder[A,P,V],lines:openArray[ActorLine[A]],
                     clock:openArray[ReadingKnot]=[]) =
  ## The same cast recording feeds the speaker and every listener.
  if b.lines.len>0:raise newException(ValueError,"Duplicate reading")
  for i,k in clock:
    if k.sceneTick<0 or k.planTick<0 or (i>0 and
        (k.sceneTick<=clock[i-1].sceneTick or k.planTick<clock[i-1].planTick)):
      raise newException(ValueError,"Expected an ordered dialogue clock")
  b.plan.readingClock= @clock
  b.lines= @lines
func directs*[A,P,V](b:var StageBuilder[A,P,V],a:A,note:DirectionNote) =
  b.ledger.requireActor(a)
  b.notes[a].add note
func feels*[A,P,V](b:var StageBuilder[A,P,V],a:A,state:EmotionCue,seconds:float32) =
  ## Timed emotional layers never hold up the blocking or the camera.
  b.ledger.requireActor(a)
  let at=b.plan.span.float32/48000
  let ramp=min(seconds*0.25,0.48'f32)
  b.emotions[a].add state.during(at,at+ramp,at+seconds-ramp,at+seconds)
func resting*[A,P,V](b:var StageBuilder[A,P,V],p:P,at:Vec3,width=0.081'f32,feel=PropFeel()) =
  if width notin 0.06'f32..0.45'f32:raise newException(ValueError,"Invalid grip width")
  let hasBound=b.plan.hasPropSpec[p]
  let defaultFeel=(feel.massKg==0'f32 and not feel.hot and not feel.flatSides and feel.breakawayN==0'f32)
  if not (hasBound and width==0.081'f32 and b.plan.width[p]>0'f32):
    b.plan.width[p]=width
  if not (hasBound and defaultFeel and b.plan.feel[p].massKg>0'f32):
    b.plan.feel[p]=feel
  if b.plan.span!=0 or not isFinite(at):raise newException(ValueError,"Set dress before action")
  b.ledger.place(p)
  b.props[p].center=at
  b.plan.initial[p]=b.props[p]
func carries*[A,P,V](b:var StageBuilder[A,P,V],a:A,p:P,grip=bothHands,width=0.081'f32,feel=PropFeel()) =
  if grip in {takeHandle,takeCradle}:raise newException(ValueError,"Choose an initial carrying hand")
  b.resting(p,vec3(0,0,0),width,feel)
  if feel.massKg>0:b.plan.actors[a].loaded=true
  b.ledger.acquire(a,p)
  b.props[p]=PropState[A](held:true,owner:a,grip:grip)
  b.plan.initial[p]=b.props[p]

func pauseFor*[A,P,V](b:var StageBuilder[A,P,V],seconds:float64) =
  let n=seconds48(seconds)
  if n<=0:raise newException(ValueError,"Expected positive hold")
  b.plan.span+=n
func untilCue*[A,P,V](b:var StageBuilder[A,P,V],at:Tick) =
  if int64(at)<b.plan.span:raise newException(ValueError,"Cue precedes completed action")
  b.plan.span=int64(at)
func labelBeat*[A,P,V](b:var StageBuilder[A,P,V],name:string) =
  if name.len==0:raise newException(ValueError,"Empty beat")
  for mark in b.plan.marks:
    if mark.name==name:raise newException(ValueError,"Duplicate beat " & name)
  b.plan.marks.add (name,b.plan.span)
func cutAt[A,P,V](b:var StageBuilder[A,P,V],v:V,at:int64) =
  if (b.plan.cuts.len==0 and at!=0) or (b.plan.cuts.len>0 and at<=b.plan.cuts[^1].at):
    raise newException(ValueError,"Start at zero and advance camera cuts")
  b.plan.cuts.add (at,v)

func cutTo*[A,P,V](b:var StageBuilder[A,P,V],v:V,offset=0.0) =
  b.cutAt(v,b.plan.span+seconds48(offset))

func cutOnGrip*[A,P,V](b:var StageBuilder[A,P,V],p:P,v:V,offset=0.0) =
  ## Frame the latest recorded grip without moving the performance clock.
  b.ledger.requireProp(p)
  for i in countdown(b.plan.actions.high,0):
    let action=b.plan.actions[i]
    if action.prop==p and action.kind in {pickingUp,sliding}:
      b.cutAt(v,action.lock+seconds48(offset))
      return
  raise newException(ValueError,"No grip recorded for " & $p)

func routeFor(role:StageRole,mode:RouteMode):RouteMode =
  if mode==RouteMode.inherit:role.routeMode else:mode

func walkTo*[A,P,V](b:var StageBuilder[A,P,V],a:A,dest:StageMark,
                    obstacles:openArray[KeepOut]=[],mode=RouteMode.inherit,response=StepResponse(),around=CornerPass()) =
  b.ledger.requireActor(a)
  let start=b.stops[a]
  let startFlat=vec3(start.floor[0],0'f32,start.floor[2])
  let destFlat=vec3(dest.floor[0],0'f32,dest.floor[2])
  let role=b.plan.actors[a].role
  let path=sceneRoute(role.style.withStepResponse(response),role.build,startFlat,destFlat,start.facing,
    dest.facing,Tick(b.plan.span),obstacles,role.routeFor(mode),around=around)
  b.plan.actors[a].paths.add (b.plan.span,path,start.floor[1],dest)
  let spanLen=max(1'f32,(int64(path.arrivalTick)-b.plan.span).float32)
  for i in 1..path.stepCount:
    var fp=path.footfall(i).rawVec3
    let u=clamp((int64(path.landing(i))-b.plan.span).float32/spanLen,0'f32,1'f32)
    let interpY=start.floor[1]+(dest.floor[1]-start.floor[1])*u
    fp[1]=evalGroundY(b.plan.heightFn,fp[0],fp[2],interpY)
    b.plan.hits.add ("sole",path.landing(i),fp,0.73'f32)
  b.plan.span=int64(path.arrivalTick)
  b.stops[a]=dest
func exitTo*[A,P,V](b:var StageBuilder[A,P,V],a:A,dest:StageMark) =
  b.walkTo(a,dest)
  b.plan.actors[a].gone=b.plan.span
  b.ledger.leave(a)
func notices*[A,P,V](b:var StageBuilder[A,P,V],a:A,p:P) =
  b.ledger.requireActor(a)
  b.ledger.requireProp(p)
  b.plan.actors[a].looks.add (b.plan.span,true,p,vec3(0,0,0))
func looksAt*[A,P,V](b:var StageBuilder[A,P,V],a:A,at:Vec3) =
  b.ledger.requireActor(a)
  if not isFinite(at):raise newException(ValueError,"Invalid gaze target")
  b.plan.actors[a].looks.add (b.plan.span,false,low(P),at)
func nods*[A,P,V](b:var StageBuilder[A,P,V],a:A) =
  b.ledger.requireActor(a)
  b.plan.actors[a].nods.add b.plan.span
  b.pauseFor(0.56)

func around(g:GraspMode):bool = g in {wrapLeft,wrapRight}
func vessel(g:GraspMode):bool = g in {rightHandle,leftHandle,cradleRight,cradleLeft,wrapRight,wrapLeft}
func assisted(g:GraspMode):bool = g in {cradleRight,cradleLeft}
func primary(g:GraspMode):GraspMode =
  if g in {leftHand,leftHandle,cradleLeft,wrapLeft}:leftHand else:rightHand

func carryYaw(g:GraspMode):float32 =
  if g.around:
    if g==wrapLeft:0.62'f32 else: -0.62'f32
  elif g.primary==leftHand:PI.float32
  else:0'f32

const reachTicks=24000'i64

func moveProp[A,P,V](b:var StageBuilder[A,P,V],a:A,p:P,kind:ActionKind,
                     dest:Vec3,grip:GraspMode,seconds:float64,lead=bothHands,manner=HandlingStyle.instinctive) =
  let dt=seconds48(seconds)
  if dt<12000 or not isFinite(dest):raise newException(ValueError,"Invalid prop motion")
  let start=b.plan.span
  let approach=if kind in {pickingUp,sliding}:reachTicks else:0'i64
  let retract=if kind in {placing,sliding}:reachTicks else:0'i64
  let lock=start+approach
  let stop=lock+dt
  if lead notin {rightHand,leftHand,bothHands}:raise newException(ValueError,"Choose a hand for lead, put the handle in grip")
  var twist=0'f32
  var heading=b.props[p].heading
  if grip.vessel:
    let facing=b.stops[a].facing
    let expected=facing+grip.carryYaw
    if kind==pickingUp:
      if p in b.oriented:twist=turnFrom(expected,heading)
      if abs(twist)>1.22:
        raise newException(ValueError,"The mug handle faces away from the chosen hand")
      # Dress a resting cup for the first reach, even in earlier shots.
      if p notin b.oriented:b.plan.initial[p].heading=expected
    heading=expected
    b.oriented.incl p
  let firstHand=if grip!=bothHands:grip.primary
                elif lead!=bothHands:lead
                elif b.plan.actors[a].role.leftDominant:leftHand
                else:rightHand
  if kind==pickingUp and b.plan.feel[p].massKg>0:b.plan.actors[a].loaded=true
  let m=Transfer[A,P](twist:twist,manner:b.profiles[a].resolve(manner),lead:firstHand,kind:kind,actor:a,prop:p,grip:grip,first:start,lock:lock,
    release:stop,last:stop+retract,source:b.props[p].center,target:dest)
  b.plan.actions.add m
  if kind in {pickingUp,sliding}:
    b.plan.hits.add ("grip." & $p,Tick(lock),m.source,0.11'f32)
  if kind in {placing,sliding}:
    b.plan.hits.add ("set." & $p,Tick(stop),dest,0.36'f32)
  b.props[p]=PropState[A](held:kind==pickingUp,owner:a,center:dest,grip:grip,heading:heading)
  b.plan.span=m.last
func picksUp*[A,P,V](b:var StageBuilder[A,P,V],a:A,p:P,grip=bothHands,seconds=0.78,contact=Tick(-1),lead=bothHands,manner=HandlingStyle.instinctive) =
  ## A recorded word can lock the grip without rounding to a frame.
  if int64(contact) != -1:b.untilCue(Tick(int64(contact)-reachTicks))
  var choice=grip
  if choice==bothHands and b.plan.hasPropSpec[p]:
    let spec=b.plan.propSpecs[p]
    let pref=b.plan.propSocketNames[p]
    let sock=selectGripSocket(spec,hsRight,pref)
    if sock.kind==gkHandleLoop:
      choice=takeHandle
  if choice in {takeHandle,takeCradle}:
    # A handle already on the table constrains which side can enter it.
    # For an undressed mug choose the nearer hand, breaking ties by habit.
    let stop=b.stops[a]
    let local=apply(yaw(radians(-stop.facing)),Direction[Local](b.props[p].center-stop.floor)).rawVec3
    let left=if p in b.oriented:cos(b.props[p].heading-stop.facing)<0
             elif abs(local[0])>0.025:local[0]>0
             else:b.plan.actors[a].role.leftDominant
    choice=if choice==takeHandle:(if left:leftHandle else:rightHandle)
           else:(if left:cradleLeft else:cradleRight)
  b.ledger.acquire(a,p)
  b.moveProp(a,p,pickingUp,vec3(0,0,0),choice,seconds,lead,manner)
func wrapOffset(scale,side,seat,arc:float32):Vec3 =
  # HM08 wrist relative to the barrel. Both IK and pad compression use
  # this same socket, scaled back into actor space.
  vec3(side*(0.06624/scale+0.052*(1-seat)), -0.00222+0.088*arc,-0.08690/scale)

func glide(x:float32):float32 =
  # Minimum-jerk interpolation with zero velocity and acceleration at rest.
  let u=clamp(x,0'f32,1'f32).float64
  float32(u*u*u*(10+u*(6*u-15)))

func reachPhrase(r:PassingReach,ready,travel:float32):BodyPhrase =
  # Settle over the arriving foot first. Turn into the reach while
  # the object is ahead, then let the hand trail the unwinding ribs.
  let load=r.amount*glide(ready/0.88)*(1-glide(travel/0.84))
  let forward=r.amount*glide((ready-0.09)/0.78)*(1-glide((travel+0.12)/0.94))
  let side=r.amount*glide((ready-0.20)/0.80)*(1-glide((travel-0.06)/0.82))
  result.shift=vec3(r.side*load*(0.006+0.018*r.plant),-0.007*load,-0.012*forward)
  result.turn=r.side*0.16*forward
  result.incline=0.15*forward
  result.rounding=0.064*side
  result.bank= -r.side*0.209*side

func heightLoss(reach:BodyPhrase):float32 =
  # Shorten the vertical projection of the spine, leaving the legs alone.
  0.19*(reach.incline^2+reach.bank^2)+0.055*reach.rounding

func fitPassingReach(role:StageRole,w:WalkBeat,point:Vec3,grip:GraspMode,twist:float32):PassingReach =
  # Solve once on the contact beat, using the same socket and arm lengths
  # as wrist IK. A close or high cup needs less contribution from the trunk.
  let left=grip==wrapLeft
  let i=int(left)
  result.side=if left:1'f32 else: -1'f32
  result.plant=w.gait.legs[i].support
  let offset=wrapOffset(role.style.stageScale,result.side,1,0)
  let wrist=apply(inverse(w.placement).value,Point[Local](point)).rawVec3+
    apply(yaw(radians(grip.carryYaw+twist)),Direction[Local](offset)).rawVec3
  var lo=0'f32
  var hi=1.42'f32
  for it in 0..<10:
    result.amount=(lo+hi)*0.5
    var posed=w
    let reach=result.reachPhrase(1,0)
    posed.embody(role.style,reach)
    posed.lift[1]-=reach.heightLoss
    posed.stance.shoulders[i]=shoulderPose(-0.186,0.15).coupleShoulder(1)
    let (socket,span)=posed.stance.reachSpan(role.build,left,role.style.grade)
    if length(wrist-posed.lift-socket)>span*0.923:lo=result.amount
    else:hi=result.amount
  result.amount=hi

func takesAlong*[A,P,V](b:var StageBuilder[A,P,V],a:A,p:P,dest:StageMark,
                        contact=Tick(-1),seconds=0.66,manner=HandlingStyle.instinctive,
                        obstacles:openArray[KeepOut]=[],mode=RouteMode.inherit,response=StepResponse(),around=CornerPass()) =
  ## Walk past a mug and acquire it without adding a stop or a second clock.
  ## Pick a crossing just before abeam so the elbow still has room to flex.
  b.ledger.requireActor(a)
  b.ledger.freeProp(p)
  let start=b.stops[a]
  let startFlat=vec3(start.floor[0],0'f32,start.floor[2])
  let destFlat=vec3(dest.floor[0],0'f32,dest.floor[2])
  let style=b.plan.actors[a].role.style.withStepResponse(response)
  let path=sceneRoute(style,b.plan.actors[a].role.build,startFlat,destFlat,start.facing,dest.facing,
    Tick(b.plan.span),obstacles,b.plan.actors[a].role.routeFor(mode),collecting=true,around=around)
  let at=b.props[p].center
  let line=destFlat-startFlat
  if length(line)<0.1:raise newException(ValueError,"Expected a walk past the cup")
  let forward=path.initialDirection
  let facing=arctan2(forward[0],forward[2])
  let side=dot(at-start.floor,vec3(forward[2],0,-forward[0]))
  if abs(side)/style.stageScale notin 0.24'f32..0.49'f32:
    raise newException(ValueError,"Move the walking line within reach of the cup")
  let grip=if side>0:wrapLeft else:wrapRight
  func ahead(n:int64):float32 =
    let w=path.approachBeat(Tick(n))
    dot(at-apply(w.placement,Point[Local](w.gait.pelvis)).rawVec3,forward)
  var lo=b.plan.span
  var hi=int64(path.arrivalTick)
  while hi-lo>1:
    let mid=(lo+hi) div 2
    if ahead(mid)>0.16*style.stageScale:lo=mid
    else:hi=mid
  let hit=if int64(contact) == -1:hi else:int64(contact)
  if hit-reachTicks<b.plan.span or hit+seconds48(seconds)>int64(path.arrivalTick) or
      ahead(hit) notin 0.09'f32..0.24'f32:
    raise newException(ValueError,"Allow a full stride before and after the pickup")
  let walkStart=b.plan.span
  b.plan.actors[a].paths.add (walkStart,path,start.floor[1],dest)
  b.stops[a]=stageMark(start.floor,facing,allowElevation=true)
  if p notin b.oriented:
    # An undirected cup offers the barrel to the approaching palm.
    let heading=facing+(if side>0:PI.float32/2 else: -PI.float32/2)
    b.plan.initial[p].heading=heading
    b.props[p].heading=heading
    b.oriented.incl p
  b.picksUp(a,p,grip,seconds,Tick(hit),manner=manner)
  b.plan.actions[^1].walking=true
  let contactBeat=path.approachBeat(Tick(hit))
  let foot=contactBeat.placement.translationPart
  let fraction=(hit-walkStart).float32/(int64(path.arrivalTick)-walkStart).float32
  let ground=evalGroundY(b.plan.heightFn,foot[0],foot[2],start.floor[1]+fraction*(dest.floor[1]-start.floor[1]))
  b.plan.actions[^1].reach=fitPassingReach(b.plan.actors[a].role,contactBeat,
    at-vec3(0,ground,0),grip,b.plan.actions[^1].twist)
  b.plan.actions[^1].reach.lead=min(seconds48(0.16),hit-reachTicks-walkStart)
  b.plan.actions[^1].forward=forward
  let looks=b.plan.actors[a].looks
  if looks.len==0 or (looks[^1].follow and looks[^1].prop==p):
    b.plan.actors[a].looks.add (hit+seconds48(seconds*0.36),false,p,
      dest.floor+vec3(0,1.54*style.stageScale,0))
  let event=b.plan.hits.pop()
  var emitted=false
  let spanLen=max(1'f32,(int64(path.arrivalTick)-walkStart).float32)
  for i in 1..path.stepCount:
    if not emitted and int64(path.landing(i))>hit:
      b.plan.hits.add event
      emitted=true
    var fp=path.footfall(i).rawVec3
    let u=clamp((int64(path.landing(i))-walkStart).float32/spanLen,0'f32,1'f32)
    let interpY=start.floor[1]+(dest.floor[1]-start.floor[1])*u
    fp[1]=evalGroundY(b.plan.heightFn,fp[0],fp[2],interpY)
    b.plan.hits.add ("sole",path.landing(i),fp,0.73'f32)
  if not emitted:b.plan.hits.add event
  b.plan.span=int64(path.arrivalTick)
  b.stops[a]=dest

func setsDown*[A,P,V](b:var StageBuilder[A,P,V],a:A,p:P,at:Vec3,seconds=0.86,lead=bothHands,manner=HandlingStyle.instinctive) =
  b.ledger.releaseProp(a,p)
  b.moveProp(a,p,placing,at,b.props[p].grip,seconds,lead,manner)
func straightens*[A,P,V](b:var StageBuilder[A,P,V],a:A,p:P,at:Vec3,seconds=0.42) =
  b.ledger.acquire(a,p)
  if at[1]!=b.props[p].center[1]:raise newException(ValueError,"Slide requires a level surface")
  b.moveProp(a,p,sliding,at,rightHand,seconds)
  b.ledger.releaseProp(a,p)
func travelsTo*[A,P,V](b:var StageBuilder[A,P,V],p:P,at:Vec3,seconds:float64) =
  b.ledger.freeProp(p)
  b.moveProp(low(A),p,travelling,at,rightHand,seconds)

func sipEnvelope(n, first, last: int64): float32 =
  if n <= first or n >= last or last <= first: return 0'f32
  let u = float32(n - first) / float32(last - first)
  if u < 0.34'f32: glide(u / 0.34'f32)
  elif u > 0.66'f32: glide((1'f32 - u) / 0.34'f32)
  else: 1'f32

func sips*[A,P,V](b:var StageBuilder[A,P,V],a:A,p:P,seconds=1.4,tiltDeg=22.0'f32) =
  ## Raise a held vessel from carry height to the actor mouth, tilt for a calm sip, and lower.
  if a notin b.ledger.casted: raise newException(ValueError, "Unknown actor")
  if p notin b.ledger.held or b.ledger.owners[p] != a:
    raise newException(ValueError, "Actor must already hold the prop to sip from it")
  if not (seconds > 0.2 and seconds.classify notin {fcNan, fcInf, fcNegInf}):
    raise newException(ValueError, "Sip duration must be > 0.2 seconds")
  let dur = max(1'i64, int64(round(seconds * 48000.0)))
  let start = b.plan.span
  b.plan.actions.add Transfer[A,P](
    kind: sipping, actor: a, prop: p,
    grip: b.props[p].grip, lead: b.props[p].grip,
    manner: HandlingStyle.careful,
    first: start, lock: start, release: start + dur, last: start + dur,
    source: b.props[p].center, target: b.props[p].center,
    twist: tiltDeg
  )
  b.plan.span += dur

func hasHandLoads*[A,P,V](s:StagePlan[A,P,V],a:A):bool=s.actors[a].loaded
func stageRoleAt*[A,P,V](s:StagePlan[A,P,V],a:A):StageRole=s.actors[a].role
func stageDuration*[A,P,V](b:StageBuilder[A,P,V]):Tick=Tick(b.plan.span)
func stageDuration*[A,P,V](s:StagePlan[A,P,V]):Tick=Tick(s.span)
func beatAt*[A,P,V](s:StagePlan[A,P,V],name:string):Tick =
  for m in s.marks:
    if m.name==name:return Tick(m.at)
  raise newException(ValueError,"Unknown beat " & name)
func contacts*[A,P,V](s:StagePlan[A,P,V]):seq[StageHit]=s.hits
func stageSound*[A,P,V](s:StagePlan[A,P,V],mic:Listener):SoundStage =
  result=soundStage(s.stageDuration)
  for h in s.hits:result.impact(h.id,h.at,h.strength,mic,Point[World](h.point))
func viewAt*[A,P,V](s:StagePlan[A,P,V],t:Tick):V =
  result=s.cuts[0].view
  for c in s.cuts:
    if c.at>int64(t):break
    result=c.view
proc stageEdit*[A,P,V](s:StagePlan[A,P,V],camera:proc(v:V):Composition {.closure.},
                       fromTick=Tick(0)):Edit =
  ## A partial rehearsal can cross cuts. Seed its camera history at the
  ## first available pose, preserving the absolute time of every later cut.
  if int64(fromTick)<0 or int64(fromTick)>=s.span:raise newException(ValueError,"Outside scene")
  let opening=s.viewAt(fromTick)
  let shot=camera(opening)
  var cuts:seq[Cut]
  if int64(fromTick)>0:cuts.add Beat(name: $opening,tick:fromTick).cut(shot)
  for c in s.cuts:
    if c.at>int64(fromTick):cuts.add Beat(name: $c.view,tick:Tick(c.at)).cut(camera(c.view))
  edit(shot,cuts)

func blendTime(t,first,last:int64):float32 =
  ease(0,1,(t-first).float32/(last-first).float32)
func feet[P](track:ActorTrack[P],t:Tick,bend=0'f32,weight=0'f32,brace=0'f32,mug=false,wrap=false,
             rest=0'f32,heightFn:proc(x,z:float32):float32 {.closure.}=nil,
             cradle=false,bow=0'f32):WalkBeat =
  let r=track.role
  var mark=r.mark
  for step in track.paths:
    if int64(t)<step.start:break
    if int64(t)<int64(step.path.arrivalTick):
      result=step.path.approachBeat(t)
      let p=result.placement.translationPart
      let spanLen=max(1'f32,(int64(step.path.arrivalTick)-step.start).float32)
      let u=clamp((int64(t)-step.start).float32/spanLen,0'f32,1'f32)
      let fallbackY=step.startY+(step.dest.floor[1]-step.startY)*u
      let elev=evalGroundY(heightFn,p[0],p[2],fallbackY)
      if elev!=0'f32:
        result.placement=translation[Local,Local](vec3(0'f32,elev,0'f32))*result.placement
      return
    mark=step.dest
  # Hinge at the hips before bending the knees. The stance must be in
  # place when plantedBeat derives the neck and solves both fixed soles.
  let incline=if wrap:0.49'f32 elif mug:0.325'f32 elif cradle:0.22'f32 else:0.34'f32
  let crouch=if mug:0.002'f32 elif cradle:0.195'f32 else:0.163'f32
  let backShift=if cradle: -0.028'f32*bend+0.018'f32*brace else:0.030'f32*bend+0.018'f32*brace
  let torsoIncline=if cradle:max(incline*bend,bow) else:incline*bend
  var stance=Stance(incline:torsoIncline,
    turn:if cradle: -0.14'f32*weight else: -0.075*weight,
    bank: -0.024*weight,
    pelvicTurn:if cradle: -0.055'f32*weight else: -0.032*weight)
  if mug:
    stance.bank= -0.148*weight
    stance.turn= -0.225*weight
  var soles=[vec3(-0.134,0,0),vec3(0.134,0,0)]
  if rest==0:
    result=r.style.plantedBeat(soles,stance,
      leftLoad=0.5+0.16*weight,pelvisMix=0.5+0.065*weight,
      back=backShift,drop=0.012+crouch*bend+0.028*brace,hang=0)
  else:
    # At rest the hip rides up over the loaded leg and the other knee gives.
    # The shoulders tip the other way to keep the head over the feet.
    let seed=track.acting.bodyTraits.identity
    let load=rest*standingHabit(oneLeg=0.6).weightAt(seed,int64(t).float32/48000)
    let sway=swayAt(seed,int64(t).float32/48000)
    var turned:array[2,float32]
    if track.paths.len==0:
      # Nobody lines their feet up. Settled from the start, so nothing slides.
      let free=ord(standingHabit(oneLeg=1).weightAt(seed,0)<0)
      soles[free]=vec3((2*free-1).float32*0.128,0,0.052)
      soles[1-free]=vec3((1-2*free).float32*0.106,0,-0.012)
      turned[free]=(2*free-1).float32*0.16
    stance.pelvicBank+=0.085*load
    stance.bank-=0.062*load
    stance.pelvicTurn-=0.050*load
    stance.turn+=0.030*load
    result=r.style.plantedBeat(soles,stance,
      leftLoad=clamp(0.5+0.16*weight+0.5*load,0'f32,1'f32),
      pelvisMix=clamp(0.5+0.065*weight+0.27*load,0'f32,1'f32),
      back=backShift-rest*sway.ahead,lateralOffset=rest*sway.side,
      drop=0.012+crouch*bend+0.028*brace,hang=0,soleHeading=turned)
  var floorPt=mark.floor
  floorPt[1]=evalGroundY(heightFn,floorPt[0],floorPt[2],floorPt[1])
  result.placement=translation[Local,Local](floorPt)*yaw(radians(mark.facing))*result.placement

func actorGroundY[P](track:ActorTrack[P],t:Tick,
                     heightFn:proc(x,z:float32):float32 {.closure.}=nil):float32 =
  var mark=track.role.mark
  for step in track.paths:
    if int64(t)<step.start:break
    if int64(t)<int64(step.path.arrivalTick):
      let w=step.path.approachBeat(t)
      let p=w.placement.translationPart
      let spanLen=max(1'f32,(int64(step.path.arrivalTick)-step.start).float32)
      let u=clamp((int64(t)-step.start).float32/spanLen,0'f32,1'f32)
      let fallbackY=step.startY+(step.dest.floor[1]-step.startY)*u
      return evalGroundY(heightFn,p[0],p[2],fallbackY)
    mark=step.dest
  evalGroundY(heightFn,mark.floor[0],mark.floor[2],mark.floor[1])

type
  HandlingCue = object
    support,effort,brace,guard,lag,height,force:float32

func heft(f:PropFeel):float32 = clamp(f.massKg/6,0'f32,1'f32)

func handlingAt[A,P](m:Transfer[A,P],n:int64,f:PropFeel,rise:float32):HandlingCue =
  # A single envelope drives both the photographed path and muscle load.
  # Height is measured from the work surface toward the carrying pose.
  let pickup=m.kind==pickingUp
  let duration=(m.release-m.lock).float32
  let u=clamp((n-m.lock).float32/duration,0'f32,1'f32)
  let directed=f.massKg>0
  let care=if not directed:0'f32 else:
    case m.manner
    of HandlingStyle.brisk: -0.65'f32
    of HandlingStyle.firm:0.15'f32
    else:1'f32
  let heat=float32(f.hot)
  let resistance=min(1'f32,f.breakawayN/40)
  let effort=min(1'f32,f.heft+resistance)
  let delay=if pickup:0.06'f32+0.105*effort+0.045*heat+0.036*care else:0'f32
  let x=if pickup:(u-delay)/(1-delay) else:1-u
  result.height=glide(x)
  if not directed:return
  # A brisk actor commits sooner, a careful one waits for the second hand.
  let ready=if pickup:(n-m.first).float32/reachTicks.float32
            else:(m.last-n).float32/reachTicks.float32
  let contact=glide(ready)
  result.lag=0.046*care+0.053*heat-0.065*effort
  result.guard=heat*(0.85+0.15*care)*contact
  result.support=if pickup:glide(u/delay) else:glide((1-u)/0.12)
  let anticipate=if pickup:glide((ready-0.36)/0.61)*(1-glide((u-delay)/0.40))
                 else:glide((u-0.5)/0.48)*contact
  result.brace=effort*anticipate*(0.91-0.09*care)
  result.effort=f.heft*result.support
  # Differentiate the lift polynomial in seconds. At the ends the prop
  # is stationary relative to its support. Walking uses static weight.
  let h=result.height
  let q=clamp(x,0'f32,1'f32)
  let rate=48000'f32/(duration*(1-delay))
  let speed=30*q*q*(1-q)*(1-q)*rate
  let accel=60*q*(1-q)*(1-2*q)*rate*rate
  let vertical=(rise+0.064*(1-2*h))*accel-0.128*speed*speed
  let pull=if pickup:f.breakawayN*result.support*(1-glide((u-delay)/0.12)) else:0'f32
  result.force=f.massKg*(9.81*result.support+vertical)+pull

func carrying[P](track:ActorTrack[P],t:Tick,f:PropFeel,grip:GraspMode,
                 heightFn:proc(x,z:float32):float32 {.closure.}=nil):Vec3 =
  let w=track.feet(t,heightFn=heightFn)
  # Hot vessels clear the chest. Heavy objects come in toward the trunk.
  if grip.vessel:
    let side=2*ord(grip.primary).float32-1
    let offset=if grip.around:vec3(side*0.174,-0.49,0.316)
               else:vec3(side*(if grip.assisted:0.038 else:0.088),-0.50,0.332)
    return apply(w.placement,Point[Local](w.lift+offset)).rawVec3
  let offset=vec3(0,-0.458-0.082*f.heft,0.415+0.041*float32(f.hot)-0.082*f.heft)
  apply(w.placement,Point[Local](w.lift+offset)).rawVec3

func mugHeading[P](track:ActorTrack[P],t:Tick,grip:GraspMode,
                   heightFn:proc(x,z:float32):float32 {.closure.}=nil):float32 =
  let side=2*ord(grip.primary).float32-1
  let axis=apply(track.feet(t,heightFn=heightFn).placement,Direction[Local](vec3(side,0,0))).rawVec3
  arctan2(axis[2],-axis[0])+(if grip.around:grip.carryYaw-(if side>0:PI.float32 else:0'f32) else:0'f32)

func propAt*[A,P,V](s:StagePlan[A,P,V],p:P,t:Tick):PropState[A] =
  let n=int64(t)
  result=s.initial[p]
  for m in s.actions:
    if m.first>n:break
    if m.prop!=p:continue
    case m.kind
    of travelling,sliding:
      result.center=m.source+(m.target-m.source)*blendTime(n,m.lock,m.release)
    of sipping:
      if n >= m.first and n < m.last:
        let u = sipEnvelope(n, m.first, m.last)
        let track = s.actors[m.actor]
        let w = track.feet(t, heightFn = s.heightFn)
        let side = 2*ord(m.grip.primary).float32 - 1
        let carryPt = track.carrying(t, s.feel[p], m.grip, s.heightFn)
        let mouthPt = apply(w.placement, Point[Local](w.lift + vec3(side * 0.025'f32, -0.155'f32, 0.215'f32))).rawVec3
        result.held = true
        result.owner = m.actor
        result.grip = m.grip
        result.center = carryPt + (mouthPt - carryPt) * u
        if m.grip.vessel: result.heading = track.mugHeading(t, m.grip, s.heightFn)
        return
    of pickingUp,placing:
      let picking=m.kind==pickingUp
      result.held=if picking:n>=m.lock else:n<m.release
      result.owner=m.actor
      result.grip=m.grip
      if m.grip.vessel:
        result.heading=s.actors[m.actor].mugHeading(Tick(min(n,m.release)),m.grip,s.heightFn)+m.twist
      let desk=if picking:m.source else:m.target
      result.center=desk
      if result.held and n<m.release:
        let hand=s.actors[m.actor].carrying(t,s.feel[p],m.grip,s.heightFn)
        # Secure the grip before taking weight. Clear the table vertically
        # before drawing in, and reverse the path when setting down.
        let h=m.handlingAt(n,s.feel[p],hand[1]-desk[1]).height
        # Keep the loop fixed until the base clears the desk. Unwind the
        # wrist during the draw, before the other hand takes any load.
        result.heading-=m.twist*glide((h-0.06)/0.78)
        if m.walking:
          # Pull the cup away from the worktop first. Only then match the
          # forward motion of the carrier, clearing objects down the aisle.
          let along=m.forward*dot(hand-desk,m.forward)
          let across=hand-desk-along
          # With a high, close grip the elbow is already flexed. Bring
          # the cup forward sooner once free, before it trails the shoulder.
          let clear=glide((h-0.025)/0.12)
          let early=clear*(1-glide(m.reach.amount/0.55))
          let draw=h*(2-h)
          let trail=h*h*(2-h)
          result.center=desk+across*draw+along*(trail+early*(draw-trail))
        else:result.center=desk+(hand-desk)*(h*h*(2-h))
        result.center[1]=desk[1]+(hand[1]-desk[1])*h
        result.center[1]+=0.064*h*(1-h)
        return
  if result.held:
    let track=s.actors[result.owner]
    result.center=track.carrying(t,s.feel[p],result.grip,s.heightFn)
    if result.grip.vessel:result.heading=track.mugHeading(t,result.grip,s.heightFn)

func mugMount*[A](state:PropState[A]):Pose =
  ## Ceramic cup authored from its foot, loop on -X, grip 55 mm up.
  translation[Local,Local](state.center-vec3(0,0.055,0))*yaw(radians(state.heading))

func isCradleSocket[A,P,V](s:StagePlan[A,P,V],item:P):bool =
  if not s.hasPropSpec[item]: return false
  let spec=s.propSpecs[item]
  let pref=s.propSocketNames[item]
  for side in [hsRight,hsLeft]:
    try:
      if selectGripSocket(spec,side,pref).kind==gkCradleSupport:
        return true
    except ValueError:
      discard
  false

func propPose*[A,P,V](s:StagePlan[A,P,V],item:P,t:Tick):Pose =
  ## Full 6-DOF world pose (Local -> World) for `item` at tick `t`,
  ## combining translation, yaw heading, and natural carrying wrist tilt/sway
  ## during lifts and walking strides so liquids respond physically.
  let state=s.propAt(item,t)
  let footDrop=if s.hasPropSpec[item]:s.propSpecs[item].boundsCenter[1] else:0.055'f32
  let swayScale=if s.isCradleSocket(item):0.25'f32 else:1.0'f32
  var carryPitch=0'f32
  var carryRoll=0'f32
  if state.held:
    let n=int64(t)
    let track=s.actors[state.owner]
    for m in s.actions:
      if m.first>n:break
      if m.prop==item and m.kind==sipping and n>=m.first and n<m.last:
        let u=sipEnvelope(n,m.first,m.last)
        let sideSign=if m.grip.primary==leftHand:1'f32 else: -1'f32
        carryRoll+=sideSign*degToRad(m.twist)*u
        carryPitch+=0.08'f32*u
        break
      if m.prop==item and m.kind in {pickingUp,placing} and n>=m.lock and n<m.release:
        let hand=track.carrying(t,s.feel[item],m.grip,s.heightFn)
        let desk=if m.kind==pickingUp:m.source else:m.target
        let h=m.handlingAt(n,s.feel[item],hand[1]-desk[1]).height
        let drawWave=sin(h*PI.float32)
        let sideSign=if m.grip.primary==leftHand:1'f32 else: -1'f32
        carryRoll+=swayScale*sideSign*0.055'f32*drawWave
        carryPitch-=swayScale*0.045'f32*drawWave
        break
    for step in track.paths:
      if n<step.start:break
      if n<int64(step.path.arrivalTick):
        let w=step.path.approachBeat(t)
        let elapsed=float32(n-step.start)/48000'f32
        let remain=float32(int64(step.path.arrivalTick)-n)/48000'f32
        let walkBlend=ease(0'f32,0.14'f32,elapsed)*ease(0'f32,0.14'f32,remain)
        let phase=w.gait.phase
        let sideSign=if state.grip.primary==leftHand:1'f32 else: -1'f32
        carryRoll+=swayScale*walkBlend*(0.055'f32*sin(phase)+0.22'f32*w.stance.bank)
        carryPitch+=swayScale*walkBlend*(0.038'f32*cos(2'f32*phase)+sideSign*0.022'f32*sin(phase)+0.18'f32*w.stance.incline)
        break
  translation[Local,Local](state.center)*
    yaw(radians(state.heading))*
    pitch(radians(carryPitch))*
    roll(radians(carryRoll))*
    translation[Local,Local](vec3(0'f32,-footDrop,0'f32))

proc propSlosh*[A,P,V](s:StagePlan[A,P,V],item:P,duration=Tick(0),stepTicks=480):SloshTrack =
  ## Record live 3D inertial liquid slosh directly from `s.propPose(item, t)`.
  if not s.hasPropSpec[item]:
    raise newException(ValueError,"propSlosh requires a bound PropSpec for " & $item)
  let dur=if int64(duration)>0:duration else:s.stageDuration
  let plan=s
  recordContainerSlosh(
    plan.propSpecs[item],
    proc(t:Tick):Pose {.closure.} = plan.propPose(item,t),
    dur,
    stepTicks=stepTicks
  )

func propGripAt*[A,P,V](s:StagePlan[A,P,V],item:P,t:Tick,side=hsRight,preferred=""):SolvedGrip =
  ## Solve exact 6-DOF socket grip for a bound PropSpec at tick `t`.
  if not s.hasPropSpec[item]:
    raise newException(ValueError,"propGripAt requires a bound PropSpec for " & $item)
  let pref=if preferred.len>0:preferred else:s.propSocketNames[item]
  solveSocketGrip(s.propSpecs[item],s.propPose(item,t),side,preferred=pref)

proc addStageSloshFoley*[A,P,V](
    stage:var SoundStage,
    plan:StagePlan[A,P,V],
    item:P,
    track:SloshTrack,
    mic=listener(worldPoint(0,1.5,2.0),worldPoint(0,0.85,0)),
    splashEnergyThreshold=0.0025'f32
) =
  ## Emit 48 kHz continuous slosh energy and discrete splash/spill cues directly from `plan.propPose(item, t)`.
  if not plan.hasPropSpec[item]:
    raise newException(ValueError,"addStageSloshFoley requires a bound PropSpec for " & $item)
  let p=plan
  addSloshFoley(
    stage,
    p.propSpecs[item],
    track,
    proc(t:Tick):Pose {.closure.} = p.propPose(item,t),
    mic=mic,
    splashEnergyThreshold=splashEnergyThreshold
  )

func reaction(p:PerformanceSample):Reaction =
  Reaction(breath:p.speech.breath,brace:p.brace,voicing:p.speech.voice,swallow:p.swallow)

func usesHand(grip:GraspMode,i:int):bool =
  grip==bothHands or grip.assisted or ord(grip.primary)==i

func workDepth(role:StageRole,point:Vec3,floorY=0'f32):float32 =
  clamp((1.16-(point[1]-floorY)/role.style.stageScale)/0.35,0'f32,1'f32)

func sightLine(local:Vec3):Vec3 =
  # Equal depth before blending. A distant mark must not yank the
  # head away from a nearby prop on the first frame of a focus change.
  let depth=max(0.32'f32,local[2])
  vec3(clamp(local[0]/depth,-1'f32,1'f32),
       clamp(local[1]/depth,-0.81'f32,0.68'f32),1)

func stageAt*[A,P,V](s:StagePlan[A,P,V],a:A,t:Tick):StagePose =
  let track=s.actors[a]
  let n=int64(t)
  let role=track.role
  let floorY=track.actorGroundY(t,s.heightFn)
  result.visible=track.gone==0 or n<track.gone
  var target:Vec3
  var bend,weight,width,attend,twist:float32
  var reach:BodyPhrase
  var glance= -1'f32
  var cue:HandlingCue
  var commit=0'f32
  var grip:GraspMode
  var active=false
  var activeProp:P
  var hasActiveProp=false
  var cradlePlacing=false
  var cradleBow=0'f32
  var cradleDeskY= -1e6'f32
  var assist=1'f32
  var phase=[1'f32,1'f32]
  var through:array[2,bool]
  var across:Vec3
  var clearance,acrossWidth,flat,acrossFlat,edge,acrossEdge:float32
  for p in P:
    let state=s.propAt(p,t)
    if state.held and state.owner==a:
      target=state.center
      width=s.width[p]
      active=true
      activeProp=p
      hasActiveProp=true
      grip=state.grip
      let feel=s.feel[p]
      flat=float32(feel.flatSides)
      edge=flat
      cue=HandlingCue(force:9.81*feel.massKg,effort:feel.heft,support:1,guard:float32(feel.hot))
  for k,m in s.actions:
    # The chin begins to follow the eyeline during the last foot plant.
    # A high director mark still wins.
    if (not active or n>=m.first) and m.actor==a and m.grip.vessel and m.kind==pickingUp and
        n>=m.first-11520 and n<m.release:
      glance=glide((n-m.first+11520).float32/18240)*
        (1-glide((n-m.lock).float32/(m.release-m.lock).float32/0.66))
    if m.walking and m.actor==a and n>=m.first-m.reach.lead and n<m.release:
      let preparation=reachTicks+m.reach.lead
      reach=m.reach.reachPhrase(1+(n-m.lock).float32/preparation.float32,
        (n-m.lock).float32/(m.release-m.lock).float32)
    if m.first>n:break
    if m.actor!=a or m.kind in {travelling,sipping} or n>=m.last:continue
    active=true
    activeProp=m.prop
    hasActiveProp=true
    target=s.propAt(m.prop,t).center
    width=s.width[m.prop]
    grip=m.grip
    flat=float32(m.kind==sliding or s.feel[m.prop].flatSides)
    edge=float32(m.kind!=sliding and s.feel[m.prop].flatSides)
    # Run the contact choreography backwards on release. The supporting
    # hand opens first. A cradle only shares load once seated.
    let ready=if n<m.lock:(n-m.first).float32/reachTicks.float32
              elif n>=m.release:(m.last-n).float32/reachTicks.float32
              else:1'f32
    if m.kind in {pickingUp,placing}:
      let feel=s.feel[m.prop]
      let desk=if m.kind==pickingUp:m.source else:m.target
      let rise=track.carrying(t,feel,grip,s.heightFn)[1]-desk[1]
      cue=m.handlingAt(n,feel,rise)
      let age=(n-m.lock).float32/48000
      if m.kind==pickingUp:
        let gain=case m.manner
          of HandlingStyle.firm:1'f32
          of HandlingStyle.brisk:0.74'f32
          else:0.35'f32
        commit=gain*beat(-0.20,0.04,0.10,0.46,age)
      # Ease into and out of the fixed carrying pose across transfer edges.
      let travel=cue.height
      twist=m.twist*(1-glide((travel-0.06)/0.78))
      cue.guard+=(float32(feel.hot)-cue.guard)*travel
    let lead=ord(m.lead)
    phase[lead]=min(1'f32,ready/0.93)
    let lag=0.14'f32+cue.lag
    phase[1-lead]=max(0'f32,(ready-lag)/(1-lag))
    if grip.vessel:
      # Index through the loop first. The opposite hand comes up underneath
      # only once the cup has left the table. Reverse when setting down.
      phase[lead]=ready
      let elapsed=if m.kind==pickingUp:n-m.lock else:m.release-n
      let travel=elapsed.float32/(m.release-m.lock).float32
      phase[1-lead]=clamp((travel-0.08)/0.70,0'f32,1'f32)
      assist=glide((travel-0.78)/0.14)
    let side=(2*lead-1).float32
    let progress=clamp((n-m.lock).float32/(m.release-m.lock).float32,0'f32,1'f32)
    let near=case m.kind
      of pickingUp:1-glide((progress-0.10)/0.90)
      of placing:glide(progress/0.94)
      else:1'f32
    attend=near*glide(ready/0.54)
    let surface=if m.kind==placing:m.target else:m.source
    bend=role.workDepth(surface,floorY)*near*glide(ready/0.97)
    if m.kind==placing and s.isCradleSocket(m.prop):
      cradlePlacing=true
      cradleBow=0.18'f32*near*glide(ready/0.97)
      if s.hasPropSpec[m.prop]:
        cradleDeskY=m.target[1]-s.propSpecs[m.prop].boundsCenter[1]
      else:
        cradleDeskY=m.target[1]
    weight=side*near*glide(ready/0.71)*(1-0.48*glide((ready-0.54)/0.46))
    if m.walking:
      bend=near*glide(ready/0.94)
    # A set-down followed immediately by another reach is one phrase.
    # Carry shared hands across the work surface, allowing the other arm
    # to release normally. A pause, different performer or walk breaks it.
    let j=if n>=m.release:k elif n<m.lock:k-1 else: -1
    if j<0 or j+1>=s.actions.len:break
    let before=s.actions[j]
    let after=s.actions[j+1]
    if before.grip.vessel or after.grip.vessel or before.actor!=a or after.actor!=a or before.last!=after.first or
        before.kind notin {placing,sliding} or after.kind notin {pickingUp,sliding}:break
    for i in 0..1:through[i]=before.grip.usesHand(i) and after.grip.usesHand(i)
    if not (through[0] or through[1]):break
    let u=(n-before.release).float32/(after.lock-before.release).float32
    let sweep=glide((u-0.22)/0.56)
    clearance=glide(u/0.34)*glide((1-u)/0.34)
    acrossEdge=float32(before.kind!=sliding and s.feel[before.prop].flatSides)*(1-sweep)+
      float32(after.kind!=sliding and s.feel[after.prop].flatSides)*sweep
    acrossFlat=acrossEdge+float32(before.kind==sliding)*(1-sweep)+float32(after.kind==sliding)*sweep
    across=before.target+(after.source-before.target)*sweep
    attend=1
    acrossWidth=s.width[before.prop]+(s.width[after.prop]-s.width[before.prop])*sweep
    bend=role.workDepth(before.target,floorY)*(1-sweep)+role.workDepth(after.source,floorY)*sweep
    bend*=1-0.16*clearance
    weight=0.52*(2*(ord(before.lead).float32*(1-sweep)+ord(after.lead).float32*sweep)-1)
    break
  # Free of work and walking, the actor stands at ease.
  var rest=0'f32
  if not track.still:
    rest=1-min(1'f32,2*abs(weight)+3*bend)
    for step in track.paths:
      let landed=int64(step.path.arrivalTick)
      rest*=1-blendTime(n,step.start-33600,step.start)*(1-blendTime(n,landed+9600,landed+81600))
  var w=track.feet(t,bend,weight,cue.brace,grip.vessel,grip.around,rest,s.heightFn,
    cradle=cradlePlacing,bow=cradleBow)
  let voiceTick=if s.readingClock.len==0:int(n) else:int(mapPlanToScene(s.readingClock,t))
  var play=track.acting.playAt(voiceTick)
  let tension=0.41*cue.brace+0.26*cue.effort
  play.brace+=tension*(1-play.brace)
  play.pitch+=0.041*cue.brace+0.015*cue.guard
  play.speech.face=play.speech.face.accent(tension+0.16*cue.guard,
    (narrowL,0.27'f32),(narrowR,0.27'f32))
  const leadTicks=seconds48(landingLead)
  var arrival=10'f32
  for at in track.rests:
    if n<at-leadTicks:break
    arrival=(n-at).float32/48000
  var phrase=track.acting.bodyPhrase(play,w,t,arrival,bend,commit)
  phrase.shift=phrase.shift+reach.shift
  phrase.turn+=reach.turn
  phrase.bank+=reach.bank
  phrase.incline+=reach.incline
  phrase.rounding+=reach.rounding
  w.embody(role.style,phrase)
  w.lift[1]-=reach.heightLoss
  play.pitch+=phrase.nod
  play.bank+=phrase.tilt
  result.performance=play
  result.blinkPhase=ord(a).float32*1.37
  if rest>0:
    # One elbow hangs a little looser than the other.
    let traits=track.acting.bodyTraits
    for i,arm in w.stance.arms.mpairs:
      let loose=variation(traits.identity,i+1)
      arm.flexion+=rest*loose.draw(41,0.04,0.20)
      arm.swing+=rest*loose.draw(42,-0.05,0.03)
  # Solve against the actual breathing and bracing collar, including roll.
  let collar=translation[Local,Local](w.lift+play.posture.stance.shift+vec3(0,0,play.lean*0.57))*
    play.reaction.directBody(expression(),identity[Local,Local](),vec3(0,0,0)).collar
  for i,arm in w.stance.arms.mpairs:
    let free=if active and grip.usesHand(i):1-glide(phase[i]/0.45) else:1'f32
    result.closure[i]=0.25
    result.idleCurl[i]=free*phrase.curl[i]
    if grip.vessel and i!=ord(grip.primary):
      # Let the free elbow trail as the torso hinges over the desk.
      arm.swing-=0.22*bend
      arm.flexion+=0.055*bend
    if not active or not grip.usesHand(i) or (phase[i]==0 and not through[i]):continue
    let hook=grip.vessel and i==ord(grip.primary)
    let share=if grip==bothHands:0.5'f32
              elif not grip.assisted:1'f32
              elif hook:1-0.32*assist
              else:0.32*assist
    result.forces[i]=vec3(0,-share*cue.force,0)
    let u=if through[i]:1'f32 else:phase[i]
    let strength=if hook:glide(u/0.82) else:ease(0,1,u)
    # Open the fingers on approach, wrap late, then retain the grip
    # across the next walk. Widen the path while passing the rim.
    result.closure[i]+=0.74*glide((u-0.64)/0.36)-0.12*glide(u/0.53)
    # A slide meets a plane with the extended pads. Its width describes
    # the outer faces. Keep the thumb and fingers out of the workpiece.
    let plane=if through[i]:acrossFlat else:flat
    if through[i]:result.closure[i]-=0.68*clearance
    result.closure[i]+=(0.10-result.closure[i])*plane*strength
    let arc=4*strength*(1-strength)
    let sign=(2*i-1).float32
    let guard=cue.guard
    result.closure[i]+=(1-plane)*glide((u-0.65)/0.35)*(0.067*cue.effort-0.064*guard)
    let lower=if grip.around:0.186'f32 elif hook:0.135'f32 else:0.042'f32
    let blade=shoulderPose(-lower*bend+0.080*cue.brace-0.045*cue.effort,
      0.15*bend+0.07*arc-0.055*cue.effort).coupleShoulder(1)
    w.stance.shoulders[i]=w.stance.shoulders[i].blendShoulder(blade,strength)
    let point=if through[i]:across else:target
    let size=if through[i]:acrossWidth else:width
    let pass=if through[i]:clearance else:0'f32
    let edgeLift=if through[i]:acrossEdge else:edge
    # Measured inward extent of the level-one HM08 pads at 10% curl.
    let pad=0.018'f32+0.02152'f32*plane
    # Clear the edge before allowing the forearm to swing back to rest.
    let withdraw=plane*(1-glide((u-0.40)/0.60))
    # The hot rim draws the hands outward just before the fingers close.
    let hover=guard*glide((u-0.40)/0.32)*(1-glide((u-0.72)/0.28))
    var wrist:Vec3
    if hasActiveProp and s.hasPropSpec[activeProp] and not through[i]:
      let spec=s.propSpecs[activeProp]
      let pPose=s.propPose(activeProp,t)
      let handSide=if i==0:hsRight else:hsLeft
      let pref=s.propSocketNames[activeProp]
      let solved=solveSocketGrip(spec,pPose,handSide,preferred=pref)
      if grip.assisted and i!=ord(grip.primary):
        let supportPt=apply(pPose,localPoint(0'f32,spec.boundsCenter[1],0'f32)).rawVec3
        let cylR=if spec.keepOutCyl.r>0'f32:spec.keepOutCyl.r else:0.5'f32*spec.boundsSize[0]
        var offset=vec3(sign*(cylR/role.style.stageScale+0.0483'f32+0.045'f32*arc),
          -0.005'f32+0.112'f32*arc,-0.090'f32-0.162'f32*arc)
        result.closure[i]=0.25'f32+0.15'f32*strength
        result.handYaw[i]=twist*strength
        offset=apply(yaw(radians(result.handYaw[i])),Direction[Local](offset)).rawVec3
        wrist=supportPt+apply(w.placement,Direction[Local](offset)).rawVec3
      else:
        case solved.socket.kind
        of gkHandleLoop:
          result.hook[i]=glide(u/0.78'f32)
          let seat=glide((u-0.66'f32)/0.34'f32)
          let worldAppDir=unit(apply(pPose,Direction[Local](solved.socket.approachDir)).rawVec3)
          let appActorLocal=apply(inverse(w.placement).value,Direction[Local](worldAppDir)).rawVec3
          let targetYaw=arctan2(-sign*appActorLocal[2],sign*appActorLocal[0])
          result.handYaw[i]=targetYaw*result.hook[i]
          let worldPalmN=unit(apply(pPose,Direction[Local](solved.socket.palmNormal)).rawVec3)
          var boreInset=0.016'f32
          if spec.handleTorus.hasHandle:
            let radialSpine=hypot(solved.socket.localPos[0],solved.socket.localPos[2])
            let innerStrap=max(0'f32,radialSpine-spec.handleTorus.minorR)
            let barrelR=if spec.hasCavity:spec.cavity.outerRadiusAt(solved.socket.localPos[1])
                        else:spec.keepOutCyl.r
            let boreMid=0.5'f32*(barrelR+innerStrap)
            boreInset=max(0.008'f32,radialSpine-boreMid)
          let contactWorld=solved.palmPoint+worldPalmN*boreInset
          let entryWorld=contactWorld+worldAppDir*(0.018'f32*(1'f32-seat))
          let handOffset=vec3(
            sign*(-0.01390'f32+0.026'f32*arc),
            0.05536'f32+0.044'f32*arc,
            -0.13244'f32-0.042'f32*(1'f32-seat)
          )
          let rotOff=apply(yaw(radians(result.handYaw[i])),Direction[Local](handOffset)).rawVec3
          wrist=entryWorld+apply(w.placement,Direction[Local](rotOff)).rawVec3
        of gkCylinderWrap:
          let seat=glide((u-0.62'f32)/0.38'f32)
          result.wrap[i]=glide(u/0.75'f32)
          result.handScale=role.style.stageScale
          result.closure[i]=seat
          let sockR=hypot(solved.socket.localPos[0],solved.socket.localPos[2])
          let centerWorld=apply(pPose,localPoint(0'f32,solved.socket.localPos[1],0'f32)).rawVec3
          let sideWorld=unit(apply(w.placement,Direction[Local](vec3(sign,0'f32,0'f32))).rawVec3)
          let contactWorld=centerWorld+sideWorld*sockR
          result.handYaw[i]=(if grip.around:(grip.carryYaw+twist) else:0'f32)*result.wrap[i]
          let handOffset=vec3(
            sign*(0.018'f32/role.style.stageScale+0.052'f32*(1'f32-seat)),
            -0.00222'f32+0.075'f32*arc,
            -0.08690'f32/role.style.stageScale
          )
          let rotOff=apply(yaw(radians(result.handYaw[i])),Direction[Local](handOffset)).rawVec3
          wrist=contactWorld+apply(w.placement,Direction[Local](rotOff)).rawVec3
        of gkCradleSupport:
          result.cradle[i]=strength
          result.closure[i]=0.25'f32*strength
          let cradleWithdraw=1'f32-glide((u-0.40'f32)/0.60'f32)
          let baseCenter=apply(pPose,localPoint(0'f32,solved.socket.localPos[1],0'f32)).rawVec3
          # During mid-air carry (`fp = 0`), the palm supports directly underneath the platter foot.
          # During the final ~95 mm of set-down onto a solid tabletop (`fp: 0 -> 1`), the hand
          # glides smoothly rearward out from underneath onto the rear flared rim so both palm
          # and shirt cuff stay strictly above the tabletop (`0` table plunge, `0` rim clipping).
          let floorProx=if cradlePlacing and cradleDeskY > -1e5'f32:
                          clamp(1'f32-(baseCenter[1]-cradleDeskY)/0.095'f32,0'f32,1'f32)
                        else: 0'f32
          let fp=glide(floorProx)
          if grip==bothHands:
            let halfUnder=0.42'f32*spec.boundsSize[0]
            let sideWorld=unit(apply(w.placement,Direction[Local](vec3(sign,0'f32,0'f32))).rawVec3)
            let anchorWorld=baseCenter+sideWorld*halfUnder
            result.handYaw[i]= -sign*0.20'f32*strength
            let handOffset=vec3(
              sign*(0.028'f32*arc+0.024'f32*cradleWithdraw+0.032'f32*fp),
              -0.016'f32+0.025'f32*arc+0.062'f32*fp,
              -0.082'f32-0.12'f32*cradleWithdraw-0.115'f32*fp
            )
            let rotOff=apply(yaw(radians(result.handYaw[i])),Direction[Local](handOffset)).rawVec3
            wrist=anchorWorld+apply(w.placement,Direction[Local](rotOff)).rawVec3
          else:
            let handOffset=vec3(
              sign*(0.018'f32*arc),
              -0.018'f32+0.025'f32*arc+0.062'f32*fp,
              -0.082'f32-0.12'f32*cradleWithdraw-0.115'f32*fp
            )
            wrist=baseCenter+apply(w.placement,Direction[Local](handOffset)).rawVec3
        of gkFlatPinch,gkRimPinch,gkShaftPower:
          let anchorWorld=
            if grip==bothHands:
              let halfX=0.5'f32*spec.boundsSize[0]+0.004'f32
              let centerWorld=apply(pPose,localPoint(0'f32,solved.socket.localPos[1],0'f32)).rawVec3
              let sideWorld=unit(apply(w.placement,Direction[Local](vec3(sign,0'f32,0'f32))).rawVec3)
              centerWorld+sideWorld*halfX
            else:
              solved.palmPoint+(solved.approachWorld-solved.palmPoint)*(1'f32-strength)
          let handOffset=vec3(
            sign*(pad+0.045'f32*arc+0.042'f32*withdraw+0.036'f32*hover),
            0.006'f32+0.015'f32*edgeLift+0.034'f32*arc+0.030'f32*hover,
            -0.092'f32-0.212'f32*withdraw
          )
          wrist=anchorWorld+apply(w.placement,Direction[Local](handOffset)).rawVec3
    else:
      var offset=vec3(sign*(0.5*size/role.style.stageScale+pad+0.045*arc+0.024*pass+0.042*withdraw+0.036*hover),
        0.006+0.015*edgeLift+0.034*arc+0.058*pass+0.030*hover,-0.092-0.206*pass-0.212*withdraw)
      if grip.around:
        let seat=glide((u-0.62)/0.38)
        result.wrap[i]=glide(u/0.75)
        result.handScale=role.style.stageScale
        result.closure[i]=seat
        offset=wrapOffset(result.handScale,sign,seat,arc)
      elif hook:
        # Level-one HM08 wrist relative to the ceramic loop. The loop stays
        # in world metres while the palm and forearm scale with the actor.
        result.hook[i]=glide(u/0.78)
        let seat=glide((u-0.66)/0.34)
        offset=vec3(sign*(0.054/role.style.stageScale-0.01390+0.026*arc+0.001*(1-seat)),
          0.05536+0.044*arc,-0.13244-0.042*(1-seat))
      elif grip.assisted:
        offset=vec3(sign*(0.044/role.style.stageScale+0.0483+0.045*arc),
          -0.005+0.112*arc,-0.090-0.162*arc)
        result.closure[i]=0.25+0.15*strength
      if grip.vessel:
        result.handYaw[i]=if grip.around:(grip.carryYaw+twist)*result.wrap[i]
                          else:twist*(if hook:result.hook[i] else:strength)
        offset=apply(yaw(radians(result.handYaw[i])),Direction[Local](offset)).rawVec3
      wrist=point+apply(w.placement,Direction[Local](offset)).rawVec3
    var goal:ArmPose
    try:
      goal=w.solveWrist(role.build,role.style.grade,collar,wrist,i==1,0.04+0.052*arc+0.048*guard-0.032*cue.effort,
        approaching=strength<1,approachRoom=1-glide((u-0.69)/0.31))
    except ValueError as e:
      raise newException(ValueError,$a & " wrist " & $i & " at tick " & $n & ": " & e.msg)
    arm.swing+=(goal.swing-arm.swing)*strength
    arm.carry+=(goal.carry-arm.carry)*strength
    arm.flexion+=(goal.flexion-arm.flexion)*strength
    arm.outward+=(goal.outward-arm.outward)*strength
    arm.swing-=0.13*arc
    # On a side approach use less of the forward elbow arc. Drawing the
    # wrist in keeps the extended index on the near side of the rim.
    let oblique=if hook:min(abs(twist),0.82'f32) else:0'f32
    arm.swing-=0.25*oblique*arc
    arm.flexion+=(0.60-0.40*oblique)*arc
    result.reach[i]=strength
    result.wrists[i]=wrist
  result.body=w
  result.focus=apply(w.placement,Point[Local](w.lift+vec3(0,-0.07,2))).rawVec3
  # Without a director mark, look to the work before the hands arrive.
  # The first explicit mark takes priority for the rest of the reading.
  result.engagement=if glance>=0:glance else:bend
  if attend>0 and (track.looks.len==0 or n<track.looks[0].at+12500):
    let work=if through[0] or through[1]:across else:target
    result.focus=result.focus+(work-result.focus)*attend
  let toLocal=inverse(w.placement).value
  template aimAt(point:Vec3):Vec3 =
    sightLine(apply(toLocal,Point[Local](point)).rawVec3-w.lift)
  result.neckAim=aimAt(result.focus)
  for look in track.looks:
    if n<look.at:break
    let dest=if look.follow:s.propAt(look.prop,t).center else:look.point
    result.focus=result.focus+(dest-result.focus)*blendTime(n,look.at,look.at+12500)
    # Each cue starts on the eye clock. Let the neck finish the previous
    # turn during a short overlap, independently of playback order.
    let follow=blendTime(n,look.at+2880,look.at+20160)
    result.neckAim=result.neckAim+(aimAt(dest)-result.neckAim)*follow
  if not track.still:
    # A cue holds the look. Within it the eyes still travel over the face they
    # watch. With no cue they also glance away, as listeners and talkers do.
    let traits=track.acting.bodyTraits
    let sec=n.float32/48000
    let habit=gazeTiming(if track.acting.speakingAt(voiceTick):talking else:listening)
    let gap=max(0.4'f32,length(result.focus-w.placement.translationPart-vec3(0,1.5,0)))
    let look=habit.lookAt(traits.identity,sec,min(4'f32,4'f32/gap),
      glances=track.looks.len==0 and not active)
    result.alive=true
    result.wander=[look.side,look.up]
    result.lids=blinkClosure(habit.blinksPerMinute,traits.identity,sec)
    var before=vec3(0,0,1)
    for i,look in track.looks:
      if n<look.at:break
      let dest=aimAt(if look.follow:s.propAt(look.prop,t).center else:look.point)
      let turn=radToDeg(arccos(clamp(dot(before,dest),-1'f32,1'f32)))
      if variation(traits.identity,i).draw(43)<blinkShare(turn):
        result.lids=max(result.lids,lidAt(sec-look.at.float32/48000,0.21))
      before=dest
  for at in track.nods:
    if n>=at and n<at+26880:
      result.nod=blendTime(n,at,at+9600)-blendTime(n,at+11000,at+26880)

func stageLook*(pose:StagePose,role:Performer,build:TorsoBuild,t:Tick):ActingPose =
  let w=pose.body
  var local=apply(inverse(w.placement).value,Point[Local](pose.focus)).rawVec3-w.lift
  local[2]=max(0.32'f32,local[2])
  local[0]=clamp(local[0],-local[2],local[2])
  local[1]=clamp(local[1],-local[2]*0.81,local[2]*0.68)
  if pose.alive:
    local[0]+=local[2]*tan(degToRad(pose.wander[0]))
    local[1]+=local[2]*tan(degToRad(pose.wander[1]))
  let mark=Point[World](local)
  let sec=int64(t).float32/48000
  let phase=(sec+pose.blinkPhase) mod 3.68'f32
  let blink=if pose.alive:pose.lids else:ease(1.65,1.71,phase)-ease(1.74,1.86,phase)
  let p=pose.performance
  let face=p.speech.face.accent(blink,(closeL,1'f32),(closeR,1'f32))
    .accent(pose.nod,(narrowL,0.21'f32),(narrowR,0.21'f32))
  let aim=if pose.neckAim[2]>0:pose.neckAim else:sightLine(local)
  let note=shiftFocus(mark,mark,0,follow=0.61).pursue(Point[World](aim)).directLook(role,t,face,
    p.reaction,lean=p.lean,
    bank=p.bank,pitchShare=0.48,pitchOffset=p.pitch+0.096*pose.nod)
  result=w.carryStep(note.carrySpeech(p,nodShare=0.47),build)
  # Tilt from the base of the neck, not the eye centre. Keep this out
  # of the shoulder transform used for IK, and respect a high eye mark.
  let down=ease(0.16,0.76,-aim[1])
  let bow=0.29*pose.engagement*down
  # Share lateral flexion at the base of the neck. The skull partly
  # levels itself over the moving ribs. Keep the arms on their IK collar.
  let bank=clamp(0.40*w.stance.bank-0.19*w.stance.turn,-0.155'f32,0.155'f32)
  let incline=clamp(0.26*w.stance.incline,-0.04'f32,0.10'f32)
  let base=w.lift+p.posture.stance.shift+vec3(0,-0.115,0)
  result.body.head=translation[Local,Local](base)*roll(radians(bank))*
    pitch(radians(bow+incline))*translation[Local,Local](base*(-1))*result.body.head

func finishStage*[A,P,V](b:StageBuilder[A,P,V]):StagePlan[A,P,V] =
  if b.plan.cuts.len==0 or b.plan.cuts[^1].at>=b.plan.span:
    raise newException(ValueError,"Expected a nonempty edit with a final hold")
  for a in A:
    if b.plan.actors[a].role.style.stageScale<=0:raise newException(ValueError,"Uncast actor " & $a)
  for p in P:b.ledger.requireProp(p)
  result=b.plan
  for a in A:
    # A turn leading into another walk or a prompt pickup is a continuation.
    # Give the hips a landing response only when the actor has time for it.
    const settleTicks=seconds48(landingTail)
    let legs=b.plan.actors[a].paths
    for j,step in legs:
      let at=int64(step.path.arrivalTick)
      if j<legs.high and legs[j+1].start-at<settleTicks:continue
      var resting=true
      for m in b.plan.actions:
        if m.actor==a and m.kind!=travelling and m.first>=at and m.first-at<settleTicks:
          resting=false
          break
      if resting:result.actors[a].rests.add at
    result.actors[a].acting=dialoguePlan(a,b.profiles[a],b.lines,b.notes[a],
      mirror=ord(a) mod 2==1,states=b.emotions[a])

macro directScene*(actors:typedesc;props:typedesc;views:typedesc,body:untyped):untyped =
  ## The ownership pass runs in NimVM even when positions and time come
  ## from a retake. The runtime pass evaluates author expressions once.
  # An alternate take expands into two independently verified scripts.
  for j,branch in body:
    if branch.kind!=nnkIfStmt:continue
    let arms=branch.copyNimTree()
    if arms[^1].kind!=nnkElse:arms.add newTree(nnkElse,newStmtList())
    result=newTree(nnkIfExpr)
    for arm in arms:
      var script=newStmtList()
      for k,line in body:
        if k==j:
          for direction in arm[^1]:script.add direction
        else:script.add line
      let take=newCall(bindSym"directScene",actors,props,views,script)
      if arm.kind==nnkElse:result.add newTree(nnkElse,take)
      else:result.add newTree(nnkElifBranch,arm[0],take)
    return
  let b=genSym(nskVar,"stage")
  let l=genSym(nskVar,"owners")
  var checks=newStmtList()
  var actions=newStmtList()
  for stmt in body:
    if stmt.kind notin {nnkCall,nnkCommand}:error("Expected a stage direction",stmt)
    if stmt[0].kind==nnkIdent and stmt[0].strVal=="raw":
      if stmt.len==2 and stmt[1].kind==nnkStmtList:
        let rawBody=stmt[1]
        let stageId=ident("stage")
        let builderId=ident("builder")
        let rawBlock=quote do:
          block:
            template `stageId`():untyped {.used.} = `b`
            template `builderId`():untyped {.used.} = `b`
            `rawBody`
        rawBlock.copyLineInfo(stmt)
        actions.add rawBlock
        continue
      elif stmt.len==3 and stmt[1].kind==nnkIdent and stmt[2].kind==nnkStmtList:
        let aliasId=stmt[1]
        let rawBody=stmt[2]
        let rawBlock=quote do:
          block:
            template `aliasId`():untyped {.used.} = `b`
            `rawBody`
        rawBlock.copyLineInfo(stmt)
        actions.add rawBlock
        continue
      else:
        error("Expected `raw:` or `raw(builderName):` block",stmt)
    var args=newSeq[NimNode]()
    var verb=stmt[0]
    if verb.kind==nnkDotExpr:
      args.add verb[0]
      verb=verb[1]
    if verb.kind!=nnkIdent:error("Expected a direction name",verb)
    for i in 1..<stmt.len:args.add stmt[i]
    template verify(fn:untyped,indices:varargs[int]) =
      block:
        let c=newCall(bindSym(fn),l)
        for j in indices:
          if j>=args.len:error("Missing actor or prop",stmt)
          c.add args[j]
        c.copyLineInfo(stmt)
        checks.add c
    var callee:NimNode
    case verb.strVal
    of "castAt":
      verify("admit",0)
      callee=bindSym"castAt"
    of "holdsStill":
      verify("requireActor",0)
      callee=bindSym"holdsStill"
    of "setHeightFn":callee=bindSym"setHeightFn"
    of "prop","bindProp":callee=bindSym"bindProp"
    of "reading":callee=bindSym"reading"
    of "directs":
      verify("requireActor",0)
      callee=bindSym"directs"
    of "feels":
      verify("requireActor",0)
      callee=bindSym"feels"
    of "resting":
      verify("place",0)
      callee=bindSym"resting"
    of "carries":
      verify("place",1)
      verify("acquire",0,1)
      callee=bindSym"carries"
    of "takesAlong":
      verify("acquire",0,1)
      callee=bindSym"takesAlong"
    of "picksUp":
      verify("acquire",0,1)
      callee=bindSym"picksUp"
    of "setsDown":
      verify("releaseProp",0,1)
      callee=bindSym"setsDown"
    of "straightens":
      verify("acquire",0,1)
      verify("releaseProp",0,1)
      callee=bindSym"straightens"
    of "exitTo":
      verify("leave",0)
      callee=bindSym"exitTo"
    of "walkTo":
      verify("requireActor",0)
      callee=bindSym"walkTo"
    of "notices":
      verify("requireActor",0)
      verify("requireProp",1)
      callee=bindSym"notices"
    of "looksAt":
      verify("requireActor",0)
      callee=bindSym"looksAt"
    of "nods":
      verify("requireActor",0)
      callee=bindSym"nods"
    of "travelsTo":
      verify("freeProp",0)
      callee=bindSym"travelsTo"
    of "cutTo":callee=bindSym"cutTo"
    of "cutOnGrip":
      verify("requireProp",0)
      callee=bindSym"cutOnGrip"
    of "labelBeat":callee=bindSym"labelBeat"
    of "pauseFor":callee=bindSym"pauseFor"
    of "untilCue":callee=bindSym"untilCue"
    else:error("Unknown stage direction '" & verb.strVal & "'",verb)
    let call=newCall(callee,b)
    for arg in args:
      # Named tuples are constant, per-walk notes. Pass a StepResponse
      # directly to choose a reading at runtime without lifting expressions.
      if verb.strVal in ["walkTo","takesAlong"] and arg.kind==nnkExprEqExpr and
          arg[0].eqIdent("response") and arg[1].kind==nnkTupleConstr:
        let direction=newCall(bindSym"stepResponse")
        for pair in arg[1]:
          if pair.kind!=nnkExprColonExpr:error("Expected named step response fields",pair)
          direction.add newTree(nnkExprEqExpr,pair[0],pair[1])
        direction.copyLineInfo(arg)
        let checked=quote do:
          block:
            const note=`direction`
            note
        checked.copyLineInfo(arg)
        call.add newTree(nnkExprEqExpr,arg[0],checked)
      else:call.add arg
    call.copyLineInfo(stmt)
    actions.add call
  result=quote do:
    block:
      static:
        var `l`:Ownership[`actors`,`props`]
        `checks`
      var `b`:StageBuilder[`actors`,`props`,`views`]
      `actions`
      finishStage(`b`)

proc loopHand(amount:float32):HandModel =
  # Index hooks the loop, thumb rests above it. Other fingers fold below.
  var p=defaultHumanHandPose()
  let c=amount
  p.thumbMeta=joint(10-22*c,11-20*c,7-12*c)
  p.thumbProx=joint(5-4*c)
  p.thumbDist=joint(8-2*c)
  p.indexProx=joint(5-c,-7,-5)
  p.indexMid=joint(21-15*c)
  p.indexDist=joint(12-10*c)
  p.middleProx=joint(5+43*c,0,4)
  p.middleMid=joint(22+54*c)
  p.middleDist=joint(12+26*c)
  p.ringProx=joint(6+47*c,5,4)
  p.ringMid=joint(25+53*c)
  p.ringDist=joint(13+13*c)
  p.pinkyProx=joint(10+42*c,9,-6)
  p.pinkyMid=joint(25+52*c)
  p.pinkyDist=joint(13+11*c)
  castHand(p,1)

# Rest and spread are direction. The closed pose and socket were fitted
# against the ceramic body with examples/office/fit_wrap.py.
const
  wrapRest:BarrelAngles=[10'f32,10,7,6,8, 5,16,9, 5,15,10, 4,19,11, 7,20,11]
  wrapSpread:BarrelAngles=[49'f32,-8,-21.2,43,0.03, 5,16,9, 5,15,10, 4,19,11, 7,20,11]
  wrapClosed:BarrelAngles=[52.17'f32,0.26,-21.20,59.82,0.03, 27.29,24.45,14.56,
    31.60,19.61,21.01, 15.20,27.18,16.58, -1.38,18.10,10.54]
  ceramicWrap=gripPhrase(barrelPose(wrapRest),barrelPose(wrapSpread),barrelPose(wrapClosed))

proc wrappedHand(pose:StagePose,i:int,orient:Pose):HandModel =
  let seat=pose.closure[i]
  result=castHand(ceramicWrap.gripAt(pose.wrap[i],seat),1)
  if seat<=0:return
  # Resolve the small pad compression against the tapered stoneware in the
  # mug frame. Keep nails, UVs and the rig's original skin topology.
  let scale=pose.handScale
  let side=2*i.float32-1
  let seatPoint=wrapOffset(scale,side,seat,0)*scale
  let frame=translation[Local,Local](seatPoint)*stretch(scale,scale,scale)*orient
  let undo=inverse(frame).value
  result.flesh=result.flesh.deform(proc(v:Point[Local],u,w:float32):Point[Local] =
    let q=apply(frame,v).rawVec3
    let radius=if q[1] < -0.041:0.036+0.50*(q[1]+0.055)
               elif q[1] < -0.003:0.043+(q[1]+0.041)/38
               else:0.044-(q[1]+0.003)*2/43
    let r=sqrt(q[0]*q[0]+q[2]*q[2])
    if q[1] notin -0.055'f32..0.041'f32 or r>=radius+0.00007:return v
    if r<radius-0.004:raise newException(ValueError,"Mug outside fitted palm range")
    let k=(radius+0.00007)/r
    apply(undo,localPoint(q[0]*k,q[1],q[2]*k)))

proc stagePalm*(pose:StagePose,hands:HandAnchors,i:int):tuple[mount:Pose,hand:HandModel] =
  ## The exact actor-local mesh and mount shared by clearance checks and film.
  let r=pose.reach[i]
  let sign=2*i.float32-1
  let follow=pose.body.wristWeight*(1-r)
  let axis=pose.body.swingingAxis(hands.axis[i],i,follow)
  let cradle=clamp(pose.cradle[i],0'f32,1'f32)
  let hook=pose.hook[i]
  let wrap=pose.wrap[i]
  let rot=if cradle>0.01'f32:
      let yawSpin= -sign*(1.5708'f32+1.5708'f32*cradle)
      pitch(radians(arctan2(axis[2],axis[1])*(1-r)+1.5708*r))*
        roll(radians(-arcsin(axis[0])*(1-r)))*yaw(radians(yawSpin))*stretch(sign,1,1)
    else:
      pitch(radians(arctan2(axis[2],axis[1])*(1-r)+1.5708*r))*
        roll(radians(-arcsin(axis[0])*(1-r)))*yaw(radians(-sign*1.5708))*stretch(sign,1,1)
  let tilt=if cradle>0.01'f32:
      pitch(radians(0.53616*hook+0.04489*wrap-0.22'f32*cradle))*
        roll(radians(sign*(0.11737*hook-0.12216*wrap)))
    else:
      pitch(radians(0.53616*hook+0.04489*wrap))*roll(radians(sign*(0.11737*hook-0.12216*wrap)))
  let orient=tilt*rot*moveBy(0,0.022,0)
  result.mount=translation[Local,Local](hands.wrist[i])*yaw(radians(pose.handYaw[i]+sign*0.25598*hook))*orient
  let curl=clamp(pose.closure[i]+pose.idleCurl[i],0'f32,1'f32)
  result.hand=if wrap>0:wrappedHand(pose,i,orient)
              elif hook>0:loopHand(hook)
              elif cradle>0.01'f32:
                castHand(blendHandPose(roundPose(curl),plateCradleHandPose(curl),cradle),1)
              elif follow>0 and r==0:
                castHand(pose.body.trailingDigits(roundPose(curl),i,follow),1)
              else:ballGrip(curl,levels=1)
  tuckWrist(result.hand.flesh)

proc stageHands*(art:var Sculpture,site:Mount,pose:StagePose,hands:HandAnchors,skin:Finish,occupied= -1) =
  for i in 0..1:
    if i==occupied:continue
    let (mount,hand)=pose.stagePalm(hands,i)
    art.addHand(site.child("palm" & $i,mount),hand,skin)
