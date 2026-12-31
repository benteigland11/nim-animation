## Offline. A body that folds while it rolls keeps its momentum, obeys the ground and
## comes to rest as the new shape.
import std/math
import sculpt/[compose,brawl,tumblefold]

func rx(d:float32):Pose=pitch(radians(d*Turn/360))
func ry(d:float32):Pose=yaw(radians(d*Turn/360))

func box(x,y,z:float32,lift=0'f32):seq[Vec3] =
  for i in 0..7:
    result.add vec3((if (i and 1)>0:x else: -x),(if (i and 2)>0:y else: -y)+lift,(if (i and 4)>0:z else: -z))

# A tall thing tucks into a ball and opens out long and low.
# Its frame sits on the road once it has landed, so its middle is 0.6 up.
let shapes=[box(1,2.6,0.8,0.6),box(1,1.1,1.1,0.6),box(1,0.6,2.2,0.6)]
let middle=vec3(0,0.6,0)
proc outline(r:float32):seq[Vec3] =
  let s=r*2
  let k=min(int(s),1)
  for i in 0..7:result.add shapes[k][i]*(1-(s-k.float32))+shapes[k+1][i]*(s-k.float32)

let spin=vec3(2,0,0)
let start=moveBy(0,4,0)*rx(100)*moveBy(0,-0.6,0)
let lands=moveBy(0,0,0)
let m=tumble(1,start,vec3(0,0,6),spin,lands,outline)
echo "turned ",m.turned," in ",m.stop-m.start," s, pushed ",m.push,", ",m.slaps.len," slaps"

# It carries on the way it was spinning, and starts and ends where it should.
doAssert abs(m.turned-260)<0.5
doAssert length(m.at(1).point(middle)-vec3(0,4,0))<0.02
doAssert m.roundAt(0)==0 and m.roundAt(m.stop)==1
let last=m.at(m.stop)
doAssert length(last.aim(vec3(0,1,0))-vec3(0,1,0))<0.03
doAssert length(last.aim(vec3(0,0,1))-vec3(0,0,1))<0.03
# Friction only ever slows it. It is still travelling when it lands on its wheels.
doAssert m.velocity[2]>0.5 and m.velocity[2]<6
doAssert m.slaps.len>=1

# Falls under gravity until something touches, never sinks in, never jumps.
var before=m.at(1)
var t=1'f32
var lowest=1e9'f32
while t<m.stop:
  t+=1'f32/120
  let p=m.at(t)
  doAssert length(p.point(middle)-before.point(middle))<0.35
  for q in outline(m.roundAt(t)):lowest=min(lowest,p.point(q)[1])
  before=p
echo "lowest corner ",lowest
doAssert lowest> -0.15
doAssert abs(m.at(1.1).point(middle)[1]-(4-0.5*9.81*0.01))<0.05

# The shorter way back is refused: spinning the other way takes the other way round.
let back=start.wayRound(lands,vec3(-1,0,0))
doAssert abs(back.angle*180/PI.float32-100)<0.5
doAssert length(spinBetween(moveBy(0,0,0),ry(9),0.1)-vec3(0,PI.float32/2,0))<0.01

# A plank that barely gets over its own end hangs there. A good throw does not.
let plank=tumble(0,moveBy(0,2.7,0)*rx(200),vec3(0,0,0),vec3(0.5,0,0),lands,(proc(r:float32):seq[Vec3]=box(1,2.6*(1-r)+0.6*r,0.8+1.4*r)),longest=8)
echo "hangs ",m.hangs," thrown, ",plank.hangs," toppled"
doAssert m.hangs<0.25 and plank.hangs>m.hangs+0.1

# Too little to roll with says so.
var refused=false
try:discard tumble(0,start,vec3(0,0,0),vec3(0.01,0,0),lands,(proc(r:float32):seq[Vec3]=box(1,0.2,6)),hardest=0.2)
except ValueError:refused=true
doAssert refused
# Something heavy crushes what it stands on and does not leave the road again.
proc hops(lift:float32):float32 =
  let q=tumble(1,start,vec3(0,0,9),spin*1.6'f32,lands,outline,lift=lift)
  var t=q.slaps[0].t
  while t<q.stop:
    t+=1'f32/120
    let p=q.at(t)
    var low=1e9'f32
    for c in outline(q.roundAt(t)):low=min(low,p.point(c)[1])
    result=max(result,low)
let (free,held)=(hops(1e6),hops(1))
echo "clears the road by ",free,", held to ",held
doAssert held<=free+1e-4 and held<0.12

# A panel swings half a metre under its feet. All of it goes up with the panel, gently, and
# is back where it was afterwards.
proc dips(t:float32):float32= -0.5'f32*smoothstep(1.2,1.4,t)*(1-smoothstep(1.6,1.8,t))
let up=dips.rides(1,2)
var last0=0'f32
for i in 0..240:
  let t=0.9'f32+i.float32*0.005'f32
  doAssert dips(t)+up.at(t)> -0.005 and up.at(t)>=0,$t
  doAssert abs(up.at(t)-last0)<0.03
  last0=up.at(t)
doAssert up.at(0.99)==0 and up.at(2.01)==0 and up.at(1.5)>0.49
# Told to, it comes down as well, and stays down until its window shuts.
let settled=(proc(t:float32):float32=0.06'f32).rides(1,2,down=true)
doAssert abs(settled.at(1.5)+0.06)<1e-4 and abs(settled.at(1.999)+0.06)<1e-3 and settled.at(1)==0
doAssert Ride().at(3)==0
doAssertRaises(ValueError):discard dips.rides(2,1)

# An outline is only roughly the shape. What is drawn is put on the road afterwards.
var rough=tracked(0,@[0'f32,0.5,1],@[moveBy(0,0,0),moveBy(0,0,0),moveBy(0,0,0)],@[],vec3(0,0,0),0)
rough.grounded(proc(t:float32):float32= -0.2'f32)
doAssert abs(rough.at(rough.stop).translationPart[1]-0.2)<1e-3
echo "tumblefold ok"
