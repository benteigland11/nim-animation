## Unified Scene Composer Tests (`sculpt/compose`):
## 1. One-line human presets (`defaultActor`, `ActorOutfitKind`, `ActorBuildKind`).
## 2. Single-import (`import sculpt/compose`) scene combining `set: room`, `hero: vessel "mug"`,
##    `actors:` (`actor` + `walk` + `grab` + `lookAt` + `say`), `cameras: cut`, merged 48 kHz
##    `compileAudio` (footsteps + grip + live 3D slosh foley), and pure-Nim `savePng` render.
## 3. Outdoor `WorldEnvironment` mounting (`set: world`) + backticked `` `cast`: `` alias +
##    cut boundary preservation + actor grounding on sloped terrain + ambient audio.
## 4. Procedural API (`addActor`, `addWalk`, `addGrab`, `addLookAt`, `addDialogue`, `addWorldLayer`).
import std/[json, os, strutils, tempfiles]
import sculpt/compose

# ---------------------------------------------------------------------------
# 1. One-Line Human Actor Presets
# ---------------------------------------------------------------------------
block testHumanPresets:
  for outfit in ActorOutfitKind:
    let o = defaultOutfit(outfit)
    doAssert o.trouserFinish.roughness > 0'f32
  for b in ActorBuildKind:
    let (tb, st) = defaultActorStyle(b)
    doAssert tb != TorsoBuild.byCut
    doAssert st.stageScale > 0'f32

  let maya = defaultActor("maya", outfit = ofBarista, build = abAverage, skinTone = 0.45'f32)
  doAssert maya.name == "maya"
  doAssert maya.outfitKind == ofBarista
  doAssert maya.buildKind == abAverage
  doAssert maya.face != nil
  doAssert maya.style.stageScale > 0'f32

  let deepSkin = defaultSkinAlbedo(0.05'f32)
  let fairSkin = defaultSkinAlbedo(0.95'f32)
  doAssert fairSkin[0] > deepSkin[0] * 2.0'f32

  let role = maya.stageRole(vec(0.2, 0.5, 0.4), facing = 0.25'f32)
  doAssert abs(role.mark.floor[1] - 0.5'f32) < 1e-6'f32
  echo "PASS one-line human presets (5 outfits x 3 builds + defaultActor)"

# ---------------------------------------------------------------------------
# 2. Unified Single-Import Cafe Scene: room + vessel + actors + cameras + audio + pure-Nim PNG
# ---------------------------------------------------------------------------
architecturalRoom unifiedCafe:
  size = (5.8, 6.2, 3.6)
  ceiling = ckCoffered
  chandelier = false
  floor = fkInlaidMarble
  tileSize = 0.60
  wall left:  frenchArchWindows(count = 1, drapes = false, streetBackdrop = false)
  wall back:  walnutBoiserie(mirror = false, sconces = true)
  wall right: enclosedPlaster()
  wall rear:  enclosedPlaster()

block testUnifiedCafeScene:
  let tmpDir = createTempDir("sculpt_compose_unified_", "")
  defer: removeDir(tmpDir)

  let sc = composeScene("cafe_unified"):
    look lookGoldenHourSalon(wsLeft)
    set:
      room unifiedCafeSpec(), sunShaft = false, practicalLights = true
    hero:
      vessel "mug", at = (0.8, 0.78, 0.0)
    actors:
      actor "maya", at = (0.0, 0.0, 1.2), facing = (0.0, 0.0, 0.0), outfit = ofBarista
      walk "maya", to = (0.8, 0.0, 0.4), fromSec = 0.0, toSec = 1.6
      grab "maya", prop = "mug", atSec = 1.6
      lookAt "maya", "mug"
      say "maya", "Fresh pour.", atSec = 0.3, duration = 1.2
    cameras:
      cut "wide",  at = secs(0.0), eye = (2.3, 1.45, 2.4), aim = (0.4, 1.0, 0.4), mm = 35, fstop = 4.0
      cut "close", at = secs(2.4), eye = (1.5, 1.25, 1.0), aim = (0.8, 0.98, 0.05), mm = 50, fstop = 2.8

  # Verify camera cut preservation on compiled effects.Edit
  let ed = sc.compileEdit()
  doAssert cameraAt(ed, secs(0.0)).name == "opening"
  doAssert int64(cameraAt(ed, secs(0.0)).tick) == 0'i64
  doAssert cameraAt(ed, secs(2.4)).name == "close"
  doAssert int64(cameraAt(ed, secs(2.4)).tick) == int64(secs(2.4))

  # Verify speaking beat drives live lip/speech articulation on the shared scene clock
  var maxVoice = 0'f32
  for ms in countup(350, 1450, 50):
    let sp = sc.actorPoseAt("maya", secs(float32(ms) * 0.001'f32))
    maxVoice = max(maxVoice, sp.performance.speech.voice)
  doAssert maxVoice > 0.05'f32, "Expected active dialogue voice articulation, got " & $maxVoice

  # Verify mug moves with Maya's hand after grab and generates physical 3D slosh
  let restPos = sc.vesselPoseAt("mug", secs(0.1)).translationPart
  let carriedPos = sc.vesselPoseAt("mug", secs(4.0)).translationPart
  doAssert length(carriedPos - restPos) > 0.05'f32,
    "Expected grabbed mug to lift/move with actor hand (rest=" & $restPos & ", carried=" & $carriedPos & ")"

  var maxSlope = 0'f32
  var maxEnergy = 0'f32
  for ms in countup(1600, 4400, 40):
    let sl = sc.vesselSloshAt("mug", secs(float32(ms) * 0.001'f32))
    maxSlope = max(maxSlope, hypot(sl.slopeX, sl.slopeZ))
    maxEnergy = max(maxEnergy, sl.waveEnergy)
  doAssert maxSlope > 0.02'f32, "Expected live 3D slosh tilt during lift/carry, got " & $maxSlope
  doAssert maxEnergy > 0.0001'f32, "Expected live 3D slosh wave energy, got " & $maxEnergy

  # Verify merged 48 kHz SoundStage contains footsteps, grip impact, and continuous slosh foley
  let audio = sc.compileAudio(secs(4.5))
  let sheet = audio.cueSheet()
  var soleCount = 0
  var gripCount = 0
  for h in sheet["impacts"]:
    let id = h["id"].getStr
    if id.startsWith("sole."): inc soleCount
    if id == "grip.mug": inc gripCount
  doAssert soleCount > 0, "Expected actor footstep impacts in compileAudio"
  doAssert gripCount > 0, "Expected grip.mug impact in compileAudio"
  doAssert sheet["controls"].hasKey("slosh.coffee"), "Expected slosh.coffee control track in compileAudio"
  doAssert sheet["controls"]["slosh.coffee"].len > 20, "Expected > 20 slosh.coffee samples"

  # Fast low-res CPU render with native pure-Nim `savePng` (zero ffmpeg subprocess)
  let fastTake = take(width = 80, height = 50, samples = 1, workers = 4)
  let outPrefix = tmpDir / "cafe_still"
  let rf = sc.renderFrame(0, fastTake, outPrefix = outPrefix, exportPng = true)
  doAssert rf.cameraCue == "opening"
  doAssert rf.image.width == 80 and rf.image.height == 50
  doAssert fileExists(outPrefix & ".ppm")
  doAssert fileExists(outPrefix & ".png")

  let pngBytes = readFile(outPrefix & ".png")
  doAssert pngBytes.len > 64, "Expected non-trivial PNG output"
  doAssert pngBytes[0..7] == "\x89PNG\r\n\x1a\n", "Invalid PNG magic header"

  var litPixels = 0
  for px in rf.image.rgba:
    doAssert isFinite(px[0]) and isFinite(px[1]) and isFinite(px[2])
    if px[0] + px[1] + px[2] > 0.04'f32:
      inc litPixels
  doAssert litPixels > 200, "Expected non-zero lit pixels in rendered cafe frame"
  echo "PASS unified cafe scene (sole=", soleCount, ", grip=", gripCount,
       ", maxSloshSlope=", formatFloat(maxSlope, ffDecimal, 3), ", png=", pngBytes.len, " bytes)"

# ---------------------------------------------------------------------------
# 3. Outdoor `WorldEnvironment` Mounting + Sloped Terrain Grounding + `` `cast`: `` Alias
# ---------------------------------------------------------------------------
environment slopedRidge:
  climate:
    sunDir = sunFromAngles(35.0'f32, 26.0'f32)
    sunColor = vec3(11.0, 8.6, 5.8)
    skyHorizon = vec3(0.72, 0.62, 0.50)
    skyZenith = vec3(0.18, 0.30, 0.52)
    wind = vec3(1.8, 0.0, 0.4)
    exposure = 1.05
    bounces = 2
  ground(x, z):
    1.20'f32 + 0.18'f32 * x - 0.10'f32 * z
  atmosphere:
    bounds = (worldPoint(-6, 0, -6), worldPoint(6, 5, 6))
    extinction = 0.015
    ambient = vec3(0.01, 0.012, 0.016)
    resolution = [16, 12, 16]
    step = 0.25
    albedo = 0.85
  lights:
    point "beacon":
      at = worldPoint(0.0, 2.8, -0.5)
      power = vec3(3.0, 2.2, 1.4)
      radius = 0.25
  marks:
    startMark:
      at = worldPoint(0.0, 1.20, 0.0)
      facing = worldDirection(0, 0, -1)
    ridgeMark:
      at = worldPoint(1.4, 1.512, -0.6)
      facing = worldDirection(0, 0, -1)
  setups:
    wide:
      eye = worldPoint(0.5, 2.8, 3.0)
      aim = startMark
      mm = 35.0
      stop = 4.0
      duration = 3.0
  sound:
    roomReverb = 0.15
    airGain = 0.25
    windGain = 0.35
    dripRateHz = 0.0
  static:
    let slopeMat = enamel(vec3(0.32, 0.28, 0.22), metal = 0.0, roughness = 0.88)
    let terrainMesh = patch(12, 12, proc(u, v: float32): Point[Local] =
      let x = -4.0'f32 + 8.0'f32 * u
      let z = -4.0'f32 + 8.0'f32 * v
      let y = 1.20'f32 + 0.18'f32 * x - 0.10'f32 * z
      localPoint(x, y, z)
    )
    art.put(rootMount, "ridge_terrain", terrainMesh, slopeMat)
  live(t):
    let sway = 0.05'f32 * sin(float32(int64(t)) / 48000'f32 * 2.0'f32)
    let marker = blockMesh(vec3(0.12'f32, 0.40'f32, 0.12'f32))
    art.put(rootMount, "wind_cairn", marker, enamel(vec3(0.55, 0.48, 0.36)),
            moveBy(1.4'f32 + sway, 1.512'f32 + 0.20'f32, -0.6'f32))

block testWorldEnvironmentMounting:
  let env = slopedRidge()
  let sc = composeScene("ridge_hike"):
    set:
      world env
    `cast`:
      actor "scout", at = (0.0, 0.0, 0.0), facing = (1.4, 0.0, -0.6), outfit = ofWorkwear, build = abTall
      walk "scout", to = (1.4, 0.0, -0.6), fromSec = 0.0, toSec = 2.2
    cameras:
      cut "establish", at = secs(0.0), eye = (0.6, 3.0, 3.2), aim = (0.5, 2.2, -0.3), mm = 35, fstop = 4.0
      cut "follow",    at = secs(1.5), eye = (2.8, 3.2, 1.6), aim = (1.2, 2.4, -0.5), mm = 50, fstop = 4.0

  # Verify height query matches mounted WorldEnvironment
  doAssert abs(sc.groundY(0.0, 0.0) - 1.20'f32) < 1e-5'f32
  doAssert abs(sc.groundY(1.4, -0.6) - 1.512'f32) < 1e-4'f32

  # Verify actor grounding on sloped terrain at start & destination
  let pStart = sc.actorPoseAt("scout", secs(0.0)).body.placement.translationPart
  let pEnd = sc.actorPoseAt("scout", secs(3.4)).body.placement.translationPart
  doAssert abs(pStart[1] - env.heightAt(pStart[0], pStart[2])) < 1e-3'f32,
    "Start elevation mismatch: " & $pStart[1] & " vs " & $env.heightAt(pStart[0], pStart[2])
  doAssert abs(pEnd[1] - env.heightAt(pEnd[0], pEnd[2])) < 1e-3'f32,
    "End elevation mismatch: " & $pEnd[1] & " vs " & $env.heightAt(pEnd[0], pEnd[2])
  doAssert pEnd[1] > pStart[1] + 0.25'f32, "Expected actor to climb sloped ridge"

  # Verify compileEdit preserves cut boundaries AND mounts world geometry, live pieces, mist & lights
  let ed = sc.compileEdit()
  doAssert cameraAt(ed, secs(0.0)).name == "opening"
  doAssert cameraAt(ed, secs(1.5)).name == "follow"
  doAssert int64(cameraAt(ed, secs(1.5)).tick) == int64(secs(1.5))

  let ex0 = compositionAt(ed, secs(0.0))(secs(0.0))
  var foundTerrain, foundCairn, foundScout = false
  for p in ex0.art.pieces:
    let id = string(p.id)
    if id.endsWith("/ridge_terrain"): foundTerrain = true
    if id.endsWith("/wind_cairn"): foundCairn = true
    if id.startsWith("/scout/"): foundScout = true
  doAssert foundTerrain, "Expected mounted WorldEnvironment static terrain"
  doAssert foundCairn, "Expected mounted WorldEnvironment live layer geometry"
  doAssert foundScout, "Expected playStage actor geometry in compiled Exposure"
  doAssert ex0.light.air.lit, "Expected WorldEnvironment practical light injected into Exposure.light.air"

  # Verify merged audio includes footsteps AND mounted WorldEnvironment wind/air ambiance
  let audio = sc.compileAudio(secs(3.5))
  let sheet = audio.cueSheet()
  var foundSole = false
  for h in sheet["impacts"]:
    if h["id"].getStr == "sole.scout":
      foundSole = true
      break
  doAssert foundSole, "Expected sole.scout footstep impacts"
  doAssert sheet["controls"].hasKey("windBed"), "Expected mounted WorldEnvironment windBed control track"
  echo "PASS WorldEnvironment mounting (sloped grounding ", formatFloat(pStart[1], ffDecimal, 3),
       "m -> ", formatFloat(pEnd[1], ffDecimal, 3), "m, cut boundaries & ambient audio preserved)"

# ---------------------------------------------------------------------------
# 4. Procedural API (`addActor`, `addWalk`, `addGrab`, `addLookAt`, `addDialogue`, `addWorldLayer`)
# ---------------------------------------------------------------------------
block testProceduralApi:
  let slopeFn: EnvHeightFn = proc(x, z: float32): float32 {.closure, gcsafe, raises: [].} =
    0.40'f32 + 0.08'f32 * x
  let sc = initComposedScene("procedural_check")
  sc.applyLook(lookOvercastStudio())
  sc.addWorldLayer(slopeFn)
  sc.addNamedVessel("cup", ceramicMugSpec(hot = true), at = vec(0.4, 0.40 + 0.08 * 0.4 + 0.78, 0.0))
  sc.addActor("alex", vec(0.4, 0.0, 0.40), facing = vec(0.0, 0.0, -1.0), outfit = ofPitCrew, build = abCompact)
  sc.addLookAt("alex", "cup", atSec = 0.0)
  sc.addLookAt("alex", vec(0.0, 1.5, 2.0), atSec = 1.4)
  sc.addDialogue("alex", "Box this lap.", atSec = 0.2, durationSec = 1.0)
  sc.addGrab("alex", "cup", atSec = 0.3, hand = "right")
  sc.addWalk("alex", vec(1.2, 0.0, 0.6), fromSec = 1.6, toSec = 3.0)
  sc.stage.addShot("main", secs(0.0), pt(2.0, 1.8, 2.4), pt(0.6, 1.2, 0.2))

  let p0 = sc.actorPoseAt("alex", secs(0.0)).body.placement.translationPart
  doAssert abs(p0[1] - slopeFn(p0[0], p0[2])) < 1e-3'f32
  let audio = sc.compileAudio(secs(3.5))
  let sheet = audio.cueSheet()
  doAssert sheet["controls"].hasKey("slosh.coffee")
  echo "PASS procedural cast + world layer API"

echo "PASS sculpt/compose_unified"
