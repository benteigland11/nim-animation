## The words this film needed. They move to the engine when a second film wants them.
import std/math
import sculpt/[compose,words]
import ./stage
export stage,words

# ---- Places ------------------------------------------------------------------
proc head*(who:Player):Spot {.word:"face helmet jaw skull chin".} =
  ## The middle of the face.
  Spot(who:who,limb:headBody,at:who.build.hulls[headBody].centre+vec3(0,0,who.build.hulls[headBody].size[2]*0.3))
proc chest*(who:Player):Spot {.word:"body ribs grille torso heart stomach gut".} =
  ## The front of the chest.
  Spot(who:who,limb:chestBody,at:who.build.hulls[chestBody].centre+vec3(0,0.2,0.8))
proc knee*(who:Player):Spot {.word:"leg shin thigh".} =
  ## The front of the leading knee.
  Spot(who:who,limb:shinL,at:who.build.bones.knee[port]+vec3(0,0,0.5))

# ---- Feelings ----------------------------------------------------------------
values:
  const
    dread* = Mood(light:0.62,haze:1.9,warmth:0.8,low:0.55,shake:0.6)
    fury* = Mood(light:1.05,haze:1.3,warmth:1.35,low:0.8,shake:2.2)
    triumph* = Mood(light:1.45,haze:0.6,warmth:1.2,low:0.7,shake:0.5)
proc mood*(f:Fight,feeling:Mood) {.word:"feeling tone atmosphere light emotion scary sad".} =
  ## How it should feel: dread, fury or triumph, or two added together. Sets the
  ## light, the air, how low the camera sits and how much it shakes.
  f.mood=feeling

# ---- Doing things ------------------------------------------------------------
proc faces*(f:Fight,who:Player,whom:Player,apart=8'f32) {.word:"stand stare square confront opposite start begin wait".} =
  ## Where they start: standing off, this many metres between them.
  if f.now>0.4:raise newException(ValueError,"`faces` opens a scene. Say it first")
  let z=if who==f.players[0]: -apart/2 else:apart/2
  for (p,at) in [(who,z),(whom,-z)]:
    let way=vec3(0,0,(if at<0:1'f32 else: -1'f32))
    p.motion=p.stance(vec3(0,0,at),way).wants
  f.now+=0.5

proc walkTo(g:var Fighter,p:Player,a,b,way:Vec3,start,step:float32,n:int) =
  ## Alternate boots, each set down ahead of the hips and left there until they pass.
  let side=way.rightOf
  let wide=abs(p.build.bones.ankle[starboard][0])+0.3'f32
  for i in 0..<n:
    let s=if i mod 2==0:port else:starboard
    let u=(i.float32+1)/n.float32
    let last=i>=n-2
    let ahead=if last:(if s==port:0.55'f32 else: -0.55'f32) else:0.3'f32
    let q=a+(b-a)*u+side*(s.outward*wide)+way*ahead
    g.pace(s,start+step*(i.float32+1),q[0],q[2],way.yawOf,step*0.82,0.32)

proc charges*(f:Fight,who:Player,whom:Player,gap=5'f32,speed=5.5'f32) {.word:"run rush close approach advance attack sprint lunge toward".} =
  ## Run at somebody, metres a second, and pull up this far away.
  let r=f.sofar
  let (a,b)=(r.spotOf(who,f.now),r.spotOf(whom,f.now))
  let way=unit(b-a)
  let far=length(b-a)-gap
  if far<0.6:return # Already there.
  let n=max(2,int(round(far/(who.build.height*0.27'f32))))
  let step=max(0.075'f32*sqrt(who.build.height)*1.5'f32,far/n.float32/speed)
  let stop=a+way*far
  let past=f.now+step*n.float32
  var g=who.stance(a,way,-0.5)
  g.travel(mark(f.now,a[0],-0.35,a[2],rest),mark(f.now+step*0.6,(a+way*0.35)[0],-0.42,(a+way*0.35)[2]),mark(past-step*0.5,(stop-way*0.55)[0],-0.45,(stop-way*0.55)[2]),mark(past+0.15,stop[0],-0.5,stop[2],rest))
  g.turn=line(mark(f.now,4,way.yawOf,0,rest),mark(f.now+0.3,9,way.yawOf,0),mark(past+0.1,2,way.yawOf,0,rest))
  g.walkTo(who,a,stop,way,f.now,step,n)
  let r3=who.build.arm/3
  for s in RigSide:
    var swing= @[mark(f.now,0.1*r3,-0.75*r3,1.75*r3,rest)]
    for i in 0..<n:
      let k=if (i mod 2==0)==(s==port): -1'f32 else:1'f32
      swing.add mark(f.now+step*(i.float32+0.6),0.15*r3,-1.0*r3,(0.7+0.8*k)*r3)
    swing.add mark(past+0.2,0.1*r3,-0.6*r3,1.6*r3,rest)
    g.guard[s]=line(swing)
  who.motion=who.motion.then(g.wants,f.now,0.18)
  f.now=past+0.1

type Throw=tuple[closer,bend,wait:float32] ## One way to throw it: metres nearer, degrees further over, a breath first.
proc blow(f:Fight,who:Player,spot:Spot,hard:float32,aimedAtAir:bool,how:Throw=(0'f32,0'f32,0'f32)) =
  f.now+=how.wait
  let r=f.sofar
  let b=who.build
  var at=spot
  if at.limb in {shinL,shinR}: # Whichever knee he left in front.
    let here=r.spotOf(who,f.now)
    var twin=at
    twin.limb=if at.limb==shinL:shinR else:shinL
    twin.at[0]= -at.at[0]
    if length(r.place(twin,f.now)-here)<length(r.place(at,f.now)-here):at=twin
  let (here,goal)=(r.spotOf(who,f.now),r.place(at,f.now))
  let way=unit(flatly(goal-here))
  # Stand where this arm just reaches, leaning in.
  let rise=goal[1]-(b.bones.shoulder[who.fist][1]-0.5'f32)
  let reach=sqrt(max(0.6'f32,pow(0.93'f32*b.arm,2)-rise*rise))+b.height*0.10'f32
  let low=if not aimedAtAir and goal[1]<b.bones.waist[1]*0.9'f32:min(1.3'f32,b.height*0.17'f32) else:0'f32
  let far=length(flatly(goal-here))-reach+low*0.4'f32+how.closer
  let n=if far>0.35:clamp(int(ceil(far/2.2)),1,3) else:0
  let load=0.20'f32+0.022'f32*b.height*(0.7'f32+0.3'f32*hard) # Big arms take longer.
  let hit=f.now+max(load,0.30'f32*n.float32+0.12)+0.12
  let set=here+way*(if n>0:far else:clamp(far,-0.6'f32,0.35'f32))
  let past=set+way*(0.35'f32+0.12'f32*hard)
  let back=set-way*(0.16'f32*b.height)
  let (s,k)=(who.fist,who.fist.outward)
  var g=who.stance(here,way)
  g.travel(mark(f.now,here[0],-0.35,here[2],rest),mark(hit-0.16,(set-way*0.25)[0],-0.45-low*0.7,(set-way*0.25)[2]),
    mark(hit+0.05,past[0],-0.3-low,past[2],rest),mark(hit+0.85,back[0],-0.35,back[2],rest))
  if n>0:g.walkTo(who,here,set,way,f.now,0.28,n)
  # Off him again, on to its own two feet, before he goes down.
  let wide=abs(b.bones.ankle[starboard][0])+0.35'f32
  for (side,when0,ahead) in [(s.other,hit+0.42'f32,0.45'f32),(s,hit+0.78'f32,-0.45'f32)]:
    let q=back+way.rightOf*(side.outward*wide)+way*ahead
    g.pace(side,when0,q[0],q[2],way.yawOf,0.27,0.25)
  g.chest=line(mark(f.now,8,0,0,rest),mark(hit-0.17,4,38*k,0,rest),mark(hit+0.05,14+low*22+how.bend,-34*k,0,rest),mark(hit+0.75,8,0,0,rest))
  let q=b.arm/3
  g.guard[s]=line(mark(f.now,0.1*q,-0.75*q,1.75*q,rest),mark(hit-0.17,0.75*q,-0.35*q,-0.5*q,rest),mark(hit+0.02,-0.2*q,0.1*q-low*0.5,2.6*q,rest),mark(hit+0.7,0.1*q,-0.75*q,1.75*q,rest))
  who.motion=who.motion.then(g.wants,f.now,0.16)
  let fist=s
  let miss=goal+way*1.0'f32
  f.moves.add proc(p:var FightPlan) =
    let (body,mark)=if aimedAtAir:("",miss) else:(at.who.build.id(at.limb),at.at)
    p.punch(b,fist,hit-0.17-low*0.05'f32,hit+(if aimedAtAir:0.12'f32 else:0.05'f32+low*0.1'f32),body,mark,15+5*hard,b.mass*(38+14*hard))
  if not aimedAtAir:
    at.who.feels [tone(hit-0.03,1,1),tone(hit+0.03,max(0.2'f32,0.9-0.3*hard),0.5),tone(hit+0.9,0.95,0.95)]
  f.beats[^1].hit=hit
  f.beats[^1].by=who
  f.beats[^1].on=at
  f.beats[^1].hard=hard
  f.beats[^1].air=aimedAtAir
  who.fist=who.fist.other
  f.now=hit+0.32

proc strikes*(f:Fight,who:Player,at:Spot,hard=1'f32) {.word:"hit punch jab hammer smash knock pound uppercut clobber attack".} =
  ## Step into reach and drive a fist through a place on somebody. Hard is 0.5 for a
  ## jab, 1 for a punch, 2 for one meant to end it. Fists alternate. Tries a few ways
  ## of throwing it in the simulation and keeps the one that lands best.
  let before=f.mark
  var best:tuple[worth:float32,how:Throw]=(-1'f32,(0'f32,0'f32,0'f32))
  for how in [(0'f32,0'f32,0'f32),(0.9'f32,0'f32,0'f32),(0'f32,0'f32,0.4'f32),(1.5'f32,0'f32,0'f32),(0.9'f32,14'f32,0.4'f32),(2.1'f32,0'f32,0'f32),(1.5'f32,-12'f32,0.4'f32),(-0.4'f32,0'f32,0.2'f32)]:
    f.blow(who,at,hard,false,how)
    let l=f.sofar(0.1).landed(f.beats[^1])
    let worth=l.joules*(if l.true0:1'f32 else:0.2'f32) # The part we were told, or it hardly counts.
    if worth>best.worth:best=(worth,how)
    f.back(before)
    if worth>=f.beats[^1].enough(at,hard):break
  f.blow(who,at,hard,false,best.how)

proc shoves*(f:Fight,who:Player,whom:Player,hard=1'f32) {.word:"push throw fling away back off repel heave bat".} =
  ## Both hands on the chest and straighten the arms. The other goes staggering back,
  ## about three metres for 1, six for 2, and stays up.
  let r=f.sofar
  let b=who.build
  let (here,there)=(r.spotOf(who,f.now),r.spotOf(whom,f.now))
  let way=unit(there-here)
  let goal=r.place(whom.chest,f.now)
  # Stand where bent arms just touch, so there is something left to straighten.
  let rise=goal[1]-(b.bones.shoulder[port][1]-0.5'f32)
  let reach=sqrt(max(0.6'f32,pow(0.8'f32*b.arm,2)-rise*rise))+b.height*0.08'f32
  let far=length(flatly(goal-here))-reach
  let n=if far>0.35:clamp(int(ceil(far/2.2)),1,3) else:0
  let hit=f.now+max(0.24'f32+0.024'f32*b.height,0.30'f32*n.float32+0.12)+0.12
  let set=here+way*(if n>0:far else:clamp(far,-0.8'f32,0.35'f32))
  let past=set+way*(0.5'f32+0.25'f32*hard)
  var g=who.stance(here,way)
  g.travel(mark(f.now,here[0],-0.35,here[2],rest),mark(hit-0.14,(set-way*0.3)[0],-0.6,(set-way*0.3)[2]),
    mark(hit+0.18,past[0],-0.35,past[2],rest),mark(hit+1.0,past[0],-0.3,past[2],rest))
  if n>0:g.walkTo(who,here,set,way,f.now,0.28,n)
  # Feet back under him, or he fights the rest of it doing the splits.
  let wide=abs(b.bones.ankle[starboard][0])+0.35'f32
  for (s,at,ahead) in [(port,hit+0.35'f32,0.45'f32),(starboard,hit+0.75'f32,-0.45'f32)]:
    let q=past+way.rightOf*(s.outward*wide)+way*ahead
    g.pace(s,at,q[0],q[2],way.yawOf,0.3,0.25)
  g.chest=line(mark(f.now,8,0,0,rest),mark(hit-0.16,2,0,0,rest),mark(hit+0.15,26,0,0,rest),mark(hit+0.9,8,0,0,rest))
  let q=b.arm/3
  for s in RigSide:
    g.guard[s]=line(mark(f.now,0.1*q,-0.75*q,1.75*q,rest),mark(hit-0.16,0.05*q,-0.45*q,0.8*q,rest),mark(hit+0.15,-0.05*q,-0.2*q,2.7*q,rest),mark(hit+0.8,0.1*q,-0.75*q,1.75*q,rest))
  who.motion=who.motion.then(g.wants,f.now,0.16)
  # The other one's boots go looking for the road behind it.
  let back=way*(-1)
  let land=there+way*(3'f32*hard)
  let steps=max(2,int(round(1.5'f32+hard*1.5'f32)))
  let over=0.26'f32*steps.float32
  var e=whom.stance(there,back)
  e.travel(mark(hit,there[0],-0.35,there[2],rest),mark(hit+over,land[0],-0.6,land[2],rest),mark(hit+over+0.5,land[0],-0.35,land[2],rest))
  e.walkTo(whom,there,land,back,hit+0.02,0.26,steps)
  e.chest=line(mark(hit,8,0,0,rest),mark(hit+0.2,-14,0,0,rest),mark(hit+over,16,0,0,rest),mark(hit+over+0.5,8,0,0,rest))
  whom.motion=whom.motion.then(e.wants,hit,0.12)
  whom.feels [tone(hit-0.03,1,1),tone(hit+0.05,0.75,0.8),tone(hit+over+0.3,1,1)]
  let (id,mid)=(whom.build.id(chestBody),whom.chest.at)
  f.moves.add proc(p:var FightPlan) =
    for s in RigSide:
      p.punch(b,s,hit-0.16,hit+0.18,id,mid+vec3(-0.45'f32*s.outward,0,0),9+3*hard,b.mass*(30+14*hard))
    p.thrust(whom.build,hit,hit+0.25,way*(0.8'f32*hard)) # Arms alone only lean on it.
  f.beats[^1].hit=hit
  f.beats[^1].by=who
  f.beats[^1].on=whom.chest
  f.beats[^1].hard=hard
  f.now=hit+over+0.7

proc swings*(f:Fight,who:Player,at:Spot,hard=1.4'f32) {.word:"haymaker miss swipe flail throw overcommit".} =
  ## Commit to where that place is now. If it has moved by then, he misses.
  f.blow(who,at,hard,true)

proc slips*(f:Fight,who:Player,deep=1'f32) {.word:"dodge duck evade avoid weave bob under dip sidestep".} =
  ## Get out from under the blow that is on its way. Timed by that blow.
  var i=f.beats.high-1
  while i>=0 and (f.beats[i].hit<0 or f.beats[i].by==who):dec i
  if i<0:raise newException(ValueError,"Nobody has swung at " & who.name & " yet")
  let hit=f.beats[i].hit
  let start=max(f.beats[i].start,hit-0.42)
  let r=f.sofar
  let (at,way)=(r.spotOf(who,start),r.wayOf(who,start))
  let h=who.build.height
  let was=who.motion
  # Down and away from the fist, as little as gets clear of it.
  for more in [1'f32,1.35,1.7,2.1]:
    let d=deep*more
    let off=way.rightOf*(f.beats[i].by.fist.outward*0.13'f32*h*d)
    let sink=min(0.42'f32,0.23'f32*d)*h
    var g=who.stance(at,way,width=0.6)
    g.travel(mark(start,at[0],-0.4,at[2],rest),mark(hit-0.04,(at+off)[0],-sink,(at+off)[2],rest),mark(hit+0.12,(at+off)[0],-sink,(at+off)[2],rest),mark(hit+0.5,(at+off*0.6)[0],-0.4,(at+off*0.6)[2],rest))
    g.chest=line(mark(start,8,0,0,rest),mark(hit-0.04,min(48'f32,34*d),0,0,rest),mark(hit+0.12,min(48'f32,34*d),0,0,rest),mark(hit+0.5,8,0,0,rest))
    who.motion=was.then(g.wants,start,0.14)
    f.now=max(f.now,hit+0.3)
    if f.sofar(0.1).landed(f.beats[i]).joules<=0:break

proc falls*(f:Fight,who:Player,push=1'f32) {.word:"collapse drop topple crumple faint die down lose".} =
  ## The strength goes out of the legs and the road gets the rest. Lasts as long as
  ## the weight takes to come down.
  let t=f.now-0.18
  let r=f.sofar
  let away=unit(r.spotOf(who,t)-r.spotOf(f.foe(who),t))
  who.feels [tone(t,0.7,0.5),tone(t+0.25,0.12,0),tone(t+0.8,0.03,0)]
  f.moves.add proc(p:var FightPlan)=p.thrust(who.build,t,t+0.35,away*(1.7'f32*push))
  # Whoever is left gets back on its feet, a step clear, and looks at him.
  let left=f.foe(who)
  let (a,way)=(r.spotOf(left,t),unit(r.spotOf(who,t)-r.spotOf(left,t)))
  let b=a-way*(0.22'f32*left.build.height)
  var g=left.stance(b,way,-0.25)
  g.travel(mark(t+0.1,a[0],-0.4,a[2],rest),mark(t+1.1,b[0],-0.25,b[2],rest),mark(t+2.4,b[0],-0.08,b[2],rest))
  let wide=abs(left.build.bones.ankle[starboard][0])+0.35'f32
  for (s,at,ahead) in [(port,t+0.5'f32,0.4'f32),(starboard,t+0.95'f32,-0.4'f32)]:
    let q=b+way.rightOf*(s.outward*wide)+way*ahead
    g.pace(s,at,q[0],q[2],way.yawOf,0.34,0.3)
  g.head=line(mark(t,-6,0,0,rest),mark(t+2.2,16,0,0,rest))
  left.motion=left.motion.then(g.wants,t+0.1,0.35)
  left.feels(tone(t,1,1))
  let whole=f.sofar(4.5)
  var done=f.now+0.5
  while done<f.now+4.3 and (whole.centreAt(who.build,done)[1]>who.build.height*0.27 or length(whole.speedAt(who.build,done))>0.5) and not (done>f.now+1.1 and length(whole.speedAt(who.build,done))<0.2):done+=0.05
  f.now=done+0.25

proc holds*(f:Fight,seconds=1'f32) {.word:"pause wait beat rest silence breathe linger still".} =
  ## Nobody does anything. Let it sink in.
  f.now+=seconds

# ---- Camera --------------------------------------------------------------------
proc between(f:Fight,t,share,late:float32):Vec3 =
  ## Between the two, smoothed like a heavy head.
  var w=0'f32
  for i in 0..6:
    let k=exp(-0.3'f32*(i.float32-2)*(i.float32-2))
    let s=t-late*(i.float32-2)
    result=result+(f.centre(false,s)*(1-share)+f.centre(true,s)*share)*k
    w+=k
  result=result*(1/w)

proc watches*(f:Fight,camera:Operator,near=11'f32,height=1.1'f32,lean=0.5'f32,mm=30'f32) {.word:"follow wide show see frame side view look track".} =
  ## Side on, travelling with the pair. Lean is 0 for breakwater's side, 1 for the GT's.
  f.shoot proc(f:Fight,t,first,past:float32):fightcam.View =
    let m=f.between(t,lean,0.05)
    (vec3(m[0]+near,max(0.3'f32,height*f.mood.low),m[2]),m+vec3(0,0.5,0),mm)

proc circles*(f:Fight,camera:Operator,whom:Player,near=9'f32,height=0.9'f32,start=60'f32,sweep=50'f32,mm=28'f32) {.word:"orbit around arc turn spin low angle rotate".} =
  ## Walk round somebody while it happens. Degrees from in front of the GT's side of the road.
  let gt=whom.gt
  f.shoot proc(f:Fight,t,first,past:float32):fightcam.View =
    let m=f.between(t,(if gt:0.8'f32 else:0.2'f32),0.05)
    let u=clamp((t-first)/max(0.1'f32,past-first),0'f32,1'f32)
    let e=m.around(near,0,start+sweep*u*u*(3-2*u))
    (vec3(e[0],max(0.3'f32,height*f.mood.low),e[2]),m+vec3(0,0.6,0),mm)
