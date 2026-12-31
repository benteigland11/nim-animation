## Draws the busy avenue: every car in `m.street` as a real one. What it is doing comes from
## its drive, and what has been done to it from the takes it was hit in.
import std/[math,strutils]
import sculpt/[compose,forms,brawl,ragdoll,wreckage,roadwreck,motorist,citycar]
import ./[takes,sequence,coverage]

type
  Lost=tuple[t:float32,name:string,at:Vec3]     ## A window, and where in the car it was.
  Bill=object                                   ## What the fight has cost one driver.
    dents:seq[Dent]
    lost:seq[Lost]
    nose,back:float32                           ## When its bonnet and its boot sprang.
    fell:float32                                ## When it came down on the road, which shuts any door.
    bodywork:Bodywork
  Gridlock* = object
    models:array[Body,array[2,array[3,CityCar]]] ## Fine and coarse, with three plates.
    bills:seq[Bill]
    cuts:seq[tuple[start:float32,view:FightView]]

const never=1e6'f32
# Who gets out and runs, by which door, and when.
const flee=[("cab","door.0",6.15'f32,0.95'f32),("carrier","door.0",15.55,0.9),("carrier","door.1",15.8,0.75),
  ("waiting.0","door.0",5.2,0.8),("waiting.1","door.1",7.6,0.7),("waiting.3","door.1",9.4,0.8)]

func bodywork(r,g,b,metal:float32):Finish=enamel(vec3(r,g,b),metal,0.38,coat=1,coatRoughness=0.045)
let coats=[bodywork(0.70,0.69,0.66,0),bodywork(0.36,0.38,0.40,0.55),bodywork(0.020,0.032,0.055,0.35),bodywork(0.045,0.046,0.048,0.4),bodywork(0.17,0.012,0.012,0.3)]
let yellow=bodywork(0.72,0.33,0.012,0)
let crumbs=enamel(vec3(0.55,0.62,0.64),0.2,0.08)

proc newGridlock*(m:Bout):Gridlock =
  for b in Body:
    for coarse in [false,true]:
      for n,plate in ["4R7 X209","K83 1046","T52 9A7"]:result.models[b][ord(coarse)][n]=cityCar(b,plate,coarse)
  for r in timeline.shotRanges:result.cuts.add (timeline.sourceSeconds(timeline.actionTick(r.first.frame)),r.angle)
  for q in m.street.cars:
    var bill=Bill(nose:never,back:never,fell:never,bodywork:Bodywork())
    let (who,raise0)=(q.name,vec3(0,q.body.seat,0)) # The solver counts from the middle of its block.
    proc owe(take:RagdollTake,start,since,past,light,give:float32) =
      for d in take.dents(who,light=light,give=give,road=0.026):
        let t=start+d.first
        if t<since or t>=past or length(d.push)<0.025:continue
        bill.dents.add Dent(first:t,last:start+d.last,at:d.at+raise0,push:d.push,radius:d.radius)
      for f in take.flashes:
        let t=start+f.t
        if f.a==who and f.b=="ground" and f.speed>6 and t>=since and t<past:bill.fell=min(bill.fell,t)
    for i,c in m.cuts:
      if c.take.has(q.name):owe(c.take,c.start,c.start,m.past(i),2500,0.035)
    for w in q.wrecks:owe(w.take,w.start,w.start,w.past,100,0.050)
    if who=="van": # Eighteen tonnes hung off the back edge of its roof, and then shoved it.
      let size=q.body.outside
      for x in [0.72'f32,-0.08]:
        bill.dents.add Dent(first:m.catches,last:m.catches+0.5'f32,at:vec3(x,size[1],-size[2]/2+0.2),push:vec3(0,-0.34,-0.12),radius:0.62)
      bill.dents.add Dent(first:m.swing.letGo-0.08'f32,last:m.swing.letGo+0.04'f32,at:vec3(0.3,1.75,-size[2]/2),push:vec3(0,-0.05,0.42),radius:1.0)
    for d in bill.dents:
      let hard=length(d.push)
      if hard>0.10 and abs(d.push[2])>abs(d.push[1])*1.2:
        if d.at[2]>1.2:bill.nose=min(bill.nose,d.first)
        elif d.at[2]< -1.4:bill.back=min(bill.back,d.first)
      if hard<0.09:continue
      let model=result.models[q.body][0][0]
      for p in model.parts:
        if p.trim!=CarTrim.glass:continue
        var mid=vec3(0,0,0)
        for v in p.mesh.vertices:mid=mid+v.rawVec3
        mid=mid*(1/p.mesh.vertices.len.float32)
        let name=(if p.group.len>0:p.group & "." else:"") & p.name
        if length(mid-d.at)<1.15+hard*3:
          var known=false
          for l in bill.lost.mitems:
            if l.name==name:
              known=true
              l.t=min(l.t,d.first+0.03)
          if not known:bill.lost.add (d.first+0.03'f32,name,mid)
    # Over on its roof, which will not carry it: the pillars fold and the sign is gone.
    if bill.fell<never:
      for i in 0..60:
        let t=bill.fell+i.float32/24
        let up=m.carAt(q,t).aim(vec3(0,1,0))[1]
        if up< -0.6:
          let high=q.body.outside[1]
          for z in [0.05'f32,-0.75]:
            bill.dents.add Dent(first:t,last:t+0.10,at:vec3(0,high,z),push:vec3(0,-(high-q.body.seat-q.body.hardPart[1]/2)*0.55'f32,0),radius:1.5)
          break
    result.bills.add bill

proc eye(g:Gridlock,m:Bout,t:float32):Vec3 =
  var c=g.cuts[0]
  for q in g.cuts:
    if q.start<=t+1e-4:c=q
  c.view.cameraAtSource(t,t,m,[]).eye

proc drawTraffic*(a:var Sculpture,g:Gridlock,m:Bout,t:float32,road:Pavement) =
  let eye=g.eye(m,t)
  for k,q in m.street.cars:
    let at=m.carAt(q,t)*moveBy(0,-q.body.seat,0)
    let away=length(at.translationPart-eye)
    if away>420:continue
    let bill=g.bills[k]
    var s=CarState(steer:q.steerAt(t),driver:q.moves or q.name.startsWith("waiting"))
    s.lit=s.driver
    s.braking=(q.moves and q.braking(t)) or q.name.startsWith("waiting")
    # A shade off the back axle's turn between frames is a wheel that is really rolling.
    let turned=q.rolledAt(t)/0.35'f32
    s.rolled=[turned,turned,turned,turned]
    for f in flee:
      if f[0]==q.name and t>f[2]:
        s.open.add (f[1],f[3]*smoothstep(f[2],f[2]+0.55,t)*(1-smoothstep(bill.fell-0.02,bill.fell+0.05,t)))
        if t>f[2]+0.40:
          s.driver=false
          s.braking=false
    s.bodywork=bill.bodywork
    if t>bill.nose:s.open.add ("bonnet",0.34'f32*smoothstep(0,0.16,t-bill.nose))
    if t>bill.back:s.open.add ("boot",0.30'f32*smoothstep(0,0.20,t-bill.back))
    for d in bill.dents:
      if d.first<t:
        s.dents.add d
        if d.at[2]>1.0 and length(d.push)>0.2:s.lit=false
    for l in bill.lost:
      if l.t<t:s.gone.add l.name
    if t>bill.fell:s.gone.add "sign."
    let first=a.pieces.len
    let far=away>34 and s.dents.len==0
    a.put(root().child(q.name,at),g.models[q.body][ord(far)][k mod 3],(if q.body==Body.taxi:yellow else:coats[q.paint]),s,t,uint32(k+1))
    if q.moves or s.dents.len>0 or length(m.carAt(q,t).translationPart-q.rests.translationPart)>0.01:
      let mine="/" & q.name & "/"
      a.keepAbove(first,road,t,(proc(id:string):Bearer=(if id.startsWith(mine):Bearer(part:"car") else:Bearer())),give=0.02)
    for i,l in bill.lost:
      if t<=l.t or t>l.t+30:continue
      let from0=(m.carAt(q,l.t)*moveBy(0,-q.body.seat,0)).point(l.at)
      let shards=scrapBurst(from0,vec3(0.2,1,0.1),t-l.t,64,uint32(k*17+i+40),4.6,0.055,grit=0.1)
      if shards!=nil:a.put(root(),"glass." & $k & "." & $i,shards,crumbs,moveBy(0,0,0))
