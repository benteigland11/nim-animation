## Drive a car on real tyres. Say where it starts, how fast it is already moving, where
## the driver looks and when he is on the pedals. nim-physics decides the rest: weight
## shifts, tyres slip, smoke and let go, and the nose only comes round as fast as the
## rubber can pull it. Nothing can pivot on the spot or slide sideways for free.
import std/[math,json,jsonutils,os,osproc,strformat]
import ./[compose,brawl]
import ../mesh/rig except Pose
from ./ragdoll import nil
import ../../physics/drive_protocol
export drive_protocol.DrivePlan,drive_protocol.Aimed,drive_protocol.Pedal

type
  DrivenCar* = object
    plan*:DrivePlan
    rows:seq[float32]
  Tyre* = object
    ## What one contact patch is doing. Speeds are metres a second against the road.
    at*:Vec3
    along*,across*:float32 ## Spinning faster than it rolls, and sliding sideways.
    load*:float32          ## Newtons.
  Illegal* = object
    t*:float32
    what*:string
const wheels=["front left","front right","rear left","rear right"]

func xyz(v:Vec3):XYZ=[v[0],v[1],v[2]]
func roadCar*(mass:float32,size:Vec3,wheelbase,track,radius:float32,grip=1.1'f32,power=0'f32,allWheels=false):DrivePlan =
  ## A car standing at the origin, facing +Z. Size is width, height and length of the body.
  ## Without a power it gets enough to spin its tyres up to motorway speed.
  DrivePlan(hz:960,every:8,seconds:2,mass:mass,power:(if power>0:power else:mass*grip*9.81'f32*22),size:size.xyz,
    middle:max(radius,size[1]*0.42'f32),wheelbase:wheelbase,track:track,radius:radius,grip:grip,spring:2.4,damping:0.7,
    lock:36,hands:420,allWheels:allWheels)
proc starts*(p:var DrivePlan,at:Vec3,heading:float32,velocity=vec3(0,0,0),whirl=0'f32) =
  ## Where a roll, a crash or an earlier shot left it, and how it was moving.
  p.at=xyz(vec3(at[0],0,at[2]))
  p.velocity=xyz(vec3(velocity[0],0,velocity[2]))
  p.heading=heading
  p.whirl=whirl
proc looks*(p:var DrivePlan,t:float32,at:Vec3) =
  ## The driver steers for this point. Several, in order, make a moving target or a line.
  p.aims.add Aimed(t:t,at:at.xyz)
proc drives*(p:var DrivePlan,t:float32,throttle=0'f32,brake=0'f32,hand=0'f32,burn=0'f32,swing=0'f32) =
  ## The pedals from `t` on. `burn` is wheelspin to hold, for smoke and noise. It costs grip.
  ## `swing` brings the car about: the front wheels are held by that share of the brakes
  ## while the back ones spin, and the tail goes round the nose. A donut. 0.05 is plenty.
  ## A throttle under 0 is reverse, and `looks` is then still where the nose should point.
  p.pedals.add Pedal(t:t,throttle:throttle,brake:brake,hand:hand,burn:burn,swing:swing)
proc jTurn*(p:var DrivePlan,nose:float32,left:bool,away:Vec3,back=1'f32,whip=0.8'f32,burn=8'f32) =
  ## The stunt driver's way to face about. It backs off flat out for `back` seconds with its
  ## nose held on the heading `nose`, throws the wheel over, slides round on what it was
  ## already doing, and is on the power towards `away` as the nose comes past. From a
  ## standstill this is the quickest a car can turn round, and it never stops moving.
  ## Heading `nose` across the road backs it off across the road too, the other way.
  let at=vec3(p.at[0],0,p.at[2])
  func out0(heading:float32):Vec3=vec3(sin(heading*PI.float32/180),0,cos(heading*PI.float32/180))
  let over=at+out0(p.heading+(if left:122'f32 else: -122))*45
  p.looks(0,at+out0(nose)*60)
  p.looks(back,at+out0(nose)*60)
  p.looks(back+0.02,over)
  p.looks(back+whip,over)
  p.looks(back+whip+0.02,away)
  p.drives(0,throttle= -1,burn=burn)
  p.drives(0.35,throttle= -1)
  p.drives(back,throttle= -0.02)
  p.drives(back+whip,throttle=1,burn=6)
  p.drives(back+whip+0.5,throttle=1)

proc readDrive*(path:string):DrivenCar =
  ## A drive that was baked before, plan and all.
  let (plan,take)=(path & ".plan.json",path & ".take.json")
  let text=readFile(plan)
  var t:DriveTake
  t.fromJson(parseJson(readFile(take)))
  result.plan.fromJson(parseJson(text))
  if t.version!=driveVersion or t.revision!=revision or t.plan!=fingerprint(text) or t.rows.len!=result.plan.rowsOf*rowWidth:
    raise newException(ValueError,take & " was not baked from " & plan)
  result.rows=t.rows
proc bake*(p:DrivePlan,path:string,baker="build/rigid/drive",keep=false):DrivenCar =
  ## Simulate beside `path` and read it back. An unchanged plan is not run again.
  if not keep:
    p.check
    let (plan,take)=(path & ".plan.json",path & ".take.json")
    let text= $toJson(p)
    if not (fileExists(plan) and fileExists(take) and readFile(plan)==text):
      writeFile(plan,text)
      let (said,code)=execCmdEx(quoteShellCommand([baker,plan,take]))
      if code!=0:raise newException(IOError,"The drive failed. " & said & "\nBuild it with physics/build.sh")
  readDrive(path)

func seconds*(c:DrivenCar):float32=c.plan.seconds
func share(c:DrivenCar,t:float32):tuple[a,b:int,u:float32] =
  let s=clamp(t*c.plan.hz.float32/c.plan.every.float32,0'f32,(c.plan.rowsOf-1).float32)
  let k=min(int(s),max(0,c.plan.rowsOf-2))
  (k*rowWidth,(k+1)*rowWidth,s-k.float32)
func read(c:DrivenCar,t:float32,i:int):float32 =
  let (a,b,u)=c.share(t)
  c.rows[a+i]*(1-u)+c.rows[b+i]*u
func placed(c:DrivenCar,row:int):Pose =
  let q=Quat(x:c.rows[row+3],y:c.rows[row+4],z:c.rows[row+5],w:c.rows[row+6])
  moveBy(c.rows[row],c.rows[row+1],c.rows[row+2])*quatToAffine[Local,Local](q)
func at*(c:DrivenCar,t:float32):Pose =
  ## Its frame: the point on the road under its middle, nose along +Z, leaning as it leans.
  let (a,b,u)=c.share(t)
  c.placed(a).settle(c.placed(b),u)
func velocity*(c:DrivenCar,t:float32):Vec3=vec3(c.read(t,7),c.read(t,8),c.read(t,9))
func whirl*(c:DrivenCar,t:float32):float32=c.read(t,10) ## Degrees a second.
func heading*(c:DrivenCar,t:float32):float32 =
  let d=c.at(t).aim(vec3(0,0,1))
  arctan2(d[0],d[2])*180/PI.float32
func steer*(c:DrivenCar,t:float32):float32=c.read(t,11) ## Degrees, left positive.
func rolled*(c:DrivenCar,t:float32):float32 =
  ## Metres of tread the back tyres have turned through, wheelspin included.
  (c.read(t,12+2*wheelWidth)+c.read(t,12+3*wheelWidth))*0.5'f32*c.plan.radius
func tyre*(c:DrivenCar,t:float32,wheel:range[0..3]):Tyre =
  let i=12+wheel*wheelWidth
  let side=if wheel mod 2==0:1'f32 else: -1'f32 # Left is +X when the nose is +Z.
  Tyre(at:c.at(t).point(vec3(side*c.plan.track/2,0,(if wheel<2:0.5'f32 else: -0.5'f32)*c.plan.wheelbase)),
    along:c.read(t,i+1),across:c.read(t,i+2),load:c.read(t,i+3))
func scrub*(t:Tyre):float32=(if t.load<=0:0'f32 else:hypot(t.along,t.across)) ## Over about 2 it marks the road, over 4 it smokes.

type Planted* = object
  ## How far a machine has to move so that what it stands on does not slide.
  start,stop:float32
  gone:seq[float32]
proc planted*(contacts:proc(t:float32):seq[Vec3],start,stop:float32,way:Vec3,near=0.25'f32,every=1'f32/120):Planted =
  ## A machine that changes shape pushes its wheels or feet about underneath it. With its
  ## frame held still they skate along the road, which nothing heavy does. Give the lowest
  ## point of each one, with the frame held still, and the direction the body may go.
  ## Whatever is on the road stays where it is, and `at` says how far the body has moved
  ## along `way` instead. A contact counts from `near` metres up, more as it comes down.
  result=Planted(start:start,stop:stop,gone: @[0'f32])
  let steps=max(1,int(ceil((stop-start)/every)))
  var was=contacts(start)
  for i in 1..steps:
    let now=contacts(start+(stop-start)*i.float32/steps.float32)
    if now.len!=was.len:raise newException(ValueError,"The same contacts have to be given every time")
    var (slid,held)=(0'f32,0'f32)
    for k in 0..<now.len:
      let w=clamp(1-(now[k][1]+was[k][1])*0.5'f32/near,0'f32,1'f32)
      slid+=w*dot(now[k]-was[k],way)
      held+=w
    result.gone.add result.gone[^1]-slid/max(1'f32,held)
    was=now
func at*(p:Planted,t:float32):float32 =
  if p.gone.len<2:return 0
  let s=clamp((t-p.start)/(p.stop-p.start),0'f32,1'f32)*(p.gone.len-1).float32
  let k=min(int(s),p.gone.len-2)
  p.gone[k]+(p.gone[k+1]-p.gone[k])*(s-k.float32)

proc illegalMoves*(path:proc(t:float32):Pose,first,past:float32,grip=1.1'f32,wheelbase=2.7'f32,length=4.6'f32,every=1'f32/60):seq[Illegal] =
  ## Moves no car on its own tyres could make, in any path, however it was made: harder
  ## speeding up, braking or cornering than the grip allows, a nose that swings round
  ## faster than four tyres can pull it, or a slide sideways that never slows.
  let most=grip*9.81'f32
  # All four patches pulling square to the car, against a body of this length.
  let twist=most*wheelbase*0.5'f32/((length*length+4)/12)
  func nose(p:Pose):float32=(let d=p.aim(vec3(0,0,1));arctan2(d[0],d[2]))
  func near(a:float32):float32=arctan2(sin(a),cos(a))
  # A tenth of a second each side. A body rocking on its springs as the tyres first bite
  # is not the whole car being pushed.
  const h=0.1'f32
  var t=first+h
  var last=(-9'f32,"")
  proc note(t:float32,kind,text:string,into:var seq[Illegal]) =
    if last[1]==kind and t-last[0]<0.25:
      last[0]=t
      return
    last=(t,kind)
    into.add Illegal(t:t,what:text)
  while t<=past-h:
    let (a,b,c)=(path(t-h),path(t),path(t+h))
    let push=(a.translationPart+c.translationPart-b.translationPart*2)*(1/(h*h))
    let pull=hypot(push[0],push[2])
    let swing=abs(near(nose(c)-nose(b))-near(nose(b)-nose(a)))/(h*h)
    if pull>most*1.15+1:note(t,"pull",&"{pull:.0f} m/s2 where the tyres hold {most:.0f}",result)
    elif swing>twist*1.15+1:note(t,"swing",&"the nose is thrown round at {swing*180/PI:.0f} deg/s2 where the tyres manage {twist*180/PI:.0f}",result)
    t+=every
