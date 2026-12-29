## Finite scene marks around a forward, momentum-driven walk. All body
## solves run once at 480 Hz. Playback is random access on the scene clock.
import std/math
import ./[blocking,recovery]
export blocking

type
  RouteMode* {.pure.} = enum dynamic, marked, inherit
  CornerPass* = object
    corner:Vec3
    along,clearance:float32
  Curve = object
    first,span,width,depth:float32
    arc:array[129,float32]
  Landing = tuple[at:Tick,point:Point[World]]
  SupportSignal = tuple[load,advance:float32]
  SceneRoute* = ref object
    arrival,launch,settle:Tick
    before,after:Approach
    events:seq[Landing]
    motion:BalanceTake
    response:seq[SupportSignal]
    rig:SkeletalTake
    origin:Pose
    style:WalkStyle
    distance:float32
    curve:Curve
    forward:Vec3
    # Local lift and contact times, with the fixed-foot correction at landing.
    swings:seq[tuple[first,last:int64,side:int,offset:Vec3]]

func roundPast*(corner:Vec3,along:float32,clearance=0.28'f32):CornerPass =
  ## A furniture corner in floor space, the aisle yaw and the minimum
  ## centreline radius. The same declaration works in either direction.
  if not isFinite(corner) or corner[1]!=0 or not isFinite(along) or
      not (clearance>0 and isFinite(clearance)):
    raise newException(ValueError,"Expected a floor corner, aisle heading and positive clearance")
  CornerPass(corner:corner,along:along,clearance:clearance)

func rotate(v:Vec3,a:float32):Vec3 =
  let c=cos(a)
  let s=sin(a)
  vec3(c*v[0]+s*v[2],v[1],c*v[2]-s*v[0])

func guide(c:Curve,z:float32):tuple[point:Vec3,yaw:float32] =
  # Quintic with zero slope and curvature at both tangencies.
  let u=clamp((z-c.first)/c.span,0'f32,1'f32)
  let x=c.width*u*u*u*(10+u*(6*u-15))
  let slope=30*c.width*u*u*(1-u)*(1-u)/c.span
  (vec3(x,0,z),arctan(slope))

func bend(line,edge:Vec3,radius:float32):Curve =
  # Work from the aisle end, even for the return journey. Find the
  # longest transition that clears the corner, then measure arc length.
  let reverse=abs(edge[0])<abs(edge[0]-line[0])
  let depth=line[2]
  let corner=if reverse:line-edge else:edge
  if depth<=0 or corner[2]<=0 or corner[2]>=depth or abs(corner[0])<radius or
      abs(line[0])<0.001 or corner[0]/line[0] notin 0'f32..1'f32:
    raise newException(ValueError,"Expected the aisle and destination on opposite sides of the corner")
  var c=Curve(width:line[0])
  func clears(c:Curve):bool =
    # Only longitudinal stations within a radius can touch the corner.
    for i in 0..64:
      let z=clamp(corner[2]+radius*(i.float32/32-1),0'f32,depth)
      if length(c.guide(z).point-corner)<radius+0.0001:return false
    true
  var lo=0'f32
  var hi=depth
  for i in 0..<20:
    c.span=(lo+hi)*0.5
    c.first=depth-c.span
    if c.clears:lo=c.span
    else:hi=c.span
  if lo<2*abs(line[0]):
    raise newException(ValueError,"Insufficient room to round the corner in stride")
  c.span=lo
  c.first=if reverse:0'f32 else:depth-lo
  var last=vec3(0,0,0)
  for i in 1..c.arc.high:
    let z=depth*i.float32/c.arc.high.float32
    let p=c.guide(z).point
    c.arc[i]=c.arc[i-1]+length(p-last)
    last=p
  c.depth=depth
  c

func onPath(c:Curve,p:Vec3):tuple[point:Vec3,yaw:float32] =
  if c.span==0:return (p,0'f32)
  let s=p[2]
  var z=s
  if s>=c.arc[^1]:z=c.depth+(s-c.arc[^1])
  elif s>0:
    var lo=0
    var hi=c.arc.high
    while hi-lo>1:
      let mid=(hi+lo) div 2
      if c.arc[mid]<s:lo=mid
      else:hi=mid
    z=c.depth*(lo.float32+(s-c.arc[lo])/(c.arc[hi]-c.arc[lo]))/c.arc.high.float32
  let frame=c.guide(z)
  (frame.point+rotate(vec3(p[0],p[1],0),frame.yaw),frame.yaw)

func initialDirection*(r:SceneRoute):Vec3 =
  ## Approach direction for a pickup made before rounding the end.
  r.forward

func stepCount*(r:SceneRoute):int=r.events.len
func arrivalTick*(r:SceneRoute):Tick=r.arrival
func event(r:SceneRoute,i:int):Landing =
  if i notin 1..r.events.len:raise newException(ValueError,"Unknown scene step")
  r.events[i-1]
func landing*(r:SceneRoute,i:int):Tick=r.event(i).at
func footfall*(r:SceneRoute,i:int):Point[World]=r.event(i).point

func sole(i:int):Vec3=vec3((2*i.float32-1)*0.134,0,0)

func ramp(n,a,b:int64):float32 =
  ease(0,1,(n-a).float32/(b-a).float32)

# Compile a symmetric smoothing window for the support signal. The scene
# clock is fixed at 48 kHz. Neither the kernel nor the route is per-camera.
func pressureWindow(radius:static int):array[2*radius+1,float32] =
  var total=0'f32
  for i in -radius..radius:
    let weight=1+cos(PI.float32*i.float32/(radius+1).float32)
    result[i+radius]=weight
    total+=weight
  for w in result.mitems:w/=total

const
  pressureRadius=12
  pressureWeights=pressureWindow(pressureRadius)
  responseTicks=400'i64 # 120 Hz, one sample per four physics steps

func feetAt(r:SceneRoute,n:int64,frame:BalanceSample):array[2,Vec3] =
  ## Correct the entry and closing strides once for both pose and pressure.
  result=frame.soles
  let last=r.swings.high
  let initial=r.motion.balanceAt(Tick(0)).soles
  for i in 0..1:
    let firstStep=r.swings[1-i]
    let endStep=r.swings[last-int(i!=r.swings[last].side)]
    let open=1-ramp(n,firstStep.first,firstStep.last)
    let close=ramp(n,endStep.first,endStep.last)
    result[i]=result[i]+(sole(i)-initial[i])*open+endStep.offset*close

proc bakeResponse(r:SceneRoute) =
  # Both signals are signed left minus right, including the closing step.
  let stop=r.swings[^1].last
  let last=int((stop+responseTicks-1) div responseTicks)
  var raw=newSeq[SupportSignal](last+1)
  for j in 0..last:
    let n=min(stop,j.int64*responseTicks)
    let f=r.motion.balanceAt(Tick(n))
    let feet=r.feetAt(n,f)
    let force=f.normal[0]+f.normal[1]
    let load=if force>0:(f.normal[1]-f.normal[0])/force else:0.0
    raw[j]=(load.float32,feet[1][2]-feet[0][2])
  r.response=newSeq[SupportSignal](raw.len)
  for j in 0..last:
    for i,w in pressureWeights:
      let sample=raw[clamp(j+i-pressureRadius,0,last)]
      r.response[j].load+=sample.load*w
      r.response[j].advance+=sample.advance*w

func signalAt(r:SceneRoute,n:int64):SupportSignal =
  let tick=clamp(n,0'i64,r.swings[^1].last)
  let i=int(tick div responseTicks)
  let u=(tick mod responseTicks).float32/responseTicks.float32
  let a=r.response[i]
  let b=r.response[min(i+1,r.response.high)]
  (a.load*(1-u)+b.load*u,a.advance*(1-u)+b.advance*u)

func approachBeat*(r:SceneRoute,t:Tick):WalkBeat =
  if r.motion==nil or (r.before.stepCount>0 and int64(t)<int64(r.launch)):
    return r.before.approachBeat(t)
  if int64(t)>=int64(r.settle) and int64(r.arrival)>int64(r.settle):
    return r.after.approachBeat(t)
  let n=clamp(int64(t)-int64(r.launch),0'i64,int64(r.settle)-int64(r.launch))
  let sample=Tick(min(n,r.swings[^1].last))
  let frame=r.motion.balanceAt(sample)
  result=r.rig.drivenBeat(sample)
  let feet=r.feetAt(n,frame)
  let last=r.swings.high
  let endMark=vec3(0,0,r.distance)
  let enter=ramp(n,0,18000)
  let brake=ramp(n,r.swings[last-1].last-3600,r.swings[last].last)
  let release=ramp(n,r.swings[last-1].last,int64(r.settle)-int64(r.launch))
  let moving=enter*(1-release)
  let original=result.stance
  var pose=Stance().bodyAccent(moving,original)
  for i in 0..1:
    pose.shoulders[i]=blendShoulder(ShoulderPose(),original.shoulders[i],moving)
  let p=result.gait.pelvis
  # Round the approach to the stop before blending out the final step.
  # Otherwise a forward-only controller crosses the mark and rocks back.
  let room=min(0.18'f32,r.distance*0.5)
  let left=r.distance-p[2]*enter
  let ahead=if left>=room:left else:pow(max(0'f32,left+room),2)/(4*room)
  let (lead,lag)=r.style.stepDelays
  let shift=r.style.carryWeight(pose,moving,r.signalAt(n).load,
    r.signalAt(n+lead).advance,r.signalAt(n+lead-lag).advance)
  let hip=endMark+vec3(p[0]*enter+shift,0,-ahead)*(1-brake)
  let drop=0.012'f32+moving*(r.style.thigh+r.style.shin+ankleHeight-p[1]-0.012)
  let mid=(feet[0]+feet[1])*0.5
  # Keep the working coordinates close to the actor for cloth and arm IK.
  let center=vec3(mid[0],0,mid[2])
  var pitch=frame.pitch
  let closeStep=r.swings[last]
  let flat=ramp(n,closeStep.first,closeStep.last)
  pitch[closeStep.side]*=1-flat
  if n>=closeStep.last:pitch=[0'f32,0'f32]
  let transfer=1-ramp(n,closeStep.last,int64(r.settle)-int64(r.launch))
  var share=0.5'f32+(result.gait.legs[1].support-0.5)*transfer
  if feet[0][1]>0:share=1
  if feet[1][1]>0:share=0
  var mount=r.origin*translation[Local,Local](center)
  var marks=[feet[0]-center,feet[1]-center]
  var offset=hip-center
  var headings:array[2,float32]
  if r.curve.span>0:
    # Map soles by their own distance, so a planted contact never moves
    # with the root. Roll each shoe about its own heel or toe in that frame.
    let base=r.curve.onPath(hip)
    let yawNow=base.yaw
    let root=vec3(base.point[0],0,base.point[2])
    for i in 0..1:
      let foot=r.curve.onPath(feet[i])
      marks[i]=rotate(foot.point-root,-yawNow)
      headings[i]=foot.yaw-yawNow
    offset=(marks[0]+marks[1])*(-0.5)
    mount=r.origin*translation[Local,Local](root)*yaw(radians(yawNow))
    # The ribs anticipate the change of course, the pelvis follows.
    let look=0.24'f32*(r.style.thigh+r.style.shin)
    let leadYaw=r.curve.onPath(hip+vec3(0,0,look)).yaw-yawNow
    pose.turn+=moving*0.68*leadYaw
    pose.pelvicTurn+=moving*0.18*leadYaw
  let local=r.style.plantedBeat(marks,pose,share,
    drop,-offset[2],phase=frame.stridePhase.float32*2*PI.float32,
    hang=0.35*moving,pelvisMix=0.5,lateralOffset=offset[0],solePitch=pitch,soleHeading=headings)
  result.stance=local.stance
  result.lift=local.lift
  result.gait=local.gait
  result.placement=mount
  result.wristWeight*=moving
  result.supportDrive*=moving

func sceneRoute*(style:WalkStyle,build:TorsoBuild,origin,stop:Vec3,heading,facing:float32,
                 start:Tick,obstacles:openArray[KeepOut]=[],mode=RouteMode.dynamic,
                 collecting=false,around=CornerPass()):SceneRoute =
  ## Route in world metres. Plan separately directed pivots at either end.
  let line=stop-origin
  let scale=style.stageScale
  let metres=length(line)
  if not isFinite(origin) or not isFinite(stop) or origin[1]!=0 or stop[1]!=0 or
      not isFinite(heading) or not isFinite(facing) or int64(start)<0 or not (scale>0):
    raise newException(ValueError,"Invalid scene route")
  let r=SceneRoute(style:style,launch:start)
  proc appendTurn(r:SceneRoute,path:Approach) =
    for i in 1..path.stepCount:r.events.add (path.landing(i),path.footfall(i))
  r.forward=if metres>0:unit(line) else:rotate(vec3(0,0,1),heading)
  if mode==RouteMode.marked or metres<0.00001:
    if around.clearance>0:raise newException(ValueError,"Rounding requires a moving dynamic route")
    r.before=stagePath(style,origin,stop,heading,facing,start,obstacles,
      strideLimit=(if collecting:0.30'f32*scale else:0'f32))
    r.appendTurn(r.before)
    r.arrival=r.before.arrivalTick
    return r
  var bearing=arctan2(line[0],line[2])
  r.distance=metres/scale
  if around.clearance>0:
    bearing=around.along
    if rotate(line,-bearing)[2]<0:bearing+=PI.float32
    r.forward=rotate(vec3(0,0,1),bearing)
    r.curve=bend(rotate(line,-bearing)*(1/scale),rotate(around.corner-origin,-bearing)*(1/scale),
      around.clearance/scale)
    r.distance=r.curve.arc[^1]
  if abs(arctan2(sin(heading-bearing),cos(heading-bearing)))>0.00001:
    r.before=stagePath(style,origin,origin,heading,bearing,start,obstacles)
    r.appendTurn(r.before)
    r.launch=r.before.arrivalTick
  r.origin=translation[Local,Local](origin)*yaw(radians(bearing))*stretch(scale,scale,scale)
  let desired=clamp(style.walkingSpeed(if collecting:0.87'f32 else:1.02'f32),0.70'f32,1.12'f32)
  let count=max(1,int(round(r.distance/(desired*0.52))))
  if count>2000:raise newException(ValueError,"Route exceeds the stage")
  let speed=clamp(r.distance/(count.float32*0.52),0.60'f32,1.12'f32)
  let span=min(r.distance/count.float32,speed*0.52)
  let cycle=stepForSpan(span,style.thigh+style.shin)
  # Steer the pressure orbit and the first support with the actor's
  # track. The balance solver needs a wider base at rest. Only the
  # airborne shoe transitions between this and the directed stance.
  let width=clamp(style.stepWidth.float64,0.12,0.21)
  let intent=walkingIntent(style.manner,speed=speed.float64,width=width,cycle=cycle)
  func calm(t:Tick):Vec3=default(Vec3)
  let until=Tick(48000+(count+1)*28800)
  let take=dynamicWalk(calm,until,style,build,intent,balanceRules(width=max(0.14,width)))
  r.motion=take
  var first=0'i64
  var airborne=false
  for n in countup(0'i64,int64(take.lastBalanceTick),100'i64):
    let f=take.balanceAt(Tick(n))
    if f.phase==lost:raise newException(ValueError,"Dynamic walk lost support before the mark")
    if f.phase==stepping and not airborne:
      airborne=true
      first=n
    if f.steps<=r.swings.len:continue
    let i=1-f.foot
    var mark=f.soles[i]
    if f.steps>=count:mark=sole(i)+vec3(0,0,r.distance)
    r.swings.add (first,n,i,mark-f.soles[i])
    let landed=r.curve.onPath(mark)
    let heel=landed.point+rotate(vec3(0,0,-heelReach),landed.yaw+(2*i.float32-1)*footSplay)
    let pt=apply(r.origin,Point[Local](if f.steps==count+1:landed.point else:heel))
    r.events.add (Tick(int64(r.launch)+n),Point[World](pt.rawVec3))
    airborne=false
    if f.steps==count+1:break
  if r.swings.len!=count+1:raise newException(ValueError,"Walk could not reach the mark")
  r.bakeResponse()
  let lengthTicks=r.swings[^1].last
  func request(t:Tick):WalkBeat=take.recoveryBeat(style,t)
  r.rig=driveSkeleton(style,build,request,Tick(lengthTicks),take.recoveryMotors)
  r.settle=Tick(int64(r.launch)+lengthTicks+9600)
  r.arrival=r.settle
  if abs(arctan2(sin(facing-bearing),cos(facing-bearing)))>0.00001:
    r.after=stagePath(style,stop,stop,bearing,facing,r.settle,obstacles)
    r.appendTurn(r.after)
    r.arrival=r.after.arrivalTick
  for obstacle in obstacles:
    if not isFinite(obstacle.center) or not (obstacle.radius>0):
      raise newException(ValueError,"Invalid obstacle " & obstacle.name)
    for n in countup(int64(r.launch),int64(r.settle),500'i64):
      if r.approachBeat(Tick(n)).floorGap(obstacle)<0:
        raise newException(ValueError,"Route clips " & obstacle.name)
  r
