## The fight as solid blocks through the film's cameras, in seconds and without a GPU.
## animatic TRUCK.json GT.json DIR            the edit, one PPM a frame in DIR/animatic
## animatic TRUCK.json GT.json DIR side 0 6   a plain view square to the action
import std/[os,strutils,strformat,math]
import sculpt/[compose,brawl,ragdoll,wreckage,fightcam]
import ../breakwater/machine
import ../ford_gt/race_gt
import ./[takes,sequence,coverage]

if paramCount()<3:quit "animatic TRUCK.json GT.json DIR [side FROM TO]"
let dir=paramStr(3)
let until=getEnv("UNTIL","99").parseFloat.float32
let m=castOf(machine.machine.readRigid(paramStr(1)),apexRig.readRigid(paramStr(2))).fight(dir/"takes",until=until)

proc box(at:Pose,size:Vec3):array[8,Vec3] =
  for k in 0..7:
    result[k]=at.point(vec3((if (k and 1)>0:0.5'f32 else: -0.5'f32)*size[0],(if (k and 2)>0:0.5'f32 else: -0.5'f32)*size[1],(if (k and 4)>0:0.5'f32 else: -0.5'f32)*size[2]))
proc scene*(t:float32):seq[Block] =
  for i,h in m.hulls(false,t):result.add (h,(if i==2:vec3(1,0.75,0.3) else:vec3(0.86,0.17,0.10)))
  let d=m.drive(t)
  if d.live<0.5:result.add (box(d.car*moveBy(0,0.75,0),vec3(2.3,1.3,5.5)),vec3(0.25,0.5,0.95))
  else:
    for i,h in m.hulls(true,t):result.add (h,(if i==2:vec3(0.6,0.9,1) else:vec3(0.15,0.42,0.95)))
  let c=m.cuts[m.cutAt(t)]
  for car in traffic:
    result.add (box(c.take.bodyAt(car.name,clamp(t-c.start,0'f32,c.take.seconds)),vec3(1.78,1.2,4.5)),vec3(0.75,0.72,0.6))
  for z in [-60'f32,60]:
    for x in [-31.5'f32,31.5]:result.add (box(moveBy(x,20,z),vec3(30,40,27)),vec3(0.6,0.5,0.42))

if paramCount()>3 and paramStr(4)=="side":
  let (first,past)=(paramStr(5).parseFloat.float32,paramStr(6).parseFloat.float32)
  let into=dir/"side"
  createDir into
  var n=0
  var t=first
  while t<past:
    let middle=(m.centre(false,t)*0.5+m.centre(true,max(t,launch))*0.5)
    let v:fightcam.View=(vec3(26,3,middle[2]),vec3(0,2.6,middle[2]),42'f32)
    writeFile(into / &"{n:04}.ppm",v.sketch(scene(t),640,274))
    let g=m.centre(true,t);let b=m.centre(false,t)
    var low=9'f32
    for h in m.hulls(true,t):
      for v in h:low=min(low,v[1])
    echo &"{n:3} t {t:.2f} low {low:5.2f}  bw {b[0]:5.2f} {b[1]:5.2f} {b[2]:6.2f}   gt {g[0]:5.2f} {g[1]:5.2f} {g[2]:6.2f}"
    inc n
    t+=1'f32/12
  quit()

# The edit through its own cameras.
let into=dir/"animatic"
createDir into
var hits:seq[Flash]
for i,c in m.cuts:
  for f in c.take.flashes:
    if c.start+f.t<m.past(i):
      hits.add f
      hits[^1].t+=c.start
for i in 0..<timeline.actionEnd.frame:
  let tick=timeline.actionTick(i)
  let t=timeline.sourceSeconds(tick)
  let c=timeline.actionAt(tick).angle.cameraAtSource(t,i.float32/24,m,hits)
  writeFile(into / &"{i:04}.ppm",(c.eye,c.aim,c.mm).sketch(scene(t),420,180))
echo timeline.actionEnd.frame," frames, source ends at ",timeline.sourceSeconds(timeline.actionTick(timeline.actionEnd.frame-1))
for r in timeline.shotRanges:echo r.angle," ",r.first.frame," ",r.past.frame," source ",timeline.sourceSeconds(timeline.actionTick(r.first.frame))
