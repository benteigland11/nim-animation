## Tests for compile-time `rig` metaprogramming, watertight implicit flesh meshing,
## random-walk subsurface scattering, dielectric refraction, and backlit hand causality.
import std/math
import ../../src/sculpt
import ../../examples/sculpt/hand
import ../../examples/sculpt/eye

# ---------------------------------------------------------------------------
# 1. Compile-time `rig` and optical `material` validation checks
# ---------------------------------------------------------------------------
static:
  doAssert not compiles(block:
    rig DupBone:
      bone a:
        length = 0.1'f32
      bone a:
        length = 0.1'f32)
  doAssert not compiles(block:
    rig BadParent:
      bone a, parent = missing:
        length = 0.1'f32)
  doAssert not compiles(block:
    rig ForwardParent:
      bone a, parent = b:
        length = 0.1'f32
      bone b:
        length = 0.1'f32)
  doAssert not compiles(block:
    rig InvertedRange:
      bone a:
        length = 0.1'f32
        flex = 50.0..10.0)
  doAssert not compiles(block:
    rig BadLength:
      bone a:
        length = -0.05'f32)
  doAssert not compiles(block:
    material badSss:
      base:
        sss = 1.5)
  doAssert not compiles(block:
    material badIor:
      base:
        ior = 0.8)
  doAssert not compiles(block:
    material badRefract:
      base:
        refract = -0.1)

# ---------------------------------------------------------------------------
# 2. Forward kinematics, anatomical ROM limits, and strain-coupled flesh mesh
# ---------------------------------------------------------------------------
block:
  var overPose = defaultHumanHandPose()
  overPose.indexProx = joint(flex = 160'f32) # Exceeds physiological 88 deg max
  let clamped = solve(overPose, clampLimits = true)
  doAssert approxEq(clamped.bones[clamped.findBone("indexProx")].flexDeg, 88'f32)
  doAssert clamped.bones[clamped.findBone("indexProx")].strain > 0.95'f32

  var rejected = false
  try:
    discard solve(overPose, clampLimits = false)
  except ValueError:
    rejected = true
  doAssert rejected

  let skelOpen = solve(handPoseAt(Tick(0)))
  let skelCurl = solve(handPoseAt(Tick(48000 * 2)))
  # Verify true anatomical thumb opposition: curling brings thumb tip inward (+X/+Z)
  # and strictly closer to the opposing index fingertip (never bending backwards!).
  let thumbOpen = skelOpen.bones[skelOpen.findBone("thumbDist")].endPos
  let thumbCurl = skelCurl.bones[skelCurl.findBone("thumbDist")].endPos
  let indexOpen = skelOpen.bones[skelOpen.findBone("indexDist")].endPos
  let indexCurl = skelCurl.bones[skelCurl.findBone("indexDist")].endPos
  doAssert thumbCurl[0] > thumbOpen[0] + 0.015'f32 # Opposes inward across palm (+X)
  doAssert thumbCurl[2] > thumbOpen[2] + 0.015'f32 # Flexes palmar (+Z)
  doAssert length(thumbCurl - indexCurl) < length(thumbOpen - indexOpen) * 0.65'f32

  let meshOpen = buildAnatomyMesh(skelOpen, handPads(skelOpen), cells = 36)
  let meshCurl = buildAnatomyMesh(skelCurl, handPads(skelCurl), cells = 36)
  doAssert meshOpen.varying.len == meshOpen.vertices.len
  doAssert meshCurl.varying.len == meshCurl.vertices.len

  var openStrain, curlStrain: float32
  for v in meshOpen.varying: openStrain += v[0]
  for v in meshCurl.varying: curlStrain += v[0]
  openStrain /= float32(meshOpen.varying.len)
  curlStrain /= float32(meshCurl.varying.len)
  doAssert curlStrain > openStrain * 2.5'f32
  echo "PASS rig macro ROM limits and strain-coupled implicit flesh (open=", openStrain,
       " curl=", curlStrain, ")"

# ---------------------------------------------------------------------------
# 3. Random-walk SSS physical translucency + spectral red-shift + furnace energy
# ---------------------------------------------------------------------------
block:
  proc measureBacklitSlab(sssWeight: float32): Vec3 =
    var shot = composeShot(Tick(0), worldPoint(0, 0, 0.30), worldPoint(0, 0, 0), degrees(12))
    let slab = blockMesh(vec3(0.08, 0.08, 0.008)) # 8mm thick skin slab
    let skin = enamel(vec3(0.75, 0.55, 0.45), metal = 0, roughness = 0.45,
                      sss = sssWeight, sssRadius = vec3(0.0065, 0.0018, 0.0008))
    let lamp = patch(1, 1, proc(u, v: float32): Point[Local] =
      localPoint((u - 0.5'f32) * 0.16'f32, (v - 0.5'f32) * 0.16'f32, 0))
    let backGlow = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(18, 18, 18))
    assembly shot.art, root():
      part "slab", slab, skin
      part "backlight", lamp, backGlow, moveBy(0, 0, -0.05)
    let img = render(shot.art, 9, 9, meshLights(1), 256, 4, linear = true)
    let c = img.rgba[4 * 9 + 4]
    doAssert isFinite(c) and c[0] >= 0 and c[1] >= 0 and c[2] >= 0
    [c[0], c[1], c[2]]

  let opaqueFront = measureBacklitSlab(0'f32)
  let sssFront = measureBacklitSlab(1'f32)
  doAssert opaqueFront == default(Vec3)
  doAssert sssFront[0] > 0.02'f32
  doAssert sssFront[0] > 2.2'f32 * sssFront[1] and sssFront[1] > 1.5'f32 * sssFront[2]

  # Energy conservation white furnace test with full random-walk SSS.
  var furnace = composeShot(Tick(0), worldPoint(0, 0, 0.25), worldPoint(0, 0, 0), degrees(10))
  let skyGlow = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(1, 1, 1))
  let sssBall = enamel(vec3(0.78, 0.55, 0.42), metal = 0, roughness = 0.4,
                       sss = 1.0, sssRadius = vec3(0.005, 0.002, 0.001))
  assembly furnace.art, root():
    part "orb", ball(0.03, 32, 16), sssBall
    part "dome", ball(3.0, 24, 12), skyGlow
  let fImg = render(furnace.art, 7, 7, meshLights(2), 256, 4, linear = true)
  let fc = fImg.rgba[3 * 7 + 3]
  doAssert fc[0] > 0.35'f32 and fc[0] <= 1.08'f32 and fc[1] <= 1.08'f32 and fc[2] <= 1.08'f32
  echo "PASS random-walk SSS backlit RGB=", sssFront, " vs opaque=", opaqueFront, " furnace=", fc[0]

# ---------------------------------------------------------------------------
# 4. Dielectric refraction + corneal transmission & catchlight check
# ---------------------------------------------------------------------------
block:
  let cfg = take(width = 96, samples = 48, workers = 8, slices = 1)
  let withLens = expose(proc(t: Tick): Exposure = humanEye(t, 3, withCornea = true), 0, cfg, linearOutput = true)
  let withoutLens = expose(proc(t: Tick): Exposure = humanEye(t, 3, withCornea = false), 0, cfg, linearOutput = true)
  var peakCornea = 0'f32
  var irisGreenSum = 0'f32
  for y in 14..<40:
    for x in 32..<64:
      let c = withLens.image.rgba[y * withLens.image.width.int + x]
      doAssert isFinite(c)
      peakCornea = max(peakCornea, max(c[0], max(c[1], c[2])))
      irisGreenSum += c[1]
  doAssert irisGreenSum > 0.5'f32 # Iris transmits cleanly through refractive cornea
  doAssert peakCornea > 0.35'f32  # Crisp studio window catchlight on cornea
  doAssert withLens.image.rgba != withoutLens.image.rgba
  echo "PASS corneal refraction peakCatchlight=", peakCornea, " irisGreenSum=", irisGreenSum

# ---------------------------------------------------------------------------
# 5. Backlit hand causal check: turning backlight on adds crimson SSS to front
# ---------------------------------------------------------------------------
block:
  let cfg = take(width = 128, samples = 48, workers = 8, slices = 1)
  let lit = expose(proc(t: Tick): Exposure = backlitHand(t, cells = 44, bounces = 2, backlight = true), 0, cfg, linearOutput = true)
  let unlit = expose(proc(t: Tick): Exposure = backlitHand(t, cells = 44, bounces = 2, backlight = false), 0, cfg, linearOutput = true)
  var litR, unlitR, litB, unlitB: float32
  for i, label in lit.image.labels:
    if label == 2: # hand/flesh piece
      litR += lit.image.rgba[i][0]
      litB += lit.image.rgba[i][2]
      unlitR += unlit.image.rgba[i][0]
      unlitB += unlit.image.rgba[i][2]
  let deltaR = litR - unlitR
  let deltaB = litB - unlitB
  doAssert deltaR > 2.0'f32 and deltaR > 2.0'f32 * max(deltaB, 1e-4'f32)
  echo "PASS backlit hand causal SSS deltaR=", deltaR, " vs deltaB=", deltaB
