## Standardized VFX LookDev Turntable Gate for Waiter Marcel & Anniversary Dessert ("Table for Two").
##
## Renders into `build/dinner_date/turntable_marcel/`:
## 1. Marcel Upper-Body LookDev Turntable (`overcast`, `golden_rake`, `night_key` x `[0, -35, 35, 90]`,
##    512x512 @ 8 spp OIDN + `.lin` linear radiometric dumps) via the exact `rehearseStage` + `playStage`
##    + `marcelDressHooks()` wardrobe path (isolating upper body so face, hair, collar, tie, waistcoat
##    shoulders/armholes, and white poplin sleeves fill the portrait frame clearly).
## 2. Full-Standing Marcel carrying the Anniversary Dessert Plate (`standing/` -> copied as
##    `zy_standing_*.png`) via `playStage` + `emitAnniversaryDessert` so full proportions, black
##    trousers, dark Oxford shoes, and two-handed rim carry are visually verified.
## 3. Anniversary Chocolate Berry Tart Close-Up Mini-Turntable (`dessert/` -> copied as
##    `zz_dessert_*.png`) so plate rim, golden fluted crust, glossy ganache, raspberries, mint,
##    and gold-leaf chocolate garnish are visually approved up close.
import std/[os, strutils]
import sculpt/[compose, studio_pipeline, stagecast, staging]
import ./waiter_cast

type
  PortraitActor = enum paMarcel
  PortraitProp  = enum ppMarker
  PortraitView  = enum pvFront

func isLowerBodyPiece(idStr: string): bool =
  ## Exclude trousers, lower legs, shoes, and low hanging palms only during the upper-body
  ## portrait turntable so Marcel's face, hair, collar, waistcoat, and white poplin sleeves
  ## fill the portrait frame cleanly without floating hands below the waistcoat hem.
  const prefixes = [
    "/marcel/seat", "/marcel/trouser", "/marcel/bareLeg",
    "/marcel/legHem", "/marcel/ankle", "/marcel/foot", "/marcel/palm"
  ]
  for p in prefixes:
    if idStr.startsWith(p):
      return true
  false

proc main() =
  let width = parseInt(getEnv("WIDTH", "512"))
  let height = parseInt(getEnv("HEIGHT", "512"))
  let samples = parseInt(getEnv("SPP", "8"))
  let hairs = parseInt(getEnv("HAIRS", "18000"))
  let useGpu = getEnv("USE_GPU", "0") == "1"
  let outDir = "build/dinner_date/turntable_marcel"
  createDir(outDir)

  echo "[turntable_waiter] Building WaiterCast (hairs=", hairs, ", faceDetail=2)..."
  let castData = buildWaiterCast(hairs = hairs, faceDetail = 2)
  let binding = bindMarcelStageCast(castData, faceDetail = 2)
  let hooks = marcelDressHooks()

  # 1. Rehearse a clean standing portrait stage at origin facing +Z (unobstructed front waistcoat,
  #    crisp white collar + turnover + bib + poplin sleeves + black satin silk tie, warm expression).
  echo "[turntable_waiter] Rehearsing dressed standing portrait stage (exact playStage + StageDressHooks)..."
  let portraitRole = StageRole(
    style: marcelWalkStyle,
    build: marcelTorsoBuild,
    mark: stageMark(vec3(0'f32, 0'f32, 0'f32), 0'f32),
    leftDominant: false,
    routeMode: RouteMode.dynamic
  )
  let portraitPlan = directScene(PortraitActor, PortraitProp, PortraitView):
    castAt paMarcel, portraitRole, castData.marcelProfile
    resting ppMarker, vec3(0'f32, 0.763'f32, 1.50'f32)
    cutTo pvFront
    paMarcel.looksAt vec3(0.10'f32, 1.58'f32, 1.80'f32)
    paMarcel.feels feeling(Emotion.relieved, 0.85'f32), 2.0'f32
    pauseFor 2.0

  let portraitTick = Tick(48000) # 1.0 s into warm relieved hospitality expression
  let portraitTake = portraitPlan.rehearseStage(paMarcel, binding, portraitTick, Tick(4000), still = true)

  let angles = [0'f32, -35'f32, 35'f32, 90'f32]
  let rigs = [ttOvercast, ttGoldenRake, ttNightKey]

  echo "[turntable_waiter] Rendering Marcel upper-body LookDev turntable (12 frames)..."
  let ttMarcel = renderTurntable(
    assetName = "marcel",
    emitAsset = proc(art: var Sculpture) =
      art.playStage("marcel", portraitTake, portraitTick, hooks = hooks)
      for i in countdown(art.pieces.high, 0):
        if isLowerBodyPiece(art.pieces[i].id.string):
          art.pieces.delete(i)
    ,
    outDir = outDir,
    anglesDeg = angles,
    rigs = rigs,
    width = width,
    height = height,
    samples = samples,
    writeLinear = true,
    useGpu = useGpu
  )
  echo "[turntable_waiter] Marcel upper-body done: ", ttMarcel.frames.len, " frames in ",
       formatFloat(ttMarcel.elapsedMs / 1000.0, ffDecimal, 1), " s",
       " (height=", formatFloat(ttMarcel.assetHeightM, ffDecimal, 3), " m)"

  # 2. Full-standing Marcel carrying the Anniversary Dessert Plate via `directScene` + `playStage`
  echo "[turntable_waiter] Rehearsing full-standing Marcel carrying anniversary dessert..."
  let carryPlan = directScene(WaiterActor, WaiterProp, WaiterView):
    castAt waMarcel, portraitRole, castData.marcelProfile
    prop wpDessert, castData.dessertSpec
    carries waMarcel, wpDessert, bothHands
    cutTo wvService
    waMarcel.looksAt vec3(0.08'f32, 1.50'f32, 1.80'f32)
    waMarcel.feels feeling(Emotion.relieved, 0.80'f32), 1.2'f32
    pauseFor 1.2

  let carryTick = Tick(28800)
  let carryTake = carryPlan.rehearseStage(waMarcel, binding, carryTick, Tick(4000), still = true)
  let standingDir = outDir / "standing"
  let ttStanding = renderTurntable(
    assetName = "marcel_standing",
    emitAsset = proc(art: var Sculpture) =
      art.playStage("marcel", carryTake, carryTick, hooks = hooks)
      let dPose = carryPlan.propPose(wpDessert, carryTick)
      art.emitAnniversaryDessert(root(), dPose, name = "anniversary_dessert")
    ,
    outDir = standingDir,
    anglesDeg = [0'f32, -35'f32],
    rigs = [ttGoldenRake, ttNightKey],
    width = width,
    height = height,
    samples = samples,
    writeLinear = false,
    useGpu = useGpu
  )
  echo "[turntable_waiter] Full-standing carry done: ", ttStanding.frames.len, " frames in ",
       formatFloat(ttStanding.elapsedMs / 1000.0, ffDecimal, 1), " s",
       " (height=", formatFloat(ttStanding.assetHeightM, ffDecimal, 3), " m)"

  for f in ttStanding.frames:
    copyFile(f, outDir / ("zy_standing_" & extractFilename(f)))

  # 3. Hero Anniversary Chocolate Berry Tart Close-Up Mini-Turntable
  echo "[turntable_waiter] Rendering Anniversary Dessert close-up mini-turntable..."
  let dessertDir = outDir / "dessert"
  let ttDessert = renderTurntable(
    assetName = "anniversary_dessert",
    emitAsset = proc(art: var Sculpture) =
      art.emitAnniversaryDessert(root(), identity[Local, Local](), name = "anniversary_dessert")
    ,
    outDir = dessertDir,
    anglesDeg = [0'f32, 45'f32],
    rigs = [ttOvercast, ttGoldenRake, ttNightKey],
    width = width,
    height = height,
    samples = samples,
    writeLinear = true,
    useGpu = useGpu
  )
  echo "[turntable_waiter] Dessert close-up done: ", ttDessert.frames.len, " frames in ",
       formatFloat(ttDessert.elapsedMs / 1000.0, ffDecimal, 1), " s",
       " (height=", formatFloat(ttDessert.assetHeightM, ffDecimal, 3), " m)"

  for srcName in ["overcast_000.png", "golden_rake_000.png", "golden_rake_045.png", "night_key_045.png"]:
    let srcPath = dessertDir / srcName
    if fileExists(srcPath):
      copyFile(srcPath, outDir / ("zz_dessert_" & srcName))

  echo "[turntable_waiter] All turntables complete in ", outDir

when isMainModule:
  main()
