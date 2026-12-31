## Ordinary drivers around something extraordinary. Each car goes about its business on real
## tyres until its driver sees what is in the road, brakes and steers for a gap. Whatever
## hits it after that belongs to the solver, and every later take finds it where it ended up.
##
## `pullsUp` brings a car to a stop on a mark. `drivesOn` takes it past. `leg` hands it to a
## take of its own, such as two cars running into each other. `park` puts the whole street
## into a fight's plan, and `at` says where a car is at any second.
import std/[math,os,strutils]
import ./[compose,brawl,ragdoll,roadcar,wreckage]
from ../../physics/protocol import revision

type
  Body* {.pure.} = enum sedan,taxi,suv,van
  Leg* = object
    ## One stretch of a car's day, on the film's clock.
    start*,stop*:float32
    where:proc(t:float32):Pose {.closure.} ## Seconds since `start`, to the middle of its block.
    drive*:DrivenCar
    driven*:bool
    faces:float32          ## Heading of one that only stands there.
  Motorist* = object
    name*:string
    body*:Body
    paint*:int
    legs*:seq[Leg]
    wrecks*:seq[tuple[take:RagdollTake,start,past:float32]] ## Takes of its own that dent it.
    still*:seq[tuple[start,past:float32,at:Pose]] ## When nobody touches it, and where it stands. See `settle`.
  Street* = object
    cars*:seq[Motorist]

func hardPart*(b:Body):Vec3 =
  ## The hard part of it, which the solver knows. The cabin above gives way.
  case b
  of sedan,taxi:vec3(1.78,0.96,4.5)
  of suv:vec3(1.96,1.20,4.9)
  of van:vec3(2.05,1.90,5.7)
func outside*(b:Body):Vec3 =
  case b
  of sedan,taxi:vec3(1.82,1.47,4.8)
  of suv:vec3(2.0,1.86,5.0)
  of van:vec3(2.1,2.65,5.9)
func tonnage*(b:Body):float32=(case b
  of sedan:1500
  of taxi:1650
  of suv:2300
  of van:2900)
func seat*(b:Body):float32=0.04'f32+b.hardPart[1]/2 ## How high the middle of the block rides.
func wheels(b:Body):tuple[base,track,radius:float32]=(case b
  of sedan,taxi:(2.80'f32,1.56'f32,0.33'f32)
  of suv:(2.90'f32,1.66'f32,0.39'f32)
  of van:(3.60'f32,1.74'f32,0.37'f32))
func ahead*(heading:float32):Vec3=vec3(sin(heading*PI.float32/180),0,cos(heading*PI.float32/180))

proc stands*(name:string,body:Body,x,z,heading:float32,paint=0):Motorist =
  ## Parked there all along.
  let at=moveBy(x,body.seat,z)*spin(0,heading,0)
  Motorist(name:name,body:body,paint:paint,legs: @[Leg(start: -99,stop: -99,faces:heading,where:proc(t:float32):Pose=at)])
proc legOf(d:DrivenCar,b:Body,start,stop:float32):Leg =
  let up=moveBy(0,b.seat,0)
  Leg(start:start,stop:stop,drive:d,driven:true,where:proc(t:float32):Pose=d.at(t)*up)
proc wheelsOf(b:Body,start:float32,at:Vec3,heading,speed,seconds:float32):DrivePlan =
  let w=b.wheels
  result=roadCar(b.tonnage,b.outside,w.base,w.track,w.radius,grip=0.95,power=110_000)
  result.seconds=seconds
  result.starts(at,heading,ahead(heading)*speed)
proc halts(d:DrivenCar):float32 =
  ## When it has stopped for good.
  result=d.seconds
  while result>0.05 and length(d.velocity(result-0.02))<0.35:result-=0.02

proc drivesOn*(name:string,body:Body,dir:string,start:float32,at:Vec3,heading,speed:float32,
               line:openArray[tuple[t:float32,at:Vec3]],seconds=6'f32,throttle=0.25'f32,paint=0,keep=false):Motorist =
  ## Past it and away, steering for each point of `line` in turn.
  var p=body.wheelsOf(start,at,heading,speed,seconds)
  for q in line:p.looks(q.t,q.at)
  p.drives(0,throttle=throttle)
  let d=p.bake(dir/name,keep=keep)
  Motorist(name:name,body:body,paint:paint,legs: @[d.legOf(body,start,start+seconds)])

proc pullsUp*(name:string,body:Body,dir:string,start:float32,at:Vec3,heading,speed:float32,mark:Vec3,
              final:float32,sees=0.4'f32,past=9'f32,hard=1'f32,hand=0'f32,seconds=7'f32,paint=0,keep=false,
              by:openArray[tuple[t:float32,at:Vec3]]=[]):Motorist =
  ## Holds its lane until the driver `sees` it, then steers for the mark with both feet on
  ## the brake. How late he brakes is worked out, so that it stops there. `hand` is the
  ## handbrake too, which brings the tail round. `final` is about the way it should point.
  ## `by` is what he steers for in turn before he sees anything, such as round a queue.
  let w=body.wheelsOf(start,at,heading,speed,seconds)
  let round= @by
  proc tries(brake:float32,path:string):DrivenCar =
    var p=w
    if round.len>0:
      for q in round:p.looks(q.t,q.at)
    else:
      p.looks(0,at+ahead(heading)*60)
      p.looks(sees,at+ahead(heading)*60)
    p.looks(sees+0.35'f32,mark+ahead(final)*past)
    p.drives(0,throttle=0.02)
    p.drives(brake,brake=hard,hand=hand)
    p.bake(path,keep=keep)
  # Finding the moment takes a dozen drives. Once is enough for the same request.
  let asked=[$start,$at,$heading,$speed,$mark,$final,$sees,$past,$hard,$hand,$seconds,$body,revision].join(" ") & (if round.len>0:" by " & $round else:"")
  let note=dir/(name & ".mark.txt")
  if keep or (fileExists(note) and readFile(note)==asked and fileExists(dir/(name & ".take.json"))):
    let d=readDrive(dir/name)
    return Motorist(name:name,body:body,paint:paint,legs: @[d.legOf(body,start,start+d.halts)])
  let way=ahead(heading)
  var (lo,hi)=(0.05'f32,seconds-1)
  for _ in 0..8:
    let mid=(lo+hi)/2
    let d=tries(mid,dir/(name & ".try"))
    if dot(d.at(d.seconds).translationPart-mark,way)>0:hi=mid else:lo=mid
  let d=tries((lo+hi)/2,dir/name)
  for ending in [".plan.json",".take.json"]:removeFile(dir/(name & ".try" & ending))
  writeFile(note,asked)
  let miss=length(d.at(d.seconds).translationPart-mark)
  echo "  ",name," brakes at ",formatFloat(start+(lo+hi)/2,ffDecimal,2),", stands at ",formatFloat(start+d.halts,ffDecimal,2),", ",formatFloat(miss,ffDecimal,2)," m off its mark, facing ",formatFloat(d.heading(d.seconds),ffDecimal,0)
  Motorist(name:name,body:body,paint:paint,legs: @[d.legOf(body,start,start+d.halts)])

proc legAt(m:Motorist,t:float32):int =
  for i,l in m.legs:
    if t>=l.start:result=i
proc at*(m:Motorist,t:float32):Pose =
  ## Where its own story has it, whatever the fight does to it.
  let l=m.legs[m.legAt(t)]
  if l.driven and t<l.start: # On its way there.
    let v=l.drive.velocity(0)*(t-l.start)
    return moveBy(v[0],0,v[2])*l.where(0)
  l.where(clamp(t-l.start,0'f32,l.stop-l.start))
func moves*(m:Motorist):bool=m.legs.len>1 or m.legs[0].driven ## Not parked there all along.
proc rests*(m:Motorist):Pose=m.at(1e6) ## Where it stops for good.
proc speed*(m:Motorist,t:float32):Vec3=(m.at(t+0.01).translationPart-m.at(t-0.01).translationPart)*50
proc tyreOf*(m:Motorist,t:float32,wheel:range[0..3]):Tyre =
  ## What one of its tyres is doing, for smoke and squeal. Nothing unless somebody is driving.
  let l=m.legs[m.legAt(t)]
  if l.driven and t>=l.start and t<=l.stop:result=l.drive.tyre(t-l.start,wheel)
proc rolledAt*(m:Motorist,t:float32):float32 =
  ## Metres its wheels have run by `t`. They stop when somebody else takes the car over.
  for l in m.legs:
    if not l.driven:continue
    if t<l.start:return length(l.drive.velocity(0))*(t-l.start)
    result+=l.drive.rolled(clamp(t-l.start,0'f32,l.stop-l.start))
proc steerAt*(m:Motorist,t:float32):float32 =
  ## Degrees on the front wheels, left positive. They stay where they were left.
  for l in m.legs:
    if l.driven and t>=l.start:result=l.drive.steer(clamp(t-l.start,0'f32,l.stop-l.start))
proc braking*(m:Motorist,t:float32):bool =
  ## Slowing, or stopped with a foot still on it.
  for l in m.legs:
    if l.driven and t>=l.start:
      result=length(l.drive.velocity(min(t-l.start,l.stop-l.start)))<length(l.drive.velocity(max(0'f32,min(t-l.start,l.stop-l.start)-0.1)))-0.12 or t>l.stop

proc given*(m:var Motorist,take:RagdollTake,start:float32,past=0'f32) =
  ## From `start` on it is a body in a take of its own.
  let (r,name)=(take,m.name)
  m.legs[^1].stop=min(m.legs[^1].stop,start)
  m.legs.add Leg(start:start,stop:start+take.seconds,where:proc(t:float32):Pose=r.bodyAt(name,t))
  m.wrecks.add (take,start,start+take.seconds)

proc carried*(m:var Motorist,start,stop:float32,where:proc(t:float32):Pose {.closure.}) =
  ## Something has hold of it, and takes it along a path of its own on the film's clock.
  m.legs[^1].stop=min(m.legs[^1].stop,start)
  m.legs.add Leg(start:start,stop:stop,where:proc(t:float32):Pose=where(start+t))

func has*(r:RagdollTake,name:string):bool =
  for b in r.plan.masses:
    if b.name==name:return true
proc touched*(r:RagdollTake,name:string,since=0'f32):float32 =
  ## When something other than the street first touches it, or never, which is 1e6.
  func street(n:string):bool=n=="ground" or n.startsWith("pavement") or n.startsWith("wall")
  for f in r.flashes:
    if f.t>=since and ((f.a==name and not f.b.street) or (f.b==name and not f.a.street)):return f.t
  1e6'f32
proc disturbed(r:RagdollTake,m:Motorist):bool =
  ## Whether that take, or one before it, moved the car from where it had stopped.
  let off=r.bodyAt(m.name,0).translationPart-m.rests.translationPart
  hypot(off[0],off[2])>0.02 or r.touched(m.name)<1e6
proc settle*(m:var Motorist,takes:openArray[tuple[take:RagdollTake,start,past:float32]]) =
  ## A solver never quite lets a parked car alone: it trembles and creeps. Over the takes of a
  ## fight, in order, this finds when nobody is touching it, and holds it where it stood.
  m.still.setLen 0
  let stopped=m.legs[^1].stop
  var at=m.rests
  for c in takes:
    let since=max(c.start,stopped)
    if c.past<=since:continue
    let hit=if c.take.has(m.name):c.start+c.take.touched(m.name,since-c.start) else:1e6'f32
    if min(hit,c.past)>since:m.still.add (since,min(hit,c.past),at)
    if hit<c.past:at=c.take.bodyAt(m.name,min(c.past-c.start,c.take.seconds))
func standing*(m:Motorist,t:float32):bool =
  for s in m.still:
    if t>=s.start and t<s.past:return true
proc enters*(p:var FightPlan,m:Motorist,at:Pose,velocity=vec3(0,0,0),grip=0.55'f32) =
  ## The car as a body in a take, as it stands or as it was moving. Little `grip` is one
  ## still rolling on its wheels.
  let nose=at.aim(vec3(0,0,1))
  let still=m.legs.len==1 and not m.legs[0].driven
  p.prop(m.name,at.translationPart,m.body.hardPart,m.body.tonnage,(if still:m.legs[0].faces else:arctan2(nose[0],nose[2])*180/PI.float32),grip,velocity=velocity)
proc park*(p:var FightPlan,s:Street,after:RagdollTake=nil,upto=0'f32,reach=[-1e6'f32,1e6'f32],wide=1e6'f32,settled=false,but:openArray[string]=[]) =
  ## The solver has every car where it will have stopped, from the start: nobody is near it
  ## before it gets there. After an earlier take, which the next one takes over from at
  ## `upto`, it is where that left it, unless it has been given to another since. Cars that
  ## end up outside `reach` along z, or further than `wide` to either side, are off the edge
  ## of the road the solver has, and would drop off it. `settled` puts a car nobody has
  ## touched back where it stopped, and not where the last take let it creep to. `but` leaves
  ## out the ones that come into the take some other way.
  for m in s.cars:
    if m.name in but:continue
    let spot=m.rests.translationPart
    if spot[2] notin reach[0]..reach[1] or abs(spot[0])>wide:continue
    let last=m.legs[^1]
    if after!=nil and after.has(m.name) and last.start<upto and (not settled or after.disturbed(m)):
      p.enters(m,m.rests)
      p.resume(m.name,after)
    else:p.enters(m,m.rests)
func named*(s:Street,name:string):int =
  for i,m in s.cars:
    if m.name==name:return i
  -1
func overlaps*(a:Pose,size:Vec3,b:Pose,other:Vec3,gap=0'f32):bool =
  ## Whether two cars on the road are nearer than `gap`, by their outlines.
  let d=b.translationPart-a.translationPart
  if hypot(d[0],d[2])>(hypot(size[0],size[2])+hypot(other[0],other[2]))/2+gap:return false
  func flat(v:Vec3):Vec3=unit(vec3(v[0],0,v[2]))
  let (ax,az,bx,bz)=(a.aim(vec3(1,0,0)).flat,a.aim(vec3(0,0,1)).flat,b.aim(vec3(1,0,0)).flat,b.aim(vec3(0,0,1)).flat)
  for n in [ax,az,bx,bz]:
    let apart=abs(dot(d,n))-(abs(dot(ax,n))*size[0]+abs(dot(az,n))*size[2]+abs(dot(bx,n))*other[0]+abs(dot(bz,n))*other[2])/2
    if apart>gap:return false
  true
proc meet*(a,b:Motorist,first,past:float32):float32 =
  ## When two of them touch, or `past` if they never do.
  result=first
  while result<past:
    if a.at(result).overlaps(a.body.hardPart,b.at(result),b.body.hardPart):return
    result+=1'f32/240
