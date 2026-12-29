import std/math
import sculpt/rolling

let law = Response(gravity:9.81,rebound:0.3,pairRebound:0.6,friction:0.31,
                   sleepSpeed:0.025,spinDrag:1,rollDrag:0.01)
let drop = recordRoll([sphereBody([0.0,0.55,0.0],0.05,0.21)],Tick(48000),law)
var contacts = 0
for hit in drop.impacts:
  inc contacts
  if contacts==1:
    doAssert abs(int64(hit.tick).float64-48000*sqrt(1/9.81))<=1
    doAssert abs(hit.contact.impulse-0.21*sqrt(9.81)*1.3)<0.0001
  doAssert hit.contact.point[1]==0
  doAssert drop.bodyAt(0,hit.tick).centre[1]==0.05
doAssert contacts>1 and contacts<8
doAssert drop.bodyAt(0,Tick(-100))==drop.bodyAt(0,Tick(0))
doAssert drop.bodyAt(0,Tick(60000))==drop.bodyAt(0,Tick(48000))
let spin = recordRoll([sphereBody([1.0,1,1],0.1,1,omega=[0.0,0,PI])],Tick(24000),Response())
let a = spin.bodyAt(0,Tick(24000))
let b = spin.bodyAt(0,Tick(1))
doAssert a==spin.bodyAt(0,Tick(24000)) and a!=b
let m = a.rollPose()
doAssert length(apply(m,localPoint(1,0,0)).rawVec3-vec3(1,2,1))<1e-6
let pair = recordRoll([sphereBody([-0.1,0.05,0.0],0.05,1,[1.0,0,0]),
                       sphereBody([0.1,0.05,0.0],0.05,1)],Tick(9600),
                       Response(pairRebound:1))
var count = 0
for hit in pair.impacts:
  doAssert abs(int64(hit.tick)-4800)<=1 and hit.contact.second==1
  inc count
doAssert count==1 and pair.bodyAt(1,Tick(9600)).velocity[0]==1
echo "PASS sample-accurate drop, collision, pose orientation and random access"
