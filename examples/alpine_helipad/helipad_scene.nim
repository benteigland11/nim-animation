## Alpine Helipad Deployment — Complete Flagship Showcase Scene (`examples/alpine_helipad/helipad_scene.nim`).
##
## 5.0-second / 120-frame @ 24 fps cinematic sequence combining:
## - Verified Alpine Helipad & multi-layer drainage-eroded mountain massif (`pad_world.nim`)
## - Verified 4.23 m VALKYRIE-04 alpine rescue mech (`rescue_mech.nim`, 0.0000 m boot grounding)
## - Grounded `ofPitCrew` marshall actor (`"marshall"`) stepping back on touchdown & tracking Valkyrie-04
## - 4-cut cinematic edit (`approach`, `touchdown` with damped impact shake, `powerup`, `hero_scale`)
## - Pass 3 VFX layer driven directly by `mechLandingPoseAt(tSec)`:
##     * Warm-cyan/amber retro-burn exhaust plumes & Mach-diamond cores (`0.00..1.42 s`)
##     * Translucent sunlit concrete touchdown dust ring (`1.35..2.35 s`, `calibratedDustDensity`)
##     * 84 deterministic ballistic sole sparks with concrete floor bounce (`1.35..2.05 s`)
## - Synchronized 48 kHz master audio (`build/alpine_helipad/helipad.wav`)
import std/[json, math, os, strutils]
import sculpt/[compose, preflight, palette]
import ./pad_world
import ./rescue_mech

const
  SceneFps* = 24
  SceneDurationSec* = 5.0'f32
  DefaultAzimuthDeg* = -110.0'f32
  DefaultAltitudeDeg* = 20.0'f32

# ---------------------------------------------------------------------------
# 1. Deterministic Helpers & Cached VFX Meshes
# ---------------------------------------------------------------------------

type
  VfxMeshCache = object
    ready: bool
    plumeOuter: Mesh
    plumeCore: Mesh
    machDiamond: Mesh
    sparkStreakUnit: Mesh

var gVfxCache: VfxMeshCache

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

proc ensureVfxCache() =
  if gVfxCache.ready: return
  # Outer tapered retro-burn exhaust plume (extends from y = 0 down to y = -1.0 in local nozzle space)
  gVfxCache.plumeOuter = revolve(@[
    (0.002'f32,  0.00'f32),
    (0.185'f32, -0.02'f32),
    (0.220'f32, -0.18'f32),
    (0.182'f32, -0.42'f32),
    (0.125'f32, -0.70'f32),
    (0.055'f32, -0.92'f32),
    (0.002'f32, -1.00'f32),
  ], sides = 20)
  # Bright hot inner cyan-white plasma core
  gVfxCache.plumeCore = revolve(@[
    (0.002'f32,  0.00'f32),
    (0.112'f32, -0.01'f32),
    (0.122'f32, -0.16'f32),
    (0.084'f32, -0.44'f32),
    (0.036'f32, -0.76'f32),
    (0.002'f32, -0.92'f32),
  ], sides = 16)
  # Mach shock-diamond node ring
  gVfxCache.machDiamond = revolve(@[
    (0.002'f32,  0.09'f32),
    (0.085'f32,  0.00'f32),
    (0.002'f32, -0.11'f32),
  ], sides = 14)
  # Unit tapered ballistic spark streak centered on +Z (length = 1.0, radius = 1.0)
  gVfxCache.sparkStreakUnit = revolve(@[
    (0.001'f32, -0.50'f32),
    (0.420'f32, -0.35'f32),
    (0.850'f32,  0.15'f32),
    (1.000'f32,  0.38'f32),
    (0.001'f32,  0.50'f32),
  ], sides = 8)
  gVfxCache.ready = true

# ---------------------------------------------------------------------------
# 2. Exact Nozzle World Pose & Pass 3 VFX Emitters
# ---------------------------------------------------------------------------

proc computeNozzleWorldPoses(pose: MechPose): array[2, Pose] =
  ## Reconstruct exact world poses of Valkyrie-04's left & right dorsal thruster bells
  ## using the exported kinematic constants from `rescue_mech.nim`.
  let pelvisOrigin = pose.rootPos + vec3(pose.pelvisShiftX, -pose.hipSagM, 0.0'f32)
  let pelvisPose = moveBy(pelvisOrigin[0], pelvisOrigin[1], pelvisOrigin[2]) * yawDeg(pose.rootYawDeg)
  let waistPose = pelvisPose * moveBy(0.0'f32, WaistOffsetY, 0.0'f32) *
                  pitchDeg(pose.rootPitchDeg) * rollDeg(pose.rootRollDeg)
  let chestPose = waistPose * moveBy(0.0'f32, ChestCenterY, 0.0'f32)
  let packPose = chestPose * moveBy(0.0'f32, 0.04'f32, -0.48'f32)
  let glowT = clamp01(pose.thrusterGlow)
  let vectorPitchDeg = mixf(8.0'f32, 22.0'f32, glowT)
  for idx, s in [-1.0'f32, 1.0'f32]:
    let podPose = packPose * moveBy(s * 0.44'f32, 0.14'f32, -0.22'f32) *
                  rollDeg(s * -10.0'f32) * pitchDeg(vectorPitchDeg)
    result[idx] = podPose * moveBy(0.0'f32, -0.34'f32, 0.0'f32)

proc concreteDustTurbulence(p: Point[World], t: Tick): float32 {.nimcall, raises: [], gcsafe.} =
  ## Billowy 3D turbulence modulating the concrete touchdown dust ring puffs so they
  ## read as crisp sunlit alpine dust plumes rather than smooth spheres.
  let sec = float32(int64(t)) / 48000.0'f32
  let v = p.rawVec3
  let adv = vec3(v[0] * 1.45'f32, (v[1] - sec * 0.55'f32) * 1.85'f32, v[2] * 1.45'f32)
  let n1 = noise3(adv)
  let n2 = noise3(adv * 2.4'f32 + vec3(3.1'f32, -1.7'f32, 5.4'f32))
  let fbm = 0.65'f32 * n1 + 0.35'f32 * n2
  clamp(0.45'f32 + 0.95'f32 * smoothstep(-0.35'f32, 0.65'f32, fbm), 0.18'f32, 1.35'f32)

proc emitRetroBurnPlumes(ex: var Exposure, pose: MechPose, tSec: float32) =
  ## Punchy warm-cyan/amber retro-burn exhaust plumes + Mach-diamond core shimmer
  ## extending downward from both dorsal thruster bells (`0.00..1.42 s` while active).
  let glowT = clamp01(pose.thrusterGlow)
  if tSec > 1.50'f32 or glowT <= 0.08'f32:
    return
  let fadeOut = 1.0'f32 - smooth01(1.32'f32, 1.48'f32, tSec)
  let strength = glowT * fadeOut
  if strength <= 0.04'f32:
    return

  ensureVfxCache()
  let vfxRoot = root().child("world_vfx", identity[Local, Local]())
  let nozzles = computeNozzleWorldPoses(pose)

  let flickerA = 0.91'f32 + 0.09'f32 * sin(tSec * 74.0'f32)
  let flickerB = 0.92'f32 + 0.08'f32 * cos(tSec * 96.0'f32 + 1.3'f32)

  # High-contrast warm-cyan inner plasma core + golden-amber outer combustion envelope
  let coreGlow = vec3(13.5'f32, 21.0'f32, 27.5'f32) * (strength * flickerA)
  let outerGlow = vec3(21.0'f32, 9.6'f32, 2.8'f32) * (strength * flickerB)
  let diamondGlow = vec3(26.0'f32, 28.0'f32, 32.0'f32) * (strength * flickerA)

  let coreFin = enamel(vec3(0.08'f32, 0.14'f32, 0.18'f32), roughness = 0.15'f32, glow = coreGlow)
                  .coated(opacity = clamp(0.45'f32 + 0.42'f32 * strength, 0.20'f32, 0.88'f32))
  let outerFin = enamel(vec3(0.18'f32, 0.09'f32, 0.03'f32), roughness = 0.22'f32, glow = outerGlow)
                   .coated(opacity = clamp(0.18'f32 + 0.36'f32 * strength, 0.12'f32, 0.56'f32))
  let diamondFin = enamel(vec3(0.20'f32, 0.22'f32, 0.24'f32), roughness = 0.12'f32, glow = diamondGlow)
                     .coated(opacity = clamp(0.50'f32 + 0.35'f32 * strength, 0.25'f32, 0.86'f32))

  for idx, nozPose in nozzles:
    let tag = if idx == 0: "R" else: "L"
    # Start 2 cm below the machined bell exit lip (y = -0.32 m)
    let exitLocal = localPoint(0.0'f32, -0.34'f32, 0.0'f32)
    let exitW = apply(nozPose, exitLocal).rawVec3
    # Keep plume cleanly above the concrete deck (y >= 0.04 m)
    let availDrop = max(0.25'f32, exitW[1] - 0.04'f32)
    let nominalLen = mixf(0.55'f32, 2.25'f32, strength) * (0.95'f32 + 0.06'f32 * sin(tSec * 62.0'f32 + float32(idx)))
    let plumeLen = min(nominalLen, availDrop * 0.92'f32)
    let plumeRad = mixf(0.75'f32, 1.18'f32, strength)

    let m = vfxRoot.child("thruster_flame_" & tag, nozPose * moveBy(0.0'f32, -0.34'f32, 0.0'f32))
    ex.art.put(m, "outer_flame", gVfxCache.plumeOuter, outerFin,
               stretch(plumeRad, plumeLen, plumeRad))
    ex.art.put(m, "core_flame", gVfxCache.plumeCore, coreFin,
               stretch(plumeRad * 0.88'f32, plumeLen * 0.78'f32, plumeRad * 0.88'f32))
    # Two bright Mach shock diamonds pulsing inside the supersonic exhaust core
    for dIdx in 0 .. 1:
      let dOff = -plumeLen * (0.20'f32 + float32(dIdx) * 0.24'f32)
      let dScale = (1.0'f32 - 0.25'f32 * float32(dIdx)) * mixf(0.75'f32, 1.10'f32, strength)
      ex.art.put(m, "mach_flame_" & $dIdx, gVfxCache.machDiamond, diamondFin,
                 moveBy(0.0'f32, dOff, 0.0'f32) * stretch(dScale, dScale, dScale))

proc emitTouchdownDustRing(ex: var Exposure, solePosL, solePosR: Vec3, tSec: float32, dustPhase: float32) =
  ## Expanding translucent toroidal ring of sunlit alpine concrete dust puffs around
  ## `solePosL` & `solePosR` (`1.35..2.35 s`) calibrated via `calibratedDustDensity`
  ## so optical depth strictly stays well below `OPAQUE_VOLUME_TAU` (`tau <= 1.2`).
  if tSec < 1.15'f32 or tSec > 2.48'f32 or dustPhase <= 0.02'f32:
    return

  let midFoot = (solePosL + solePosR) * 0.5'f32
  # Bounded atmosphere box strictly covering the expanding concrete wash zone
  ex.light.air = mist(
    low = worldPoint(midFoot[0] - 5.2'f32, 0.01'f32, midFoot[2] - 5.2'f32),
    high = worldPoint(midFoot[0] + 5.2'f32, 2.85'f32, midFoot[2] + 5.2'f32),
    extinction = 0.0'f32,
    ambient = vec3(0.075'f32, 0.088'f32, 0.110'f32),
    resolution = [56, 22, 56],
    step = metres(0.14'f32),
    albedo = 0.88'f32,
  )
  ex.light.air.sunScatter = 3.85'f32
  ex.light.air.puffField = concreteDustTurbulence

  # Calibrated density keeping each puff tau ~ 0.35..0.58 (strictly <= 0.65 << 1.2 limit!)
  let baseSigma = calibratedDustDensity(targetTau = 0.56'f32, cloudThicknessM = 1.6'f32, overlappingLayers = 1)

  if tSec < 1.35'f32:
    # Subtle pre-touchdown thruster downwash skim right over the concrete "H"
    let preU = smooth01(1.15'f32, 1.35'f32, tSec)
    let rPuff = mixf(0.58'f32, 0.92'f32, preU)
    let dens = min(baseSigma * 0.65'f32, 0.42'f32 / (2.0'f32 * rPuff)) * preU
    for k in 0 ..< 4:
      let ang = float32(k) * (Turn * 0.25'f32) + 0.35'f32
      let radRing = mixf(0.85'f32, 1.35'f32, preU)
      let pos = vec3(midFoot[0] + cos(ang) * radRing, 0.26'f32, midFoot[2] + sin(ang) * radRing)
      ex.light.air.puff(Point[World](pos), metres(rPuff), dens)
  else:
    # Expanding toroidal touchdown concrete dust ring (`1.35..2.45 s`)
    let dt = clamp(tSec - 1.35'f32, 0.0'f32, 1.15'f32)
    let u = clamp01(dt / 1.05'f32)
    let riseEnv = smooth01(0.0'f32, 0.022'f32, dt) * pow(1.0'f32 - u, 1.15'f32)
    if riseEnv <= 0.02'f32:
      return

    # 10 billowy puffs arranged around the toroidal blast ring around both boots
    let ringRadius = 0.92'f32 + 2.45'f32 * sqrt(u)
    let puffRadius = mixf(0.68'f32, 1.18'f32, sqrt(u))
    let puffHeight = 0.28'f32 + 0.62'f32 * u
    # Cap sigma so every puff keeps optical depth tau <= 0.56 (crisp sunlit translucency, zero opaque wall!)
    let dens = min(baseSigma * 1.15'f32, 0.54'f32 / max(0.5'f32, 2.0'f32 * puffRadius)) * riseEnv
    for k in 0 ..< 10:
      let ang = float32(k) * (Turn / 10.0'f32) + 0.22'f32 + u * 0.14'f32
      let jitterR = 0.88'f32 + 0.24'f32 * hash01(uint32(k * 97 + 13))
      let jitterY = 0.84'f32 + 0.42'f32 * hash01(uint32(k * 131 + 29))
      let px = midFoot[0] + cos(ang) * ringRadius * jitterR
      let pz = midFoot[2] + sin(ang) * ringRadius * jitterR
      let py = max(0.20'f32, puffHeight * jitterY)
      # Subtle warm impact-bounce tint inside the dust core right at touchdown (`dt < 0.26 s`)
      let impactFlash = exp(-dt * 9.5'f32)
      let dustGlow = vec3(0.62'f32, 0.30'f32, 0.10'f32) * impactFlash
      ex.light.air.puff(Point[World](vec3(px, py, pz)), metres(puffRadius * jitterR), dens, dustGlow)

    # Tight inner impact cushion directly around each slamming crampon boot (`1.35..1.95 s`)
    let innerEnv = exp(-dt * 2.2'f32)
    if innerEnv > 0.05'f32:
      let rInner = mixf(0.58'f32, 0.96'f32, u)
      let dInner = min(baseSigma * 1.10'f32, 0.50'f32 / (2.0'f32 * rInner)) * innerEnv
      ex.light.air.puff(Point[World](vec3(solePosL[0], 0.26'f32 + 0.26'f32 * u, solePosL[2])),
                        metres(rInner), dInner)
      ex.light.air.puff(Point[World](vec3(solePosR[0], 0.26'f32 + 0.26'f32 * u, solePosR[2])),
                        metres(rInner), dInner)

    # Warm transient thruster/spark bounce light into the dust ring right at touchdown
    let bounceStr = exp(-dt * 7.0'f32)
    if bounceStr > 0.04'f32:
      ex.light.air.pointLight(
        worldPoint(midFoot[0], 0.45'f32, midFoot[2]),
        vec3(7.5'f32, 4.2'f32, 1.6'f32) * bounceStr,
        metres(0.28'f32)
      )

func evalBouncedBallistic(p0, v0: Vec3, dt: float32, restitution = 0.42'f32): Vec3 =
  ## Exact single-bounce ballistic trajectory under gravity (`g = -9.81 m/s^2`)
  ## clamped strictly to `y >= 0.008 m` so sparks visibly ricochet across concrete
  ## without ever penetrating `PadFloorY = 0.0`!
  const g = 9.81'f32
  const floorZ = 0.008'f32
  if dt <= 0.0'f32:
    return vec3(p0[0], max(floorZ, p0[1]), p0[2])
  let yFree = p0[1] + v0[1] * dt - 0.5'f32 * g * dt * dt
  if yFree >= floorZ:
    return vec3(p0[0] + v0[0] * dt, yFree, p0[2] + v0[2] * dt)
  # Solve impact time `tHit` when `p0.y + v0.y*t - 0.5*g*t^2 == floorZ`
  let disc = max(0.0'f32, v0[1] * v0[1] + 2.0'f32 * g * max(0.0'f32, p0[1] - floorZ))
  let tHit = (v0[1] + sqrt(disc)) / g
  let dtAfter = max(0.0'f32, dt - tHit)
  let vyImpact = abs(v0[1] - g * tHit)
  let vyBounce = vyImpact * restitution
  # Horizontal drag on concrete skid
  let xHit = p0[0] + v0[0] * tHit
  let zHit = p0[2] + v0[2] * tHit
  let yBounce = floorZ + max(0.0'f32, vyBounce * dtAfter - 0.5'f32 * g * dtAfter * dtAfter)
  vec3(
    xHit + v0[0] * 0.72'f32 * dtAfter,
    max(floorZ, yBounce),
    zHit + v0[2] * 0.72'f32 * dtAfter,
  )

func orientUnitYToDir(center, dir: Vec3, radius, halfLen: float32): Pose =
  ## Build a clean right-handed rigid + stretch pose mapping local `Y in [-0.5..0.5]`
  ## to `center +/- dir * halfLen` with radial thickness `radius`.
  let dLen = length(dir)
  let u = if dLen > 1e-6'f32: dir * (1.0'f32 / dLen) else: vec3(0.0'f32, 1.0'f32, 0.0'f32)
  let upRef = if abs(u[1]) < 0.92'f32: vec3(0.0'f32, 1.0'f32, 0.0'f32) else: vec3(1.0'f32, 0.0'f32, 0.0'f32)
  let right = unit(cross(upRef, u))
  let fwd = cross(right, u)
  let fullLen = max(0.02'f32, halfLen * 2.0'f32)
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

proc emitSoleSparks(ex: var Exposure, solePosL, solePosR: Vec3, tSec: float32) =
  ## 84 deterministic ballistic incandescent orange-white spark streaks ejected radially
  ## from Valkyrie-04's left & right crampon boots on concrete impact (`1.35..2.05 s`)
  ## with physical concrete bounce (`y >= 0.008 m`).
  if tSec < 1.35'f32 or tSec > 2.08'f32:
    return
  ensureVfxCache()
  let dtImpact = tSec - 1.35'f32
  let sparkRoot = root().child("world_vfx", identity[Local, Local]())
                        .child("sole_sparks", identity[Local, Local]())

  const sparksPerBoot = 44 # 88 total ballistic sparks across both crampon boots!
  const streakSec = 0.036'f32

  for bootIdx in 0 .. 1:
    let baseSole = if bootIdx == 0: solePosL else: solePosR
    let bTag = if bootIdx == 0: "L" else: "R"
    for i in 0 ..< sparksPerBoot:
      let seedBase = uint32(bootIdx * 4096 + i * 79 + 1357)
      let bornDelay = hash01(seedBase + 1'u32) * 0.022'f32
      let age = dtImpact - bornDelay
      let life = mixf(0.32'f32, 0.68'f32, hash01(seedBase + 2'u32))
      if age < 0.002'f32 or age >= life:
        continue

      let f = clamp01(age / life)
      let ang = hash01(seedBase + 3'u32) * Turn
      let startRad = mixf(0.28'f32, 0.46'f32, hash01(seedBase + 4'u32))
      let p0 = vec3(
        baseSole[0] + cos(ang) * startRad,
        0.026'f32 + 0.055'f32 * hash01(seedBase + 5'u32),
        baseSole[2] + sin(ang) * startRad,
      )
      let speedHoriz = mixf(2.8'f32, 7.6'f32, hash01(seedBase + 6'u32))
      let speedUp = mixf(1.25'f32, 4.45'f32, hash01(seedBase + 7'u32))
      let v0 = vec3(cos(ang) * speedHoriz, speedUp, sin(ang) * speedHoriz)
      let restit = mixf(0.35'f32, 0.56'f32, hash01(seedBase + 8'u32))

      let pTail = evalBouncedBallistic(p0, v0, max(0.0'f32, age - streakSec), restit)
      let pHead = evalBouncedBallistic(p0, v0, age, restit)
      let seg = pHead - pTail
      let segLen = length(seg)
      if segLen < 0.005'f32:
        continue

      # Hot molten gold-white core cooling to deep fiery orange along trajectory
      let heat = pow(1.0'f32 - f, 1.30'f32)
      let rC = mixf(20.0'f32, 40.0'f32, heat)
      let gC = mixf(5.5'f32, 23.0'f32, heat * heat)
      let bC = mixf(0.5'f32, 8.8'f32, heat * heat * heat)
      let sparkFin = enamel(vec3(0.22'f32, 0.09'f32, 0.02'f32), roughness = 0.12'f32,
                            glow = vec3(rC, gC, bC) * (0.40'f32 + 0.60'f32 * heat))
      let radius = mixf(0.0085'f32, 0.0165'f32, hash01(seedBase + 9'u32)) * (0.48'f32 + 0.52'f32 * heat)
      let center = (pTail + pHead) * 0.5'f32
      let pose = orientUnitYToDir(center, seg, radius, segLen * 0.55'f32)
      ex.art.put(sparkRoot, "spark_" & bTag & "_" & $i, gVfxCache.sparkStreakUnit, sparkFin, pose)

# ---------------------------------------------------------------------------
# 3. 4-Cut Dynamic Camera Choreography (With Damped Touchdown Shake)
# ---------------------------------------------------------------------------

proc tickToSec(t: Tick): float32 {.inline.} =
  float32(int64(t)) / 48000.0'f32

proc cut1Eye(t: Tick): Point[World] =
  let s = clamp01(tickToSec(t) / 1.25'f32)
  worldPoint(mixf(4.8'f32, 5.2'f32, s), mixf(1.62'f32, 1.68'f32, s), mixf(15.2'f32, 14.4'f32, s))

proc cut1Aim(t: Tick): Point[World] =
  ## Track Valkyrie-04 descending out of the alpine cloud sky while keeping foreground
  ## pit-crew marshall anchored on the lower-right apron.
  let sec = tickToSec(t)
  let s = smooth01(0.0'f32, 1.25'f32, sec)
  worldPoint(mixf(1.25'f32, 1.15'f32, s), mixf(4.25'f32, 2.35'f32, s), mixf(0.5'f32, 0.7'f32, s))

proc touchdownShake(sec: float32): Vec3 =
  ## Subtle physically damped concrete shockwave camera shake right at t = 1.35..1.58 s.
  if sec < 1.35'f32 or sec > 1.60'f32:
    return vec3(0.0'f32, 0.0'f32, 0.0'f32)
  let dt = sec - 1.35'f32
  let env = exp(-12.5'f32 * dt) * smooth01(0.0'f32, 0.015'f32, dt)
  vec3(
    0.032'f32 * env * sin(dt * 68.0'f32 + 0.6'f32),
    0.048'f32 * env * sin(dt * 92.0'f32),
    0.018'f32 * env * cos(dt * 54.0'f32),
  )

proc cut2Eye(t: Tick): Point[World] =
  ## Cut 2 (`touchdown`, 1.25..2.10 s): Dramatic low ground-hugging 35 mm angle (`y ~ 0.85 m`)
  ## locking onto the crampon-boot slam, dust ring, ballistic sparks, and stepping-back marshall!
  let sec = tickToSec(t)
  let u = clamp01((sec - 1.25'f32) / 0.85'f32)
  let sh = touchdownShake(sec)
  let base = vec3(mixf(-1.55'f32, -1.85'f32, u), max(0.78'f32, 0.85'f32 + sh[1]), mixf(12.2'f32, 11.7'f32, u))
  worldPoint(base[0] + sh[0], base[1], base[2] + sh[2])

proc cut2Aim(t: Tick): Point[World] =
  let sec = tickToSec(t)
  let u = clamp01((sec - 1.25'f32) / 0.85'f32)
  let sh = touchdownShake(sec)
  worldPoint(mixf(1.30'f32, 1.45'f32, u) + sh[0] * 0.7'f32,
             mixf(1.58'f32, 1.42'f32, u) + sh[1] * 0.8'f32,
             mixf(1.05'f32, 1.20'f32, u))

proc cut3Eye(t: Tick): Point[World] =
  ## Cut 3 (`powerup`, 2.10..3.50 s): Dynamic low hero oblique (40 mm, y ~ 1.40..1.58 m)
  ## rising smoothly from the right-oblique side past marshall as Valkyrie-04 stands to 4.23 m,
  ## fans dorsal Valkyrie fins, and ignites twin chest searchlights.
  let sec = tickToSec(t)
  let u = smooth01(2.10'f32, 3.50'f32, sec)
  worldPoint(mixf(7.85'f32, 7.50'f32, u), mixf(1.38'f32, 1.56'f32, u), mixf(13.2'f32, 12.6'f32, u))

proc cut3Aim(t: Tick): Point[World] =
  let sec = tickToSec(t)
  let u = smooth01(2.10'f32, 3.50'f32, sec)
  worldPoint(mixf(0.85'f32, 0.75'f32, u), mixf(1.75'f32, 2.02'f32, u), mixf(0.75'f32, 0.65'f32, u))

proc cut4Eye(t: Tick): Point[World] =
  ## Cut 4 (`hero_scale`, 3.50..5.00 s): Iconic wide two-shot (30 mm, y ~ 1.35 m) framing BOTH
  ## towering 4.23 m Valkyrie-04 looking down toward the crew member AND 1.75 m marshall in the
  ## foreground against the sunlit alpine ridges (clean silhouette separation from windsock mast).
  let sec = tickToSec(t)
  let u = smooth01(3.50'f32, 5.00'f32, sec)
  worldPoint(mixf(2.55'f32, 2.25'f32, u), mixf(1.35'f32, 1.38'f32, u), mixf(12.2'f32, 11.5'f32, u))

proc cut4Aim(t: Tick): Point[World] =
  let sec = tickToSec(t)
  let u = smooth01(3.50'f32, 5.00'f32, sec)
  worldPoint(mixf(1.05'f32, 1.00'f32, u), mixf(1.88'f32, 1.96'f32, u), mixf(0.65'f32, 0.58'f32, u))

# ---------------------------------------------------------------------------
# 4. Unified Scene Builder (`buildHelipadScene`)
# ---------------------------------------------------------------------------

proc buildHelipadScene*(
    azimuthDeg = DefaultAzimuthDeg,
    altitudeDeg = DefaultAltitudeDeg,
    enableVfx = true
): ComposedScene =
  let az = azimuthDeg
  let alt = altitudeDeg
  let vfxOn = enableVfx

  result = composeScene("alpine_helipad_deployment"):
    actors:
      # Grounded pit-crew marshall on the foreground-right concrete apron (`> 3.5 m` from mech limbs)
      actor "marshall", at = (3.6'f32, 0.0'f32, 3.2'f32),
            facing = (0.0'f32, 0.0'f32, 0.0'f32),
            outfit = ofPitCrew, build = abAverage
      # Steps back sharply right after the 12-ton concrete touchdown (`1.35 s`),
      # then plants a short settle step back toward Valkyrie-04 so his torso faces the mech
      # cleanly during Cut 3 (`powerup`) and Cut 4 (`hero_scale`).
      walk "marshall", to = (4.35'f32, 0.0'f32, 3.85'f32), fromSec = 1.45'f32, toSec = 1.98'f32
      walk "marshall", to = (4.20'f32, 0.0'f32, 3.70'f32), fromSec = 2.02'f32, toSec = 2.38'f32
      # Tracks Valkyrie-04's towering cockpit head
      lookAt "marshall", (0.0'f32, 3.4'f32, 0.0'f32)
    fx:
      opticalPrint printStock(streak = 0.08'f32, span = 0.03'f32, contrast = 1.02'f32)
    cameras:
      cut "approach",   at = secs(0.00), eye = cut1Eye, aim = cut1Aim, mm = 28.0'f32, fstop = 5.6'f32
      cut "touchdown",  at = secs(1.25), eye = cut2Eye, aim = cut2Aim, mm = 35.0'f32, fstop = 4.5'f32
      cut "powerup",    at = secs(2.10), eye = cut3Eye, aim = cut3Aim, mm = 40.0'f32, fstop = 4.5'f32
      cut "hero_scale", at = secs(3.50), eye = cut4Eye, aim = cut4Aim, mm = 30.0'f32, fstop = 5.6'f32
    layer:
      let tSec = tickToSec(ctx.tick)
      # 1. Verified Alpine Helipad set + far plane >= 1200 m + golden-hour alpine sky & sunlight
      emitAlpineHelipad(ex.art, ctx.tick, tSec)
      configureAlpineLight(ex.light, azimuthDeg = az, altitudeDeg = alt)
      # 2. Verified 4.23 m VALKYRIE-04 heavy alpine rescue mech
      let samp = mechLandingPoseAt(tSec)
      emitValkyrieMech(ex.art, samp.pose, tSec)
      # 3. Pass 3 VFX layer (plumes, sunlit concrete dust ring, ballistic concrete-bouncing sparks)
      if vfxOn:
        emitRetroBurnPlumes(ex, samp.pose, tSec)
        emitTouchdownDustRing(ex, samp.solePosL, samp.solePosR, tSec, samp.dustPhase)
        emitSoleSparks(ex, samp.solePosL, samp.solePosR, tSec)

# ---------------------------------------------------------------------------
# 5. CLI Entrypoint (`--inspect`, `--scout`, `--light-sweep`, `--render`)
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
      result = @[8, 33, 40, 68, 96, 114]

  let azimuthDeg = parseFloatFlag("--azimuth", DefaultAzimuthDeg)
  let altitudeDeg = parseFloatFlag("--altitude", DefaultAltitudeDeg)
  let enableVfx = not hasFlag("--no-vfx")
  let scene = buildHelipadScene(azimuthDeg = azimuthDeg, altitudeDeg = altitudeDeg, enableVfx = enableVfx)

  if hasFlag("--inspect"):
    let frames = parseFrames("8,33,40,68,96,114")
    let report = auditScene(scene, sampleFrames = frames, fps = SceneFps, floorY = PadFloorY)
    echo report.toJson().pretty()
    if not report.ok:
      stderr.writeLine(formatReport(report))
      quit(1)

  elif hasFlag("--light-sweep"):
    let frames = parseFrames("96")
    let outDir = parseStrFlag("--out", "build/alpine_helipad/light_sweep")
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
    let frames = parseFrames("0..119")
    let outDir = parseStrFlag("--out", "build/alpine_helipad/frames")
    let width = parseIntFlag("--width", 1280)
    let height = parseIntFlag("--height", max(64, (width * 9 + 8) div 16))
    let spp = parseIntFlag("--spp", 16)
    let writeLin = hasFlag("--linear")
    let sr = scoutScene(
      scene, frames = frames, outDir = outDir,
      width = width, height = height, samples = spp,
      fps = SceneFps, writeLinear = writeLin,
    )
    let payload = %*{
      "mode": "render",
      "outDir": outDir,
      "width": width,
      "height": height,
      "spp": spp,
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

  else:
    # Default / `--scout` mode
    let frames = parseFrames("8,33,40,68,96,114")
    let outDir = parseStrFlag("--out", "build/alpine_helipad/scout_pass3")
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
