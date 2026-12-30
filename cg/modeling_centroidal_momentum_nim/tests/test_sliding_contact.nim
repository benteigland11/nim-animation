import std/math
import ../src/sliding_contact
let shape=SlideShape(kg:2,inertia:4)
let left=SlipPatch(x: -2,normal:10,grip:0.5)
let right=SlipPatch(x:2,normal:10,grip:0.5)
let moving=SlideState(vz:20)
let drag=moving.friction(shape,left)
doAssert drag.fz == -5 and drag.fx==0 and drag.torque == -10 and drag.watts==100
var sum=drag
sum.add moving.friction(shape,right)
doAssert sum.torque==0 and sum.fz == -10
var s=moving
s.advance(shape,drag,0.2)
doAssert abs(s.yaw+0.05)<1e-12 and s.momentum == -2
doAssert abs(s.z-3.95)<1e-12 and s.vz==19.5
let rotated=SlideState(yaw:PI/2,vx:20).friction(shape,left)
doAssert abs(rotated.torque-drag.torque)<1e-12 and rotated.fx==drag.fz
var tread=left
tread.vz= -20
doAssert moving.friction(shape,tread)==Drag()
tread.vz= -23
doAssert moving.friction(shape,tread).fz>0 and moving.friction(shape,tread).watts==15
for spin in [-1.0,1.0]:
  let rotating=SlideState(momentum:spin)
  doAssert rotating.friction(shape,left).torque*spin<0
let folded=SlideShape(kg:2,inertia:2,internal:1)
s.advance(folded,Drag(),0.1)
doAssert s.momentum == -2 and s.spin(folded) == -1.5 and s.vz==19.5
for bad in [SlipPatch(normal: -1),SlipPatch(grip: -1)]:
  var rejected=false
  try:discard moving.friction(shape,bad)
  except ValueError:rejected=true
  doAssert rejected
