## Standardized VFX LookDev Turntable & Greybox Playblast Pipeline (`sculpt/studio_pipeline`).
##
## Import: `import sculpt/studio_pipeline` (zero circular imports; builds on `sculpt/compose` & OIDN).
##
## Two foundational VFX studio tools for fast layout blocking and calibrated lookdev sign-off:
## 1. **Greybox Playblast & 3D Motion-Arc Overlays** (lock framing, lenses, pacing & contact pins):
##    - `PlayblastStyle`, `defaultPlayblastStyle()` (18% neutral set clay, warm hero clay, terracotta actor clay)
##    - `applyPlayblastOverride(ex, style = defaultPlayblastStyle(), actorPrefixes = @[])`
##    - `MotionArcPoint(pos, isContact, speedMps)`
##    - `emitMotionArcs(art, name, pts, tubeRadius = 0.018, tickRadius = 0.035)`
##    - `renderPlayblast(sc, frames, outDir, style = defaultPlayblastStyle(), arcs = @[], fps = 24, encodeMp4 = false)`
## 2. **Standardized VFX LookDev Turntable** (auto-ground, auto-frame 50mm, grey/chrome/6-chip rig, 3 light rigs):
##    - `TurntableLightRig` (`ttOvercast`, `ttGoldenRake`, `ttNightKey`), `TurntableResult`
##    - `emitCalibrationSpheres(art, camPos, camAim, rigDistM, aspect = 4.0 / 3.0)`
##    - `renderTurntable(assetName, emitAsset, outDir, anglesDeg = [0, 90, 180, 270], rigs = [...], ...)`
##
## Quick example:
##   import sculpt/[compose, studio_pipeline]
##   let pbFrames = renderPlayblast(sc, [0, 12, 24], "build/playblast", arcs = @[ballArc], encodeMp4 = true)
##   let tt = renderTurntable("hero_prop", proc(art: var Sculpture) =
##     art.put(root(), "body", blockMesh(vec3(0.4, 0.6, 0.4), metres(0.02)), paintCrimson())
##   , "build/turntable")
##   # Inspect linear radiometry:
##   #   python3 departments/lookdev/metrics.py frame build/turntable/overcast_000.png --linear build/turntable/overcast_000.lin
##   # Stitch contact sheet:
##   #   ./sculpt sheet build/turntable --out build/turntable/sheet.png --title "Hero LookDev"
import std/[math, monotimes, os, osproc, strutils, times]
import ./compose
import ./denoise as oidn
when defined(sculptDevelopment) and defined(animWithGl):
  import ./gpu_trace

type
  PlayblastStyle* = object
    setClay*: Finish
    heroClay*: Finish
    actorClay*: Finish
    stripVolumes*: bool
    width*, height*, samples*: int

  MotionArcPoint* = object
    pos*: Vec3
    isContact*: bool
    speedMps*: float32

  TurntableLightRig* = enum
    ttOvercast
    ttGoldenRake
    ttNightKey

  TurntableResult* = object
    frames*: seq[string]
    linearFiles*: seq[string]
    elapsedMs*: float64
    assetHeightM*, assetRadiusM*: float32

# ---------------------------------------------------------------------------
# Internal Helpers: Semantic Classification, Procedural Skies & Mesh Builders
# ---------------------------------------------------------------------------

func splitSegmentsLower(name: string): seq[string] =
  let clean = name.toLowerAscii().strip(chars = {'/'})
  if clean.len == 0:
    return @[]
  clean.split('/')

func segMatchesToken(seg, token: string): bool {.inline.} =
  seg == token or seg.startsWith(token & "_") or seg.startsWith(token & ".") or
    seg.endsWith("_" & token)

func isMotionArcPiece(name: string): bool =
  let segs = splitSegmentsLower(name)
  for seg in segs:
    if seg.startsWith("playblast_arc") or seg.startsWith("motion_arc"):
      return true
  false

func isSetPiece(name: string): bool =
  let segs = splitSegmentsLower(name)
  const setTokens = [
    "room", "ground", "terrain", "set",
    "floor", "yard", "wall", "ceiling",
    "slab", "tarmac", "road", "pavement",
    "backdrop", "cyclorama", "country", "scenery",
    "architecture", "sky", "plinth"
  ]
  for seg in segs:
    for tok in setTokens:
      if segMatchesToken(seg, tok):
        return true
  false

func isActorPiece(name: string, actorPrefixes: openArray[string]): bool =
  let segs = splitSegmentsLower(name)
  const actorTokens = ["actor", "crew", "human", "cast"]
  for seg in segs:
    for tok in actorTokens:
      if segMatchesToken(seg, tok):
        return true
    for rawPrefix in actorPrefixes:
      let p = rawPrefix.toLowerAscii().strip(chars = {'/'})
      if p.len > 0 and segMatchesToken(seg, p):
        return true
  false

proc playblastStudioSky(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  ## Clean neutral two-tone studio dome for noise-free clay playblasts at 1-2 spp.
  discard eye; discard tick
  let d = safeUnit(ray.rawVec3, vec3(0'f32, 1'f32, 0'f32))
  let h = d[1]
  if h < 0'f32:
    return lerp(vec3(0.24'f32, 0.26'f32, 0.29'f32), vec3(0.08'f32, 0.09'f32, 0.11'f32), smoothstep(0'f32, 0.35'f32, -h))
  let zenith = vec3(0.32'f32, 0.36'f32, 0.43'f32)
  let horizon = vec3(0.62'f32, 0.65'f32, 0.70'f32)
  lerp(zenith, horizon, exp(-h * 3.2'f32))

proc turntableNightSky(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  ## Calibrated moonlit twilight-night procedural sky with subtle reflection bands
  ## so dark chrome/clearcoat surfaces reveal specular structure without milky blacks.
  discard tick
  let d = safeUnit(ray.rawVec3, vec3(0'f32, 1'f32, 0'f32))
  let h = d[1]
  if h < 0'f32:
    return lerp(vec3(0.040'f32, 0.052'f32, 0.080'f32), vec3(0.008'f32, 0.011'f32, 0.018'f32), smoothstep(0'f32, 0.18'f32, -h))
  const moonDir = sunDirFromAngles(-52'f32, 34'f32)
  const keyBounce = sunDirFromAngles(128'f32, 26'f32)
  const horizon = vec3(0.085'f32, 0.125'f32, 0.215'f32)
  const zenith = vec3(0.012'f32, 0.022'f32, 0.058'f32)
  let baseSky = lerp(zenith, horizon, exp(-h * 4.8'f32))
  let p = (d + eye.rawVec3 * (1'f32 / 2400'f32)) * (1.5'f32 / (h + 0.20'f32))
  let wisps = fbm3(vec3(p[0] * 1.2'f32, p[1] * 2.2'f32, p[2] * 1.5'f32), 4, 97'u32)
  let band = smoothstep(-0.22'f32, 0.26'f32, wisps) * smoothstep(0.03'f32, 0.25'f32, h)
  let moonCos = max(0'f32, dot(d, moonDir))
  let keyCos = max(0'f32, dot(d, keyBounce))
  let moonGlow = vec3(0.32'f32, 0.48'f32, 0.85'f32) * (0.22'f32 * moonCos * moonCos + 1.15'f32 * pow(moonCos, 24'f32))
  let warmRim = vec3(0.95'f32, 0.56'f32, 0.26'f32) * (0.35'f32 * pow(keyCos, 16'f32))
  let cloudTint = vec3(0.11'f32, 0.16'f32, 0.28'f32) * clamp(0.85'f32 - 0.9'f32 * wisps, 0.25'f32, 1.35'f32)
  lerp(baseSky, cloudTint, band * 0.65'f32) + moonGlow + warmRim

func rigTagName(rig: TurntableLightRig): string {.inline.} =
  case rig
  of ttOvercast: "overcast"
  of ttGoldenRake: "golden_rake"
  of ttNightKey: "night_key"

func formatAngleTag(deg: float32): string =
  let normDeg = ((deg mod 360.0'f32) + 360.0'f32) mod 360.0'f32
  let rounded = round(normDeg)
  if abs(normDeg - rounded) < 1e-3'f32:
    let iv = int(rounded) mod 360
    align($iv, 3, '0')
  else:
    formatFloat(normDeg, ffDecimal, 1).replace(".", "p")

func speedHeatColor(t: float32): Vec3 {.inline.} =
  ## Map normalized speed `t in [0, 1]` from cool cyan -> emerald-teal -> warm amber.
  let u = clamp(t, 0'f32, 1'f32)
  let cCool = srgb(0.08'f32, 0.86'f32, 0.96'f32)
  let cMid = srgb(0.32'f32, 0.90'f32, 0.52'f32)
  let cWarm = srgb(1.00'f32, 0.56'f32, 0.08'f32)
  if u <= 0.5'f32:
    lerp(cCool, cMid, u * 2.0'f32)
  else:
    lerp(cMid, cWarm, (u - 0.5'f32) * 2.0'f32)

proc buildArcTubeMesh(positions: openArray[Vec3], radius: float32, sides = 10): Mesh =
  ## Build a robust multi-segment cylindrical trajectory ribbon/tube that handles
  ## arbitrary sharp bounces or velocity reversals without sweep-frame singularities.
  ## Guaranteed to pass `Mesh.validate()`.
  if positions.len < 2 or not isFinite(radius) or radius <= 0'f32 or sides < 4:
    raise newException(ValueError, "buildArcTubeMesh requires >= 2 points, positive radius, sides >= 4")

  let minSegLen = max(1e-4'f32, radius * 0.25'f32)
  var cleanPts = newSeqOfCap[Vec3](positions.len)
  cleanPts.add positions[0]
  for i in 1 ..< positions.len:
    if length(positions[i] - cleanPts[^1]) >= minSegLen:
      cleanPts.add positions[i]
  if cleanPts.len < 2 and length(positions[^1] - positions[0]) > 1e-4'f32:
    cleanPts.add positions[^1]
  if cleanPts.len < 2:
    return nil

  result = Mesh()
  let segCount = cleanPts.len - 1
  for s in 0 ..< segCount:
    let a = cleanPts[s]
    let b = cleanPts[s + 1]
    let delta = b - a
    let segLen = length(delta)
    if segLen <= 1e-5'f32:
      continue
    let t = delta * (1.0'f32 / segLen)
    let hint = if abs(t[1]) < 0.88'f32: vec3(0'f32, 1'f32, 0'f32) else: vec3(1'f32, 0'f32, 0'f32)
    let n = unit(cross(t, hint))
    let bitan = cross(t, n)

    let baseIdx = result.vertices.len.int32
    let v0 = float32(s) / float32(segCount)
    let v1 = float32(s + 1) / float32(segCount)
    for j in 0 ..< sides:
      let ang = Turn * float32(j) / float32(sides)
      let radDir = unit(n * cos(ang) + bitan * sin(ang))
      let offset = radDir * radius
      let u = float32(j) / float32(sides)
      result.vertices.add Point[Local](a + offset)
      result.normals.add Normal[Local](radDir)
      result.uv.add [u, v0]
      result.vertices.add Point[Local](b + offset)
      result.normals.add Normal[Local](radDir)
      result.uv.add [u, v1]

    for j in 0 ..< sides:
      let jNext = (j + 1) mod sides
      let a0 = baseIdx + int32(j * 2)
      let b0 = baseIdx + int32(j * 2 + 1)
      let a1 = baseIdx + int32(jNext * 2)
      let b1 = baseIdx + int32(jNext * 2 + 1)
      result.triangles.add [a0, b0, b1]
      result.triangles.add [a0, b1, a1]

    # End caps on first and last segment so the tube terminates cleanly.
    if s == 0:
      let cIdx = result.vertices.len.int32
      let capNorm = Normal[Local](t * -1.0'f32)
      result.vertices.add Point[Local](a)
      result.normals.add capNorm
      result.uv.add [0.5'f32, 0.5'f32]
      for j in 0 ..< sides:
        let ang = Turn * float32(j) / float32(sides)
        let radDir = unit(n * cos(ang) + bitan * sin(ang))
        result.vertices.add Point[Local](a + radDir * radius)
        result.normals.add capNorm
        result.uv.add [0.5'f32 + 0.5'f32 * cos(ang), 0.5'f32 + 0.5'f32 * sin(ang)]
      for j in 0 ..< sides:
        let jNext = (j + 1) mod sides
        result.triangles.add [cIdx, cIdx + 1 + int32(jNext), cIdx + 1 + int32(j)]
    if s == segCount - 1:
      let cIdx = result.vertices.len.int32
      let capNorm = Normal[Local](t)
      result.vertices.add Point[Local](b)
      result.normals.add capNorm
      result.uv.add [0.5'f32, 0.5'f32]
      for j in 0 ..< sides:
        let ang = Turn * float32(j) / float32(sides)
        let radDir = unit(n * cos(ang) + bitan * sin(ang))
        result.vertices.add Point[Local](b + radDir * radius)
        result.normals.add capNorm
        result.uv.add [0.5'f32 + 0.5'f32 * cos(ang), 0.5'f32 + 0.5'f32 * sin(ang)]
      for j in 0 ..< sides:
        let jNext = (j + 1) mod sides
        result.triangles.add [cIdx, cIdx + 1 + int32(j), cIdx + 1 + int32(jNext)]

  if result.triangles.len == 0:
    return nil
  result.validate()

proc buildDiscMesh(radius, height: float32, sides = 24): Mesh =
  ## Flat beveled circular contact marker disc centered at Y = 0.
  let h = height * 0.5'f32
  let bevel = min(radius * 0.12'f32, h * 0.45'f32)
  result = revolve(@[
    (0.0'f32, -h),
    (radius - bevel, -h),
    (radius, -h + bevel),
    (radius, h - bevel),
    (radius - bevel, h),
    (0.0'f32, h),
  ], sides)
  result.validate()

proc buildTurntablePlinthMesh(radius, thickness: float32, sides = 64): Mesh =
  ## Calibrated circular LookDev plinth whose top surface rests exactly at `y = 0.0`.
  let bevel = clamp(min(radius * 0.035'f32, thickness * 0.25'f32), 0.003'f32, 0.03'f32)
  result = revolve(@[
    (0.0'f32, -thickness),
    (radius, -thickness),
    (radius, -bevel),
    (radius - bevel, 0.0'f32),
    (0.0'f32, 0.0'f32),
  ], sides)
  result.validate()

func cameraRigFramePose(origin, right, up, towardCam: Vec3): Pose =
  ## Right-handed rigid frame with X = right, Y = up, Z = towardCam (`-fwd`).
  result = moveBy(origin[0], origin[1], origin[2])
  for j in 0 .. 2:
    result.cols[0][j] = right[j]
    result.cols[1][j] = up[j]
    result.cols[2][j] = towardCam[j]

# ---------------------------------------------------------------------------
# 1. Greybox Playblast & 3D Motion-Arc Overlay
# ---------------------------------------------------------------------------

func defaultPlayblastStyle*(): PlayblastStyle =
  ## Calibrated 3-value clay palette for rapid silhouette, framing, and arc review:
  ## - `setClay`:   18% neutral grey `#6E747C` (rooms, terrain, floors, sets)
  ## - `heroClay`:  warm putty clay  `#8C857B` (hero assets, vehicles, props)
  ## - `actorClay`: terracotta clay  `#9C7A68` (cast, actors, crew, humans)
  PlayblastStyle(
    setClay: enamelHex("#6E747C", roughness = 0.86'f32, metallic = 0.0'f32),
    heroClay: enamelHex("#8C857B", roughness = 0.72'f32, metallic = 0.0'f32),
    actorClay: enamelHex("#9C7A68", roughness = 0.76'f32, metallic = 0.0'f32),
    stripVolumes: true,
    width: 480,
    height: 270,
    samples: 2,
  )

proc applyPlayblastOverride*(
    ex: var Exposure,
    style = defaultPlayblastStyle(),
    actorPrefixes: openArray[string] = @[]
) =
  ## Convert an evaluated `Exposure` into clean 3-tone clay playblast mode in O(N) (< 1 ms).
  ## Preserves `playblast_arc_*` / `motion_arc_*` overlays, strips heavy volumetric media when
  ## `style.stripVolumes = true`, and installs readable directional key + soft fill + `fmAgX`.
  for p in ex.art.pieces.mitems:
    let idStr = string(p.id)
    if isMotionArcPiece(idStr):
      continue
    if isSetPiece(idStr):
      p.finish = style.setClay
    elif isActorPiece(idStr, actorPrefixes):
      p.finish = style.actorClay
    else:
      p.finish = style.heroClay

  if style.stripVolumes:
    ex.light.volumes.setLen(0)
    ex.light.air = default(Atmosphere)
    ex.light.extinction = vec3(0'f32, 0'f32, 0'f32)
    ex.light.hazeStart = 0'f32
    ex.light.openAir = default(OpenAir)
    ex.light.causticCasters.setLen(0)

  let keyDir = sunDirFromAngles(-125'f32, 42'f32)
  ex.light.useMeshLights = true
  ex.light.diffuseBounces = 1
  ex.light.bounceSky = true
  ex.light.sun = sunlight(Direction[World](keyDir), vec3(5.4'f32, 5.1'f32, 4.7'f32), degrees(4.0'f32))
  ex.light.keyDir = keyDir
  ex.light.rimDir = sunDirFromAngles(55'f32, 28'f32)
  ex.light.key = vec3(2.4'f32, 2.25'f32, 2.05'f32)
  ex.light.fill = vec3(0.42'f32, 0.46'f32, 0.52'f32)
  ex.light.rim = vec3(0.55'f32, 0.65'f32, 0.80'f32)
  ex.light.environment = playblastStudioSky
  ex.light.horizon = vec3(0.62'f32, 0.65'f32, 0.70'f32)
  ex.light.zenith = vec3(0.32'f32, 0.36'f32, 0.43'f32)
  ex.light.film = fmAgX
  ex.light.exposure = 1.0'f32
  ex.light.bloom = 0.0'f32
  ex.light.halation = 0.0'f32
  ex.light.grain = 0.0'f32
  ex.light.vignette = 0.08'f32
  ex.light.aperture = 0.0'f32
  ex.light.opticalLens = default(OpticalPrescription)
  ex.light.spectral = false
  ex.light.shadeReflections = false
  ex.light.contactRange = 0.35'f32

proc emitMotionArcs*(
    art: var Sculpture,
    name: string,
    pts: openArray[MotionArcPoint],
    tubeRadius = 0.018'f32,
    tickRadius = 0.035'f32
) =
  ## Emit a 3D motion-arc overlay into `art`:
  ## - continuous trajectory tube (`tubeRadius`),
  ## - evenly-spaced velocity tick spheres (`tickRadius`, cool cyan -> warm amber by speed),
  ## - crisp green contact disc markers wherever `isContact == true`.
  ## All emitted meshes are validated with `Mesh.validate()`.
  if name.len == 0 or '/' in name:
    raise newException(ValueError, "emitMotionArcs requires a non-empty name without '/'")
  if not isFinite(tubeRadius) or tubeRadius <= 0'f32:
    raise newException(ValueError, "emitMotionArcs requires positive finite tubeRadius")
  if not isFinite(tickRadius) or tickRadius <= 0'f32:
    raise newException(ValueError, "emitMotionArcs requires positive finite tickRadius")
  if pts.len == 0:
    return

  var minSpd = Inf.float32
  var maxSpd = -Inf.float32
  var positions = newSeqOfCap[Vec3](pts.len)
  for i, pt in pts:
    if not isFinite(pt.pos) or not isFinite(pt.speedMps) or pt.speedMps < 0'f32:
      raise newException(ValueError, "emitMotionArcs point " & $i & " has invalid position or negative/nonfinite speed")
    positions.add pt.pos
    if pt.speedMps < minSpd: minSpd = pt.speedMps
    if pt.speedMps > maxSpd: maxSpd = pt.speedMps

  let arcMount = child(root(), "playblast_arc_" & name, identity[Local, Local]())

  # 1. Trajectory ribbon/tube
  if positions.len >= 2:
    let tubeMesh = buildArcTubeMesh(positions, tubeRadius, sides = 10)
    if tubeMesh != nil:
      let tubeFinish = enamel(
        srgb(0.16'f32, 0.72'f32, 0.96'f32),
        metal = 0.0'f32,
        roughness = 0.35'f32,
        glow = srgb(0.16'f32, 0.72'f32, 0.96'f32) * 0.38'f32,
      )
      art.put(arcMount, "tube", tubeMesh, tubeFinish)

  # 2. Velocity tick spheres (evenly-spaced sample stride so dense curves stay readable)
  let tickSphere = ball(tickRadius, sides = 16, slices = 10)
  tickSphere.validate()
  let maxTicks = 48
  let stride = max(1, (pts.len + maxTicks - 1) div maxTicks)
  let spdSpan = maxSpd - minSpd

  for i in 0 ..< pts.len:
    let isEndpoint = (i == 0 or i == pts.len - 1)
    if (i mod stride != 0) and not isEndpoint and not pts[i].isContact:
      continue
    let t = if spdSpan > 1e-4'f32: (pts[i].speedMps - minSpd) / spdSpan else: 0.5'f32
    let col = speedHeatColor(t)
    let tickFinish = enamel(
      col,
      metal = 0.0'f32,
      roughness = 0.32'f32,
      glow = col * 0.45'f32,
    )
    let p = pts[i].pos
    art.put(arcMount, "tick_" & $i, tickSphere, tickFinish, moveBy(p[0], p[1], p[2]))

  # 3. Crisp green contact pin discs wherever isContact == true
  let discThick = max(0.008'f32, tubeRadius * 0.65'f32)
  let discRadius = max(tickRadius * 2.2'f32, tubeRadius * 3.0'f32)
  let contactDisc = buildDiscMesh(discRadius, discThick, sides = 24)
  let contactColor = srgb(0.10'f32, 0.92'f32, 0.30'f32)
  let contactFinish = enamel(
    contactColor,
    metal = 0.0'f32,
    roughness = 0.28'f32,
    glow = contactColor * 0.60'f32,
  )
  for i, pt in pts:
    if pt.isContact:
      let p = pt.pos
      art.put(
        arcMount,
        "contact_" & $i,
        contactDisc,
        contactFinish,
        moveBy(p[0], p[1] + discThick * 0.5'f32 + 0.002'f32, p[2]),
      )

proc renderPlayblast*(
    sc: ComposedScene,
    frames: openArray[int],
    outDir: string,
    style = defaultPlayblastStyle(),
    arcs: openArray[seq[MotionArcPoint]] = @[],
    fps = 24,
    encodeMp4 = false,
    useGpu = false,
    gpuDevice = "7900 XTX"
): seq[string] =
  ## Render ultra-fast multi-threaded OIDN clay playblast PNGs (`480x270`, 1-2 spp by default)
  ## with optional 3D motion-arc overlays, optional `ffmpeg` MP4 encode (`playblast.mp4`),
  ## and optional Tier-2 Vulkan ray-query GPU dispatch (`useGpu = true`) with clean CPU fallback.
  if sc == nil:
    raise newException(ValueError, "renderPlayblast requires a non-nil ComposedScene")
  if frames.len == 0:
    raise newException(ValueError, "renderPlayblast requires at least one frame")
  if style.width <= 0 or style.height <= 0 or style.samples <= 0 or fps <= 0:
    raise newException(ValueError, "renderPlayblast requires positive width, height, samples, and fps")

  createDir(outDir)
  let ed = sc.compileEdit()
  let ticksPerFrame = 48000'i64 div int64(fps)
  let workers = clamp(countProcessors(), 4, 24)
  let pbTake = take(
    width = style.width,
    samples = style.samples,
    workers = workers,
    height = style.height,
    fps = Rate(num: int32(fps), den: 1),
  ).nativeFiltered(oidn.denoise)

  var activeTake = pbTake
  var gpuActive = false
  when defined(sculptDevelopment) and defined(animWithGl):
    var gpuPt: GpuPathTracer
    defer:
      if gpuPt.initialized:
        gpuPt.destroy()
    if useGpu:
      let devName = if gpuDevice.len > 0: gpuDevice else: getEnv("SCULPT_GPU", "7900 XTX")
      try:
        gpuPt = openDiscreteGpu(devName)
        let trace: LinearTracer = proc(scene: Exposure, w, h, samples: int,
                                       salt: uint32, guides: ptr Guides): Image =
          var pass = gpuPt.renderGpu(
            scene.art, w, h, scene.light,
            spp = samples, frameSeed = salt,
            bakeMaterials = true, matchLightSampling = true,
            resident = true, primaryWorkers = 0,
          )
          if guides != nil:
            guides[] = move(pass.guides)
          result = move(pass.image)
        activeTake = pbTake.withTracer(gpuTransportId("gpuResident", gpuPt.device.renderer), trace, nil)
        gpuActive = true
      except CatchableError as err:
        echo "[studio_pipeline] GPU unavailable (", err.msg, "), falling back to CPU Embree for playblast"
  else:
    if useGpu:
      echo "[studio_pipeline] GPU dispatch requires -d:sculptDevelopment -d:animWithGl; falling back to CPU Embree for playblast"

  var actorNames: seq[string]
  for a in sc.castActors:
    if a.name.len > 0:
      actorNames.add a.name
  let capturedActors = actorNames
  let capturedStyle = style
  var capturedArcs = newSeq[seq[MotionArcPoint]](arcs.len)
  for i, arc in arcs:
    capturedArcs[i] = arc

  result = newSeqOfCap[string](frames.len)
  for f in frames:
    let tk = Tick(max(0'i64, int64(f) * ticksPerFrame))
    let baseComp = ed.compositionAt(tk)
    let pbComp: Composition = proc(t: Tick): Exposure =
      result = baseComp(t)
      applyPlayblastOverride(result, capturedStyle, capturedActors)
      for idx, arcPts in capturedArcs:
        if arcPts.len > 0:
          result.art.emitMotionArcs("arc_" & $idx, arcPts)
    var rf: RenderedFrame
    if gpuActive:
      try:
        rf = pbComp.expose(f, activeTake)
      except CatchableError as err:
        echo "[studio_pipeline] GPU playblast trace failed (", err.msg, "), falling back to CPU Embree"
        gpuActive = false
        activeTake = pbTake
        rf = pbComp.expose(f, pbTake)
    else:
      rf = pbComp.expose(f, pbTake)
    let pngPath = outDir / ("playblast_" & align($f, 4, '0') & ".png")
    savePng(rf, pngPath)
    result.add pngPath

  if encodeMp4 and result.len > 0:
    let mp4Path = outDir / "playblast.mp4"
    let listPath = outDir / ".playblast_concat.txt"
    var listLines = newSeqOfCap[string](result.len + 1)
    let frameDur = formatFloat(1.0 / float64(fps), ffDecimal, 6)
    for png in result:
      listLines.add "file '" & absolutePath(png).replace("'", "'\\''") & "'"
      listLines.add "duration " & frameDur
    listLines.add "file '" & absolutePath(result[^1]).replace("'", "'\\''") & "'"
    writeFile(listPath, listLines.join("\n") & "\n")
    defer:
      if fileExists(listPath):
        removeFile(listPath)
    let cmd = "ffmpeg -y -f concat -safe 0 -i " & quoteShell(listPath) &
      " -vsync vfr -c:v libx264 -pix_fmt yuv420p -crf 20 " & quoteShell(mp4Path)
    let (output, code) = execCmdEx(cmd)
    if code != 0:
      raise newException(IOError, "renderPlayblast ffmpeg MP4 encode failed (exit " & $code & "): " & output)

# ---------------------------------------------------------------------------
# 2. Standardized VFX LookDev Turntable
# ---------------------------------------------------------------------------

proc emitCalibrationSpheres*(
    art: var Sculpture,
    camPos, camAim: Point[World],
    rigDistM: float32,
    aspect = 4.0'f32 / 3.0'f32
) =
  ## Place a camera-locked lower-left LookDev calibration rig into `art`:
  ## - 18% neutral matte grey sphere (`vec3(0.18, 0.18, 0.18)`, roughness `0.85`),
  ## - 100% mirror chrome sphere (`vec3(0.95, 0.95, 0.95)`, metallic `1.0`, roughness `0.02`),
  ## - 6-chip linear calibration chart (white 0.72, 18% grey, black 0.03, crimson, emerald, cobalt).
  if not isFinite(camPos) or not isFinite(camAim):
    raise newException(ValueError, "emitCalibrationSpheres requires finite camPos and camAim")
  if not isFinite(rigDistM) or rigDistM <= 1e-3'f32:
    raise newException(ValueError, "emitCalibrationSpheres requires positive finite rigDistM")
  if not isFinite(aspect) or aspect <= 0.1'f32:
    raise newException(ValueError, "emitCalibrationSpheres requires positive finite aspect")

  let eye = camPos.rawVec3
  let aim = camAim.rawVec3
  let fwdVec = aim - eye
  if length(fwdVec) <= 1e-5'f32:
    raise newException(ValueError, "emitCalibrationSpheres requires distinct camPos and camAim")
  let fwd = unit(fwdVec)
  let upHint = if abs(fwd[1]) < 0.96'f32: vec3(0'f32, 1'f32, 0'f32) else: vec3(0'f32, 0'f32, -1'f32)
  let right = unit(cross(fwd, upHint))
  let up = cross(right, fwd)
  let towardCam = fwd * -1.0'f32

  let vfov =
    if isFinite(art.camera.vfovRad) and art.camera.vfovRad > 0.05'f32 and art.camera.vfovRad < 2.8'f32:
      art.camera.vfovRad
    else:
      2.0'f32 * arctan(12.0'f32 / 50.0'f32)

  let halfH = rigDistM * tan(vfov * 0.5'f32)
  let halfW = halfH * aspect

  # Clean lower-left placement occupying leftmost ~23% and bottom ~28% without overlapping hero.
  let r = halfH * 0.105'f32
  let cxGrey = -halfW * 0.90'f32 + r
  let cxChrome = cxGrey + r * 2.40'f32
  let cySpheres = -halfH * 0.56'f32

  let rigOrigin = eye + fwd * rigDistM
  let rigFrame = cameraRigFramePose(rigOrigin, right, up, towardCam)
  let calMount = child(root(), "lookdev_calibration", rigFrame)

  let sphereMesh = ball(r, sides = 36, slices = 22)
  sphereMesh.validate()

  let grey18Finish = enamel(
    vec3(0.18'f32, 0.18'f32, 0.18'f32),
    metal = 0.0'f32,
    roughness = 0.85'f32,
  )
  let chromeFinish = enamel(
    vec3(0.95'f32, 0.95'f32, 0.95'f32),
    metal = 1.0'f32,
    roughness = 0.02'f32,
  )

  art.put(calMount, "grey18_sphere", sphereMesh, grey18Finish, moveBy(cxGrey, cySpheres, 0'f32))
  art.put(calMount, "chrome_sphere", sphereMesh, chromeFinish, moveBy(cxChrome, cySpheres, 0'f32))

  # 6-chip linear calibration chart directly beneath the two spheres.
  let barW = (cxChrome - cxGrey) + 2.0'f32 * r
  let bezel = r * 0.10'f32
  let gap = r * 0.055'f32
  let innerW = barW - 2.0'f32 * bezel
  let chipW = (innerW - 5.0'f32 * gap) / 6.0'f32
  let chipH = chipW * 1.25'f32
  let barH = chipH + 2.0'f32 * bezel
  let barD = r * 0.12'f32
  let chipD = r * 0.07'f32

  let cxBar = 0.5'f32 * (cxGrey + cxChrome)
  let cyBar = -halfH * 0.82'f32
  # Tilt 8 deg upward around local X so overhead key/sky illuminates all 6 chips evenly.
  let chartMount = child(calMount, "color_chart", moveBy(cxBar, cyBar, 0'f32) * pitchDeg(-8.0'f32))

  let backingMesh = blockMesh(vec3(barW, barH, barD), metres(min(barD * 0.25'f32, bezel * 0.35'f32)), segments = 1)
  let backingFinish = enamel(vec3(0.022'f32, 0.023'f32, 0.026'f32), metal = 0.0'f32, roughness = 0.88'f32)
  art.put(chartMount, "backing", backingMesh, backingFinish)

  let chipMesh = blockMesh(vec3(chipW, chipH, chipD), metres(min(chipD * 0.20'f32, chipW * 0.08'f32)), segments = 1)
  const chips: array[6, tuple[tag: string, rgb: Vec3]] = [
    ("white_72", vec3(0.72'f32, 0.72'f32, 0.72'f32)),
    ("grey_18",  vec3(0.18'f32, 0.18'f32, 0.18'f32)),
    ("black_03", vec3(0.03'f32, 0.03'f32, 0.03'f32)),
    ("crimson",  vec3(0.45'f32, 0.032'f32, 0.025'f32)),
    ("emerald",  vec3(0.032'f32, 0.38'f32, 0.065'f32)),
    ("cobalt",   vec3(0.032'f32, 0.095'f32, 0.50'f32)),
  ]
  let startX = -innerW * 0.5'f32 + chipW * 0.5'f32
  let chipZ = barD * 0.5'f32 + chipD * 0.35'f32
  for i, ch in chips:
    let x = startX + float32(i) * (chipW + gap)
    let chipFinish = enamel(ch.rgb, metal = 0.0'f32, roughness = 0.85'f32)
    art.put(chartMount, "chip_" & ch.tag, chipMesh, chipFinish, moveBy(x, 0'f32, chipZ))

proc applyTurntableLightRig(light: var Studio, rig: TurntableLightRig) =
  case rig
  of ttOvercast:
    let sunDir = sunDirFromAngles(-35'f32, 52'f32)
    light.useMeshLights = true
    light.diffuseBounces = 3
    light.bounceSky = true
    light.sun = sunlight(Direction[World](sunDir), vec3(2.8'f32, 2.9'f32, 3.05'f32), degrees(12.0'f32))
    light.keyDir = sunDir
    light.environment = overcastCloudSky
    light.sunKelvin = 6200'f32
    light.film = fmAgX
    light.exposure = 1.00'f32
    light.bloom = 0.015'f32
    light.halation = 0.006'f32
    light.grain = 0.0'f32
    light.vignette = 0.10'f32
    light.extinction = vec3(0'f32, 0'f32, 0'f32)
    light.hazeStart = 0'f32
    light.contactRange = 0.45'f32
    light.horizon = vec3(0.86'f32, 0.90'f32, 0.95'f32)
    light.zenith = vec3(0.32'f32, 0.37'f32, 0.44'f32)
    light.shadeReflections = true
    light.stratifyLens = true
  of ttGoldenRake:
    applyPhysicalAtmosphere(
      light,
      sunAzimuthDeg = -119'f32,
      sunAltitudeDeg = 22'f32,
      hazeStartM = 60.0'f32,
      sky = lateAfternoonCloudSky,
      bounces = 3,
    )
    light.extinction = vec3(0'f32, 0'f32, 0'f32)
    light.grain = 0.0'f32
    light.bloom = 0.025'f32
    light.halation = 0.010'f32
    light.vignette = 0.12'f32
    light.exposure = 1.02'f32
  of ttNightKey:
    let warmKeyDir = sunDirFromAngles(128'f32, 26'f32)
    light.useMeshLights = true
    light.diffuseBounces = 3
    light.bounceSky = true
    light.sun = sunlight(Direction[World](warmKeyDir), vec3(4.8'f32, 3.1'f32, 1.65'f32), degrees(3.2'f32))
    light.keyDir = warmKeyDir
    light.environment = turntableNightSky
    light.sunKelvin = 3400'f32
    light.film = fmAgX
    light.exposure = 1.08'f32
    light.bloom = 0.032'f32
    light.halation = 0.016'f32
    light.grain = 0.0'f32
    light.vignette = 0.16'f32
    light.extinction = vec3(0'f32, 0'f32, 0'f32)
    light.hazeStart = 0'f32
    light.contactRange = 0.45'f32
    light.horizon = vec3(0.085'f32, 0.125'f32, 0.215'f32)
    light.zenith = vec3(0.012'f32, 0.022'f32, 0.058'f32)
    light.shadeReflections = true
    light.stratifyLens = true

proc measureAssetBounds(art: Sculpture): tuple[
    minPt, maxPt, centerXZ: Vec3,
    heightM, radiusM, horizRadiusM: float32
] =
  if art.pieces.len == 0:
    raise newException(ValueError, "renderTurntable asset emitter produced 0 pieces")
  var lo = vec3(Inf.float32, Inf.float32, Inf.float32)
  var hi = vec3(-Inf.float32, -Inf.float32, -Inf.float32)
  var anyVert = false
  for p in art.pieces:
    if p.mesh == nil: continue
    for v in p.mesh.vertices:
      let wp = apply(p.toWorld, v).rawVec3
      if not isFinite(wp):
        raise newException(ValueError, "renderTurntable asset contains non-finite vertex in " & string(p.id))
      anyVert = true
      for k in 0 .. 2:
        if wp[k] < lo[k]: lo[k] = wp[k]
        if wp[k] > hi[k]: hi[k] = wp[k]
    for cv in p.mesh.curveVertices:
      let wp = apply(p.toWorld, localPoint(cv[0], cv[1], cv[2])).rawVec3
      if not isFinite(wp):
        raise newException(ValueError, "renderTurntable asset contains non-finite curve vertex in " & string(p.id))
      anyVert = true
      for k in 0 .. 2:
        if wp[k] < lo[k]: lo[k] = wp[k]
        if wp[k] > hi[k]: hi[k] = wp[k]
  if not anyVert:
    raise newException(ValueError, "renderTurntable asset has 0 vertices")

  let cx = (lo[0] + hi[0]) * 0.5'f32
  let cy = (lo[1] + hi[1]) * 0.5'f32
  let cz = (lo[2] + hi[2]) * 0.5'f32
  var maxR = 0'f32
  var maxHorizR = 0'f32
  for p in art.pieces:
    if p.mesh == nil: continue
    for v in p.mesh.vertices:
      let wp = apply(p.toWorld, v).rawVec3
      let dx = wp[0] - cx
      let dy = wp[1] - cy
      let dz = wp[2] - cz
      let r3 = sqrt(dx * dx + dy * dy + dz * dz)
      let rh = sqrt(dx * dx + dz * dz)
      if r3 > maxR: maxR = r3
      if rh > maxHorizR: maxHorizR = rh
    for cv in p.mesh.curveVertices:
      let wp = apply(p.toWorld, localPoint(cv[0], cv[1], cv[2])).rawVec3
      let dx = wp[0] - cx
      let dy = wp[1] - cy
      let dz = wp[2] - cz
      let r3 = sqrt(dx * dx + dy * dy + dz * dz)
      let rh = sqrt(dx * dx + dz * dz)
      if r3 > maxR: maxR = r3
      if rh > maxHorizR: maxHorizR = rh

  result.minPt = lo
  result.maxPt = hi
  result.centerXZ = vec3(cx, 0'f32, cz)
  result.heightM = max(hi[1] - lo[1], 1e-3'f32)
  result.radiusM = max(maxR, 0.05'f32)
  result.horizRadiusM = max(maxHorizR, 0.05'f32)

proc renderTurntable*(
    assetName: string,
    emitAsset: proc(art: var Sculpture),
    outDir: string,
    anglesDeg: openArray[float32] = [0'f32, 90'f32, 180'f32, 270'f32],
    rigs: openArray[TurntableLightRig] = [ttOvercast, ttGoldenRake, ttNightKey],
    width = 512,
    height = 384,
    samples = 4,
    writeLinear = true,
    useGpu = false,
    gpuDevice = "7900 XTX"
): TurntableResult =
  ## Standardized VFX LookDev Turntable renderer:
  ## - Automatically measures the emitted asset's bounds (`assetHeightM`, `assetRadiusM`),
  ## - Auto-grounds the asset cleanly onto a calibrated matte concrete plinth (`y = 0.0`),
  ## - Auto-frames a 50 mm LookDev portrait camera (`maxExtent ~ 0.72`),
  ## - Mounts camera-locked 18% grey + 100% mirror chrome spheres + 6-chip linear chart,
  ## - Rotates across `anglesDeg` under each `TurntableLightRig` and writes `rig_angle.png`
  ##   (plus `LIN1` `rig_angle.lin` radiometric buffers when `writeLinear = true`).
  if assetName.len == 0:
    raise newException(ValueError, "renderTurntable requires a non-empty assetName")
  if emitAsset == nil:
    raise newException(ValueError, "renderTurntable requires a non-nil emitAsset callback")
  if anglesDeg.len == 0:
    raise newException(ValueError, "renderTurntable requires at least one rotation angle")
  if rigs.len == 0:
    raise newException(ValueError, "renderTurntable requires at least one TurntableLightRig")
  if width <= 0 or height <= 0 or samples <= 0:
    raise newException(ValueError, "renderTurntable requires positive width, height, and samples")
  for ang in anglesDeg:
    if not isFinite(ang):
      raise newException(ValueError, "renderTurntable requires finite anglesDeg")

  let t0 = getMonoTime()
  createDir(outDir)

  # 1. Measure asset bounding box once.
  var probeArt = Sculpture(tick: Tick(0))
  emitAsset(probeArt)
  let bounds = measureAssetBounds(probeArt)

  # 2. Compute ideal 50 mm LookDev portrait framing (24 mm full-frame gate, maxExtent ~ 0.70).
  let aspect = float32(width) / float32(height)
  let lookdevLens = lens(50.0'f32, 24.0'f32, 11.0'f32)
  let tanHalfV = 12.0'f32 / 50.0'f32
  let tanHalfH = tanHalfV * aspect
  let targetHalfExtentV = 0.36'f32  # ~72% vertical frame fill
  let targetHalfExtentH = 0.30'f32  # keeps centered hero clear of lower-left calibration rig
  let distV = (bounds.heightM * 0.5'f32) / (targetHalfExtentV * tanHalfV) + bounds.horizRadiusM * 0.45'f32
  let distH = bounds.horizRadiusM / (targetHalfExtentH * tanHalfH) + bounds.horizRadiusM * 0.45'f32
  let camDist = max(max(distV, distH), bounds.radiusM * 2.2'f32)

  let elevRad = degToRad(11.5'f32)
  let aimY = bounds.heightM * 0.48'f32
  let camAim = worldPoint(0'f32, aimY, 0'f32)
  let camPos = worldPoint(
    0'f32,
    aimY + camDist * sin(elevRad),
    camDist * cos(elevRad),
  )
  let rigDistM = clamp(camDist * 0.36'f32, max(0.20'f32, camDist * 0.20'f32), camDist * 0.48'f32)
  let nearPlane = min(0.03'f32, rigDistM * 0.20'f32)

  # 3. Pre-build reusable calibrated matte concrete plinth & wide studio floor deck.
  let plinthRadius = max(bounds.horizRadiusM * 1.42'f32, 0.32'f32)
  let plinthThick = clamp(bounds.heightM * 0.10'f32, 0.04'f32, 0.18'f32)
  let plinthMesh = buildTurntablePlinthMesh(plinthRadius, plinthThick, sides = 64)
  let plinthFinish = enamel(
    vec3(0.20'f32, 0.20'f32, 0.205'f32),
    metal = 0.0'f32,
    roughness = 0.88'f32,
  ).sandCast

  let floorRadius = max(plinthRadius * 24.0'f32, camDist * 14.0'f32)
  let floorThick = max(0.04'f32, plinthThick * 0.5'f32)
  let floorMesh = buildTurntablePlinthMesh(floorRadius, floorThick, sides = 48)
  let floorFinish = enamel(
    vec3(0.135'f32, 0.140'f32, 0.148'f32),
    metal = 0.0'f32,
    roughness = 0.90'f32,
  )

  # Grounding & centering transform in World space (applied before Y rotation).
  let toOriginGround = translation[World, World](
    -bounds.centerXZ[0],
    -bounds.minPt[1],
    -bounds.centerXZ[2],
  )

  let workers = clamp(countProcessors(), 4, 24)
  let ttTake = take(
    width = width,
    samples = samples,
    workers = workers,
    height = height,
  ).nativeFiltered(oidn.denoise)

  var activeTake = ttTake
  var gpuActive = false
  when defined(sculptDevelopment) and defined(animWithGl):
    var gpuPt: GpuPathTracer
    defer:
      if gpuPt.initialized:
        gpuPt.destroy()
    if useGpu:
      let devName = if gpuDevice.len > 0: gpuDevice else: getEnv("SCULPT_GPU", "7900 XTX")
      try:
        gpuPt = openDiscreteGpu(devName)
        let trace: LinearTracer = proc(scene: Exposure, w, h, samples: int,
                                       salt: uint32, guides: ptr Guides): Image =
          var pass = gpuPt.renderGpu(
            scene.art, w, h, scene.light,
            spp = samples, frameSeed = salt,
            bakeMaterials = true, matchLightSampling = true,
            resident = true, primaryWorkers = 0,
          )
          if guides != nil:
            guides[] = move(pass.guides)
          result = move(pass.image)
        activeTake = ttTake.withTracer(gpuTransportId("gpuResident", gpuPt.device.renderer), trace, nil)
        gpuActive = true
      except CatchableError as err:
        echo "[studio_pipeline] GPU unavailable (", err.msg, "), falling back to CPU Embree for turntable"
  else:
    if useGpu:
      echo "[studio_pipeline] GPU dispatch requires -d:sculptDevelopment -d:animWithGl; falling back to CPU Embree for turntable"

  let totalFrames = rigs.len * anglesDeg.len
  result = TurntableResult(
    frames: newSeqOfCap[string](totalFrames),
    linearFiles: newSeqOfCap[string](if writeLinear: totalFrames else: 0),
    assetHeightM: bounds.heightM,
    assetRadiusM: bounds.radiusM,
  )

  for rig in rigs:
    let rigName = rigTagName(rig)
    for ang in anglesDeg:
      let capturedRig = rig
      let capturedAng = ang
      let capturedEmit = emitAsset
      let shotComp: Composition = proc(t: Tick): Exposure =
        result = composeShot(
          t,
          eye = camPos,
          target = camAim,
          fov = degrees(27.0'f32),
          near = metres(nearPlane),
          far = metres(max(180.0'f32, floorRadius * 2.5'f32)),
        )
        result.photograph(lookdevLens, metres(camDist), samplePupilOnce = false)
        # Keep calibration spheres and hero asset razor-sharp for material inspection.
        result.light.aperture = 0.0'f32
        applyTurntableLightRig(result.light, capturedRig)

        # Emit hero asset and auto-ground + rotate around Y.
        let beforeAsset = result.art.pieces.len
        capturedEmit(result.art)
        let rotY = rotationY[World, World](radians(degToRad(capturedAng)))
        let worldXform = compose(rotY, toOriginGround)
        for idx in beforeAsset ..< result.art.pieces.len:
          result.art.pieces[idx].toWorld = compose(worldXform, result.art.pieces[idx].toWorld)

        # Add calibrated matte concrete turntable plinth (top at y = 0.0) & studio deck.
        let stageMount = child(root(), "lookdev_turntable_stage", identity[Local, Local]())
        result.art.put(stageMount, "plinth", plinthMesh, plinthFinish)
        result.art.put(stageMount, "studio_floor", floorMesh, floorFinish, moveBy(0'f32, -plinthThick, 0'f32))

        # Add camera-locked 18% grey sphere, 100% chrome sphere, and 6-chip linear chart.
        result.art.emitCalibrationSpheres(camPos, camAim, rigDistM, aspect = aspect)

      let stem = outDir / (rigName & "_" & formatAngleTag(ang))
      let pngPath = stem & ".png"
      let linPath = if writeLinear: stem & ".lin" else: ""
      var rf: RenderedFrame
      if gpuActive:
        try:
          rf = shotComp.expose(0, activeTake, linearPath = linPath)
        except CatchableError as err:
          echo "[studio_pipeline] GPU turntable trace failed (", err.msg, "), falling back to CPU Embree"
          gpuActive = false
          activeTake = ttTake
          rf = shotComp.expose(0, ttTake, linearPath = linPath)
      else:
        rf = shotComp.expose(0, ttTake, linearPath = linPath)
      savePng(rf, pngPath)
      result.frames.add pngPath
      if writeLinear:
        result.linearFiles.add linPath

  result.elapsedMs = float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0
