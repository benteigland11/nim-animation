## Standardized VFX LookDev Turntable Gate for Lucas & Claire ("Table for Two").
## Renders overcast, golden-rake, and night-key turntables across 0, -35, +35, 90 deg
## at 512x512 (8 spp + OIDN) with calibration spheres & linear .lin radiometric dumps.
import std/[os, strutils]
import sculpt/[compose, studio_pipeline]
import ./couple_cast

proc main() =
  let who = getEnv("WHO", "both").toLowerAscii()
  let width = parseInt(getEnv("WIDTH", "512"))
  let height = parseInt(getEnv("HEIGHT", "512"))
  let samples = parseInt(getEnv("SPP", "8"))
  let hairs = parseInt(getEnv("HAIRS", "26000"))
  let useGpu = getEnv("USE_GPU", "0") == "1"

  echo "[turntable_couple] Building CoupleCast (hairs=", hairs, ", faceDetail=2)..."
  let castData = buildCoupleCast(hairs = hairs, faceDetail = 2)

  let angles = [0'f32, -35'f32, 35'f32, 90'f32]
  let rigs = [ttOvercast, ttGoldenRake, ttNightKey]

  if who in ["both", "lucas"]:
    echo "[turntable_couple] Rendering Lucas LookDev turntable..."
    let lucasPose = expression(smile = 0.24'f32, narrow = 0.13'f32)
    let lucasMark = worldPoint(0.08'f32, 0.01'f32, 1.35'f32)
    let lucasChange = shiftFocus(lucasMark, lucasMark, 0'f32, follow = 0'f32)
    let lucasNote = lucasChange.directLook(
      castData.lucas.role, Tick(0), lucasPose,
      response = Reaction(breath: 0.32'f32),
      bank = 0.02'f32, pitchOffset = -0.015'f32
    )
    let lucasStance = Stance(incline: 0.02'f32)
    let ttLucas = renderTurntable(
      assetName = "lucas",
      emitAsset = proc(art: var Sculpture) =
        let site = root().child("lucas", identity[Local, Local]())
        let worldMark = site.worldPoint(Point[Local](lucasNote.mark.rawVec3))
        art.emitLucas(site, castData, lucasNote.body, worldMark, lucasNote.crown,
                      stance = lucasStance)
      ,
      outDir = "build/dinner_date/turntable_lucas",
      anglesDeg = angles,
      rigs = rigs,
      width = width,
      height = height,
      samples = samples,
      writeLinear = true,
      useGpu = useGpu
    )
    echo "[turntable_couple] Lucas done: ", ttLucas.frames.len, " frames in ",
         formatFloat(ttLucas.elapsedMs / 1000.0, ffDecimal, 1), " s",
         " (height=", formatFloat(ttLucas.assetHeightM, ffDecimal, 3), " m)"

  if who in ["both", "claire"]:
    echo "[turntable_couple] Rendering Claire LookDev turntable..."
    let clairePose = expression(smile = 0.30'f32, narrow = 0.15'f32)
    let claireMark = worldPoint(-0.06'f32, 0.01'f32, 1.35'f32)
    let claireChange = shiftFocus(claireMark, claireMark, 0'f32, follow = 0'f32)
    let claireNote = claireChange.directLook(
      castData.claire.role, Tick(0), clairePose,
      response = Reaction(breath: 0.34'f32),
      bank = -0.03'f32, pitchOffset = -0.01'f32
    )
    let claireStance = Stance(incline: 0.02'f32)
    let ttClaire = renderTurntable(
      assetName = "claire",
      emitAsset = proc(art: var Sculpture) =
        let site = root().child("claire", identity[Local, Local]())
        let worldMark = site.worldPoint(Point[Local](claireNote.mark.rawVec3))
        art.emitClaire(site, castData, claireNote.body, worldMark, claireNote.crown,
                       stance = claireStance, settleLongHair = true, includeJewelry = true)
      ,
      outDir = "build/dinner_date/turntable_claire",
      anglesDeg = angles,
      rigs = rigs,
      width = width,
      height = height,
      samples = samples,
      writeLinear = true,
      useGpu = useGpu
    )
    echo "[turntable_couple] Claire done: ", ttClaire.frames.len, " frames in ",
         formatFloat(ttClaire.elapsedMs / 1000.0, ffDecimal, 1), " s",
         " (height=", formatFloat(ttClaire.assetHeightM, ffDecimal, 3), " m)"

when isMainModule:
  main()
