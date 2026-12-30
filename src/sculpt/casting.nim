## Author identity once, then sample the same performance rig on any shot.
from std/math import ceil, floor, sqrt
import std/strutils
from ./skinfinish import skinLayer, SkinPattern, validatePattern
export SkinPattern
import ./hit_program
import ./acting, ./coiffure, ./dentition, ./dermis
export acting, coiffure, dentition, dermis
when defined(sculptDevelopment):
  import ./oral
  export oral

type
  FaceShape* = object
    jaw*,chin*,cleft*,angular*,cheekbones*,hollow*:float32
    noseWidth*,nostrils*,noseTip*,noseDepth*,crook*:float32
    brow*,asymmetry*,lip*,lowerLip*,smileLines*,underEye*:float32
  FacialStructure* = object
    ## Independent signed proportions. Zero retains the original adult cage.
    breadth*,temples*,fullness*,aging*,chinLength*:float32
    noseLength*,bridge*,mouthWidth*,corners*,cupid*,bowWidth*:float32
    upperHeight*,lowerHeight*,philtrum*,earFlare*,lobes*:float32
  FaceBasis* = ref object
    neutral:Performer
    channels,opposites:seq[ActionUnit]
    proportions:array[2,seq[ActionUnit]]
    upper,lower:int
  CastFace* = ref object
    role*:Performer
    rhythm*:FaceRhythm
    skin,roots,fibres:Finish
    rest,baby:Mesh
    layout:FaceLayout
    layer:TissueMap
    lids:LidMap
    stubble:Stubble
    eyeFinish:EyeFinish
    brow:BrowStyle
    iris:Vec3
    bite:Bite
    when defined(sculptDevelopment):dental:DentalRig
    haircut:HairPlan
    levels,hairCount:int
    classicStyle:HairStyle
    stubbleMm:float32
    tissueShape:TissueProfile
    lidShape:LidProfile
    hair:tuple[base,strands:Mesh]

proc readBasis*(neutral:Performer,shapes:string):FaceBasis =
  let lines = shapes.splitLines()
  var cursor = 0
  proc fields(n:int):seq[string] =
    if cursor>=lines.len: raise newException(ValueError,"Missing face shapes")
    result = lines[cursor].splitWhitespace()
    if result.len!=n: raise newException(ValueError,"Invalid shape row " & $cursor)
    inc cursor
  let header = fields(3)
  if parseInt(header[0])!=neutral.restCount:raise newException(ValueError,"Shape topology mismatch")
  result = FaceBasis(neutral:neutral,upper:parseInt(header[1]),lower:parseInt(header[2]))
  discard neutral.restPoint(result.upper)
  discard neutral.restPoint(result.lower)
  proc channel(key:string):ActionUnit =
    let row = fields(2)
    if row[0]!=key:raise newException(ValueError,"Expected shape " & key)
    let count = parseInt(row[1])
    if count notin 0..neutral.restCount:raise newException(ValueError,"Invalid shape size")
    var unit = ActionUnit(name:key)
    for j in 0..<count:
      let d = fields(4)
      let i = parseInt(d[0])
      let v = vec3(parseFloat(d[1]),parseFloat(d[2]),parseFloat(d[3]))
      if i notin 0..<neutral.restCount or not isFinite(v):raise newException(ValueError,"Invalid shape delta")
      unit.addDelta(i.int32,v)
    result=unit
  for key,_ in fieldPairs(default(FaceShape)):
    result.channels.add channel(key)
  # First-generation files end here. An optional second bank must
  # contain a complete, ordered set of opposite targets.
  if cursor<lines.len and lines[cursor].startsWith("-"):
    for key,_ in fieldPairs(default(FaceShape)):
      result.opposites.add channel("-" & key)
  if cursor<lines.len and lines[cursor].startsWith("structure "):
    if parseInt(fields(2)[1])!=neutral.restCount:
      raise newException(ValueError,"Structure topology mismatch")
    for sign,prefix in ["","-"]:
      for key,_ in fieldPairs(default(FacialStructure)):
        result.proportions[sign].add channel(prefix & key)
  for i in cursor..<lines.len:
    if lines[i].strip.len!=0:raise newException(ValueError,"Unknown shape data")

func validateStructure(s:FacialStructure) =
  for key,v in fieldPairs(s):
    if v notin -1'f32..1'f32:raise newException(ValueError,"Expected -1..1 for " & key)

proc sculptFace*(basis:FaceBasis,shape:FaceShape,
                 structure=FacialStructure()):Performer =
  var offsets = newSeq[Vec3](basis.neutral.restCount)
  var i = 0
  for key,amount in fieldPairs(shape):
    if not (amount >= -1 and amount<=1):raise newException(ValueError,"Expected -1..1 for " & key)
    if amount<0 and basis.opposites.len>0:
      for d in basis.opposites[i].deltas:offsets[d.index]=offsets[d.index]-d.offset*amount
    elif amount!=0:
      for d in basis.channels[i].deltas: offsets[d.index] = offsets[d.index]+d.offset*amount
    inc i
  if structure!=FacialStructure():
    structure.validateStructure()
    if basis.proportions[0].len==0:raise newException(ValueError,"Missing facial structure bank")
    var changes=newSeq[Vec3](offsets.len)
    i=0
    for key,amount in fieldPairs(structure):
      if amount!=0:
        # The source breadth target alone spans almost 35 mm. Reserve
        # clearance for the independently fitted eyes, ears and jaw.
        const gain=case key
          of "breadth":0.40'f32
          of "chinLength","fullness","earFlare":0.55'f32
          else:1'f32
        for d in basis.proportions[ord(amount<0)][i].deltas:
          changes[d.index]=changes[d.index]+d.offset*(abs(amount)*gain)
      inc i
    for k,d in changes:
      let p=basis.neutral.restPoint(k)
      let eye=basis.neutral.eyes[ord(p[0]>0)]
      let q=p-eye
      # Keep the entire blink seam and globe rigid. Eye moves are
      # transported separately by withOrbits, including the action units.
      let socket=ease(0.018,0.036,abs(q[0]))
      let vertical=ease(0.010,0.030,abs(q[1]))
      let depth=ease(0.017,0.039,abs(q[2]))
      let protect=(1-socket)*(1-vertical)*(1-depth)
      offsets[k]=offsets[k]+d*(1-protect)
  basis.neutral.reshape(offsets)

proc fittedLids*(role:Performer):Performer =
  ## Preserve individual eye shapes. Ease only the surplus aperture above
  ## 8.8 mm on the adult globe, with at most 15% of a blink as correction.
  if role.anatomy==nil:return role
  # Both eyes receive the same fraction of their own calibrated stroke,
  # so a naturally narrower lid stays narrower.
  var mean=0'f32
  for side in role.anatomy.side:
    let rim=side.lidSection(side.eye[0])
    mean+=(rim.upper-rim.lower)*0.5
  let excess=mean-globeRadius*0.655
  if excess<=0:return role
  let correction= -min(0.15'f32,0.81*excess/mean)
  role.withLidLift(correction,correction)

proc refreshRest(actor:CastFace) =
  let triangles=actor.rest.triangles
  actor.rest=actor.role.perform(expression(),actor.levels,tissue=actor.layer,lids=actor.lids,layout=actor.layout)
  actor.rest.triangles=triangles

proc withDermis*(actor:CastFace,program:typeof(default(Finish).shader)):CastFace =
  ## Swap the skin program without modifying the shared performer or atlas.
  new result
  result[]=actor[]
  result.skin.dermis=program

proc withLids*(actor:CastFace,profile:LidProfile):CastFace =
  ## Rebind from the neutral cage. Keep the cast, groom and other tissue.
  new result
  result[]=actor[]
  result.lidShape=profile
  result.lids=actor.role.bindLids(profile,actor.levels)
  result.refreshRest()

proc withTissue*(actor:CastFace,profile:TissueProfile):CastFace =
  ## Refit from the original performer. Preserve follicle triangle IDs,
  ## landmark positions, identity seed and the original actor.
  new result
  result[]=actor[]
  result.tissueShape=profile
  result.layer=actor.role.bindTissue(profile,actor.levels)
  result.refreshRest()

proc styleHair(actor:CastFace,plan:HairPlan,hairs:int) =
  actor.hairCount=hairs
  actor.haircut=plan
  actor.hair=dressHair(actor.rest,plan,hairs)
  actor.baby=fineHairline(actor.rest,plan)
  actor.fibres=actor.fibres.fibreFinish(lockShade)

proc withHair*(actor:CastFace,plan:HairPlan,hairs=16000):CastFace =
  ## Restyle an existing performer without mutating the shared cast.
  new result
  result[]=actor[]
  result.styleHair(plan,hairs)

proc bindGeometry(actor:CastFace) =
  # All triangle-indexed data must agree with the posed subdivision level.
  let (rest,layout)=actor.role.bindFaceLayout(actor.levels)
  actor.rest=rest
  actor.layout=layout
  if actor.stubbleMm!=0:
    actor.stubble=bindStubble(rest,actor.bite.landmark,actor.fibres.base,actor.stubbleMm,actor.role.anatomy)
  if actor.haircut.cut==classicCut:
    actor.baby=fineHairline(rest,actor.classicStyle)
    actor.hair=combedHair(rest,actor.classicStyle,actor.hairCount)
  else:actor.styleHair(actor.haircut,actor.hairCount)
  actor.layer=actor.role.bindTissue(actor.tissueShape,actor.levels)
  actor.lids=actor.role.bindLids(actor.lidShape,actor.levels)
  if actor.layer!=nil or actor.lids!=nil:actor.refreshRest()

proc matchedStyling*(actor,reference:CastFace):CastFace =
  ## Match an independently baked performer to a screen test. Rebind the
  ## reference groom to this head, retaining the original rig and dentition.
  if actor==nil or reference==nil:
    raise newException(ValueError,"Expected two cast members")
  new result
  result[]=actor[]
  result.skin=reference.skin
  result.iris=reference.iris
  result.eyeFinish=reference.eyeFinish
  result.brow.tint=reference.brow.tint
  result.fibres=reference.fibres
  result.roots=reference.roots
  result.haircut=reference.haircut
  result.hairCount=reference.hairCount
  result.classicStyle=reference.classicStyle
  result.stubble=nil
  result.stubbleMm=reference.stubbleMm
  result.bindGeometry()

proc withFaceDetail*(actor:CastFace,levels:int):CastFace =
  ## Prepare once per cast, outside the shutter loop. Preserve the fitted
  ## identity and material choices without refitting the mouth or eye line.
  if actor==nil or levels notin 1..2:
    raise newException(ValueError,"Expected a cast member and one or two face subdivisions")
  if actor.levels==levels:return actor
  new result
  result[]=actor[]
  result.levels=levels
  result.bindGeometry()

proc bindCast*(role:Performer,bite:Bite,skin:Finish,iris,hair:Vec3,
               style:HairStyle,hairs=16000,stubbleMm=0'f32,eyeFinish=softFilm,
               hairShader:typeof(default(Finish).shader)=nil,brow=defaultBrow,rhythm=faceRhythm(),fitLids=true,fitLips=true,
               tissue=naturalTissue,lids=naturalLids,haircut=HairPlan(),hairProgram=SurfaceProgram()):CastFace =
  ## Bring an independently baked actor onto the same tissue and gaze rig.
  let eyes=if fitLids:role.fittedLids else:role
  let fitted=if fitLips:eyes.fittedContact else:eyes
  result = CastFace(role:fitted,rhythm:rhythm,skin:skin,iris:iris,eyeFinish:eyeFinish,
    bite:bite,brow:brow,levels:1,hairCount:hairs,classicStyle:style,haircut:haircut,
    stubbleMm:stubbleMm,tissueShape:tissue,lidShape:lids,
    roots:enamel(hair*0.51,0,0.81),fibres:enamel(hair,0,0.54,sheen=0.16))
  if fitted.anatomy!=nil and skin.dermis==nil:result.skin.dermis=photographicSkin
  if hairProgram.host!=nil:
    if hairShader!=nil:raise newException(ValueError,"Choose one hair shader")
    result.fibres=result.fibres.coated(shader=hairProgram.host)
    result.fibres.hitProgram=hairProgram
  elif hairShader!=nil:result.fibres=result.fibres.coated(shader=hairShader)
  haircut.validateHair()
  when defined(sculptDevelopment):result.dental=bindDentition(fitted,bite)
  result.bindGeometry()

proc castFace*(basis:FaceBasis,shape:FaceShape,skin:Finish,iris,hair:Vec3,
               style:HairStyle,hairs=16000,stubbleMm=0'f32,
               lidLift=[0'f32,0'f32],eyeFinish=softFilm,rhythm=faceRhythm(),fitLids=true,fitLips=true,
               tissue=naturalTissue,lids=naturalLids):CastFace =
  var role = basis.sculptFace(shape)
  if lidLift!=[0'f32,0'f32]:role = role.withLidLift(lidLift[0],lidLift[1])
  let seam = (role.restPoint(basis.upper)+role.restPoint(basis.lower))*0.5
  bindCast(role,Bite(landmark:seam,width:0.036,drop:0.03,recede:0.019),
    skin,iris,hair,style,hairs,stubbleMm,eyeFinish,rhythm=rhythm,fitLids=fitLids,fitLips=fitLips,tissue=tissue,lids=lids)

type
  FaceDesign* = object
    shape*:FaceShape
    structure*:FacialStructure
    pattern*:SkinPattern
    style*:HairStyle
    haircut*:HairPlan
    iris*,hair*,tint*,undertone*:Vec3
    orbit*:OrbitFit
    spacingMm*,tiltDeg*,maturity*,stubbleMm*:float32
    lidLift*:array[2,float32]
    neck*:NeckShape
    brow*:BrowStyle

func faceDesign*(shape=FaceShape(),style=shortCrop,iris=vec3(0.081,0.041,0.018),
                 hair=vec3(0.024,0.014,0.012),tint=vec3(1,1,1),undertone=vec3(0,0,0),
                 spacingMm=0'f32,tiltDeg=0'f32,maturity=0.24'f32,stubbleMm=0'f32,
                 lidLift=[0'f32,0'f32],neck=default(NeckShape),brow=defaultBrow,
                 structure=FacialStructure(),pattern=SkinPattern(),haircut=HairPlan(),
                 orbit=OrbitFit()):FaceDesign =
  ## One identity, independent of the shot and of the underlying atlas.
  FaceDesign(shape:shape,orbit:orbit,haircut:haircut,style:style,iris:iris,hair:hair,tint:tint,undertone:undertone,
    spacingMm:spacingMm,tiltDeg:tiltDeg,maturity:maturity,stubbleMm:stubbleMm,
    lidLift:lidLift,neck:neck,brow:brow,structure:structure,pattern:pattern)

func matchedStyling*(d,reference:FaceDesign):FaceDesign =
  ## Isolate shape in a casting call. Retain the actor's brow dimensions,
  ## resting lid aperture and maturity while matching all surface choices.
  result=d
  result.hair=reference.hair
  result.haircut=reference.haircut
  result.style=reference.style
  result.iris=reference.iris
  result.brow.tint=reference.brow.tint
  result.tint=reference.tint
  result.undertone=reference.undertone
  result.pattern=reference.pattern
  result.stubbleMm=reference.stubbleMm

func validateDesign*(d:FaceDesign) =
  d.haircut.validateHair()
  d.orbit.validateOrbit()
  d.structure.validateStructure()
  d.pattern.validatePattern()
  for key,v in fieldPairs(d.shape):
    if v notin -1'f32..1'f32:raise newException(ValueError,"Expected -1..1 for " & key)
  if d.spacingMm notin -5'f32..8'f32 or d.tiltDeg notin -6'f32..6'f32:
    raise newException(ValueError,"Invalid eye spacing or tilt")
  if d.maturity notin 0'f32..1'f32 or d.stubbleMm notin 0'f32..4'f32:
    raise newException(ValueError,"Expected maturity 0..1 and beard length 0..4 mm")
  if d.brow.thickness notin 0.1'f32..2'f32 or d.brow.archMm notin -3'f32..5'f32 or
     d.brow.heightMm notin -6'f32..6'f32 or d.brow.spreadMm notin -3'f32..4'f32:
    raise newException(ValueError,"Invalid brow dimensions")
  for lift in d.lidLift:
    if lift notin -0.25'f32..0.25'f32:raise newException(ValueError,"Invalid resting lid lift")
  for k in 0..2:
    for color in [d.hair,d.iris,d.brow.tint]:
      if color[k] notin 0'f32..1'f32:raise newException(ValueError,"Expected linear reflectance in 0..1")
    if d.tint[k] notin 0'f32..2'f32 or d.undertone[k] notin -1'f32..1'f32:
      raise newException(ValueError,"Invalid atlas grade")

proc castDesign*(basis:FaceBasis,d:FaceDesign,skin:Finish,hairs=25000):CastFace =
  ## Runtime route for callers supplying an existing material.
  d.validateDesign()
  var role=basis.sculptFace(d.shape,d.structure).withOrbits(d.spacingMm,d.tiltDeg,d.orbit)
  if d.lidLift!=[0'f32,0'f32]:role=role.withLidLift(d.lidLift[0],d.lidLift[1])
  if d.neck!=default(NeckShape):role=role.withNeck(d.neck)
  role=role.withMaturity(d.maturity)
  let seam=(role.restPoint(basis.upper)+role.restPoint(basis.lower))*0.5
  var width=0.036'f32
  if d.structure!=FacialStructure():
    func span(f:ref FaceAnatomy):float32=f.side[1].seam[5][0]-f.side[0].seam[5][0]
    let ratio=span(role.anatomy)/span(basis.neutral.anatomy)
    width*=clamp(1+0.6*(ratio-1),0.83'f32,1.17'f32)
  bindCast(role,Bite(landmark:seam,width:width,drop:0.03,recede:0.019),
    skin,d.iris,d.hair,d.style,hairs,d.stubbleMm,brow=d.brow,haircut=d.haircut)

template castFromAtlas*(basis:FaceBasis,atlas:PigmentMap,base:Finish,design:static[FaceDesign]):CastFace =
  ## Compile the authored pigment grade into a capture-free shader. The atlas
  ## is immutable module data and is never copied into each design.
  block:
    static:validateDesign(design)
    const beardShadow=min(0.24'f32,design.stubbleMm*0.13'f32)
    proc identitySkin(p:ShadingPoint,s:var SurfaceResponse) {.nimcall,gcsafe,raises:[].} =
      skinLayer(p,s,atlas,design.tint,design.undertone,beardShadow,design.pattern)
    castDesign(basis,design,base.coated(shader=identitySkin))

proc withStockTeeth*(actor:CastFace):CastFace =
  ## Match a previous take while comparing articulation on the same face.
  when defined(sculptDevelopment):
    new result
    result[]=actor[]
    result.dental=nil
  else:result=actor

proc addCastHead*(art:var Sculpture,mount:Mount,actor:CastFace,emotion:Expression,
                  mark:Point[World],teeth=true,optics=projectedIris,
                  motion:TissueMotion=nil,hinge=identity[Local,Local](),fineHair=true,hairLoad=HairLoad(),
                  tongue=TonguePose()) =
  let aim = mount.localize(mark)
  art.addPerformance(mount,actor.role,emotion,aim.rawVec3,actor.skin,levels=actor.levels,iris=actor.iris,stubble=actor.stubble,optics=optics,bindMesh=(if fineHair:actor.rest else:nil),motion=motion,eyeFinish=actor.eyeFinish,brow=actor.brow,rhythm=actor.rhythm,tissue=actor.layer,lids=actor.lids,layout=(if fineHair:actor.layout else:nil))
  if fineHair:art.put(mount,"babyHairs",actor.baby,actor.fibres)
  if teeth:
    when defined(sculptDevelopment):
      if actor.dental==nil:art.addDentition(mount,actor.bite,emotion,hinge,tongue)
      else:art.addDentition(mount,actor.dental,emotion,hinge,tongue)
    else:art.addDentition(mount,actor.bite,emotion,hinge,tongue)
  art.put(mount,"roots",actor.hair.base,actor.roots)
  art.put(mount,"hair",actor.hair.strands.swayedHair(actor.haircut,mount,hairLoad),actor.fibres)

proc watchCap*(actor:CastFace,foldMm=38'f32,loftMm=24'f32):tuple[crown,band:Mesh] =
  ## Mount both meshes under the same pose as addCastHead.
  watchCap(actor.rest,foldMm,loftMm)

include hairdrape
