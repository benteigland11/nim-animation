import std/[math,strutils]
import sculpt/[api,machine_terrain,bustle]
const
  motor=hingeDrive([-0.65,0,0.95],[1.0,0,0],1200,5)
  cycle=plantCycle(motor,1.4,1.5,3,timeout=0.8)
  flat=bankFloor(0)
static:
  doAssert not compiles(block:
    const bad=plantCycle(motor,1,8,2)
    discard bad)
let mesh=blockMesh()
let paint=enamel(vec3(0.35,0.42,0.53))
proc rig(frame:Pose,angle:float64):Sculpture =
  let site=root().child("rig",frame)
  for j in 0..1:
    let group=site.child(if j==0:"car" else:"lever",
      if j==0:moveBy(0,0,0) else:moveBy(-0.65,0,0.95)*pitch(radians(angle.float32)))
    for i in 0..7:
      let x=if (i and 1)>0:1'f32 else: -1'f32
      let y=if (i and 2)>0:1'f32 else: -1'f32
      let z=if (i and 4)>0:1'f32 else: -1'f32
      let p=if j==0:moveBy(x*0.4,y*0.3,z) else:moveBy(x*0.06,y*0.05,z-1)
      result.put(group,"pad" & $i,mesh,paint,p*stretch(0.1,0.1,0.1))
let parked=rig(moveBy(0,0,0),0)
proc moves(id:string):bool="/lever/" in id
let stock=hingeStock(parked,100,moves)
doAssert abs(stock.body.mass+stock.arm.mass-100)<1e-6
doAssert stock.body.count+stock.arm.count==parked.pieces.len*mesh.vertices.len
let roll=stock.plantOn(releaseOn(flat,180,0),cycle)
doAssert roll.planted>0 and roll.planted<roll.withdrawing
doAssert parked.pieces[roll.plantOwner].id.string.moves
let touch=rig(roll.terrainFrame(roll.planted),roll.hingeAngle(roll.planted))
let pad=touch.pieces[roll.plantOwner]
var gap=Inf
for v in pad.mesh.vertices:gap=min(gap,pad.toWorld.apply(v).rawVec3[1].float64)
doAssert abs(gap)<=0.000251
let moving=bustle(parked,touch)
doAssert moving.motions==2 and moving.moving==8 and moving.parts==16
doAssert roll.peakLift<=0.00025 and roll.peakTorque<=motor.torque+1e-6
doAssert roll.armImpulse>0 and roll.positiveWork>0
for i in 0..400:
  let t=roll.duration*i.float64/400
  let art=rig(roll.terrainFrame(t),roll.hingeAngle(t))
  doAssert art.terrainGap(flat).gap >= -0.00005
var off=cycle
off.motor.torque=0
let idle=stock.plantOn(releaseOn(flat,180,0),off)
doAssert idle.positiveWork==0 and idle.final.axes[1][1]<0
var rejected=false
try:discard hingeStock(parked,100,proc(id:string):bool=false)
except ValueError:rejected=true
doAssert rejected
echo "PASS powered recovery, ground contact, torque budget and unpowered control"
