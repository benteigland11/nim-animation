## Pass #2 Material Unification & CPU/GPU Parity Verification:
## - New `dualSurface` intrinsics (`normalX/Y/Z`, `sheen`, `pow`, `atan2`, `fract`,
##   `saturate`, `step`, `mix`, `smoothstep`, `voronoiCell`) & compile-time guards.
## - Public `stackSurface` combinator (`independentOfUV`, `readsVarying`, chained relief).
## - Full `dualSurface` (`program.glsl != nil`) parity across `craftMaterial` (18 presets),
##   `livedin` glazes, `room_dsl` salon materials, and `craft` architectural palette.
## - Zero `"centre-sampled callbacks"` fallback on an entire `architecturalRoom` salon.
## - Full `glslangValidator -S comp` validation (0 errors, 0 warnings) of every generated shader.
import std/[math, os, osproc, strutils, tempfiles]
import ../../src/sculpt/[api, surface, director, gpu_trace, render_device,
                         craft, craft_materials, livedin, room_dsl]

# 1. Exercise every new `dualSurface` input, output, and intrinsic
dualSurface intrinsicBench:
  let up = saturate(normalY)
  let ang = atan2(x, z)
  let cell = voronoiCell(x * 12, y * 12, z * 12)
  let frac = fract(cell * 17.3)
  let p = pow(up, 2.0)
  let s = step(0.4, frac)
  let sm = smoothstep(0.1, 0.9, up)
  let f2 = fbm2(x * 3, y * 3, z * 3)
  let r2 = ridged2(x * 5, y * 5, z * 5)
  let v2 = voronoi2(x * 8, y * 8, 2.0)
  let v2c = voronoi2Cell(x * 8, y * 8, 2.0)
  relief = 0.001 * sin(ang) * fbm(x * 4, y * 4, z * 4)
  red = mix(0.2, 0.8, clamp(p * 0.5 + s * 0.3 + sm * 0.2 + 0.01 * (f2 + r2 + v2 + v2c), 0.0, 1.0))
  green = clamp(0.3 + 0.4 * abs(normalX), 0.0, 1.0)
  blue = clamp(0.25 + 0.5 * abs(normalZ), 0.0, 1.0)
  sheen = clamp(0.3 + 0.5 * sm, 0.0, 1.0)

material stationaryPairedCheck:
  stationary
  base:
    albedo = vec3(0.4, 0.4, 0.4)
    roughness = 0.6
    sheen = 0.4
  paired:
    let cr = saturate(varyingY)
    red = mix(0.4, 0.2, cr)
    green = mix(0.4, 0.2, cr)
    blue = mix(0.4, 0.2, cr)
    sheen = clamp(0.4 * (1.0 - cr * 0.5), 0.0, 1.0)

# 2. `stackSurface` with chained relief + `readsVarying` + `independentOfUV`
dualSurface stackUnder:
  relief = 0.015 * x
  red = 0.5
  green = 0.4
  blue = 0.3

dualSurface stackOver:
  let cr = saturate(varyingY)
  let tilt = saturate(normalX)
  red = mix(red, 0.1 + 0.5 * tilt, cr)
  roughness = clamp(roughness + 0.2 * cr, 0.05, 0.95)

const stackedProg = stackSurface(stackUnder, stackOver)

dualSurface opacityWriter:
  opacity = clamp(0.25 + 0.5 * u, 0.0, 1.0)
  red = 0.4

dualSurface tissueWriter:
  sss = 0.8
  deepRed = 0.003
  red = 0.5

const stackedWithOpacity = stackSurface(stackUnder, opacityWriter)
const stackedWithTissue = stackSurface(stackUnder, tissueWriter)

# Compile-time safety checks
static:
  doAssert stackedProg.independentOfUV
  doAssert stackedProg.readsVarying
  doAssert not stackedProg.writesOpacity
  doAssert not stackedProg.writesTissue
  doAssert not intrinsicBench.writesOpacity
  doAssert not intrinsicBench.writesTissue
  doAssert opacityWriter.writesOpacity and not opacityWriter.writesTissue
  doAssert tissueWriter.writesTissue and not tissueWriter.writesOpacity
  doAssert stackedWithOpacity.writesOpacity and not stackedWithOpacity.writesTissue
  doAssert stackedWithTissue.writesTissue and not stackedWithTissue.writesOpacity
  doAssert not compiles(block:
    dualSurface badFbm2:
      red = fbm2(x, y))
  doAssert not compiles(block:
    dualSurface badRidged2:
      red = ridged2(x, y))
  doAssert not compiles(block:
    dualSurface badVoronoi2:
      red = voronoi2(x, y))
  doAssert not compiles(block:
    dualSurface badVoronoi2Cell:
      red = voronoi2Cell(x, y))
  doAssert not compiles(block:
    dualSurface badPow:
      red = pow(x))
  doAssert not compiles(block:
    dualSurface badAtan2:
      red = atan2(x))
  doAssert not compiles(block:
    dualSurface badStep:
      red = step(x))
  doAssert not compiles(block:
    dualSurface badMix:
      red = mix(x, y))
  doAssert not compiles(block:
    dualSurface badFract:
      red = fract(x, y))
  doAssert not compiles(block:
    dualSurface badSaturate:
      red = saturate(x, y))
  doAssert not compiles(block:
    dualSurface badVoronoiCell:
      red = voronoiCell(x, y))
  doAssert not compiles(block:
    dualSurface writeNormalY:
      normalY = 0.5)
  doAssert not compiles(block:
    material badStationaryPaired:
      stationary
      paired:
        red = facing)

# Guarded math parity checks (no NaNs on boundary inputs)
doAssert dualPow(0.0'f32, 2.0'f32) == 0.0'f32
doAssert dualPow(-1.0'f32, 2.5'f32) == 0.0'f32
doAssert dualPow(0.0'f32, 0.0'f32) == 1.0'f32
doAssert abs(dualPow(0.5'f32, 2.0'f32) - 0.25'f32) < 1e-6'f32
doAssert dualAtan2(0.0'f32, 0.0'f32) == 0.0'f32
doAssert dualStep(0.5'f32, 0.49'f32) == 0.0'f32
doAssert dualStep(0.5'f32, 0.50'f32) == 1.0'f32
doAssert abs(dualFract(3.75'f32) - 0.75'f32) < 1e-6'f32
doAssert isFinite(dualVoronoiCell(vec3(1.2'f32, -0.7'f32, 3.4'f32)))
doAssert abs(dualFbm2(vec3(1.2'f32, -0.7'f32, 3.4'f32)) - fbm3(vec3(1.2'f32, -0.7'f32, 3.4'f32), 2, 0'u32)) < 1e-6'f32
doAssert abs(dualRidged2(vec3(1.2'f32, -0.7'f32, 3.4'f32)) - ridged3(vec3(1.2'f32, -0.7'f32, 3.4'f32), 2, 0'u32)) < 1e-6'f32
doAssert abs(dualFbm3(vec3(1.2'f32, -0.7'f32, 3.4'f32)) - fbm3(vec3(1.2'f32, -0.7'f32, 3.4'f32), 4, 0'u32)) < 1e-6'f32
doAssert abs(dualRidged3(vec3(1.2'f32, -0.7'f32, 3.4'f32)) - ridged3(vec3(1.2'f32, -0.7'f32, 3.4'f32), 4, 0'u32)) < 1e-6'f32
doAssert dualVoronoi2(vec3(1.2'f32, -0.7'f32, 3.4'f32)) in 0.0'f32..1.0'f32
doAssert dualVoronoi2Cell(vec3(1.2'f32, -0.7'f32, 3.4'f32)) in 0.0'f32..1.0'f32

block testIntrinsicAndStack:
  let baseSheen = enamel(vec3(0.5, 0.5, 0.5), metal = 0, roughness = 0.7, sheen = 0.6).withSurface(intrinsicBench)
  doAssert baseSheen.program.glsl != nil and baseSheen.sheen == 0.6'f32
  var resp = baseSheen.baseResponse(vec3(0, 1, 0), 0.9'f32, 0.5'f32, 0.5'f32, Tick(0))
  baseSheen.shader(ShadingPoint(position: worldPoint(0.2, 0.3, 0.4), local: localPoint(0.2, 0.3, 0.4),
                                normal: Normal[World](vec3(0, 1, 0)), worldToLocal: identity[World, Local]()), resp)
  doAssert isFinite(resp.dye) and resp.sheen > 0.7'f32

  let sp = stationaryPairedCheck()
  doAssert sp.stationaryShader == sp.shader
  doAssert sp.program.glsl != nil and sp.program.independentOfUV and sp.program.readsVarying

  var sr = SurfaceResponse(dye: vec3(0.5, 0.4, 0.3), roughness: 0.4, normal: Normal[World](vec3(0, 1, 0)))
  stackedProg.host(ShadingPoint(position: worldPoint(0.1, 0.0, 0.0), local: localPoint(0.1, 0.0, 0.0),
                                normal: Normal[World](vec3(0, 1, 0)), worldToLocal: identity[World, Local](),
                                varying: vec3(0.0, 1.0, 0.0)), sr)
  doAssert sr.normal.rawVec3[0] < -0.005'f32, "stackUnder relief should tilt normal"
  doAssert sr.roughness > 0.55'f32, "stackOver should read varyingY"

  # Verify `skipRelief = true` skips micro-normal taps while keeping exact albedo/roughness
  var srSkip = SurfaceResponse(dye: vec3(0.5, 0.4, 0.3), roughness: 0.4, normal: Normal[World](vec3(0, 1, 0)))
  stackedProg.host(ShadingPoint(position: worldPoint(0.1, 0.0, 0.0), local: localPoint(0.1, 0.0, 0.0),
                                normal: Normal[World](vec3(0, 1, 0)), worldToLocal: identity[World, Local](),
                                varying: vec3(0.0, 1.0, 0.0), skipRelief: true), srSkip)
  doAssert abs(srSkip.normal.rawVec3[0]) < 1e-6'f32, "skipRelief=true must keep unperturbed normal"
  doAssert abs(srSkip.roughness - sr.roughness) < 1e-6'f32, "skipRelief=true must preserve roughness"
  echo "PASS dualSurface intrinsics, sheen, stationary paired, skipRelief, and stackSurface"

# 3. Verify ALL 18 `craftMaterial` presets, `livedin` glazes, `room_dsl`, and `craft` palette
var uniquePrograms: seq[SurfaceProgram]
proc registerProg(fin: Finish, label: string, requireProgram = true) =
  if fin.shader == nil:
    doAssert not requireProgram, label & " unexpectedly had nil shader"
    return
  doAssert fin.program.glsl != nil, label & " is missing GPU GLSL program"
  doAssert fin.program.host == fin.shader, label & " program.host != shader"
  doAssert fin.program.independentOfUV, label & " should be independentOfUV"
  for existing in uniquePrograms:
    if existing.glsl == fin.program.glsl:
      return
  uniquePrograms.add fin.program

uniquePrograms.add intrinsicBench
uniquePrograms.add stackedProg
registerProg(stationaryPairedCheck(), "stationaryPairedCheck")

let allCraftPresets = [
  ("rodinVerdigrisBronze", rodinVerdigrisBronze()),
  ("hammeredRepousseCopper", hammeredRepousseCopper()),
  ("emeraldMajolicaGlaze", emeraldMajolicaGlaze()),
  ("cobaltDelftMajolica", cobaltDelftMajolica()),
  ("verdeAlpiMarble", verdeAlpiMarble()),
  ("neroMarquinaMarble", neroMarquinaMarble()),
  ("imperialRedPorphyry", imperialRedPorphyry()),
  ("burledFrenchWalnut", burledFrenchWalnut()),
  ("crimsonSilkVelvet", crimsonSilkVelvet()),
  ("royalGoldDamask", royalGoldDamask()),
  ("tuftedOxbloodLeather", tuftedOxbloodLeather()),
  ("cathedralJewelGlass", cathedralJewelGlass()),
  ("cloisonneEnamelBronze", cloisonneEnamelBronze()),
  ("mossyGardenMarble", mossyGardenMarble()),
  ("gildedAntiqueBoleGold", gildedAntiqueBoleGold()),
  ("crackedBrazierEmbers", crackedBrazierEmbers()),
  ("weatheredForgedIron", weatheredForgedIron()),
  ("sandblastedDesertSteel", sandblastedDesertSteel()),
]
for (name, fin) in allCraftPresets:
  registerProg(fin, name)
  doAssert fin.program.readsVarying, name & " should set readsVarying = true"
  doAssert "dualPerturbNormal(" in fin.program.glsl(), name & " should emit GPU relief perturbation"

for (name, fin) in [
  ("agedGlaze", agedGlaze()),
  ("inkGlaze", inkGlaze()),
  ("parisianCreamPorcelain", parisianCreamPorcelain()),
  ("cafeBrushedSilver", cafeBrushedSilver()),
  ("warmVaultPlaster", warmVaultPlaster()),
  ("goldenCroissantCrust", goldenCroissantCrust()),
  ("cafeLinenCloth", cafeLinenCloth()),
  ("drapedWindowLinen", drapedWindowLinen()),
  ("craftCarvedTrim", craftCarvedTrim()),
  ("craftGildedBronze", craftGildedBronze()),
  ("craftForgedIron", craftForgedIron()),
  ("craftDarkMortar", craftDarkMortar()),
]:
  registerProg(fin, name)

doAssert "dualAtan2(" in agedGlaze().program.glsl()
doAssert "dualVoronoi2Cell(" in agedGlaze().program.glsl()
doAssert "dualPlates(" in agedGlaze().program.glsl()
doAssert not agedGlaze().program.writesOpacity and not agedGlaze().program.writesTissue
doAssert not imperialRedPorphyry().program.writesOpacity and not imperialRedPorphyry().program.writesTissue
doAssert clearBistroGlass().shader == nil, "Pure-base clearBistroGlass should need no callback"
doAssert richEspressoFoam().shader == nil, "Pure-base richEspressoFoam should need no callback"

let pal = makeCraftPalette(baroqueMuseumStyle())
for (name, fin) in [
  ("pal.arch.stone", pal.arch.stone),
  ("pal.arch.trimStone", pal.arch.trimStone),
  ("pal.arch.wood", pal.arch.wood),
  ("pal.arch.shutterWood", pal.arch.shutterWood),
  ("pal.arch.iron", pal.arch.iron),
  ("pal.arch.brass", pal.arch.brass),
  ("pal.arch.slate", pal.arch.slate),
  ("pal.arch.glass", pal.arch.glass),
  ("pal.mortar", pal.mortar),
  ("pal.marble", pal.marble),
  ("pal.gilded", pal.gilded),
  ("pal.plaster", pal.plaster),
]:
  registerProg(fin, name)

echo "PASS ", uniquePrograms.len, " deduplicated dualSurface programs registered across craft_materials, livedin, room_dsl & craft"

# 4. Build a complete Baroque salon (`architecturalRoom` + cafe table + alcove + glazes) and verify zero callback fallback!
architecturalRoom gpuParitySalon:
  style = baroqueMuseumStyle()
  size = (7.4.m, 8.6.m, 4.8.m)
  ceiling = ckGroinVault
  vaultBays = 2
  chandelier = true
  floor = fkInlaidMarble
  tileSize = 0.62.m
  wall left: frenchArchWindows(count = 2, drapes = true, streetBackdrop = false)
  wall back: walnutBoiserie(mirror = true, mezzanine = true, sconces = true)
  wall right: fireplaceMantel(sconces = true)
  wall rear: enclosedPlaster()

block testSalonGpuLimitations:
  var art: Sculpture
  let r = root().child("gpu_salon", moveBy(0, 0, 0))
  art.gpuParitySalon(r)
  art.dressCafeTable(r.child("table", moveBy(0, 0, 0.5)), baroqueMuseumStyle(), seed = 42'u32, chairs = 2, hasFlowers = true)
  art.dressSalonAlcove(r.child("alcove", moveBy(-2.0, 0, -2.0)), baroqueMuseumStyle(), rodinVerdigrisBronze(), seed = 99'u32)
  art.put(r, "cup_aged", blockMesh(vec3(0.08, 0.08, 0.08)), agedGlaze(), moveBy(0.3, 0.78, 0.5))
  art.put(r, "cup_ink", blockMesh(vec3(0.08, 0.08, 0.08)), inkGlaze(), moveBy(0.45, 0.78, 0.5))
  var callbackPieces: seq[string]
  for p in art.pieces:
    if p.finish.shader != nil and p.finish.program.glsl == nil:
      callbackPieces.add string(p.id)
    elif p.finish.program.glsl != nil:
      var seen = false
      for existing in uniquePrograms:
        if existing.glsl == p.finish.program.glsl:
          seen = true
          break
      if not seen:
        uniquePrograms.add p.finish.program
  doAssert callbackPieces.len == 0, "Found CPU-only callback pieces in salon: " & callbackPieces.join(", ")
  let limits = art.gpuLimitations(meshLights(2))
  doAssert "centre-sampled callbacks" notin limits, "Unexpected GPU callback fallback: " & limits
  echo "PASS full architecturalRoom salon (", art.pieces.len, " pieces): zero GPU callback fallback (limits='", limits, "')"

# 5. Validate ALL generated GLSL shaders together via `glslangValidator -S comp` (0 errors, 0 warnings)
block testAllGlslValid:
  var dualCases = ""
  for i, prog in uniquePrograms:
    dualCases.add "case " & $(i + 1) & ": {\n" & prog.glsl() & "break; }\n"
  let fullGlsl = buildPathTracerGlsl(dualCases = dualCases)
  doAssert "dualPow(" in fullGlsl
  doAssert "dualAtan2(" in fullGlsl
  doAssert "dualVoronoiCell(" in fullGlsl
  doAssert "dualVoronoi2(" in fullGlsl
  doAssert "dualVoronoi2Cell(" in fullGlsl
  doAssert "dualFbm2(" in fullGlsl
  doAssert "dualRidged2(" in fullGlsl
  doAssert "dualWritesOpacity(" in fullGlsl
  doAssert "inout float sheen" in fullGlsl

  let validator = findExe("glslangValidator")
  doAssert validator.len > 0, "glslangValidator not found on PATH"
  let tmpDir = createTempDir("material_unification_glsl_", "")
  defer: removeDir(tmpDir)
  let compPath = tmpDir / "path_tracer_unified.comp"
  writeFile(compPath, fullGlsl)
  let (outText, exitCode) = execCmdEx(quoteShell(validator) & " -S comp " & quoteShell(compPath))
  if exitCode != 0:
    echo "glslangValidator failed:\n", outText
  doAssert exitCode == 0, "glslangValidator reported errors"
  doAssert "WARNING" notin outText.toUpperAscii, "glslangValidator reported warnings:\n" & outText
  doAssert "ERROR" notin outText.toUpperAscii, "glslangValidator reported errors:\n" & outText
  echo "PASS glslangValidator -S comp (0 errors, 0 warnings across ", uniquePrograms.len, " unified shaders)"

echo "ALL PASS material_unification"
