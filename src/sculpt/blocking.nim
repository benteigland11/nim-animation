## Plan in metres once. The feet, garment, hand and prop stay seekable across cuts.
import std/math
import ./[bodyaction,motion]
export bodyaction

type
  KeepOut* = object
    name*:string
    center*:Vec3
    radius*:float32
  Plant = object
    point:Vec3
    angle:float32
  Approach* = object
    style:WalkStyle
    start,arrival:Tick
    plants:seq[array[2,Plant]]
    side:int
    staged:bool
    facing:float32
    stop*:Vec3
  Pickup* = object
    approach*:Approach
    contact*:Tick
    target*:Vec3
    action:BodyAction
    handle:MotionIntent

const
  halfStance=0.134'f32
  stopFeet=[vec3(-halfStance,0,0),vec3(halfStance,0,0)]

func swivel(p:Vec3,a:float32):Vec3 =
  apply(yaw(radians(a)),Direction[Local](p)).rawVec3

func angleTo(a,b:float32):float32=arctan2(sin(b-a),cos(b-a))

func stepCount*(path:Approach):int=path.plants.high
func landing*(path:Approach,step:int):Tick =
  ## First touchdown is step 1. Event times are independent of shutter sampling.
  if step notin 1..path.stepCount:raise newException(ValueError,"Unknown step")
  let span=int64(path.arrival)-int64(path.start)
  Tick(int64(path.start)+int64(round(span.float64*(step.float64-0.10)/path.stepCount.float64)))

func approachBeat*(path:Approach,t:Tick):WalkBeat =
  let n=path.stepCount
  if n<1:raise newException(ValueError,"Missing approach")
  let frame=clamp((int64(t)-int64(path.start)).float32/
    (int64(path.arrival)-int64(path.start)).float32,0'f32,1'f32)*n.float32
  let k=min(int(frame),n-1)
  let u=frame-k.float32
  let side=(path.side+k) mod 2
  let start=path.plants[k]
  let finish=path.plants[k+1]
  let travel=clamp((u-0.10)/0.80,0'f32,1'f32)
  let swing=ease(0,1,travel)
  let load=ease(0,0.10,u)-ease(0.90,1,u)
  let sign=if side==0:1'f32 else: -1'f32
  let blend=ease(0,1,frame)*ease(0,1,n.float32-frame)
  let scale=path.style.stageScale
  var feet=start
  feet[side].point=soleMark(start[side].point,finish[side].point,travel,0.068*scale)
  feet[side].angle+=angleTo(start[side].angle,finish[side].angle)*swing
  let a=feet[0].angle+0.5*angleTo(feet[0].angle,feet[1].angle)
  # A straight swing cuts the inside of a bend. Pass the standing leg on
  # its own side, blending the widening away before the foot is loaded.
  let span=swivel(feet[1].point-feet[0].point,-a)
  let width=max(0'f32,0.28*scale-span[0])
  let pass=4*swing*(1-swing)
  feet[side].point=feet[side].point+swivel(vec3(-sign*width*pass,0,0),a)
  var center=(feet[0].point+feet[1].point)*0.5
  center[1]=0
  # Interpolate the hips through double support while each foot waits for
  # the other one. Following the instantaneous midpoint would stop every step.
  func mid(i:int):Vec3=(path.plants[i][0].point+path.plants[i][1].point)*0.5
  let before=if k==0:vec3(0,0,0) else:(mid(k+1)-mid(k-1))*0.5
  let after=if k+1==n:vec3(0,0,0) else:(mid(k+2)-mid(k))*0.5
  let smooth=mid(k)+(mid(k+1)-mid(k))*ease(0,1,u)+
    (before*(1-u)-after*u)*(u*(1-u))
  let correction=swivel(smooth-center,-a)*(1/scale)
  var local:array[2,Vec3]
  for i,f in feet:local[i]=swivel(f.point-center,-a)*(1/scale)
  var pose:Stance
  # The café pickup enters a prepared arm pose. A stage route joins
  # neutral hands at either end, including turns between two walks.
  if not path.staged:pose.arms[1-path.side].carry=0.09
  path.style.counterSwing(pose,path.style.manner,local[1][2]-local[0][2],blend)
  result=path.style.plantedBeat(local,pose,leftLoad=0.5+0.5*sign*load,
    drop=0.012+0.017*blend*(1-4*swing*(1-swing)),phase=frame*PI.float32,
    hang=0.25*blend,pelvisMix=0.5,back= -correction[2],
    lateralOffset=correction[0]+sign*0.042*sin(PI.float32*u)*(if path.staged:blend else:1'f32))
  for i,f in feet:result.gait.legs[i].heading=angleTo(a,f.angle)
  result.placement=translation[Local,Local](center)*yaw(radians(a))*result.placement

func footfall*(path:Approach,step:int):Point[World] =
  ## Use with landing to locate each sound once, independently of rendering.
  if step notin 1..path.stepCount:raise newException(ValueError,"Unknown step")
  Point[World](path.plants[step][(path.side+step-1) mod 2].point)

func floorGap*(w:WalkBeat,obstacle:KeepOut):float32 =
  ## Conservative standing body and shoe discs, not mesh collision detection.
  func gap(mark:Vec3,radius:float32):float32 =
    var v=apply(w.placement,Point[Local](mark)).rawVec3-obstacle.center
    v[1]=0
    length(v)-obstacle.radius-radius
  result=gap(w.gait.pelvis,0.24)
  for leg in w.gait.legs:result=min(result,gap(leg.ankle,0.20))

func planApproach*(style:WalkStyle,via:openArray[Vec3],stop:Vec3,facing:float32,
                   start,arrival:Tick,obstacles:openArray[KeepOut]=[],left=true):Approach =
  ## The first mark is the start. Supply intermediate waypoints in floor
  ## order and a final facing in radians from +Z. Obstacles verify the route.
  if via.len==0 or not isFinite(facing) or not isFinite(stop) or stop[1]!=0 or
      int64(start)<0 or int64(arrival)<=int64(start) or style.stageScale<=0:
    raise newException(ValueError,"Expected a floor route and time to walk")
  var marks:seq[Point[World]]
  for point in via:
    if point[1]!=0:raise newException(ValueError,"Expected floor marks")
    marks.add Point[World](point)
  marks.add Point[World](stop)
  let route=rail(marks)
  let scale=style.stageScale
  let dist=route.railLength
  if dist>1000:raise newException(ValueError,"Route exceeds the stage")
  let n=max(1,int(ceil(dist/style.stepLength)))
  if (int64(arrival)-int64(start)) < (n+1)*14400:
    raise newException(ValueError,"Too little time for " & $(n+1) & " steps")
  result=Approach(style:style,start:start,arrival:arrival,stop:stop,facing:facing,side:int(left))
  var feet:array[2,Plant]
  for i in 0..n+1:
    let u=min(i,n).float32/n.float32
    let d=route.travel(u+0.10).rawVec3-route.travel(u-0.10).rawVec3
    let angle=if i>=n:facing else:arctan2(d[0],d[2])
    for j,f in feet.mpairs:
      if i>0 and j!=(i-1+result.side) mod 2:continue
      if i>0 and abs(angleTo(f.angle,angle))>1.65:
        raise newException(ValueError,"Too sharp a turn for a planted step")
      f=Plant(point:route.travel(u).rawVec3+swivel(stopFeet[j]*scale,angle),angle:angle)
    result.plants.add feet
  for obstacle in obstacles:
    if not isFinite(obstacle.center) or not (obstacle.radius>0):
      raise newException(ValueError,"Invalid obstacle " & obstacle.name)
  for i in 0..(n+1)*32:
    let w=result.approachBeat(Tick(int64(start)+(int64(arrival)-int64(start))*i div ((n+1)*32)))
    for obstacle in obstacles:
      if w.floorGap(obstacle)<0:raise newException(ValueError,"Route clips " & obstacle.name)

func pickAction(left:bool,angle,weight,turn:float32):BodyAction =
  performBody(left):
    plant stopFeet[0],stopFeet[1]
    reach 0..18,vec3(0.08,0.94*sin(angle),0.94*cos(angle))
    grasp 18..25,weight
    lift 25..46,vec3(-0.13,0.02,0.64)
    turn 46..60,turn
    hold 60..85
    lower 85..106
    release 106..113
    rest 113..131

func gripCenter*(w:WalkBeat,hands:HandAnchors,left=true):Vec3 =
  let local=carrySphere(1,left).sphereCenter(hands)
  apply(w.placement,Point[Local](local)).rawVec3

func planPickup*(style:WalkStyle,build:TorsoBuild,via:openArray[Vec3],
                 target:Vec3,facing:float32,contact:Tick,
                 obstacles:openArray[KeepOut]=[],start=Tick(0),left=true,
                 weight=3'f32,turn=0.20'f32):Pickup =
  ## Fit a near-extended arm at the prop height, then solve the floor mark.
  ## Contact uses a neutral collar, with breath and lean settled at the grip.
  var lo= -1.08'f32
  var hi=0.18'f32
  var mark:Vec3
  for i in 0..18:
    let angle=(lo+hi)*0.5
    result.action=pickAction(left,angle,weight,turn)
    result.handle=result.action.actionTrack(style,build)
    let w=result.handle(result.action.phaseEnd(grasping))
    let pose=TorsoPose(collar:translation[Local,Local](w.lift),stance:w.stance)
    mark=w.gripCenter(build.fittedHands(style.grade,pose),left)
    if mark[1]<target[1]:lo=angle
    else:hi=angle
  if not isFinite(target) or abs(mark[1]-target[1])>0.00002:
    raise newException(ValueError,"Pickup at sample " & $int64(contact) & " outside fitted reach")
  var stop=target-swivel(mark,facing)
  stop[1]=0
  result.contact=contact
  result.target=target
  let arrival=Tick(int64(contact)-int64(result.action.phaseEnd(grasping)))
  result.approach=style.planApproach(via,stop,facing,start,arrival,obstacles,left)

func localTime(p:Pickup,t:Tick):Tick=Tick(int64(t)-int64(p.approach.arrival))

func pickupBeat*(p:Pickup,t:Tick):WalkBeat =
  let a=p.approach
  if int64(t)<int64(a.arrival):return a.approachBeat(t)
  let time=p.localTime(t)
  result=p.handle(time)
  # Fold the elbow on approach and withdrawal to clear the counter lip.
  let reach=p.action.phaseProgress(reaching,time)-p.action.phaseProgress(resting,time)
  let arc=4*reach*(1-reach)
  let side=int(p.action.left)
  result.stance.arms[side].flexion+=1.03*arc
  result.stance.arms[side].outward+=0.18*arc
  result.stance.arms[side].carry+=0.12*arc
  result.placement=translation[Local,Local](a.stop)*yaw(radians(a.facing))*result.placement

func pickupLoad*(p:Pickup,t:Tick):HandForces =
  ## For motor and sound consumers on the scene clock.
  p.action.resistance()(p.localTime(t))

func pickupGrip*(p:Pickup,t:Tick):HeldSphere =
  let time=p.localTime(t)
  let relaxed=0.31*(1-p.action.phaseProgress(reaching,time)+p.action.phaseProgress(resting,time))
  carrySphere(p.action.closureAt(time)+relaxed,p.action.left)

func propCenter*(p:Pickup,t:Tick,hands:HandAnchors):Vec3 =
  ## Transfer ownership at grip lock. Return to the support before opening.
  if int64(t)<int64(p.contact) or int64(p.localTime(t))>=int64(p.action.phaseEnd(lowering)):
    return p.target
  p.pickupBeat(t).gripCenter(hands,p.action.left)

func stagePath*(style:WalkStyle,origin,stop:Vec3,heading,facing:float32,
                start:Tick,obstacles:openArray[KeepOut]=[],strideLimit=0'f32):Approach =
  ## Connect two directed floor marks. Turn with alternating planted feet
  ## instead of teleporting the root to the bearing of the next walk.
  if not isFinite(origin) or not isFinite(stop) or origin[1]!=0 or stop[1]!=0 or
      not isFinite(heading) or not isFinite(facing) or int64(start)<0 or
      not isFinite(strideLimit) or strideLimit<0 or not (style.stageScale>0):
    raise newException(ValueError,"Invalid stage marks")
  let d=stop-origin
  let moving=length(d)>0.00001
  let bearing=if moving:arctan2(d[0],d[2]) else:heading
  var path=Approach(style:style,start:start,stop:stop,facing:facing,side:1,staged:true)
  var feet:array[2,Plant]
  proc plant(at:Vec3,a:float32,both=false) =
    for j in 0..1:
      if both or j==(path.plants.len mod 2):
        feet[j]=Plant(point:at+swivel(stopFeet[j]*style.stageScale,a),angle:a)
    path.plants.add feet
  proc pivot(at:Vec3,a,b:float32) =
    let delta=angleTo(a,b)
    if abs(delta)<0.00001:return
    let count=int(ceil(abs(delta)/0.84))
    for k in 1..count:plant(at,a+delta*k.float32/count.float32)
    plant(at,b)
  plant(origin,heading,true)
  if moving:
    pivot(origin,heading,bearing)
    let stride=if strideLimit==0:style.stepLength else:min(style.stepLength,strideLimit)
    if not (stride>=0.10):raise newException(ValueError,"Invalid stride limit")
    let count=int(ceil(length(d)/stride))
    if count>2000:raise newException(ValueError,"Route exceeds the stage")
    for k in 1..count:plant(origin+d*(k.float32/count.float32),bearing)
    plant(stop,bearing)
  pivot(stop,bearing,facing)
  if path.stepCount==0:raise newException(ValueError,"Empty stage move")
  let period=clamp(style.stepLength/style.walkingSpeed(1.30),0.32'f32,0.52'f32)
  path.arrival=Tick(int64(start)+int64(round(period*48000))*path.stepCount)
  for obstacle in obstacles:
    if not isFinite(obstacle.center) or not (obstacle.radius>0):
      raise newException(ValueError,"Invalid obstacle " & obstacle.name)
    for i in 0..path.stepCount*32:
      let t=Tick(int64(start)+(int64(path.arrival)-int64(start))*i div (path.stepCount*32))
      if path.approachBeat(t).floorGap(obstacle)<0:
        raise newException(ValueError,"Route clips " & obstacle.name)
  path

func arrivalTick*(path:Approach):Tick=path.arrival
