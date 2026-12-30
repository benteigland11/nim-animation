## Linear AOV Export & Sub-Second Non-Destructive Comp/Grade (`sculpt/aov_comp`).
##
## Import: `import sculpt/aov_comp` (reuses `sculpt/director`, `sculpt/denoise`, `sculpt/studio`).
## Render linear AOVs ONCE (`beauty`, `albedo`, `normal`, `depth`, `pieceId`), save in LookDev
## `LIN1` format, then iterate exposure, ASC CDL lift/gamma/gain, contrast/saturation,
## sky-masked balance, depth-based Beer-Lambert aerial haze, bloom, vignette, and AgX tone
## mapping in < 80 ms at 640x360 with zero re-raytracing.
##
## Grammar & API:
## - `renderAovs(ex, width, height, samples, denoiseBeauty = true)` -> `AovBundle`
## - `saveAovBundle(bundle, outDir)` -> writes `beauty/albedo/normal/depth.lin` + `aov_manifest.json`
## - `loadAovBundle(inDir)` -> `AovBundle`
## - `defaultCompGrade()`, `gradeNeutral()`, `gradeDeepDusk()`, `gradeHighContrastCinema()`, `gradeAlpineCrisp()`, `gradeCandlelight()`
## - `applyCompGrade(bundle, grade)` -> `tuple[gradedLinear: seq[Vec3], srgbImage: Image]`
## - `saveGradedOutput(bundle, grade, outPngPath, outLinearPath = "")`
##
## Quick example:
##   import sculpt/[director, aov_comp]
##   let aovs = renderAovs(ex, width = 640, height = 360, samples = 4, denoiseBeauty = true)
##   saveAovBundle(aovs, "build/aovs/shot01")
##   let loaded = loadAovBundle("build/aovs/shot01")
##   saveGradedOutput(loaded, gradeNeutral(), "build/aovs/shot01/neutral.png")
##   var dusk = gradeDeepDusk()
##   dusk.fogDensity = 0.02'f32
##   saveGradedOutput(loaded, dusk, "build/aovs/shot01/dusk.png", "build/aovs/shot01/dusk.lin")

import std/[algorithm, cpuinfo, endians, json, math, os, sets, strutils, tables]
import ./director
import ./trace
import ./optical_print
import ./denoise as oidn
import ../output/api as writer
when defined(sculptDevelopment) and defined(animWithGl):
  import ./gpu_trace

export director

const
  DefaultFarSkyDepthM* = 1_000_000.0'f32
  VectorBlurTileSize* = 16
  VectorBlurMaxPx = 64.0'f32
  VectorBlurTaps = 19

type
  AovBundle* = object
    width*, height*: int
    beauty*, albedo*, normal*: seq[Vec3]  ## Linear float32 per pixel (row-major).
    depth*: seq[float32]                  ## Linear camera view depth in metres; >= farSkyDepthM or <= 0 for sky.
    pieceId*: seq[int32]                  ## Optional piece index per pixel (-1 for sky/background).
    farSkyDepthM*: float32                ## Depth threshold separating sky/background from geometry.
    velocity*: seq[array[2, float32]]     ## Screen-space motion in pixels/frame (cur - prev).
    diffuse*, specular*, emission*: seq[Vec3]  ## Scene-linear LPE lobes (`beauty == diffuse + specular + emission`).
    idManifest*: Table[int32, string]     ## Maps 0-based `pieceId` -> piece name.
    cryptoIds*: seq[array[3, int32]]      ## Top-3 piece IDs per pixel (-1 for unused slot).
    cryptoWeights*: seq[array[3, float32]]  ## Top-3 anti-aliased coverage weights per pixel.

  CompGrade* = object
    exposureStops*: float32               ## Photographic exposure shift in stops (default 0.0).
    lift*, gamma*, gain*: Vec3            ## ASC CDL lift/gamma/gain (defaults (0,0,0), (1,1,1), (1,1,1)).
    contrast*, saturation*: float32       ## Linear 18%-grey contrast & Rec.709 saturation (defaults 1.0, 1.0).
    skyGain*: Vec3                        ## Multiplies sky/background pixels where depth >= farSkyDepthM (default 1,1,1).
    fogColor*: Vec3                       ## Linear RGB aerial haze scatter colour.
    fogStartM*, fogDensity*: float32      ## Exponential Beer-Lambert depth fog from linear depth AOV (default 0.0).
    bloomStrength*, bloomThreshold*: float32  ## Multi-scale HDR bloom (defaults 0.04, 1.2).
    anamorphicStreak*: float32            ## Linear-HDR horizontal anamorphic streak flare strength (default 0.0 = off).
    streakThreshold*: float32             ## Linear-HDR streak threshold (default 2.5; diffuse white 1.0 never streaks).
    streakTint*: Vec3                     ## Cinema glass anamorphic streak RGB tint (default 0.62, 0.78, 1.15).
    chromaAberration*: float32            ## Radial edge-weighted lateral CA in px at frame corners (default 0.0 = off).
    vignette*: float32                    ## Radial lens falloff strength (default 0.15).
    useAgx*: bool                         ## True -> filmic AgX tone mapping; False -> legacy ACES (default true).
    diffuseGain*, specularGain*, emissionGain*: Vec3  ## Independent scene-linear LPE lobe gains (defaults 1,1,1).
    vectorBlurShutter*: float32           ## Depth-aware Tile-Max VectorBlur shutter scale (default 0.0 = off; 0.5 = 180 deg).
    isolatePrefix*: string                ## Cryptomatte piece name prefix to isolate & grade (default "").
    isolateGain*: Vec3                    ## Linear RGB gain applied smoothly over `isolatePrefix` mask (default 1,1,1).

# ---------------------------------------------------------------------------
# 1. Calibrated Grade Presets
# ---------------------------------------------------------------------------

func defaultCompGrade*(): CompGrade =
  ## Neutral calibrated starting grade with filmic AgX tone mapping.
  CompGrade(
    exposureStops: 0.0'f32,
    lift: vec3(0.0'f32, 0.0'f32, 0.0'f32),
    gamma: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    gain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    contrast: 1.0'f32,
    saturation: 1.0'f32,
    skyGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    fogColor: vec3(0.55'f32, 0.62'f32, 0.72'f32),
    fogStartM: 12.0'f32,
    fogDensity: 0.0'f32,
    bloomStrength: 0.04'f32,
    bloomThreshold: 1.2'f32,
    anamorphicStreak: 0.0'f32,
    streakThreshold: 2.5'f32,
    streakTint: DefaultAnamorphicTint,
    chromaAberration: 0.0'f32,
    vignette: 0.15'f32,
    useAgx: true,
    diffuseGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    specularGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    emissionGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    vectorBlurShutter: 0.0'f32,
    isolatePrefix: "",
    isolateGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
  )

func gradeNeutral*(): CompGrade =
  ## Balanced neutral baseline grade (identical to `defaultCompGrade`).
  defaultCompGrade()

func gradeDeepDusk*(): CompGrade =
  ## Moody twilight look: darkened cobalt sky, cool indigo aerial haze, warm highlights.
  CompGrade(
    exposureStops: -0.35'f32,
    lift: vec3(-0.008'f32, -0.004'f32, 0.012'f32),
    gamma: vec3(0.96'f32, 0.98'f32, 1.04'f32),
    gain: vec3(1.06'f32, 0.95'f32, 0.88'f32),
    contrast: 1.12'f32,
    saturation: 1.08'f32,
    skyGain: vec3(0.45'f32, 0.55'f32, 0.82'f32),
    fogColor: vec3(0.14'f32, 0.20'f32, 0.34'f32),
    fogStartM: 8.0'f32,
    fogDensity: 0.018'f32,
    bloomStrength: 0.08'f32,
    bloomThreshold: 1.0'f32,
    anamorphicStreak: 0.0'f32,
    streakThreshold: 2.5'f32,
    streakTint: DefaultAnamorphicTint,
    chromaAberration: 0.0'f32,
    vignette: 0.26'f32,
    useAgx: true,
    diffuseGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    specularGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    emissionGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    vectorBlurShutter: 0.0'f32,
    isolatePrefix: "",
    isolateGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
  )

func gradeHighContrastCinema*(): CompGrade =
  ## Theatrical high-contrast cinema look: deep ink blacks, warm golden key, controlled sky.
  CompGrade(
    exposureStops: 0.10'f32,
    lift: vec3(-0.012'f32, -0.008'f32, -0.003'f32),
    gamma: vec3(0.95'f32, 0.97'f32, 1.01'f32),
    gain: vec3(1.12'f32, 1.05'f32, 0.94'f32),
    contrast: 1.22'f32,
    saturation: 1.14'f32,
    skyGain: vec3(0.82'f32, 0.88'f32, 0.98'f32),
    fogColor: vec3(0.42'f32, 0.48'f32, 0.58'f32),
    fogStartM: 14.0'f32,
    fogDensity: 0.006'f32,
    bloomStrength: 0.07'f32,
    bloomThreshold: 1.1'f32,
    anamorphicStreak: 0.0'f32,
    streakThreshold: 2.5'f32,
    streakTint: DefaultAnamorphicTint,
    chromaAberration: 0.0'f32,
    vignette: 0.28'f32,
    useAgx: true,
    diffuseGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    specularGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    emissionGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    vectorBlurShutter: 0.0'f32,
    isolatePrefix: "",
    isolateGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
  )

func gradeAlpineCrisp*(): CompGrade =
  ## Crisp high-altitude daylight: luminous blue sky, clean atmospheric scatter, open midtones.
  CompGrade(
    exposureStops: 0.15'f32,
    lift: vec3(0.0'f32, 0.002'f32, 0.005'f32),
    gamma: vec3(1.02'f32, 1.02'f32, 1.00'f32),
    gain: vec3(1.02'f32, 1.04'f32, 1.08'f32),
    contrast: 1.06'f32,
    saturation: 1.10'f32,
    skyGain: vec3(0.90'f32, 0.98'f32, 1.14'f32),
    fogColor: vec3(0.62'f32, 0.72'f32, 0.88'f32),
    fogStartM: 16.0'f32,
    fogDensity: 0.008'f32,
    bloomStrength: 0.03'f32,
    bloomThreshold: 1.35'f32,
    anamorphicStreak: 0.0'f32,
    streakThreshold: 2.5'f32,
    streakTint: DefaultAnamorphicTint,
    chromaAberration: 0.0'f32,
    vignette: 0.10'f32,
    useAgx: true,
    diffuseGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    specularGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    emissionGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    vectorBlurShutter: 0.0'f32,
    isolatePrefix: "",
    isolateGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
  )

func gradeCandlelight*(): CompGrade =
  ## Intimate candlelit portrait & dinner grade: zero horizontal anamorphic streak flares,
  ## soft radial candle bloom, warm tungsten highlights, velvety deep shadows, natural skin
  ## saturation, gentle vignette, delicate lateral CA, and filmic AgX tone mapping.
  CompGrade(
    exposureStops: 0.14'f32,
    lift: vec3(-0.001'f32, -0.0004'f32, 0.0014'f32),
    gamma: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    gain: vec3(1.035'f32, 0.995'f32, 0.945'f32),
    contrast: 1.04'f32,
    saturation: 0.96'f32,
    skyGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    fogColor: vec3(0.55'f32, 0.62'f32, 0.72'f32),
    fogStartM: 12.0'f32,
    fogDensity: 0.0'f32,
    bloomStrength: 0.036'f32,
    bloomThreshold: 1.45'f32,
    anamorphicStreak: 0.0'f32,
    streakThreshold: 2.5'f32,
    streakTint: DefaultAnamorphicTint,
    chromaAberration: 0.16'f32,
    vignette: 0.16'f32,
    useAgx: true,
    diffuseGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    specularGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    emissionGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    vectorBlurShutter: 0.0'f32,
    isolatePrefix: "",
    isolateGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
  )

# ---------------------------------------------------------------------------
# 2. Internal Validation & LIN1 I/O Helpers
# ---------------------------------------------------------------------------

proc checkIssues(issues: seq[Issue]) =
  if issues.len > 0:
    raise newException(IOError, issues[0].message)

func effectiveFarSky(bundle: AovBundle): float32 {.inline.} =
  if isFinite(bundle.farSkyDepthM) and bundle.farSkyDepthM > 0.0'f32:
    bundle.farSkyDepthM
  else:
    DefaultFarSkyDepthM

proc validateGrade(grade: CompGrade) =
  for v in [grade.exposureStops, grade.contrast, grade.saturation,
            grade.fogStartM, grade.fogDensity, grade.bloomStrength,
            grade.bloomThreshold, grade.anamorphicStreak, grade.streakThreshold,
            grade.chromaAberration, grade.vignette, grade.vectorBlurShutter]:
    if not isFinite(v):
      raise newException(ValueError, "Nonfinite scalar in CompGrade")
  for v3 in [grade.lift, grade.gamma, grade.gain, grade.skyGain, grade.fogColor, grade.streakTint,
             grade.diffuseGain, grade.specularGain, grade.emissionGain, grade.isolateGain]:
    if not isFinite(v3):
      raise newException(ValueError, "Nonfinite Vec3 in CompGrade")
  if grade.contrast <= 0.0'f32:
    raise newException(ValueError, "CompGrade.contrast must be positive")
  if grade.fogDensity < 0.0'f32:
    raise newException(ValueError, "CompGrade.fogDensity must be nonnegative")
  if grade.bloomStrength < 0.0'f32:
    raise newException(ValueError, "CompGrade.bloomStrength must be nonnegative")
  if grade.anamorphicStreak < 0.0'f32:
    raise newException(ValueError, "CompGrade.anamorphicStreak must be nonnegative")
  if grade.streakThreshold < 0.0'f32:
    raise newException(ValueError, "CompGrade.streakThreshold must be nonnegative")
  if grade.chromaAberration < 0.0'f32:
    raise newException(ValueError, "CompGrade.chromaAberration must be nonnegative")
  if grade.vignette < 0.0'f32:
    raise newException(ValueError, "CompGrade.vignette must be nonnegative")
  if grade.vectorBlurShutter < 0.0'f32:
    raise newException(ValueError, "CompGrade.vectorBlurShutter must be nonnegative")
  for k in 0..2:
    if grade.gamma[k] <= 0.0'f32:
      raise newException(ValueError, "CompGrade.gamma channels must be positive")
    if grade.gain[k] < 0.0'f32 or grade.skyGain[k] < 0.0'f32 or
        grade.fogColor[k] < 0.0'f32 or grade.streakTint[k] < 0.0'f32 or
        grade.diffuseGain[k] < 0.0'f32 or grade.specularGain[k] < 0.0'f32 or
        grade.emissionGain[k] < 0.0'f32 or grade.isolateGain[k] < 0.0'f32:
      raise newException(ValueError, "CompGrade gains, fogColor, and streakTint must be nonnegative")

proc writeLin1*(width, height: int, pixels: openArray[Vec3], path: string) =
  ## Write row-major linear float32 RGB data in LookDev `LIN1` format:
  ## `b"LIN1" + int32(width) + int32(height) + float32[3 * width * height]` (little-endian).
  when cpuEndian != littleEndian:
    {.error: "LIN1 requires little-endian encoding".}
  let n = int64(width) * int64(height)
  if width <= 0 or height <= 0 or n > writer.MaxImagePixels or int64(pixels.len) != n:
    raise newException(ValueError, "Invalid LIN1 buffer dimensions or length")
  var payload = newSeqUninit[byte](12 + pixels.len * 12)
  copyMem(addr payload[0], cstring("LIN1"), 4)
  var w32 = int32(width)
  var h32 = int32(height)
  copyMem(addr payload[4], addr w32, 4)
  copyMem(addr payload[8], addr h32, 4)
  static: doAssert sizeof(Vec3) == 12
  for i in 0 ..< pixels.len:
    let p = pixels[i]
    if not isFinite(p):
      raise newException(ValueError, "Nonfinite pixel at index " & $i & " while writing " & path)
    copyMem(addr payload[12 + i * 12], unsafeAddr pixels[i][0], 12)
  checkIssues(writer.writeBytesFileAtomic(path, payload, "LIN1 AOV"))

proc readLin1*(path: string): tuple[width, height: int, pixels: seq[Vec3]] =
  ## Read a LookDev `LIN1` little-endian float32 RGB buffer back into `seq[Vec3]`.
  when cpuEndian != littleEndian:
    {.error: "LIN1 requires little-endian encoding".}
  let f = open(path, fmRead)
  defer: f.close()
  var header: array[12, char]
  if f.readBuffer(addr header[0], 12) != 12 or header[0..3] != ['L', 'I', 'N', '1']:
    raise newException(ValueError, "Invalid LIN1 magic header in " & path)
  var w32, h32: int32
  copyMem(addr w32, addr header[4], 4)
  copyMem(addr h32, addr header[8], 4)
  let n = int64(w32) * int64(h32)
  if w32 <= 0 or h32 <= 0 or n > writer.MaxImagePixels or f.getFileSize() != 12 + 12 * n:
    raise newException(ValueError, "Invalid LIN1 dimensions or file length in " & path)
  result.width = int(w32)
  result.height = int(h32)
  result.pixels = newSeq[Vec3](int(n))
  if f.readBuffer(addr result.pixels[0], int(n) * 12) != int(n) * 12:
    raise newException(IOError, "Truncated LIN1 payload in " & path)
  for i, p in result.pixels:
    if not isFinite(p):
      raise newException(ValueError, "Nonfinite LIN1 pixel at index " & $i & " in " & path)

proc writeInt32Plane(data: openArray[int32], path: string) =
  var payload = newSeqUninit[byte](data.len * 4)
  for i in 0 ..< data.len:
    var v = data[i]
    littleEndian32(addr payload[i * 4], addr v)
  checkIssues(writer.writeBytesFileAtomic(path, payload, "pieceId plane"))

proc readInt32Plane(path: string, expectedLen: int): seq[int32] =
  let f = open(path, fmRead)
  defer: f.close()
  if f.getFileSize() != int64(expectedLen) * 4:
    raise newException(ValueError, "Invalid pieceId plane length in " & path)
  var raw = newSeqUninit[byte](expectedLen * 4)
  if raw.len > 0 and f.readBuffer(addr raw[0], raw.len) != raw.len:
    raise newException(IOError, "Truncated pieceId plane in " & path)
  result = newSeq[int32](expectedLen)
  for i in 0 ..< expectedLen:
    var v: int32
    littleEndian32(addr v, addr raw[i * 4])
    result[i] = v

proc writeCryptoBin(
    width, height: int,
    ids: openArray[array[3, int32]],
    weights: openArray[array[3, float32]],
    path: string
) =
  ## Write top-3 Cryptomatte plane in `CRP1` little-endian format:
  ## `b"CRP1" + int32(width) + int32(height) + int32(3) + int32[3*n] + float32[3*n]`.
  when cpuEndian != littleEndian:
    {.error: "CRP1 requires little-endian encoding".}
  let n = width * height
  if width <= 0 or height <= 0 or ids.len != n or weights.len != n:
    raise newException(ValueError, "Invalid Cryptomatte buffer dimensions or length")
  let idBytes = n * 3 * 4
  let wtBytes = n * 3 * 4
  var payload = newSeqUninit[byte](16 + idBytes + wtBytes)
  copyMem(addr payload[0], cstring("CRP1"), 4)
  var w32 = int32(width)
  var h32 = int32(height)
  var r32 = 3'i32
  copyMem(addr payload[4], addr w32, 4)
  copyMem(addr payload[8], addr h32, 4)
  copyMem(addr payload[12], addr r32, 4)
  static:
    doAssert sizeof(array[3, int32]) == 12
    doAssert sizeof(array[3, float32]) == 12
  for i in 0 ..< n:
    for s in 0 .. 2:
      if not isFinite(weights[i][s]):
        raise newException(ValueError, "Nonfinite Cryptomatte weight at pixel " & $i)
    copyMem(addr payload[16 + i * 12], unsafeAddr ids[i][0], 12)
    copyMem(addr payload[16 + idBytes + i * 12], unsafeAddr weights[i][0], 12)
  checkIssues(writer.writeBytesFileAtomic(path, payload, "Cryptomatte CRP1"))

proc readCryptoBin(
    path: string,
    expectedW, expectedH: int
): tuple[ids: seq[array[3, int32]], weights: seq[array[3, float32]]] =
  when cpuEndian != littleEndian:
    {.error: "CRP1 requires little-endian encoding".}
  let f = open(path, fmRead)
  defer: f.close()
  var header: array[16, char]
  if f.readBuffer(addr header[0], 16) != 16 or header[0..3] != ['C', 'R', 'P', '1']:
    raise newException(ValueError, "Invalid CRP1 magic header in " & path)
  var w32, h32, r32: int32
  copyMem(addr w32, addr header[4], 4)
  copyMem(addr h32, addr header[8], 4)
  copyMem(addr r32, addr header[12], 4)
  let n = int64(w32) * int64(h32)
  if int(w32) != expectedW or int(h32) != expectedH or r32 != 3'i32 or
      f.getFileSize() != 16 + n * 24:
    raise newException(ValueError, "Invalid CRP1 dimensions or file length in " & path)
  result.ids = newSeq[array[3, int32]](int(n))
  result.weights = newSeq[array[3, float32]](int(n))
  if n > 0:
    if f.readBuffer(addr result.ids[0], int(n) * 12) != int(n) * 12:
      raise newException(IOError, "Truncated CRP1 ids in " & path)
    if f.readBuffer(addr result.weights[0], int(n) * 12) != int(n) * 12:
      raise newException(IOError, "Truncated CRP1 weights in " & path)
  for i in 0 ..< int(n):
    for s in 0 .. 2:
      if not isFinite(result.weights[i][s]):
        raise newException(ValueError, "Nonfinite CRP1 weight at pixel " & $i & " in " & path)

# ---------------------------------------------------------------------------
# 3. Single-Pass Linear AOV Renderer (`renderAovs`)
# ---------------------------------------------------------------------------

proc fillPrimaryGuidesFallback(art: Sculpture, width, height: int, guides: var Guides) =
  ## Populate `albedo` and `normal` via one primary pinhole ray per pixel when
  ## `sky.useMeshLights` is false (studio direct-light mode does not accept `guides`).
  let n = width * height
  guides.albedo = newSeq[Vec3](n)
  guides.normal = newSeq[Vec3](n)
  if art.pieces.len == 0:
    return
  let basisRep = cameraBasis(art.camera)
  if basisRep.issues.len > 0:
    return
  let b = basisRep.value
  let eye = art.camera.eye.rawVec3
  let fwd = b.forward.rawVec3
  let right = b.right.rawVec3
  let up = b.correctedUp.rawVec3
  let scale = tan(art.camera.vfovRad * 0.5'f32)
  let ratio = float32(width) / float32(height)
  var world = build(art)
  defer: world.close()
  for y in 0 ..< height:
    let v = 1.0'f32 - float32(2 * y + 1) / float32(height)
    for x in 0 ..< width:
      let u = (float32(2 * x + 1) / float32(width) - 1.0'f32) * ratio
      let d = unit(fwd + (right * u + up * v) * scale)
      let z = dot(d, fwd)
      if z <= 1e-5'f32: continue
      let hit = trace(addr world, eye, d, art.camera.nearM / z, art.camera.farM / z)
      if hit.piece >= 0:
        let m = art.pieces[hit.piece].finish
        let ndv = clamp(-dot(d, hit.normal), 0.0'f32, 1.0'f32)
        let surf = m.baseResponse(hit.normal, ndv, hit.u, hit.v, art.tick)
        let idx = y * width + x
        guides.albedo[idx] = surf.dye
        guides.normal[idx] = surf.normal.rawVec3

func bsdfSpecFraction(surf: SurfaceResponse, ndvIn: float32): float32 {.inline.} =
  ## Physically-derived specular lobe fraction matching `transport.lobeWeights`
  ## (Fresnel + metallic + clearcoat + dielectric transmission).
  let ior = max(1.0'f32, surf.ior)
  let iorR = (ior - 1.0'f32) / (ior + 1.0'f32)
  let dieF0 = if surf.specularFromIor: iorR * iorR else: 0.04'f32
  let metal = clamp(surf.metal, 0.0'f32, 1.0'f32)
  let coat = clamp(surf.coat, 0.0'f32, 1.0'f32)
  let refract = clamp(surf.refract, 0.0'f32, 1.0'f32)
  let ndv = clamp(ndvIn, 1e-4'f32, 1.0'f32)
  let om = 1.0'f32 - ndv
  let om2 = om * om
  let om5 = om2 * om2 * om
  let wCoat = coat * (0.04'f32 + 0.96'f32 * om5)
  let trans = 1.0'f32 - wCoat
  let albAvg = (
    clamp(surf.dye[0], 0.0'f32, 1.0'f32) +
    clamp(surf.dye[1], 0.0'f32, 1.0'f32) +
    clamp(surf.dye[2], 0.0'f32, 1.0'f32)
  ) * (1.0'f32 / 3.0'f32)
  let f0Avg = dieF0 * (1.0'f32 - metal) + albAvg * metal
  let fBase = f0Avg + (1.0'f32 - f0Avg) * om5
  let wSpecBase = trans * max(fBase, metal)
  let wRefract = trans * (1.0'f32 - metal) * refract
  let wSpecTot = wCoat + wSpecBase + wRefract
  let wDiffTot = trans * (1.0'f32 - metal) * (1.0'f32 - refract) * (1.0'f32 - fBase) * max(0.05'f32, albAvg)
  let denom = wSpecTot + wDiffTot
  if denom > 1e-6'f32: clamp(wSpecTot / denom, 0.0'f32, 1.0'f32) else: 0.0'f32

proc evalHitSurfaceLpe(
    art: Sculpture,
    world: var WorldMesh,
    hit: Hit,
    rayDir, eye, fwd: Vec3,
    scale: float32,
    height: int
): tuple[emission: Vec3, specFrac: float32] =
  let m = art.pieces[hit.piece].finish
  let ndv = clamp(-dot(rayDir, hit.normal), 0.0'f32, 1.0'f32)
  var surf = m.baseResponse(hit.normal, ndv, hit.u, hit.v, art.tick)
  if m.shader != nil or m.dermis != nil:
    let inv = world.invPose[hit.piece]
    let worldPt = Point[World](hit.pos)
    let fit = art.pieces[hit.piece].anatomy
    let context = ShadingPoint(
      neckDye: m.neckDye,
      anatomy: (if fit == nil: nil else: addr fit[]),
      position: worldPt,
      varying: hit.varying,
      strain: hit.strain,
      metric: hit.metricAt(art.pieces[hit.piece].mesh),
      local: apply(inv, worldPt),
      normal: Normal[World](hit.normal),
      view: Direction[World](rayDir * -1.0'f32),
      worldToLocal: inv,
      pixelSpan: 2.0'f32 * scale * abs(dot(hit.pos - eye, fwd)) / float32(height),
      backFace: not hit.frontFace,
      params: m.params,
      u: hit.u,
      v: hit.v,
      facing: ndv,
      tick: art.tick,
    )
    if m.shader != nil: m.shader(context, surf)
    if m.dermis != nil: m.dermis(context, surf)
  let em: Vec3 = [
    (if isFinite(surf.emission[0]) and surf.emission[0] > 0.0'f32: surf.emission[0] else: 0.0'f32),
    (if isFinite(surf.emission[1]) and surf.emission[1] > 0.0'f32: surf.emission[1] else: 0.0'f32),
    (if isFinite(surf.emission[2]) and surf.emission[2] > 0.0'f32: surf.emission[2] else: 0.0'f32),
  ]
  (em, bsdfSpecFraction(surf, ndv))

proc populateLpeAndCrypto(art: Sculpture, sky: Studio, bundle: var AovBundle) =
  ## Populate energy-conserving scene-linear LPE lobes (`diffuse`, `specular`, `emission`)
  ## such that `beauty == diffuse + specular + emission`, plus anti-aliased top-3
  ## Cryptomatte (`cryptoIds`, `cryptoWeights`) via 4x4 sub-pixel boundary supersampling.
  let w = bundle.width
  let h = bundle.height
  let n = w * h
  bundle.diffuse = newSeq[Vec3](n)
  bundle.specular = newSeq[Vec3](n)
  bundle.emission = newSeq[Vec3](n)
  bundle.cryptoIds = newSeq[array[3, int32]](n)
  bundle.cryptoWeights = newSeq[array[3, float32]](n)
  for i in 0 ..< n:
    bundle.cryptoIds[i] = [-1'i32, -1'i32, -1'i32]

  if art.pieces.len == 0:
    for i in 0 ..< n:
      bundle.diffuse[i] = bundle.beauty[i]
    return

  let basisRep = cameraBasis(art.camera)
  if basisRep.issues.len > 0:
    for i in 0 ..< n:
      bundle.diffuse[i] = bundle.beauty[i]
    return

  let b = basisRep.value
  let eye = art.camera.eye.rawVec3
  let fwd = b.forward.rawVec3
  let right = b.right.rawVec3
  let up = b.correctedUp.rawVec3
  let scale = tan(art.camera.vfovRad * 0.5'f32)
  let ratio = float32(w) / float32(h)
  let emExposure = if isFinite(sky.exposure) and sky.exposure > 0.0'f32: sky.exposure else: 1.0'f32
  let skyVig = if isFinite(sky.vignette) and sky.vignette > 0.0'f32: sky.vignette else: 0.0'f32
  let invW = 2.0'f32 / float32(w)
  let invH = 2.0'f32 / float32(h)

  # 4x4 pixel-filter taps spanning [-0.15, 1.15] (1.3px tent-weighted optical filter)
  const SubOffsets = [-0.15'f32, 0.28333333'f32, 0.71666667'f32, 1.15'f32]
  const SubWeights = [0.19'f32, 0.73'f32, 0.73'f32, 0.19'f32]

  var world = build(art)
  defer: world.close()

  for y in 0 ..< h:
    let vn = 1.0'f32 - (float32(y) + 0.5'f32) * invH
    let vn2 = vn * vn
    let rowOff = y * w
    for x in 0 ..< w:
      let idx = rowOff + x
      let centerPid = bundle.pieceId[idx]
      let un = (float32(x) + 0.5'f32) * invW - 1.0'f32
      let falloff =
        if skyVig > 0.0'f32: max(0.0'f32, 1.0'f32 - skyVig * clamp(0.58'f32 * (un * un + vn2), 0.0'f32, 1.0'f32))
        else: 1.0'f32
      let emScale = emExposure * falloff

      var isBoundary = false
      for dy in -1 .. 1:
        let ny = y + dy
        if ny < 0 or ny >= h: continue
        let nRow = ny * w
        for dx in -1 .. 1:
          let nx = x + dx
          if nx < 0 or nx >= w: continue
          if bundle.pieceId[nRow + nx] != centerPid:
            isBoundary = true
            break
        if isBoundary: break

      var rawEm = [0.0'f32, 0.0'f32, 0.0'f32]
      var specFrac = 0.0'f32

      # Evaluate primary-surface LPE material properties at pixel center (zero cross-piece emission bleed)
      if centerPid >= 0'i32 and int(centerPid) < art.pieces.len:
        let m = art.pieces[centerPid].finish
        let u = un * ratio
        let d = unit(fwd + (right * u + up * vn) * scale)
        if m.pigment == nil and m.shader == nil and m.dermis == nil:
          let nrm =
            if idx < bundle.normal.len and length(bundle.normal[idx]) > 0.1'f32:
              unit(bundle.normal[idx])
            else:
              d * -1.0'f32
          let ndv = clamp(-dot(d, nrm), 0.0'f32, 1.0'f32)
          let surf = m.baseResponse(nrm, ndv, 0.0'f32, 0.0'f32, art.tick)
          rawEm = surf.emission
          specFrac = bsdfSpecFraction(surf, ndv)
        else:
          let z = dot(d, fwd)
          if z > 1e-5'f32:
            let hit = trace(addr world, eye, d, art.camera.nearM / z, art.camera.farM / z)
            if hit.piece >= 0:
              let lpe = evalHitSurfaceLpe(art, world, hit, d, eye, fwd, scale, h)
              rawEm = lpe.emission
              specFrac = lpe.specFrac

      if not isBoundary:
        if centerPid >= 0'i32 and int(centerPid) < art.pieces.len:
          bundle.cryptoIds[idx] = [centerPid, -1'i32, -1'i32]
          bundle.cryptoWeights[idx] = [1.0'f32, 0.0'f32, 0.0'f32]
      else:
        var uniqIds: array[16, int32]
        var uniqWts: array[16, float32]
        var uniqCount = 0
        var totalW = 0.0'f32

        for sy in 0 .. 3:
          let wy = SubWeights[sy]
          let py = float32(y) + SubOffsets[sy]
          let v = 1.0'f32 - 2.0'f32 * py / float32(h)
          for sx in 0 .. 3:
            let wt = wy * SubWeights[sx]
            totalW += wt
            let px = float32(x) + SubOffsets[sx]
            let u = (2.0'f32 * px / float32(w) - 1.0'f32) * ratio
            let d = unit(fwd + (right * u + up * v) * scale)
            let z = dot(d, fwd)
            if z <= 1e-5'f32: continue
            let hit = trace(addr world, eye, d, art.camera.nearM / z, art.camera.farM / z)
            if hit.piece >= 0:
              let pid = int32(hit.piece)
              var found = -1
              for j in 0 ..< uniqCount:
                if uniqIds[j] == pid:
                  found = j
                  break
              if found >= 0:
                uniqWts[found] += wt
              elif uniqCount < 16:
                uniqIds[uniqCount] = pid
                uniqWts[uniqCount] = wt
                inc uniqCount

        if totalW > 0.0'f32:
          # Selection-sort top-3 piece IDs by coverage weight descending
          for s in 0 ..< min(3, uniqCount):
            var best = s
            for j in s + 1 ..< uniqCount:
              if uniqWts[j] > uniqWts[best]:
                best = j
            if best != s:
              swap(uniqIds[s], uniqIds[best])
              swap(uniqWts[s], uniqWts[best])
            bundle.cryptoIds[idx][s] = uniqIds[s]
            bundle.cryptoWeights[idx][s] = uniqWts[s] / totalW

      let beauty = bundle.beauty[idx]
      let em: Vec3 = [
        clamp(rawEm[0] * emScale, 0.0'f32, beauty[0]),
        clamp(rawEm[1] * emScale, 0.0'f32, beauty[1]),
        clamp(rawEm[2] * emScale, 0.0'f32, beauty[2]),
      ]
      let rem: Vec3 = [
        max(0.0'f32, beauty[0] - em[0]),
        max(0.0'f32, beauty[1] - em[1]),
        max(0.0'f32, beauty[2] - em[2]),
      ]
      let sp: Vec3 = [rem[0] * specFrac, rem[1] * specFrac, rem[2] * specFrac]
      bundle.emission[idx] = em
      bundle.specular[idx] = sp
      bundle.diffuse[idx] = [rem[0] - sp[0], rem[1] - sp[1], rem[2] - sp[2]]

proc renderAovs*(
    ex: Exposure,
    width, height, samples: int,
    denoiseBeauty = true,
    useGpu = false,
    gpuDevice = "7900 XTX",
    prevExposure: Exposure = default(Exposure),
    hasPrev = false
): AovBundle =
  ## Render linear AOVs ONCE (`beauty`, `albedo`, `normal`, `depth`, `pieceId`,
  ## LPE `diffuse`/`specular`/`emission`, anti-aliased top-3 Cryptomatte + `idManifest`,
  ## and optional screen-space `velocity` when `hasPrev = true` / `prevExposure` is supplied)
  ## using the engine's native path tracer (or Tier-2 Vulkan ray-query GPU trace when
  ## `useGpu = true` under `-d:sculptDevelopment -d:animWithGl`, with clean CPU Embree
  ## fallback) plus optional OIDN denoising on `beauty`.
  if width <= 0 or height <= 0 or samples <= 0 or int64(width) * int64(height) > writer.MaxImagePixels:
    raise newException(ValueError, "Invalid renderAovs dimensions or sample count")

  var art = ex.art
  let sky = ex.light
  let workers = clamp(countProcessors(), 1, 24)
  let n = width * height
  var guides: Guides
  var img: Image
  var tracedOnGpu = false

  if useGpu:
    when defined(sculptDevelopment) and defined(animWithGl):
      let devName = if gpuDevice.len > 0: gpuDevice else: getEnv("SCULPT_GPU", "7900 XTX")
      try:
        var gpuPt = openDiscreteGpu(devName)
        defer:
          if gpuPt.initialized:
            gpuPt.destroy()
        var pass = gpuPt.renderGpu(
          art, width, height, sky,
          spp = samples,
          frameSeed = 0'u32,
          bakeMaterials = true,
          matchLightSampling = true,
          resident = true,
          primaryWorkers = 0,
        )
        img = move(pass.image)
        guides = move(pass.guides)
        if guides.albedo.len != n or guides.normal.len != n:
          fillPrimaryGuidesFallback(art, width, height, guides)
        tracedOnGpu = true
      except CatchableError as err:
        echo "[aov_comp] GPU unavailable (", err.msg, "), falling back to CPU Embree for renderAovs"
    else:
      echo "[aov_comp] GPU dispatch requires -d:sculptDevelopment -d:animWithGl; falling back to CPU Embree for renderAovs"

  if not tracedOnGpu:
    if sky.useMeshLights:
      img = render(
        art, width, height, sky,
        spp = samples,
        workers = workers,
        linear = true,
        salt = 0'u32,
        guides = addr guides,
      )
    else:
      img = render(
        art, width, height, sky,
        spp = samples,
        workers = workers,
        linear = true,
        salt = 0'u32,
        guides = nil,
      )
      fillPrimaryGuidesFallback(art, width, height, guides)

  if denoiseBeauty:
    oidn.denoise(img, guides)

  result = AovBundle(
    width: width,
    height: height,
    beauty: newSeq[Vec3](n),
    albedo: move(guides.albedo),
    normal: move(guides.normal),
    depth: newSeq[float32](n),
    pieceId: newSeq[int32](n),
    farSkyDepthM: DefaultFarSkyDepthM,
    idManifest: initTable[int32, string](),
  )

  for idx, p in art.pieces:
    result.idManifest[int32(idx)] = string(p.id)

  for i in 0 ..< n:
    let c = img.rgba[i]
    result.beauty[i] = [
      (if isFinite(c[0]) and c[0] > 0.0'f32: c[0] else: 0.0'f32),
      (if isFinite(c[1]) and c[1] > 0.0'f32: c[1] else: 0.0'f32),
      (if isFinite(c[2]) and c[2] > 0.0'f32: c[2] else: 0.0'f32),
    ]
    let lbl = if i < img.labels.len: img.labels[i] else: 0'u32
    let d = if i < img.depthM.len: img.depthM[i] else: 0.0'f32
    if lbl == 0'u32 or d <= 0.0'f32 or not isFinite(d):
      result.depth[i] = DefaultFarSkyDepthM
      result.pieceId[i] = -1'i32
    else:
      result.depth[i] = d
      result.pieceId[i] = int32(lbl) - 1'i32

  if hasPrev or prevExposure.art.pieces.len > 0:
    let prevState = captureSceneState(prevExposure.art, width, height)
    if prevState.valid and img.labels.len == n and img.depthM.len == n:
      var vel = computeMotionVectors(art, img, prevState)
      for i in 0 ..< vel.len:
        if not isFinite(vel[i][0]): vel[i][0] = 0.0'f32
        if not isFinite(vel[i][1]): vel[i][1] = 0.0'f32
      result.velocity = move(vel)
    elif hasPrev:
      result.velocity = newSeq[array[2, float32]](n)

  populateLpeAndCrypto(art, sky, result)

# ---------------------------------------------------------------------------
# 4. AOV Bundle Save / Load (`LIN1` + `aov_manifest.json`)
# ---------------------------------------------------------------------------

proc saveAovBundle*(bundle: AovBundle, outDir: string) =
  ## Write `beauty.lin`, `albedo.lin`, `normal.lin`, `depth.lin` (all LookDev `LIN1`
  ## format), optional `piece_id.i32`, and `aov_manifest.json` into `outDir`.
  let w = bundle.width
  let h = bundle.height
  let n = w * h
  if w <= 0 or h <= 0 or int64(w) * int64(h) > writer.MaxImagePixels or bundle.beauty.len != n:
    raise newException(ValueError, "Invalid AovBundle dimensions or beauty buffer length")

  let farSky = effectiveFarSky(bundle)
  createDir(outDir)

  writeLin1(w, h, bundle.beauty, outDir / "beauty.lin")

  if bundle.albedo.len == n:
    writeLin1(w, h, bundle.albedo, outDir / "albedo.lin")
  else:
    let zeros = newSeq[Vec3](n)
    writeLin1(w, h, zeros, outDir / "albedo.lin")

  if bundle.normal.len == n:
    writeLin1(w, h, bundle.normal, outDir / "normal.lin")
  else:
    let zeros = newSeq[Vec3](n)
    writeLin1(w, h, zeros, outDir / "normal.lin")

  var depthRgb = newSeq[Vec3](n)
  if bundle.depth.len == n:
    for i in 0 ..< n:
      let d = if isFinite(bundle.depth[i]): bundle.depth[i] else: farSky
      depthRgb[i] = [d, d, d]
  else:
    for i in 0 ..< n:
      depthRgb[i] = [farSky, farSky, farSky]
  writeLin1(w, h, depthRgb, outDir / "depth.lin")

  var channels = @["beauty", "albedo", "normal", "depth"]
  var files = %*{
    "beauty": "beauty.lin",
    "albedo": "albedo.lin",
    "normal": "normal.lin",
    "depth": "depth.lin",
  }
  if bundle.pieceId.len == n:
    writeInt32Plane(bundle.pieceId, outDir / "piece_id.i32")
    channels.add "pieceId"
    files["pieceId"] = %"piece_id.i32"

  if bundle.velocity.len == n:
    var velRgb = newSeq[Vec3](n)
    for i in 0 ..< n:
      let vx = if isFinite(bundle.velocity[i][0]): bundle.velocity[i][0] else: 0.0'f32
      let vy = if isFinite(bundle.velocity[i][1]): bundle.velocity[i][1] else: 0.0'f32
      velRgb[i] = [vx, vy, 0.0'f32]
    writeLin1(w, h, velRgb, outDir / "velocity.lin")
    channels.add "velocity"
    files["velocity"] = %"velocity.lin"

  if bundle.diffuse.len == n:
    writeLin1(w, h, bundle.diffuse, outDir / "diffuse.lin")
    channels.add "diffuse"
    files["diffuse"] = %"diffuse.lin"

  if bundle.specular.len == n:
    writeLin1(w, h, bundle.specular, outDir / "specular.lin")
    channels.add "specular"
    files["specular"] = %"specular.lin"

  if bundle.emission.len == n:
    writeLin1(w, h, bundle.emission, outDir / "emission.lin")
    channels.add "emission"
    files["emission"] = %"emission.lin"

  if bundle.cryptoIds.len == n and bundle.cryptoWeights.len == n:
    writeCryptoBin(w, h, bundle.cryptoIds, bundle.cryptoWeights, outDir / "crypto.bin")
    channels.add "crypto"
    files["crypto"] = %"crypto.bin"

  var manifest = %*{
    "version": 1,
    "format": "LIN1",
    "width": w,
    "height": h,
    "farSkyDepthM": float64(farSky),
    "channels": %channels,
    "files": files,
  }
  if bundle.idManifest.len > 0:
    var sortedIds = newSeqOfCap[int32](bundle.idManifest.len)
    for k in bundle.idManifest.keys:
      sortedIds.add k
    sortedIds.sort()
    var idObj = newJObject()
    for pid in sortedIds:
      idObj[$pid] = %bundle.idManifest[pid]
    manifest["idManifest"] = idObj

  checkIssues(writer.writeTextFileAtomic(
    outDir / "aov_manifest.json",
    manifest.pretty() & "\n",
    "AOV manifest",
  ))

proc loadAovBundle*(inDir: string): AovBundle =
  ## Load saved `LIN1` AOVs, optional LPE/velocity/Cryptomatte buffers, and `aov_manifest.json` from `inDir`.
  let manifestPath = inDir / "aov_manifest.json"
  var farSky = DefaultFarSkyDepthM
  var beautyFile = "beauty.lin"
  var albedoFile = "albedo.lin"
  var normalFile = "normal.lin"
  var depthFile = "depth.lin"
  var pieceIdFile = "piece_id.i32"
  var velocityFile = "velocity.lin"
  var diffuseFile = "diffuse.lin"
  var specularFile = "specular.lin"
  var emissionFile = "emission.lin"
  var cryptoFile = "crypto.bin"
  var idManifest = initTable[int32, string]()

  if fileExists(manifestPath):
    let meta = parseJson(readFile(manifestPath))
    if meta.hasKey("farSkyDepthM"):
      farSky = float32(meta["farSkyDepthM"].getFloat(float64(DefaultFarSkyDepthM)))
    if meta.hasKey("files") and meta["files"].kind == JObject:
      let files = meta["files"]
      if files.hasKey("beauty"): beautyFile = files["beauty"].getStr(beautyFile)
      if files.hasKey("albedo"): albedoFile = files["albedo"].getStr(albedoFile)
      if files.hasKey("normal"): normalFile = files["normal"].getStr(normalFile)
      if files.hasKey("depth"): depthFile = files["depth"].getStr(depthFile)
      if files.hasKey("pieceId"): pieceIdFile = files["pieceId"].getStr(pieceIdFile)
      if files.hasKey("velocity"): velocityFile = files["velocity"].getStr(velocityFile)
      if files.hasKey("diffuse"): diffuseFile = files["diffuse"].getStr(diffuseFile)
      if files.hasKey("specular"): specularFile = files["specular"].getStr(specularFile)
      if files.hasKey("emission"): emissionFile = files["emission"].getStr(emissionFile)
      if files.hasKey("crypto"): cryptoFile = files["crypto"].getStr(cryptoFile)
    if meta.hasKey("idManifest") and meta["idManifest"].kind == JObject:
      for k, v in meta["idManifest"].pairs:
        if v.kind == JString:
          try:
            idManifest[int32(parseInt(k))] = v.getStr()
          except ValueError:
            discard

  let b = readLin1(inDir / beautyFile)
  let w = b.width
  let h = b.height
  let n = w * h
  result = AovBundle(
    width: w,
    height: h,
    beauty: b.pixels,
    farSkyDepthM: farSky,
    idManifest: move(idManifest),
  )

  let albedoPath = inDir / albedoFile
  if fileExists(albedoPath):
    let a = readLin1(albedoPath)
    if a.width != w or a.height != h:
      raise newException(ValueError, "albedo.lin dimensions do not match beauty.lin")
    result.albedo = a.pixels

  let normalPath = inDir / normalFile
  if fileExists(normalPath):
    let nm = readLin1(normalPath)
    if nm.width != w or nm.height != h:
      raise newException(ValueError, "normal.lin dimensions do not match beauty.lin")
    result.normal = nm.pixels

  let depthPath = inDir / depthFile
  if fileExists(depthPath):
    let dp = readLin1(depthPath)
    if dp.width != w or dp.height != h:
      raise newException(ValueError, "depth.lin dimensions do not match beauty.lin")
    result.depth = newSeq[float32](n)
    for i in 0 ..< n:
      result.depth[i] = dp.pixels[i][0]

  let pidPath = inDir / pieceIdFile
  if fileExists(pidPath):
    result.pieceId = readInt32Plane(pidPath, n)

  let velPath = inDir / velocityFile
  if fileExists(velPath):
    let vl = readLin1(velPath)
    if vl.width != w or vl.height != h:
      raise newException(ValueError, "velocity.lin dimensions do not match beauty.lin")
    result.velocity = newSeq[array[2, float32]](n)
    for i in 0 ..< n:
      result.velocity[i] = [vl.pixels[i][0], vl.pixels[i][1]]

  let diffPath = inDir / diffuseFile
  if fileExists(diffPath):
    let df = readLin1(diffPath)
    if df.width != w or df.height != h:
      raise newException(ValueError, "diffuse.lin dimensions do not match beauty.lin")
    result.diffuse = df.pixels

  let specPath = inDir / specularFile
  if fileExists(specPath):
    let sp = readLin1(specPath)
    if sp.width != w or sp.height != h:
      raise newException(ValueError, "specular.lin dimensions do not match beauty.lin")
    result.specular = sp.pixels

  let emPath = inDir / emissionFile
  if fileExists(emPath):
    let em = readLin1(emPath)
    if em.width != w or em.height != h:
      raise newException(ValueError, "emission.lin dimensions do not match beauty.lin")
    result.emission = em.pixels

  let cryptoPath = inDir / cryptoFile
  if fileExists(cryptoPath):
    let cr = readCryptoBin(cryptoPath, w, h)
    result.cryptoIds = cr.ids
    result.cryptoWeights = cr.weights

# ---------------------------------------------------------------------------
# 5. Fast Non-Destructive Comp & Color Grade (`applyCompGrade`)
# ---------------------------------------------------------------------------

func mix3(a, b: Vec3, t: float32): Vec3 {.inline.} =
  [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t]

proc applyBloomLinear(pixels: var seq[Vec3], w, h: int, strength, threshold: float32) =
  ## Fast 1/4-res multi-scale separable Gaussian HDR bloom matching `studio.develop`.
  if strength <= 0.0'f32:
    return
  let a = (w + 3) div 4
  let b = (h + 3) div 4
  var light = newSeq[Vec3](a * b)
  var tmp = newSeq[Vec3](a * b)
  for i in 0 ..< pixels.len:
    let c = pixels[i]
    let j = (i div w div 4) * a + (i mod w div 4)
    for k in 0..2:
      light[j][k] += max(c[k] - threshold, 0.0'f32) * (1.0'f32 / 16.0'f32)

  for radius in [1, 3, 8]:
    var taps: array[17, float32]
    var norm = 0.0'f32
    for k in 0 .. 2 * radius:
      let r = float32(k) / float32(radius)
      taps[k] = exp(-0.5'f32 * r * r)
      norm += taps[k] * (if k == 0: 1.0'f32 else: 2.0'f32)
    let invNorm = 1.0'f32 / norm
    for k in 0 .. 2 * radius:
      taps[k] *= invNorm

    for pass in 0..1:
      for y in 0 ..< b:
        for x in 0 ..< a:
          var acc: Vec3
          for k in -2 * radius .. 2 * radius:
            let xx = if pass == 0: clamp(x + k, 0, a - 1) else: x
            let yy = if pass == 1: clamp(y + k, 0, b - 1) else: y
            let src = light[yy * a + xx]
            let wgt = taps[abs(k)]
            acc[0] += src[0] * wgt
            acc[1] += src[1] * wgt
            acc[2] += src[2] * wgt
          tmp[y * a + x] = acc
      swap(tmp, light)

    for i in 0 ..< pixels.len:
      let px = i mod w
      let py = i div w
      let x = px div 4
      let y = py div 4
      let tx = float32(px mod 4) * 0.25'f32
      let ty = float32(py mod 4) * 0.25'f32
      let x1 = min(a - 1, x + 1)
      let y1 = min(b - 1, y + 1)
      let glow = mix3(
        mix3(light[y * a + x], light[y * a + x1], tx),
        mix3(light[y1 * a + x], light[y1 * a + x1], tx),
        ty,
      )
      pixels[i][0] += glow[0] * strength
      pixels[i][1] += glow[1] * strength
      pixels[i][2] += glow[2] * strength

func sampleChannelBilinear(src: openArray[Vec3], w, h: int, fx, fy: float32, ch: int): float32 {.inline.} =
  let cx = clamp(fx, 0.0'f32, float32(w - 1))
  let cy = clamp(fy, 0.0'f32, float32(h - 1))
  let x0 = int(floor(cx))
  let y0 = int(floor(cy))
  let x1 = min(w - 1, x0 + 1)
  let y1 = min(h - 1, y0 + 1)
  let tx = cx - float32(x0)
  let ty = cy - float32(y0)
  let v00 = src[y0 * w + x0][ch]
  let v10 = src[y0 * w + x1][ch]
  let v01 = src[y1 * w + x0][ch]
  let v11 = src[y1 * w + x1][ch]
  let top = v00 + (v10 - v00) * tx
  let bot = v01 + (v11 - v01) * tx
  top + (bot - top) * ty

proc applyChromaAberrationLinear(pixels: var seq[Vec3], w, h: int, cornerShiftPx: float32) =
  ## Subtle edge-weighted radial lateral chromatic aberration in linear HDR space.
  ## Red shifts radially outward and blue shifts inward by `cornerShiftPx * r^2`,
  ## keeping the optical center tack-sharp (`0.0` shift at center).
  if cornerShiftPx <= 0.0'f32 or w <= 1 or h <= 1:
    return
  let src = pixels
  let cx = float32(w - 1) * 0.5'f32
  let cy = float32(h - 1) * 0.5'f32
  let maxR = max(1.0'f32, hypot(cx, cy))
  let invMaxR2 = 1.0'f32 / (maxR * maxR)
  for y in 0 ..< h:
    let dy = float32(y) - cy
    let dy2 = dy * dy
    let rowOff = y * w
    for x in 0 ..< w:
      let dx = float32(x) - cx
      let r = sqrt(dx * dx + dy2)
      let scale = cornerShiftPx * r * invMaxR2
      let sx = dx * scale
      let sy = dy * scale
      let idx = rowOff + x
      let rVal = sampleChannelBilinear(src, w, h, float32(x) - sx, float32(y) - sy, 0)
      let gVal = src[idx][1]
      let bVal = sampleChannelBilinear(src, w, h, float32(x) + sx, float32(y) + sy, 2)
      pixels[idx] = [rVal, gVal, bVal]

proc extractPieceMask*(bundle: AovBundle, namePrefix: string): seq[float32] =
  ## Extract an anti-aliased per-pixel mask in `[0, 1]` for all pieces whose name
  ## in `bundle.idManifest` matches or starts with `namePrefix`.
  ## Sums top-3 `cryptoWeights` for matching `cryptoIds`, falling back to binary
  ## `pieceId` when `cryptoIds`/`cryptoWeights` are absent.
  let n = bundle.width * bundle.height
  result = newSeq[float32](n)
  if n <= 0 or namePrefix.len == 0 or bundle.idManifest.len == 0:
    return

  let normPrefix = namePrefix.strip(leading = true, trailing = false, chars = {'/'})
  if normPrefix.len == 0:
    return

  var matchingIds = initHashSet[int32]()
  for pid, pname in bundle.idManifest:
    let normName = pname.strip(leading = true, trailing = false, chars = {'/'})
    if normName == normPrefix or normName.startsWith(normPrefix):
      matchingIds.incl(pid)
  if matchingIds.len == 0:
    return

  if bundle.cryptoIds.len == n and bundle.cryptoWeights.len == n:
    for i in 0 ..< n:
      var wgt = 0.0'f32
      let ids = bundle.cryptoIds[i]
      let wts = bundle.cryptoWeights[i]
      for s in 0 .. 2:
        let id = ids[s]
        if id >= 0'i32 and id in matchingIds:
          let wt = wts[s]
          if isFinite(wt) and wt > 0.0'f32:
            wgt += wt
      result[i] = clamp(wgt, 0.0'f32, 1.0'f32)
  elif bundle.pieceId.len == n:
    for i in 0 ..< n:
      if bundle.pieceId[i] in matchingIds:
        result[i] = 1.0'f32

func softDepthCompare(za, zb: float32): float32 {.inline.} =
  ## Returns 1.0 when surface `a` is in front of (or same depth as) `b`,
  ## smoothly falling to 0.0 when `a` lies behind `b`.
  let softZ = max(0.05'f32, 0.02'f32 * min(za, zb))
  clamp(1.0'f32 - (za - zb) / softZ, 0.0'f32, 1.0'f32)

func softCylinder(distPx, speedPx: float32): float32 {.inline.} =
  if speedPx <= 0.5'f32:
    return 0.0'f32
  let halfL = 0.5'f32 * speedPx
  clamp(1.0'f32 - max(0.0'f32, distPx - halfL) * 2.0'f32, 0.0'f32, 1.0'f32)

func velDirAlign(vx, vy, speed, offX, offY, dist: float32): float32 {.inline.} =
  if speed <= 0.5'f32 or dist <= 1e-4'f32:
    return 1.0'f32
  let c = abs(vx * offX + vy * offY) / (speed * dist)
  clamp((c - 0.5'f32) * 2.0'f32, 0.0'f32, 1.0'f32)

proc applyTileMaxVectorBlurLinear(
    pixels: var seq[Vec3],
    velocity: openArray[array[2, float32]],
    depth: openArray[float32],
    farSky: float32,
    w, h: int,
    shutter: float32
) =
  ## McGuire/Guertin depth-aware Tile-Max (`tileSize = 16`) + Neighbor-Max VectorBlur
  ## operating directly on linear HDR pixels. Smears moving foreground over adjacent
  ## background across the shutter sweep while keeping unoccluded static background
  ## and sharp static foreground untouched.
  let n = w * h
  if shutter <= 0.0'f32 or velocity.len != n or w <= 1 or h <= 1:
    return

  # 1. Scale velocity by shutter and clamp max blur diameter to VectorBlurMaxPx
  var scaledVel = newSeq[array[2, float32]](n)
  var speed = newSeq[float32](n)
  var globalMaxSpeed = 0.0'f32
  for i in 0 ..< n:
    var vx = if isFinite(velocity[i][0]): velocity[i][0] * shutter else: 0.0'f32
    var vy = if isFinite(velocity[i][1]): velocity[i][1] * shutter else: 0.0'f32
    var spd = hypot(vx, vy)
    if spd > VectorBlurMaxPx:
      let s = VectorBlurMaxPx / spd
      vx *= s
      vy *= s
      spd = VectorBlurMaxPx
    scaledVel[i] = [vx, vy]
    speed[i] = spd
    if spd > globalMaxSpeed:
      globalMaxSpeed = spd

  if globalMaxSpeed <= 0.5'f32:
    return

  # 2. Tile-Max (tileSize = 16)
  let tw = (w + VectorBlurTileSize - 1) div VectorBlurTileSize
  let th = (h + VectorBlurTileSize - 1) div VectorBlurTileSize
  var tileMax = newSeq[array[2, float32]](tw * th)
  var tileSpd2 = newSeq[float32](tw * th)
  for ty in 0 ..< th:
    let y0 = ty * VectorBlurTileSize
    let y1 = min(h, y0 + VectorBlurTileSize)
    for tx in 0 ..< tw:
      let x0 = tx * VectorBlurTileSize
      let x1 = min(w, x0 + VectorBlurTileSize)
      var bestSpd2 = -1.0'f32
      var bestV = [0.0'f32, 0.0'f32]
      for y in y0 ..< y1:
        let rowOff = y * w
        for x in x0 ..< x1:
          let v = scaledVel[rowOff + x]
          let s2 = v[0] * v[0] + v[1] * v[1]
          if s2 > bestSpd2:
            bestSpd2 = s2
            bestV = v
      let ti = ty * tw + tx
      tileMax[ti] = bestV
      tileSpd2[ti] = max(0.0'f32, bestSpd2)

  # 3. Neighbor-Max dilation across surrounding tiles
  let dilateR = clamp(int(ceil(0.5'f32 * globalMaxSpeed / float32(VectorBlurTileSize))), 1, 2)
  var neighborMax = newSeq[array[2, float32]](tw * th)
  for ty in 0 ..< th:
    let ny0 = max(0, ty - dilateR)
    let ny1 = min(th - 1, ty + dilateR)
    for tx in 0 ..< tw:
      let nx0 = max(0, tx - dilateR)
      let nx1 = min(tw - 1, tx + dilateR)
      var bestSpd2 = -1.0'f32
      var bestV = [0.0'f32, 0.0'f32]
      for ny in ny0 .. ny1:
        let nRow = ny * tw
        for nx in nx0 .. nx1:
          let ti = nRow + nx
          if tileSpd2[ti] > bestSpd2:
            bestSpd2 = tileSpd2[ti]
            bestV = tileMax[ti]
      neighborMax[ty * tw + tx] = bestV

  # Sanitize depth once for fast inner gather
  let hasDepth = depth.len == n
  var zBuf = newSeq[float32](n)
  if hasDepth:
    for i in 0 ..< n:
      let d = depth[i]
      zBuf[i] = if isFinite(d) and d > 0.0'f32: d else: farSky
  else:
    for i in 0 ..< n:
      zBuf[i] = 1.0'f32

  # 4. Depth-Aware Shutter Gather
  let src = pixels
  const InvTaps = 1.0'f32 / float32(VectorBlurTaps)
  for y in 0 ..< h:
    let ty = y div VectorBlurTileSize
    let rowOff = y * w
    for x in 0 ..< w:
      let vDom = neighborMax[ty * tw + (x div VectorBlurTileSize)]
      let domSpd = hypot(vDom[0], vDom[1])
      if domSpd <= 0.5'f32:
        continue

      let idx = rowOff + x
      let cX = src[idx]
      let zX = zBuf[idx]
      let vX = scaledVel[idx]
      let spdX = speed[idx]
      let useSplit = spdX > 0.5'f32 and abs(vX[0] * vDom[0] + vX[1] * vDom[1]) < 0.85'f32 * spdX * domSpd

      var acc = [0.0'f32, 0.0'f32, 0.0'f32]
      for k in 0 ..< VectorBlurTaps:
        let t = -0.5'f32 + (float32(k) + 0.5'f32) * InvTaps
        let vUse = if useSplit and (k and 1) == 1: vX else: vDom
        let offX = t * vUse[0]
        let offY = t * vUse[1]
        let dist = hypot(offX, offY)
        let sx = clamp(int(floor(float32(x) + offX + 0.5'f32)), 0, w - 1)
        let sy = clamp(int(floor(float32(y) + offY + 0.5'f32)), 0, h - 1)
        let j = sy * w + sx
        let zY = zBuf[j]
        let vY = scaledVel[j]
        let spdY = speed[j]

        let f = softDepthCompare(zY, zX)
        let b = softDepthCompare(zX, zY)
        let yCov = softCylinder(dist, spdY) * velDirAlign(vY[0], vY[1], spdY, offX, offY, dist)
        let xCov = softCylinder(dist, spdX) * velDirAlign(vX[0], vX[1], spdX, offX, offY, dist)
        let alpha = max(f * yCov, b * xCov)
        let cY = src[j]
        acc[0] += cX[0] + (cY[0] - cX[0]) * alpha
        acc[1] += cX[1] + (cY[1] - cX[1]) * alpha
        acc[2] += cX[2] + (cY[2] - cX[2]) * alpha

      pixels[idx] = [acc[0] * InvTaps, acc[1] * InvTaps, acc[2] * InvTaps]

proc applyCompGradeLinear*(
    bundle: AovBundle,
    grade: CompGrade
): seq[Vec3] =
  ## Non-destructively comp & grade a linear `AovBundle` in pure fast Nim, returning
  ## only the scene-linear graded buffer (zero display-tonemap or sRGB Image allocation):
  ## 1. Scene-linear LPE lobe recombination (`diffuse`, `specular`, `emission` gains)
  ## 2. Anti-aliased Cryptomatte piece isolation grade (`isolatePrefix`, `isolateGain`)
  ## 3. Sky-mask gain & depth-based Beer-Lambert aerial haze
  ## 4. Depth-aware Tile-Max VectorBlur (`vectorBlurShutter`)
  ## 5. Linear photographic exposure (`2^exposureStops`)
  ## 6. ASC CDL lift/gamma/gain (`pow(max(0, c * gain + lift), 1 / gamma)`)
  ## 7. Linear 18%-grey pivot contrast & Rec.709 saturation
  ## 8. Optical corner vignette
  ## 9. Multi-scale linear HDR bloom, anamorphic streak flare & lateral CA.
  let w = bundle.width
  let h = bundle.height
  let n = w * h
  if w <= 0 or h <= 0 or int64(w) * int64(h) > writer.MaxImagePixels or bundle.beauty.len != n:
    raise newException(ValueError, "Invalid AovBundle dimensions or beauty buffer length")
  validateGrade(grade)

  let farSky = effectiveFarSky(bundle)
  let hasDepth = bundle.depth.len == n
  let hasLpe = bundle.diffuse.len == n and bundle.specular.len == n and bundle.emission.len == n
  let applyLpe = hasLpe and (
    grade.diffuseGain != [1.0'f32, 1.0'f32, 1.0'f32] or
    grade.specularGain != [1.0'f32, 1.0'f32, 1.0'f32] or
    grade.emissionGain != [1.0'f32, 1.0'f32, 1.0'f32]
  )
  let applyIsolate = grade.isolatePrefix.len > 0 and grade.isolateGain != [1.0'f32, 1.0'f32, 1.0'f32]
  let isolateMask = if applyIsolate: extractPieceMask(bundle, grade.isolatePrefix) else: @[]
  let applyVectorBlur = grade.vectorBlurShutter > 0.0'f32 and bundle.velocity.len == n

  let expMult = pow(2.0'f32, grade.exposureStops)
  let invGamma = [
    1.0'f32 / max(grade.gamma[0], 0.05'f32),
    1.0'f32 / max(grade.gamma[1], 0.05'f32),
    1.0'f32 / max(grade.gamma[2], 0.05'f32),
  ]
  let applyExp = expMult != 1.0'f32
  let applyCdl =
    grade.lift != [0.0'f32, 0.0'f32, 0.0'f32] or
    grade.gamma != [1.0'f32, 1.0'f32, 1.0'f32] or
    grade.gain != [1.0'f32, 1.0'f32, 1.0'f32]
  let applyContrast = grade.contrast != 1.0'f32
  let applySat = grade.saturation != 1.0'f32
  let applyVig = grade.vignette > 0.0'f32
  let invW = 2.0'f32 / float32(w)
  let invH = 2.0'f32 / float32(h)

  result = newSeq[Vec3](n)

  # Pass 1: Pre-shutter scene-linear comp (LPE relight -> Cryptomatte isolate -> Sky/Fog)
  for i in 0 ..< n:
    var c: Vec3
    if applyLpe:
      let d0 = bundle.diffuse[i]
      let s0 = bundle.specular[i]
      let e0 = bundle.emission[i]
      for k in 0 .. 2:
        let dv = if isFinite(d0[k]) and d0[k] > 0.0'f32: d0[k] else: 0.0'f32
        let sv = if isFinite(s0[k]) and s0[k] > 0.0'f32: s0[k] else: 0.0'f32
        let ev = if isFinite(e0[k]) and e0[k] > 0.0'f32: e0[k] else: 0.0'f32
        c[k] = dv * grade.diffuseGain[k] + sv * grade.specularGain[k] + ev * grade.emissionGain[k]
    else:
      let raw = bundle.beauty[i]
      c = [
        (if isFinite(raw[0]) and raw[0] > 0.0'f32: raw[0] else: 0.0'f32),
        (if isFinite(raw[1]) and raw[1] > 0.0'f32: raw[1] else: 0.0'f32),
        (if isFinite(raw[2]) and raw[2] > 0.0'f32: raw[2] else: 0.0'f32),
      ]

    if applyIsolate:
      let m = isolateMask[i]
      if m > 0.0'f32:
        c[0] *= 1.0'f32 + (grade.isolateGain[0] - 1.0'f32) * m
        c[1] *= 1.0'f32 + (grade.isolateGain[1] - 1.0'f32) * m
        c[2] *= 1.0'f32 + (grade.isolateGain[2] - 1.0'f32) * m

    if hasDepth:
      let d = bundle.depth[i]
      let isSky = (not isFinite(d)) or d <= 0.0'f32 or d >= farSky
      if isSky:
        c[0] *= grade.skyGain[0]
        c[1] *= grade.skyGain[1]
        c[2] *= grade.skyGain[2]
      elif grade.fogDensity > 0.0'f32:
        let fogDist = max(0.0'f32, d - grade.fogStartM)
        let trans = exp(-grade.fogDensity * fogDist)
        c[0] = grade.fogColor[0] + (c[0] - grade.fogColor[0]) * trans
        c[1] = grade.fogColor[1] + (c[1] - grade.fogColor[1]) * trans
        c[2] = grade.fogColor[2] + (c[2] - grade.fogColor[2]) * trans

    result[i] = c

  # Pass 2: Depth-Aware Tile-Max VectorBlur in linear HDR space
  if applyVectorBlur:
    applyTileMaxVectorBlurLinear(
      result,
      bundle.velocity,
      bundle.depth,
      farSky,
      w, h,
      grade.vectorBlurShutter,
    )

  # Pass 3: Exposure, ASC CDL, linear contrast/saturation, optical vignette
  if applyExp or applyCdl or applyContrast or applySat or applyVig:
    for y in 0 ..< h:
      let v = 1.0'f32 - (float32(y) + 0.5'f32) * invH
      let v2 = v * v
      let rowOff = y * w
      for x in 0 ..< w:
        let i = rowOff + x
        var c = result[i]

        if applyExp:
          c[0] *= expMult
          c[1] *= expMult
          c[2] *= expMult

        if applyCdl:
          for k in 0..2:
            let base = max(0.0'f32, c[k] * grade.gain[k] + grade.lift[k])
            c[k] = if invGamma[k] == 1.0'f32: base else: pow(base, invGamma[k])

        if applyContrast:
          for k in 0..2:
            if c[k] > 0.0'f32:
              c[k] = 0.18'f32 * pow(c[k] * (1.0'f32 / 0.18'f32), grade.contrast)

        if applySat:
          let lum = 0.2126'f32 * c[0] + 0.7152'f32 * c[1] + 0.0722'f32 * c[2]
          for k in 0..2:
            c[k] = max(0.0'f32, lum + grade.saturation * (c[k] - lum))

        if applyVig:
          let u = (float32(x) + 0.5'f32) * invW - 1.0'f32
          let r2 = clamp(0.58'f32 * (u * u + v2), 0.0'f32, 1.0'f32)
          let vig = clamp(1.0'f32 - grade.vignette * r2, 0.0'f32, 1.0'f32)
          c[0] *= vig
          c[1] *= vig
          c[2] *= vig

        result[i] = c

  # 6. Multi-scale HDR bloom in linear space
  if grade.bloomStrength > 0.0'f32:
    applyBloomLinear(result, w, h, grade.bloomStrength, grade.bloomThreshold)

  # 7. Linear-HDR anamorphic streak flare (diffuse white <= 1.0 never streaks)
  if grade.anamorphicStreak > 0.0'f32:
    let tint =
      if grade.streakTint == [0.0'f32, 0.0'f32, 0.0'f32]: DefaultAnamorphicTint
      else: grade.streakTint
    applyAnamorphicStreakLinear(
      result, w, h,
      strength = grade.anamorphicStreak,
      threshold = grade.streakThreshold,
      tint = tint,
    )

  # 8. Subtle radial edge-weighted lateral chromatic aberration in linear HDR space
  if grade.chromaAberration > 0.0'f32:
    applyChromaAberrationLinear(result, w, h, grade.chromaAberration)

proc applyCompGrade*(
    bundle: AovBundle,
    grade: CompGrade
): tuple[gradedLinear: seq[Vec3], srgbImage: Image] =
  ## Non-destructively comp & grade a linear `AovBundle` in pure fast Nim, returning
  ## both the linear HDR graded buffer and the filmic AgX (or legacy ACES) display
  ## transform ready for `savePng`.
  result.gradedLinear = applyCompGradeLinear(bundle, grade)
  let w = bundle.width
  let h = bundle.height
  let n = w * h
  let farSky = effectiveFarSky(bundle)
  let hasDepth = bundle.depth.len == n

  # 9. Filmic AgX (or legacy ACES) display transform -> display-linear Image for `savePng`
  result.srgbImage = Image(
    width: int32(w),
    height: int32(h),
    rgba: newSeq[Vec4](n),
    depthM: newSeq[float32](n),
    labels: newSeq[uint32](n),
  )

  let hasIds = bundle.pieceId.len == n
  for i in 0 ..< n:
    let c = result.gradedLinear[i]
    let mapped =
      if grade.useAgx:
        agxTonemap(c, contrast = 1.28'f32, saturation = 1.28'f32, exposureScale = 1.48'f32)
      else:
        legacyAcesTonemap(c)
    result.srgbImage.rgba[i] = [mapped[0], mapped[1], mapped[2], 1.0'f32]
    if hasDepth:
      let d = bundle.depth[i]
      result.srgbImage.depthM[i] =
        if isFinite(d) and d > 0.0'f32 and d < farSky: d else: 0.0'f32
    if hasIds and bundle.pieceId[i] >= 0'i32:
      result.srgbImage.labels[i] = uint32(bundle.pieceId[i] + 1'i32)

proc gradeLinearFrame*(img: Image, grade: CompGrade): Image =
  ## Apply `grade` (exposure, ASC CDL, contrast, saturation, optional depth fog/sky gain,
  ## vignette, bloom, and AgX/ACES display transform) to any linear `Image` in one call.
  let w = int(img.width)
  let h = int(img.height)
  let n = w * h
  if w <= 0 or h <= 0 or int64(w) * int64(h) > writer.MaxImagePixels or img.rgba.len != n:
    raise newException(ValueError, "Invalid linear Image dimensions or rgba buffer length")

  var bundle = AovBundle(
    width: w,
    height: h,
    beauty: newSeq[Vec3](n),
    farSkyDepthM: DefaultFarSkyDepthM,
  )
  for i in 0 ..< n:
    let c = img.rgba[i]
    bundle.beauty[i] = [
      (if isFinite(c[0]) and c[0] > 0.0'f32: c[0] else: 0.0'f32),
      (if isFinite(c[1]) and c[1] > 0.0'f32: c[1] else: 0.0'f32),
      (if isFinite(c[2]) and c[2] > 0.0'f32: c[2] else: 0.0'f32),
    ]

  let hasLabels = img.labels.len == n
  if img.depthM.len == n:
    bundle.depth = newSeq[float32](n)
    for i in 0 ..< n:
      let d = img.depthM[i]
      let isSkyLabel = hasLabels and img.labels[i] == 0'u32
      if isSkyLabel or not isFinite(d) or d <= 0.0'f32 or d >= DefaultFarSkyDepthM:
        bundle.depth[i] = DefaultFarSkyDepthM
      else:
        bundle.depth[i] = d

  if hasLabels:
    bundle.pieceId = newSeq[int32](n)
    for i in 0 ..< n:
      bundle.pieceId[i] =
        if img.labels[i] == 0'u32: -1'i32
        else: int32(img.labels[i]) - 1'i32

  result = applyCompGrade(bundle, grade).srgbImage

proc saveGradedOutput*(
    bundle: AovBundle,
    grade: CompGrade,
    outPngPath: string,
    outLinearPath = ""
) =
  ## Apply `grade` to `bundle` and write graded lossless sRGB PNG (plus optional
  ## graded LookDev `LIN1` linear buffer for `departments/lookdev/metrics.py`).
  let (gradedLin, srgbImg) = applyCompGrade(bundle, grade)
  let pngDir = parentDir(outPngPath)
  if pngDir.len > 0:
    createDir(pngDir)
  checkIssues(savePng(srgbImg, outPngPath))
  if outLinearPath.len > 0:
    let linDir = parentDir(outLinearPath)
    if linDir.len > 0:
      createDir(linDir)
    writeLin1(bundle.width, bundle.height, gradedLin, outLinearPath)

proc applyCompGradeToLight*(light: var Studio, grade: CompGrade) =
  ## Transfer a `CompGrade`'s photographic exposure, ASC CDL lift/gamma/gain,
  ## 18%-grey contrast, Rec.709 saturation, radial HDR bloom, vignette, and
  ## filmic tone-map emulsion directly onto `light` (`Studio`) so the native
  ## GPU finish shader (`gpu_finish.nim`) and CPU `develop` execute the grade
  ## zero-copy in-pipeline without falling back to host `withPostLinear`.
  validateGrade(grade)
  let baseExp = if isFinite(light.exposure) and light.exposure > 0.0'f32: light.exposure else: 1.0'f32
  light.exposure = baseExp * pow(2.0'f32, grade.exposureStops)
  light.gradeActive = true
  light.gradeLift = grade.lift
  light.gradeGamma = grade.gamma
  light.gradeGain = grade.gain
  light.gradeContrast = grade.contrast
  light.gradeSaturation = grade.saturation
  light.bloom = grade.bloomStrength
  light.gradeBloomThreshold = if grade.bloomThreshold > 0.0'f32: grade.bloomThreshold else: 0.95'f32
  light.vignette = clamp(grade.vignette, 0.0'f32, 1.0'f32)
  light.film = if grade.useAgx: fmAgX else: fmAcesLegacy
