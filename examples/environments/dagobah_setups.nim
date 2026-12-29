## Multi-Setup Programmatic Realism Runner for Dagobah Swamp ("The Empire Strikes Back")
##
## Modes:
##   dagobah_setups --scout <outDir> [width=960] [spp=20] [workers=12]
##       Audits all 4 camera setups against all 15 mangrove/hut KeepOuts, renders all 4 setups
##       with OIDN 2 linear HDR denoising + spectral transport + AgX Punchy (including a real
##       6-element Double Gauss 50mm lens on `hutSanctuary`), renders a causal A/B proof
##       (thick dawn mist + rising bog flood vs clearing sun + low water), and writes the
##       48 kHz spatial swamp sound cue sheet.
import std/[os, strutils, json, monotimes, times, math]
from ../../src/sculpt/denoise import denoise
import ./dagobah_swamp

proc oidnFinish(img: var Image, g: Guides) =
  denoise(img, g)

proc defaultDagobahCuts*(): seq[tuple[setup: DagobahSwampSetup, durationSec: float32]] =
  @[
    (DagobahSwampSetup.establishing, 1.5'f32),
    (DagobahSwampSetup.waterSkim, 1.25'f32),
    (DagobahSwampSetup.canopyShafts, 1.25'f32),
    (DagobahSwampSetup.hutSanctuary, 1.5'f32),
  ]

proc runScout(outDir: string, width, spp, workers: int) =
  createDir(outDir)
  let tBuild0 = getMonoTime()
  let swamp = dagobahSwamp()
  let buildMs = inMilliseconds(getMonoTime() - tBuild0)
  let issues = validateEnvironment(swamp)
  echo "Environment: ", swamp.name, " | build+entropy: ", buildMs, " ms | static pieces: ",
       swamp.staticPieces.len, " | keepOuts: ", swamp.keepOuts.len, " | issues: ", issues.len
  for iss in issues:
    echo "  [", iss.kind, "] ", iss.setupName, ": ", iss.detail

  let cfg = take(width = width, samples = spp, workers = workers, slices = 1)
  var manifest = newJArray()

  let heroFrames = [
    (DagobahSwampSetup.establishing, 12),
    (DagobahSwampSetup.waterSkim, 36),
    (DagobahSwampSetup.hutSanctuary, 18),
    (DagobahSwampSetup.canopyShafts, 20),
  ]
  for (s, frameIdx) in heroFrames:
    let t0 = getMonoTime()
    let comp = swamp.setupComposition(s)
    let rf = expose(comp, frameIdx, cfg, finish = oidnFinish)
    let stem = outDir / ("setup_" & $s)
    writeFrame(rf, stem)
    let elapsedMs = inMilliseconds(getMonoTime() - t0)
    let cam = swamp.setupCameraAt(s, float32(frameIdx) / 24.0'f32)
    echo "Rendered ", $s, " (OIDN+spectral) -> ", stem & ".ppm",
         " (", rf.faces, " tris, ", elapsedMs, " ms)"
    manifest.add %*{
      "setup": $s,
      "frame": frameIdx,
      "file": "setup_" & $s & ".ppm",
      "mm": cam.mm,
      "stop": cam.stop,
      "focusM": cam.focusM,
      "triangles": rf.faces,
      "elapsedMs": elapsedMs,
    }

  # Causal A/B Proof:
  # Causal A: Dense dawn bog fog + higher flood water + warm blazing hearth
  var fogParams = defaultDagobahSwampParams()
  fogParams.mistDensity = 1.65'f32
  fogParams.waterLevel = 0.14'f32
  fogParams.hearthPower = 1.85'f32
  fogParams.sunPower = 0.72'f32
  let fogSwamp = dagobahSwamp(fogParams)
  let tA = getMonoTime()
  let rfA = expose(fogSwamp.setupComposition(DagobahSwampSetup.establishing), 12, cfg, finish = oidnFinish)
  writeFrame(rfA, outDir / "causal_A_heavy_mist_flood")
  echo "Rendered Causal A (heavy mist + flood + warm hearth) -> ", inMilliseconds(getMonoTime() - tA), " ms"

  # Causal B: Clearing afternoon canopy sun + low water exposing mud banks & ferns
  var clearParams = defaultDagobahSwampParams()
  clearParams.mistDensity = 0.45'f32
  clearParams.waterLevel = -0.14'f32
  clearParams.sunPower = 1.65'f32
  clearParams.hearthPower = 0.65'f32
  let clearSwamp = dagobahSwamp(clearParams)
  let tB = getMonoTime()
  let rfB = expose(clearSwamp.setupComposition(DagobahSwampSetup.establishing), 12, cfg, finish = oidnFinish)
  writeFrame(rfB, outDir / "causal_B_clearing_sun_low_water")
  echo "Rendered Causal B (clearing sun + low water) -> ", inMilliseconds(getMonoTime() - tB), " ms"

  let stage = swamp.buildAmbientStage(DagobahSwampSetup.establishing, 6.0'f32)
  writeFile(outDir / "ambient_cues.json", pretty(stage.cueSheet) & "\n")
  writeFile(outDir / "manifest.json", pretty(%*{
    "environment": swamp.name,
    "width": width,
    "samples": spp,
    "spectral": swamp.climate.spectral,
    "entropyRadius": swamp.climate.entropyRadius,
    "issues": issues.len,
    "setups": manifest,
  }) & "\n")

when isMainModule:
  let args = commandLineParams()
  if args.len >= 2 and args[0] == "--scout":
    let width = if args.len >= 3: parseInt(args[2]) else: 960
    let spp = if args.len >= 4: parseInt(args[3]) else: 20
    let workers = if args.len >= 5: parseInt(args[4]) else: 12
    runScout(args[1], width, spp, workers)
  else:
    let swamp = dagobahSwamp()
    film(swamp.multiSetupSequence(defaultDagobahCuts()), args)
