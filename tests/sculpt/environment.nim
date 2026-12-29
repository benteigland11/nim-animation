## Compile-time & runtime verification suite for `sculpt/environment` and the Chachapoyan Temple.
import std/[math, json, strutils]
import ../../src/sculpt/environment
import ../../examples/environments/chachapoyan_temple
import ../../examples/environments/dagobah_swamp
import ../../examples/environments/arrakis_desert

# 1. Compile-time macro rejection tests (prove structural & physical errors fail at `nim c`!)
static:
  # Unknown mark in camera setup `aim`
  doAssert not compiles((block:
    environment badAimEnv:
      climate:
        humidity = 0.5
      marks:
        altar:
          at = worldPoint(0, 1, -2)
      setups:
        wide:
          eye = worldPoint(0, 1.5, 4)
          aim = nonexistentMark
  ))

  # Unknown mark in rack focus target
  doAssert not compiles((block:
    environment badRackEnv:
      climate:
        humidity = 0.5
      marks:
        altar:
          at = worldPoint(0, 1, -2)
      setups:
        wide:
          eye = worldPoint(0, 1.5, 4)
          aim = altar
          focus = rack(altar, ghostMark, 0.0..1.0)
  ))

  # Duplicate mark name
  doAssert not compiles((block:
    environment dupMarkEnv:
      climate:
        humidity = 0.5
      marks:
        altar:
          at = worldPoint(0, 1, -2)
        altar:
          at = worldPoint(1, 1, -2)
      setups:
        wide:
          eye = worldPoint(0, 1.5, 4)
          aim = altar
  ))

  # Duplicate setup name
  doAssert not compiles((block:
    environment dupSetupEnv:
      climate:
        humidity = 0.5
      marks:
        altar:
          at = worldPoint(0, 1, -2)
      setups:
        wide:
          eye = worldPoint(0, 1.5, 4)
          aim = altar
        wide:
          eye = worldPoint(1, 1.5, 4)
          aim = altar
  ))

  # Missing required `climate:` section
  doAssert not compiles((block:
    environment missingClimateEnv:
      marks:
        altar:
          at = worldPoint(0, 1, -2)
      setups:
        wide:
          eye = worldPoint(0, 1.5, 4)
          aim = altar
  ))

  # Compile-time physical bound rejection: humidity > 1.0
  doAssert not compiles((block:
    environment badHumidityEnv:
      climate:
        humidity = 1.45
      marks:
        altar:
          at = worldPoint(0, 1, -2)
      setups:
        wide:
          eye = worldPoint(0, 1.5, 4)
          aim = altar
  ))

  # Compile-time physical bound rejection: impossible lens f-stop
  doAssert not compiles((block:
    environment badStopEnv:
      climate:
        humidity = 0.5
      marks:
        altar:
          at = worldPoint(0, 1, -2)
      setups:
        wide:
          eye = worldPoint(0, 1.5, 4)
          aim = altar
          stop = 0.2
  ))

  # Compile-time `envControl` rejection: unknown physical channel
  doAssert not compiles((block:
    envControl badChannelScore, ChachapoyanTempleSetup:
      at 0.0..2.0:
        setup establishing
        sweep gravityMagic, 0.0 -> 1.0
  ))

  # Compile-time `envControl` rejection: overlapping / backward beat interval
  doAssert not compiles((block:
    envControl overlapBeatScore, ChachapoyanTempleSetup:
      at 0.0..2.5:
        setup establishing
      at 2.0..4.0:
        setup idolHero
  ))

  # Compile-time `envControl` rejection: negative dust physical bound
  doAssert not compiles((block:
    envControl badDustScore, ChachapoyanTempleSetup:
      at 0.0..2.0:
        setup establishing
        sweep dust, -0.4 -> 1.2
  ))

  # Compile-time `envControl` rejection: undeclared camera setup enum value
  doAssert not compiles((block:
    envControl badSetupScore, ChachapoyanTempleSetup:
      at 0.0..2.0:
        setup nonExistentCamera
  ))

# 2. Runtime physical validation tests
block validationChecks:
  var badClimate = defaultEnvClimate()
  badClimate.humidity = 1.4'f32
  var raised = false
  try:
    discard checkedClimate(badClimate)
  except ValueError:
    raised = true
  doAssert raised, "Expected out-of-range humidity to raise ValueError"

  var badSpot = EnvLight(
    name: "bad", kind: EnvLightKind.spot,
    position: worldPoint(0, 2, 0), target: worldPoint(0, 0, 0),
    power: vec3(10, 10, 10), angleDeg: 95.0'f32, softness: 0.2'f32, radius: 0.1'f32)
  raised = false
  try:
    discard checkedLight(badSpot)
  except ValueError:
    raised = true
  doAssert raised, "Expected spotlight cone >= 90 deg to raise ValueError"

# 3. Chachapoyan Temple programmatic realism verification
block templeChecks:
  let temple = chachapoyanTemple()
  doAssert temple.name == "chachapoyanTemple"
  doAssert temple.climate.spectral, "Expected spectral transport enabled"
  doAssert temple.climate.entropyRadius > 0'f32
  doAssert temple.staticPieces.len > 200, "Expected rich compiled temple geometry"
  doAssert temple.keepOuts.len == 7, "Expected 6 colonnade pillars + 1 altar keepOut"

  # Verify automatic geometric entropy baking populated edge/crevice/contact channels!
  var foundIdol = false
  var foundPuddle = false
  var entropyPieces = 0
  for p in temple.staticPieces:
    if p.id.string.endsWith("/fertilityIdol"):
      foundIdol = true
      doAssert p.mesh.triangles.len > 2000, "Expected high-res SDF cast-gold idol mesh"
      doAssert p.mesh.varying.len == p.mesh.vertices.len, "Expected baked entropy on idol"
    if p.id.string.contains("rainwater"):
      foundPuddle = true
    if p.mesh.varying.len == p.mesh.vertices.len and p.mesh.vertices.len > 0:
      inc entropyPieces
  doAssert foundIdol, "Expected SDF fertilityIdol piece"
  doAssert foundPuddle, "Expected standing rainwater puddle sheet when waterLevel is finite"
  doAssert entropyPieces > 200, "Expected baked entropy across static temple masonry"

  # All 4 setups must pass floor, keep-out, and sightline audits with ZERO issues!
  let issues = validateEnvironment(temple)
  if issues.len != 0:
    for iss in issues:
      echo "UNEXPECTED ISSUE [", iss.kind, "] ", iss.setupName, ": ", iss.detail
  doAssert issues.len == 0, "Chachapoyan Temple setups must pass all staging/sightline checks"

  # Grounded marks match heightAt
  doAssert abs(temple.heightAt(0.0, 5.2) - 0.0'f32) < 1e-4'f32
  doAssert abs(temple.heightAt(0.0, -3.2) - 0.60'f32) < 1e-4'f32

  # Verify rack focus on `idolHero` smoothly pulls deeper toward idol
  let camStart = temple.setupCameraAt(ChachapoyanTempleSetup.idolHero, 0.0'f32)
  let camEnd = temple.setupCameraAt(ChachapoyanTempleSetup.idolHero, 2.0'f32)
  doAssert camEnd.focusM > camStart.focusM + 0.4'f32,
    "Expected idolHero rack focus to pull deeper from beamForeground to idol"

  # Causal invariance & propagation test (NATURALISM.md):
  # Removing waterLevel removes puddle geometry; shifting sunShiftX shifts both climate.sunDir and oculusSun!
  var dryParams = defaultChachapoyanTempleParams()
  dryParams.waterLevel = NaN
  dryParams.sunShiftX = -0.9'f32
  dryParams.dust = 1.8'f32
  let dryTemple = chachapoyanTemple(dryParams)
  var dryHasPuddle = false
  for p in dryTemple.staticPieces:
    if p.id.string.contains("rainwater"): dryHasPuddle = true
  doAssert not dryHasPuddle, "Dry floor variant must omit standing rainwater geometry"
  doAssert dryTemple.climate.sunDir[0] < 0'f32 and temple.climate.sunDir[0] > 0'f32
  doAssert dryTemple.air.extinction > temple.air.extinction * 1.7'f32

  # Verify keep-out obstruction detector catches a bad camera placement
  var blockedTemple = chachapoyanTemple()
  blockedTemple.setups[ChachapoyanTempleSetup.establishing].eye = worldPoint(-2.55, 1.5, 3.15)
  let badIssues = validateEnvironment(blockedTemple)
  var foundKeepOut = false
  for iss in badIssues:
    if iss.kind == "cameraInKeepOut": foundKeepOut = true
  doAssert foundKeepOut, "Expected camera inside pillar keepOut to be caught"

  # Verify continuous-clock multi-setup exposure & live tick updates (vines, ferns, cobwebs, motes)
  let exp0 = temple.renderSetup(ChachapoyanTempleSetup.establishing, Tick(0))
  let exp1 = temple.renderSetup(ChachapoyanTempleSetup.idolHero, Tick(48000))
  doAssert exp0.art.pieces.len == temple.staticPieces.len + 4
  doAssert exp1.art.pieces.len == temple.staticPieces.len + 4
  doAssert exp0.light.spectral
  doAssert exp0.light.air.lit and exp0.light.air.bounded

  # Verify 48 kHz spatial ambient sound cues
  let stage = temple.buildAmbientStage(ChachapoyanTempleSetup.establishing, 4.0'f32)
  let sheet = stage.cueSheet
  doAssert sheet["controls"]["cavernAir"].len > 10
  doAssert sheet["impacts"].len >= 1

# 4. Mesoscale Dagobah Swamp compiled environment verification
block dagobahChecks:
  let swamp = dagobahSwamp()
  doAssert swamp.name == "dagobahSwamp"
  doAssert swamp.climate.spectral
  doAssert swamp.keepOuts.len == 15, "Expected 14 mangrove KeepOuts + 1 mudHut KeepOut"
  let swampIssues = validateEnvironment(swamp)
  if swampIssues.len != 0:
    for iss in swampIssues:
      echo "DAGOBAH ISSUE [", iss.kind, "] ", iss.setupName, ": ", iss.detail
  doAssert swampIssues.len == 0, "All 4 Dagobah setups must clear mangrove & hut KeepOuts"

  var foundHut, foundWater = false
  for p in swamp.staticPieces:
    if p.id.string.contains("mudHut"): foundHut = true
    if p.id.string.contains("swampWater"): foundWater = true
  doAssert foundHut and foundWater

  # Causal flood/mist propagation check
  var floodP = defaultDagobahSwampParams()
  floodP.waterLevel = 0.16'f32
  floodP.mistDensity = 1.7'f32
  let floodSwamp = dagobahSwamp(floodP)
  doAssert floodSwamp.air.extinction > swamp.air.extinction * 1.6'f32
  doAssert floodSwamp.climate.waterLevel > swamp.climate.waterLevel

# 5. Live metaprogrammed `envControl` choreography verification
block liveControlChecks:
  envControl testLiveScore, ChachapoyanTempleSetup:
    at 0.0..2.0:
      setup establishing
      sweep sunShiftX, -1.2 -> 0.8
      sweep waterDeltaY, -0.02 -> 0.01
      sweep dust, 0.5 -> 1.5
      sweep practicalPower, 0.4 -> 1.8
    at 2.0..3.5:
      setup idolHero
      hold waterDeltaY, 0.01
      sweep sunShiftX, 0.8 -> -0.3

  doAssert abs(testLiveScoreDurationSec - 3.5'f32) < 1e-4'f32
  let s0 = testLiveScoreState(0.0'f32)
  let s1 = testLiveScoreState(1.99'f32)
  let s2 = testLiveScoreState(2.5'f32)
  doAssert s0.setup == ChachapoyanTempleSetup.establishing
  doAssert s2.setup == ChachapoyanTempleSetup.idolHero
  doAssert s1.ctrl.sunShiftX > s0.ctrl.sunShiftX + 1.5'f32
  doAssert s1.ctrl.waterDeltaY > s0.ctrl.waterDeltaY + 0.025'f32

  let temple = chachapoyanTemple()
  let comp = temple.testLiveScore()
  let eStart = comp(Tick(0))
  let eEnd = comp(Tick(95000))
  # Live flood shifts rainwater mesh transform without rebuilding static geometry!
  var yStart, yEnd = 0'f32
  for p in eStart.art.pieces:
    if string(p.id).contains("rainwater"): yStart = p.toWorld.cols[3][1]
  for p in eEnd.art.pieces:
    if string(p.id).contains("rainwater"): yEnd = p.toWorld.cols[3][1]
  doAssert yEnd > yStart + 0.025'f32, "Expected live waterDeltaY to raise rainwater surface"

# 6. Kilometre-scale Arrakis Desert compiled environment verification
block arrakisChecks:
  let desert = arrakisDesert()
  doAssert desert.name == "arrakisDesert"
  doAssert desert.climate.spectral
  doAssert desert.keepOuts.len == 4, "Expected 3 Wadi Rum yardang crags + 1 Fremen thumper KeepOut"
  let desertIssues = validateEnvironment(desert)
  if desertIssues.len != 0:
    for iss in desertIssues:
      echo "ARRAKIS ISSUE [", iss.kind, "] ", iss.setupName, ": ", iss.detail
  doAssert desertIssues.len == 0, "All 4 Arrakis setups must pass staging/keep-out/sightline checks"

  # Verify live rhythmic Fremen Thumper stroke cycle + sand impact flash
  let liftUp = thumperStroke(0.55'f32)
  let impact = thumperStroke(0.68'f32)
  doAssert liftUp.liftM > 0.10'f32 and liftUp.impactFlash == 0'f32
  doAssert impact.liftM == 0'f32 and impact.impactFlash > 0.5'f32

  # Causal Coriolis sandstorm propagation check
  var stormP = defaultArrakisDesertParams()
  stormP.dust = 2.6'f32
  stormP.windSpeed = 4.8'f32
  let stormDesert = arrakisDesert(stormP)
  doAssert stormDesert.air.extinction > desert.air.extinction * 2.5'f32
  doAssert length(stormDesert.climate.wind) > length(desert.climate.wind) * 2.0'f32

echo "environment tests passed"
