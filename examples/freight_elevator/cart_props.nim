## Hero Vintage Industrial Mechanic's Tool Cart, Battered Toolboxes, 8 Forged Tools,
## Coupled Freefall/Catch/Bounce/Pendulum Physics & LookDev Turntable (`cart_props.nim`)
## for Prompt #15 ("Freight Elevator Drop").
##
## Exports:
## - Types: `BodyState*`, `ElevatorState*`
## - Physics: `elevatorPhysicsAt*(tSec: float32): ElevatorState` (`0.0..8.0 s`, 240 Hz pre-baked)
## - Emitters: `emitCartAndTools*(art, st, cartOrigin)`, `emitHeroCartStatic*(art)`
## - Playblast Arcs: `extractMotionArcs*(cartOrigin): seq[seq[MotionArcPoint]]`
##
## Compile & run Stage-1 LookDev Turntable + Physics QA:
##   nim c -r -d:release --threads:on --path:src --path:. \
##     --nimcache:build/ci_tmp/cart_props \
##     -o:build/freight_elevator/cart_props_qa \
##     examples/freight_elevator/cart_props.nim

import std/[math, os, strformat]
import sculpt/[compose, mech_kit, industrial, palette, surface, studio_pipeline]

# ---------------------------------------------------------------------------
# 1. Shared Dimensional & Timeline Constants (strict SI metres / seconds)
# ---------------------------------------------------------------------------
const
  ElevatorDurationSec* = 8.000'f32
  ElevatorFps* = 24
  ElevatorFrameCount* = 192

  # Hero mechanic's service cart dimensions (casters strictly at y = 0.000 m)
  CartLenM* = 0.860'f32        # X length
  CartWidM* = 0.480'f32        # Z width
  CartHeightM* = 0.840'f32     # Upper tray inner deck surface Y (where boxes rest!)
  CartRimHeightM* = 0.022'f32  # Folded perimeter sheet-metal lip above upper tray deck
  LowerTrayY* = 0.178'f32      # Lower tray inner deck surface Y
  WheelRadiusM* = 0.056'f32    # Heavy-duty rubber caster wheel radius (axle at y = 0.056 m)
  WheelWidthM* = 0.032'f32

  # Hero Box A (cantilever machinist toolbox, local origin at bottom center)
  BoxALenM* = 0.480'f32
  BoxAHeightM* = 0.220'f32
  BoxAWidM* = 0.240'f32
  BoxAHingeY* = 0.145'f32
  BoxARestLocal* = vec3(-0.176'f32, CartHeightM, -0.095'f32)

  # Secondary Box B (compact ochre parts box, local origin at bottom center)
  BoxBLenM* = 0.340'f32
  BoxBHeightM* = 0.180'f32
  BoxBWidM* = 0.150'f32
  BoxBRestLocal* = vec3(0.248'f32, CartHeightM, -0.128'f32)
  BoxBRestYawDeg* = -3.0'f32

  # Hanging bare-bulb pendulum reference anchor in cab space (for motion arcs)
  BulbPivotCab* = vec3(0.0'f32, 2.55'f32, 0.0'f32)
  BulbCordLenM* = 0.65'f32

  # Key physics timing beats (seconds)
  TFreefallStart* = 2.400'f32
  TCatchInstant* = 2.680'f32
  TArrestEnd* = 3.150'f32
  PhysHz = 240
  PhysSteps = int(ElevatorDurationSec * float32(PhysHz)) # 1920 steps (0..1920)

# ---------------------------------------------------------------------------
# 2. Public Physics State Types
# ---------------------------------------------------------------------------
type
  BodyState* = object
    pos*: Vec3          # Local offset relative to cartOrigin (cart/boxes/tools in cab coords)
    rotDeg*: Vec3       # (pitchX, yawY, rollZ) degrees
    velY*: float32      # Vertical velocity (m/s) relative to cab floor
    impactPulse*: float32 # 0..1 sharp transient impulse spike on impact

  ElevatorState* = object
    shaftOffsetY*: float32
    cabShudder*: Vec3
    sparkIntensity*: float32
    bulbAngleX*, bulbAngleZ*, bulbFlicker*: float32
    cart*: BodyState
    boxA*, boxB*: BodyState
    boxALidDeg*: float32
    tools*: array[8, BodyState]

# ---------------------------------------------------------------------------
# 3. Calibrated Vintage Industrial Materials (`dualSurface` CPU + GPU parity)
# ---------------------------------------------------------------------------

# Vintage chipped industrial red enamel on normalized `[-0.5, 0.5]^3` plates:
# exposes dark cold-rolled bare steel along tray rims, corners, and tool scuffs.
dualSurface vintageChipRed:
  let broad = noise(4.5 * x, 5.2 * y, 4.8 * z) + 0.42 * noise(18.0 * x, 19.0 * y, 16.0 * z)
  let grit = noise(96.0 * x, 104.0 * y, 92.0 * z)
  let edgeX = abs(abs(x) - 0.5)
  let edgeY = abs(abs(y) - 0.5)
  let edgeZ = abs(abs(z) - 0.5)
  let corner = min(max(edgeX, edgeY), max(edgeZ, min(edgeX, edgeY)))
  let rim = 1.0 - ease(0.010, 0.085, corner)
  let scuff = ease(0.58, 0.84, noise(16.0 * x + 9.0 * z, 260.0 * y + 22.0 * x, 18.0 * z) + 0.25 * grit)
  let chipMask = clamp(ease(0.32, 0.62, rim * 0.92 + 0.34 * broad + 0.28 * grit) * rim + scuff * 0.48, 0.0, 1.0)
  let primerHalo = ease(0.18, 0.44, rim * 0.80 + 0.26 * broad) * (1.0 - chipMask) * 0.35
  let oilGrime = ease(0.22, 0.78, noise(7.0 * x, 6.0 * y, 8.0 * z) + 0.30 * grit)
  let fade = (0.88 + 0.14 * broad + 0.04 * grit) * (1.0 - 0.22 * oilGrime) * (1.0 - 0.35 * primerHalo)
  let bareR = 0.135 + 0.045 * grit
  let bareG = 0.142 + 0.045 * grit
  let bareB = 0.155 + 0.048 * grit
  red = red * fade * (1.0 - chipMask) + bareR * chipMask
  green = green * fade * (1.0 - chipMask) + bareG * chipMask
  blue = blue * fade * (1.0 - chipMask) + bareB * chipMask
  metal = metal * (1.0 - chipMask) + 0.88 * chipMask
  roughness = clamp(roughness + 0.10 * oilGrime + 0.06 * grit + 0.18 * primerHalo - 0.04 * chipMask, 0.16, 0.84)
  coat = coat * (1.0 - chipMask) * (1.0 - 0.55 * oilGrime)
  coatRoughness = clamp(coatRoughness + 0.09 * oilGrime + 0.05 * grit, 0.06, 0.36)

# Battered industrial toolbox enamel (teal-slate & weathered ochre) with chipped edges & dings.
dualSurface vintageChipBox:
  let wash = noise(5.5 * x, 6.0 * y, 5.0 * z) + 0.38 * noise(24.0 * x, 22.0 * y, 25.0 * z)
  let fleck = noise(115.0 * x, 108.0 * y, 112.0 * z)
  let edgeX = abs(abs(x) - 0.5)
  let edgeY = abs(abs(y) - 0.5)
  let edgeZ = abs(abs(z) - 0.5)
  let seam = min(max(edgeX, edgeY), max(edgeZ, min(edgeX, edgeY)))
  let rim = 1.0 - ease(0.012, 0.105, seam)
  let scratch = ease(0.62, 0.86, noise(12.0 * x, 310.0 * y + 28.0 * z, 15.0 * z) + 0.22 * fleck)
  let chip = clamp(ease(0.28, 0.58, rim * 0.96 + 0.36 * wash + 0.30 * fleck) * rim + scratch * 0.56, 0.0, 1.0)
  let rust = ease(0.56, 0.84, noise(19.0 * x + 3.0, 21.0 * y, 17.0 * z) + 0.35 * rim) * chip * 0.42
  let grime = ease(0.20, 0.76, noise(8.5 * x, 7.5 * y, 9.0 * z))
  let tint = (0.86 + 0.15 * wash + 0.04 * fleck) * (1.0 - 0.24 * grime)
  let steelR = 0.22 * (1.0 - rust) + 0.17 * rust
  let steelG = 0.23 * (1.0 - rust) + 0.08 * rust
  let steelB = 0.24 * (1.0 - rust) + 0.03 * rust
  red = red * tint * (1.0 - chip) + steelR * chip
  green = green * tint * (1.0 - chip) + steelG * chip
  blue = blue * tint * (1.0 - chip) + steelB * chip
  metal = metal * (1.0 - chip) + (0.86 * (1.0 - rust) + 0.22 * rust) * chip
  roughness = clamp(roughness + 0.11 * grime + 0.06 * fleck + 0.26 * rust - 0.05 * chip * (1.0 - rust), 0.18, 0.88)
  coat = coat * (1.0 - chip) * (1.0 - 0.50 * grime)
  coatRoughness = clamp(coatRoughness + 0.08 * grime + 0.04 * fleck, 0.08, 0.38)

type
  PropMaterials = object
    cartRed: Finish
    cartInteriorRed: Finish
    boxATeal: Finish
    boxAInterior: Finish
    boxBOchre: Finish
    darkSteel: Finish
    brushedSteel: Finish
    forgedChrome: Finish
    castIronMat: Finish
    pipeWrenchRed: Finish
    oilCanBrass: Finish
    brassHardware: Finish
    hickoryWood: Finish
    casterRubber: Finish
    trayLiner: Finish
    amberAcetate: Finish
    crimsonAcetate: Finish
    labelCard: Finish

proc initPropMaterials(): PropMaterials =
  result.cartRed = enamelHex(
    "#8E1C14", roughness = 0.30'f32, metallic = 0.14'f32,
    coat = 0.72'f32, coatRoughness = 0.08'f32,
  ).withSurface(vintageChipRed)
  result.cartInteriorRed = enamelHex(
    "#6B140E", roughness = 0.44'f32, metallic = 0.12'f32,
    coat = 0.38'f32, coatRoughness = 0.16'f32,
  ).withSurface(vintageChipRed)
  result.boxATeal = enamelHex(
    "#24464C", roughness = 0.34'f32, metallic = 0.16'f32,
    coat = 0.56'f32, coatRoughness = 0.11'f32,
  ).withSurface(vintageChipBox)
  result.boxAInterior = enamelHex(
    "#5E1A14", roughness = 0.48'f32, metallic = 0.10'f32,
    coat = 0.20'f32, coatRoughness = 0.22'f32,
  )
  result.boxBOchre = enamelHex(
    "#B8841E", roughness = 0.38'f32, metallic = 0.10'f32,
    coat = 0.42'f32, coatRoughness = 0.14'f32,
  ).withSurface(vintageChipBox)
  result.darkSteel = enamelHex("#2B3036", roughness = 0.34'f32, metallic = 0.90'f32).brushedStock
  result.brushedSteel = machinedSteel()
  result.forgedChrome = chromeTrim()
  result.castIronMat = castIron()
  result.pipeWrenchRed = enamelHex("#9C1B14", roughness = 0.42'f32, metallic = 0.14'f32).sandCast
  result.oilCanBrass = enamel(vec3(0.562'f32, 0.304'f32, 0.109'f32), metal = 0.955'f32, roughness = 0.175'f32).turnedSteel
  result.brassHardware = agedBrass()
  result.hickoryWood = warmOak(grain = 0)
  result.casterRubber = rubberTire()
  result.trayLiner = enamelHex("#1A1C1F", roughness = 0.84'f32, metallic = 0.0'f32)
  result.amberAcetate = enamelHex(
    "#D97D12", roughness = 0.17'f32, metallic = 0.0'f32,
    coat = 0.92'f32, coatRoughness = 0.05'f32,
  )
  result.crimsonAcetate = enamelHex(
    "#A8161A", roughness = 0.17'f32, metallic = 0.0'f32,
    coat = 0.92'f32, coatRoughness = 0.05'f32,
  )
  result.labelCard = enamelHex("#D8CEB8", roughness = 0.86'f32, metallic = 0.0'f32)

# ---------------------------------------------------------------------------
# 4. Cached Procedural Mechanical Meshes (Validated Once)
# ---------------------------------------------------------------------------
type
  PropMeshes = object
    plate: Mesh
    casterTire: Mesh
    casterRim: Mesh
    gripSleeve: Mesh
    oilCanBody: Mesh
    oilCanCap: Mesh
    hammerHandle: Mesh
    hammerFace: Mesh
    hammerBall: Mesh
    wrenchJawCheekL: Mesh
    wrenchJawCheekR: Mesh
    wrenchRing: Mesh
    pipeWrenchJawHook: Mesh
    pipeWrenchNut: Mesh
    driverHandleCore: Mesh
    driverFlute: Mesh
    socketTip: Mesh
    chiselBlade: Mesh

var
  gMatsInit = false
  gMats: PropMaterials
  gMeshesInit = false
  gMeshes: PropMeshes

proc getMaterials(): PropMaterials =
  if not gMatsInit:
    gMats = initPropMaterials()
    gMatsInit = true
  gMats

proc buildCasterTireMesh(): Mesh =
  ## Heavy-duty vulcanized rubber industrial caster wheel tire (revolved around Y,
  ## outer radius strictly `WheelRadiusM = 0.056 m`, width `WheelWidthM = 0.032 m`).
  ## When rotated 90 deg around X, bottom of tread touches strictly `y = -WheelRadiusM`.
  let rOut = WheelRadiusM
  let rShoulder = rOut - 0.0035'f32
  let rHub = 0.033'f32
  let hw = WheelWidthM * 0.5'f32
  let hwCrown = hw - 0.004'f32
  result = revolve(@[
    (rHub, -hw * 0.88'f32),
    (rShoulder, -hw),
    (rOut, -hwCrown),
    (rOut, hwCrown),
    (rShoulder, hw),
    (rHub, hw * 0.88'f32),
    (rHub, -hw * 0.88'f32),
  ], sides = 36)
  result.validate()

proc buildCasterRimMesh(): Mesh =
  ## Inner pressed-steel rim barrel seating inside the rubber tire.
  let rRim = 0.0345'f32
  let hw = WheelWidthM * 0.46'f32
  result = revolve(@[
    (0.0'f32, -hw),
    (rRim, -hw),
    (rRim, hw),
    (0.0'f32, hw),
  ], sides = 28)
  result.validate()

proc buildKnurledGripMesh(lengthM, radiusM: float32): Mesh =
  ## Ribbed vulcanized rubber grip sleeve revolved around Y from -length/2 to +length/2.
  let halfL = lengthM * 0.5'f32
  var prof: seq[Profile]
  prof.add (0.0'f32, -halfL)
  prof.add (radiusM * 0.88'f32, -halfL)
  prof.add (radiusM * 1.02'f32, -halfL + 0.006'f32)
  const ribs = 14
  let bodyStart = -halfL + 0.010'f32
  let bodyEnd = halfL - 0.010'f32
  for i in 0 ..< ribs:
    let u0 = float32(i) / float32(ribs)
    let uMid = (float32(i) + 0.5'f32) / float32(ribs)
    let u1 = (float32(i) + 0.92'f32) / float32(ribs)
    let y0 = bodyStart + (bodyEnd - bodyStart) * u0
    let yM = bodyStart + (bodyEnd - bodyStart) * uMid
    let y1 = bodyStart + (bodyEnd - bodyStart) * u1
    prof.add (radiusM * 0.92'f32, y0)
    prof.add (radiusM * 1.06'f32, yM)
    prof.add (radiusM * 0.92'f32, y1)
  prof.add (radiusM * 1.02'f32, halfL - 0.006'f32)
  prof.add (radiusM * 0.88'f32, halfL)
  prof.add (0.0'f32, halfL)
  result = revolve(prof, sides = 24)
  result.validate()

proc buildOilCanBodyMesh(): Mesh =
  ## Vintage conical lathe-turned brass pump oil can reservoir (`y in [0.0, 0.115]`).
  ## Bottom rolled bead sits strictly at `y = 0.000 m`.
  result = revolve(@[
    (0.0'f32, 0.000'f32),
    (0.048'f32, 0.000'f32),
    (0.053'f32, 0.003'f32),
    (0.053'f32, 0.008'f32),
    (0.050'f32, 0.012'f32),
    (0.046'f32, 0.045'f32),
    (0.039'f32, 0.082'f32),
    (0.033'f32, 0.095'f32),
    (0.022'f32, 0.104'f32),
    (0.015'f32, 0.108'f32),
    (0.015'f32, 0.115'f32),
    (0.0'f32, 0.115'f32),
  ], sides = 36)
  result.validate()

proc buildOilCanCapMesh(): Mesh =
  ## Knurled screw-on brass filler collar at top of oil can (`y in [0.0, 0.018]`).
  result = revolve(@[
    (0.0'f32, 0.000'f32),
    (0.0175'f32, 0.000'f32),
    (0.0185'f32, 0.003'f32),
    (0.0185'f32, 0.011'f32),
    (0.0165'f32, 0.014'f32),
    (0.0095'f32, 0.018'f32),
    (0.0'f32, 0.018'f32),
  ], sides = 24)
  result.validate()

proc buildHammerHandleMesh(): Mesh =
  ## Contoured lathe-turned ergonomic hickory handle along Y (`y in [0.0, 0.305]`).
  result = revolve(@[
    (0.0'f32, 0.000'f32),
    (0.012'f32, 0.002'f32),
    (0.0165'f32, 0.018'f32),
    (0.0178'f32, 0.055'f32),
    (0.0155'f32, 0.110'f32),
    (0.0122'f32, 0.175'f32),
    (0.0115'f32, 0.225'f32),
    (0.0138'f32, 0.268'f32),
    (0.0152'f32, 0.295'f32),
    (0.0135'f32, 0.305'f32),
    (0.0'f32, 0.305'f32),
  ], sides = 24)
  result.validate()

proc buildHammerFaceMesh(): Mesh =
  ## Turned forged striking bell + chamfered flat steel face along Y (`y in [0.0, 0.044]`).
  result = revolve(@[
    (0.0'f32, 0.000'f32),
    (0.0145'f32, 0.000'f32),
    (0.0130'f32, 0.014'f32),
    (0.0168'f32, 0.032'f32),
    (0.0175'f32, 0.040'f32),
    (0.0148'f32, 0.044'f32),
    (0.0'f32, 0.044'f32),
  ], sides = 24)
  result.validate()

proc buildWrenchJawCheek(signY: float32): Mesh =
  ## Strictly convex CCW forged open-end wrench jaw cheek extruded along +Z (thickness 1.0).
  var pts =
    if signY > 0'f32:
      @[
        [-0.35'f32, 0.18'f32],
        [ 0.55'f32, 0.28'f32],
        [ 0.92'f32, 0.42'f32],
        [ 0.78'f32, 0.84'f32],
        [ 0.12'f32, 1.00'f32],
        [-0.50'f32, 0.72'f32],
      ]
    else:
      @[
        [-0.50'f32, -0.72'f32],
        [ 0.12'f32, -1.00'f32],
        [ 0.78'f32, -0.84'f32],
        [ 0.92'f32, -0.42'f32],
        [ 0.55'f32, -0.28'f32],
        [-0.35'f32, -0.18'f32],
      ]
  result = extrude(pts, metres(1.0'f32))
  for i in 0 ..< result.vertices.len:
    let p = result.vertices[i].rawVec3
    result.vertices[i] = localPoint(p[0], p[1], p[2] - 0.5'f32)
  result.validate()

proc buildPipeWrenchHookJaw(): Mesh =
  ## Convex forged steel upper jaw hook head (`extrude` along Z, centered).
  result = extrude(@[
    [-0.022'f32, -0.014'f32],
    [ 0.032'f32, -0.014'f32],
    [ 0.038'f32,  0.004'f32],
    [ 0.016'f32,  0.024'f32],
    [-0.018'f32,  0.022'f32],
    [-0.026'f32,  0.006'f32],
  ], metres(0.018'f32))
  for i in 0 ..< result.vertices.len:
    let p = result.vertices[i].rawVec3
    result.vertices[i] = localPoint(p[0], p[1], p[2] - 0.009'f32)
  result.validate()

proc buildDriverHandleCore(): Mesh =
  ## Vintage contoured acetate screwdriver handle core along Y (`y in [0.0, 0.105]`).
  result = revolve(@[
    (0.0'f32, 0.000'f32),
    (0.010'f32, 0.002'f32),
    (0.0145'f32, 0.012'f32),
    (0.0155'f32, 0.038'f32),
    (0.0135'f32, 0.068'f32),
    (0.0112'f32, 0.084'f32),
    (0.0132'f32, 0.095'f32),
    (0.0105'f32, 0.103'f32),
    (0.0072'f32, 0.105'f32),
    (0.0'f32, 0.105'f32),
  ], sides = 24)
  result.validate()

proc buildChiselBlade(): Mesh =
  ## Flared flathead screwdriver tip (`extrude` along Z, centered).
  result = extrude(@[
    [-0.0026'f32, 0.000'f32],
    [ 0.0026'f32, 0.000'f32],
    [ 0.0044'f32, 0.016'f32],
    [ 0.0040'f32, 0.024'f32],
    [-0.0040'f32, 0.024'f32],
    [-0.0044'f32, 0.016'f32],
  ], metres(0.0024'f32))
  for i in 0 ..< result.vertices.len:
    let p = result.vertices[i].rawVec3
    result.vertices[i] = localPoint(p[0], p[1], p[2] - 0.0012'f32)
  result.validate()

proc getMeshes(): PropMeshes =
  if not gMeshesInit:
    gMeshes.plate = assemblyPlate(bevel = 0.048'f32, segments = 1)
    gMeshes.casterTire = buildCasterTireMesh()
    gMeshes.casterRim = buildCasterRimMesh()
    gMeshes.gripSleeve = buildKnurledGripMesh(0.28'f32, 0.0165'f32)
    gMeshes.oilCanBody = buildOilCanBodyMesh()
    gMeshes.oilCanCap = buildOilCanCapMesh()
    gMeshes.hammerHandle = buildHammerHandleMesh()
    gMeshes.hammerFace = buildHammerFaceMesh()
    gMeshes.hammerBall = ball(0.0155'f32, sides = 20, slices = 12)
    gMeshes.hammerBall.validate()
    gMeshes.wrenchJawCheekL = buildWrenchJawCheek(1.0'f32)
    gMeshes.wrenchJawCheekR = buildWrenchJawCheek(-1.0'f32)
    gMeshes.wrenchRing = torus(0.0155'f32, 0.0046'f32, sides = 24, slices = 10)
    gMeshes.wrenchRing.validate()
    gMeshes.pipeWrenchJawHook = buildPipeWrenchHookJaw()
    gMeshes.pipeWrenchNut = revolve(@[
      (0.0'f32, -0.009'f32),
      (0.0125'f32, -0.009'f32),
      (0.0140'f32, -0.006'f32),
      (0.0140'f32,  0.006'f32),
      (0.0125'f32,  0.009'f32),
      (0.0'f32,  0.009'f32),
    ], sides = 20)
    gMeshes.pipeWrenchNut.validate()
    gMeshes.driverHandleCore = buildDriverHandleCore()
    gMeshes.driverFlute = cylinderMesh(0.0036'f32, 0.068'f32, sides = 10)
    gMeshes.socketTip = revolve(@[
      (0.0'f32, 0.000'f32),
      (0.0052'f32, 0.000'f32),
      (0.0086'f32, 0.006'f32),
      (0.0088'f32, 0.028'f32),
      (0.0074'f32, 0.032'f32),
      (0.0'f32, 0.032'f32),
    ], sides = 6) # Hexagonal nut-driver socket!
    gMeshes.socketTip.validate()
    gMeshes.chiselBlade = buildChiselBlade()
    gMeshesInit = true
  gMeshes

# ---------------------------------------------------------------------------
# 5. Hero Prop Emitters (Cart, Box A, Box B, 8 Recognizable Forged Tools)
# ---------------------------------------------------------------------------

proc emitIndustrialCaster(art: var Sculpture, parent: Mount, name: string,
                          kingpinPos: Vec3, swivelYawDeg: float32,
                          m: PropMaterials, g: PropMeshes) =
  ## Heavy-duty swiveling industrial caster.
  ## Kingpin top plate rests at `y = 0.148 m`, wheel axle strictly at `y = WheelRadiusM (0.056 m)`
  ## so bottom of rubber tire tread touches strictly `y = 0.000 m`.
  let cMount = parent.child(name, moveBy(kingpinPos[0], 0.0'f32, kingpinPos[2]))

  # 1. Fixed top mounting plate (y = 0.142..0.148 m) + 4 hex corner bolts
  art.put(cMount, "top_plate", g.plate, m.darkSteel,
          moveBy(0.0'f32, 0.145'f32, 0.0'f32) * stretch(0.088'f32, 0.007'f32, 0.072'f32))
  art.emitBoltRow(cMount, "mount_bolts_f",
                  vec3(-0.032'f32, 0.141'f32, 0.024'f32),
                  vec3( 0.032'f32, 0.141'f32, 0.024'f32),
                  vec3(0.0'f32, -1.0'f32, 0.0'f32), 2, 0.0045'f32, 0.004'f32, m.forgedChrome)
  art.emitBoltRow(cMount, "mount_bolts_b",
                  vec3(-0.032'f32, 0.141'f32, -0.024'f32),
                  vec3( 0.032'f32, 0.141'f32, -0.024'f32),
                  vec3(0.0'f32, -1.0'f32, 0.0'f32), 2, 0.0045'f32, 0.004'f32, m.forgedChrome)

  # 2. Swiveling yoke assembly (pivots around kingpin Y axis)
  let sw = cMount.child("swivel", yawDeg(swivelYawDeg))
  # Kingpin ball-raceway drum
  art.put(sw, "raceway", cylinderMesh(0.030'f32, 0.014'f32, sides = 24), m.darkSteel,
          moveBy(0.0'f32, 0.135'f32, 0.0'f32))
  art.put(sw, "race_collar", torus(0.028'f32, 0.0032'f32, sides = 24, slices = 8), m.forgedChrome,
          moveBy(0.0'f32, 0.131'f32, 0.0'f32))
  # Stamped crown yoke bridge
  art.put(sw, "yoke_crown", g.plate, m.darkSteel,
          moveBy(-0.008'f32, 0.123'f32, 0.0'f32) * stretch(0.056'f32, 0.009'f32, 0.058'f32))

  # Twin angled stamped steel fork cheeks sweeping from kingpin to trailing axle (-0.022, 0.056, +-0.023)
  let trailX = -0.022'f32
  let axleY = WheelRadiusM
  for sideIdx, sgn in [-1.0'f32, 1.0'f32]:
    let zCheek = sgn * (WheelWidthM * 0.5'f32 + 0.007'f32)
    let tag = if sideIdx == 0: "L" else: "R"
    art.emitBeam(sw, "fork_leg_" & tag,
                 vec3(0.008'f32, 0.124'f32, zCheek),
                 vec3(trailX, axleY, zCheek),
                 0.028'f32, 0.0065'f32, m.darkSteel)
    # Stiffening gusset ear at axle boss
    art.put(sw, "fork_ear_" & tag, cylinderMesh(0.016'f32, 0.0065'f32, sides = 16), m.darkSteel,
            moveBy(trailX, axleY, zCheek) * pitchDeg(90.0'f32))

  # 3. Wheel assembly centered strictly at (trailX, WheelRadiusM, 0) -> bottom at y = 0.000 m!
  let wMount = sw.child("wheel", moveBy(trailX, axleY, 0.0'f32))
  # Rubber tread tire + inner steel rim (axis along Z via pitchDeg(90))
  art.put(wMount, "rubber_tire", g.casterTire, m.casterRubber, pitchDeg(90.0'f32))
  art.put(wMount, "steel_rim", g.casterRim, m.darkSteel, pitchDeg(90.0'f32))
  # Layered pressed-steel wheel hubs with bolts on both sides of the wheel!
  let hubOff = WheelWidthM * 0.42'f32
  art.layeredStack(wMount, "hub_pos", moveBy(0.0'f32, 0.0'f32, hubOff),
                   radius = 0.031'f32, height = 0.009'f32, boltCount = 6,
                   primaryFinish = m.cartRed, metalFinish = m.darkSteel, boltFinish = m.forgedChrome)
  art.layeredStack(wMount, "hub_neg", moveBy(0.0'f32, 0.0'f32, -hubOff) * yawDeg(180.0'f32),
                   radius = 0.031'f32, height = 0.009'f32, boltCount = 6,
                   primaryFinish = m.cartRed, metalFinish = m.darkSteel, boltFinish = m.forgedChrome)
  # Chrome axle bolt + hex locknut spanning the fork cheeks
  art.put(wMount, "axle_bolt", cylinderMesh(0.0065'f32, WheelWidthM + 0.030'f32, sides = 14),
          m.forgedChrome, pitchDeg(90.0'f32))
  let nut = hexBoltMesh(acrossFlats = 0.015'f32, headHeight = 0.007'f32,
                        washerRadius = 0.0105'f32, washerHeight = 0.0025'f32, shankDepth = 0.003'f32)
  art.put(wMount, "axle_head", nut, m.forgedChrome,
          moveBy(0.0'f32, 0.0'f32, WheelWidthM * 0.5'f32 + 0.012'f32) * pitchDeg(90.0'f32))
  art.put(wMount, "axle_nut", nut, m.forgedChrome,
          moveBy(0.0'f32, 0.0'f32, -(WheelWidthM * 0.5'f32 + 0.012'f32)) * pitchDeg(-90.0'f32))

proc emitTrayAssembly(art: var Sculpture, parent: Mount, name: string,
                      deckTopY, rimH: float32, withRubberMat: bool,
                      m: PropMaterials, g: PropMeshes) =
  ## Flanged sheet-metal lip tray with folded perimeter rim walls, rolled top edge rail,
  ## underside steel channel stiffeners, and bolted corner angle irons.
  let tMount = parent.child(name, identity[Local, Local]())
  let wallT = 0.006'f32
  let deckT = 0.012'f32
  let innerW = CartLenM - 2.0'f32 * wallT
  let innerD = CartWidM - 2.0'f32 * wallT
  let matT = if withRubberMat: 0.004'f32 else: 0.0'f32
  let steelTopY = deckTopY - matT

  # Main stamped steel pan floor
  art.put(tMount, "pan_floor", g.plate, m.cartInteriorRed,
          moveBy(0.0'f32, steelTopY - deckT * 0.5'f32, 0.0'f32) *
          stretch(CartLenM - 0.004'f32, deckT, CartWidM - 0.004'f32))

  # Optional ribbed black rubber anti-slip liner mat (top strictly at deckTopY!)
  if withRubberMat:
    art.put(tMount, "rubber_liner", g.plate, m.trayLiner,
            moveBy(0.0'f32, deckTopY - matT * 0.5'f32, 0.0'f32) *
            stretch(innerW - 0.008'f32, matT, innerD - 0.008'f32))

  # Underside transverse steel stiffener channels
  let underY = steelTopY - deckT - 0.008'f32
  for idx, xPos in [-0.34'f32, 0.0'f32, 0.34'f32]:
    art.emitBeam(tMount, "stiffener_" & $idx,
                 vec3(xPos, underY, -CartWidM * 0.46'f32),
                 vec3(xPos, underY,  CartWidM * 0.46'f32),
                 0.022'f32, 0.016'f32, m.darkSteel)

  # Folded perimeter rim walls (from underside of pan up to deckTopY + rimH)
  let wallBotY = steelTopY - deckT - 0.014'f32
  let wallTopY = deckTopY + rimH
  let wallH = wallTopY - wallBotY
  let wallMidY = 0.5'f32 * (wallBotY + wallTopY)
  let hx = CartLenM * 0.5'f32 - wallT * 0.5'f32
  let hz = CartWidM * 0.5'f32 - wallT * 0.5'f32

  art.put(tMount, "rim_front", g.plate, m.cartRed,
          moveBy(0.0'f32, wallMidY, hz) * stretch(CartLenM, wallH, wallT))
  art.put(tMount, "rim_back", g.plate, m.cartRed,
          moveBy(0.0'f32, wallMidY, -hz) * stretch(CartLenM, wallH, wallT))
  art.put(tMount, "rim_left", g.plate, m.cartRed,
          moveBy(-hx, wallMidY, 0.0'f32) * stretch(wallT, wallH, innerD))
  art.put(tMount, "rim_right", g.plate, m.cartRed,
          moveBy(hx, wallMidY, 0.0'f32) * stretch(wallT, wallH, innerD))

  # Rolled flanged top lip bead (scuffed red + bare steel inner trim catching rim highlights!)
  let beadH = 0.008'f32
  let beadW = 0.013'f32
  let beadY = wallTopY - beadH * 0.35'f32
  art.put(tMount, "lip_front", g.plate, m.cartRed,
          moveBy(0.0'f32, beadY, hz - 0.002'f32) * stretch(CartLenM + 0.004'f32, beadH, beadW))
  art.put(tMount, "lip_back", g.plate, m.cartRed,
          moveBy(0.0'f32, beadY, -hz + 0.002'f32) * stretch(CartLenM + 0.004'f32, beadH, beadW))
  art.put(tMount, "lip_left", g.plate, m.cartRed,
          moveBy(-hx + 0.002'f32, beadY, 0.0'f32) * stretch(beadW, beadH, CartWidM + 0.004'f32))
  art.put(tMount, "lip_right", g.plate, m.cartRed,
          moveBy(hx - 0.002'f32, beadY, 0.0'f32) * stretch(beadW, beadH, CartWidM + 0.004'f32))

  # Bare worn steel corner angle-iron brackets + hex bolt rows at all 4 corners
  let cornerH = wallH + 0.006'f32
  let gussetLen = 0.048'f32
  for cxIdx, sx in [-1.0'f32, 1.0'f32]:
    for czIdx, sz in [-1.0'f32, 1.0'f32]:
      let cTag = $cxIdx & "_" & $czIdx
      let ox = sx * (CartLenM * 0.5'f32 + 0.0015'f32)
      let oz = sz * (CartWidM * 0.5'f32 + 0.0015'f32)
      art.put(tMount, "gusset_x_" & cTag, g.plate, m.darkSteel,
              moveBy(sx * (CartLenM * 0.5'f32 - gussetLen * 0.5'f32), wallMidY, oz) *
              stretch(gussetLen, cornerH, 0.0045'f32))
      art.put(tMount, "gusset_z_" & cTag, g.plate, m.darkSteel,
              moveBy(ox, wallMidY, sz * (CartWidM * 0.5'f32 - gussetLen * 0.5'f32)) *
              stretch(0.0045'f32, cornerH, gussetLen))
      # Twin hex bolts along each corner angle iron face
      art.emitBoltRow(tMount, "cbolts_z_" & cTag,
                      vec3(sx * (CartLenM * 0.5'f32 - 0.016'f32), wallMidY - 0.013'f32, oz + sz * 0.002'f32),
                      vec3(sx * (CartLenM * 0.5'f32 - 0.016'f32), wallMidY + 0.013'f32, oz + sz * 0.002'f32),
                      vec3(0.0'f32, 0.0'f32, sz), 2, 0.0042'f32, 0.0035'f32, m.forgedChrome)
      art.emitBoltRow(tMount, "cbolts_x_" & cTag,
                      vec3(ox + sx * 0.002'f32, wallMidY - 0.013'f32, sz * (CartWidM * 0.5'f32 - 0.016'f32)),
                      vec3(ox + sx * 0.002'f32, wallMidY + 0.013'f32, sz * (CartWidM * 0.5'f32 - 0.016'f32)),
                      vec3(sx, 0.0'f32, 0.0'f32), 2, 0.0042'f32, 0.0035'f32, m.forgedChrome)

proc emitMechanicCart*(art: var Sculpture, parent: Mount, name: string,
                       pose: Pose) =
  ## Emit the hero vintage red-enameled wheeled steel mechanic's service cart (`0.86 x 0.48 x 0.84 m`),
  ## strictly grounded with bottom of rubber casters at local `y = 0.000 m`.
  let m = getMaterials()
  let g = getMeshes()
  let cartM = parent.child(name, pose)

  # 1. Four heavy-duty swiveling industrial casters (rubber treads tangent to y = 0.000 m!)
  const casterSpecs = [
    ("caster_fl", vec3(-0.345'f32, 0.0'f32,  0.175'f32),  12.0'f32),
    ("caster_fr", vec3( 0.345'f32, 0.0'f32,  0.175'f32),  -7.0'f32),
    ("caster_bl", vec3(-0.345'f32, 0.0'f32, -0.175'f32),   2.0'f32),
    ("caster_br", vec3( 0.345'f32, 0.0'f32, -0.175'f32),  -3.0'f32),
  ]
  for sp in casterSpecs:
    art.emitIndustrialCaster(cartM, sp[0], sp[1], sp[2], m, g)

  # 2. Lower & upper flanged sheet-metal lip trays
  art.emitTrayAssembly(cartM, "lower_tray", LowerTrayY, rimH = 0.044'f32,
                       withRubberMat = false, m = m, g = g)
  art.emitTrayAssembly(cartM, "upper_tray", CartHeightM, rimH = CartRimHeightM,
                       withRubberMat = true, m = m, g = g)

  # 3. Four corner vertical stamped steel L-angle posts (y = 0.154..0.858 m)
  let postBotY = 0.154'f32
  let postTopY = CartHeightM + 0.022'f32
  let flangeW = 0.030'f32
  let flangeT = 0.0055'f32
  for ix, sx in [-1.0'f32, 1.0'f32]:
    for iz, sz in [-1.0'f32, 1.0'f32]:
      let tag = $ix & "_" & $iz
      let xOut = sx * (CartLenM * 0.5'f32 - flangeT * 0.5'f32)
      let zOut = sz * (CartWidM * 0.5'f32 - flangeT * 0.5'f32)
      # Two orthogonal flanges forming authentic structural L-angle iron
      art.emitBeam(cartM, "post_x_" & tag,
                   vec3(sx * (CartLenM * 0.5'f32 - flangeW * 0.5'f32), postBotY, zOut),
                   vec3(sx * (CartLenM * 0.5'f32 - flangeW * 0.5'f32), postTopY, zOut),
                   flangeW, flangeT, m.cartRed)
      art.emitBeam(cartM, "post_z_" & tag,
                   vec3(xOut, postBotY, sz * (CartWidM * 0.5'f32 - flangeW * 0.5'f32)),
                   vec3(xOut, postTopY, sz * (CartWidM * 0.5'f32 - flangeW * 0.5'f32)),
                   flangeT, flangeW, m.cartRed)

  # End cross-braces + side screwdriver-rack rail along left end (-X)
  for sideIdx, sx in [-1.0'f32, 1.0'f32]:
    let tag = if sideIdx == 0: "L" else: "R"
    let xBrace = sx * (CartLenM * 0.5'f32 - 0.008'f32)
    art.emitBeam(cartM, "end_brace_" & tag,
                 vec3(xBrace, 0.500'f32, -CartWidM * 0.48'f32),
                 vec3(xBrace, 0.500'f32,  CartWidM * 0.48'f32),
                 0.012'f32, 0.024'f32, m.darkSteel)

  # 4. Under-tray hanging steel utility drawer (y = 0.695..0.798 m) with chrome bar pull & brass badge
  let drM = cartM.child("drawer", moveBy(0.0'f32, 0.746'f32, 0.0'f32))
  art.put(drM, "housing", g.plate, m.cartInteriorRed, stretch(0.760'f32, 0.098'f32, 0.425'f32))
  # Drawer front face proud by 10 mm on +Z face with dark recessed shadow reveal
  art.put(drM, "front_face", g.plate, m.cartRed,
          moveBy(0.0'f32, 0.0'f32, 0.218'f32) * stretch(0.742'f32, 0.088'f32, 0.012'f32))
  # Side ball-bearing slide channels
  for sIdx, sx in [-1.0'f32, 1.0'f32]:
    art.put(drM, "slide_" & $sIdx, g.plate, m.darkSteel,
            moveBy(sx * 0.392'f32, 0.0'f32, 0.0'f32) * stretch(0.018'f32, 0.036'f32, 0.435'f32))
  # Extruded chrome drawer pull handle across front face
  art.emitPipingRun(drM, "drawer_pull", [
    vec3(-0.22'f32, 0.004'f32, 0.223'f32),
    vec3(-0.22'f32, 0.004'f32, 0.252'f32),
    vec3( 0.22'f32, 0.004'f32, 0.252'f32),
    vec3( 0.22'f32, 0.004'f32, 0.223'f32),
  ], radius = 0.0068'f32, finish = m.forgedChrome)
  # Brass riveted manufacturer nameplate + chrome key lock cylinder on drawer front
  art.put(drM, "nameplate", g.plate, m.brassHardware,
          moveBy(-0.295'f32, 0.018'f32, 0.225'f32) * stretch(0.072'f32, 0.022'f32, 0.003'f32))
  art.emitDial(drM, "key_lock", moveBy(0.310'f32, 0.016'f32, 0.224'f32),
               radius = 0.010'f32, height = 0.006'f32, finish = m.forgedChrome)

  # 5. Tubular steel push-handle (`emitPipingRun` with knurled rubber grip on +X right end!)
  let hRootX = CartLenM * 0.5'f32
  let hY0 = CartHeightM + 0.008'f32
  let hY1 = CartHeightM + 0.068'f32
  let hX1 = hRootX + 0.095'f32
  let hZ = CartWidM * 0.41'f32
  art.emitPipingRun(cartM, "push_handle", [
    vec3(hRootX - 0.006'f32, hY0, -hZ),
    vec3(hX1, hY1, -hZ),
    vec3(hX1, hY1,  hZ),
    vec3(hRootX - 0.006'f32, hY0,  hZ),
  ], radius = 0.0125'f32, finish = m.forgedChrome)
  # Knurled black rubber grip sleeve + machined steel collars along center grip bar
  art.put(cartM, "handle_grip", g.gripSleeve, m.casterRubber,
          moveBy(hX1, hY1, 0.0'f32) * pitchDeg(90.0'f32))
  for cIdx, sz in [-1.0'f32, 1.0'f32]:
    art.put(cartM, "grip_collar_" & $cIdx, cylinderMesh(0.0175'f32, 0.010'f32, sides = 18),
            m.darkSteel, moveBy(hX1, hY1, sz * 0.145'f32) * pitchDeg(90.0'f32))
  # Stamped bolted handle mounting brackets on +X rim
  for bIdx, sz in [-1.0'f32, 1.0'f32]:
    art.put(cartM, "handle_bracket_" & $bIdx, g.plate, m.darkSteel,
            moveBy(hRootX + 0.003'f32, hY0, sz * hZ) * stretch(0.010'f32, 0.036'f32, 0.034'f32))

proc emitHeroToolboxA*(art: var Sculpture, parent: Mount, name: string,
                       pose: Pose, lidAngleDeg: float32) =
  ## Hero Box A: Cantilever Steel Machinist Toolbox (`0.48 x 0.22 x 0.24 m`),
  ## dark industrial teal-slate chipped enamel (`#24464C`), separate hinged hip-roof lid
  ## pivoting smoothly about rear hinge (`lidAngleDeg`), chrome spring draw-latches,
  ## riveted corner gussets, recessed interior tray, and top tubular carry handle.
  let m = getMaterials()
  let g = getMeshes()
  let boxM = parent.child(name, pose)

  let w = BoxALenM
  let d = BoxAWidM
  let bodyH = BoxAHingeY
  let t = 0.0065'f32

  # 1. Hollow recessed lower steel body (bottom strictly at y = 0.000 m)
  art.put(boxM, "floor", g.plate, m.boxATeal,
          moveBy(0.0'f32, t * 0.5'f32, 0.0'f32) * stretch(w, t, d))
  art.put(boxM, "wall_front", g.plate, m.boxATeal,
          moveBy(0.0'f32, bodyH * 0.5'f32, d * 0.5'f32 - t * 0.5'f32) * stretch(w, bodyH, t))
  art.put(boxM, "wall_back", g.plate, m.boxATeal,
          moveBy(0.0'f32, bodyH * 0.5'f32, -d * 0.5'f32 + t * 0.5'f32) * stretch(w, bodyH, t))
  art.put(boxM, "wall_left", g.plate, m.boxATeal,
          moveBy(-w * 0.5'f32 + t * 0.5'f32, bodyH * 0.5'f32, 0.0'f32) * stretch(t, bodyH, d - 2.0'f32 * t))
  art.put(boxM, "wall_right", g.plate, m.boxATeal,
          moveBy(w * 0.5'f32 - t * 0.5'f32, bodyH * 0.5'f32, 0.0'f32) * stretch(t, bodyH, d - 2.0'f32 * t))

  # Interior cantilevered red-enameled organizer tray & socket dividers (visible when lid opens!)
  art.put(boxM, "inner_tray", g.plate, m.boxAInterior,
          moveBy(0.0'f32, 0.105'f32, -0.015'f32) * stretch(w - 0.022'f32, 0.005'f32, d - 0.048'f32))
  for divIdx, dx in [-0.11'f32, 0.02'f32, 0.14'f32]:
    art.put(boxM, "inner_div_" & $divIdx, g.plate, m.boxAInterior,
            moveBy(dx, 0.120'f32, -0.015'f32) * stretch(0.004'f32, 0.030'f32, d - 0.052'f32))
  # Chrome tubular tray lift bar inside Box A
  art.put(boxM, "inner_bar", cylinderMesh(0.0045'f32, w - 0.036'f32, sides = 10), m.forgedChrome,
          moveBy(0.0'f32, 0.132'f32, -0.015'f32) * rollDeg(90.0'f32))

  # Rolled steel lip trim around top of lower body
  art.put(boxM, "body_lip_f", g.plate, m.darkSteel,
          moveBy(0.0'f32, bodyH - 0.004'f32, d * 0.5'f32 + 0.001'f32) * stretch(w + 0.004'f32, 0.008'f32, 0.005'f32))

  # Riveted steel corner bumper gussets (all 8 vertical corners)
  for ix, sx in [-1.0'f32, 1.0'f32]:
    for iz, sz in [-1.0'f32, 1.0'f32]:
      let cTag = $ix & "_" & $iz
      art.put(boxM, "corner_bot_" & cTag, g.plate, m.darkSteel,
              moveBy(sx * (w * 0.5'f32 - 0.012'f32), 0.016'f32, sz * (d * 0.5'f32 - 0.012'f32)) *
              stretch(0.028'f32, 0.032'f32, 0.028'f32))
      art.put(boxM, "corner_top_" & cTag, g.plate, m.darkSteel,
              moveBy(sx * (w * 0.5'f32 - 0.012'f32), bodyH - 0.016'f32, sz * (d * 0.5'f32 - 0.012'f32)) *
              stretch(0.028'f32, 0.028'f32, 0.028'f32))
      art.emitBoltRow(boxM, "rivets_" & cTag,
                      vec3(sx * (w * 0.5'f32 - 0.012'f32), 0.024'f32, sz * (d * 0.5'f32 + 0.002'f32)),
                      vec3(sx * (w * 0.5'f32 - 0.012'f32), bodyH - 0.020'f32, sz * (d * 0.5'f32 + 0.002'f32)),
                      vec3(0.0'f32, 0.0'f32, sz), 3, 0.0030'f32, 0.0024'f32, m.brassHardware)

  # Side folding bail handles on left & right ends
  for sIdx, sx in [-1.0'f32, 1.0'f32]:
    let tag = if sIdx == 0: "L" else: "R"
    art.emitPipingRun(boxM, "side_bail_" & tag, [
      vec3(sx * (w * 0.5'f32 + 0.002'f32), 0.095'f32, -0.044'f32),
      vec3(sx * (w * 0.5'f32 + 0.014'f32), 0.068'f32, -0.044'f32),
      vec3(sx * (w * 0.5'f32 + 0.014'f32), 0.068'f32,  0.044'f32),
      vec3(sx * (w * 0.5'f32 + 0.002'f32), 0.095'f32,  0.044'f32),
    ], radius = 0.0036'f32, finish = m.forgedChrome)

  # 2 Chrome spring draw-latches + central padlock hasp on front (+Z) face
  for lIdx, lx in [-0.145'f32, 0.145'f32]:
    let lTag = $lIdx
    let fz = d * 0.5'f32 + 0.004'f32
    art.put(boxM, "latch_plate_" & lTag, g.plate, m.forgedChrome,
            moveBy(lx, bodyH - 0.022'f32, fz) * stretch(0.028'f32, 0.038'f32, 0.005'f32))
    art.put(boxM, "latch_lever_" & lTag, g.plate, m.forgedChrome,
            moveBy(lx, bodyH - 0.012'f32, fz + 0.005'f32) * pitchDeg(-8.0'f32) *
            stretch(0.020'f32, 0.028'f32, 0.004'f32))
    # Spring bail loop
    art.emitPipingRun(boxM, "latch_loop_" & lTag, [
      vec3(lx - 0.009'f32, bodyH - 0.014'f32, fz + 0.005'f32),
      vec3(lx - 0.009'f32, bodyH + 0.010'f32, fz + 0.008'f32),
      vec3(lx + 0.009'f32, bodyH + 0.010'f32, fz + 0.008'f32),
      vec3(lx + 0.009'f32, bodyH - 0.014'f32, fz + 0.005'f32),
    ], radius = 0.0020'f32, finish = m.forgedChrome)
  # Center padlock staple & brass manufacturer badge
  art.put(boxM, "padlock_hasp", g.plate, m.forgedChrome,
          moveBy(0.0'f32, bodyH - 0.016'f32, d * 0.5'f32 + 0.004'f32) * stretch(0.024'f32, 0.026'f32, 0.005'f32))
  art.put(boxM, "front_badge", g.plate, m.brassHardware,
          moveBy(0.0'f32, 0.072'f32, d * 0.5'f32 + 0.002'f32) * stretch(0.082'f32, 0.024'f32, 0.003'f32))

  # Full-length rear piano hinge barrel along z = -d/2, y = bodyH
  art.put(boxM, "piano_hinge", cylinderMesh(0.0055'f32, w - 0.024'f32, sides = 14), m.forgedChrome,
          moveBy(0.0'f32, bodyH, -d * 0.5'f32 - 0.002'f32) * rollDeg(90.0'f32))

  # 2. Separate Hinged Domed Hip-Roof Lid (pivots cleanly backwards around rear hinge!)
  let openDeg = clamp(lidAngleDeg, 0.0'f32, 65.0'f32)
  let lidPivot = boxM.child(
    "lid",
    moveBy(0.0'f32, bodyH, -d * 0.5'f32) *
    pitchDeg(-openDeg) *
    moveBy(0.0'f32, 0.0'f32, d * 0.5'f32)
  )
  let lidH = BoxAHeightM - bodyH # 0.075 m hip-roof height
  let crownW = w - 0.088'f32
  let crownD = d - 0.092'f32

  # Lower vertical lid skirt overlapping body rim cleanly
  art.put(lidPivot, "skirt_f", g.plate, m.boxATeal,
          moveBy(0.0'f32, 0.014'f32, d * 0.5'f32) * stretch(w + 0.006'f32, 0.028'f32, 0.006'f32))
  art.put(lidPivot, "skirt_b", g.plate, m.boxATeal,
          moveBy(0.0'f32, 0.014'f32, -d * 0.5'f32) * stretch(w + 0.006'f32, 0.028'f32, 0.006'f32))
  art.put(lidPivot, "skirt_l", g.plate, m.boxATeal,
          moveBy(-w * 0.5'f32, 0.014'f32, 0.0'f32) * stretch(0.006'f32, 0.028'f32, d + 0.004'f32))
  art.put(lidPivot, "skirt_r", g.plate, m.boxATeal,
          moveBy(w * 0.5'f32, 0.014'f32, 0.0'f32) * stretch(0.006'f32, 0.028'f32, d + 0.004'f32))

  # Sloped hip-roof chamfers (front, back, left, right) meeting crowned top deck
  let slopeY = 0.024'f32 + (lidH - 0.024'f32) * 0.5'f32
  let slopeRunZ = (d - crownD) * 0.5'f32
  let slopeRise = lidH - 0.024'f32
  let slopeLenZ = hypot(slopeRunZ, slopeRise)
  let slopeAngZ = radToDeg(arctan2(slopeRunZ, slopeRise))
  let slopeRunX = (w - crownW) * 0.5'f32
  let slopeLenX = hypot(slopeRunX, slopeRise)
  let slopeAngX = radToDeg(arctan2(slopeRunX, slopeRise))

  art.put(lidPivot, "hip_front", g.plate, m.boxATeal,
          moveBy(0.0'f32, slopeY, (d + crownD) * 0.25'f32) * pitchDeg(-slopeAngZ) *
          stretch(w - 0.008'f32, slopeLenZ + 0.006'f32, 0.009'f32))
  art.put(lidPivot, "hip_back", g.plate, m.boxATeal,
          moveBy(0.0'f32, slopeY, -(d + crownD) * 0.25'f32) * pitchDeg(slopeAngZ) *
          stretch(w - 0.008'f32, slopeLenZ + 0.006'f32, 0.009'f32))
  art.put(lidPivot, "hip_left", g.plate, m.boxATeal,
          moveBy(-(w + crownW) * 0.25'f32, slopeY, 0.0'f32) * rollDeg(-slopeAngX) *
          stretch(0.009'f32, slopeLenX + 0.006'f32, d - 0.010'f32))
  art.put(lidPivot, "hip_right", g.plate, m.boxATeal,
          moveBy((w + crownW) * 0.25'f32, slopeY, 0.0'f32) * rollDeg(slopeAngX) *
          stretch(0.009'f32, slopeLenX + 0.006'f32, d - 0.010'f32))
  # Crowned roof deck (top at y = lidH = 0.075 m -> total height 0.220 m!)
  art.put(lidPivot, "roof_deck", g.plate, m.boxATeal,
          moveBy(0.0'f32, lidH - 0.004'f32, 0.0'f32) * stretch(crownW + 0.018'f32, 0.009'f32, crownD + 0.018'f32))

  # Upper latch strike catches on lid front skirt
  for lIdx, lx in [-0.145'f32, 0.145'f32]:
    art.put(lidPivot, "strike_" & $lIdx, g.plate, m.forgedChrome,
            moveBy(lx, 0.014'f32, d * 0.5'f32 + 0.005'f32) * stretch(0.024'f32, 0.014'f32, 0.006'f32))

  # Top tubular carry handle + riveted stamped brackets + ribbed grip
  for bIdx, sx in [-1.0'f32, 1.0'f32]:
    art.put(lidPivot, "h_bracket_" & $bIdx, g.plate, m.forgedChrome,
            moveBy(sx * 0.095'f32, lidH + 0.003'f32, 0.0'f32) * stretch(0.032'f32, 0.007'f32, 0.024'f32))
  art.emitPipingRun(lidPivot, "top_handle", [
    vec3(-0.095'f32, lidH + 0.003'f32, 0.0'f32),
    vec3(-0.095'f32, lidH + 0.044'f32, 0.0'f32),
    vec3( 0.095'f32, lidH + 0.044'f32, 0.0'f32),
    vec3( 0.095'f32, lidH + 0.003'f32, 0.0'f32),
  ], radius = 0.0062'f32, finish = m.forgedChrome)
  art.put(lidPivot, "top_grip", cylinderMesh(0.011'f32, 0.120'f32, sides = 16), m.casterRubber,
          moveBy(0.0'f32, lidH + 0.044'f32, 0.0'f32) * rollDeg(90.0'f32))

proc emitSecondaryToolboxB*(art: var Sculpture, parent: Mount, name: string,
                            pose: Pose) =
  ## Secondary Box B: Compact weathered yellow/ochre parts box (`0.34 x 0.18 x 0.15 m`),
  ## embossed lid stiffening ribs (`emitRibArray`), aged brass clasp, front card frame,
  ## corner reinforcement straps, and folding wire carry handle.
  let m = getMaterials()
  let g = getMeshes()
  let boxM = parent.child(name, pose)

  let w = BoxBLenM
  let h = BoxBHeightM
  let d = BoxBWidM
  let bodyH = 0.136'f32
  let lidH = h - bodyH # 0.044 m

  # Lower stamped ochre body (strictly resting at y = 0.000 m)
  art.put(boxM, "body", g.plate, m.boxBOchre,
          moveBy(0.0'f32, bodyH * 0.5'f32, 0.0'f32) * stretch(w, bodyH, d))
  # Stamped recessed mid-rib belt around body
  art.put(boxM, "belt_rim", g.plate, m.boxBOchre,
          moveBy(0.0'f32, bodyH - 0.008'f32, 0.0'f32) * stretch(w + 0.005'f32, 0.012'f32, d + 0.005'f32))

  # Overhanging stamped steel lid (top at y = 0.180 m)
  art.put(boxM, "lid_cap", g.plate, m.boxBOchre,
          moveBy(0.0'f32, bodyH + lidH * 0.5'f32, 0.0'f32) *
          stretch(w + 0.008'f32, lidH, d + 0.008'f32))

  # Embossed lid stiffening ribs (`emitRibArray`) across the top surface!
  art.emitRibArray(boxM, "lid_ribs",
                   moveBy(0.0'f32, h, 0.0'f32) * pitchDeg(-90.0'f32),
                   span = w - 0.048'f32, height = d - 0.036'f32,
                   ribCount = 7, thickness = 0.012'f32, depth = 0.0055'f32,
                   finish = m.boxBOchre)

  # Dark steel reinforced corner straps
  for ix, sx in [-1.0'f32, 1.0'f32]:
    for iz, sz in [-1.0'f32, 1.0'f32]:
      art.put(boxM, "corner_" & $ix & "_" & $iz, g.plate, m.darkSteel,
              moveBy(sx * (w * 0.5'f32 - 0.008'f32), 0.014'f32, sz * (d * 0.5'f32 - 0.008'f32)) *
              stretch(0.020'f32, 0.028'f32, 0.020'f32))

  # Front aged-brass toggle clasp + catch plate
  let fz = d * 0.5'f32 + 0.005'f32
  art.put(boxM, "brass_clasp_base", g.plate, m.brassHardware,
          moveBy(0.0'f32, bodyH - 0.012'f32, fz) * stretch(0.032'f32, 0.034'f32, 0.006'f32))
  art.put(boxM, "brass_clasp_tab", g.plate, m.oilCanBrass,
          moveBy(0.0'f32, bodyH + 0.006'f32, fz + 0.004'f32) * stretch(0.024'f32, 0.028'f32, 0.005'f32))
  art.put(boxM, "brass_clasp_lip", g.plate, m.oilCanBrass,
          moveBy(0.0'f32, bodyH + 0.020'f32, fz + 0.002'f32) * stretch(0.028'f32, 0.008'f32, 0.008'f32))

  # Front riveted card/label holder frame + aged inventory card
  art.put(boxM, "label_frame", g.plate, m.darkSteel,
          moveBy(-0.088'f32, 0.068'f32, d * 0.5'f32 + 0.002'f32) * stretch(0.072'f32, 0.034'f32, 0.004'f32))
  art.put(boxM, "label_card", g.plate, m.labelCard,
          moveBy(-0.088'f32, 0.068'f32, d * 0.5'f32 + 0.0042'f32) * stretch(0.062'f32, 0.024'f32, 0.0015'f32))

  # Rear twin brass strap hinges
  for hIdx, hx in [-0.10'f32, 0.10'f32]:
    art.put(boxM, "hinge_" & $hIdx, cylinderMesh(0.0042'f32, 0.032'f32, sides = 10), m.brassHardware,
            moveBy(hx, bodyH, -d * 0.5'f32 - 0.004'f32) * rollDeg(90.0'f32))

  # Compact folding chrome wire carry handle across top lid
  art.emitPipingRun(boxM, "wire_handle", [
    vec3(-0.062'f32, h + 0.005'f32, 0.0'f32),
    vec3(-0.062'f32, h + 0.026'f32, 0.026'f32),
    vec3( 0.062'f32, h + 0.026'f32, 0.026'f32),
    vec3( 0.062'f32, h + 0.005'f32, 0.0'f32),
  ], radius = 0.0038'f32, finish = m.forgedChrome)

proc emitComboWrench(art: var Sculpture, parent: Mount, name: string,
                     pose: Pose, scaleFactor: float32, fin: Finish) =
  ## Forged open-end combination wrench lying flat (`minY = 0.000 m`), centered in XZ.
  ## Features 15-deg angled open jaw cheeks, recessed I-beam shank, and 12-point box-end ring.
  let g = getMeshes()
  let m = getMaterials()
  let s = scaleFactor
  let wM = parent.child(name, pose)
  let baseThick = 0.0085'f32 * s
  let cy = baseThick * 0.5'f32 + 0.0005'f32
  let shankLen = 0.165'f32 * s
  let shankW = 0.0175'f32 * s

  # Recessed I-beam central shank + raised forged outer rail borders
  art.put(wM, "shank_web", g.plate, m.darkSteel,
          moveBy(0.0'f32, cy, 0.0'f32) * stretch(shankLen, baseThick * 0.62'f32, shankW * 0.72'f32))
  for rIdx, sz in [-1.0'f32, 1.0'f32]:
    art.put(wM, "shank_rail_" & $rIdx, g.plate, fin,
            moveBy(0.0'f32, cy, sz * shankW * 0.36'f32) *
            stretch(shankLen, baseThick * 0.92'f32, shankW * 0.30'f32))

  # Open-end forged jaw head at +X (angled 15 deg like real mechanic's wrenches!)
  let jawM = wM.child("jaw_head", moveBy(shankLen * 0.5'f32 + 0.012'f32 * s, cy, 0.0'f32) * yawDeg(15.0'f32))
  let jawScale = 0.024'f32 * s
  art.put(jawM, "throat", cylinderMesh(0.0125'f32 * s, baseThick * 1.02'f32, sides = 18), fin,
          moveBy(-0.006'f32 * s, 0.0'f32, 0.0'f32))
  art.put(jawM, "cheek_l", g.wrenchJawCheekL, fin,
          pitchDeg(90.0'f32) * stretch(jawScale, jawScale, baseThick * 1.02'f32))
  art.put(jawM, "cheek_r", g.wrenchJawCheekR, fin,
          pitchDeg(90.0'f32) * stretch(jawScale, jawScale, baseThick * 1.02'f32))

  # Offset 12-point box-end ring head at -X
  let ringX = -shankLen * 0.5'f32 - 0.018'f32 * s
  art.put(wM, "ring_neck", g.plate, fin,
          moveBy(ringX + 0.014'f32 * s, cy + 0.0015'f32 * s, 0.0'f32) *
          stretch(0.022'f32 * s, baseThick * 0.90'f32, 0.015'f32 * s))
  art.put(wM, "box_ring", g.wrenchRing, fin,
          moveBy(ringX, cy + 0.0020'f32 * s, 0.0'f32) * stretch(s, s * 1.15'f32, s))

proc emitBallPeenHammer(art: var Sculpture, parent: Mount, name: string, pose: Pose) =
  ## Heavy forged ball-peen hammer (`0.33 m` long) resting on its side (`minY = 0.000 m`).
  ## Turned hickory wood handle (`warmOak`), forged cast-iron cheek housing,
  ## chamfered bright steel striking face, and spherical ball-peen poll!
  let m = getMaterials()
  let g = getMeshes()
  let hM = parent.child(name, pose)
  let cy = 0.0185'f32 # Keeps head cheek & handle swell cleanly tangent to y = 0.000 m

  # Ergonomic turned hickory handle running along X from -0.175 m to +0.130 m
  art.put(hM, "hickory_handle", g.hammerHandle, m.hickoryWood,
          moveBy(-0.175'f32, cy, 0.0'f32) * rollDeg(-90.0'f32) * stretch(1.0'f32, 1.0'f32, 0.78'f32))
  # Steel eye wedge visible at top of head
  art.put(hM, "eye_wedge", g.plate, m.darkSteel,
          moveBy(0.131'f32, cy, 0.0'f32) * stretch(0.005'f32, 0.016'f32, 0.022'f32))

  # Forged cast-iron head centered at x = +0.112 m, axis along Z (striking face +Z, ball peen -Z)
  let headM = hM.child("head", moveBy(0.112'f32, cy, 0.0'f32))
  # Octagonal forged center cheek body
  art.put(headM, "cheek_body", g.plate, m.castIronMat,
          stretch(0.034'f32, 0.035'f32, 0.038'f32))
  # Flared striking bell + bright polished steel striking face along +Z
  art.put(headM, "strike_bell", g.hammerFace, m.castIronMat,
          moveBy(0.0'f32, 0.0'f32, 0.014'f32) * pitchDeg(90.0'f32))
  art.put(headM, "strike_cap", cylinderMesh(0.0150'f32, 0.004'f32, sides = 24), m.forgedChrome,
          moveBy(0.0'f32, 0.0'f32, 0.0565'f32) * pitchDeg(90.0'f32))
  # Tapered peen neck + true hemispherical forged steel ball-peen poll along -Z
  art.put(headM, "peen_neck", cylinderMesh(0.0120'f32, 0.024'f32, sides = 18), m.castIronMat,
          moveBy(0.0'f32, 0.0'f32, -0.026'f32) * pitchDeg(90.0'f32))
  art.put(headM, "ball_peen", g.hammerBall, m.brushedSteel,
          moveBy(0.0'f32, 0.0'f32, -0.044'f32))

proc emitPipeWrench(art: var Sculpture, parent: Mount, name: string, pose: Pose) =
  ## Heavy 14" cast-iron mechanic's pipe wrench (`0.36 m` long) resting flat (`minY = 0.000 m`).
  ## Red pebbled cast-iron I-beam handle, jaw housing collar, knurled brass thumb nut,
  ## and serrated machined steel upper/lower jaws!
  let m = getMaterials()
  let g = getMeshes()
  let pwM = parent.child(name, pose)
  let cy = 0.014'f32

  # Pebbled red cast-iron I-beam handle (`x in [-0.18, +0.09]`)
  art.put(pwM, "handle_web", g.plate, m.pipeWrenchRed,
          moveBy(-0.045'f32, cy, 0.0'f32) * stretch(0.255'f32, 0.014'f32, 0.024'f32))
  for rIdx, sz in [-1.0'f32, 1.0'f32]:
    art.put(pwM, "handle_flange_" & $rIdx, g.plate, m.pipeWrenchRed,
            moveBy(-0.045'f32, cy, sz * 0.011'f32) * stretch(0.258'f32, 0.021'f32, 0.007'f32))
  # Hanging eye ring at handle butt
  art.put(pwM, "butt_eye", torus(0.012'f32, 0.0045'f32, sides = 18, slices = 8), m.pipeWrenchRed,
          moveBy(-0.175'f32, cy, 0.0'f32))

  # Cast-iron pivoting jaw frame housing (`x ~ +0.095`)
  art.put(pwM, "jaw_housing", g.plate, m.pipeWrenchRed,
          moveBy(0.092'f32, cy, 0.010'f32) * stretch(0.056'f32, 0.026'f32, 0.046'f32))
  # Knurled brass/steel adjusting thumb-nut seated inside housing window
  art.put(pwM, "adjust_nut", g.pipeWrenchNut, m.brassHardware,
          moveBy(0.088'f32, cy, 0.010'f32) * rollDeg(90.0'f32))
  # Threaded sliding heel shank extending through nut
  art.put(pwM, "jaw_shank", cylinderMesh(0.0085'f32, 0.115'f32, sides = 14), m.darkSteel,
          moveBy(0.112'f32, cy, 0.010'f32) * rollDeg(90.0'f32))

  # Forged steel lower heel jaw + serrated teeth (`emitRibArray`)
  art.put(pwM, "lower_jaw", g.plate, m.brushedSteel,
          moveBy(0.122'f32, cy, -0.018'f32) * stretch(0.036'f32, 0.018'f32, 0.024'f32))
  art.emitRibArray(pwM, "lower_teeth",
                   moveBy(0.136'f32, cy, -0.018'f32) * yawDeg(90.0'f32),
                   span = 0.020'f32, height = 0.016'f32,
                   ribCount = 5, thickness = 0.0024'f32, depth = 0.004'f32, finish = m.forgedChrome)

  # Forged steel upper hook jaw + serrated opposing teeth
  art.put(pwM, "upper_jaw", g.pipeWrenchJawHook, m.brushedSteel,
          moveBy(0.156'f32, cy, 0.010'f32) * pitchDeg(90.0'f32))
  art.emitRibArray(pwM, "upper_teeth",
                   moveBy(0.146'f32, cy, -0.010'f32) * yawDeg(-90.0'f32),
                   span = 0.022'f32, height = 0.016'f32,
                   ribCount = 6, thickness = 0.0024'f32, depth = 0.004'f32, finish = m.forgedChrome)

proc emitBrassOilCan(art: var Sculpture, parent: Mount, name: string, pose: Pose) =
  ## Vintage brass pump oil can (`0.106 m` base dia × `0.215 m` tall, bottom strictly `y = 0.000 m`).
  ## Lathe-turned conical brass reservoir, screw collar, curved gooseneck spout, thumb pump trigger,
  ## and side finger-loop handle.
  let m = getMaterials()
  let g = getMeshes()
  let ocM = parent.child(name, pose)

  # Conical turned brass reservoir body + threaded filler collar
  art.put(ocM, "reservoir", g.oilCanBody, m.oilCanBrass)
  art.put(ocM, "collar_cap", g.oilCanCap, m.brassHardware, moveBy(0.0'f32, 0.114'f32, 0.0'f32))

  # Curved brass gooseneck spout (`emitPipingRun`)
  art.emitPipingRun(ocM, "gooseneck", [
    vec3(0.0'f32, 0.130'f32, 0.0'f32),
    vec3(0.0'f32, 0.168'f32, 0.0'f32),
    vec3(0.022'f32, 0.198'f32, 0.0'f32),
    vec3(0.056'f32, 0.212'f32, 0.0'f32),
    vec3(0.072'f32, 0.208'f32, 0.0'f32),
  ], radius = 0.0036'f32, finish = m.oilCanBrass)
  # Fine tapered brass nozzle tip
  art.put(ocM, "nozzle_tip", cylinderMesh(0.0024'f32, 0.016'f32, sides = 10), m.forgedChrome,
          moveBy(0.078'f32, 0.206'f32, 0.0'f32) * rollDeg(-104.0'f32))

  # Curved side finger-loop handle (-X side)
  art.emitPipingRun(ocM, "finger_loop", [
    vec3(-0.036'f32, 0.086'f32, 0.0'f32),
    vec3(-0.072'f32, 0.080'f32, 0.0'f32),
    vec3(-0.076'f32, 0.036'f32, 0.0'f32),
    vec3(-0.048'f32, 0.024'f32, 0.0'f32),
  ], radius = 0.0042'f32, finish = m.brassHardware)

  # Thumb-lever pump trigger beneath collar
  art.emitPipingRun(ocM, "pump_trigger", [
    vec3(-0.014'f32, 0.116'f32, 0.0'f32),
    vec3(-0.048'f32, 0.112'f32, 0.0'f32),
    vec3(-0.056'f32, 0.098'f32, 0.0'f32),
  ], radius = 0.0034'f32, finish = m.darkSteel)

proc emitFlutedDriver(art: var Sculpture, parent: Mount, name: string,
                      pose: Pose, isSocketDriver: bool) =
  ## Fluted vintage acetate screwdriver (`isSocketDriver = false`, amber) or
  ## deep socket nut-driver (`isSocketDriver = true`, crimson), lying flat (`minY = 0.000 m`).
  let m = getMaterials()
  let g = getMeshes()
  let dM = parent.child(name, pose)
  let handleMat = if isSocketDriver: m.crimsonAcetate else: m.amberAcetate
  let cy = 0.0168'f32 # Keeps 6-flute handle perimeter tangent to y = 0.000 m

  # Contoured acetate handle core running along +X (`x in [-0.115, -0.010]`)
  art.put(dM, "handle_core", g.driverHandleCore, handleMat,
          moveBy(-0.115'f32, cy, 0.0'f32) * rollDeg(-90.0'f32))
  # 6 longitudinal cylindrical grip flutes around the handle circumference
  for fIdx in 0 ..< 6:
    let ang = Turn * float32(fIdx) / 6.0'f32
    let rFlute = 0.0132'f32
    art.put(dM, "flute_" & $fIdx, g.driverFlute, handleMat,
            moveBy(-0.072'f32, cy + sin(ang) * rFlute, cos(ang) * rFlute) * rollDeg(-90.0'f32))

  # Knurled chrome bolster ferrule + polished chrome shaft
  art.put(dM, "ferrule", cylinderMesh(0.0085'f32, 0.014'f32, sides = 16), m.forgedChrome,
          moveBy(-0.006'f32, cy, 0.0'f32) * rollDeg(-90.0'f32))
  let shaftLen = if isSocketDriver: 0.088'f32 else: 0.105'f32
  art.put(dM, "shaft", cylinderMesh(0.0036'f32, shaftLen, sides = 14), m.forgedChrome,
          moveBy(shaftLen * 0.5'f32, cy, 0.0'f32) * rollDeg(-90.0'f32))

  # Tip: hexagonal deep socket OR flared flathead chisel blade
  if isSocketDriver:
    art.put(dM, "hex_socket", g.socketTip, m.brushedSteel,
            moveBy(shaftLen - 0.002'f32, cy, 0.0'f32) * rollDeg(-90.0'f32))
  else:
    art.put(dM, "chisel_tip", g.chiselBlade, m.brushedSteel,
            moveBy(shaftLen - 0.002'f32, cy, 0.0'f32) * rollDeg(-90.0'f32))

# ---------------------------------------------------------------------------
# 6. Initial Tool Resting Specifications (Zero Overlap Verified!)
# ---------------------------------------------------------------------------
type
  ToolSpec = object
    restLocal: Vec3     # Local resting pos on cart (upper tray y=0.840, lower tray y=0.178)
    restYawDeg: float32
    onUpperTray: bool
    dropsToFloor: bool  # True for 2 tools that hop over the front tray lip onto cab floor!
    launchVelY: float32 # Upward freefall float impulse at t = 2.40 s (m/s)
    driftVelX: float32
    driftVelZ: float32
    spinDegPerSec: Vec3 # Freefall & bounce tumble spin rates
    restitution: float32

const
  ToolSpecs: array[8, ToolSpec] = [
    # tool_0: Large 22mm combination wrench (upper tray front-left)
    ToolSpec(
      restLocal: vec3(-0.245'f32, CartHeightM, 0.115'f32), restYawDeg: 12.0'f32,
      onUpperTray: true, dropsToFloor: false,
      launchVelY: 0.68'f32, driftVelX: 0.04'f32, driftVelZ: 0.05'f32,
      spinDegPerSec: vec3(48.0'f32, 95.0'f32, -32.0'f32), restitution: 0.42'f32,
    ),
    # tool_1: Medium 17mm combination wrench (upper tray front edge -> HOPS OVER LIP TO CAB FLOOR!)
    ToolSpec(
      restLocal: vec3(-0.175'f32, CartHeightM, 0.185'f32), restYawDeg: -8.0'f32,
      onUpperTray: true, dropsToFloor: true,
      launchVelY: 0.78'f32, driftVelX: -0.14'f32, driftVelZ: 0.46'f32,
      spinDegPerSec: vec3(110.0'f32, 185.0'f32, 65.0'f32), restitution: 0.46'f32,
    ),
    # tool_2: Compact 12mm combination wrench (lower tray right)
    ToolSpec(
      restLocal: vec3(0.220'f32, LowerTrayY, 0.085'f32), restYawDeg: 32.0'f32,
      onUpperTray: false, dropsToFloor: false,
      launchVelY: 0.62'f32, driftVelX: -0.05'f32, driftVelZ: 0.04'f32,
      spinDegPerSec: vec3(-42.0'f32, 125.0'f32, 38.0'f32), restitution: 0.44'f32,
    ),
    # tool_3: Heavy ball-peen hammer (upper tray hero foreground -> tracked in MotionArcs!)
    ToolSpec(
      restLocal: vec3(0.115'f32, CartHeightM, 0.115'f32), restYawDeg: -18.0'f32,
      onUpperTray: true, dropsToFloor: false,
      launchVelY: 0.74'f32, driftVelX: -0.03'f32, driftVelZ: 0.03'f32,
      spinDegPerSec: vec3(62.0'f32, -88.0'f32, 44.0'f32), restitution: 0.36'f32,
    ),
    # tool_4: Heavy 14" red cast-iron pipe wrench (lower tray center-left)
    ToolSpec(
      restLocal: vec3(-0.110'f32, LowerTrayY, 0.035'f32), restYawDeg: -12.0'f32,
      onUpperTray: false, dropsToFloor: false,
      launchVelY: 0.56'f32, driftVelX: 0.03'f32, driftVelZ: -0.02'f32,
      spinDegPerSec: vec3(28.0'f32, -45.0'f32, -24.0'f32), restitution: 0.32'f32,
    ),
    # tool_5: Vintage brass pump oil can (upper tray right-front corner, upright!)
    ToolSpec(
      restLocal: vec3(0.345'f32, CartHeightM, 0.085'f32), restYawDeg: -142.0'f32,
      onUpperTray: true, dropsToFloor: false,
      launchVelY: 0.60'f32, driftVelX: -0.02'f32, driftVelZ: 0.02'f32,
      spinDegPerSec: vec3(32.0'f32, 22.0'f32, -26.0'f32), restitution: 0.34'f32,
    ),
    # tool_6: Fluted amber acetate flathead screwdriver (upper tray front-right -> HOPS TO CAB FLOOR!)
    ToolSpec(
      restLocal: vec3(0.145'f32, CartHeightM, 0.192'f32), restYawDeg: 5.0'f32,
      onUpperTray: true, dropsToFloor: true,
      launchVelY: 0.82'f32, driftVelX: 0.16'f32, driftVelZ: 0.52'f32,
      spinDegPerSec: vec3(85.0'f32, -210.0'f32, 95.0'f32), restitution: 0.48'f32,
    ),
    # tool_7: Fluted crimson acetate socket driver (lower tray front-center)
    ToolSpec(
      restLocal: vec3(0.055'f32, LowerTrayY, 0.145'f32), restYawDeg: 8.0'f32,
      onUpperTray: false, dropsToFloor: false,
      launchVelY: 0.65'f32, driftVelX: 0.04'f32, driftVelZ: -0.03'f32,
      spinDegPerSec: vec3(-55.0'f32, 130.0'f32, 70.0'f32), restitution: 0.40'f32,
    ),
  ]

# Exact local AABB envelopes (metres) for exact rotated floor/tray contact clamping
# so no tilted caster wheel, toolbox corner, or tool handle can ever dip below y = 0.000 m.
type
  LocalBox = object
    minX, maxX, minY, maxY, minZ, maxZ: float32

const
  CartLocalBox = LocalBox(
    minX: -0.440'f32, maxX: 0.440'f32,
    minY:  0.000'f32, maxY: 0.150'f32,
    minZ: -0.250'f32, maxZ: 0.250'f32,
  )
  BoxALocalBox = LocalBox(
    minX: -BoxALenM * 0.5'f32, maxX: BoxALenM * 0.5'f32,
    minY:  0.000'f32, maxY: BoxAHeightM,
    minZ: -BoxAWidM * 0.5'f32, maxZ: BoxAWidM * 0.5'f32,
  )
  BoxBLocalBox = LocalBox(
    minX: -BoxBLenM * 0.5'f32, maxX: BoxBLenM * 0.5'f32,
    minY:  0.000'f32, maxY: BoxBHeightM,
    minZ: -BoxBWidM * 0.5'f32, maxZ: BoxBWidM * 0.5'f32,
  )
  ToolLocalBoxes: array[8, LocalBox] = [
    # tool_0: Large 22mm combination wrench
    LocalBox(minX: -0.140'f32, maxX: 0.145'f32, minY: 0.0'f32, maxY: 0.015'f32, minZ: -0.032'f32, maxZ: 0.032'f32),
    # tool_1: Medium 17mm combination wrench
    LocalBox(minX: -0.115'f32, maxX: 0.120'f32, minY: 0.0'f32, maxY: 0.013'f32, minZ: -0.028'f32, maxZ: 0.028'f32),
    # tool_2: Compact 12mm combination wrench
    LocalBox(minX: -0.095'f32, maxX: 0.100'f32, minY: 0.0'f32, maxY: 0.011'f32, minZ: -0.024'f32, maxZ: 0.024'f32),
    # tool_3: Heavy ball-peen hammer
    LocalBox(minX: -0.180'f32, maxX: 0.140'f32, minY: 0.0'f32, maxY: 0.040'f32, minZ: -0.062'f32, maxZ: 0.062'f32),
    # tool_4: Heavy 14" pipe wrench
    LocalBox(minX: -0.195'f32, maxX: 0.195'f32, minY: 0.0'f32, maxY: 0.032'f32, minZ: -0.042'f32, maxZ: 0.042'f32),
    # tool_5: Vintage brass pump oil can
    LocalBox(minX: -0.085'f32, maxX: 0.090'f32, minY: 0.0'f32, maxY: 0.220'f32, minZ: -0.058'f32, maxZ: 0.058'f32),
    # tool_6: Fluted amber acetate flathead screwdriver
    LocalBox(minX: -0.120'f32, maxX: 0.130'f32, minY: 0.0'f32, maxY: 0.035'f32, minZ: -0.020'f32, maxZ: 0.020'f32),
    # tool_7: Fluted crimson acetate socket driver
    LocalBox(minX: -0.120'f32, maxX: 0.125'f32, minY: 0.0'f32, maxY: 0.035'f32, minZ: -0.020'f32, maxZ: 0.020'f32),
  ]

func lowestRotatedY(b: LocalBox, rotDeg: Vec3): float32 {.inline.} =
  ## Exact minimum Y of local box `b` under `yawDeg(rotY) * pitchDeg(rotX) * rollDeg(rotZ)`.
  ## Since yaw around Y preserves Y, y'(lx, ly, lz) = (lx*sin(rz) + ly*cos(rz))*cos(rx) - lz*sin(rx).
  let rx = degToRad(rotDeg[0])
  let rz = degToRad(rotDeg[2])
  let cX = cos(rx)
  let sX = sin(rx)
  let cZ = cos(rz)
  let sZ = sin(rz)
  let aX = sZ * cX
  let aY = cZ * cX
  let aZ = -sX
  (if aX >= 0.0'f32: aX * b.minX else: aX * b.maxX) +
  (if aY >= 0.0'f32: aY * b.minY else: aY * b.maxY) +
  (if aZ >= 0.0'f32: aZ * b.minZ else: aZ * b.maxZ)

func minSupportOriginY(supportY: float32, b: LocalBox, rotDeg: Vec3): float32 {.inline.} =
  ## Minimum body origin Y so every rotated vertex of `b` stays >= `supportY`.
  supportY + max(0.0'f32, -lowestRotatedY(b, rotDeg))

# ---------------------------------------------------------------------------
# 7. Exact 240 Hz Coupled Freefall, Catch, Bounce & Pendulum Physics Solver
# ---------------------------------------------------------------------------
var
  gBakedInit = false
  gBaked: seq[ElevatorState]

func cabAccelYAt(t: float32): float32 =
  ## Exact elevator cab vertical acceleration (m/s^2) in shaft world frame:
  ## - 0.00..2.40 s: steady descent (-0.75 m/s) -> a = 0
  ## - 2.40..2.68 s: pure freefall -> a = -9.81 m/s^2 (0.385 m extra freefall drop!)
  ## - 2.68..3.15 s: high-G emergency safety-dog arrest stopping -3.497 m/s + 18 Hz structural shudder
  ## - 3.15..8.00 s: dead stop -> a = 0
  if t < TFreefallStart:
    return 0.0'f32
  elif t < TCatchInstant:
    return -9.81'f32
  elif t < TArrestEnd:
    let dt = t - TCatchInstant
    # Smooth half-sine high-G arrest pulse over [0.0, 0.115 s] whose integral cancels v = -3.4968 m/s
    # Integral of A * sin(pi * dt / T) from 0..T = 2*A*T/pi = 3.4968 => A = 3.4968 * pi / (2 * 0.115) = 47.76 m/s^2
    const arrestPulseDur = 0.115'f32
    const arrestPeak = 3.4968'f32 * float32(PI) / (2.0'f32 * arrestPulseDur)
    let baseDecel =
      if dt < arrestPulseDur:
        arrestPeak * sin(float32(PI) * dt / arrestPulseDur)
      else:
        0.0'f32
    # 18 Hz structural steel rail catch ring-down decaying smoothly to 0 by t = 3.15 s
    let fade = 1.0'f32 - smoothstep(0.32'f32, TArrestEnd - TCatchInstant, dt)
    let shudderA = 14.5'f32 * exp(-7.8'f32 * dt) * sin(Turn * 18.0'f32 * dt) * fade
    return baseDecel + shudderA
  else:
    return 0.0'f32

func computeCabShudder(t: float32): Vec3 =
  if t < TFreefallStart:
    # Subtle freight-rail vibration rumble during descent
    let sx = 0.0007'f32 * sin(Turn * 14.5'f32 * t) + 0.0003'f32 * sin(Turn * 31.0'f32 * t + 0.8'f32)
    let sy = 0.0005'f32 * sin(Turn * 19.0'f32 * t + 1.4'f32)
    let sz = 0.0006'f32 * cos(Turn * 13.0'f32 * t + 0.4'f32)
    return vec3(sx, sy, sz)
  elif t < TCatchInstant:
    # Weightless freefall hush (minimal wind tremor)
    let dt = t - TFreefallStart
    let hush = 0.00025'f32 * exp(-6.0'f32 * dt)
    return vec3(hush * sin(Turn * 22.0'f32 * dt), 0.0'f32, hush * cos(Turn * 17.0'f32 * dt))
  elif t < TArrestEnd:
    let dt = t - TCatchInstant
    let fade = exp(-7.2'f32 * dt) * (1.0'f32 - smoothstep(0.34'f32, TArrestEnd - TCatchInstant, dt))
    let sx = 0.0115'f32 * fade * (sin(Turn * 18.0'f32 * dt) + 0.42'f32 * sin(Turn * 37.0'f32 * dt + 0.6'f32))
    let sy = 0.0145'f32 * fade * (sin(Turn * 18.0'f32 * dt + 1.1'f32) + 0.35'f32 * cos(Turn * 41.0'f32 * dt))
    let sz = 0.0095'f32 * fade * (cos(Turn * 18.0'f32 * dt + 0.4'f32) + 0.38'f32 * sin(Turn * 33.0'f32 * dt + 1.5'f32))
    return vec3(sx, sy, sz)
  else:
    return vec3(0.0'f32, 0.0'f32, 0.0'f32)

func computeSparkIntensity(t: float32): float32 =
  ## Emergency steel safety dogs biting guide rails: sharp crackling burst 2.68..3.08 s.
  if t < TCatchInstant or t > 3.080'f32:
    return 0.0'f32
  let dt = t - TCatchInstant
  let env = smoothstep(0.0'f32, 0.012'f32, dt) * exp(-6.2'f32 * dt) * (1.0'f32 - smoothstep(0.30'f32, 0.40'f32, dt))
  let crackle = 0.72'f32 + 0.28'f32 * abs(sin(Turn * 27.0'f32 * dt + 0.3'f32) * cos(Turn * 19.0'f32 * dt))
  clamp(env * crackle * 1.18'f32, 0.0'f32, 1.0'f32)

func computeBulbFlicker(t: float32): float32 =
  ## Tungsten filament shock brownout dip right at catch (2.68..2.85 s).
  if t < TCatchInstant:
    return 1.0'f32
  let dt = t - TCatchInstant
  if dt < 0.175'f32:
    # Two sharp filament shock dips (down to ~0.16 and ~0.34)
    let dip1 = 0.84'f32 * exp(-((dt - 0.028'f32) / 0.022'f32) * ((dt - 0.028'f32) / 0.022'f32))
    let dip2 = 0.62'f32 * exp(-((dt - 0.098'f32) / 0.026'f32) * ((dt - 0.098'f32) / 0.026'f32))
    let tremor = 0.08'f32 * sin(Turn * 46.0'f32 * dt) * exp(-10.0'f32 * dt)
    return clamp(1.0'f32 - dip1 - dip2 + tremor, 0.14'f32, 1.05'f32)
  elif dt < 0.42'f32:
    let rec = dt - 0.175'f32
    return clamp(1.0'f32 - 0.06'f32 * exp(-12.0'f32 * rec) * cos(Turn * 24.0'f32 * rec), 0.90'f32, 1.02'f32)
  else:
    return 1.0'f32

proc bakeElevatorPhysics() =
  if gBakedInit:
    return
  gBaked = newSeq[ElevatorState](PhysSteps + 1)
  const dt = 1.0'f32 / float32(PhysHz)
  const gGravity = 9.81'f32

  # 1. Cab shaft kinematics
  var shaftY = 0.0'f32
  var cabVelY = -0.75'f32

  # 2. Driven damped 2-axis pendulum ODE state (radians, rad/s)
  let omega0Sq = gGravity / BulbCordLenM # ~15.09 rad^2/s^2 (T ~ 1.62 s)
  const pendDamp = 0.44'f32              # Organic decay across 2.68..8.00 s
  var thX = degToRad(0.6'f32)
  var omX = 0.0'f32
  var thZ = degToRad(-0.4'f32)
  var omZ = 0.0'f32
  var catchImpulseApplied = false
  var freefallLaunchApplied = false

  # 3. Cart state (local to cartOrigin; bottom of casters at y = 0.000 m at rest)
  var cartPos = vec3(0.0'f32, 0.0'f32, 0.0'f32)
  var cartVel = vec3(0.0'f32, 0.0'f32, 0.0'f32)
  var cartRot = vec3(0.0'f32, 0.0'f32, 0.0'f32)
  var cartAngVel = vec3(0.0'f32, 0.0'f32, 0.0'f32)
  var cartPulse = 0.0'f32
  var cartBounceCount = 0

  # 4. Box A & Box B states + Box A hinged lid ODE
  var boxAPos = BoxARestLocal
  var boxAVel = vec3(0.0'f32, 0.0'f32, 0.0'f32)
  var boxARot = vec3(0.0'f32, 0.0'f32, 0.0'f32)
  var boxAAngVel = vec3(0.0'f32, 0.0'f32, 0.0'f32)
  var boxAPulse = 0.0'f32
  var lidDeg = 0.0'f32
  var lidVelDeg = 0.0'f32

  var boxBPos = BoxBRestLocal
  var boxBVel = vec3(0.0'f32, 0.0'f32, 0.0'f32)
  var boxBRot = vec3(0.0'f32, BoxBRestYawDeg, 0.0'f32)
  var boxBAngVel = vec3(0.0'f32, 0.0'f32, 0.0'f32)
  var boxBPulse = 0.0'f32

  # 5. Eight independent tools
  var tPos: array[8, Vec3]
  var tVel: array[8, Vec3]
  var tRot: array[8, Vec3]
  var tAngVel: array[8, Vec3]
  var tPulse: array[8, float32]
  var tClearedLip: array[8, bool]
  for i in 0 ..< 8:
    tPos[i] = ToolSpecs[i].restLocal
    tVel[i] = vec3(0.0'f32, 0.0'f32, 0.0'f32)
    tRot[i] = vec3(0.0'f32, ToolSpecs[i].restYawDeg, 0.0'f32)
    tAngVel[i] = vec3(0.0'f32, 0.0'f32, 0.0'f32)
    tPulse[i] = 0.0'f32
    tClearedLip[i] = false

  for step in 0 .. PhysSteps:
    let t = float32(step) * dt
    let aCab = cabAccelYAt(t)
    # Effective gravity inside the elevator cab's non-inertial frame:
    # a_eff = -g - a_cab (0 m/s^2 during freefall, ~ -57 m/s^2 peak during safety-dog catch!)
    let gEff = -gGravity - aCab

    # Record current snapshot
    var st: ElevatorState
    st.shaftOffsetY = shaftY
    st.cabShudder = computeCabShudder(t)
    st.sparkIntensity = computeSparkIntensity(t)
    st.bulbAngleX = radToDeg(thX)
    st.bulbAngleZ = radToDeg(thZ)
    st.bulbFlicker = computeBulbFlicker(t)
    st.cart = BodyState(pos: cartPos, rotDeg: cartRot, velY: cartVel[1], impactPulse: cartPulse)
    st.boxA = BodyState(pos: boxAPos, rotDeg: boxARot, velY: boxAVel[1], impactPulse: boxAPulse)
    st.boxB = BodyState(pos: boxBPos, rotDeg: boxBRot, velY: boxBVel[1], impactPulse: boxBPulse)
    st.boxALidDeg = clamp(lidDeg, 0.0'f32, 55.0'f32)
    for i in 0 ..< 8:
      st.tools[i] = BodyState(pos: tPos[i], rotDeg: tRot[i], velY: tVel[i][1], impactPulse: tPulse[i])
    gBaked[step] = st

    if step == PhysSteps:
      break

    # Decay impact pulses rapidly (sharp 35 ms transient spikes for audio & arc markers)
    cartPulse *= exp(-26.0'f32 * dt)
    boxAPulse *= exp(-24.0'f32 * dt)
    boxBPulse *= exp(-24.0'f32 * dt)
    for i in 0 ..< 8:
      tPulse[i] *= exp(-24.0'f32 * dt)

    # --- Advance cab shaft motion ---
    if t < TArrestEnd:
      let prevCabVelY = cabVelY
      cabVelY += aCab * dt
      if t >= TCatchInstant + 0.115'f32:
        # Damp residual structural ring velocity to zero by TArrestEnd
        cabVelY *= exp(-12.0'f32 * dt)
      # Trapezoidal integration keeps 0.5 * g * dt^2 exact to sub-millimetre (0.3846 m!)
      shaftY += 0.5'f32 * (prevCabVelY + cabVelY) * dt
    else:
      cabVelY = 0.0'f32

    # --- Advance 2-axis driven damped pendulum ODE (bare hanging bulb) ---
    let gRest = max(0.0'f32, gGravity + aCab) # Effective restoring tension / L
    let kRestore = gRest / BulbCordLenM
    var driveX = 0.0'f32
    var driveZ = 0.0'f32
    if t < TFreefallStart:
      # Calm subtle ±1.5 deg sway driven by rail imperfections
      driveX = 0.36'f32 * sin(Turn * 0.58'f32 * t)
      driveZ = 0.28'f32 * cos(Turn * 0.72'f32 * t + 0.9'f32)
    elif t < TCatchInstant:
      # Upward slack-cord twitch during freefall
      driveX = 2.8'f32 * sin(Turn * 2.2'f32 * (t - TFreefallStart))
      driveZ = -2.2'f32 * cos(Turn * 1.9'f32 * (t - TFreefallStart))
    elif not catchImpulseApplied:
      # Violent asymmetric catch whip launching ±44 deg chaotic multi-axis swing!
      catchImpulseApplied = true
      omX += 4.02'f32
      omZ -= 2.34'f32
    else:
      # Small asymmetric rail-arrest cross-coupling during 2.68..3.15 s
      if t < TArrestEnd:
        let dtA = t - TCatchInstant
        driveX = 4.2'f32 * exp(-10.0'f32 * dtA) * sin(Turn * 18.0'f32 * dtA)
        driveZ = -3.4'f32 * exp(-10.0'f32 * dtA) * cos(Turn * 15.0'f32 * dtA)

    # Nonlinear sin(theta) restoring torque + slight elliptical precession coupling
    let alphaX = -kRestore * sin(thX) - pendDamp * omX + driveX + 0.14'f32 * sin(thZ) * omZ
    let alphaZ = -kRestore * sin(thZ) - pendDamp * omZ + driveZ - 0.12'f32 * sin(thX) * omX
    omX += alphaX * dt
    omZ += alphaZ * dt
    thX = clamp(thX + omX * dt, degToRad(-58.0'f32), degToRad(58.0'f32))
    thZ = clamp(thZ + omZ * dt, degToRad(-58.0'f32), degToRad(58.0'f32))
    discard omega0Sq

    # --- Phase A: Steady descent subtle rolling (0.00..2.40 s) ---
    if t < TFreefallStart:
      let rollX = 0.014'f32 * sin(Turn * 0.42'f32 * t)
      let prevCartX = cartPos[0]
      cartPos = vec3(rollX, 0.0'f32, 0.003'f32 * sin(Turn * 0.31'f32 * t))
      let dx = cartPos[0] - prevCartX
      let dz = 0.003'f32 * sin(Turn * 0.31'f32 * t) - boxAPos[2] + BoxARestLocal[2]
      cartRot = vec3(0.0'f32, 0.0'f32, 0.0'f32)
      boxAPos = vec3(BoxARestLocal[0] + cartPos[0], CartHeightM, BoxARestLocal[2] + cartPos[2])
      boxBPos = vec3(BoxBRestLocal[0] + cartPos[0], CartHeightM, BoxBRestLocal[2] + cartPos[2])
      for i in 0 ..< 8:
        tPos[i] = ToolSpecs[i].restLocal + vec3(cartPos[0], 0.0'f32, cartPos[2])
      discard dx; discard dz
      continue

    # --- Phase B onset: Freefall launch impulse at t = 2.40 s (cab floor elastomer unload!) ---
    if not freefallLaunchApplied:
      freefallLaunchApplied = true
      # Cart floats +0.075 m with ~4 deg tilt over 0.28 s freefall!
      cartVel = vec3(0.11'f32, 0.272'f32, 0.025'f32)
      cartAngVel = vec3(7.5'f32, 2.2'f32, -14.2'f32)

      # Box A floats +0.195 m above rest, lid unlatches & swings open to ~38 deg!
      boxAVel = vec3(0.09'f32, 0.705'f32, 0.045'f32)
      boxAAngVel = vec3(-16.0'f32, 8.5'f32, 19.0'f32)
      # Lid rotational dynamics (opens smoothly to ~38 deg in freefall, slams & bounces on impact!)
      lidVelDeg = 148.0'f32

      # Box B floats +0.170 m above rest with distinct tumble!
      boxBVel = vec3(0.12'f32, 0.615'f32, -0.025'f32)
      boxBAngVel = vec3(22.0'f32, -14.0'f32, -18.0'f32)

      # 8 tools each launch with distinct upward speed & spin
      for i in 0 ..< 8:
        let sp = ToolSpecs[i]
        tVel[i] = vec3(cartVel[0] + sp.driftVelX, sp.launchVelY, cartVel[2] + sp.driftVelZ)
        tAngVel[i] = sp.spinDegPerSec

    # --- Advance Cart (ballistic + steel deck impact & single caster hop + 6 cm roll-out) ---
    let prevCartX = cartPos[0]
    let prevCartZ = cartPos[2]
    let curCartFloorY = minSupportOriginY(0.0'f32, CartLocalBox, cartRot)
    if cartPos[1] > curCartFloorY + 1e-4'f32 or cartVel[1] > 0.0'f32 or gEff > 0.0'f32:
      cartVel[1] += gEff * dt
      cartPos = cartPos + cartVel * dt
      cartRot = cartRot + cartAngVel * dt
      # Keep freefall cart tilt realistic (capped ~4.5 deg roll, ~2.5 deg pitch)
      cartRot[0] = clamp(cartRot[0], -2.8'f32, 2.8'f32)
      cartRot[2] = clamp(cartRot[2], -4.5'f32, 4.5'f32)
      let cartFloorY = minSupportOriginY(0.0'f32, CartLocalBox, cartRot)
      if cartPos[1] <= cartFloorY:
        cartPos[1] = cartFloorY
        let impactSpeed = -cartVel[1]
        if impactSpeed > 0.35'f32:
          inc cartBounceCount
          cartPulse = clamp(impactSpeed / 2.2'f32, 0.25'f32, 1.0'f32)
          # First slam at t ~ 2.75 s -> single clean +0.018 m caster hop peaking around t ~ 2.86 s!
          if cartBounceCount == 1:
            cartVel[1] = 1.28'f32
            cartVel[0] = 0.14'f32 # Rolls forward ~6 cm after landing!
            cartVel[2] = 0.012'f32
            cartAngVel = vec3(-cartRot[0] * 6.5'f32, 0.0'f32, -cartRot[2] * 6.5'f32)
          else:
            cartVel[1] = 0.0'f32
            cartAngVel = vec3(0.0'f32, 0.0'f32, 0.0'f32)
        else:
          cartVel[1] = 0.0'f32
          cartRot = cartRot * exp(-22.0'f32 * dt)
          cartPos[1] = minSupportOriginY(0.0'f32, CartLocalBox, cartRot)
    else:
      # Grounded caster rolling friction after final settle (~6 cm total forward roll)
      cartPos[0] += cartVel[0] * dt
      cartPos[2] += cartVel[2] * dt
      cartVel[0] *= exp(-3.4'f32 * dt)
      cartVel[2] *= exp(-4.8'f32 * dt)
      cartRot = cartRot * exp(-16.0'f32 * dt)
      cartPos[1] = minSupportOriginY(0.0'f32, CartLocalBox, cartRot)
      if abs(cartVel[0]) < 0.002'f32: cartVel[0] = 0.0'f32
      if abs(cartVel[2]) < 0.002'f32: cartVel[2] = 0.0'f32

    let cartDx = cartPos[0] - prevCartX
    let cartDz = cartPos[2] - prevCartZ
    let curUpperTrayY = cartPos[1] + CartHeightM
    let curLowerTrayY = cartPos[1] + LowerTrayY

    # --- Advance Box A + Hinged Lid (zero interpenetration with upper cart tray!) ---
    boxAVel[1] += gEff * dt
    boxAPos = boxAPos + boxAVel * dt
    boxARot = boxARot + boxAAngVel * dt
    # Keep Box A strictly inside the cart's upper tray rim in XZ!
    let boxACenterMinX = cartPos[0] - (CartLenM * 0.5'f32 - BoxALenM * 0.5'f32 - 0.010'f32)
    let boxACenterMaxX = cartPos[0] + 0.068'f32 - BoxALenM * 0.5'f32
    let boxACenterMinZ = cartPos[2] - (CartWidM * 0.5'f32 - BoxAWidM * 0.5'f32 - 0.010'f32)
    let boxACenterMaxZ = cartPos[2] + 0.032'f32
    if boxAPos[0] < boxACenterMinX:
      boxAPos[0] = boxACenterMinX; boxAVel[0] = abs(boxAVel[0]) * 0.25'f32
    elif boxAPos[0] > boxACenterMaxX:
      boxAPos[0] = boxACenterMaxX; boxAVel[0] = -abs(boxAVel[0]) * 0.25'f32
    if boxAPos[2] < boxACenterMinZ:
      boxAPos[2] = boxACenterMinZ; boxAVel[2] = abs(boxAVel[2]) * 0.25'f32
    elif boxAPos[2] > boxACenterMaxZ:
      boxAPos[2] = boxACenterMaxZ; boxAVel[2] = -abs(boxAVel[2]) * 0.25'f32

    # Lid rotational dynamics (opens smoothly to ~38 deg in freefall, slams & bounces on impact!)
    if t < TCatchInstant:
      lidVelDeg *= exp(-1.8'f32 * dt)
      lidDeg = clamp(lidDeg + lidVelDeg * dt, 0.0'f32, 38.5'f32)
    else:
      # Gravity pulls hinged lid down toward 0 deg
      lidVelDeg += (-220.0'f32 * sin(degToRad(max(lidDeg, 2.0'f32))) - 2.6'f32 * lidVelDeg) * dt
      lidDeg = min(39.5'f32, lidDeg + lidVelDeg * dt)
      if lidDeg <= 0.0'f32:
        lidDeg = 0.0'f32
        if lidVelDeg < -35.0'f32:
          lidVelDeg = -lidVelDeg * 0.38'f32 # Crisp metallic lid clap rebound!
        else:
          lidVelDeg = 0.0'f32

    if boxAPos[1] <= curUpperTrayY:
      boxAPos[1] = curUpperTrayY
      let relVy = boxAVel[1] - cartVel[1]
      if relVy < -0.32'f32:
        boxAPulse = clamp(-relVy / 2.6'f32, 0.22'f32, 1.0'f32)
        boxAVel[1] = cartVel[1] + (-relVy) * 0.36'f32
        boxAVel[0] *= 0.45'f32
        boxAVel[2] *= 0.45'f32
        boxAAngVel = vec3(-boxARot[0] * 5.2'f32, boxAAngVel[1] * 0.35'f32, -boxARot[2] * 5.2'f32)
        # Slam impact kicks lid downward if still open, or clatters it slightly
        if lidDeg > 4.0'f32:
          lidVelDeg -= 140.0'f32
      else:
        boxAVel[1] = cartVel[1]
        boxAPos[0] += cartDx
        boxAPos[2] += cartDz
        boxAVel[0] *= exp(-12.0'f32 * dt)
        boxAVel[2] *= exp(-12.0'f32 * dt)
        boxARot[0] *= exp(-18.0'f32 * dt)
        boxARot[2] *= exp(-18.0'f32 * dt)
        boxAAngVel = vec3(0.0'f32, 0.0'f32, 0.0'f32)

    # --- Advance Box B (staggered bounces, zero interpenetration with tray or Box A!) ---
    boxBVel[1] += gEff * dt
    boxBPos = boxBPos + boxBVel * dt
    boxBRot = boxBRot + boxBAngVel * dt
    let boxBCenterMinX = cartPos[0] + 0.082'f32 + BoxBLenM * 0.5'f32
    let boxBCenterMaxX = cartPos[0] + (CartLenM * 0.5'f32 - BoxBLenM * 0.5'f32 - 0.010'f32)
    let boxBCenterMinZ = cartPos[2] - (CartWidM * 0.5'f32 - BoxBWidM * 0.5'f32 - 0.010'f32)
    let boxBCenterMaxZ = cartPos[2] - 0.048'f32
    if boxBPos[0] < boxBCenterMinX:
      boxBPos[0] = boxBCenterMinX; boxBVel[0] = abs(boxBVel[0]) * 0.25'f32
    elif boxBPos[0] > boxBCenterMaxX:
      boxBPos[0] = boxBCenterMaxX; boxBVel[0] = -abs(boxBVel[0]) * 0.25'f32
    if boxBPos[2] < boxBCenterMinZ:
      boxBPos[2] = boxBCenterMinZ; boxBVel[2] = abs(boxBVel[2]) * 0.25'f32
    elif boxBPos[2] > boxBCenterMaxZ:
      boxBPos[2] = boxBCenterMaxZ; boxBVel[2] = -abs(boxBVel[2]) * 0.25'f32

    if boxBPos[1] <= curUpperTrayY:
      boxBPos[1] = curUpperTrayY
      let relVy = boxBVel[1] - cartVel[1]
      if relVy < -0.28'f32:
        boxBPulse = clamp(-relVy / 2.4'f32, 0.20'f32, 1.0'f32)
        boxBVel[1] = cartVel[1] + (-relVy) * 0.39'f32
        boxBVel[0] *= 0.48'f32
        boxBVel[2] *= 0.48'f32
        boxBAngVel = vec3(-boxBRot[0] * 5.8'f32, boxBAngVel[1] * 0.30'f32, -boxBRot[2] * 5.8'f32)
      else:
        boxBVel[1] = cartVel[1]
        boxBPos[0] += cartDx
        boxBPos[2] += cartDz
        boxBVel[0] *= exp(-12.0'f32 * dt)
        boxBVel[2] *= exp(-12.0'f32 * dt)
        boxBRot[0] *= exp(-18.0'f32 * dt)
        boxBRot[2] *= exp(-18.0'f32 * dt)
        boxBAngVel = vec3(0.0'f32, 0.0'f32, 0.0'f32)

    # --- Advance All 8 Tools (staggered multi-bounce decay; 2 tools hop off onto cab floor!) ---
    for i in 0 ..< 8:
      let sp = ToolSpecs[i]
      tVel[i][1] += gEff * dt
      tPos[i] = tPos[i] + tVel[i] * dt
      tRot[i] = tRot[i] + tAngVel[i] * dt

      # Check if a floor-bound tool has cleared the front tray rim (+Z > cartPos.z + 0.255 m)
      if sp.dropsToFloor and tPos[i][2] > cartPos[2] + CartWidM * 0.5'f32 + 0.018'f32:
        tClearedLip[i] = true

      let supportY =
        if sp.dropsToFloor and tClearedLip[i]:
          0.0'f32
        elif sp.onUpperTray:
          curUpperTrayY
        else:
          curLowerTrayY

      # Keep tray-bound tools cleanly inside tray rim walls (and clear of Box A / Box B!)
      if not (sp.dropsToFloor and tClearedLip[i]):
        let xLo = cartPos[0] - CartLenM * 0.5'f32 + 0.075'f32
        let xHi = cartPos[0] + CartLenM * 0.5'f32 - 0.075'f32
        let zLo =
          if sp.onUpperTray: cartPos[2] + 0.068'f32
          else: cartPos[2] - CartWidM * 0.5'f32 + 0.075'f32
        let zHi = cartPos[2] + CartWidM * 0.5'f32 - 0.045'f32
        if tPos[i][0] < xLo:
          tPos[i][0] = xLo; tVel[i][0] = abs(tVel[i][0]) * 0.35'f32
        elif tPos[i][0] > xHi:
          tPos[i][0] = xHi; tVel[i][0] = -abs(tVel[i][0]) * 0.35'f32
        if tPos[i][2] < zLo:
          tPos[i][2] = zLo; tVel[i][2] = abs(tVel[i][2]) * 0.35'f32
        if (not sp.dropsToFloor) and tPos[i][2] > zHi:
          tPos[i][2] = zHi; tVel[i][2] = -abs(tVel[i][2]) * 0.35'f32
        # For lip-clearing tools, keep them cleanly above the rim top while crossing the lip zone
        if sp.dropsToFloor and tPos[i][2] > cartPos[2] + CartWidM * 0.5'f32 - 0.028'f32:
          let rimTopY = curUpperTrayY + CartRimHeightM + 0.008'f32
          if tPos[i][1] < rimTopY:
            tPos[i][1] = rimTopY
            if tVel[i][1] < 0.25'f32:
              tVel[i][1] = 0.45'f32 # Crisp metallic graze off the top lip bead!
              tPulse[i] = max(tPulse[i], 0.55'f32)
              tVel[i][2] = max(tVel[i][2], 0.52'f32)
      else:
        # Floor-skittering tools: keep clear of front cart face & cab walls
        let frontClearZ = cartPos[2] + CartWidM * 0.5'f32 + 0.035'f32
        if tPos[i][2] < frontClearZ:
          tPos[i][2] = frontClearZ
          tVel[i][2] = abs(tVel[i][2]) * 0.30'f32
        tPos[i][0] = clamp(tPos[i][0], -0.85'f32, 0.85'f32)
        tPos[i][2] = clamp(tPos[i][2], frontClearZ, 0.92'f32)

      # Support surface collision & multi-bounce restitution (with exact rotated AABB clearance!)
      let supportVy = if sp.dropsToFloor and tClearedLip[i]: 0.0'f32 else: cartVel[1]
      let minOriginY = minSupportOriginY(supportY, ToolLocalBoxes[i], tRot[i])
      if tPos[i][1] <= minOriginY:
        tPos[i][1] = minOriginY
        let relVy = tVel[i][1] - supportVy
        if relVy < -0.22'f32:
          tPulse[i] = clamp(-relVy / 2.2'f32, 0.18'f32, 1.0'f32)
          tVel[i][1] = supportVy + (-relVy) * sp.restitution
          let horizDamp = if sp.dropsToFloor and tClearedLip[i]: 0.72'f32 else: 0.52'f32
          tVel[i][0] *= horizDamp
          tVel[i][2] *= horizDamp
          # Realistic bounce spin kick + leveling torque toward resting flat
          tAngVel[i][0] = -tRot[i][0] * 5.5'f32 + (if (i and 1) == 0: 14.0'f32 else: -14.0'f32) * min(1.0'f32, -relVy * 0.4'f32)
          tAngVel[i][1] *= 0.62'f32
          tAngVel[i][2] = -tRot[i][2] * 5.5'f32 + (if (i and 2) == 0: -12.0'f32 else: 12.0'f32) * min(1.0'f32, -relVy * 0.4'f32)
        else:
          tVel[i][1] = supportVy
          if not (sp.dropsToFloor and tClearedLip[i]):
            tPos[i][0] += cartDx
            tPos[i][2] += cartDz
            tVel[i][0] *= exp(-10.0'f32 * dt)
            tVel[i][2] *= exp(-10.0'f32 * dt)
          else:
            # Skitter friction across steel cab floor
            tVel[i][0] *= exp(-4.8'f32 * dt)
            tVel[i][2] *= exp(-4.8'f32 * dt)
          # Oil can self-rights smoothly onto its heavy conical base; flat tools settle flat!
          tRot[i][0] *= exp(-16.0'f32 * dt)
          tRot[i][2] *= exp(-16.0'f32 * dt)
          tAngVel[i][0] *= exp(-18.0'f32 * dt)
          tAngVel[i][1] *= exp(-10.0'f32 * dt)
          tAngVel[i][2] *= exp(-18.0'f32 * dt)
          tPos[i][1] = max(tPos[i][1], minSupportOriginY(supportY, ToolLocalBoxes[i], tRot[i]))

  gBakedInit = true

func lerpBody(a, b: BodyState, u: float32): BodyState {.inline.} =
  BodyState(
    pos: lerp(a.pos, b.pos, u),
    rotDeg: lerp(a.rotDeg, b.rotDeg, u),
    velY: a.velY + (b.velY - a.velY) * u,
    impactPulse: max(a.impactPulse, b.impactPulse) * (1.0'f32 - 0.15'f32 * u),
  )

proc elevatorPhysicsAt*(tSec: float32): ElevatorState =
  ## Query exact pre-integrated 240 Hz coupled freefall/catch/bounce/pendulum state
  ## at any time `tSec` in `[0.0, 8.0]` seconds.
  bakeElevatorPhysics()
  let tClamped = clamp(tSec, 0.0'f32, ElevatorDurationSec)
  let fIdx = tClamped * float32(PhysHz)
  let i0 = clamp(int(floor(fIdx)), 0, PhysSteps)
  let i1 = min(i0 + 1, PhysSteps)
  let u = clamp(fIdx - float32(i0), 0.0'f32, 1.0'f32)
  if i0 == i1 or u <= 1e-6'f32:
    return gBaked[i0]
  let a = gBaked[i0]
  let b = gBaked[i1]
  result.shaftOffsetY = a.shaftOffsetY + (b.shaftOffsetY - a.shaftOffsetY) * u
  result.cabShudder = lerp(a.cabShudder, b.cabShudder, u)
  result.sparkIntensity = a.sparkIntensity + (b.sparkIntensity - a.sparkIntensity) * u
  result.bulbAngleX = a.bulbAngleX + (b.bulbAngleX - a.bulbAngleX) * u
  result.bulbAngleZ = a.bulbAngleZ + (b.bulbAngleZ - a.bulbAngleZ) * u
  result.bulbFlicker = a.bulbFlicker + (b.bulbFlicker - a.bulbFlicker) * u
  result.cart = lerpBody(a.cart, b.cart, u)
  result.boxA = lerpBody(a.boxA, b.boxA, u)
  result.boxB = lerpBody(a.boxB, b.boxB, u)
  result.boxALidDeg = a.boxALidDeg + (b.boxALidDeg - a.boxALidDeg) * u
  for i in 0 ..< 8:
    result.tools[i] = lerpBody(a.tools[i], b.tools[i], u)

# ---------------------------------------------------------------------------
# 8. Scene Assembly Emitters (`emitCartAndTools`, `emitHeroCartStatic`)
# ---------------------------------------------------------------------------

func bodyPose(origin: Vec3, b: BodyState, box: LocalBox, floorClampY = 0.0'f32): Pose {.inline.} =
  let p = origin + b.pos
  let minY = minSupportOriginY(floorClampY, box, b.rotDeg)
  let clampedY = max(p[1], minY)
  moveBy(p[0], clampedY, p[2]) *
    yawDeg(b.rotDeg[1]) * pitchDeg(b.rotDeg[0]) * rollDeg(b.rotDeg[2])

proc emitToolByIndex(art: var Sculpture, parent: Mount, idx: int, pose: Pose) =
  let m = getMaterials()
  case idx
  of 0: art.emitComboWrench(parent, "tool_0", pose, scaleFactor = 1.05'f32, fin = m.forgedChrome)
  of 1: art.emitComboWrench(parent, "tool_1", pose, scaleFactor = 0.84'f32, fin = m.brushedSteel)
  of 2: art.emitComboWrench(parent, "tool_2", pose, scaleFactor = 0.68'f32, fin = m.forgedChrome)
  of 3: art.emitBallPeenHammer(parent, "tool_3", pose)
  of 4: art.emitPipeWrench(parent, "tool_4", pose)
  of 5: art.emitBrassOilCan(parent, "tool_5", pose)
  of 6: art.emitFlutedDriver(parent, "tool_6", pose, isSocketDriver = false)
  of 7: art.emitFlutedDriver(parent, "tool_7", pose, isSocketDriver = true)
  else: discard

proc emitCartAndTools*(art: var Sculpture, st: ElevatorState,
                       cartOrigin = vec3(-0.22'f32, 0.0'f32, -0.18'f32)) =
  ## Emit the hero mechanic's cart (`cart.*`), battered toolboxes (`boxA.*`, `boxB.*`),
  ## and all 8 independent machined steel tools (`tool_0..tool_7`) at physics state `st`.
  let baseOrigin = cartOrigin + st.cabShudder * 0.35'f32
  # Clamp cart/floor contact cleanly to y >= 0.000 m even with micro-shudder
  let groundedOrigin = vec3(baseOrigin[0], max(0.0'f32, baseOrigin[1]), baseOrigin[2])
  let propsRoot = root()

  art.emitMechanicCart(propsRoot, "cart", bodyPose(groundedOrigin, st.cart, CartLocalBox, floorClampY = 0.0'f32))
  art.emitHeroToolboxA(propsRoot, "boxA", bodyPose(groundedOrigin, st.boxA, BoxALocalBox, floorClampY = 0.0'f32), st.boxALidDeg)
  art.emitSecondaryToolboxB(propsRoot, "boxB", bodyPose(groundedOrigin, st.boxB, BoxBLocalBox, floorClampY = 0.0'f32))
  for i in 0 ..< 8:
    art.emitToolByIndex(propsRoot, i, bodyPose(groundedOrigin, st.tools[i], ToolLocalBoxes[i], floorClampY = 0.0'f32))

proc emitHeroCartStatic*(art: var Sculpture) =
  ## Emit the hero mechanic's tool cart, toolboxes, and all 8 tools in their clean static
  ## LookDev resting pose centered at `(0, 0, 0)` with rubber casters strictly at `y = 0.000 m`!
  var st = elevatorPhysicsAt(0.0'f32)
  # Zero out descent roll/shudder so static turntable is perfectly centered at x = 0, y = 0, z = 0
  st.cabShudder = vec3(0.0'f32, 0.0'f32, 0.0'f32)
  st.cart.pos = vec3(0.0'f32, 0.0'f32, 0.0'f32)
  st.cart.rotDeg = vec3(0.0'f32, 0.0'f32, 0.0'f32)
  st.boxA.pos = BoxARestLocal
  st.boxA.rotDeg = vec3(0.0'f32, 0.0'f32, 0.0'f32)
  st.boxALidDeg = 0.0'f32
  st.boxB.pos = BoxBRestLocal
  st.boxB.rotDeg = vec3(0.0'f32, BoxBRestYawDeg, 0.0'f32)
  for i in 0 ..< 8:
    st.tools[i].pos = ToolSpecs[i].restLocal
    st.tools[i].rotDeg = vec3(0.0'f32, ToolSpecs[i].restYawDeg, 0.0'f32)
  emitCartAndTools(art, st, cartOrigin = vec3(0.0'f32, 0.0'f32, 0.0'f32))

# ---------------------------------------------------------------------------
# 9. 3D Motion-Arc Extraction for Stage-2 Greybox Playblast (`extractMotionArcs`)
# ---------------------------------------------------------------------------
func bulbWorldPos(st: ElevatorState): Vec3 =
  let rx = degToRad(st.bulbAngleX)
  let rz = degToRad(st.bulbAngleZ)
  # Spherical-small-angle consistent unit direction along hanging cord from BulbPivotCab
  let sx = sin(rz)
  let sz = -sin(rx)
  let sy = -sqrt(max(0.05'f32, 1.0'f32 - min(0.95'f32, sx * sx + sz * sz)))
  BulbPivotCab + vec3(sx, sy, sz) * BulbCordLenM

proc extractMotionArcs*(cartOrigin = vec3(-0.22'f32, 0.0'f32, -0.18'f32)): seq[seq[MotionArcPoint]] =
  ## Return 3D motion-arc tracks for Stage-2's playblast overlay:
  ## - Track 0: Hero Box A center (`t = 2.25..4.15 s`) with green contact pins on tray slams
  ## - Track 1: Ball-Peen Hammer `tool_3` (`t = 2.25..4.45 s`) with green contact pins on bounces
  ## - Track 2: Swinging Hanging Bulb (`t = 2.25..6.50 s`) with contact pin at safety-dog catch
  bakeElevatorPhysics()
  const sampleHz = 36
  const stepDt = 1.0'f32 / float32(sampleHz)

  var boxAArc: seq[MotionArcPoint]
  var hammerArc: seq[MotionArcPoint]
  var bulbArc: seq[MotionArcPoint]

  proc buildTrack(tStart, tEnd: float32, posFn: proc(st: ElevatorState): Vec3,
                  contactFn: proc(prev, cur: ElevatorState, t: float32): bool): seq[MotionArcPoint] =
    let n = int(round((tEnd - tStart) * float32(sampleHz)))
    result = newSeqOfCap[MotionArcPoint](n + 1)
    var prevSt = elevatorPhysicsAt(tStart)
    var prevPos = posFn(prevSt)
    for k in 0 .. n:
      let t = tStart + float32(k) * stepDt
      let st = elevatorPhysicsAt(t)
      let p = posFn(st)
      let spd = if k == 0: 0.0'f32 else: length(p - prevPos) / stepDt
      let isC = if k == 0: false else: contactFn(prevSt, st, t)
      result.add MotionArcPoint(pos: p, isContact: isC, speedMps: max(0.0'f32, spd))
      prevSt = st
      prevPos = p

  boxAArc = buildTrack(
    2.25'f32, 4.15'f32,
    proc(st: ElevatorState): Vec3 =
      cartOrigin + st.boxA.pos + vec3(0.0'f32, BoxAHeightM * 0.5'f32, 0.0'f32),
    proc(prev, cur: ElevatorState, t: float32): bool =
      discard t
      cur.boxA.impactPulse > 0.30'f32 and prev.boxA.impactPulse <= 0.30'f32
  )
  hammerArc = buildTrack(
    2.25'f32, 4.45'f32,
    proc(st: ElevatorState): Vec3 =
      cartOrigin + st.tools[3].pos + vec3(0.0'f32, 0.025'f32, 0.0'f32),
    proc(prev, cur: ElevatorState, t: float32): bool =
      discard t
      cur.tools[3].impactPulse > 0.25'f32 and prev.tools[3].impactPulse <= 0.25'f32
  )
  bulbArc = buildTrack(
    2.25'f32, 6.50'f32,
    proc(st: ElevatorState): Vec3 = bulbWorldPos(st),
    proc(prev, cur: ElevatorState, t: float32): bool =
      discard prev; discard cur
      abs(t - TCatchInstant) < stepDt * 0.6'f32
  )

  result = @[boxAArc, hammerArc, bulbArc]

# ---------------------------------------------------------------------------
# 10. Stage-1 Studio Pipeline Verification & LookDev Turntable Driver
# ---------------------------------------------------------------------------
when isMainModule:
  echo "=== Prompt #15 Builder 2: Cart Props, Physics QA & LookDev Turntable ==="

  # 1. Static asset geometry, grounding & triangle count audit
  var probe = Sculpture(tick: Tick(0))
  emitHeroCartStatic(probe)
  var minY = Inf.float32
  var maxY = -Inf.float32
  var minX = Inf.float32
  var maxX = -Inf.float32
  var minZ = Inf.float32
  var maxZ = -Inf.float32
  var totalTris = 0
  for p in probe.pieces:
    if p.mesh == nil: continue
    totalTris += p.mesh.triangles.len
    for v in p.mesh.vertices:
      let wp = apply(p.toWorld, v).rawVec3
      doAssert isFinite(wp), "Non-finite vertex in piece " & string(p.id)
      if wp[0] < minX: minX = wp[0]
      if wp[0] > maxX: maxX = wp[0]
      if wp[1] < minY: minY = wp[1]
      if wp[1] > maxY: maxY = wp[1]
      if wp[2] < minZ: minZ = wp[2]
      if wp[2] > maxZ: maxZ = wp[2]

  echo &"Static Hero Cart: pieces={probe.pieces.len}, triangles={totalTris}"
  echo &"Bounds: X=[{minX:.4f}, {maxX:.4f}] m, Y=[{minY:.4f}, {maxY:.4f}] m, Z=[{minZ:.4f}, {maxZ:.4f}] m"
  doAssert abs(minY) < 0.001'f32, &"Expected rubber casters strictly at y = 0.000 m, got minY = {minY}"

  # 2. Quantitative physics checks across all 192 frames + end frame (8.000 s)
  var globalMinY = Inf.float32
  var peakCartLift = 0.0'f32
  var peakBoxALift = 0.0'f32
  var peakBoxBLift = 0.0'f32
  var peakLidDeg = 0.0'f32
  var peakToolLift = 0.0'f32
  var peakBulbDeg = 0.0'f32
  var peakSpark = 0.0'f32
  var minFlicker = 1.0'f32
  var floorToolsCount = 0

  for f in 0 .. ElevatorFrameCount:
    let t = min(ElevatorDurationSec, float32(f) / float32(ElevatorFps))
    let st = elevatorPhysicsAt(t)
    doAssert isFinite(st.shaftOffsetY) and isFinite(st.cabShudder) and isFinite(st.sparkIntensity)
    doAssert isFinite(st.bulbAngleX) and isFinite(st.bulbAngleZ) and isFinite(st.bulbFlicker)
    doAssert isFinite(st.cart.pos) and isFinite(st.boxA.pos) and isFinite(st.boxB.pos)

    if st.cart.pos[1] < globalMinY: globalMinY = st.cart.pos[1]
    if st.boxA.pos[1] < globalMinY: globalMinY = st.boxA.pos[1]
    if st.boxB.pos[1] < globalMinY: globalMinY = st.boxB.pos[1]

    # Zero interpenetration between boxes and cart upper tray!
    let cartUpperY = st.cart.pos[1] + CartHeightM
    doAssert st.boxA.pos[1] >= cartUpperY - 0.001'f32,
      &"Box A penetrated cart tray at f={f}: boxAY={st.boxA.pos[1]:.4f} < trayY={cartUpperY:.4f}"
    doAssert st.boxB.pos[1] >= cartUpperY - 0.001'f32,
      &"Box B penetrated cart tray at f={f}: boxBY={st.boxB.pos[1]:.4f} < trayY={cartUpperY:.4f}"

    if st.cart.pos[1] > peakCartLift: peakCartLift = st.cart.pos[1]
    let liftA = st.boxA.pos[1] - CartHeightM
    let liftB = st.boxB.pos[1] - CartHeightM
    if liftA > peakBoxALift: peakBoxALift = liftA
    if liftB > peakBoxBLift: peakBoxBLift = liftB
    if st.boxALidDeg > peakLidDeg: peakLidDeg = st.boxALidDeg
    let bulbMag = hypot(st.bulbAngleX, st.bulbAngleZ)
    if bulbMag > peakBulbDeg: peakBulbDeg = bulbMag
    if st.sparkIntensity > peakSpark: peakSpark = st.sparkIntensity
    if st.bulbFlicker < minFlicker: minFlicker = st.bulbFlicker

    for i in 0 ..< 8:
      doAssert isFinite(st.tools[i].pos) and isFinite(st.tools[i].rotDeg)
      if st.tools[i].pos[1] < globalMinY: globalMinY = st.tools[i].pos[1]
      let restY = ToolSpecs[i].restLocal[1]
      let tLift = st.tools[i].pos[1] - restY
      if tLift > peakToolLift: peakToolLift = tLift

  let finalSt = elevatorPhysicsAt(ElevatorDurationSec)
  for i in 0 ..< 8:
    if finalSt.tools[i].pos[1] < 0.02'f32:
      inc floorToolsCount

  let dropStartY = elevatorPhysicsAt(TFreefallStart).shaftOffsetY
  let dropCatchY = elevatorPhysicsAt(TCatchInstant).shaftOffsetY
  let extraFreefallDrop = -(dropCatchY - dropStartY) - 0.75'f32 * (TCatchInstant - TFreefallStart)

  # Summarize cart slam/hop & bounce window timestamps
  var cartSlamT = -1.0'f32
  var cartHopPeakY = 0.0'f32
  var cartHopPeakT = -1.0'f32
  var lastBoxBounceT = -1.0'f32
  var lastToolBounceT = -1.0'f32
  for s in 0 .. PhysSteps:
    let t = float32(s) * (1.0'f32 / float32(PhysHz))
    let st = gBaked[s]
    if cartSlamT < 0.0'f32 and t > TCatchInstant and st.cart.impactPulse > 0.35'f32:
      cartSlamT = t
    if cartSlamT > 0.0'f32 and t > cartSlamT + 0.01'f32 and st.cart.pos[1] > cartHopPeakY:
      cartHopPeakY = st.cart.pos[1]
      cartHopPeakT = t
    if st.boxA.impactPulse > 0.15'f32 or st.boxB.impactPulse > 0.15'f32:
      lastBoxBounceT = t
    for i in 0 ..< 8:
      if st.tools[i].impactPulse > 0.15'f32:
        lastToolBounceT = t

  echo &"Physics QA (192 frames @ 24 fps, 240 Hz ODE):"
  echo &"  globalMinY        = {globalMinY:.5f} m (assert >= -0.001 m)"
  echo &"  extraFreefallDrop = {extraFreefallDrop:.4f} m (expected ~0.385 m)"
  echo &"  peakCartLift      = {peakCartLift:.4f} m, slamT={cartSlamT:.3f} s, hop={cartHopPeakY:.4f} m @ {cartHopPeakT:.3f} s"
  echo &"  peakBoxALift      = {peakBoxALift:.4f} m (lid peak = {peakLidDeg:.1f} deg), lastBoxBounceT={lastBoxBounceT:.3f} s"
  echo &"  peakBoxBLift      = {peakBoxBLift:.4f} m"
  echo &"  peakToolLift      = {peakToolLift:.4f} m (assert > 0.14 m), lastToolBounceT={lastToolBounceT:.3f} s"
  echo &"  peakBulbSwing     = {peakBulbDeg:.2f} deg (assert > 35 deg)"
  echo &"  peakSpark         = {peakSpark:.3f}, minBulbFlicker = {minFlicker:.3f}"
  echo &"  finalCartPos      = ({finalSt.cart.pos[0]:.4f}, {finalSt.cart.pos[1]:.4f}, {finalSt.cart.pos[2]:.4f}) m"
  echo &"  toolsOnCabFloor   = {floorToolsCount} (expected 2)"

  doAssert globalMinY >= -0.001'f32, &"minY violation: {globalMinY}"
  doAssert peakBoxALift > 0.14'f32, &"Peak Box A lift too small: {peakBoxALift}"
  doAssert peakToolLift > 0.14'f32, &"Peak tool lift too small: {peakToolLift}"
  doAssert peakBulbDeg > 35.0'f32, &"Peak bulb swing too small: {peakBulbDeg}"
  doAssert floorToolsCount == 2, &"Expected 2 tools to bounce onto cab floor, got {floorToolsCount}"

  # Full 192-frame emitted world-vertex floor audit (checks EVERY vertex of cart, boxes, and all 8 tools!)
  var worstWorldMinY = Inf.float32
  var worstFrame = -1
  var worstPiece = ""
  for f in 0 ..< ElevatorFrameCount:
    let t = float32(f) / float32(ElevatorFps)
    let st = elevatorPhysicsAt(t)
    var frameArt = Sculpture(tick: Tick(f * (48000 div ElevatorFps)))
    emitCartAndTools(frameArt, st)
    for p in frameArt.pieces:
      if p.mesh == nil: continue
      for v in p.mesh.vertices:
        let wp = apply(p.toWorld, v).rawVec3
        if wp[1] < worstWorldMinY:
          worstWorldMinY = wp[1]
          worstFrame = f
          worstPiece = string(p.id)
  echo &"  worldVertexMinY (all 192 frames) = {worstWorldMinY:.5f} m (worst piece={worstPiece} @ f={worstFrame})"
  doAssert worstWorldMinY >= -0.001'f32,
    &"BELOW_FLOOR vertex violation: {worstPiece} at frame {worstFrame} has minY = {worstWorldMinY:.5f} m"

  # Verify extractMotionArcs produces clean finite tracks with contact pins
  let arcs = extractMotionArcs()
  doAssert arcs.len == 3
  for idx, arc in arcs:
    var contacts = 0
    for pt in arc:
      doAssert isFinite(pt.pos) and isFinite(pt.speedMps) and pt.speedMps >= 0.0'f32
      if pt.isContact: inc contacts
    echo &"  motionArc[{idx}]: points={arc.len}, contacts={contacts}"
    doAssert arc.len >= 40 and contacts >= 1

  if paramCount() > 0 and paramStr(1) == "--qa-only":
    echo "QA-only mode complete (zero BELOW_FLOOR violations across all 192 frames)."
    quit(0)

  # 3. Render Standardized VFX LookDev Turntable (4 angles x 3 rigs, 512x384, 4 spp OIDN + LIN1)
  let outDir = "build/freight_elevator/turntable"
  createDir(outDir)
  echo &"Rendering Standardized VFX LookDev Turntable -> {outDir} ..."
  let tt = renderTurntable(
    assetName = "freight_elevator_hero_cart",
    emitAsset = emitHeroCartStatic,
    outDir = outDir,
    anglesDeg = [0.0'f32, 90.0'f32, 180.0'f32, 270.0'f32],
    rigs = [ttOvercast, ttGoldenRake, ttNightKey],
    width = 512,
    height = 384,
    samples = 4,
    writeLinear = true,
  )
  echo &"Turntable complete: {tt.frames.len} frames, {tt.linearFiles.len} linear buffers in {tt.elapsedMs:.1f} ms"
  echo &"Measured turntable assetHeightM={tt.assetHeightM:.4f} m, assetRadiusM={tt.assetRadiusM:.4f} m"
