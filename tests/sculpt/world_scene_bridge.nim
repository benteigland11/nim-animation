## Integration tests for top-down `SceneStage` domain composers (`addRoom`, `addRigid`,
## `addVessel`, `addVfxBurst`) and unambiguous `featureScript` alongside `sculpt/screenplay`.
import std/[json, math, os, osproc, sets, strutils, tables, tempfiles]
import sculpt/[scene_stage, feature, screenplay, actorplan]
from ../../examples/sculpt/spatial_rig_demo import podAssembly, rigDuration, rigStyle
from ../../examples/sculpt/full_world_scene_demo import buildFullWorldStage, mugPoseAt

# ---------------------------------------------------------------------------
# 1. Unambiguous `featureScript` alongside `sculpt/screenplay`
# ---------------------------------------------------------------------------
type
  BridgeRole = enum Ada, Ben
  BridgeMark = enum tableMark, windowMark
  BridgeView = enum wideView, closeView
  BridgeAction = enum nod, pauseBeat

const singleScene = screenplay(BridgeRole, BridgeMark, BridgeView, BridgeAction):
  actor Ada, tableMark
  actor Ben, windowMark
  shot 0, wideView:
    say Ada, "Check the gauge."
    play Ada, nod, 0.2..0.8
  shot 24, closeView:
    say Ben, "Pressure is holding."
  finish 48

let multiFeature = featureScript("World Bridge", 24):
  company:
    Ada as guarded
    Ben as stern
  act "Act I":
    scene intro, "Salon Arrival":
      interior "Salon", morning
      featuring Ada, Ben
      action "Ada enters the sunlit salon and checks the rig."
      finish 36
    scene epilogue, "Tabletop":
      interior "Salon", morning
      featuring Ben
      action "Ben sets down the steaming espresso mug."
      finish 24

let backcompatFeature = feature.screenplay("Backcompat", 24):
  act "Act I":
    scene opening, "Gate":
      exterior "Courtyard", dawn
      action "Morning sun clears the courtyard arches."
      finish 12

doAssert singleScene.cuts == @[0, 24, 48]
doAssert singleScene.lines.len == 2
doAssert multiFeature.plan.frameCount == 60
doAssert multiFeature.scenes.intro.players.len == 2
doAssert backcompatFeature.plan.frameCount == 12
echo "PASS featureScript unambiguous import alongside sculpt/screenplay"

# ---------------------------------------------------------------------------
# 2. Compile-time macro diagnostics for new directives
# ---------------------------------------------------------------------------
static:
  doAssert not compiles(block:
    discard sceneStage:
      room defaultRoomSpec(), bogusOpt = true
  )
  doAssert not compiles(block:
    discard sceneStage:
      vfxBurst Tick(0), worldPoint(0, 0, 0), badFlag = 1.0
  )

# ---------------------------------------------------------------------------
# 3. `addRoom`: cached geometry, anchors, keepOuts, practical lights, sun shaft, overrides
# ---------------------------------------------------------------------------
architecturalRoom bridgeSalon:
  style = baroqueMuseumStyle()
  size = (7.2.m, 8.4.m, 5.0.m)
  ceiling = ckCoffered
  chandelier = true
  floor = fkInlaidMarble
  tileSize = 0.60.m
  wall left:  frenchArchWindows(count = 2, drapes = true, streetBackdrop = true)
  wall back:  walnutBoiserie(mirror = true, mezzanine = true, sconces = true)
  wall right: fireplaceMantel(sconces = true)
  wall rear:  enclosedPlaster()

block testAddRoom:
  var customWallCalled = false
  var customPal = defaultRoomPalette(baroqueMuseumStyle())
  customPal.darkMarble = verdeAlpiMarble()
  var roomOv = RoomOverrides(palette: customPal, hasPalette: true)
  roomOv.wallBuilders[wsRear] = proc(art: var Sculpture, wallSite: Mount, spec: RoomSpec, pal: RoomPalette) =
    customWallCalled = true
    art.put(wallSite, "custom_rear_panel", blockMesh(vec3(spec.width, spec.height, 0.2'f32)),
            pal.plaster, moveBy(0'f32, spec.height * 0.5'f32, -0.1'f32))

  let stLit = initSceneStage()
  let built = stLit.addRoom(bridgeSalonSpec(), overrides = roomOv,
                            addSunShaft = true, addPracticalLights = true)
  doAssert customWallCalled
  doAssert wsLeft in built.windowSides
  doAssert built.keepOuts.len >= 4 # 3 mezzanine columns + 1 hearth keep-out
  doAssert built.practicalLights.len >= 4 # chandelier + hearth + sconces

  stLit.addShot("wide", Tick(0), worldPoint(1.5, 1.5, 2.8), worldPoint(0, 1.0, 0))
  let edLit = stLit.compileEdit()
  let exLit = compositionAt(edLit, Tick(0))(Tick(0))

  # Verify all required anchors registered on stage
  var anchorNames = initHashSet[string]()
  var keepOutMap = initTable[string, float32]()
  for a in stLit.anchors:
    anchorNames.incl a.name
    if a.keepOutRadius > 0'f32:
      keepOutMap[a.name] = a.keepOutRadius
  for req in ["wall_front", "wall_back", "wall_left", "wall_right", "chandelier", "hearth"]:
    doAssert req in anchorNames, "Missing required room anchor: " & req
  for ko in built.keepOuts:
    doAssert ko.name in anchorNames, "Missing room keep-out anchor: " & ko.name
    doAssert abs(keepOutMap[ko.name] - ko.radius) < 1e-5'f32

  # Verify custom wall builder piece, sun-shaft volume, and practical lights
  var foundCustomWall = false
  for p in exLit.art.pieces:
    if string(p.id).endsWith("/custom_rear_panel"):
      foundCustomWall = true
      break
  doAssert foundCustomWall, "Expected custom RoomOverrides wall builder piece in Exposure"
  doAssert exLit.light.volumes.len == 1 and exLit.light.volumes[0].name == "bridgeSalon_sun_shafts"
  doAssert exLit.light.air.lit, "Expected practical point lights injected into Exposure.light.air"

  # Verify addSunShaft = false and addPracticalLights = false opt-outs
  let stDark = sceneStage:
    room bridgeSalonSpec(), sunShaft = false, practicalLights = false
    shot "wide", at = Tick(0), eye = worldPoint(1.5, 1.5, 2.8), aim = worldPoint(0, 1.0, 0)
  let exDark = compositionAt(stDark.compileEdit(), Tick(0))(Tick(0))
  doAssert exDark.light.volumes.len == 0
  doAssert not exDark.light.air.lit
  echo "PASS addRoom (anchors, keepOuts, practical lights, sun-shaft volume, RoomOverrides)"

# ---------------------------------------------------------------------------
# 4. `addVessel`: live 3D slosh recording, geometry emission & slosh foley
# ---------------------------------------------------------------------------
block testAddVessel:
  let mugSpec = ceramicMugSpec(height = 0.105'f32, fillFraction = 0.80'f32)
  let mugSite = root().child("table_top", moveBy(0.5'f32, 0.76'f32, 0.8'f32))
  let dur = Tick(144000) # 3.0 s
  let st = sceneStage:
    vessel mugSpec, mugPoseAt, parisianCreamPorcelain(), dur, site = mugSite
    shot "close", at = Tick(0), eye = worldPoint(0.9, 1.0, 1.3), aim = worldPoint(0.5, 0.82, 0.8)

  doAssert st.vesselAudio.len == 1
  var maxWaveEnergy = 0'f32
  var maxSlope = 0'f32
  for s in st.vesselAudio[0].track.samples:
    maxWaveEnergy = max(maxWaveEnergy, s.waveEnergy)
    maxSlope = max(maxSlope, hypot(s.slopeX, s.slopeZ))
  doAssert maxWaveEnergy > 0.0025'f32, "Expected active slosh waveEnergy, got " & $maxWaveEnergy
  doAssert maxSlope > 0.08'f32, "Expected visible slosh tilt, got " & $maxSlope

  let ex = compositionAt(st.compileEdit(), Tick(80000))(Tick(80000))
  var hasBody, hasHandle, hasLiquid = false
  for p in ex.art.pieces:
    let id = string(p.id)
    if id == "/table_top/ceramic_mug/body": hasBody = true
    elif id == "/table_top/ceramic_mug/handle": hasHandle = true
    elif id == "/table_top/ceramic_mug/liquid": hasLiquid = true
  doAssert hasBody and hasHandle and hasLiquid, "Expected body, handle, and live liquid pieces"

  let sheet = st.compileSoundStage(dur).cueSheet()
  doAssert sheet["controls"].hasKey("slosh.coffee")
  doAssert sheet["controls"]["slosh.coffee"].len > 20
  var sawSplash = false
  for imp in sheet["impacts"]:
    if imp["id"].getStr() == "splash.coffee":
      sawSplash = true
      break
  doAssert sawSplash, "Expected splash.coffee discrete impact cue in SoundStage"
  echo "PASS addVessel (live 3D slosh maxSlope=", formatFloat(maxSlope, ffDecimal, 3),
       ", slosh.coffee + splash.coffee wired)"

# ---------------------------------------------------------------------------
# 5. `addVfxBurst`: clock-locked expanding/dissipating HeterogeneousVolume + impact cue
# ---------------------------------------------------------------------------
block testAddVfxBurst:
  let st = sceneStage:
    vfxBurst Tick(48000), worldPoint(0.0, 0.35, 0.0),
             dustRadius = 0.80, dustDensity = 0.50, dustDuration = 1.2, foleyTag = "dust_pop"
    shot "wide", at = Tick(0), eye = worldPoint(1.8, 1.2, 2.4), aim = worldPoint(0, 0.35, 0)

  let ed = st.compileEdit()
  let exBefore = compositionAt(ed, Tick(24000))(Tick(24000))
  let exEarly  = compositionAt(ed, Tick(52800))(Tick(52800)) # +0.1 s
  let exLate   = compositionAt(ed, Tick(86400))(Tick(86400)) # +0.8 s
  let exAfter  = compositionAt(ed, Tick(120000))(Tick(120000)) # +1.5 s

  doAssert exBefore.light.volumes.len == 0
  doAssert exEarly.light.volumes.len == 1 and exEarly.light.volumes[0].name == "vfx_dust_pop"
  doAssert exLate.light.volumes.len == 1 and exLate.light.volumes[0].name == "vfx_dust_pop"
  doAssert exAfter.light.volumes.len == 0

  let wEarly = exEarly.light.volumes[0].high[0] - exEarly.light.volumes[0].low[0]
  let wLate  = exLate.light.volumes[0].high[0]  - exLate.light.volumes[0].low[0]
  doAssert wLate > wEarly, "Expected VFX burst volume to expand over time"
  doAssert exLate.light.volumes[0].majorant < exEarly.light.volumes[0].majorant,
    "Expected VFX burst density to dissipate over time"

  let sheet = st.compileSoundStage(Tick(144000)).cueSheet()
  var foundBurstCue = false
  for imp in sheet["impacts"]:
    if imp["id"].getStr() == "vfx.dust_pop" and imp["tick"].getBiggestInt() == 48000'i64:
      foundBurstCue = true
      break
  doAssert foundBurstCue, "Expected synchronized vfx.dust_pop impact cue at tick 48000"
  echo "PASS addVfxBurst (expand ", formatFloat(wEarly, ffDecimal, 2), "m -> ",
       formatFloat(wLate, ffDecimal, 2), "m, dissipate, synchronized vfx.dust_pop cue)"

# ---------------------------------------------------------------------------
# 6. `addRigid` + full `buildFullWorldStage` end-to-end physics + merged SoundStage
# ---------------------------------------------------------------------------
const dropPlan = rigidPlan(Tick(96000), r):
  r.rigidBox("slab", vec3(0, -0.05, 0), vec3(4.0, 0.1, 4.0), mass = 0.0, friction = 0.5, rebound = 0.55)
  r.rigidBox("crate", vec3(0.0, 0.65, 0.0), vec3(0.32, 0.32, 0.32), mass = 6.0,
             velocity = vec3(0, -1.4, 0), friction = 0.4, rebound = 0.55)

let bakerBin = getEnv("SCULPT_BAKER", "build/rigid/bake")
if fileExists(bakerBin):
  let folder = createTempDir("sculpt-world-bridge-", "")
  defer: removeDir(folder)

  # 6a. `addRigid` with RigDressOverrides + auto-wired rigidFoley
  let dPlan = folder / "drop_plan.json"
  let dTake = folder / "drop_take.json"
  dropPlan.writePlan(dPlan)
  doAssert execCmd(quoteShell(bakerBin) & " " & quoteShell(dPlan) & " " & quoteShell(dTake)) == 0
  let dropTake = dropPlan.readRigid(dTake)

  var rigOv = initRigDressOverrides()
  rigOv.skipParts.incl "slab"
  let rigStage = sceneStage:
    rigid dropPlan, dropTake, rigStyle(), overrides = rigOv, foleyMaterial = "titanium", minImpulse = 0.1
    shot "wide", at = Tick(0), eye = worldPoint(1.5, 1.0, 2.0), aim = worldPoint(0, 0.3, 0)

  let exRig = compositionAt(rigStage.compileEdit(), Tick(24000))(Tick(24000))
  var sawCrate, sawSlab = false
  for p in exRig.art.pieces:
    let id = string(p.id)
    if id.startsWith("/crate/"): sawCrate = true
    if id.startsWith("/slab/"): sawSlab = true
  doAssert sawCrate and not sawSlab, "Expected addRigid to clad crate and honor RigDressOverrides.skipParts"

  let rigSheet = rigStage.compileSoundStage(Tick(96000)).cueSheet()
  var sawTitaniumHit = false
  for imp in rigSheet["impacts"]:
    if imp["id"].getStr().startsWith("titanium."):
      sawTitaniumHit = true
      break
  doAssert sawTitaniumHit, "Expected addRigid to auto-wire titanium rigidFoley impacts"
  echo "PASS addRigid (cladRigidTake + RigDressOverrides + auto-wired rigidFoley)"

  # 6b. Full world stage composer integration check (`examples/sculpt/full_world_scene_demo.nim`)
  let pPlan = folder / "pod_plan.json"
  let pTake = folder / "pod_take.json"
  podAssembly.writePlan(pPlan)
  doAssert execCmd(quoteShell(bakerBin) & " " & quoteShell(pPlan) & " " & quoteShell(pTake)) == 0
  let podTake = podAssembly.readRigid(pTake)

  let fullStage = buildFullWorldStage(podTake)
  let fullEd = fullStage.compileEdit()
  doAssert cameraAt(fullEd, Tick(0)).name == "opening"
  doAssert cameraAt(fullEd, Tick(72000)).name == "tabletop"

  let fullExWide = compositionAt(fullEd, Tick(56000))(Tick(56000))
  doAssert fullExWide.light.volumes.len == 2 # room sun shaft + active vfxBurst
  doAssert fullExWide.light.air.lit
  let fullSound = fullStage.compileSoundStage(rigDuration).cueSheet()
  doAssert fullSound["controls"].hasKey("slosh.coffee")
  var sawVfxCue, sawCoffeeSplash = false
  for imp in fullSound["impacts"]:
    if imp["id"].getStr() == "vfx.pod_vent": sawVfxCue = true
    if imp["id"].getStr() == "splash.coffee": sawCoffeeSplash = true
  doAssert sawVfxCue and sawCoffeeSplash, "Expected merged SoundStage with both VFX burst and coffee splash cues"
  echo "PASS buildFullWorldStage (room + rigid + vessel + vfxBurst + multi-cut + merged SoundStage)"
else:
  echo "SKIP live nim-physics baker checks (build/rigid/bake absent)"

echo "PASS world_scene_bridge"
