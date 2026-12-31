## The fight as solid blocks through the film's cameras, in seconds and without a GPU.
## animatic TRUCK.json GT.json DIR            the edit, one PPM a frame in DIR/animatic
## animatic TRUCK.json GT.json DIR clay       the edit in grey clay, real shapes, as DIR/clay.mp4
## animatic TRUCK.json GT.json DIR clay 338 492   only those frames
## animatic TRUCK.json GT.json DIR side 0 6   a plain view square to the action, or CLOSE=1 on the small one
import std/[os,strutils,strformat,math]
import sculpt/[compose,brawl,ragdoll,wreckage,fightcam,clay,forms]
import ../breakwater/machine
import ../ford_gt/race_gt
import ./takes
when fileExists(currentSourcePath().parentDir/"coverage.nim"):
  import ./[sequence,coverage]

if paramCount()<3:quit "animatic TRUCK.json GT.json DIR [side FROM TO]"
let dir=paramStr(3)
let until=getEnv("UNTIL","99").parseFloat.float32
let m=castOf(machine.machine.readRigid(paramStr(1)),apexRig.readRigid(paramStr(2))).fight(dir/"takes",until=until)

proc box(at:Pose,size:Vec3):array[8,Vec3] =
  for k in 0..7:
    result[k]=at.point(vec3((if (k and 1)>0:0.5'f32 else: -0.5'f32)*size[0],(if (k and 2)>0:0.5'f32 else: -0.5'f32)*size[1],(if (k and 4)>0:0.5'f32 else: -0.5'f32)*size[2]))
type Solid=tuple[at:Pose,size,dye:Vec3]
proc solids(t:float32):seq[Solid] =
  ## The cars, and the buildings at the corners.
  for q in m.street.cars:
    const paints=[vec3(0.93,0.62,0.10),vec3(0.75,0.76,0.77),vec3(0.24,0.30,0.38),vec3(0.55,0.52,0.46),vec3(0.42,0.12,0.10)]
    let at=m.carAt(q,t)
    let s=q.body.outside
    let sill=s[1]*0.62'f32
    let paint=if q.body==Body.taxi:vec3(1,0.72,0.05) else:paints[q.paint]
    # A body with a cabin on it, so it reads as a car and shows which way it points.
    let floor0=at*moveBy(0,-q.body.seat,0)
    if q.body==Body.van:result.add (floor0*moveBy(0,s[1]/2,0),s,paint)
    else:
      result.add (floor0*moveBy(0,0.12+sill/2,0),vec3(s[0],sill-0.12,s[2]),paint)
      result.add (floor0*moveBy(0,(sill+s[1])/2,(if q.body==Body.suv: -0.7'f32 else: -0.25)),vec3(s[0]*0.82,s[1]-sill,s[2]*(if q.body==Body.suv:0.62'f32 else:0.45)),paint*0.45)
  for z in [-60'f32,60]:
    for x in [-31.5'f32,31.5]:result.add (moveBy(x,20,z),vec3(30,40,27),vec3(0.6,0.5,0.42))
proc scene*(t:float32):seq[Block] =
  for i,h in m.hulls(false,t):result.add (h,(if i==2:vec3(1,0.75,0.3) else:vec3(0.86,0.17,0.10)))
  let d=m.drive(t)
  if d.live<0.5:result.add (box(d.car*moveBy(0,0.75,0),vec3(2.3,1.3,5.5)),vec3(0.25,0.5,0.95))
  else:
    for i,h in m.hulls(true,t):result.add (h,(if i==2:vec3(0.6,0.9,1) else:vec3(0.15,0.42,0.95)))
  for q in solids(t):result.add (box(q.at,q.size),q.dye)

echo &"fold {m.fold:.2f} folded {m.folded:.2f} round {m.away:.2f} hit {m.strike2:.2f} torn {m.torn:.2f} clear {m.clear:.2f} still {m.still:.2f}"
if paramCount()>3 and paramStr(4)=="side":
  let (first,past)=(paramStr(5).parseFloat.float32,paramStr(6).parseFloat.float32)
  let into=dir/"side"
  createDir into
  var n=0
  var t=first
  while t<past:
    let middle=(m.centre(false,t)*0.62+m.centre(true,t)*0.38)
    var v:fightcam.View=(vec3(27,5,middle[2]),vec3(0,4.6,middle[2]),36'f32)
    if getEnv("CLOSE")!="": # On the small one, to read its pose.
      let q=m.centre(true,t)
      v=(q+vec3(13,2.2,-4),q+vec3(0,0.6,0),40'f32)
    writeFile(into / &"{n:04}.ppm",v.sketch(scene(t),640,274))
    let g=m.centre(true,t);let b=m.centre(false,t)
    var low=9'f32
    for h in m.hulls(true,t):
      for v in h:low=min(low,v[1])
    echo &"{n:3} t {t:.2f} low {low:5.2f}  bw {b[0]:5.2f} {b[1]:5.2f} {b[2]:6.2f}   gt {g[0]:5.2f} {g[1]:5.2f} {g[2]:6.2f}"
    inc n
    t+=1'f32/12
  for c in m.cuts:
    for q in c.take.nearest:
      if c.start+q.start<past:echo &"  reach {q.hand}>{q.target} from {q.start:.2f}: {q.gap:.2f} m at {q.at:.2f}"
    for s in c.take.snaps:echo &"  snap {c.start+s.t:.2f} ({s.t:.2f}) {s.what}"
  quit()

when declared(cameraAtSource):
  # The edit through its own cameras.
  let into=dir/"animatic"
  createDir into
  var hits:seq[Flash]
  for i,c in m.cuts:
    for f in c.take.flashes:
      if c.start+f.t<m.past(i):
        hits.add f
        hits[^1].t+=c.start
  if paramCount()>3 and paramStr(4)=="clay":
    let cube=blockMesh()
    let grey=enamel(vec3(0.5,0.5,0.5))
    proc film(i:int):ClayFrame =
      let tick=timeline.actionTick(i)
      let t=timeline.sourceSeconds(tick)
      let c=timeline.actionAt(tick).angle.cameraAtSource(t,i.float32/24,m,hits)
      var big,small,rest:Sculpture
      var him=m.crew.big
      if t>=m.torn:him.severed={starboard}
      big.emit(him,m.pose(false,t))
      small.emit(m.crew.car,m.pose(true,t),m.drive(t))
      for n,q in solids(t):rest.put(root(),$n,cube,grey,q.at*scaling[Local,Local](q.size[0],q.size[1],q.size[2]))
      ((c.eye,c.aim,c.mm),@[clay(big,0.62),clay(small,0.95),clay(rest,0.42)])
    let first=if paramCount()>4:paramStr(5).parseInt else:0
    let past=if paramCount()>5:paramStr(6).parseInt else:timeline.actionEnd.frame
    film.renderClay(dir/"clay.mp4",first,min(past,timeline.actionEnd.frame))
    echo dir/"clay.mp4"
    quit()
  let wide=getEnv("WIDE","420").parseInt
  for i in 0..<timeline.actionEnd.frame:
    let tick=timeline.actionTick(i)
    let t=timeline.sourceSeconds(tick)
    let c=timeline.actionAt(tick).angle.cameraAtSource(t,i.float32/24,m,hits)
    writeFile(into / &"{i:04}.ppm",(c.eye,c.aim,c.mm).sketch(scene(t),wide,int(wide.float32*3/7)))
  echo timeline.actionEnd.frame," frames, source ends at ",timeline.sourceSeconds(timeline.actionTick(timeline.actionEnd.frame-1))
  for r in timeline.shotRanges:echo r.angle," ",r.first.frame," ",r.past.frame," source ",timeline.sourceSeconds(timeline.actionTick(r.first.frame))
  # Nobody drives through anybody, and nor does the camera.
  for n,q in m.street.cars:
    var (first,deep)=(-1'f32,9'f32)
    for i in 0..<timeline.actionEnd.frame:
      let tick=timeline.actionTick(i)
      let t=timeline.sourceSeconds(tick)
      let eye=m.carAt(q,t).invert.point(timeline.actionAt(tick).angle.cameraAtSource(t,i.float32/24,m,hits).eye)
      let size=q.body.outside
      let off=max(max(abs(eye[0])-size[0]/2,abs(eye[2])-size[2]/2),eye[1]+q.body.seat-size[1])
      if off<0.5 and first<0:first=i.float32
      deep=min(deep,off)
    if first>=0:echo &"the camera is {deep:.2f} m from {q.name}, from frame {int(first)}"
    var was=m.carAt(q,0).translationPart
    for i in 1..<timeline.actionEnd.frame:
      let t=timeline.sourceSeconds(timeline.actionTick(i))
      let here=m.carAt(q,t).translationPart
      # Nothing on this street does thirty metres a second, or sinks.
      if length(here-was)>30/24 or here[1]< -0.5:echo &"{q.name} jumps {length(here-was):.2f} m to height {here[1]:.2f}, frame {i}"
      was=here
      if m.drive(t).live<0.5 and m.drive(t).car.overlaps(vec3(2.1,1.1,5.3),m.carAt(q,t),q.body.hardPart):echo &"the Ford is inside {q.name}, frame {i}"
    for other in m.street.cars[n+1..^1]:
      if not q.moves and not other.moves:continue
      var (since,till)=(-1,-1)
      var deep=0'f32
      for i in 0..<timeline.actionEnd.frame:
        let t=timeline.sourceSeconds(timeline.actionTick(i))
        if m.carAt(q,t).overlaps(q.body.hardPart,m.carAt(other,t),other.body.hardPart,-0.06):
          if since<0:since=i
          till=i
          while deep<1 and m.carAt(q,t).overlaps(q.body.hardPart,m.carAt(other,t),other.body.hardPart,-0.06-deep):deep+=0.02
      if since>=0:echo &"{q.name} is inside {other.name}, {deep+0.06:.2f} m deep, frames {since} to {till}"
  # Does each shot show the fight, and does anything teleport?
  for r in timeline.shotRanges:
    var shot:seq[Seen]
    for i in r.first.frame..<r.past.frame:
      let t=timeline.sourceSeconds(timeline.actionTick(i))
      shot.add Seen(view:r.angle.cameraAtSource(t,i.float32/24,m,hits),bodies:[m.hulls(false,t),(if m.drive(t).live<0.5: @[] else:m.hulls(true,t))])
    let q=shot.readFight(7/3)
    echo &"{$r.angle:10} size {q.fill[0]:.2f} {q.fill[1]:.2f}  pace {q.pace*100:.1f}%  sweep {q.sweep*100:.0f}%  tangle {q.tangle*100:.0f}%  out {q.off*100:.0f}%"
    for n in q.notes:echo "          ",n
  for (who,gt,first,past) in [("GT",true,brakeAt+0.4,dive),("GT aloft",true,crest+0.2,m.fold),("GT again",true,m.clear+0.5,m.past(m.cuts.high)),("Breakwater",false,0'f32,handover-0.02),("Breakwater",false,handover+0.02,m.past(m.cuts.high))]:
    for p in pops(proc(t:float32):seq[array[8,Vec3]]=m.hulls(gt,t),first,past-0.02):
      echo &"{who}: {Limb(p.body)} jumps {p.metres:.2f} m at {p.t:.3f} s"
