## Bind a compiled scene to the fitted human, costume and final capture.
## Keep cast assets and reusable performances independent of the camera.
import std/[math, os, strutils]
import ./[handset,staging,wardroberack,eyewear,finalrender,garment_algebra,collars,casting]
from ./handrig import castSkin
export staging,wardroberack,finalrender

type
  StageDressHooks* = object
    afterBody*:proc(art:var Sculpture,site:Mount,actorIndex:int,t:Tick) {.closure.}
    finishOverrides*:seq[tuple[prefix:string,finish:Finish]]
  StageCast* = object
    face:CastFace
    clothes:Outfit
    hands:Finish
    design:ref GarmentStyleSpec
    phone:Handset
    glasses:SpectacleFit
    cap:tuple[crown,band:Mesh]
  StageTake* = ref object
    human*:HumanTake
    appearance:StageCast
    drape:DrapeRig
    trousers:TrouserTake
    play:ActingTrack
    sample:proc(t:Tick):StagePose {.closure,noSideEffect.}
    start:Tick
    still:bool
    actorIndex:int

proc bindStageCast*(preset:FinalRender,face:CastFace,outfit:Outfit,skin:Finish,
                    spectacles=false):StageCast =
  ## One final-detail face and material binding per role for all angles.
  if face==nil:raise newException(ValueError,"Missing cast face")
  result.face=preset.prepareCast([face])[0]
  result.clothes=outfit
  result.hands=skin
  if spectacles:result.glasses=fitSpectacles(face.role)
  if outfit.headwear==Headwear.beanie:result.cap=result.face.watchCap()

proc bindStageCast*(preset:FinalRender,face:CastFace,design:GarmentStyleSpec,
                    skin:Finish,spectacles=false):StageCast =
  ## Compile the fitted garment and its live surface treatment together.
  result=preset.bindStageCast(face,design.toOutfit(),skin,spectacles)
  new(result.design)
  result.design[]=design

proc onPhone*(binding:StageCast,left=false):StageCast =
  ## Bind only for a take where the performer already has the phone at their ear.
  result=binding
  result.phone=fitHandset(binding.face.role,left,binding.glasses)

proc rehearseStage*[A,P,V](s:StagePlan[A,P,V],a:A,binding:StageCast,first:Tick,
                           duration:Tick,still=false):StageTake =
  if binding.face==nil or int64(duration)<=0 or int64(first)<0 or int64(first)>=int64(s.stageDuration):
    raise newException(ValueError,"Invalid actor or rehearsal interval")
  # Round only the bake tail up to the 60 Hz contact grid. Keep the
  # editorial interval and each handoff at their exact sample positions.
  const interval=2*bodyStep
  let last=Tick(((int64(duration)-1) div interval+1)*interval)
  let r=s.stageRoleAt(a)
  let face=binding.face.role
  let opening=s.stageAt(a,first)
  func sample(t:Tick):StagePose =
    let sceneTime=if still:first else:first+t
    result=if still:opening else:s.stageAt(a,sceneTime)
    if binding.phone!=nil and result.visible:
      let note=result.stageLook(face,r.build,sceneTime)
      result.holdPhone(binding.phone,note,r.build,r.style.grade)
  func body(t:Tick):WalkBeat=sample(t).body
  func act(t:Tick):ActingPose =
    let sceneTime=if still:first else:Tick(int64(first)+int64(t))
    sample(t).stageLook(face,r.build,sceneTime)
  func response(t:Tick,w:WalkBeat):TorsoPose =
    let pose=act(t).body
    TorsoPose(collar:pose.collar,breath:pose.response.breath)
  func resistance(t:Tick):HandForces=sample(t).forces
  let settings=if s.hasHandLoads(a) or binding.phone!=nil:driveSettings(resistance=resistance) else:DriveSettings()
  let free=fittedHuman.bakeHuman(r.style,r.build,body,response,last,settings,pinMotion=true)
  result=StageTake(human:free,appearance:binding,play:act,sample:sample,start:first,still:still,actorIndex:ord(a))
  let outfit=binding.clothes
  result.trousers=sewTrousers(free.body,free.legs,free.motion,last,outfit.legPattern)
  var sleeves=tailoredSleeves
  sleeves.armSupport=true
  sleeves.stretchLimit=0.064
  let garment=outfit.onActor(a).garment
  # Share physical samples across all the garment anchors as wardrobeTake does.
  var anchors:seq[TorsoPose]
  for i in 0..int64(last) div drapeStep:anchors.add free.torso(Tick(i*drapeStep))
  func torso(t:Tick):TorsoPose =
    let i=int64(t) div drapeStep
    if int64(t) mod drapeStep==0 and i in 0..anchors.high:anchors[i]
    else:free.torso(t)
  result.drape=prepareDrape(garment.cut,r.build,torso,sleevePhysics=true,
    sleeveCloth=sleeves,pattern=garment.pattern,support=garment.support,swatch=garment.cloth,
    grade=r.style.grade,actor=free.body,under=result.trousers.waistbandTrack)
  result.drape.fitCollars(face,act,last)

proc playStage*(art:var Sculpture,name:string,actor:StageTake,t:Tick,
                hooks:StageDressHooks=default(StageDressHooks)) =
  let now=if actor.still:Tick(0) else:Tick(int64(t)-int64(actor.start))
  let pose=actor.sample(now)
  if not pose.visible:return
  let firstPiece=art.pieces.len
  let h=actor.human
  let w=pose.body
  let site=root().child(name,w.placement)
  let note=actor.play(now)
  let body=note.body
  let binding=actor.appearance
  let outfit=binding.clothes
  let frame=actor.drape.sampleDrape(now)
  art.addStride(site,w,frame,outfit.trouserFinish,h.legs.sampleLegs(now),actor.trousers,
    now,outfit.shoeFinish,binding.hands,outfit.shoeStyle)
  art.addExposedArms(site,h.body,now,frame,binding.hands)
  art.dressTorso(site,frame.wornCut,body.response.breath,body.response.brace,body.collar,
    build=h.build,stance=w.stance,drape=frame,detail=outfit.details)
  let occupied=if binding.phone!=nil:binding.phone.earSide else: -1
  art.stageHands(site,pose,h.body.handAnchors(now),binding.hands,occupied)
  if binding.phone!=nil:art.addHandset(site,binding.phone,body.head,binding.hands)
  let target=site.worldPoint(Point[Local](note.mark.rawVec3+w.lift))
  let mark=site.limitGaze(binding.face.role,note,target)
  art.addReaction(site,binding.face,body,mark,note.crown)
  if binding.glasses!=nil:art.wearSpectacles(site.child("cast",body.head),binding.glasses)
  if binding.design!=nil:
    let neck=binding.face.role.throatSections(note,w.stance.neckSeat)
    art.applyGarmentStyle(site,"/" & name,h.body,h.legs,now,w,neck,
      body.head,body.collar,binding.hands,binding.design[])
  if binding.cap.crown!=nil:
    let hat=site.child("beanie",body.head)
    let wool=coatCloth(pullover,suiting(vec3(0.54,0.196,0.044),sheen=0.26))
    art.put(hat,"crown",binding.cap.crown,wool)
    art.put(hat,"fold",binding.cap.band,wool)
  if hooks.finishOverrides.len>0:
    let actorPrefix="/" & name & "/"
    for idx in firstPiece..<art.pieces.len:
      let idStr=string(art.pieces[idx].id)
      for ov in hooks.finishOverrides:
        if ov.prefix.len==0:continue
        if idStr.startsWith(ov.prefix) or
           (idStr.startsWith(actorPrefix) and idStr[actorPrefix.len..^1].startsWith(ov.prefix)):
          art.pieces[idx].finish=ov.finish
  if hooks.afterBody!=nil:
    hooks.afterBody(art,site,actor.actorIndex,t)

# ---------------------------------------------------------------------------
# One-Line Human Actor Presets (`defaultActor`, `defaultOutfit`, `defaultActorStyle`)
# ---------------------------------------------------------------------------

type
  ActorOutfitKind* = enum
    ofCasual, ofBarista, ofWorkwear, ofFormal, ofPitCrew

  ActorBuildKind* = enum
    abAverage, abTall, abCompact

  StageActor* = object
    name*: string
    outfitKind*: ActorOutfitKind
    buildKind*: ActorBuildKind
    skinTone*: float32
    build*: TorsoBuild
    style*: WalkStyle
    outfit*: Outfit
    skin*: Finish
    face*: CastFace
    profile*: ActorProfile
    spectacles*: bool

func actorNameSeed(name: string): uint32 =
  var h = 2166136261'u32
  for ch in name:
    h = (h xor uint32(ord(ch))) * 16777619'u32
  if h == 0'u32: 1'u32 else: h

func defaultActorStyle*(build = abAverage): tuple[build: TorsoBuild, style: WalkStyle] =
  ## Anatomically fitted walk/body style preset (zero magic measurements required).
  case build
  of abCompact:
    const tb = TorsoBuild.compact
    const st = walkStyle(
      0.54'f32, 0.21'f32, 0.23'f32, 0.054'f32, scale = 0.96'f32,
      grade = fittedTorso(
        tb, sockets = 352, eyeToSocket = 238, upperArm = 290, forearm = 240,
        chest = 298, waist = 292, eyeToHem = 716, hips = 334
      ).fitHips(226, 562).fitNeck(372),
      balance = strideBalance(follow = 0.90'f32),
      carriage = armCarriage(lead = 0.060'f32, room = 28'f32)
    ).standingFit(1590, 882, 480)
    (tb, st)
  of abAverage:
    const tb = TorsoBuild.compact
    const st = walkStyle(
      0.562'f32, 0.21'f32, 0.24'f32, 0.057'f32, scale = 1.025'f32,
      grade = fittedTorso(
        tb, sockets = 362, eyeToSocket = 245, upperArm = 302, forearm = 248,
        chest = 306, waist = 304, eyeToHem = 734, hips = 342
      ).fitHips(232, 578).fitNeck(382),
      balance = strideBalance(follow = 0.90'f32),
      carriage = armCarriage(lead = 0.062'f32, room = 29'f32)
    ).standingFit(1643, 908, 493)
    (tb, st)
  of abTall:
    const tb = TorsoBuild.broad
    const st = walkStyle(
      0.585'f32, 0.21'f32, 0.25'f32, 0.056'f32, scale = 1.08'f32,
      grade = fittedTorso(
        tb, sockets = 382, eyeToSocket = 252, upperArm = 316, forearm = 264,
        chest = 324, waist = 316, eyeToHem = 758, hips = 358
      ).fitHips(240, 594).fitNeck(398),
      balance = strideBalance(follow = 0.90'f32),
      carriage = armCarriage(lead = 0.064'f32, room = 31'f32)
    ).standingFit(1690, 938, 512)
    (tb, st)

func defaultOutfit*(outfit = ofCasual): Outfit =
  ## Ready-to-dress wardrobe preset covering casual, barista, workwear, formal, and pit-crew roles.
  case outfit
  of ofCasual:
    const o = makeOutfit(
      garment(CoatCut.pullover, support = ShoulderSupport.responsive),
      fitProfile(
        chest = 17, waist = 12, hem = 16, front = 15, blade = 15, shortenFront = 10,
        sleeve = 5, crown = 2.92, underarm = 5.36, scye = 0.59, roll = 4
      ),
      suiting(vec3(0.09, 0.14, 0.22), weight = 0.92, flex = 1.18, sheen = 0.18),
      trousers = vec3(0.055, 0.052, 0.058),
      shoes = vec3(0.11, 0.055, 0.025)
    )
    o
  of ofBarista:
    const o = makeOutfit(
      garment(CoatCut.uniform, support = ShoulderSupport.responsive),
      fitProfile(
        chest = 18, waist = 16, hem = 18, front = 15, blade = 16, shortenFront = 10,
        sleeve = 6, crown = 2.86, underarm = 5.75, scye = 0.72, roll = 5
      ),
      suiting(vec3(0.075, 0.062, 0.054), SuitWeave.twill, weight = 0.96, flex = 1.08, sheen = 0.20),
      trousers = vec3(0.045, 0.048, 0.054),
      shoes = vec3(0.072, 0.042, 0.028)
    )
    o
  of ofWorkwear:
    const o = makeOutfit(
      garment(CoatCut.flight, support = ShoulderSupport.basic),
      fitProfile(
        chest = 22, waist = 22, hem = 22, front = 18, blade = 18, shortenFront = 10,
        sleeve = 7, crown = 2.90, underarm = 5.88, scye = 0.76, roll = 6
      ),
      suiting(vec3(0.24, 0.17, 0.09), SuitWeave.twill, weight = 1.16, flex = 0.92, roughness = 0.86, sheen = 0.14),
      trousers = vec3(0.048, 0.076, 0.145),
      shoes = vec3(0.12, 0.065, 0.032)
    )
    o
  of ofFormal:
    const o = makeOutfit(
      garment(CoatCut.tweed, support = ShoulderSupport.responsive),
      fitProfile(
        chest = 24, waist = 20, hem = 24, front = 18, blade = 18, shortenFront = 10,
        sleeve = 6, crown = 2.88, underarm = 5.92, scye = 0.78, roll = 9
      ),
      suiting(vec3(0.042, 0.046, 0.058), SuitWeave.twill, weight = 1.02, flex = 0.96, roughness = 0.74, sheen = 0.24),
      trousers = vec3(0.036, 0.040, 0.050),
      shoes = vec3(0.024, 0.024, 0.028)
    )
    o
  of ofPitCrew:
    const o = makeOutfit(
      garment(CoatCut.uniform, support = ShoulderSupport.basic),
      fitProfile(
        chest = 18, waist = 18, hem = 18, front = 16, blade = 16, shortenFront = 10,
        sleeve = 6, crown = 2.86, underarm = 5.75, scye = 0.72, roll = 5
      ),
      suiting(vec3(0.46, 0.048, 0.038), SuitWeave.twill, weight = 1.08, flex = 0.95, roughness = 0.70, sheen = 0.22),
      trousers = vec3(0.034, 0.036, 0.042),
      shoes = vec3(0.028, 0.028, 0.032)
    )
    o

func defaultSkinAlbedo*(skinTone = 0.5'f32): Vec3 =
  ## Linear skin reflectance across `skinTone` in `0.0` (deep) .. `1.0` (fair).
  let t = clamp(skinTone, 0'f32, 1'f32)
  if t <= 0.5'f32:
    lerp(vec3(0.115'f32, 0.054'f32, 0.032'f32), vec3(0.360'f32, 0.180'f32, 0.112'f32), t * 2'f32)
  else:
    lerp(vec3(0.360'f32, 0.180'f32, 0.112'f32), vec3(0.550'f32, 0.320'f32, 0.228'f32), (t - 0.5'f32) * 2'f32)

func defaultSkinFinish*(skinTone = 0.5'f32): Finish =
  ## Hand/arm skin finish matching `skinTone` in `0.0..1.0`.
  castSkin(defaultSkinAlbedo(skinTone))

var cachedNeutralPerformer: Performer
var cachedFemalePerformer: Performer

proc resolveOutskirtsAssetDir(): string =
  let srcDir = parentDir(currentSourcePath())
  let repoRoot = parentDir(parentDir(srcDir))
  let candidate = repoRoot / "examples" / "outskirts"
  if dirExists(candidate):
    return candidate
  if dirExists("examples/outskirts"):
    return "examples/outskirts"
  raise newException(IOError, "Cannot locate default performer assets in examples/outskirts")

proc loadDefaultPerformer(female = false): Performer =
  if female:
    if cachedFemalePerformer == nil:
      let dir = resolveOutskirtsAssetDir()
      cachedFemalePerformer = readPerformer(readFile(dir / "adult_f.mesh"), readFile(dir / "adult_f.acting"))
    return cachedFemalePerformer
  else:
    if cachedNeutralPerformer == nil:
      let dir = resolveOutskirtsAssetDir()
      cachedNeutralPerformer = readPerformer(readFile(dir / "adult.mesh"), readFile(dir / "adult.acting"))
    return cachedNeutralPerformer

proc defaultCastFace*(name: string, skinTone = 0.5'f32, hairCount = 6000): CastFace =
  ## Load and bind a ready-to-animate adult `CastFace` without importing `examples/outskirts/principals`.
  let seed = actorNameSeed(name)
  let albedo = defaultSkinAlbedo(skinTone)
  let headSkin = enamel(albedo, 0'f32, 0.49'f32, sss = 0.35'f32,
                        sssRadius = vec3(0.0022'f32, 0.00095'f32, 0.00048'f32))
  let useFemale = (seed and 1'u32) == 1'u32
  let perf = loadDefaultPerformer(female = useFemale).withNeck(neckShape(0.92'f32, 0.78'f32, 5.0'f32))
  let mouthLandmark =
    if perf.anatomy != nil: perf.anatomy.mouth
    else: vec3(0'f32, -0.065'f32, 0.072'f32)
  let hairPalette = [
    vec3(0.032'f32, 0.022'f32, 0.016'f32),
    vec3(0.068'f32, 0.042'f32, 0.024'f32),
    vec3(0.115'f32, 0.078'f32, 0.042'f32),
    vec3(0.024'f32, 0.020'f32, 0.018'f32),
  ]
  let irisPalette = [
    vec3(0.088'f32, 0.048'f32, 0.022'f32),
    vec3(0.056'f32, 0.088'f32, 0.078'f32),
    vec3(0.058'f32, 0.072'f32, 0.105'f32),
  ]
  let hairCol = hairPalette[int((seed shr 2) mod uint32(hairPalette.len))]
  let irisCol = irisPalette[int((seed shr 5) mod uint32(irisPalette.len))]
  let style = if useFemale: pulledBack else: shortCrop
  bindCast(
    perf,
    Bite(landmark: mouthLandmark, width: 0.036'f32, drop: 0.030'f32, recede: 0.019'f32),
    headSkin, irisCol, hairCol, style, hairs = hairCount
  )

proc defaultActor*(name: string, outfit = ofCasual, build = abAverage,
                   skinTone = 0.5'f32, spectacles = false,
                   temperament = Temperament.settled): StageActor =
  ## One-line human actor preset bundling anatomically fitted `WalkStyle`, `TorsoBuild`,
  ## tailored `Outfit`, `CastFace`, hand `Finish`, and `ActorProfile`.
  if name.len == 0:
    raise newException(ValueError, "defaultActor requires a non-empty name")
  let (tb, st) = defaultActorStyle(build)
  let seed = actorNameSeed(name)
  StageActor(
    name: name,
    outfitKind: outfit,
    buildKind: build,
    skinTone: clamp(skinTone, 0'f32, 1'f32),
    build: tb,
    style: st,
    outfit: defaultOutfit(outfit),
    skin: defaultSkinFinish(skinTone),
    face: defaultCastFace(name, skinTone),
    profile: actorProfile(seed, temperament),
    spectacles: spectacles,
  )

func stageRole*(actor: StageActor, at = vec3(0'f32, 0'f32, 0'f32),
                facing = 0'f32, leftDominant = false,
                routeMode = RouteMode.dynamic): StageRole =
  ## Build a `StageRole` positioned at `at` (supporting uneven terrain) for `directScene`.
  StageRole(
    style: actor.style,
    build: actor.build,
    mark: stageMarkAt(at, facing),
    leftDominant: leftDominant,
    routeMode: routeMode,
  )

proc bindStageCast*(preset: FinalRender, actor: StageActor): StageCast =
  ## Bind a `StageActor` preset directly with `FinalRender` detail levels.
  preset.bindStageCast(actor.face, actor.outfit, actor.skin, spectacles = actor.spectacles)

proc bindStageCastPreview*(actor: StageActor, faceLevels = 1): StageCast =
  ## Bind a `StageActor` preset at selectable face subdivision detail (`1` for fast preview, `2` for hero close-ups).
  if actor.face == nil:
    raise newException(ValueError, "Missing cast face")
  result.face = if faceLevels in 1..2: actor.face.withFaceDetail(faceLevels) else: actor.face
  result.clothes = actor.outfit
  result.hands = actor.skin
  if actor.spectacles:
    result.glasses = fitSpectacles(result.face.role)
  if actor.outfit.headwear == Headwear.beanie:
    result.cap = result.face.watchCap()
