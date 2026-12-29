## VALKYRIE-04 Heavy Composite-Shelled Alpine Rescue Mech (~4.2 m tall).
##
## Engineered under the 6-Principle Craft Philosophy:
## 1. One Mathematical Contract (`sculpt/surface_network`):
##    - Compound-curved forward composite rescue cockpit canopy + recessed armored
##      `tintedGlass(0.62)` visor + flush `rubberTire()` gasket + recessed interior
##      telemetry console cut from one analytic surface via `trimmedOpeningPatch`.
##    - Curved upper collar deck & mirrored pectoral cheek fairings built via
##      `surfaceNetwork` (`auditNetworkSeams` verified) with topological recessed
##      pockets for twin LED searchlights (`opticalLensGlass(0.36)`) and air-intake
##      louver slots mounted strictly via `inOpening` / `onSurface`.
## 2. Craft Foundry Anatomy (`sculpt/mech_kit`):
##    - Pressed-shell curved armor (`ckCasque`, `ckFairing`, `ckCowl`, `ckShield`,
##      `ckPlate`), `layeredStack` rotary hubs, live `hydraulicRam` actuators (with
##      regenerating round-wire helical coil springs on the knee shocks!), `emitBeam`
##      structural spars, `emitPipingRun` armored flex-cables, `emitLouvreBank`,
##      `emitRibArray`, `emitBoltRing`, and `emitClippedDecal` rescue chevrons.
## 3. Exact Analytic Forward/Inverse Kinematics Grounding:
##    - `solveGroundedMechPose` seats both 3-toe + heel alpine crampon boots flush at
##      `floorY + airClearanceM` within `< 0.2 mm` across standing, weight-shifted,
##      and 0.62 m deep landing-crouch poses.

import std/[math, strformat, strutils, tables]
import sculpt/[compose, palette, surface_network, mech_kit]
when isMainModule:
  import sculpt/[preflight, clearance]

# ---------------------------------------------------------------------------
# 1. Public Kinematic & Rig API
# ---------------------------------------------------------------------------

type
  MechPose* = object
    rootPos*: Vec3
    rootPitchDeg*, rootYawDeg*, rootRollDeg*: float32
    hipSagM*: float32
    pelvisShiftX*: float32
    lHipDeg*, rHipDeg*, lKneeDeg*, rKneeDeg*, lAnkleDeg*, rAnkleDeg*: float32
    lLegOutDeg*, rLegOutDeg*: float32
    lShoulderPitchDeg*, rShoulderPitchDeg*: float32
    lShoulderOutDeg*, rShoulderOutDeg*: float32
    lElbowDeg*, rElbowDeg*: float32
    headYawDeg*, headPitchDeg*: float32
    thrusterGlow*: float32
    deployPhase*: float32
    searchlightPower*: float32

const
  # Hero ~4.20 m heavy alpine rescue mech structural proportions (metres)
  AnkleHeightM* = 0.26'f32     ## Exact sole-to-ankle height (sole sits at local y = -0.26 m)
  ShinLenM* = 0.92'f32         ## Ankle joint to knee joint
  ThighLenM* = 0.86'f32        ## Knee joint to hip joint
  HipHalfWidthM* = 0.46'f32    ## Lateral offset of hip sockets from pelvis centerline
  WaistOffsetY* = 0.24'f32     ## Pelvis center to waist gimbal
  ChestCenterY* = 0.72'f32     ## Waist gimbal to chest cockpit center
  NeckOffsetY* = 0.56'f32      ## Chest center to neck gimbal (above upper collar deck)
  NeckOffsetZ* = 0.08'f32
  ShoulderX* = 0.88'f32        ## Lateral shoulder hub offset (clear of torso flank +-0.64 m)
  ShoulderY* = 0.24'f32
  ShoulderZ* = -0.02'f32
  UpperArmLenM* = 0.78'f32
  ForearmLenM* = 0.74'f32
  StandingHipHeightM* = 1.97'f32 ## Nominal hip Y at relaxed athletic hero stance

# ---------------------------------------------------------------------------
# 2. Math & Pose Helpers
# ---------------------------------------------------------------------------

func d2r(deg: float32): Radians {.inline.} =
  radians(deg * float32(PI / 180.0))

func rx(deg: float32): Pose {.inline.} = pitch(d2r(deg))
func ry(deg: float32): Pose {.inline.} = yaw(d2r(deg))
func rz(deg: float32): Pose {.inline.} = roll(d2r(deg))

func clamp01(x: float32): float32 {.inline.} =
  clamp(x, 0'f32, 1'f32)

func smooth01(a, b, x: float32): float32 {.inline.} =
  if b <= a: return (if x >= a: 1'f32 else: 0'f32)
  let t = clamp01((x - a) / (b - a))
  t * t * (3'f32 - 2'f32 * t)

func smoother01(a, b, x: float32): float32 {.inline.} =
  if b <= a: return (if x >= a: 1'f32 else: 0'f32)
  let t = clamp01((x - a) / (b - a))
  t * t * t * (t * (t * 6'f32 - 15'f32) + 10'f32)

func mixf(a, b, t: float32): float32 {.inline.} =
  a + (b - a) * t

func toWorldVec(p: Pose, v: Vec3): Vec3 {.inline.} =
  apply(p, localPoint(v[0], v[1], v[2])).rawVec3

func toLocalVec(invParent: Pose, worldPt: Vec3): Vec3 {.inline.} =
  apply(invParent, localPoint(worldPt[0], worldPt[1], worldPt[2])).rawVec3

func solveTwoLinkLegDeg(verticalSpanM, legOutDeg: float32, footFwdM = 0.0'f32): tuple[hip, knee, ankle: float32] =
  ## Exact analytic 2-link sagittal leg IK inside the leg's splayed plane.
  ## Returns `(hipDeg, kneeDeg, ankleDeg)` such that:
  ## - `hipDeg > 0` swings thigh forward (+Z),
  ## - `kneeDeg < 0` bends shin backward (-Z),
  ## - `hipDeg + kneeDeg + ankleDeg == 0` keeps the boot sole dead level with ground!
  let cOut = max(0.35'f32, cos(degToRad(legOutDeg)))
  let dy = max(0.35'f32, verticalSpanM / cOut)
  let dz = footFwdM
  let maxReach = (ThighLenM + ShinLenM) - 0.004'f32
  let minReach = abs(ThighLenM - ShinLenM) + 0.08'f32
  let dist = clamp(hypot(dy, dz), minReach, maxReach)

  let cosKneeInner = clamp(
    (ThighLenM * ThighLenM + ShinLenM * ShinLenM - dist * dist) / (2'f32 * ThighLenM * ShinLenM),
    -0.999'f32, 0.999'f32)
  let kneeInner = arccos(cosKneeInner) # in (0, pi); pi = straight
  let kneeFlex = float32(PI) - kneeInner # positive bend magnitude

  let cosAlpha = clamp(
    (ThighLenM * ThighLenM + dist * dist - ShinLenM * ShinLenM) / (2'f32 * ThighLenM * dist),
    -0.999'f32, 0.999'f32)
  let alpha = arccos(cosAlpha)
  let targetAng = arctan2(dz, dy) # +Z forward relative to -Y down

  let hipRad = targetAng + alpha
  let hipDeg = radToDeg(hipRad)
  let kneeDeg = -radToDeg(kneeFlex)
  let ankleDeg = -(hipDeg + kneeDeg)
  (hipDeg, kneeDeg, ankleDeg)

# ---------------------------------------------------------------------------
# 3. Shared Forward Kinematics (Used by BOTH Grounding Solver & Geometry)
# ---------------------------------------------------------------------------

type
  LegKinematics = object
    hipPose*: Pose
    kneePose*: Pose
    anklePose*: Pose
    bootPose*: Pose
    soleCenter*: Vec3
    soleMinY*: float32

  MechKinematics = object
    pelvisPose*: Pose
    waistPose*: Pose
    chestPose*: Pose
    headPose*: Pose
    packPose*: Pose
    legL*, legR*: LegKinematics

const
  # Exact bottom-of-sole perimeter sample points in `bootPose` local space (y == -AnkleHeightM)
  BootSoleSamples = [
    vec3( 0.00'f32, -AnkleHeightM,  0.43'f32), # center front toe tip
    vec3(-0.22'f32, -AnkleHeightM,  0.34'f32), # outer-right toe tip
    vec3( 0.22'f32, -AnkleHeightM,  0.34'f32), # outer-left toe tip
    vec3(-0.18'f32, -AnkleHeightM, -0.28'f32), # rear heel right corner
    vec3( 0.18'f32, -AnkleHeightM, -0.28'f32), # rear heel left corner
    vec3( 0.00'f32, -AnkleHeightM, -0.32'f32), # rear heel apex
  ]

func computeLegKinematics(pelvisPose: Pose, sideSign: float32,
                          hipDeg, kneeDeg, ankleDeg, legOutDeg: float32): LegKinematics =
  ## Compute exact joint poses for left (`sideSign = +1`) or right (`sideSign = -1`) leg.
  ## Positive `hipDeg` swings thigh forward (+Z); negative `kneeDeg` bends shin backward (-Z);
  ## positive `legOutDeg` splays leg outward; ankle counter-rolls `-sideSign * legOutDeg` so
  ## the crampon sole remains level on concrete.
  let hipSocket = pelvisPose * moveBy(sideSign * HipHalfWidthM, 0'f32, 0'f32)
  result.hipPose = hipSocket * rz(sideSign * legOutDeg) * rx(-hipDeg)
  result.kneePose = result.hipPose * moveBy(0'f32, -ThighLenM, 0'f32) * rx(-kneeDeg)
  result.anklePose = result.kneePose * moveBy(0'f32, -ShinLenM, 0'f32) * rx(-ankleDeg)
  # Counter-roll the boot so sole sits flat horizontally even with outward leg splay.
  result.bootPose = result.anklePose * rz(-sideSign * legOutDeg)
  result.soleCenter = toWorldVec(result.bootPose, vec3(0'f32, -AnkleHeightM, 0.04'f32))
  var minY = Inf.float32
  for pt in BootSoleSamples:
    let wy = toWorldVec(result.bootPose, pt)[1]
    if wy < minY:
      minY = wy
  result.soleMinY = minY

func computeMechKinematics(pose: MechPose): MechKinematics =
  let pelvisOrigin = pose.rootPos + vec3(pose.pelvisShiftX, -pose.hipSagM, 0'f32)
  # Pelvis stays horizontally yaw-aligned so hips & boots maintain exact ground plane contact;
  # upper torso leans & counter-rolls dynamically above the articulated waist gimbal.
  result.pelvisPose = moveBy(pelvisOrigin[0], pelvisOrigin[1], pelvisOrigin[2]) * ry(pose.rootYawDeg)
  result.waistPose = result.pelvisPose * moveBy(0'f32, WaistOffsetY, 0'f32) *
                     rx(pose.rootPitchDeg) * rz(pose.rootRollDeg)
  result.chestPose = result.waistPose * moveBy(0'f32, ChestCenterY, 0'f32)
  result.headPose = result.chestPose * moveBy(0'f32, NeckOffsetY, NeckOffsetZ) *
                    ry(pose.headYawDeg) * rx(pose.headPitchDeg)
  result.packPose = result.chestPose * moveBy(0'f32, 0.04'f32, -0.48'f32)
  result.legL = computeLegKinematics(result.pelvisPose, +1'f32,
                                     pose.lHipDeg, pose.lKneeDeg, pose.lAnkleDeg, pose.lLegOutDeg)
  result.legR = computeLegKinematics(result.pelvisPose, -1'f32,
                                     pose.rHipDeg, pose.rKneeDeg, pose.rAnkleDeg, pose.rLegOutDeg)

proc solveGroundedMechPose*(raw: MechPose, floorY = 0.0'f32, airClearanceM = 0.0'f32): MechPose =
  ## Exact analytic forward-kinematics grounding solver.
  ## Guarantees that the lowest crampon sole contact seats at exact `floorY + airClearanceM`
  ## within `< 0.2 mm` (typically `< 0.01 mm`) with zero hover and zero penetration.
  result = raw
  # Ensure level soles when grounded if caller left ankleDeg near zero but flexed hip/knee.
  if airClearanceM <= 0.002'f32:
    if abs(result.lHipDeg + result.lKneeDeg + result.lAnkleDeg) > 0.05'f32:
      result.lAnkleDeg = -(result.lHipDeg + result.lKneeDeg)
    if abs(result.rHipDeg + result.rKneeDeg + result.rAnkleDeg) > 0.05'f32:
      result.rAnkleDeg = -(result.rHipDeg + result.rKneeDeg)

  let kin = computeMechKinematics(result)
  let minSoleY = min(kin.legL.soleMinY, kin.legR.soleMinY)
  let targetY = floorY + airClearanceM
  result.rootPos[1] += (targetY - minSoleY)

# ---------------------------------------------------------------------------
# 4. 5.0-Second Alpine Helipad Deployment Choreography (`mechLandingPoseAt`)
# ---------------------------------------------------------------------------

proc mechLandingPoseAt*(tSec: float32): tuple[
    pose: MechPose,
    solePosL, solePosR: Vec3,
    touchdownImpact: float32,
    dustPhase: float32,
    sparkPhase: float32
  ] =
  ## Physical 5.0-second Alpine Helipad Deployment performance:
  ## - 0.00..1.35 s: Controlled thruster descent from y = +4.8 m, braking retro-burn.
  ## - 1.35..1.95 s: Heavy touchdown at t = 1.35 s, 0.62 m deep hydraulic knee compression
  ##                 with damped spring rebound, arms flared wide, concrete dust & sparks.
  ## - 1.95..3.50 s: Hydraulic rise to towering ~4.2 m hero stance, weight shift onto left
  ##                 boot, secondary deployment (`deployPhase` 0 -> 1: dorsal fins, cheek
  ##                 guards, visor shutters, radiator louvres, twin searchlights).
  ## - 3.50..5.00 s: Hero scan & lock (head turns toward pit-crew marshall, subtle settle).
  let t = clamp(tSec, 0'f32, 5.0'f32)
  var p = MechPose(
    rootPos: vec3(0'f32, StandingHipHeightM, 0'f32),
    lLegOutDeg: 7.5'f32,
    rLegOutDeg: 7.5'f32,
  )

  var airClearance = 0'f32
  var footFwdL = 0.06'f32
  var footFwdR = -0.02'f32
  var impact = 0'f32
  var dust = 0'f32
  var sparks = 0'f32

  if t < 1.35'f32:
    # Phase 1: Controlled retro-thruster descent from +4.8 m to touchdown at 1.35 s
    let u = t / 1.35'f32
    # Accelerating drop early, heavy retro-brake late, arriving with crisp touchdown velocity
    let rem = 1'f32 - u
    airClearance = 4.80'f32 * pow(rem, 1.65'f32)
    let brace = smooth01(0.75'f32, 1.35'f32, t)

    p.rootPitchDeg = mixf(7.5'f32, 13.5'f32, brace)
    p.rootYawDeg = mixf(-3.0'f32, -5.0'f32, u)
    p.rootRollDeg = 1.2'f32 * sin(t * 2.8'f32) * (1'f32 - 0.5'f32 * brace)
    p.hipSagM = mixf(0.02'f32, 0.08'f32, brace)
    p.pelvisShiftX = 0'f32

    # Legs extended forward-downward bracing for concrete contact
    p.lLegOutDeg = mixf(6.0'f32, 9.5'f32, brace)
    p.rLegOutDeg = mixf(6.0'f32, 9.5'f32, brace)
    p.lHipDeg = mixf(22'f32, 28'f32, brace)
    p.lKneeDeg = mixf(-34'f32, -46'f32, brace)
    p.lAnkleDeg = mixf(4'f32, 18'f32, brace) # toes angled slightly down mid-air, leveling at touchdown
    p.rHipDeg = mixf(18'f32, 25'f32, brace)
    p.rKneeDeg = mixf(-30'f32, -42'f32, brace)
    p.rAnkleDeg = mixf(4'f32, 17'f32, brace)

    # Arms held out for gyro stabilization
    p.lShoulderOutDeg = mixf(32'f32, 42'f32, brace)
    p.rShoulderOutDeg = mixf(32'f32, 42'f32, brace)
    p.lShoulderPitchDeg = mixf(16'f32, 24'f32, brace)
    p.rShoulderPitchDeg = mixf(14'f32, 22'f32, brace)
    p.lElbowDeg = mixf(34'f32, 44'f32, brace)
    p.rElbowDeg = mixf(34'f32, 44'f32, brace)

    p.headYawDeg = mixf(0'f32, -4'f32, brace)
    p.headPitchDeg = mixf(14'f32, 18'f32, brace) # scanning landing zone below
    p.thrusterGlow = clamp01(0.84'f32 + 0.16'f32 * smooth01(0.65'f32, 1.25'f32, t))
    p.deployPhase = 0'f32
    p.searchlightPower = 0.40'f32
    # Rotor/thruster wash begins lifting faint dust in final 0.35 s before touchdown
    dust = 0.25'f32 * smooth01(1.00'f32, 1.35'f32, t)

  elif t < 1.95'f32:
    # Phase 2: Heavy Touchdown & 0.62 m Deep Compression + Damped Spring Rebound
    airClearance = 0'f32
    let dt = t - 1.35'f32 # 0.0 .. 0.60 s
    # Fast compression stroke peaking at dt = 0.20 s (t = 1.55 s) at 0.62 m, then damped spring rebound
    let compress =
      if dt < 0.20'f32:
        let s = dt / 0.20'f32
        # Quick heavy slam-in (1 - (1-s)^2.4)
        mixf(0.08'f32, 0.62'f32, 1'f32 - pow(1'f32 - s, 2.3'f32))
      else:
        let r = (dt - 0.20'f32) / 0.40'f32 # 0..1
        # Damped rebound from 0.62 m -> 0.50 m with subtle mechanical bounce
        0.50'f32 + 0.12'f32 * exp(-3.4'f32 * r) * cos(r * float32(PI) * 1.45'f32)

    p.hipSagM = compress
    let cNorm = clamp01((compress - 0.08'f32) / 0.54'f32)
    p.rootPitchDeg = mixf(13.5'f32, 23.0'f32, cNorm)
    p.rootYawDeg = -5.0'f32
    p.rootRollDeg = 1.5'f32 * sin(dt * 14.0'f32) * exp(-5.0'f32 * dt)
    p.pelvisShiftX = mixf(0'f32, 0.02'f32, smooth01(0.25'f32, 0.60'f32, dt))

    p.lLegOutDeg = mixf(9.5'f32, 13.5'f32, cNorm)
    p.rLegOutDeg = mixf(9.5'f32, 13.5'f32, cNorm)
    footFwdL = 0.08'f32
    footFwdR = -0.02'f32

    # Exact 2-link IK for both legs so BOTH boots plant flat on y = 0.0 throughout crouch!
    let spanM = StandingHipHeightM - p.hipSagM - AnkleHeightM
    let ikL = solveTwoLinkLegDeg(spanM, p.lLegOutDeg, footFwdL)
    let ikR = solveTwoLinkLegDeg(spanM, p.rLegOutDeg, footFwdR)
    p.lHipDeg = ikL.hip; p.lKneeDeg = ikL.knee; p.lAnkleDeg = ikL.ankle
    p.rHipDeg = ikR.hip; p.rKneeDeg = ikR.knee; p.rAnkleDeg = ikR.ankle

    # Arms flare wide & brace down absorbing impact inertia
    p.lShoulderOutDeg = mixf(42'f32, 54'f32, cNorm)
    p.rShoulderOutDeg = mixf(42'f32, 54'f32, cNorm)
    p.lShoulderPitchDeg = mixf(24'f32, 34'f32, cNorm)
    p.rShoulderPitchDeg = mixf(22'f32, 30'f32, cNorm)
    p.lElbowDeg = mixf(44'f32, 62'f32, cNorm)
    p.rElbowDeg = mixf(44'f32, 60'f32, cNorm)

    p.headYawDeg = -4'f32
    p.headPitchDeg = mixf(18'f32, 24'f32, cNorm)
    p.thrusterGlow = mixf(1.0'f32, 0.22'f32, smooth01(0.0'f32, 0.45'f32, dt))
    p.deployPhase = 0'f32
    p.searchlightPower = mixf(0.40'f32, 0.55'f32, smooth01(0.15'f32, 0.60'f32, dt))

    impact = exp(-5.5'f32 * dt)
    dust = clamp01(0.25'f32 + 0.75'f32 * smooth01(0.0'f32, 0.28'f32, dt))
    sparks = exp(-4.8'f32 * dt) * smooth01(0.0'f32, 0.03'f32, dt + 0.025'f32)

  elif t < 3.50'f32:
    # Phase 3: Hydraulic Power-Up Rise to ~4.2 m + Weight Shift + Secondary Deployment
    airClearance = 0'f32
    let u = smoother01(1.95'f32, 3.35'f32, t)
    # Slight hydraulic lock-in settle at the top of the rise
    let settle = 0.012'f32 * sin(clamp01((t - 3.10'f32) / 0.40'f32) * float32(PI))
    p.hipSagM = mixf(0.50'f32, 0.0'f32, u) + settle

    # Heroic CoM weight shift onto left boot (+X), proud chest lift & subtle counter-roll
    let shiftU = smoother01(2.15'f32, 3.40'f32, t)
    p.pelvisShiftX = mixf(0.02'f32, 0.11'f32, shiftU)
    p.rootPitchDeg = mixf(21.0'f32, -2.5'f32, u)
    p.rootYawDeg = mixf(-5.0'f32, -8.5'f32, shiftU)
    p.rootRollDeg = mixf(0.0'f32, -2.8'f32, shiftU)

    # Left leg becomes load-bearing pillar (narrower splay), right leg plants wide for stance
    p.lLegOutDeg = mixf(13.0'f32, 5.2'f32, shiftU)
    p.rLegOutDeg = mixf(13.0'f32, 11.8'f32, shiftU)
    footFwdL = mixf(0.08'f32, 0.10'f32, shiftU)
    footFwdR = mixf(-0.02'f32, -0.06'f32, shiftU)

    let spanM = StandingHipHeightM - p.hipSagM - AnkleHeightM
    let ikL = solveTwoLinkLegDeg(spanM, p.lLegOutDeg, footFwdL)
    let ikR = solveTwoLinkLegDeg(spanM, p.rLegOutDeg, footFwdR)
    p.lHipDeg = ikL.hip; p.lKneeDeg = ikL.knee; p.lAnkleDeg = ikL.ankle
    p.rHipDeg = ikR.hip; p.rKneeDeg = ikR.knee; p.rAnkleDeg = ikR.ankle

    # Arms pull cleanly from flared landing brace into powerful heroic ready stance
    p.lShoulderOutDeg = mixf(52'f32, 15'f32, u)
    p.rShoulderOutDeg = mixf(52'f32, 17'f32, u)
    p.lShoulderPitchDeg = mixf(32'f32, 12'f32, u)
    p.rShoulderPitchDeg = mixf(28'f32, 8'f32, u)
    p.lElbowDeg = mixf(58'f32, 34'f32, u)
    p.rElbowDeg = mixf(56'f32, 28'f32, u)

    p.headYawDeg = mixf(-4'f32, 4'f32, u)
    p.headPitchDeg = mixf(22'f32, 4'f32, u)
    p.thrusterGlow = mixf(0.22'f32, 0.08'f32, smooth01(1.95'f32, 2.85'f32, t))
    # Crisp secondary hardware deployment: cheek guards, dorsal fins, visor shutters, searchlights
    p.deployPhase = smoother01(2.20'f32, 3.35'f32, t)
    p.searchlightPower = mixf(0.55'f32, 1.0'f32, smooth01(2.35'f32, 3.20'f32, t))

    dust = mixf(1.0'f32, 0.12'f32, smooth01(1.95'f32, 3.50'f32, t))
    sparks = 0'f32
    impact = 0'f32

  else:
    # Phase 4: Hero Scan & Lock (3.50..5.00 s) — head turns smoothly toward pit-crew marshall
    airClearance = 0'f32
    let scanU = smoother01(3.55'f32, 4.45'f32, t)
    let breath = 0.009'f32 * sin((t - 3.50'f32) * 2.4'f32)
    p.hipSagM = max(0'f32, 0.008'f32 + breath)
    p.pelvisShiftX = 0.11'f32 + 0.006'f32 * sin((t - 3.50'f32) * 1.6'f32)
    p.rootPitchDeg = -2.5'f32 + 0.6'f32 * sin((t - 3.50'f32) * 2.4'f32)
    p.rootYawDeg = mixf(-8.5'f32, -6.0'f32, scanU)
    p.rootRollDeg = -2.8'f32

    p.lLegOutDeg = 5.2'f32
    p.rLegOutDeg = 11.8'f32
    footFwdL = 0.10'f32
    footFwdR = -0.06'f32

    let spanM = StandingHipHeightM - p.hipSagM - AnkleHeightM
    let ikL = solveTwoLinkLegDeg(spanM, p.lLegOutDeg, footFwdL)
    let ikR = solveTwoLinkLegDeg(spanM, p.rLegOutDeg, footFwdR)
    p.lHipDeg = ikL.hip; p.lKneeDeg = ikL.knee; p.lAnkleDeg = ikL.ankle
    p.rHipDeg = ikR.hip; p.rKneeDeg = ikR.knee; p.rAnkleDeg = ikR.ankle

    p.lShoulderOutDeg = 15'f32 + 1.2'f32 * sin((t - 3.50'f32) * 2.4'f32)
    p.rShoulderOutDeg = 17'f32 + 1.2'f32 * sin((t - 3.50'f32) * 2.4'f32)
    p.lShoulderPitchDeg = mixf(12'f32, 15'f32, scanU)
    p.rShoulderPitchDeg = mixf(8'f32, 6'f32, scanU)
    p.lElbowDeg = mixf(34'f32, 38'f32, scanU)
    p.rElbowDeg = mixf(28'f32, 26'f32, scanU)

    # Head turns cleanly toward pit-crew marshall on the pad edge
    p.headYawDeg = mixf(4'f32, 26'f32, scanU)
    p.headPitchDeg = mixf(4'f32, 11'f32, scanU)
    p.thrusterGlow = 0.08'f32
    p.deployPhase = 1.0'f32
    p.searchlightPower = 1.0'f32
    dust = mixf(0.12'f32, 0.0'f32, smooth01(3.50'f32, 4.60'f32, t))
    sparks = 0'f32
    impact = 0'f32

  let solved = solveGroundedMechPose(p, floorY = 0.0'f32, airClearanceM = airClearance)
  let kin = computeMechKinematics(solved)
  (
    pose: solved,
    solePosL: kin.legL.soleCenter,
    solePosR: kin.legR.soleCenter,
    touchdownImpact: impact,
    dustPhase: dust,
    sparkPhase: sparks,
  )

# ---------------------------------------------------------------------------
# 5. Calibrated Linear-RGB Alpine Search-and-Rescue Palette
# ---------------------------------------------------------------------------

type
  MechMaterials = object
    orangeShell: Finish      # Composite shells (metre-space SurfaceNetwork / trimmedOpeningPatch)
    orangeCasework: Finish   # Normalized casework armor (with coachPaint lacquer micro-wear)
    slateCharcoal: Finish    # Matte Alpine Slate-Charcoal secondary armor
    offWhite: Finish         # Off-White Rescue Accents & clipped chevrons
    offWhiteCasework: Finish
    titaniumCore: Finish     # Dark structural titanium skeleton
    steel: Finish            # Machined steel beams & barrels
    aluminum: Finish         # Brushed aluminum trim & bezels
    chrome: Finish           # Hydraulic piston rods
    iron: Finish             # Heavy cast iron joints & crampons
    brass: Finish            # Aged brass hydraulic glands & fittings
    rubber: Finish           # Vulcanized sole pads & visor gasket
    visorGlass: Finish       # Armored tinted cockpit & head visor (`tintedGlass(0.62)`)
    lensGlass: Finish        # Twin searchlight optical cover glass (`opticalLensGlass(0.36)`)
    searchlightLed: Finish   # High-intensity warm-white rescue LED
    thrusterCore: Finish     # Vectored turbine exhaust core glow
    thrusterPlume: Finish    # Hot retro-burn exhaust flame cone during descent
    opticCyan: Finish        # Head tactical optical scanner bar
    opticAmber: Finish       # Rangefinder / cockpit HUD amber accent
    cockpitHud: Finish       # Subtle recessed interior cockpit instrument glow

proc buildMechMaterials(pose: MechPose): MechMaterials =
  let glowT = clamp01(pose.thrusterGlow)
  let lightP = clamp01(pose.searchlightPower)
  let dep = clamp01(pose.deployPhase)

  let orangeBase = enamelHex("#B83214", roughness = 0.24'f32, coat = 0.92'f32, coatRoughness = 0.04'f32)
  let offWhiteBase = enamelHex("#C4BFB4", roughness = 0.34'f32, coat = 0.55'f32)

  MechMaterials(
    orangeShell: orangeBase,
    orangeCasework: orangeBase.coachPaint,
    slateCharcoal: enamelHex("#2A3038", roughness = 0.42'f32, metallic = 0.15'f32),
    offWhite: offWhiteBase,
    offWhiteCasework: offWhiteBase.coachPaint,
    titaniumCore: enamelHex("#1F242B", roughness = 0.34'f32, metallic = 0.78'f32),
    steel: machinedSteel(),
    aluminum: brushedAluminum(),
    chrome: chromeTrim(),
    iron: castIron(),
    brass: agedBrass(),
    rubber: rubberTire(),
    visorGlass: tintedGlass(0.62'f32),
    lensGlass: opticalLensGlass(0.36'f32),
    searchlightLed: enamelHex("#FFF5DF", roughness = 0.14'f32,
                              glow = vec3(15.0'f32, 13.0'f32, 10.2'f32) * lightP + vec3(0.4'f32, 0.36'f32, 0.28'f32)),
    thrusterCore: enamelHex("#FF7E2B", roughness = 0.24'f32,
                            glow = vec3(18.0'f32, 7.2'f32, 1.9'f32) * glowT + vec3(0.45'f32, 0.16'f32, 0.04'f32)),
    thrusterPlume: enamelHex("#FFAA4C", roughness = 0.18'f32,
                             glow = vec3(16.0'f32, 8.8'f32, 3.6'f32) * glowT).coated(opacity = clamp(0.18'f32 + 0.54'f32 * glowT, 0.12'f32, 0.72'f32)),
    opticCyan: enamelHex("#3BE0FF", roughness = 0.14'f32,
                         glow = vec3(0.65'f32, 3.8'f32, 5.4'f32) * (0.45'f32 + 0.55'f32 * dep)),
    opticAmber: enamelHex("#FFAE28", roughness = 0.16'f32,
                          glow = vec3(4.8'f32, 2.3'f32, 0.35'f32) * (0.55'f32 + 0.45'f32 * dep)),
    cockpitHud: enamelHex("#2CE2C8", roughness = 0.20'f32,
                          glow = vec3(0.25'f32, 1.45'f32, 1.35'f32) * (0.45'f32 + 0.55'f32 * dep)),
  )

# ---------------------------------------------------------------------------
# 6. Cached Single-Contract Composite Shells & Foundry Meshes
# ---------------------------------------------------------------------------

type
  MechAssetCache = object
    ready: bool
    cockpitAperture: ApertureResult
    chestNet: SurfaceNetwork
    nozzleOuter: Mesh
    nozzleInner: Mesh
    nozzlePlume: Mesh
    stabilizerFin: Mesh
    whipAntenna: Mesh
    cramponTooth: Mesh
    toeArmor: Mesh

var gMechAssets: MechAssetCache

proc cockpitCanopySurface(u, v: float32): Vec3 =
  ## One continuous compound-curved analytic surface for VALKYRIE-04's forward
  ## composite rescue cockpit cowling & recessed armored visor (`u, v in [0, 1]`).
  let sx = (u - 0.5'f32) * 2'f32 # -1..+1 across chest width
  let halfW = 0.44'f32 - 0.05'f32 * v + 0.045'f32 * sin(v * float32(PI))
  let x = sx * halfW
  let y = -0.34'f32 + 0.78'f32 * v - 0.042'f32 * sx * sx * (0.45'f32 + 0.55'f32 * v)
  let prow = 0.195'f32 * sin(v * float32(PI) * 0.86'f32)
  let wrapBack = -0.145'f32 * sx * sx - 0.115'f32 * v * v
  let z = 0.42'f32 + prow + wrapBack
  vec3(x, y, z)

proc outerSquareLoop(t: float32): tuple[u, v: float32] =
  let s = (t - floor(t)) * 4'f32
  if s < 1'f32: (s, 0'f32)
  elif s < 2'f32: (1'f32, s - 1'f32)
  elif s < 3'f32: (1'f32 - (s - 2'f32), 1'f32)
  else: (0'f32, 1'f32 - (s - 3'f32))

proc visorApertureLoop(t: float32): tuple[u, v: float32] =
  ## Armored trapezoidal super-ellipse visor aperture aligned phase-for-phase with
  ## `outerSquareLoop` (`t=0 -> bottom-left (-135 deg)`) for zero UV skew.
  let ang = (t - 0.375'f32) * Turn
  let cu = cos(ang)
  let sv = sin(ang)
  let su = copySign(pow(abs(cu), 0.56'f32), cu)
  let tv = copySign(pow(abs(sv), 0.56'f32), sv)
  let halfU = 0.285'f32 + 0.045'f32 * tv # broader armored brow on top, sleeker chin below
  let halfV = 0.225'f32
  (0.50'f32 + halfU * su, 0.58'f32 + halfV * tv)

proc buildChestSurfaceNetwork(): SurfaceNetwork =
  ## Single-contract multi-panel curved chest cowling network:
  ## - `collarDeck` (mirrored across X=0) forms the curved upper chest collar/hood
  ##   behind the cockpit brow.
  ## - `pectoralR` (+X) and `pectoralL` (-X) form the compound-curved pectoral cheek
  ##   fairings sharing exact 4 mm shutline seams with `collarDeck`, each carrying:
  ##   * `searchlightR` / `searchlightL` topological recesses for twin LED searchlights
  ##   * `intakeR` / `intakeL` topological recesses for side cooling louver banks!
  ##
  ## Note on Coons normal orientation: `cross(dU, dV)` points outward.
  ## For `collarDeck`: U runs midline (0) -> outer shoulder (+X), V runs front (+Z) -> back (-Z),
  ## so `cross(+X, -Z) = +Y` (outward UP!).
  ## For `pectoralR` (+X flank): U runs front (+Z) -> rear (-Z), V runs bottom (-Y) -> top (+Y),
  ## so `cross(-Z, +Y) = +X` (outward RIGHT/LEFT +X!).
  ## For `pectoralL` (-X flank): U runs rear (-Z) -> front (+Z), V runs bottom (-Y) -> top (+Y),
  ## so `cross(+Z, +Y) = -X` (outward -X!).
  surfaceNetwork("valkyrie_chest"):
    # Upper collar deck curves (right/left +X half, mirrored across X=0)
    curve collarMid, bezier(
      (0.00, 0.445,  0.345),
      (0.00, 0.468,  0.140),
      (0.00, 0.462, -0.100),
      (0.00, 0.432, -0.340)
    )
    # Shared seam curve between collarDeck outer edge and pectoralR upper edge!
    curve shoulderSeamR, bezier(
      (0.415, 0.402,  0.295),
      (0.565, 0.422,  0.115),
      (0.595, 0.416, -0.110),
      (0.540, 0.390, -0.340)
    )
    curve collarFrontR, bezier(
      (0.000, 0.445, 0.345),
      (0.155, 0.442, 0.340),
      (0.305, 0.428, 0.324),
      (0.415, 0.402, 0.295)
    )
    curve collarRearR, bezier(
      (0.000, 0.432, -0.340),
      (0.190, 0.430, -0.342),
      (0.380, 0.416, -0.342),
      (0.540, 0.390, -0.340)
    )

    # Pectoral cheek fairing (+X side) lower/front/rear curves
    curve pectoralBotR, bezier(
      (0.445, -0.315,  0.295),
      (0.585, -0.295,  0.115),
      (0.575, -0.265, -0.110),
      (0.495, -0.240, -0.340)
    )
    curve pectoralFrontR, bezier(
      (0.445, -0.315, 0.295),
      (0.482, -0.080, 0.365),
      (0.472,  0.175, 0.352),
      (0.415,  0.402, 0.295)
    )
    curve pectoralRearR, bezier(
      (0.495, -0.240, -0.340),
      (0.565, -0.020, -0.355),
      (0.575,  0.200, -0.352),
      (0.540,  0.390, -0.340)
    )

    # Mirrored -X pectoral curves (reversing U direction so cross(dU, dV) points outward -X!)
    curve shoulderSeamL, reverse(mirrorX(shoulderSeamR))
    curve pectoralBotL, reverse(mirrorX(pectoralBotR))
    curve pectoralFrontL, mirrorX(pectoralFrontR)
    curve pectoralRearL, mirrorX(pectoralRearR)

    panel collarDeck:
      bounds collarMid, shoulderSeamR, collarFrontR, collarRearR
      grid 6, 6
      gap 0.004
      flange 0.016
      subdiv 2
      mirrorX true

    panel pectoralR:
      bounds pectoralFrontR, pectoralRearR, pectoralBotR, shoulderSeamR
      grid 8, 8
      gap 0.004
      flange 0.016
      subdiv 2

    panel pectoralL:
      bounds pectoralRearL, pectoralFrontL, pectoralBotL, shoulderSeamL
      grid 8, 8
      gap 0.004
      flange 0.016
      subdiv 2

    # Twin recessed searchlight housings (forward-upper zone on each pectoral cheek, angled 45 deg forward)
    recess searchlightR:
      on pectoralR
      uv 0.06..0.38, 0.56..0.86
      depth 0.056
      rimCrease 4.5
      floorCrease 3.5

    recess searchlightL:
      on pectoralL
      uv 0.62..0.94, 0.56..0.86
      depth 0.056
      rimCrease 4.5
      floorCrease 3.5

    # Twin recessed cooling air-intake louver pockets (lower-rear zone on each flank)
    recess intakeR:
      on pectoralR
      uv 0.34..0.82, 0.14..0.42
      depth 0.042
      rimCrease 4.0
      floorCrease 3.0

    recess intakeL:
      on pectoralL
      uv 0.18..0.66, 0.14..0.42
      depth 0.042
      rimCrease 4.0
      floorCrease 3.0

proc buildBellNozzleMesh(outer: bool): Mesh =
  ## Machined convergent-divergent vectored alpine rescue thruster bell nozzle (`revolve`).
  ## Local Y runs from throat (y = +0.26) down to flared exit lip (y = -0.32).
  if outer:
    revolve(@[
      (0.001'f32,  0.26'f32),
      (0.165'f32,  0.26'f32),
      (0.185'f32,  0.20'f32),
      (0.145'f32,  0.09'f32),
      (0.158'f32,  0.00'f32),
      (0.205'f32, -0.14'f32),
      (0.242'f32, -0.28'f32),
      (0.236'f32, -0.32'f32),
      (0.214'f32, -0.32'f32),
      (0.180'f32, -0.14'f32),
      (0.122'f32,  0.04'f32),
      (0.001'f32,  0.04'f32),
    ], sides = 32)
  else:
    # Recessed glowing turbine core cone inside the nozzle throat
    revolve(@[
      (0.001'f32,  0.06'f32),
      (0.118'f32,  0.04'f32),
      (0.148'f32, -0.07'f32),
      (0.105'f32, -0.16'f32),
      (0.001'f32, -0.19'f32),
    ], sides = 24)

proc buildThrusterPlumeMesh(): Mesh =
  ## Aerodynamic Mach-diamond retro-burn exhaust flame cone extending below bell nozzle exit.
  revolve(@[
    (0.001'f32,  0.00'f32),
    (0.165'f32, -0.02'f32),
    (0.185'f32, -0.22'f32),
    (0.125'f32, -0.58'f32),
    (0.055'f32, -0.92'f32),
    (0.001'f32, -1.08'f32),
  ], sides = 20)

proc buildStabilizerFinMesh(): Mesh =
  ## Swept aerodynamic composite dorsal stabilizer wing-fin (`facetedPlate`).
  facetedPlate(@[
    [0.00'f32, -0.18'f32],
    [0.14'f32, -0.24'f32],
    [0.64'f32,  0.34'f32],
    [0.54'f32,  0.46'f32],
    [0.04'f32,  0.22'f32],
  ], metres(0.044'f32), inset = 0.14'f32, land = 0.22'f32, crown = 0.16'f32)

proc buildWhipAntennaMesh(): Mesh =
  ## Tapered flexible comms whip antenna sweeping gracefully backward-upward.
  let path: Curve = proc(t: float32): Point[Local] =
    localPoint(0'f32, 0.38'f32 * t, -0.10'f32 * t * t)
  sweep(path, proc(t: float32): float32 = mixf(0.009'f32, 0.0035'f32, t), steps = 16, sides = 10)

proc buildCramponToothMesh(): Mesh =
  ## Chamfered heavy alpine boot crampon armor plate.
  facetedPlate(@[
    [-0.08'f32, -0.05'f32],
    [ 0.08'f32, -0.05'f32],
    [ 0.06'f32,  0.07'f32],
    [-0.06'f32,  0.07'f32],
  ], metres(0.04'f32), inset = 0.18'f32, land = 0.25'f32, crown = 0.12'f32)

proc ensureMechAssets() =
  if gMechAssets.ready:
    return
  gMechAssets.cockpitAperture = trimmedOpeningPatch(
    surface = cockpitCanopySurface,
    outerBound = outerSquareLoop,
    apertureBound = visorApertureLoop,
    depthM = 0.095'f32,
    domeM = 0.015'f32,
    gasketRadiusM = 0.0095'f32,
    segsU = 12,
    segsV = 8,
    flipNormal = false,
  )
  gMechAssets.chestNet = buildChestSurfaceNetwork()
  gMechAssets.nozzleOuter = buildBellNozzleMesh(outer = true)
  gMechAssets.nozzleInner = buildBellNozzleMesh(outer = false)
  gMechAssets.nozzlePlume = buildThrusterPlumeMesh()
  gMechAssets.stabilizerFin = buildStabilizerFinMesh()
  gMechAssets.whipAntenna = buildWhipAntennaMesh()
  gMechAssets.cramponTooth = buildCramponToothMesh()
  gMechAssets.toeArmor = pressedShell(pressProfile(0.84'f32, 0.56'f32, 0.62'f32, 0.18'f32, 0.14'f32))
  gMechAssets.ready = true

proc chestNetwork*(): SurfaceNetwork =
  ## Access the cached chest `SurfaceNetwork` for external seam verification (`auditNetworkSeams`).
  ensureMechAssets()
  gMechAssets.chestNet

# ---------------------------------------------------------------------------
# 7. Sub-Assembly Builders (Zero Boxy Toy Limbs, Clean Sub-Assembly Prefixes)
# ---------------------------------------------------------------------------

proc emitRescueChevrons(art: var Sculpture, mount: Mount, name: string,
                        facePose: Pose, halfW, halfH: float32,
                        stripeFinish: Finish, stripeCount = 3, angleDeg = 32'f32) =
  ## Emit crisp Sutherland-Hodgman clipped diagonal rescue hazard stripes via `emitClippedDecal`.
  let rectMin = [-halfW, -halfH]
  let rectMax = [ halfW,  halfH]
  let spacing = (halfW * 2.0'f32) / float32(max(1, stripeCount))
  let stripeHalfW = spacing * 0.20'f32
  let stripeHalfL = hypot(halfW, halfH) * 1.35'f32
  for i in 0 ..< stripeCount:
    let cu = -halfW + spacing * (float32(i) + 0.5'f32)
    let poly = angledStripePoly(cu, 0'f32, stripeHalfL, stripeHalfW, angleDeg)
    discard art.emitClippedDecal(
      mount, name & "_" & $i, facePose, rectMin, rectMax, poly,
      stripeFinish, thickness = 0.003'f32, normalOffset = 0.002'f32)

proc emitTorsoAndPelvis(art: var Sculpture, kin: MechKinematics, pose: MechPose, m: MechMaterials) =
  ## `mech.torso.*`: Curved composite cockpit canopy (`trimmedOpeningPatch`),
  ## `surfaceNetwork` collar & pectoral fairings with recessed twin searchlights & intakes,
  ## dark titanium internal core, central rescue winch drum (`layeredStack`), twin waist
  ## `hydraulicRam`s, flexible cable runs (`emitPipingRun`), and sculpted pelvis assembly.
  let torsoRoot = root().child("mech.torso", identityPose())
  let chestM = torsoRoot.child("chest", kin.chestPose)
  let waistM = torsoRoot.child("waist", kin.waistPose)
  let pelvisM = torsoRoot.child("pelvis", kin.pelvisPose)

  # --- 1. Single-Contract Composite Cockpit Canopy (`trimmedOpeningPatch`) ---
  let ap = gMechAssets.cockpitAperture
  let canopyM = chestM.child("canopy", identityPose())
  for q in 0 ..< ap.skinMeshes.len:
    art.put(canopyM, "skin_" & $q, ap.skinMeshes[q], m.orangeShell)
  for q in 0 ..< ap.returnWalls.len:
    art.put(canopyM, "bezel_" & $q, ap.returnWalls[q], m.slateCharcoal)
  art.put(canopyM, "bulkhead", ap.backingMesh, m.titaniumCore)
  art.put(canopyM, "gasket", ap.gasketMesh, m.rubber)
  art.put(canopyM, "visor_glass", ap.coverLensMesh, m.visorGlass)

  # Recessed interior cockpit telemetry console mounted directly onto `ap.interiorFrame`!
  # In `interiorFrame`: local +Y is outward normal toward the visor glass (+0.095 m away).
  let innerM = canopyM.child("cockpit_interior", ap.interiorFrame)
  art.emitCasework(innerM, "console_pod", ckCowl,
                   moveBy(0'f32, 0.018'f32, 0.02'f32), vec3(0.32'f32, 0.028'f32, 0.14'f32), m.slateCharcoal)
  art.put(innerM, "hud_eye_main", assemblyPlate(bevel = 0.08'f32), m.cockpitHud,
          moveBy(0'f32, 0.026'f32, -0.02'f32) * stretch(0.24'f32, 0.010'f32, 0.085'f32))
  for s in [-1'f32, 1'f32]:
    art.put(innerM, "hud_eye_side_" & (if s > 0: "L" else: "R"), assemblyPlate(bevel = 0.08'f32), m.opticAmber,
            moveBy(s * 0.155'f32, 0.024'f32, 0.01'f32) * stretch(0.055'f32, 0.010'f32, 0.075'f32))
    art.emitBeam(innerM, "rollbar_" & (if s > 0: "L" else: "R"),
                 vec3(s * 0.18'f32, 0.008'f32, -0.10'f32),
                 vec3(s * 0.16'f32, 0.044'f32,  0.10'f32),
                 width = 0.018'f32, height = 0.018'f32, finish = m.aluminum)

  # Animated armored visor brow shutter (retracts cleanly upward as `deployPhase` 0 -> 1)
  let dep = clamp01(pose.deployPhase)
  let browSwing = mixf(0'f32, -46'f32, dep)
  let browHinge = chestM.child("visor_shutter", moveBy(0'f32, 0.335'f32, 0.515'f32) * rx(browSwing))
  art.emitCasework(browHinge, "shutter_blade", ckCowl,
                   moveBy(0'f32, -0.048'f32, 0.036'f32) * rx(18'f32),
                   vec3(0.46'f32, 0.082'f32, 0.068'f32), m.slateCharcoal)
  art.emitCasework(browHinge, "shutter_trim", ckPlate,
                   moveBy(0'f32, -0.048'f32, 0.072'f32) * rx(18'f32),
                   vec3(0.36'f32, 0.032'f32, 0.016'f32), m.offWhiteCasework)

  # --- 2. Multi-Panel Curved Chest Cowling (`surfaceNetwork`) + Recessed Searchlights & Intakes ---
  let net = gMechAssets.chestNet
  let panelFinishes = {
    "collarDeck": m.orangeShell,
    "pectoralR": m.orangeShell,
    "pectoralL": m.orangeShell,
  }.toTable
  art.emitNetwork(chestM, net, defaultFinish = m.orangeShell, panelFinishes = panelFinishes)

  # Twin Recessed LED Searchlights mounted strictly via `inOpening` (ZERO floating pods!)
  for sideIdx, recName in ["searchlightR", "searchlightL"]:
    let tag = if sideIdx == 0: "R" else: "L"
    let slPose = inOpening(net, recName, offset = 0.004'f32)
    # In `inOpening` frame, local +Y is outward normal! Rotate -90 deg around X so +Z aligns with +Y for emitDial
    let dialPose = slPose * rx(-90'f32)
    let lampM = chestM.child("searchlight_" & tag, dialPose)
    art.emitDial(lampM, "housing", moveBy(0'f32, 0'f32, 0.016'f32), 0.076'f32, 0.028'f32, m.slateCharcoal)
    art.emitDial(lampM, "reflector", moveBy(0'f32, 0'f32, 0.028'f32), 0.066'f32, 0.016'f32, m.aluminum)
    art.emitDial(lampM, "led_bulb_core", moveBy(0'f32, 0'f32, 0.036'f32), 0.048'f32, 0.010'f32, m.searchlightLed)
    art.emitDial(lampM, "cover_lens", moveBy(0'f32, 0'f32, 0.048'f32), 0.068'f32, 0.009'f32, m.lensGlass)
    art.put(lampM, "bezel_ring", torus(0.072'f32, 0.0085'f32, sides = 28, slices = 10), m.chrome,
            moveBy(0'f32, 0'f32, 0.048'f32) * rx(90'f32))

  # Recessed Air-Intake Louver Banks mounted strictly via `inOpening`!
  for sideIdx, recName in ["intakeR", "intakeL"]:
    let tag = if sideIdx == 0: "R" else: "L"
    let inPose = inOpening(net, recName, offset = 0.008'f32) * rx(-90'f32)
    art.emitLouvreBank(chestM, "intake_louvres_" & tag, inPose,
                       width = 0.24'f32, height = 0.14'f32, slatCount = 5,
                       slatAngleDeg = 28'f32, depth = 0.024'f32, finish = m.titaniumCore)

  # Flush surface-mounted rescue hoist tie-down brackets via `onSurface`
  for sIdx, mirror in [false, true]:
    let tag = if mirror: "L" else: "R"
    let collarMount = onSurface(net, "collarDeck", 0.62'f32, 0.34'f32, offset = 0.008'f32, mirrorSide = mirror)
    let lugM = chestM.child("hoist_lug_" & tag, collarMount)
    art.emitDial(lugM, "base", rx(-90'f32), 0.042'f32, 0.014'f32, m.steel)
    art.put(lugM, "shackle", torus(0.034'f32, 0.009'f32, sides = 20, slices = 8), m.brass,
            moveBy(0'f32, 0.022'f32, 0'f32))

  # --- 3. Internal Armored Ribcage, Lower Chest Chin Plate & Clipped Rescue Chevrons ---
  art.emitCasework(chestM, "inner_bulkhead", ckFairing,
                   moveBy(0'f32, 0.02'f32, -0.04'f32), vec3(0.92'f32, 0.78'f32, 0.72'f32), m.titaniumCore)
  art.emitCasework(chestM, "lower_prow_chin", ckShield,
                   moveBy(0'f32, -0.36'f32, 0.34'f32) * rx(16'f32),
                   vec3(0.76'f32, 0.22'f32, 0.28'f32), m.slateCharcoal)

  # Rescue stripe accent badges on upper chest collar (clipped via `clippedDecalMesh`!)
  for s in [-1'f32, 1'f32]:
    let tag = if s > 0: "L" else: "R"
    let stripePose = moveBy(s * 0.29'f32, 0.445'f32, 0.04'f32) * rx(-84'f32) * ry(s * -8'f32)
    art.emitCasework(chestM, "collar_badge_" & tag, ckPlate,
                     stripePose, vec3(0.24'f32, 0.34'f32, 0.024'f32), m.slateCharcoal)
    art.emitRescueChevrons(chestM, "collar_chev_" & tag,
                           stripePose * moveBy(0'f32, 0'f32, 0.012'f32),
                           halfW = 0.105'f32, halfH = 0.145'f32,
                           stripeFinish = m.offWhite, stripeCount = 3, angleDeg = s * 32'f32)

  # Shoulder rotary trunnion mounts protruding cleanly from torso flanks (ending at |x| <= 0.725 m,
  # leaving a crisp 15 mm rotary shadow clearance to mech.armL/R inner bearing collar!)
  for s in [-1'f32, 1'f32]:
    let tag = if s > 0: "L" else: "R"
    art.layeredStack(chestM, "shoulder_trunnion_" & tag,
                     moveBy(s * 0.58'f32, ShoulderY, ShoulderZ) * ry(s * 90'f32),
                     radius = 0.175'f32, height = 0.145'f32, boltCount = 8,
                     primaryFinish = m.slateCharcoal, metalFinish = m.steel, boltFinish = m.chrome)

  # --- 4. Central Rescue Winch / Reactor Core & Articulated Spine (`waistM`) ---
  art.emitCasework(waistM, "spine_core", ckCowl,
                   moveBy(0'f32, 0.22'f32, -0.02'f32), vec3(0.46'f32, 0.48'f32, 0.44'f32), m.titaniumCore)
  # Central heavy alpine rescue hoist/winch drum recessed on front abdomen
  art.layeredStack(waistM, "rescue_winch_drum",
                   moveBy(0'f32, 0.22'f32, 0.20'f32),
                   radius = 0.175'f32, height = 0.125'f32, boltCount = 10,
                   primaryFinish = m.orangeCasework, metalFinish = m.steel, boltFinish = m.brass)

  # Diagonal truss ribs bracing the waist core
  for s in [-1'f32, 1'f32]:
    let tag = if s > 0: "L" else: "R"
    art.emitBeam(waistM, "rib_strut_f_" & tag,
                 vec3(s * 0.18'f32, 0.02'f32,  0.14'f32),
                 vec3(s * 0.34'f32, 0.42'f32,  0.18'f32),
                 width = 0.055'f32, height = 0.048'f32, finish = m.steel)
    art.emitBeam(waistM, "rib_strut_r_" & tag,
                 vec3(s * 0.18'f32, 0.02'f32, -0.16'f32),
                 vec3(s * 0.32'f32, 0.42'f32, -0.18'f32),
                 width = 0.052'f32, height = 0.048'f32, finish = m.iron)

  # --- 5. Live Twin Waist Hydraulic Rams & Flexible Armored Cable Bundles ---
  # Connect exact moving world sockets on pelvis -> lower chest so rams articulate live with rootPitch/Roll!
  for s in [-1'f32, 1'f32]:
    let tag = if s > 0: "L" else: "R"
    let pelFrontW = toWorldVec(kin.pelvisPose, vec3(s * 0.24'f32, 0.14'f32, 0.16'f32))
    let chFrontW = toWorldVec(kin.chestPose, vec3(s * 0.32'f32, -0.34'f32, 0.18'f32))
    art.hydraulicRam(torsoRoot, "waist_ram_f_" & tag, pelFrontW, chFrontW,
                     boreRadius = 0.036'f32, rodRadius = 0.020'f32,
                     glandCount = 3, withSpring = false,
                     barrelFinish = m.steel, chromeFinish = m.chrome, glandFinish = m.brass)

    let pelRearW = toWorldVec(kin.pelvisPose, vec3(s * 0.22'f32, 0.14'f32, -0.18'f32))
    let chRearW = toWorldVec(kin.chestPose, vec3(s * 0.28'f32, -0.32'f32, -0.20'f32))
    art.hydraulicRam(torsoRoot, "waist_ram_r_" & tag, pelRearW, chRearW,
                     boreRadius = 0.034'f32, rodRadius = 0.019'f32,
                     glandCount = 2, withSpring = false,
                     barrelFinish = m.iron, chromeFinish = m.chrome, glandFinish = m.brass)

    # Flexible hydraulic/power cable bundle curving cleanly along waist flanks
    let c0 = toWorldVec(kin.chestPose, vec3(s * 0.38'f32, -0.26'f32, 0.04'f32))
    let c1 = toWorldVec(kin.waistPose, vec3(s * 0.42'f32,  0.26'f32, 0.06'f32))
    let c2 = toWorldVec(kin.waistPose, vec3(s * 0.38'f32,  0.08'f32, 0.02'f32))
    let c3 = toWorldVec(kin.pelvisPose, vec3(s * 0.26'f32, 0.12'f32, 0.00'f32))
    art.emitPipingRun(torsoRoot, "waist_cable_" & tag, [c0, c1, c2, c3], 0.019'f32, m.rubber)

  # --- 6. Sculpted Pelvis & Hip Axle Block (`pelvisM`, narrowed to |x| <= 0.30 m for leg clearance!) ---
  art.emitCasework(pelvisM, "pelvis_chassis", ckCowl,
                   moveBy(0'f32, 0.02'f32, -0.02'f32), vec3(0.54'f32, 0.34'f32, 0.50'f32), m.titaniumCore)
  art.emitCasework(pelvisM, "front_codpiece", ckShield,
                   moveBy(0'f32, -0.04'f32, 0.24'f32) * rx(12'f32),
                   vec3(0.42'f32, 0.36'f32, 0.24'f32), m.orangeCasework)
  art.emitCasework(pelvisM, "codpiece_trim", ckPlate,
                   moveBy(0'f32, 0.02'f32, 0.36'f32) * rx(12'f32),
                   vec3(0.24'f32, 0.16'f32, 0.022'f32), m.offWhiteCasework)
  art.emitCasework(pelvisM, "rear_tailblock", ckFairing,
                   moveBy(0'f32, 0.02'f32, -0.26'f32), vec3(0.48'f32, 0.30'f32, 0.22'f32), m.slateCharcoal)

  # Hip axle bar connecting both hip sockets (kept inside |x| <= 0.31 m; outer hubs belong to legs!)
  art.emitDial(pelvisM, "hip_axle", ry(90'f32), 0.115'f32, 0.58'f32, m.steel)
  # Side armored waist hip-skirts pivoted slightly upward above legs so they never clip flexing thighs
  for s in [-1'f32, 1'f32]:
    let tag = if s > 0: "L" else: "R"
    art.emitCasework(pelvisM, "hip_skirt_" & tag, ckShield,
                     moveBy(s * 0.31'f32, 0.17'f32, 0.06'f32) * rz(s * 24'f32),
                     vec3(0.10'f32, 0.20'f32, 0.36'f32), m.orangeCasework)

proc emitHeadTurret(art: var Sculpture, kin: MechKinematics, pose: MechPose, m: MechMaterials) =
  ## `mech.head.*`: Sculpted `ckCasque` helmet shell, animated articulated cheek guards
  ## (`deployPhase`), recessed cyan/amber optical sensor visor (`tintedGlass(0.62)`),
  ## `layeredStack` temple hubs, and dual swept comms whip antennas.
  let headM = root().child("mech.head", kin.headPose)
  let dep = clamp01(pose.deployPhase)

  # Armored neck stalk & hydraulic collar (sits strictly above torso collar deck: 0 crossings!)
  art.emitDial(headM, "neck_column", moveBy(0'f32, -0.015'f32, 0'f32) * rx(90'f32),
               0.105'f32, 0.095'f32, m.titaniumCore)
  art.put(headM, "neck_ring", torus(0.122'f32, 0.018'f32, sides = 24, slices = 8), m.steel,
          moveBy(0'f32, 0.01'f32, 0'f32))

  # Main sculpted helmet cranium (`ckCasque`) + off-white rescue crest ridge (`ckFairing`)
  art.emitCasework(headM, "casque_shell", ckCasque,
                   moveBy(0'f32, 0.22'f32, -0.02'f32), vec3(0.46'f32, 0.34'f32, 0.54'f32), m.orangeCasework)
  art.emitCasework(headM, "crest_fin", ckFairing,
                   moveBy(0'f32, 0.37'f32, -0.02'f32) * rx(-8'f32),
                   vec3(0.12'f32, 0.12'f32, 0.44'f32), m.offWhiteCasework)
  art.emitCasework(headM, "brow_cowl", ckCowl,
                   moveBy(0'f32, 0.26'f32, 0.20'f32) * rx(12'f32),
                   vec3(0.42'f32, 0.10'f32, 0.20'f32), m.slateCharcoal)
  art.emitCasework(headM, "chin_mandible", ckShield,
                   moveBy(0'f32, 0.07'f32, 0.19'f32) * rx(-14'f32),
                   vec3(0.28'f32, 0.12'f32, 0.20'f32), m.slateCharcoal)

  # Recessed optical sensor visor cavity + glowing cyan/amber optics + flush `tintedGlass(0.62)`
  art.emitCasework(headM, "visor_backing", ckPlate,
                   moveBy(0'f32, 0.175'f32, 0.215'f32), vec3(0.36'f32, 0.125'f32, 0.04'f32), m.titaniumCore)
  art.emitCasework(headM, "sensor_eye_cyan", ckPlate,
                   moveBy(0'f32, 0.178'f32, 0.242'f32), vec3(0.30'f32, 0.036'f32, 0.018'f32), m.opticCyan)
  art.emitDial(headM, "rangefinder_eye_amber",
               moveBy(0.09'f32, 0.178'f32, 0.248'f32), 0.024'f32, 0.016'f32, m.opticAmber)
  art.emitCasework(headM, "visor_glass", ckCowl,
                   moveBy(0'f32, 0.175'f32, 0.265'f32), vec3(0.37'f32, 0.115'f32, 0.048'f32), m.visorGlass)

  # Articulated armored cheek guards (swing smoothly outward & lock forward via `deployPhase`!)
  let cheekFlare = mixf(4'f32, 22'f32, dep)
  for s in [-1'f32, 1'f32]:
    let tag = if s > 0: "L" else: "R"
    let cheekPivot = headM.child("cheek_guard_" & tag,
                                 moveBy(s * 0.20'f32, 0.14'f32, 0.06'f32) * ry(s * cheekFlare))
    art.emitCasework(cheekPivot, "plate", ckShield,
                     moveBy(s * 0.03'f32, -0.02'f32, 0.11'f32) * ry(s * 18'f32),
                     vec3(0.085'f32, 0.18'f32, 0.24'f32), m.orangeCasework)
    art.emitCasework(cheekPivot, "accent", ckPlate,
                     moveBy(s * 0.065'f32, -0.02'f32, 0.14'f32) * ry(s * 18'f32),
                     vec3(0.022'f32, 0.12'f32, 0.12'f32), m.offWhiteCasework)

    # Temple rotary sensor hubs (`layeredStack`) + radar ear-fin + swept whip antenna
    art.layeredStack(headM, "temple_hub_" & tag,
                     moveBy(s * 0.215'f32, 0.20'f32, -0.02'f32) * ry(s * 90'f32),
                     radius = 0.072'f32, height = 0.046'f32, boltCount = 6,
                     primaryFinish = m.slateCharcoal, metalFinish = m.aluminum, boltFinish = m.brass)
    let antSpread = mixf(8'f32, 18'f32, dep)
    let antM = headM.child("comms_" & tag,
                           moveBy(s * 0.25'f32, 0.25'f32, -0.08'f32) * rz(s * -antSpread))
    art.emitCasework(antM, "ear_fin", ckPlate,
                     moveBy(0'f32, 0.06'f32, -0.02'f32), vec3(0.024'f32, 0.16'f32, 0.09'f32), m.aluminum)
    art.put(antM, "whip", gMechAssets.whipAntenna, m.steel, moveBy(0'f32, 0.10'f32, -0.03'f32))

proc emitDorsalThrusterPack(art: var Sculpture, kin: MechKinematics, pose: MechPose, m: MechMaterials) =
  ## `mech.pack.*`: Dorsal twin vectored alpine rescue thruster pods with machined `revolve`
  ## bell nozzles, glowing turbine cores, intake louvre banks, cooling ribs, coolant piping,
  ## and animated dorsal stabilizer fins & heat-radiator shutters (`deployPhase`).
  let packM = root().child("mech.pack", kin.packPose)
  let dep = clamp01(pose.deployPhase)
  let glowT = clamp01(pose.thrusterGlow)

  # Central armored dorsal spine pack housing (starts at pack-local z <= 0.02 => chest-local z <= -0.46)
  art.emitCasework(packM, "spine_housing", ckFairing,
                   moveBy(0'f32, 0.04'f32, -0.18'f32), vec3(0.68'f32, 0.82'f32, 0.36'f32), m.slateCharcoal)
  art.emitCasework(packM, "top_shroud", ckCowl,
                   moveBy(0'f32, 0.34'f32, -0.16'f32) * rx(-12'f32),
                   vec3(0.62'f32, 0.26'f32, 0.34'f32), m.orangeCasework)
  art.emitCasework(packM, "rear_cap", ckShield,
                   moveBy(0'f32, 0.02'f32, -0.37'f32), vec3(0.48'f32, 0.56'f32, 0.10'f32), m.offWhiteCasework)
  # Clipped orange-red rescue chevrons on the rear dorsal pack shield
  art.emitRescueChevrons(packM, "pack_chev",
                         moveBy(0'f32, 0.06'f32, -0.422'f32) * ry(180'f32),
                         halfW = 0.18'f32, halfH = 0.20'f32,
                         stripeFinish = m.orangeShell, stripeCount = 3, angleDeg = 28'f32)

  # Dorsal cooling ribs & animated heat-radiator shutter louvres (`deployPhase`)
  art.emitRibArray(packM, "spine_ribs",
                   moveBy(0'f32, -0.26'f32, -0.37'f32) * ry(180'f32),
                   span = 0.42'f32, height = 0.22'f32, ribCount = 7,
                   thickness = 0.018'f32, depth = 0.045'f32, finish = m.steel)
  let slatOpenDeg = mixf(12'f32, 48'f32, dep)
  art.emitLouvreBank(packM, "radiator_shutters",
                     moveBy(0'f32, 0.32'f32, -0.34'f32) * ry(180'f32) * rx(-14'f32),
                     width = 0.46'f32, height = 0.22'f32, slatCount = 6,
                     slatAngleDeg = slatOpenDeg, depth = 0.036'f32, finish = m.aluminum)

  # Twin vectored thruster pods (left & right)
  let vectorPitchDeg = mixf(8'f32, 22'f32, glowT) # nozzles vector steeper backward/downward under thrust
  # Dorsal stabilizer fins: stowed nearly vertical (+48 deg) when deploy=0, fanning dramatically
  # outward-upward (+8 deg -> ~36 deg wing dihedral) like Valkyrie wings when deploy=1!
  let finLiftDeg = mixf(48'f32, 8'f32, dep)
  for s in [-1'f32, 1'f32]:
    let tag = if s > 0: "L" else: "R"
    let podM = packM.child("thruster_" & tag,
                           moveBy(s * 0.44'f32, 0.14'f32, -0.22'f32) *
                           rz(s * -10'f32) * rx(vectorPitchDeg))
    # Sculpted curved composite nacelle housing
    art.emitCasework(podM, "nacelle_shell", ckFairing,
                     moveBy(0'f32, 0.08'f32, 0'f32), vec3(0.38'f32, 0.62'f32, 0.42'f32), m.orangeCasework)
    art.emitCasework(podM, "nacelle_intake_cap", ckCowl,
                     moveBy(0'f32, 0.34'f32, 0.02'f32), vec3(0.34'f32, 0.18'f32, 0.36'f32), m.slateCharcoal)
    art.emitLouvreBank(podM, "intake_bank",
                       moveBy(0'f32, 0.36'f32, -0.18'f32) * ry(180'f32),
                       width = 0.24'f32, height = 0.14'f32, slatCount = 4,
                       slatAngleDeg = 26'f32, depth = 0.026'f32, finish = m.steel)
    # Machined bell nozzle + glowing turbine core + live retro-burn flame cone + brass collar
    let nozM = podM.child("nozzle", moveBy(0'f32, -0.34'f32, 0'f32))
    art.put(nozM, "bell", gMechAssets.nozzleOuter, m.steel)
    art.put(nozM, "turbine_flame_core", gMechAssets.nozzleInner, m.thrusterCore)
    if glowT > 0.28'f32:
      let plumeScaleY = mixf(0.35'f32, 1.15'f32, clamp01((glowT - 0.28'f32) / 0.72'f32))
      let plumeScaleR = mixf(0.70'f32, 1.05'f32, glowT)
      art.put(nozM, "thruster_flame_plume", gMechAssets.nozzlePlume, m.thrusterPlume,
              moveBy(0'f32, -0.26'f32, 0'f32) * stretch(plumeScaleR, plumeScaleY, plumeScaleR))
    art.put(nozM, "vector_collar", torus(0.175'f32, 0.022'f32, sides = 24, slices = 8), m.brass,
            moveBy(0'f32, 0.14'f32, 0'f32))
    art.emitBoltRing(nozM, "flange_bolts", vec3(0'f32, 0.24'f32, 0'f32), vec3(0'f32, 1'f32, 0'f32),
                     ringRadius = 0.15'f32, count = 8, boltRadius = 0.011'f32, boltHeight = 0.012'f32,
                     finish = m.chrome)

    # Armored hydraulic fuel/coolant conduit from central spine to thruster pod
    art.emitPipingRun(packM, "coolant_pipe_" & tag, [
      vec3(s * 0.24'f32, -0.10'f32, -0.26'f32),
      vec3(s * 0.36'f32, -0.10'f32, -0.30'f32),
      vec3(s * 0.44'f32,  0.04'f32, -0.26'f32),
    ], 0.018'f32, m.brass)

    # Articulated dorsal aerodynamic stabilizer wing-fin (fans upward-outward cleanly via `deployPhase`)
    let finM = packM.child("stab_fin_" & tag,
                           moveBy(s * 0.36'f32, 0.42'f32, -0.24'f32) *
                           ry(s * -18'f32) * rz(s * finLiftDeg))
    if s > 0:
      art.put(finM, "blade", gMechAssets.stabilizerFin, m.orangeCasework)
      art.emitCasework(finM, "blade_accent", ckPlate,
                       moveBy(0.32'f32, 0.12'f32, 0'f32) * rz(34'f32),
                       vec3(0.42'f32, 0.075'f32, 0.052'f32), m.offWhiteCasework)
    else:
      art.put(finM, "blade", gMechAssets.stabilizerFin, m.orangeCasework, ry(180'f32))
      art.emitCasework(finM, "blade_accent", ckPlate,
                       moveBy(-0.32'f32, 0.12'f32, 0'f32) * rz(-34'f32),
                       vec3(0.42'f32, 0.075'f32, 0.052'f32), m.offWhiteCasework)
    art.emitDial(finM, "hinge_boss", identityPose(), 0.074'f32, 0.068'f32, m.steel)

proc emitArmAssembly(art: var Sculpture, kin: MechKinematics, pose: MechPose,
                     sideSign: float32, m: MechMaterials) =
  ## `mech.armL.*` / `mech.armR.*`: Layered curved shoulder pauldron (`ckFairing` + `ckShield`
  ## + radial bolt ring + clipped rescue chevrons), tapered `ckCowl` bicep, live elbow
  ## `hydraulicRam`, tapered `ckFairing` forearm gauntlet with rescue floodlight & winch
  ## fairlead, and articulated 3-finger + thumb mechanical rescue manipulator hand.
  let tag = if sideSign > 0: "L" else: "R"
  let shPitch = if sideSign > 0: pose.lShoulderPitchDeg else: pose.rShoulderPitchDeg
  let shOut = if sideSign > 0: pose.lShoulderOutDeg else: pose.rShoulderOutDeg
  let elbowDeg = if sideSign > 0: pose.lElbowDeg else: pose.rElbowDeg

  # Anchor shoulder outside torso flank (|x| = 0.88 m) so shoulder & pauldron never touch torso
  let shHubPose = kin.chestPose * moveBy(sideSign * ShoulderX, ShoulderY, ShoulderZ)
  let upperArmPose = shHubPose * rz(sideSign * shOut) * rx(-shPitch)
  let elbowPose = upperArmPose * moveBy(0'f32, -UpperArmLenM, 0'f32) * rx(-elbowDeg)
  let wristPose = elbowPose * moveBy(0'f32, -ForearmLenM, 0'f32)

  let armRoot = root().child("mech.arm" & tag, identityPose())
  let upperM = armRoot.child("upper", upperArmPose)
  let foreM = armRoot.child("forearm", elbowPose)
  let handM = armRoot.child("hand", wristPose)

  # --- 1. Shoulder Rotary Bearing Hub & Layered Curved Pauldron ---
  # Inner bearing race sits cleanly outside torso shoulder trunnion (0 sub-assembly crossings even at 54 deg flare!)
  art.emitDial(upperM, "shoulder_inner_race",
               moveBy(-sideSign * 0.030'f32, 0'f32, 0'f32) * ry(sideSign * 90'f32),
               0.128'f32, 0.042'f32, m.titaniumCore)
  art.layeredStack(upperM, "shoulder_hub",
                   moveBy(sideSign * 0.02'f32, 0'f32, 0'f32) * ry(sideSign * 90'f32),
                   radius = 0.175'f32, height = 0.14'f32, boltCount = 8,
                   primaryFinish = m.slateCharcoal, metalFinish = m.steel, boltFinish = m.chrome)

  # Outer curved composite pauldron (`ckFairing`) + lower skirt (`ckShield`) with live
  # counter-hinging float so raising the arm 54 deg never grazes the torso shoulder trunnion!
  let pauldronCounterTilt = 18'f32 + 0.42'f32 * max(0'f32, shOut - 18'f32)
  let pauldronM = upperM.child("pauldron",
                               moveBy(sideSign * 0.14'f32, 0.08'f32, 0'f32) *
                               rz(sideSign * -pauldronCounterTilt))
  art.emitCasework(pauldronM, "outer_shell", ckFairing,
                   moveBy(0'f32, 0.06'f32, 0'f32), vec3(0.36'f32, 0.34'f32, 0.56'f32), m.orangeCasework)
  art.emitCasework(pauldronM, "lower_skirt", ckShield,
                   moveBy(sideSign * 0.10'f32, -0.14'f32, 0'f32) * rz(sideSign * -14'f32),
                   vec3(0.14'f32, 0.30'f32, 0.46'f32), m.slateCharcoal)
  art.emitCasework(pauldronM, "crest_accent", ckPlate,
                   moveBy(sideSign * 0.04'f32, 0.22'f32, 0'f32),
                   vec3(0.22'f32, 0.055'f32, 0.42'f32), m.offWhiteCasework)
  # Radial bolt ring & clipped diagonal rescue chevrons on outer pauldron flank
  art.emitBoltRing(pauldronM, "hub_bolts",
                   vec3(sideSign * 0.185'f32, 0.06'f32, 0'f32),
                   vec3(sideSign, 0'f32, 0'f32),
                   ringRadius = 0.11'f32, count = 8, boltRadius = 0.011'f32, boltHeight = 0.012'f32,
                   finish = m.chrome)
  let chevPose = moveBy(sideSign * 0.175'f32, -0.13'f32, 0'f32) *
                 rz(sideSign * -14'f32) * ry(sideSign * 90'f32)
  art.emitRescueChevrons(pauldronM, "hazard_chev", chevPose,
                         halfW = 0.18'f32, halfH = 0.11'f32,
                         stripeFinish = m.offWhite, stripeCount = 3, angleDeg = sideSign * 34'f32)

  # --- 2. Tapered Upper Arm Armor (`ckCowl`) & Structural Spar ---
  art.emitBeam(upperM, "humerus_spar",
               vec3(0'f32, -0.06'f32, 0'f32), vec3(0'f32, -UpperArmLenM + 0.05'f32, 0'f32),
               width = 0.14'f32, height = 0.15'f32, finish = m.titaniumCore)
  art.emitCasework(upperM, "bicep_cowl", ckCowl,
                   moveBy(sideSign * 0.04'f32, -0.40'f32, 0.04'f32),
                   vec3(0.26'f32, 0.50'f32, 0.30'f32), m.slateCharcoal)
  art.emitCasework(upperM, "bicep_guard", ckShield,
                   moveBy(sideSign * 0.14'f32, -0.42'f32, 0.00'f32),
                   vec3(0.09'f32, 0.44'f32, 0.24'f32), m.orangeCasework)
  art.emitPipingRun(upperM, "flex_hose", [
    vec3(sideSign * -0.08'f32, -0.16'f32, -0.10'f32),
    vec3(sideSign * -0.12'f32, -0.42'f32, -0.14'f32),
    vec3(sideSign * -0.08'f32, -0.68'f32, -0.08'f32),
  ], 0.016'f32, m.rubber)

  # --- 3. Rotary Elbow Drum & Live Elbow `hydraulicRam` ---
  art.emitDial(foreM, "elbow_drum", ry(90'f32), 0.115'f32, 0.26'f32, m.steel)
  art.emitDial(foreM, "elbow_cap", moveBy(sideSign * 0.135'f32, 0'f32, 0'f32) * ry(sideSign * 90'f32),
               0.072'f32, 0.035'f32, m.brass)
  let elbowTopW = toWorldVec(upperArmPose, vec3(sideSign * 0.02'f32, -0.26'f32, 0.15'f32))
  let elbowBotW = toWorldVec(elbowPose, vec3(sideSign * 0.02'f32, -0.22'f32, 0.14'f32))
  art.hydraulicRam(armRoot, "elbow_ram", elbowTopW, elbowBotW,
                   boreRadius = 0.030'f32, rodRadius = 0.017'f32,
                   glandCount = 3, withSpring = false,
                   barrelFinish = m.steel, chromeFinish = m.chrome, glandFinish = m.brass)

  # --- 4. Tapered Forearm Gauntlet (`ckFairing`) + Floodlight + Winch Fairlead ---
  art.emitBeam(foreM, "ulna_spar",
               vec3(0'f32, -0.05'f32, 0'f32), vec3(0'f32, -ForearmLenM + 0.04'f32, 0'f32),
               width = 0.13'f32, height = 0.14'f32, finish = m.titaniumCore)
  art.emitCasework(foreM, "gauntlet_shell", ckFairing,
                   moveBy(sideSign * 0.03'f32, -0.36'f32, 0.02'f32),
                   vec3(0.30'f32, 0.56'f32, 0.34'f32), m.orangeCasework)
  art.emitCasework(foreM, "wrist_band", ckCowl,
                   moveBy(sideSign * 0.02'f32, -0.60'f32, 0.02'f32),
                   vec3(0.28'f32, 0.16'f32, 0.31'f32), m.offWhiteCasework)
  art.emitCasework(foreM, "elbow_spur", ckShield,
                   moveBy(0'f32, -0.04'f32, -0.16'f32) * rx(-22'f32),
                   vec3(0.18'f32, 0.24'f32, 0.11'f32), m.slateCharcoal)

  # Integrated Forearm Rescue Floodlight (`opticalLensGlass(0.36)` over LED core)
  let floodM = foreM.child("floodlight", moveBy(sideSign * 0.15'f32, -0.44'f32, 0.08'f32) * rx(90'f32))
  art.emitDial(floodM, "bezel", identityPose(), 0.052'f32, 0.09'f32, m.slateCharcoal)
  art.emitDial(floodM, "led_bulb_core", moveBy(0'f32, 0'f32, 0.042'f32), 0.038'f32, 0.012'f32, m.searchlightLed)
  art.emitDial(floodM, "lens", moveBy(0'f32, 0'f32, 0.052'f32), 0.044'f32, 0.008'f32, m.lensGlass)

  # Outer Wrist Winch Cable Fairlead
  let fairleadM = foreM.child("winch_fairlead",
                              moveBy(sideSign * 0.155'f32, -0.26'f32, -0.06'f32) * ry(sideSign * 90'f32))
  art.emitDial(fairleadM, "drum", identityPose(), 0.065'f32, 0.045'f32, m.steel)
  art.put(fairleadM, "guide_ring", torus(0.048'f32, 0.011'f32, sides = 20, slices = 8), m.brass,
          moveBy(0'f32, 0'f32, 0.028'f32) * rx(90'f32))

  # --- 5. Articulated 3-Finger + Thumb Mechanical Rescue Manipulator Hand ---
  # Spread open during wide-arm landing brace, curl into confident ready grip when standing
  let braceOpen = clamp01((shOut - 18'f32) / 30'f32)
  let curlProx = mixf(26'f32, 6'f32, braceOpen)
  let curlDist = mixf(38'f32, 12'f32, braceOpen)
  let splayAmt = mixf(6'f32, 16'f32, braceOpen)

  art.emitDial(handM, "wrist_gimbal", rx(90'f32), 0.082'f32, 0.075'f32, m.steel)
  art.emitCasework(handM, "palm_block", ckPlate,
                   moveBy(0'f32, -0.10'f32, 0.01'f32), vec3(0.18'f32, 0.16'f32, 0.22'f32), m.slateCharcoal)
  art.emitCasework(handM, "knuckle_guard", ckCowl,
                   moveBy(sideSign * 0.092'f32, -0.11'f32, 0.01'f32),
                   vec3(0.038'f32, 0.14'f32, 0.21'f32), m.aluminum)
  art.emitCasework(handM, "palm_grip_pad", ckPlate,
                   moveBy(-sideSign * 0.092'f32, -0.11'f32, 0.02'f32),
                   vec3(0.026'f32, 0.13'f32, 0.17'f32), m.rubber)

  # 3 heavy rescue fingers (fore, middle, aft along Z)
  for fi in 0 .. 2:
    let zOff = (float32(fi) - 1.0'f32) * 0.072'f32
    let spread = (float32(fi) - 1.0'f32) * splayAmt
    let fProx = handM.child("finger_" & $fi,
                            moveBy(sideSign * 0.02'f32, -0.175'f32, zOff) *
                            rx(spread) * rz(-sideSign * curlProx))
    art.emitDial(fProx, "knuckle", identityPose(), 0.024'f32, 0.044'f32, m.brass)
    art.emitCasework(fProx, "prox", ckCowl,
                     moveBy(0'f32, -0.060'f32, 0'f32), vec3(0.052'f32, 0.115'f32, 0.052'f32), m.steel)
    let fDist = fProx.child("dist", moveBy(0'f32, -0.115'f32, 0'f32) * rz(-sideSign * curlDist))
    art.emitDial(fDist, "pin", identityPose(), 0.019'f32, 0.038'f32, m.brass)
    art.emitCasework(fDist, "tip", ckShield,
                     moveBy(0'f32, -0.052'f32, 0'f32), vec3(0.046'f32, 0.100'f32, 0.044'f32), m.orangeCasework)

  # Opposable heavy rescue thumb
  let thumbM = handM.child("thumb",
                           moveBy(-sideSign * 0.075'f32, -0.115'f32, 0.095'f32) *
                           ry(sideSign * 34'f32) * rz(sideSign * mixf(28'f32, 46'f32, braceOpen)))
  art.emitDial(thumbM, "base_joint", identityPose(), 0.026'f32, 0.046'f32, m.brass)
  art.emitCasework(thumbM, "prox", ckCowl,
                   moveBy(0'f32, -0.055'f32, 0'f32), vec3(0.056'f32, 0.105'f32, 0.054'f32), m.steel)
  art.emitCasework(thumbM, "tip", ckShield,
                   moveBy(sideSign * 0.018'f32, -0.125'f32, 0'f32) * rz(sideSign * 26'f32),
                   vec3(0.048'f32, 0.090'f32, 0.046'f32), m.orangeCasework)

proc emitLegAssembly(art: var Sculpture, lk: LegKinematics, pose: MechPose,
                     sideSign: float32, m: MechMaterials) =
  ## `mech.legL.*` / `mech.legR.*`: Curved `ckFairing`/`ckShield` thigh & shin greaves,
  ## `layeredStack` hip & knee rotary drums, live knee shock-absorber `hydraulicRam` WITH
  ## regenerating helical coil spring (`withSpring = true`), dual ankle piston dampers,
  ## retractable heel/shin recoil stabilizer locks, and wide 3-toe + rear heel alpine
  ## crampon boots seated dead flush at `y = -AnkleHeightM`!
  let tag = if sideSign > 0: "L" else: "R"
  let kneeDeg = if sideSign > 0: pose.lKneeDeg else: pose.rKneeDeg

  let legRoot = root().child("mech.leg" & tag, identityPose())
  let thighM = legRoot.child("thigh", lk.hipPose)
  let shinM = legRoot.child("shin", lk.kneePose)
  let bootM = legRoot.child("boot", lk.bootPose)

  # --- 1. Hip Rotary Trunnion & Heavy Curved Thigh (`ThighLenM = 0.86 m`) ---
  art.layeredStack(thighM, "hip_hub",
                   moveBy(sideSign * 0.10'f32, 0'f32, 0'f32) * ry(sideSign * 90'f32),
                   radius = 0.165'f32, height = 0.115'f32, boltCount = 8,
                   primaryFinish = m.slateCharcoal, metalFinish = m.steel, boltFinish = m.chrome)

  # Twin heavy structural femur spars
  for zOff in [-0.08'f32, 0.08'f32]:
    let sTag = if zOff > 0: "f" else: "r"
    art.emitBeam(thighM, "femur_spar_" & sTag,
                 vec3(0'f32, -0.05'f32, zOff), vec3(0'f32, -ThighLenM + 0.06'f32, zOff * 0.85'f32),
                 width = 0.14'f32, height = 0.095'f32, finish = m.titaniumCore)

  # Sculpted curved thigh composite armor (`ckFairing` front quad + `ckShield` outer flank)
  art.emitCasework(thighM, "quad_fairing", ckFairing,
                   moveBy(sideSign * 0.02'f32, -0.40'f32, 0.09'f32),
                   vec3(0.36'f32, 0.64'f32, 0.36'f32), m.orangeCasework)
  art.emitCasework(thighM, "outer_deflector", ckShield,
                   moveBy(sideSign * 0.19'f32, -0.40'f32, 0.00'f32),
                   vec3(0.11'f32, 0.56'f32, 0.34'f32), m.slateCharcoal)
  art.emitCasework(thighM, "rear_hamstring", ckCowl,
                   moveBy(0'f32, -0.38'f32, -0.14'f32),
                   vec3(0.28'f32, 0.54'f32, 0.18'f32), m.titaniumCore)

  # Clipped off-white rescue stripe chevrons on outer thigh shield
  art.emitRescueChevrons(thighM, "thigh_chev",
                         moveBy(sideSign * 0.246'f32, -0.39'f32, 0.00'f32) * ry(sideSign * 90'f32),
                         halfW = 0.13'f32, halfH = 0.20'f32,
                         stripeFinish = m.offWhite, stripeCount = 3, angleDeg = sideSign * 26'f32)

  # --- 2. Heavy Shock-Absorbing Knee Joint + Live Helical-Spring Shock `hydraulicRam` ---
  art.emitDial(shinM, "knee_axle", ry(90'f32), 0.135'f32, 0.34'f32, m.steel)
  art.layeredStack(shinM, "knee_drum",
                   moveBy(sideSign * 0.145'f32, 0'f32, 0'f32) * ry(sideSign * 90'f32),
                   radius = 0.145'f32, height = 0.085'f32, boltCount = 8,
                   primaryFinish = m.slateCharcoal, metalFinish = m.aluminum, boltFinish = m.brass)

  # Floating armored knee-cap guard bisecting the knee bend angle cleanly (0..105 deg!)
  let capM = legRoot.child("kneecap", lk.hipPose * moveBy(0'f32, -ThighLenM, 0'f32) * rx(-kneeDeg * 0.5'f32))
  art.emitCasework(capM, "patella_shield", ckShield,
                   moveBy(0'f32, 0.02'f32, 0.23'f32), vec3(0.30'f32, 0.30'f32, 0.16'f32), m.slateCharcoal)
  art.emitCasework(capM, "patella_nose", ckCowl,
                   moveBy(0'f32, 0.02'f32, 0.30'f32), vec3(0.20'f32, 0.16'f32, 0.08'f32), m.orangeCasework)

  # LIVE KNEE SHOCK-ABSORBER `hydraulicRam` WITH REGENERATING ROUND-WIRE HELICAL COIL SPRING!
  # Mounted cleanly into machined steel upper/lower clevis brackets on the outer-rear thigh & shin!
  art.emitBeam(thighM, "shock_clevis_top",
               vec3(sideSign * 0.11'f32, -0.34'f32, -0.12'f32),
               vec3(sideSign * 0.22'f32, -0.34'f32, -0.14'f32),
               width = 0.068'f32, height = 0.068'f32, finish = m.steel)
  art.emitDial(thighM, "shock_pin_top",
               moveBy(sideSign * 0.21'f32, -0.34'f32, -0.14'f32) * ry(sideSign * 90'f32),
               0.038'f32, 0.048'f32, m.brass)
  art.emitBeam(shinM, "shock_clevis_bot",
               vec3(sideSign * 0.10'f32, -0.34'f32, -0.13'f32),
               vec3(sideSign * 0.22'f32, -0.34'f32, -0.15'f32),
               width = 0.068'f32, height = 0.068'f32, finish = m.steel)
  art.emitDial(shinM, "shock_pin_bot",
               moveBy(sideSign * 0.21'f32, -0.34'f32, -0.15'f32) * ry(sideSign * 90'f32),
               0.038'f32, 0.048'f32, m.brass)
  let kneeShockTopW = toWorldVec(lk.hipPose, vec3(sideSign * 0.21'f32, -0.34'f32, -0.14'f32))
  let kneeShockBotW = toWorldVec(lk.kneePose, vec3(sideSign * 0.21'f32, -0.34'f32, -0.15'f32))
  art.hydraulicRam(legRoot, "knee_coil_shock", kneeShockTopW, kneeShockBotW,
                   boreRadius = 0.040'f32, rodRadius = 0.022'f32,
                   glandCount = 3, withSpring = true, springCoils = 7,
                   barrelFinish = m.steel, chromeFinish = m.chrome, glandFinish = m.brass)

  # --- 3. Heavy Shin / Greave Assembly (`ShinLenM = 0.92 m`) + Dual Ankle Dampers ---
  art.emitBeam(shinM, "tibia_spar",
               vec3(0'f32, -0.06'f32, 0'f32), vec3(0'f32, -ShinLenM + 0.05'f32, 0'f32),
               width = 0.15'f32, height = 0.16'f32, finish = m.titaniumCore)
  art.emitCasework(shinM, "front_greave", ckFairing,
                   moveBy(0'f32, -0.44'f32, 0.10'f32), vec3(0.36'f32, 0.68'f32, 0.34'f32), m.orangeCasework)
  art.emitCasework(shinM, "greave_band", ckCowl,
                   moveBy(0'f32, -0.24'f32, 0.19'f32), vec3(0.33'f32, 0.14'f32, 0.16'f32), m.offWhiteCasework)
  art.emitCasework(shinM, "calf_armor", ckShield,
                   moveBy(0'f32, -0.40'f32, -0.15'f32), vec3(0.30'f32, 0.54'f32, 0.18'f32), m.slateCharcoal)

  # Dual Ankle Piston Dampers (flanking left & right of lower shin -> boot heel/instep lugs)
  # Clamped well above boot sole so they NEVER dip below y = -AnkleHeightM!
  for pSign in [-1'f32, 1'f32]:
    let pTag = if pSign > 0: "out" else: "in"
    let dampTopW = toWorldVec(lk.kneePose, vec3(pSign * 0.15'f32, -0.52'f32, -0.11'f32))
    let dampBotW = toWorldVec(lk.bootPose, vec3(pSign * 0.15'f32, -0.12'f32, -0.18'f32))
    art.hydraulicRam(legRoot, "ankle_damper_" & pTag, dampTopW, dampBotW,
                     boreRadius = 0.024'f32, rodRadius = 0.013'f32,
                     glandCount = 2, withSpring = false,
                     barrelFinish = m.steel, chromeFinish = m.chrome, glandFinish = m.brass)

  # Retractable Heel/Shin Recoil Stabilizer Lock (deploys cleanly during touchdown compression / lock!)
  let stabLock = clamp01(pose.hipSagM * 1.4'f32 + 0.45'f32 * pose.deployPhase)
  let spurAngle = mixf(-18'f32, -38'f32, stabLock)
  let spurPivot = shinM.child("recoil_stabilizer",
                              moveBy(0'f32, -ShinLenM + 0.22'f32, -0.18'f32) * rx(spurAngle))
  art.emitDial(spurPivot, "hinge", ry(90'f32), 0.044'f32, 0.16'f32, m.brass)
  art.emitCasework(spurPivot, "brace_arm", ckPlate,
                   moveBy(0'f32, -0.11'f32, -0.02'f32), vec3(0.11'f32, 0.20'f32, 0.06'f32), m.steel)
  art.emitCasework(spurPivot, "claw_tip", ckShield,
                   moveBy(0'f32, -0.21'f32, -0.03'f32), vec3(0.13'f32, 0.065'f32, 0.075'f32), m.iron)

  # --- 4. Wide Articulated 3-Toe + Rear Heel Alpine Crampon Boot (Exact `soleMinY == -AnkleHeightM`) ---
  # Every rubber sole pad has thickness `soleT = 0.052 m`, centered at `y = -AnkleHeightM + soleT * 0.5`
  # so its bottom sits at EXACT local `y = -AnkleHeightM` (-0.2600 m)!
  const soleT = 0.052'f32
  const soleCenterY = -AnkleHeightM + soleT * 0.5'f32 # -0.234 m -> bottom exact -0.260 m

  # Ankle gimbal & central armored instep dome
  art.emitDial(bootM, "ankle_drum", ry(90'f32), 0.115'f32, 0.29'f32, m.steel)
  art.emitCasework(bootM, "instep_dome", ckCowl,
                   moveBy(0'f32, -0.105'f32, 0.06'f32), vec3(0.36'f32, 0.18'f32, 0.42'f32), m.slateCharcoal)
  art.emitCasework(bootM, "ankle_collar", ckShield,
                   moveBy(0'f32, -0.04'f32, 0.16'f32) * rx(-24'f32),
                   vec3(0.32'f32, 0.13'f32, 0.18'f32), m.orangeCasework)
  # Central midsole rubber grip plate
  art.put(bootM, "midsole_pad", assemblyPlate(bevel = 0.08'f32), m.rubber,
          moveBy(0'f32, soleCenterY, 0.04'f32) * stretch(0.34'f32, soleT, 0.34'f32))

  # 3 Articulated Front Alpine Crampon Toes (center wide toe + splayed outer-left & outer-right toes)
  let toeSpecs = [
    (name: "toe_center", x:  0.00'f32, z: 0.31'f32, yawD:   0.0'f32, w: 0.185'f32, l: 0.24'f32),
    (name: "toe_left",   x:  0.17'f32, z: 0.24'f32, yawD:  20.0'f32, w: 0.145'f32, l: 0.22'f32),
    (name: "toe_right",  x: -0.17'f32, z: 0.24'f32, yawD: -20.0'f32, w: 0.145'f32, l: 0.22'f32),
  ]
  for ts in toeSpecs:
    let tm = bootM.child(ts.name, moveBy(ts.x, 0'f32, ts.z) * ry(ts.yawD))
    # Rubber sole tread block — bottom sits at EXACT y = -AnkleHeightM!
    art.put(tm, "sole_rubber", assemblyPlate(bevel = 0.08'f32), m.rubber,
            moveBy(0'f32, soleCenterY, 0'f32) * stretch(ts.w, soleT, ts.l))
    # Cast-iron alpine crampon housing sitting directly on top of rubber sole
    art.put(tm, "crampon_chassis", assemblyPlate(bevel = 0.10'f32), m.iron,
            moveBy(0'f32, soleCenterY + soleT * 0.72'f32, -0.01'f32) *
            stretch(ts.w * 0.94'f32, 0.044'f32, ts.l * 0.88'f32))
    # Sculpted curved pressed-shell toe armor cap
    art.put(tm, "toe_armor", gMechAssets.toeArmor, m.orangeCasework,
            moveBy(0'f32, soleCenterY + soleT + 0.052'f32, -0.02'f32) *
            stretch(ts.w * 0.92'f32, 0.105'f32, ts.l * 0.92'f32))
    # Front crampon bite-tooth (stays strictly above y = -AnkleHeightM + 0.01 m)
    art.put(tm, "front_cleat", gMechAssets.cramponTooth, m.steel,
            moveBy(0'f32, soleCenterY + 0.015'f32, ts.l * 0.50'f32) *
            stretch(ts.w * 5.0'f32, 0.65'f32, 0.85'f32))

  # Wide Articulated Rear Alpine Heel Pad & Counter
  let heelM = bootM.child("heel", moveBy(0'f32, 0'f32, -0.21'f32))
  art.put(heelM, "sole_rubber", assemblyPlate(bevel = 0.08'f32), m.rubber,
          moveBy(0'f32, soleCenterY, 0'f32) * stretch(0.34'f32, soleT, 0.22'f32))
  art.put(heelM, "crampon_chassis", assemblyPlate(bevel = 0.10'f32), m.iron,
          moveBy(0'f32, soleCenterY + soleT * 0.75'f32, 0'f32) * stretch(0.31'f32, 0.050'f32, 0.20'f32))
  art.emitCasework(heelM, "heel_counter", ckPlate,
                   moveBy(0'f32, soleCenterY + soleT + 0.072'f32, 0.02'f32) * rx(10'f32),
                   vec3(0.28'f32, 0.115'f32, 0.16'f32), m.slateCharcoal)

# ---------------------------------------------------------------------------
# 8. Public Mech Emission Entry Point (`emitValkyrieMech`)
# ---------------------------------------------------------------------------

proc emitValkyrieMech*(art: var Sculpture, pose: MechPose, timeSec = 0.0'f32) =
  ## Emit the complete VALKYRIE-04 alpine rescue mech into `art` at `pose`.
  ## Uses clean semantic sub-assembly prefixes:
  ## `mech.torso.*`, `mech.head.*`, `mech.armL.*`, `mech.armR.*`,
  ## `mech.legL.*`, `mech.legR.*`, `mech.pack.*`.
  discard timeSec
  ensureMechAssets()
  let kin = computeMechKinematics(pose)
  let mats = buildMechMaterials(pose)

  art.emitTorsoAndPelvis(kin, pose, mats)
  art.emitHeadTurret(kin, pose, mats)
  art.emitDorsalThrusterPack(kin, pose, mats)
  art.emitArmAssembly(kin, pose, +1'f32, mats)
  art.emitArmAssembly(kin, pose, -1'f32, mats)
  art.emitLegAssembly(kin.legL, pose, +1'f32, mats)
  art.emitLegAssembly(kin.legR, pose, -1'f32, mats)

# ---------------------------------------------------------------------------
# 9. Pass-1 Standalone Hero Turnaround & Pose Scout (`when isMainModule:`)
# ---------------------------------------------------------------------------

when isMainModule:
  proc mechSubAssemblyGroup(id: string): string =
    let clean = id.strip(chars = {'/'})
    let slash = clean.find('/')
    let top = if slash >= 0: clean[0 ..< slash] else: clean
    if top.startsWith("mech."): top else: ""

  # 1. Verify SurfaceNetwork seams mathematically
  ensureMechAssets()
  let netReport = auditNetworkSeams(chestNetwork(), maxGapErrorM = 0.002'f32, samples = 17)
  echo fmt"[NETWORK AUDIT] ok={netReport.ok} panels={netReport.panelCount} tris={netReport.totalTriangles} seams={netReport.seamChecks.len}"
  if not netReport.ok:
    for err in netReport.errors:
      echo "  NET ERROR: ", err
  doAssert netReport.ok, "Chest SurfaceNetwork seam audit failed!"

  # 2. Verify exact grounding (< 0.2 mm) & ~4.2 m standing height across key timestamps
  for ts in [0.60'f32, 1.35'f32, 1.55'f32, 1.95'f32, 2.75'f32, 3.50'f32, 4.20'f32, 5.00'f32]:
    let sample = mechLandingPoseAt(ts)
    let kin = computeMechKinematics(sample.pose)
    if ts >= 1.35'f32:
      doAssert abs(kin.legL.soleMinY) < 0.0002'f32,
        fmt"Left boot grounding error at t={ts}s: {kin.legL.soleMinY * 1000:.3f} mm"
      doAssert abs(kin.legR.soleMinY) < 0.0002'f32,
        fmt"Right boot grounding error at t={ts}s: {kin.legR.soleMinY * 1000:.3f} mm"
    echo fmt"  t={ts:4.2f}s: soleL.y={kin.legL.soleMinY:+.4f}m soleR.y={kin.legR.soleMinY:+.4f}m hipSag={sample.pose.hipSagM:.3f}m deploy={sample.pose.deployPhase:.2f} thrust={sample.pose.thrusterGlow:.2f}"

  # 3. Verify sub-assembly triangle-level clearance across all 4 hero scout poses
  let scoutTimes = [0.60'f32, 1.55'f32, 4.20'f32]
  var standingTris = 0
  var standingMaxY = 0'f32
  var standingMinY = Inf.float32
  for ts in scoutTimes:
    var probeArt: Sculpture
    let s = mechLandingPoseAt(ts)
    probeArt.emitValkyrieMech(s.pose, ts)
    var tris = 0
    var loY = Inf.float32
    var hiY = -Inf.float32
    for pc in probeArt.pieces:
      tris += pc.mesh.triangles.len
      for v in pc.mesh.vertices:
        let wy = apply(pc.toWorld, v).rawVec3[1]
        if wy < loY: loY = wy
        if wy > hiY: hiY = wy
    let crossings = assemblyCrossings(probeArt, mechSubAssemblyGroup)
    echo fmt"[MECH CLEARANCE] t={ts:4.2f}s pieces={probeArt.pieces.len} tris={tris} Y=[{loY:.4f}..{hiY:.4f}]m subAssemblyCrossings={crossings.len}"
    for hit in crossings:
      echo fmt"  CROSSING: {hit.first} ({hit.pieceA}) <-> {hit.second} ({hit.pieceB})"
    if ts >= 4.0'f32:
      standingTris = tris
      standingMinY = loY
      standingMaxY = hiY

  echo fmt"[HERO DIMENSIONS] standing Y=[{standingMinY:.4f}..{standingMaxY:.4f}]m (height={standingMaxY - standingMinY:.3f}m), tris={standingTris}"

  # 4. Build 4-Shot Turnaround & Pose Scout Scene (`608x342`, 2 spp OIDN)
  # Frame 0 (t=0.0s)  -> mech t=0.60s airborne descent
  # Frame 24 (t=1.0s) -> mech t=1.55s deep 0.62 m crouch touchdown
  # Frame 48 (t=2.0s) -> mech t=4.20s hero standing front 3/4
  # Frame 72 (t=3.0s) -> mech t=4.20s hero standing rear 3/4 (dorsal thrusters & knee springs!)
  let scoutSc = composeScene("valkyrie_04_scout"):
    look lookIndustrialYard(sunAzimuthDeg = -118'f32, sunElevDeg = 24'f32)
    set:
      yard size = 28.0, finish = rawConcrete()
    cameras:
      cut "descent_0p6s",    at = secs(0.0), eye = (5.8, 4.4, 8.8),   aim = (0.0, 3.8, 0.0),  mm = 28, fstop = 5.6
      cut "touchdown_1p55s", at = secs(1.0), eye = (4.8, 2.05, 7.0),  aim = (0.0, 1.85, 0.0), mm = 32, fstop = 5.6
      cut "hero_front_4p2s", at = secs(2.0), eye = (5.0, 2.35, 7.8),  aim = (0.0, 2.18, 0.0), mm = 32, fstop = 5.6
      cut "hero_rear_4p2s",  at = secs(3.0), eye = (-5.1, 2.45, -7.6), aim = (0.0, 2.18, 0.0), mm = 32, fstop = 5.6
    layer:
      let secNow = float32(int64(ctx.tick)) / 48000'f32
      let mechT =
        if secNow < 0.5'f32: 0.60'f32
        elif secNow < 1.5'f32: 1.55'f32
        else: 4.20'f32
      let samp = mechLandingPoseAt(mechT)
      ex.art.emitValkyrieMech(samp.pose, mechT)

  let audit = auditScene(scoutSc, sampleFrames = [0, 24, 48, 72], fps = 24)
  echo formatReport(audit)

  var dressedCrossings = 0
  for iss in audit.issues:
    if iss.code == "DRESSED_MESH_CROSSING":
      inc dressedCrossings
  echo fmt"[AUDIT SUMMARY] ok={audit.ok} errors={audit.errorCount} warnings={audit.warnCount} DRESSED_MESH_CROSSING={dressedCrossings}"

  let outDir = "build/alpine_helipad/scout_mech"
  let sr = scoutScene(scoutSc, [0, 24, 48, 72], outDir, width = 608, height = 342, samples = 2, fps = 24)
  echo fmt"[SCOUT DONE] rendered {sr.frames.len} frames in {sr.elapsedMs:.1f} ms ({sr.msPerFrame:.1f} ms/frame) -> {outDir}"
