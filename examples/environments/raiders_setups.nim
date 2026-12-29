## Multi-Setup Programmatic Realism Runner for the Chachapoyan Idol Temple
##
## Modes:
##   raiders_setups --scout <outDir> [width=960] [spp=24] [workers=12]
##       Audits all 4 camera setups against keep-outs & sightlines, renders all 4 setups
##       with OIDN 2 linear HDR denoising + spectral transport + AgX Punchy, renders a
##       causal A/B pair (dry floor + morning sun vs rainwater puddles + shifted afternoon sun),
##       and writes the 48 kHz spatial ambient sound cue sheet.
##   raiders_setups --sequence <outDir> [width=640] [spp=8] [workers=12]
##       Renders a 4-setup continuous-clock cinema edit with OIDN 2 denoising into frames/.
##   raiders_setups <dir> <first> <end> <width> <spp> <workers> <slices>
##       Standard Sculpt film() CLI on the 4-setup continuous edit.
import std/[os, strutils, json, monotimes, times, math]
from ../../src/sculpt/denoise import denoise
import ./chachapoyan_temple

proc defaultCuts*(): seq[tuple[setup: ChachapoyanTempleSetup, durationSec: float32]] =
  @[
    (ChachapoyanTempleSetup.establishing, 1.0'f32),
    (ChachapoyanTempleSetup.trapFloorLow, 1.0'f32),
    (ChachapoyanTempleSetup.oculusShaft, 1.0'f32),
    (ChachapoyanTempleSetup.idolHero, 1.5'f32),
  ]

proc oidnFinish(img: var Image, g: Guides) =
  denoise(img, g)

proc runScout(outDir: string, width, spp, workers: int) =
  createDir(outDir)
  let tBuild0 = getMonoTime()
  let temple = chachapoyanTemple()
  let buildMs = inMilliseconds(getMonoTime() - tBuild0)
  let issues = validateEnvironment(temple)
  echo "Environment: ", temple.name, " | build+entropy: ", buildMs, " ms | static pieces: ",
       temple.staticPieces.len, " | keepOuts: ", temple.keepOuts.len, " | issues: ", issues.len
  for iss in issues:
    echo "  [", iss.kind, "] ", iss.setupName, ": ", iss.detail

  let cfg = take(width = width, samples = spp, workers = workers, slices = 1)
  var manifest = newJArray()

  let heroFrames = [
    (ChachapoyanTempleSetup.establishing, 12),
    (ChachapoyanTempleSetup.idolHero, 42),
    (ChachapoyanTempleSetup.oculusShaft, 18),
    (ChachapoyanTempleSetup.trapFloorLow, 24),
  ]
  for (s, frameIdx) in heroFrames:
    let t0 = getMonoTime()
    let comp = temple.setupComposition(s)
    let rf = expose(comp, frameIdx, cfg, finish = oidnFinish)
    let stem = outDir / ("setup_" & $s)
    writeFrame(rf, stem)
    let elapsedMs = inMilliseconds(getMonoTime() - t0)
    let cam = temple.setupCameraAt(s, float32(frameIdx) / 24.0'f32)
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

  # Causal A/B Proof (NATURALISM.md):
  # Change physical causes only — dry floor + left sun vs flooded puddles + shifted right sun + heavy dust!
  var dryParams = defaultChachapoyanTempleParams()
  dryParams.waterLevel = NaN
  dryParams.sunShiftX = -0.85'f32
  dryParams.dust = 0.70'f32
  let dryTemple = chachapoyanTemple(dryParams)
  let tDry = getMonoTime()
  let rfDry = expose(dryTemple.setupComposition(ChachapoyanTempleSetup.establishing), 12, cfg, finish = oidnFinish)
  writeFrame(rfDry, outDir / "causal_A_dry_west_sun")
  echo "Rendered Causal A (dry floor, west sun) -> ", inMilliseconds(getMonoTime() - tDry), " ms"

  var wetParams = defaultChachapoyanTempleParams()
  wetParams.waterLevel = -0.004'f32
  wetParams.sunShiftX = 1.10'f32
  wetParams.dust = 1.55'f32
  wetParams.torchStrength = 1.65'f32
  let wetTemple = chachapoyanTemple(wetParams)
  let tWet = getMonoTime()
  let rfWet = expose(wetTemple.setupComposition(ChachapoyanTempleSetup.establishing), 12, cfg, finish = oidnFinish)
  writeFrame(rfWet, outDir / "causal_B_flooded_east_sun")
  echo "Rendered Causal B (rainwater puddles, east sun, heavy dust) -> ", inMilliseconds(getMonoTime() - tWet), " ms"

  let stage = temple.buildAmbientStage(ChachapoyanTempleSetup.establishing, 7.0'f32)
  writeFile(outDir / "ambient_cues.json", pretty(stage.cueSheet) & "\n")
  writeFile(outDir / "manifest.json", pretty(%*{
    "environment": temple.name,
    "width": width,
    "samples": spp,
    "spectral": temple.climate.spectral,
    "entropyRadius": temple.climate.entropyRadius,
    "issues": issues.len,
    "setups": manifest,
  }) & "\n")

proc runSequence(outDir: string, width, spp, workers: int) =
  let framesDir = outDir / "frames"
  createDir(framesDir)
  let temple = chachapoyanTemple()
  let issues = validateEnvironment(temple)
  if issues.len > 0:
    for iss in issues:
      echo "  [", iss.kind, "] ", iss.setupName, ": ", iss.detail
    quit "Environment validation failed", 1
  let cuts = defaultCuts()
  var totalSec = 0'f32
  for c in cuts: totalSec += c.durationSec
  let totalFrames = int(totalSec * 24.0'f32)
  let seqShot = temple.multiSetupSequence(cuts)
  let cfg = take(width = width, samples = spp, workers = workers, slices = 1)
  echo "Rendering ", totalFrames, " frames (", totalSec, "s @ 24 fps, OIDN+spectral)..."
  for f in 0..<totalFrames:
    let t0 = getMonoTime()
    let rf = expose(seqShot, f, cfg, finish = oidnFinish)
    let stem = framesDir / align($f, 4, '0')
    writeFrame(rf, stem)
    if (f mod 12) == 0 or f == totalFrames - 1:
      echo "  frame ", f, "/", totalFrames, " (", inMilliseconds(getMonoTime() - t0), " ms)"

when isMainModule:
  let args = commandLineParams()
  if args.len >= 2 and args[0] == "--scout":
    let width = if args.len >= 3: parseInt(args[2]) else: 960
    let spp = if args.len >= 4: parseInt(args[3]) else: 24
    let workers = if args.len >= 5: parseInt(args[4]) else: 12
    runScout(args[1], width, spp, workers)
  elif args.len >= 2 and args[0] == "--sequence":
    let width = if args.len >= 3: parseInt(args[2]) else: 640
    let spp = if args.len >= 4: parseInt(args[3]) else: 8
    let workers = if args.len >= 5: parseInt(args[4]) else: 12
    runSequence(args[1], width, spp, workers)
  else:
    let temple = chachapoyanTemple()
    film(temple.multiSetupSequence(defaultCuts()), args)
