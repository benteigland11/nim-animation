## Mechanical sections of a baked actor. Opaque study materials only.
import std/math
import ./procession, ./human, ./subtext
export procession

type BodyView* = enum bonesView, fibresView, fasciaView, skinView

proc inspectBody*(art:var Sculpture,site:Mount,view:BodyView,t:Tick,
                  beat:WalkBeat,actor:BodyTake,legs:LegTake,
                  throat:seq[Point[Local]]= @[]) =
  ## All views use one baked pose and the same moving lower-body seam.
  let bone=actor.bonesAt(t)
  let ivory=enamel(vec3(0.78,0.64,0.43),0,0.60)
  let clay=enamel(vec3(0.28,0.50,0.55),0,0.75)
  let deep=enamel(vec3(0.18,0.037,0.022),0,0.65)
  let shell=enamel(vec3(0.65,0.39,0.23),0,0.68)
  proc link(a,b:Vec3,r1,r2:float32):Mesh =
    sweep(proc(t:float32):Point[Local]=Point[Local](a+(b-a)*t),
      proc(t:float32):float32=r1+(r2-r1)*t,10,14)
  template rod(name:string,a,b:Vec3,r:float32)=art.put(site,name,link(a,b,r,r),ivory)
  template knob(name:string,p:Vec3,r:float32)=art.put(site,name,ball(r,16,10),ivory,translation[Local,Local](p))
  if view==bonesView:
    let pelvis=beat.gait.pelvis
    rod("hips",beat.gait.legs[0].hip,beat.gait.legs[1].hip,0.036)
    rod("sacrum",pelvis,bone.spine[0],0.026)
    for j in 1..bone.spine.high:
      rod("spine" & $j,bone.spine[j-1],bone.spine[j],0.016)
      knob("joint" & $j,bone.spine[j],0.021)
    let surface=actor.bodyLayer(t,contractile)
    for i,leg in beat.gait.legs:
      let suffix= $i
      let a=bone.arm[i]
      rod("clavicle" & suffix,bone.spine[^1],a[0],0.012)
      rod("blade" & suffix,bone.blades[i],a[0],0.017)
      for ring in 6..12:
        let row=ring*bodyColumns
        let s=if i==0:1 else: -1
        let centre=(surface[row].rawVec3+surface[row+20].rawVec3)*0.5
        art.put(site,"rib" & suffix & "_" & $ring,sweep(proc(t:float32):Point[Local]=
          let u=20*t
          let j=min(19,int(u))
          template point(k:int):Vec3=surface[row+((k)*s+40) mod 40].rawVec3
          let q=point(j)+(point(j+1)-point(j))*(u-j.float32)
          Point[Local](centre+(q-centre)*0.80),0.0055,22,8),ivory)
      rod("upper" & suffix,a[0],a[1],0.014)
      rod("lower" & suffix,a[1],a[2],0.011)
      rod("femur" & suffix,leg.hip,leg.knee,0.021)
      rod("shin" & suffix,leg.knee,leg.ankle,0.016)
      rod("sole" & suffix,leg.ankle,apply(leg.footMount(i==1),localPoint(0,-0.06,0.15)).rawVec3,0.02)
      for j,q in [a[0],a[1],a[2],leg.hip,leg.knee,leg.ankle]:
        knob("pivot" & suffix & "_" & $j,q,if j<3:0.021'f32 else:0.032'f32)
    return
  let layer=case view
    of fibresView:contractile
    of fasciaView:fascia
    else:adipose
  let finish=case view
    of fibresView:deep
    of fasciaView:shell
    else:clay
  art.put(site,"surface",actor.bodySurface(legs,t,beat,layer,throat),finish)
  if view==fibresView:
    for i,r in actor.bodySample(t).routes:
      let colour=enamel(vec3(0.53+0.42*r.excitation,0.066+0.22*r.excitation,0.039),0,0.52)
      # Display the routed fibres at the surface of the contractile layer.
      let path=r.path
      let radius=r.state.radius
      art.put(site,"fibre" & $i,sweep(proc(t:float32):Point[Local]=
        let u=t*(routeSamples-1)
        let j=min(int(u),routeSamples-2)
        Point[Local](path[j]+(path[j+1]-path[j])*(u-j.float32)),
        proc(t:float32):float32=radius*(0.30+0.70*sin(PI.float32*t)),24,12),colour)

proc studyHead*(head:Mesh,pose:Pose,throat:seq[Point[Local]]):Mesh =
  ## The performance mesh includes a hidden neck extension below the collar.
  ## Draw that overlap inside the torso below the first measured section.
  if throat.len!=neckCols*(neckRows+1):
    raise newException(ValueError,"Expected full posed throat sections")
  var centre:Vec3
  for i in 0..<neckCols:centre=centre+throat[i].rawVec3
  centre=centre*(1'f32/neckCols)
  let back=inverse(pose).value
  # Interpolate along the measured rim. Nearest-column heights make
  # a visible staircase in profile, particularly on a banked head.
  var directions:array[neckCols,Vec3]
  for i,d in directions.mpairs:
    let q=throat[i].rawVec3-centre
    d=unit(vec3(q[0],0,q[2]))
  var keep=newSeq[float32](head.vertices.len)
  var index= -1
  result=head.deform(proc(p:Point[Local],u,v:float32):Point[Local]=
    inc index
    let at=apply(pose,p).rawVec3
    if at[1]>centre[1]+0.058:return p
    let offset=vec3(at[0]-centre[0],0,at[2]-centre[2])
    if dot(offset,offset)<1e-12:return p
    let dir=unit(offset)
    var k=0
    for i,d in directions:
      if dot(d,dir)>dot(directions[k],dir):k=i
    let left=(k+neckCols-1) mod neckCols
    let right=(k+1) mod neckCols
    let j=if dot(dir-directions[k],directions[right]-directions[left])>0:right else:left
    let edge=directions[j]-directions[k]
    let f=clamp(dot(dir-directions[k],edge)/max(1e-9'f32,dot(edge,edge)),0'f32,1'f32)
    let depth=throat[k].y*(1-f)+throat[j].y*f-at[1]
    # Carry the original surface tangent past the crossing. Fold only
    # the concealed skirt of the head mesh into the neck.
    keep[index]=ease(-0.012,0,depth)
    let blend=0.38*ease(0.003,0.039,depth)
    if blend==0:return p
    apply(back,Point[Local](at-offset*blend)))
  for i,w in keep:
    if w>0:
      result.normals[i]=Normal[Local](unit(result.normals[i].rawVec3*(1-w)+head.normals[i].rawVec3*w))


proc studySkin*(take:HumanTake,t:Tick,role:Performer,note:ActingPose):Mesh =
  ## Join a posed cast head to the walking body before estimating normals.
  let pose=take.sampleHuman(t)
  let head=role.studyCage(note.body.face,role.reactionMotion(note.body,note.crown))
  for p in head.vertices.mitems:p=apply(note.body.head,p)
  take.body.bodySurface(take.legs,t,pose.beat,head=head,eyeY=(role.eyes[0][1]+role.eyes[1][1])*0.5,collar=note.body.collar)

proc studyHuman*(art:var Sculpture,site:Mount,t:Tick,take:HumanTake,
                 role:Performer,note:ActingPose) =
  ## Draw the unloaded performance directly. Preserve the planted shoe
  ## proxy for floor reference and show hands at the unguarded wrists.
  let pose=take.sampleHuman(t)
  let clay=enamel(vec3(0.28,0.50,0.55),0,0.75)
  art.put(site,"surface",take.studySkin(t,role,note),clay)
  art.addFootwear(site,pose.beat,clay,clay,clay)
  art.walkingHands(site,pose.beat,pose.hands,clay,trouserGuard=false)
