## Class-A Catmull-Clark Automotive & 2005-2006 Ford GT Supercar Kit (`sculpt/auto_body`).
##
## Combines true Catmull-Clark subdivided Class-A bodywork (`sculpt/class_a_surface` +
## `sculpt/subdiv`) with Breakwater-grade automotive hardware (`cg/modeling_automotive_body_nim`
## wheels, Michelin tread, 10-spoke forged BBS rims, cross-drilled rotors, Brembo calipers,
## sculpted cockpit, and supercharged 5.4L DOHC V8 engine bay):
## 1. Pure-geometry conversion (`toSculptAutoMesh`) + Class-A Catmull-Clark panel builders
##    preserving vehicle rest-space coordinates in `mesh.varying` so twin pearl-white Le Mans
##    stripes and pin-bordered rocker stripes stay glued to every moving panel.
## 2. Physically-calibrated automotive shaders (`markIVClearcoat` / `leMansRedPaint` with
##    mirror-sharp `coat = 1.0`, `coatRoughness = 0.018`; crystal-clear `autoGlassFinish`;
##    `tireRubberFinish`, `forgedAlloyFinish`, `caliperRedFinish`, `carbonTrimFinish`,
##    fiery ruby-amber `taillightGlowFinish`, `amberMarkerFinish`, `fordBlueEmblemFinish`).
## 3. All 10 modular per-panel 2005-2006 Ford GT subassembly emitters (`emitFordGtNose`,
##    `emitFordGtHood`, `emitFordGtFrontFender`, `emitFordGtGreenhouse`, `emitFordGtCockpit`,
##    `emitFordGtDoor`, `emitFordGtRearQuarter`, `emitFordGtEngineBay`, `emitFordGtClamshell`,
##    `emitFordGtDiffuserHalf`) plus `emitFordGtVehicle`.
##
## Coordinate Frame (right-handed Cartesian, metres):
## - Origin: ground center of vehicle (`y = 0` at tire contact patch, `x = 0` centerline,
##   `z = 0` wheelbase midpoint).
## - `+X`: starboard (right), `+Y`: up, `+Z`: forward (nose).
import std/math
import ./[api, forms, surface, asset_craft, industrial, class_a_surface]
import ../../cg/modeling_automotive_body_nim/src/automotive_body_lib as abl

export api, forms, surface, class_a_surface, abl

# ---------------------------------------------------------------------------
# 1. RawAutoMesh -> Validated Sculpt Mesh (with vehicle rest-space `varying`)
# ---------------------------------------------------------------------------
proc toSculptAutoMesh*(raw: RawAutoMesh): Mesh =
  ## Convert a pure `RawAutoMesh` into a validated Sculpt `Mesh`, storing
  ## vehicle rest-space coordinates in `mesh.varying` for panel-locked shading.
  let n = raw.vertices.len
  result = Mesh(
    vertices: newSeq[Point[Local]](n),
    normals: newSeq[Normal[Local]](n),
    uv: raw.uv,
    varying: newSeq[Vec3](n),
    triangles: raw.triangles,
  )
  for i in 0 ..< n:
    let v = raw.vertices[i]
    let nm = raw.normals[i]
    let rp = if i < raw.restPos.len: raw.restPos[i] else: v
    result.vertices[i] = localPoint(v[0], v[1], v[2])
    result.normals[i] = localNormal(nm[0], nm[1], nm[2])
    result.varying[i] = vec3(rp[0], rp[1], rp[2])
  result.validate()

# ---------------------------------------------------------------------------
# 2. Physically-Calibrated Automotive Shaders (`dualSurface` — Class-A Bar)
# ---------------------------------------------------------------------------
dualSurface autoGlassDual:
  let fres = clamp(1.0 - abs(facing), 0.0, 1.0)
  let graze = fres * fres
  let micro = noise(35 * x, 35 * y, 35 * z)
  red = red + 0.032 * graze
  green = green + 0.044 * graze
  blue = blue + 0.058 * graze
  roughness = clamp(0.014 + 0.004 * abs(micro), 0.010, 0.045)
  coat = 1.0
  coatRoughness = 0.008

dualSurface tireRubberDual:
  let dust = ease(0.28, 0.90, noise(21 * x, 25 * y, 23 * z) + 0.42 * noise(140 * x, 169 * y, 132 * z))
  red = red + 0.018 * dust
  green = green + 0.016 * dust
  blue = blue + 0.014 * dust
  roughness = 0.48 + 0.20 * dust
  metal = 0.02
  coat = 0.0

dualSurface forgedAlloyDual:
  let r = sqrt(y * y + z * z)
  let radialCut = sin(1650.0 * r + 0.4 * noise(24 * x, 24 * y, 24 * z)) * (1.0 - ease(0.0008, 0.0028, pixelSpan))
  let grain = noise(95 * x, 95 * y, 95 * z)
  let gain = 0.96 + 0.04 * radialCut + 0.03 * grain
  red = clamp(red * gain, 0.0, 1.0)
  green = clamp(green * gain, 0.0, 1.0)
  blue = clamp(blue * gain, 0.0, 1.0)
  roughness = clamp(roughness + 0.024 * grain + 0.016 * abs(radialCut), 0.09, 0.24)
  metal = 0.97
  coat = 0.30
  coatRoughness = 0.05

dualSurface caliperRedDual:
  let micro = noise(180 * x, 180 * y, 180 * z)
  let gain = 0.96 + 0.05 * micro
  red = red * gain
  green = green * gain
  blue = blue * gain
  roughness = clamp(roughness + 0.02 * micro, 0.11, 0.24)
  coat = 0.98
  coatRoughness = 0.024

dualSurface carbonTrimDual:
  let weave = sin(420.0 * x + 420.0 * z) * sin(420.0 * x - 420.0 * z) * (1.0 - ease(0.0012, 0.004, pixelSpan))
  let micro = noise(110 * x, 110 * y, 110 * z)
  let gain = 0.90 + 0.16 * weave + 0.06 * micro
  red = red * gain
  green = green * gain
  blue = blue * gain
  roughness = clamp(roughness + 0.05 * weave + 0.04 * micro, 0.22, 0.50)
  coat = 0.42
  coatRoughness = 0.12

func leMansRedPaint*(stripeHalfWidth = 0.145'f32,
                     stripeGap = 0.045'f32,
                     rockerYMax = 0.24'f32,
                     roadWear = 0'f32): Finish =
  ## Liquid-mirror Mark IV clearcoat crimson (`markIVClearcoat`: `coat = 1.0`,
  ## `coatRoughness = 0.018`) with razor-sharp twin pearl-white Le Mans stripes and
  ## pin-bordered white side rocker stripe.
  markIVClearcoat(stripeHalfWidth = stripeHalfWidth,
                  stripeGap = stripeGap,
                  rockerYMax = rockerYMax, roadWear = roadWear)

func autoGlassFinish*(): Finish =
  ## Crystal-clear dark-tinted laminated automotive glass (`opacity = 0.61`, `coat = 1.0`)
  ## letting the sculpted interior cockpit seats, dashboard, and steering wheel show through.
  enamel(
    vec3(0.008'f32, 0.020'f32, 0.030'f32),
    metal = 0.08'f32,
    roughness = 0.014'f32,
    coat = 1.0'f32,
    coatRoughness = 0.008'f32,
    ior = 1.52'f32,
  ).coated(opacity = 0.61'f32)

func autoSmokedGlassFinish*(): Finish =
  ## Opaque GPU-paired smoked reflective automotive polycarbonate glass (`dualSurface`).
  enamel(
    vec3(0.012'f32, 0.024'f32, 0.034'f32),
    metal = 0.12'f32,
    roughness = 0.018'f32,
    coat = 1.0'f32,
    coatRoughness = 0.008'f32,
  ).withSurface(autoGlassDual)

func autoRearWindowFinish*(): Finish =
  ## Semi-translucent smoked rear engine-bay polycarbonate cover letting the 5.4L V8 gleam through.
  enamel(
    vec3(0.016'f32, 0.022'f32, 0.030'f32),
    metal = 0.05'f32,
    roughness = 0.016'f32,
    coat = 1.0'f32,
    coatRoughness = 0.008'f32,
    ior = 1.52'f32,
  ).coated(opacity = 0.26'f32)

func autoHeadlightLensFinish*(): Finish =
  ## Crystal-clear optical polycarbonate headlamp cover with razor-sharp wet clearcoat reflections.
  enamel(
    vec3(0.02'f32, 0.03'f32, 0.05'f32),
    metal = 0.04'f32,
    roughness = 0.008'f32,
    coat = 1.0'f32,
    coatRoughness = 0.004'f32,
    ior = 1.54'f32,
  ).coated(opacity = 0.34'f32)

func tireRubberFinish*(): Finish =
  ## Breakwater `roadFilm`-calibrated vulcanized Michelin sidewall & tread rubber.
  enamel(
    vec3(0.014'f32, 0.015'f32, 0.017'f32),
    metal = 0.02'f32,
    roughness = 0.58'f32,
  ).withSurface(tireRubberDual)

func tireTreadFinish*(): Finish =
  ## Slightly dust-lifted performance tread block rubber matching Breakwater `tread`.
  enamel(
    vec3(0.022'f32, 0.025'f32, 0.028'f32),
    metal = 0.03'f32,
    roughness = 0.56'f32,
  ).withSurface(tireRubberDual)

func forgedAlloyFinish*(): Finish =
  ## Bright machined silver BBS forged alloy wheel finish.
  enamel(
    vec3(0.72'f32, 0.74'f32, 0.77'f32),
    metal = 0.97'f32,
    roughness = 0.13'f32,
    coat = 0.30'f32,
    coatRoughness = 0.05'f32,
  ).withSurface(forgedAlloyDual)

func caliperRedFinish*(): Finish =
  ## Deep glossy Brembo red brake caliper finish.
  enamel(
    vec3(0.32'f32, 0.016'f32, 0.010'f32),
    metal = 0.16'f32,
    roughness = 0.14'f32,
    coat = 0.98'f32,
    coatRoughness = 0.024'f32,
  ).withSurface(caliperRedDual)

func carbonTrimFinish*(): Finish =
  ## Satin dark-graphite carbon-weave aerodynamic trim, splitter, grille & diffuser finish.
  enamel(
    vec3(0.024'f32, 0.027'f32, 0.032'f32),
    metal = 0.22'f32,
    roughness = 0.34'f32,
    coat = 0.42'f32,
    coatRoughness = 0.12'f32,
  ).withSurface(carbonTrimDual)

func brakeRotorFinish*(): Finish =
  ## Turned cross-drilled high-carbon iron brake rotor finish.
  enamel(
    vec3(0.48'f32, 0.50'f32, 0.52'f32),
    metal = 0.95'f32,
    roughness = 0.22'f32,
  ).turnedSteel

func exhaustChromeFinish*(): Finish =
  ## Mirror-polished stainless steel exhaust, projector reflector & lug-nut chrome.
  enamel(
    vec3(0.82'f32, 0.84'f32, 0.87'f32),
    metal = 0.985'f32,
    roughness = 0.06'f32,
  )

func headlightReflectorFinish(): Finish =
  ## Sculpted metallic gunmetal-silver multi-reflector bucket finish inside flush headlights.
  enamel(
    vec3(0.30'f32, 0.33'f32, 0.37'f32),
    metal = 0.90'f32,
    roughness = 0.14'f32,
    coat = 0.55'f32,
    coatRoughness = 0.05'f32,
  )

func headlightGlowFinish*(): Finish =
  ## Crisp xenon projector headlamp emitter.
  enamel(
    vec3(0.86'f32, 0.95'f32, 1.0'f32),
    metal = 0.2'f32,
    roughness = 0.10'f32,
    glow = vec3(4.4'f32, 5.0'f32, 5.8'f32),
  )

func taillightGlowFinish*(): Finish =
  ## Fiery deep ruby-crimson Ford GT circular ring taillight LED emitter (rich saturated red!).
  enamel(
    vec3(0.48'f32, 0.005'f32, 0.003'f32),
    metal = 0.06'f32,
    roughness = 0.10'f32,
    coat = 1.0'f32,
    coatRoughness = 0.014'f32,
    glow = vec3(4.6'f32, 0.05'f32, 0.004'f32),
  )

func amberMarkerFinish*(): Finish =
  ## Vivid glowing amber bumper side-marker & turn-signal jewel finish.
  enamel(
    vec3(0.95'f32, 0.34'f32, 0.03'f32),
    metal = 0.10'f32,
    roughness = 0.16'f32,
    coat = 0.96'f32,
    coatRoughness = 0.025'f32,
    glow = vec3(4.0'f32, 1.45'f32, 0.10'f32),
  )

func fordBlueEmblemFinish*(): Finish =
  ## Glossy royal-blue enamel for the classic nose oval emblem.
  enamel(
    vec3(0.012'f32, 0.072'f32, 0.36'f32),
    metal = 0.20'f32,
    roughness = 0.12'f32,
    coat = 1.0'f32,
    coatRoughness = 0.018'f32,
  )

func autoSootFinish(): Finish =
  enamel(vec3(0.006'f32, 0.007'f32, 0.009'f32), metal = 0.14'f32, roughness = 0.62'f32)

func autoLeatherFinish(): Finish =
  enamel(vec3(0.022'f32, 0.023'f32, 0.025'f32), metal = 0.02'f32, roughness = 0.56'f32, coat = 0.12'f32)

func autoBrassFinish(): Finish =
  enamel(vec3(0.562'f32, 0.304'f32, 0.109'f32), metal = 0.955'f32, roughness = 0.192'f32).brushedStock

# ---------------------------------------------------------------------------
# 3. Real-World 2005-2006 Ford GT Specification
# ---------------------------------------------------------------------------
type
  FordGtSpec* = object
    lengthM*: float32
    widthM*: float32
    heightM*: float32
    wheelbaseM*: float32
    frontAxleZ*: float32
    rearAxleZ*: float32
    frontHalfTrack*: float32
    rearHalfTrack*: float32
    frontTireRadius*: float32
    rearTireRadius*: float32
    frontTireWidth*: float32
    rearTireWidth*: float32

func fordGtSpec*(): FordGtSpec =
  ## Authentic 2005-2006 Ford GT dimensions (`4.64 m x 1.95 m x 1.12 m`).
  FordGtSpec(
    lengthM: 4.64'f32,
    widthM: 1.95'f32,
    heightM: 1.12'f32,
    wheelbaseM: 2.71'f32,
    frontAxleZ: 1.36'f32,
    rearAxleZ: -1.35'f32,
    frontHalfTrack: 0.805'f32,
    rearHalfTrack: 0.815'f32,
    frontTireRadius: 0.334'f32,
    rearTireRadius: 0.366'f32,
    frontTireWidth: 0.245'f32,
    rearTireWidth: 0.310'f32,
  )

# ---------------------------------------------------------------------------
# 4. Shared Ford GT Master Surface Curves (C2 Panel Continuity Spine)
# ---------------------------------------------------------------------------
func gtNoseFrontZ(xAbs: float32): float32 {.inline.} =
  ## Smoothly rounded horizontal Ford GT front bumper plan-view curve (`x >= 0`).
  let u = clamp(xAbs / 0.935'f32, 0'f32, 1'f32)
  2.330'f32 - 0.165'f32 * u * u - 0.355'f32 * u * u * u * u

func gtHoodY(z, xAbs: float32): float32 {.inline.} =
  ## Gently crowned, low-slung center hood profile dipping smoothly from cowl (`z=0.86`)
  ## down to the rounded nose (`z=2.04`).
  let t = clamp((z - 0.86'f32) / (2.06'f32 - 0.86'f32), 0'f32, 1'f32)
  let baseY = 0.728'f32 - 0.030'f32 * t - 0.238'f32 * t * t
  let xNorm = clamp(xAbs / 0.56'f32, 0'f32, 1'f32)
  baseY - 0.010'f32 * xNorm * xNorm

# 5. Breakwater-Grade Supercar Hardware Emitters (Wheels, Lights, Exhausts)
# ---------------------------------------------------------------------------
proc addAutoWheel*(art: var Sculpture, site: Mount, name: string,
                   outerR, width, sideSign: float32,
                   tireMat = tireRubberFinish(),
                   rimMat = forgedAlloyFinish(),
                   rotorMat = brakeRotorFinish(),
                   caliperMat = caliperRedFinish(),
                   wheelAngleRad = 0'f32) =
  ## Emit a Breakwater-grade supercar wheel assembly centered at `site`'s origin:
  ## - 96-seg rounded Michelin Pilot Sport tire + 60 pairs of angled chevron tread blocks
  ## - 80-seg forged 10-spoke split-Y BBS deep-dish alloy wheel rim + raised rim lip
  ## - 5 individual chrome hex lug nuts + dark GT center cap with machined silver collar
  ## - 80-seg cross-drilled steel brake rotor (36 dark ventilation drill holes)
  ## - Multi-piston glossy red Brembo brake caliper with twin chrome mounting bolts
  let rimR = outerR * 0.733'f32
  let hubR = rimR * 0.265'f32
  let rotorR = rimR * 0.78'f32
  let rimW = width * 0.94'f32
  let dish = width * 0.123'f32
  let hubFrontX = rimW * 0.5'f32 - dish
  let chromeMat = exhaustChromeFinish()
  let sootMat = autoSootFinish()
  let treadMat = tireTreadFinish()

  let tireM = toSculptAutoMesh(buildTireMesh(outerR = outerR, innerR = rimR * 0.985'f32, width = width,
                                             radialSegs = 96, profileSegs = 32))
  let treadM = toSculptAutoMesh(buildTireTreadMesh(outerR = outerR, width = width, blockCount = 60))
  let rimM = toSculptAutoMesh(buildSpokeRimMesh(rimR = rimR, hubR = hubR, width = rimW,
                                                spokePairs = 5, dishDepth = dish, sides = 80))
  let brakes = buildBrakeAssembly(rotorR = rotorR, width = width * 0.92'f32,
                                  caliperSpanDeg = 54'f32, sideSign = sideSign,
                                  rotorSides = 80, caliperSegs = 20)
  let rotorM = toSculptAutoMesh(brakes.rotor)
  let caliperM = toSculptAutoMesh(brakes.caliper)

  let sideBase =
    if sideSign >= 0'f32: site.child(name, identity[Local, Local]())
    else: site.child(name, yaw(radians(float32(PI))))
  let spinSign = if sideSign >= 0'f32: 1'f32 else: -1'f32
  let spinMount = sideBase.child("spin", pitch(radians(spinSign * wheelAngleRad)))

  art.put(spinMount, "tire", tireM, tireMat)
  art.put(spinMount, "tread", treadM, treadMat)
  art.put(spinMount, "rim", rimM, rimMat)
  art.put(spinMount, "rotor", rotorM, rotorMat)

  for i,ratio in [0.784'f32,0.813,0.895,0.909]:
    let offset=width*[0.494'f32,0.500,0.499,0.492][i]
    art.put(spinMount,"bead_" & $i,torus(outerR*ratio,0.0018,sides=88,slices=5),
      tireMat,moveBy(offset,0,0)*roll(radians(PI.float32/2)))
  art.put(spinMount,"machined_lip",torus(rimR*0.977,0.006,sides=88,slices=8),
    rimMat,moveBy(rimW*0.51,0,0)*roll(radians(PI.float32/2)))
  art.put(sideBase,"axle_shield",cylinderMesh(outerR*0.82,0.015,sides=40),sootMat,
    moveBy(-width*0.44,0,0)*roll(radians(PI.float32/2)))
  let capM = cylinderMesh(hubR * 0.42'f32, 0.010'f32, sides = 24)
  art.put(spinMount, "center_cap", capM, sootMat,
          moveBy(hubFrontX + 0.014'f32, 0'f32, 0'f32) * roll(radians(-float32(PI) * 0.5'f32)))
  let capRing = torus(hubR * 0.44'f32, 0.0028'f32, sides = 24, slices = 8)
  art.put(spinMount, "center_ring", capRing, chromeMat,
          moveBy(hubFrontX + 0.016'f32, 0'f32, 0'f32) * roll(radians(-float32(PI) * 0.5'f32)))

  let lugM = hexBoltMesh(acrossFlats = 0.016'f32, headHeight = 0.011'f32,
                         washerRadius = 0.011'f32, washerHeight = 0.003'f32, shankDepth = 0.005'f32)
  let lugR = hubR * 0.66'f32
  for i in 0 ..< 5:
    let a = float32(i) * float32(2.0 * PI) / 5.0'f32 + 0.314'f32
    art.put(spinMount, "lug_" & $i, lugM, chromeMat,
            moveBy(hubFrontX - 0.002'f32, sin(a) * lugR, cos(a) * lugR) *
            roll(radians(-float32(PI) * 0.5'f32)))

  let rotorThick = clamp(width * 0.92'f32 * 0.11'f32, 0.020'f32, 0.034'f32)
  let rotorFaceX = width * 0.92'f32 * 0.12'f32 + rotorThick * 0.5'f32 + 0.0008'f32
  let holeM = cylinderMesh(0.0042'f32, 0.0025'f32, sides = 8)
  for k in 0 ..< 12:
    let baseA = float32(k) * float32(2.0 * PI) / 12.0'f32
    for row in 0 .. 2:
      let rr = rotorR * (0.58'f32 + float32(row) * 0.145'f32)
      let aa = baseA + float32(row) * 0.085'f32
      art.put(spinMount, "drill_" & $k & "_" & $row, holeM, sootMat,
              moveBy(rotorFaceX, sin(aa) * rr, cos(aa) * rr) *
              roll(radians(-float32(PI) * 0.5'f32)))

  art.put(sideBase, "caliper", caliperM, caliperMat)
  let calCenterA = if sideSign >= 0'f32: 0.35'f32 else: float32(PI) - 0.35'f32
  let calBoltM = hexBoltMesh(acrossFlats = 0.011'f32, headHeight = 0.007'f32,
                             washerRadius = 0.008'f32, washerHeight = 0.002'f32, shankDepth = 0.004'f32)
  let calOutX = width * 0.92'f32 * 0.12'f32 + rotorThick * 2.02'f32
  for bIdx, dAng in [-0.22'f32, 0.22'f32]:
    let a = calCenterA + dAng
    let rB = rotorR * 0.90'f32
    art.put(sideBase, "cal_bolt_" & $bIdx, calBoltM, chromeMat,
            moveBy(calOutX, sin(a) * rB, cos(a) * rB) * roll(radians(-float32(PI) * 0.5'f32)))

proc addHeadlightPod*(art: var Sculpture, site: Mount, name: string,
                      width, height, depth, sideSign: float32,
                      housingMat, lensMat, bulbGlow: Finish) =
  ## Emit a flush, sculpted multi-reflector 2005 Ford GT teardrop headlight assembly:
  ## - Contoured dark charcoal & metallic gunmetal-silver inner multi-reflector bucket
  ## - 3 distinct circular chrome optics (main outer xenon projector, inner high-beam
  ##   multi-reflector bowl, forward amber turn-signal jewel) + horizontal dark divider bar
  ## - Smooth flush curved crystal-clear polycarbonate outer glass bubble with proper +Y
  ##   outward normals (`(col=+X) x (row=-Z) = +Y`)!
  let sgn = if sideSign >= 0'f32: 1'f32 else: -1'f32
  let pod = site.child(name, identity[Local, Local]())
  let hw = width * 0.5'f32
  let hh = height * 0.5'f32
  let hd = depth * 0.5'f32
  let chromeMat = exhaustChromeFinish()
  let reflMat = headlightReflectorFinish()
  let amberMat = amberMarkerFinish()

  # Deep recessed dark-charcoal inner housing bowl + metallic silver multi-reflector floor!
  # Rows go +Z -> -Z (front to back) and cols go -X -> +X so (dP/dc=+X) x (dP/dr=-Z) = +Y OUTWARD UP!
  const zFracs = [1.0'f32, 0.45'f32, -0.20'f32, -1.0'f32]
  const wScale = [0.56'f32, 0.96'f32, 0.98'f32, 0.60'f32]
  var bucketRows = newSeq[seq[Vec3]](4)
  var trayRows = newSeq[seq[Vec3]](4)
  var lensRows = newSeq[seq[Vec3]](4)
  for r in 0 .. 3:
    let zf = zFracs[r]
    let ws = wScale[r]
    let z = hd * zf
    let xEdge = hw * ws
    # Dark outer bucket perimeter sits flush at y = +0.002 and drops deep inside (-hh)
    bucketRows[r] = @[
      vec3(-xEdge,           0.002'f32, z),
      vec3(-xEdge * 0.72'f32, -hh * 0.85'f32, z),
      vec3( 0'f32,           -hh * 0.98'f32, z),
      vec3( xEdge * 0.72'f32, -hh * 0.85'f32, z),
      vec3( xEdge,           0.002'f32, z),
    ]
    # Sculpted metallic silver inner reflector plate nestled cleanly inside the dark bowl
    trayRows[r] = @[
      vec3(-xEdge * 0.80'f32, -hh * 0.45'f32, z * 0.90'f32),
      vec3( 0'f32,           -hh * 0.72'f32, z * 0.92'f32),
      vec3( xEdge * 0.80'f32, -hh * 0.45'f32, z * 0.90'f32),
    ]
    # Smooth convex crystal-clear polycarbonate outer bubble flush with fender contour!
    let crown = if r in 1..2: hh * 0.36'f32 else: hh * 0.08'f32
    lensRows[r] = @[
      vec3(-xEdge * 1.02'f32, 0.003'f32, z * 1.01'f32),
      vec3(-xEdge * 0.55'f32, crown * 0.82'f32, z * 1.01'f32),
      vec3( 0'f32,            crown,            z * 1.02'f32),
      vec3( xEdge * 0.55'f32, crown * 0.82'f32, z * 1.01'f32),
      vec3( xEdge * 1.02'f32, 0.003'f32, z * 1.01'f32),
    ]

  let bucketCage = buildPatchGrid(bucketRows, creaseBorder = true, borderSharpness = 2.8'f32, fillRestVarying = false)
  art.put(pod, "housing", subdivToSculptMesh(bucketCage, levels = 2, preserveRestVarying = false), housingMat)

  let trayCage = buildPatchGrid(trayRows, creaseBorder = true, borderSharpness = 2.4'f32, fillRestVarying = false)
  art.put(pod, "reflector_tray", subdivToSculptMesh(trayCage, levels = 2, preserveRestVarying = false), reflMat)

  # 3 distinct circular chrome multi-reflector optics inside the bucket (matching Photo #1!)
  let projR = min(width * 0.175'f32, depth * 0.115'f32)
  let cupM = cylinderMesh(projR * 1.00'f32, projR * 0.80'f32, sides = 28)
  let bezelM = torus(projR * 0.96'f32, projR * 0.14'f32, sides = 28, slices = 10)
  let bulbM = ball(projR * 0.64'f32, sides = 20, slices = 14)

  # Optic 0: Outer-rear main xenon projector lens
  let p0 = pod.child("optic_main",
    moveBy(sgn * hw * 0.28'f32, -hh * 0.28'f32, -hd * 0.34'f32) * pitch(radians(-0.48'f32)))
  art.put(p0, "cup", cupM, chromeMat, moveBy(0'f32, 0'f32, -projR * 0.30'f32) * pitch(radians(float32(PI) * 0.5'f32)))
  art.put(p0, "bezel", bezelM, chromeMat, pitch(radians(float32(PI) * 0.5'f32)))
  art.put(p0, "bulb", bulbM, bulbGlow, moveBy(0'f32, 0'f32, projR * 0.10'f32) * stretch(1'f32, 1'f32, 0.46'f32))

  # Optic 1: Inner-center high-beam bright chrome multi-reflector bowl
  let p1 = pod.child("optic_high",
    moveBy(-sgn * hw * 0.24'f32, -hh * 0.30'f32, -hd * 0.04'f32) * pitch(radians(-0.48'f32)))
  art.put(p1, "cup", cupM, chromeMat,
          moveBy(0'f32, 0'f32, -projR * 0.28'f32) * pitch(radians(float32(PI) * 0.5'f32)) * stretch(0.92'f32, 0.92'f32, 0.92'f32))
  art.put(p1, "bezel", bezelM, chromeMat, pitch(radians(float32(PI) * 0.5'f32)) * stretch(0.92'f32, 0.92'f32, 0.92'f32))
  art.put(p1, "bulb", bulbM, chromeMat, moveBy(0'f32, 0'f32, projR * 0.06'f32) * stretch(0.72'f32, 0.72'f32, 0.42'f32))

  # Optic 2: Forward-outer amber turn-signal optic inside chrome reflector ring
  let p2 = pod.child("optic_turn",
    moveBy(sgn * hw * 0.20'f32, -hh * 0.34'f32, hd * 0.42'f32) * pitch(radians(-0.44'f32)))
  art.put(p2, "bezel", bezelM, chromeMat, pitch(radians(float32(PI) * 0.5'f32)) * stretch(0.70'f32, 0.70'f32, 0.70'f32))
  art.put(p2, "jewel", bulbM, amberMat, moveBy(0'f32, 0'f32, projR * 0.04'f32) * stretch(0.56'f32, 0.56'f32, 0.40'f32))

  # Sleek dark horizontal optical divider bar tucked cleanly inside the glass (Photo #1!)
  art.put(pod, "divider_bar", blockMesh(vec3(width * 0.76'f32, 0.008'f32, 0.015'f32), metres(0.003'f32), 1),
          housingMat, moveBy(0'f32, -hh * 0.20'f32, hd * 0.16'f32) * yaw(radians(sgn * 0.10'f32)))

  # Flush curved crystal-clear polycarbonate outer lens
  let lensCage = buildPatchGrid(lensRows, creaseBorder = true, borderSharpness = 2.6'f32, fillRestVarying = false)
  art.put(pod, "lens", subdivToSculptMesh(lensCage, levels = 2, preserveRestVarying = false), lensMat)

proc addRingTaillight*(art: var Sculpture, site: Mount, name: string,
                       radius, depth: float32,
                       housingMat, glowMat: Finish) =
  ## Emit an iconic Ford GT glowing ruby-red + warm amber circular multi-LED ring taillight
  ## facing `-Z` (matching real Photo #2): recessed dark housing cup + chrome outer bezel +
  ## deep fiery ruby LED outer ring + concentric warm golden-amber glowing inner core!
  let tl = site.child(name, identity[Local, Local]())
  let chromeMat = exhaustChromeFinish()
  let amberCoreMat = enamel(
    vec3(0.95'f32, 0.44'f32, 0.04'f32),
    metal = 0.08'f32,
    roughness = 0.10'f32,
    coat = 0.98'f32,
    coatRoughness = 0.02'f32,
    glow = vec3(3.6'f32, 1.45'f32, 0.08'f32),
  )

  let cup = cylinderMesh(radius * 1.12'f32, depth, sides = 40)
  art.put(tl, "cup", cup, housingMat, moveBy(0'f32, 0'f32, depth * 0.35'f32) * pitch(radians(float32(PI) * 0.5'f32)))

  let chromeRim = torus(radius * 1.02'f32, radius * 0.068'f32, sides = 44, slices = 12)
  art.put(tl, "bezel", chromeRim, chromeMat, moveBy(0'f32, 0'f32, -depth * 0.08'f32) * pitch(radians(float32(PI) * 0.5'f32)))

  let outerRing = torus(radius * 0.78'f32, radius * 0.19'f32, sides = 44, slices = 14)
  art.put(tl, "glow_ring", outerRing, glowMat, moveBy(0'f32, 0'f32, -depth * 0.14'f32) * pitch(radians(float32(PI) * 0.5'f32)))

  let midChrome = torus(radius * 0.50'f32, radius * 0.042'f32, sides = 36, slices = 8)
  art.put(tl, "inner_bezel", midChrome, chromeMat, moveBy(0'f32, 0'f32, -depth * 0.12'f32) * pitch(radians(float32(PI) * 0.5'f32)))

  let innerAmberRing = torus(radius * 0.34'f32, radius * 0.095'f32, sides = 32, slices = 10)
  art.put(tl, "inner_amber", innerAmberRing, amberCoreMat, moveBy(0'f32, 0'f32, -depth * 0.13'f32) * pitch(radians(float32(PI) * 0.5'f32)))

  let innerDisk = cylinderMesh(radius * 0.24'f32, depth * 0.25'f32, sides = 28)
  art.put(tl, "inner_optic", innerDisk, amberCoreMat, moveBy(0'f32, 0'f32, -depth * 0.08'f32) * pitch(radians(float32(PI) * 0.5'f32)))

proc addSingleExhaustTip(art: var Sculpture, site: Mount, name: string,
                         pipeRadius, length: float32,
                         chromeMat, boreMat: Finish) =
  let pipe = cylinderMesh(pipeRadius, length, sides = 36)
  let lip = torus(pipeRadius * 0.92'f32, pipeRadius * 0.14'f32, sides = 36, slices = 12)
  let bore = cylinderMesh(pipeRadius * 0.78'f32, length * 0.96'f32, sides = 28)
  let pMount = site.child(name, identity[Local, Local]())
  art.put(pMount, "pipe", pipe, chromeMat,
          moveBy(0'f32, 0'f32, length * 0.5'f32) * pitch(radians(float32(PI) * 0.5'f32)))
  art.put(pMount, "lip", lip, chromeMat,
          moveBy(0'f32, 0'f32, -pipeRadius * 0.04'f32) * pitch(radians(float32(PI) * 0.5'f32)))
  art.put(pMount, "bore", bore, boreMat,
          moveBy(0'f32, 0'f32, length * 0.45'f32) * pitch(radians(float32(PI) * 0.5'f32)))

proc addTwinExhaust*(art: var Sculpture, site: Mount, name: string,
                     pipeRadius, spacing, length: float32,
                     chromeMat, boreMat: Finish) =
  ## Emit center-exit twin polished stainless exhaust tips projecting along `-Z`.
  let exM = site.child(name, identity[Local, Local]())
  let halfSp = spacing * 0.5'f32
  for idx, sgn in [-1'f32, 1'f32]:
    art.addSingleExhaustTip(exM.child("tip_" & $idx, moveBy(sgn * halfSp, 0'f32, 0'f32)),
                            "unit", pipeRadius, length, chromeMat, boreMat)

# ---------------------------------------------------------------------------
# 6. Modular Ford GT panels. The nose and wings use trimmed parametric
# patches, with the same rest-space stripes as the Catmull-Clark panels.
# ---------------------------------------------------------------------------

proc bodySkin*(nu, nv: int, surface: Surface, reverse = false): Mesh =
  ## Preserve authored coordinates under a moving mount. Set reverse when
  ## mirroring a patch so the winding stays outward on both body sides.
  result = patch(nu,nv,proc(u,v:float32):Point[Local] =
    surface(if reverse: 1-u else: u,v))
  for p in result.vertices: result.varying.add p.rawVec3

func brow(x:float32):float32 = 0.394 - 0.025*x*x
func noseZ(x,y:float32):float32 =
  let d = (y-0.325'f32)/0.185'f32
  gtNoseFrontZ(abs(x)) - 0.046*d*d

func bonnetY(z,x:float32):float32 =
  if z<=2.04: return gtHoodY(z,x)
  let t=clamp((z-2.04'f32)/(noseZ(x,brow(x))-2.04'f32),0'f32,1'f32)
  lerp(gtHoodY(2.04,x),brow(x),t) - 0.013*t*(1-t)

proc emitFordGtNose*(art: var Sculpture, site: Mount,
                     redPaint = leMansRedPaint(),
                     darkTrim = carbonTrimFinish()) =
  let nose = site.child("ford_gt_nose", identity[Local,Local]())
  let black = autoSootFinish()
  let chrome = exhaustChromeFinish()
  let smoke = enamel(vec3(0.009,0.012,0.018),0.43,0.27,coat=0.63)
  # The hood butt joint, rolled leading edge and splitter share one plan curve.
  art.put(nose,"front_nose",bodySkin(60,16,proc(u,v:float32):Point[Local] =
    let x=0.47'f32*(2*u-1)
    let z=lerp(2.036'f32,noseZ(x,brow(x)),v)
    localPoint(x,bonnetY(z,abs(x)),z),true),redPaint)
  for upper in [true,false]:
    let upper=upper # Closures below need their own copy.
    art.put(nose,if upper:"brow" else:"valance",bodySkin(96,8,proc(u,v:float32):Point[Local] =
      let x=0.93'f32*(2*u-1)
      let y=if upper:lerp(0.344'f32,brow(x),v) else:lerp(0.139'f32,0.178'f32,v)
      let roll=if upper:0.007'f32*v*v*v else:0.031'f32*pow(1-v,3)
      localPoint(x,y,noseZ(x,y)-roll+0.0065*v*ord(upper).float32)), redPaint)
  art.put(nose,"front_splitter",bodySkin(96,10,proc(u,v:float32):Point[Local]=
    let x=0.932'f32*(2*u-1)
    let z=gtNoseFrontZ(abs(x))
    let a=v*PI.float32
    localPoint(x,0.132-0.011*cos(a),z-0.042+0.018*sin(a)-(0.28-0.184*smoothstep(0.60,0.91,abs(x)))*pow(abs(cos(a)),8)),true),darkTrim)
  # Build openings from shared boundaries. The red webs never cross the fog wells.
  for s in [-1'f32,1]:
    let s=s # closures need their own copy
    let face=nose.child(if s>0:"right" else:"left",moveBy(0,0,0))
    proc edge(i:int,v:float32):float32 =
      let corner=0.013'f32*pow(abs(2*v-1),8)
      case i
      of 0: 0'f32
      of 1: 0.411'f32+0.041*v-corner
      of 2: 0.498'f32+0.015*v+corner
      of 3: 0.733'f32+0.044*v-corner
      else: 0.93'f32
    proc fascia(i:int,u,v,depth:float32):Point[Local] =
      let x=lerp(edge(i,v),edge(i+1,v),u)
      let y=0.178'f32+0.166*v
      localPoint(s*x,y,noseZ(x,y)-depth)
    for i in 0..3:
      let hole=i mod 2==0
      let recess=if i==0:0.15'f32 elif i==2:0.033'f32 else:0'f32
      art.put(face,"fascia_" & $i,bodySkin(22,16,proc(u,v:float32):Point[Local] =
        fascia(i,u,v,recess),s<0),if hole: black else:redPaint)
      if hole:
        for side in 0..3:
          if i==0 and side==0:continue
          art.put(face,"return_" & $i & "_" & $side,bodySkin(22,4,proc(t,d:float32):Point[Local]=
            let u=if side<2:side.float32 else:t
            let v=if side<2:t else:(side-2).float32
            fascia(i,u,v,d*recess)),if i==0 and side==1:redPaint else:smoke)
    let fog=face.child("fog",moveBy(0.631*s,0.261,noseZ(0.631,0.261)-0.023)*yaw(radians(s*0.615)))
    let axis=pitch(radians(PI.float32/2))
    art.put(fog,"cup",cylinderMesh(0.069,0.023,sides=36),darkTrim,axis)
    for i,r in [0.057'f32,0.047,0.034]:
      art.put(fog,"bezel" & $i,torus(r,0.0035, sides=36,slices=8),
        if i==1:smoke else:chrome,moveBy(0,0,0.015)*axis)
    art.put(fog,"projector",ball(0.033,24,14),headlightReflectorFinish(),
      moveBy(0,0,0.014)*stretch(1,1,0.32))
    art.put(fog,"glass",ball(0.056,32,16),autoHeadlightLensFinish(),
      moveBy(0,0,0.016)*stretch(1,1,0.23))
    let mark=face.child("indicator",moveBy(s*0.883,0.325,gtNoseFrontZ(0.883))*yaw(radians(s*1.02)))
    art.put(mark,"seal",blockMesh(vec3(0.111,0.033,0.010),metres(0.004),2),black)
    art.put(mark,"amber",blockMesh(vec3(0.103,0.025,0.009),metres(0.004),2),amberMarkerFinish(),moveBy(0,0,0.006))
  art.put(nose,"front_grille_mesh",toSculptAutoMesh(buildHoneycombGrilleMesh(
    width=0.89,height=0.17,depth=0.013,cols=36,rows=7)),darkTrim,moveBy(0,0.26,2.225))
  let badge=nose.child("ford_badge",moveBy(0,bonnetY(2.185,0)+0.002,2.185)*pitch(radians(0.271)))
  art.put(badge,"rim",torus(0.029,0.0028,sides=40,slices=8),chrome,stretch(1.66,1,0.72))
  art.put(badge,"oval",cylinderMesh(0.029,0.004,sides=40),fordBlueEmblemFinish(),stretch(1.65,1,0.71))

proc emitFordGtHood*(art: var Sculpture, site: Mount,
                     redPaint = leMansRedPaint(),
                     darkTrim = carbonTrimFinish()) =
  ## Class-A Catmull-Clark front-hinged 2005 Ford GT hood with:
  ## - Smooth gently-crowned center skin matching the exact lower hood line between pontoons
  ## - Authentic SINGLE deep sunken central rectangular radiator extractor vent trough
  ##   (cut topologically right through the twin white Le Mans stripes with razor-sharp
  ##   crimson center pinstripe, matching Photos #1 & #4 — zero protruding boxes!)
  ## - Recessed dark extractor louver grille tucked strictly INSIDE the sunken trough!
  let hood = site.child("ford_gt_hood", identity[Local, Local]())
  let sootMat = autoSootFinish()

  const zs = [0.88'f32, 1.06'f32, 1.24'f32, 1.44'f32, 1.62'f32, 1.84'f32, 2.04'f32]
  const uFrac = [1.0'f32, 0.72'f32, 0.42'f32, 0.22'f32, 0.0'f32]
  var halfRows = newSeq[seq[Vec3]](zs.len)
  for r, z in zs:
    halfRows[r] = newSeq[Vec3](uFrac.len)
    let t = (z - 0.88'f32) / (2.04'f32 - 0.88'f32)
    let edgeX = 0.555'f32 - 0.085'f32 * t * t
    for c, uf in uFrac:
      let x = edgeX * uf
      let y = gtHoodY(z, x)
      halfRows[r][c] = vec3(x, y, z)

  var hoodHalf = buildPatchGrid(halfRows, creaseBorder = false, fillRestVarying = true)
  var hoodCage = mirrorCageXRest(hoodHalf, weldEps = 1e-3'f32)

  var ventFaces: seq[int]
  for fi, f in hoodCage.faces:
    var cx, cz = 0'f32
    for vi in f:
      cx += hoodCage.vertices[vi][0]
      cz += hoodCage.vertices[vi][2]
    let inv = 1'f32 / float32(f.len)
    cx *= inv; cz *= inv
    if abs(cx) < 0.22'f32 and cz > 1.25'f32 and cz < 1.61'f32:
      ventFaces.add fi

  let floorFaces = hoodCage.insetQuadRegion(
    ventFaces, insetRatio = 0.14'f32,
    recessVec = vec3(0'f32, -0.062'f32, -0.006'f32),
    rimSharpness = 2.6'f32, floorSharpness = 2.2'f32)

  var rampedVerts = newSeq[bool](hoodCage.vertices.len)
  for ffi in floorFaces:
    for vi in hoodCage.faces[ffi]:
      if not rampedVerts[vi]:
        rampedVerts[vi] = true
        let z = hoodCage.vertices[vi][2]
        let rampT = clamp((z - 1.24'f32) / (1.62'f32 - 1.24'f32), 0'f32, 1'f32)
        hoodCage.vertices[vi][1] += 0.032'f32 * (1'f32 - rampT) - 0.018'f32 * rampT
        hoodCage.varying[vi] = hoodCage.vertices[vi]

  let solidHood = extrudeShell(hoodCage, thickness = 0.014'f32, rimSharpness = 3.0'f32)
  art.put(hood, "hood_panel", subdivToSculptMesh(solidHood, levels = 2), redPaint)

  # Recessed dark radiator extractor louver slats tucked STRICTLY INSIDE the deep forward trough wall!
  let ductSite = hood.child("central_vent", moveBy(0'f32, 0.582'f32, 1.568'f32) * pitch(radians(0.24'f32)))
  art.put(ductSite, "cavity_back",
          blockMesh(vec3(0.35'f32, 0.044'f32, 0.022'f32), metres(0.004'f32), 1),
          sootMat, moveBy(0'f32, 0'f32, 0.008'f32))
  let slat = blockMesh(vec3(0.34'f32, 0.006'f32, 0.018'f32), metres(0.002'f32), 1)
  for vIdx in 0 .. 3:
    art.put(ductSite, "vane_" & $vIdx, slat, darkTrim,
            moveBy(0'f32, -0.014'f32 + float32(vIdx) * 0.010'f32, -0.002'f32) * pitch(radians(-0.40'f32)))

  # Subtle recessed dark hood-to-fender shutline channels
  for sIdx, sgn in [-1'f32, 1'f32]:
    let seamPath: Curve = proc(t: float32): Point[Local] =
      let z = 0.90'f32 + t * 1.12'f32
      let x = sgn * (0.556'f32 - 0.085'f32 * t * t)
      let y = gtHoodY(z, abs(x)) - 0.004'f32
      localPoint(x, y, z)
    art.put(hood, "hood_seam_" & $sIdx, sweep(seamPath, 0.0030'f32, steps = 16, sides = 6), sootMat)

func fordGtFenderPoint*(s,u,t:float32):Vec3 =
  ## Rest position on the painted crown, measured from hood seam to arch.
  let h=clamp((t*1.438'f32-0.062)/1.16,0'f32,1'f32)
  let x=lerp(0.549'f32-0.085*h*h,0.93'f32,u)
  let z=lerp(0.817'f32,noseZ(x,brow(x)),t)
  let crest=0.742'f32+0.053*exp(-pow((z-1.31)/0.389,2))
  let drop=clamp((z-1.37'f32)/(noseZ(x,brow(x))-1.37),0'f32,1'f32)
  let shoulder=lerp(crest,brow(x),drop*drop*(1.22-0.22*drop))
  let roll=0.042'f32*pow(u,7)*(1-drop*drop)
  let seam=bonnetY(z,x)
  vec3(s*x,lerp(seam,shoulder,smoothstep(0,0.55,u))-roll,z)

proc emitFordGtFrontFender*(art: var Sculpture, site: Mount, sideSign: float32,
                            redPaint = leMansRedPaint(),
                            darkTrim = carbonTrimFinish(),
                            glassMat = autoGlassFinish()) =
  let s=if sideSign>0:1'f32 else: -1'f32
  let tag=if s>0:"R" else:"L"
  let wing=site.child("ford_gt_front_fender_" & tag,moveBy(0,0,0))
  let black=autoSootFinish()
  # Map from hood seam to outer shoulder. Both the bezel and the glass use
  # the painted surface's exact boundary even as the plan narrows forward.
  func crown(u,t:float32):Vec3 = fordGtFenderPoint(s,u,t)
  func lensBound(v:float32,outer:bool):float32 =
    let radius=sqrt(max(0'f32,1-pow(abs(2*v-1),4)))
    let w=(0.219'f32+0.138*radius)*(1-0.29*v)
    0.525'f32-0.152*v+(if outer:w else: -w)
  func lensPt(u,v,d:float32):Point[Local] =
    let p=crown(lerp(lensBound(v,false),lensBound(v,true),u),0.702+0.245*v)
    localPoint(p[0],p[1]-d,p[2]-0.32*d)
  for j in 0..3:
    art.put(wing,"fender_skin_" & $j,bodySkin(32,40,proc(u,v:float32):Point[Local]=
      let p=case j
        of 0:crown(u,0.702*v)
        of 1:crown(u,0.947+0.053*v)
        of 2:crown(lerp(0'f32,lensBound(v,false),u),0.702+0.245*v)
        else:crown(lerp(lensBound(v,true),1'f32,u),0.702+0.245*v)
      localPoint(p[0],p[1],p[2]),s>0),redPaint)
  let pod=wing.child("headlight",moveBy(0,0,0))
  let chrome=exhaustChromeFinish()
  art.put(pod,"housing",bodySkin(22,40,proc(u,v:float32):Point[Local]=
    lensPt(u,v,0.078),s>0),black)
  for j in 0..3:
    proc edge(t,d:float32):Point[Local]=
      if j<2:lensPt(j.float32,t,d) else:lensPt(t,(j-2).float32,d)
    art.put(pod,"return_" & $j,bodySkin(40,2,proc(t,d:float32):Point[Local]=
      edge(t,0.079*d)),darkTrim)
    art.put(pod,"gasket_" & $j,sweep(proc(t:float32):Point[Local]=
      edge(t,0.001),0.005,steps=40,sides=8),black)
  for i in 0..2:
    let u=[0.282'f32,0.70,0.53][i]
    let v=[0.33'f32,0.28,0.736][i]
    let r=[0.038'f32,0.040,0.026][i]
    let pt=lensPt(u,v,0.030).rawVec3
    let lamp=pod.child("projector_" & $i,moveBy(pt[0],pt[1],pt[2])*
      yaw(radians(s*0.24))*pitch(radians(-0.53)))
    let axis=pitch(radians(PI.float32/2))
    art.put(lamp,"barrel",cylinderMesh(r*1.08,0.046,sides=32),darkTrim,moveBy(0,0,-0.022)*axis)
    art.put(lamp,"reflector",ball(r,24,12),headlightReflectorFinish(),stretch(1,1,0.148))
    art.put(lamp,"ring",torus(r,0.003,sides=32,slices=8),chrome,axis)
    art.put(lamp,"iris",torus(r*0.69,0.003,sides=32,slices=8),black,moveBy(0,0,0.006)*axis)
    art.put(lamp,"bulb",ball(r*0.57,24,12),if i==2:amberMarkerFinish() elif i==1:headlightGlowFinish() else:chrome,
      moveBy(0,0,0.006)*stretch(1,1,0.47))
  art.put(pod,"crossbar",sweep(proc(u:float32):Point[Local]=lensPt(u,0.535,0.014),
    0.005,steps=20,sides=8),darkTrim)
  art.put(pod,"lens",bodySkin(32,40,proc(u,v:float32):Point[Local]=
    lensPt(u,v,-0.006*16*u*(1-u)*v*(1-v)),s>0),autoHeadlightLensFinish())
  # Roll the arch right down to the sill. Radial sampling keeps both vertical tangents.
  func arch(t:float32):Vec3 =
    let a=PI.float32*clamp((t-0.18'f32)/0.65,0'f32,1'f32)
    let z=if t<0.18:lerp(0.817'f32,0.999,t/0.18)
          elif t>0.83:lerp(1.721'f32,noseZ(0.93,brow(0.93)),(t-0.83)/0.17)
          else:1.36'f32-0.361*cos(a)
    let y=if t<0.18:0.139'f32+0.195*pow(t/0.18,8)
          elif t>0.83:0.139'f32+0.195*pow((1-t)/0.17,8)
          else:0.334'f32+0.361*sin(a)
    vec3(0.946,y,z)
  func flank(t,v:float32):Point[Local]=
    let p=arch(t)
    let w=(p[2]-0.817)/(noseZ(0.93,brow(0.93))-0.817)
    let q=crown(1,w)
    let jamb=1-smoothstep(0.817,1.02,p[2])
    let tip=smoothstep(1.72,noseZ(0.93,brow(0.93)),p[2])
    let x=lerp(p[0],0.93'f32,v)+0.013*sin(PI.float32*v)-jamb*(0.042-0.019*v)-0.016*tip*(1-v)
    let y=lerp(p[1],q[1],v)
    localPoint(s*x,y,p[2]+tip*(noseZ(0.93,y)-noseZ(0.93,brow(0.93))))
  art.put(wing,"arch",bodySkin(100,12,flank,s>0),redPaint)
  art.put(wing,"arch_return",bodySkin(100,2,proc(t,v:float32):Point[Local]=
    let p=flank(t,0).rawVec3
    localPoint(p[0]-s*v*0.045,p[1],p[2])),darkTrim)
  art.put(wing,"jamb",bodySkin(12,6,proc(u,v:float32):Point[Local]=
    let p=flank(0,v).rawVec3
    localPoint(p[0]-s*u*0.115,p[1],p[2]-u*0.025)),black)
  art.put(wing,"side_trim",blockMesh(vec3(0.011,0.116,0.021),metres(0.005),2),
    chrome,moveBy(s*0.925,0.586,0.865))

proc emitFordGtCockpit*(art: var Sculpture, site: Mount,
                        darkTrim = carbonTrimFinish()) =
  ## Real sculpted 2005-2006 Ford GT interior cockpit visible through the crystal-clear
  ## tinted windshield and side windows.
  let ck = site.child("ford_gt_cockpit", identity[Local, Local]())
  let leather = autoLeatherFinish()
  let brassMat = autoBrassFinish()
  let chromeMat = exhaustChromeFinish()
  let sootMat = autoSootFinish()

  art.put(ck, "floor_tub", blockMesh(vec3(1.24'f32, 0.08'f32, 1.32'f32), metres(0.01'f32), 1),
          sootMat, moveBy(0'f32, 0.22'f32, 0.12'f32))
  art.put(ck, "rear_bulkhead", blockMesh(vec3(1.24'f32, 0.58'f32, 0.06'f32), metres(0.01'f32), 1),
          darkTrim, moveBy(0'f32, 0.52'f32, -0.52'f32))

  art.put(ck, "center_tunnel", blockMesh(vec3(0.24'f32, 0.28'f32, 1.24'f32), metres(0.024'f32), 2),
          darkTrim, moveBy(0'f32, 0.40'f32, 0.12'f32))
  art.put(ck, "console_trim", blockMesh(vec3(0.18'f32, 0.025'f32, 0.92'f32), metres(0.006'f32), 1),
          chromeMat, moveBy(0'f32, 0.545'f32, 0.14'f32))
  art.put(ck, "shift_stalk", cylinderMesh(0.009'f32, 0.11'f32, sides = 12), chromeMat,
          moveBy(0'f32, 0.60'f32, 0.26'f32) * pitch(radians(-0.15'f32)))
  art.put(ck, "shift_knob", ball(0.026'f32, 18, 12), chromeMat, moveBy(0'f32, 0.66'f32, 0.25'f32))

  let dashStations = [
    BodySection(z: 0.44'f32, yBottom: 0.52'f32, yTop: 0.71'f32, halfWidth: 0.64'f32,
                crownY: 0.032'f32, tumblehome: 0.12'f32, lowerPinch: 0.10'f32, cornerRound: 0.65'f32),
    BodySection(z: 0.72'f32, yBottom: 0.52'f32, yTop: 0.73'f32, halfWidth: 0.66'f32,
                crownY: 0.028'f32, tumblehome: 0.14'f32, lowerPinch: 0.10'f32, cornerRound: 0.68'f32),
    BodySection(z: 0.88'f32, yBottom: 0.54'f32, yTop: 0.70'f32, halfWidth: 0.62'f32,
                crownY: 0.022'f32, tumblehome: 0.16'f32, lowerPinch: 0.10'f32, cornerRound: 0.70'f32),
  ]
  art.put(ck, "dash_cowl", toSculptAutoMesh(buildCurvedShell(dashStations, sideSegs = 8, topSegs = 8)), leather)
  let gaugeRing = torus(0.032'f32, 0.0045'f32, sides = 20, slices = 8)
  for gIdx in 0 .. 4:
    let gx = -0.32'f32 + float32(gIdx) * 0.11'f32
    art.put(ck, "gauge_" & $gIdx, gaugeRing, chromeMat,
            moveBy(gx, 0.67'f32, 0.45'f32) * pitch(radians(float32(PI) * 0.5'f32 - 0.18'f32)))

  let swSite = ck.child("steering_wheel", moveBy(-0.34'f32, 0.68'f32, 0.30'f32) * pitch(radians(-0.32'f32)))
  art.put(swSite, "rim", torus(0.155'f32, 0.017'f32, sides = 32, slices = 10), leather,
          pitch(radians(float32(PI) * 0.5'f32)))
  art.put(swSite, "hub", cylinderMesh(0.048'f32, 0.040'f32, sides = 20), darkTrim,
          pitch(radians(float32(PI) * 0.5'f32)))
  for spIdx, ang in [0.0'f32, float32(PI), -float32(PI) * 0.5'f32]:
    art.put(swSite, "spoke_" & $spIdx, blockMesh(vec3(0.13'f32, 0.022'f32, 0.014'f32), metres(0.004'f32), 1),
            chromeMat, roll(radians(ang)) * moveBy(0.07'f32, 0'f32, 0'f32))

  let grommetM = torus(0.0105'f32, 0.0028'f32, sides = 14, slices = 6)
  for sIdx, sgn in [-1'f32, 1'f32]:
    let seatM = ck.child("seat_" & $sIdx, moveBy(sgn * 0.34'f32, 0.27'f32, -0.14'f32))
    art.put(seatM, "cushion", blockMesh(vec3(0.42'f32, 0.11'f32, 0.46'f32), metres(0.032'f32), 2),
            leather, moveBy(0'f32, 0.06'f32, 0.10'f32) * pitch(radians(-0.12'f32)))
    for bIdx, bs in [-1'f32, 1'f32]:
      art.put(seatM, "bolster_" & $bIdx, blockMesh(vec3(0.08'f32, 0.16'f32, 0.44'f32), metres(0.024'f32), 2),
              leather, moveBy(bs * 0.19'f32, 0.12'f32, 0.08'f32))
    let backM = seatM.child("backrest", moveBy(0'f32, 0.36'f32, -0.18'f32) * pitch(radians(-0.34'f32)))
    art.put(backM, "shell", blockMesh(vec3(0.42'f32, 0.56'f32, 0.10'f32), metres(0.032'f32), 2), leather)
    art.put(backM, "headrest", blockMesh(vec3(0.24'f32, 0.19'f32, 0.095'f32), metres(0.032'f32), 2),
            leather, moveBy(0'f32, 0.34'f32, 0.01'f32))
    for r in 0 .. 4:
      for c in -1 .. 1:
        art.put(backM, "grom_" & $r & "_" & $(c + 1), grommetM, brassMat,
                moveBy(float32(c) * 0.065'f32, -0.14'f32 + float32(r) * 0.075'f32, 0.052'f32) *
                pitch(radians(float32(PI) * 0.5'f32)))

proc emitFordGtGreenhouse*(art: var Sculpture, site: Mount,
                           redPaint = leMansRedPaint(),
                           darkTrim = carbonTrimFinish(),
                           glassMat = autoGlassFinish()) =
  ## Ultra-low `1.12 m` Class-A Catmull-Clark teardrop Ford GT cabin:
  ## - Steeply raked wraparound curved crystal-clear windshield & airtight roof header join
  ## - Smooth curved painted GT40 roof panel with razor-sharp twin white Le Mans stripes
  ## - Slim painted A-pillars + painted B-pillar sail panels framing the side glass cleanly
  ## - Black rubber windshield gasket + twin articulated black windshield wipers!
  let gh = site.child("ford_gt_greenhouse", identity[Local, Local]())
  let sootMat = autoSootFinish()
  let rubberMat = tireRubberFinish()

  # Catmull-Clark curved wraparound windshield (bilateral mirror with signed rest varying)
  var wsHalf = newSeq[seq[Vec3]](4)
  for r in 0 .. 3: wsHalf[r] = newSeq[Vec3](5)
  const wsFracs = [1.0'f32, 0.76'f32, 0.50'f32, 0.25'f32, 0.0'f32]
  for r in 0 .. 3:
    let t = float32(r) / 3.0'f32
    let zCenter = lerp(0.26'f32, 0.94'f32, t)
    let yCenter = lerp(1.084'f32, 0.742'f32, t) + 0.018'f32 * sin(t * float32(PI))
    let maxW = lerp(0.565'f32, 0.715'f32, pow(t, 0.85'f32))
    let wrapBack = lerp(0.055'f32, 0.145'f32, t)
    let edgeDrop = lerp(0.032'f32, 0.028'f32, t)
    for c, uf in wsFracs:
      let x = maxW * uf
      let z = zCenter - wrapBack * uf * uf
      let y = yCenter - edgeDrop * uf * uf
      wsHalf[r][c] = vec3(x, y, z)
  let wsCage = mirrorCageXRest(buildPatchGrid(wsHalf, creaseBorder = true, borderSharpness = 2.6'f32))
  art.put(gh, "windshield_glass", subdivToSculptMesh(wsCage, levels = 2), glassMat)

  # Smooth Class-A Catmull-Clark curved GT40 roof panel (`y_peak = 1.114 m`) sealed flush onto header!
  var roofHalf = newSeq[seq[Vec3]](5)
  const roofZs = [-0.62'f32, -0.34'f32, -0.06'f32, 0.14'f32, 0.28'f32]
  const roofXs = [1.0'f32, 0.75'f32, 0.50'f32, 0.25'f32, 0.0'f32]
  for r, z in roofZs:
    roofHalf[r] = newSeq[Vec3](5)
    let t = (z + 0.62'f32) / (0.28'f32 + 0.62'f32)
    let hw = lerp(0.605'f32, 0.572'f32, t) + 0.024'f32 * sin(t * float32(PI))
    let yCenter = 1.078'f32 + 0.032'f32 * sin(t * float32(PI))
    for c, uf in roofXs:
      let x = hw * uf
      let zCurve = z - 0.052'f32 * uf * uf * t
      let y = yCenter - 0.036'f32 * uf * uf
      roofHalf[r][c] = vec3(x, y, zCurve)
  let roofCage = extrudeShell(mirrorCageXRest(buildPatchGrid(roofHalf, fillRestVarying = true)),
                              thickness = 0.018'f32, rimSharpness = 2.8'f32)
  art.put(gh, "roof_panel", subdivToSculptMesh(roofCage, levels = 2), redPaint)

  # Black rubber windshield perimeter gasket (cowl + header) & slim painted A-pillars + roof cant-rails
  let cowlSeal: Curve = proc(t: float32): Point[Local] =
    let u = t * 2'f32 - 1'f32
    localPoint(u * 0.71'f32, 0.742'f32 - 0.028'f32 * u * u, 0.94'f32 - 0.145'f32 * u * u)
  art.put(gh, "windshield_cowl_gasket", sweep(cowlSeal, 0.013'f32, steps = 24, sides = 8), rubberMat)

  let headerSeal: Curve = proc(t: float32): Point[Local] =
    let u = t * 2'f32 - 1'f32
    localPoint(u * 0.570'f32, 1.080'f32 - 0.034'f32 * u * u, 0.255'f32 - 0.055'f32 * u * u)
  art.put(gh, "windshield_header_gasket", sweep(headerSeal, 0.014'f32, steps = 20, sides = 8), rubberMat)

  for sIdx, sgn in [-1'f32, 1'f32]:
    let aPath: Curve = proc(t: float32): Point[Local] =
      let x = sgn * lerp(0.715'f32, 0.570'f32, t)
      let y = lerp(0.718'f32, 1.050'f32, t) + 0.016'f32 * sin(t * float32(PI))
      let z = lerp(0.805'f32, 0.205'f32, t)
      localPoint(x, y, z)
    art.put(gh, "a_pillar_paint_" & $sIdx, sweep(aPath, 0.020'f32, steps = 16, sides = 8), redPaint)
    let aSeal: Curve = proc(t: float32): Point[Local] =
      let x = sgn * lerp(0.700'f32, 0.556'f32, t)
      let y = lerp(0.716'f32, 1.048'f32, t) + 0.016'f32 * sin(t * float32(PI))
      let z = lerp(0.812'f32, 0.212'f32, t)
      localPoint(x, y, z)
    art.put(gh, "a_pillar_seal_" & $sIdx, sweep(aSeal, 0.012'f32, steps = 16, sides = 8), darkTrim)

    # Airtight painted red roof cant-rail closing the upper window arch cleanly (Photo #3!)
    let cantPath: Curve = proc(t: float32): Point[Local] =
      let z = lerp(-0.56'f32, 0.22'f32, t)
      let x = sgn * (0.598'f32 - 0.025'f32 * t + 0.018'f32 * sin(t * float32(PI)))
      let y = 1.046'f32 + 0.026'f32 * sin(t * float32(PI))
      localPoint(x, y, z)
    art.put(gh, "roof_cant_rail_" & $sIdx, sweep(cantPath, 0.022'f32, steps = 14, sides = 8), redPaint)

    # Sculpted painted red B-pillar sail panel seamlessly flush with the fastback buttress!
    var bRows = newSeq[seq[Vec3]](3)
    const bZs = [-0.82'f32, -0.62'f32, -0.44'f32]
    for r, z in bZs:
      bRows[r] = newSeq[Vec3](3)
      let t = (z + 0.82'f32) / (-0.44'f32 + 0.82'f32) # 0 = flush buttress blend, 1 = rear glass edge
      bRows[r][0] = vec3(lerp(0.755'f32, 0.778'f32, t), lerp(0.840'f32, 0.758'f32, t), z)
      bRows[r][1] = vec3(lerp(0.680'f32, 0.694'f32, t), lerp(0.930'f32, 0.905'f32, t), z)
      bRows[r][2] = vec3(lerp(0.595'f32, 0.598'f32, t), lerp(1.015'f32, 1.046'f32, t), z)
    let sailCage = extrudeShell(mirrorCageSide(buildPatchGrid(bRows, fillRestVarying = true), sgn),
                                thickness = 0.010'f32, rimSharpness = 2.6'f32)
    art.put(gh, "b_pillar_sail_" & $sIdx, subdivToSculptMesh(sailCage, levels = 2), redPaint)

    let bTrim: Curve = proc(t: float32): Point[Local] =
      localPoint(sgn * lerp(0.780'f32, 0.598'f32, t),
                 lerp(0.755'f32, 1.048'f32, t),
                 lerp(-0.44'f32, -0.48'f32, t))
    art.put(gh, "b_pillar_" & $sIdx, sweep(bTrim, 0.014'f32, steps = 12, sides = 8), darkTrim)

  # Twin articulated black windshield wipers hugging the curved windshield base (Photo #4)
  for wIdx, baseX in [-0.46'f32, 0.06'f32]:
    let pivotM = cylinderMesh(0.011'f32, 0.020'f32, sides = 12)
    let pz = 0.94'f32 - 0.145'f32 * pow(baseX / 0.715'f32, 2'f32)
    let py = 0.748'f32 - 0.028'f32 * pow(baseX / 0.715'f32, 2'f32)
    art.put(gh, "wiper_pivot_" & $wIdx, pivotM, sootMat,
            moveBy(baseX, py, pz) * pitch(radians(0.45'f32)))
    let armPath: Curve = proc(t: float32): Point[Local] =
      let x = baseX + t * 0.42'f32
      let u = x / 0.715'f32
      let z = (0.915'f32 - 0.032'f32 * t) - 0.135'f32 * u * u
      let y = (0.764'f32 + 0.022'f32 * t) - 0.026'f32 * u * u
      localPoint(x, y, z)
    art.put(gh, "wiper_arm_" & $wIdx, sweep(armPath, 0.0052'f32, steps = 14, sides = 6), sootMat)
    let bladePath: Curve = proc(t: float32): Point[Local] =
      let x = baseX + 0.12'f32 + t * 0.45'f32
      let u = x / 0.715'f32
      let z = (0.900'f32 - 0.034'f32 * t) - 0.130'f32 * u * u
      let y = (0.774'f32 + 0.024'f32 * t) - 0.026'f32 * u * u
      localPoint(x, y, z)
    art.put(gh, "wiper_blade_" & $wIdx, sweep(bladePath, 0.0040'f32, steps = 14, sides = 6), rubberMat)

proc emitFordGtDoor*(art: var Sculpture, site: Mount, sideSign: float32,
                     redPaint = leMansRedPaint(),
                     darkTrim = carbonTrimFinish(),
                     glassMat = autoGlassFinish(), windowPose = moveBy(0,0,0)) =
  ## Class-A Catmull-Clark sculpted concave C-scoop Ford GT door:
  ## - Smooth hourglass flank curving inward toward the deeply recessed side intake cavity
  ## - Creased front & rear door jamb edges meeting front fender (`z=0.80`) and rear quarter
  ##   (`z=-0.58`) with razor-clean ~3mm shutlines (ZERO gaping slits!)
  ## - Rounded lower rocker sill carrying the crisp pin-bordered white Ford GT side stripe
  ## - Curved flush side window glass + GT40 roof-cutout seam + sculpted teardrop wing mirror!
  let sgn = if sideSign >= 0'f32: 1'f32 else: -1'f32
  let tag = if sgn > 0'f32: "R" else: "L"
  let doorRoot = site.child("ford_gt_door_" & tag, identity[Local, Local]())
  let sootMat = autoSootFinish()
  let chromeMat = exhaustChromeFinish()

  const dzs = [-0.585'f32, -0.35'f32, -0.06'f32, 0.24'f32, 0.54'f32, 0.814'f32]
  var dRows = newSeq[seq[Vec3]](dzs.len)
  for r, z in dzs:
    dRows[r] = newSeq[Vec3](7)
    let t = (z + 0.585'f32) / (0.812'f32 + 0.585'f32)
    let scoopDepth = (1'f32 - t) * (1'f32 - t) * 0.088'f32
    let beltY = lerp(0.768'f32, 0.742'f32, t)
    let sillX = lerp(0.908'f32, 0.905'f32, t)
    let midX = lerp(0.875'f32, 0.896'f32, t) - scoopDepth
    let shldX = lerp(0.892'f32, 0.888'f32, t) - scoopDepth * 0.30'f32
    let beltX = lerp(0.785'f32, 0.785'f32, t)

    dRows[r][0] = vec3(sillX - 0.065'f32, 0.135'f32, z)
    dRows[r][1] = vec3(sillX - 0.012'f32, 0.155'f32, z)
    dRows[r][2] = vec3(sillX,             0.245'f32, z)
    dRows[r][3] = vec3(midX,              0.420'f32, z)
    dRows[r][4] = vec3(midX + 0.012'f32,  0.585'f32, z)
    dRows[r][5] = vec3(shldX,             0.700'f32, z)
    dRows[r][6] = vec3(beltX,             beltY,     z)

  var doorCage = buildPatchGrid(dRows, creaseBorder = false, fillRestVarying = true)
  var sillCrease, shldCrease: seq[int32]
  for r in 0 ..< dzs.len:
    sillCrease.add int32(r * 7 + 2)
    shldCrease.add int32(r * 7 + 5)
  doorCage.creaseLoop(sillCrease, 1.6'f32)
  doorCage.creaseLoop(shldCrease, 1.2'f32)
  let solidDoor = extrudeShell(mirrorCageSide(doorCage, sgn), thickness = 0.015'f32, rimSharpness = 3.0'f32)
  art.put(doorRoot, "skin", subdivToSculptMesh(solidDoor, levels = 2), redPaint)

  # Satin-black carbon lower side splitter blade tucked cleanly beneath the white rocker stripe
  art.put(doorRoot, "side_blade",
          blockMesh(vec3(0.06'f32, 0.022'f32, 1.72'f32), metres(0.005'f32), 1),
          darkTrim, moveBy(sgn * 0.855'f32, 0.130'f32, 0.08'f32))

  # Flush recessed black door handle pocket near upper rear door shoulder
  art.put(doorRoot, "door_handle",
          blockMesh(vec3(0.016'f32, 0.024'f32, 0.105'f32), metres(0.005'f32), 2),
          sootMat, moveBy(sgn * 0.858'f32, 0.675'f32, -0.32'f32))

  # Curved Class-A flush side window glass flowing cleanly from beltline to roof cant-rail
  var winRows = newSeq[seq[Vec3]](4)
  const wZs = [-0.46'f32, -0.14'f32, 0.22'f32, 0.70'f32]
  for r, z in wZs:
    winRows[r] = newSeq[Vec3](3)
    let t = (z + 0.46'f32) / (0.70'f32 + 0.46'f32)
    let yBot = lerp(0.758'f32, 0.735'f32, t)
    let xBot = lerp(0.778'f32, 0.745'f32, t)
    let yTop =
      if z <= 0.22'f32: 1.048'f32 + 0.018'f32 * sin((z + 0.46'f32) / 0.68'f32 * float32(PI))
      else: lerp(1.050'f32, 0.765'f32, (z - 0.22'f32) / 0.48'f32)
    let xTop =
      if z <= 0.22'f32: 0.594'f32
      else: lerp(0.594'f32, 0.705'f32, (z - 0.22'f32) / 0.48'f32)
    let xMid = lerp(xBot, xTop, 0.5'f32) + 0.022'f32
    let yMid = lerp(yBot, yTop, 0.5'f32)
    winRows[r][0] = vec3(xBot, yBot, z)
    winRows[r][1] = vec3(xMid, yMid, z)
    winRows[r][2] = vec3(xTop, yTop, z)
  let winCage = mirrorCageSide(buildPatchGrid(winRows, creaseBorder = true, borderSharpness = 2.4'f32), sgn)
  art.put(doorRoot.child("window",windowPose), "side_glass", subdivToSculptMesh(winCage, levels = 2), glassMat)

  # Iconic GT40 roof-cutout door seam highlight
  let roofSeam: Curve = proc(t: float32): Point[Local] =
    localPoint(sgn * 0.34'f32, 1.092'f32 + 0.016'f32 * sin(t * float32(PI)), -0.52'f32 + t * 0.72'f32)
  art.put(doorRoot, "roof_cutout_seam", sweep(roofSeam, 0.0032'f32, steps = 12, sides = 6), sootMat)

  # Sleek aerodynamic teardrop painted wing mirror on sculpted stalk (Photo #2 & #3!)
  art.put(doorRoot, "mirror_stalk",
          blockMesh(vec3(0.095'f32, 0.020'f32, 0.042'f32), metres(0.005'f32), 2),
          redPaint, moveBy(sgn * 0.815'f32, 0.768'f32, 0.52'f32) * roll(radians(sgn * 0.26'f32)))
  let mirrorCap = deform(ball(0.052'f32, 24, 16), proc(p: Point[Local], u, v: float32): Point[Local] =
    let q = p.rawVec3
    localPoint(q[0] * 1.48'f32, q[1] * 0.68'f32, q[2] * 1.45'f32))
  let mirSite = doorRoot.child("mirror_head",
    moveBy(sgn * 0.905'f32, 0.802'f32, 0.495'f32) * yaw(radians(-sgn * 0.16'f32)))
  art.put(mirSite, "cap", mirrorCap, redPaint)
  art.put(mirSite, "glass", cylinderMesh(0.032'f32, 0.006'f32, sides = 20), chromeMat,
          moveBy(0'f32, 0'f32, -0.068'f32) * pitch(radians(float32(PI) * 0.5'f32)) * stretch(1.65'f32, 1'f32, 0.85'f32))

proc emitFordGtRearQuarter*(art: var Sculpture, site: Mount, sideSign: float32,
                            redPaint = leMansRedPaint(),
                            darkTrim = carbonTrimFinish(),
                            glassMat = autoGlassFinish(),
                            tailPose = moveBy(0,0,0), bumperPose = moveBy(0,0,0)) =
  ## Class-A Catmull-Clark voluptuous curved rear haunch, deeply recessed C-scoop side intake,
  ## and AUTHENTIC Photo #2 concave RED rear tail fascia + slim RED painted rear bumper:
  ## - Sweeping 16-segment rounded rear wheel arch bulging out to `halfWidth = 0.975 m`
  ## - Seamless lower rocker & upper shoulder join to door (`z = -0.57`) framing the deeply
  ##   recessed dark crescent C-scoop side air intake with internal vertical vanes
  ## - Smooth rear corner fairing into concave RED painted outer rear tail panel
  ## - Recessed black perforated engine mesh ONLY in the central bay between the taillights
  ##   (with gleaming silver transaxle subtly visible BEHIND the mesh, matching Photo #2!)
  ## - Fiery ruby-red & warm golden-amber circular ring taillights + slim RED painted rear bumper!
  discard glassMat
  let spec = fordGtSpec()
  let sgn = if sideSign >= 0'f32: 1'f32 else: -1'f32
  let tag = if sgn > 0'f32: "R" else: "L"
  let rq = site.child("ford_gt_rear_quarter_" & tag, identity[Local, Local]())
  let sootMat = autoSootFinish()
  let tailGlow = taillightGlowFinish()
  let amberMat = amberMarkerFinish()
  let chromeMat = exhaustChromeFinish()

  art.put(rq, "wheel_well", cylinderMesh(0.308'f32, 0.032'f32, sides = 48), sootMat,
          moveBy(sgn * 0.625'f32, spec.rearTireRadius, spec.rearAxleZ) *
          roll(radians(float32(PI) * 0.5'f32)))

  const nArc = 16
  let cz = spec.rearAxleZ         # -1.35
  let cy = spec.rearTireRadius    # 0.366
  let rArch = spec.rearTireRadius + 0.036'f32 # 0.402
  let archRimX = 0.968'f32

  var rRows = newSeq[seq[Vec3]](nArc + 1)
  for r in 0 .. nArc:
    rRows[r] = newSeq[Vec3](6)
    let u = float32(r) / float32(nArc)
    let th = -0.24'f32 + u * (float32(PI) + 0.48'f32)
    let dirZ = -cos(th)
    let dirY = sin(th)
    let az = cz + dirZ * rArch
    let ay = max(0.155'f32, cy + dirY * rArch)

    let topW = pow(max(0'f32, sin(u * float32(PI))), 0.70'f32)
    let c2R = rArch + 0.062'f32
    let c2z = cz + dirZ * c2R
    let c2y = max(0.155'f32, cy + dirY * c2R)
    let c2x = archRimX + 0.015'f32 * topW

    # Seamless rear corner (`z = -2.19`) curving smoothly into rear fascia (`z = -2.19`)
    # and seamless front C-scoop leading edge (`z = -0.57`) meeting door with ZERO vertical slit!
    let outZ =
      if u < 0.28'f32:
        lerp(-2.190'f32, -2.195'f32, u / 0.28'f32)
      elif u <= 0.72'f32:
        let s = (u - 0.28'f32) / 0.44'f32
        lerp(-2.195'f32, -0.565'f32, s)
      else:
        let s = (u - 0.72'f32) / 0.28'f32
        lerp(-0.565'f32, -0.570'f32, s)
    let outY =
      if u < 0.28'f32:
        lerp(0.32'f32, 0.835'f32, u / 0.28'f32)
      elif u <= 0.72'f32:
        let s = (u - 0.28'f32) / 0.44'f32
        0.842'f32 + 0.050'f32 * sin(s * float32(PI)) - 0.062'f32 * s * s
      else:
        let s = (u - 0.72'f32) / 0.28'f32
        lerp(0.778'f32, 0.145'f32, s)
    let outX =
      if u < 0.28'f32:
        lerp(0.892'f32, 0.902'f32, u / 0.28'f32)
      elif u <= 0.72'f32:
        let s = (u - 0.28'f32) / 0.44'f32
        0.902'f32 + 0.070'f32 * sin(s * float32(PI))
      else:
        let s = (u - 0.72'f32) / 0.28'f32
        let scoopFlare = 0.022'f32 * sin(s * float32(PI))
        lerp(0.898'f32, 0.908'f32, s) + scoopFlare

    let x4 = lerp(outX - 0.04'f32, 0.835'f32, topW)
    let y4 = lerp(outY, outY + 0.028'f32, topW)
    let z4 = outZ

    let x5 = lerp(outX - 0.08'f32, 0.705'f32, topW)
    let y5 = lerp(outY, outY + 0.012'f32, topW)
    let z5 = outZ

    rRows[r][0] = vec3(archRimX - 0.048'f32, ay, az)
    rRows[r][1] = vec3(archRimX, ay, az)
    rRows[r][2] = vec3(c2x, c2y, c2z)
    rRows[r][3] = vec3(outX, outY, outZ)
    rRows[r][4] = vec3(x4, y4, z4)
    rRows[r][5] = vec3(x5, y5, z5)

  var rqCage = buildPatchGrid(rRows, creaseBorder = false, fillRestVarying = true)
  var rqRim, rqInner, frontLip: seq[int32]
  for r in 0 .. nArc:
    rqInner.add int32(r * 6 + 0)
    rqRim.add int32(r * 6 + 1)
    if r >= 11:
      frontLip.add int32(r * 6 + 3)
  rqCage.creaseLoop(rqInner, 2.6'f32)
  rqCage.creaseLoop(rqRim, 2.4'f32)
  rqCage.creaseLoop(frontLip, 2.4'f32)
  rqCage.creaseLoop([int32(0), int32(1), int32(2), int32(3)], 2.6'f32)
  rqCage.creaseLoop([int32(nArc * 6 + 0), int32(nArc * 6 + 1), int32(nArc * 6 + 2), int32(nArc * 6 + 3)], 2.8'f32)
  art.put(rq, "rear_fender", subdivToSculptMesh(mirrorCageSide(rqCage, sgn), levels = 2), redPaint)

  # Deeply recessed crescent C-scoop side air intake cavity tucked cleanly INSIDE rear haunch!
  let scoopCav = blockMesh(vec3(0.14'f32, 0.275'f32, 0.24'f32), metres(0.018'f32), 2)
  art.put(rq, "lower_scoop_cavity", scoopCav, sootMat,
          moveBy(sgn * 0.805'f32, 0.495'f32, -0.66'f32) * yaw(radians(sgn * 0.16'f32)))
  let vaneM = blockMesh(vec3(0.065'f32, 0.245'f32, 0.012'f32), metres(0.003'f32), 1)
  for vIdx, vz in [-0.605'f32, -0.645'f32]:
    art.put(rq, "lower_scoop_vane_" & $vIdx, vaneM, darkTrim,
            moveBy(sgn * 0.855'f32, 0.495'f32, vz) * yaw(radians(sgn * 0.14'f32)))

  art.put(rq,"induction_lip",bodySkin(20,12,proc(u,v:float32):Point[Local]=
    let z= -0.573'f32-0.298*u
    let y=0.49'f32+(v-0.5)*(0.32-0.068*u)
    let x=0.897'f32+(0.032+0.043*sin(PI.float32*u))*sin(PI.float32*v)
    localPoint(sgn*x,y,z),sgn<0),redPaint)
  art.put(rq,"induction_throat",bodySkin(8,20,proc(u,v:float32):Point[Local]=
    localPoint(sgn*(0.875+0.057*u*sin(PI.float32*v)),0.337+0.304*v,-0.46-0.111*u)),sootMat)
  let redPaintSolid=enamel(redPaint.base,0.24,0.15,coat=1)
  # Recessed tail with a rolled lip, two lamps in scalloped wells, and a
  # separate bumper blade. Each half travels with its own hip carrier.
  let tail=rq.child("tail",tailPose)
  func tailPt(x,y:float32):Point[Local]=
    let t=clamp((y-0.418'f32)/0.361,0'f32,1'f32)
    let d=0.050*sin(t*PI.float32)
    let z= -2.272'f32+0.085*pow(x/0.911,4)+d-0.042*(y-0.58)
    localPoint(sgn*x,y,z)
  art.put(tail,"rear_fascia_half",bodySkin(36,22,proc(u,v:float32):Point[Local]=
    let x=lerp(0.391'f32+0.065*v,0.884'f32+0.015*v,u)
    tailPt(x,0.401+0.394*v),sgn>0),redPaint)
  art.put(tail,"spoiler",bodySkin(40,12,proc(u,v:float32):Point[Local]=
    let x=u*(0.899'f32-0.006*v)
    let p=tailPt(x,0.795).rawVec3
    let y=lerp(p[1],0.870'f32-0.035*u*u,sin(PI.float32*0.5*v))
    localPoint(sgn*x,y,p[2]+0.177*pow(v,4)),sgn>0),redPaint)
  art.put(tail,"lamp_reveal",bodySkin(28,22,proc(u,v:float32):Point[Local]=
    let x=0.485'f32+0.344*u+0.035*v-0.024*v*v
    let y=0.472'f32+0.277*v
    let q=tailPt(x,y).rawVec3
    localPoint(q[0],y,q[2]-0.002),sgn>0),enamel(vec3(0.104,0.002,0.002),0.21,0.19,coat=1))
  let ring=tail.child("taillight",moveBy(sgn*0.659,0.608,-2.214)*yaw(radians(-sgn*0.105)))
  let axis=pitch(radians(PI.float32/2))
  let ruby=enamel(vec3(0.19,0.001,0.001),0.29,0.12,coat=1,glow=vec3(0.62,0.004,0.001))
  let led=enamel(vec3(0.66,0.045,0.001),0.19,0.13,glow=vec3(12,0.79,0.015))
  art.put(ring,"socket",cylinderMesh(0.136,0.086,sides=56),darkTrim,moveBy(0,0,0.033)*axis)
  art.put(ring,"reflector",cylinderMesh(0.123,0.014,sides=56),ruby,moveBy(0,0,-0.012)*axis)
  for j,r in [0.113'f32,0.091,0.068,0.041]:
    art.put(ring,"fresnel" & $j,torus(r,if j==1:0.014 else:0.005,sides=56,slices=8),
      if j in [1,2]:led else:ruby,moveBy(0,0,-0.023)*axis)
  for j in 0..<18:
    let a=j.float32*PI.float32/9
    art.put(ring,"diode" & $j,ball(0.008,8,6),tailGlow,moveBy(0.09*cos(a),0.09*sin(a),-0.036))
  art.put(ring,"lens",ball(0.119,48,16),autoHeadlightLensFinish(),moveBy(0,0,-0.018)*stretch(1,1,0.222))
  # Through grille. The casting, fittings and dark pockets sit behind the mesh.
  art.put(tail,"radiator",blockMesh(vec3(0.43,0.366,0.051),metres(0.009),2),
    sootMat,moveBy(sgn*0.216,0.61,-2.087))
  let casting=enamel(vec3(0.44,0.41,0.37),0.66,0.31,glow=vec3(0.081,0.063,0.048))
  art.put(tail,"transaxle",blockMesh(vec3(0.214,0.137,0.089),metres(0.024),3),
    casting,moveBy(sgn*0.105,0.595,-2.162))
  for j in 0..4:
    art.put(tail,"cooling_rib" & $j,blockMesh(vec3(0.152,0.007,0.024),metres(0.002),1),
      enamel(vec3(0.37,0.34,0.29),0.70,0.32,glow=vec3(0.12,0.085,0.052)),moveBy(sgn*0.087,0.545+0.024*j.float32,-2.202))
  let mesh=toSculptAutoMesh(buildHoneycombGrilleMesh(width=0.433,height=0.319,
    depth=0.012,cols=21,rows=13))
  art.put(tail,"rear_grille_mesh",mesh,darkTrim,moveBy(sgn*0.216,0.612,-2.215))
  for j,x in [0.279'f32,0.437]:
    art.put(tail,"pier" & $j,blockMesh(vec3(0.038,0.347,0.048),metres(0.013),2),
      redPaintSolid,moveBy(sgn*x,0.605,-2.241)*roll(radians(-sgn*0.145)))
  art.put(tail,"inlet",blockMesh(vec3(0.054,0.244,0.032),metres(0.014),2),
    sootMat,moveBy(sgn*0.478,0.60,-2.234)*roll(radians(-sgn*0.145)))
  art.put(tail,"vent_header",blockMesh(vec3(0.448,0.044,0.078),metres(0.009),2),
    darkTrim,moveBy(sgn*0.224,0.772,-2.229))
  art.put(tail,"reverse",blockMesh(vec3(0.114,0.033,0.013),metres(0.005),1),
    headlightReflectorFinish(),moveBy(sgn*0.173,0.468,-2.255))
  art.put(tail,"outer_return",bodySkin(12,18,proc(u,v:float32):Point[Local]=
    let p=tailPt(0.884+0.015*v,0.401+0.394*v).rawVec3
    localPoint(p[0]+sgn*0.036*sin(1.69*u),p[1],p[2]+0.127*u),sgn<0),redPaint)
  let bumper=tail.child("bumper",bumperPose)
  art.put(bumper,"rear_painted_bumper_half",bodySkin(40,22,proc(u,v:float32):Point[Local]=
    let a=PI.float32*v
    let y=0.396'f32-0.065*cos(a)
    let z= -2.352'f32+0.18*pow(abs(cos(a)),6)+0.125*pow(u,5)
    localPoint(sgn*u*0.865,y,z),sgn>0),redPaint)
  art.put(bumper,"lip",bodySkin(36,2,proc(u,v:float32):Point[Local]=
    localPoint(sgn*0.862*u,0.345+v*0.014,-2.325+0.098*pow(u,5))),darkTrim)
  art.put(rq,"rear_marker",blockMesh(vec3(0.014,0.031,0.105),metres(0.006),2),
    amberMat,moveBy(sgn*0.921,0.472,-2.005)*yaw(radians(-sgn*0.14)))

proc emitFordGtEngineBay*(art: var Sculpture, site: Mount,
                          darkTrim = carbonTrimFinish()) =
  ## Detailed exposed 5.4L supercharged DOHC V8 engine bay gleaming right under the
  ## smoked rear clamshell window.
  let engineSite = site.child("ford_gt_engine_bay", moveBy(0'f32, 0.64'f32, -1.18'f32))
  let chromeMat = exhaustChromeFinish()
  let sootMat = autoSootFinish()
  let blowerMat = enamel(vec3(0.68'f32, 0.70'f32, 0.73'f32), metal = 0.94'f32, roughness = 0.20'f32).brushedStock
  let valveBlueMat = enamel(vec3(0.032'f32, 0.16'f32, 0.56'f32), metal = 0.26'f32, roughness = 0.22'f32, coat = 0.75'f32)
  let springRedMat = caliperRedFinish()

  art.put(engineSite, "engine_block", blockMesh(vec3(0.54'f32, 0.26'f32, 0.78'f32), metres(0.016'f32), 2), darkTrim)
  art.put(engineSite, "supercharger", blockMesh(vec3(0.22'f32, 0.13'f32, 0.62'f32), metres(0.022'f32), 2),
          blowerMat, moveBy(0'f32, 0.19'f32, 0.02'f32))
  art.put(engineSite, "blower_snout", cylinderMesh(0.036'f32, 0.18'f32, sides = 20), blowerMat,
          moveBy(0'f32, 0.20'f32, 0.36'f32) * pitch(radians(float32(PI) * 0.5'f32)))
  for rIdx in 0 .. 5:
    let rib = blockMesh(vec3(0.24'f32, 0.012'f32, 0.024'f32), metres(0.003'f32), 1)
    art.put(engineSite, "blower_rib_" & $rIdx, rib, chromeMat,
            moveBy(0'f32, 0.258'f32, -0.22'f32 + float32(rIdx) * 0.088'f32))
  art.put(engineSite, "blower_pulley", cylinderMesh(0.046'f32, 0.042'f32, sides = 24), chromeMat,
          moveBy(0'f32, 0.20'f32, 0.44'f32) * pitch(radians(float32(PI) * 0.5'f32)))
  art.put(engineSite, "drive_belt", torus(0.052'f32, 0.006'f32, sides = 24, slices = 6), sootMat,
          moveBy(0'f32, 0.16'f32, 0.44'f32) * pitch(radians(float32(PI) * 0.5'f32)) * stretch(1'f32, 1'f32, 1.45'f32))

  let valveCover = blockMesh(vec3(0.135'f32, 0.092'f32, 0.68'f32), metres(0.018'f32), 2)
  let boltM = hexBoltMesh(acrossFlats = 0.010'f32, headHeight = 0.006'f32,
                          washerRadius = 0.007'f32, washerHeight = 0.002'f32, shankDepth = 0.004'f32)
  let coilSpring = helicalSpringMesh(coilRadius = 0.036'f32, wireRadius = 0.0068'f32, height = 0.20'f32,
                                     turns = 6.0'f32, stepsPerTurn = 14, wireSides = 6)
  for sIdx, sgn in [-1'f32, 1'f32]:
    let vcSite = engineSite.child("valve_bank_" & $sIdx,
      moveBy(sgn * 0.205'f32, 0.15'f32, 0.0'f32) * roll(radians(-sgn * 0.38'f32)))
    art.put(vcSite, "cover", valveCover, valveBlueMat)
    art.put(vcSite, "coil_rail", blockMesh(vec3(0.048'f32, 0.016'f32, 0.56'f32), metres(0.004'f32), 1),
            chromeMat, moveBy(0'f32, 0.048'f32, 0'f32))
    for bIdx in 0 ..< 6:
      art.put(vcSite, "bolt_" & $bIdx, boltM, chromeMat,
              moveBy(sgn * 0.045'f32, 0.046'f32, -0.26'f32 + float32(bIdx) * 0.104'f32))

    let hosePath: Curve = proc(t: float32): Point[Local] =
      localPoint(sgn * (0.14'f32 + 0.05'f32 * sin(t * float32(PI))),
                 0.23'f32 + 0.025'f32 * sin(t * float32(PI)),
                 -0.32'f32 + t * 0.64'f32)
    art.put(engineSite, "braided_line_" & $sIdx,
            braidedCableMesh(hosePath, cableRadius = 0.009'f32, twists = 16.0'f32, steps = 32, sides = 6),
            chromeMat)

    let shockSite = engineSite.child("coilover_" & $sIdx,
      moveBy(sgn * 0.34'f32, -0.02'f32, -0.20'f32) * roll(radians(sgn * 0.18'f32)))
    art.put(shockSite, "damper", cylinderMesh(0.018'f32, 0.24'f32, sides = 14), chromeMat, moveBy(0'f32, 0.11'f32, 0'f32))
    art.put(shockSite, "spring", coilSpring, springRedMat)

    let brace = cylinderMesh(0.014'f32, 0.68'f32, sides = 14)
    art.put(engineSite, "strut_brace_" & $sIdx, brace, chromeMat,
            moveBy(sgn * 0.10'f32, 0.258'f32, -0.02'f32) * yaw(radians(sgn * 0.44'f32)) * pitch(radians(float32(PI) * 0.5'f32)))

proc emitFordGtClamshell*(art: var Sculpture, site: Mount,
                          redPaint = leMansRedPaint(),
                          darkTrim = carbonTrimFinish(),
                          glassMat = autoGlassFinish()) =
  ## Class-A Catmull-Clark rear-hinged fastback engine clamshell (matching Photo #2):
  ## - Sweeping curved twin fastback buttresses flowing organically from the roof into the rear haunches
  ## - Integrated curved rear ducktail spoiler deck with subtle upturned trailing lip
  ## - Longitudinal recessed dark engine-cooling louver strips flanking the twin white stripes
  ## - Flush smoked curved polycarbonate rear engine window revealing the 5.4L V8!
  discard glassMat
  let clam = site.child("ford_gt_clamshell", identity[Local, Local]())
  let sootMat = autoSootFinish()
  let rearGlass = autoRearWindowFinish()

  const deckZs = [-2.258'f32, -2.12'f32, -1.94'f32, -1.75'f32, -1.58'f32]
  const deckUs = [1.0'f32, 0.78'f32, 0.54'f32, 0.28'f32, 0.0'f32]
  var deckHalf = newSeq[seq[Vec3]](deckZs.len)
  for r, z in deckZs:
    deckHalf[r] = newSeq[Vec3](deckUs.len)
    let t = (z + 2.258'f32) / (-1.58'f32 + 2.258'f32)
    let maxW = lerp(0.845'f32, 0.885'f32, pow(t, 0.65'f32))
    let duckKick = 0.014'f32 * pow(1'f32 - t, 3.0'f32)
    let yCenter = lerp(0.854'f32, 0.892'f32, t) + duckKick
    for c, uf in deckUs:
      let x = maxW * uf
      let zCurve = z + 0.055'f32 * uf * uf * (1'f32 - 0.55'f32 * t)
      let y = yCenter - 0.028'f32 * uf * uf
      deckHalf[r][c] = vec3(x, y, zCurve)

  var deckCage = mirrorCageXRest(buildPatchGrid(deckHalf, fillRestVarying = true))
  let solidDeck = extrudeShell(deckCage, thickness = 0.015'f32, rimSharpness = 2.8'f32)
  art.put(clam, "rear_clamshell_tail", subdivToSculptMesh(solidDeck, levels = 2), redPaint)

  const bZs = [-1.62'f32, -1.36'f32, -1.08'f32, -0.80'f32, -0.58'f32]
  var bRows = newSeq[seq[Vec3]](bZs.len)
  for r, z in bZs:
    bRows[r] = newSeq[Vec3](5)
    let t = (z + 1.62'f32) / (-0.58'f32 + 1.62'f32)
    let xIn = lerp(0.325'f32, 0.305'f32, t)
    let xOut = lerp(0.845'f32, 0.605'f32, pow(t, 0.85'f32))
    let yTop = lerp(0.885'f32, 1.072'f32, pow(t, 0.92'f32))
    let yOut = lerp(0.858'f32, 1.042'f32, pow(t, 0.92'f32))
    let yIn = yTop - 0.016'f32
    bRows[r][0] = vec3(xOut, yOut - 0.055'f32 * (1'f32 - t), z)
    bRows[r][1] = vec3(xOut, yOut, z)
    bRows[r][2] = vec3(lerp(xOut, xIn, 0.42'f32), yTop + 0.010'f32, z)
    bRows[r][3] = vec3(xIn + 0.03'f32, yTop, z)
    bRows[r][4] = vec3(xIn, yIn, z)

  let rightButtCage = extrudeShell(buildPatchGrid(bRows, fillRestVarying = true),
                                   thickness = 0.015'f32, rimSharpness = 2.6'f32)
  for sgn in [-1'f32, 1'f32]:
    let sgn = sgn # closures need their own copy
    let tag = if sgn > 0'f32: "R" else: "L"
    art.put(clam, "buttress_" & tag,
            subdivToSculptMesh(mirrorCageSide(rightButtCage, sgn), levels = 2), redPaint)

    let ventFrame = blockMesh(vec3(0.068'f32, 0.012'f32, 0.56'f32), metres(0.004'f32), 1)
    art.put(clam, "deck_vent_trough_" & tag, ventFrame, sootMat,
            moveBy(sgn * 0.255'f32, 0.874'f32, -1.89'f32) * pitch(radians(-0.045'f32)) * yaw(radians(sgn * 0.04'f32)))
    for vIdx in 0 .. 7:
      let slat = blockMesh(vec3(0.058'f32, 0.007'f32, 0.022'f32), metres(0.002'f32), 1)
      let zv = -1.65'f32 - float32(vIdx) * 0.064'f32
      let yv = 0.890'f32 - float32(vIdx) * 0.0032'f32
      art.put(clam, "deck_vent_" & tag & "_" & $vIdx, slat, darkTrim,
              moveBy(sgn * 0.255'f32, yv, zv) * pitch(radians(-0.22'f32)))

    art.put(clam,"upper_scoop_" & tag,
      blockMesh(vec3(0.018,0.074,0.158),metres(0.008),2),sootMat,
      moveBy(sgn*0.727,0.862,-0.698)*yaw(radians(sgn*0.28))*roll(radians(sgn*0.42)))
    # Close the fastback sides from the roof rails to the top of the haunch.
    art.put(clam,"sail_" & tag,bodySkin(32,10,proc(t,v:float32):Point[Local]=
      let z=lerp(-1.62'f32,-0.59'f32,t)
      let xTop=lerp(0.846'f32,0.605,pow(t,0.85))
      let yTop=lerp(0.858'f32,1.044,pow(t,0.92))
      let x=lerp(0.855'f32-0.074*t,xTop,v)+0.017*sin(v*PI.float32)
      localPoint(sgn*x,lerp(0.763'f32-0.029*t,yTop,v),z),sgn>0),redPaint)
  var rwHalf = newSeq[seq[Vec3]](4)
  const rwZs = [-1.59'f32, -1.26'f32, -0.92'f32, -0.60'f32]
  for r, z in rwZs:
    rwHalf[r] = newSeq[Vec3](3)
    let t = (z + 1.59'f32) / (-0.60'f32 + 1.59'f32)
    let hw = lerp(0.32'f32, 0.30'f32, t)
    let y = lerp(0.888'f32, 1.070'f32, pow(t, 0.92'f32))
    rwHalf[r][0] = vec3(hw, y - 0.006'f32, z)
    rwHalf[r][1] = vec3(hw * 0.5'f32, y + 0.004'f32, z)
    rwHalf[r][2] = vec3(0'f32, y + 0.008'f32, z)
  let rwCage = mirrorCageXRest(buildPatchGrid(rwHalf, creaseBorder = true, borderSharpness = 2.4'f32))
  art.put(clam, "engine_window", subdivToSculptMesh(rwCage, levels = 2), rearGlass)

  for sIdx, sgn in [-1'f32, 1'f32]:
    let railPath: Curve = proc(t: float32): Point[Local] =
      localPoint(sgn * lerp(0.322'f32, 0.302'f32, t),
                 lerp(0.886'f32, 1.068'f32, pow(t, 0.92'f32)),
                 lerp(-1.59'f32, -0.60'f32, t))
    art.put(clam, "engine_window_rail_" & $sIdx, sweep(railPath, 0.011'f32, steps = 14, sides = 8), darkTrim)

proc emitFordGtDiffuserHalf*(art: var Sculpture, site: Mount, sideSign: float32,
                             darkTrim = carbonTrimFinish(),
                             chromeMat = exhaustChromeFinish()) =
  ## Left/right split 2-fin black Venturi rear diffuser half + compact center exhaust housing +
  ## twin center-exit polished stainless exhaust tips + visible rear lower suspension bar (Photo #2!).
  let sgn = if sideSign >= 0'f32: 1'f32 else: -1'f32
  let tag = if sgn > 0'f32: "R" else: "L"
  let df = site.child("ford_gt_diffuser_" & tag, identity[Local, Local]())
  let sootMat = autoSootFinish()
  let suspMat = enamel(vec3(0.45'f32, 0.47'f32, 0.50'f32), metal = 0.92'f32, roughness = 0.22'f32).brushedStock

  art.put(df, "exhaust_housing_half",
          blockMesh(vec3(0.195'f32, 0.095'f32, 0.10'f32), metres(0.022'f32), 2),
          sootMat, moveBy(sgn * 0.095'f32, 0.280'f32, -2.235'f32))

  art.addSingleExhaustTip(df.child("exhaust_tip", moveBy(sgn * 0.088'f32, 0.280'f32, -2.295'f32)),
                          "unit", pipeRadius = 0.059'f32, length = 0.22'f32,
                          chromeMat = chromeMat, boreMat = sootMat)

  art.put(df,"skirt",blockMesh(vec3(0.761,0.105,0.162),metres(0.021),3),sootMat,
    moveBy(sgn*0.381,0.276,-2.154))
  let diffHalf = toSculptAutoMesh(buildDiffuserMesh(width = 0.52'f32, height = 0.165'f32,
                                                    depth = 0.34'f32, finCount = 2))
  art.put(df, "diffuser", diffHalf, darkTrim, moveBy(sgn * 0.51'f32, 0.135'f32, -2.09'f32))

  for j in 0..2:
    art.put(df,"aero_fin_" & $j,blockMesh(vec3(0.011,0.144,0.265),metres(0.003),1),
      darkTrim,moveBy(sgn*(0.168+0.125*j.float32),0.163,-2.192)*pitch(radians(0.12)))
  let arm = cylinderMesh(0.015'f32, 0.46'f32, sides = 12)
  art.put(df, "lower_a_arm", arm, suspMat,
          moveBy(sgn * 0.26'f32, 0.215'f32, -2.08'f32) * roll(radians(float32(PI) * 0.5'f32)))

# ---------------------------------------------------------------------------
# 7. Complete Class-A 2005-2006 Ford GT Vehicle Emitter (`emitFordGtVehicle`)
# ---------------------------------------------------------------------------
proc fordGtUnderpan*():Mesh =
  ## Keep the pan behind the recessed fog lights on every rig.
  let underpanStations = [
    BodySection(z: -2.14'f32, yBottom: 0.145'f32, yTop: 0.22'f32, halfWidth: 0.74'f32,
                crownY: 0.0'f32, tumblehome: 0.04'f32, lowerPinch: 0.08'f32, cornerRound: 0.25'f32),
    BodySection(z: -1.35'f32, yBottom: 0.140'f32, yTop: 0.38'f32, halfWidth: 0.58'f32,
                crownY: 0.0'f32, tumblehome: 0.04'f32, lowerPinch: 0.06'f32, cornerRound: 0.25'f32),
    BodySection(z:  0.00'f32, yBottom: 0.132'f32, yTop: 0.32'f32, halfWidth: 0.78'f32,
                crownY: 0.0'f32, tumblehome: 0.04'f32, lowerPinch: 0.08'f32, cornerRound: 0.25'f32),
    BodySection(z:  1.36'f32, yBottom: 0.130'f32, yTop: 0.36'f32, halfWidth: 0.55'f32,
                crownY: 0.0'f32, tumblehome: 0.04'f32, lowerPinch: 0.06'f32, cornerRound: 0.25'f32),
    BodySection(z:  2.015'f32, yBottom: 0.128'f32, yTop: 0.20'f32, halfWidth: 0.72'f32,
                crownY: 0.0'f32, tumblehome: 0.04'f32, lowerPinch: 0.08'f32, cornerRound: 0.25'f32),
  ]
  toSculptAutoMesh(buildCurvedShell(underpanStations, sideSegs=6, topSegs=4, longSubdiv=1))

proc emitFordGtVehicle*(art: var Sculpture, site: Mount,
                        redPaint = leMansRedPaint(),
                        darkTrim = carbonTrimFinish(),
                        glassMat = autoGlassFinish(),
                        wheelAngleRad = 0'f32,
                        hoodOpenRad = 0'f32,
                        clamshellOpenRad = 0'f32,
                        doorOpenRad = 0'f32) =
  ## Emit a complete Class-A Catmull-Clark 2005-2006 Ford GT by composing all 10 modular
  ## per-panel subassemblies and all 4 Breakwater-grade 10-spoke BBS wheels grounded at `y = 0.000 m`.
  let spec = fordGtSpec()
  let car = site.child("ford_gt", identity[Local, Local]())
  let chromeMat = exhaustChromeFinish()
  let tireMat = tireRubberFinish()
  let rimMat = forgedAlloyFinish()
  let rotorMat = brakeRotorFinish()
  let caliperMat = caliperRedFinish()

  art.put(car, "underpan", fordGtUnderpan(), darkTrim)
  art.emitFordGtNose(car, redPaint = redPaint, darkTrim = darkTrim)
  let hoodPivot = vec3(0'f32, 0.46'f32, 2.02'f32)
  let hoodMount = car.child("hood_hinge",
    moveBy(hoodPivot[0], hoodPivot[1], hoodPivot[2]) *
    pitch(radians(hoodOpenRad)) *
    moveBy(-hoodPivot[0], -hoodPivot[1], -hoodPivot[2]))
  art.emitFordGtHood(hoodMount, redPaint = redPaint, darkTrim = darkTrim)

  art.emitFordGtCockpit(car, darkTrim = darkTrim)
  art.emitFordGtGreenhouse(car, redPaint = redPaint, darkTrim = darkTrim, glassMat = glassMat)

  art.emitFordGtEngineBay(car, darkTrim = darkTrim)
  let clamPivot = vec3(0'f32, 0.72'f32, -2.14'f32)
  let clamMount = car.child("clamshell_hinge",
    moveBy(clamPivot[0], clamPivot[1], clamPivot[2]) *
    pitch(radians(-clamshellOpenRad)) *
    moveBy(-clamPivot[0], -clamPivot[1], -clamPivot[2]))
  art.emitFordGtClamshell(clamMount, redPaint = redPaint, darkTrim = darkTrim, glassMat = glassMat)

  for sgn in [-1'f32, 1'f32]:
    let tag = if sgn > 0'f32: "R" else: "L"
    art.emitFordGtFrontFender(car, sideSign = sgn, redPaint = redPaint, darkTrim = darkTrim, glassMat = glassMat)

    let doorPivot = vec3(sgn * 0.86'f32, 0.52'f32, 0.81'f32)
    let doorMount = car.child("door_hinge_" & tag,
      moveBy(doorPivot[0], doorPivot[1], doorPivot[2]) *
      yaw(radians(-sgn * doorOpenRad)) *
      moveBy(-doorPivot[0], -doorPivot[1], -doorPivot[2]))
    art.emitFordGtDoor(doorMount, sideSign = sgn, redPaint = redPaint, darkTrim = darkTrim, glassMat = glassMat)

    art.emitFordGtRearQuarter(car, sideSign = sgn, redPaint = redPaint, darkTrim = darkTrim, glassMat = glassMat)
    art.emitFordGtDiffuserHalf(car, sideSign = sgn, darkTrim = darkTrim, chromeMat = chromeMat)

  let wheels = [
    ("wheel_FL", -spec.frontHalfTrack, spec.frontTireRadius, spec.frontAxleZ, spec.frontTireWidth, -1'f32),
    ("wheel_FR",  spec.frontHalfTrack, spec.frontTireRadius, spec.frontAxleZ, spec.frontTireWidth,  1'f32),
    ("wheel_RL", -spec.rearHalfTrack,  spec.rearTireRadius,  spec.rearAxleZ,  spec.rearTireWidth,  -1'f32),
    ("wheel_RR",  spec.rearHalfTrack,  spec.rearTireRadius,  spec.rearAxleZ,  spec.rearTireWidth,   1'f32),
  ]
  for w in wheels:
    let wSite = car.child(w[0] & "_mount", moveBy(w[1], w[2], w[3]))
    art.addAutoWheel(wSite, "assy",
                     outerR = w[2], width = w[4], sideSign = w[5],
                     tireMat = tireMat, rimMat = rimMat,
                     rotorMat = rotorMat, caliperMat = caliperMat,
                     wheelAngleRad = wheelAngleRad)

type
  RacingBend* = object
    ## Signed radius (+ right), measured on the reference racing line.
    radius, turn: float32

func racingBend*(radius, sweepDegrees: float32): RacingBend =
  ## The exit tangent is +Z. Distance zero is the exit, negatives approach it.
  if not isFinite(radius) or not isFinite(sweepDegrees) or abs(radius)<0.1 or
      sweepDegrees<=0 or sweepDegrees>360:
    raise newException(ValueError,"Invalid racing bend")
  RacingBend(radius:radius,turn:abs(radius)*sweepDegrees*PI.float32/180)

func roadFrame*(bend:RacingBend, distance:float32):Pose =
  ## Straight entry, circular arc, straight exit. The same frame carries verge,
  ## kerb, camera and car, with all offsets measured across the road.
  let arc=clamp(distance,-bend.turn,0'f32)
  let a=arc/bend.radius
  moveBy(bend.radius*(1-cos(a)),0,bend.radius*sin(a))*yaw(radians(a))*
    moveBy(0,0,distance-arc)

func wheelRun*(bend:RacingBend, distance,lateral:float32):float32 =
  ## Signed odometer at a lateral offset. Inner tires take the shorter route.
  distance-clamp(distance,-bend.turn,0'f32)*lateral/bend.radius
