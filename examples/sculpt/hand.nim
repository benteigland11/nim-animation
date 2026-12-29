## Programmatic human anatomy study: articulated backlit hand.
## Uses the compile-time `rig` macro for 20-bone physiological FK + smooth implicit
## flesh meshing with per-vertex flexion strain (`varying[0]`) and vascularity (`varying[1]`),
## coupled to random-walk subsurface scattering, knuckle blanching, and mounted fingernails.
import ../../src/sculpt

import ../../src/sculpt/handrig
export handrig

proc handPoseAt*(t: Tick): HumanHandPose =
  let sec = float32(int64(t)) / 48000'f32
  let phase = ease(0.2'f32, 2.2'f32, sec)
  let br = breath(sec, 0.28'f32)
  result = defaultHumanHandPose()
  result.wrist = joint(flex = -5'f32 + 3'f32 * br + 6'f32 * phase, spread = -2'f32 + 2'f32 * br)

  let c0 = cascadeCurl(phase, 0, 0.11'f32)
  let c1 = cascadeCurl(phase, 1, 0.11'f32)
  let c2 = cascadeCurl(phase, 2, 0.11'f32)
  let c3 = cascadeCurl(phase, 3, 0.11'f32)

  result.thumbMeta = joint(flex = 4'f32 + 18'f32 * c1, spread = 4'f32 - 10'f32 * c1, twist = 14'f32 * c1)
  result.thumbProx = joint(flex = 4'f32 + 22'f32 * c1)
  result.thumbDist = joint(flex = 2'f32 + 24'f32 * c1)

  result.indexProx = joint(flex = 4'f32 + 36'f32 * c0, spread = 4'f32 * (1'f32 - c0))
  result.indexMid = joint(flex = 6'f32 + 44'f32 * c0)
  result.indexDist = joint(flex = 4'f32 + 28'f32 * c0)

  result.middleProx = joint(flex = 5'f32 + 44'f32 * c1, spread = 1'f32)
  result.middleMid = joint(flex = 8'f32 + 52'f32 * c1)
  result.middleDist = joint(flex = 5'f32 + 32'f32 * c1)

  result.ringProx = joint(flex = 8'f32 + 52'f32 * c2, spread = -3'f32 * (1'f32 - c2))
  result.ringMid = joint(flex = 10'f32 + 58'f32 * c2)
  result.ringDist = joint(flex = 6'f32 + 36'f32 * c2)

  result.pinkyProx = joint(flex = 11'f32 + 58'f32 * c3, spread = -6'f32 * (1'f32 - c3))
  result.pinkyMid = joint(flex = 12'f32 + 64'f32 * c3)
  result.pinkyDist = joint(flex = 8'f32 + 38'f32 * c3)

proc backlitHand*(t: Tick, cells = 76, bounces = 2, backlight = true): Exposure =
  ## Dramatic off-camera warm golden rim/backlight reveals crimson random-walk SSS
  ## through thin finger webs and fingertips against a moody dark studio backdrop,
  ## while cool front-right key/fill models palm topography, creases, and nails.
  result = composeShot(t, worldPoint(0.03, 0.068, 0.41), worldPoint(0.0, 0.056, 0.0), degrees(30))
  result.light = meshLights(bounces)
  result.light.bloom = 0.04'f32

  let skel = solve(handPoseAt(t))
  let mesh = buildAnatomyMesh(skel, handPads(skel), cells = cells)
  let skin = humanSkin()

  let backWindow = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * 0.36'f32, (v - 0.5'f32) * 0.42'f32, 0))
  let fillPanel = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint(0, (u - 0.5'f32) * 0.55'f32, (v - 0.5'f32) * 0.55'f32))

  let sunBack = enamel(vec3(0, 0, 0), metal = 0,
    glow = if backlight: vec3(32.0, 17.5, 9.2) else: vec3(0, 0, 0))
  let softKey = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(1.55, 1.55, 1.75))
  let rimWarm = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(2.4, 1.75, 1.25))
  let backdrop = enamel(vec3(0.015, 0.014, 0.017), metal = 0, roughness = 0.96)

  let handPose = yaw(degrees(22).toRadians) * roll(degrees(-7).toRadians)
  let handRoot = root().child("hand", handPose)

  assembly result.art, root():
    part "backdrop", blockMesh(vec3(3.0, 2.2, 0.08)), backdrop, moveBy(0, 0.05, -0.80)
    group "hand", handPose:
      part "flesh", mesh, skin
    # Front-right soft fill to sculpt creases, pores, and palm relief
    part "frontFill", fillPanel, softKey, moveBy(0.42, 0.14, 0.46) * yaw(degrees(-35).toRadians)
    # Subtle upper-left edge rim light
    part "edgeRim", fillPanel, rimWarm, moveBy(-0.46, 0.24, 0.10) * yaw(degrees(68).toRadians)
  if backlight:
    # Positioned off-camera behind-left so the studio backdrop stays deep and moody
    # while golden backlight streams cleanly through the fingers and webs!
    assembly result.art, root():
      part "sunWindow", backWindow, sunBack, moveBy(-0.34, 0.11, -0.20) * yaw(degrees(52).toRadians)

  result.art.addNails(handRoot, skel)

when isMainModule:
  film(proc(t: Tick): Exposure = backlitHand(t))
