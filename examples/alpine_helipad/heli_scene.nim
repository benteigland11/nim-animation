## Alpine Helipad Deployment — Swiss Rega Airbus H145 Rescue Landing (`examples/alpine_helipad/heli_scene.nim`).
##
## 6.0-second / 144-frame @ 24 fps cinematic sequence combining:
## - Verified Alpine Helipad & multi-layer drainage-eroded mountain massif (`pad_world.nim`, `PadFloorY = 0.0`)
##   with bolted steel crew safety grab-rail (`CrewRailPos` / `CrewRailGrabPt`), wind-sculpted deck snow
##   drifts, downwash-reactive windsock, wheel chocks, and tie-down chains
## - Verified Swiss Rega Airbus H145 (BK117 D-3) rescue helicopter (`rescue_heli.nim`, `HeliRotorRadius = 5.4 m`)
##   with layered swept shutter-blur rotor arcs + yellow tip streaks, Fenestron motion blur, high-G flare
##   blade-tip condensation wisps, hover-trim cyclic micro-dynamics, and 18.5 mm elastic skid splay
## - Articulated Swiss Alpine Rescue Crewman (`crew_actor.nim`, `"marshall"`):
##     * Phase 1 (`0.00..1.35 s`): Wide athletic marshalling stance, right arm raised guiding in the H145
##     * Phase 2 (`1.35..3.72 s`): Deep braced crouch (`~0.41 m` hip drop, boots planted at `y = 0.000 m`),
##       left hand locked onto `CrewRailGrabPt` via 2-bone IK + curled `powerGrip`, right arm shielding visor
##     * Phase 3 (`3.72..6.00 s`): Pushes up off the rail back to standing and gives All-Clear Thumbs-Up!
## - 4-cut documentary handheld cinema edit (`valley_approach`, `flare`, `skid_touchdown`, `hero_idle`) with
##   subtle handheld shoulder breathing + rotor-downwash lens buffet during flare & touchdown
## - Rich turbulent sunlit alpine snow-spindrift & downwash vortex ring (`maxTau < 0.85`) + belly searchlight pool
## - Synchronized 48 kHz 5-bus master audio (`build/alpine_helipad/heli_landing.wav`)

import std/[cpuinfo, json, math, monotimes, os, strutils, times]
import sculpt/[compose, preflight, palette]
import sculpt/denoise as oidn
import ./pad_world
import ./rescue_heli
import ./crew_actor

const
  SceneFps* = 24
  SceneDurationSec* = 6.0'f32
  SceneFrameCount* = 144
  DefaultAzimuthDeg* = -110.0'f32
  DefaultAltitudeDeg* = 20.0'f32

# ---------------------------------------------------------------------------
# 1. Deterministic Helpers & Cached Crew / Snow-Spindrift Assets
# ---------------------------------------------------------------------------

type
  DownwashVfxCache = object
    ready: bool
    sprayFleckUnit: Mesh

var gDownwashCache: DownwashVfxCache
var gCrewPerf: CrewPerformance

func clamp01(x: float32): float32 {.inline.} =
  clamp(x, 0.0'f32, 1.0'f32)

func smooth01(a, b, x: float32): float32 {.inline.} =
  if b <= a: return (if x >= a: 1.0'f32 else: 0.0'f32)
  let t = clamp01((x - a) / (b - a))
  t * t * (3.0'f32 - 2.0'f32 * t)

func mixf(a, b, t: float32): float32 {.inline.} =
  a + (b - a) * t

func hash01(seed: uint32): float32 {.inline.} =
  var x = seed
  x = x xor (x shr 16)
  x *= 0x7FEB352D'u32
  x = x xor (x shr 15)
  x *= 0x846CA68B'u32
  x = x xor (x shr 16)
  float32(x and 0x00FFFFFF'u32) / float32(0x01000000'u32)

func tickToSec(t: Tick): float32 {.inline.} =
  float32(int64(t)) / 48000.0'f32

proc ensureCrewPerformance*(): CrewPerformance =
  if gCrewPerf != nil:
    return gCrewPerf
  let heliPosFn = proc(tSec: float32): Vec3 {.closure, noSideEffect.} =
    heliLandingPoseAt(tSec).pose.pos
  let dwFn = proc(tSec: float32): float32 {.closure, noSideEffect.} =
    heliLandingPoseAt(tSec).pose.downwashPower
  gCrewPerf = buildCrewPerformance(
    railPos = CrewRailPos,
    railGrabPt = CrewRailGrabPt,
    railDir = CrewRailDir,
    durationSec = SceneDurationSec,
    heliPosAt = heliPosFn,
    downwashAt = dwFn,
  )
  gCrewPerf

proc ensureDownwashCache() =
  if gDownwashCache.ready: return
  # Elongated tapered alpine snow-spindrift streak aligned along local Y in [-0.5..+0.5]
  gDownwashCache.sprayFleckUnit = revolve(@[
    (0.001'f32, -0.50'f32),
    (0.550'f32, -0.28'f32),
    (1.000'f32,  0.06'f32),
    (0.760'f32,  0.34'f32),
    (0.001'f32,  0.50'f32),
  ], sides = 8)
  gDownwashCache.ready = true

func orientUnitYToDir(center, dir: Vec3, radius, halfLen: float32): Pose =
  let dLen = length(dir)
  let u = if dLen > 1e-6'f32: dir * (1.0'f32 / dLen) else: vec3(0.0'f32, 1.0'f32, 0.0'f32)
  let upRef = if abs(u[1]) < 0.92'f32: vec3(0.0'f32, 1.0'f32, 0.0'f32) else: vec3(1.0'f32, 0.0'f32, 0.0'f32)
  let right = unit(cross(upRef, u))
  let fwd = cross(right, u)
  let fullLen = max(0.015'f32, halfLen * 2.0'f32)
  let rx = right * radius
  let uy = u * fullLen
  let fz = fwd * radius
  Pose(
    cols: [
      [rx[0], rx[1], rx[2], 0.0'f32],
      [uy[0], uy[1], uy[2], 0.0'f32],
      [fz[0], fz[1], fz[2], 0.0'f32],
      [center[0], center[1], center[2], 1.0'f32],
    ]
  )

# ---------------------------------------------------------------------------
# 2. Upgraded Turbulent Alpine Snow-Spindrift, Downwash Vortex & Searchlight Pool
# ---------------------------------------------------------------------------

proc rotorDownwashTurbulence(p: Point[World], t: Tick): float32 {.nimcall, raises: [], gcsafe.} =
  ## Swirling 3D toroidal turbulence modulating the rotor downwash snow/spindrift mist
  ## so puffs read as wispy sunlit alpine rotor-wash vortices instead of smooth blobs.
  let sec = float32(int64(t)) / 48000.0'f32
  let v = p.rawVec3
  let r = max(0.15'f32, hypot(v[0], v[2]))
  let ang = arctan2(v[2], v[0]) - sec * 1.35'f32
  let rx = cos(ang) * r
  let rz = sin(ang) * r
  let adv = vec3(rx * 1.05'f32 - sec * 0.78'f32, (v[1] - sec * 0.30'f32) * 1.85'f32, rz * 1.05'f32 + sec * 0.52'f32)
  let n1 = noise3(adv)
  let n2 = noise3(adv * 2.45'f32 + vec3(2.7'f32, -1.9'f32, 4.3'f32))
  let n3 = noise3(adv * 4.80'f32 + vec3(-3.1'f32, 2.4'f32, -1.7'f32))
  let fbm = 0.54'f32 * n1 + 0.32'f32 * n2 + 0.14'f32 * n3
  clamp(0.36'f32 + 0.96'f32 * smoothstep(-0.34'f32, 0.66'f32, fbm), 0.14'f32, 1.34'f32)

proc emitRotorDownwashVfx(ex: var Exposure, pose: HeliPose, tSec: float32) =
  ## Expanding translucent sunlit toroidal alpine snow-spindrift wash (`1.65..4.30 s`)
  ## calibrated with `calibratedDustDensity` so `maxTau < 0.85` (never an opaque wall!),
  ## plus deck-edge curling snow plumes and fine sunlit spindrift streaks streaming past the crew!
  if tSec < 1.65'f32 or tSec > 4.30'f32 or pose.downwashPower <= 0.05'f32:
    return

  let rampIn = smooth01(1.65'f32, 2.04'f32, tSec)
  let fadeOut = 1.0'f32 - smooth01(3.70'f32, 4.30'f32, tSec)
  let heightFactor = clamp(1.0'f32 - smooth01(0.40'f32, 2.50'f32, pose.pos[1]) * 0.42'f32, 0.48'f32, 1.0'f32)
  let env = clamp01(rampIn * fadeOut * pose.downwashPower * heightFactor)
  if env <= 0.02'f32:
    return

  let yawRad = degToRad(pose.yawDeg)
  let cx = clamp(pose.pos[0] + sin(yawRad) * HeliRotorHubZ, -3.0'f32, 3.0'f32)
  let cz = clamp(pose.pos[2] + cos(yawRad) * HeliRotorHubZ, -3.0'f32, 3.0'f32)

  # Bounded mist volume spanning the octagonal deck & overhanging outer curb lip (`extinction = 0.0`)
  ex.light.air = mist(
    low = worldPoint(cx - 8.2'f32, -0.55'f32, cz - 8.2'f32),
    high = worldPoint(cx + 8.2'f32, 2.35'f32, cz + 8.2'f32),
    extinction = 0.0'f32,
    ambient = vec3(0.102'f32, 0.118'f32, 0.146'f32),
    resolution = [60, 22, 60],
    step = metres(0.15'f32),
    albedo = 0.92'f32,
  )
  ex.light.air.sunScatter = 4.65'f32
  ex.light.air.puffField = rotorDownwashTurbulence

  # Calibrated strictly for wispy photographic alpine snow-spindrift (`maxTau < 0.85`!)
  let baseSigma = calibratedDustDensity(targetTau = 0.36'f32, cloudThicknessM = 1.65'f32, overlappingLayers = 2)
  let dt = tSec - 1.65'f32
  let washProgress = clamp01(dt / 2.35'f32)
  let swirlAngle = dt * 0.56'f32

  # 1. Outer billowing toroidal ground-wash ring sweeping radially across the "H" (12 puffs)
  let outerRingR = mixf(2.55'f32, 4.95'f32, smooth01(0.0'f32, 1.80'f32, dt))
  let outerPuffR = mixf(0.72'f32, 1.08'f32, washProgress)
  let outerDens = min(baseSigma * 1.32'f32, 0.38'f32 / max(0.5'f32, 2.0'f32 * outerPuffR)) * env
  for k in 0 ..< 12:
    let baseAng = float32(k) * (Turn / 12.0'f32) + swirlAngle
    let jR = 0.90'f32 + 0.22'f32 * hash01(uint32(k * 97 + 19))
    let jY = 0.78'f32 + 0.44'f32 * hash01(uint32(k * 131 + 37))
    let r = outerRingR * jR
    let px = cx + cos(baseAng) * r
    let pz = cz + sin(baseAng) * r
    let py = clamp(0.22'f32 + 0.30'f32 * jY * (0.65'f32 + 0.35'f32 * washProgress), 0.16'f32, 0.80'f32)
    ex.light.air.puff(Point[World](vec3(px, py, pz)), metres(outerPuffR * jR), outerDens)

  # 2. Inner high-velocity rotor-vortex skim directly across the weathered "H" markings (8 puffs)
  let innerRingR = mixf(1.45'f32, 2.80'f32, smooth01(0.0'f32, 1.65'f32, dt))
  let innerPuffR = mixf(0.58'f32, 0.84'f32, washProgress)
  let innerDens = min(baseSigma * 1.22'f32, 0.34'f32 / max(0.5'f32, 2.0'f32 * innerPuffR)) * env
  for k in 0 ..< 8:
    let ang = float32(k) * (Turn / 8.0'f32) + 0.39'f32 + swirlAngle * 1.35'f32
    let jR = 0.88'f32 + 0.24'f32 * hash01(uint32(k * 73 + 53))
    let px = cx + cos(ang) * innerRingR * jR
    let pz = cz + sin(ang) * innerRingR * jR
    let py = 0.20'f32 + 0.15'f32 * hash01(uint32(k * 109 + 71))
    ex.light.air.puff(Point[World](vec3(px, py, pz)), metres(innerPuffR * jR), innerDens)

  # 3. Sunlit alpine spindrift wisps curling OUTWARD & DOWNWARD over the octagonal deck curb rim (8 puffs)
  #    Skips the immediate crew-to-camera sightline so the crouched crewman stays crisp and readable!
  let rimEnv = env * smooth01(0.25'f32, 1.10'f32, dt)
  if rimEnv > 0.05'f32:
    let rimPuffR = mixf(0.66'f32, 0.96'f32, washProgress)
    let rimDens = min(baseSigma * 0.92'f32, 0.24'f32 / max(0.5'f32, 2.0'f32 * rimPuffR)) * rimEnv
    for k in 0 ..< 8:
      let ang = float32(k) * (Turn / 8.0'f32) + 0.18'f32 + swirlAngle * 0.72'f32
      let jR = 0.94'f32 + 0.14'f32 * hash01(uint32(k * 151 + 89))
      let r = mixf(5.85'f32, 7.15'f32, washProgress) * jR
      let px = cx + cos(ang) * r
      let pz = cz + sin(ang) * r
      # Gently curl outward and dip downward past the r = 7.22 m octagonal steel curb edge
      let edgeDrop = smooth01(6.4'f32, 7.5'f32, hypot(px, pz)) * 0.42'f32
      let py = 0.34'f32 - edgeDrop + 0.16'f32 * hash01(uint32(k * 179 + 41))
      ex.light.air.puff(Point[World](vec3(px, py, pz)), metres(rimPuffR), rimDens)

  # 4. Deterministic wind-whipped sunlit alpine snow-spindrift crystal streaks sweeping radially
  #    outward across the pad AND streaming cleanly past the crouched crewman & steel grab rail!
  ensureDownwashCache()
  let sprayRoot = root().child("world_vfx", identity[Local, Local]())
                        .child("snow_spray", identity[Local, Local]())
  let snowFin = enamel(vec3(0.60'f32, 0.63'f32, 0.68'f32), roughness = 0.26'f32,
                       coat = 0.48'f32, coatRoughness = 0.12'f32)
  const fleckCount = 96
  for i in 0 ..< fleckCount:
    let seed = uint32(i * 157 + 2029)
    let isCrewStream = (i >= 74) # Dedicated 22 fine spindrift streaks streaming past the crew apron!
    let cycleDur = mixf(0.36'f32, 0.78'f32, hash01(seed + 1'u32))
    let phaseOff = hash01(seed + 2'u32)
    let rawCycle = (dt / cycleDur) + phaseOff
    let u = rawCycle - floor(rawCycle)
    let lifeAlpha = smooth01(0.0'f32, 0.14'f32, u) * (1.0'f32 - smooth01(0.76'f32, 1.0'f32, u))
    if lifeAlpha * env < 0.08'f32:
      continue
    let baseAng =
      if isCrewStream:
        # Sector around the crewman & steel grab rail (`atan2(3.55, 5.05) ~ 0.61 rad +/- 0.48 rad`)
        0.61'f32 + (hash01(seed + 3'u32) - 0.5'f32) * 0.96'f32
      else:
        hash01(seed + 3'u32) * Turn
    let swirl = u * mixf(0.28'f32, 0.64'f32, hash01(seed + 4'u32))
    let ang = baseAng + (if isCrewStream: swirl * 0.35'f32 else: swirl)
    let rStart = if isCrewStream: mixf(3.20'f32, 4.40'f32, hash01(seed + 5'u32))
                 else: mixf(1.30'f32, 2.35'f32, hash01(seed + 5'u32))
    let rEnd = if isCrewStream: mixf(6.60'f32, 8.10'f32, hash01(seed + 6'u32))
               else: mixf(5.30'f32, 7.35'f32, hash01(seed + 6'u32))
    let rad = mixf(rStart, rEnd, pow(u, 0.84'f32))
    let yBase = if isCrewStream: mixf(0.18'f32, 1.38'f32, hash01(seed + 7'u32))
                else: mixf(0.05'f32, 0.28'f32, hash01(seed + 7'u32))
    let yCurl = if isCrewStream: mixf(-0.12'f32, 0.38'f32, hash01(seed + 8'u32)) * u
                else: mixf(0.18'f32, 1.18'f32, hash01(seed + 8'u32)) * (u * u)
    let yFlutter = 0.05'f32 * sin(u * 9.5'f32 + float32(i))
    let px = cx + cos(ang) * rad
    let pz = cz + sin(ang) * rad
    # Subtle downward curl once past octagonal curb edge
    let overEdge = smooth01(6.9'f32, 7.8'f32, hypot(px, pz)) * 0.35'f32
    let pos = vec3(px, max(0.03'f32, yBase + yCurl + yFlutter - overEdge), pz)
    let radialDir = vec3(cos(ang), 0.0'f32, sin(ang))
    let tangDir = vec3(-sin(ang), 0.0'f32, cos(ang))
    let velDir = radialDir * 1.0'f32 + tangDir * 0.30'f32 + vec3(0.0'f32, (0.18'f32 * u) - 0.32'f32 * overEdge, 0.0'f32)
    let radius = mixf(0.0065'f32, 0.0145'f32, hash01(seed + 9'u32)) * (0.55'f32 + 0.45'f32 * lifeAlpha)
    let halfLen = mixf(0.075'f32, 0.225'f32, hash01(seed + 10'u32)) * (0.55'f32 + 0.45'f32 * env)
    let pPose = orientUnitYToDir(pos, velDir, radius, halfLen)
    ex.art.put(sprayRoot, "fleck_" & $i, gDownwashCache.sprayFleckUnit, snowFin, pPose)

proc emitSearchlightPool(ex: var Exposure, pose: HeliPose) =
  ## Cast a subtle physically-grounded warm xenon searchlight pool onto the concrete deck
  ## ahead of the H145 nose when `pose.searchlightPower > 0.1` near the helipad (`y < 3.6 m`).
  if pose.searchlightPower <= 0.10'f32 or pose.pos[1] > 3.6'f32:
    return
  let nearGround = 1.0'f32 - smooth01(1.4'f32, 3.6'f32, pose.pos[1])
  let strength = pose.searchlightPower * nearGround
  if strength <= 0.05'f32:
    return

  let rotPose = yawDeg(pose.yawDeg) * pitchDeg(-pose.pitchDeg) * rollDeg(pose.rollDeg)
  let bodyY = pose.pos[1] - pose.skidFlexM
  let baseShift = moveBy(pose.pos[0], bodyY, pose.pos[2]) * rotPose
  let pitchBeamRad = degToRad(24.0'f32)
  let localDir = vec3(0.0'f32, -sin(pitchBeamRad), cos(pitchBeamRad))
  let localStart = vec3(-0.32'f32, 0.64'f32, 2.02'f32) + localDir * 0.24'f32
  let localTgt = vec3(-0.32'f32, 0.64'f32, 2.02'f32) + localDir * 4.50'f32
  let worldStart = apply(baseShift, localPoint(localStart[0], localStart[1], localStart[2])).rawVec3
  let worldTgt = apply(baseShift, localPoint(localTgt[0], localTgt[1], localTgt[2])).rawVec3

  let beamPower = vec3(14.0'f32, 12.6'f32, 10.2'f32) * strength
  ex.light.air.spotlight(
    worldPoint(worldStart[0], max(0.25'f32, worldStart[1]), worldStart[2]),
    worldPoint(worldTgt[0], worldTgt[1], worldTgt[2]),
    beamPower,
    degrees(22.0'f32),
    feather = 0.48'f32,
    radius = metres(0.14'f32),
  )

# ---------------------------------------------------------------------------
# 3. 4-Cut Documentary Handheld Cinema Cameras (with Rotor-Downwash Lens Buffet!)
# ---------------------------------------------------------------------------

func handheldEyeOffset(tSec, breathGain, buffetGain: float32): Vec3 =
  ## Physically-motivated documentary handheld shoulder breathing + low-frequency rotor-wash lens buffet.
  let bx = breathGain * (0.042'f32 * sin(tSec * 1.65'f32 + 0.4'f32) + 0.018'f32 * cos(tSec * 3.10'f32))
  let by = breathGain * (0.032'f32 * sin(tSec * 2.15'f32 + 1.2'f32) + 0.012'f32 * sin(tSec * 4.30'f32))
  let bz = breathGain * (0.025'f32 * cos(tSec * 1.40'f32))
  let fx = buffetGain * (0.024'f32 * sin(tSec * 26.0'f32) + 0.015'f32 * cos(tSec * 41.0'f32 + 0.9'f32))
  let fy = buffetGain * (0.028'f32 * sin(tSec * 31.0'f32 + 1.7'f32) + 0.016'f32 * cos(tSec * 49.0'f32))
  vec3(bx + fx, by + fy, bz)

func handheldAimOffset(tSec, breathGain, buffetGain: float32): Vec3 =
  ## Matching subtle angular operator micro-drift & rotor-downwash lens vibration on the aim point.
  let bx = breathGain * (0.065'f32 * sin(tSec * 1.45'f32 + 1.1'f32) + 0.025'f32 * cos(tSec * 3.40'f32))
  let by = breathGain * (0.048'f32 * sin(tSec * 1.95'f32 + 0.2'f32) + 0.018'f32 * cos(tSec * 4.10'f32))
  let fx = buffetGain * (0.062'f32 * sin(tSec * 27.5'f32 + 0.5'f32) + 0.036'f32 * cos(tSec * 44.0'f32))
  let fy = buffetGain * (0.072'f32 * sin(tSec * 33.0'f32 + 2.1'f32) + 0.040'f32 * cos(tSec * 53.0'f32))
  vec3(bx + fx, by + fy, 0.0'f32)

proc cut1Eye(t: Tick): Point[World] =
  ## Cut 1 (`valley_approach`, 0.00..1.50 s, f 0..35, 32 mm):
  ## Wide establishing alpine pad shot framing foreground marshall (right arm raised guiding in!)
  ## & bolted steel grab-rail while the Swiss Rega H145 sweeps in from the sunlit valley peaks.
  let tSec = tickToSec(t)
  let u = smooth01(0.00'f32, 1.50'f32, tSec)
  let base = vec3(mixf(11.4'f32, 10.2'f32, u), mixf(2.68'f32, 2.38'f32, u), mixf(19.2'f32, 17.8'f32, u))
  let dw = heliLandingPoseAt(tSec).pose.downwashPower
  let off = handheldEyeOffset(tSec, 0.85'f32, 0.25'f32 * dw)
  worldPoint(base[0] + off[0], max(0.35'f32, base[1] + off[1]), base[2] + off[2])

proc cut1Aim(t: Tick): Point[World] =
  let tSec = tickToSec(t)
  let u = smooth01(0.00'f32, 1.50'f32, tSec)
  let base = vec3(mixf(-1.60'f32, -0.15'f32, u), mixf(2.95'f32, 2.15'f32, u), mixf(-2.40'f32, -0.65'f32, u))
  let dw = heliLandingPoseAt(tSec).pose.downwashPower
  let off = handheldAimOffset(tSec, 0.85'f32, 0.25'f32 * dw)
  worldPoint(base[0] + off[0], base[1] + off[1], base[2] + off[2])

proc cut2Eye(t: Tick): Point[World] =
  ## Cut 2 (`flare`, 1.50..2.85 s, f 36..68, 33 mm):
  ## Dynamic port three-quarter documentary shot framing BOTH the +13.5 deg nose-up flare,
  ## swept motion-blurred 5-blade rotor, tip condensation wisps, AND the crouched crewman
  ## gripping the steel grab rail on the right apron with snow whipping past him!
  let tSec = tickToSec(t)
  let u = smooth01(1.50'f32, 2.85'f32, tSec)
  let base = vec3(mixf(-13.4'f32, -11.8'f32, u), mixf(2.85'f32, 2.45'f32, u), mixf(20.2'f32, 18.4'f32, u))
  let dw = heliLandingPoseAt(tSec).pose.downwashPower
  let off = handheldEyeOffset(tSec, 1.00'f32, 0.95'f32 * dw)
  worldPoint(base[0] + off[0], max(0.45'f32, base[1] + off[1]), base[2] + off[2])

proc cut2Aim(t: Tick): Point[World] =
  let tSec = tickToSec(t)
  let u = smooth01(1.50'f32, 2.85'f32, tSec)
  let base = vec3(mixf(0.85'f32, 1.15'f32, u), mixf(2.35'f32, 1.98'f32, u), mixf(0.15'f32, 0.35'f32, u))
  let dw = heliLandingPoseAt(tSec).pose.downwashPower
  let off = handheldAimOffset(tSec, 1.00'f32, 0.95'f32 * dw)
  worldPoint(base[0] + off[0], base[1] + off[1], base[2] + off[2])

proc cut3Eye(t: Tick): Point[World] =
  ## Cut 3 (`skid_touchdown`, 2.85..4.15 s, f 69..99, 35 mm):
  ## Dramatic low ground-hugging handheld angle (`y ~ 0.80 m`) with rotor-downwash lens buffet
  ## catching the rear skids kissing concrete first (`t = 3.35 s`) + 18.5 mm skid splay AND
  ## the crouched crewman holding onto the steel grab rail while shielding his visor!
  let tSec = tickToSec(t)
  let u = smooth01(2.85'f32, 4.15'f32, tSec)
  let base = vec3(mixf(-11.4'f32, -10.4'f32, u), mixf(0.82'f32, 0.86'f32, u), mixf(19.4'f32, 18.1'f32, u))
  let dw = heliLandingPoseAt(tSec).pose.downwashPower
  let off = handheldEyeOffset(tSec, 0.90'f32, 1.15'f32 * dw)
  worldPoint(base[0] + off[0], max(0.32'f32, base[1] + off[1]), base[2] + off[2])

proc cut3Aim(t: Tick): Point[World] =
  let tSec = tickToSec(t)
  let u = smooth01(2.85'f32, 4.15'f32, tSec)
  let base = vec3(mixf(1.05'f32, 1.15'f32, u), mixf(1.75'f32, 1.72'f32, u), mixf(0.25'f32, 0.35'f32, u))
  let dw = heliLandingPoseAt(tSec).pose.downwashPower
  let off = handheldAimOffset(tSec, 0.90'f32, 1.15'f32 * dw)
  worldPoint(base[0] + off[0], base[1] + off[1], base[2] + off[2])

proc cut4Eye(t: Tick): Point[World] =
  ## Cut 4 (`hero_idle`, 4.15..6.00 s, f 100..143, 28 mm):
  ## Sweeping gentle handheld crane/arc two-shot framing the settled Swiss Rega Airbus H145
  ## alongside the crewman pushing up off the rail & giving the All-Clear Thumbs-Up!
  let tSec = tickToSec(t)
  let u = smooth01(4.15'f32, 6.00'f32, tSec)
  let ang = mixf(-20.0'f32, -5.0'f32, u) * float32(PI / 180.0)
  let r = mixf(18.0'f32, 17.5'f32, u)
  let y = mixf(2.22'f32, 3.52'f32, u)
  let dw = heliLandingPoseAt(tSec).pose.downwashPower
  let off = handheldEyeOffset(tSec, 0.70'f32, 0.35'f32 * dw)
  worldPoint(sin(ang) * r + off[0], max(0.40'f32, y + off[1]), cos(ang) * r + off[2])

proc cut4Aim(t: Tick): Point[World] =
  let tSec = tickToSec(t)
  let u = smooth01(4.15'f32, 6.00'f32, tSec)
  let base = vec3(mixf(0.85'f32, 0.95'f32, u), mixf(1.88'f32, 1.92'f32, u), mixf(0.05'f32, 0.15'f32, u))
  let dw = heliLandingPoseAt(tSec).pose.downwashPower
  let off = handheldAimOffset(tSec, 0.70'f32, 0.35'f32 * dw)
  worldPoint(base[0] + off[0], base[1] + off[1], base[2] + off[2])

# ---------------------------------------------------------------------------
# 4. Unified Scene Builder (`buildHeliScene`)
# ---------------------------------------------------------------------------

proc buildHeliScene*(
    azimuthDeg = DefaultAzimuthDeg,
    altitudeDeg = DefaultAltitudeDeg,
    enableVfx = true
): ComposedScene =
  let az = azimuthDeg
  let alt = altitudeDeg
  let vfxOn = enableVfx
  let crew = ensureCrewPerformance()

  result = composeScene("alpine_helipad_h145_rescue"):
    fx:
      opticalPrint printStock(streak = 0.07'f32, span = 0.025'f32, contrast = 1.02'f32)
    cameras:
      cut "valley_approach", at = secs(0.00), eye = cut1Eye, aim = cut1Aim, mm = 32.0'f32, fstop = 5.6'f32
      cut "flare",           at = secs(1.50), eye = cut2Eye, aim = cut2Aim, mm = 33.0'f32, fstop = 4.5'f32
      cut "skid_touchdown",  at = secs(2.85), eye = cut3Eye, aim = cut3Aim, mm = 35.0'f32, fstop = 4.0'f32
      cut "hero_idle",       at = secs(4.15), eye = cut4Eye, aim = cut4Aim, mm = 28.0'f32, fstop = 5.6'f32
    layer:
      let tSec = tickToSec(ctx.tick)
      # 1. Sample 4-phase aerodynamic Airbus H145 flight/landing state first so pad windsock & crew react in sync!
      let samp = heliLandingPoseAt(tSec)
      # 2. Verified Alpine Helipad set (`farM >= 1200 m`), bolted crew grab-rail, snow drifts, downwash-reactive windsock!
      emitAlpineHelipad(ex.art, ctx.tick, tSec, samp.pose.downwashPower)
      configureAlpineLight(ex.light, azimuthDeg = az, altitudeDeg = alt)
      # 3. Verified Swiss Rega Airbus H145 rescue helicopter with swept shutter-blur rotors & tip condensation
      emitRescueHeli(ex.art, samp.pose, tSec)
      # 4. Articulated Swiss Alpine Rescue Crewman (marshalling -> deep braced rail-grab crouch -> thumbs-up!)
      emitCrewMarshall(ex.art, crew, ctx.tick, "marshall")
      # 5. Turbulent alpine snow-spindrift downwash vortex ring + belly searchlight pool
      if vfxOn:
        emitRotorDownwashVfx(ex, samp.pose, tSec)
        emitSearchlightPool(ex, samp.pose)

proc buildCrewCloseupScene*(
    azimuthDeg = DefaultAzimuthDeg,
    altitudeDeg = DefaultAltitudeDeg,
    enableVfx = true
): ComposedScene =
  ## Dedicated 50mm hero close-up camera framing the crouched alpine crewman gripping the
  ## bolted steel safety rail at `CrewRailGrabPt` with the Airbus H145 touching down behind him!
  let az = azimuthDeg
  let alt = altitudeDeg
  let vfxOn = enableVfx
  let crew = ensureCrewPerformance()

  # Position camera on the crewman's left-front 3/4 side framing his FULL crouched silhouette:
  # white aviation helmet + Peltor headset + boom mic, left gloved rail grip, right visor shield,
  # deeply bent knees, and both boots planted flat on concrete at y = 0.000 m!
  let focusPt = CrewRailPos + vec3(0.22'f32, 0.68'f32, 0.12'f32)
  let eyePt = CrewRailPos + vec3(-0.92'f32, 0.96'f32, 2.95'f32)

  result = composeScene("alpine_helipad_crew_closeup"):
    fx:
      opticalPrint printStock(streak = 0.05'f32, span = 0.020'f32, contrast = 1.02'f32)
    cameras:
      cut "crew_closeup", at = secs(0.00),
          eye = (eyePt[0], eyePt[1], eyePt[2]),
          aim = (focusPt[0], focusPt[1], focusPt[2]),
          mm = 42.0'f32, fstop = 4.5'f32
    layer:
      let tSec = tickToSec(ctx.tick)
      let samp = heliLandingPoseAt(tSec)
      emitAlpineHelipad(ex.art, ctx.tick, tSec, samp.pose.downwashPower)
      configureAlpineLight(ex.light, azimuthDeg = az, altitudeDeg = alt)
      emitRescueHeli(ex.art, samp.pose, tSec)
      emitCrewMarshall(ex.art, crew, ctx.tick, "marshall")
      if vfxOn:
        emitRotorDownwashVfx(ex, samp.pose, tSec)
        emitSearchlightPool(ex, samp.pose)

# ---------------------------------------------------------------------------
# 5. Motion-Physics & Crew Biomechanics Verification (24 Hz across 0..144)
# ---------------------------------------------------------------------------

proc verifyHeliMotionPhysics(): JsonNode =
  ## Sample `heliLandingPoseAt(t)` at 24 Hz (`0..144`) verifying:
  ## - Smooth continuous aerodynamic deceleration during approach & flare
  ## - Exact `minY == 0.0000 m` after rear-heel touchdown (`t >= 3.35 s`)
  ## - Zero horizontal skid drift after touchdown (`< 0.5 mm`)
  var prevVel = 0.0'f32
  var maxFlareDecelG = 0.0'f32
  var maxSpeedJumpMps = 0.0'f32
  var peakFlarePitchDeg = -999.0'f32
  var approachStartSpeed = 0.0'f32
  var hoverEntrySpeed = 0.0'f32
  var maxPostTouchDriftM = 0.0'f32
  var maxPostTouchMinYErrM = 0.0'f32
  var touchAnchorX = 0.0'f32
  var touchAnchorZ = 0.0'f32
  var haveTouchAnchor = false

  for f in 0 .. SceneFrameCount:
    let t = float32(f) / float32(SceneFps)
    let s = heliLandingPoseAt(t)
    if f == 0:
      approachStartSpeed = s.airspeedMps
      prevVel = s.airspeedMps
    else:
      let dv = abs(s.airspeedMps - prevVel)
      if dv > maxSpeedJumpMps:
        maxSpeedJumpMps = dv
      if t >= 0.40'f32 and t <= 2.30'f32:
        let decelG = max(0.0'f32, (prevVel - s.airspeedMps) * float32(SceneFps) / 9.81'f32)
        if decelG > maxFlareDecelG:
          maxFlareDecelG = decelG
      prevVel = s.airspeedMps

    if abs(t - 2.10'f32) < 0.03'f32:
      hoverEntrySpeed = s.airspeedMps
    if s.pose.pitchDeg > peakFlarePitchDeg:
      peakFlarePitchDeg = s.pose.pitchDeg

    if t >= 3.35'f32:
      if not haveTouchAnchor:
        touchAnchorX = s.pose.pos[0]
        touchAnchorZ = s.pose.pos[2]
        haveTouchAnchor = true
      let drift = hypot(s.pose.pos[0] - touchAnchorX, s.pose.pos[2] - touchAnchorZ)
      if drift > maxPostTouchDriftM:
        maxPostTouchDriftM = drift
      if abs(s.pose.pos[1]) > maxPostTouchMinYErrM:
        maxPostTouchMinYErrM = abs(s.pose.pos[1])

  var worstMeshMinYErr = 0.0'f32
  for ts in [3.35'f32, 3.50'f32, 3.65'f32, 4.50'f32, 6.00'f32]:
    let s = heliLandingPoseAt(ts)
    var probe: Sculpture
    probe.emitRescueHeli(s.pose, ts)
    var loY = Inf.float32
    for pc in probe.pieces:
      for v in pc.mesh.vertices:
        let wy = apply(pc.toWorld, v).rawVec3[1]
        if wy < loY: loY = wy
    let err = abs(loY - PadFloorY)
    if err > worstMeshMinYErr:
      worstMeshMinYErr = err

  let ok =
    (approachStartSpeed > 6.0'f32) and
    (hoverEntrySpeed < 2.2'f32) and
    (peakFlarePitchDeg >= 13.0'f32) and
    (maxSpeedJumpMps < 0.85'f32) and
    (maxPostTouchDriftM < 0.0005'f32) and
    (maxPostTouchMinYErrM < 0.0005'f32) and
    (worstMeshMinYErr < 0.001'f32)

  result = %*{
    "ok": ok,
    "samplesHz": SceneFps,
    "sampleCount": SceneFrameCount + 1,
    "approachStartSpeedMps": round(approachStartSpeed * 1000.0'f32) / 1000.0'f32,
    "hoverEntrySpeedMps": round(hoverEntrySpeed * 1000.0'f32) / 1000.0'f32,
    "peakFlarePitchDeg": round(peakFlarePitchDeg * 100.0'f32) / 100.0'f32,
    "maxFlareDecelG": round(maxFlareDecelG * 1000.0'f32) / 1000.0'f32,
    "maxStepSpeedJumpMps": round(maxSpeedJumpMps * 1000.0'f32) / 1000.0'f32,
    "maxPostTouchDriftM": round(maxPostTouchDriftM * 1_000_000.0'f32) / 1_000_000.0'f32,
    "maxPostTouchPosYErrM": round(maxPostTouchMinYErrM * 1_000_000.0'f32) / 1_000_000.0'f32,
    "worstTouchdownMeshMinYErrM": round(worstMeshMinYErr * 1_000_000.0'f32) / 1_000_000.0'f32,
  }

proc verifyCrewJson(): JsonNode =
  let cm = verifyCrewPerformance(ensureCrewPerformance())
  result = %*{
    "ok": cm.ok,
    "standingHipYM": round(cm.standingHipY * 10000.0'f32) / 10000.0'f32,
    "crouchMinHipYM": round(cm.crouchMinHipY * 10000.0'f32) / 10000.0'f32,
    "hipDropM": round(cm.hipDropM * 10000.0'f32) / 10000.0'f32,
    "maxBootGroundErrM": round(cm.maxBootGroundErrM * 1_000_000.0'f32) / 1_000_000.0'f32,
    "maxRailPalmErrM": round(cm.maxRailPalmErrM * 1_000_000.0'f32) / 1_000_000.0'f32,
    "worstRailPalmSec": round(cm.worstRailPalmSec * 100.0'f32) / 100.0'f32,
  }

# ---------------------------------------------------------------------------
# 6. CLI Entrypoint (`--inspect`, `--scout`, `--crew-closeup`, `--light-sweep`, `--render`)
# ---------------------------------------------------------------------------

when isMainModule:
  proc parseStrFlag(flag, defaultVal: string): string =
    result = defaultVal
    var i = 1
    while i <= paramCount():
      let arg = paramStr(i)
      if arg.startsWith(flag & "="):
        return arg[(flag.len + 1) .. ^1]
      elif arg == flag and i < paramCount():
        return paramStr(i + 1)
      inc i

  proc parseIntFlag(flag: string, defaultVal: int): int =
    let raw = parseStrFlag(flag, "")
    if raw.len > 0: parseInt(raw.strip()) else: defaultVal

  proc parseFloatFlag(flag: string, defaultVal: float32): float32 =
    let raw = parseStrFlag(flag, "")
    if raw.len > 0: parseFloat(raw.strip()).float32 else: defaultVal

  proc hasFlag(flag: string): bool =
    for i in 1 .. paramCount():
      if paramStr(i) == flag:
        return true
    false

  proc parseFrames(defaultCsv: string): seq[int] =
    let startStr = parseStrFlag("--start", "")
    let endStr = parseStrFlag("--end", "")
    if startStr.len > 0 or endStr.len > 0:
      let s = if startStr.len > 0: parseInt(startStr.strip()) else: 0
      let e = if endStr.len > 0: parseInt(endStr.strip()) else: SceneFrameCount - 1
      for f in s .. e:
        result.add f
      if result.len > 0:
        return result
    let raw = parseStrFlag("--frames", defaultCsv)
    for tok in raw.split(','):
      let s = tok.strip()
      if s.len == 0: continue
      if ".." in s:
        let parts = s.split("..")
        if parts.len == 2:
          let a = parseInt(parts[0].strip())
          let b = parseInt(parts[1].strip())
          for f in a .. b:
            result.add f
      else:
        result.add parseInt(s)
    if result.len == 0:
      result = @[12, 48, 72, 82, 92, 124]

  let azimuthDeg = parseFloatFlag("--azimuth", DefaultAzimuthDeg)
  let altitudeDeg = parseFloatFlag("--altitude", DefaultAltitudeDeg)
  let enableVfx = not hasFlag("--no-vfx")
  let scene = buildHeliScene(azimuthDeg = azimuthDeg, altitudeDeg = altitudeDeg, enableVfx = enableVfx)

  if hasFlag("--inspect"):
    let frames = parseFrames("12,48,64,72,82,92,124")
    let report = auditScene(scene, sampleFrames = frames, fps = SceneFps, floorY = PadFloorY)
    let phys = verifyHeliMotionPhysics()
    let crewCheck = verifyCrewJson()
    var j = report.toJson()
    j["motionPhysics"] = phys
    j["crewBiomechanics"] = crewCheck
    let allOk = report.ok and phys["ok"].getBool() and crewCheck["ok"].getBool()
    j["ok"] = %allOk
    echo j.pretty()
    if not allOk:
      if not report.ok:
        stderr.writeLine(formatReport(report))
      if not phys["ok"].getBool():
        stderr.writeLine("Motion physics verification failed: " & phys.pretty())
      if not crewCheck["ok"].getBool():
        stderr.writeLine("Crew biomechanics verification failed: " & crewCheck.pretty())
      quit(1)

  elif hasFlag("--crew-closeup"):
    let frameNum = parseIntFlag("--frame", 72)
    let outPath = parseStrFlag("--out", "build/alpine_helipad/heli_scene/scout_v2/crew_closeup.png")
    let width = parseIntFlag("--width", 768)
    let height = parseIntFlag("--height", max(64, (width * 9 + 8) div 16))
    let spp = parseIntFlag("--spp", 4)
    let workers = parseIntFlag("--workers", clamp(countProcessors(), 4, 24))
    createDir(parentDir(outPath))
    let closeSc = buildCrewCloseupScene(azimuthDeg = azimuthDeg, altitudeDeg = altitudeDeg, enableVfx = enableVfx)
    let t0 = getMonoTime()
    let ed = closeSc.compileEdit()
    let renderTake = take(
      width = width,
      samples = spp,
      workers = workers,
      height = height,
      fps = Rate(num: int32(SceneFps), den: 1),
    ).nativeFiltered(oidn.denoise)
    var rf = expose(ed, frameNum, renderTake)
    if closeSc.stage.usePrintGrade:
      applyPrintStock(rf.image, closeSc.stage.printGrade)
    savePng(rf, outPath)
    let elapsedMs = float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0
    echo (%*{
      "mode": "crew-closeup",
      "frame": frameNum,
      "out": outPath,
      "width": width,
      "height": height,
      "spp": spp,
      "elapsedMs": elapsedMs,
    }).pretty()

  elif hasFlag("--light-sweep"):
    let frames = parseFrames("124")
    let outDir = parseStrFlag("--out", "build/alpine_helipad/heli_scene/light_sweep")
    let width = parseIntFlag("--width", 608)
    let height = parseIntFlag("--height", max(64, (width * 9 + 8) div 16))
    let spp = parseIntFlag("--spp", 2)
    let writeLin = hasFlag("--linear") or not hasFlag("--no-linear")
    let sr = scoutLightSweep(
      scene, frame = frames[0], outDir = outDir,
      azimuths = [-135.0'f32, -110.0'f32, -75.0'f32, 55.0'f32],
      altitudeDeg = altitudeDeg,
      width = width, height = height, samples = spp,
      fps = SceneFps, writeLinear = writeLin,
    )
    let payload = %*{
      "mode": "light-sweep",
      "outDir": outDir,
      "frame": frames[0],
      "altitudeDeg": altitudeDeg,
      "azimuths": [-135.0, -110.0, -75.0, 55.0],
      "frames": sr.frames,
      "linearFiles": sr.linearFiles,
      "auditJsonPath": sr.auditJsonPath,
      "elapsedMs": sr.elapsedMs,
      "msPerFrame": sr.msPerFrame,
    }
    echo payload.pretty()

  elif hasFlag("--render"):
    let frames = parseFrames("0..143")
    let outDir = parseStrFlag("--out", "build/alpine_helipad/heli_scene/final_frames")
    let width = parseIntFlag("--width", 1280)
    let height = parseIntFlag("--height", max(64, (width * 9 + 8) div 16))
    let spp = parseIntFlag("--spp", 8)
    let workers = parseIntFlag("--workers", clamp(countProcessors(), 4, 24))
    let writeLin = hasFlag("--linear")
    createDir(outDir)
    let t0 = getMonoTime()
    let ed = scene.compileEdit()
    let renderTake = take(
      width = width,
      samples = spp,
      workers = workers,
      height = height,
      fps = Rate(num: int32(SceneFps), den: 1),
    ).nativeFiltered(oidn.denoise)
    var renderedFrames: seq[string]
    var linearFiles: seq[string]
    for f in frames:
      let stem = outDir / align($f, 4, '0')
      let pngPath = stem & ".png"
      let linPath = if writeLin: stem & ".lin" else: ""
      var rf = expose(ed, f, renderTake, linearPath = linPath)
      if scene.stage.usePrintGrade:
        applyPrintStock(rf.image, scene.stage.printGrade)
      savePng(rf, pngPath)
      renderedFrames.add pngPath
      if writeLin:
        linearFiles.add linPath
    let elapsedMs = float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0
    let payload = %*{
      "mode": "render",
      "outDir": outDir,
      "width": width,
      "height": height,
      "spp": spp,
      "workers": workers,
      "azimuthDeg": azimuthDeg,
      "altitudeDeg": altitudeDeg,
      "enableVfx": enableVfx,
      "frameCount": renderedFrames.len,
      "frames": renderedFrames,
      "linearFiles": linearFiles,
      "elapsedMs": elapsedMs,
      "msPerFrame": elapsedMs / float64(max(1, renderedFrames.len)),
    }
    echo payload.pretty()

  else:
    # Default / `--scout` mode
    let frames = parseFrames("12,48,72,82,92,124")
    let outDir = parseStrFlag("--out", "build/alpine_helipad/heli_scene/scout_v2")
    let width = parseIntFlag("--width", 608)
    let height = parseIntFlag("--height", max(64, (width * 9 + 8) div 16))
    let spp = parseIntFlag("--spp", 2)
    let writeLin = hasFlag("--linear")
    let sr = scoutScene(
      scene, frames = frames, outDir = outDir,
      width = width, height = height, samples = spp,
      fps = SceneFps, writeLinear = writeLin,
    )
    let payload = %*{
      "mode": "scout",
      "outDir": outDir,
      "azimuthDeg": azimuthDeg,
      "altitudeDeg": altitudeDeg,
      "enableVfx": enableVfx,
      "frames": sr.frames,
      "linearFiles": sr.linearFiles,
      "auditJsonPath": sr.auditJsonPath,
      "elapsedMs": sr.elapsedMs,
      "msPerFrame": sr.msPerFrame,
    }
    echo payload.pretty()
