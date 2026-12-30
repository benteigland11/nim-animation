## Everything the sound needs from a fight, on its own clock: every contact, grip and
## road load with how far off and where in frame it is, how hard each machine's joints
## are working, and how fast the car is going. voices.nim plays it through the two
## machines' own sound rigs. The joints and panels are timed by robotfoley.
## Include it, do not import it. It reads the film's own `m`, `timeline` and
## `cameraAtSource`, and the film declares these first.
##   authored   adds contacts and loads for motion the solver never saw
##   moments    what the contacts cannot say, as JSON on the fight clock:
##     engines    [{start, stop, top?}] stretches the small one is a car. `top` is the fastest
##                its wheels are heard to turn, 24 m/s unless given
##     changes    [{start, stop, opening, who?}] one transformation each. It is scored over
##                its whole length, so give the real first and last moving part
##     swings     [[t, late, level]] big arms going up, and how much later they come round
##     passages   [[a, b]] each holds one blow that everything else makes room for
##     ending     when whoever is left starts to get up
##     stall      optional: when the big one's engine dies
##     tyres      optional: [[t, slip, rim]] in order, metres a second, with a gap between drives. How hard the car's tyres
##                are scrubbing, for the squeal, and how fast its driven wheels turn, for the revs
##     horns      optional: [[car, start, stop, jammed]] who in the street leans on it, and when
##     marks      {name: t} printed with the mix so it can be checked against the picture
var hits:seq[Flash]
var loads:seq[RoadLoad]
let frames=timeline.actionEnd.frame
var clock:seq[float32]
var eyes,aims:seq[Vec3]
proc auto(name:string):bool =
  ## One of the cars in the street, whatever the film calls them.
  result=name.startsWith("car.")
  when compiles(m.street.cars):
    for q in m.street.cars:
      if name==q.name & "...":return true
proc kind(a,b:string):string =
  let steel=a[0..2] in ["bw.","gt."] and b[0..2] in ["bw.","gt."]
  if steel:"duel" elif a.auto or b.auto:"car" else:"ground"
func owner(name:string):string=(if name.startsWith("bw."):"bw" elif name.startsWith("gt."):"gt" else:"")

for i,c in m.cuts:
  for f in c.take.flashes:
    if c.start+f.t>=m.past(i):continue
    hits.add f
    hits[^1].t+=c.start
  for l in c.take.gouged(c.start,spare=c.spared):
    if l.start<m.past(i):
      loads.add l
      loads[^1].stop=min(l.stop,m.past(i))
authored(hits,loads)
for i in 0..<frames:
  let tick=timeline.actionTick(i)
  let t=timeline.sourceSeconds(tick)
  let c=timeline.actionAt(tick).angle.cameraAtSource(t,i.float32/24,m,hits)
  clock.add t
  eyes.add c.eye
  aims.add c.aim
proc seen(p:Vec3,i:int):tuple[d,pan:float32] =
  ## Metres from the lens, and how far across the frame.
  let ahead=unit(aims[i]-eyes[i])
  let to=p-eyes[i]
  (length(to),clamp(1.6'f32*arctan2(dot(to,unit(cross(ahead,vec3(0,1,0)))),max(0.1'f32,dot(to,ahead))),-0.7'f32,0.7'f32))
proc frameOf(t:float32):int =
  while result<frames-1 and clock[result+1]<=t:inc result

var contacts,heavy,grips=newJArray()
for f in hits:
  let k=f.at.seen(frameOf(f.t))
  let (a,b)=(f.a & "...",f.b & "...")
  contacts.add %*{"t":f.t,"energy":f.energy,"speed":f.speed,"kind":kind(a,b),"a":f.a,"b":f.b,"d":k.d,"pan":k.pan}
proc presser(at:Vec3,t:float32):string =
  ## Whichever machine has some part nearest that patch of road.
  var least=1e9'f32
  for gt in [false,true]:
    for h in m.hulls(gt,t):
      for q in h:
        let away=length(vec3(q[0]-at[0],q[1]*0.5,q[2]-at[2]))
        if away<least:(least,result)=(away,(if gt:"gt" else:"bw"))
for l in loads:
  let at=vec3(l.at[0],0,l.at[1])
  let k=at.seen(frameOf(l.start))
  heavy.add %*{"start":l.start,"stop":l.stop,"radius":l.radius,"depth":l.depth,"who":at.presser(l.start),"d":k.d,"pan":k.pan}
for i,c in m.cuts:
  for s in c.take.snaps:
    if c.start+s.t<m.past(i):
      let k=m.centre(false,c.start+s.t).seen(frameOf(c.start+s.t))
      grips.add %*{"t":c.start+s.t,"d":k.d,"pan":k.pan}

func bend(a,b,c,d:Pose):float32 =
  ## Radians a joint turned between two instants: child against parent.
  let was=a.invert*b
  let now=c.invert*d
  let turn=was.invert*now
  let o=turn.point(vec3(0,0,0))
  let trace=turn.point(vec3(1,0,0))[0]-o[0]+turn.point(vec3(0,1,0))[1]-o[1]+turn.point(vec3(0,0,1))[2]-o[2]
  arccos(clamp((trace-1)*0.5'f32,-1'f32,1'f32))
var bodies=newJObject()
const width=1/48'f32
for gt in [false,true]:
  var rows={"d":newJArray(),"pan":newJArray(),"trunk":newJArray(),"arm.L":newJArray(),"arm.R":newJArray(),
    "leg.L":newJArray(),"leg.R":newJArray(),"speed":newJArray()}.toTable
  let last=m.past(m.cuts.high)-0.01'f32
  for i,t in clock:
    let k=m.centre(gt,min(t,last)).seen(i)
    rows["d"].add %k.d
    rows["pan"].add %k.pan
    # Never measure a joint across the join of two takes.
    let cut=m.cutAt(t)
    let a=max(t-width,(if cut==0:0'f32 else:m.cuts[cut].start))
    let b=max(a+0.005'f32,min(t+width,min(m.past(cut)-0.002'f32,last)))
    let (p,q)=(m.pose(gt,a),m.pose(gt,b))
    let per=1/(b-a)
    rows["trunk"].add %(per*bend(p.pelvis,p.chest,q.pelvis,q.chest))
    for s in RigSide:
      let side=(if s==port:".L" else:".R")
      rows["arm" & side].add %(per*max(bend(p.chest,p.arm[s],q.chest,q.arm[s]),bend(p.arm[s],p.fore[s],q.arm[s],q.fore[s])))
      rows["leg" & side].add %(per*max(bend(p.pelvis,p.thigh[s],q.pelvis,q.thigh[s]),bend(p.thigh[s],p.shin[s],q.thigh[s],q.shin[s])))
    rows["speed"].add %(per*length(m.centre(gt,b)-m.centre(gt,a)))
  let body=newJObject()
  for k,v in rows:body[k]=v
  bodies[if gt:"gt" else:"bw"]=body
# Robot foley: what every joint does, close enough together to time a servo by, and where
# each of its movements starts and stops.
const fine=120'f32
type Joint=tuple[name:string,speed:seq[float32]]
var joints=newJObject()
var strokes=newJArray()
let (began,ended)=(clock[0],min(clock[^1],m.past(m.cuts.high)-0.01'f32))
let steps=int((ended-began)*fine)
for gt in [false,true]:
  let who=(if gt:"gt" else:"bw")
  var all:seq[Joint]
  for n in ["waist","neck","shoulder.L","shoulder.R","elbow.L","elbow.R","wrist.L","wrist.R","hip.L","hip.R","knee.L","knee.R","ankle.L","ankle.R"]:
    all.add (n,newSeq[float32](steps))
  for i in 0..<steps:
    let t=began+i.float32/fine
    let cut=m.cutAt(t)
    let a=max(t-1/fine,(if cut==0:0'f32 else:m.cuts[cut].start))
    let b=max(a+0.004'f32,min(t+1/fine,m.past(cut)-0.002'f32))
    let (p,q)=(m.pose(gt,a),m.pose(gt,b))
    proc turn(k:int,x,y,u,v:Pose)=all[k].speed[i]=min(9'f32,bend(x,y,u,v)/(b-a))
    turn(0,p.pelvis,p.chest,q.pelvis,q.chest)
    turn(1,p.chest,p.head,q.chest,q.head)
    for s in RigSide:
      let k=ord(s==starboard)
      turn(2+k,p.chest,p.arm[s],q.chest,q.arm[s])
      turn(4+k,p.arm[s],p.fore[s],q.arm[s],q.fore[s])
      turn(6+k,p.fore[s],p.hand[s],q.fore[s],q.hand[s])
      turn(8+k,p.pelvis,p.thigh[s],q.pelvis,q.thigh[s])
      turn(10+k,p.thigh[s],p.shin[s],q.thigh[s],q.shin[s])
      turn(12+k,p.shin[s],p.foot[s],q.shin[s],q.foot[s])
  let rows=newJObject()
  for j in all.mitems:
    # The solver trembles. Metal this heavy does not.
    var v=j.speed
    for i in 0..<steps:
      var sum=0'f32
      for k in -3..3:sum+=j.speed[clamp(i+k,0,steps-1)]
      v[i]=sum/7
    rows[j.name]= %v
    for s in v.strokes(fine,began):
      strokes.add %*{"who":who,"joint":j.name,"start":s.start,"stop":s.stop,"travel":s.travel,"fastest":s.fastest,"hard":s.hard}
  joints[who]=rows
# Every panel of a transformation, off the model itself.
var latched,busy=newJArray()
for c in moments["changes"]:
  if c{"who"}.getStr("gt")!="gt":continue
  let (a,b)=(c["start"].getFloat.float32,c["stop"].getFloat.float32)
  let all=panels((proc(art:var Sculpture,t:float32)=art.emit(m.crew.car,m.pose(true,t),m.drive(t))),
    (proc(t:float32):Pose =
      let d=m.drive(t)
      if d.live<0.5:d.car else:m.pose(true,t).pelvis),a,b)
  let heard=all.latches
  echo "  a change of ",b-a," s moves ",all.len," parts, ",heard.len," of them heard"
  for p in heard:
    let k=p.at.seen(frameOf(p.stroke.stop))
    latched.add %*{"t":p.stroke.stop,"from":p.stroke.start,"size":p.size,"weight":p.weight,"travel":p.stroke.travel,"d":k.d,"pan":k.pan}
  for i in 0..int((b-a)*60):
    let t=a+i.float32/60
    busy.add %*[t,all.chatter(t),all.heaving(t)]
# Everybody else's driving: how far off, how fast, and how hard the worst tyre is scrubbing.
var driven=newJArray()
when compiles(m.street.cars):
  for q in m.street.cars:
    if not q.moves:continue
    var row={"d":newJArray(),"pan":newJArray(),"speed":newJArray(),"slip":newJArray()}.toTable
    for i,t in clock:
      let here=m.carAt(q,t).translationPart
      let k=here.seen(i)
      row["d"].add %k.d
      row["pan"].add %k.pan
      row["speed"].add %(length(here-m.carAt(q,max(0'f32,t-0.02)).translationPart)/max(0.001'f32,t-max(0'f32,t-0.02)))
      var slip=0'f32
      for w in 0..3:slip=max(slip,q.tyreOf(t,w).scrub)
      row["slip"].add %slip
    let car= %*{"name":q.name,"body":($q.body)}
    for k,v in row:car[k]=v
    driven.add car
var shots=newJArray()
for r in timeline.shotRanges:shots.add %*[r.first.frame,r.past.frame]
let score= %*{"fps":timeline.actionFps,"frames":frames,"shots":shots,"source_s":clock,"contacts":contacts,
  "loads":heavy,"grips":grips,"bodies":bodies,
  "joints":{"rate":fine,"first":began,"rows":joints},"strokes":strokes,"latches":latched,"busy":busy}
if driven.len>0:score["street"]=driven
for k,v in moments:score[k]=v
writeFile(paramStr(4),pretty(score))
