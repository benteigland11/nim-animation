import std/math
import sculpt/[api,machine_terrain]
const slope=bankFloor(0.42)
static:
  doAssert not compiles(block:
    const bad=releaseOn(slope,90,0,bounce=1.1)
    discard bad)

let mesh=blockMesh()
let paint=enamel(vec3(0.35,0.42,0.53))
proc rig(frame:Pose):Sculpture =
  let site=root().child("cart",frame)
  for i in 0..7:
    let x=if (i and 1)>0:1'f32 else: -1'f32
    let y=if (i and 2)>0:0.25'f32 else: -0.25'f32
    let z=if (i and 4)>0:1.25'f32 else: -1.25'f32
    result.put(site,"pad" & $i,mesh,paint,moveBy(x,y,z)*stretch(0.25,0.25,0.25))

let cloud=contactStock(rig(moveBy(0,0,0)),900)
doAssert cloud.count==8*mesh.vertices.len
for angle in [0.0,90.0,180.0,137.0]:
  let roll=cloud.settleOn(releaseOn(slope,angle,-1.6))
  doAssert roll.duration>0 and roll.peakLift<=0.00025
  doAssert roll.initial.velocity.magnitude==0
  doAssert roll.endEnergy<=roll.initialEnergy+1
  doAssert abs(rig(roll.terrainFrame(0)).terrainGap(slope).gap)<1e-5
  for i in 0..240:
    let p=roll.terrainFrame(i.float64*roll.duration/240)
    doAssert rig(p).terrainGap(slope).gap>= -0.00005
let resting=cloud.settleOn(releaseOn(bankFloor(0),180,0))
doAssert resting.stopped and resting.final.axes[1][1]< -0.999
let bank=slope.bankMesh(100)
bank.validate()
for p in bank.vertices:
  let q=p.rawVec3
  doAssert abs(slope.elevation(q[0])-q[1])<1e-5
doAssert rig(moveBy(0,0.375,0)).terrainGap(slope).gap< -0.4
doAssert clearanceHold(proc(x:float32):bool=x>=0.3) in 0.3'f32..0.304'f32
doAssert clearanceHold(proc(x:float32):bool=true)==0
var rejected=false
try:discard clearanceHold(proc(x:float32):bool=false)
except ValueError:rejected=true
doAssert rejected
echo "PASS rigid bank contact, mesh agreement, passive inversion and slider limits"
