## Bind the procedural portrait to the same cast directions as HM08.
## One-time fitting in eye-relative space. No cross-topology vertex IDs.
import std/[math,tables]
import ./casting, ./effects
export casting

type
  PortraitCast* = ref object
    rest:Mesh
    anatomy*:ref FaceAnatomy
    filmFit:ref FaceAnatomy
    layer:TissueMap
    lids:LidMap
    rhythm*:FaceRhythm
    key:uint32
    units:array[Muscle,ActionUnit]
    skin,fibres,roots,iris:Finish
    irisColor:Vec3
    scalp,locks,baby:Mesh
    stubble:Stubble
    drapedCount:int
  Cell = array[3,int]

const
  crownOffset = 0.114'f32
  radius = 0.025'f32
  m = DefaultHeadMetrics
  transferred = {low(Muscle)..high(Muscle)} - {closeL,closeR,innerL,innerR,downL,downR,corners}

func cellFor(q:Vec3):Cell =
  for k in 0..2:result[k] = int(floor(q[k]/radius))

proc fit(actor:PortraitCast,base,shaped:Performer) =
  # Estimate a smooth displacement field from the original cage. Include
  # stationary neighbours so the influence ends at the edge of each feature.
  var grid = initTable[Cell,seq[int]]()
  let eye = (base.eyes[0]+base.eyes[1])*0.5
  let scaleX = (base.eyes[1][0]-base.eyes[0][0])/(m.rightEye[0]-m.leftEye[0])
  for i in 0..<base.restCount:
    grid.mgetOrPut(cellFor(base.restPoint(i)),@[]).add i
  var moves:array[Muscle,seq[Vec3]]
  for u in transferred:moves[u] = base.controlOffsets(u)
  for k,p in actor.rest.vertices.mpairs:
    if p.y < -0.112 or p.z<0.005:continue
    let q = eye+vec3(p.x*scaleX,(p.y-m.leftEye[1])*1.08,(p.z-m.leftEye[2])*1.21)
    let c = cellFor(q)
    # The mouth and nose have dense controls. Broaden the kernel across
    # the sparsely sampled mandible so individual points cannot print through.
    let extent = 0.012+0.013*max(ease(0.013,0.045,abs(p.x)),ease(-0.061,-0.084,p.y))
    var offset:Vec3
    var dirs:array[Muscle,Vec3]
    var total = 0'f32
    for x in c[0]-1..c[0]+1:
      for y in c[1]-1..c[1]+1:
        for z in c[2]-1..c[2]+1:
          for i in grid.getOrDefault([x,y,z]):
            let source = base.restPoint(i)
            let d = q-source
            let w = 1-dot(d,d)/(extent*extent)
            if w<=0:continue
            let weight = w*w*w
            total+=weight
            offset = offset+(shaped.restPoint(i)-source)*weight
            for u in transferred:dirs[u] = dirs[u]+moves[u][i]*weight
    if total<=0:continue
    let edge = ease(0.005,0.042,p.z)*ease(-0.112,-0.091,p.y)
    let gain = edge/(0.7+total)
    # Avoid changing the globe-to-lid clearance when the cheekbones change.
    let lid = ease(0.007,0.018,length(vec3(abs(p.x)-m.rightEye[0],1.7*(p.y-m.rightEye[1]),0)))
    p = Point[Local](p.rawVec3+offset*(gain*lid))
    for u in transferred:
      let displacement = dirs[u]*gain
      if length(displacement)>1e-7:actor.units[u].addDelta(k.int32,displacement)

func filmCoords(p:Point[Local]):Vec3 =
  vec3(p.x,(p.y-m.leftEye[1])*1.08-0.104,(p.z-m.leftEye[2])*1.21+0.072)

func filmPigment(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  # Ear pieces retain their native vascular and oil masks.
  if p.varying[1]>0.08:
    s.dye = vec3(s.dye[0]*0.83,s.dye[1]*0.68,s.dye[2]*0.61)
    let bowl = exp(-14000*p.local.z*p.local.z-5700*(p.local.y+0.003)^2)
    s.dye = s.dye*(1-0.52*bowl)
    s.roughness = 0.54
    return
  var sample = p
  sample.local = Point[Local](filmCoords(p.local))
  let q = p.varying
  let x = abs(q[0])
  let y = q[1]+0.104
  let z = q[2]
  let lip = ease(0.10,0.76,p.v)
  let seam = ease(0.80,0.98,p.v)
  let recess = ease(0.014,0.005,abs(x-0.0295))*ease(0.015,0.003,abs(y))*ease(0.089,0.075,z)
  let nostril = exp(-1.0*((x-0.0068)/0.0036)^2-((y+0.0405)/0.0028)^2-((z-0.102)/0.008)^2)
  let blood = 0.17*p.u+0.12*lip
  let dye = vec3(s.dye[0]*(1+0.26*blood),s.dye[1]*(1-blood),s.dye[2]*(1-0.69*blood))*
    (1-0.64*seam)*(1-0.67*recess)*(1-0.89*nostril)
  dermalResponse(dye,sample,s,-0.104,0.54)
  let pigment = 0.077*(noise3(q*244)-0.5)+0.088*(noise3(q*614)-0.5)
  s.dye = vec3(s.dye[0]*(1-0.064*lip),s.dye[1]*(1+0.038*lip),s.dye[2])*(1+pigment)
  s.roughness+=0.056+0.056*lip

proc castPortrait*(basis:FaceBasis,shape:FaceShape,iris=vec3(0.06,0.042,0.022),
                   hair=vec3(0.056,0.027,0.014),style=sidePart,hairs=12000,
                   stubbleMm=0'f32,lidLift=[0'f32,0'f32],levels=3,
                   skin=portraitSkin(),draped=false,filmSkin=false,rhythm=faceRhythm(),
                   tissue=naturalTissue,lids=naturalLids):PortraitCast =
  ## Bake the procedural model's own FACS poses once. Its lip seam is
  ## continuous, so jaw animation moves the chin without an oral cavity.
  if levels notin 1..3 or hairs<16:raise newException(ValueError,"Invalid portrait resolution")
  for lift in lidLift:
    if not (lift >= -0.25 and lift<=0.25):raise newException(ValueError,"Invalid resting eyelid lift")
  let base = basis.sculptFace(FaceShape())
  let shaped = basis.sculptFace(shape)
  let neutral = HeadState(asymmetry:1,breathPhase:0.5)
  var anchors:FaceAnchors
  result = PortraitCast(key:shaped.identityKey,rhythm:rhythm,rest:buildSubdivHeadMesh(neutral,levels=levels,anchors=addr anchors),
    skin:skin,irisColor:iris,iris:eyeIris(albedo=iris),fibres:enamel(hair,0,0.49,sheen=0.19),
    roots:enamel(hair*0.55,0,0.79))
  for control in [closeL,innerL,downL,corners]:
    var state = neutral
    case control
    of closeL:state.blink=1
    of innerL:state.browLift=1
    of downL:state.browLift= -1
    else:state.smile=1
    let sample = buildSubdivHeadMesh(state,levels=levels)
    # Subdivision may flip the shorter quad diagonal on a posed sample.
    # Keep the neutral connectivity and only read stable vertex indices.
    if sample.vertices.len!=result.rest.vertices.len:
      raise newException(ValueError,"Portrait pose changed subdivision topology")
    for k,p in sample.vertices:
      let orig = result.rest.vertices[k]
      let delta = p.rawVec3-orig.rawVec3
      if length(delta)<1e-7:continue
      if control==corners:
        result.units[corners].addDelta(k.int32,delta)
      else:
        let left = ease(-0.004,0.004,orig.x)
        result.units[control].addDelta(k.int32,delta*left)
        result.units[succ(control)].addDelta(k.int32,delta*(1-left))
  result.fit(base,shaped)
  for u in [closeL,closeR]:
    let lift = lidLift[ord(u)]
    for d in result.units[u].deltas.mitems:
      let p = result.rest.vertices[d.index].rawVec3
      result.rest.vertices[d.index] = Point[Local](p-d.offset*lift)
      d.offset = d.offset*(1+lift)
  if shaped.anatomy!=nil:anchors.maturity=shaped.anatomy.maturity
  result.anatomy=portraitAnatomy(result.rest,m,anchors)
  result.rest.recomputeNormals()
  result.layer=bindTissue(result.rest,result.anatomy,tissue)
  result.lids=bindLids(result.rest,result.anatomy,lids)
  # The portrait stores pigment masks in varying. Bind hair on a separate
  # coordinate view of the same triangles, preserving those masks for shading.
  var coords = Mesh(triangles:result.rest.triangles)
  for p in result.rest.vertices:
    let q = p.rawVec3-vec3(0,crownOffset,0)
    coords.vertices.add Point[Local](q)
    coords.varying.add q
  if filmSkin:
    # Store flush and lip masks in UV so pores follow the bind positions.
    result.skin = enamel(skin.base,0,0.49,sss=0.31,
      sssRadius=vec3(0.002,0.0009,0.00049)).coated(shader=filmPigment)
    result.rest.uv.setLen(result.rest.vertices.len)
    for i,v in result.rest.vertices:
      let masks = result.rest.varying[i]
      result.rest.uv[i] = [masks[0],masks[2]]
      result.rest.varying[i] = filmCoords(v)
    let filmEyes=[filmCoords(Point[Local](m.leftEye)),filmCoords(Point[Local](m.rightEye))]
    result.filmFit=fitAnatomy(result.rest.varying,filmEyes,anchors)
  if stubbleMm!=0:
    result.stubble = bindStubble(coords,result.anatomy.mouth-vec3(0,crownOffset,0),hair,stubbleMm)
  if draped:result.drapedCount = hairs
  else:
    let groom = combedHair(coords,style,hairs)
    result.scalp = groom.base
    result.locks = groom.strands
    result.baby = fineHairline(coords,style)

proc perform*(actor:PortraitCast,pose:Expression,reflex=default(Reflex)):Mesh =
  let drive=pose.resolveExpression
  new result
  result[] = actor.rest[]
  for u in Muscle:
    let weight = drive.articulation(u)
    if weight==0:continue
    for d in actor.units[u].deltas:
      result.vertices[d.index] = Point[Local](result.vertices[d.index].rawVec3+d.offset*weight)
  if reflex.press!=0 or reflex.pull!=[0'f32,0'f32]:
    for i,p in result.vertices.mpairs:
      p=Point[Local](p.rawVec3+reflex.lipMotion(actor.anatomy[].lipSpace(actor.rest.vertices[i].rawVec3)))
  actor.layer.applyTissue(actor.anatomy,result.vertices,drive.tissueLoad)
  actor.lids.applyLids(actor.anatomy,result.vertices,drive.lidDrive)
  result.recomputeNormals()

proc addCastHead*(art:var Sculpture,mount:Mount,actor:PortraitCast,emotion:Expression,
                  mark:Point[World],optics=projectedIris) =
  let head = mount.child("portrait",moveBy(0,-crownOffset,0))
  let target = head.localize(mark).rawVec3
  var sight:array[2,PortraitEye]
  var e = emotion.resolveExpression
  var reflex:Reflex
  if not art.stillFaces:reflex=actor.rhythm.reflexAt(art.tick,actor.key).responsive(e)
  let fixation=reflex.aimOffset((m.leftEye+m.rightEye)*0.5,target)
  for i,center in [m.leftEye,m.rightEye]:
    sight[i] = directEye(center,fixation,i,e)
    if optics==projectedIris:art.addPortraitGlobe(head,i,sight[i],actor.irisColor,actor.key)
  let state = HeadState(asymmetry:1,breathPhase:0.5,smile:e[corners],
    browLift:(e[innerL]+e[innerR]-e[downL]-e[downR])*0.5,blink:(e[closeL]+e[closeR])*0.5)
  var mesh = actor.perform(e,reflex)
  art.addPortraitParts(head,mesh,state,m,sight,actor.skin,actor.fibres,actor.iris,
    actor.drapedCount,actor.rest,withGlobe=optics==layeredCornea,anatomy=actor.filmFit)
  if actor.stubble!=nil:
    art.put(head,"stubble",actor.stubble.stubbleMesh(mesh),actor.fibres)
  if actor.drapedCount==0:
    art.put(mount,"roots",actor.scalp,actor.roots)
    art.put(mount,"hair",actor.locks,actor.fibres)
    art.put(mount,"babyHairs",actor.baby,actor.fibres)
