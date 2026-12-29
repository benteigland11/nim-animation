## Programmatic human optics study: anatomical eye with dielectric corneal
## refraction (IOR = 1.376) over an open-aperture sclera, recessed concave fibrous
## iris, wet tear film, sculpted SSS orbital eyelids, and coordinated gaze + blink.
import std/math
import ../../src/sculpt

# Wet living sclera with warm random-walk SSS and fine peripheral capillaries.
material pub scleraMat:
  base:
    albedo = vec3(0.84, 0.79, 0.74)
    roughness = 0.14
    metal = 0.0
    coat = 0.94
    coatRoughness = 0.028
    sss = 0.82
    sssRadius = vec3(0.0045'f32, 0.0018'f32, 0.0011'f32)
  field:
    let radial = sqrt(local[0] * local[0] + local[1] * local[1])
    let periphery = smoothstep(0.0064'f32, 0.0115'f32, radial)
    let veins = smoothstep(0.75'f32, 0.93'f32, ridged3(local * 185'f32, 4, seed = 43'u32))
    let cornerWarm = smoothstep(0.0058'f32, 0.0116'f32, radial)
  surface:
    albedo = lerp(albedo, vec3(0.82, 0.64, 0.58), cornerWarm * 0.30'f32)
    albedo = lerp(albedo, vec3(0.64, 0.14, 0.12), veins * periphery * 0.62'f32)

# Recessed concave fibrous iris: radial collagen stroma, warm amber-gold collarette,
# deep dark limbal ring, and radial crypt micro-relief.
material pub humanIris:
  base:
    albedo = vec3(0.10, 0.25, 0.24)
    roughness = 0.48
    metal = 0.0
    sss = 0.28
    sssRadius = vec3(0.0015'f32, 0.0010'f32, 0.0008'f32)
  field:
    let r = sqrt(local[0] * local[0] + local[1] * local[1])
    let rNorm = clamp((r - 0.0020'f32) / 0.0040'f32, 0'f32, 1'f32)
    let ang = arctan2(local[1], local[0])
    let spokes = fbm3(vec3(cos(ang) * 8.5'f32, sin(ang) * 8.5'f32, rNorm * 2.2'f32), 4, seed = 67'u32) * 0.5'f32 + 0.5'f32
    let fineFibers = sin(ang * 72'f32 + 4.8'f32 * spokes) * 0.5'f32 + 0.5'f32
    let collarette = exp(-pow((rNorm - 0.24'f32) / 0.17'f32, 2'f32))
    let limbus = smoothstep(0.76'f32, 0.98'f32, rNorm)
    let crypt = smoothstep(0.50'f32, 0.86'f32, ridged3(vec3(cos(ang) * 5.0'f32, sin(ang) * 5.0'f32, rNorm * 3.8'f32), 3, seed = 109'u32))
  surface:
    let deepBlueGreen = lerp(vec3(0.04, 0.15, 0.18), vec3(0.22, 0.42, 0.34), spokes * 0.65'f32 + fineFibers * 0.35'f32)
    let amberRing = vec3(0.62, 0.34, 0.09)
    albedo = lerp(deepBlueGreen, amberRing, collarette * (0.50'f32 + 0.50'f32 * spokes))
    albedo = albedo * (0.58'f32 + 0.58'f32 * crypt)
    albedo = lerp(albedo, vec3(0.025, 0.045, 0.055), limbus * 0.90'f32)
  relief(eps = 0.00010'f32):
    0.00022'f32 * fineFibers * (1'f32 - limbus * 0.4'f32) + 0.00028'f32 * crypt

# Transparent refractive corneal dome (IOR = 1.376): genuinely refracts the iris
# behind it while catching razor-sharp Fresnel reflections of the studio window.
material pub corneaMat:
  base:
    albedo = vec3(0.992, 0.996, 1.0)
    roughness = 0.025
    metal = 0.0
    refract = 1.0
    ior = 1.376

# Soft dermal skin framing the orbital eye socket with warm flesh tone, pores, and sheen.
material pub eyelidSkin:
  base:
    albedo = vec3(0.68, 0.43, 0.32)
    roughness = 0.44
    metal = 0.0
    coat = 0.16
    coatRoughness = 0.20
    sheen = 0.42
    sss = 0.25
    sssRadius = vec3(0.0028'f32, 0.0009'f32, 0.0004'f32)
  field:
    let pores = valueNoise3(local * 320'f32, seed = 37'u32)
    let mottle = fbm3(local * 48'f32, 3, seed = 59'u32)
    let lidLine = sin(local[1] * 320'f32 + 2.0'f32 * mottle) * 0.5'f32 + 0.5'f32
    let rimDark = 1'f32 - smoothstep(0.0005'f32, 0.0030'f32, uv[1])
  surface:
    albedo = albedo * (0.94'f32 + 0.10'f32 * mottle)
    # Subtle warm lash-margin shading right along the inner eyelid edge
    albedo = lerp(albedo, vec3(0.32, 0.16, 0.13), rimDark * 0.55'f32)
  relief(eps = 0.00018'f32):
    0.00009'f32 * pores + 0.00008'f32 * lidLine

proc scleraShellMesh(globeR, limbusR: float32): Mesh =
  ## Revolved eyeball sclera with an unobstructed front circular aperture for the iris
  ## and an inner dark choroid cavity behind the iris plane.
  var pts: seq[Profile]
  let startAng = arcsin(clamp(limbusR / globeR, 0.1'f32, 0.9'f32))
  let steps = 40
  # Outer sclera from limbus rim (+Y pole) around to posterior pole (-Y pole).
  for i in 0..steps:
    let a = startAng + (float32(PI) - startAng) * (float32(i) / float32(steps))
    let r = if i == steps: 0'f32 else: max(0'f32, sin(a) * globeR)
    pts.add (r, cos(a) * globeR)
  # Return along inner wall to form a watertight closed shell behind the limbus.
  let innerR = globeR * 0.86'f32
  for i in countdown(steps, 0):
    let a = startAng + (float32(PI) - startAng) * (float32(i) / float32(steps))
    let r = if i == steps: 0'f32 else: max(0'f32, sin(a) * innerR)
    pts.add (r, cos(a) * innerR)
  # Close seamlessly back to outer limbus rim.
  pts.add (sin(startAng) * globeR, cos(startAng) * globeR)
  revolve(pts, 72)

proc irisDiscMesh(pupilR, irisR: float32): Mesh =
  ## Slightly concave anterior iris plane seated cleanly inside the sclera limbus.
  patch(64, 24, proc(u, v: float32): Point[Local] =
    let a = u * Turn
    let r = pupilR + (irisR - pupilR) * v
    let z = 0.0096'f32 - 0.00045'f32 * (1'f32 - v)
    localPoint(cos(a) * r, sin(a) * r, z))

proc corneaDomeMesh(corneaR: float32): Mesh =
  ## Single-interface convex corneal dome (bottom-to-top profile = outward +Z normals!).
  revolve(@[
    (corneaR, 0.0103'f32),
    (0.0056'f32, 0.0109'f32),
    (0.0046'f32, 0.0119'f32),
    (0.0032'f32, 0.0128'f32),
    (0.0016'f32, 0.0134'f32),
    (0'f32, 0.0136'f32),
  ], 72)

proc orbitalSocketMesh(blinkAmt: float32): Mesh =
  ## Sculpted continuous almond-shaped eyelid mask fitting tightly onto the 12mm globe.
  let openHeight = lerp(0.0056'f32, 0.0004'f32, blinkAmt)
  let uSteps = 72
  let vSteps = 20
  patch(uSteps, vSteps, proc(u, v: float32): Point[Local] =
    let a = u * Turn
    let ca = cos(a)
    let sa = sin(a)
    # Almond palpebral fissure narrower than globe diameter so corners seat cleanly on sclera.
    let archW = 0.0108'f32
    let upperBoost = if sa > 0: 1.18'f32 else: 0.82'f32
    let cornerPinch = pow(abs(sa), 0.72'f32)
    let rInnerX = ca * archW
    let rInnerY = (if sa >= 0: 1'f32 else: -1'f32) * cornerPinch * openHeight * upperBoost + 0.0004'f32
    let rOuterX = ca * 0.036'f32
    let rOuterY = sa * 0.028'f32
    let radial = v * v * (3'f32 - 2'f32 * v)
    let x = lerp(rInnerX, rOuterX, radial)
    let y = lerp(rInnerY, rOuterY, radial)
    let r2 = x * x + y * y
    let lidRoll = 0.0020'f32 * sin(clamp(v * 3.8'f32, 0'f32, 1'f32) * float32(PI))
    let browShelf = 0.0042'f32 * smoothstep(0.0085'f32, 0.021'f32, y)
    let z = sqrt(max(0.00001'f32, 0.0128'f32 * 0.0128'f32 - min(r2, 0.0124'f32 * 0.0124'f32))) +
            lidRoll + browShelf - 0.0035'f32 * radial
    localPoint(x, y, z))

proc humanEye*(t: Tick, bounces = 3, withCornea = true): Exposure =
  ## Close-up anatomical eye study verifying corneal refraction, fibrous iris,
  ## studio window catchlights, wet sclera SSS, and sculpted orbital eyelids.
  result = composeShot(t, worldPoint(0.006, 0.002, 0.064), worldPoint(0, 0.0005, 0.009), degrees(24))
  result.light = meshLights(bounces)
  result.light.bloom = 0.04'f32

  let sec = float32(int64(t)) / 48000'f32
  let gazeYaw = degrees(7'f32 * sin(sec * 1.1'f32)).toRadians
  let gazePitch = degrees(3'f32 * cos(sec * 0.7'f32)).toRadians
  let eyePose = yaw(gazeYaw) * pitch(gazePitch)

  let pupilMat = enamel(vec3(0.003, 0.003, 0.004), metal = 0, roughness = 0.96)
  let darkBg = enamel(vec3(0.014, 0.013, 0.016), metal = 0, roughness = 0.96)
  let windowPane = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * 0.045'f32, (v - 0.5'f32) * 0.055'f32, 0))
  let daylight = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(6.8, 6.4, 5.8))
  let coolFill = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(1.1, 1.35, 1.75))
  let mullion = enamel(vec3(0.02, 0.02, 0.02), metal = 0, roughness = 0.8)

  # Revolved meshes use +Y as axis of symmetry; rotate +90 deg around X to face +Z.
  let faceZ = pitch(degrees(90).toRadians)
  let blinkAmt = blink(sec, 3.6'f32, 0.8'f32)

  let caruncleMat = enamel(vec3(0.68, 0.28, 0.24), metal = 0, roughness = 0.22, coat = 0.85, coatRoughness = 0.04)

  assembly result.art, root():
    part "backdrop", blockMesh(vec3(0.5, 0.4, 0.01)), darkBg, moveBy(0, 0, -0.05)
    group "eyeball", eyePose:
      part "sclera", scleraShellMesh(0.012'f32, 0.0058'f32), scleraMat(), faceZ
      part "pupil", ball(0.0021'f32, 24, 12), pupilMat, moveBy(0, 0, 0.0090'f32) * stretch(1, 1, 0.22)
      part "iris", irisDiscMesh(0.0019'f32, 0.0065'f32), humanIris()
    # Continuous almond-shaped orbital eyelids + nestled medial caruncle
    part "orbitalLids", orbitalSocketMesh(blinkAmt), eyelidSkin()
    part "caruncle", ball(0.0016'f32, 24, 16), caruncleMat, moveBy(-0.0094'f32, 0.0002'f32, 0.0052'f32) * stretch(1.1, 0.75, 0.65)
    # Twin-pane studio window off upper-left for crisp corneal catchlight + iris detail
    group "window", moveBy(-0.055, 0.052, 0.088) * yaw(degrees(-30).toRadians) * pitch(degrees(26).toRadians):
      part "paneA", windowPane, daylight, moveBy(-0.026, 0, 0)
      part "paneB", windowPane, daylight, moveBy(0.026, 0, 0)
      part "bar", blockMesh(vec3(0.007, 0.062, 0.004)), mullion, moveBy(0, 0, -0.003)
    part "coolRim", windowPane, coolFill, moveBy(0.085, -0.01, 0.055) * yaw(degrees(55).toRadians)
  if withCornea:
    assembly result.art, root().child("eyeball", eyePose):
      part "cornea", corneaDomeMesh(0.0059'f32), corneaMat(), faceZ

when isMainModule:
  film(proc(t: Tick): Exposure = humanEye(t))
