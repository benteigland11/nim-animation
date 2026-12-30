## Bind any cast identity to a fitted walk without extending an actor enum.
import std/[math,macros,strutils,tables]
import ./[dermis,collars,facelight]
import ./[bodices,subtext,recovery,human,handrig]
import ../../cg/universal_named_directives_nim/src/named_directives_lib
export bodices,subtext,recovery,human

type
  ModelBlock* = object
    build*:TorsoBuild
    style*:WalkStyle
  WalkingModel* = object
    face*:CastFace
    form*:ModelBlock
    skin*:Finish
    bodyProgram:typeof(Finish().dermis)
  WalkingTake* = ref object
    actor*:WalkingModel
    human*:HumanTake
    acting*:ActingTrack
  SkinBinding = object
    rest:seq[Vec3]
    masks:seq[array[2,float32]]
  Fitting* = ref object
    walk*:WalkingTake
    look*:Outfit
    drape*:DrapeRig
    legs*:TrouserTake
    skirt*:SkirtTake
    bodice:BodicePattern
    bindings:Table[string,SkinBinding]
    cap:tuple[crown,band:Mesh]
  WalkDirection* = proc(t:Tick,body:WalkBeat):ActingPose {.closure,noSideEffect.}

func modelBlock*(build:TorsoBuild,torso:TorsoGrade,stride:WalkStyle,
                 standing:tuple[eyes,hips,knees:float32]):ModelBlock =
  ## Standing landmarks in mm before any placement scale.
  if build==TorsoBuild.byCut:raise newException(ValueError,"Choose an anatomical block")
  if stride==WalkStyle() or torso==TorsoGrade():
    raise newException(ValueError,"Expected a measured torso and a walk style")
  var style=stride.standingFit(standing.eyes,standing.hips,standing.knees)
  style.grade=torso
  ModelBlock(build:build,style:style)

macro measurements*(body:untyped):untyped =
  ## Validate every landmark and the gait together before the shot loads.
  let recipe=directiveCall(bindSym"modelBlock",body,["build","torso","stride","standing"],[])
  result=quote do:
    block:
      const fit=`recipe`
      fit

proc walkingModel*(face:CastFace,form:ModelBlock,skin:Vec3,bodyProgram:typeof(Finish().dermis)=photographicBody):WalkingModel =
  if face==nil or form.build==TorsoBuild.byCut or form.style.thigh<=0:
    raise newException(ValueError,"Expected a face and measured body")
  WalkingModel(face:face,form:form,skin:castSkin(skin),bodyProgram:bodyProgram)

template withSkinProfile*(actor:WalkingModel,profile:static[DermisProfile]):WalkingModel =
  ## Specialize both material callbacks together. Keep the actor's pigment
  ## atlas, face shape and rest-space body coordinates.
  block:
    skinProgram headFinish,profile
    bodySkinProgram bodyFinish,profile
    var dressed=actor
    dressed.face=dressed.face.withDermis(headFinish)
    dressed.bodyProgram=bodyFinish
    dressed

proc performModel*(actor:WalkingModel,motion:MotionIntent,last:Tick,
                   direction:WalkDirection=nil,motors=DriveSettings()):WalkingTake =
  ## Bind an authored step score to the same head, tissue and costume pipeline as a walk.
  let build=actor.form.build
  let style=actor.form.style
  func note(t:Tick,w:WalkBeat):ActingPose =
    if direction!=nil:return w.carryStep(direction(t,w),build)
    let mark=worldPoint(0.04,-0.11,2.25)
    let s=int64(t).float32/48000
    let face=expression(blink=blinkAt(s,1.66,0.17),smile=0.09)
    w.carryStep(shiftFocus(mark,mark,0).directLook(actor.face.role,t,face,
      Reaction(breath:0.32+0.16*sin(2.3*s)),bank=w.stance.bank*0.43),build)
  func response(t:Tick,w:WalkBeat):TorsoPose =
    let b=note(t,w).body
    TorsoPose(collar:b.collar,breath:b.response.breath,brace:b.response.brace)
  let h=fittedHuman.bakeHuman(style,build,motion,response,last,motors)
  func play(t:Tick):ActingPose=note(t,h.motion(t))
  WalkingTake(actor:actor,human:h,acting:play)

proc walkModel*(actor:WalkingModel,intent:WalkingIntent,frames:int,
                direction:WalkDirection=nil):WalkingTake =
  ## Bake the performance first. The director returns a look in actor
  ## space. Carry it on the same skeletal pose used for clothing.
  if actor.face==nil or frames<2:raise newException(ValueError,"Expected a cast model and at least two frames")
  let build=actor.form.build
  let style=actor.form.style
  # Cover the last shutter with complete 60 Hz trouser steps.
  let last=Tick(((frames*2000+799) div 800)*800)
  func quiet(t:Tick):Vec3=default(Vec3)
  let path=dynamicWalk(quiet,last,style,build,intent)
  func motion(t:Tick):WalkBeat=path.recoveryBeat(style,t)
  actor.performModel(motion,last,direction,path.recoveryMotors)

proc bindSkin(fit:Fitting) =
  # Bind once on the take's first pose, even if the director starts at a cut.
  # The same vertex indices deform through every shutter sample.
  let walk=fit.walk
  let actor=walk.actor
  if actor.bodyProgram==nil:return
  let h=walk.human
  let t=Tick(0)
  let beat=h.motion(t)
  let bones=h.body.bonesAt(t)
  let frame=fit.drape.sampleDrape(t)
  let look=fit.look
  var art:Sculpture
  var rim:seq[Point[Local]]
  if fit.bodice!=BodicePattern():
    let throat=actor.face.role.throatSections(walk.acting(t),beat.stance.neckSeat)
    rim=throat[0..<neckCols]
    let area=if fit.bodice.bareShoulders:SkinArea.shoulders else:SkinArea.neckline
    art.put(root(),"shoulders",h.body.bodySurface(h.legs,t,beat,throat=throat,area=area),actor.skin)
  if not fit.bodice.bareShoulders:art.addExposedArms(root(),h.body,t,frame,actor.skin)
  if fit.skirt!=nil:
    let legs=lowerBody(beat,frame,h.legs.sampleLegs(t))
    art.addSkirtLegs(root(),beat,legs,look.shoeFinish,actor.skin,look.shoeStyle)
  elif fit.legs.legLength!=LegLength.full:
    art.addStride(root(),beat,frame,look.trouserFinish,h.legs.sampleLegs(t),fit.legs,t,
      look.shoeFinish,actor.skin,look.shoeStyle)
  for part in art.pieces:
    if part.finish!=actor.skin:continue
    var binding:SkinBinding
    for v in part.mesh.vertices:
      let q=apply(part.toWorld,v).rawVec3
      var joint,shoulder:float32
      for i,arm in bones.arm:
        let leg=beat.gait.legs[i]
        let bend=min(length(q-arm[1]),length(q-leg.knee))
        let endDist=min(length(q-arm[2]),length(q-leg.ankle))
        joint=max(joint,max(ease(0.132,0.042,bend),0.64*ease(0.092,0.031,endDist)))
        shoulder=max(shoulder,ease(0.236,0.063,length(q-arm[0])))
      # Signed U is a longitudinal mask. A point cannot be both a
      # limb joint and the throat. Measure from the actual posed rim.
      if part.id.string=="/shoulders" and rim.len>0 and abs(q[1]-rim[0].y)<0.17:
        var near=1'f32
        for pt in rim:
          let delta=pt.rawVec3-q
          near=min(near,dot(delta,delta))
        let join=ease(0.071,0.029,sqrt(near))
        if join>0:joint= -join
      binding.rest.add q
      binding.masks.add [joint,shoulder]
    fit.bindings[part.id.string]=move(binding)

proc fitPieces(walk:WalkingTake,look:Outfit,bottom:SkirtTake,cut=BodicePattern()):Fitting =
  ## Use separate garment cursors even when two looks share an actor.
  if walk==nil:raise newException(ValueError,"Missing baked walk")
  let h=walk.human
  let garment=look.outerGarment
  let seated=h.motion(Tick(0)).seated
  if seated and (bottom!=nil or look.legPattern.legLength!=LegLength.full):
    raise newException(ValueError,"Floor seating requires full trousers")
  let legs=if bottom!=nil or seated:nil else:sewTrousers(h.body,h.legs,h.motion,h.last,look.legPattern)
  var samples:seq[TorsoPose]
  for i in 0..int64(h.last) div drapeStep:
    let t=Tick(i*drapeStep)
    let w=h.motion(t)
    if w.seated!=seated:raise newException(ValueError,"Seat cut must be constant across the take")
    if seated:h.body.bodyPlan.requireLegLimits(w.gait)
    samples.add h.torso(t)
  func pose(t:Tick):TorsoPose =
    let i=int64(t) div drapeStep
    if i in 0..samples.high and int64(t) mod drapeStep==0:samples[i]
    else:h.torso(t)
  var sleeves=tailoredSleeves
  sleeves.armSupport=true
  sleeves.stretchLimit=0.064
  let rig=prepareDrape(garment.cut,h.build,pose,sleevePhysics=not cut.bareShoulders,sleeveCloth=sleeves,
    pattern=garment.pattern,support=garment.support,swatch=garment.cloth,
    grade=h.style.grade,actor=h.body,under=(if legs==nil:nil else:legs.waistbandTrack))
  rig.fitCollars(walk.actor.face.role,walk.acting,h.last)
  result=Fitting(walk:walk,look:look,drape:rig,legs:legs,skirt:bottom,bodice:cut)
  result.bindSkin()
  if look.headwear==Headwear.beanie:result.cap=walk.actor.face.watchCap()

proc fitOutfit*(walk:WalkingTake,look:Outfit):Fitting =
  walk.fitPieces(look,nil)

proc fitOutfit*(walk:WalkingTake,look:DayLook):Fitting =
  if walk==nil:raise newException(ValueError,"Missing baked walk")
  walk.fitPieces(look.top,walk.human.sewSkirt(look.bottom))

proc fitOutfit*(walk:WalkingTake,look:CutLook,sceneInertia=false):Fitting =
  if walk==nil or look.upperPattern==BodicePattern():raise newException(ValueError,"Missing walk or cut")
  let lower=if look.lowerPattern==SkirtPattern():nil else:walk.human.sewSkirt(look.lowerPattern,sceneInertia)
  walk.fitPieces(look.topOutfit,lower,look.upperPattern)

proc clothGuard*(body:BodyPose,frame:DrapeFrame):proc(p:Vec3):float32 {.closure.} =
  ## Sample a front and back depth envelope in crown space once per pose.
  ## Each solver node contributes a rounded footprint across neighbouring
  ## cells. This spans the space between nodes and bridges small folds.
  let shoulder=body.shoulderGuard()
  if frame==nil:return shoulder
  let inv=inverse(body.head)
  if inv.issues.len>0:raise newException(ValueError,"Singular head pose")
  const nx=48
  const ny=80
  const cells=100'f32 # 10 mm spacing
  var front,back:array[(nx+1)*(ny+1),float32]
  for q in frame.garment:
    let v=apply(inv.value,q).rawVec3
    let x=v[0]*cells+(nx div 2).float32
    let y= -v[1]*cells
    for j in max(0,int(y)-12)..min(ny,int(y)+12):
      for i in max(0,int(x)-12)..min(nx,int(x)+12):
        let dx=x-i.float32
        let dy=y-j.float32
        let relief=0.008'f32-0.0015'f32*(dx*dx+dy*dy)
        let k=j*(nx+1)+i
        front[k]=max(front[k],v[2]+relief)
        back[k]=max(back[k],-v[2]+relief)
  result=proc(p:Vec3):float32 =
    let gap=shoulder(p)
    let x=p[0]*cells+(nx div 2).float32
    let y= -p[1]*cells
    if x<0 or y<0 or x>=nx or y>=ny:return gap
    let k=int(y)*(nx+1)+int(x)
    let u=x-int(x).float32
    let v=y-int(y).float32
    template sample(field:untyped):float32 =
      ((1-u)*field[k]+u*field[k+1])*(1-v)+((1-u)*field[k+nx+1]+u*field[k+nx+2])*v
    let a=sample(front)
    let b=sample(back)
    if a+b<0.001:return gap
    # Transfer contact from the smooth neck to the fabric over the
    # shoulders. A hard depth step here can fling a lock sideways.
    let transition=0.16*ease(0.365,0.205,-p[1])
    min(gap,max(p[2]-a,-p[2]-b)+transition)

proc headSite(walk:WalkingTake,time:Tick):Mount =
  let at=Tick(max(0'i64,int64(time)))
  root().child("cast",walk.human.motion(at).placement*walk.acting(at).body.head)

proc faceMark*(walk:WalkingTake,t:Tick):FaceMark =
  ## Use the posed eyes and head orientation, independent of the gaze target.
  let head=walk.headSite(t)
  let eyes=walk.actor.face.role.eyes
  let centre=head.worldPoint(Point[Local]((eyes[0]+eyes[1])*0.5)).rawVec3
  let forward=unit(head.worldPoint(localPoint(0,0,1)).rawVec3-head.worldPoint(localPoint(0,0,0)).rawVec3)
  FaceMark(at:centre-forward*0.07,forward:forward)

proc modelHair*(walk:WalkingTake,t:Tick,frame:DrapeFrame=nil,wind:HairWindField=nil):HairLoad =
  ## Use the moving head in scene space, independent of camera tracking.
  proc head(time:Tick):Mount = walk.headSite(time)
  let body=walk.acting(t).body
  hairResponse(t,head,contact=body.clothGuard(frame),field=wind)

proc addModel*(art:var Sculpture,site:Mount,fit:Fitting,t:Tick,wind:HairWindField=nil) =
  ## Site includes the walk placement. It can also be a locked studio mark.
  let walk=fit.walk
  let actor=walk.actor
  let h=walk.human
  let w=h.motion(t)
  let frame=fit.drape.sampleDrape(t)
  let note=walk.acting(t)
  let body=note.body
  let outfit=fit.look
  let start=art.pieces.len
  var skirtMesh:Mesh
  if fit.skirt!=nil:
    let legs=lowerBody(w,frame,h.legs.sampleLegs(t))
    art.addSkirtLegs(site,w,legs,outfit.shoeFinish,actor.skin,outfit.shoeStyle)
    skirtMesh=art.addSkirt(site,fit.skirt,frame,t)
  else:
    art.addStride(site,w,frame,outfit.trouserFinish,h.legs.sampleLegs(t),fit.legs,t,
      outfit.shoeFinish,actor.skin,outfit.shoeStyle)
  let first=art.pieces.len
  let bare=fit.bodice.bareShoulders
  if not bare:art.addExposedArms(site,h.body,t,frame,actor.skin)
  art.dressTorso(site,frame.wornCut,body.response.breath,body.response.brace,body.collar,
    build=h.build,stance=w.stance,drape=frame,detail=outfit.details,sleeves=not bare,waistOnly=fit.skirt!=nil)
  art.walkingHands(site,w,h.body.handAnchors(t),actor.skin,
    trouserGuard=not bare and frame.sleeveLength==SleeveLength.full,exposedWrist=bare or frame.sleeveLength!=SleeveLength.full,skirt=skirtMesh)
  let mark=site.worldPoint(Point[Local](note.mark.rawVec3+w.lift))
  let load=walk.modelHair(t,frame,wind)
  art.addReaction(site,actor.face,body,mark,note.crown,load)
  art.finishBodice(site,first,fit.bodice,h,t,note,actor.face.role,actor.skin,skirtMesh)
  art.settleHair(actor.face,first,load)
  if fit.cap.crown!=nil:
    let hat=site.child("beanie",body.head)
    let wool=coatCloth(pullover,suiting(vec3(0.54,0.196,0.044),sheen=0.26))
    art.put(hat,"crown",fit.cap.crown,wool)
    art.put(hat,"fold",fit.cap.band,wool)

  for i in start..<art.pieces.len:
    template part:untyped=art.pieces[i]
    let name=part.id.string
    if name.endsWith("/cast/face"):
      if actor.bodyProgram!=nil and fit.bodice!=BodicePattern():
        part.finish.neckDye=actor.skin.base
      continue
    if part.finish!=actor.skin:continue
    let suffix=name.rfind('/')
    let key=name[(if name.endsWith("/instep"):name.rfind('/',0,suffix-1) else:suffix)..^1]
    fit.bindings.withValue(key,binding):
      if binding.rest.len!=part.mesh.vertices.len:
        raise newException(ValueError,"Skin topology changed on " & key)
      # Make the attributes private even for shared shoe and instep meshes.
      let surface=Mesh()
      surface[]=part.mesh[]
      surface.varying=binding.rest
      surface.uv=binding.masks
      surface.wrapU=false
      surface.wrapV=false
      part.mesh=surface
      part.anatomy=actor.face.role.anatomy
      part.finish.shader=nil
      part.finish.dermis=actor.bodyProgram
      if key=="/shoulders":part.finish.neckDye=actor.skin.base
