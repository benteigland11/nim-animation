## Volumetric secondary motion in the acting track's shoulder frame.
## Bake both pads once at a fixed rate. Film and shutter samples are read-only.
when defined(sculptProduction):
  {.error: "Volumetric cheeks are in development. Use a development build or production addReaction".}
import std/math
import ./subtext
import ../../cg/modeling_tetra_elasticity_nim/src/tetra_elasticity_lib
export subtext

const
  nx=5
  ny=5
  nz=3
  plane=nx*ny
  nodes=plane*nz
  surface=plane*(nz-1)
  step=200'i64 # 240 Hz on the 48 kHz scene clock
  dt=step.float32/48000

func lattice():array[6*(nx-1)*(ny-1)*(nz-1),Tetrahedron] =
  # Six conforming tetrahedra per brick. Each face uses its low-high diagonal.
  var n=0
  for z in 0..<nz-1:
    for y in 0..<ny-1:
      for x in 0..<nx-1:
        let a=x+nx*y+plane*z
        for p in [[1,nx,plane],[1,plane,nx],[nx,1,plane],[nx,plane,1],[plane,1,nx],[plane,nx,1]]:
          result[n]=[a,a+p[0],a+p[0]+p[1],a+p[0]+p[1]+p[2]]
          inc n

const cells=lattice()

type
  Feature = enum lidRoll,foldBank,mouthEdge
  FeatureMotion = array[Feature,Vec3]
  FacialCoupling* = object
    gain:array[Feature,float32]
  Attachment = object
    vertex:int
    carry,relief:float32
  Bindings = array[Feature,seq[Attachment]]
  CheekMaterial* = object
    density,stiffness,bulk,damping,lift,skinMass,skinDrive:float32
    iterations:int
  CheekStats* = object
    minRatio*,maxRatio*,totalRatio*:float32
    travelMm*:float32
    centreMm*:Vec3
  SkinLink = object
    vertex:int
    node:array[3,int]
    weight:Vec3
  Grid = array[nodes,Vec3]
  Pad = object
    rest,position,previous:Grid
    drive:array[plane,Vec3]
    solid:Solid
    motion,velocity:FeatureMotion
    motor:array[Muscle,FeatureMotion]
    pull:FeatureMotion
    origin:FeatureMotion
  Sample = object
    offset:array[plane,Vec3]
    motion:FeatureMotion
    stats:CheekStats
  CheekTake* = ref object
    actor:CastFace
    track:ActingTrack
    first,last:Tick
    links:array[2,seq[SkinLink]]
    attached:array[2,Bindings]
    frames:seq[array[2,Sample]]

func cheekMaterial*(density=980'f32,stiffness=6100'f32,bulk=75000'f32,
                    damping=40'f32,liftMm=3.4'f32,iterations=8,
                    skinMassGrams=0.25'f32,skinDrive=0.55'f32):CheekMaterial =
  ## Each mobile skin region has an effective mass. Zero selects the
  ## historical one-way transfer. Zero skinDrive leaves passive resistance.
  if not (density in 100'f32..2500'f32 and stiffness in 100'f32..1e6'f32 and
      bulk in 100'f32..1e7'f32 and damping in 0'f32..400'f32 and
      liftMm in 0'f32..6'f32 and iterations in 1..64 and
      (skinMassGrams==0 or skinMassGrams in 0.01'f32..5'f32) and
      skinDrive in 0'f32..1'f32):
    raise newException(ValueError,"Invalid cheek material")
  CheekMaterial(density:density,stiffness:stiffness,bulk:bulk,
    damping:damping,lift:liftMm*0.001,iterations:iterations,
    skinMass:skinMassGrams*0.001,skinDrive:skinDrive)

const naturalCheeks* = cheekMaterial()
const feedForwardCheeks* = cheekMaterial(skinMassGrams=0)

func facialCoupling*(lids=1'f32,folds=1'f32,corners=1'f32):FacialCoupling =
  ## Output weights on the shared solve. Zero isolates a feature for review.
  result.gain=[lids,folds,corners]
  for g in result.gain:
    if not (g in 0'f32..1.5'f32):raise newException(ValueError,"Invalid facial coupling")

const naturalCoupling* = facialCoupling()

# Three damped attachments share tension along each side of the face.
# Backward Euler, equal unit masses. Use the inverse of the symmetric
# three-point system once at compile time, including both neighbour links.
const
  traction=(dt*145'f32)^2
  drag=dt*198'f32
  link=0.62'f32*traction
  support=0.64'f32*traction
  # Condense velocity damping and the prescribed muscle spring into
  # the XPBD prediction. Its effective mass uses the same diagonal.
  diagonal=1+drag+support
  centreNode=surface+plane div 2
  predictionSize=nodes+ord(high(Feature))+1
  endMass=1+drag+traction+link
  midMass=endMass+link
  pivot=midMass-2*link*link/endMass
  # Lattice x runs from nose to ear on both sides. Sample actual simulated
  # travel above, beside and below the central pad, in head space.
  probes:array[Feature,int]=[lidRoll:3*nx+1,foldBank:2*nx+1,mouthEdge:nx+1]
static:
  doAssert pivot>0 and nx==5 and ny==5
  for k in probes:doAssert k in 0..<plane

type Prediction=array[predictionSize,Vec3]

template particle(zone:Feature):int = nodes+ord(zone)

proc bindFeedback(pad:var Pad,role:Performer,side:int,bound:Bindings,mat:CheekMaterial) =
  # Project the actor's actual sparse muscle shapes onto the same regions
  # that receive the simulated motion. New expression units participate
  # without a per-character list of channels or an extra pose evaluation.
  var sums:array[Feature,float32]
  for zone,patch in bound:
    for a in patch:sums[zone]+=a.carry
    if sums[zone]<=0:raise newException(ValueError,"Missing facial support for " & $zone)
  for unit in Muscle:
    let deltas=role.controlOffsets(unit)
    pad.motor[unit][lidRoll]=role.lowerLidTravel(side,deltas)
    for zone,patch in bound:
      if zone==lidRoll:continue
      var projected:Vec3
      for a in patch:projected=projected+deltas[a.vertex]*a.carry
      pad.motor[unit][zone]=projected*(1/sums[zone])
  # The asymmetric pull is a procedural action outside the muscle atlas.
  pad.pull[mouthEdge]=cornerStroke(side)
  let stiffness=mat.skinMass/(dt*dt)
  for zone,k in probes:
    let index=pad.solid.addParticle(mat.skinMass*diagonal)
    doAssert index==particle(zone)
    pad.origin[zone]=pad.rest[surface+k]*0.68+pad.rest[centreNode]*0.32
    pad.solid.stitch(index,surface+k,centreNode,0.32,stiffness*traction)
  # These springs transmit differences in displacement, so preserve the
  # per-actor rest spacing between the lid, alar bank and lip corner.
  template neighbour(zone:static[Feature]) =
    static:doAssert zone!=foldBank
    pad.solid.stitch(particle(zone),particle(foldBank),particle(foldBank),
      0,stiffness*link,pad.origin[zone]-pad.origin[foldBank])
  neighbour(lidRoll)
  neighbour(mouthEdge)

proc predictSkin(pad:var Pad,body:BodyPose,side:int,mat:CheekMaterial,p:var Prediction) =
  var target:FeatureMotion
  for unit in Muscle:
    let w=body.face.articulation(unit)
    if w!=0:
      for zone in Feature:target[zone]=target[zone]+pad.motor[unit][zone]*w
  for zone in Feature:
    let travel=target[zone]+pad.pull[zone]*body.cornerPull[side]
    # Deep sliding tissue follows only a fraction of the primary skin
    # excursion. Smooth saturation limits travel on extreme jaw openings.
    let slide=travel*(mat.skinDrive/sqrt(1+dot(travel,travel)/(0.006'f32^2)))
    let rhs=pad.motion[zone]*(1+drag)+pad.velocity[zone]*dt+slide*support
    p[particle(zone)]=pad.origin[zone]+rhs*(1/diagonal)

proc transmit(pad:var Pad,s:var Sample) =
  var rhs:FeatureMotion
  for zone,k in probes:
    let target=s.offset[k]*0.68+s.offset[plane div 2]*0.32
    rhs[zone]=pad.motion[zone]*(1+drag)+pad.velocity[zone]*dt+target*traction
  s.motion[foldBank]=(rhs[foldBank]+(rhs[lidRoll]+rhs[mouthEdge])*(link/endMass))*(1/pivot)
  for zone in [lidRoll,mouthEdge]:
    s.motion[zone]=(rhs[zone]+s.motion[foldBank]*link)*(1/endMass)

func attachments(role:Performer,side:int):Bindings =
  let s=role.anatomy.side[side]
  let sign=side.float32*2-1
  let scale=clamp(abs(s.lower[8][0]-s.lower[0][0])/0.022,0.78'f32,1.25'f32)
  let mm=1000/scale
  let corner=s.seam[5]
  for k in 0..<role.restCount:
    let p=role.restPoint(k)
    let x=p[0]
    let y=p[1]
    if sign*(x-s.seam[0][0])<0.006:continue
    let lid=s.lidSection(x)
    let below=(lid.lower-y)*mm
    if below<2.4:continue
    let lip=s.lipSection(x)
    let arc=s.smileFold(y)
    let outside=(abs(x)-arc.x)*mm
    let u=sign*(x-s.eye[0])*mm
    let h=(y-corner[1])*mm
    let dx=sign*(x-corner[0])*mm
    let front=ease(-0.010,-0.003,p[2]-s.cheek[2])
    if front<=0:continue
    template bell(d,w:float32):float32 = exp(-(((d)/(w))^2))
    template attach(zone:static[Feature],mask,slide,roll:float32) =
      block:
        let weight=front*mask
        if weight>0.0005:
          result[zone].add Attachment(vertex:k,carry:weight*(slide),relief:weight*(roll))
    # The lower roll gathers below the wet margin. Its trough follows the
    # eye contour and falls away laterally toward the cheekbone.
    let v=below-0.13*u
    let rim=ease(2.4,5.2,below)*ease(18,10,below)*bell(u,14)*
      ease(-0.006,-0.002,p[2]-s.lower[4][2])
    attach lidRoll,rim,bell(v-8,6),bell(v-5.5,3.1)-0.46*bell(v-11,3.4)
    # Skin on the lateral bank gathers against the alar attachment. Fade
    # before crossing either lip. Retain the actor's own curved fold path.
    let free=max(ease(1.04,1.28,lip.extent),ease(0.003,0.010,y-lip.top))
    let line=ease(-0.16,0.16,arc.extent)*ease(1.16,0.72,arc.extent)*free
    attach foldBank,line,bell(outside-3,7),
      bell(outside-4.8,4.3)-0.91*bell(outside+0.7,2.9)
    # Both rolls share one displacement at the oral commissure. Do not
    # tug the central seal or the surfaces inside the mouth.
    let edge=ease(0.77,1.01,lip.extent)*ease(-0.006,-0.002,p[2]-lip.depth)*
      bell(max(0'f32,abs(h)-2),8)*bell(dx-1,8)
    attach mouthEdge,edge,1,0

proc transfer(bound:Bindings,flow:FeatureMotion,profile:FacialCoupling,
              sign,blink:float32,cage:var ControlCage) =
  # Specialize the directional response and the fold relief per region.
  # A side-to-side inertial slide must not read as a full smile.
  template applyZone(zone:static[Feature],slide:Vec3,bulge:float32) =
    block:
      let gain=profile.gain[zone]
      if gain>0:
        let carry=(slide)*gain
        let depth=(bulge)*gain
        for a in bound[zone]:
          let d=carry*a.carry+vec3(0,0,depth*a.relief)
          cage.vertices[a.vertex]=cage.vertices[a.vertex]+d
  let lid=flow[lidRoll]
  let fold=flow[foldBank]
  let edge=flow[mouthEdge]
  let gather=max(0'f32,0.70*fold[1]+0.30*edge[1]-0.12*sign*fold[0])
  let open=1-0.74*blink
  applyZone lidRoll,vec3(0.15*lid[0],0.69*lid[1],0.23*lid[2])*open,
    0.49*max(0'f32,lid[1])*open
  applyZone foldBank,vec3(0.24*fold[0],0.48*fold[1],0.29*fold[2]),0.68*gather
  applyZone mouthEdge,vec3(0.19*edge[0]+sign*0.15*gather,0.59*edge[1],
    0.23*edge[2]-0.13*gather),0

func makePad(role:Performer,side:int,mat:CheekMaterial,links:var seq[SkinLink]):Pad =
  let s=role.anatomy.side[side]
  let hand=2*side.float32-1
  let centre=s.cheek*0.76+s.highCheek*0.24
  let width=abs(s.temple[0]-s.wing[0])*0.64
  let height=(s.lower[3][1]-s.seam[5][1])*0.47
  let thickness=0.009+0.009*s.fullness+0.002*role.anatomy.maturity
  if width<0.009 or height<0.009:raise newException(ValueError,"Incomplete cheek anchors")
  # A curved slab between the deep attachment and the sliding surface.
  # The lateral slope follows the temple, the vertical slope the cheek pads.
  let slope=clamp((s.temple[2]-s.wing[2])/(width/0.64),-0.75'f32,0.15'f32)
  let tilt=clamp((s.highCheek[2]-s.lowCheek[2])/max(0.005'f32,s.highCheek[1]-s.lowCheek[1]),-0.4'f32,0.4'f32)
  template skinZ(u,v:float32):float32 =
    centre[2]+slope*width*u+tilt*height*v-0.004*u*u-0.002*v*v
  var pinned:array[nodes,bool]
  for y in 0..<ny:
    for x in 0..<nx:
      let u=2*x.float32/(nx-1)-1
      let v=2*y.float32/(ny-1)-1
      let j=x+nx*y
      # An inferomedial attachment slides toward the malar anchor.
      let pull=exp(-1.7*(u+0.28)^2-2.3*(v+0.43)^2)
      result.drive[j]=vec3(hand*0.39,1,0.04)*(pull*mat.lift*s.mobility)
      for z in 0..<nz:
        let k=j+z*plane
        let depth=thickness*(1-0.21*u*u-0.19*v*v)*(1-z.float32/(nz-1))
        result.rest[k]=vec3(centre[0]+hand*u*width,centre[1]+v*height,skinZ(u,v)-depth)
        pinned[k]=z==0
  result.position=result.rest
  result.previous=result.rest
  result.solid=elasticSolid(result.rest,cells,pinned,mat.density,mat.stiffness,mat.bulk)
  for i in 0..<role.restCount:
    let q=role.restPoint(i)
    let u=(q[0]-centre[0])*hand/width
    let v=(q[1]-centre[1])/height
    if abs(u)>=1 or abs(v)>=1:continue
    let lid=s.lidSection(q[0])
    let lip=s.lipSection(q[0])
    # Follow the oblique malar ridge. Narrow the attachment as it passes
    # the mouth and approaches the jaw, independently of the brick edges.
    let radius=sqrt(((u-0.13*v)/(0.91+0.07*v))^2+((v-0.12*u)/0.98)^2)
    let mask=ease(1,0.16,radius)*ease(1,0.80,abs(u))*ease(1,0.80,abs(v))*
      ease(-0.010,-0.003,q[2]-skinZ(u,v))*
      ease(0.005,0.013,lid.lower-q[1])*ease(0.002,0.012,hand*(q[0]-s.wing[0]))*
      max(ease(1.02,1.45,lip.extent),ease(0.005,0.014,q[1]-lip.top))
    if mask<=0:continue
    # Barycentric skin binding uses exactly the exposed tetrahedron faces.
    let fx=(u+1)*0.5*(nx-1)
    let fy=(v+1)*0.5*(ny-1)
    let x=min(nx-2,int(fx))
    let y=min(ny-2,int(fy))
    let a=x+nx*y
    let dx=fx-x.float32
    let dy=fy-y.float32
    let mid=if dx>=dy:a+1 else:a+nx
    links.add SkinLink(vertex:i,node:[a,mid,a+1+nx],
      weight:vec3(1-max(dx,dy),abs(dx-dy),min(dx,dy))*mask)
  if links.len==0:raise newException(ValueError,"Cheek has no skin attachment")

func contraction(body:BodyPose,side:int):float32 =
  let eye=if side==0:narrowR else:narrowL
  clamp(body.face[corners]+0.35*body.face[eye]+0.52*body.cornerPull[side]+
    0.14*body.response.brace,-0.35'f32,1'f32)

proc advance(pad:var Pad,prev,now:Pose,body:BodyPose,side:int,mat:CheekMaterial):Sample =
  # Predict free flight in the shoulder frame. Damp only velocity relative
  # to the moving head so uniform translation cannot load the material.
  let inv=inverse(body.head)
  if inv.issues.len>0:raise newException(ValueError,"Singular head transform")
  let decay=exp(-mat.damping*dt)
  var predicted:Prediction
  let drive=contraction(body,side)
  for k in 0..<plane:predicted[k]=pad.rest[k]+pad.drive[k]*drive
  for k in plane..<nodes:
    let q=Point[Local](pad.position[k])
    let older=apply(prev,Point[Local](pad.previous[k]))
    let current=apply(now,q)
    let relative=apply(prev,q)-older
    let offset=(current-apply(prev,q)).rawVec3+relative.rawVec3*decay
    predicted[k]=apply(inv.value,Point[Local](current.rawVec3+offset)).rawVec3
  var r:VolumeReport
  if mat.skinMass>0:
    pad.predictSkin(body,side,mat,predicted)
    r=pad.solid.project(predicted,dt,mat.iterations)
    for zone in Feature:result.motion[zone]=predicted[particle(zone)]-pad.origin[zone]
  else:
    r=pad.solid.project(predicted.toOpenArray(0,nodes-1),dt,mat.iterations)
  if r.minRatio<=0:raise newException(ValueError,"Inverted cheek cell")
  pad.previous=pad.position
  for k in 0..<nodes:pad.position[k]=predicted[k]
  result.stats=CheekStats(minRatio:r.minRatio,maxRatio:r.maxRatio,totalRatio:r.totalRatio)
  for k in 0..<plane:
    let d=predicted[surface+k]-pad.rest[surface+k]
    result.offset[k]=d
    result.stats.travelMm=max(result.stats.travelMm,length(d)*1000)
  result.stats.centreMm=result.offset[plane div 2]*1000
  if mat.skinMass==0:pad.transmit(result)
  for zone in Feature:
    pad.velocity[zone]=(result.motion[zone]-pad.motion[zone])*(1/dt)
  pad.motion=result.motion

proc bakeCheeks*(actor:CastFace,track:ActingTrack,first,last:Tick,
                 material=naturalCheeks):CheekTake =
  ## Include a neutral lead-in. The first two poses seed the head velocity.
  let start=int64(first)
  let stop=int64(last)
  if actor==nil or actor.role.anatomy==nil or track==nil or stop<=start or
      start<low(int64)+step or stop>high(int64)-step or material.iterations==0:
    raise newException(ValueError,"Invalid cheek bake")
  result=CheekTake(actor:actor,track:track,first:first,last:last)
  var pads:array[2,Pad]
  for i in 0..1:
    pads[i]=makePad(actor.role,i,material,result.links[i])
    result.attached[i]=attachments(actor.role,i)
    if material.skinMass>0:
      pads[i].bindFeedback(actor.role,i,result.attached[i],material)
  var prev=track(Tick(start-step)).body.head
  var now=track(first).body.head
  var rest:array[2,Sample]
  for s in rest.mitems:s.stats=CheekStats(minRatio:1,maxRatio:1,totalRatio:1)
  result.frames.add rest
  var time=start
  while time<stop:
    time+=step
    var next=track(Tick(time)).body
    next.face=next.face.resolveExpression
    var sample:array[2,Sample]
    for i in 0..1:
      sample[i]=pads[i].advance(prev,now,next,i,material)
    result.frames.add sample
    prev=now
    now=next.head

template cheekPerformance*(actor:CastFace,direction:typed,first,last:static[Tick],
                           material:CheekMaterial=naturalCheeks):CheekTake =
  ## Specialize a reusable (Performer, Tick) -> ActingPose direction for
  ## this cast member. Reject empty clips at compile time.
  static:
    doAssert int64(last)>int64(first), "Cheek performance needs an increasing interval"
  block:
    # Keep the capture local even when the shot is declared at module scope.
    proc build(subject:CastFace,mat:CheekMaterial):CheekTake =
      func sample(at:Tick):ActingPose=direction(subject.role,at)
      bakeCheeks(subject,sample,first,last,mat)
    build(actor,material)

func read(take:CheekTake,t:Tick):array[2,Sample] =
  if take==nil or int64(t)<int64(take.first) or int64(t)>int64(take.last):
    raise newException(ValueError,"Outside baked cheek interval")
  let elapsed=int64(t)-int64(take.first)
  let a=int(elapsed div step)
  let f=(elapsed mod step).float32/step.float32
  result=take.frames[a]
  if f==0:return
  for i,s in result.mpairs:
    let b=take.frames[a+1][i]
    for k,q in s.offset.mpairs:q=q+(b.offset[k]-q)*f
    for k,q in s.motion.mpairs:q=q+(b.motion[k]-q)*f
    for name,val,other in fieldPairs(s.stats,b.stats):
      val=val+(other-val)*f

func cheekStats*(take:CheekTake,t:Tick):array[2,CheekStats] =
  ## Cell statistics at a fixed solver tick, independent of the film rate.
  let pair=take.read(t)
  for i in 0..1:result[i]=pair[i].stats

proc addCheeks*(art:var Sculpture,parent:Mount,take:CheekTake,t:Tick,enabled=true,
                coupling=naturalCoupling) =
  ## Control and treatment share the same primary rig, pose, gaze and shading.
  let data=take.read(t)
  let actor=take.actor
  let pose=take.track(t)
  var body=pose.body
  # Replace the older four-sample estimate rather than doubling the recoil.
  body.cheekLag=default(typeof(body.cheekLag))
  body.recoil=default(typeof(body.recoil))
  let base=actor.role.reactionMotion(body,pose.crown)
  let deform:TissueMotion=proc(cage:var ControlCage,e:Expression,orbits:array[2,Pose]) =
    base(cage,e,orbits)
    if enabled:
      for side,links in take.links:
        for link in links:
          var d:Vec3
          for j,node in link.node:d=d+data[side].offset[node]*link.weight[j]
          cage.vertices[link.vertex]=cage.vertices[link.vertex]+d
        take.attached[side].transfer(data[side].motion,coupling,2*side.float32-1,
          e[[closeR,closeL][side]],cage)
  art.addCastHead(parent.child("cast",body.head),actor,body.face,pose.mark,
    motion=deform,hinge=body.hinge,tongue=body.tongue)
