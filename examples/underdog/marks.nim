## What the small one does to the road while the solver does not have it: a skid on its
## claws, a run, a slide under his fist, the claws that swing it round, another run, a roll
## over its own shoulders, the leg it takes off, and the slide it opens up in at the end.
## Film and sound both read this.
import std/[math,sequtils,strutils]
import sculpt/[compose,brawl,roadwreck,wreckage,motorist]
import ./takes

const stride=tread(0.62,0.12,heave=0.4,hop=0.3,chunks=26,throwing=4)
proc claw(m:Bout,s:RigSide):proc(t:float32):Vec3 =
  result=proc(t:float32):Vec3=m.pose(true,t).foot[s].point(m.crew.gt.bones.ankle[s])
func skids*(m:Bout):array[3,tuple[start,stop,depth:float32]] =
  ## On its claws. The first time it opens, round behind him, and the last time it opens.
  [(brakeAt+0.55'f32,halt-0.03'f32,0.11'f32),(claws+0.42'f32,round-0.12'f32,0.09'f32),(m.clear+0.5'f32,m.still-0.04'f32,0.07'f32)]
proc strides*(m:Bout,w:Tread):seq[RoadLoad] =
  for l in m.duck.footfalls(w):
    if l.start>dash+0.1 and l.start<dive+0.1:result.add l
  for l in m.sprinter.footfalls(w):
    if l.start>round+0.1 and l.start<m.spring+0.05:result.add l
proc marks*(m:Bout,hits:var seq[Flash],loads:var seq[RoadLoad]) =
  # The solver's block slides on after the machine has stood up out of it. That never happened.
  let last=m.cuts[^1]
  proc ghost(t:float32,x,z:float32):bool =
    if t<m.clear:return false
    let q=last.take.bodyAt(racerId,min(t-last.start,last.take.seconds)).translationPart
    hypot(q[0]-x,q[2]-z)<3.4
  hits.keepItIf(it.t<m.clear or racerId notin [it.a,it.b])
  loads.keepItIf(not ghost(it.start,it.at[0],it.at[1]))
  for s in RigSide:
    for k in m.skids:
      loads.add skidded(m.claw(s),k.start,k.stop,depth=k.depth,pieces=6)
      hits.add scraped(m.claw(s),k.start,k.stop,"gt.claw")
  # Down on its hip under his fist.
  proc hip(t:float32):Vec3 =
    result=m.pose(true,t).pelvis.point(m.crew.gt.bones.waist)
    result[1]=0.05
  hits.add scraped(hip,hips-0.04'f32,claws+0.1'f32,"gt.body")
  # Two fists with forty tonnes behind them. The solver only sinks the knuckles.
  for f in m.cuts[0].take.gouged:
    if f.start>slam and f.start<slam+0.5 and f.radius<0.6 and f.depth>0.12:
      loads.add stamp(f.at[0],f.at[1],f.start,1.55,0.30,heave=0.13,hop=0.7,chunks=70,throwing=7)
  when busy:
    # It has the van by the roof. Its claws plough round after it, steel squeals under its
    # hands, and the last of it is the shove that sends the van off.
    let (caught,gone)=(m.catches,m.swing.letGo)
    for s in RigSide:
      loads.add skidded(m.claw(s),caught+0.10'f32,gone+0.15'f32,depth=0.12,pieces=9)
      hits.add scraped(m.claw(s),caught+0.02'f32,gone+0.25'f32,"gt.claw",energy=3.4e4)
      for (t,energy) in [(caught,2.6e5'f32),(caught+0.07'f32,9.0e4'f32),(gone,1.5e5'f32)]:
        hits.add Flash(t:t,at:m.palmAt(s,t),normal:vec3(0,0.8,-0.6),slip:(m.centre(true,t+0.02)-m.centre(true,t-0.02))*12.5'f32,energy:energy,speed:11,a:"gt.fore",b:"van")
      var t=caught+0.14'f32
      while t<gone-0.05: # As hard as it is pulling.
        hits.add Flash(t:t,at:m.palmAt(s,t),normal:vec3(0,0.8,-0.6),slip:(m.centre(true,t+0.02)-m.centre(true,t-0.02))*7.5'f32,energy:9.0e3'f32+min(3.0e4'f32,m.swing.pull(t)*0.6'f32),speed:6,a:"gt.fore",b:"van")
        t+=0.075
  # Every corner it rolls over comes down with all of its weight.
  for q in m.roll.slaps:
    let hard=min(1.2'f32,q.speed/4)
    loads.add stamp(q.at[0],q.at[2],q.t,1.1,0.10+0.09*hard,heave=0.06,hop=0.4,chunks=int(26*hard),throwing=3+2*hard)
    hits.add Flash(t:q.t,at:q.at+vec3(0,0.05,0),normal:vec3(0,1,0),slip:(when busy:(m.centre(true,q.t+0.02)-m.centre(true,q.t-0.02))*12.5'f32 else:m.roll.velocity*2),
      energy:tonnes[1]*q.speed*q.speed*0.25'f32,speed:q.speed,a:"gt.body",b:"ground")
  # It lands on four tyres, not on its edges: the road cracks and does not cave in.
  for q in m.dives.slaps:
    loads.add stamp(q.at[0],q.at[2],q.t,1.2,0.05,heave=0.04,hop=0.4,chunks=22,throwing=4)
    hits.add Flash(t:q.t,at:q.at+vec3(0,0.05,0),normal:vec3(0,1,0),slip:m.dives.velocity,energy:tonnes[1]*q.speed*q.speed*0.12'f32,speed:q.speed,a:"gt.body",b:"ground")
  # A knee tearing out of its socket.
  if m.torn<m.past(m.cuts.high):
    let knee=m.pose(false,m.torn).thigh[starboard].point(m.crew.bw.bones.knee[starboard])
    for k in 0..2:
      hits.add Flash(t:m.torn+0.03'f32*k.float32,at:knee,normal:vec3(0,0.5,0.86),slip:m.out2*0.8'f32,
        energy:[9.0e5'f32,3.0e5,1.6e5][k],speed:14,a:m.crew.bw.id(thighR),b:racerId)
  loads.add m.strides(stride)
  # A car nobody has touched does not grind on the road, however the solver fidgets with it,
  # and nor does one that is still on its wheels: the solver's block has none.
  proc fidget(f:Flash):bool =
    for q in m.street.cars:
      if q.name notin [f.a,f.b]:continue
      if q.standing(f.t):return true
      let under=f.a=="ground" or f.b=="ground" or f.a.startsWith("pavement") or f.b.startsWith("pavement")
      if under and m.carAt(q,f.t).aim(vec3(0,1,0))[1]>0.9:return true
  hits.keepItIf(not it.fidget)
  # The crashes he causes, in takes of their own. Two cars in one crash share its take, and
  # what the van is hit by there is a stand-in, whose own landing the fight already has.
  var told:seq[float32]
  for q in m.street.cars:
    for w in q.wrecks:
      if w.start in told:continue
      told.add w.start
      for f in w.take.flashes:
        if w.start+f.t>=w.past or (racerId in [f.a,f.b] and "ground" in [f.a,f.b]):continue
        var own=f
        own.t+=w.start
        if not own.fidget:hits.add own
  # The cab comes down hard enough to crack the road, and ploughs it while it still has its speed.
  when busy:
    for f in hits:
      if f.a=="cab" and f.b=="ground" and f.speed>8:
        loads.add stamp(f.at[0],f.at[2],f.t,1.3,0.08,heave=0.05,hop=0.5,chunks=34,throwing=5)
        break
