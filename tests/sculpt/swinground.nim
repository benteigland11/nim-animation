## Offline. A heavy machine catches a van, is whipped round by its own feet, folds on the way
## and lets go facing back the way it came.
import std/math
import sculpt/[compose,brawl,tumblefold,swinground]

func box(x,y,z:float32):seq[Vec3] =
  for i in 0..7:result.add vec3((if (i and 1)>0:x else: -x),(if (i and 2)>0:2*y else:0'f32),(if (i and 4)>0:z else: -z))
proc outline(r:float32):seq[Vec3] =
  let (a,b)=(box(1.1,2.2,1.0),box(1,0.6,2.4))
  for i in 0..7:result.add a[i]*(1-r)+b[i]*r

let van=Held(at:moveBy(0,1,6),size:vec3(2,2.4,5.6),mass:2900,grip:vec3(0,1.2,-2.7),base:3.4,track:1.7)
let s=swingRound(2,moveBy(0,0.3,0),vec3(0,-1,13),vec3(0,0.6,0),18_000,van,arm=2.3,hold=0.95,faces=vec3(0,0,-60),outline)
echo "lets go at ",s.letGo,", down at ",s.roll.stop,", van leaves at ",s.load.velocity," turning ",s.load.spin

# It lets go when told, still changing, and is the new shape and facing back when it stops.
doAssert abs(s.letGo-2.95)<0.01 and s.roll.stop>s.letGo
doAssert s.roll.roundAt(2)==0 and s.roll.roundAt(s.roll.stop)==1
doAssert s.roll.roundAt(s.letGo)<0.6
let nose=s.roll.at(s.roll.stop).aim(vec3(0,0,1))
doAssert nose[2]< -0.95 and abs(nose[1])<0.02,$nose[2]

# Nothing jumps, nothing sinks in, and the change never runs backwards.
var before=s.roll.at(2)
var (van0,way,most)=(s.tow(2),0'f32,0'f32)
var t=2'f32
while t<s.roll.stop:
  t+=1'f32/120
  let p=s.roll.at(t)
  let mid=vec3(0,1.5,0)
  doAssert length(p.point(mid)-before.point(mid))<0.35
  for q in outline(s.roll.roundAt(t)):doAssert p.point(q)[1]> -0.08,$t
  doAssert s.roll.roundAt(t)>=way
  way=s.roll.roundAt(t)
  if t<s.letGo:
    doAssert length(s.tow(t).translationPart-van0.translationPart)<0.25
    van0=s.tow(t)
    most=max(most,s.pull(t))
  before=p

# The van is dragged and flung by the hand, and the hand is empty afterwards.
doAssert most>5000 and s.pull(s.letGo+0.01)==0
doAssert length(s.load.velocity)>3 and abs(s.load.velocity[1])<1e-4
doAssert length(s.load.at.translationPart-van.at.translationPart)>1

doAssertRaises(ValueError):
  discard swingRound(2,moveBy(0,0,0),vec3(0,0,13),vec3(0,0,0),18_000,van,2.3,0.95,vec3(0,0,-60),(proc(r:float32):seq[Vec3]=box(1,1,1)[0..int(r*7)]))
echo "swinground ok"
