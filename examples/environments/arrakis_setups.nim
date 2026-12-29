## Multi-Setup Programmatic Realism Runner for Arrakis Desert ("Dune")
import std/[os, strutils, json, monotimes, times, math]
from ../../src/sculpt/denoise import denoise
import ./arrakis_desert

proc oidnFinish(img: var Image, g: Guides) =
  denoise(img, g)

proc runScout(outDir: string, width, spp, workers: int) =
  createDir(outDir)
  let tBuild0 = getMonoTime()
  let desert = arrakisDesert()
  let buildMs = inMilliseconds(getMonoTime() - tBuild0)
  let issues = validateEnvironment(desert)
  echo "Environment: ", desert.name, " | build+entropy: ", buildMs, " ms | static pieces: ",
       desert.staticPieces.len, " | keepOuts: ", desert.keepOuts.len, " | issues: ", issues.len
  for iss in issues:
    echo "  [", iss.kind, "] ", iss.setupName, ": ", iss.detail

  let cfg = take(width = width, samples = spp, workers = workers, slices = 1)
  var manifest = newJArray()

  let heroFrames = [
    (ArrakisDesertSetup.thumperHero, 32),  # rack focus landed sharp on pounding Fremen thumper!
    (ArrakisDesertSetup.ergWide, 24),      # sweeping Villeneuve wide over S-curve star-dune erg
    (ArrakisDesertSetup.slipFaceLow, 18),  # razor-edge slip-face skim
    (ArrakisDesertSetup.sietchRidge, 18),  # high ridge panorama past yardang monolith
  ]
  for (s, frameIdx) in heroFrames:
    let t0 = getMonoTime()
    let comp = desert.setupComposition(s)
    let rf = expose(comp, frameIdx, cfg, finish = oidnFinish)
    let stem = outDir / ("setup_" & $s)
    writeFrame(rf, stem)
    let elapsedMs = inMilliseconds(getMonoTime() - t0)
    let cam = desert.setupCameraAt(s, float32(frameIdx) / 24.0'f32)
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
  # Causal A: Calm crystal-clear morning desert (low wind, minimal dust haze)
  var calmP = defaultArrakisDesertParams()
  calmP.dust = 0.25'f32
  calmP.windSpeed = 0.55'f32
  calmP.sunPower = 1.15'f32
  let calmDesert = arrakisDesert(calmP)
  let tA = getMonoTime()
  let rfA = expose(calmDesert.setupComposition(ArrakisDesertSetup.ergWide), 24, cfg, finish = oidnFinish)
  writeFrame(rfA, outDir / "causal_A_calm_clear_desert")
  echo "Rendered Causal A (calm clear desert) -> ", inMilliseconds(getMonoTime() - tA), " ms"

  # Causal B: Surging Coriolis sandstorm (heavy amber dust veil, 3x wind saltation, darker sun)
  var stormP = defaultArrakisDesertParams()
  stormP.dust = 2.65'f32
  stormP.windSpeed = 4.6'f32
  stormP.sunPower = 0.72'f32
  stormP.saltationCount = 15000
  let stormDesert = arrakisDesert(stormP)
  let tB = getMonoTime()
  let rfB = expose(stormDesert.setupComposition(ArrakisDesertSetup.ergWide), 24, cfg, finish = oidnFinish)
  writeFrame(rfB, outDir / "causal_B_coriolis_sandstorm")
  echo "Rendered Causal B (Coriolis sandstorm) -> ", inMilliseconds(getMonoTime() - tB), " ms"

  writeFile(outDir / "manifest.json", pretty(%*{
    "environment": desert.name,
    "width": width,
    "samples": spp,
    "spectral": desert.climate.spectral,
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
    let desert = arrakisDesert()
    film(desert.setupComposition(ArrakisDesertSetup.ergWide), args)
