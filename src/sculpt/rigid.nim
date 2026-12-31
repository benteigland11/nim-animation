## Author in Sculpt, simulate once with physics/bake, seek on the audio clock.
import std/[json, jsonutils]
from std/math import round
import ./forms
from ../mesh/rig import Quat, composeTrs, slerp
import ../../physics/protocol
export forms, Recipe, Part, ShapeKind, Strike, partIndex

type
  RigidTake* = ref object
    plan: Recipe
    rows: seq[TransformRow]
    hits: seq[Strike]
  RigidHit* = tuple[tick:Tick, first,second:string, contact:Strike]

func rigidScene*(duration:Tick, hz=240, minSpeed=0.08'f32):Recipe =
  ## Fixed simulation steps must land exactly on the 48 kHz clock.
  requireRigid(hz>0 and 48000 mod hz==0 and int64(duration)>0 and
    int64(duration) mod (48000 div hz)==0,"duration must contain whole steps")
  result.stepTicks=48000 div hz
  result.steps=int(int64(duration) div result.stepTicks)
  result.minSpeed=minSpeed

func durationTicks*(r: Recipe): Tick {.inline.} =
  ## Total duration of a rigid recipe on the 48 kHz clock (`steps * stepTicks`).
  Tick(int64(r.steps) * int64(r.stepTicks))

func rigidBox*(r:var Recipe,name:string,center,size:Vec3,mass=0'f32,
               rotation=vec3(0,0,0),velocity=vec3(0,0,0),friction=0.55'f32,rebound=0'f32) =
  ## Full dimensions in metres. Zero kg fixes a part. Rotation vector in radians.
  r.parts.add Part(name:name,kind:cuboid,center:center,size:size,mass:mass,
    rotation:rotation,velocity:velocity,friction:friction,rebound:rebound)

func rigidBall*(r:var Recipe,name:string,center:Vec3,radius,mass:float32,
                velocity=vec3(0,0,0),friction=0.4'f32,rebound=0.15'f32) =
  let d=radius*2
  r.parts.add Part(name:name,kind:sphere,center:center,size:vec3(d,d,d),mass:mass,
    velocity:velocity,friction:friction,rebound:rebound)

func hingeAt*(r:var Recipe,support,load:string,point,axis:Vec3) =
  ## World pivot at rest. The support may itself be moving.
  r.hinges.add Pivot(support:support,load:load,point:point,axis:axis)

func driveHinge*(r:var Recipe,load:string,start,finish:Tick,target,torque:float32,
                 frequency=24'f32) =
  ## Absolute degrees from rest, maximum torque (N m), servo response (Hz).
  ## Holds the previous target between moves. Times must land on solver steps.
  let a=int64(start)
  let b=int64(finish)
  requireRigid(r.stepTicks>0 and a>=0 and a<b and b<=r.steps.int64*r.stepTicks and
    a mod r.stepTicks==0 and b mod r.stepTicks==0,"off-clock motor cue for " & load)
  r.drives.add Drive(load:load,start:int(a div r.stepTicks),finish:int(b div r.stepTicks),
    target:target,torque:torque,frequency:frequency)

type RigSide* = enum port, starboard

func sided*(side:RigSide,name:string):string =
  name & (if side==port:".L" else:".R")

func panel*(r:var Recipe,side:RigSide,parent,name:string,center,size,pivot,axis:Vec3,
            mass:float32) =
  ## Specify the right half. Rotation axes are axial vectors under reflection.
  let sign=if side==port: -1'f32 else:1'f32
  let id=side.sided(name)
  r.rigidBox(id,vec3(sign*center[0],center[1],center[2]),size,mass)
  r.hingeAt(parent,id,vec3(sign*pivot[0],pivot[1],pivot[2]),
    vec3(axis[0],sign*axis[1],sign*axis[2]))

template mirroredRig*(side:untyped,body:untyped) =
  ## Expand a mechanism twice, keeping local names private to each half.
  block:
    const side=port
    body
  block:
    const side=starboard
    body

template rigidPlan*(duration:Tick,scene:untyped,body:untyped):Recipe =
  ## Bind to const to check names, geometry and hinges before building a shot.
  block:
    var scene=rigidScene(duration)
    body
    validateRecipe(scene)
    scene

func toMicrons*(r:Recipe):Recipe =
  ## Every place in the rig to the nearest micrometre. Sums done while compiling can end one
  ## digit apart in another Nim, and a fight simulated from them goes another way.
  func near(v:array[3,float32]):array[3,float32] =
    for k in 0..2:result[k]=float32(round(v[k].float64*1e6)/1e6)
  result=r
  for q in result.parts.mitems:q.center=q.center.near
  for h in result.hinges.mitems:h.point=h.point.near

proc writePlan*(r:Recipe,path:string) =
  r.validateRecipe()
  writeFile(path,$recipeJson(r))

proc readRigid*(r:Recipe,path:string):RigidTake =
  ## Reject stale motion even when the body count is unchanged.
  r.validateRecipe()
  let j=parseFile(path)
  requireRigid(j{"version"}.getInt == formatVersion and j{"revision"}.getStr==revision,
    "incompatible physics version, rebake")
  requireRigid(decodeRecipe(j["plan"])==r,"scene changed, rebake")
  requireRigid(j["rows"].kind==JArray and j["rows"].len==(r.steps+1)*r.parts.len,
    "missing pose samples")
  result=RigidTake(plan:r, rows:jsonTo(j["rows"],seq[TransformRow]),
    hits:jsonTo(j["hits"],seq[Strike]))
  for row in result.rows:
    var norm=0'f32
    for i,x in row:
      requireRigid(x.valid,"nonfinite pose")
      if i>=3:norm+=x*x
    requireRigid(abs(norm-1)<0.001,"invalid rotation")
  var prev=1
  for h in result.hits:
    requireRigid(h.step>=prev and h.step<=r.steps and h.first in 0..<r.parts.len and
      h.second in 0..<r.parts.len and h.first!=h.second and h.point.valid and
      h.normal.valid and h.impulse.valid and h.impulse>0 and h.speed.valid and
      h.speed>=0,"invalid contact")
    prev=h.step

func rigidPose*(take:RigidTake,id:int,t:Tick):Pose =
  let r=take.plan
  requireRigid(id in 0..<r.parts.len,"unknown body")
  let k=clamp(int64(t),0,int64(r.steps)*r.stepTicks)
  let i=int(k div r.stepTicks)
  let u=(k mod r.stepTicks).float32/r.stepTicks.float32
  let a=take.rows[i*r.parts.len+id]
  let b=take.rows[min(i+1,r.steps)*r.parts.len+id]
  func rot(x:TransformRow):Quat=Quat(x:x[3],y:x[4],z:x[5],w:x[6])
  var p:Vec3
  for j in 0..2:p[j]=a[j]+u*(b[j]-a[j])
  composeTrs[Local,Local](p,slerp(rot(a),rot(b),u))

func rigidPose*(take:RigidTake,name:string,t:Tick):Pose =
  take.rigidPose(take.plan.partIndex(name),t)

iterator rigidHits*(take:RigidTake):RigidHit =
  for h in take.hits:
    yield (Tick(h.step*take.plan.stepTicks),take.plan.parts[h.first].name,
      take.plan.parts[h.second].name,h)
