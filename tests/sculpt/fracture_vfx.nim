import std/[json, math, os, streams, strutils, tables, tempfiles]
import sculpt/fracture_vfx

func quantKey(v: array[3, float32]): (int32, int32, int32) =
  (int32(round(v[0] * 100000'f32)),
   int32(round(v[1] * 100000'f32)),
   int32(round(v[2] * 100000'f32)))

# 1. Pure fractureBox non-overlap, perimeter tagging, and mass conservation
let wallSpec = defaultFractureSpec(
  center = [0'f32, 1.05'f32, 0'f32],
  size = [2.6'f32, 2.1'f32, 0.20'f32],
  cols = 6, rows = 5, depthLayers = 1,
  impactPoint = [0.05'f32, 1.05'f32, 0.10'f32],
  jitter = 0.28'f32,
  seamGap = 0.008'f32,
  densityKgM3 = 2200'f32,
  seed = 1337'u32
)

let shards = fractureBox(wallSpec, namePrefix = "wall")
doAssert shards.len == 30
doAssert checkShardClearances(shards, minGap = wallSpec.seamGap * 0.99'f32) == 0,
  "fractureBox shards must maintain >= seamGap clearance"

var sumMass = 0'f32
var perimCount = 0
for s in shards:
  let expectedMass = s.size[0] * s.size[1] * s.size[2] * wallSpec.densityKgM3
  doAssert abs(s.mass - expectedMass) < 1e-2'f32
  sumMass += s.mass
  if s.isPerimeter: inc perimCount
let fullMass = wallSpec.size[0] * wallSpec.size[1] * wallSpec.size[2] * wallSpec.densityKgM3
doAssert sumMass > fullMass * 0.92'f32 and sumMass <= fullMass + 0.1'f32,
  "Total shard mass must closely conserve parent wall mass"
doAssert perimCount == 18, "Expected 18 perimeter bricks on 6x5x1 wall"

# 2. buildShardMesh watertight outward normals & exterior/interior mesh split
for idx in [0, 6, 7, 13, 19]:
  let raw = buildShardMesh(shards[idx], bevel = 0.005'f32, chipAmp = 0.010'f32)
  doAssert raw.triangles.len == 192
  var edges = initTable[((int32, int32, int32), (int32, int32, int32)), int]()
  for tri in raw.triangles:
    let p0 = raw.vertices[tri[0]]
    let p1 = raw.vertices[tri[1]]
    let p2 = raw.vertices[tri[2]]
    let n = raw.normals[tri[0]]
    let c = [(p0[0] + p1[0] + p2[0]) / 3'f32,
             (p0[1] + p1[1] + p2[1]) / 3'f32,
             (p0[2] + p1[2] + p2[2]) / 3'f32]
    doAssert n[0] * c[0] + n[1] * c[1] + n[2] * c[2] > 0'f32, "Expected strictly outward normal"
    let k0 = quantKey(p0); let k1 = quantKey(p1); let k2 = quantKey(p2)
    for e in [(k0, k1), (k1, k2), (k2, k0)]:
      edges[e] = edges.getOrDefault(e, 0) + 1
  for e, cnt in edges.pairs:
    doAssert cnt == 1 and edges.getOrDefault((e[1], e[0]), 0) == 1, "Shard mesh must be watertight"
  let (extMesh, intMesh) = splitShardMeshes(raw)
  doAssert extMesh.triangles.len > 0 and intMesh.triangles.len > 0
  doAssert extMesh.triangles.len + intMesh.triangles.len == raw.triangles.len

echo "PASS fractureBox non-overlap, mass conservation, watertight buildShardMesh & dual-material split"

# 3. Live nim-physics bake, scatter, volumetric dust, sparks, SoundStage & real-foley WAV
const testDuration = Tick(38400) # 0.80 s at 48 kHz
var plan = rigidScene(testDuration, hz = 240, minSpeed = 0.15'f32)
plan.rigidBox("floor", vec3(0, -0.15, 0), vec3(12, 0.30, 12), mass = 0'f32, friction = 0.72'f32)
let bakedShards = plan.addFracturedWall(wallSpec, namePrefix = "wall",
                                        friction = 0.45'f32, rebound = 0.18'f32,
                                        pinPerimeter = true)
plan.rigidBall("wrecking_ball", vec3(0.05, 1.05, 1.25), radius = 0.36'f32,
               mass = 480.0'f32, velocity = vec3(0.0, -0.15, -14.5),
               friction = 0.28'f32, rebound = 0.20'f32)

let baker = getEnv("SCULPT_BAKER", "build/rigid/bake")
if fileExists(baker):
  let dir = createTempDir("sculpt-fracture-vfx-", "")
  defer: removeDir(dir)
  let planPath = dir / "plan.json"
  let takePath = dir / "take.json"
  let wavPath = dir / "fracture_foley.wav"

  plan.writePlan(planPath)
  let rc = execShellCmd(quoteShell(absolutePath(baker)) & " " &
                        quoteShell(planPath) & " " & quoteShell(takePath))
  doAssert rc == 0, "nim-physics baker failed"
  let take = plan.readRigid(takePath)

  # Verify real multi-shard scatter (> 0.25 m) and pinned perimeter hold
  let evalTick = Tick(16800) # 0.35 s (post-breach)
  var scatteredCount = 0
  var maxDisp = 0'f32
  for s in bakedShards:
    let pNow = take.rigidPose(s.name, evalTick).translationPart
    let pRest = vec3(s.center[0], s.center[1], s.center[2])
    let disp = length(pNow - pRest)
    if s.isPerimeter:
      doAssert disp < 0.002'f32, "Pinned perimeter shard should remain anchored: " & s.name
    else:
      if disp > maxDisp: maxDisp = disp
      if disp > 0.25'f32: inc scatteredCount
  doAssert scatteredCount >= 3, "Expected >= 3 interior shards scattered > 0.25 m, got " & $scatteredCount

  # Verify impact detection
  var hitCount = 0
  var firstBigTick = Tick(0)
  for h in take.rigidHits:
    inc hitCount
    if int64(firstBigTick) == 0 and h.contact.impulse >= 1.5'f32:
      firstBigTick = h.tick
  doAssert hitCount > 0 and int64(firstBigTick) > 0, "Expected real physics impact strikes"

  # Verify emitFracturedTake: dual-material shards + HeterogeneousVolume dust + ballistic sparks
  let vfxTick = Tick(min(int64(testDuration) - 400, int64(firstBigTick) + 4800)) # 0.10 s post-impact
  var ex = composeShot(vfxTick, worldPoint(2.6, 1.8, 3.6), worldPoint(0, 1.0, 0))
  let style = defaultFractureStyle()
  ex.emitFracturedTake(root(), bakedShards, take, vfxTick, style, minImpulse = 1.5'f32)
  doAssert ex.art.pieces.len > bakedShards.len * 2,
    "Expected dual-material shard meshes plus spark streaks"
  doAssert ex.light.volumes.len > 0,
    "Expected HeterogeneousVolume dust clouds emitted from high-impulse impacts"

  var hasSparkPieces = false
  for p in ex.art.pieces:
    if "fracture_sparks_" in string(p.id):
      hasSparkPieces = true
      break
  doAssert hasSparkPieces, "Expected ballistic spark streaks emitted at impact moment"

  # Verify SoundStage foley cue emission
  var stage = soundStage(testDuration)
  stage.addFractureFoley(take, materialTag = "concrete_debris", minImpulse = 1.2'f32)
  let sheet = stage.cueSheet()
  doAssert sheet["impacts"].len > 0, "Expected debounced SoundStage impact cues"

  # Verify real 48 kHz WAV synthesis via universal_foley_sampler_nim
  let synthEvents = renderFractureFoleyWav(take, wavPath,
                                           foleyLibDir = "departments/sound-design/foley_lib",
                                           durationSec = 1.2'f32, minImpulse = 1.2'f32)
  doAssert synthEvents > 0, "Expected synthesized foley events > 0"
  doAssert fileExists(wavPath), "Expected output WAV file"
  let wavSize = getFileSize(wavPath)
  doAssert wavSize > 44 + 48000, "Expected full 48 kHz stereo WAV payload"

  # Verify valid RIFF/WAVE header & non-silent PCM energy
  var fsIn = newFileStream(wavPath, fmRead)
  defer: fsIn.close()
  doAssert fsIn.readStr(4) == "RIFF"
  discard fsIn.readUint32()
  doAssert fsIn.readStr(4) == "WAVE"
  fsIn.setPosition(44)
  var peakAbs = 0
  let checkFrames = min(int((wavSize - 44) div 4), 48000)
  for _ in 0 ..< checkFrames:
    let l = abs(int(fsIn.readInt16()))
    let r = abs(int(fsIn.readInt16()))
    if l > peakAbs: peakAbs = l
    if r > peakAbs: peakAbs = r
  doAssert peakAbs > 1000, "Expected audible non-silent WAV peak, got " & $peakAbs

  echo "PASS live nim-physics fracture scatter (scattered=", scatteredCount,
       ", maxDisp=", formatFloat(maxDisp, ffDecimal, 2), "m, hits=", hitCount,
       ", dustVols=", ex.light.volumes.len, ", soundCues=", sheet["impacts"].len,
       ", wavEvents=", synthEvents, ", wavPeak=", peakAbs, ")"
else:
  echo "Offline fracture_vfx checks passed (SCULPT_BAKER not found at ", baker, ")"
