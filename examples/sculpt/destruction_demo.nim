## Physics-Backed Wall Destruction, Volumetric Dust & Real-Foley Demo (`examples/sculpt/destruction_demo`).
##
## Demonstrates the full `sculpt/fracture_vfx` pipeline in one self-contained script:
##   1. Partition a freestanding concrete wall via `addFracturedWall(..., pinPerimeter = true)`
##   2. Strike it with a 480 kg steel wrecking ball (`rigidBall`) baked live via `build/rigid/bake`
##   3. Dress with `emitFracturedTake` (dual-material chipped shards + expanding HeterogeneousVolume
##      dust clouds + ballistic incandescent spark streaks)
##   4. Synthesize 48 kHz stereo real-foley audio (`renderFractureFoleyWav`) from `take.rigidHits`
##   5. Render visual proof frames `build/destruction_demo/pre.png` and `build/destruction_demo/shatter.png`
import std/[math, os]
import sculpt/[fracture_vfx, director, studio, asset_craft]

const
  demoDuration = Tick(38400) # 0.80 s at 48 kHz
  ballRadius = 0.36'f32
  wallSpec = defaultFractureSpec(
    center = [0'f32, 1.05'f32, 0'f32],
    size = [2.6'f32, 2.1'f32, 0.20'f32],
    cols = 6, rows = 5, depthLayers = 1,
    impactPoint = [0.05'f32, 1.08'f32, 0.10'f32],
    jitter = 0.28'f32,
    seamGap = 0.008'f32,
    densityKgM3 = 2200'f32,
    seed = 1337'u32,
    bevel = 0.006'f32,
    roughnessAmp = 0.015'f32
  )

func makeSun(dir: Vec3, energy: Vec3, diameterDeg = 1.4'f32): Sun =
  let axis = unit(dir)
  let hint = if abs(axis[1]) < 0.92'f32: vec3(0, 1, 0) else: vec3(1, 0, 0)
  let t = unit(cross(hint, axis))
  let b = cross(axis, t)
  let halfRad = radians(diameterDeg * 0.5'f32).toFloat32
  let omc = 1'f32 - cos(halfRad)
  Sun(axis: axis, tangent: t, bitangent: b, energy: energy,
      oneMinusCos: omc, solidAngle: 2'f32 * PI.float32 * omc)

func buildDemoPlan(): tuple[plan: Recipe, shards: seq[ShardBody]] =
  var r = rigidScene(demoDuration, hz = 240, minSpeed = 0.15'f32)
  r.rigidBox("floor", vec3(0, -0.15, 0), vec3(16, 0.30, 16), mass = 0'f32, friction = 0.72'f32)
  let shards = r.addFracturedWall(wallSpec, namePrefix = "wall",
                                  friction = 0.45'f32, rebound = 0.18'f32,
                                  pinPerimeter = true)
  r.rigidBall("wrecking_ball", vec3(0.05, 1.12, 1.40), radius = ballRadius,
              mass = 480.0'f32, velocity = vec3(0.0, -0.15, -14.5),
              friction = 0.28'f32, rebound = 0.20'f32)
  (r, shards)

proc goldenSky(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  let d = ray.rawVec3
  let h = clamp(d[1], 0'f32, 1'f32)
  let t = pow(h, 0.55'f32)
  let horizon = vec3(0.62, 0.66, 0.72)
  let zenith = vec3(0.16, 0.30, 0.54)
  var col = horizon + (zenith - horizon) * t
  const sunDir = vec3(0.42'f32, 0.72'f32, 0.55'f32)
  let sd = max(0'f32, dot(d, sunDir))
  col = col + vec3(1.4, 1.05, 0.62) * pow(sd, 12'f32)
  if d[1] < 0'f32:
    col = col * 0.45'f32
  col

proc composeDestructionFrame(take: RigidTake, shards: seq[ShardBody], t: Tick): Exposure =
  let eye = worldPoint(4.25, 1.82, 1.35)
  let aim = worldPoint(-0.10, 1.02, -0.55)
  result = composeShot(t, eye, aim, fov = degrees(40))

  # Warm directional golden-hour outdoor studio lighting that rakes across the wall and
  # forward-scatters cleanly through the HeterogeneousVolume impact dust clouds.
  result.light = atelier()
  result.light.horizon = vec3(0.55, 0.62, 0.72)
  result.light.zenith = vec3(0.14, 0.26, 0.48)
  result.light.key = vec3(2.8, 2.45, 2.0)
  result.light.fill = vec3(0.45, 0.54, 0.66)
  result.light.rim = vec3(1.4, 1.25, 1.05)
  result.light.keyDir = unit(vec3(0.42, 0.72, 0.55))
  result.light.rimDir = unit(vec3(-0.55, 0.45, -0.70))
  result.light.sun = makeSun(vec3(0.42, 0.72, 0.55), vec3(7.5, 6.4, 4.9), diameterDeg = 1.6'f32)
  result.light.environment = goldenSky
  result.light.useMeshLights = true
  result.light.diffuseBounces = 2
  result.light.bounceSky = true
  result.light.contactRange = 0.45'f32
  result.light.film = fmAgX
  result.light.exposure = 1.05'f32
  result.light.bloom = 0.26'f32
  result.light.halation = 0.14'f32
  result.light.vignette = 0.28'f32
  result.light.aperture = 0.008'f32
  result.light.focus = length((aim - eye).rawVec3)
  result.light.air = mist(
    worldPoint(-4.5, 0.0, -4.5), worldPoint(4.5, 4.0, 4.5),
    extinction = 0.006'f32,
    ambient = vec3(0.32, 0.34, 0.38),
    resolution = [64, 32, 64],
    step = metres(0.18),
    albedo = 0.88'f32
  )
  result.light.air.sunScatter = 0.55'f32

  # Test-bay concrete floor + dark steel portal frame outside the pinned wall perimeter.
  let floorMat = enamel(vec3(0.34, 0.33, 0.31), metal = 0.0, roughness = 0.86)
  let steelFrameMat = enamel(vec3(0.14, 0.16, 0.19), metal = 0.82, roughness = 0.36)
  let ballMat = enamel(vec3(0.16, 0.18, 0.21), metal = 0.92, roughness = 0.22)
  let ringMat = enamel(vec3(0.68, 0.50, 0.18), metal = 0.88, roughness = 0.28)

  let worldRoot = root()
  result.art.put(worldRoot.child("floor", moveBy(0, -0.15, 0)),
                 "slab", blockMesh(vec3(18, 0.30, 18), bevel = metres(0.01)), floorMat)
  # Structural steel frame framing the wall cleanly on left, right, and top
  result.art.put(worldRoot.child("postL", moveBy(-1.38, 1.08, 0)),
                 "beam", blockMesh(vec3(0.14, 2.16, 0.28), bevel = metres(0.008)), steelFrameMat)
  result.art.put(worldRoot.child("postR", moveBy(1.38, 1.08, 0)),
                 "beam", blockMesh(vec3(0.14, 2.16, 0.28), bevel = metres(0.008)), steelFrameMat)
  result.art.put(worldRoot.child("lintel", moveBy(0, 2.18, 0)),
                 "beam", blockMesh(vec3(2.92, 0.14, 0.28), bevel = metres(0.008)), steelFrameMat)

  # High-contrast dual-material concrete shards + volumetric dust clouds + bright strike sparks
  let style = defaultFractureStyle(
    exteriorFinish = enamel(vec3(0.75, 0.70, 0.62), metal = 0.0, roughness = 0.76),
    interiorFinish = enamel(vec3(0.28, 0.26, 0.25), metal = 0.0, roughness = 0.96),
    bevel = wallSpec.bevel,
    chipAmp = wallSpec.roughnessAmp,
    dustColor = vec3(0.88, 0.82, 0.74),
    dustDensity = 0.28'f32,
    sparkColor = vec3(60.0, 28.0, 6.0),
    enableDust = true,
    enableSparks = true
  )
  result.emitFracturedTake(worldRoot, shards, take, t, style,
                           minImpulse = 1.5'f32, debounceTicks = 2400'i64)

  # Steel wrecking ball driven by the exact baked nim-physics pose
  let ballPose = take.rigidPose("wrecking_ball", t)
  let ballMount = worldRoot.child("wrecking_ball", ballPose)
  result.art.put(ballMount, "sphere", ball(ballRadius, 36, 24), ballMat)
  result.art.put(ballMount.child("collar", moveBy(0, ballRadius * 0.96'f32, 0)),
                 "lug", cylinderMesh(0.085'f32, 0.12'f32, sides = 18), ringMat)

proc convertPpmToPng(ppmPath, pngPath: string) =
  let cmd = "ffmpeg -y -loglevel error -i " & quoteShell(ppmPath) & " " & quoteShell(pngPath)
  if execShellCmd(cmd) != 0:
    raise newException(IOError, "Failed to convert PPM to PNG: " & ppmPath)

when isMainModule:
  let outDir = if paramCount() >= 1: paramStr(1) else: "build/destruction_demo"
  createDir(outDir)

  let (plan, shards) = buildDemoPlan()
  let planPath = outDir / "plan.json"
  let takePath = outDir / "take.json"
  plan.writePlan(planPath)

  let baker = getEnv("SCULPT_BAKER", "build/rigid/bake")
  if not fileExists(baker):
    quit "nim-physics baker not found at: " & baker, 1
  if execShellCmd(quoteShell(absolutePath(baker)) & " " &
                  quoteShell(planPath) & " " & quoteShell(takePath)) != 0:
    quit "nim-physics baker failed", 1

  let take = plan.readRigid(takePath)

  # Find exact strike tick so pre and shatter frames land cleanly on the impact action
  var strikeTick = Tick(3800)
  for h in take.rigidHits:
    if h.contact.impulse >= 5.0'f32:
      strikeTick = h.tick
      break
  let preTick = Tick(max(480'i64, int64(strikeTick) - 1600'i64))
  let shatterTick = Tick(min(int64(demoDuration) - 480'i64, int64(strikeTick) + 8800'i64))

  let cfg = take(width = 768, samples = 24, workers = 8, height = 432)

  func constTime(target: Tick): TimeMap =
    proc(_: Tick): Tick {.closure, noSideEffect.} = target

  # Render pre-impact frame
  let preShot: Composition = proc(t: Tick): Exposure =
    composeDestructionFrame(take, shards, t)
  let preFrame = preShot.expose(0, cfg, timeMap = constTime(preTick))
  preFrame.writeFrame(outDir / "pre")
  convertPpmToPng(outDir / "pre.ppm", outDir / "pre.png")

  # Render mid-shatter frame (flying shards + volumetric dust + ballistic sparks)
  let shatterShot: Composition = proc(t: Tick): Exposure =
    composeDestructionFrame(take, shards, t)
  let shatterFrame = shatterShot.expose(1, cfg, timeMap = constTime(shatterTick))
  shatterFrame.writeFrame(outDir / "shatter")
  convertPpmToPng(outDir / "shatter.ppm", outDir / "shatter.png")

  # Synthesize real 48 kHz stereo foley audio from the exact baked impacts
  let wavPath = outDir / "destruction_foley.wav"
  let nEvents = renderFractureFoleyWav(take, wavPath,
                                       foleyLibDir = "departments/sound-design/foley_lib",
                                       durationSec = 1.4'f32, minImpulse = 1.2'f32)

  # Clean up intermediate PPMs to save disk space
  removeFile(outDir / "pre.ppm")
  removeFile(outDir / "shatter.ppm")

  echo "Rendered destruction_demo:"
  echo "  strikeTick=", int64(strikeTick), " preTick=", int64(preTick), " shatterTick=", int64(shatterTick)
  echo "  pre.png     -> ", outDir / "pre.png", " (", preFrame.faces, " tris)"
  echo "  shatter.png -> ", outDir / "shatter.png", " (", shatterFrame.faces, " tris)"
  echo "  foley.wav   -> ", wavPath, " (", nEvents, " synthesized events)"
