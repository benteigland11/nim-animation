## Programmatic human portrait study driven purely by the sculpt engine:
## `directHead` -> `addHumanHead` (watertight SSS head + facial zone maps +
## twin coupled refractive IOR=1.376 eyes + eyelashes + surface-anchored brows +
## collision-draped clumped scalp hair) under Rembrandt key + warm backlit rim.
import std/math
import ../../src/sculpt

material knitSweater:
  base:
    albedo = vec3(0.036, 0.038, 0.044)
    roughness = 0.88
    metal = 0.0
    sheen = 0.86
    sss = 0.0
  field:
    let rib = sin(local[0] * 1450'f32 + 0.6'f32 * fbm3(local * 45'f32, 2, seed = 17'u32)) * 0.5'f32 + 0.5'f32
    let stitch = sin(local[1] * 2100'f32 + 1.8'f32 * rib) * 0.5'f32 + 0.5'f32
    let weave = rib * 0.65'f32 + stitch * 0.35'f32
    let lint = valueNoise3(local * 320'f32, seed = 61'u32)
  surface:
    albedo = albedo * (0.84'f32 + 0.28'f32 * weave + 0.08'f32 * lint)
    roughness = clamp(0.84'f32 + 0.12'f32 * (1'f32 - weave), 0.75'f32, 0.96'f32)
  relief(eps = 0.00035'f32):
    0.00038'f32 * weave + 0.00008'f32 * lint

proc portrait*(t: Tick, cells = 104, hairStrands = 11000, bounces = 2): Exposure =
  let sec = float32(int64(t)) / 48000'f32
  # Smooth director motion: angled 3/4 head pose with warm direct camera eye contact at t=0s ->
  # gentle head turn & warm Duchenne smile at t=2s.
  let turn = ease(0.4'f32, 2.0'f32, sec)
  let gazeYaw = lerp(-14'f32, 12'f32, turn)
  let gazePitch = lerp(0.5'f32, 2.0'f32, turn)
  let smile = lerp(0.18'f32, 0.68'f32, turn)
  let brow = lerp(0.02'f32, 0.24'f32, turn)
  var state = directHead(gazeYaw, gazePitch, sec, smile = smile, browLift = brow)
  # Warm portrait eye contact: eyes counter-turn slightly back toward the 85mm camera lens!
  state.gazeYawDeg = -state.headYawDeg + lerp(1.2'f32, 0.8'f32, turn)
  state.gazePitchDeg = -state.headPitchDeg * 0.5'f32 + lerp(-0.5'f32, 0.5'f32, turn)

  # Tack-sharp 85mm f/5.6 studio portrait lens focused cleanly across the whole face (focus = 0.706m,
  # aperture = 0.0018m -> nose tip through ears razor-sharp, subtle optical bokeh on far background).
  result = composeShot(t, worldPoint(0.02, -0.015, 0.78), worldPoint(0.0, -0.032, 0.0), degrees(26))
  result.light = meshLights(bounces)
  result.light.bloom = 0.012'f32
  result.light.focus = 0.706'f32
  result.light.aperture = 0.0018'f32
  result.light.stratifyLens = true

  # Crisp Rembrandt studio key softbox (sculptural shadows + razor-sharp pinpoint corneal catchlights)
  let keySoftbox = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * 0.42'f32, (v - 0.5'f32) * 0.48'f32, 0))
  let fillCard = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * 0.58'f32, (v - 0.5'f32) * 0.64'f32, 0))
  let rimStrip = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * 0.22'f32, (v - 0.5'f32) * 0.54'f32, 0))

  let keyLight = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(11.2, 10.3, 9.2))
  let warmFill = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(1.18, 1.02, 0.92))
  let warmRim = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(24.0, 16.5, 10.5))
  let backdrop = enamel(vec3(0.022, 0.020, 0.024), metal = 0, roughness = 0.96)

  assembly result.art, root():
    part "backdrop", blockMesh(vec3(3.0, 2.4, 0.08)), backdrop, moveBy(0, 0, -0.85)
    # Rembrandt 30-degree studio key softbox (lands a crisp 10:30 catchlight right on the iris/pupil!)
    part "keyBox", keySoftbox, keyLight, moveBy(-0.44, 0.25, 0.66) * yaw(degrees(-30).toRadians) * pitch(degrees(18).toRadians)
    # Soft neutral-warm bounce fill on shadow side (keeps sclera natural without cyan cast)
    part "fillBox", fillCard, warmFill, moveBy(0.70, 0.05, 0.54) * yaw(degrees(48).toRadians)
    # Off-camera golden rim behind-right to ignite backlit ear SSS, cheek vellus fuzz, & hair halo
    part "rimBack", rimStrip, warmRim, moveBy(0.54, 0.16, -0.26) * yaw(degrees(122).toRadians)

  # One engine call assembles the entire coordinated human head, eyes, brows, lashes, and hair.
  addHumanHead(result.art, root(), "subject", state, cells = cells, hairStrands = hairStrands)

  # Tailored charcoal ribbed-knit scoop-neck sweater draped cleanly over the lower clavicles/shoulders
  # (matched to bust pose + generous shoulder clearance so skin never clips during head turns).
  let sweater = patch(48, 18, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let sa = sin(ang)
    let ca = cos(ang)
    # Scoop neckline dips gracefully below the jugular notch (-0.166) and wraps both shoulders
    let frontDip = max(0'f32, ca)
    let neckY = -0.164'f32 - 0.020'f32 * frontDip * frontDip
    let y = lerp(neckY, -0.236'f32, v)
    let rx = lerp(0.114'f32, 0.194'f32, pow(v, 0.65'f32))
    let fz = lerp(0.056'f32, 0.088'f32, v)
    let bz = lerp(-0.076'f32, -0.098'f32, v)
    let x = rx * sa
    let z = if ca >= 0'f32: fz * ca else: -bz * ca
    # Subtle rolled collar rib at v ~ 0
    let collarPuff = 0.0042'f32 * exp(-pow(v / 0.15'f32, 2'f32))
    localPoint(x * (1'f32 + collarPuff * 2'f32), y, z + (if ca >= 0'f32: collarPuff else: -collarPuff)))
  let bodyPose = moveBy(0, (state.breathPhase - 0.5'f32) * 0.004'f32, 0) *
                 yaw(degrees(state.headYawDeg).toRadians) *
                 pitch(degrees(-state.headPitchDeg).toRadians) *
                 roll(degrees(state.headRollDeg).toRadians)
  result.art.put(root(), "wardrobe", sweater, knitSweater(), bodyPose)

when isMainModule:
  film(proc(t: Tick): Exposure = portrait(t))
