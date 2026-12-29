## Hero Asset Craft & Macro Detail Showcase (`sculpt/asset_craft`).
##
## Renders 960px spectral + OIDN 2 macro & hero frames proving the new
## `sculpt/asset_craft` modeling primitives directly inside all three compiled
## movie environments:
##   1. `macro_chachapoyan_altar`: Cast-gold Fertility Idol with lost-wax filigree
##      crown/ear-spools/pectoral, 3D carved stepped-fret pedestal frieze, mitered
##      mouldings & Mesoamerican solar calendar disc.
##   2. `macro_temple_brazier`: Hand-forged wrought-iron wall brazier with scrolled
##      bracket, riveted hoops, curved cage ribs, glowing coals & charred brands.
##   3. `macro_dagobah_sanctuary`: Mud-hut sanctuary with hand-lashed crooked
##      driftwood doorframe, mullioned round window, hanging brass swamp lantern,
##      hand-thrown clay amphorae, veined 3D taro clusters & floating water lilies.
##   4. `macro_arrakis_thumper`: Hard-surface mechanical Fremen Thumper with 24-flute
##      knurled barrel, hex-bolt brass flanges, live 3D helical coil spring, louvre
##      sand-guard shroud, braided tether cable & displaced sand shock crater.
##   5. `verify_arrakis_ergWide`: Wide Arrakis view verifying zero perimeter seam.
import std/[os, math, strutils, monotimes, times]
import ../../src/sculpt/environment
import ../../src/sculpt/asset_craft
from ../../src/sculpt/denoise import denoise
import ./chachapoyan_temple
import ./dagobah_swamp
import ./arrakis_desert

proc oidnFinish(img: var Image, g: Guides) =
  denoise(img, g)

proc renderMacroCamera[M, S](world: WorldEnvironment[M, S],
                             baseSetup: S,
                             name: string,
                             eye: Point[World], aim: Point[World],
                             mm, stop: float32,
                             sec: float32,
                             outDir: string,
                             width, spp, workers: int,
                             exposureScale = 1.0'f32) =
  let fovDeg = float32(2.0 * radToDeg(arctan(10.125 / float64(mm))))
  let focusM = length(aim.rawVec3 - eye.rawVec3)
  let apertureM = (mm * 0.001'f32) / max(1.0'f32, stop)
  let savedWorld = world
  let frameIdx = int(round(sec * 24.0'f32))
  let comp: Composition = proc(t: Tick): Exposure =
    result = savedWorld.renderSetup(baseSetup, t, localSecOverride = sec)
    let shot = composeShot(t, eye, aim, degrees(fovDeg))
    result.art.camera = shot.art.camera
    result.light.focus = focusM
    result.light.aperture = apertureM
    result.light.exposure = result.light.exposure * exposureScale
  let cfg = take(width = width, samples = spp, workers = workers, slices = 1)
  let t0 = getMonoTime()
  let rf = expose(comp, frameIdx, cfg, finish = oidnFinish)
  writeFrame(rf, outDir / name)
  echo "  rendered ", name, ".ppm (", rf.faces, " tris, ",
       inMilliseconds(getMonoTime() - t0), " ms)"

when isMainModule:
  let args = commandLineParams()
  let outDir = if args.len >= 1: args[0] else: "build/asset_craft"
  let width = if args.len >= 2: parseInt(args[1]) else: 960
  let spp = if args.len >= 3: parseInt(args[2]) else: 20
  let workers = if args.len >= 4: parseInt(args[3]) else: 12
  createDir(outDir)

  echo "=== Building upgraded Trilogy Environments with sculpt/asset_craft ==="
  let t0 = getMonoTime()
  let temple = chachapoyanTemple()
  let swamp = dagobahSwamp()
  let desert = arrakisDesert()
  echo "Built 3 worlds in ", inMilliseconds(getMonoTime() - t0), " ms (pieces: ",
       temple.staticPieces.len, " / ", swamp.staticPieces.len, " / ", desert.staticPieces.len, ")"
  doAssert validateEnvironment(temple).len == 0
  doAssert validateEnvironment(swamp).len == 0
  doAssert validateEnvironment(desert).len == 0

  # 1. Chachapoyan Idol, Filigree Crown, Stepped-Fret Altar & Carved Sun Disc!
  renderMacroCamera(temple, ChachapoyanTempleSetup.idolHero, "macro_chachapoyan_altar",
                    eye = worldPoint(0.58, 1.50, -1.66),
                    aim = worldPoint(0.00, 1.40, -3.30),
                    mm = 38.0'f32, stop = 3.2'f32, sec = 0.6'f32,
                    outDir = outDir, width = width, spp = spp, workers = workers,
                    exposureScale = 1.02'f32)

  # 2. Hand-Forged Wrought-Iron Temple Wall Brazier Macro!
  renderMacroCamera(temple, ChachapoyanTempleSetup.establishing, "macro_temple_brazier",
                    eye = worldPoint(-2.36, 1.98, -0.96),
                    aim = worldPoint(-3.46, 1.80, -1.85),
                    mm = 48.0'f32, stop = 3.2'f32, sec = 0.4'f32,
                    outDir = outDir, width = width, spp = spp, workers = workers,
                    exposureScale = 0.78'f32)

  # 3. Dagobah Mud-Hut Sanctuary (Doorframe, Mullioned Window, Lantern, Amphorae & Flora)!
  renderMacroCamera(swamp, DagobahSwampSetup.hutSanctuary, "macro_dagobah_sanctuary",
                    eye = worldPoint(-1.45, 1.48, -8.25),
                    aim = worldPoint(2.35, 1.02, -13.10),
                    mm = 42.0'f32, stop = 3.2'f32, sec = 0.4'f32,
                    outDir = outDir, width = width, spp = spp, workers = workers,
                    exposureScale = 1.06'f32)

  # 4. Arrakis Mechanical Fremen Thumper Hero Macro (Full assembly: Crater, Bolts, Louvre, Coil Spring & Pull Ring)!
  let tp = thumperGroundPos()
  renderMacroCamera(desert, ArrakisDesertSetup.thumperHero, "macro_arrakis_thumper",
                    eye = worldPoint(tp[0] + 1.18'f32, tp[1] + 0.58'f32, tp[2] + 1.38'f32),
                    aim = worldPoint(tp[0], tp[1] + 0.41'f32, tp[2]),
                    mm = 40.0'f32, stop = 3.5'f32, sec = 0.28'f32,
                    outDir = outDir, width = width, spp = spp, workers = workers,
                    exposureScale = 1.02'f32)

  # 5. Updated wide Arrakis erg check to verify ZERO heroRippleCrest perimeter seam!
  let wideCfg = take(width = width, samples = spp, workers = workers, slices = 1)
  let tWide = getMonoTime()
  let wideComp = desert.setupComposition(ArrakisDesertSetup.ergWide)
  let wideFrame = expose(wideComp, 24, wideCfg, finish = oidnFinish)
  writeFrame(wideFrame, outDir / "verify_arrakis_ergWide")
  echo "  rendered verify_arrakis_ergWide.ppm (", wideFrame.faces, " tris, ",
       inMilliseconds(getMonoTime() - tWide), " ms)"
  echo "Done -> ", outDir
