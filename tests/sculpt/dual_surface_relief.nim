## Tests for `dualSurface` noise intrinsics (`fbm`, `ridged`, `voronoi`),
## automatic 3-tap micro-normal `relief` perturbation (CPU + GPU GLSL),
## and the 6 parameterized weathering finishes in `sculpt/palette`.
import std/[math, os, osproc, strutils, tempfiles]
import sculpt/[surface, director, gpu_trace, palette]

# 1. Custom `dualSurface` shaders exercising noise intrinsics and `relief`
dualSurface noisePack:
  let f = fbm(2.5 * x, 2.5 * y, 2.5 * z)
  let r = ridged(3.0 * x, 3.0 * y, 3.0 * z)
  let cell = voronoi(4.0 * x, 4.0 * y, 4.0 * z)
  red = 0.5 + 0.5 * f
  green = r
  blue = cell

dualSurface reliefWave:
  let hBase = 0.008 * fbm(6.0 * x, 6.0 * y, 6.0 * z) +
              0.006 * ridged(12.0 * x, 12.0 * y, 12.0 * z) +
              0.005 * voronoi(10.0 * x, 10.0 * y, 10.0 * z)
  let unusedColorOnly = noise(20.0 * x, 20.0 * y, 20.0 * z)
  relief = hBase
  let peakRead = clamp(0.5 + 20.0 * relief, 0.0, 1.0)
  red = clamp(0.4 + 0.2 * peakRead + 0.05 * unusedColorOnly, 0.0, 1.0)
  green = 0.35
  blue = 0.30
  roughness = 0.45

dualSurface reliefSteep:
  relief = 0.8 * fbm(18.0 * x, 18.0 * y, 18.0 * z) + 0.6 * ridged(25.0 * x, 25.0 * y, 25.0 * z)
  red = 0.5

dualSurface flatNoRelief:
  let c = fbm(4.0 * x, 4.0 * y, 4.0 * z)
  red = clamp(0.5 + 0.2 * c, 0.0, 1.0)
  green = 0.4
  blue = 0.3
  roughness = 0.5

# Compile-time safety checks
static:
  doAssert not compiles(block:
    dualSurface dupRelief:
      relief = 0.001 * x
      relief = 0.002 * y)
  doAssert not compiles(block:
    dualSurface mutableRelief:
      red = 0.5
      relief = 0.002 * red)
  doAssert not compiles(block:
    dualSurface badFbmArity:
      red = fbm(x, y))
  doAssert not compiles(block:
    dualSurface badRidgedArity:
      red = ridged(x))
  doAssert not compiles(block:
    dualSurface badVoronoiArity:
      red = voronoi(x, y))
  doAssert not compiles(block:
    dualSurface readReliefBeforeWrite:
      red = relief
      relief = 0.001 * x)

# 2. Verify `fbm`, `ridged`, `voronoi` ranges and exact CPU parity
block testNoiseIntrinsics:
  doAssert "dualFbm3(" in noisePack.glsl()
  doAssert "dualRidged3(" in noisePack.glsl()
  doAssert "dualVoronoi3(" in noisePack.glsl()

  var fMin = 1e9'f32; var fMax = -1e9'f32
  var rMin = 1e9'f32; var rMax = -1e9'f32
  var vMin = 1e9'f32; var vMax = -1e9'f32
  for ix in -4..4:
    for iy in -3..3:
      for iz in -2..2:
        let lx = float32(ix) * 0.37'f32 + 0.11'f32
        let ly = float32(iy) * 0.41'f32 - 0.19'f32
        let lz = float32(iz) * 0.53'f32 + 0.07'f32
        var resp = SurfaceResponse(normal: Normal[World](vec3(0, 0, 1)))
        noisePack.host(ShadingPoint(local: localPoint(lx, ly, lz), position: worldPoint(lx, ly, lz),
                                    normal: Normal[World](vec3(0, 0, 1))), resp)
        let fExpected = dualFbm3(vec3(2.5'f32 * lx, 2.5'f32 * ly, 2.5'f32 * lz))
        let rExpected = dualRidged3(vec3(3.0'f32 * lx, 3.0'f32 * ly, 3.0'f32 * lz))
        let vExpected = dualVoronoi3(vec3(4.0'f32 * lx, 4.0'f32 * ly, 4.0'f32 * lz))
        doAssert isFinite(fExpected) and fExpected >= -1.0'f32 and fExpected <= 1.0'f32
        doAssert isFinite(rExpected) and rExpected >= 0.0'f32 and rExpected <= 1.0'f32
        doAssert isFinite(vExpected) and vExpected >= 0.0'f32 and vExpected <= 1.0'f32
        doAssert abs(fExpected - fbm3(vec3(2.5'f32 * lx, 2.5'f32 * ly, 2.5'f32 * lz), 4, 0'u32)) < 1e-6'f32
        doAssert abs(rExpected - ridged3(vec3(3.0'f32 * lx, 3.0'f32 * ly, 3.0'f32 * lz), 4, 0'u32)) < 1e-6'f32
        doAssert abs(vExpected - clamp(voronoi3(vec3(4.0'f32 * lx, 4.0'f32 * ly, 4.0'f32 * lz)).dist, 0'f32, 1'f32)) < 1e-6'f32
        doAssert abs(resp.dye[0] - (0.5'f32 + 0.5'f32 * fExpected)) < 1e-6'f32
        doAssert abs(resp.dye[1] - rExpected) < 1e-6'f32
        doAssert abs(resp.dye[2] - vExpected) < 1e-6'f32
        fMin = min(fMin, fExpected); fMax = max(fMax, fExpected)
        rMin = min(rMin, rExpected); rMax = max(rMax, rExpected)
        vMin = min(vMin, vExpected); vMax = max(vMax, vExpected)
  doAssert fMax - fMin > 0.45'f32
  doAssert rMax - rMin > 0.35'f32
  doAssert vMax - vMin > 0.35'f32
  echo "PASS dualSurface noise intrinsics (fbm, ridged, voronoi)"

# 3. Verify `relief` micro-normal perturbation & zero-overhead bypass
block testReliefPerturbation:
  doAssert "dualPerturbNormal(" in reliefWave.glsl()
  doAssert "if (doRelief)" in reliefWave.glsl()
  doAssert "dualPerturbNormal" notin flatNoRelief.glsl()
  doAssert "doRelief" notin flatNoRelief.glsl()

  let geoN = vec3(0'f32, 0'f32, 1'f32)
  var minDotWave = 1.0'f32
  var perturbedCount = 0
  var totalCount = 0
  for ix in -6..6:
    for iy in -6..6:
      let lx = float32(ix) * 0.08'f32
      let ly = float32(iy) * 0.08'f32
      let pt = ShadingPoint(
        position: worldPoint(lx, ly, 0'f32),
        local: localPoint(lx, ly, 0'f32),
        normal: Normal[World](geoN),
        worldToLocal: identity[World, Local](),
      )
      var respWave = SurfaceResponse(normal: Normal[World](geoN))
      reliefWave.host(pt, respWave)
      let nw = respWave.normal.rawVec3
      doAssert isFinite(nw)
      doAssert abs(length(nw) - 1.0'f32) < 1e-4'f32
      let dw = dot(nw, geoN)
      doAssert dw >= 0.08'f32, "Perturbed normal inverted below hemisphere clamp: " & $dw
      if dw < 0.995'f32: inc perturbedCount
      minDotWave = min(minDotWave, dw)

      # Steep extreme relief must NEVER flip below 0.08
      var respSteep = SurfaceResponse(normal: Normal[World](geoN))
      reliefSteep.host(pt, respSteep)
      let ns = respSteep.normal.rawVec3
      doAssert isFinite(ns)
      doAssert abs(length(ns) - 1.0'f32) < 1e-4'f32
      let ds = dot(ns, geoN)
      doAssert ds >= 0.08'f32, "Steep relief normal flipped: " & $ds

      # No-relief shader must leave normal strictly untouched
      var respFlat = SurfaceResponse(normal: Normal[World](geoN))
      flatNoRelief.host(pt, respFlat)
      doAssert length(respFlat.normal.rawVec3 - geoN) < 1e-7'f32
      inc totalCount

  doAssert minDotWave < 0.995'f32 and minDotWave >= 0.08'f32
  doAssert perturbedCount > totalCount div 2

  # Render a flat quad with `reliefWave` and verify guides.normal varies across pixels
  var sc = composeShot(Tick(0), worldPoint(0, 0, 1.6), worldPoint(0, 0, 0), degrees(45))
  let quad = patch(1, 1, proc(u, v: float32): Point[Local] = localPoint(u - 0.5'f32, v - 0.5'f32, 0'f32))
  let reliefFinish = enamel(vec3(0.4'f32, 0.35'f32, 0.3'f32), metal = 0.0'f32, roughness = 0.45'f32).withSurface(reliefWave)
  sc.art.put(root(), "relief_quad", quad, reliefFinish)
  sc.light = meshLights(0)
  var guides: Guides
  let img = render(sc.art, 48, 48, sc.light, 1, 1, true, guides = addr guides)
  var tiltedPix = 0
  var hitPix = 0
  for i, lbl in img.labels:
    if lbl == 0: continue
    inc hitPix
    let n = guides.normal[i]
    doAssert isFinite(n)
    let d = dot(n, geoN)
    doAssert d >= 0.08'f32
    if d < 0.995'f32: inc tiltedPix
  doAssert hitPix > 400 and tiltedPix > hitPix div 2
  echo "PASS dualSurface relief micro-normal perturbation (minDot=", minDotWave, ", tilted=", tiltedPix, "/", hitPix, ")"

# 4. Verify all 6 promoted weathering finishes in `sculpt/palette`
block testSixWeatheringFinishes:
  let finishes = [
    ("chippedEnamel", chippedEnamel()),
    ("brickMasonry", brickMasonry()),
    ("steelTreadplate", steelTreadplate()),
    ("weatheredConcrete", weatheredConcrete(damp = 0.25'f32, scuff = 0.40'f32, frost = 0.20'f32)),
    ("alpineRockSnow", alpineRockSnow()),
    ("heatBluedExhaust", heatBluedExhaust()),
  ]
  # Parameter validation checks
  for checkBad in [
    proc() = discard chippedEnamel(wear = 1.5'f32),
    proc() = discard brickMasonry(mortarDepth = -0.01'f32),
    proc() = discard steelTreadplate(oil = -0.1'f32),
    proc() = discard weatheredConcrete(frost = 2.0'f32),
    proc() = discard alpineRockSnow(snowLine = 1.2'f32),
    proc() = discard heatBluedExhaust(soot = -0.2'f32),
  ]:
    var caught = false
    try: checkBad()
    except ValueError: caught = true
    doAssert caught

  let geoN = vec3(0'f32, 0'f32, 1'f32)
  for (name, fin) in finishes:
    doAssert fin.shader != nil and fin.program.glsl != nil
    doAssert fin.program.independentOfUV, name & " should be independentOfUV"
    doAssert "dualPerturbNormal(" in fin.program.glsl(), name & " must emit relief perturbation"
    var minDot = 1.0'f32
    var minLum = 1e9'f32; var maxLum = -1e9'f32
    for ix in -5..5:
      for iy in -5..5:
        let lx = float32(ix) * 0.073'f32
        let ly = float32(iy) * 0.067'f32
        let lz = float32(ix - iy) * 0.019'f32
        let pt = ShadingPoint(
          position: worldPoint(lx, ly, lz),
          local: localPoint(lx, ly, lz),
          normal: Normal[World](geoN),
          worldToLocal: identity[World, Local](),
          params: fin.params,
          facing: 1.0'f32,
        )
        var resp = fin.baseResponse(geoN, 1.0'f32, 0.5'f32, 0.5'f32, Tick(0))
        fin.shader(pt, resp)
        doAssert isFinite(resp.dye) and min(resp.dye[0], min(resp.dye[1], resp.dye[2])) >= 0'f32
        doAssert resp.roughness >= 0'f32 and resp.roughness <= 1'f32
        doAssert resp.metal >= 0'f32 and resp.metal <= 1'f32
        doAssert resp.coat >= 0'f32 and resp.coat <= 1'f32
        doAssert resp.coatRoughness >= 0'f32 and resp.coatRoughness <= 1'f32
        let n = resp.normal.rawVec3
        doAssert isFinite(n) and abs(length(n) - 1.0'f32) < 1e-4'f32
        let d = dot(n, geoN)
        doAssert d >= 0.08'f32, name & " flipped normal: " & $d
        minDot = min(minDot, d)
        let lum = 0.2126'f32 * resp.dye[0] + 0.7152'f32 * resp.dye[1] + 0.0722'f32 * resp.dye[2]
        minLum = min(minLum, lum); maxLum = max(maxLum, lum)
    doAssert minDot < 0.995'f32, name & " did not visibly perturb normals (minDot=" & $minDot & ")"
    doAssert maxLum - minLum > 0.005'f32, name & " lacked surface tonal variation"

  # Render all 6 finishes together in a CPU shot to verify end-to-end studio validation
  var sc = composeShot(Tick(0), worldPoint(0, 0.6, 4.2), worldPoint(0, 0.3, 0), degrees(42))
  let tile = blockMesh(vec3(0.55'f32, 0.55'f32, 0.15'f32))
  for idx, item in finishes:
    let col = float32(idx mod 3) - 1.0'f32
    let row = float32(idx div 3)
    sc.art.put(root(), item[0], tile, item[1], moveBy(col * 0.75'f32, row * 0.75'f32, 0'f32))
  sc.light = atelier()
  let img = render(sc.art, 64, 48, sc.light, 1, 1, true)
  var hits = 0
  for i, lbl in img.labels:
    if lbl > 0'u32:
      inc hits
      doAssert isFinite(img.rgba[i][0]) and isFinite(img.rgba[i][1]) and isFinite(img.rgba[i][2])
  doAssert hits > 200
  echo "PASS all 6 palette weathering finishes (CPU shading + relief + render)"

# 5. Validate generated GLSL compute shader via `glslangValidator -S comp` (0 errors, 0 warnings)
block testGlslValidation:
  let programs = [
    noisePack,
    reliefWave,
    reliefSteep,
    flatNoRelief,
    chippedEnamel().program,
    brickMasonry().program,
    steelTreadplate().program,
    weatheredConcrete().program,
    alpineRockSnow().program,
    heatBluedExhaust().program,
  ]
  var dualCases = ""
  for i, prog in programs:
    dualCases.add "case " & $(i + 1) & ": {\n" & prog.glsl() & "break; }\n"

  let fullGlsl = buildPathTracerGlsl(dualCases = dualCases)
  doAssert "dualFbm3(" in fullGlsl
  doAssert "dualRidged3(" in fullGlsl
  doAssert "dualVoronoi3(" in fullGlsl
  doAssert "dualPerturbNormal(" in fullGlsl
  doAssert "bool doRelief" in fullGlsl

  let validator = findExe("glslangValidator")
  doAssert validator.len > 0, "glslangValidator not found on PATH"
  let tmpDir = createTempDir("dual_surface_relief_glsl_", "")
  defer: removeDir(tmpDir)
  let compPath = tmpDir / "path_tracer_relief.comp"
  writeFile(compPath, fullGlsl)
  let (outText, exitCode) = execCmdEx(quoteShell(validator) & " -S comp " & quoteShell(compPath))
  if exitCode != 0:
    echo "glslangValidator failed:\n", outText
  doAssert exitCode == 0, "glslangValidator reported errors"
  doAssert "WARNING" notin outText.toUpperAscii, "glslangValidator reported warnings:\n" & outText
  doAssert "ERROR" notin outText.toUpperAscii, "glslangValidator reported errors:\n" & outText
  echo "PASS glslangValidator -S comp (0 errors, 0 warnings across 10 dualSurface programs)"

echo "ALL PASS dual_surface_relief"
