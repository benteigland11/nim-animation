## One local pass per trail. Bake in world metres and physical seconds,
## then replay independently of the driver, camera and shutter order.
import std/math
import ./motion
export motion

type
  WakeTrail* = object
    times:seq[float32]
    points:seq[Vec3]
  WakeImpulse* = object
    time*,strength*:float32
    along*,outward*:Vec3
  LooseItem* = object
    origin,drift:Vec3
    release,span,height,phase,turn:float32

func tracePass*(trail:var WakeTrail,t:float32,position:Vec3) =
  ## Start a fresh trail across teleports or skipped time.
  if not isFinite(position) or not isFinite(t) or
      (trail.times.len>0 and t<=trail.times[^1]):
    raise newException(ValueError,"Expected finite, consecutive wake samples")
  trail.times.add t
  trail.points.add position

func wakeAt*(trail:WakeTrail,origin:Vec3,radius,fullSpeed:float32):WakeImpulse =
  ## Project onto the swept segments, including height. Take the strongest
  ## local pass. A stationary object or distant flyover delivers no kick.
  if not (isFinite(origin) and radius>0 and fullSpeed>0 and radius+fullSpeed<Inf):
    raise newException(ValueError,"Invalid wake radius, speed or origin")
  for i in 1..<trail.points.len:
    let delta=trail.points[i]-trail.points[i-1]
    let d2=dot(delta,delta)
    if d2<1e-10:continue
    let separation=origin-trail.points[i-1]
    let u=clamp(dot(separation,delta)/d2,0'f32,1'f32)
    let radial=separation-delta*u
    let falloff=1-dot(radial,radial)/(radius*radius)
    if falloff<=0:continue
    let dt=trail.times[i]-trail.times[i-1]
    let speed=sqrt(d2)/dt
    let strength=falloff*min(1'f32,speed/fullSpeed)
    if strength<=result.strength:continue
    let forward=delta*(1/sqrt(d2))
    let side=vec3(forward[2],0,-forward[0])
    let crosswind=dot(radial,side)
    result=WakeImpulse(time:trail.times[i-1]+u*dt,strength:strength,
      along:vec3(forward[0],0,forward[2]),outward:side*clamp(crosswind,-1'f32,1'f32))

func scatterItem*(hit:WakeImpulse,origin:Vec3,seed:Variation,
                  lift=1.5'f32,carry=6'f32,spread=2.5'f32,hang=1.9'f32):LooseItem =
  ## Peak lift, forward carry, lateral spread in metres and hang in seconds
  ## at unit strength. Preserve a stable resting pose before and after.
  if not (isFinite(origin) and isFinite(hit.time) and isFinite(hit.along) and
      isFinite(hit.outward) and hit.strength in 0'f32..1'f32 and lift>=0 and
      hang>0 and lift+abs(carry)+abs(spread)+hang<Inf):
    raise newException(ValueError,"Invalid loose item")
  let k=hit.strength
  result.origin=origin
  result.release=hit.time+seed.draw(0,0.015,0.115)
  result.span=hang*seed.draw(1,0.78,1.24)*(0.45+0.55*k)
  result.height=lift*k*seed.draw(2,0.63,1.15)
  result.drift=(hit.along*(carry*seed.draw(3,0.67,1.15))+
                hit.outward*(spread*seed.draw(4,0.55,1.1)))*k
  result.phase=seed.draw(5,0,6.28)
  result.turn=seed.draw(6,15,38)*k

func tumbleAt*(item:LooseItem,t:float32):Pose =
  if not isFinite(t) or item.span<=0:raise newException(ValueError,"Invalid wake time or item")
  let u=clamp((t-item.release)/item.span,0'f32,1'f32)
  let gust=4*u*(1-u)
  let flap=item.phase+u*item.turn
  let amp=gust*item.height
  let p=item.origin+item.drift*(u*(2-u))+vec3(0.15*sin(flap),1+0.08*cos(flap),0)*amp
  let tilt=min(gust*1.4,amp*3)
  moveBy(p[0],p[1],p[2])*yaw(radians(flap*0.63))*
    pitch(radians(tilt*sin(flap)))*roll(radians(tilt*cos(flap*0.6)))

type
  WakePatch* = object
    count:int
    first,last,center,inner,outer,radius,speed:float32
  WakeScatter* = seq[tuple[item:LooseItem,size:float32]]

func wakePatch*(count:int,first,last,center,inner,outer,radius,speed:float32):WakePatch =
  ## Two strips beside a +Z street. All coordinates in metres. Set the
  ## centre X and the inner and outer offsets, then radius and full m/s.
  if not (count>0 and last>first and inner>=0 and outer>=inner and radius>0 and
          speed>0 and abs(first)+abs(last)+abs(center)+outer+radius+speed<Inf):
    raise newException(ValueError,"Invalid wake patch")
  WakePatch(count:count,first:first,last:last,center:center,inner:inner,
            outer:outer,radius:radius,speed:speed)

func scatterStrip*(items:var WakeScatter,trail:WakeTrail,patch:static[WakePatch],
                   seed:uint32,firstIndex:int,floor,minSize,maxSize:float32) =
  ## Compile each placement block once. A separate index range per block
  ## keeps nearby scatter stable when another street is redressed.
  if not (firstIndex>=0 and minSize>0 and maxSize>=minSize and isFinite(maxSize) and
          isFinite(floor)):raise newException(ValueError,"Invalid scatter scale or seed index")
  for i in 0..<patch.count:
    let key=variation(seed,firstIndex+i)
    let side=if i mod 2==0:1'f32 else: -1'f32
    let pos=vec3(patch.center+side*key.draw(7,patch.inner,patch.outer),
                 floor,key.draw(8,patch.first,patch.last))
    let hit=trail.wakeAt(pos,patch.radius,patch.speed)
    items.add (hit.scatterItem(pos,key),key.draw(9,minSize,maxSize))
