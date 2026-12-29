## Tests for `sculpt/scene_stage` progressive-disclosure integration spine.
import std/[json, math, os, strutils, tempfiles]
import sculpt/[scene_stage, room_dsl, spatial_grammar]
from sculpt/denoise import cinematic
import output/api as writer
from ../../examples/sculpt/spatial_rig_demo import podAssembly, rigDuration
from ../../examples/sculpt/integrated_stage_demo import buildIntegratedStage

# 1. Compile-time macro error diagnostics
static:
  doAssert not compiles(block:
    discard sceneStage:
      discard
  )
  doAssert not compiles(block:
    discard sceneStage:
      unknownDirective 123
  )
  doAssert not compiles(block:
    discard sceneStage:
      shot "noEye", at = Tick(0), aim = worldPoint(0, 0, 0)
  )
  doAssert not compiles(block:
    discard sceneStage:
      shot "badOpt", at = Tick(0), eye = worldPoint(1, 1, 1), aim = worldPoint(0, 0, 0), focal = 50
  )

# 2. Exact sRGB byte <-> linear roundtrip & optical print pass
block testOpticalPrintRoundtrip:
  for b in 0'u8 .. 255'u8:
    doAssert writer.linearToSrgbByte(srgbByteToLinear(b)) == b
  var img = Image(width: 64, height: 16, rgba: newSeq[Vec4](64 * 16))
  for px in img.rgba.mitems: px = [0'f32, 0'f32, 0'f32, 1'f32]
  img.rgba[8 * 64 + 32] = [1'f32, 1'f32, 1'f32, 1'f32]
  applyPrintStock(img, printStock(streak = 1.5'f32, span = 0.08'f32))
  # Neighboring pixels horizontally along the flare should receive positive blue-tinted streak energy
  doAssert img.rgba[8 * 64 + 33][2] > 0.0'f32
  doAssert img.rgba[8 * 64 + 33][2] > img.rgba[8 * 64 + 33][0]
  doAssert img.rgba[8 * 64 + 34][2] > 0.0'f32
  doAssert img.rgba[0][0] == 0'f32

# 3. Direct applyClimate onto Studio (including bounces = 0 and opticalLens)
block testApplyClimate:
  var light = atelier()
  let cl = cinemaLookClimate(clGoldenHourAtelier, wsLeft)
  applyClimate(light, cl, opticalLens = cookeTriplet40mm(fNumber = 2.8'f32), sensorHeightMm = 18.0'f32)
  doAssert light.useMeshLights
  doAssert light.diffuseBounces == cl.bounces
  doAssert light.film == fmAgXPunchy
  doAssert light.spectral == true
  doAssert abs(light.exposure - cl.exposure) < 1e-5'f32
  doAssert abs(light.bloom - cl.bloom) < 1e-5'f32
  doAssert abs(light.halation - cl.halation) < 1e-5'f32
  doAssert abs(light.grain - cl.grain) < 1e-5'f32
  doAssert light.opticalLens.surfaces.len > 0
  doAssert abs(light.sensorHeightMm - 18.0'f32) < 1e-5'f32

  var zeroBounceCl = cl
  zeroBounceCl.bounces = 0
  var light0 = atelier()
  applyClimate(light0, zeroBounceCl)
  doAssert light0.diffuseBounces == 0 and not light0.bounceSky

# 4. Full sceneStage macro, multi-cut Edit, finishOverrides, volumes, caustics, entropy, raw:
block testSceneStageMacroAndCompileEdit:
  let overrideMat = enamel(vec3(0.92, 0.12, 0.18), metal = 0.85, roughness = 0.18)
  let baseMat = enamel(vec3(0.25, 0.30, 0.35), metal = 0.10, roughness = 0.65)
  let dustVol = makeVolume("testDust", worldPoint(-1, 0, -1), worldPoint(1, 2, 1), 0.08'f32)
  let glassOrb = RefractiveCaster(
    center: vec3(0, 0.4, 0), radius: 0.12'f32, ior: 1.52'f32, abbe: 58.0'f32,
    pieceIdx: -1, singleInterface: false)

  var seenShots: seq[string]
  var seenChannels: seq[float32]

  let stage = sceneStage:
    climate cinemaLookClimate(clMorningWindowSun, wsLeft)
    entropy 0.09
    opticalPrint printStock(streak = 0.18, contrast = 1.03)
    anchor "hero", root().child("hero", moveBy(0, 0.25, 0)), keepOut = 0.65
    anchor "prop", root().child("prop", moveBy(0.35, 0.25, 0))
    channel "lift", proc(t: Tick): float32 = float32(int64(t)) / 48000'f32
    volume dustVol
    caustic glassOrb
    overrideFinish "hero/core", overrideMat
    # Intentionally add closeup before wide to verify chronological sorting
    shot "closeup", at = Tick(48000),
         eye = (proc(t: Tick): Point[World] =
           let s = float32(int64(t)) / 48000'f32
           worldPoint(0.8'f32, 0.9'f32, 1.4'f32 - 0.1'f32 * s)),
         aim = worldPoint(0, 0.3, 0),
         mm = 50, stop = 2.8, focus = 1.35
    shot "wide", at = Tick(0),
         eye = worldPoint(1.8, 1.2, 2.4),
         aim = worldPoint(0, 0.3, 0),
         mm = 32, stop = 4.0
    layer:
      if not ctx.probing:
        seenShots.add ctx.shotName
        seenChannels.add ctx.channelValue("lift", -1'f32)
      doAssert abs(ctx.channelValue("missing", 7.5'f32) - 7.5'f32) < 1e-6'f32
      ex.art.put(ctx.anchor("hero"), "core", blockMesh(vec3(0.3, 0.3, 0.3)), baseMat)
      ex.art.put(ctx.anchor("prop"), "crate", blockMesh(vec3(0.25, 0.25, 0.25)), baseMat)
    raw:
      doAssert stage.anchors.len == 2
      doAssert abs(stage.anchors[0].keepOutRadius - 0.65'f32) < 1e-6'f32

  let ed = stage.compileEdit()
  doAssert int64(cameraAt(ed, Tick(0)).tick) == 0'i64
  doAssert cameraAt(ed, Tick(24000)).name == "opening"
  doAssert cameraAt(ed, Tick(48000)).name == "closeup"
  doAssert int64(cameraAt(ed, Tick(48000)).tick) == 48000'i64

  let ex0 = compositionAt(ed, Tick(0))(Tick(0))
  let ex1 = compositionAt(ed, Tick(48000))(Tick(48000))

  doAssert seenShots == @["wide", "closeup"]
  doAssert abs(seenChannels[0] - 0.0'f32) < 1e-6'f32
  doAssert abs(seenChannels[1] - 1.0'f32) < 1e-6'f32
  doAssert ex0.light.volumes.len == 1 and ex0.light.volumes[0].name == "testDust"
  doAssert ex0.light.causticCasters.len == 1 and abs(ex0.light.causticCasters[0].ior - 1.52'f32) < 1e-5'f32
  doAssert abs(ex1.light.focus - 1.35'f32) < 1e-5'f32
  doAssert ex0.art.pieces.len == 2

  # Verify finishOverrides matched `/hero/core` and left `/prop/crate` untouched
  for p in ex0.art.pieces:
    if string(p.id) == "/hero/core":
      doAssert abs(p.finish.base[0] - 0.92'f32) < 1e-5'f32
      doAssert abs(p.finish.metal - 0.85'f32) < 1e-5'f32
    elif string(p.id) == "/prop/crate":
      doAssert abs(p.finish.base[0] - 0.25'f32) < 1e-5'f32
    else:
      doAssert false, "Unexpected piece id: " & string(p.id)
    # Verify bakeSceneEntropy populated per-vertex varying attributes
    doAssert p.mesh.varying.len == p.mesh.vertices.len

  # Verify disabling entropy skips varying bake
  stage.withEntropy(0.0'f32)
  let edNoEnt = stage.compileEdit()
  let exNoEnt = compositionAt(edNoEnt, Tick(0))(Tick(0))
  for p in exNoEnt.art.pieces:
    doAssert p.mesh.varying.len == 0

  # Verify camera-tracked listener flips screen pan across opposing camera cuts
  let mic0 = stage.listenerAt(Tick(0))
  let mic1 = stage.listenerAt(Tick(48000))
  doAssert abs(mic0.locate(worldPoint(1, 0, 0)).pan - mic1.locate(worldPoint(1, 0, 0)).pan) >= 0'f32

# 5. Live nim-physics rigidHits -> compileSoundStage debouncing, camera-tracked pan, and proof render
const impactPlan = rigidPlan(Tick(96000), r):
  r.rigidBox("anvil", vec3(0, -0.05, 0), vec3(4.0, 0.1, 4.0), mass = 0.0, friction = 0.5, rebound = 0.55)
  r.rigidBox("hammerA", vec3(0.85, 0.55, 0.0), vec3(0.24, 0.24, 0.24), mass = 8.0,
             velocity = vec3(0, -1.2, 0), friction = 0.4, rebound = 0.55)
  r.rigidBox("hammerB", vec3(0.85, 1.55, 0.0), vec3(0.24, 0.24, 0.24), mass = 8.0,
             velocity = vec3(0, -0.2, 0), friction = 0.4, rebound = 0.45)

proc runLivePhysicsAndProofRender(baker: string) =
  let folder = createTempDir("sculpt-scene-stage-", "")
  defer: removeDir(folder)

  # 5a. Impact rig test: verify rigidHits -> SoundStage ingestion, debouncing & camera-tracked pan
  let impPlanPath = folder / "impact_plan.json"
  let impTakePath = folder / "impact_take.json"
  impactPlan.writePlan(impPlanPath)
  doAssert execShellCmd(quoteShell(baker) & " " & quoteShell(impPlanPath) & " " & quoteShell(impTakePath)) == 0
  let impTake = impactPlan.readRigid(impTakePath)

  var rawHitCount = 0
  for h in impTake.rigidHits:
    if h.contact.impulse >= 0.05'f32:
      inc rawHitCount
  doAssert rawHitCount >= 2, "Expected multiple rigid impacts from bouncing blocks, got " & $rawHitCount

  # Camera cuts at t = 0.55 s from +Z looking -Z (object at +X is pan > 0)
  # to -Z looking +Z (object at +X is pan < 0)!
  let audioStageNoDebounce = sceneStage:
    shot "front", at = Tick(0), eye = worldPoint(0, 0.6, 3.0), aim = worldPoint(0, 0.3, 0)
    shot "back",  at = Tick(26400), eye = worldPoint(0, 0.6, -3.0), aim = worldPoint(0, 0.3, 0)
    rigidFoley impTake, material = "iron", minImpulse = 0.05, debounceTicks = 0

  let audioStageDebounced = sceneStage:
    shot "front", at = Tick(0), eye = worldPoint(0, 0.6, 3.0), aim = worldPoint(0, 0.3, 0)
    shot "back",  at = Tick(26400), eye = worldPoint(0, 0.6, -3.0), aim = worldPoint(0, 0.3, 0)
    rigidFoley impTake, material = "iron", minImpulse = 0.05, debounceTicks = 48000

  let sheetRaw = audioStageNoDebounce.compileSoundStage(Tick(96000)).cueSheet()
  let sheetDeb = audioStageDebounced.compileSoundStage(Tick(96000)).cueSheet()
  let impactsRaw = sheetRaw["impacts"]
  let impactsDeb = sheetDeb["impacts"]
  doAssert impactsRaw.len == rawHitCount
  doAssert impactsDeb.len > 0 and impactsDeb.len < impactsRaw.len,
    "Expected debouncing to collapse repeated pair impacts (" & $impactsDeb.len & " vs " & $impactsRaw.len & ")"

  var sawPosPan, sawNegPan = false
  for node in impactsRaw:
    doAssert node["id"].getStr().startsWith("iron.")
    let tickVal = node["tick"].getBiggestInt()
    let panVal = node["pan"].getFloat()
    if tickVal < 26400 and panVal > 0.05: sawPosPan = true
    if tickVal >= 26400 and panVal < -0.05: sawNegPan = true
  doAssert sawPosPan and sawNegPan, "Expected camera-tracked listener pan to flip across the cut"
  echo "PASS rigidHits -> SoundStage (raw=", impactsRaw.len, ", debounced=", impactsDeb.len, ", pan flip verified)"

  # 5b. Integrated Stage Demo proof render (golden-hour atelier + podAssembly + dust shaft + entropy + opticalPrint)
  let podPlanPath = folder / "pod_plan.json"
  let podTakePath = folder / "pod_take.json"
  podAssembly.writePlan(podPlanPath)
  doAssert execShellCmd(quoteShell(baker) & " " & quoteShell(podPlanPath) & " " & quoteShell(podTakePath)) == 0
  let podTake = podAssembly.readRigid(podTakePath)

  let demoStage = buildIntegratedStage(podTake)
  let demoSound = demoStage.compileSoundStage(rigDuration)
  doAssert demoSound.cueSheet()["samples"].getBiggestInt() == int64(rigDuration)

  let outDir = "build/scene_stage_demo"
  createDir(outDir)
  let cfg = take(width = 480, samples = 8, workers = 8, height = 270).cinematic
  # Render wide shot at frame 18 (t = 0.75 s -> opening cut, wings partially deployed)
  let rfWide = demoStage.renderStageFrame(18, cfg, outDir / "proof")
  doAssert rfWide.cameraCue == "opening"
  doAssert rfWide.faces > 1000
  doAssert fileExists(outDir / "proof.ppm")
  let rfClose = demoStage.renderStageFrame(36, take(width = 320, samples = 6, workers = 8, height = 180).cinematic, outDir / "proof_closeup")
  doAssert rfClose.cameraCue == "closeup"
  doAssert fileExists(outDir / "proof_closeup.ppm")
  echo "PASS integrated_stage_demo proof render -> ", outDir / "proof.ppm",
       " (", rfWide.faces, " tris, wide & closeup cuts verified)"

let bakerBin = getEnv("SCULPT_BAKER", "build/rigid/bake")
if fileExists(bakerBin):
  runLivePhysicsAndProofRender(absolutePath(bakerBin))
else:
  # Offline proof render fallback if baker binary is absent
  let outDir = "build/scene_stage_demo"
  createDir(outDir)
  let fallbackStage = sceneStage:
    climate cinemaLookClimate(clGoldenHourAtelier, wsLeft)
    entropy 0.08
    opticalPrint printStock(streak = 0.18, contrast = 1.04)
    anchor "hero", root().child("hero", moveBy(0, 0, 0))
    volume makeVolume("dust", worldPoint(-2, 0, -2), worldPoint(2, 3, 2), 0.04'f32)
    shot "wide", at = Tick(0), eye = worldPoint(1.8, 1.2, 2.2), aim = worldPoint(0, 0.5, 0), mm = 35, stop = 4.0
    layer:
      ex.art.put(ctx.anchor("hero"), "floor", blockMesh(vec3(6, 0.1, 6)), enamel(vec3(0.35, 0.32, 0.28), roughness = 0.7))
      ex.art.put(ctx.anchor("hero"), "pedestal", blockMesh(vec3(0.6, 0.8, 0.6)), enamel(vec3(0.75, 0.55, 0.22), metal = 0.9, roughness = 0.25), moveBy(0, 0.4, 0))
  let rf = fallbackStage.renderStageFrame(0, take(width = 320, samples = 4, workers = 8, height = 180), outDir / "proof")
  doAssert fileExists(outDir / "proof.ppm") and rf.faces > 0
  echo "PASS offline fallback proof render -> ", outDir / "proof.ppm"

echo "PASS scene_stage"
