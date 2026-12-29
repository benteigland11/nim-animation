# Included by tailoring to share the measured block and collar coordinates.
# This bake needs no garment, fabric or drape simulation.
const bodyStep* = 400 # 120 Hz

type
  RecruitmentTrack* = proc(t:Tick):BodyDrives {.closure,noSideEffect.}
  TrunkBones* = object
    spine*:array[6,Vec3]
    arm*:array[2,array[3,Vec3]]
    blades*,clavicles*,bladeTips*,armOutward*:array[2,Vec3]
  BodyLayer* = enum contractile, fascia, adipose
  BodySample* = object
    skeleton*:TrunkBones
    upperArms*:array[2,ArmTissue]
    routes*:seq[RoutePose]
    layers*:array[BodyLayer,seq[Point[Local]]]
    volume*:AbdomenStats
    lagMm*:float32
    bustShift*:array[2,Vec3] # displacement of each pad in actor metres
  TorsoSection* = object
    ## Skin measurements only, in the actor frame. No pattern or solver state.
    body*:seq[Point[Local]]
    hipBreadth*,seatDepth*,thighGirth*,neckRadius*:float32
  BodyTake* = ref object
    size:BlockSize
    solid:Solid
    frames:seq[BodySample]
    track:TorsoTrack
    plan:AnatomyPlan

static:
  doAssert bodyColumns==drapeCols and beltRing==waistRow

func articulate*(plan:AnatomyPlan,p:TorsoPose):TorsoPose =
  result=p
  template limit(x:untyped,j:BodyJoint)=x=plan.restricted(j,x)
  limit(result.stance.incline,lumbarFlex)
  limit(result.stance.turn,spinalTwist)
  limit(result.stance.bank,lateralBend)
  for i,a in result.stance.arms.mpairs:
    limit(result.stance.shoulders[i].elevation,clavicleLift)
    limit(a.swing,shoulderFlex)
    let flex=0.24+a.bend+a.flexion
    a.flexion+=plan.restricted(elbowFlex,flex)-flex

func bones(m:BlockSize,p:TorsoPose):TrunkBones =
  let s=p.stance
  template mount(q:Point[Local]):Vec3=apply(p.collar,s.pivot(q)).rawVec3
  for j,v in result.spine.mpairs:
    let k=9-1.25*j.float32
    let y=spline([109'f32,140,160,176,209,262,321,378,435,493,571,660],k)+
      (m.drop-207)*ease(0.12,2.74,k)+m.length*ease(3,11,k)
    v=mount(localPoint(0,-0.001*y,-0.042))
  for i,a in result.arm.mpairs:
    let h=m.drop+m.arm
    let socket=m.armCenter(s,i,m.drop)
    let (axis,_,lateral)=s.armBasis(i)
    template follow(v:Point[Local]):Vec3=apply(p.collar,s.rigidArm(socket,v)).rawVec3
    a[0]=mount(socket)
    a[1]=follow(Point[Local](socket.rawVec3+axis*(m.arm*0.001)))
    a[2]=follow(m.armCenter(s,i,h+m.forearmLength*1000))
    result.armOutward[i]=unit(follow(Point[Local](socket.rawVec3+lateral))-a[0])*(2*i.float32-1)
    let q=s.shoulders[i]
    let marks=m.landmarks(s,i)
    template placed(v:Vec3):Vec3=apply(p.collar,Point[Local](v)).rawVec3
    result.blades[i]=placed(marks.blade)
    result.bladeTips[i]=placed(marks.tip)
    result.clavicles[i]=result.spine[^1]*0.38+a[0]*0.62
    if q.link>0:
      let target=placed(marks.root)*0.38+a[0]*0.62
      result.clavicles[i]=result.clavicles[i]+(target-result.clavicles[i])*q.link

func recruitment(p:TorsoPose):BodyDrives =
  let s=p.stance
  for i,d in result.mpairs:
    let turn=(s.turn-s.pelvicTurn)*(2*i.float32-1)
    let load=abs(s.incline)+s.rounding+0.3*p.thighLift[i]
    d[curl]=0.12+p.brace*0.55+0.18*p.breath+load*0.75
    d[rotateIn]=0.08+turn*1.9+load*0.48
    d[rotateOut]=0.08-turn*1.9+load*0.42
    d[extendBack]=0.10+load*1.35
    d[liftArm]=0.06+abs(s.arms[i].swing)*0.48+abs(s.arms[i].outward)*0.65
    d[drawArm]=0.08+max(0'f32,s.arms[i].swing)*0.65+s.shoulders[i].protraction
    for x in d.mitems:x=clamp(x,0'f32,1'f32)

func envelope(m:BlockSize,p:TorsoPose):seq[Point[Local]] =
  result=newSeq[Point[Local]](drapeCols*(waistRow+1))
  for i,v in result.mpairs:
    v=apply(p.collar,m.torsoPoint(p,angle(i),station(i),true))

func spoke(i:int,p:TorsoPose):Vec3 =
  let a=angle(i)
  let k=station(i)
  let t=p.stance.turn*ease(9,4,k)+p.stance.pelvicTurn*ease(6,11,k)
  apply(p.collar,Direction[Local](vec3(sin(a+t),0,cos(a+t)))).rawVec3

func trace(r:FibreRoute,points:seq[Point[Local]],bones:TrunkBones,
           p:TorsoPose,depth:float32):array[routeSamples,Vec3] =
  # Follow the changing contour between endpoints. Interpolate along the
  # discrete route to avoid coincident points on short fibres.
  var knots:array[routeSamples,Vec3]
  var count=0
  for i,id in r.via:
    if i>0 and id==r.via[i-1]:continue
    knots[count]=points[id].rawVec3-spoke(id,p)*(depth+0.55*r.radius)
    inc count
  for k,b in [r.origin.bone,r.insertion.bone]:
    let j=k*(count-1)
    let arm=bones.arm[r.side]
    case b
    of humerus:knots[j]=arm[0]+(arm[1]-arm[0])*0.25
    of scapula:knots[j]=bones.blades[r.side]
    of clavicle:knots[j]=bones.clavicles[r.side]
    else:discard
  for i,v in result.mpairs:
    let f=i.float32*(count-1).float32/(routeSamples-1)
    let j=min(count-2,int(f))
    v=knots[j]+(knots[j+1]-knots[j])*(f-j.float32)

type PadState = object
  last,previous,offset,speed:Vec3

func followRibs(state:var PadState,anchor:Vec3,n:int,r:BustResponse):Vec3 =
  # A spring relative to the accelerating rib surface. The relaxed
  # geometry includes static sag. Integrate velocity implicitly at 120 Hz.
  const dt=bodyStep.float32/48000
  if n>=2:
    let acc=(anchor-state.last*2+state.previous)*(1'f32/(dt*dt))
    let omega=Turn*r.frequency
    let stiffness=omega*omega
    let inv=1'f32/(1+dt*(2*r.damping*omega+dt*stiffness))
    state.speed=(state.speed-(acc+state.offset*stiffness)*dt)*inv
    state.offset=state.offset+state.speed*dt
  state.previous=state.last
  state.last=anchor
  state.offset*(r.travel/sqrt(r.travel*r.travel+dot(state.offset,state.offset)))

proc bakeBody*(build:TorsoBuild,grade:TorsoGrade,track:TorsoTrack,last:Tick,
               plan=humanFrame,drive=1'f32,muscles:RecruitmentTrack=nil,arms:ArmRecruitment=nil):BodyTake =
  ## Fixed-clock history. Drive zero preserves the passive path stretch.
  if build==TorsoBuild.byCut or grade.hips==0 or track==nil or int64(last)<0 or
      drive notin 0'f32..1'f32:raise newException(ValueError,"Expected a fitted actor and motion")
  let m=build.graded(grade)
  let rest=TorsoPose(collar:identity[Local,Local](),breath:0.5)
  let neutral=m.envelope(rest)
  let skeleton=m.bones(rest)
  let solid=m.abdominalWall(true)
  result=BodyTake(size:m,track:track,plan:plan.finishPlan,solid:solid)
  var lengths:seq[float32]
  for r in plan.routes:lengths.add pathLength(r.trace(neutral,skeleton,rest,plan.fat))
  let count=neutral.len
  # This volume belongs to the outer tissue. Keep contractile paths,
  # fascia and the skeleton independent of superficial projection.
  var fullness=newSeq[float32](count)
  if m.figure.projection>0:
    for i,v in fullness.mpairs:
      v=m.frontVolume(sin(angle(i)),cos(angle(i)),station(i))*0.001
  let response=m.figure.response
  var pads:array[2,PadState]
  var links:seq[tuple[index,side:int,weight:float32]]
  var total:array[2,float32]
  if response.frequency>0:
    for i,depth in fullness:
      if depth<=0:continue
      let x=sin(angle(i))
      let side=int(x>0)
      let w=depth*depth
      total[side]+=w
      links.add (i,side,w)
  var speed,old,older,lag=newSeq[Vec3](count)
  var armState:array[2,ArmLoads]
  var excitation=newSeq[float32](lengths.len)
  const dt=bodyStep.float32/48000
  # A patch of fat has effective moving mass proportional to its thickness.
  let mass=plan.fat*20
  let inv=1'f32/(mass+dt*(plan.damping+dt*plan.stiffness))
  for n in 0..(int64(last)+bodyStep-1) div bodyStep:
    let p=plan.articulate(track(Tick(n*bodyStep)))
    if not (p.breath in 0'f32..1'f32 and p.brace in 0'f32..1'f32) or inverse(p.collar).issues.len>0:
      raise newException(ValueError,"Invalid body pose")
    let skin=m.envelope(p)
    let cue=if muscles==nil:p.recruitment else:muscles(Tick(n*bodyStep))
    var f=BodySample(skeleton:m.bones(p))
    for side,arm in p.stance.arms:
      let flex=0.24+arm.bend+arm.flexion
      let bend=clamp(flex/2.3,0'f32,1'f32)
      let lift=cue[side][liftArm]
      let targets:ArmLoads=if arms!=nil:arms(Tick(n*bodyStep),side) else:
        [lift,0.65*lift,0.35*cue[side][drawArm],bend,0.82*bend,0.17*(1-bend)]
      for h,x in armState[side].mpairs:
        let goal=drive*targets[h]
        if goal notin 0'f32..1'f32:raise newException(ValueError,"Invalid upper arm recruitment")
        x+=(goal-x)*(if n==0:1'f32 elif goal>x:0.31'f32 else:0.14'f32)
      let girth=if m.figure.armScale>0:m.figure.armScale else:clamp(sqrt(m.chest/151'f32),0.86'f32,1.16'f32)
      f.upperArms[side]=upperArmTissue(m.arm,girth,arm.swing,flex,armState[side])
    var pull=newSeq[Vec3](count)
    var radial=newSeq[float32](lengths.len)
    var along=newSeq[Vec3](lengths.len)
    for i,r in plan.routes:
      let path=r.trace(skin,f.skeleton,p,plan.fat)
      let target=drive*cue[r.side][r.drive]
      let response=if n==0:1'f32 elif target>excitation[i]:0.30'f32 else:0.14'f32
      excitation[i]+=response*(target-excitation[i])
      let state=contract(path,lengths[i],r.radius,excitation[i],r.shortening)
      f.routes.add RoutePose(path:path,state:state,excitation:excitation[i])
      radial[i]=state.radius-r.radius
      along[i]=(state.pullStart-state.pullEnd)*(0.5/3600)
    var normal=newSeq[Vec3](count)
    for i in 0..<count:normal[i]=spoke(i,p)
    for b in plan.binding:
      pull[b.vertex]=pull[b.vertex]+normal[b.vertex]*(b.normal*radial[b.fibre])+along[b.fibre]*b.tangent
    if links.len>0:
      var anchors:array[2,Vec3]
      for link in links:
        anchors[link.side]=anchors[link.side]+skin[link.index].rawVec3*link.weight
      for side,pad in pads.mpairs:
        if total[side]>0:
          f.bustShift[side]=pad.followRibs(anchors[side]*(1'f32/total[side]),n,response)
    for layer in BodyLayer:f.layers[layer].setLen(count)
    for i,q in skin:
      let col=i mod drapeCols
      let ring=i-col
      let weight=ease(1,5,station(i))*ease(9,8,station(i))
      # Fascia shares traction longitudinally and around the closed ring.
      let spread=pull[ring+(col+1) mod drapeCols]+pull[ring+(col+drapeCols-1) mod drapeCols]+
        pull[max(0,i-drapeCols)]+pull[min(count-1,i+drapeCols)]
      let sheet=(pull[i]*0.5+spread*0.125)*weight
      let fasciaPoint=q.rawVec3+sheet
      var goal=fasciaPoint
      if fullness[i]>0:
        let turn=p.stance.turn*ease(9,4,station(i))+p.stance.pelvicTurn*ease(6,11,station(i))
        let front=vec3(sin(turn),0,cos(turn))
        goal=goal+apply(p.collar,Direction[Local](front*fullness[i])).rawVec3
      if n>=2:
        let acc=(goal-old[i]*2+older[i])*(1'f32/(dt*dt))
        speed[i]=(speed[i]*mass-(lag[i]*plan.stiffness+acc*mass)*dt)*inv
        lag[i]=lag[i]+speed[i]*dt
      older[i]=old[i]
      old[i]=goal
      var drift=lag[i]*weight
      if response.frequency>0 and fullness[i]>0:
        # The central bridge shares both anchors. Replace the generic
        # lag gradually, leaving rib margins and the sternum attached.
        let share=ease(-0.23,0.23,sin(angle(i)))
        let pad=f.bustShift[0]*(1-share)+f.bustShift[1]*share
        let depth=fullness[i]*1000/m.figure.projection
        drift=drift+(pad-drift)*ease(0.05,0.88,depth)
      f.lagMm=max(f.lagMm,1000*length(drift))
      f.layers[contractile][i]=Point[Local](q.rawVec3-normal[i]*(plan.fat+0.004)+pull[i]*weight)
      f.layers[fascia][i]=Point[Local](fasciaPoint-normal[i]*plan.fat)
      f.layers[adipose][i]=Point[Local](goal+drift)
    f.volume=solid.supportAbdomen(f.layers[adipose])
    if f.volume.minRatio<=0:raise newException(ValueError,"Inverted abdominal cell at " & $n)
    result.frames.add move(f)

func bracket(take:BodyTake,t:Tick):tuple[a,b:int,w:float32] =
  let tick=clamp(int64(t),0'i64,int64(take.frames.high*bodyStep))
  let a=int(tick div bodyStep)
  (a,min(a+1,take.frames.high),float32(tick mod bodyStep)/bodyStep)

func bonesAt*(take:BodyTake,t:Tick):TrunkBones =
  ## Shutter samples evaluate the same constrained pose, avoiding shortened
  ## bones from linear interpolation of two world-space endpoints.
  let (a,_,w)=take.bracket(t)
  if w==0:return take.frames[a].skeleton
  take.size.bones(take.plan.articulate(take.track(t)))

func anchors(size:BlockSize,b:TrunkBones):HandAnchors =
  result.hipBreadth=(159+size.hip)*0.002
  result.thighGirth=size.lower.girth
  for i,arm in b.arm:
    result.wrist[i]=arm[2]
    result.axis[i]=unit(arm[2]-arm[1])

func fittedHands*(build:TorsoBuild,grade:TorsoGrade,pose:TorsoPose):HandAnchors =
  ## Match the default constrained skeleton before allocating a tissue simulation.
  let size=build.graded(grade)
  size.anchors(size.bones(humanFrame.articulate(pose)))

func handAnchors*(take:BodyTake,b:TrunkBones):HandAnchors=take.size.anchors(b)

func handAnchors*(take:BodyTake,t:Tick):HandAnchors=take.handAnchors(take.bonesAt(t))

func armAt*(take:BodyTake,t:Tick,side:int):ArmTissue =
  let (a,b,w)=take.bracket(t)
  result=take.frames[a].upperArms[side]
  if w>0:result=betweenArms(result,take.frames[b].upperArms[side],w)

func bodyLayer*(take:BodyTake,t:Tick,layer=adipose):seq[Point[Local]] =
  let (a,b,w)=take.bracket(t)
  result=take.frames[a].layers[layer]
  if w>0:
    for i,q in result.mpairs:q=lerp(q,take.frames[b].layers[layer][i],w)

func bodySample*(take:BodyTake,t:Tick):BodySample =
  ## Read an exact mechanical sample. Use bodyLayer for fractional shutters.
  if int64(t)<0 or int64(t) mod bodyStep!=0 or int64(t) div bodyStep>take.frames.high:
    raise newException(ValueError,"Expected an in-range body tick")
  take.frames[int64(t) div bodyStep]

func section(size:BlockSize,points:seq[Point[Local]]):TorsoSection =
  TorsoSection(body:points,hipBreadth:(159+size.hip)*0.002,
    seatDepth:size.lower.depth,thighGirth:size.lower.girth,neckRadius:size.throatMm*0.001/Turn)

func torsoSection*(take:BodyTake,t:Tick,layer=adipose):TorsoSection =
  ## Sample the unladen surface on the same clock as the joints.
  take.size.section(take.bodyLayer(t,layer))

func thoraxProfile*(section:TorsoSection):array[ribRow+1,
    tuple[sternum,pectoralR,pectoralL,spine,bladeR,bladeL:float32]] =
  ## Signed depths in mm along the moving chest axis, positive forward.
  ## Preserve both sides and every course from throat to lower ribs.
  static:doAssert drapeCols==40
  if section.body.len<(ribRow+1)*drapeCols:
    raise newException(ValueError,"Missing upper body sections")
  template at(row,col:int):Vec3=section.body[row*drapeCols+col].rawVec3
  let forward=unit(at(8,0)-at(8,20))
  let centre=(at(8,0)+at(8,20))*0.5
  for row,reading in result.mpairs:
    template depth(col:int):float32=dot(at(row,col)-centre,forward)*1000
    reading=(depth(0),depth(3),depth(37),depth(20),depth(17),depth(23))

func torsoSection*(frame:DrapeFrame):TorsoSection =
  ## Compatibility for callers explicitly inspecting a loaded surface.
  if frame==nil:raise newException(ValueError,"Missing fitted waist")
  frame.size.section(frame.body)

func freeTorso*(take:BodyTake,t:Tick,layer=adipose):DrapeFrame =
  ## Measurement adapter. No cloth nodes or garment pattern are constructed.
  let (a,_,_)=take.bracket(t)
  DrapeFrame(size:take.size,body:take.bodyLayer(t,layer),abdomen:take.frames[a].volume)

func bodyPlan*(actor:BodyTake):AnatomyPlan=actor.plan

func loadedVolume*(actor:BodyTake,frame:DrapeFrame):VolumeReport =
  ## Re-measure after the garment reactions, independently of the free bake.
  if frame==nil or frame.body.len<wallStart+axisStart:
    raise newException(ValueError,"Missing contact body")
  var grid:AbdominalGrid
  for i in 0..<axisStart:grid[i]=frame.body[wallStart+i].rawVec3
  grid.locateAxis()
  actor.solid.measure(grid)

func armLengths*(build:TorsoBuild,grade:TorsoGrade):array[2,float64] =
  ## Shoulder to elbow, elbow to wrist, in actor metres.
  if build==TorsoBuild.byCut:raise newException(ValueError,"Expected a fitted arm")
  let m=build.graded(grade)
  [m.arm.float64*0.001,m.forearmLength.float64]

func armRoom*(build:TorsoBuild,grade:TorsoGrade):tuple[rib,hip:float32] =
  ## Half-widths relative to the socket in actor mm. Negative values
  ## mean that the unposed shoulder already clears that section.
  if build==TorsoBuild.byCut:raise newException(ValueError,"Expected a fitted torso")
  let m=build.graded(grade)
  (max(m.chest,m.waist)-m.span,159+m.hip-m.span)

func armJoints*(p:Stance,build:TorsoBuild,grade:TorsoGrade,left:bool):array[3,Vec3] =
  ## Unfilleted socket, elbow and wrist in collar space. The same shoulder
  ## travel, humerus and forearm directions are used to draft the sleeve.
  let m=build.graded(grade)
  let i=int(left)
  let origin=armCenter(m,p,i,m.drop)
  let upper=armCenter(m,p,i,m.drop+m.arm-60)
  let wrist=armCenter(m,p,i,m.drop+m.arm+1000*m.forearmLength)
  let elbow=origin.rawVec3+unit((upper-origin).rawVec3)*(0.001*m.arm)
  result[0]=p.pivot(origin).rawVec3
  result[1]=p.rigidArm(origin,Point[Local](elbow)).rawVec3
  result[2]=p.rigidArm(origin,wrist).rawVec3
