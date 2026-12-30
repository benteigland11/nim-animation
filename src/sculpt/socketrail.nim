## Rehearse a carriage in one parent frame. The rail gives its route,
## a separate track times the turn, and live sockets supply both ends.
import ./[motion,forms,surface]
export motion

type
  SocketRail* = object
    path:Rail[Local]
    rotation:Track[Vec3]
    release,seat:float32
    indexed:bool
    feed:Track[float32]
    detent:float32
  Carriage* = object
    pose*:Pose
    progress*:float32
    atDetent*:bool

func socketRail*(release,seat:float32,knots:openArray[Point[Local]],
                 rotation:Track[Vec3]):SocketRail =
  ## Times in seconds. Rotation keys are pitch, yaw, roll in degrees.
  ## The rail is a nominal open route. Both sockets use its local frame.
  if not isFinite(release) or not isFinite(seat) or seat<=release:
    raise newException(ValueError,"Socket rail needs an increasing time interval")
  discard rotation.at(seconds(release))
  SocketRail(path:rail(knots),rotation:rotation,release:release,seat:seat)

func indexedFeed*(plan:SocketRail,catchAt,restart,detent:float32):SocketRail =
  ## Drive into a positive stop, hold the local pose, then run out to the
  ## seat. Times in seconds, detent as fraction of total rail travel.
  if not (plan.release<catchAt and catchAt<restart and restart<plan.seat and
          detent>0 and detent<1):
    raise newException(ValueError,"Expected release < catch < restart < seat and an interior detent")
  result=plan
  result.indexed=true
  result.detent=detent
  result.feed=track(cue(seconds(plan.release),0'f32,linear),
    cue(seconds(catchAt),detent,hold),cue(seconds(restart),detent,linear),
    cue(seconds(plan.seat),1'f32))

func carriageAt*(plan:SocketRail,time:Seconds,sourceShift=vec3(0,0,0),
                 targetShift=vec3(0,0,0)):Carriage =
  ## Offsets from the nominal first and last knots, sampled at this instant.
  ## Standard travel eases in and out. Indexed travel stops sharply.
  let t=time.toFloat32
  if not isFinite(t) or not isFinite(sourceShift) or not isFinite(targetShift) or
     plan.seat<=plan.release:
    raise newException(ValueError,"Invalid carriage sample")
  let u=if plan.indexed:plan.feed.at(time) else:smoothstep(plan.release,plan.seat,t)
  result.atDetent=plan.indexed and u==plan.detent
  let p=plan.path.travel(u).rawVec3+lerp(sourceShift,targetShift,u)
  let driven=if plan.indexed:plan.release+(plan.seat-plan.release)*u else:t
  let a=plan.rotation.at(seconds(clamp(driven,plan.release,plan.seat)))*(Turn/360)
  result.progress=u
  result.pose=moveBy(p[0],p[1],p[2])*yaw(radians(a[1]))*roll(radians(a[2]))*pitch(radians(a[0]))

from ./industrial import stopRecoil

type
  PawlStroke* = object
    travel:Track[float32]
    lock:Seconds

func pawlBank*(count:static[int],first,openFor,dwell,closeFor,lag:Seconds):array[count,PawlStroke] =
  ## Stagger a bank of spring-loaded catches. One track drives each part.
  ## Its last cue also supplies the recoil origin and the sound contact.
  static:doAssert count>0
  if min(openFor.toFloat32,closeFor.toFloat32)<=0 or
     min(dwell.toFloat32,lag.toFloat32)<0:
    raise newException(ValueError,"Expected positive travel and nonnegative dwell and stagger")
  for i in 0..<count:
    let start=first.toFloat32+i.float32*lag.toFloat32
    let rise=start+openFor.toFloat32
    let snap=rise+dwell.toFloat32
    let stop=seconds(snap+closeFor.toFloat32)
    let feed=if dwell.toFloat32==0:
               track(cue(seconds(start),0'f32,smooth),cue(seconds(rise),1'f32,linear),cue(stop,0'f32))
             else:
               track(cue(seconds(start),0'f32,smooth),cue(seconds(rise),1'f32,hold),
                     cue(seconds(snap),1'f32,linear),cue(stop,0'f32))
    result[i]=PawlStroke(travel:feed,lock:stop)

func opening*(stroke:PawlStroke,t:Seconds):float32 =
  ## Fraction open. Small positive bounce off the closed stop.
  stroke.travel.at(t)+0.105*abs(stopRecoil(t.toFloat32-stroke.lock.toFloat32,6.5,22))

func lockedBetween*(stroke:PawlStroke,before,now:Seconds):bool =
  before.toFloat32<stroke.lock.toFloat32 and now.toFloat32>=stroke.lock.toFloat32

type PanelPeel* = object
  ## A panel first slides clear of its neighbours, then rotates about a
  ## moving hinge and docks. All geometry below the panel inherits this pose.
  hinge:Vec3
  offset,angles:Track[Vec3]
  seat:Seconds

func panelPeel*(start,clear,seat:Seconds,hinge,withdraw,dock,turn:Vec3):PanelPeel =
  ## Coordinates are relative to the closed parent, turn is XYZ in degrees.
  ## Use the edit clock when a powered subsystem runs during a body hold.
  if not isFinite(hinge):raise newException(ValueError,"Invalid panel hinge")
  let zero=vec3(0,0,0)
  result.hinge=hinge
  result.seat=seat
  result.offset=track(cue(start,zero,linear),cue(clear,withdraw),cue(seat,dock))
  result.angles=track(cue(clear,zero),cue(seat,turn))

func pivotAt*(plan:PanelPeel,t:Seconds):Vec3 =
  ## Position a linkage or the contact sound at the moving hinge.
  plan.hinge+plan.offset.at(t)

func peelAt*(plan:PanelPeel,t:Seconds):Pose =
  let h=plan.hinge
  let p=plan.pivotAt(t)
  let a=plan.angles.at(t)*(Turn/360)
  moveBy(p[0],p[1],p[2])*yaw(radians(a[1]))*roll(radians(a[2]))*
    pitch(radians(a[0]))*moveBy(-h[0],-h[1],-h[2])

func seatedBetween*(plan:PanelPeel,before,now:Seconds):bool =
  before.toFloat32<plan.seat.toFloat32 and now.toFloat32>=plan.seat.toFloat32

type
  PinnedSlide* = object
    ## A carriage with two rows of pin bores, one stroke apart.
    lift,pull:Track[float32]
  SlideSample* = object
    travel*,withdrawal*:float32

func pinnedSlide*(stroke,engagement,clearance:float32,
                  unlock,clear,depart,arrive,insert,locked:Seconds):PinnedSlide =
  ## All dimensions in metres. Full withdrawal is maintained throughout
  ## travel. Stagger opposing pins by giving them the same travel window.
  if not (min(stroke,min(engagement,clearance))>0 and
          isFinite(stroke+engagement+clearance) and
          clear.toFloat32<=depart.toFloat32 and arrive.toFloat32<=insert.toFloat32):
    raise newException(ValueError,"Slide must stay pinned until release and stop before insertion")
  let outboard=engagement+clearance
  result.pull=track(cue(unlock,0'f32),cue(clear,outboard,hold),
                    cue(insert,outboard),cue(locked,0'f32))
  result.lift=track(cue(depart,0'f32),cue(arrive,stroke))

func slideAt*(plan:PinnedSlide,t:Seconds):SlideSample =
  SlideSample(travel:plan.lift.at(t),withdrawal:plan.pull.at(t))

import ../../cg/modeling_actuator_cascade_nim/src/actuator_cascade_lib
export ActuatorCascade, StrokeWindow, actuatorCascade

template driveBank*(first, last, overlap, effort: untyped): untyped =
  ## Lower a constant bank to a fixed array of release and seat times.
  ## Effort is relative travel / speed. At 0 overlap each drive waits
  ## for the previous seat, at 1 they all release together.
  block:
    const schedule = actuatorCascade(first, last, overlap, effort)
    schedule

func cascadeAt*[N:static[int]](bank:ActuatorCascade[N], t:Seconds,
                              rest, closed:float32):array[N,float32] =
  ## Map the independent linear feeds to an existing actuator's local clock.
  for i, stroke in bank:
    result[i] = lerp(rest, closed, stroke.travelAt(t.toFloat32))

type ShuttleBank*[N:static[int]] = object
  ## Every plate has its own outward and return stroke. Keep the actual
  ## release and impact times available to the sound department.
  outward*,inward*:ActuatorCascade[N]

func shuttleBank*[N:static[int]](outward,inward:ActuatorCascade[N],
                                 reverseReturn=false):ShuttleBank[N] =
  ## Pair two driveBank schedules at compile time. A slow plate may still
  ## be lifting while a faster neighbour has already started home.
  for i in 0..<N:
    let lift=outward[i]
    let seat=inward[if reverseReturn:N-1-i else:i]
    if not (lift.release<lift.seat and lift.seat<=seat.release and
            seat.release<seat.seat and seat.seat-lift.release<Inf):
      raise newException(ValueError,"Shuttle must lift before returning to its seat")
    result.outward[i]=lift
    result.inward[i]=seat

func opening*[N:static[int]](bank:ShuttleBank[N],i:int,t:Seconds):float32 =
  ## Keep recoil local to the plate. Never shake its parent carriage.
  let now=t.toFloat32
  let seat=bank.inward[i]
  bank.outward[i].travelAt(now)-seat.travelAt(now)+
    0.085'f32*abs(stopRecoil(now-seat.seat,7.4,23))

func nestedBank*[N,K:static[int]](carriers:ShuttleBank[N],
    outward,inward:array[K,float32],overlap,delay:float32):array[N,ShuttleBank[K]] =
  ## Fit K local drives to each parent's two strokes, trailing by delay
  ## seconds. Rotate the effort pattern per carrier and reverse the return
  ## order. Each row stays indexable by physical slot in both directions.
  static: doAssert K>0 and N>0
  if not (delay>=0 and delay<Inf):
    raise newException(ValueError,"Expected a finite nonnegative follower delay")
  for row in 0..<N:
    let lift=carriers.outward[row]
    let seat=carriers.inward[row]
    var rise,fall:array[K,float32]
    for slot in 0..<K:
      rise[slot]=outward[(row+slot) mod K]
      fall[slot]=inward[(K-row mod K+slot) mod K]
    result[row]=shuttleBank(
      actuatorCascade(lift.release+delay,lift.seat+delay,overlap,rise),
      actuatorCascade(seat.release+delay,seat.seat+delay,overlap,fall),true)
