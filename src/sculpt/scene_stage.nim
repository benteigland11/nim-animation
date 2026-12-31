## Progressive-Disclosure Top-Down Scene Integration Spine (`sculpt/scene_stage`).
##
## Import: `import sculpt/scene_stage` (or via `import sculpt/compose`).
##
## Grammar (`sceneStage:` -> returns `SceneStage`; compile via `compileEdit`, `compileSoundStage`, `renderStageFrame`):
## - Lighting/Optics: `climate <EnvClimate> [, sky = <envFn>]`, `sky <envFn>`, `opticalLens <rx> [, sensorHeightMm]`, `entropy <radius>`, `opticalPrint <PrintStock>`
## - Geometry/VFX: `room <spec> [, site, overrides, sunShaft, practicalLights]`, `rigid <plan>, <take>, <style> [, ...]`, `vessel <spec>, <poseAt>, <finish>, <dur> [, ...]`
## - Extras: `volume <vol>`, `caustic <c>`, `vfxBurst <tick>, <origin> [, dustRadius, dustDensity, dustDuration, foleyTag, impulse]`, `rigidFoley <take> [, material, minImpulse, debounceTicks]`
## - Framing/Hooks: `shot <name>, at = <tick>, eye = <Point|Track>, aim = <Point|Track> [, mm = 35, stop = 4.0, focus = 0.0, gateMm = 18.0]`
## - Escape hatches: `anchor <name>, <mount> [, keepOut]`, `channel <name>, <proc(t: Tick): float32>`, `overrideFinish <prefix>, <finish>`, `layer:` (`ex`, `ctx`), `raw:` (`stage`)
##
## Quick example:
##   import sculpt/scene_stage
##   let st = sceneStage:
##     climate cinemaLookClimate(clGoldenHourAtelier, wsLeft)
##     shot "main", at = Tick(0), eye = worldPoint(2.5, 1.4, 4.0), aim = worldPoint(0, 0.8, 0), mm = 35, stop = 4.0
##     layer:
##       ex.art.put(root(), "cube", blockMesh(), enamel(vec3(0.3, 0.3, 0.3)))
##   let rf = st.renderStageFrame(0, take(width = 320, samples = 4, workers = 4, height = 180))
import std/[algorithm, macros, math, os, strutils, tables]
import ./[api, clayclothes, forms, studio, cinema, director, effects, environment,
          volumes, caustics, entropy, optical_print, foley, rigid,
          room_dsl, spatial_grammar, prop_affordance, realism, facelight]
from ./story import Story, lightAt, relight, beatAt, start, amount
from ./buildings import lampsLit
import ../output/api as writer

export facelight, forms, volumes, caustics, entropy, optical_print, foley, rigid,
       room_dsl, spatial_grammar
export Story
export api except Vec3f
export studio except Vec3f
export cinema except Vec3f
export director except Vec3f
export effects except Vec3f
export environment except Vec3f
export prop_affordance except Vec3f
export realism.LookMeasure, realism.PlainPiece, realism.everyday, realism.everydayCloth, realism.isPlain, realism.measureLook,
       realism.PictureMeasure, realism.measurePicture

type
  PointTrack* = proc(t: Tick): Point[World] {.closure.}
  ScalarTrack* = proc(t: Tick): float32 {.closure.}

  SceneAnchor* = object
    name*: string
    mount*: Mount
    keepOutRadius*: float32

  SceneChannel* = object
    name*: string
    track*: ScalarTrack

  SceneContext* = object
    tick*: Tick
    seconds*: float32
    shotName*: string
    beatName*: string
    beatSeconds*: float32
    beatProgress*: float32
    anchors*: seq[SceneAnchor]
    channels*: seq[SceneChannel]
    probing*: bool  ## Only looking for moving meshes. Skip costly bodies and cloth.

  SceneLayer* = proc(ex: var Exposure, ctx: SceneContext) {.closure.}

  FinishOverride* = object
    prefix*: string
    finish*: Finish

  StageShot* = object
    name*: string
    startTick*: Tick
    eye*: PointTrack
    aim*: PointTrack
    mm*: float32
    stop*: float32
    focusDist*: float32
    gateMm*: float32

  RigidAudioTrack* = tuple[
    take: RigidTake,
    material: string,
    minImpulse: float32,
    debounceTicks: int64,
    site: Mount
  ]

  VesselAudioTrack* = object
    spec*: PropSpec
    track*: SloshTrack
    poseAt*: proc(t: Tick): Pose {.closure.}
    splashEnergyThreshold*: float32

  VfxBurstCue* = object
    triggerTick*: Tick
    origin*: Point[World]
    dustRadius*: float32
    dustDensity*: float32
    dustDuration*: float32
    foleyTag*: string
    impulse*: float32

  SceneStage* = ref object
    climate*: EnvClimate
    hasClimate*: bool
    sky*: Environment
    opticalLens*: OpticalPrescription
    sensorHeightMm*: float32
    entropyRadius*: float32
    volumes*: seq[HeterogeneousVolume]
    causticCasters*: seq[RefractiveCaster]
    printGrade*: PrintStock
    usePrintGrade*: bool
    anchors*: seq[SceneAnchor]
    channels*: seq[SceneChannel]
    layers*: seq[SceneLayer]
    finishOverrides*: seq[FinishOverride]
    shots*: seq[StageShot]
    rigidAudio*: seq[RigidAudioTrack]
    vesselAudio*: seq[VesselAudioTrack]
    vfxBursts*: seq[VfxBurstCue]
    pristine*: bool  ## Render plain finishes exactly as authored.
    keepPlain*: seq[string]  ## Path prefixes that stay plain in a livened scene.
    faces*: proc(t: Tick): seq[FaceMark] {.closure.} ## Heads to light. `composeScene` fills this in.
    faceLight*: float32  ## 1 lights faces the room leaves dark, 0 never does. See `facelight`.
    faceLamps: Table[string, FaceLighting]
    steady: Table[string, Steady]
    hasRoom: bool
    windowSide: WallSide
    probing: bool
    hasStory*: bool
    storyPlan*: Story
    storyRelight*: bool
    storyLightFromLeft*: bool
    storyLightChangeSec*: float

# ---------------------------------------------------------------------------
# 1. Context & Track Helpers
# ---------------------------------------------------------------------------

proc toPointTrack*(p: Point[World]): PointTrack =
  if not isFinite(p.rawVec3):
    raise newException(ValueError, "Stage shot point must be finite")
  let saved = p
  result = proc(t: Tick): Point[World] = saved

proc toPointTrack*(fn: PointTrack): PointTrack {.inline.} =
  if fn == nil:
    raise newException(ValueError, "Stage shot point track cannot be nil")
  fn

func hasAnchor*(ctx: SceneContext, name: string): bool =
  for a in ctx.anchors:
    if a.name == name: return true
  false

func anchor*(ctx: SceneContext, name: string): Mount =
  for a in ctx.anchors:
    if a.name == name: return a.mount
  raise newException(ValueError, "Unknown SceneStage anchor `" & name & "`")

proc channelValue*(ctx: SceneContext, name: string, default = 0'f32): float32 =
  for c in ctx.channels:
    if c.name == name:
      if c.track != nil:
        return c.track(ctx.tick)
      return default
  default

# ---------------------------------------------------------------------------
# 2. Direct Climate Application (1-Line LookDev on Any Studio)
# ---------------------------------------------------------------------------

proc applyClimate*(light: var Studio, c: EnvClimate, sky: Environment = nil,
                   opticalLens = default(OpticalPrescription),
                   sensorHeightMm = 24.0'f32) =
  ## Cleanly applies `EnvClimate` (sun, sky, bounces, exposure, film, bloom,
  ## halation, grain, vignette, haze/extinction, contactRange, spectral, and
  ## optional multi-element `opticalLens`) directly onto `Studio` without needing
  ## a `WorldEnvironment`.
  let checked = checkedClimate(c)
  let resolvedSky = if sky != nil: sky else: defaultEnvSky
  let sunDiam = if checked.sunDiameterDeg > 0'f32: checked.sunDiameterDeg else: 1.2'f32
  let sun = sunlight(Direction[World](checked.sunDir), checked.sunColor, degrees(sunDiam))
  if checked.bounces >= 1:
    light.illuminate(sun, resolvedSky, checked.bounces)
  else:
    light.useMeshLights = true
    light.diffuseBounces = 0
    light.sun = sun
    light.environment = resolvedSky
    light.bounceSky = false
  light.film = checked.film
  light.exposure = checked.exposure
  light.bloom = checked.bloom
  light.halation = checked.halation
  light.grain = checked.grain
  light.vignette = checked.vignette
  light.extinction = checked.extinction
  light.hazeStart = checked.hazeStart
  light.contactRange = checked.contactRange
  light.spectral = checked.spectral
  light.sunKelvin = checked.sunKelvin
  light.horizon = checked.skyHorizon
  light.zenith = checked.skyZenith
  light.shadeReflections = true
  light.stratifyLens = true
  if opticalLens.surfaces.len > 0:
    light.opticalLens = opticalLens
    light.sensorHeightMm = if sensorHeightMm > 0'f32: sensorHeightMm else: 24.0'f32

# ---------------------------------------------------------------------------
# 3. Composable Plain-Proc Builders
# ---------------------------------------------------------------------------

proc initSceneStage*(): SceneStage =
  SceneStage(
    climate: defaultEnvClimate(),
    hasClimate: false,
    sky: nil,
    sensorHeightMm: 24.0'f32,
    entropyRadius: 0'f32,
    printGrade: printStock(),
    usePrintGrade: false,
    pristine: defined(sculptPristine),
    faceLight: 1'f32,
  )

proc withClimate*(stage: SceneStage, c: EnvClimate,
                  sky: Environment = nil): SceneStage {.discardable.} =
  stage.climate = checkedClimate(c)
  stage.hasClimate = true
  if sky != nil:
    stage.sky = sky
  stage

proc withStory*(stage: SceneStage, plan: Story, relight = true,
                fromLeft = false, lightChange = 0.8): SceneStage {.discardable.} =
  ## Attach a `sculpt/story` beat plan to `stage` so cuts, `SceneContext` beat state,
  ## and optional motivated key/fill relighting stay driven from one plan.
  if plan.beats.len == 0:
    raise newException(ValueError, "withStory requires a Story with at least one beat")
  if lightChange < 0.0:
    raise newException(ValueError, "withStory lightChange must be nonnegative")
  stage.hasStory = true
  stage.storyPlan = plan
  stage.storyRelight = relight
  stage.storyLightFromLeft = fromLeft
  stage.storyLightChangeSec = lightChange
  stage

proc withSky*(stage: SceneStage, sky: Environment): SceneStage {.discardable.} =
  stage.sky = sky
  stage

proc withOpticalLens*(stage: SceneStage, lensSpec: OpticalPrescription,
                      sensorHeightMm = 24.0'f32): SceneStage {.discardable.} =
  if not (isFinite(sensorHeightMm) and sensorHeightMm > 0'f32):
    raise newException(ValueError, "sensorHeightMm must be positive")
  stage.opticalLens = lensSpec
  stage.sensorHeightMm = sensorHeightMm
  stage

proc withAnchor*(stage: SceneStage, name: string, mount: Mount,
                 keepOutRadius = 0'f32): SceneStage {.discardable.} =
  if name.len == 0:
    raise newException(ValueError, "Anchor name cannot be empty")
  if not (isFinite(keepOutRadius) and keepOutRadius >= 0'f32):
    raise newException(ValueError, "Anchor keepOutRadius must be finite and nonnegative")
  for a in stage.anchors:
    if a.name == name:
      raise newException(ValueError, "Duplicate SceneStage anchor `" & name & "`")
  stage.anchors.add SceneAnchor(name: name, mount: mount, keepOutRadius: keepOutRadius)
  stage

proc withChannel*(stage: SceneStage, name: string,
                  track: ScalarTrack): SceneStage {.discardable.} =
  if name.len == 0 or track == nil:
    raise newException(ValueError, "Channel requires a non-empty name and non-nil track")
  for i in 0 ..< stage.channels.len:
    if stage.channels[i].name == name:
      stage.channels[i].track = track
      return stage
  stage.channels.add SceneChannel(name: name, track: track)
  stage

proc addLayer*(stage: SceneStage, layer: SceneLayer): SceneStage {.discardable.} =
  if layer == nil:
    raise newException(ValueError, "SceneStage layer cannot be nil")
  stage.layers.add layer
  stage

proc addVolume*(stage: SceneStage, vol: HeterogeneousVolume): SceneStage {.discardable.} =
  stage.volumes.add vol
  stage

proc addCaustic*(stage: SceneStage, caster: RefractiveCaster): SceneStage {.discardable.} =
  stage.causticCasters.add caster
  stage

proc withEntropy*(stage: SceneStage, radius: float32): SceneStage {.discardable.} =
  if not (isFinite(radius) and radius >= 0'f32):
    raise newException(ValueError, "Entropy radius must be finite and nonnegative")
  stage.entropyRadius = radius
  stage

proc withOpticalPrint*(stage: SceneStage, stock: PrintStock): SceneStage {.discardable.} =
  stage.printGrade = stock
  stage.usePrintGrade = true
  stage

proc overrideFinish*(stage: SceneStage, prefix: string,
                     finish: Finish): SceneStage {.discardable.} =
  if prefix.len == 0:
    raise newException(ValueError, "Finish override prefix cannot be empty")
  stage.finishOverrides.add FinishOverride(prefix: prefix, finish: finish)
  stage

proc withPristine*(stage: SceneStage, prefixes: varargs[string]): SceneStage {.discardable.} =
  ## Keep plain finishes exactly as authored, for the whole stage or for path
  ## `prefixes`. Use it for stylised work, product shots and calibration.
  if prefixes.len == 0: stage.pristine = true
  for prefix in prefixes:
    if prefix.len == 0: raise newException(ValueError, "A pristine prefix cannot be empty")
    stage.keepPlain.add prefix
  stage

proc forgetSteady*(stage: SceneStage) = stage.steady.clear()
  ## Look again for deforming pieces after changing what the layers emit.

proc addShot*(stage: SceneStage, name: string, startTick: Tick,
              eye: PointTrack, aim: PointTrack,
              mm = 35'f32, stop = 4.0'f32, focusDist = 0'f32,
              gateMm = 18'f32): SceneStage {.discardable.} =
  if name.len == 0:
    raise newException(ValueError, "Stage shot name cannot be empty")
  if int64(startTick) < 0:
    raise newException(ValueError, "Stage shot startTick must be nonnegative")
  if eye == nil or aim == nil:
    raise newException(ValueError, "Stage shot requires eye and aim tracks")
  if not (isFinite(mm) and mm > 0'f32 and isFinite(stop) and stop > 0'f32 and
          isFinite(gateMm) and gateMm > 0'f32 and isFinite(focusDist) and focusDist >= 0'f32):
    raise newException(ValueError, "Invalid optical parameters for shot `" & name & "`")
  stage.shots.add StageShot(
    name: name,
    startTick: startTick,
    eye: eye,
    aim: aim,
    mm: mm,
    stop: stop,
    focusDist: focusDist,
    gateMm: gateMm,
  )
  stage

proc addShot*(stage: SceneStage, name: string, startTick: Tick,
              eye: Point[World], aim: Point[World],
              mm = 35'f32, stop = 4.0'f32, focusDist = 0'f32,
              gateMm = 18'f32): SceneStage {.discardable.} =
  stage.addShot(name, startTick, toPointTrack(eye), toPointTrack(aim),
                mm = mm, stop = stop, focusDist = focusDist, gateMm = gateMm)

proc addShot*(stage: SceneStage, name: string, startTick: Tick,
              eye: Point[World], aim: PointTrack,
              mm = 35'f32, stop = 4.0'f32, focusDist = 0'f32,
              gateMm = 18'f32): SceneStage {.discardable.} =
  stage.addShot(name, startTick, toPointTrack(eye), aim,
                mm = mm, stop = stop, focusDist = focusDist, gateMm = gateMm)

proc addShot*(stage: SceneStage, name: string, startTick: Tick,
              eye: PointTrack, aim: Point[World],
              mm = 35'f32, stop = 4.0'f32, focusDist = 0'f32,
              gateMm = 18'f32): SceneStage {.discardable.} =
  stage.addShot(name, startTick, eye, toPointTrack(aim),
                mm = mm, stop = stop, focusDist = focusDist, gateMm = gateMm)

proc addRigidFoley*(stage: SceneStage, take: RigidTake, material = "metal",
                    minImpulse = 0.05'f32, debounceTicks = 1200'i64,
                    site = root()): SceneStage {.discardable.} =
  if take == nil:
    raise newException(ValueError, "Rigid foley track requires a non-nil RigidTake")
  if material.len == 0:
    raise newException(ValueError, "Rigid foley material label cannot be empty")
  if not (isFinite(minImpulse) and minImpulse >= 0'f32) or debounceTicks < 0'i64:
    raise newException(ValueError, "Invalid rigid foley threshold or debounce")
  stage.rigidAudio.add (
    take: take,
    material: material,
    minImpulse: minImpulse,
    debounceTicks: debounceTicks,
    site: site,
  )
  stage

# ---------------------------------------------------------------------------
# 3b. High-Level Domain Composers (Room, Rigid, Vessel, VFX Burst)
# ---------------------------------------------------------------------------

proc upsertAnchor(stage: SceneStage, name: string, mount: Mount, keepOutRadius = 0'f32) =
  for i in 0 ..< stage.anchors.len:
    if stage.anchors[i].name == name:
      stage.anchors[i] = SceneAnchor(name: name, mount: mount, keepOutRadius: keepOutRadius)
      return
  stage.anchors.add SceneAnchor(name: name, mount: mount, keepOutRadius: keepOutRadius)

func mountWorldPose(site: Mount): Pose =
  let o = site.worldPoint(localPoint(0'f32, 0'f32, 0'f32)).rawVec3
  let ex = site.worldPoint(localPoint(1'f32, 0'f32, 0'f32)).rawVec3 - o
  let ey = site.worldPoint(localPoint(0'f32, 1'f32, 0'f32)).rawVec3 - o
  let ez = site.worldPoint(localPoint(0'f32, 0'f32, 1'f32)).rawVec3 - o
  fromColumns[Local, Local](
    vec4(ex[0], ex[1], ex[2], 0'f32),
    vec4(ey[0], ey[1], ey[2], 0'f32),
    vec4(ez[0], ez[1], ez[2], 0'f32),
    vec4(o[0], o[1], o[2], 1'f32),
  )

proc addRoom*(stage: SceneStage, spec: RoomSpec, site = root(),
              overrides = default(RoomOverrides),
              addSunShaft = false, addPracticalLights = true): BuiltRoom {.discardable.} =
  ## Build a 360-degree architectural room once (cached read-only pieces), register its
  ## wall mounts (`"wall_front"`, `"wall_back"`, `"wall_left"`, `"wall_right"`),
  ## `"chandelier"`, `"hearth"`, and `keepOuts` into `stage.anchors`, optionally attach
  ## a calibrated `roomSunShaftVolume`, and optionally inject practical point lights.
  var cachedArt: Sculpture
  let savedStage = stage
  proc street(): RoomOverrides =
    ## What stands outside the windows depends on the look, which may come later.
    result = overrides
    if savedStage.pristine: result.plainStreet = true
    if savedStage.hasClimate and result.streetLamps == 0:
      result.streetLamps = lampsLit(savedStage.climate.sunDir, savedStage.climate.skyZenith, savedStage.climate.sunColor)
  var built = street()
  result = buildArchitecturalRoom(cachedArt, site, spec, built)
  var cachedPieces = cachedArt.pieces
  stage.hasRoom = true
  for side in WallSide:
    if spec.walls[side].windowCount > 0:
      stage.windowSide = side
      break

  stage.upsertAnchor("wall_left",  result.walls[wsLeft])
  stage.upsertAnchor("wall_right", result.walls[wsRight])
  stage.upsertAnchor("wall_back",  result.walls[wsBack])
  stage.upsertAnchor("wall_front", result.walls[wsRear])
  let ch = result.chandelierAnchor
  stage.upsertAnchor("chandelier", root().child("chandelier", moveBy(ch[0], ch[1], ch[2])))
  let hr = result.hearthAnchor
  stage.upsertAnchor("hearth", root().child("hearth", moveBy(hr[0], hr[1], hr[2])))
  for ko in result.keepOuts:
    stage.upsertAnchor(ko.name,
      root().child(ko.name, moveBy(ko.center[0], ko.center[1], ko.center[2])),
      keepOutRadius = ko.radius)

  if addSunShaft:
    stage.addVolume(roomSunShaftVolume(spec, site = site))

  let savedLights = result.practicalLights
  let savedInjectLights = addPracticalLights
  stage.addLayer(proc(ex: var Exposure, ctx: SceneContext) =
    discard ctx
    let now = street()
    if now.plainStreet != built.plainStreet or now.streetLamps != built.streetLamps:
      built = now
      var again: Sculpture
      discard buildArchitecturalRoom(again, site, spec, built)
      cachedPieces = again.pieces
    for p in cachedPieces:
      ex.art.pieces.add p
    if savedInjectLights:
      for pl in savedLights:
        ex.light.air.pointLight(worldPoint(pl.at[0], pl.at[1], pl.at[2]),
                                pl.power, metres(pl.radius))
  )

proc addRigid*(stage: SceneStage, plan: Recipe, take: RigidTake, style: RigCladStyle,
               site = root(), overrides = default(RigDressOverrides),
               foleyMaterial = "metal", minImpulse = 0.8'f32,
               debounceTicks = 1200'i64): SceneStage {.discardable.} =
  ## Mount a baked `nim-physics` rig via `cladRigidTake` as a scene layer and
  ## automatically wire its `rigidHits` into `compileSoundStage`.
  if take == nil:
    raise newException(ValueError, "addRigid requires a non-nil RigidTake")
  let savedPlan = plan
  let savedTake = take
  let savedStyle = style
  let savedSite = site
  let savedOverrides = overrides
  stage.addLayer(proc(ex: var Exposure, ctx: SceneContext) =
    ex.art.cladRigidTake(savedSite, savedPlan, savedTake, ctx.tick, savedStyle, savedOverrides)
  )
  stage.addRigidFoley(take, material = foleyMaterial, minImpulse = minImpulse,
                      debounceTicks = debounceTicks, site = site)
  stage

proc addVessel*(stage: SceneStage, spec: PropSpec,
                poseAt: proc(t: Tick): Pose {.closure.},
                bodyFinish: Finish, duration: Tick,
                handleFinish = bodyFinish, site = root(),
                mountName = "", stepTicks = 480,
                splashEnergyThreshold = 0.0025'f32): SceneStage {.discardable.} =
  ## Pre-record live 3D container slosh along `poseAt(t)`, emit `emitProp` with the
  ## live conforming liquid surface at each shutter tick, and auto-wire `addSloshFoley`
  ## into `compileSoundStage`.
  validatePropSpec(spec)
  if poseAt == nil:
    raise newException(ValueError, "addVessel requires a non-nil poseAt trajectory")
  let sitePose = mountWorldPose(site)
  let savedLocalPoseAt = poseAt
  let worldPoseAt = proc(t: Tick): Pose =
    sitePose * savedLocalPoseAt(t)
  var recorded: SloshTrack
  if spec.hasCavity:
    recorded = recordContainerSlosh(spec, worldPoseAt, duration, stepTicks = stepTicks)
    stage.vesselAudio.add VesselAudioTrack(
      spec: spec,
      track: recorded,
      poseAt: worldPoseAt,
      splashEnergyThreshold: splashEnergyThreshold,
    )
  let savedSpec = spec
  let savedTrack = recorded
  let savedBodyFinish = bodyFinish
  let savedHandleFinish = handleFinish
  let savedSite = site
  let savedMountName = mountName
  stage.addLayer(proc(ex: var Exposure, ctx: SceneContext) =
    let slosh = if savedSpec.hasCavity: sloshAt(savedTrack, ctx.tick) else: default(SloshSample)
    ex.art.emitProp(savedSite, savedSpec, savedLocalPoseAt(ctx.tick), savedBodyFinish,
                    slosh = slosh, handleFinish = savedHandleFinish,
                    mountName = savedMountName)
  )
  stage

proc addVfxBurst*(stage: SceneStage, triggerTick: Tick, origin: Point[World],
                  dustRadius = 0.65'f32, dustDensity = 0.45'f32,
                  dustDuration = 1.2'f32, foleyTag = "burst",
                  impulse = 1.0'f32): SceneStage {.discardable.} =
  ## Spawn an expanding, dissipating `HeterogeneousVolume` dust puff timed cleanly on the
  ## 48 kHz scene clock and register a synchronized `SoundStage` impact cue (`vfx.<foleyTag>`).
  if int64(triggerTick) < 0:
    raise newException(ValueError, "addVfxBurst triggerTick must be nonnegative")
  if not isFinite(origin.rawVec3):
    raise newException(ValueError, "addVfxBurst origin must be finite")
  if not (isFinite(dustRadius) and dustRadius > 0'f32 and
          isFinite(dustDensity) and dustDensity > 0'f32 and
          isFinite(dustDuration) and dustDuration > 0'f32 and
          isFinite(impulse) and impulse > 0'f32):
    raise newException(ValueError, "addVfxBurst parameters must be positive and finite")
  if foleyTag.len == 0:
    raise newException(ValueError, "addVfxBurst foleyTag cannot be empty")
  let cue = VfxBurstCue(
    triggerTick: triggerTick,
    origin: origin,
    dustRadius: dustRadius,
    dustDensity: dustDensity,
    dustDuration: dustDuration,
    foleyTag: foleyTag,
    impulse: impulse,
  )
  stage.vfxBursts.add cue
  stage.addLayer(proc(ex: var Exposure, ctx: SceneContext) =
    let elapsed = float32(int64(ctx.tick) - int64(cue.triggerTick)) / 48000.0'f32
    if elapsed < 0'f32 or elapsed >= cue.dustDuration:
      return
    let u = clamp(elapsed / cue.dustDuration, 0'f32, 1'f32)
    let curRadius = cue.dustRadius * (0.22'f32 + 0.78'f32 * sqrt(u))
    let curDensity = cue.dustDensity * pow(1.0'f32 - u, 1.6'f32)
    if curDensity <= 1e-4'f32:
      return
    let c = cue.origin.rawVec3 + vec3(0'f32, curRadius * 0.30'f32 * u, 0'f32)
    let halfY = curRadius * 0.72'f32
    ex.light.volumes.add makeVolume(
      name = "vfx_" & cue.foleyTag,
      low = worldPoint(c[0] - curRadius, c[1] - halfY, c[2] - curRadius),
      high = worldPoint(c[0] + curRadius, c[1] + halfY, c[2] + curRadius),
      majorant = curDensity,
      albedo = vec3(0.93, 0.87, 0.77),
      anisotropy = 0.62'f32,
    )
  )
  stage

# ---------------------------------------------------------------------------
# 4. Compilation to `effects.Edit`, `foley.SoundStage` & Frame Rendering
# ---------------------------------------------------------------------------

proc sortedShots(stage: SceneStage): seq[StageShot] =
  result = stage.shots
  result.sort(proc(a, b: StageShot): int = cmp(int64(a.startTick), int64(b.startTick)))
  for i in 1 ..< result.len:
    if int64(result[i].startTick) <= int64(result[i - 1].startTick):
      raise newException(ValueError, "Stage shots must have strictly distinct start ticks: `" &
                         result[i - 1].name & "` and `" & result[i].name & "`")

func matchesPathPrefix(piecePath, prefix: string): bool {.inline.} =
  if piecePath.startsWith(prefix): return true
  if not prefix.startsWith("/") and piecePath.startsWith("/" & prefix): return true
  false

proc unlitDaylight(stage: SceneStage): EnvClimate =
  ## For a stage nobody gave a look. Daylight through a room's windows, or a sun
  ## to the side and behind of the first shot's lens.
  if stage.hasRoom: return cinemaLookClimate(clMorningWindowSun, stage.windowSide)
  var ahead = vec3(0, 0, -1)
  if stage.shots.len > 0:
    let first = stage.sortedShots()[0]
    let look = (first.aim(first.startTick) - first.eye(first.startTick)).rawVec3
    if hypot(look[0], look[2]) > 1e-3'f32: ahead = unit(vec3(look[0], 0, look[2]))
  daylightClimate(ahead)

func handLit(light: Studio; indoors: bool): bool =
  ## Whether a layer lit the shot itself.
  let bare = atelier()
  light.useMeshLights or light.environment != nil or light.backplate != nil or light.catchlight.radius > 0 or
    light.key != bare.key or light.rim != bare.rim or light.fill != bare.fill or
    light.keyDir != bare.keyDir or light.exposure != bare.exposure or (light.air.lit and not indoors)

proc giveAir(ex: var Exposure; c: EnvClimate; sky: Environment) =
  ex.light.openAir = c.openAir(sky)
  ex.art.camera.farM = max(ex.art.camera.farM, farSight)

proc authoredComposition(stage: SceneStage, shot: StageShot): Composition =
  let savedStage = stage
  let savedShot = shot
  result = proc(t: Tick): Exposure =
    let eyePos = savedShot.eye(t)
    let aimPos = savedShot.aim(t)
    result = composeShot(t, eyePos, aimPos)

    let gate = if savedShot.gateMm > 0'f32: savedShot.gateMm else: 18'f32
    let mm = if savedShot.mm > 0'f32: savedShot.mm else: 35'f32
    let stop = if savedShot.stop > 0'f32: savedShot.stop else: 4.0'f32
    let rawFocus =
      if savedShot.focusDist > 0'f32: savedShot.focusDist
      else: length((aimPos - eyePos).rawVec3)
    let safeFocus = max(rawFocus, mm * 0.001'f32 + 0.02'f32)
    result.photograph(lens(mm, gate, stop), metres(safeFocus))

    var activeClimate = savedStage.climate
    let canStoryRelight = savedStage.hasStory and savedStage.storyRelight and
      hypot(eyePos.rawVec3[0] - aimPos.rawVec3[0], eyePos.rawVec3[2] - aimPos.rawVec3[2]) > 1e-5'f32
    if savedStage.hasClimate:
      if canStoryRelight:
        let beatLight = lightAt(savedStage.storyPlan, t, change = savedStage.storyLightChangeSec)
        activeClimate = relight(
          activeClimate, beatLight, eyePos.rawVec3, aimPos.rawVec3,
          fromLeft = savedStage.storyLightFromLeft,
        )
      applyClimate(result.light, activeClimate, savedStage.sky,
                   savedStage.opticalLens, savedStage.sensorHeightMm)
      if not savedStage.pristine: result.giveAir(activeClimate, savedStage.sky)
    else:
      if savedStage.sky != nil:
        result.light.environment = savedStage.sky
      if savedStage.opticalLens.surfaces.len > 0:
        result.light.opticalLens = savedStage.opticalLens
        result.light.sensorHeightMm =
          if savedStage.sensorHeightMm > 0'f32: savedStage.sensorHeightMm else: 24.0'f32

    if savedStage.volumes.len > 0:
      for v in savedStage.volumes:
        result.light.volumes.add v
    if savedStage.causticCasters.len > 0:
      for c in savedStage.causticCasters:
        result.light.causticCasters.add c

    let unlit = not savedStage.hasClimate and savedStage.sky == nil and not savedStage.pristine
    # Layers that read the climate, like a yard's buildings, need the sun first.
    if unlit:
      activeClimate = savedStage.unlitDaylight
      if canStoryRelight:
        let beatLight = lightAt(savedStage.storyPlan, t, change = savedStage.storyLightChangeSec)
        activeClimate = relight(
          activeClimate, beatLight, eyePos.rawVec3, aimPos.rawVec3,
          fromLeft = savedStage.storyLightFromLeft,
        )
      savedStage.climate = activeClimate

    let secNow = float32(int64(t)) / 48000'f32
    var curBeatName = ""
    var curBeatSec = 0'f32
    var curBeatProg = 0'f32
    if savedStage.hasStory and savedStage.storyPlan.beats.len > 0:
      let bIdx = beatAt(savedStage.storyPlan, float(secNow))
      let b = savedStage.storyPlan.beats[bIdx]
      curBeatName = b.name
      curBeatSec = max(0'f32, float32(float(secNow) - start(savedStage.storyPlan, b.name)))
      curBeatProg = amount(savedStage.storyPlan, b.name, t)

    let ctx = SceneContext(
      tick: t,
      seconds: secNow,
      shotName: savedShot.name,
      beatName: curBeatName,
      beatSeconds: curBeatSec,
      beatProgress: curBeatProg,
      anchors: savedStage.anchors,
      channels: savedStage.channels,
      probing: savedStage.probing,
    )
    for layer in savedStage.layers:
      layer(result, ctx)

    if unlit and not result.light.handLit(savedStage.hasRoom):
      applyClimate(result.light, activeClimate, nil, savedStage.opticalLens, savedStage.sensorHeightMm)
      result.giveAir(activeClimate, nil)

    if savedStage.finishOverrides.len > 0:
      for ov in savedStage.finishOverrides:
        for p in result.art.pieces.mitems:
          if matchesPathPrefix(string(p.id), ov.prefix):
            p.finish = ov.finish

    if savedStage.entropyRadius > 0'f32:
      bakeSceneEntropy(result.art, contactRadiusM = savedStage.entropyRadius)

proc steadyPieces(stage: SceneStage, shot: StageShot, authored: Composition,
                  past: Tick): Steady =
  let key = shot.name & "@" & $int64(shot.startTick) & "/" & $stage.layers.len
  if key in stage.steady: return stage.steady[key]
  stage.probing = true
  defer: stage.probing = false
  result = steadyOver(authored, shot.startTick, past)
  stage.steady[key] = result

proc lightCast(stage: SceneStage, shot: StageShot, authored: Composition, steady: Steady,
               past, t: Tick, ex: var Exposure) =
  ## Lamps are set once for each shot, from a moment early in it.
  if stage.faces == nil or stage.faceLight <= 0 or not ex.light.useMeshLights: return
  let key = shot.name & "@" & $int64(shot.startTick)
  if key notin stage.faceLamps:
    let length = if int64(past) > int64(shot.startTick): int64(past) - int64(shot.startTick) else: 96000'i64
    let at = Tick(int64(shot.startTick) + min(48000'i64, length div 2))
    var trial = authored(at)
    trial.art.liven(steady, stage.keepPlain)
    # Lamps must stay out of the picture wherever the camera goes.
    var lenses: seq[Camera]
    for i in 0..4: lenses.add authored(Tick(int64(shot.startTick) + length*i div 4)).art.camera
    stage.faceLamps[key] = trial.planFaceLight(trial.inFrame(stage.faces(at)), stage.faceLight, lenses = lenses)
  ex.addFaceLight(stage.faceLamps[key], ex.inFrame(stage.faces(t)))

proc buildShotComposition(stage: SceneStage, shot: StageShot, past = Tick(0)): Composition =
  ## `past` is the next cut, or zero for the last shot.
  let savedStage = stage
  let savedShot = shot
  let authored = stage.authoredComposition(shot)
  result = proc(t: Tick): Exposure =
    result = authored(t)
    # Clay shows no surfaces, lamps or focus, and each is found by posing the whole cast all along the shot.
    if not savedStage.pristine and not movementOnly:
      let steady = savedStage.steadyPieces(savedShot, authored, past)
      result.art.liven(steady, savedStage.keepPlain)
      savedStage.lightCast(savedShot, authored, steady, past, t, result)
      if savedShot.focusDist == 0'f32 and savedStage.faces != nil:
        result.focusOnEyes(result.inFrame(savedStage.faces(t)))

proc compileEdit*(stage: SceneStage): Edit =
  ## Lower all declared stage shots into a real `effects.Edit` so `director.expose`
  ## and `Stabilizer` receive exact `cutTick` resets across camera cuts.
  if stage == nil or stage.shots.len == 0:
    raise newException(ValueError, "SceneStage requires at least one shot before compileEdit")
  let ordered = stage.sortedShots()
  template pastShot(i: int): Tick =
    if i + 1 < ordered.len: ordered[i + 1].startTick else: Tick(0)
  let opening = stage.buildShotComposition(ordered[0], pastShot(0))
  var cuts = newSeqOfCap[Cut](max(0, ordered.len - 1))
  for i in 1 ..< ordered.len:
    let s = ordered[i]
    cuts.add cut(effects.Beat(name: s.name, tick: s.startTick), stage.buildShotComposition(s, pastShot(i)))
  edit(opening, cuts)

proc activeShotAt*(stage: SceneStage, t: Tick): StageShot =
  if stage == nil or stage.shots.len == 0:
    raise newException(ValueError, "SceneStage has no shots")
  let ordered = stage.sortedShots()
  var idx = 0
  while idx + 1 < ordered.len and int64(ordered[idx + 1].startTick) <= int64(t):
    inc idx
  ordered[idx]

proc listenerAt*(stage: SceneStage, t: Tick): Listener =
  ## Sample the active shot's camera eye & aim at `t` as a spatial `foley.Listener`.
  if stage == nil or stage.shots.len == 0:
    return listener(worldPoint(0, 1.5, 3.0), worldPoint(0, 0.5, 0))
  let s = stage.activeShotAt(t)
  listener(s.eye(t), s.aim(t))

proc compileSoundStage*(stage: SceneStage, duration: Tick, sampleHz = 48000): SoundStage =
  ## Build a camera-tracked 48 kHz `SoundStage` and auto-ingest all `rigidAudio`
  ## `RigidTake.rigidHits` with per-pair debouncing.
  if sampleHz != 48000:
    raise newException(ValueError, "Sculpt SoundStage requires 48000 Hz audio clock")
  if stage == nil:
    raise newException(ValueError, "SceneStage cannot be nil")
  result = soundStage(duration)
  let durTicks = int64(duration)
  for rb in stage.rigidAudio:
    if rb.take == nil: continue
    var lastPairTick = initTable[string, int64]()
    for hit in rb.take.rigidHits:
      let t64 = int64(hit.tick)
      if t64 < 0 or t64 >= durTicks: continue
      if hit.contact.impulse < rb.minImpulse: continue
      let pairKey =
        if hit.first <= hit.second: hit.first & ":" & hit.second
        else: hit.second & ":" & hit.first
      if pairKey in lastPairTick and (t64 - lastPairTick[pairKey]) < rb.debounceTicks:
        continue
      lastPairTick[pairKey] = t64
      let mic = stage.listenerAt(hit.tick)
      let src = rb.site.worldPoint(localPoint(hit.contact.point[0], hit.contact.point[1], hit.contact.point[2]))
      let soundId = rb.material & "." & hit.first & "_" & hit.second
      result.impact(soundId, hit.tick, hit.contact.impulse, mic, src)
  for v in stage.vesselAudio:
    if not v.spec.hasCavity or v.track.samples.len == 0: continue
    var clampedTrack = v.track
    if int64(clampedTrack.duration) > durTicks:
      clampedTrack.duration = duration
    let mic = stage.listenerAt(Tick(0))
    result.addSloshFoley(v.spec, clampedTrack, v.poseAt, mic = mic,
                         splashEnergyThreshold = v.splashEnergyThreshold)
  for b in stage.vfxBursts:
    let t64 = int64(b.triggerTick)
    if t64 < 0 or t64 >= durTicks: continue
    let mic = stage.listenerAt(b.triggerTick)
    result.impact("vfx." & b.foleyTag, b.triggerTick, b.impulse, mic, b.origin)

func srgbByteToLinear*(b: uint8): float32 {.inline.} =
  let s = float32(b) / 255.0'f32
  if s <= 0.04045'f32: s / 12.92'f32
  else: pow((s + 0.055'f32) / 1.055'f32, 2.4'f32)

proc applyPrintStock*(img: var Image, stock: PrintStock) =
  ## Apply `optical_print.lensPrint` in display sRGB space and write back to `img.rgba`.
  let n = img.width.int * img.height.int
  if img.width <= 0 or img.height <= 0 or img.rgba.len != n:
    raise newException(ValueError, "Invalid image dimensions for optical print")
  var ppm = writer.PpmImage(width: img.width, height: img.height, rgb: newSeq[uint8](n * 3))
  for i in 0 ..< n:
    let px = img.rgba[i]
    ppm.rgb[i * 3 + 0] = writer.linearToSrgbByte(px[0])
    ppm.rgb[i * 3 + 1] = writer.linearToSrgbByte(px[1])
    ppm.rgb[i * 3 + 2] = writer.linearToSrgbByte(px[2])
  let graded = lensPrint(ppm, stock)
  for i in 0 ..< n:
    img.rgba[i] = [
      srgbByteToLinear(graded.rgb[i * 3 + 0]),
      srgbByteToLinear(graded.rgb[i * 3 + 1]),
      srgbByteToLinear(graded.rgb[i * 3 + 2]),
      img.rgba[i][3],
    ]

proc renderStageFrame*(stage: SceneStage, frame: int, settings: Take,
                       outPrefix = ""): RenderedFrame =
  ## Render a frame through `expose(stage.compileEdit(), frame, settings)`, optionally
  ## applying `optical_print.lensPrint` when `stage.usePrintGrade` is enabled, and
  ## optionally publishing `<outPrefix>.ppm` when `outPrefix` is non-empty.
  let ed = stage.compileEdit()
  result = expose(ed, frame, settings)
  if stage.usePrintGrade:
    applyPrintStock(result.image, stage.printGrade)
  if outPrefix.len > 0:
    let dir = parentDir(outPrefix)
    if dir.len > 0:
      createDir(dir)
    writeFrame(result, outPrefix)

# ---------------------------------------------------------------------------
# 5. Compile-Time Declarative `sceneStage` DSL Macro
# ---------------------------------------------------------------------------

macro sceneStage*(body: untyped): SceneStage =
  ## Progressive-disclosure declarative scene stage macro.
  ##
  ## Supported directives:
  ## - `climate <envClimateExpr> [, sky = <envFn>]`
  ## - `sky <envFn>`
  ## - `opticalLens <prescriptionExpr> [, sensorHeightMm = ...]`
  ## - `entropy <radiusExpr>`
  ## - `opticalPrint <printStockExpr>`
  ## - `anchor <name>, <mountExpr> [, keepOut = ...]`
  ## - `channel <name>, <procExpr>`
  ## - `volume <volumeExpr>`
  ## - `caustic <casterExpr>`
  ## - `overrideFinish <prefix>, <finishExpr>`
  ## - `shot <name>, at = <tick>, eye = <expr>, aim = <expr> [, mm = ..., stop = ..., focus = ..., gateMm = ...]`
  ## - `rigidFoley <takeExpr> [, material = ..., minImpulse = ..., debounceTicks = ...]`
  ## - `room <specExpr> [, site = ..., overrides = ..., sunShaft = ..., practicalLights = ...]`
  ## - `rigid <plan>, <take>, <style> [, site = ..., overrides = ..., foleyMaterial = ..., minImpulse = ..., debounceTicks = ...]`
  ## - `vessel <spec>, <poseAt>, <bodyFinish>, <duration> [, handleFinish = ..., site = ..., mountName = ..., stepTicks = ..., splashEnergyThreshold = ...]`
  ## - `vfxBurst <triggerTick>, <origin> [, dustRadius = ..., dustDensity = ..., dustDuration = ..., foleyTag = ..., impulse = ...]`
  ## - `layer:` block with `ex` (`var Exposure`) and `ctx` (`SceneContext`) in scope
  ## - `raw:` block with `stage` (`SceneStage`) in scope
  if body.kind != nnkStmtList or body.len == 0:
    error("sceneStage body cannot be empty", body)

  let stageSym = genSym(nskLet, "stageVal")
  var stmts = newStmtList()
  stmts.add quote do:
    let `stageSym` = initSceneStage()

  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind notin {nnkCall, nnkCommand} or st[0].kind != nnkIdent:
      error("Expected sceneStage directive (climate, sky, opticalLens, entropy, opticalPrint, anchor, channel, volume, caustic, overrideFinish, shot, rigidFoley, room, rigid, vessel, vfxBurst, layer, raw)", st)

    let verb = st[0].strVal
    case verb
    of "climate":
      if st.len notin 2..3:
        error("`climate` expects `<envClimateExpr> [, sky = <envFn>]`", st)
      var call = newCall(bindSym"withClimate", stageSym, st[1])
      if st.len == 3:
        if st[2].kind == nnkExprEqExpr and st[2][0].kind == nnkIdent and st[2][0].strVal == "sky":
          call.add st[2]
        elif st[2].kind != nnkExprEqExpr:
          call.add newTree(nnkExprEqExpr, ident"sky", st[2])
        else:
          error("Unknown `climate` argument (expected `sky = ...`)", st[2])
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "story":
      if st.len < 2:
        error("`story` expects `<Story expr> [, relight = true, fromLeft = false, change = 0.8]`", st)
      var call = newCall(bindSym"withStory", stageSym, st[1])
      for i in 2 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          case k
          of "relight": call.add newTree(nnkExprEqExpr, ident"relight", arg[1])
          of "fromLeft": call.add newTree(nnkExprEqExpr, ident"fromLeft", arg[1])
          of "change", "lightChange": call.add newTree(nnkExprEqExpr, ident"lightChange", newCall(bindSym"float", arg[1]))
          else: error("Unknown `story` option `" & k & "` (expected `relight`, `fromLeft`, `change`)", arg)
        else:
          error("`story` options after plan must be named `key = value`", arg)
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "sky":
      if st.len != 2:
        error("`sky` expects a single Environment callback", st)
      var call = newCall(bindSym"withSky", stageSym, st[1])
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "opticalLens":
      if st.len notin 2..3:
        error("`opticalLens` expects `<prescriptionExpr> [, sensorHeightMm = ...]`", st)
      var call = newCall(bindSym"withOpticalLens", stageSym, st[1])
      if st.len == 3:
        call.add st[2]
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "entropy":
      if st.len != 2:
        error("`entropy` expects a single radius in metres (e.g. `entropy 0.08`)", st)
      let rad = st[1]
      let stmt = quote do:
        discard withEntropy(`stageSym`, float32(`rad`))
      stmt.copyLineInfo(st)
      stmts.add stmt

    of "opticalPrint":
      if st.len != 2:
        error("`opticalPrint` expects a PrintStock expression", st)
      var call = newCall(bindSym"withOpticalPrint", stageSym, st[1])
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "anchor":
      if st.len notin 3..4:
        error("`anchor` expects `<name>, <mountExpr> [, keepOut = ...]`", st)
      var call = newCall(bindSym"withAnchor", stageSym, st[1], st[2])
      if st.len == 4:
        let arg = st[3]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          if k in ["keepOut", "keepOutRadius"]:
            call.add newTree(nnkExprEqExpr, ident"keepOutRadius", newCall(bindSym"float32", arg[1]))
          else:
            error("Unknown `anchor` option `" & k & "` (expected `keepOut`)", arg)
        else:
          call.add newTree(nnkExprEqExpr, ident"keepOutRadius", newCall(bindSym"float32", arg))
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "channel":
      if st.len != 3:
        error("`channel` expects `<name>, <proc(t: Tick): float32>`", st)
      var call = newCall(bindSym"withChannel", stageSym, st[1], st[2])
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "volume":
      if st.len != 2:
        error("`volume` expects a HeterogeneousVolume expression", st)
      var call = newCall(bindSym"addVolume", stageSym, st[1])
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "caustic":
      if st.len != 2:
        error("`caustic` expects a RefractiveCaster expression", st)
      var call = newCall(bindSym"addCaustic", stageSym, st[1])
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "overrideFinish":
      if st.len != 3:
        error("`overrideFinish` expects `<prefix>, <finishExpr>`", st)
      var call = newCall(bindSym"overrideFinish", stageSym, st[1], st[2])
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "shot":
      if st.len < 4:
        error("`shot` expects `<name>, at = <tick>, eye = <expr>, aim = <expr> [, mm = ..., stop = ..., focus = ...]`", st)
      let nameNode = st[1]
      var atNode: NimNode = quote do: Tick(0)
      var eyeNode: NimNode = nil
      var aimNode: NimNode = nil
      var mmNode: NimNode = newLit(35.0'f32)
      var stopNode: NimNode = newLit(4.0'f32)
      var focusNode: NimNode = newLit(0.0'f32)
      var gateNode: NimNode = newLit(18.0'f32)

      for i in 2 ..< st.len:
        let arg = st[i]
        if arg.kind != nnkExprEqExpr or arg[0].kind != nnkIdent:
          error("`shot` options after name must be named `key = value`", arg)
        let k = arg[0].strVal
        let v = arg[1]
        case k
        of "at", "startTick": atNode = v
        of "eye": eyeNode = v
        of "aim": aimNode = v
        of "mm": mmNode = newCall(bindSym"float32", v)
        of "stop": stopNode = newCall(bindSym"float32", v)
        of "focus", "focusDist": focusNode = newCall(bindSym"float32", v)
        of "gateMm", "gate": gateNode = newCall(bindSym"float32", v)
        else:
          error("Unknown `shot` option `" & k & "`", arg)

      if eyeNode == nil:
        error("`shot` requires `eye = ...`", st)
      if aimNode == nil:
        error("`shot` requires `aim = ...`", st)

      let shotStmt = quote do:
        discard addShot(
          `stageSym`, `nameNode`, `atNode`,
          toPointTrack(`eyeNode`), toPointTrack(`aimNode`),
          mm = `mmNode`, stop = `stopNode`,
          focusDist = `focusNode`, gateMm = `gateNode`
        )
      shotStmt.copyLineInfo(st)
      stmts.add shotStmt

    of "rigidFoley":
      if st.len < 2:
        error("`rigidFoley` expects `<takeExpr> [, material = ..., minImpulse = ..., debounceTicks = ...]`", st)
      var call = newCall(bindSym"addRigidFoley", stageSym, st[1])
      for i in 2 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          let v = arg[1]
          case k
          of "material":
            call.add newTree(nnkExprEqExpr, ident"material", v)
          of "minImpulse":
            call.add newTree(nnkExprEqExpr, ident"minImpulse", newCall(bindSym"float32", v))
          of "debounceTicks":
            call.add newTree(nnkExprEqExpr, ident"debounceTicks", newCall(bindSym"int64", v))
          else:
            error("Unknown `rigidFoley` option `" & k & "`", arg)
        else:
          error("`rigidFoley` options must be named `key = value`", arg)
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "room":
      if st.len < 2:
        error("`room` expects `<specExpr> [, site = ..., overrides = ..., sunShaft = ..., practicalLights = ...]`", st)
      var call = newCall(bindSym"addRoom", stageSym, st[1])
      for i in 2 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          let v = arg[1]
          case k
          of "site":
            call.add newTree(nnkExprEqExpr, ident"site", v)
          of "overrides":
            call.add newTree(nnkExprEqExpr, ident"overrides", v)
          of "sunShaft", "addSunShaft":
            call.add newTree(nnkExprEqExpr, ident"addSunShaft", v)
          of "practicalLights", "addPracticalLights":
            call.add newTree(nnkExprEqExpr, ident"addPracticalLights", v)
          else:
            error("Unknown `room` option `" & k & "`", arg)
        else:
          error("`room` options after spec must be named `key = value`", arg)
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "rigid":
      if st.len < 4:
        error("`rigid` expects `<plan>, <take>, <style> [, site = ..., overrides = ..., foleyMaterial = ..., minImpulse = ..., debounceTicks = ...]`", st)
      var call = newCall(bindSym"addRigid", stageSym, st[1], st[2], st[3])
      for i in 4 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          let v = arg[1]
          case k
          of "site":
            call.add newTree(nnkExprEqExpr, ident"site", v)
          of "overrides":
            call.add newTree(nnkExprEqExpr, ident"overrides", v)
          of "foleyMaterial", "material":
            call.add newTree(nnkExprEqExpr, ident"foleyMaterial", v)
          of "minImpulse":
            call.add newTree(nnkExprEqExpr, ident"minImpulse", newCall(bindSym"float32", v))
          of "debounceTicks":
            call.add newTree(nnkExprEqExpr, ident"debounceTicks", newCall(bindSym"int64", v))
          else:
            error("Unknown `rigid` option `" & k & "`", arg)
        else:
          error("`rigid` options after style must be named `key = value`", arg)
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "vessel":
      if st.len < 5:
        error("`vessel` expects `<spec>, <poseAt>, <bodyFinish>, <duration> [, handleFinish = ..., site = ..., mountName = ..., stepTicks = ..., splashEnergyThreshold = ...]`", st)
      var call = newCall(bindSym"addVessel", stageSym, st[1], st[2], st[3], st[4])
      for i in 5 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          let v = arg[1]
          case k
          of "handleFinish":
            call.add newTree(nnkExprEqExpr, ident"handleFinish", v)
          of "site":
            call.add newTree(nnkExprEqExpr, ident"site", v)
          of "mountName", "name":
            call.add newTree(nnkExprEqExpr, ident"mountName", v)
          of "stepTicks":
            call.add newTree(nnkExprEqExpr, ident"stepTicks", v)
          of "splashEnergyThreshold":
            call.add newTree(nnkExprEqExpr, ident"splashEnergyThreshold", newCall(bindSym"float32", v))
          else:
            error("Unknown `vessel` option `" & k & "`", arg)
        else:
          error("`vessel` options after duration must be named `key = value`", arg)
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "vfxBurst":
      if st.len < 3:
        error("`vfxBurst` expects `<triggerTick>, <origin> [, dustRadius = ..., dustDensity = ..., dustDuration = ..., foleyTag = ..., impulse = ...]`", st)
      var call = newCall(bindSym"addVfxBurst", stageSym, st[1], st[2])
      for i in 3 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          let v = arg[1]
          case k
          of "dustRadius", "radius":
            call.add newTree(nnkExprEqExpr, ident"dustRadius", newCall(bindSym"float32", v))
          of "dustDensity", "density":
            call.add newTree(nnkExprEqExpr, ident"dustDensity", newCall(bindSym"float32", v))
          of "dustDuration", "duration":
            call.add newTree(nnkExprEqExpr, ident"dustDuration", newCall(bindSym"float32", v))
          of "foleyTag", "tag":
            call.add newTree(nnkExprEqExpr, ident"foleyTag", v)
          of "impulse":
            call.add newTree(nnkExprEqExpr, ident"impulse", newCall(bindSym"float32", v))
          else:
            error("Unknown `vfxBurst` option `" & k & "`", arg)
        else:
          error("`vfxBurst` options after origin must be named `key = value`", arg)
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "layer":
      if st.len == 2 and st[1].kind == nnkStmtList:
        let exIdent = ident"ex"
        let ctxIdent = ident"ctx"
        let exType = bindSym"Exposure"
        let ctxType = bindSym"SceneContext"
        let layerBody = st[1]
        let layerStmt = quote do:
          discard addLayer(`stageSym`, proc(`exIdent`: var `exType`, `ctxIdent`: `ctxType`) =
            `layerBody`
          )
        layerStmt.copyLineInfo(st)
        stmts.add layerStmt
      elif st.len == 3 and st[2].kind == nnkStmtList:
        let exIdent = ident"ex"
        let ctxIdent = ident"ctx"
        let exType = bindSym"Exposure"
        let ctxType = bindSym"SceneContext"
        let layerBody = st[2]
        let layerStmt = quote do:
          discard addLayer(`stageSym`, proc(`exIdent`: var `exType`, `ctxIdent`: `ctxType`) =
            `layerBody`
          )
        layerStmt.copyLineInfo(st)
        stmts.add layerStmt
      else:
        error("Use `layer:` followed by an indented block with `ex` and `ctx` in scope", st)

    of "raw":
      if st.len != 2 or st[1].kind != nnkStmtList:
        error("Use `raw:` followed by an indented block with `stage` in scope", st)
      let stageIdent = ident"stage"
      let rawBody = st[1]
      let rawStmt = quote do:
        block:
          let `stageIdent` {.used.} = `stageSym`
          `rawBody`
      rawStmt.copyLineInfo(st)
      stmts.add rawStmt

    else:
      error("Unknown sceneStage directive `" & verb & "`", st)

  result = quote do:
    block:
      `stmts`
      `stageSym`
