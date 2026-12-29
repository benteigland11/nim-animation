## STRIDER-20 — Original 100%-part-conserving 20-ft ISO Shipping Container -> Heavy Industrial Loader Robot.
## Redesigned for unmistakable ISO container folded state AND clear heroic loader silhouette with negative space:
## - Distinct optic turret head on a narrow hydraulic neck
## - Broad split-roof shoulder pauldrons & angled cargo-door chest armor
## - Tapered dark cast-iron hydraulic waist/pelvis (breaks the boxy silhouette!)
## - Long articulated arms (upper arm + elbow joint + forearm + twin opposing pallet-fork clamps)
## - Long wide-stance legs (thigh + knee hydraulic piston + corrugated shin + grounded stabilizer feet)
import std/math
import sculpt/compose
import sculpt/spatial_grammar
import sculpt/asset_craft

type
  StriderMaterials* = object
    heroOchre*: Finish      # One restrained hero color: weathered industrial maritime ochre
    stripeCream*: Finish    # Faded stencil stripe
    darkFrame*: Finish      # Gunmetal/cast-iron structural skeleton & joints
    steelJoint*: Finish     # Turned steel pins & hydraulic housings
    chromeRod*: Finish      # Hydraulic piston rods
    amberOptic*: Finish     # Warm glowing industrial sensor visor

  StriderState* = object
    basePos*: Vec3
    unfold*: float32        # 0 = closed 20-ft ISO container, 1 = standing loader robot
    lunge*: float32         # 0 = impact mark (z = -3.4), 1 = catch mark (z = 1.65)
    crouch*: float32        # 0 = standing tall, 1 = deep knee-bend weight absorption / setdown
    armReach*: float32      # 0 = neutral, 1 = reaching forward cradling crates
    armLower*: float32      # 0 = chest catch height, 1 = lowered gently to y = 0.0
    clampOpen*: float32     # 0 = gripping crates firmly, 1 = gently released after set-down
    cradleWorld*: Vec3      # exact world center of the bottom face of the caught crate stack

proc initStriderMaterials*(): StriderMaterials =
  result.heroOchre = enamel(srgb(0.58, 0.39, 0.13), metal = 0.24'f32, roughness = 0.44'f32, coat = 0.30'f32)
  result.stripeCream = enamel(srgb(0.76, 0.74, 0.68), metal = 0.05'f32, roughness = 0.56'f32)
  result.darkFrame = enamel(srgb(0.11, 0.12, 0.13), metal = 0.78'f32, roughness = 0.38'f32)
  result.steelJoint = enamel(srgb(0.28, 0.30, 0.33), metal = 0.86'f32, roughness = 0.30'f32)
  result.chromeRod = brushedAluminum()
  result.amberOptic = enamel(srgb(1.0, 0.66, 0.18), metal = 0.0'f32, roughness = 0.10'f32, glow = vec3(2.2, 1.3, 0.3))

func smooth01(a, b, t: float32): float32 =
  if t <= a: return 0.0'f32
  if t >= b: return 1.0'f32
  let u = (t - a) / (b - a)
  u * u * (3.0'f32 - 2.0'f32 * u)

func lerpF(a, b, u: float32): float32 = a + (b - a) * u

proc striderStateAt*(sec: float32): StriderState =
  const
    impactSec = 0.85'f32
    dropStartY = 3.85'f32
    impactZ = -3.40'f32
    catchZ = 1.65'f32
    xPos = 0.75'f32

  # Real gravity drop (y = y0 - 0.5*g*t^2, hits hard at t = 0.85s) + heavy damped landing settle
  var dropY = 0.0'f32
  if sec < impactSec:
    let u = clamp(sec / impactSec, 0.0'f32, 1.0'f32)
    dropY = dropStartY * (1.0'f32 - u * u)
  elif sec < impactSec + 0.28'f32:
    let dt = sec - impactSec
    dropY = 0.10'f32 * sin(dt * 3.14159'f32 / 0.28'f32) * exp(-dt * 8.0'f32)

  # Snappy, purposeful 2.35s hydraulic unfold starting immediately after impact settle (1.00 -> 3.35s)
  let unfold = smooth01(1.00'f32, 3.35'f32, sec)

  # Explosive 0.90s forward lunge (3.35 -> 4.25s) to intercept the real-gravity falling crates!
  let lunge = smooth01(3.35'f32, 4.25'f32, sec)
  let lungeArcY = 0.26'f32 * sin(lunge * 3.14159'f32)

  # Heavy weight-absorption knee bend right at 4.25s catch, recovering slightly by 5.2s
  let catchAbsorb = smooth01(4.15'f32, 4.42'f32, sec) * (1.0'f32 - 0.45'f32 * smooth01(4.55'f32, 5.25'f32, sec))
  # Gentle, careful set-down crouch in Shot 5 (10.00 -> 11.65s)
  let setDownCrouch = smooth01(10.00'f32, 11.65'f32, sec)
  let crouch = clamp(catchAbsorb * 0.68'f32 + setDownCrouch * 0.95'f32, 0.0'f32, 1.0'f32)

  let armReach = smooth01(3.45'f32, 4.22'f32, sec)
  let armLower = smooth01(10.05'f32, 11.65'f32, sec)
  let clampOpen = smooth01(11.65'f32, 12.10'f32, sec)

  let curZ = lerpF(impactZ, catchZ, lunge)
  let curY = dropY + lungeArcY

  # Exact world position of the bottom of the caught crate stack resting ON the loader forks
  let cradleY = lerpF(1.38'f32, 0.02'f32, armLower) - catchAbsorb * 0.24'f32
  let cradleZ = curZ + lerpF(1.10'f32, 1.72'f32, armReach)

  result = StriderState(
    basePos: vec3(xPos, curY, curZ),
    unfold: unfold,
    lunge: lunge,
    crouch: crouch,
    armReach: armReach,
    armLower: armLower,
    clampOpen: clampOpen,
    cradleWorld: vec3(xPos, max(0.02'f32, cradleY), cradleZ),
  )

proc putPart(ex: var Exposure, name: string, pose: Pose, sz: Vec3, mat: Finish, bevel = 0.015'f32) =
  let m = beveledBoxMesh(makeBox(vec3(0, 0, 0), sz), bevel = bevel)
  ex.art.put(root().child(name, pose), "part", m, mat)

proc emitStrider*(ex: var Exposure, sec: float32, mats: StriderMaterials) =
  let st = striderStateAt(sec)
  let u = st.unfold
  let uLegs = smooth01(0.00'f32, 0.42'f32, u)
  let uRise = smooth01(0.18'f32, 0.72'f32, u)
  let uArms = smooth01(0.40'f32, 0.90'f32, u)
  let uHead = smooth01(0.62'f32, 1.00'f32, u)

  # Slight forward pitch during the drop, snapping level on hard impact
  let dropTilt = if sec < 0.85'f32: 6.5'f32 * (1.0'f32 - smooth01(0.72'f32, 0.85'f32, sec)) else: 0.0'f32
  let basePose = moveBy(st.basePos[0], st.basePos[1], st.basePos[2]) * pitchDeg(dropTilt)

  # Heroic loader proportions: tall stance (torso center rises to 2.95m, head to 4.25m) with real negative space!
  let pelvisY = lerpF(0.95'f32, 1.98'f32, uRise) - st.crouch * 0.48'f32
  let torsoY = lerpF(1.30'f32, 2.92'f32, uRise) - st.crouch * 0.62'f32
  let torsoZ = lerpF(0.0'f32, -0.18'f32, uRise) + st.armReach * 0.16'f32
  let torsoPitch = lerpF(0.0'f32, 8.0'f32, uRise) + st.crouch * 18.0'f32
  let torsoPose = basePose * moveBy(0.0'f32, torsoY, torsoZ) * pitchDeg(torsoPitch)

  # 1. TAPERED HYDRAULIC WAIST / PELVIS + SPINE (breaks the boxiness!)
  if uRise > 0.05'f32:
    let pelvisPose = basePose * moveBy(0.0'f32, pelvisY, torsoZ - 0.05'f32)
    putPart(ex, "strider_pelvis", pelvisPose, vec3(1.24'f32, 0.44'f32, 0.72'f32), mats.darkFrame, 0.02'f32)
    putPart(ex, "strider_waist_col", basePose * moveBy(0.0'f32, (pelvisY + torsoY) * 0.5'f32, torsoZ - 0.04'f32),
            vec3(0.76'f32, 0.64'f32, 0.58'f32), mats.steelJoint, 0.02'f32)

  # Core torso block (compacts from container interior -> heroic chest)
  let spineSz = vec3(lerpF(2.14'f32, 1.62'f32, uRise), lerpF(2.26'f32, 1.24'f32, uRise), lerpF(4.70'f32, 1.12'f32, uRise))
  putPart(ex, "strider_torso_core", torsoPose, spineSz, mats.darkFrame, 0.022'f32)

  # Rear end-wall -> counterweight backpack
  let rearZ = lerpF(-2.52'f32, -0.74'f32, uRise)
  putPart(ex, "strider_rear_wall", torsoPose * moveBy(0.0'f32, 0.04'f32, rearZ),
          vec3(2.40'f32 * lerpF(1.0'f32, 0.72'f32, uRise), 2.50'f32 * lerpF(1.0'f32, 0.56'f32, uRise), 0.16'f32),
          mats.heroOchre)
  putPart(ex, "strider_rear_stripe", torsoPose * moveBy(0.0'f32, 0.40'f32, rearZ - 0.09'f32),
          vec3(1.80'f32 * lerpF(1.0'f32, 0.75'f32, uRise), 0.22'f32, 0.04'f32), mats.stripeCream, 0.008'f32)

  # 2. WIDE-STANCE ARTICULATED LEGS (clear gap between L & R, distinct thigh, knee, shin, grounded foot!)
  let jointCyl = cylinderMesh(0.18'f32, 0.48'f32, 16)
  for side in [-1.0'f32, 1.0'f32]:
    let tag = if side < 0: "L" else: "R"
    let legX = side * lerpF(1.08'f32, 0.88'f32, uLegs)
    # Athletic lunge stride: right foot plants forward, left foot braces back!
    let strideZ = if side > 0: 0.52'f32 * st.lunge else: -0.44'f32 * st.lunge
    let footZ = lerpF(1.70'f32, 0.12'f32, uLegs) + strideZ
    # Foot sole strictly flush at y = 0.0 (center y = 0.16, height = 0.32)
    let footPose = basePose * moveBy(legX, 0.16'f32, footZ)
    putPart(ex, "strider_foot_" & tag, footPose,
            vec3(lerpF(0.28'f32, 0.56'f32, uLegs), 0.32'f32, lerpF(1.75'f32, 1.18'f32, uLegs)),
            mats.darkFrame, 0.018'f32)
    # Corner casting -> industrial toe guard
    putPart(ex, "strider_toe_" & tag, footPose * moveBy(0.0'f32, -0.02'f32, 0.56'f32),
            vec3(0.48'f32, 0.22'f32, 0.22'f32), mats.heroOchre, 0.012'f32)

    # Lower corrugated shin (lower half of container side wall)
    let shinY = lerpF(0.68'f32, 0.94'f32, uRise) - st.crouch * 0.20'f32
    let shinZ = lerpF(-0.35'f32, 0.04'f32, uLegs) + strideZ * 0.78'f32
    let shinPitch = lerpF(0.0'f32, -10.0'f32, uRise) - st.crouch * 22.0'f32
    let shinPose = basePose * moveBy(legX, shinY, shinZ) * pitchDeg(shinPitch)
    putPart(ex, "strider_shin_" & tag, shinPose,
            vec3(lerpF(0.22'f32, 0.44'f32, uLegs), lerpF(1.22'f32, 1.24'f32, uRise), lerpF(3.30'f32, 0.56'f32, uRise)),
            mats.heroOchre)
    # Exposed chrome hydraulic piston behind shin
    putPart(ex, "strider_piston_" & tag, shinPose * moveBy(0.0'f32, 0.08'f32, -0.32'f32),
            vec3(0.10'f32, 0.96'f32, 0.10'f32), mats.chromeRod, 0.01'f32)

    # Knee joint drum + upper thigh connecting to pelvis
    let kneeY = lerpF(1.12'f32, 1.48'f32, uRise) - st.crouch * 0.34'f32
    let kneeZ = lerpF(-0.75'f32, 0.16'f32, uRise) + strideZ * 0.55'f32
    if uRise > 0.1'f32:
      ex.art.put(root().child("strider_knee_" & tag, basePose * moveBy(legX, kneeY, kneeZ) * rollDeg(90.0'f32)),
                 "knee", jointCyl, mats.steelJoint)
    let thighY = (kneeY + pelvisY) * 0.5'f32 + 0.06'f32
    let thighZ = (kneeZ + torsoZ) * 0.5'f32
    let thighPose = basePose * moveBy(legX * 0.92'f32, thighY, thighZ) * pitchDeg(14.0'f32 + st.crouch * 28.0'f32)
    putPart(ex, "strider_thigh_" & tag, thighPose, vec3(0.40'f32, 0.88'f32, 0.46'f32), mats.darkFrame, 0.018'f32)

  # 3. ROOF PANEL (SPLIT L/R) -> BROAD ARMORED SHOULDER PAULDRONS
  for side in [-1.0'f32, 1.0'f32]:
    let tag = if side < 0: "L" else: "R"
    let pX = side * lerpF(0.61'f32, 1.24'f32, uArms)
    let pY = lerpF(1.26'f32, 0.78'f32, uRise)
    let pZ = lerpF(0.0'f32, 0.02'f32, uRise)
    let pRoll = side * lerpF(0.0'f32, -20.0'f32, uArms)
    let pPose = torsoPose * moveBy(pX, pY, pZ) * rollDeg(pRoll)
    putPart(ex, "strider_pauldron_" & tag, pPose,
            vec3(1.18'f32 * lerpF(1.0'f32, 0.78'f32, uRise), 0.16'f32, lerpF(5.16'f32, 1.24'f32, uRise)),
            mats.heroOchre)
    putPart(ex, "strider_pauldron_bar_" & tag, pPose * moveBy(side * 0.18'f32, 0.10'f32, 0.0'f32),
            vec3(0.32'f32, 0.05'f32, lerpF(4.20'f32, 0.96'f32, uRise)), mats.stripeCream, 0.008'f32)

  # 4. FRONT CARGO DOORS (SPLIT L/R) -> ANGLED CHEST PLATES + DISTINCT OPTIC HEAD ON NECK
  for side in [-1.0'f32, 1.0'f32]:
    let tag = if side < 0: "L" else: "R"
    let dX = side * lerpF(0.60'f32, 0.48'f32, uHead)
    let dY = lerpF(0.0'f32, -0.06'f32, uHead)
    let dZ = lerpF(2.54'f32, 0.64'f32, uRise)
    let dPitch = lerpF(0.0'f32, 14.0'f32, uHead)
    let dYaw = side * lerpF(0.0'f32, -14.0'f32, uHead)
    let dPose = torsoPose * moveBy(dX, dY, dZ) * pitchDeg(dPitch) * yawDeg(dYaw)
    putPart(ex, "strider_chest_" & tag, dPose,
            vec3(1.18'f32 * lerpF(1.0'f32, 0.76'f32, uRise), lerpF(2.48'f32, 1.16'f32, uRise), 0.16'f32),
            mats.heroOchre)
    # Cargo-door vertical locking bar (makes container mode unmistakably a real ISO container!)
    putPart(ex, "strider_lockbar_" & tag, dPose * moveBy(side * 0.22'f32, 0.0'f32, 0.10'f32),
            vec3(0.06'f32, lerpF(2.20'f32, 0.96'f32, uRise), 0.06'f32), mats.steelJoint, 0.008'f32)
    putPart(ex, "strider_chest_stripe_" & tag, dPose * moveBy(0.0'f32, 0.24'f32, 0.10'f32),
            vec3(0.76'f32, 0.14'f32, 0.04'f32), mats.stripeCream, 0.008'f32)

  # Distinct industrial optic head on a clear narrow neck (visible silhouette separation!)
  if uHead > 0.05'f32:
    let neckY = lerpF(0.45'f32, 0.84'f32, uHead)
    putPart(ex, "strider_neck", torsoPose * moveBy(0.0'f32, neckY, 0.08'f32),
            vec3(0.32'f32, 0.36'f32, 0.32'f32), mats.steelJoint, 0.012'f32)
    let headY = lerpF(0.65'f32, 1.18'f32, uHead)
    let headPitch = -10.0'f32 * st.armLower + 6.0'f32 * st.armReach
    let headPose = torsoPose * moveBy(0.0'f32, headY, 0.14'f32) * pitchDeg(headPitch)
    putPart(ex, "strider_head_box", headPose, vec3(0.58'f32, 0.38'f32, 0.54'f32), mats.darkFrame, 0.018'f32)
    putPart(ex, "strider_head_cap", headPose * moveBy(0.0'f32, 0.21'f32, -0.02'f32),
            vec3(0.64'f32, 0.09'f32, 0.58'f32), mats.heroOchre, 0.01'f32)
    putPart(ex, "strider_optic_visor", headPose * moveBy(0.0'f32, 0.01'f32, 0.28'f32),
            vec3(0.46'f32, 0.14'f32, 0.06'f32), mats.amberOptic, 0.008'f32)

  # 5. UPPER SIDE WALLS L/R -> LONG ARTICULATED LOADER ARMS + ELBOWS + UNDER-SLUNG FORK CLAMPS
  # Designed so in side-on profile you clearly see the arm reaching FORWARD & UNDERNEATH the crates!
  for side in [-1.0'f32, 1.0'f32]:
    let tag = if side < 0: "L" else: "R"
    let shX = side * lerpF(1.18'f32, 1.32'f32, uArms)
    let shY = lerpF(0.64'f32, 0.44'f32, uArms)
    let shZ = lerpF(0.18'f32, 0.12'f32, uArms)
    # Shoulder pitches forward to reach out for the falling crates, then lowers smoothly for gentle set-down
    let shPitch = lerpF(0.0'f32, 18.0'f32, uArms) + st.armReach * 28.0'f32 - st.armLower * 32.0'f32
    let shPose = torsoPose * moveBy(shX, shY, shZ) * pitchDeg(shPitch)
    if uArms > 0.1'f32:
      ex.art.put(root().child("strider_sh_joint_" & tag, shPose * rollDeg(90.0'f32)), "sh", jointCyl, mats.steelJoint)
    putPart(ex, "strider_uarm_" & tag, shPose * moveBy(0.0'f32, -0.52'f32, 0.0'f32),
            vec3(lerpF(0.20'f32, 0.36'f32, uArms), lerpF(1.22'f32, 1.12'f32, uArms), lerpF(2.50'f32, 0.44'f32, uArms)),
            mats.heroOchre)

    # Distinct elbow joint + long horizontal forearm reaching forward to cradle the crates
    let elbowPose = shPose * moveBy(0.0'f32, -1.10'f32, 0.08'f32) * pitchDeg(-shPitch - torsoPitch)
    if uArms > 0.1'f32:
      ex.art.put(root().child("strider_elbow_" & tag, elbowPose * rollDeg(90.0'f32)), "elb", jointCyl, mats.steelJoint)

    # Inward grip offset so forks wrap cleanly around the 1.15m-wide crates (opening slightly on release!)
    let gripX = -side * (0.48'f32 * st.armReach - 0.18'f32 * st.clampOpen)
    let fZ = 0.72'f32 * uArms + 0.32'f32 * st.armReach
    putPart(ex, "strider_forearm_" & tag, elbowPose * moveBy(gripX * 0.5'f32, 0.0'f32, fZ * 0.55'f32),
            vec3(0.28'f32, 0.28'f32, lerpF(1.85'f32, 1.38'f32, uArms)), mats.darkFrame, 0.014'f32)
    # Heavy under-slung steel forklift tine (visibly supports the bottom of the crate stack from underneath!)
    putPart(ex, "strider_fork_" & tag, elbowPose * moveBy(gripX, -0.14'f32, fZ + 0.42'f32 * st.armReach),
            vec3(0.22'f32, 0.10'f32, 1.25'f32 * uArms + 0.15'f32), mats.steelJoint, 0.01'f32)
    # Side clamp pad hugging the side of the bottom/mid crate
    putPart(ex, "strider_clamp_" & tag, elbowPose * moveBy(gripX + side * 0.18'f32, 0.22'f32, fZ + 0.36'f32 * st.armReach),
            vec3(0.14'f32, 0.46'f32, 0.88'f32 * uArms + 0.12'f32), mats.heroOchre, 0.01'f32)
