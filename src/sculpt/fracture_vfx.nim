## Physics-Backed Destruction, Fracture Shards, Volumetric Dust & Real-Foley VFX (`sculpt/fracture_vfx`).
##
## Import: `import sculpt/fracture_vfx` (or via `import sculpt/compose`, which exposes `shardFacePosX..Z`).
##
## Pipeline API (plain typed procs — no custom macro):
## - `defaultFractureSpec(center, size, cols, rows, depthLayers, impactPoint, jitter, seamGap, densityKgM3, seed)`
## - `plan.addFracturedWall(spec, namePrefix = "shard", friction = 0.62, rebound = 0.14, pinPerimeter = false)` -> `seq[ShardBody]`
## - `defaultFractureStyle(exteriorFinish, interiorFinish, bevel, chipAmp, dustColor, dustDensity, sparkColor, enableDust, enableSparks)`
## - `ex.emitFracturedTake(rootMount, shards, take, tick, style, minImpulse = 1.5, debounceTicks = 2400, maxDustVolumes = 3)`
## - `soundStage.addFractureFoley(take, materialTag = "stone_debris", minImpulse = 1.2)`
## - `renderFractureFoleyWav(take, outWavPath, foleyLibDir = "departments/sound-design/foley_lib")`
##
## Quick example:
##   import sculpt/fracture_vfx
##   var plan = rigidScene(Tick(48000), hz = 240)
##   var spec = defaultFractureSpec(center = [0'f32, 1.0, 0], size = [2.0'f32, 1.6, 0.2], cols = 4, rows = 3)
##   let shards = plan.addFracturedWall(spec, namePrefix = "wall", pinPerimeter = true)
##   # After baking `take`: ex.emitFracturedTake(root(), shards, take, tick, defaultFractureStyle())
##   # For 48 kHz audio: soundStage.addFractureFoley(take, materialTag = "stone_debris")
import std/[json, math, os, streams, strutils, tables]
import ./[api, forms, rigid, volumes, effects, foley]
import ../../cg/modeling_fracture_shards_nim/src/fracture_shards_lib as fs
import ../../cg/universal_foley_sampler_nim/src/foley_sampler_lib as foleySampler

export forms, rigid, volumes, foley,
       fs.FacePosX, fs.FaceNegX, fs.FacePosY, fs.FaceNegY, fs.FacePosZ, fs.FaceNegZ,
       fs.FractureSpec, fs.ShardBody, fs.RawShardMesh, fs.DebrisCloudCue,
       fs.defaultFractureSpec, fs.fractureBox, fs.checkShardClearances,
       fs.buildShardMesh, fs.extractImpactVfxCues
export api except Vec3f
export effects except Vec3f

type
  FractureVisualStyle* = object
    exteriorFinish*: Finish  ## Finish applied to intact outer wall/slab faces.
    interiorFinish*: Finish  ## Finish applied to freshly fractured, chipped interior stone/concrete faces.
    bevel*: float32          ## Shard chamfer width in metres.
    chipAmp*: float32        ## Fractured face chipping amplitude in metres.
    dustColor*: Vec3         ## Single-scattering albedo of volumetric dust clouds in [0, 1]^3.
    dustDensity*: float32    ## Peak extinction coefficient (1/m) for impact dust clouds.
    sparkColor*: Vec3        ## Emissive linear HDR color for ballistic strike sparks.
    enableDust*: bool        ## Emit expanding `HeterogeneousVolume` dust clouds at high-impulse impacts.
    enableSparks*: bool      ## Emit ballistic motion-blurred spark streaks at high-impulse impacts.

func defaultFractureStyle*(
    exteriorFinish = enamel(vec3(0.56, 0.53, 0.48), metal = 0.0, roughness = 0.78),
    interiorFinish = enamel(vec3(0.36, 0.34, 0.32), metal = 0.0, roughness = 0.94),
    bevel = 0.005'f32,
    chipAmp = 0.012'f32,
    dustColor = vec3(0.84, 0.79, 0.72),
    dustDensity = 0.28'f32,
    sparkColor = vec3(42.0, 22.0, 6.5),
    enableDust = true,
    enableSparks = true): FractureVisualStyle =
  ## Sensible concrete/masonry destruction visual preset with warm sunlit dust and incandescent sparks.
  FractureVisualStyle(
    exteriorFinish: exteriorFinish,
    interiorFinish: interiorFinish,
    bevel: bevel,
    chipAmp: chipAmp,
    dustColor: dustColor,
    dustDensity: dustDensity,
    sparkColor: sparkColor,
    enableDust: enableDust,
    enableSparks: enableSparks
  )

# ---------------------------------------------------------------------------
# 1. Physics Wall Authoring (Pure `const`-Compatible Recipe Populator)
# ---------------------------------------------------------------------------
func addFracturedWall*(r: var Recipe, spec: FractureSpec, namePrefix = "shard",
                       friction = 0.62'f32, rebound = 0.14'f32,
                       pinPerimeter = false,
                       impactFocusStrength = 0.52'f32): seq[ShardBody] =
  ## Partition `spec` into non-overlapping irregular 3D shards and register every shard
  ## as a rigid cuboid in `r`. When `pinPerimeter` is true, outer frame bricks receive
  ## `mass = 0` so the wall frame holds while the struck interior blows clean through.
  result = fs.fractureBox(spec, namePrefix = namePrefix,
                          impactFocusStrength = impactFocusStrength)
  for s in result:
    let m = if pinPerimeter and s.isPerimeter: 0'f32 else: s.mass
    r.rigidBox(s.name, vec3(s.center[0], s.center[1], s.center[2]),
               vec3(s.size[0], s.size[1], s.size[2]),
               mass = m, friction = friction, rebound = rebound)

# ---------------------------------------------------------------------------
# 2. Dual-Material Chipped Shard Meshing & Volumetric Dust/Sparks Renderer
# ---------------------------------------------------------------------------
proc splitShardMeshes*(raw: RawShardMesh): tuple[exterior, interior: Mesh] =
  ## Split a watertight `RawShardMesh` into intact exterior and raw fractured interior `Mesh`es
  ## so Sculpt can shade painted/weathered outer surfaces distinctly from chipped core material.
  var extVerts, intVerts: seq[Point[Local]]
  var extNorms, intNorms: seq[Normal[Local]]
  var extUvs, intUvs: seq[array[2, float32]]
  var extTris, intTris: seq[array[3, int32]]

  for ti, tri in raw.triangles:
    let isInt = raw.isInterior[ti]
    if isInt:
      let base = int32(intVerts.len)
      for k in 0 .. 2:
        let vi = tri[k]
        let p = raw.vertices[vi]
        let n = raw.normals[vi]
        intVerts.add localPoint(p[0], p[1], p[2])
        intNorms.add localNormal(n[0], n[1], n[2])
        intUvs.add raw.uv[vi]
      intTris.add [base, base + 1, base + 2]
    else:
      let base = int32(extVerts.len)
      for k in 0 .. 2:
        let vi = tri[k]
        let p = raw.vertices[vi]
        let n = raw.normals[vi]
        extVerts.add localPoint(p[0], p[1], p[2])
        extNorms.add localNormal(n[0], n[1], n[2])
        extUvs.add raw.uv[vi]
      extTris.add [base, base + 1, base + 2]

  if extTris.len > 0:
    result.exterior = Mesh(vertices: extVerts, normals: extNorms, uv: extUvs, triangles: extTris)
    result.exterior.validate()
  if intTris.len > 0:
    result.interior = Mesh(vertices: intVerts, normals: intNorms, uv: intUvs, triangles: intTris)
    result.interior.validate()

proc billowDustDensity(p: Point[World], t: Tick): float32 {.nimcall, gcsafe, noSideEffect, raises: [].} =
  ## Pure heterogeneous 3D turbulent density field for expanding fracture dust plumes.
  ## Advects gently upward with simulation time `t` and carves organic wispy voids.
  let sec = float32(int64(t)) / 48000'f32
  let v = p.rawVec3
  let adv = vec3(v[0] * 2.1'f32, (v[1] - sec * 0.42'f32) * 2.1'f32, v[2] * 2.1'f32)
  let n1 = noise3(adv)
  let n2 = noise3(adv * 2.35'f32 + vec3(4.7'f32, -2.3'f32, 8.1'f32))
  let fbm = n1 * 0.65'f32 + n2 * 0.35'f32
  let wisp = clamp((fbm - 0.24'f32) * 1.95'f32, 0'f32, 1'f32)
  # Return wide dynamic range (clamped by each HeterogeneousVolume's per-cloud `majorant`).
  wisp * wisp * 3.2'f32

proc collectTakeHits*(take: RigidTake): seq[tuple[tick: int64, pos: fs.Vec3f, impulse: float32, speed: float32]] =
  ## Convert `RigidTake.rigidHits` into the pure tuple format expected by `extractImpactVfxCues`.
  for h in take.rigidHits:
    result.add (
      tick: int64(h.tick),
      pos: [h.contact.point[0], h.contact.point[1], h.contact.point[2]],
      impulse: h.contact.impulse,
      speed: h.contact.speed
    )

proc emitFracturedTake*(ex: var Exposure, rootMount: Mount,
                        shards: openArray[ShardBody], take: RigidTake,
                        t: Tick, style: FractureVisualStyle,
                        minImpulse = 1.5'f32, debounceTicks = 2400'i64,
                        dustLifetimeSec = 1.85'f32, sparkDurationSec = 0.28'f32,
                        maxDustVolumes = 3) =
  ## Render every fractured shard at its exact `nim-physics` `rigidPose` with dual exterior/interior
  ## finishes, auto-spawn expanding `HeterogeneousVolume` dust clouds at high-impulse impact cues,
  ## and emit ballistic motion-blurred spark streaks right at the strike moment.
  for s in shards:
    let pose = take.rigidPose(s.name, t)
    let m = rootMount.child(s.name, pose)
    let raw = fs.buildShardMesh(s, bevel = style.bevel, chipAmp = style.chipAmp)
    let (extMesh, intMesh) = splitShardMeshes(raw)
    if extMesh.triangles.len > 0:
      ex.art.put(m, "ext", extMesh, style.exteriorFinish)
    if intMesh.triangles.len > 0:
      ex.art.put(m, "int", intMesh, style.interiorFinish)

  if not style.enableDust and not style.enableSparks:
    return

  let rawHits = collectTakeHits(take)
  let cues = fs.extractImpactVfxCues(rawHits, minImpulse = minImpulse,
                                     debounceTicks = debounceTicks,
                                     maxCues = max(maxDustVolumes, 16))
  let nowSec = float32(int64(t)) / 48000'f32
  var dustCount = 0

  for idx, cue in cues:
    let cueSec = float32(cue.tick) / 48000'f32
    let age = nowSec - cueSec
    if age < 0'f32:
      continue

    let worldPos = rootMount.worldPoint(localPoint(cue.pos[0], cue.pos[1], cue.pos[2])).rawVec3

    # 1) Expanding translucent HeterogeneousVolume dust cloud + subtle atmospheric billow puffs
    if style.enableDust and age <= dustLifetimeSec and dustCount < maxDustVolumes:
      let lifeFrac = clamp(age / max(0.05'f32, dustLifetimeSec), 0'f32, 1'f32)
      let growth = 0.65'f32 + 1.35'f32 * sqrt(lifeFrac)
      let rad = clamp(cue.radius * growth, 0.18'f32, 0.95'f32)
      let fadeIn = clamp(age / 0.035'f32, 0.30'f32, 1.0'f32)
      let fadeOut = 1.0'f32 - ease(0.28'f32, 1.0'f32, lifeFrac)
      let peakSigma = style.dustDensity * clamp(cue.intensity * 0.35'f32, 0.35'f32, 1.15'f32) * fadeIn * fadeOut
      if peakSigma > 0.01'f32:
        let riseY = age * 0.32'f32
        let center = vec3(worldPos[0], max(rad * 0.40'f32, worldPos[1] + riseY), worldPos[2])
        let lo = worldPoint(center[0] - rad, max(0.02'f32, center[1] - rad * 0.72'f32), center[2] - rad)
        let hi = worldPoint(center[0] + rad, center[1] + rad * 0.85'f32, center[2] + rad)
        ex.light.volumes.add makeVolume(
          name = "fracture_dust_" & $idx,
          low = lo,
          high = hi,
          majorant = peakSigma,
          albedo = style.dustColor,
          anisotropy = 0.58'f32,
          density = billowDustDensity
        )
        # When the scene also configured bounded mist (`air = mist(...)`), deposit soft spherical
        # puffs inside the cloud core for smooth low-SPP fill alongside the null-scattering volume.
        if ex.light.air.albedo > 0'f32:
          let puffDensity = min(0.16'f32, peakSigma * 0.24'f32)
          ex.light.air.puff(Point[World](center), metres(rad * 0.72'f32), puffDensity)
          let sideOff = rad * 0.42'f32
          ex.light.air.puff(Point[World](center + vec3(sideOff, riseY * 0.25'f32, -sideOff * 0.45'f32)),
                            metres(rad * 0.52'f32), puffDensity * 0.60'f32)
        inc dustCount

    # 2) Ballistic motion-blurred incandescent sparks right at the strike moment
    if style.enableSparks and age <= sparkDurationSec + 0.55'f32 and idx < 4:
      let emitPos = Point[World](worldPos)
      let beat = Beat(tick: Tick(cue.tick), name: "fracture_spark_" & $idx)
      let sparkCount = clamp(int(round(42.0'f32 * clamp(cue.intensity, 0.5'f32, 2.2'f32))), 24, 110)
      let spread = clamp(3.4'f32 + cue.intensity * 1.4'f32, 2.5'f32, 8.0'f32)
      ex.sparks(
        name = "fracture_sparks_" & $idx,
        start = beat,
        path = proc(_: Seconds): Point[World] = emitPos,
        duration = seconds(sparkDurationSec * 0.35'f32),
        color = style.sparkColor,
        velocity = vec3(0'f32, 1.5'f32, -2.4'f32),
        spread = spread,
        life = seconds(max(0.24'f32, sparkDurationSec * 1.65'f32)),
        radius = metres(0.011'f32),
        streak = seconds(0.024'f32),
        count = sparkCount,
        seed = uint32(7919 + idx * 131)
      )
      if age < sparkDurationSec * 0.55'f32 and idx == 0:
        let flash = (1.0'f32 - age / (sparkDurationSec * 0.55'f32)) * clamp(cue.intensity, 0.4'f32, 1.8'f32)
        ex.light.air.pointLight(emitPos, style.sparkColor * (0.14'f32 * flash), metres(0.18'f32))

# ---------------------------------------------------------------------------
# 3. Physics-Driven 48 kHz SoundStage & Real-Foley WAV Synthesis
# ---------------------------------------------------------------------------
proc addFractureFoley*(stage: var SoundStage, take: RigidTake,
                       materialTag = "stone_debris",
                       minImpulse = 1.2'f32,
                       debounceTicks = 1800'i64,
                       mic = listener(worldPoint(0, 1.4, 4.0), worldPoint(0, 1.0, 0)),
                       rootMount = root()) =
  ## Emit debounced 48 kHz spatialized `SoundStage` impact cues directly from `take.rigidHits`.
  let stageSamples = stage.cueSheet()["samples"].getBiggestInt
  var lastTick = -debounceTicks - 1'i64
  var lastPos = vec3(1e6'f32, 1e6'f32, 1e6'f32)
  for h in take.rigidHits:
    if h.contact.impulse < minImpulse:
      continue
    let tk = int64(h.tick)
    if tk < 0'i64 or tk >= stageSamples:
      continue
    let p = vec3(h.contact.point[0], h.contact.point[1], h.contact.point[2])
    if tk - lastTick < debounceTicks and length(p - lastPos) < 0.32'f32:
      continue
    let worldPos = rootMount.worldPoint(localPoint(p[0], p[1], p[2]))
    stage.impact(materialTag, h.tick, h.contact.impulse, mic, worldPos)
    lastTick = tk
    lastPos = p

proc writeStereoWav16(path: string, pcm: foleySampler.StereoPcm) =
  let parent = parentDir(path)
  if parent.len > 0:
    createDir(parent)
  let n = pcm.left.len
  let dataBytes = uint32(n * 4)
  let riffBytes = uint32(36 + dataBytes)
  var fsOut = newFileStream(path, fmWrite)
  if fsOut.isNil:
    raise newException(IOError, "Cannot open WAV for writing: " & path)
  defer: fsOut.close()
  fsOut.write("RIFF"); fsOut.write(riffBytes); fsOut.write("WAVEfmt ")
  fsOut.write(16'u32); fsOut.write(1'u16); fsOut.write(2'u16)
  fsOut.write(uint32(pcm.sampleRate)); fsOut.write(uint32(pcm.sampleRate * 4))
  fsOut.write(4'u16); fsOut.write(16'u16); fsOut.write("data"); fsOut.write(dataBytes)
  for i in 0 ..< n:
    let l16 = int16(clamp(round(pcm.left[i] * 32767.0), -32767.0, 32767.0))
    let r16 = int16(clamp(round(pcm.right[i] * 32767.0), -32767.0, 32767.0))
    fsOut.write(l16); fsOut.write(r16)

proc buildProceduralFallbackAtom(name: string, durationSec: float64,
                                 centerHz: float64, decaySec: float64,
                                 seed: uint32, sr = 48000): foleySampler.AudioAtom =
  let n = max(256, int(round(durationSec * float64(sr))))
  var samples = newSeq[float64](n)
  var bp = foleySampler.makeBiquad(foleySampler.bmBandpass, centerHz, 1.4, float64(sr))
  var lp = foleySampler.makeBiquad(foleySampler.bmLowpass, centerHz * 2.2, 0.707, float64(sr))
  var st = if seed == 0'u32: 0x12345678'u32 else: seed
  for i in 0 ..< n:
    st = st xor (st shl 13)
    st = st xor (st shr 17)
    st = st xor (st shl 5)
    let rnd = (float64(st shr 8) / 16777216.0) * 2.0 - 1.0
    let t = float64(i) / float64(sr)
    let env = exp(-t / max(0.01, decaySec)) * min(1.0, t / 0.002)
    let crack = if t < 0.006: sin(2.0 * PI * centerHz * t) * 1.4 else: 0.0
    samples[i] = tanh((bp.tick(rnd) * 1.8 + lp.tick(rnd) * 0.9 + crack) * env)
  foleySampler.AudioAtom(name: name, sampleRate: sr, samples: samples)

proc loadFractureFoleyBank(foleyLibDir: string): tuple[bank: foleySampler.FoleyBank, realCount: int] =
  result.bank = foleySampler.initBank()
  const CandidateAtoms = [
    ("heavy_impact", "mech/heavy_lock_impact.wav"),
    ("slam_1", "mech/heavy_door_slam_1.wav"),
    ("slam_2", "mech/heavy_door_slam_2.wav"),
    ("clang_1", "mech/metal_clang_1.wav"),
    ("clang_2", "mech/metal_clang_2.wav"),
    ("clunk_1", "mech/hydraulic_clunk_1.wav"),
    ("clunk_2", "mech/hydraulic_clunk_2.wav"),
    ("gravel", "outdoors/gravel_step_crisp.wav"),
    ("rumble", "outdoors/thunder_rumble_bed.wav"),
    ("knock_1", "cafe/wood_knock_1.wav"),
    ("knock_2", "cafe/wood_knock_2.wav")
  ]
  for (key, relPath) in CandidateAtoms:
    let fullPath = foleyLibDir / relPath
    if fileExists(fullPath):
      try:
        result.bank.loadAtomIntoBank(key, fullPath)
        inc result.realCount
      except CatchableError:
        discard

  # Populate procedural fallback atoms only for any missing slots so offline tests still work cleanly.
  if not result.bank.atoms.hasKey("heavy_impact"):
    result.bank.registerAtom buildProceduralFallbackAtom("heavy_impact", 0.45, 110.0, 0.11, 101'u32)
  if not result.bank.atoms.hasKey("slam_1"):
    result.bank.registerAtom buildProceduralFallbackAtom("slam_1", 0.38, 165.0, 0.09, 202'u32)
  if not result.bank.atoms.hasKey("slam_2"):
    result.bank.registerAtom buildProceduralFallbackAtom("slam_2", 0.35, 195.0, 0.08, 303'u32)
  if not result.bank.atoms.hasKey("clang_1"):
    result.bank.registerAtom buildProceduralFallbackAtom("clang_1", 0.32, 680.0, 0.07, 404'u32)
  if not result.bank.atoms.hasKey("gravel"):
    result.bank.registerAtom buildProceduralFallbackAtom("gravel", 0.42, 1350.0, 0.12, 505'u32)
  if not result.bank.atoms.hasKey("clunk_1"):
    result.bank.registerAtom buildProceduralFallbackAtom("clunk_1", 0.28, 260.0, 0.06, 606'u32)
  if not result.bank.atoms.hasKey("knock_1"):
    result.bank.registerAtom buildProceduralFallbackAtom("knock_1", 0.24, 420.0, 0.05, 707'u32)

proc renderFractureFoleyWav*(take: RigidTake, outWavPath: string,
                             foleyLibDir = "departments/sound-design/foley_lib",
                             durationSec = 0'f32,
                             minImpulse = 1.2'f32,
                             debounceTicks = 1800'i64,
                             sampleRate = 48000): int =
  ## Synthesize a 48 kHz stereo real-foley WAV track directly from `take.rigidHits` via
  ## `cg/universal_foley_sampler_nim`, preferring curated CC0 atoms in `foleyLibDir`.
  ## Returns the number of debounced impact events synthesized into `outWavPath`.
  let (bank, _) = loadFractureFoleyBank(foleyLibDir)

  type HitEvent = tuple[tick: int64, pos: fs.Vec3f, impulse, speed: float32, isHeavyStriker: bool]
  var events: seq[HitEvent] = @[]
  var maxTick = 0'i64

  for h in take.rigidHits:
    if int64(h.tick) > maxTick:
      maxTick = int64(h.tick)
    if h.contact.impulse < minImpulse:
      continue
    let p: fs.Vec3f = [h.contact.point[0], h.contact.point[1], h.contact.point[2]]
    var merged = false
    for i in countdown(events.high, 0):
      if abs(int64(h.tick) - events[i].tick) <= debounceTicks:
        let dx = p[0] - events[i].pos[0]
        let dy = p[1] - events[i].pos[1]
        let dz = p[2] - events[i].pos[2]
        if dx*dx + dy*dy + dz*dz <= 0.32'f32 * 0.32'f32:
          if h.contact.impulse > events[i].impulse:
            events[i].impulse = h.contact.impulse
            events[i].speed = max(events[i].speed, h.contact.speed)
          merged = true
          break
      elif int64(h.tick) - events[i].tick > debounceTicks:
        break
    if not merged:
      let lowA = h.first.toLowerAscii
      let lowB = h.second.toLowerAscii
      let striker = ("ball" in lowA) or ("ball" in lowB) or ("sphere" in lowA) or ("wreck" in lowA) or ("wreck" in lowB)
      events.add (int64(h.tick), p, h.contact.impulse, h.contact.speed, striker)

  let autoDur = max(1.0'f64, float64(maxTick) / float64(sampleRate) + 0.95'f64)
  let totalSec = if durationSec > 0'f32: float64(durationSec) else: autoDur
  let totalSamples = max(sampleRate div 4, int(round(totalSec * float64(sampleRate))))
  var pcm = foleySampler.StereoPcm(
    sampleRate: sampleRate,
    left: newSeq[float64](totalSamples),
    right: newSeq[float64](totalSamples)
  )

  const PitchCycle = [1.0, 0.91, 1.07, 0.86, 1.13, 0.95, 1.04]
  let slamPool = if bank.atoms.hasKey("slam_2"): @["slam_1", "slam_2"] else: @["slam_1"]
  let clunkPool = if bank.atoms.hasKey("clunk_2"): @["clunk_1", "clunk_2"] else: @["clunk_1"]
  let knockPool = if bank.atoms.hasKey("knock_2"): @["knock_1", "knock_2"] else: @["knock_1"]
  let clangPool = if bank.atoms.hasKey("clang_2"): @["clang_1", "clang_2"] else: @["clang_1"]

  for idx, ev in events:
    let tSec = float64(ev.tick) / float64(sampleRate)
    if tSec >= totalSec:
      continue
    let pan = clamp(float64(ev.pos[0]) * 0.45, -0.92, 0.92)
    let normImp = max(0.25, float64(ev.impulse) / max(0.5, float64(minImpulse)))
    let gain = clamp(0.28 * pow(normImp, 0.44), 0.16, 1.35)
    let pDetune = PitchCycle[idx mod PitchCycle.len]

    if ev.isHeavyStriker or normImp >= 3.5:
      # Heavy structural breach: seismic low-end shock + heavy impact + debris crumble + metallic ring
      foleySampler.addSeismicShock(pcm, tSec, pan, gain * 0.72, bodyLowHz = 54.0, bodyMidHz = 108.0,
                                   decaySec = 0.085, seed = uint64(0x5A170001 + idx * 97))
      foleySampler.triggerAtom(pcm, bank.atoms["heavy_impact"], tSec, 0.78 * pDetune, pan,
                               gain * 0.95, lpHz = 6800.0, hpHz = 32.0, fadeInMs = 1.0, fadeOutMs = 24.0)
      let slamKey = slamPool[idx mod slamPool.len]
      foleySampler.triggerAtom(pcm, bank.atoms[slamKey], tSec + 0.008, 0.82 * pDetune, pan * 0.85,
                               gain * 0.82, lpHz = 5200.0, hpHz = 45.0, fadeInMs = 1.5, fadeOutMs = 28.0)
      if ev.isHeavyStriker:
        let clangKey = clangPool[idx mod clangPool.len]
        foleySampler.triggerAtom(pcm, bank.atoms[clangKey], tSec, 0.88 * pDetune, pan,
                                 gain * 0.42, lpHz = 7600.0, hpHz = 280.0, sliceDurSec = 0.35,
                                 fadeInMs = 0.8, fadeOutMs = 22.0)
      # Trailing crumbling concrete/gravel cascade
      foleySampler.triggerAtom(pcm, bank.atoms["gravel"], tSec + 0.025, 0.88 * pDetune, clamp(pan - 0.18, -1.0, 1.0),
                               gain * 0.58, lpHz = 8400.0, hpHz = 320.0, fadeInMs = 4.0, fadeOutMs = 45.0)
      foleySampler.triggerAtom(pcm, bank.atoms["gravel"], tSec + 0.085, 1.08 * pDetune, clamp(pan + 0.22, -1.0, 1.0),
                               gain * 0.44, lpHz = 7600.0, hpHz = 420.0, fadeInMs = 6.0, fadeOutMs = 55.0)
      if bank.atoms.hasKey("rumble"):
        foleySampler.triggerAtom(pcm, bank.atoms["rumble"], tSec + 0.015, 0.92, pan * 0.5,
                                 gain * 0.34, lpHz = 380.0, hpHz = 28.0, sliceStartSec = 0.05,
                                 sliceDurSec = 0.75, fadeInMs = 18.0, fadeOutMs = 180.0)
    else:
      # Secondary shard clatter / concrete chunk tumble
      let ckKey = clunkPool[idx mod clunkPool.len]
      let knKey = knockPool[idx mod knockPool.len]
      foleySampler.triggerAtom(pcm, bank.atoms[ckKey], tSec, 0.95 * pDetune, pan,
                               gain * 0.62, lpHz = 5400.0, hpHz = 90.0, sliceDurSec = 0.28,
                               fadeInMs = 1.0, fadeOutMs = 20.0)
      foleySampler.triggerAtom(pcm, bank.atoms[knKey], tSec + 0.004, 1.12 * pDetune, pan,
                               gain * 0.42, lpHz = 6800.0, hpHz = 220.0, sliceDurSec = 0.20,
                               fadeInMs = 1.0, fadeOutMs = 18.0)
      foleySampler.triggerAtom(pcm, bank.atoms["gravel"], tSec + 0.012, 1.02 * pDetune, pan,
                               gain * 0.35, lpHz = 8200.0, hpHz = 450.0, sliceDurSec = 0.24,
                               fadeInMs = 3.0, fadeOutMs = 30.0)

  foleySampler.applyAcousticSpace(pcm, wet = 0.18, decay = 0.44, dampHz = 4800.0)
  foleySampler.normalizePeak(pcm, 0.86)
  foleySampler.applyEdgeFades(pcm, 8.0, 120.0)
  writeStereoWav16(outWavPath, pcm)
  events.len
