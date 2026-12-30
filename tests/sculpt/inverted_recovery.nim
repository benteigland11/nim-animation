## The front crossbar separates while an inverted frame is on the floor.
import std/strutils
import sculpt/[api,machine_terrain]

let blockStock=blockMesh()
let paint=enamel(vec3(0.11,0.24,0.18))
const
  span=0.44
  release=releaseOn(bankFloor(0),180,1.7,z=2.1)
  motor=hingeDrive([-0.5,0,0.55],[1.0,0,0],1200,4)
  cycle=plantCycle(motor,1.3,1.5,3,timeout=0.9)
proc rig(t:float64,frame:Pose):Sculpture =
  let site=root().child("test",frame)
  let u=(t/span).float32
  let slide=0.20'f32*u*u*(3-2*u)
  for i in 0..7:
    let x=if (i and 1)>0:1'f32 else: -1'f32
    let y=if (i and 2)>0:1'f32 else: -1'f32
    let z=if (i and 4)>0:1'f32 else: -1'f32
    let pad=moveBy(x*(0.4+slide),y*0.3,z)
    result.put(site,"shoe" & $i,blockStock,paint,pad*stretch(0.1,0.1,0.1))
    let at=moveBy(-0.5+x*0.06,y*0.05,z*0.65)
    result.put(site,"arm" & $i,blockStock,paint,at*stretch(0.08,0.08,0.08))
proc build(t:float64):Sculpture=rig(t,moveBy(0,0,0))
let fold=foldOn(build,120,release,span)
doAssert abs(fold.motion.duration-span)<1e-9
for i in 0..100:
  let t=span*i.float64/100
  let frame=fold.motion.terrainFrame(t)
  doAssert frame.cols[1][1] < -0.99
  doAssert abs(rig(t,frame).terrainGap(release.floor).gap)<0.0005
let stock=hingeStock(build(span),120,proc(id:string):bool="/arm" in id)
let push=stock.pushFrom(fold,cycle)
let a=fold.motion.terrainFrame(span)
let b=push.terrainFrame(0)
for j in 0..3:
  for k in 0..2:doAssert abs(a.cols[j][k]-b.cols[j][k])<1e-5
doAssert push.armImpulse>0 and push.planted<cycle.timeout
for bad in [releaseOn(bankFloor(0.1),180,0),release]:
  var rejected=false
  try:discard foldOn(build,120,bad,if bad==release:0.0 else:span)
  except ValueError:rejected=true
  doAssert rejected
echo "PASS folding while inverted, continuous motor handoff and contact"
