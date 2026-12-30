import centroidal_momentum_lib
let start=[MassPoint(kg:1,at:[-1.0,0,0]),MassPoint(kg:1,at:[1.0,0,0])]
var finish=start
finish[0].at[1]= -0.01
finish[1].at[1]=0.01
echo centroidal(start,finish,0.01).angular
let base=[[-2.0,-1.0],[2.0,-1.0],[2.0,1.0],[-2.0,1.0]]
echo groundLoad(start,start,start,base,0.01,0.6).margin

import terrain_contact
var samples:seq[MassPoint]
var shape:seq[SupportVertex]
for x in [-0.5,0.5]:
  for y in [-0.3,0.3]:
    for z in [-1.0,1.0]:
      samples.add MassPoint(kg:1,at:[x,y,z])
      shape.add SupportVertex(offset:[x,y,z],owner:0)
let stock=rigidCloud(centroidal(samples,samples,1),shape)
let floor=bankFloor(0.42)
var body=stock.seated(floor,1.4,-0.4,0)
for i in 0..<960:discard stock.stepContact(body,floor,1/960,0.7)
echo body.centre

let motor=hingeDrive([0.0,0,0],[1.0,0,0],60,2)
var pair=stock.seatedPair(stock,motor,floor,0,0,0)
echo stock.stepHinge(stock,pair,motor,0.6,floor,1/960,0.7).motorImpulse

let motion=centroidal(samples,samples,1)
let toe=StrokeVertex(first:[0.0,-0.299,0],last:[0.0,-0.3,0])
var folded=stock.seated(bankFloor(0),0,0,0)
echo folded.stepStroke(motion,[toe],1,0.001,0.001,0.6,0.0).normalImpulse
