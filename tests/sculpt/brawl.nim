import std/math
import sculpt/brawl

func bones():Skeleton =
  result=Skeleton(waist:vec3(0,3,0),neck:vec3(0,5.6,0),toe:0.8,knuckle:0.6)
  for s in RigSide:
    let x=s.outward
    result.hip[s]=vec3(x*0.6,3,0)
    result.knee[s]=vec3(x*0.8,1.7,0.2)
    result.ankle[s]=vec3(x*0.9,0.4,0)
    result.shoulder[s]=vec3(x*1.4,5,0)
    result.elbow[s]=vec3(x*1.6,3.9,-0.1)
    result.wrist[s]=vec3(x*1.7,2.7,0.2)

# Marks: monotone through flow, still at rest, fastest right before a slam.
let l=line(mark(0,0,0,0,rest),mark(1,1,0,0),mark(2,3,0,0,slam),mark(3,3,1,0,rest))
var last= -1'f32
for i in 0..200:
  let x=l.at(i.float32/100)[0]
  doAssert x>=last-1e-5 and x<=3.0001
  last=x
doAssert l.at(2.0)[0]-l.at(1.98)[0]>1.8*(l.at(1.2)[0]-l.at(1.18)[0])
doAssert abs(l.at(2.02)[0]-3)<1e-4
doAssertRaises(ValueError):discard line(mark(1,0,0,0),mark(1,1,0,0))

var a=Fighter(bones:bones(),ring:(2'f32,4'f32))
a.stand(0,0,0)
a.root=line(mark(0,0,0,0,rest),mark(1,0,0,1.2),mark(2,0,-0.2,2,rest),mark(3,0,-0.2,2,rest),mark(4.2,0,0,8,rest))
a.turn=line(mark(0,0,0,0))
a.chest=a.turn
a.head=a.turn
for s in RigSide:a.guard[s]=line(mark(0,0.1,-0.7,1.6))
let still=a.carryAt(-0.5)
# The rest stance reproduces the standing foot joints.
for s in RigSide:doAssert length(still.foot[s].point(a.bones.ankle[s])-a.bones.ankle[s])<0.03

a.pace(port,1.0,-0.9,1.5,0)
a.pace(starboard,1.7,0.9,2.6,0)
doAssertRaises(ValueError):a.pace(port,1.2,0,0,0)
let target=vec3(0.4,4.4,4.6)
a.strike(starboard,2.0,target)
a.takeBlow(2.3,vec3(0,0,-9))
a.leap(3.1,4.2,[port:(-0.9'f32,7.6'f32,0'f32,0'f32),starboard:(0.9'f32,8.3'f32,0'f32,0.1'f32)])

# Contact is exact on the hit tick and the soles never slip while planted.
let hit=a.carryAt(2.0)
doAssert hit.short[starboard]<0.01
doAssert length(a.knuckles(hit,starboard)-target)<0.03
for i in 0..<30:
  let t=1.0+i.float32/50
  let p=a.carryAt(t).foot[port].point(a.bones.ankle[port])
  doAssert length(p-vec3(-0.9,0.4,1.5))<0.01
# True gravity in the air.
let h=0.02'f32
let acc=(a.rootAt(3.6+h)[1]+a.rootAt(3.6-h)[1]-2*a.rootAt(3.6)[1])/(h*h)
doAssert abs(acc+gravity)<0.4
# The blow drives the chest the way it pushes and then dies away.
let before=a.torsoAt(2.3).chest.point(a.bones.neck)
doAssert a.torsoAt(2.4).chest.point(a.bones.neck)[2]<before[2]
doAssert length(a.recoilAt(6).lean)<0.01
doAssert a.airborne(3.5) and not a.airborne(2.9)

for p in [spin(20,40,-15),moveBy(1,2,3)*spin(80,-120,33)*stretch(1.5,1.5,1.5)]:
  let q=p.invert*p
  for v in [vec3(1,0,0),vec3(0,2,-1)]:doAssert length(q.point(v)-v)<1e-4
let mid=settle(moveBy(0,0,0),moveBy(2,0,0)*spin(0,90,0),0.5)
doAssert abs(mid.translationPart[0]-1)<1e-5 and abs(mid.aim(vec3(0,0,1))[0]-sin(PI/4))<1e-3

# The audit catches a punch at nothing and leaves the good strike alone.
for issue in a.auditBrawl(1.7,2.2):doAssert issue.code!="SHORT_REACH"
var wild=a
wild.strike(port,0.5,vec3(0,5,30))
var missed=false
for issue in wild.auditBrawl(0.4,0.6):missed=missed or issue.code=="SHORT_REACH"
doAssert missed

# Soles follow a road that sinks.
var sunk=a
sunk.ground=proc(x,z,t:float32):float32 {.closure,gcsafe,raises:[],noSideEffect.}= -0.1
for side in RigSide:
  let high=a.carryAt(0.2).foot[side].point(a.bones.ankle[side])[1]
  let low=sunk.carryAt(0.2).foot[side].point(a.bones.ankle[side])[1]
  doAssert abs(high-low-0.1)<0.02
echo "brawl ok"
