## Comprehensive tests for `sculpt/compose` progressive-disclosure scene composer.
## Verifies:
## 1. Single `import sculpt/compose` exposes all domain compilers with ZERO symbol collisions.
## 2. Natural unit helpers (`sec`, `pt`, `vec`, `deg`), named `SceneLook` & `RigCladStyle` presets.
## 3. Compile-time macro diagnostics for malformed `composeScene` blocks.
## 4. Full Ironclad transformer wiring (`composeScene` + `transformer` + `vessel` + `fx:` + `cameras:`),
##    automated `scene.verify()` (< 0.5 mm hover, 0 clearance violations), and merged 48 kHz `compileAudio`.
## 5. Fracture destruction wiring (`addFracturedWall` + `fracture:` in `composeScene` + `compileAudio`).
## 6. Level 3 escape hatches (`layer:` mutating `Exposure`, `raw:` mutating `ComposedScene`/`SceneStage`).
## 7. Fast verified frame render (`renderFrame`) with finite non-zero pixels and exact shot cut tracking.
import std/[json, os, strutils, tempfiles]
import sculpt/compose
from ../../examples/ironclad/ironclad import
  ironcladRig, ironcladDuration, ironcladUpperBody,
  ironcladGrounding, ironcladShell, ironcladMorph

# 1. Single-import collision & availability test across ALL major Sculpt domains.
block testZeroSymbolCollisions:
  # Natural unit helpers
  doAssert int64(sec(1.5'f32)) == 72000'i64
  doAssert abs(pt(1, 2, 3).rawVec3[1] - 2'f32) < 1e-6'f32
  doAssert abs(vec(4, 5, 6)[2] - 6'f32) < 1e-6'f32
  doAssert abs(deg(180'f32) - float32(PI)) < 1e-5'f32

  # Spatial grammar + FaceDir (must NOT collide with fracture_vfx FacePosX..FaceNegZ!)
  const miniRig = rigidAssembly(sec(1.0'f32)):
    base "root", size = vec(0.5, 0.2, 0.5), center = vec(0, 0.1, 0), mass = 0.0
    hinged "root", "flap", facePosY, faceNegZ, size = vec(0.4, 0.06, 0.3), mass = 2.0, gap = 0.01
    drive "flap", sec(0.1'f32), sec(0.6'f32), target = 45.0, torque = 40.0
  doAssert miniRig.parts.len == 2
  doAssert shardFacePosX == 0 and ord(facePosX) == 0

  # Grounded rig DSL
  let gp = groundedRig:
    floorY = 0.0'f32
    sole "root", activeFrom = sec(0.0'f32), activeUntil = sec(1.0'f32)
  doAssert gp.supports.len == 1

  # Vehicle shell DSL
  let vs = vehicleShell("mini_shell", makeBox([0'f32, 0.1'f32, 0'f32], [0.5'f32, 0.2'f32, 0.5'f32])):
    zone("top_cap", makeBox([0'f32, 0.25'f32, 0'f32], [0.4'f32, 0.06'f32, 0.3'f32]),
         "flap", enamel(vec(0.7, 0.2, 0.1), metal = 0.2, roughness = 0.3))
  doAssert vs.zones.len == 1

  # Morph plan DSL
  let slideSpec = pinnedSlide(
    stroke = 0.10'f32, engagement = 0.01'f32, clearance = 0.005'f32,
    unlock = seconds(0.1'f32), clear = seconds(0.2'f32), depart = seconds(0.25'f32),
    arrive = seconds(0.7'f32), insert = seconds(0.8'f32), locked = seconds(0.9'f32))
  let mp = morphPlan("mini_morph", sec(1.0'f32)):
    slide("pin_top", "flap", slideSpec, axis = vec(0, 1, 0),
          actuatorTag = "act", seatTag = "seat", vfxTag = "puff")
  doAssert mp.tracks.len == 1

  # Architectural room DSL
  architecturalRoom testSalon:
    size = (6.4, 7.2, 4.2)
    ceiling = ckGroinVault
    vaultBays = 2
    chandelier = false
    floor = fkInlaidMarble
    tileSize = 0.60
    wall left: frenchArchWindows(count = 1, drapes = false, streetBackdrop = false)
    wall back: walnutBoiserie(mirror = false, sconces = false)
  let miniRoom = testSalonSpec()
  doAssert miniRoom.width == 6.4'f32

  # Prop affordance
  let mug = ceramicMugSpec(fillFraction = 0.78'f32, hot = true)
  doAssert mug.hasCavity and mug.hot

  # Direct scene / actor staging (compile-time verified)
  type
    TestActor = enum taLead
    TestProp = enum tpMug
    TestView = enum tvWide
  let role = StageRole(
    style: walkStyle(0.562, 0.21, 0.24, 0.057, scale = 1.0),
    build: TorsoBuild.compact,
    mark: stageMark(vec(0, 0, 0), deg(0))
  )
  let stagePlan = directScene(TestActor, TestProp, TestView):
    castAt taLead, role
    prop tpMug, mug
    resting tpMug, vec(0.0, 0.80, 0.45)
    cutTo tvWide
    pauseFor 0.4
  doAssert int64(stagePlan.stageDuration) > 0

  # Spatial assembly DSL
  var testArt: Sculpture
  spatialAssembly testArt, root(), makeBox([0'f32, 0.5'f32, 0'f32], [0.4'f32, 0.4'f32, 0.4'f32]):
    bevel = 0.006
    emit enamel(vec(0.4, 0.4, 0.4), metal = 0.5, roughness = 0.4)
  doAssert testArt.pieces.len == 1

  # Fracture wall builder
  var fracRig = rigidScene(sec(1.0'f32), hz = 240)
  var fSpec = defaultFractureSpec(center = [0'f32, 0.8'f32, 0'f32], size = [1.2'f32, 1.0'f32, 0.2'f32])
  fSpec.cols = 3; fSpec.rows = 2; fSpec.depthLayers = 1
  let shards = fracRig.addFracturedWall(fSpec, namePrefix = "w", pinPerimeter = true)
  doAssert shards.len == 6

# 2. Named SceneLook & RigCladStyle presets
block testPresets:
  let looks = [
    lookGoldenHourSalon(wsLeft),
    lookIndustrialYard(128'f32, 18'f32),
    lookNightPort(),
    lookDesertDusk(),
    lookOvercastStudio(),
  ]
  for lk in looks:
    doAssert lk.name.len > 0
    doAssert lk.sky != nil
    doAssert lk.climate.exposure > 0'f32

  let hi = styleHeavyIndustrial()
  doAssert hi.hullKind == hkLoftedArmor and hi.addHoses and hi.addLouvres
  let rr = styleRescueRed()
  doAssert rr.hullKind == hkTaperedCap and rr.addHoses
  let gs = styleGildedSalon()
  doAssert gs.hullKind == hkBeveledBox and gs.addFasteners

# 3. Compile-time macro diagnostics
static:
  doAssert not compiles(block:
    discard composeScene("empty"):
      discard
  )
  doAssert not compiles(block:
    discard composeScene("bad_directive"):
      notADirective 42
  )
  doAssert not compiles(block:
    discard composeScene("missing_aim"):
      cameras:
        cut "c0", at = sec(0.0), eye = (1, 1, 1)
  )
  doAssert not compiles(block:
    discard composeScene("bad_cut_option"):
      cameras:
        cut "c0", at = sec(0.0), eye = (1, 1, 1), aim = (0, 0, 0), aperture = 2.8
  )

# 4. Full Transformer + Vessel + Escape Hatches + Verify + Merged Audio + Render
block testComposedTransformerAndEscapeHatches:
  let tmpDir = createTempDir("sculpt_compose_test_", "")
  defer: removeDir(tmpDir)

  let rigTake = bakeRig(ironcladRig, tmpDir, "ironclad")
  let mug = ceramicMugSpec(fillFraction = 0.80'f32, hot = true)
  let mugPose = proc(t: Tick): Pose =
    let s = float32(int64(t)) / 48000'f32
    moveBy(1.4'f32 + 0.08'f32 * sin(s * 7.0'f32), 0.76'f32, 3.2'f32) * roll(radians(0.14'f32 * sin(s * 7.0'f32)))

  var layerHitCount = 0
  var rawVisited = false
  let customRed = enamel(vec(0.92, 0.10, 0.12), metal = 0.75, roughness = 0.22)
  let markerMesh = beveledBoxMesh(makeBox([0'f32, 0.15'f32, 0'f32], [0.2'f32, 0.3'f32, 0.2'f32], "marker"), 0.005'f32)

  let sc = composeScene("verify_ironclad"):
    look lookIndustrialYard(sunAzimuthDeg = 128'f32, sunElevDeg = 22'f32)
    set:
      yard size = 28.0, centerZ = -1.0
      anchor "marker_spot", root().child("marker_spot", moveBy(-2.0, 0.0, 2.0)), keepOut = 0.4
    hero:
      transformer ironcladRig, rigTake, ironcladGrounding(), ironcladShell(),
                  ironcladMorph(), styleHeavyIndustrial(),
                  upperBodyParts = ironcladUpperBody
      vessel mug, mugPose, parisianCreamPorcelain(), ironcladDuration, mountName = "mug"
    fx:
      entropy 0.06
      opticalPrint printStock(streak = 0.12'f32, span = 0.04'f32, contrast = 1.02'f32)
      burst sec(1.0), (0.0, 0.2, 0.0), dustRadius = 0.45, dustDensity = 0.4, foleyTag = "extra_puff", impulse = 0.9
    cameras:
      cut "wide",  at = sec(0.0), eye = (3.4, 1.4, 5.4), aim = (0.0, 1.4, 0.0), mm = 28, fstop = 5.6
      cut "close", at = sec(2.5), eye = (2.6, 1.5, 4.4), aim = (0.0, 1.6, 0.0), mm = 35, fstop = 4.0
    overrideFinish "marker_spot/post", customRed
    layer:
      inc layerHitCount
      ex.art.put(ctx.anchor("marker_spot"), "post", markerMesh, enamel(vec(0.2, 0.2, 0.2)))
    raw:
      rawVisited = true
      doAssert scene.name == "verify_ironclad"
      doAssert stage.shots.len == 2
      discard stage.withChannel("pulse", proc(t: Tick): float32 = float32(int64(t)) / 48000'f32)

  doAssert rawVisited
  doAssert sc.stage.channels.len == 1 and sc.stage.channels[0].name == "pulse"
  doAssert sc.transformers.len == 1

  # Automated grounding (< 0.5 mm hover) & clearance audit
  let ver = sc.verify(sampleFrames = [0, 24, 48, 72, 96])
  doAssert ver.ok, ver.summary
  doAssert ver.checkedTransformers == 1 and ver.checkedFrames == 5
  doAssert ver.maxHoverErrorM < 0.0005'f32
  doAssert ver.groundingIssues.len == 0 and ver.clearanceIssues.len == 0

  # Verify Level 3 layer + overrideFinish mutation on compiled Exposure
  let ed = sc.stage.compileEdit()
  let ex0 = compositionAt(ed, sec(0.0))(sec(0.0))
  doAssert layerHitCount >= 1
  var foundMarker = false
  for p in ex0.art.pieces:
    if string(p.id) == "/marker_spot/post":
      foundMarker = true
      doAssert abs(p.finish.base[0] - 0.92'f32) < 1e-4'f32
  doAssert foundMarker, "Expected layer: + overrideFinish piece `/marker_spot/post`"

  # Merged 48 kHz audio: must combine vfx bursts + grounding impacts + morph impacts + morph controls + vessel slosh!
  let audio = sc.compileAudio(ironcladDuration)
  let sheet = audio.cueSheet()
  let stats = audio.audioSummary()
  doAssert stats.samples == int64(ironcladDuration)
  doAssert stats.impacts >= 10, "Expected merged impacts from grounding, morph seats, bursts, and slosh"
  doAssert stats.controlTracks >= 2, "Expected merged morph actuator + slosh control tracks"
  var hasGround = false
  var hasMorph = false
  var hasBurst = false
  for h in sheet["impacts"]:
    let id = h["id"].getStr
    if id.startsWith("ground."): hasGround = true
    if id.startsWith("morph."): hasMorph = true
    if id == "vfx.extra_puff": hasBurst = true
  doAssert hasGround and hasMorph and hasBurst

  # Fast verified frame render (128x80, 1 spp) checking finite non-zero pixels & cut switching
  let fastTake = take(width = 128, samples = 1, workers = 4, height = 80)
  let rf = sc.renderFrame(72, fastTake, outPrefix = tmpDir / "proof")
  doAssert fileExists(tmpDir / "proof.ppm")
  doAssert rf.cameraCue == "close"
  doAssert rf.image.width == 128 and rf.image.height == 80
  var brightCount = 0
  for px in rf.image.rgba:
    doAssert isFinite(px[0]) and isFinite(px[1]) and isFinite(px[2])
    if px[0] + px[1] + px[2] > 0.05'f32:
      inc brightCount
  doAssert brightCount > 1000, "Rendered frame should have non-zero lit pixels"

# 5. Fracture destruction wiring in `composeScene`
block testFractureIntegration:
  let tmpDir = createTempDir("sculpt_compose_frac_", "")
  defer: removeDir(tmpDir)

  var fracRig = rigidScene(sec(1.5'f32), hz = 240)
  var fSpec = defaultFractureSpec(center = [0'f32, 0.9'f32, 0'f32], size = [1.4'f32, 1.2'f32, 0.24'f32])
  fSpec.cols = 3; fSpec.rows = 3; fSpec.depthLayers = 1
  fSpec.impactPoint = [0'f32, 0.9'f32, 0.12'f32]
  let shards = fracRig.addFracturedWall(fSpec, namePrefix = "brick", pinPerimeter = true)
  fracRig.rigidBall("ram", vec(0, 0.9, 0.85), radius = 0.28'f32, mass = 120'f32, velocity = vec(0, 0, -6.5))
  let fracTake = bakeRig(fracRig, tmpDir, "frac")

  let fScene = composeScene("wall_breach"):
    look lookOvercastStudio()
    set:
      floor size = 16.0
    hero:
      fracture shards, fracTake, defaultFractureStyle(), foleyMaterial = "stone_debris"
    cameras:
      cut "front", at = sec(0.0), eye = (1.6, 1.1, 2.8), aim = (0.0, 0.9, 0.0), mm = 35, fstop = 4.0

  doAssert fScene.fractures.len == 1
  let fAudio = fScene.compileAudio(sec(1.5'f32))
  let fSheet = fAudio.cueSheet()
  var foundDebris = false
  for h in fSheet["impacts"]:
    if h["id"].getStr == "stone_debris":
      foundDebris = true
      break
  doAssert foundDebris, "Expected fracture stone_debris impacts in compileAudio"

# 6. GPU delivery pipeline isolation (CPU headless vs `-d:sculptDevelopment -d:animWithGl`)
when defined(sculptDevelopment) and defined(animWithGl):
  block testGpuDeliveryApi:
    let gpuScene = composeScene("gpu_api_check"):
      look lookIndustrialYard()
      set:
        yard size = 16.0
      cameras:
        cut "main", at = sec(0.0), eye = (2.5, 1.4, 4.0), aim = (0.0, 0.8, 0.0), mm = 35, fstop = 4.0
    static:
      doAssert declared(finalRender)
      doAssert declared(nativeDelivery)
      doAssert declared(renderGpuSurvey)
      doAssert declared(renderGpuFinal)
      doAssert declared(GpuMaterialBinding)
      doAssert declared(renderGpuStills)
      doAssert declared(renderGpuMovie)
    let preset = take(960, 8, 12, height = 540).finalRender
    doAssert preset.settings.width == 1920 and preset.settings.height == 1080
    let nativePreset = preset.nativeDelivery(4)
    doAssert nativePreset.settings.samples == 4
    var emptyBindings: seq[GpuMaterialBinding] = @[]
    doAssert compiles(gpuScene.renderGpuStills("/tmp/unused", [0, 24]))
    doAssert compiles(gpuScene.renderGpuStills(
      "/tmp/unused", [0, 24], device = "7900 XTX", width = 640, height = 360,
      samples = 4, workers = 8, extraMaterialGlsl = "", shaderBindings = emptyBindings))
    doAssert compiles(gpuScene.renderGpuMovie("/tmp/unused", 0, 24))
    doAssert compiles(gpuScene.renderGpuMovie(
      "/tmp/unused", 0, 24, device = "7900 XTX", width = 640, height = 360,
      samples = 4, workers = 8, slices = 1, shutterDeg = 180'f32,
      hip = true, resident = true, pipeline = true, overlap = false, resume = false,
      extraMaterialGlsl = "", shaderBindings = emptyBindings))
    var caughtNil = false
    try:
      var nilScene: ComposedScene = nil
      discard nilScene.renderGpuStills("/tmp/unused", [0])
    except ValueError:
      caughtNil = true
    doAssert caughtNil
    var caughtEmpty = false
    try:
      var noFrames: seq[int] = @[]
      discard gpuScene.renderGpuStills("/tmp/unused", noFrames)
    except ValueError:
      caughtEmpty = true
    doAssert caughtEmpty
else:
  static:
    doAssert not declared(renderGpuStills)
    doAssert not declared(renderGpuMovie)
    doAssert not declared(GpuMaterialBinding)

echo "PASS sculpt/compose"
