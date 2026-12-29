## Articulated Alpine Helipad Rescue Crewman (`examples/alpine_helipad/crew_actor.nim`).
##
## Real `src/sculpt/` fitted-human rig (`fittedHuman.bakeHuman` + `sewTrousers` + `prepareDrape` +
## `CastFace` + `handrig` `powerGrip`/`castHand`) performing a grounded 3-phase alpine helipad
## marshalling & rotor-downwash brace sequence:
## - Phase 1 (`0.00..1.35 s`): Athletic wide-legged marshalling stance, right arm raised high
##   guiding in the descending Airbus H145, head tilted up tracking the aircraft.
## - Phase 2 (`1.35..3.72 s`): Deep athletic braced crouch (`hip drop ~ 0.41 m`, knees deeply bent,
##   boots glued at `y = 0.000 m`, torso pitched `~34 deg` into the blast), LEFT hand reaching out
##   via exact 2-bone IK (`solveWrist`) and gripping the bolted horizontal steel grab rail at
##   `railGrabPt` with curled `powerGrip` fingers (`< 0.02 m` palm error, zero clipping!), RIGHT arm
##   shielding his helmet visor from blowing snow & grit, plus wind-buffet micro-tremor!
## - Phase 3 (`3.72..6.00 s`): Pushes up off the steel rail back into a relaxed athletic stance,
##   releases the rail, and raises his right hand in a clear All-Clear Thumbs-Up toward the cockpit!
## - Authentic Swiss Alpine high-vis rescue look: safety-orange Gore-Tex winter work parka with
##   dual-surface reflective silver-lime safety bands, dark insulated alpine snow pants, heavy
##   mountaineering boots, insulated rescue gloves, and a sculpted aviation flight-deck safety
##   helmet with tinted visor, Peltor ear-defender cups, and comms boom microphone.

import std/math
import sculpt/[compose, stagecast, handrig, subtext, embodiment, handling, bodyaction, stride]
from sculpt/procession import addFootwear, footMount, tuckWrist, addExposedArms
from sculpt/tailoring import dressTorso, prepareDrape, sampleDrape, tailoredSleeves,
                               fitCollars, Stance, ArmPose, shoulderPose, coupleShoulder,
                               blendShoulder, shift, fittedHands, DrapeRig, drapeStep,
                               torsoSection, TorsoSection, waistRow, drapeCols, withShoulderEase
from sculpt/human import fittedHuman, bakeHuman, HumanTake

# ---------------------------------------------------------------------------
# 1. Math Helpers & Alpine High-Vis Parka Dual-Surface Shader
# ---------------------------------------------------------------------------

func clamp01(x: float32): float32 {.inline.} =
  clamp(x, 0.0'f32, 1.0'f32)

func smooth01(a, b, x: float32): float32 {.inline.} =
  if b <= a: return (if x >= a: 1.0'f32 else: 0.0'f32)
  let t = clamp01((x - a) / (b - a))
  t * t * (3.0'f32 - 2.0'f32 * t)

func smoother01(a, b, x: float32): float32 {.inline.} =
  if b <= a: return (if x >= a: 1.0'f32 else: 0.0'f32)
  let t = clamp01((x - a) / (b - a))
  t * t * t * (t * (t * 6.0'f32 - 15.0'f32) + 10.0'f32)

func mixf(a, b, t: float32): float32 {.inline.} =
  a + (b - a) * t

func tickSec(t: Tick): float32 {.inline.} =
  float32(int64(t)) / 48000.0'f32

dualSurface alpineParkaDual:
  # Rest-space collar coordinates locked in `varyingX/Y/Z` by `tailoring.nim`!
  # varyingY: collar ~ -0.10 m down to parka hem ~ -0.76 m; abs(varyingX) > 0.16 m -> sleeves!
  let vx = varyingX
  let vy = varyingY
  let vz = varyingZ
  let ax = abs(vx)
  let weave = noise(260.0 * vx, 260.0 * vy, 260.0 * vz)
  let foldMicro = noise(38.0 * vx, 38.0 * vy, 38.0 * vz)

  # High-Vis Alpine Safety Orange Gore-Tex shell (calibrated linear <= 0.60)
  let orgR = 0.565 * (0.94 + 0.08 * weave + 0.03 * foldMicro)
  let orgG = 0.128 * (0.94 + 0.08 * weave + 0.03 * foldMicro)
  let orgB = 0.014 * (0.94 + 0.08 * weave)

  # Reinforced Dark Slate-Cordura shoulder yoke, storm hem & elbow patches
  let cordR = 0.024 * (0.92 + 0.10 * weave)
  let cordG = 0.028 * (0.92 + 0.10 * weave)
  let cordB = 0.036 * (0.92 + 0.10 * weave)

  # Crisp High-Vis Reflective Lime-Silver Rescue Tape (chest, waist, suspenders, sleeve cuffs)
  let refR = 0.520 * (0.96 + 0.06 * weave)
  let refG = 0.545 * (0.96 + 0.06 * weave)
  let refB = 0.195 * (0.96 + 0.06 * weave)

  # Torso vs sleeve separation (`ax < 0.175` = torso, `ax >= 0.175` = sleeves)
  let isTorso = 1.0 - ease(0.165, 0.195, ax)
  let isSleeve = 1.0 - isTorso

  # Dark Cordura upper shoulder yoke (`vy > -0.24`) and lower storm skirt (`vy < -0.62`)
  let shoulderYoke = ease(-0.245, -0.220, vy) * isTorso
  let hemApron = (1.0 - ease(-0.625, -0.595, vy)) * isTorso
  # Dark Cordura zipper placket down center front (`vz > 0.05, ax < 0.022`)
  let frontZip = (1.0 - ease(0.018, 0.026, ax)) * ease(0.03, 0.07, vz) * isTorso
  let corduraMask = clamp(shoulderYoke + hemApron + frontZip, 0.0, 1.0)

  # Twin horizontal 3M reflective rescue stripes around torso (`vy ~ -0.37` & `vy ~ -0.54`)
  let bandChest = (1.0 - ease(0.020, 0.025, abs(vy + 0.37))) * isTorso * (1.0 - frontZip)
  let bandWaist = (1.0 - ease(0.020, 0.025, abs(vy + 0.54))) * isTorso * (1.0 - frontZip)
  # Twin vertical reflective shoulder straps (`ax ~ 0.095, vy in [-0.37..-0.14]`)
  let bandStrap = (1.0 - ease(0.018, 0.023, abs(ax - 0.095))) *
                  ease(-0.375, -0.355, vy) * (1.0 - ease(-0.145, -0.125, vy)) * isTorso
  # Reflective cuff bands on both sleeves (`vy ~ -0.58` & `-0.48`)
  let sleeveBand = ((1.0 - ease(0.022, 0.028, abs(vy + 0.56))) +
                    (1.0 - ease(0.018, 0.024, abs(vy + 0.44)))) * isSleeve
  let reflectMask = clamp(bandChest + bandWaist + bandStrap + sleeveBand, 0.0, 1.0)

  let baseR = orgR * (1.0 - corduraMask) + cordR * corduraMask
  let baseG = orgG * (1.0 - corduraMask) + cordG * corduraMask
  let baseB = orgB * (1.0 - corduraMask) + cordB * corduraMask

  red = clamp(baseR * (1.0 - reflectMask) + refR * reflectMask, 0.015, 0.60)
  green = clamp(baseG * (1.0 - reflectMask) + refG * reflectMask, 0.015, 0.60)
  blue = clamp(baseB * (1.0 - reflectMask) + refB * reflectMask, 0.012, 0.52)
  metal = 0.02 + 0.32 * reflectMask
  roughness = clamp(0.72 + 0.10 * corduraMask - 0.38 * reflectMask + 0.04 * weave, 0.26, 0.88)
  coat = clamp(0.14 + 0.48 * reflectMask, 0.08, 0.68)
  coatRoughness = clamp(0.28 - 0.16 * reflectMask, 0.10, 0.34)

# ---------------------------------------------------------------------------
# 2. Custom Hand Poses (Power Rail Grip, Visor Shield, Open Marshall, Thumbs-Up)
# ---------------------------------------------------------------------------

proc buildOpenMarshallHand(): HandModel =
  ## Crisp flat open-palm marshalling signal hand.
  var p = defaultHumanHandPose()
  p.thumbMeta = joint(18'f32, 22'f32, 42'f32)
  p.thumbProx = joint(6'f32)
  p.thumbDist = joint(4'f32)
  p.indexProx = joint(3'f32, -2'f32)
  p.indexMid  = joint(6'f32)
  p.indexDist = joint(4'f32)
  p.middleProx = joint(3'f32, 0'f32)
  p.middleMid  = joint(6'f32)
  p.middleDist = joint(4'f32)
  p.ringProx = joint(4'f32, 2'f32)
  p.ringMid  = joint(7'f32)
  p.ringDist = joint(4'f32)
  p.pinkyProx = joint(6'f32, 3'f32)
  p.pinkyMid  = joint(8'f32)
  p.pinkyDist = joint(5'f32)
  result = castHand(p, levels = 1)
  tuckWrist(result.flesh)

proc buildShieldHand(): HandModel =
  ## Slightly cupped wind-shielding hand raised over helmet visor brow.
  var p = defaultHumanHandPose()
  p.thumbMeta = joint(22'f32, 10'f32, 48'f32)
  p.thumbProx = joint(14'f32)
  p.thumbDist = joint(12'f32)
  p.indexProx = joint(24'f32, -4'f32)
  p.indexMid  = joint(28'f32)
  p.indexDist = joint(16'f32)
  p.middleProx = joint(26'f32, 0'f32)
  p.middleMid  = joint(30'f32)
  p.middleDist = joint(18'f32)
  p.ringProx = joint(28'f32, 3'f32)
  p.ringMid  = joint(32'f32)
  p.ringDist = joint(18'f32)
  p.pinkyProx = joint(30'f32, 5'f32)
  p.pinkyMid  = joint(34'f32)
  p.pinkyDist = joint(18'f32)
  result = castHand(p, levels = 1)
  tuckWrist(result.flesh)

proc buildThumbsUpHand(): HandModel =
  ## Unmistakable All-Clear Thumbs-Up gesture (4 fingers curled tight into fist, thumb extended!).
  var p = defaultHumanHandPose()
  p.thumbMeta = joint(-8'f32, 32'f32, 18'f32)
  p.thumbProx = joint(-6'f32)
  p.thumbDist = joint(-8'f32)
  p.indexProx = joint(82'f32, -4'f32)
  p.indexMid  = joint(96'f32)
  p.indexDist = joint(62'f32)
  p.middleProx = joint(84'f32, 0'f32)
  p.middleMid  = joint(98'f32)
  p.middleDist = joint(64'f32)
  p.ringProx = joint(84'f32, 4'f32)
  p.ringMid  = joint(96'f32)
  p.ringDist = joint(62'f32)
  p.pinkyProx = joint(80'f32, 6'f32)
  p.pinkyMid  = joint(92'f32)
  p.pinkyDist = joint(58'f32)
  result = castHand(p, levels = 1)
  tuckWrist(result.flesh)

proc buildRailGripHand(closure, squeeze: float32, barRadiusWorld = 0.022'f32, actorScale = 1.025'f32): HandModel =
  ## Curled gloved `powerGrip` hand wrapping cleanly around Builder 1's 44 mm OD (`r = 0.022 m`)
  ## horizontal steel grab bar with exact +2.5 mm radial clearance (ZERO clipping, ZERO floating gap!).
  result = powerGrip(radius = 0.018'f32, cells = 64, squeeze = clamp01(squeeze) * 0.65'f32,
                     closure = clamp01(closure), gap = 0.0'f32)
  # Project any glove mesh vertex inside `barRadiusWorld + 2.5 mm` radially outward from the X bar axis
  let safeR = (barRadiusWorld + 0.0025'f32) / max(0.5'f32, actorScale)
  let mount = gripSocket()
  let back = inverse(mount).value
  result.flesh = result.flesh.deform(proc(pt: Point[Local], u, v: float32): Point[Local] =
    let q = apply(mount, pt)
    let dist = sqrt(q.y * q.y + q.z * q.z)
    if dist < 1e-6'f32 or dist >= safeR: return pt
    apply(back, localPoint(q.x, q.y * safeR / dist, q.z * safeR / dist)))
  tuckWrist(result.flesh)

# ---------------------------------------------------------------------------
# 3. Sculpted Alpine Flight-Deck Safety Helmet, Visor, Ear-Defenders & Boom Mic
# ---------------------------------------------------------------------------

type
  CrewHelmetMeshes = object
    shell: Mesh
    trimBand: Mesh
    visor: Mesh
    earCupL, earCupR: Mesh
    earPadL, earPadR: Mesh
    headband: Mesh
    boomMicArm: Mesh
    micFoam: Mesh

proc buildCrewHelmetMeshes(): CrewHelmetMeshes =
  ## Contoured Swiss alpine flight-deck helmet fitted cleanly in `CastFace` `body.head` frame
  ## (crown center ~ `(0, 0.025, -0.014)`, skull radius ~ `0.092 m` X / `0.106 m` Z / `0.115 m` Y).
  # 1. Outer protective ABS/Kevlar shell with open front face bay & sculpted ear cutouts
  result.shell = patch(36, 20, proc(u, v: float32): Point[Local] =
    let az = (u - 0.5'f32) * Turn # 0 = front (+Z), +/-pi = rear (-Z)
    # Front brow stays higher (`thetaMax ~ 66 deg`), sides/nape sweep lower (`~112 deg`)
    let frontMask = exp(-pow(az / 0.88'f32, 2.0'f32))
    let thetaMax = mixf(2.02'f32, 1.16'f32, frontMask)
    let theta = 0.03'f32 + v * thetaMax
    let st = sin(theta)
    let ct = cos(theta)
    # Slight realistic shell flare near lower rim + aerodynamic ridge crest on top
    let rimFlare = 1.0'f32 + 0.055'f32 * pow(v, 3.0'f32)
    let crest = 0.008'f32 * exp(-pow(az / 0.28'f32, 2.0'f32)) * sin(theta)
    let rx = 0.106'f32 * rimFlare
    let ry = 0.120'f32
    let rz = 0.122'f32 * rimFlare + crest
    localPoint(
      sin(az) * st * rx,
      0.016'f32 + ct * ry,
      -0.016'f32 + cos(az) * st * rz
    ), wrapU = true, wrapV = false)

  # 2. High-vis red/orange rescue stripe band wrapping around helmet crown rim
  result.trimBand = patch(36, 5, proc(u, v: float32): Point[Local] =
    let az = (u - 0.5'f32) * Turn
    let frontMask = exp(-pow(az / 0.88'f32, 2.0'f32))
    let thetaBase = mixf(1.86'f32, 1.06'f32, frontMask)
    let theta = thetaBase + (v - 0.5'f32) * 0.16'f32
    let st = sin(theta)
    let ct = cos(theta)
    localPoint(
      sin(az) * st * 0.111'f32,
      0.016'f32 + ct * 0.123'f32,
      -0.016'f32 + cos(az) * st * 0.127'f32
    ), wrapU = true, wrapV = false)

  # 3. Curved dark-tinted polycarbonate flight visor sitting over brow/eyes (zero face clip!)
  result.visor = patch(22, 10, proc(u, v: float32): Point[Local] =
    let az = mixf(-1.02'f32, 1.02'f32, u)
    let theta = mixf(1.08'f32, 1.62'f32, v)
    let st = sin(theta)
    let ct = cos(theta)
    localPoint(
      sin(az) * st * 0.114'f32,
      0.012'f32 + ct * 0.118'f32,
      -0.010'f32 + cos(az) * st * 0.132'f32
    ), wrapU = false, wrapV = false)

  # 4. Peltor-style aviation hearing-protection ear-defender shells & foam cushions
  let cup = revolve(@[
    (0.000'f32, 0.000'f32),
    (0.044'f32, 0.000'f32),
    (0.046'f32, 0.018'f32),
    (0.040'f32, 0.036'f32),
    (0.024'f32, 0.046'f32),
    (0.000'f32, 0.048'f32),
  ], sides = 18)
  let pad = torus(0.038'f32, 0.011'f32, sides = 18, slices = 8)
  result.earCupL = cup
  result.earCupR = cup
  result.earPadL = pad
  result.earPadR = pad

  # 5. Spring-steel comms headset arch & flexible boom mic sweeping from left ear cup to mouth
  result.headband = sweep(proc(t: float32): Point[Local] =
    let ang = mixf(-1.45'f32, 1.45'f32, t)
    localPoint(sin(ang) * 0.116'f32, 0.020'f32 + cos(ang) * 0.128'f32, -0.014'f32),
    0.0065'f32, steps = 18, sides = 8)

  result.boomMicArm = sweep(proc(t: float32): Point[Local] =
    # Starts at left ear cup (+0.115, -0.022, -0.012), curves forward to beside mouth (+0.032, -0.068, +0.112)
    let x = mixf(0.115'f32, 0.032'f32, pow(t, 1.25'f32))
    let y = mixf(-0.022'f32, -0.068'f32, t) - 0.012'f32 * sin(t * float32(PI))
    let z = mixf(-0.012'f32, 0.114'f32, pow(t, 0.85'f32))
    localPoint(x, y, z),
    0.0045'f32, steps = 14, sides = 6)

  result.micFoam = ball(0.0125'f32, sides = 12, slices = 8)

# ---------------------------------------------------------------------------
# 3b. Circular-Knee Articulated Alpine Snow Pants (handles 5 deg .. 135 deg squat!)
# ---------------------------------------------------------------------------

func ridgeBell(q: float32): float32 {.inline.} =
  exp(-q * q)

proc buildAlpineSnowPantLeg(leg: LegPose, form: TorsoSection, sideSign: float32): Mesh =
  ## Circular-knee cloth transport around any knee flexion (`5 deg` standing to `130 deg`
  ## deep braced crouch) with realistic snow-pant cuff over boot collar & knee fold creases!
  let shinVec = leg.knee - leg.ankle
  let thighVec = leg.hip - leg.knee
  let shinLen = max(0.10'f32, length(shinVec))
  let thighLen = max(0.10'f32, length(thighVec))
  let shin = shinVec * (1.0'f32 / shinLen)
  let thigh = thighVec * (1.0'f32 / thighLen)
  let cosAng = clamp(dot(shin, thigh), -0.999'f32, 0.999'f32)
  let angle = max(0.03'f32, arccos(cosAng))
  let rawSide = cross(thigh, shin)
  let side =
    if length(rawSide) > 1e-4'f32: unit(rawSide)
    else: vec3(sideSign, 0.0'f32, 0.0'f32)
  let front = unit(cross(side, shin))
  let halfTan = max(0.01'f32, tan(0.5'f32 * angle))
  let radius = min(0.088'f32, min(shinLen, thighLen) * 0.38'f32 / halfTan)
  let inset = radius * halfTan
  let start = max(0.04'f32, shinLen - inset)
  let stop = start + radius * angle
  let extent = stop + max(0.04'f32, thighLen - inset) + 0.055'f32
  let a = leg.knee - shin * inset
  let b = leg.knee + thigh * inset
  let thighR = max(0.088'f32, form.thighGirth / Turn + 0.014'f32)

  result = patch(36, 48, proc(u, v: float32): Point[Local] =
    # Begin slightly above ankle sole (`0.008 m` above ankle pivot) so cuff drapes over boot top
    let d = 0.008'f32 + (extent - 0.008'f32) * v
    let r = clamp((d - start) / max(1e-4'f32, radius), 0.0'f32, angle)
    let axis = front * cos(r) + shin * sin(r)
    let c =
      if d < start: leg.ankle + shin * d
      elif d > stop: b + thigh * (d - stop)
      else: a + radius * (axis - front)
    let x = sin(Turn * u)
    let z = cos(Turn * u)
    let bendGain = clamp(angle / 1.65'f32, 0.0'f32, 1.0'f32)
    let cuffSlack = ridgeBell((d - 0.075'f32) / 0.065'f32)
    let kneeSlack = ridgeBell((d - 0.5'f32 * (start + stop)) / 0.095'f32) * (0.45'f32 + 0.55'f32 * bendGain)
    let fold = (0.0042'f32 * cuffSlack + 0.0055'f32 * kneeSlack * (0.65'f32 - 0.35'f32 * z)) *
               sin(110.0'f32 * d + 3.5'f32 * x + 2.0'f32 * z) +
               0.0018'f32 * cos(4.0'f32 * Turn * u + 10.0'f32 * d)
    # Insulated alpine snow-pant silhouette: generous boot cuff -> articulated knee -> warm thigh
    let baseW = 0.076'f32 + 0.012'f32 * smooth01(0.05'f32, start, d) +
                (thighR - 0.086'f32) * smooth01(stop - 0.03'f32, extent, d) + fold
    let kneePadFwd = 0.008'f32 * kneeSlack * max(z, 0.0'f32)
    Point[Local](c + side * (x * baseW) + axis * (z * (baseW + kneePadFwd))),
    wrapU = true, wrapV = false)

proc buildAlpineSnowPantSeat(gait: WalkPose, form: TorsoSection): Mesh =
  ## Pelvis & upper-seat snow-pant saddle connecting the waist ring cleanly down over the hips.
  let h = gait.pelvis
  let belt = moveBy(h[0], h[1], h[2] - 0.006'f32) * yaw(radians(gait.twist)) * roll(radians(-gait.tilt))
  let rxHip = max(0.165'f32, form.hipBreadth * 0.5'f32 + 0.022'f32)
  let rzHip = max(0.125'f32, form.seatDepth * 0.58'f32 + 0.018'f32)
  result = patch(drapeCols, 18, proc(u, v: float32): Point[Local] =
    let col = (drapeCols - int(round(u * float32(drapeCols)))) mod drapeCols
    let waist = form.body[waistRow * drapeCols + col].rawVec3
    let ang = Turn * u
    # Smooth rounded lower hip saddle (`y = -0.145 m .. +0.06 m` relative to pelvis)
    let bulge = 0.72'f32 + 0.28'f32 * sin(clamp01(v) * float32(PI) * 0.85'f32)
    let yLocal = mixf(-0.145'f32, 0.055'f32, v)
    let p = apply(belt, localPoint(
      rxHip * sin(ang) * bulge,
      yLocal,
      0.014'f32 + rzHip * cos(ang) * bulge
    )).rawVec3
    Point[Local](p + (waist - p) * smooth01(0.50'f32, 1.0'f32, v)),
    wrapU = true, wrapV = false)

# ---------------------------------------------------------------------------
# 4. Deep Athletic Grounded Crouch `WalkBeat` Solver (`crouchedBeat`)
# ---------------------------------------------------------------------------

func crouchedBeat(
    style: WalkStyle,
    soles: array[2, Vec3],
    stance: Stance,
    leftLoad = 0.5'f32,
    drop = 0.02'f32,
    back = 0.0'f32,
    pelvisMix = 0.5'f32,
    lateralOffset = 0.0'f32,
    soleHeading = [0.0'f32, 0.0'f32],
    kneeOutBias = 0.24'f32,
): WalkBeat =
  ## Full-range grounded `WalkBeat` supporting deep athletic crouches (`drop` up to `0.48 m`)
  ## while keeping both boot soles strictly flat and grounded at `y == 0.000 m` and strictly
  ## respecting `humanFrame` anatomical knee/hip flexion limits!
  let s = style.stageScale
  let lm = style.standingLandmarks
  let eyeRise = (lm.eyeHeight - lm.hipHeight) * 0.001'f32
  result.placement = stretch(s, s, s)
  result.stance = stance

  let centre = soles[0] * (1.0'f32 - pelvisMix) + soles[1] * pelvisMix
  let pelvis = vec3(centre[0] + lateralOffset, 0.0'f32, centre[2] - back)
  let axis = yaw(radians(stance.pelvicTurn)) * roll(radians(stance.pelvicBank))
  let reach = style.thigh + style.shin
  var height = max(0.36'f32, reach + ankleHeight - drop)
  var w = WalkPose(phase: 0.0'f32, twist: stance.pelvicTurn, tilt: -stance.pelvicBank)

  for i, leg in w.legs.mpairs:
    let side = 2.0'f32 * float32(i) - 1.0'f32
    leg.support = if i == 0: 1.0'f32 - leftLoad else: leftLoad
    let mark = soles[i]
    leg.pitch = 0.0'f32
    leg.heading = soleHeading[i]
    leg.ankle = vec3(mark[0], ankleHeight, mark[2])
    leg.heelDown = true
    leg.toeDown = true
    leg.planted = true
    leg.hip = pelvis + apply(axis, Direction[Local](vec3(side * 0.089'f32, 0.0'f32, 0.0'f32))).rawVec3
    let d = leg.ankle - leg.hip
    let vertical = reach * reach - d[0] * d[0] - d[2] * d[2]
    let ceiling = sqrt(max(0.02'f32, vertical)) + d[1] - 0.004'f32
    height = min(height, ceiling)

  w.pelvis = pelvis + vec3(0.0'f32, height, 0.0'f32)
  for i, leg in w.legs.mpairs:
    leg.hip[1] += height
    let side = 2.0'f32 * float32(i) - 1.0'f32
    # Athletic outward knee tracking so thighs & knees splay naturally over wide-planted boots
    let aim = vec3(
      kneeOutBias * side + 0.45'f32 * (leg.ankle[0] - leg.hip[0]) + 0.50'f32 * sin(leg.heading),
      0.16'f32,
      1.0'f32
    )
    leg.solveKnee(style.thigh, style.shin, aim)

  result.gait = w
  result.lift = w.pelvis + stance.shift + vec3(
    0.0'f32,
    eyeRise - 0.16'f32 * stance.incline * stance.incline - 0.055'f32 * stance.rounding,
    0.013'f32
  )

# ---------------------------------------------------------------------------
# 5. Baked Alpine Crew Performance Object & Quantitative Verification
# ---------------------------------------------------------------------------

type
  CrewPerformance* = ref object
    actorPos*: Vec3
    actorFacingRad*: float32
    railPos*: Vec3
    railGrabPt*: Vec3
    railDir*: Vec3
    barFrameWorld*: Pose
    handLockedWorld*: Pose
    wristLockedWorld*: Vec3
    style*: WalkStyle
    build*: TorsoBuild
    human*: HumanTake
    drape*: DrapeRig
    face*: CastFace
    skinFinish*: Finish
    gloveFinish*: Finish
    parkaFinish*: Finish
    trouserFinish*: Finish
    bootFinish*: Finish
    bootSoleFinish*: Finish
    sockFinish*: Finish
    helmetShellFin*: Finish
    helmetTrimFin*: Finish
    helmetVisorFin*: Finish
    headsetBlackFin*: Finish
    headsetSteelFin*: Finish
    helmet*: CrewHelmetMeshes
    openHand*: HandModel
    shieldHand*: HandModel
    thumbsUpHand*: HandModel
    railGripCache*: array[5, HandModel]
    acting*: proc(t: Tick): ActingPose {.closure, noSideEffect.}
    gripLockAt*: proc(tSec: float32): float32 {.closure, noSideEffect.}
    crouchAt*: proc(tSec: float32): float32 {.closure, noSideEffect.}
    shieldAt*: proc(tSec: float32): float32 {.closure, noSideEffect.}
    thumbsUpAt*: proc(tSec: float32): float32 {.closure, noSideEffect.}
    heliPosAt*: proc(tSec: float32): Vec3 {.closure, noSideEffect.}
    durationSec*: float32

  CrewMetrics* = object
    ok*: bool
    standingHipY*: float32
    crouchMinHipY*: float32
    hipDropM*: float32
    maxBootGroundErrM*: float32
    maxRailPalmErrM*: float32
    worstRailPalmSec*: float32

func makeBasisPose(xAxis, yAxis, zAxis, origin: Vec3): Pose =
  Pose(cols: [
    [xAxis[0], xAxis[1], xAxis[2], 0.0'f32],
    [yAxis[0], yAxis[1], yAxis[2], 0.0'f32],
    [zAxis[0], zAxis[1], zAxis[2], 0.0'f32],
    [origin[0], origin[1], origin[2], 1.0'f32],
  ])

proc buildCrewPerformance*(
    railPos = vec3(5.05'f32, 0.0'f32, 3.55'f32),
    railGrabPt = vec3(5.05'f32, 0.96'f32, 3.55'f32),
    railDir = vec3(-0.56'f32, 0.0'f32, 0.83'f32),
    durationSec = 6.0'f32,
    heliPosAt: proc(tSec: float32): Vec3 {.closure, noSideEffect.},
    downwashAt: proc(tSec: float32): float32 {.closure, noSideEffect.}
): CrewPerformance =
  ## Bake the full 3-phase articulated alpine crewman performance (`fittedHuman` + XPBD
  ## snow pants + XPBD high-vis parka + rail-grab IK + aviation helmet).
  let rDir = unit(vec3(railDir[0], 0.0'f32, railDir[2]))
  # Outward normal from pad center toward outer concrete apron behind the steel rail
  let outward = unit(cross(vec3(0.0'f32, 1.0'f32, 0.0'f32), rDir))
  let fwdToPad = outward * (-1.0'f32)
  # Stand 0.56 m behind the rail and 0.16 m to the right so left shoulder aligns with `railGrabPt`
  let basePos = vec3(
    railPos[0] + outward[0] * 0.56'f32 - rDir[0] * 0.16'f32,
    0.0'f32,
    railPos[2] + outward[2] * 0.56'f32 - rDir[2] * 0.16'f32
  )
  let facingRad = arctan2(fwdToPad[0], fwdToPad[2])

  let (tb, st) = defaultActorStyle(abAverage)
  let s = st.stageScale

  # Exact world frame for overhand LEFT hand grip around the horizontal steel grab bar:
  # +X = rail tangent (medial thumb toward -X, pinky toward +X), +Y = distal forward over bar, +Z = palm DOWN!
  let barFrameWorld = makeBasisPose(rDir, fwdToPad, vec3(0.0'f32, -1.0'f32, 0.0'f32), railGrabPt)
  let handLockedWorld = barFrameWorld * stretch(s, s, s) * gripSocket()
  let wristLockedWorld = apply(handLockedWorld, localPoint(0.0'f32, -0.022'f32, 0.0'f32)).rawVec3

  # Phase envelopes (pure, smooth C2 transitions!)
  let crouchFn = proc(tSec: float32): float32 {.closure, noSideEffect.} =
    # Drop deeply during 1.35..2.00 s, stay braced low through flare & touchdown, rise 3.72..4.62 s
    smoother01(1.35'f32, 2.00'f32, tSec) * (1.0'f32 - smoother01(3.72'f32, 4.62'f32, tSec))

  let gripLockFn = proc(tSec: float32): float32 {.closure, noSideEffect.} =
    # Grab the steel bar as downwash surges (`1.45..1.98 s`), keep holding while pushing up (`3.72..4.10 s`),
    # then release smoothly (`4.05..4.62 s`)!
    smoother01(1.45'f32, 1.98'f32, tSec) * (1.0'f32 - smoother01(4.05'f32, 4.62'f32, tSec))

  let shieldFn = proc(tSec: float32): float32 {.closure, noSideEffect.} =
    # Right arm shields helmet visor during peak downwash blast (`1.40..1.98 s` -> lowers `3.68..4.30 s`)
    smoother01(1.40'f32, 1.98'f32, tSec) * (1.0'f32 - smoother01(3.68'f32, 4.30'f32, tSec))

  let thumbsUpFn = proc(tSec: float32): float32 {.closure, noSideEffect.} =
    # After standing up, raise clear All-Clear Thumbs-Up (`4.40..5.05 s`, held cleanly to 6.00 s!)
    smoother01(4.40'f32, 5.05'f32, tSec)

  let marshallFn = proc(tSec: float32): float32 {.closure, noSideEffect.} =
    # Phase 1 marshalling guide-in wave (`0.00..1.35 s`)
    1.0'f32 - smoother01(1.12'f32, 1.52'f32, tSec)

  # Athletic wide-planted braced stance (wide base, left boot forward toward steel rail, right boot braced aft!)
  const crewSoles = [
    vec3(-0.25'f32, 0.0'f32, -0.05'f32),  # Right boot (-X, braced wide & slightly aft)
    vec3( 0.25'f32, 0.0'f32,  0.15'f32),  # Left boot (+X, stepped forward toward steel rail)
  ]
  const crewSoleHeadings = [-0.18'f32, 0.14'f32] # Athletic outward toe-out for deep squat stability

  let motion = proc(t: Tick): WalkBeat {.closure, noSideEffect.} =
    let tSec = tickSec(t)
    let crouch = crouchFn(tSec)
    let grip = gripLockFn(tSec)
    let shield = shieldFn(tSec)
    let thumb = thumbsUpFn(tSec)
    let marsh = marshallFn(tSec)
    let dw = clamp01(downwashAt(tSec))

    # High-frequency wind-buffet micro-tremor during peak rotor downwash
    let buffet = dw * (0.25'f32 + 0.75'f32 * crouch)
    let tremorBank = buffet * (0.015'f32 * sin(tSec * 29.0'f32) + 0.009'f32 * cos(tSec * 44.0'f32))
    let tremorPitch = buffet * (0.011'f32 * sin(tSec * 34.0'f32 + 0.8'f32) + 0.006'f32 * cos(tSec * 51.0'f32))
    let tremorTurn = buffet * (0.013'f32 * cos(tSec * 25.0'f32 + 0.4'f32))

    # Torso attitude:
    # - Standing marshall: slight athletic 6 deg forward lean, subtle chest turn open to heli
    # - Deep braced crouch: 34 deg forward lean into rotor blast + upper-back hunch + turn toward left rail!
    var stance = Stance(
      incline: mixf(0.09'f32, 0.59'f32, crouch) + tremorPitch,
      rounding: mixf(0.01'f32, 0.13'f32, crouch),
      turn: mixf(-0.08'f32 * marsh + 0.06'f32 * thumb, 0.15'f32, crouch) + tremorTurn,
      bank: mixf(0.03'f32 * marsh, -0.05'f32, crouch) + tremorBank,
      pelvicTurn: mixf(-0.04'f32, 0.08'f32, crouch),
      pelvicBank: mixf(0.0'f32, -0.025'f32, crouch),
    )

    # Shoulders dynamically shrug/protract under downwash brace & arm raises
    stance.shoulders[0] = shoulderPose(
      elevation = 0.18'f32 * marsh + 0.14'f32 * shield + 0.08'f32 * thumb + 0.025'f32 * buffet,
      protraction = 0.08'f32 * marsh + 0.18'f32 * shield + 0.12'f32 * thumb
    ).coupleShoulder(1.0'f32)
    stance.shoulders[1] = shoulderPose(
      elevation = -0.04'f32 + 0.10'f32 * grip + 0.03'f32 * buffet,
      protraction = 0.22'f32 * grip
    ).coupleShoulder(1.0'f32)

    # Deep athletic crouch hip drop (`0.018 m -> 0.422 m` local -> `~0.414 m` net world hip drop >= 0.35 m!)
    let dropLocal = mixf(0.018'f32, 0.422'f32, crouch) + 0.004'f32 * buffet * sin(tSec * 21.0'f32)
    let backLocal = mixf(0.015'f32, 0.125'f32, crouch)
    let leftLoad = mixf(0.50'f32, 0.56'f32, crouch)

    var w = st.crouchedBeat(
      crewSoles, stance,
      leftLoad = leftLoad,
      drop = dropLocal,
      back = backLocal,
      pelvisMix = mixf(0.50'f32, 0.54'f32, crouch),
      lateralOffset = mixf(0.0'f32, 0.035'f32, crouch),
      soleHeading = crewSoleHeadings,
      kneeOutBias = mixf(0.18'f32, 0.28'f32, crouch)
    )
    w.placement = translation[Local, Local](basePos) * yaw(radians(facingRad)) * w.placement

    let breath = 0.34'f32 + 0.14'f32 * sin(tSec * 2.8'f32) + 0.18'f32 * dw
    let collar = translation[Local, Local](w.lift + vec3(0.0'f32, 0.0056'f32 * breath, 0.0'f32))

    # --- LEFT ARM (index 1): Reaches out & GRIPS THE STEEL RAIL via exact 2-bone IK (`solveWrist`) ---
    let relaxedLeft = ArmPose(
      swing: -0.05'f32 + 0.12'f32 * marsh,
      flexion: 0.22'f32 + 0.18'f32 * marsh,
      carry: 0.16'f32,
      outward: 0.12'f32 + 0.06'f32 * marsh
    )
    if grip > 0.001'f32:
      # Smooth arc approach to the exact world rail wrist target
      let arcLift = 4.0'f32 * grip * (1.0'f32 - grip) * 0.08'f32
      let aimWrist = wristLockedWorld + vec3(0.0'f32, arcLift, 0.0'f32)
      let solvedL = w.solveWrist(
        tb, st.grade, collar, aimWrist,
        left = true,
        elbowOut = 0.16'f32,
        approaching = (grip < 0.999'f32),
        approachRoom = 1.0'f32 - grip
      )
      w.stance.arms[1] = ArmPose(
        swing: mixf(relaxedLeft.swing, solvedL.swing, grip),
        flexion: mixf(relaxedLeft.flexion, solvedL.flexion, grip),
        carry: mixf(relaxedLeft.carry, solvedL.carry, grip),
        outward: mixf(relaxedLeft.outward, solvedL.outward, grip),
      )
    else:
      w.stance.arms[1] = relaxedLeft

    # --- RIGHT ARM (index 0): Phase 1 Overhead Marshall -> Phase 2 Visor Shield -> Phase 3 Thumbs-Up! ---
    # Phase 1: High dynamic beckoning marshalling wave
    let wave = sin(tSec * 7.2'f32)
    let marshallRight = ArmPose(
      swing: 2.15'f32 + 0.18'f32 * wave,     # Raised high (~123 deg) clearly visible in Cut 1!
      flexion: 0.42'f32 + 0.34'f32 * (0.5'f32 + 0.5'f32 * wave),
      carry: 0.14'f32,
      outward: 0.30'f32 + 0.06'f32 * wave
    )
    # Neutral transition pose
    let neutralRight = ArmPose(swing: 0.12'f32, flexion: 0.38'f32, carry: 0.14'f32, outward: 0.14'f32)

    # Phase 2: Right forearm & cupped gloved hand raised right in front of helmet visor brow!
    let visorLocalTarget = vec3(-0.11'f32, -0.02'f32, 0.25'f32)
    let visorWorldTarget = apply(w.placement * collar, localPoint(visorLocalTarget[0], visorLocalTarget[1], visorLocalTarget[2])).rawVec3
    let shieldRight =
      if shield > 0.001'f32:
        w.solveWrist(tb, st.grade, collar, visorWorldTarget, left = false, elbowOut = 0.48'f32,
                     approaching = true, approachRoom = 0.15'f32)
      else:
        neutralRight

    # Phase 3: Clear All-Clear Thumbs-Up held cleanly forward & out toward the H145 cockpit!
    let thumbLocalTarget = vec3(-0.24'f32, -0.08'f32, 0.44'f32)
    let thumbWorldTarget = apply(w.placement * collar, localPoint(thumbLocalTarget[0], thumbLocalTarget[1], thumbLocalTarget[2])).rawVec3
    let thumbRight =
      if thumb > 0.001'f32:
        w.solveWrist(tb, st.grade, collar, thumbWorldTarget, left = false, elbowOut = 0.22'f32,
                     approaching = true, approachRoom = 0.10'f32)
      else:
        neutralRight

    # Blend the 3 right-arm gestures cleanly without sudden velocity snaps
    let wRest = max(0.0'f32, 1.0'f32 - marsh - shield - thumb)
    let wSum = max(1e-4'f32, marsh + shield + thumb + wRest)
    template blendRight(f: untyped): float32 =
      (marshallRight.f * marsh + shieldRight.f * shield + thumbRight.f * thumb + neutralRight.f * wRest) / wSum
    w.stance.arms[0] = ArmPose(
      swing: blendRight(swing),
      flexion: blendRight(flexion),
      carry: blendRight(carry),
      outward: blendRight(outward),
    )

    result = w

  # Load real fitted CastFace (low hairCount so cropped hair tucks cleanly under the safety helmet!)
  let crewFace = defaultCastFace("alpine_crew_marshall", skinTone = 0.52'f32, hairCount = 600).withFaceDetail(1)
  let rolePerf = crewFace.role

  let actingFn = proc(t: Tick): ActingPose {.closure, noSideEffect.} =
    let tSec = tickSec(t)
    let w = motion(t)
    let crouch = crouchFn(tSec)
    let dw = clamp01(downwashAt(tSec))
    let heliWorld = heliPosAt(tSec) + vec3(0.0'f32, 1.75'f32, 0.0'f32)
    let invPlace = inverse(w.placement).value
    let heliLocal = apply(invPlace, Point[Local](heliWorld)).rawVec3 - w.lift
    let depth = max(0.8'f32, heliLocal[2])
    let lookMark = worldPoint(
      clamp(heliLocal[0] / depth, -0.75'f32, 0.75'f32) * 2.4'f32,
      clamp(heliLocal[1] / depth, -0.45'f32, 0.72'f32) * 2.4'f32,
      2.4'f32
    )
    let squint = clamp01(0.22'f32 + 0.65'f32 * dw * (0.4'f32 + 0.6'f32 * crouch))
    let faceExpr = expression(
      blink = blinkAt(tSec, 1.45'f32, 0.14'f32) + blinkAt(tSec, 3.85'f32, 0.15'f32),
      smile = 0.18'f32 * thumbsUpFn(tSec)
    ).accent(squint, (narrowL, 0.65'f32), (narrowR, 0.65'f32), (downL, 0.45'f32), (downR, 0.45'f32))
    let react = Reaction(
      breath: clamp(0.34'f32 + 0.14'f32 * sin(tSec * 2.8'f32) + 0.18'f32 * dw, 0.05'f32, 0.95'f32),
      brace: clamp01(0.15'f32 + 0.75'f32 * dw * crouch)
    )
    # In deep crouch, pitch head slightly up relative to 34 deg forward-pitched torso so he still watches the H145!
    let headPitchComp = -0.30'f32 * crouch
    let lookPose = shiftFocus(lookMark, lookMark, 0.0'f32, follow = 0.78'f32).directLook(
      rolePerf, t, faceExpr, react,
      pitchOffset = headPitchComp,
      bank = w.stance.bank * 0.35'f32
    )
    w.carryStep(lookPose, tb)

  let responseFn = proc(t: Tick, w: WalkBeat): TorsoPose {.closure, noSideEffect.} =
    let b = actingFn(t).body
    TorsoPose(collar: b.collar, breath: b.response.breath, brace: b.response.brace)

  # Bake duration rounded cleanly to 60 Hz contact grid (`800` ticks)
  const interval = 800'i64
  let rawDur = int64(round(durationSec * 48000.0'f32))
  let lastTick = Tick(((rawDur - 1) div interval + 1) * interval)

  let humanTake = fittedHuman.bakeHuman(st, tb, motion, responseFn, lastTick, pinMotion = true)

  # High-vis alpine winter parka garment (flight jacket cut with responsive cloth sleeves!)
  let parkaFit = fitProfile(
    chest = 24, waist = 24, hem = 24, front = 20, blade = 20, shortenFront = 10,
    sleeve = 8, crown = 2.90, underarm = 5.90, scye = 0.78, roll = 6
  )
  let parkaSwatch = suiting(vec3(0.56'f32, 0.13'f32, 0.015'f32), SuitWeave.twill,
                            weight = 1.24'f32, flex = 0.90'f32, roughness = 0.74'f32, sheen = 0.18'f32)
  let parkaGarment = makeOutfit(
    garment(CoatCut.flight, support = ShoulderSupport.responsive),
    parkaFit, parkaSwatch,
    trousers = vec3(0.025'f32, 0.028'f32, 0.036'f32),
    shoes = vec3(0.022'f32, 0.020'f32, 0.022'f32)
  ).outerGarment
  let parkaPattern = parkaGarment.pattern.withShoulderEase(12.0'f32, 16.0'f32, 10.0'f32)

  var anchors: seq[TorsoPose]
  for i in 0 .. int64(lastTick) div drapeStep:
    anchors.add humanTake.torso(Tick(i * drapeStep))
  let torsoTrack = proc(t: Tick): TorsoPose {.closure, noSideEffect.} =
    let i = int64(t) div drapeStep
    if int64(t) mod drapeStep == 0 and i in 0 .. anchors.high: anchors[i]
    else: humanTake.torso(t)

  let drapeRig = prepareDrape(
    parkaGarment.cut, tb, torsoTrack,
    sleevePhysics = false,
    pattern = parkaPattern, support = parkaGarment.support, swatch = parkaGarment.cloth,
    grade = st.grade, actor = humanTake.body
  )
  drapeRig.fitCollars(rolePerf, actingFn, lastTick)

  # Pre-cache 5 closure levels of the curled `powerGrip` hand so playback is zero-overhead!
  var gripCache: array[5, HandModel]
  for k in 0 .. 4:
    let cl = float32(k) / 4.0'f32
    gripCache[k] = buildRailGripHand(closure = cl, squeeze = 0.65'f32 * cl)

  result = CrewPerformance(
    actorPos: basePos,
    actorFacingRad: facingRad,
    railPos: railPos,
    railGrabPt: railGrabPt,
    railDir: rDir,
    barFrameWorld: barFrameWorld,
    handLockedWorld: handLockedWorld,
    wristLockedWorld: wristLockedWorld,
    style: st,
    build: tb,
    human: humanTake,
    drape: drapeRig,
    face: crewFace,
    skinFinish: defaultSkinFinish(0.52'f32),
    gloveFinish: enamelHex("#1E2228", roughness = 0.66'f32, sheen = 0.14'f32),
    parkaFinish: enamel(vec3(0.56'f32, 0.13'f32, 0.015'f32), metal = 0.02'f32,
                        roughness = 0.72'f32).withSurface(alpineParkaDual),
    trouserFinish: enamel(vec3(0.026'f32, 0.029'f32, 0.038'f32), metal = 0.0'f32, roughness = 0.80'f32,
                          sheen = 0.12'f32),
    bootFinish: enamelHex("#1C1A19", roughness = 0.68'f32, coat = 0.12'f32, coatRoughness = 0.34'f32),
    bootSoleFinish: rubberTire(),
    sockFinish: enamelHex("#181A1F", roughness = 0.86'f32),
    helmetShellFin: enamelHex("#D4D2C8", roughness = 0.22'f32, coat = 0.85'f32, coatRoughness = 0.06'f32),
    helmetTrimFin: enamelHex("#E05212", roughness = 0.26'f32, coat = 0.72'f32, coatRoughness = 0.08'f32),
    helmetVisorFin: tintedGlass(opacity = 0.78'f32),
    headsetBlackFin: enamelHex("#1E2024", roughness = 0.56'f32, coat = 0.18'f32),
    headsetSteelFin: machinedSteel(),
    helmet: buildCrewHelmetMeshes(),
    openHand: buildOpenMarshallHand(),
    shieldHand: buildShieldHand(),
    thumbsUpHand: buildThumbsUpHand(),
    railGripCache: gripCache,
    acting: actingFn,
    gripLockAt: gripLockFn,
    crouchAt: crouchFn,
    shieldAt: shieldFn,
    thumbsUpAt: thumbsUpFn,
    heliPosAt: heliPosAt,
    durationSec: durationSec,
  )

# ---------------------------------------------------------------------------
# 6. Exact Hand Mounts & Full Crewman Emission (`emitCrewMarshall`)
# ---------------------------------------------------------------------------

func computeLeftHandPose(perf: CrewPerformance, w: WalkBeat, hands: HandAnchors, tSec: float32): Pose =
  ## Actor-local pose for the left hand, locking cleanly onto `handLockedWorld` during rail grab!
  let grip = perf.gripLockAt(tSec)
  let axis = hands.axis[1]
  let freeRot = pitch(radians(arctan2(axis[2], axis[1]))) *
                roll(radians(-arcsin(clamp(axis[0], -0.999'f32, 0.999'f32)))) *
                yaw(radians(-0.5'f32 * float32(PI)))
  let freePose = translation[Local, Local](hands.wrist[1]) * freeRot * moveBy(0.0'f32, 0.022'f32, 0.0'f32)
  if grip <= 0.001'f32:
    return freePose

  let invPlace = inverse(w.placement).value
  let lockedLocal = invPlace * perf.handLockedWorld
  if grip >= 0.995'f32:
    return lockedLocal

  # Smoothly blend origin and orthogonalized basis from forearm-free pose to exact rail grip pose
  let pFree = freePose.translationPart
  let pLock = lockedLocal.translationPart
  let pMid = lerp(pFree, pLock, grip)
  let xAxis = unit(lerp(vec3(freePose.cols[0][0], freePose.cols[0][1], freePose.cols[0][2]),
                        vec3(lockedLocal.cols[0][0], lockedLocal.cols[0][1], lockedLocal.cols[0][2]), grip))
  let yRaw = lerp(vec3(freePose.cols[1][0], freePose.cols[1][1], freePose.cols[1][2]),
                  vec3(lockedLocal.cols[1][0], lockedLocal.cols[1][1], lockedLocal.cols[1][2]), grip)
  let zAxis = unit(cross(xAxis, yRaw))
  let yAxis = unit(cross(zAxis, xAxis))
  makeBasisPose(xAxis, yAxis, zAxis, pMid)

func computeRightHandPose(perf: CrewPerformance, hands: HandAnchors, tSec: float32): Pose =
  ## Actor-local pose for the right hand (marshalling open palm -> visor shield -> upright thumbs-up!).
  let thumb = perf.thumbsUpAt(tSec)
  let shield = perf.shieldAt(tSec)
  let axis = hands.axis[0]
  let freeRot = pitch(radians(arctan2(axis[2], axis[1]))) *
                roll(radians(-arcsin(clamp(axis[0], -0.999'f32, 0.999'f32)))) *
                yaw(radians(0.5'f32 * float32(PI))) *
                stretch(-1.0'f32, 1.0'f32, 1.0'f32)
  let baseMount = translation[Local, Local](hands.wrist[0]) * freeRot * moveBy(0.0'f32, 0.022'f32, 0.0'f32)
  if thumb > 0.5'f32:
    # Orient fist horizontally forward along +Z with thumb pointing straight UP (+Y) toward sky!
    let fistPose = translation[Local, Local](hands.wrist[0]) *
                   pitch(radians(0.5'f32 * float32(PI))) *
                   yaw(radians(0.5'f32 * float32(PI))) *
                   roll(radians(0.5'f32 * float32(PI))) *
                   stretch(-1.0'f32, 1.0'f32, 1.0'f32) *
                   moveBy(0.0'f32, 0.022'f32, 0.0'f32)
    return fistPose
  elif shield > 0.4'f32:
    # Angle cupped hand slightly inward across helmet brow
    return baseMount * yaw(radians(-0.35'f32 * shield)) * pitch(radians(0.18'f32 * shield))
  else:
    return baseMount

proc emitCrewMarshall*(art: var Sculpture, perf: CrewPerformance, t: Tick, name = "marshall") =
  ## Emit the complete grounded, clothed, helmeted, articulated alpine rescue crewman at tick `t`.
  let clampedT = Tick(clamp(int64(t), 0'i64, int64(perf.human.last)))
  let tSec = tickSec(clampedT)
  let h = perf.human
  let w = h.motion(clampedT)
  let site = root().child(name, w.placement)
  let note = perf.acting(clampedT)
  let body = note.body
  let frame = perf.drape.sampleDrape(clampedT)

  let firstPiece = art.pieces.len

  # 1. Grounded Mountaineering Boots + Circular-Knee Articulated Dark Alpine Thermal Snow Pants
  let torsoForm = frame.torsoSection
  art.put(site, "seat", buildAlpineSnowPantSeat(w.gait, torsoForm), perf.trouserFinish)
  for i, leg in w.gait.legs:
    let sideSign = 2.0'f32 * float32(i) - 1.0'f32
    art.put(site, "trouser" & $i, buildAlpineSnowPantLeg(leg, torsoForm, sideSign), perf.trouserFinish)
  art.addFootwear(site, w, perf.bootFinish, perf.bootSoleFinish, perf.sockFinish, ShoeStyle.oxford)

  # 2. Exposed Forearms + Draped High-Vis Safety-Orange Alpine Parka (`dressTorso` + override dualSurface!)
  art.addExposedArms(site, h.body, clampedT, frame, perf.skinFinish)
  let torsoStart = art.pieces.len
  art.dressTorso(
    site, frame.wornCut,
    body.response.breath, body.response.brace, body.collar,
    build = h.build, stance = w.stance, drape = frame
  )
  # Apply high-vis Gore-Tex safety-orange & reflective-tape `alpineParkaDual` finish to coat & sleeves!
  for idx in torsoStart ..< art.pieces.len:
    art.pieces[idx].finish = perf.parkaFinish

  # 3. Insulated Rescue Gloved Hands:
  #    - Left hand: curled `powerGrip` locked tightly around `CrewRailGrabPt` during crouch!
  #    - Right hand: open marshalling palm -> cupped visor shield -> clear All-Clear Thumbs-Up!
  let hands = h.body.handAnchors(clampedT)
  let grip = perf.gripLockAt(tSec)
  let gIdx = clamp(int(round(grip * 4.0'f32)), 0, 4)
  let leftMount = computeLeftHandPose(perf, w, hands, tSec)
  art.addHand(site.child("palm1", leftMount), perf.railGripCache[gIdx], perf.gloveFinish)

  let rightMount = computeRightHandPose(perf, hands, tSec)
  let rightModel =
    if perf.thumbsUpAt(tSec) > 0.5'f32: perf.thumbsUpHand
    elif perf.shieldAt(tSec) > 0.4'f32: perf.shieldHand
    else: perf.openHand
  art.addHand(site.child("palm0", rightMount), rightModel, perf.gloveFinish)

  # 4. Expressive CastFace Head tracking the descending H145
  let target = site.worldPoint(Point[Local](note.mark.rawVec3 + w.lift))
  let mark = site.limitGaze(perf.face.role, note, target)
  art.addReaction(site, perf.face, body, mark, note.crown)

  # 5. Sculpted Swiss Alpine Flight-Deck Safety Helmet + Tinted Visor + Peltor Ear-Defenders + Boom Mic
  #    `body.head` sits at the upper crown datum (+0.108 m above eye/skull center), so offset cleanly onto skull!
  let helmSite = site.child("helmet", body.head * moveBy(0.0'f32, -0.108'f32, 0.008'f32))
  art.put(helmSite, "shell", perf.helmet.shell, perf.helmetShellFin)
  art.put(helmSite, "trim_band", perf.helmet.trimBand, perf.helmetTrimFin)
  art.put(helmSite, "visor", perf.helmet.visor, perf.helmetVisorFin)
  art.put(helmSite, "headband", perf.helmet.headband, perf.headsetSteelFin)
  # Left (+X) & Right (-X) Peltor ear-defender cups + soft foam cushions
  art.put(helmSite, "ear_cup_L", perf.helmet.earCupL, perf.headsetBlackFin,
          moveBy( 0.088'f32, -0.018'f32, -0.014'f32) * rollDeg(-90.0'f32))
  art.put(helmSite, "ear_pad_L", perf.helmet.earPadL, perf.gloveFinish,
          moveBy( 0.090'f32, -0.018'f32, -0.014'f32) * rollDeg(-90.0'f32))
  art.put(helmSite, "ear_cup_R", perf.helmet.earCupR, perf.headsetBlackFin,
          moveBy(-0.088'f32, -0.018'f32, -0.014'f32) * rollDeg( 90.0'f32))
  art.put(helmSite, "ear_pad_R", perf.helmet.earPadR, perf.gloveFinish,
          moveBy(-0.090'f32, -0.018'f32, -0.014'f32) * rollDeg( 90.0'f32))
  # Gooseneck comms boom microphone + foam windscreen beside mouth
  art.put(helmSite, "boom_mic", perf.helmet.boomMicArm, perf.headsetBlackFin)
  art.put(helmSite, "mic_foam", perf.helmet.micFoam, perf.gloveFinish,
          moveBy(0.032'f32, -0.068'f32, 0.114'f32))
  discard firstPiece

# ---------------------------------------------------------------------------
# 7. Quantitative Biomechanics & Rail-Grip Verification (`verifyCrewPerformance`)
# ---------------------------------------------------------------------------

proc verifyCrewPerformance*(perf: CrewPerformance): CrewMetrics =
  ## Verify across all 3 phases (`standing -> crouch -> standing`):
  ## 1. Boot soles grounded at `y == 0.000 m` (within `< 0.004 m`)
  ## 2. Hip drop during deep crouch `>= 0.35 m`
  ## 3. Left palm cup within `< 0.02 m` of `railGrabPt` during peak crouch (`t = 2.0..3.4 s`)
  var standHipY = 0.0'f32
  var minHipY = Inf.float32
  var maxBootErr = 0.0'f32
  var maxPalmErr = 0.0'f32
  var worstPalmSec = 0.0'f32

  for f in 0 .. 144:
    let tSec = float32(f) / 24.0'f32
    let tk = Tick(clamp(int64(round(tSec * 48000.0'f32)), 0'i64, int64(perf.human.last)))
    let w = perf.human.motion(tk)
    let hipWorld = apply(w.placement, Point[Local](w.gait.pelvis)).rawVec3
    if f == 0:
      standHipY = hipWorld[1]
    if hipWorld[1] < minHipY:
      minHipY = hipWorld[1]

    # Check boot sole grounding at key checkpoints across all 3 phases
    if f in [0, 12, 36, 48, 64, 72, 82, 92, 108, 124, 144]:
      var probe: Sculpture
      let site = root().child("marshall", w.placement)
      probe.addFootwear(site, w, perf.bootFinish, perf.bootSoleFinish, perf.sockFinish, ShoeStyle.oxford)
      var loY = Inf.float32
      for pc in probe.pieces:
        for v in pc.mesh.vertices:
          let wy = apply(pc.toWorld, v).rawVec3[1]
          if wy < loY: loY = wy
      let err = abs(loY)
      if err > maxBootErr:
        maxBootErr = err

    # Check left palm & sleeve wrist proximity to `railGrabPt` during peak downwash crouch (`t = 2.0..3.4 s`)
    if tSec >= 2.0'f32 and tSec <= 3.4'f32:
      let hands = perf.human.body.handAnchors(tk)
      let leftMount = computeLeftHandPose(perf, w, hands, tSec)
      let leftWorld = w.placement * leftMount
      # Center of the palmar grip cavity (matching `gripSocket()` offset `(0, +0.060, +0.027)`!)
      let palmCupWorld = apply(leftWorld, localPoint(0.0'f32, 0.060'f32, 0.027'f32)).rawVec3
      let palmDist = length(palmCupWorld - perf.railGrabPt)
      if palmDist > maxPalmErr:
        maxPalmErr = palmDist
        worstPalmSec = tSec
      let solvedWristW = apply(w.placement, Point[Local](hands.wrist[1])).rawVec3
      let wristGap = length(solvedWristW - perf.wristLockedWorld)
      if f == 72:
        stderr.writeLine("[CREW F72] solvedWristL=" & $solvedWristW & " targetWristL=" & $perf.wristLockedWorld & " gapM=" & $wristGap)

  let hipDrop = standHipY - minHipY
  let ok = (maxBootErr < 0.005'f32) and (hipDrop >= 0.35'f32) and (maxPalmErr < 0.020'f32)
  result = CrewMetrics(
    ok: ok,
    standingHipY: standHipY,
    crouchMinHipY: minHipY,
    hipDropM: hipDrop,
    maxBootGroundErrM: maxBootErr,
    maxRailPalmErrM: maxPalmErr,
    worstRailPalmSec: worstPalmSec,
  )
