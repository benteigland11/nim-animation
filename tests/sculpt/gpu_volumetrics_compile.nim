## Verify native GPU volumetric packing (LightGrid + aerial extinction),
## GPU capability reporting, built-in GLSL raymarching generation, and
## FinalRender postLinear / multi-slice / overlay composition.
import std/[os, strutils, math, tempfiles]
import sculpt/[finalrender, render_device, gpu_trace]

template rejects(body: untyped) =
  block:
    var caught = false
    try: body
    except ValueError: caught = true
    doAssert caught

# 1. packGpuAirGrid with mist + puff + lamp + sunScatter + extinction + hazeStart
block packVolumetrics:
  var sky = meshLights(1)
  sky.sun = sunlight(worldDirection(0.4, 0.7, 0.5), vec3(4.0, 3.6, 3.0), degrees(1.0))
  sky.extinction = vec3(0.012, 0.018, 0.026)
  sky.hazeStart = 12.5'f32
  sky.air = mist(worldPoint(-4, 0, -4), worldPoint(4, 3, 4), 0.18'f32,
                 vec3(0.05, 0.07, 0.10), resolution = [8, 6, 8],
                 step = metres(0.25), albedo = 0.85'f32)
  sky.air.sunScatter = 0.65'f32
  sky.air.puff(worldPoint(0, 1.5, 0), metres(1.8), 1.2'f32, glow = vec3(0.4, 0.25, 0.1))
  sky.air.pointLight(worldPoint(1.5, 1.8, 0.5), vec3(3.0, 2.2, 1.4), metres(0.15))

  let packed = packGpuAirGrid(sky, Tick(0), g = 0.35'f32)
  doAssert packed.active
  doAssert packed.bounded and packed.hasExtinction
  doAssert packed.nx == 8 and packed.ny == 6 and packed.nz == 8
  doAssert packed.voxels.len == 8 * 6 * 8
  doAssert packed.lo == vec3(-4, 0, -4) and packed.hi == vec3(4, 3, 4)
  doAssert abs(packed.step - 0.25'f32) < 1e-6'f32
  doAssert abs(packed.albedo - 0.85'f32) < 1e-6'f32
  doAssert abs(packed.g - 0.35'f32) < 1e-6'f32
  doAssert abs(packed.sunScatter - 0.65'f32) < 1e-6'f32
  doAssert packed.extinction == vec3(0.012, 0.018, 0.026)
  doAssert abs(packed.hazeStart - 12.5'f32) < 1e-6'f32

  # Verify header matches fields exactly
  doAssert packed.header.extinctionHaze == [0.012'f32, 0.018, 0.026, 12.5]
  doAssert packed.header.lowStep == [-4'f32, 0, -4, 0.25]
  doAssert packed.header.highAlbedo == [4'f32, 3, 4, 0.85]
  doAssert abs(packed.header.scaleG[3] - 0.35'f32) < 1e-6'f32
  doAssert packed.header.dimsBase == [8'u32, 6'u32, 8'u32, 0'u32]
  doAssert abs(packed.header.meta[0] - 0.65'f32) < 1e-6'f32
  doAssert packed.header.meta[1] == 1'f32 and packed.header.meta[2] == 1'f32

  # Verify non-zero voxel densities and puff peak > base mist extinction
  var nonZero = 0
  var maxSigma = 0'f32
  var maxRad = 0'f32
  for v in packed.voxels:
    doAssert isFinite(v)
    if v[3] > 0'f32: inc nonZero
    maxSigma = max(maxSigma, v[3])
    maxRad = max(maxRad, max(v[0], max(v[1], v[2])))
  doAssert nonZero == packed.voxels.len
  doAssert maxSigma > 0.5'f32, "expected puff density above base mist extinction"
  doAssert maxRad > 0.05'f32, "expected non-zero in-scattering/emission radiance"

  # Verify SSBO packing into GpuEmitter array + GpuParams
  var emitters = @[GpuEmitter(), GpuEmitter()] # simulate 2 existing emitters/lamps
  var params: GpuParams
  packed.appendGpuAirGrid(emitters, params)
  doAssert params.airGridDimsBase == [8'u32, 6'u32, 8'u32, 2'u32]
  doAssert emitters.len == 2 + (packed.voxels.len + 3) div 4
  doAssert params.airExtinctionHaze == packed.header.extinctionHaze
  doAssert params.airGridLowStep == packed.header.lowStep
  doAssert params.airGridHighAlbedo == packed.header.highAlbedo
  doAssert params.airGridMeta == packed.header.meta
  # Round-trip check voxel 0, voxel 3, and last voxel
  doAssert emitters[2].p0InvArea == packed.voxels[0]
  doAssert emitters[2].nPiece == packed.voxels[3]
  let lastIdx = packed.voxels.high
  let lastRow = emitters[2 + (lastIdx shr 2)]
  let lastVal = case lastIdx and 3
    of 0: lastRow.p0InvArea
    of 1: lastRow.eUCdf
    of 2: lastRow.eVDensity
    else: lastRow.nPiece
  doAssert lastVal == packed.voxels[lastIdx]

  # Validation rejections
  var badExt = sky
  badExt.extinction = vec3(-0.1, 0, 0)
  rejects: discard packGpuAirGrid(badExt)
  var badHaze = sky
  badHaze.hazeStart = -1'f32
  rejects: discard packGpuAirGrid(badHaze)
  rejects: discard packGpuAirGrid(sky, g = 1.0'f32)
  rejects: discard packGpuAirGrid(sky, g = -1.0'f32)

  # GLSL generation: built-in air vs custom SCULPT_CAMERA_AIR preservation
  let builtinGlsl = buildPathTracerGlsl(builtinAir = true)
  doAssert "SCULPT_CAMERA_AIR" in builtinGlsl
  doAssert "SCULPT_AIR_GLOWS" in builtinGlsl
  doAssert "sculptAirLookup" in builtinGlsl
  doAssert "airExtinctionHaze" in builtinGlsl
  doAssert "airGridDimsBase" in builtinGlsl
  let customAir = "#define SCULPT_CAMERA_AIR\nvec3 cameraHaze(vec3 r,float d,vec3 c){return c;}\nvec4 cameraAir(vec3 e,vec3 r,float d,float s,out float m){m=d;return vec4(0);}\n"
  let customGlsl = buildPathTracerGlsl(extraMaterialGlsl = customAir, builtinAir = true)
  doAssert "SCULPT_CAMERA_AIR" in customGlsl
  doAssert "sculptAirLookup" notin customGlsl
  echo "PASS packGpuAirGrid, SSBO packing, and GLSL generation"

# 2. render_device capability reporting & missingOnGpu
block gpuCapabilities:
  var misty = composeShot(Tick(0), worldPoint(0, 1, 5), worldPoint(0, 1, 0))
  misty.light = meshLights(1)
  misty.light.extinction = vec3(0.01, 0.015, 0.02)
  misty.light.hazeStart = 5'f32
  misty.light.air = mist(worldPoint(-5, 0, -5), worldPoint(5, 4, 5), 0.1'f32,
                         vec3(0.04, 0.05, 0.06), [4, 4, 4])
  misty.light.air.pointLight(worldPoint(0, 2, 1), vec3(2, 1.5, 1), metres(0.1))
  when not defined(sculptPristine):
    doAssert gpuAir and gpuVolumetrics
    doAssert "atmosphere" notin gpuLimitations(misty.art, misty.light),
      "expected sky.air.bounded + sky.air.lit + sky.extinction GPU-supported, got: " &
      gpuLimitations(misty.art, misty.light)
    doAssert missingOnGpu(misty.light) == "",
      "expected no missing GPU features for bounded air + extinction, got: " & missingOnGpu(misty.light)
  # Custom CPU VolumeStack closures must still be flagged honestly as unsupported on GPU
  var volScene = misty
  let dummyVol = makeVolume(
    "test-plume", worldPoint(-1, 0, -1), worldPoint(1, 2, 1), 1.0'f32,
    density = proc(p: Point[World], t: Tick): float32 {.nimcall, gcsafe, noSideEffect, raises: [].} = 0.5'f32
  )
  volScene.light.volumes.add dummyVol
  doAssert "atmosphere" in gpuLimitations(volScene.art, volScene.light)
  doAssert "volumes" in missingOnGpu(volScene.light)
  echo "PASS render_device reports bounded air + extinction as GPU-supported and flags VolumeStack"

# 3. FinalRender withPostLinear + withOverlay + followMotion
block postLinearHook:
  let small = take(16, 1, 2, height = 12).finalRender
  rejects: discard small.withPostLinear(nil)

  proc shot(t: Tick): Exposure =
    result = composeShot(t, worldPoint(0, 0, 2), worldPoint(0, 0, 0))
    result.light = meshLights(0)
    result.art.put(root(), "ball", ball(0.45), enamel(vec3(0.25, 0.30, 0.20), glow = vec3(0.25, 0.30, 0.20)))

  proc probe(t: Tick): tuple[camera: Camera, marks: seq[Point[World]]] =
    result.camera = composeShot(t, worldPoint(0, 0, 2), worldPoint(0, 0, 0), degrees(90)).art.camera
    result.marks = @[worldPoint(int64(t).float32 / 1000'f32, 0, 0)]

  let movie = edit(shot)
  let dir = createTempDir("gpu-vol-postlinear-", "-check")
  try:
    let baseDir = dir / "base"
    let gradedDir = dir / "graded"
    let comboDir = dir / "combo"

    doAssert movie.renderFinal(baseDir, 0, 1, small) == 1

    var calls = 0
    var order: seq[string]
    let graded = small.withPostLinear(proc(img: var Image) =
      inc calls
      order.add "postLinear"
      for px in img.rgba.mitems:
        px[0] *= 2.5'f32
        px[1] *= 0.6'f32
        px[2] += 0.2'f32
    , name = "warm-grade")
    doAssert graded.postLinear != nil
    doAssert movie.renderFinal(gradedDir, 0, 1, graded) == 1
    doAssert calls == 1
    doAssert readFile(gradedDir / "0000.ppm") != readFile(baseDir / "0000.ppm")
    doAssert "\"postLinear\":\"warm-grade\"" in readFile(gradedDir / "final.json")
    # Resume with mismatched preset must be rejected
    rejects: discard movie.renderFinal(gradedDir, 0, 1, small, resume = true)

    # Combined followMotion + withOverlay + withPostLinear: overlay must run BEFORE postLinear
    order.setLen(0)
    let combo = small
      .followMotion(probe, 2.0'f32, 4)
      .withOverlay("sparks", proc(img: var Image, frame: int, open, close: Tick) =
        order.add "overlay"
        img.rgba[0][0] += 1.0'f32)
      .withPostLinear(proc(img: var Image) =
        order.add "postLinear"
        for px in img.rgba.mitems:
          px[2] += 0.15'f32
      , name = "combo-grade")
    doAssert movie.renderFinal(comboDir, 0, 1, combo) == 1
    doAssert order == @["overlay", "postLinear"]
    let comboManifest = readFile(comboDir / "final.json")
    doAssert "\"overlay\":\"sparks\"" in comboManifest
    doAssert "\"postLinear\":\"combo-grade\"" in comboManifest
    doAssert "\"adaptiveShutter\"" in comboManifest
    echo "PASS withPostLinear, withOverlay ordering, followMotion, and manifest protection"
  finally:
    removeDir(dir)

when defined(sculptDevelopment) and defined(animWithGl):
  # Verify GPU pipeline symbols and multi-slice step-down signature compile cleanly
  doAssert compiles(block:
    let preset = take(32, 2, 2, slices = 3, height = 24).finalRender
      .withPostLinear(proc(img: var Image) = discard)
    discard preset
  )
  echo "PASS -d:sculptDevelopment -d:animWithGl compile check"
