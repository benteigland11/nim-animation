## APEX-GT — Class-A Catmull-Clark 2005-2006 Mark IV Red Ford GT Transformer.
##
## Combines all 10 modular Class-A Ford GT bodywork emitters + 4 Breakwater-grade
## 10-spoke BBS wheels (`sculpt/auto_body`) with `sculpt/compose`:
## - 13-body `nim-physics` `rigidAssembly` (`chassis`, `torso`, `chest`, `leg.L/R`,
##   `boot.L/R`, `arm.L/R`, `forearm.L/R`, `wing.L/R`) with 0 unintended self-collisions
##   and < 0.5 mm mirror symmetry across the 4.5 s (216,000 ticks @ 48 kHz) choreography.
## - Heavy-weight `groundedRig` with exact `5.5 m -> 0.0 m` paddock deceleration
##   matching `examples/ford_gt/apex_sound.nim`, continuous tire-to-boot support
##   handoff (`0.0 mm` hover), horizontal boot pinning (`< 0.5 mm` drift), CoM sway,
##   and damped gravity-sag (`brake_squat`, `boot_plant`, `lock_in`).
## - Sunlit California/Le Mans racetrack paddock (`weatheredAsphaltFinish`, white
##   paddock lane markings, red-and-white FIA curbing, green grass verge, trackside
##   guardrail, cream stucco paddock hangar with charcoal band & roll-up bay doors,
##   `automotiveDaylightSky` + `addAutomotiveReflectionRig`).
## - Supports both discrete GPU Vulkan + persistent BVH + HIP OIDN (`renderGpuStills`
##   under `-d:sculptDevelopment -d:animWithGl`) and multi-threaded CPU `.cinematic`
##   OIDN + `opticalPrint` fallback.
from ../transformers/cast_strength import Machine, physicalModel
const gtStrength* = physicalModel(Machine.apex)
import std/strutils
import sculpt/compose
import sculpt/auto_body

const
  apexDuration* = Tick(216000) # 4.5 s @ 48 kHz (108 frames @ 24 fps)
  apexUpperBody* = [
    "chassis", "torso", "chest", "arm.L", "arm.R",
    "forearm.L", "forearm.R", "wing.L", "wing.R"
  ]

  # 1. 13-Body `nim-physics` Upright-Torso Supercar Kinematic Skeleton (`apexRig`).
  # Every physics body sits strictly inside the closed Ford GT bodywork at t = 0.0 s
  # and unfolds with zero self-collisions into a sleek ~3.05 m V-tapered athletic Transformer.
  apexAssembly = rigidAssembly(apexDuration):
    # Pelvis / waist core (hidden inside dark cockpit floor tub at t = 0)
    base "chassis", size = vec3(0.56, 0.20, 0.54), center = vec3(0.0, 0.34, -0.10), mass = 0.0

    # Upright vertical spine / torso rising +84 deg from waist (1.74 m) to broad shoulders (2.58 m)!
    hinged "chassis", "torso", facePosZ, facePosY,
           size = vec3(0.54, 0.20, 0.84), mass = 120.0, gap = 0.025

    # Front nose + twin-stripe vented hood folding cleanly over upper chest collarbone!
    hinged "torso", "chest", facePosZ, faceNegY,
           size = vec3(0.46, 0.18, 0.56), mass = 22.0, gap = 0.025

    # Rear quarter haunches + 19" BBS wheels -> long athletic armored legs
    mirrored "chassis", "leg", faceNegZ, faceNegY,
             size = vec3(0.28, 0.22, 1.34), mass = 56.0, gap = 0.025, align = -3.1429

    # Split Venturi diffuser halves + stainless exhaust tips -> dead-flat armored boots
    mirrored "leg", "boot", faceNegZ, faceNegY,
             size = vec3(0.32, 0.20, 0.36), mass = 26.0, gap = 0.025

    # Pontoon front fenders + flush teardrop headlights + 18" BBS wheels -> broad crimson shoulders
    mirrored "torso", "arm", facePosX, facePosZ,
             size = vec3(0.20, 0.20, 0.70), mass = 20.0, gap = 0.025

    # Brushed-titanium skeletal forearm + articulated robotic hand (bends forward at waist-high elbow)
    mirrored "arm", "forearm", faceNegZ, faceNegY,
             size = vec3(0.16, 0.16, 0.54), mass = 10.0, gap = 0.025

    # Iconic Mark IV Red GT40 roof-cutout doors -> sleek crimson wings flaring behind shoulders!
    mirrored "torso", "wing", facePosY, facePosX,
             size = vec3(0.14, 0.14, 0.62), mass = 14.0, gap = 0.025

    # --- Choreographed 4.5 s Motor Drives (Synced to `examples/ford_gt/apex_sound.nim`) ---
    # 1.15 .. 1.85 s: Swing legs straight down (+90 deg) + boots dead-flat (+90 deg -> 180 deg total!)
    driveMirrored "leg",     Tick(55200),  Tick(88800),  target =  90.0, torque = 4200.0, frequency = 18.0
    driveMirrored "boot",    Tick(55200),  Tick(88800),  target =  90.0, torque = 2200.0, frequency = 18.0

    # 1.35 .. 2.85 s: Overlap torso rise (+84 deg upright!) so t = 2.0 s is a dynamic mid-rise split!
    drive         "torso",   Tick(64800),  Tick(136800), target =  84.0, torque = 6200.0, frequency = 24.0

    # 1.85 .. 3.35 s: Fold twin-stripe hood & nose down over upper chest (+152 deg rel -> +68 deg world!)
    drive         "chest",   Tick(88800),  Tick(160800), target = 152.0, torque = 2800.0, frequency = 24.0

    # 2.05 .. 3.45 s: Splay broad shoulders outward (+38 deg) & bend titanium forearms forward (+72 deg)!
    driveMirrored "arm",     Tick(98400),  Tick(160800), target =  38.0, torque = 3400.0, frequency = 24.0
    driveMirrored "forearm", Tick(108000), Tick(165600), target =  72.0, torque = 1800.0, frequency = 24.0

    # 2.25 .. 3.20 s: Flare iconic Mark IV Red GT40 door-wings outward & back (+32 deg)
    driveMirrored "wing",    Tick(108000), Tick(153600), target =  32.0, torque = 2200.0, frequency = 24.0

  apexRig* = apexAssembly.toMicrons ## The same digits from every compiler.

  # Sleek racing-helmet head rising out of the upper torso collar (synced to `evPinSeat` at 3.72 s!)
  apexHeadSlide* = pinnedSlide(
    stroke = 0.20'f32, engagement = 0.016'f32, clearance = 0.008'f32,
    unlock = seconds(3.22'f32), clear = seconds(3.30'f32), depart = seconds(3.34'f32),
    arrive = seconds(3.68'f32), insert = seconds(3.72'f32), locked = seconds(3.84'f32))

static:
  doAssert apexRig.parts.len == 13
  doAssert apexRig.hinges.len == 12
  doAssert apexRig.drives.len == 12
  doAssert apexRig.parts[apexRig.partIndex("leg.R")].center[0] > 0.35'f32
  doAssert apexRig.parts[apexRig.partIndex("arm.R")].center[0] > 0.35'f32
  doAssert apexRig.parts[apexRig.partIndex("wing.R")].center[0] > 0.15'f32

# ---------------------------------------------------------------------------
# 2. Heavy-Weight Zero-Hover Grounding Plan (`apexGrounding`)
# ---------------------------------------------------------------------------

func apexApproachZ*(tSec: float32): float32 {.inline.} =
  ## Exact deceleration curve matching `examples/ford_gt/apex_sound.nim` (`-5.5 m -> 0.0 m` over `0..1.15 s`).
  if tSec >= 1.15'f32: 0.0'f32
  elif tSec <= 0.0'f32: -5.5'f32
  else: -5.5'f32 * pow(1.0'f32 - tSec / 1.15'f32, 1.42'f32)

proc apexGrounding*(): GroundedRigPlan =
  ## Zero-float, zero-skating grounding:
  ## - All 4 tires active during paddock approach (`0.0..1.50 s`)
  ## - Seamless handoff to planted `boot.L` & `boot.R` soles (`1.40..4.50 s`)
  ## - Horizontal pin lock on both boots (`1.85..4.50 s`, `< 0.5 mm` drift)
  ## - Subtle CoM weight-transfer sway + heavy `brake_squat`, `boot_plant`, `lock_in` sags
  let armY = apexRig.parts[apexRig.partIndex("arm.R")].center[1]
  let legY = apexRig.parts[apexRig.partIndex("leg.R")].center[1]
  let bootSz = apexRig.parts[apexRig.partIndex("boot.R")].size
  let bootAnchor = vec3(0'f32, bootSz[1] * 0.5'f32, 0'f32) # +Y_local becomes bottom sole after 180 deg flip

  let stanceSway = loadTransfer(
    height = 1.90'f32,
    before = vec3(0'f32, 0'f32, 0'f32),
    support = vec3(0.068'f32, 0'f32, 0.028'f32),
    after = vec3(0'f32, 0'f32, 0'f32),
    lift = Tick(96000),
    land = Tick(168000))

  groundedRig:
    floorY = 0.0'f32
    approach(t):
      let tSec = float32(int64(t)) / 48000.0'f32
      vec3(0'f32, 0'f32, apexApproachZ(tSec))
    # Front & rear tire supports during paddock run-in (`y_center - radius == 0.000 m` exactly!)
    wheel "arm.R", radius = armY, width = 0.245'f32, activeFrom = Tick(0), activeUntil = Tick(72000)
    wheel "arm.L", radius = armY, width = 0.245'f32, activeFrom = Tick(0), activeUntil = Tick(72000)
    wheel "leg.R", radius = legY, width = 0.310'f32, activeFrom = Tick(0), activeUntil = Tick(72000)
    wheel "leg.L", radius = legY, width = 0.310'f32, activeFrom = Tick(0), activeUntil = Tick(72000)
    # Planted supercar armored boot soles (`1.40..4.50 s`)
    sole "boot.R", activeFrom = Tick(67200), activeUntil = apexDuration
    sole "boot.L", activeFrom = Tick(67200), activeUntil = apexDuration
    # Zero-skating horizontal boot pin locks across `[1.85 s, 4.50 s]`
    pin "boot.R", localAnchor = bootAnchor, pinStart = Tick(88800), pinEnd = apexDuration
    pin "boot.L", localAnchor = bootAnchor, pinStart = Tick(88800), pinEnd = apexDuration
    # Center-of-mass weight shift while upper torso & arms unfold
    sway stanceSway, blendInStart = Tick(88800), blendInEnd = Tick(105600),
         blendOutStart = Tick(168000), blendOutEnd = Tick(192000), gain = 1.0'f32
    # Heavy-weight suspension & landing impacts synced to `apex_sound.nim`
    weightHit "brake_squat", Tick(50880), sagMeters = 0.055'f32, pitchNodDeg = 2.6'f32,
              freqHz = 2.8'f32, damping = 0.54'f32, impulse = 1.6'f32, supportPart = "arm.R"
    weightHit "boot_plant", Tick(88800), sagMeters = 0.075'f32, pitchNodDeg = 2.2'f32,
              freqHz = 2.4'f32, damping = 0.50'f32, impulse = 2.2'f32, supportPart = "boot.R"
    weightHit "lock_in", Tick(184800), sagMeters = 0.035'f32, pitchNodDeg = 1.2'f32,
              freqHz = 3.2'f32, damping = 0.58'f32, impulse = 1.2'f32, supportPart = "boot.L"

# ---------------------------------------------------------------------------
# 3. Exposed Inner Mechanical Skeleton, Armor Accents & Racing-Helmet Head
# ---------------------------------------------------------------------------

proc apexInnerStyle*(showActuators = true): RigCladStyle =
  ## Dark brushed-titanium spaceframe + fluted brass hinge collars + chrome
  ## telescoping hydraulic pistons + ribbed black hydraulic hoses.
  result = defaultRigCladStyle(
    armorFinish = enamel(vec3(0.11'f32, 0.12'f32, 0.14'f32), metal = 0.86'f32, roughness = 0.28'f32).brushedStock,
    frameFinish = enamel(vec3(0.07'f32, 0.08'f32, 0.095'f32), metal = 0.88'f32, roughness = 0.30'f32).turnedSteel,
    accentFinish = leMansRedPaint(),
    hardwareFinish = enamel(vec3(0.76'f32, 0.58'f32, 0.22'f32), metal = 0.94'f32, roughness = 0.20'f32).turnedSteel,
    rodFinish = enamel(vec3(0.92'f32, 0.94'f32, 0.96'f32), metal = 0.98'f32, roughness = 0.06'f32),
    hullKind = hkBeveledBox)
  result.shellMargin = 0.014'f32
  result.bevel = 0.009'f32
  result.addFacePanels = false
  result.addFasteners = false
  result.addLouvres = false
  result.addCollars = showActuators
  result.addStruts = showActuators
  result.addHoses = showActuators
  result.hoseRibs = 18

proc emitArticulatedHand(art: var Sculpture, site: Mount, sideSign: float32,
                         titanium, darkMetal, redPaint: Finish, deployT: float32) =
  ## Sleek articulated robotic palm, crimson wrist gauntlet cuff, 4 curled fingers, and opposable thumb.
  ## Note: on `forearm`, `-Z_local` extends toward the wrist/hand!
  if deployT <= 0.02'f32:
    return
  let sgn = if sideSign >= 0'f32: 1'f32 else: -1'f32
  let handRoot = site.child("hand",
    moveBy(0'f32, 0'f32, -(0.27'f32 + 0.03'f32 * deployT)) *
    yaw(radians(float32(PI))) *
    roll(radians(sgn * 0.45'f32)) *
    stretch(deployT, deployT, deployT))
  # Sleek crimson forearm bracer & wrist gauntlet collar
  art.put(handRoot, "bracer",
          blockMesh(vec3(0.175'f32, 0.155'f32, 0.28'f32), metres(0.018'f32), 2),
          redPaint, moveBy(0'f32, 0.015'f32, -0.15'f32))
  art.put(handRoot, "gauntlet_trim",
          blockMesh(vec3(0.165'f32, 0.140'f32, 0.075'f32), metres(0.010'f32), 2),
          titanium, moveBy(0'f32, 0.005'f32, -0.02'f32))
  # Brushed-titanium palm core
  art.put(handRoot, "palm",
          blockMesh(vec3(0.125'f32, 0.070'f32, 0.115'f32), metres(0.010'f32), 2),
          titanium, moveBy(0'f32, 0'f32, 0.055'f32))
  art.put(handRoot, "knuckle_bar",
          cylinderMesh(0.020'f32, 0.122'f32, sides = 14),
          darkMetal, moveBy(0'f32, 0.008'f32, 0.112'f32) * roll(radians(float32(PI) * 0.5'f32)))
  # 4 articulated two-phalanx curled fingers
  let seg1 = blockMesh(vec3(0.022'f32, 0.022'f32, 0.068'f32), metres(0.004'f32), 1)
  let seg2 = blockMesh(vec3(0.018'f32, 0.018'f32, 0.056'f32), metres(0.004'f32), 1)
  for fi in 0 .. 3:
    let fx = (-0.045'f32 + float32(fi) * 0.030'f32) * sgn
    let curl = 0.44'f32 + float32(fi) * 0.08'f32
    let fBase = handRoot.child("finger_" & $fi,
      moveBy(fx, 0.004'f32, 0.115'f32) * pitch(radians(curl)))
    art.put(fBase, "proximal", seg1, darkMetal, moveBy(0'f32, 0'f32, 0.034'f32))
    let fTip = fBase.child("distal_joint", moveBy(0'f32, 0'f32, 0.066'f32) * pitch(radians(0.68'f32)))
    art.put(fTip, "distal", seg2, titanium, moveBy(0'f32, 0'f32, 0.028'f32))
  # Opposable thumb on medial side
  let thBase = handRoot.child("thumb",
    moveBy(-sgn * 0.068'f32, -0.018'f32, 0.058'f32) *
    yaw(radians(sgn * 0.42'f32)) * pitch(radians(0.32'f32)))
  art.put(thBase, "seg1", blockMesh(vec3(0.026'f32, 0.024'f32, 0.062'f32), metres(0.005'f32), 1),
          titanium, moveBy(0'f32, 0'f32, 0.031'f32))
  art.put(thBase, "seg2", blockMesh(vec3(0.022'f32, 0.020'f32, 0.048'f32), metres(0.004'f32), 1),
          darkMetal, moveBy(0'f32, -0.008'f32, 0.072'f32) * pitch(radians(0.45'f32)))

proc emitBootArmor(art: var Sculpture, bootMount: Mount, bootSize: Vec3, sideSign: float32,
                   titanium, darkMetal, rubber, redPaint: Finish, deployT: float32) =
  ## Armored supercar boot sole resting dead-flat on `y = 0.000 m` (after 180 deg flip,
  ## `+Y_local` is DOWN touching tarmac and `-Z_local` is FORWARD toe!).
  if deployT <= 0.05'f32:
    return
  let sgn = if sideSign >= 0'f32: 1'f32 else: -1'f32
  let hy = bootSize[1] * 0.5'f32 # +hy touches y = 0.000 m exactly!
  # Wide vulcanized tread sole pad strictly flush at `+hy`
  art.put(bootMount, "boot_sole_tread",
          blockMesh(vec3(bootSize[0] * 1.08'f32, 0.036'f32, bootSize[2] * 1.24'f32), metres(0.006'f32), 2),
          rubber, moveBy(0'f32, hy - 0.018'f32, -0.04'f32 * deployT))
  # Sleek angled crimson armored toe-cap
  art.put(bootMount, "boot_toe_armor",
          blockMesh(vec3(bootSize[0] * 0.94'f32, 0.095'f32, 0.24'f32), metres(0.018'f32), 2),
          redPaint, moveBy(0'f32, hy - 0.082'f32, -bootSize[2] * 0.44'f32 - 0.04'f32 * deployT))
  # Rear stabilizing heel spur
  art.put(bootMount, "boot_heel_spur",
          blockMesh(vec3(bootSize[0] * 0.80'f32, 0.068'f32, 0.22'f32), metres(0.010'f32), 2),
          darkMetal, moveBy(0'f32, hy - 0.034'f32, bootSize[2] * 0.44'f32))
  # Outer titanium ankle stirrup
  art.put(bootMount, "ankle_guard",
          blockMesh(vec3(0.048'f32, 0.12'f32, 0.18'f32), metres(0.008'f32), 2),
          titanium, moveBy(sgn * (bootSize[0] * 0.54'f32), hy - 0.10'f32, 0.01'f32))

proc emitLegArmorDetail(art: var Sculpture, legMount: Mount, sideSign: float32,
                        titanium, darkMetal, redPaint, brassMat: Finish, deployT: float32) =
  ## Sculpted motorsport thigh guard, beveled crimson knee cap, and dark-titanium front shin
  ## greave so the legs read as engineered supercar mecha limbs from the front hero angle!
  ## Note: on standing `leg`, `+Z_local` is UP (hip), `-Z_local` is DOWN (ankle), `-Y_local` is FORWARD (+Z_world)!
  if deployT <= 0.10'f32:
    return
  let sgn = if sideSign >= 0'f32: 1'f32 else: -1'f32
  let sc = smoothstep(0.10'f32, 0.85'f32, deployT)
  let detail = legMount.child("armor", stretch(sc, sc, sc))
  # Sculpted titanium upper thigh armor plate (front & outer)
  art.put(detail, "thigh_front",
          blockMesh(vec3(0.24'f32, 0.085'f32, 0.46'f32), metres(0.016'f32), 2),
          titanium, moveBy(0'f32, -0.115'f32, 0.34'f32))
  art.put(detail, "thigh_accent",
          blockMesh(vec3(0.16'f32, 0.045'f32, 0.34'f32), metres(0.010'f32), 2),
          redPaint, moveBy(sgn * 0.04'f32, -0.150'f32, 0.36'f32))
  # Sculpted Mark IV Red armored knee-cap with brass side pivot bolts
  art.put(detail, "knee_cap",
          blockMesh(vec3(0.26'f32, 0.11'f32, 0.22'f32), metres(0.020'f32), 2),
          redPaint, moveBy(0'f32, -0.155'f32, 0.04'f32))
  art.put(detail, "knee_bolt",
          cylinderMesh(0.032'f32, 0.31'f32, sides = 16),
          brassMat, moveBy(0'f32, -0.02'f32, 0.04'f32) * roll(radians(float32(PI) * 0.5'f32)))
  # Angled dark-carbon & titanium front shin greave tapering smoothly down to the boot instep
  art.put(detail, "shin_greave",
          blockMesh(vec3(0.24'f32, 0.080'f32, 0.50'f32), metres(0.016'f32), 2),
          darkMetal, moveBy(0'f32, -0.130'f32, -0.34'f32) * pitch(radians(-0.08'f32)))
  art.put(detail, "shin_crest",
          blockMesh(vec3(0.085'f32, 0.048'f32, 0.42'f32), metres(0.010'f32), 2),
          redPaint, moveBy(0'f32, -0.168'f32, -0.32'f32))

proc emitApexHelmetHead(art: var Sculpture, torsoMount: Mount, tSec: float32,
                        redPaint, silverMat, titaniumMat, darkMetal, brassMat, rodMat: Finish) =
  ## Sleek crimson-and-silver racing-helmet head with glowing ice-blue optics rising out
  ## of the upper torso collar (`facePosZ` of `torso` = UP when standing!) via `emitFaceSlide`.
  if tSec < 2.90'f32:
    return
  let visorPower = smoothstep(3.74'f32, 3.94'f32, tSec)
  let opticGlow = enamel(
    vec3(0.18'f32, 0.82'f32, 1.0'f32),
    metal = 0.08'f32, roughness = 0.08'f32, coat = 1.0'f32,
    glow = vec3(0.95'f32, 5.2'f32, 8.2'f32) * (0.18'f32 + 0.82'f32 * visorPower))

  # On standing `torso` (rotated +84 deg around -X):
  #   +Z_local = UP (+Y_world), -Y_local = FORWARD (+Z_world), +X_local = RIGHT (+X_world)!
  let neckHost = makeBox([0'f32, -0.02'f32, 0.34'f32], [0.28'f32, 0.22'f32, 0.34'f32], "neck_bay")
  let (slideMount, slideBox, _) = art.emitFaceSlide(
    torsoMount, neckHost, facePosZ, apexHeadSlide, seconds(tSec),
    vec3(0.26'f32, 0.28'f32, 0.28'f32), rodMat, brassMat, name = "apex_head")

  # Re-orient head local frame so +Y is UP and +Z is FORWARD (undoing torso's -84 deg pitch!)
  let sc = slideBox.center
  let headSite = slideMount.child("helmet",
    moveBy(sc[0], sc[1], sc[2]) * pitch(radians(degToRad(84.0'f32))))
  let headBox = makeBox([0'f32, 0.02'f32, 0'f32], [0.27'f32, 0.30'f32, 0.29'f32], "helmet_core")

  # Muscular armored neck collar & twin throat hydraulics (no skinny exposed stilts!)
  art.put(headSite, "neck_collar",
          cylinderMesh(0.115'f32, 0.14'f32, sides = 20),
          darkMetal, moveBy(0'f32, -0.17'f32, 0'f32))
  art.put(headSite, "neck_ring",
          torus(0.125'f32, 0.018'f32, sides = 24, slices = 8),
          titaniumMat, moveBy(0'f32, -0.12'f32, 0'f32))

  # Sculpted Mark IV Red clearcoat racing-helmet dome
  spatialAssembly art, headSite, headBox:
    bevel = 0.018
    tapered facePosY, redPaint, scaleU = 0.72, scaleV = 0.78

  # Aggressive dark-gunmetal recessed eye socket + brow hood
  art.put(headSite, "visor_recess",
          blockMesh(vec3(0.20'f32, 0.075'f32, 0.055'f32), metres(0.008'f32), 2),
          darkMetal, moveBy(0'f32, 0.032'f32, 0.132'f32))
  art.put(headSite, "brow_hood",
          blockMesh(vec3(0.24'f32, 0.048'f32, 0.115'f32), metres(0.012'f32), 2),
          redPaint, moveBy(0'f32, 0.088'f32, 0.122'f32) * pitch(radians(0.22'f32)))

  # Sharp central silver & crimson Le Mans aerodynamic helmet crest fin
  art.put(headSite, "helmet_crest_main",
          blockMesh(vec3(0.056'f32, 0.11'f32, 0.26'f32), metres(0.010'f32), 2),
          redPaint, moveBy(0'f32, 0.175'f32, -0.01'f32) * pitch(radians(-0.22'f32)))
  art.put(headSite, "helmet_crest_silver",
          blockMesh(vec3(0.034'f32, 0.082'f32, 0.14'f32), metres(0.006'f32), 2),
          silverMat, moveBy(0'f32, 0.155'f32, 0.075'f32) * pitch(radians(-0.14'f32)))

  # Sculpted titanium/silver race-mask faceplate & crimson chin guard
  art.put(headSite, "faceplate",
          blockMesh(vec3(0.135'f32, 0.088'f32, 0.065'f32), metres(0.012'f32), 2),
          silverMat, moveBy(0'f32, -0.048'f32, 0.128'f32))
  art.put(headSite, "chin_guard",
          blockMesh(vec3(0.084'f32, 0.046'f32, 0.064'f32), metres(0.010'f32), 2),
          redPaint, moveBy(0'f32, -0.102'f32, 0.136'f32))

  # Twin razor-sharp swept glowing ice-blue optics + sculpted red cheek guards & silver ear-fins
  for sIdx, sgn in [-1'f32, 1'f32]:
    art.put(headSite, "optic_" & $sIdx,
            blockMesh(vec3(0.074'f32, 0.022'f32, 0.024'f32), metres(0.004'f32), 1),
            opticGlow,
            moveBy(sgn * 0.052'f32, 0.030'f32, 0.156'f32) *
            roll(radians(sgn * 0.20'f32)) * yaw(radians(-sgn * 0.14'f32)))
    art.put(headSite, "cheek_guard_" & $sIdx,
            blockMesh(vec3(0.048'f32, 0.175'f32, 0.195'f32), metres(0.012'f32), 2),
            redPaint, moveBy(sgn * 0.132'f32, -0.015'f32, 0.025'f32) * yaw(radians(-sgn * 0.12'f32)))
    art.put(headSite, "ear_pod_" & $sIdx,
            cylinderMesh(0.044'f32, 0.042'f32, sides = 18),
            titaniumMat, moveBy(sgn * 0.155'f32, 0.02'f32, -0.01'f32) *
                         roll(radians(float32(PI) * 0.5'f32)))
    art.put(headSite, "ear_fin_" & $sIdx,
            blockMesh(vec3(0.016'f32, 0.18'f32, 0.048'f32), metres(0.004'f32), 1),
            silverMat, moveBy(sgn * 0.168'f32, 0.115'f32, -0.035'f32) *
                       pitch(radians(-0.32'f32)) * roll(radians(-sgn * 0.12'f32)))

# ---------------------------------------------------------------------------
# 4. Complete Modular Class-A Ford GT + Skeleton Emitter (`emitApexGt`)
# ---------------------------------------------------------------------------

proc emitApexGt*(art: var Sculpture, site: Mount, take: RigidTake,
                 gp: GroundedRigPlan, t: Tick,
                 glassMat = autoGlassFinish()): GroundedSample {.discardable.} =
  ## Emit APEX-GT at tick `t`:
  ## - Exact `solveGroundedPose` grounding (`0.0 mm` hover, `< 0.5 mm` boot pin drift)
  ## - Dark brushed-titanium inner skeleton, fluted brass hinge collars, live chrome
  ##   telescoping hydraulic struts, and ribbed hydraulic hoses (`cladPoseTable`)
  ## - ALL 10 Class-A Catmull-Clark Ford GT emitters + 4 spinning 10-spoke BBS wheels
  ##   attached via exact inverse rest-pose `moveBy(-carrierRestCenter)` so at `t = 0.0 s`
  ##   the vehicle is 100.000% identical to our approved 163k-tri Class-A Ford GT!
  let spec = fordGtSpec()
  let tSec = float32(int64(t)) / 48000.0'f32
  result = solveGroundedPose(gp, apexRig, take, t, apexUpperBody)
  let poses = result.poses

  let redPaint = leMansRedPaint()
  let darkTrim = carbonTrimFinish()
  let chromeMat = exhaustChromeFinish()
  let tireMat = tireRubberFinish()
  let rimMat = forgedAlloyFinish()
  let rotorMat = brakeRotorFinish()
  let caliperMat = caliperRedFinish()
  let titaniumMat = enamel(vec3(0.24'f32, 0.26'f32, 0.29'f32), metal = 0.90'f32, roughness = 0.24'f32).brushedStock
  let silverMat = enamel(vec3(0.76'f32, 0.78'f32, 0.82'f32), metal = 0.95'f32, roughness = 0.16'f32).brushedStock
  let brassMat = enamel(vec3(0.76'f32, 0.58'f32, 0.22'f32), metal = 0.94'f32, roughness = 0.20'f32).turnedSteel

  # 1) Exposed inner mechanical chassis skeleton, hinge collars, chrome hydraulic pistons & hoses.
  let openMech = tSec >= 1.15'f32
  let trRoot = site.child("apex_gt", identity[Local, Local]())
  let pieceStart = art.pieces.len
  var cladOverrides = initRigDressOverrides()
  # Skip inner physics box on `chest` and `wing` (the Class-A hood/nose & GT40 doors are the armor!)
  cladOverrides.skipParts.incl("chest")
  cladOverrides.skipParts.incl("wing.L")
  cladOverrides.skipParts.incl("wing.R")
  art.cladPoseTable(trRoot, apexRig, poses, apexInnerStyle(showActuators = openMech), cladOverrides)
  # Replace automatic under-sole `boot` struts/hoses with proper instep-mounted ankle pistons & hoses.
  if openMech:
    var writeIdx = pieceStart
    for ri in pieceStart ..< art.pieces.len:
      let pid = art.pieces[ri].id.string
      if ("/strut_" in pid or "/hose_" in pid) and "_boot." in pid:
        continue
      if writeIdx != ri:
        art.pieces[writeIdx] = art.pieces[ri]
      inc writeIdx
    art.pieces.setLen(writeIdx)
    let hoseMat = enamel(vec3(0.05'f32, 0.055'f32, 0.06'f32), metal = 0.08'f32, roughness = 0.52'f32)
    for sgn in [-1'f32, 1'f32]:
      let tag = if sgn > 0'f32: ".R" else: ".L"
      let legPose = poses[apexRig.partIndex("leg" & tag)]
      let bootPose = poses[apexRig.partIndex("boot" & tag)]
      let shinLug = posePoint(legPose, vec3(sgn * 0.12'f32, -0.10'f32, -0.34'f32))
      let instepLug = posePoint(bootPose, vec3(sgn * 0.12'f32, -0.07'f32, -0.10'f32))
      art.emitTelescopingStrut(trRoot, "ankle_strut" & tag,
                               shinLug, instepLug, restLength = 0.42'f32, rodRadius = 0.015'f32,
                               barrelFinish = darkTrim, rodFinish = chromeMat, collarFinish = brassMat)
      let hoseA = posePoint(legPose, vec3(-sgn * 0.11'f32, 0.08'f32, -0.44'f32))
      let hoseB = posePoint(bootPose, vec3(-sgn * 0.11'f32, -0.05'f32, 0.06'f32))
      let bowDir = poseDir(legPose, vec3(-sgn * 0.4'f32, 1.0'f32, 0.0'f32))
      art.emitServiceHoseLink(trRoot, "ankle_hose" & tag,
                              hoseA, hoseB, bowDir, stockLength = 0.52'f32, radius = 0.014'f32,
                              hoseFinish = hoseMat, fittingFinish = brassMat, ribs = 16)

  template carrierRestMount(partName: string, extraXform: Pose): Mount =
    let idx = apexRig.partIndex(partName)
    let rc = apexRig.parts[idx].center
    trRoot.child(partName & "_body",
      poses[idx] * moveBy(-rc[0], -rc[1], -rc[2]) * extraXform)

  # Smooth transformation choreography envelopes (strictly 0.0 at t <= 1.14 s!)
  let sLeg   = smoothstep(1.15'f32, 1.85'f32, tSec)
  let sTorso = smoothstep(1.35'f32, 2.85'f32, tSec)
  let sChest = smoothstep(1.85'f32, 3.35'f32, tSec)
  let sArm   = smoothstep(1.85'f32, 3.45'f32, tSec)
  let sHand  = smoothstep(2.45'f32, 3.45'f32, tSec)
  let sWing  = smoothstep(2.25'f32, 3.20'f32, tSec)

  let travelM = 5.5'f32 + apexApproachZ(tSec)
  let frontSpinRad = travelM / spec.frontTireRadius
  let rearSpinRad = travelM / spec.rearTireRadius

  # 2) CHASSIS (Pelvis/Waist) + TORSO (Upright Spine + Cockpit + Greenhouse + V8 Engine Bay + Clamshell)
  let chassisIdx = apexRig.partIndex("chassis")
  let torsoIdx = apexRig.partIndex("torso")
  let chassisMount = trRoot.child("chassis_frame", poses[chassisIdx])
  let torsoMount = trRoot.child("torso_frame", poses[torsoIdx])
  let chassisRest = carrierRestMount("chassis", identity[Local, Local]())

  if tSec < 1.25'f32:
    art.put(chassisRest, "underpan", fordGtUnderpan(), darkTrim)

  # Cockpit, Greenhouse, 5.4L Supercharged V8 Engine Bay & Fastback Clamshell ride on upright `torso`
  # and tuck compactly onto the upper dorsal pack (leaving open athletic gap between the thighs!).
  let torsoCoreRest = carrierRestMount("torso",
    moveBy(0'f32, 0.34'f32 * sTorso, 0.44'f32 * sTorso))
  art.emitFordGtCockpit(torsoCoreRest, darkTrim = darkTrim)
  art.emitFordGtGreenhouse(torsoCoreRest, redPaint = redPaint, darkTrim = darkTrim, glassMat = glassMat)

  let engShift = moveBy(0'f32, 0.42'f32 * sTorso, 1.84'f32 * sTorso)
  let torsoEngRest = carrierRestMount("torso", engShift)
  art.emitFordGtEngineBay(torsoEngRest, darkTrim = darkTrim)
  art.emitFordGtClamshell(torsoEngRest, redPaint = redPaint, darkTrim = darkTrim, glassMat = glassMat)

  # Sculpted athletic pelvis skirt, V-tapered ab plates & titanium collar armor (visible once standing!)
  if sLeg > 0.08'f32:
    let scP = smoothstep(0.08'f32, 0.85'f32, sLeg)
    let pDetail = chassisMount.child("pelvis_detail", stretch(scP, scP, scP))
    art.put(pDetail, "hip_block",
            blockMesh(vec3(0.64'f32, 0.24'f32, 0.36'f32), metres(0.022'f32), 2),
            titaniumMat, moveBy(0'f32, -0.02'f32, -0.04'f32))
    art.put(pDetail, "codpiece",
            blockMesh(vec3(0.24'f32, 0.28'f32, 0.18'f32), metres(0.020'f32), 2),
            redPaint, moveBy(0'f32, -0.06'f32, 0.16'f32))
    for sIdx, sgn in [-1'f32, 1'f32]:
      art.put(pDetail, "hip_skirt_" & $sIdx,
              blockMesh(vec3(0.22'f32, 0.22'f32, 0.28'f32), metres(0.016'f32), 2),
              darkTrim, moveBy(sgn * 0.28'f32, -0.04'f32, 0.06'f32) * roll(radians(-sgn * 0.16'f32)))
  if sTorso > 0.10'f32:
    let scT = smoothstep(0.10'f32, 0.85'f32, sTorso)
    let abDetail = torsoMount.child("ab_detail", stretch(scT, scT, scT))
    # Layered titanium robotic abs bridging waist to twin-stripe hood chest
    for row in 0 .. 2:
      let wz = -0.28'f32 + float32(row) * 0.13'f32
      let ww = 0.38'f32 + float32(row) * 0.06'f32
      art.put(abDetail, "ab_plate_" & $row,
              blockMesh(vec3(ww, 0.12'f32, 0.10'f32), metres(0.012'f32), 2),
              titaniumMat, moveBy(0'f32, -0.10'f32, wz))
    # Broad muscular shoulder yoke spanning `x = ±0.64 m` at top of torso!
    art.put(abDetail, "shoulder_yoke",
            blockMesh(vec3(1.16'f32, 0.22'f32, 0.20'f32), metres(0.020'f32), 2),
            darkTrim, moveBy(0'f32, -0.02'f32, 0.34'f32))

  # 3) CHEST: Vented Twin-Stripe Hood + Rounded Ford GT Nose with Blue Ford Oval!
  # Perched cleanly below the helmet collar (`y = 1.72 .. 2.46 m`) with twin stripes continuous!
  let hoodShift = moveBy(0'f32, -0.14'f32 * sChest, 0.08'f32 * sChest)
  let noseShift = moveBy(0'f32, -0.02'f32 * sChest, -0.16'f32 * sChest)
  let chestHoodRest = carrierRestMount("chest", hoodShift)
  let chestNoseRest = carrierRestMount("chest", noseShift)
  art.emitFordGtHood(chestHoodRest, redPaint = redPaint, darkTrim = darkTrim)
  art.emitFordGtNose(chestNoseRest, redPaint = redPaint, darkTrim = darkTrim)

  # 4) LEGS, BOOTS, ARMS, FOREARMS & DOOR-WINGS (Mirrored Starboard / Port)
  for sgn in [-1'f32, 1'f32]:
    let tag = if sgn > 0'f32: ".R" else: ".L"
    let legName = "leg" & tag
    let bootName = "boot" & tag
    let armName = "arm" & tag
    let forearmName = "forearm" & tag
    let wingName = "wing" & tag

    # 4a) LEG: Rear Quarter Haunch + Ruby Ring Taillight + Rear 19" 10-Spoke BBS Wheel + Mecha Leg Armor
    let legIdx = apexRig.partIndex(legName)
    let legMount = trRoot.child(legName & "_detail", poses[legIdx])
    # Slide rear haunch snugly onto outer calf/thigh & keep lowest rear bumper well clear of tarmac!
    let rqShift = moveBy(-sgn * 0.04'f32 * sLeg, 0.06'f32 * sLeg, 0.36'f32 * sLeg)
    let rwShift = moveBy(-sgn * 0.08'f32 * sLeg, 0.06'f32 * sLeg, 0.22'f32 * sLeg)
    let legRqRest = carrierRestMount(legName, rqShift)
    let legWheelRest = carrierRestMount(legName, rwShift)
    art.emitFordGtRearQuarter(legRqRest, sideSign = sgn, redPaint = redPaint,
                              darkTrim = darkTrim, glassMat = glassMat,
                              bumperPose = moveBy(0,0,0.080*sLeg))
    let rWheelSite = legWheelRest.child("wheel_R" & (if sgn > 0'f32: "R" else: "L"),
      moveBy(sgn * spec.rearHalfTrack, spec.rearTireRadius, spec.rearAxleZ))
    art.addAutoWheel(rWheelSite, "assy",
                     outerR = spec.rearTireRadius, width = spec.rearTireWidth, sideSign = sgn,
                     tireMat = tireMat, rimMat = rimMat, rotorMat = rotorMat,
                     caliperMat = caliperMat, wheelAngleRad = rearSpinRad)
    art.emitLegArmorDetail(legMount, sgn, titaniumMat, darkTrim, redPaint, brassMat, sLeg)

    # 4b) BOOT: Split Venturi Diffuser Half + Rolled Stainless Exhaust Tip + Flat Armored Sole
    let bootIdx = apexRig.partIndex(bootName)
    let bootMount = trRoot.child(bootName & "_armor", poses[bootIdx])
    let bootRest = carrierRestMount(bootName, identity[Local, Local]())
    art.emitFordGtDiffuserHalf(bootRest, sideSign = sgn, darkTrim = darkTrim, chromeMat = chromeMat)
    art.emitBootArmor(bootMount, apexRig.parts[bootIdx].size, sgn,
                      titaniumMat, darkTrim, tireMat, redPaint, sLeg)

    # 4c) ARM: Pontoon Front Fender + Flush Clear-Glass Headlight + Front 18" BBS Wheel on Broad Shoulders!
    # On standing `arm`: `+Z_local` = UP toward shoulder, `-Z_local` = DOWN toward elbow, `-Y_local` = FORWARD!
    let armIdx = apexRig.partIndex(armName)
    let armMount = trRoot.child(armName & "_bicep", poses[armIdx])
    # Sculpted crimson shoulder pauldron & dark bicep actuator visible under the front fender
    if sArm > 0.10'f32:
      let scA = smoothstep(0.10'f32, 0.85'f32, sArm)
      let aDet = armMount.child("bicep_armor", stretch(scA, scA, scA))
      art.put(aDet, "shoulder_cap",
              blockMesh(vec3(0.28'f32, 0.24'f32, 0.26'f32), metres(0.024'f32), 2),
              redPaint, moveBy(sgn * 0.14'f32, 0'f32, 0.24'f32))
      art.put(aDet, "bicep_sleeve",
              cylinderMesh(0.095'f32, 0.42'f32, sides = 16),
              titaniumMat, moveBy(sgn * 0.08'f32, 0'f32, -0.06'f32) * pitch(radians(float32(PI) * 0.5'f32)))

    # Slide front fender & 18" BBS wheel neatly onto the broad outer shoulder (`x ~ ±0.98 m, y ~ 2.25 m`)!
    let fenderPivot = vec3(sgn * 0.72'f32, 0.50'f32, 1.36'f32)
    let fenderShift =
      moveBy(sgn * 0.16'f32 * sArm, 0.08'f32 * sArm, -0.82'f32 * sArm) *
      moveBy(fenderPivot[0], fenderPivot[1], fenderPivot[2]) *
      roll(radians(-sgn * 0.18'f32 * sArm)) *
      yaw(radians(sgn * 0.14'f32 * sArm)) *
      moveBy(-fenderPivot[0], -fenderPivot[1], -fenderPivot[2])
    let fWheelShift =
      moveBy(sgn * 0.08'f32 * sArm, 0.04'f32 * sArm, -0.78'f32 * sArm)
    let armFenderRest = carrierRestMount(armName, fenderShift)
    let armWheelRest = carrierRestMount(armName, fWheelShift)
    art.emitFordGtFrontFender(armFenderRest, sideSign = sgn, redPaint = redPaint,
                              darkTrim = darkTrim, glassMat = glassMat)
    let fWheelSite = armWheelRest.child("wheel_F" & (if sgn > 0'f32: "R" else: "L"),
      moveBy(sgn * spec.frontHalfTrack, spec.frontTireRadius, spec.frontAxleZ))
    art.addAutoWheel(fWheelSite, "assy",
                     outerR = spec.frontTireRadius, width = spec.frontTireWidth, sideSign = sgn,
                     tireMat = tireMat, rimMat = rimMat, rotorMat = rotorMat,
                     caliperMat = caliperMat, wheelAngleRad = frontSpinRad)

    # 4d) FOREARM: Brushed-Titanium Skeletal Forearm + Crimson Bracer + Articulated Robotic Hand
    let forearmIdx = apexRig.partIndex(forearmName)
    let forearmMount = trRoot.child(forearmName & "_hand", poses[forearmIdx])
    art.emitArticulatedHand(forearmMount, sgn, titaniumMat, darkTrim, redPaint, sHand)

    # 4e) WING: Iconic Mark IV Red GT40 Roof-Cutout Door + Mirror + White Rocker Stripe!
    # Sweeps cleanly BEHIND the back (`+Y_torso = -Z_world`), UPWARD (`+Z_torso = +Y_world`),
    # and OUTWARD (`±X`) like classic Bumblebee/Jazz swept crimson door-wings!
    let doorPivot = vec3(sgn * 0.78'f32, 0.54'f32, 0.10'f32)
    let wingFlare =
      if sWing > 1e-4'f32:
        moveBy(sgn * 0.48'f32 * sWing, 0.62'f32 * sWing, 0.66'f32 * sWing) *
        moveBy(doorPivot[0], doorPivot[1], doorPivot[2]) *
        yaw(radians(sgn * 0.68'f32 * sWing)) *
        roll(radians(-sgn * 0.58'f32 * sWing)) *
        pitch(radians(0.42'f32 * sWing)) *
        moveBy(-doorPivot[0], -doorPivot[1], -doorPivot[2])
      else:
        identity[Local, Local]()
    let wingRest = carrierRestMount(wingName, wingFlare)
    art.emitFordGtDoor(wingRest, sideSign = sgn, redPaint = redPaint,
                       darkTrim = darkTrim, glassMat = glassMat)

  # 5) RACING-HELMET HEAD (`emitFaceSlide` on `torso`'s upper collar!)
  art.emitApexHelmetHead(torsoMount, tSec, redPaint, silverMat, titaniumMat, darkTrim, brassMat, chromeMat)

# ---------------------------------------------------------------------------
# 5. Sunlit Racetrack / Tarmac Paddock Set (Inspired by Photos #3 & #4!)
# ---------------------------------------------------------------------------

proc emitRacetrackPaddock*(art: var Sculpture, site: Mount) =
  ## Sunlit motorsport paddock lane matching Photos #3 & #4:
  ## - Crisp painted white pit-lane boundary stripes & staging-box marks
  ## - Alternating red-and-white FIA racetrack curbing (`x = -5.15 m`)
  ## - Sunlit green grass verge + galvanized steel & timber trackside guardrail
  ## - Low sunlit cream-stucco paddock hangar/garage with horizontal charcoal
  ##   architectural band, crimson accent stripe, and corrugated white roll-up bay doors!
  let setRoot = site.child("racetrack_paddock", identity[Local, Local]())

  let laneWhite = enamel(vec3(0.84'f32, 0.84'f32, 0.82'f32), metal = 0.0'f32, roughness = 0.68'f32)
  let curbRed   = enamel(vec3(0.56'f32, 0.036'f32, 0.024'f32), metal = 0.02'f32, roughness = 0.64'f32)
  let grassMat  = enamel(vec3(0.11'f32, 0.24'f32, 0.055'f32), metal = 0.0'f32, roughness = 0.90'f32).sandCast
  let grassAlt  = enamel(vec3(0.14'f32, 0.28'f32, 0.068'f32), metal = 0.0'f32, roughness = 0.90'f32).sandCast
  let railSteel = enamel(vec3(0.58'f32, 0.60'f32, 0.63'f32), metal = 0.82'f32, roughness = 0.34'f32).brushedStock
  let timberPost = enamel(vec3(0.24'f32, 0.16'f32, 0.10'f32), metal = 0.0'f32, roughness = 0.78'f32)
  let stuccoMat = enamel(vec3(0.76'f32, 0.72'f32, 0.65'f32), metal = 0.0'f32, roughness = 0.82'f32).sandCast
  let fasciaDark = enamel(vec3(0.08'f32, 0.09'f32, 0.11'f32), metal = 0.18'f32, roughness = 0.44'f32)
  let bayDoorWhite = enamel(vec3(0.80'f32, 0.81'f32, 0.82'f32), metal = 0.14'f32, roughness = 0.42'f32)
  let jambDark  = enamel(vec3(0.04'f32, 0.045'f32, 0.052'f32), metal = 0.20'f32, roughness = 0.62'f32)

  # 1) Painted white paddock lane lines (flush 2 mm above tarmac -> zero z-fighting)
  art.put(setRoot, "pit_lane_edge_line",
          blockMesh(vec3(0.16'f32, 0.004'f32, 58.0'f32), metres(0.001'f32), 1),
          laneWhite, moveBy(-4.45'f32, 0.002'f32, -8.0'f32))
  art.put(setRoot, "pit_lane_outer_line",
          blockMesh(vec3(0.14'f32, 0.004'f32, 58.0'f32), metres(0.001'f32), 1),
          laneWhite, moveBy(2.85'f32, 0.002'f32, -8.0'f32))
  art.put(setRoot, "pit_stop_bar",
          blockMesh(vec3(2.80'f32, 0.004'f32, 0.16'f32), metres(0.001'f32), 1),
          laneWhite, moveBy(0.0'f32, 0.002'f32, 2.48'f32))

  # 2) Alternating red-and-white FIA racetrack curbing along `x = -5.15 m`
  let curbBlock = beveledBoxMesh(makeBox([0'f32, 0.028'f32, 0'f32], [0.76'f32, 0.056'f32, 1.18'f32], "curb"), 0.012'f32)
  for k in 0 ..< 44:
    let cz = -34.0'f32 + float32(k) * 1.20'f32
    let fin = if (k mod 2) == 0: curbRed else: laneWhite
    art.put(setRoot.child("fia_curb_" & $k, moveBy(-5.15'f32, 0'f32, cz)), "block", curbBlock, fin)

  # 3) Sunlit green grass verge with subtle mowed paddock stripes (`x in [-11.5, -5.55]`)
  let grassStrip = beveledBoxMesh(makeBox([0'f32, 0.012'f32, 0'f32], [5.95'f32, 0.024'f32, 2.40'f32], "turf"), 0.004'f32)
  for k in 0 ..< 24:
    let gz = -34.0'f32 + float32(k) * 2.40'f32
    let gFin = if (k mod 2) == 0: grassMat else: grassAlt
    art.put(setRoot.child("grass_verge_" & $k, moveBy(-8.52'f32, 0'f32, gz)), "turf", grassStrip, gFin)

  # 4) Trackside steel/timber guardrail (`x = -6.75 m`)
  let postM = beveledBoxMesh(makeBox([0'f32, 0.42'f32, 0'f32], [0.11'f32, 0.84'f32, 0.11'f32], "post"), 0.008'f32)
  for k in 0 ..< 22:
    let pz = -34.0'f32 + float32(k) * 2.60'f32
    art.put(setRoot.child("guard_post_" & $k, moveBy(-6.85'f32, 0'f32, pz)), "post", postM, timberPost)
  for rIdx, ry in [0.40'f32, 0.64'f32]:
    art.put(setRoot, "guard_rail_" & $rIdx,
            blockMesh(vec3(0.06'f32, 0.14'f32, 56.0'f32), metres(0.012'f32), 2),
            railSteel, moveBy(-6.75'f32, ry, -7.0'f32))

  # 5) Low sunlit cream-stucco paddock hangar/garage building (`x = -12.6 m`, Photo #3 inspired!)
  let hangar = setRoot.child("paddock_hangar", moveBy(-12.6'f32, 0'f32, -8.0'f32))
  art.put(hangar, "stucco_wall",
          beveledBoxMesh(makeBox([0'f32, 2.35'f32, 0'f32], [3.6'f32, 4.70'f32, 48.0'f32], "wall"), 0.025'f32),
          stuccoMat)
  art.put(hangar, "charcoal_fascia",
          beveledBoxMesh(makeBox([1.84'f32, 3.88'f32, 0'f32], [0.14'f32, 0.58'f32, 48.2'f32], "fascia"), 0.012'f32),
          fasciaDark)
  art.put(hangar, "crimson_accent_band",
          beveledBoxMesh(makeBox([1.85'f32, 3.52'f32, 0'f32], [0.10'f32, 0.08'f32, 48.1'f32], "stripe"), 0.006'f32),
          curbRed)
  art.put(hangar, "roof_canopy",
          beveledBoxMesh(makeBox([2.15'f32, 4.62'f32, 0'f32], [0.95'f32, 0.16'f32, 48.5'f32], "canopy"), 0.014'f32),
          fasciaDark)
  let doorBackM = blockMesh(vec3(0.10'f32, 3.12'f32, 4.40'f32), metres(0.01'f32), 1)
  let doorSlatM = blockMesh(vec3(0.045'f32, 0.28'f32, 4.18'f32), metres(0.008'f32), 1)
  for bIdx, bz in [-18.5'f32, -11.2'f32, -3.9'f32, 3.4'f32, 10.7'f32, 18.0'f32]:
    let bay = hangar.child("bay_" & $bIdx, moveBy(1.81'f32, 0'f32, bz))
    art.put(bay, "jamb", doorBackM, jambDark, moveBy(0'f32, 1.56'f32, 0'f32))
    for s in 0 ..< 9:
      let sy = 0.20'f32 + float32(s) * 0.33'f32
      art.put(bay, "slat_" & $s, doorSlatM, bayDoorWhite, moveBy(0.04'f32, sy, 0'f32))

# ---------------------------------------------------------------------------
# 6. Full Sunlit Paddock `ComposedScene` (`buildApexGtScene`)
# ---------------------------------------------------------------------------

proc buildApexGtScene*(take: RigidTake,
                       glassMat = autoGlassFinish()): ComposedScene =
  let gp = apexGrounding()
  let tarmacMat = weatheredAsphaltFinish()

  var daylight = defaultEnvClimate()
  daylight.sunDir = sunFromAngles(38'f32, 30'f32)
  daylight.sunColor = vec3(15.5'f32, 14.4'f32, 12.8'f32)
  daylight.sunDiameterDeg = 1.2'f32
  daylight.sunKelvin = 5600'f32
  daylight.skyHorizon = vec3(1.52'f32, 1.58'f32, 1.70'f32)
  daylight.skyZenith = vec3(0.06'f32, 0.18'f32, 0.54'f32)
  daylight.bounces = 3
  daylight.exposure = 0.96'f32
  daylight.bloom = 0.028'f32
  daylight.halation = 0.015'f32
  daylight.grain = 0.003'f32
  daylight.vignette = 0.14'f32
  daylight.contactRange = 0.45'f32
  daylight.entropyRadius = 0.0'f32

  let autoLook = SceneLook(
    name: "apex_gt_paddock_daylight",
    climate: checkedClimate(daylight),
    sky: automotiveDaylightSky,
    hasPrintStock: true,
    printGrade: printStock(streak = 0.10'f32, span = 0.032'f32, contrast = 1.05'f32),
  )

  let savedTake = take
  let savedGp = gp
  let savedGlass = glassMat

  result = composeScene("apex_gt"):
    look autoLook
    set:
      yard size = 240.0, finish = tarmacMat, centerZ = -2.0
    fx:
      opticalPrint printStock(streak = 0.10'f32, span = 0.032'f32, contrast = 1.05'f32)
      burst Tick(50880), ( 0.80, 0.16,  1.25), dustRadius = 0.95, dustDensity = 0.72, dustDuration = 0.95, foleyTag = "brake_smoke_R", impulse = 1.4
      burst Tick(50880), (-0.80, 0.16,  1.25), dustRadius = 0.95, dustDensity = 0.72, dustDuration = 0.95, foleyTag = "brake_smoke_L", impulse = 1.4
      burst Tick(88800), ( 0.48, 0.14,  0.05), dustRadius = 1.35, dustDensity = 1.05, dustDuration = 1.05, foleyTag = "boot_plant_R", impulse = 2.2
      burst Tick(88800), (-0.48, 0.14,  0.05), dustRadius = 1.35, dustDensity = 1.05, dustDuration = 1.05, foleyTag = "boot_plant_L", impulse = 2.2
    cameras:
      # Frame 0 (t = 0.0 s): Low automotive front-3/4 hero shot of Class-A Ford GT on sunlit paddock tarmac
      cut "t0_car",       at = sec(0.0),  eye = (3.85, 1.04, -0.55), aim = (-0.05, 0.48, -5.38), mm = 44, fstop = 5.6
      # Frame 48 (t = 2.0 s): Dynamic mid-transformation rise with boots planted in swirling tarmac dust
      cut "t1_transform", at = sec(1.30), eye = (4.85, 1.32,  5.65), aim = ( 0.00, 1.48,  0.05), mm = 30, fstop = 5.6
      # Frame 103 (t = 4.3 s): Low human eye-level (1.30 m) upward hero shot of standing APEX-GT Transformer!
      cut "t2_robot",     at = sec(3.40), eye = (3.85, 1.30,  6.35), aim = ( 0.00, 1.62,  0.05), mm = 31, fstop = 5.6
    layer:
      ex.art.emitRacetrackPaddock(root())
      discard ex.art.emitApexGt(root(), savedTake, savedGp, ctx.tick, glassMat = savedGlass)
      # Keep overhead reflection banks cleanly above the upward robot hero camera frustum (`y = 7.4 m+`)!
      let tSec = float32(int64(ctx.tick)) / 48000.0'f32
      let liftY = 2.6'f32 * smoothstep(1.15'f32, 2.20'f32, tSec)
      ex.art.addAutomotiveReflectionRig(root(), center = vec3(0'f32, liftY, apexApproachZ(tSec)))

# ---------------------------------------------------------------------------
# 7. CLI Entrypoint: Bake `apexRig` + Render 3 Hero Stills (GPU -> CPU Fallback)
# ---------------------------------------------------------------------------

when isMainModule:
  import std/[os, osproc]
  let outDir = if paramCount() >= 1: paramStr(1) else: "build/ford_gt_scene"
  createDir(outDir)
  let take = bakeRig(apexRig, outDir, name = "apex_gt")
  var hitCount = 0
  for _ in take.rigidHits: inc hitCount
  echo "Baked apexRig: ", apexRig.parts.len, " bodies, ", apexRig.hinges.len, " hinges, ",
       hitCount, " self-collision hits"

  const heroStills = [
    (frame: 0,   name: "t0_car"),
    (frame: 48,  name: "t1_transform"),
    (frame: 103, name: "t2_robot"),
  ]

  var renderedOnGpu = false
  when defined(sculptDevelopment) and defined(animWithGl):
    let gpuDir = outDir / "gpu_stills"
    for item in heroStills:
      let fDir = gpuDir / $item.frame
      if dirExists(fDir):
        removeDir(fDir)
    try:
      let gpuScene = buildApexGtScene(take, glassMat = autoSmokedGlassFinish())
      let frames = @[heroStills[0].frame, heroStills[1].frame, heroStills[2].frame]
      echo "Attempting GPU Vulkan + HIP OIDN render via renderGpuStills (`SCULPT_GPU=",
           getEnv("SCULPT_GPU", "7900 XTX"), "`)..."
      discard gpuScene.renderGpuStills(gpuDir, frames, width = 480, height = 270, samples = 20, workers = 8)
      for item in heroStills:
        let ppmPath = gpuDir / $item.frame / "01" / (align($item.frame, 4, '0') & ".ppm")
        let pngPath = outDir / (item.name & ".png")
        let rc = execShellCmd("ffmpeg -y -loglevel error -i " & quoteShell(ppmPath) & " " & quoteShell(pngPath))
        if rc != 0:
          raise newException(IOError, "ffmpeg failed converting " & ppmPath)
        echo "Rendered [GPU] ", pngPath, " (frame=", item.frame, ")"
      renderedOnGpu = true
    except CatchableError as e:
      echo "GPU Vulkan path unavailable in current environment (", e.msg, "); falling back to multi-threaded CPU .cinematic OIDN..."

  if not renderedOnGpu:
    let cpuScene = buildApexGtScene(take, glassMat = autoGlassFinish())
    let cfg = take(width = 960, samples = 20, workers = 8, height = 540).cinematic
    for item in heroStills:
      let prefix = outDir / item.name
      let rf = cpuScene.renderFrame(item.frame, cfg, outPrefix = prefix, exportPng = true)
      echo "Rendered [CPU .cinematic] ", prefix, ".png (frame=", item.frame,
           ", tris=", rf.faces, ", shot=", rf.cameraCue, ")"
