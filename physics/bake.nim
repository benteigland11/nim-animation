## Build with physics/build.sh. The renderer never links nim_physics.
import std/[os, json, jsonutils, times, math]
import nim_physics
import ./protocol

const sourceRevision {.strdefine.} = ""
static: doAssert sourceRevision.len==40, "Use physics/build.sh to pin a git revision"

func v(p:XYZ):Vec3[float64]=vec3(p[0].float64,p[1].float64,p[2].float64)
func xyz(p:Vec3[float64]):XYZ=[p.x.float32,p.y.float32,p.z.float32]

proc simulate(plan:Recipe):JsonNode =
  var cfg=defaultSolverConfig[float64]()
  cfg.enableSleeping=true
  cfg.hitEventThreshold=plan.minSpeed
  var w=initWorld[float64](cfg=cfg)
  var handles:seq[BodyHandle]
  for b in plan.parts:
    let kind=if b.mass==0:btStatic else:btDynamic
    let q=quatFromRotationVector(v(b.rotation))
    let mass=if b.mass==0:1.0 else:b.mass.float64
    let id=case b.kind
      of cuboid:w.createBoxBody(v(b.size)*0.5,v(b.center),mass,kind,q,
        linVel=v(b.velocity),friction=b.friction.float64,restitution=b.rebound.float64)
      of sphere:w.createSphereBody(b.size[0].float64*0.5,v(b.center),mass,kind,q,
        linVel=v(b.velocity),friction=b.friction.float64,restitution=b.rebound.float64)
    doAssert id.index.int==handles.len # no deletions in a take
    handles.add id
  var motors:seq[tuple[joint:JointHandle, keys:seq[Drive], index:int]]
  for h in plan.hinges:
    let a=handles[plan.partIndex(h.support)]
    let b=handles[plan.partIndex(h.load)]
    template local(id:BodyHandle,x:untyped):untyped=rotate(conj(w.bodyRot(id)),x)
    var joint=hingeJointDef(a,b,local(a,v(h.point)-w.bodyPos(a)),
      local(b,v(h.point)-w.bodyPos(b)),local(a,v(h.axis)),local(b,v(h.axis)))
    var keys:seq[Drive]
    for d in plan.drives:
      if d.load==h.load:keys.add d
    if keys.len!=0:
      # Define zero at the authored rest pose, even on rotated bodies.
      joint.localRefB=local(b,rotate(w.bodyRot(a),joint.localRefA))
    let handle=w.addJoint(joint)
    if keys.len!=0:motors.add (handle,keys,0)
  var rows=newSeqOfCap[TransformRow](handles.len*(plan.steps+1))
  var hits:seq[Strike]
  let start=cpuTime()
  for k in 0..plan.steps:
    if k>0:
      for m in motors.mitems:
        while m.index+1<m.keys.len and k>m.keys[m.index+1].start:inc m.index
        let index=m.index
        let cue=m.keys[index]
        let prev=if index==0:0.0 else:m.keys[index-1].target.float64
        let u=clamp((k-cue.start)/(cue.finish-cue.start),0.0,1.0)
        let target=prev+(cue.target.float64-prev)*u*u*(3-2*u)
        requireRigid(w.setJointServo(m.joint,true,degToRad(target),cue.torque.float64,
          cue.frequency.float64),"dead motor " & cue.load)
      w.step(plan.stepTicks.float64/48000)
      for e in w.contactEvents.hitEvents:
        if e.totalNormalImpulse>0:
          hits.add Strike(step:k,first:e.bodyA.index.int,second:e.bodyB.index.int,
            point:xyz(e.point),normal:xyz(e.normal),impulse:e.totalNormalImpulse.float32,
            speed:e.approachSpeed.float32)
    for id in handles:
      let p=w.bodyPos(id)
      let q=w.bodyRot(id)
      rows.add [p.x.float32,p.y.float32,p.z.float32,q.x.float32,q.y.float32,q.z.float32,q.w.float32]
  echo plan.steps," steps, ",hits.len," impacts, simulation CPU ms ",(cpuTime()-start)*1000
  result= %*{"version":formatVersion,"revision":sourceRevision,"plan":recipeJson(plan),
             "rows":rows,"hits":toJson(hits)}

if paramCount()!=2:quit "bake PLAN.json TAKE.json"
let take=simulate(readRecipe(paramStr(1)))
writeFile(paramStr(2),$take)
