## Vintage Freight Elevator Cab & Scrolling Weathered Brick Shaft (`examples/freight_elevator/shaft_set.nim`).
##
## Builder 1 set module for Prompt #15 ("Freight Elevator Drop").
## Cab-local coordinate contract (shared with `cart_props.nim`):
## - Interior cab floor top surface: exact `y = 0.000 m`.
## - Interior cab span: `x in [-1.35 .. +1.35] m`, `z in [-1.35 .. +1.35] m`, ceiling at `y = 2.75 m`.
## - Front wall (`z = +1.35 m`): open camera-side (with high overhead header beam) so low 21:9 cinema
##   cameras at `z = +1.15 .. +2.10 m` have 100% unobstructed sightlines through the cage to the brick shaft.
## - Swinging bare filament cage-bulb hangs from `BulbAnchor = (0.0, 2.72, -0.05)` with cord `0.62 m`,
##   driving physically motivated tungsten chiaroscuro shadows through the steel cage bars across
##   the scrolling Victorian brick elevator shaft.
##
## Compile & run standalone scout verification:
##   nim c -r -d:release --threads:on --nimcache:build/ci_tmp/shaft_set examples/freight_elevator/shaft_set.nim

import std/[math, os, strutils, json, times, monotimes, osproc]
import ../../src/sculpt/[
  api, forms, asset_craft, mech_kit, industrial, palette,
  studio, atmosphere, surface, compose, preflight, effects, director
]
import ../../src/sculpt/denoise as oidn

# ---------------------------------------------------------------------------
# 1. Shared Architectural Coordinate Contract
# ---------------------------------------------------------------------------

const
  CabHalfWidth* = 1.35'f32
  CabCeilingY* = 2.75'f32
  BulbAnchor* = vec3(0.0'f32, 2.72'f32, -0.05'f32)
  BulbCordLen* = 0.62'f32

  WainscotTopY = 0.92'f32
  CageTopY = 2.65'f32
  ShaftHalfSpan = 1.85'f32
  GuideRailX = 1.50'f32
  GuideRailZ = -0.05'f32
  SafetyDogX = 1.44'f32
  SafetyDogY = 0.15'f32
  # Exact integer multiple of brick course height (48 * 0.075 m = 3.600 m)
  ShaftFloorPitch = 3.60'f32

func hash01(n: uint32): float32 {.inline.} =
  var x = n
  x = (x xor 61'u32) xor (x shr 16)
  x = x + (x shl 3)
  x = x xor (x shr 4)
  x = x * 0x27d4eb2d'u32
  x = x xor (x shr 15)
  float32(x and 0x00ff_ffff'u32) * (1.0'f32 / 16777216.0'f32)

# ---------------------------------------------------------------------------
# 2. Calibrated Vintage Industrial `dualSurface` Materials (CPU + GPU)
# ---------------------------------------------------------------------------

# Weathered steel diamond-treadplate & planked deck for cab floor (`y = 0.000 m`).
# Local coordinates are in true metres (`x, z in [-1.42 .. +1.42]`).
dualSurface elevatorDeckDual:
  let d1 = abs(sin((x + z) * 58.0))
  let d2 = abs(sin((x - z) * 58.0))
  let tread = ease(0.80, 0.95, max(d1, d2))
  let plankSeam = 1.0 - ease(0.0, 0.018, abs(sin(x * 7.85)))
  let traffic = 1.0 - ease(0.25, 1.28, sqrt(x * x + (z + 0.05) * (z + 0.05)))
  let rustNoise = noise(2.8 * x, 3.1 * y, 2.8 * z) + 0.45 * noise(11.5 * x, 9.0 * y, 11.5 * z)
  let edgeBand = ease(0.82, 1.34, max(abs(x), abs(z)))
  let rust = clamp(ease(0.50, 0.88, rustNoise + 0.48 * edgeBand + 0.35 * plankSeam - 0.28 * traffic), 0.0, 0.92)
  let oilField = noise(1.7 * x + 2.1, 2.0 * y, 1.9 * z - 1.4) + 0.38 * noise(6.5 * x, 4.0 * y, 6.5 * z)
  let oil = ease(0.54, 0.80, oilField) * (1.0 - 0.65 * rust)
  let scuff = noise(26.0 * x + 4.0 * z, 10.0 * y, 14.0 * z)
  let bareSteel = clamp((0.36 * traffic + 0.32 * tread + 0.16 * scuff) * (1.0 - rust), 0.0, 0.88)
  let grit = noise(68.0 * x, 42.0 * y, 68.0 * z)
  let darkMul = (1.0 - 0.56 * oil) * (1.0 - 0.68 * plankSeam) * (0.86 + 0.20 * grit)
  red = (red * (1.0 - 0.42 * rust) + 0.088 * rust + 0.105 * bareSteel) * darkMul
  green = (green * (1.0 - 0.55 * rust) + 0.032 * rust + 0.108 * bareSteel) * darkMul
  blue = (blue * (1.0 - 0.66 * rust) + 0.014 * rust + 0.114 * bareSteel) * darkMul
  metal = clamp(metal * (1.0 - 0.84 * rust) * (1.0 - 0.45 * oil) + 0.32 * bareSteel, 0.08, 0.94)
  roughness = clamp(roughness + 0.34 * rust - 0.18 * bareSteel - 0.14 * oil + 0.09 * grit, 0.18, 0.88)
  coat = clamp(0.14 + 0.72 * oil + 0.10 * bareSteel * (1.0 - rust), 0.0, 0.90)
  coatRoughness = clamp(0.24 - 0.14 * oil + 0.08 * grit, 0.07, 0.38)

# Soot-stained Victorian red-brown masonry brick shaft with running-bond mortar,
# water seepage streaks, kiln-darkened clinker bricks, and peeling dirty limewash.
# Evaluates in true metres in the scrolling shaft wall's local frame (horizontal = x + z).
dualSurface brickShaftDual:
  let hCoord = x + z
  let courseH = 0.075
  let brickW = 0.235
  let rowIdx = floor(y / courseH)
  let fy = (y / courseH) - rowIdx
  let oddRow = rowIdx - 2.0 * floor(rowIdx * 0.5)
  let colRaw = (hCoord / brickW) + 0.5 * oddRow
  let colIdx = floor(colRaw)
  let fx = colRaw - colIdx
  let mortarY = 1.0 - ease(0.06, 0.15, min(fy, 1.0 - fy))
  let mortarX = 1.0 - ease(0.03, 0.08, min(fx, 1.0 - fx))
  let mortar = clamp(max(mortarY, mortarX), 0.0, 1.0)
  let brickVar = noise(colIdx * 1.73 + 0.31, rowIdx * 2.17 + 0.47, 1.13)
  let brickTint = noise(colIdx * 3.11 + 4.2, rowIdx * 1.37 - 2.1, 2.71)
  let grain = noise(38.0 * hCoord, 44.0 * y, 38.0 * z)
  let seep = noise(2.6 * hCoord, 0.34 * y, 2.6 * z) + 0.36 * noise(11.0 * hCoord, 1.2 * y, 11.0 * z)
  let damp = ease(0.56, 0.86, seep)
  let soot = ease(0.35, 0.88, noise(0.85 * hCoord, 0.55 * y, 0.85 * z) + 0.40 * damp)
  let lime = ease(0.72, 0.90, noise(1.4 * hCoord + 5.0, 1.1 * y - 3.0, 1.4 * z) + 0.20 * grain) * (1.0 - 0.65 * soot)
  let shade = (0.64 + 0.62 * brickVar + 0.18 * grain) * (1.0 - 0.52 * soot) * (1.0 - 0.35 * damp)
  let bR = clamp((0.185 + 0.075 * brickTint) * shade, 0.020, 0.34)
  let bG = clamp((0.062 + 0.024 * brickTint) * shade, 0.008, 0.13)
  let bB = clamp((0.038 + 0.014 * brickTint) * shade, 0.005, 0.08)
  let lR = bR * (1.0 - 0.58 * lime) + 0.22 * lime
  let lG = bG * (1.0 - 0.58 * lime) + 0.205 * lime
  let lB = bB * (1.0 - 0.58 * lime) + 0.182 * lime
  let mShade = (0.58 + 0.36 * grain) * (1.0 - 0.48 * soot)
  red = lR * (1.0 - mortar) + 0.048 * mShade * mortar
  green = lG * (1.0 - mortar) + 0.044 * mShade * mortar
  blue = lB * (1.0 - mortar) + 0.039 * mShade * mortar
  metal = 0.0
  roughness = clamp(0.86 - 0.34 * damp * (1.0 - mortar) + 0.08 * mortar + 0.06 * grain, 0.34, 0.96)
  coat = 0.28 * damp * (1.0 - mortar)
  coatRoughness = 0.18 + 0.12 * grain

# Grimy industrial shaft concrete with water-stain drips & aggregate spalling.
dualSurface shaftConcreteDual:
  let coarse = noise(3.2 * x, 3.2 * y, 3.2 * z) + 0.42 * noise(14.0 * x, 14.0 * y, 14.0 * z)
  let streak = ease(0.45, 0.85, noise(7.5 * x, 0.9 * y, 7.5 * z))
  let fine = noise(62.0 * x, 62.0 * y, 62.0 * z)
  let grime = (0.68 + 0.32 * coarse + 0.14 * fine) * (1.0 - 0.46 * streak)
  red = clamp(red * grime, 0.015, 0.35)
  green = clamp(green * grime, 0.015, 0.34)
  blue = clamp(blue * grime, 0.015, 0.33)
  roughness = clamp(0.84 + 0.10 * fine - 0.18 * streak, 0.56, 0.96)
  metal = 0.0

# Greased dark steel for guide rails, cage bars, and structural crosshead beams.
dualSurface oiledSteelDual:
  let grain = noise(8.0 * x, 85.0 * y, 8.0 * z)
  let streak = ease(0.38, 0.82, noise(5.5 * x, 1.4 * y, 5.5 * z) + 0.30 * grain)
  let rust = ease(0.68, 0.90, noise(4.2 * x + 1.3, 4.2 * y, 4.2 * z - 0.9))
  let tone = (0.80 + 0.24 * grain) * (1.0 - 0.44 * streak)
  red = clamp(red * tone + 0.065 * rust, 0.015, 0.45)
  green = clamp(green * tone + 0.022 * rust, 0.015, 0.45)
  blue = clamp(blue * tone + 0.008 * rust, 0.015, 0.45)
  metal = clamp(metal * (1.0 - 0.72 * rust) * (1.0 - 0.22 * streak), 0.12, 0.95)
  roughness = clamp(roughness + 0.24 * rust - 0.14 * streak + 0.06 * grain, 0.14, 0.82)
  coat = clamp(0.18 + 0.58 * streak * (1.0 - rust), 0.0, 0.82)
  coatRoughness = 0.14 + 0.08 * grain

# Braided black-brown vintage cloth cord weave.
dualSurface clothCordDual:
  let weave = 0.5 + 0.5 * sin(y * 320.0 + (x + z) * 260.0)
  let fuzz = noise(140.0 * x, 140.0 * y, 140.0 * z)
  let g = 0.72 + 0.34 * weave + 0.16 * fuzz
  red = clamp(red * g, 0.008, 0.18)
  green = clamp(green * g, 0.007, 0.16)
  blue = clamp(blue * g, 0.006, 0.14)
  roughness = clamp(0.84 + 0.10 * fuzz, 0.72, 0.96)
  metal = 0.0

# ---------------------------------------------------------------------------
# 3. Material Palette Helpers
# ---------------------------------------------------------------------------

func oliveWainscotFinish(): Finish =
  ## Dark industrial olive-charcoal painted steel with chipped bare-metal edges.
  enamel(
    vec3(0.044'f32, 0.056'f32, 0.043'f32),
    metal = 0.26'f32,
    roughness = 0.44'f32,
    coat = 0.46'f32,
    coatRoughness = 0.24'f32,
  ).chippedPaint

func oiledCageSteel(): Finish =
  ## Dark greased wrought iron for cage bars, straps, and crosshead I-beam.
  enamel(
    vec3(0.072'f32, 0.078'f32, 0.084'f32),
    metal = 0.90'f32,
    roughness = 0.34'f32,
  ).withSurface(oiledSteelDual)

func greasedGuideRailSteel(): Finish =
  ## Machined vertical steel T-guide rail with bright wiped running faces & dark oil film.
  enamel(
    vec3(0.22'f32, 0.23'f32, 0.24'f32),
    metal = 0.94'f32,
    roughness = 0.22'f32,
  ).withSurface(oiledSteelDual)

func hoistCableSteel(): Finish =
  enamel(
    vec3(0.14'f32, 0.145'f32, 0.15'f32),
    metal = 0.92'f32,
    roughness = 0.32'f32,
  ).brushedStock

func elevatorDeckFinish(): Finish =
  enamel(
    vec3(0.082'f32, 0.085'f32, 0.088'f32),
    metal = 0.78'f32,
    roughness = 0.46'f32,
  ).withSurface(elevatorDeckDual)

func brickShaftFinish(): Finish =
  enamel(
    vec3(0.16'f32, 0.06'f32, 0.036'f32),
    metal = 0.0'f32,
    roughness = 0.86'f32,
  ).withSurface(brickShaftDual)

func shaftConcreteFinish(): Finish =
  enamel(
    vec3(0.12'f32, 0.118'f32, 0.112'f32),
    metal = 0.0'f32,
    roughness = 0.86'f32,
  ).withSurface(shaftConcreteDual)

func weatheredPorcelain(): Finish =
  enamel(
    vec3(0.58'f32, 0.54'f32, 0.47'f32),
    metal = 0.0'f32,
    roughness = 0.20'f32,
    coat = 0.88'f32,
    coatRoughness = 0.08'f32,
  ).sandCast

func emergencyRedFinish(): Finish =
  enamel(
    vec3(0.42'f32, 0.025'f32, 0.018'f32),
    metal = 0.08'f32,
    roughness = 0.28'f32,
    coat = 0.82'f32,
    coatRoughness = 0.12'f32,
  ).chippedPaint

func hazardYellowFinish(): Finish =
  enamel(
    vec3(0.44'f32, 0.29'f32, 0.022'f32),
    metal = 0.10'f32,
    roughness = 0.42'f32,
  ).chippedPaint

func darkBakeliteFinish(): Finish =
  enamel(
    vec3(0.032'f32, 0.022'f32, 0.018'f32),
    metal = 0.02'f32,
    roughness = 0.26'f32,
    coat = 0.72'f32,
    coatRoughness = 0.14'f32,
  ).sandCast

func braidedCordFinish(): Finish =
  enamel(
    vec3(0.042'f32, 0.034'f32, 0.026'f32),
    metal = 0.0'f32,
    roughness = 0.88'f32,
  ).withSurface(clothCordDual)

# ---------------------------------------------------------------------------
# 4. Pendulum Kinematics & Bulb World Position
# ---------------------------------------------------------------------------

func bulbPendulumPose*(angleX, angleZ: float32): Pose =
  ## Rigid transform from bulb-pendulum local frame (origin at `BulbAnchor`, hanging along `-Y`)
  ## to cab-local world coordinates. `angleX` and `angleZ` are in radians.
  moveBy(BulbAnchor[0], BulbAnchor[1], BulbAnchor[2]) *
    pitch(radians(angleX)) * roll(radians(angleZ))

proc bulbWorldPos*(angleX, angleZ: float32): Vec3 =
  ## Exact cab-local world position of the swinging bare bulb filament center.
  ## Guaranteed to match the emitted filament mesh to sub-millimetre accuracy.
  apply(bulbPendulumPose(angleX, angleZ), localPoint(0.0'f32, -BulbCordLen, 0.0'f32)).rawVec3

# ---------------------------------------------------------------------------
# 5. Cached Procedural Geometry Assets
# ---------------------------------------------------------------------------

type
  ElevatorAssetCache = object
    ready: bool
    plate: Mesh
    deckSlab: Mesh
    deckTrimX: Mesh
    deckTrimZ: Mesh
    cornerPost: Mesh
    cageBar: Mesh
    cageStrapRear: Mesh
    cageStrapSide: Mesh
    latticeBar: Mesh
    ceilingBar: Mesh
    shaftRearWall: Mesh
    shaftSideWall: Mesh
    shaftFrontBaffle: Mesh
    concreteLedgeRear: Mesh
    concreteLedgeSide: Mesh
    railStem: Mesh
    railFlange: Mesh
    railBracket: Mesh
    hoistCable: Mesh
    counterCable: Mesh
    cordMesh: Mesh
    porcelainSocket: Mesh
    brassScrewCap: Mesh
    bulbGlass: Mesh
    filamentLoop: Mesh
    guardRib: Mesh
    guardCollar: Mesh
    guardMidRing: Mesh
    guardBotRing: Mesh
    leverGrip: Mesh

var gCache: ElevatorAssetCache

proc ensureAssets() =
  if gCache.ready: return
  gCache.ready = true

  gCache.plate = assemblyPlate(bevel = 0.042'f32, segments = 1)
  # True-metre deck slab: top surface sits at local y = +0.070 -> placed at y = -0.070 => exact y = 0.000 m!
  gCache.deckSlab = blockMesh(vec3(2.84'f32, 0.14'f32, 2.84'f32), metres(0.006'f32), segments = 1)
  gCache.deckTrimX = blockMesh(vec3(2.78'f32, 0.048'f32, 0.048'f32), metres(0.005'f32), segments = 1)
  gCache.deckTrimZ = blockMesh(vec3(0.048'f32, 0.048'f32, 2.78'f32), metres(0.005'f32), segments = 1)
  gCache.cornerPost = blockMesh(vec3(0.078'f32, 2.86'f32, 0.078'f32), metres(0.007'f32), segments = 1)

  # Crisp steel cage bars (1.8 cm x 2.2 cm) that slice light cleanly onto brick shaft
  let barH = CageTopY - WainscotTopY
  gCache.cageBar = blockMesh(vec3(0.018'f32, barH, 0.022'f32), metres(0.0022'f32), segments = 1)
  gCache.cageStrapRear = blockMesh(vec3(2.74'f32, 0.038'f32, 0.012'f32), metres(0.002'f32), segments = 1)
  gCache.cageStrapSide = blockMesh(vec3(0.012'f32, 0.038'f32, 2.74'f32), metres(0.002'f32), segments = 1)
  gCache.latticeBar = blockMesh(vec3(0.013'f32, 0.44'f32, 0.010'f32), metres(0.0015'f32), segments = 1)
  gCache.ceilingBar = blockMesh(vec3(2.72'f32, 0.020'f32, 0.022'f32), metres(0.002'f32), segments = 1)

  # True-metre brick shaft walls (height = 18.0 m = 5 * ShaftFloorPitch = 240 brick courses)
  # Width covers the full interior span plus corner overlap so zero gaps appear.
  gCache.shaftRearWall = blockMesh(vec3(4.20'f32, 18.0'f32, 0.24'f32), metres(0.004'f32), segments = 1)
  gCache.shaftSideWall = blockMesh(vec3(0.24'f32, 18.0'f32, 5.10'f32), metres(0.004'f32), segments = 1)
  gCache.shaftFrontBaffle = blockMesh(vec3(4.20'f32, 18.0'f32, 0.24'f32), metres(0.004'f32), segments = 1)

  gCache.concreteLedgeRear = blockMesh(vec3(3.74'f32, 0.24'f32, 0.22'f32), metres(0.012'f32), segments = 1)
  gCache.concreteLedgeSide = blockMesh(vec3(0.22'f32, 0.24'f32, 4.50'f32), metres(0.012'f32), segments = 1)

  # Continuous greased T-section guide rail (y in [-8..+10] -> height 18 m)
  gCache.railFlange = blockMesh(vec3(0.024'f32, 18.0'f32, 0.125'f32), metres(0.003'f32), segments = 1)
  gCache.railStem = blockMesh(vec3(0.088'f32, 18.0'f32, 0.024'f32), metres(0.003'f32), segments = 1)
  gCache.railBracket = blockMesh(vec3(0.30'f32, 0.10'f32, 0.18'f32), metres(0.006'f32), segments = 1)

  # Braided steel hoist & counterweight cables
  let hoistCurve: Curve = proc(t: float32): Point[Local] =
    localPoint(0.0'f32, t * 7.2'f32, 0.0'f32)
  gCache.hoistCable = braidedCableMesh(hoistCurve, cableRadius = 0.011'f32, twists = 32.0'f32, steps = 40, sides = 8)

  let counterCurve: Curve = proc(t: float32): Point[Local] =
    localPoint(0.0'f32, -5.5'f32 + t * 15.5'f32, 0.0'f32)
  gCache.counterCable = braidedCableMesh(counterCurve, cableRadius = 0.009'f32, twists = 48.0'f32, steps = 44, sides = 8)

  # Hanging braided cloth power cord (starts cleanly below J-box collar at y = -0.032 down to socket top)
  let cordTop = -0.032'f32
  let cordBottom = -(BulbCordLen - 0.118'f32)
  let cordCurve: Curve = proc(t: float32): Point[Local] =
    # Very slight organic s-curve kink from old braided fabric cord
    let bend = sin(t * float32(PI)) * 0.0035'f32
    let y = cordTop + t * (cordBottom - cordTop)
    localPoint(bend, y, bend * 0.5'f32)
  gCache.cordMesh = braidedCableMesh(cordCurve, cableRadius = 0.0056'f32, twists = 16.0'f32, steps = 28, sides = 8)

  # Turned glazed porcelain socket + brass cap collar (centered along local -Y above bulb)
  gCache.porcelainSocket = revolve(@[
    (0.000'f32,  0.038'f32),
    (0.014'f32,  0.038'f32),
    (0.018'f32,  0.028'f32),
    (0.023'f32,  0.014'f32),
    (0.025'f32, -0.006'f32),
    (0.022'f32, -0.022'f32),
    (0.026'f32, -0.032'f32),
    (0.020'f32, -0.038'f32),
    (0.000'f32, -0.038'f32),
  ], sides = 24)

  gCache.brassScrewCap = revolve(@[
    (0.000'f32,  0.014'f32),
    (0.019'f32,  0.014'f32),
    (0.021'f32,  0.004'f32),
    (0.020'f32, -0.012'f32),
    (0.017'f32, -0.016'f32),
    (0.000'f32, -0.016'f32),
  ], sides = 24)

  # Edison pear-shaped clear glass bulb envelope (max radius 0.033 m < pointLight radius 0.042 m!)
  gCache.bulbGlass = revolve(@[
    (0.000'f32,  0.046'f32),
    (0.016'f32,  0.044'f32),
    (0.018'f32,  0.032'f32),
    (0.027'f32,  0.016'f32),
    (0.033'f32, -0.004'f32),
    (0.031'f32, -0.022'f32),
    (0.022'f32, -0.038'f32),
    (0.010'f32, -0.046'f32),
    (0.000'f32, -0.048'f32),
  ], sides = 28)

  # Glowing hairpin tungsten filament inside the bulb
  let filCurve: Curve = proc(t: float32): Point[Local] =
    let u = t * 2.0'f32 - 1.0'f32 # -1 .. +1
    let x = sin(u * float32(PI) * 1.5'f32) * 0.0095'f32
    let y = 0.018'f32 - (1.0'f32 - u * u) * 0.036'f32
    let z = cos(u * float32(PI) * 1.5'f32) * 0.0065'f32
    localPoint(x, y, z)
  gCache.filamentLoop = sweep(filCurve, radius = 0.0020'f32, steps = 28, sides = 8)

  # Curved wire rib for the vintage brass/steel bulb guard cage (radius 0.064 m > pointLight radius 0.042 m!)
  # Open-bottom ring (`r = 0.036 m`) lets direct pool of warm light pour cleanly onto the cab floor & cart below!
  let ribCurve: Curve = proc(t: float32): Point[Local] =
    let r =
      if t < 0.12'f32: 0.028'f32 + (t / 0.12'f32) * 0.032'f32
      else: 0.036'f32 + 0.028'f32 * sin(clamp(0.35'f32 + t * 2.45'f32, 0.0'f32, float32(PI)))
    let y = 0.056'f32 - t * 0.130'f32
    localPoint(max(0.028'f32, r), y, 0.0'f32)
  gCache.guardRib = sweep(ribCurve, radius = 0.0017'f32, steps = 18, sides = 6)
  gCache.guardCollar = torus(0.029'f32, 0.0036'f32, sides = 24, slices = 8)
  gCache.guardMidRing = torus(0.063'f32, 0.0018'f32, sides = 28, slices = 8)
  gCache.guardBotRing = torus(0.036'f32, 0.0017'f32, sides = 24, slices = 8)

  # Turned bakelite grip for the brass control lever
  gCache.leverGrip = revolve(@[
    (0.000'f32, 0.000'f32),
    (0.010'f32, 0.004'f32),
    (0.015'f32, 0.032'f32),
    (0.018'f32, 0.068'f32),
    (0.016'f32, 0.095'f32),
    (0.009'f32, 0.106'f32),
    (0.000'f32, 0.108'f32),
  ], sides = 18)

# ---------------------------------------------------------------------------
# 6. Modular Assembly Emitters
# ---------------------------------------------------------------------------

proc emitCabFloorAndUnderframe(art: var Sculpture, cab: Mount) =
  let deckMat = elevatorDeckFinish()
  let iron = castIron()
  let steel = oiledCageSteel()

  # Main diamond-treadplate steel deck: top surface at exact y = 0.000 m!
  art.put(cab, "floor_deck", gCache.deckSlab, deckMat, moveBy(0.0'f32, -0.070'f32, 0.0'f32))

  # Perimeter steel threshold / base angle-iron strips (flush with y = 0.000 m, outside interior [-1.31..1.31])
  art.put(cab, "floor_trim_rear", gCache.deckTrimX, iron, moveBy(0.0'f32, -0.024'f32, -1.365'f32))
  art.put(cab, "floor_trim_front", gCache.deckTrimX, steel, moveBy(0.0'f32, -0.024'f32, 1.385'f32))
  art.put(cab, "floor_trim_left", gCache.deckTrimZ, iron, moveBy(-1.365'f32, -0.024'f32, 0.0'f32))
  art.put(cab, "floor_trim_right", gCache.deckTrimZ, iron, moveBy(1.365'f32, -0.024'f32, 0.0'f32))

  # Heavy under-cab structural steel I-beams (visible if camera dips low or peers down front sill)
  for idx, zOff in [-1.10'f32, -0.05'f32, 1.10'f32]:
    art.put(cab, "under_beam_" & $idx, gCache.plate, iron,
            moveBy(0.0'f32, -0.22'f32, zOff) * stretch(2.88'f32, 0.16'f32, 0.12'f32))

proc emitCabWallsAndCage(art: var Sculpture, cab: Mount) =
  let wainscot = oliveWainscotFinish()
  let iron = castIron()
  let steel = oiledCageSteel()
  let brass = agedBrass()

  # Four heavy corner steel structural posts
  for ix, sx in [-1.0'f32, 1.0'f32]:
    for iz, sz in [-1.0'f32, 1.0'f32]:
      art.put(cab, "corner_post_" & $ix & "_" & $iz, gCache.cornerPost, iron,
              moveBy(sx * 1.385'f32, 1.39'f32, sz * 1.385'f32))

  # --- Lower Riveted Cast-Iron / Olive-Steel Wainscot (y = 0.00 .. 0.92 m) ---
  # Rear wall (`z = -1.35 m` inner face): 3 segmented beveled `assemblyPlate` panels
  for b in 0 ..< 3:
    let cx = -0.90'f32 + float32(b) * 0.90'f32
    art.put(cab, "rear_wainscot_" & $b, gCache.plate, wainscot,
            moveBy(cx, WainscotTopY * 0.5'f32, -1.375'f32) * stretch(0.885'f32, WainscotTopY, 0.050'f32))
  # Rear horizontal rub-rail & top waist cap
  art.put(cab, "rear_waist_cap", gCache.plate, iron,
          moveBy(0.0'f32, WainscotTopY, -1.355'f32) * stretch(2.76'f32, 0.056'f32, 0.072'f32))
  art.put(cab, "rear_rub_rail", gCache.plate, steel,
          moveBy(0.0'f32, 0.46'f32, -1.342'f32) * stretch(2.68'f32, 0.075'f32, 0.028'f32))
  art.put(cab, "rear_kick_strip", gCache.plate, iron,
          moveBy(0.0'f32, 0.065'f32, -1.346'f32) * stretch(2.70'f32, 0.13'f32, 0.024'f32))

  # Rear wainscot vertical ribs & rivet rows (`mech_kit`)
  emitRibArray(art, cab, "rear_ribs",
               moveBy(0.0'f32, 0.46'f32, -1.350'f32),
               span = 2.52'f32, height = 0.78'f32, ribCount = 7,
               thickness = 0.022'f32, depth = 0.014'f32, finish = steel)
  emitBoltRow(art, cab, "rear_waist_bolts",
              vec3(-1.26'f32, WainscotTopY, -1.318'f32),
              vec3(1.26'f32, WainscotTopY, -1.318'f32),
              vec3(0.0'f32, 0.0'f32, 1.0'f32),
              count = 15, radius = 0.0085'f32, height = 0.006'f32, finish = steel)
  emitBoltRow(art, cab, "rear_kick_bolts",
              vec3(-1.24'f32, 0.085'f32, -1.333'f32),
              vec3(1.24'f32, 0.085'f32, -1.333'f32),
              vec3(0.0'f32, 0.0'f32, 1.0'f32),
              count = 13, radius = 0.008'f32, height = 0.0055'f32, finish = steel)

  # Brass industrial capacity plaque centered below rear waist cap
  let plaqueMount = cab.child("rear_plaque", moveBy(0.0'f32, 0.79'f32, -1.338'f32))
  art.put(plaqueMount, "plate", gCache.plate, brass, stretch(0.28'f32, 0.085'f32, 0.010'f32))
  stampNumber(art, plaqueMount.child("cap_num", moveBy(0.0'f32, 0.0'f32, 0.007'f32)), 4000, 0.044'f32, iron)

  # Left & right side walls (`x = ±1.35 m` inner face): 3 segmented wainscot bays with lower
  # brake-inspection vent grille at `z = -0.05 m` aligned to the outer safety-dog jaws!
  # Panels are yawed 90 deg so local XY spans the broad face for clean `chippedPaint` edge wear!
  let sidePanelRot = yaw(radians(float32(PI) * 0.5'f32))
  for sideIdx, sgn in [-1.0'f32, 1.0'f32]:
    let tag = if sgn < 0.0'f32: "left" else: "right"
    for b in 0 ..< 3:
      let cz = -0.90'f32 + float32(b) * 0.90'f32
      if b == 1:
        # Center bay split around the lower safety-dog brake inspection vent (`y = 0.06..0.34 m`, `z = -0.24..+0.14 m`)
        art.put(cab, tag & "_wainscot_mid_top", gCache.plate, wainscot,
                moveBy(sgn * 1.375'f32, 0.63'f32, cz) * sidePanelRot * stretch(0.885'f32, 0.58'f32, 0.050'f32))
        art.put(cab, tag & "_wainscot_mid_rear", gCache.plate, wainscot,
                moveBy(sgn * 1.375'f32, 0.17'f32, -0.34'f32) * sidePanelRot * stretch(0.20'f32, 0.34'f32, 0.050'f32))
        art.put(cab, tag & "_wainscot_mid_front", gCache.plate, wainscot,
                moveBy(sgn * 1.375'f32, 0.17'f32, 0.29'f32) * sidePanelRot * stretch(0.30'f32, 0.34'f32, 0.050'f32))
        # Cast-iron frame & vertical steel safety bars over the brake-dog inspection slot
        art.put(cab, tag & "_vent_top", gCache.plate, iron,
                moveBy(sgn * 1.36'f32, 0.345'f32, GuideRailZ) * stretch(0.055'f32, 0.028'f32, 0.42'f32))
        for vi in 0 ..< 5:
          let vz = -0.21'f32 + float32(vi) * 0.08'f32
          art.put(cab, tag & "_vent_bar_" & $vi, gCache.plate, steel,
                  moveBy(sgn * 1.36'f32, 0.20'f32, vz) * stretch(0.014'f32, 0.28'f32, 0.012'f32))
      else:
        art.put(cab, tag & "_wainscot_" & $b, gCache.plate, wainscot,
                moveBy(sgn * 1.375'f32, WainscotTopY * 0.5'f32, cz) * sidePanelRot * stretch(0.885'f32, WainscotTopY, 0.050'f32))
    art.put(cab, tag & "_waist_cap", gCache.plate, iron,
            moveBy(sgn * 1.355'f32, WainscotTopY, 0.0'f32) * stretch(0.072'f32, 0.056'f32, 2.76'f32))
    art.put(cab, tag & "_rub_rail", gCache.plate, steel,
            moveBy(sgn * 1.342'f32, 0.46'f32, 0.0'f32) * stretch(0.028'f32, 0.075'f32, 2.68'f32))
    art.put(cab, tag & "_kick_strip_rear", gCache.plate, iron,
            moveBy(sgn * 1.346'f32, 0.065'f32, -0.80'f32) * stretch(0.024'f32, 0.13'f32, 1.10'f32))
    art.put(cab, tag & "_kick_strip_front", gCache.plate, iron,
            moveBy(sgn * 1.346'f32, 0.065'f32, 0.75'f32) * stretch(0.024'f32, 0.13'f32, 1.20'f32))

    let inNormal = vec3(-sgn, 0.0'f32, 0.0'f32)
    let ribYaw = if sgn < 0.0'f32: yaw(radians(float32(PI) * 0.5'f32)) else: yaw(radians(-float32(PI) * 0.5'f32))
    emitRibArray(art, cab, tag & "_ribs",
                 moveBy(sgn * 1.350'f32, 0.46'f32, 0.0'f32) * ribYaw,
                 span = 2.52'f32, height = 0.78'f32, ribCount = 7,
                 thickness = 0.022'f32, depth = 0.014'f32, finish = steel)
    emitBoltRow(art, cab, tag & "_waist_bolts",
                vec3(sgn * 1.318'f32, WainscotTopY, -1.26'f32),
                vec3(sgn * 1.318'f32, WainscotTopY, 1.26'f32),
                inNormal, count = 15, radius = 0.0085'f32, height = 0.006'f32, finish = steel)

  # --- Upper Vintage Steel Cage Bars & Diamond-Lattice Screen (y = 0.92 .. 2.65 m) ---
  let barMidY = 0.5'f32 * (WainscotTopY + CageTopY)
  # 21 vertical bars spaced 12.5 cm across rear wall -> razor-sharp sweeping shadows across brick shaft!
  for i in 0 ..< 21:
    let bx = -1.25'f32 + float32(i) * 0.125'f32
    art.put(cab, "rear_cage_bar_" & $i, gCache.cageBar, steel, moveBy(bx, barMidY, -1.365'f32))
  for sIdx, sy in [1.48'f32, 2.08'f32, CageTopY]:
    art.put(cab, "rear_strap_" & $sIdx, gCache.cageStrapRear, iron, moveBy(0.0'f32, sy, -1.352'f32))
    emitBoltRow(art, cab, "rear_strap_rivets_" & $sIdx,
                vec3(-1.25'f32, sy, -1.345'f32),
                vec3(1.25'f32, sy, -1.345'f32),
                vec3(0.0'f32, 0.0'f32, 1.0'f32),
                count = 11, radius = 0.006'f32, height = 0.004'f32, finish = steel)
  # Upper diamond-lattice safety frieze along rear top bay (y = 2.18 .. 2.58 m)
  for k in 0 ..< 10:
    let lx = -1.125'f32 + float32(k) * 0.25'f32
    art.put(cab, "rear_lat_a_" & $k, gCache.latticeBar, steel,
            moveBy(lx, 2.36'f32, -1.358'f32) * roll(radians(degToRad(38.0'f32))))
    art.put(cab, "rear_lat_b_" & $k, gCache.latticeBar, steel,
            moveBy(lx, 2.36'f32, -1.358'f32) * roll(radians(degToRad(-38.0'f32))))

  # Left & right side upper cage bars (spaced 12.5 cm) + horizontal straps + diamond-lattice frieze
  for sgn in [-1.0'f32, 1.0'f32]:
    let tag = if sgn < 0.0'f32: "left" else: "right"
    let inNormal = vec3(-sgn, 0.0'f32, 0.0'f32)
    for i in 0 ..< 21:
      let bz = -1.25'f32 + float32(i) * 0.125'f32
      art.put(cab, tag & "_cage_bar_" & $i, gCache.cageBar, steel,
              moveBy(sgn * 1.365'f32, barMidY, bz) * yaw(radians(float32(PI) * 0.5'f32)))
    for sIdx, sy in [1.48'f32, 2.08'f32, CageTopY]:
      art.put(cab, tag & "_strap_" & $sIdx, gCache.cageStrapSide, iron, moveBy(sgn * 1.352'f32, sy, 0.0'f32))
      emitBoltRow(art, cab, tag & "_strap_rivets_" & $sIdx,
                  vec3(sgn * 1.345'f32, sy, -1.25'f32),
                  vec3(sgn * 1.345'f32, sy, 1.25'f32),
                  inNormal, count = 11, radius = 0.006'f32, height = 0.004'f32, finish = steel)
    for k in 0 ..< 10:
      let lz = -1.125'f32 + float32(k) * 0.25'f32
      art.put(cab, tag & "_lat_a_" & $k, gCache.latticeBar, steel,
              moveBy(sgn * 1.358'f32, 2.36'f32, lz) * yaw(radians(float32(PI) * 0.5'f32)) *
              roll(radians(degToRad(38.0'f32))))
      art.put(cab, tag & "_lat_b_" & $k, gCache.latticeBar, steel,
              moveBy(sgn * 1.358'f32, 2.36'f32, lz) * yaw(radians(float32(PI) * 0.5'f32)) *
              roll(radians(degToRad(-38.0'f32))))

  # --- Front Camera-Side Open Frame (`z = +1.35 m`): High Header Beam Only ---
  # Leaves `y = 0.00 .. 2.66 m` 100% open for unobstructed 21:9 cinema camera placement!
  art.put(cab, "front_header_beam", gCache.plate, iron,
          moveBy(0.0'f32, 2.75'f32, 1.38'f32) * stretch(2.86'f32, 0.16'f32, 0.11'f32))
  emitBoltRow(art, cab, "front_header_bolts",
              vec3(-1.26'f32, 2.75'f32, 1.324'f32),
              vec3(1.26'f32, 2.75'f32, 1.324'f32),
              vec3(0.0'f32, 0.0'f32, -1.0'f32),
              count = 13, radius = 0.008'f32, height = 0.005'f32, finish = steel)

  # --- Overhead Riveted Crosshead I-Beam, Ceiling Grille & J-Box (`y = 2.75 m`) ---
  # Perimeter ceiling frame beams
  art.put(cab, "ceil_frame_rear", gCache.plate, iron,
          moveBy(0.0'f32, 2.75'f32, -1.38'f32) * stretch(2.86'f32, 0.16'f32, 0.11'f32))
  art.put(cab, "ceil_frame_left", gCache.plate, iron,
          moveBy(-1.38'f32, 2.75'f32, 0.0'f32) * stretch(0.11'f32, 0.16'f32, 2.86'f32))
  art.put(cab, "ceil_frame_right", gCache.plate, iron,
          moveBy(1.38'f32, 2.75'f32, 0.0'f32) * stretch(0.11'f32, 0.16'f32, 2.86'f32))

  # Heavy riveted central steel crosshead I-beam (trimmed cleanly to clear vertical guide rails at ±1.50 m)
  art.put(cab, "crosshead_bot_flange", gCache.plate, iron,
          moveBy(0.0'f32, 2.76'f32, GuideRailZ) * stretch(2.86'f32, 0.032'f32, 0.19'f32))
  art.put(cab, "crosshead_web", gCache.plate, steel,
          moveBy(0.0'f32, 2.85'f32, GuideRailZ) * stretch(2.86'f32, 0.16'f32, 0.038'f32))
  art.put(cab, "crosshead_top_flange", gCache.plate, iron,
          moveBy(0.0'f32, 2.94'f32, GuideRailZ) * stretch(2.86'f32, 0.032'f32, 0.19'f32))
  emitBoltRow(art, cab, "crosshead_web_bolts",
              vec3(-1.26'f32, 2.85'f32, GuideRailZ + 0.020'f32),
              vec3(1.26'f32, 2.85'f32, GuideRailZ + 0.020'f32),
              vec3(0.0'f32, 0.0'f32, 1.0'f32),
              count = 14, radius = 0.009'f32, height = 0.006'f32, finish = steel)

  # Open slatted steel ceiling safety grille (`y = 2.75 m`)
  for ci in 0 ..< 15:
    let cz = -1.24'f32 + float32(ci) * 0.178'f32
    if abs(cz - GuideRailZ) < 0.11'f32: continue
    art.put(cab, "ceil_grille_" & $ci, gCache.ceilingBar, steel, moveBy(0.0'f32, CabCeilingY, cz))

  # Central steel J-box at `BulbAnchor = (0.0, 2.72, -0.05)` + armored ceiling conduit to left wall
  let jboxPose = moveBy(BulbAnchor[0], BulbAnchor[1] + 0.024'f32, BulbAnchor[2]) *
                 pitch(radians(float32(PI) * 0.5'f32))
  layeredStack(art, cab, "ceiling_jbox", jboxPose,
               radius = 0.068'f32, height = 0.038'f32, boltCount = 6,
               primaryFinish = iron, metalFinish = steel, boltFinish = brass)
  emitPipingRun(art, cab, "lamp_conduit",
                @[
                  vec3(-0.078'f32, 2.735'f32, GuideRailZ),
                  vec3(-1.31'f32, 2.735'f32, GuideRailZ),
                  vec3(-1.31'f32, 2.735'f32, -0.35'f32),
                  vec3(-1.31'f32, 1.56'f32, -0.35'f32),
                ],
                radius = 0.013'f32, finish = steel)

proc emitControlBox(art: var Sculpture, cab: Mount) =
  ## Hero vintage cast-iron elevator control box on left side wall (`x = -1.32 m`):
  ## brass lever with bakelite grip, red emergency stop button, and brass floor-indicator dial.
  let iron = castIron()
  let steel = oiledCageSteel()
  let brass = agedBrass()
  let redBtn = emergencyRedFinish()
  let yellowTrim = hazardYellowFinish()
  let bakelite = darkBakeliteFinish()

  let boxZ = -0.35'f32
  let boxMount = cab.child("control_box",
                           moveBy(-1.32'f32, 1.24'f32, boxZ) * yaw(radians(float32(PI) * 0.5'f32)))

  # Heavy cast-iron main enclosure & hinged front bezel (local +Z faces into cab = +X)
  art.put(boxMount, "housing", gCache.plate, iron,
          moveBy(0.0'f32, 0.0'f32, 0.042'f32) * stretch(0.28'f32, 0.42'f32, 0.11'f32))
  art.put(boxMount, "faceplate", gCache.plate, steel,
          moveBy(0.0'f32, 0.0'f32, 0.098'f32) * stretch(0.24'f32, 0.37'f32, 0.016'f32))
  emitBoltRow(art, boxMount, "top_bolts",
              vec3(-0.095'f32, 0.165'f32, 0.106'f32),
              vec3(0.095'f32, 0.165'f32, 0.106'f32),
              vec3(0.0'f32, 0.0'f32, 1.0'f32),
              count = 4, radius = 0.0055'f32, height = 0.004'f32, finish = brass)
  emitBoltRow(art, boxMount, "bot_bolts",
              vec3(-0.095'f32, -0.165'f32, 0.106'f32),
              vec3(0.095'f32, -0.165'f32, 0.106'f32),
              vec3(0.0'f32, 0.0'f32, 1.0'f32),
              count = 4, radius = 0.0055'f32, height = 0.004'f32, finish = brass)

  # Brass car-switch quadrant & control lever (pulled down into DROP position)
  layeredStack(art, boxMount, "lever_boss",
               moveBy(-0.02'f32, 0.045'f32, 0.104'f32),
               radius = 0.056'f32, height = 0.036'f32, boltCount = 6,
               primaryFinish = brass, metalFinish = iron, boltFinish = steel)
  let leverPivot = boxMount.child("lever_pivot",
                                  moveBy(-0.02'f32, 0.045'f32, 0.142'f32) *
                                  roll(radians(degToRad(-42.0'f32))))
  emitBeam(art, leverPivot, "brass_arm",
           vec3(0.0'f32, 0.0'f32, 0.0'f32),
           vec3(0.0'f32, 0.155'f32, 0.030'f32),
           width = 0.016'f32, height = 0.012'f32, finish = brass)
  art.put(leverPivot, "grip", gCache.leverGrip, bakelite,
          moveBy(0.0'f32, 0.150'f32, 0.030'f32) * pitch(radians(degToRad(72.0'f32))))

  # Red mushroom emergency-stop button inside hazard-yellow protective collar
  emitDial(art, boxMount, "estop_collar",
           moveBy(0.055'f32, -0.105'f32, 0.114'f32),
           radius = 0.034'f32, height = 0.022'f32, finish = yellowTrim)
  emitDial(art, boxMount, "estop_stem",
           moveBy(0.055'f32, -0.105'f32, 0.128'f32),
           radius = 0.014'f32, height = 0.018'f32, finish = steel)
  emitDial(art, boxMount, "estop_cap",
           moveBy(0.055'f32, -0.105'f32, 0.144'f32),
           radius = 0.026'f32, height = 0.018'f32, finish = redBtn)

  # Subtle glowing amber pilot-lamp indicator on control box (dim, tiny < 2.2 cm)
  let pilotGlow = enamel(vec3(0.18'f32, 0.08'f32, 0.02'f32),
                         glow = vec3(5.5'f32, 1.9'f32, 0.35'f32), roughness = 0.15'f32)
  art.put(boxMount, "pilot_bezel", torus(0.013'f32, 0.003'f32, sides = 16, slices = 6),
          brass, moveBy(-0.065'f32, -0.105'f32, 0.109'f32) * pitch(radians(float32(PI) * 0.5'f32)))
  art.put(boxMount, "pilot_lens", ball(0.010'f32, sides = 14, slices = 10),
          pilotGlow, moveBy(-0.065'f32, -0.105'f32, 0.111'f32))

  # Vintage semi-circular / round brass floor-indicator dial mounted directly above control box
  let dialMount = cab.child("floor_dial",
                            moveBy(-1.32'f32, 1.64'f32, boxZ) * yaw(radians(float32(PI) * 0.5'f32)))
  layeredStack(art, dialMount, "bezel_stack",
               moveBy(0.0'f32, 0.0'f32, 0.0'f32),
               radius = 0.115'f32, height = 0.044'f32, boltCount = 8,
               primaryFinish = iron, metalFinish = brass, boltFinish = brass)
  emitDial(art, dialMount, "cream_face",
           moveBy(0.0'f32, 0.0'f32, 0.040'f32),
           radius = 0.088'f32, height = 0.008'f32, finish = weatheredPorcelain())
  # Dial floor tick pips + brass pointer needle
  for tIdx in 0 ..< 7:
    let ang = degToRad(-120.0'f32 + float32(tIdx) * 40.0'f32)
    art.put(dialMount, "tick_" & $tIdx, gCache.plate, iron,
            moveBy(sin(ang) * 0.072'f32, cos(ang) * 0.072'f32, 0.046'f32) *
            roll(radians(-ang)) * stretch(0.005'f32, 0.014'f32, 0.004'f32))
  emitBeam(art, dialMount, "pointer_needle",
           vec3(0.0'f32, 0.0'f32, 0.050'f32),
           vec3(0.052'f32, -0.042'f32, 0.050'f32),
           width = 0.008'f32, height = 0.004'f32, finish = brass)
  # Clear cover glass over dial face
  emitDial(art, dialMount, "dial_glass",
           moveBy(0.0'f32, 0.0'f32, 0.056'f32),
           radius = 0.089'f32, height = 0.004'f32, finish = opticalLensGlass(opacity = 0.24'f32))

proc emitSafetyDogsAndGuideShoes(art: var Sculpture, cab: Mount) =
  ## Left & right outer steel guide-rail safety-dog housings (`x = ±1.44 m, y = 0.15 m`)
  ## aligned directly to the vertical T-section guide rails (`x = ±1.50 m, z = -0.05 m`),
  ## plus upper crosshead guide shoes (`y = 2.76 m`).
  let iron = castIron()
  let steel = oiledCageSteel()
  let brass = agedBrass()

  for sgn in [-1.0'f32, 1.0'f32]:
    let tag = if sgn < 0.0'f32: "left" else: "right"
    let dogMount = cab.child("safety_dog_" & tag, moveBy(sgn * SafetyDogX, SafetyDogY, GuideRailZ))
    # Heavy cast-iron wedge brake box clamping cleanly around the T-rail stem (with 4 mm running clearance)
    art.put(dogMount, "housing", gCache.plate, iron,
            moveBy(-sgn * 0.022'f32, 0.0'f32, 0.0'f32) * stretch(0.065'f32, 0.24'f32, 0.22'f32))
    # Front & rear machined steel wedge jaws gripping both faces of the guide rail stem
    art.put(dogMount, "jaw_front", gCache.plate, steel,
            moveBy(sgn * 0.045'f32, -0.015'f32, 0.036'f32) * stretch(0.075'f32, 0.16'f32, 0.034'f32))
    art.put(dogMount, "jaw_rear", gCache.plate, steel,
            moveBy(sgn * 0.045'f32, -0.015'f32, -0.036'f32) * stretch(0.075'f32, 0.16'f32, 0.034'f32))
    emitBoltRow(art, dogMount, "jaw_bolts",
                vec3(-sgn * 0.022'f32, -0.075'f32, 0.112'f32),
                vec3(-sgn * 0.022'f32, 0.075'f32, 0.112'f32),
                vec3(0.0'f32, 0.0'f32, 1.0'f32),
                count = 3, radius = 0.009'f32, height = 0.006'f32, finish = brass)

    # Upper crosshead guide shoe riding cleanly inside the rail at ceiling level
    let shoeMount = cab.child("upper_shoe_" & tag, moveBy(sgn * 1.425'f32, 2.84'f32, GuideRailZ))
    art.put(shoeMount, "shoe_body", gCache.plate, iron, stretch(0.056'f32, 0.18'f32, 0.16'f32))

proc emitSwingingCageBulb(art: var Sculpture, bulbAngleX, bulbAngleZ, bulbFlicker: float32) =
  ## Hero swinging bare filament Edison bulb with braided fabric cord, glazed porcelain socket,
  ## brass/steel wire guard cage (casts crisp spoke shadows!), clear glass envelope, and hot filament.
  let cordMat = braidedCordFinish()
  let porcMat = weatheredPorcelain()
  let brass = agedBrass()
  let glassMat = opticalLensGlass(opacity = 0.22'f32)
  let flk = clamp(bulbFlicker, 0.02'f32, 1.8'f32)
  let filGlow = enamel(
    vec3(0.95'f32, 0.65'f32, 0.28'f32),
    glow = vec3(28.0'f32, 14.5'f32, 5.2'f32) * flk,
    roughness = 0.12'f32,
  )

  let pend = root().child("bulb_pendulum", bulbPendulumPose(bulbAngleX, bulbAngleZ))

  # 1. Braided fabric power cord from ceiling anchor down to porcelain socket
  art.put(pend, "braided_cord", gCache.cordMesh, cordMat)

  # 2. Glazed porcelain socket & brass screw shell just above the glass bulb
  art.put(pend, "porcelain_socket", gCache.porcelainSocket, porcMat,
          moveBy(0.0'f32, -(BulbCordLen - 0.088'f32), 0.0'f32))
  art.put(pend, "brass_screw_cap", gCache.brassScrewCap, brass,
          moveBy(0.0'f32, -(BulbCordLen - 0.048'f32), 0.0'f32))

  # 3. Bulb center mount at exact local (0, -BulbCordLen, 0) == `bulbWorldPos`!
  let head = pend.child("bulb_head", moveBy(0.0'f32, -BulbCordLen, 0.0'f32))
  art.put(head, "filament", gCache.filamentLoop, filGlow)
  art.put(head, "glass_envelope", gCache.bulbGlass, glassMat)

  # 4. Heavy brass wire bulb guard cage (`r = 0.064 m`, 8 meridian ribs + 3 hoops)
  art.put(head, "guard_top_collar", gCache.guardCollar, brass, moveBy(0.0'f32, 0.056'f32, 0.0'f32))
  art.put(head, "guard_mid_ring", gCache.guardMidRing, brass, moveBy(0.0'f32, -0.008'f32, 0.0'f32))
  art.put(head, "guard_bot_ring", gCache.guardBotRing, brass, moveBy(0.0'f32, -0.075'f32, 0.0'f32))
  for rIdx in 0 ..< 8:
    let ang = Turn * float32(rIdx) / 8.0'f32
    art.put(head, "guard_rib_" & $rIdx, gCache.guardRib, brass, yaw(radians(ang)))

proc emitScrollingBrickShaft(art: var Sculpture, setRoot: Mount, shaftOffsetY: float32) =
  ## Surrounding 3-wall Victorian brick shaft (`x = ±1.85 m`, `z = -1.85 m`) + rear camera baffle
  ## (`z = +2.80 m`) scrolling continuously with `shaftOffsetY`, plus greased vertical T-guide rails,
  ## steel hoisting cables, and passing dark concrete floor ledges & rail brackets.
  let brick = brickShaftFinish()
  let conc = shaftConcreteFinish()
  let railSteel = greasedGuideRailSteel()
  let iron = castIron()
  let steel = oiledCageSteel()
  let cableMat = hoistCableSteel()

  # Seamless modular scroll with exact floor pitch (3.60 m = 48 brick courses)
  let wrapY = shaftOffsetY - floor(shaftOffsetY / ShaftFloorPitch) * ShaftFloorPitch
  let shaft = setRoot.child("brick_shaft", moveBy(0.0'f32, wrapY, 0.0'f32))

  # 3-wall Victorian masonry shaft + behind-camera dark masonry baffle (leaves z <= +2.68 m open)
  # Centered at y = +1.0 m with height 18.0 m => spans [-8.0 .. +10.0 m] even after wrapping!
  art.put(shaft, "rear_brick_wall", gCache.shaftRearWall, brick,
          moveBy(0.0'f32, 1.0'f32, -(ShaftHalfSpan + 0.12'f32)))
  art.put(shaft, "left_brick_wall", gCache.shaftSideWall, brick,
          moveBy(-(ShaftHalfSpan + 0.12'f32), 1.0'f32, 0.45'f32))
  art.put(shaft, "right_brick_wall", gCache.shaftSideWall, brick,
          moveBy(ShaftHalfSpan + 0.12'f32, 1.0'f32, 0.45'f32))
  art.put(shaft, "front_baffle_wall", gCache.shaftFrontBaffle, brick,
          moveBy(0.0'f32, 1.0'f32, 2.92'f32))

  # Repeating dark concrete floor slab ledges, steel lintels & rail wall brackets every 3.60 m
  for floorIdx in -2 .. 3:
    let ly = float32(floorIdx) * ShaftFloorPitch - 1.20'f32
    let fTag = "f" & $(floorIdx + 2)
    art.put(shaft, "ledge_rear_" & fTag, gCache.concreteLedgeRear, conc,
            moveBy(0.0'f32, ly, -(ShaftHalfSpan - 0.07'f32)))
    art.put(shaft, "ledge_left_" & fTag, gCache.concreteLedgeSide, conc,
            moveBy(-(ShaftHalfSpan - 0.07'f32), ly, 0.45'f32))
    art.put(shaft, "ledge_right_" & fTag, gCache.concreteLedgeSide, conc,
            moveBy(ShaftHalfSpan - 0.07'f32, ly, 0.45'f32))
    # Corroded steel landing sill lip under rear concrete ledge
    art.put(shaft, "lintel_rear_" & fTag, gCache.plate, iron,
            moveBy(0.0'f32, ly - 0.16'f32, -(ShaftHalfSpan - 0.09'f32)) *
            stretch(3.68'f32, 0.09'f32, 0.14'f32))

    # Guide-rail cast-iron wall brackets every 1.80 m (flushed cleanly between rail flange and brick wall)
    for sub in 0 .. 1:
      let by = ly + float32(sub) * (ShaftFloorPitch * 0.5'f32)
      let bTag = fTag & "_" & $sub
      art.put(shaft, "rail_brk_l_" & bTag, gCache.railBracket, iron,
              moveBy(-1.72'f32, by, GuideRailZ))
      art.put(shaft, "rail_brk_r_" & bTag, gCache.railBracket, iron,
              moveBy(1.72'f32, by, GuideRailZ))

  # Rusty vertical shaft utility pipes running in the rear shaft corners (scroll with shaft)
  for sideIdx, sx in [-1.72'f32, 1.72'f32]:
    art.put(shaft, "shaft_pipe_" & $sideIdx, cylinderMesh(0.036'f32, 18.0'f32, sides = 12),
            steel, moveBy(sx, 1.0'f32, -1.72'f32))

  # Continuous greased vertical T-section steel guide rails (`x = ±1.50 m, z = -0.05 m`)
  let rails = setRoot.child("guide_rails", identity[Local, Local]())
  for sgn in [-1.0'f32, 1.0'f32]:
    let tag = if sgn < 0.0'f32: "left" else: "right"
    # Outer mounting flange toward brick wall + inner T-stem extending toward cab safety dogs
    art.put(rails, tag & "_flange", gCache.railFlange, railSteel,
            moveBy(sgn * (GuideRailX + 0.044'f32), 1.0'f32, GuideRailZ))
    art.put(rails, tag & "_stem", gCache.railStem, railSteel,
            moveBy(sgn * GuideRailX, 1.0'f32, GuideRailZ))

  # Dual braided steel hoisting cables rising cleanly above the crosshead top flange (`y = 2.96+ m`)
  for cIdx, cx in [-0.14'f32, 0.14'f32]:
    art.put(rails, "shackle_" & $cIdx, cylinderMesh(0.026'f32, 0.10'f32, sides = 12),
            iron, moveBy(cx, 3.012'f32, GuideRailZ))
    art.put(rails, "hoist_cable_" & $cIdx, gCache.hoistCable, cableMat,
            moveBy(cx, 3.068'f32, GuideRailZ))

  # Counterweight cables passing vertically in far-right shaft clearance
  for cwIdx, cz in [-0.72'f32, -0.86'f32]:
    art.put(rails, "counter_cable_" & $cwIdx, gCache.counterCable, cableMat,
            moveBy(1.66'f32, 0.0'f32, cz))

proc emitCatchSparks(art: var Sculpture, sparkIntensity, timeSec: float32) =
  ## Incandescent white-hot & golden-orange molten steel spark showers erupting from both
  ## outer guide-rail safety-dog jaws (`x = ±1.44 m, y = 0.15 m, z = -0.05 m`) when the
  ## emergency brakes slam onto the T-guide rails — spraying BOTH inward through the side
  ## brake-inspection slots across the scuffed steel deck AND upward past the cage bars!
  let s = clamp(sparkIntensity, 0.0'f32, 2.0'f32)
  if s <= 0.01'f32: return

  let sparks = root().child("catch_sparks", identity[Local, Local]())
  let whiteHot = enamel(
    vec3(1.0'f32, 0.94'f32, 0.78'f32),
    glow = vec3(88.0'f32, 54.0'f32, 20.0'f32) * s,
    roughness = 0.1'f32,
  )
  let orangeHot = enamel(
    vec3(1.0'f32, 0.50'f32, 0.12'f32),
    glow = vec3(56.0'f32, 21.0'f32, 4.0'f32) * s,
    roughness = 0.1'f32,
  )
  let emberRed = enamel(
    vec3(0.95'f32, 0.24'f32, 0.04'f32),
    glow = vec3(28.0'f32, 6.8'f32, 1.0'f32) * s,
    roughness = 0.2'f32,
  )

  let coreMesh = ball(0.022'f32, sides = 10, slices = 8)
  let streakMesh = blockMesh(vec3(0.0055'f32, 1.0'f32, 0.0055'f32), metres(0.0012'f32), segments = 1)
  let phaseStep = uint32(max(0, int(floor(timeSec * 24.0'f32))))

  for sideIdx, sgn in [-1.0'f32, 1.0'f32]:
    let tag = if sgn < 0.0'f32: "L" else: "R"
    # Friction arc core positioned cleanly inside the brake inspection slot opening (`x = ±1.31 m`)
    let slotOrigin = vec3(sgn * 1.31'f32, 0.19'f32, GuideRailZ)
    art.put(sparks, "jaw_core_" & tag, coreMesh, whiteHot,
            moveBy(slotOrigin[0], slotOrigin[1], slotOrigin[2]) * stretch(1.0'f32, 1.7'f32, 1.5'f32))

    # A. 28 inward floor-skittering ballistic spark streaks spraying across the scuffed steel deck
    for k in 0 ..< 28:
      let seed = uint32(k * 97 + sideIdx * 1013) + phaseStep * 31'u32
      let u0 = hash01(seed + 1'u32)
      let u1 = hash01(seed + 17'u32)
      let u2 = hash01(seed + 43'u32)
      let u3 = hash01(seed + 79'u32)

      let vx = -sgn * (1.25'f32 + 2.35'f32 * u0)
      let vy = 0.35'f32 + 1.65'f32 * u1
      let vz = (u2 - 0.5'f32) * 2.10'f32
      let age = 0.03'f32 + 0.34'f32 * u3
      var px = slotOrigin[0] + vx * age
      var py = slotOrigin[1] + vy * age - 4.9'f32 * age * age
      var pz = slotOrigin[2] + vz * age
      var dvy = vy - 9.8'f32 * age
      # Crisp floor ricochet at exact y = 0.012 m over the steel deck
      if py < 0.012'f32:
        py = 0.012'f32 + abs(py - 0.012'f32) * 0.45'f32
        dvy = abs(dvy) * 0.45'f32
      px = clamp(px, -1.29'f32, 1.29'f32)
      pz = clamp(pz, -1.26'f32, 1.20'f32)

      let vel = vec3(vx, dvy, vz)
      let spd = max(0.35'f32, length(vel))
      var dir = vel * (1.0'f32 / spd)
      let streakLen = clamp(0.038'f32 + spd * 0.025'f32, 0.034'f32, 0.104'f32)
      # Guarantee both streak endpoints stay cleanly above the `y = 0.000 m` steel deck
      if py + dir[1] * streakLen < 0.010'f32:
        dir[1] = abs(dir[1])
        dir = unit(dir)
      let ptA = vec3(px, max(0.014'f32, py), pz)
      let ptB = ptA + dir * streakLen
      let mat =
        if u3 < 0.32'f32: whiteHot
        elif u3 < 0.74'f32: orangeHot
        else: emberRed
      art.put(sparks, "sp_in_" & tag & "_" & $k, streakMesh, mat,
              strutFrame(ptA, ptB) * moveBy(0.0'f32, 0.5'f32, 0.0'f32))

    # B. 16 high-velocity upward rail plumes shooting past the open side cage bars (`y = 0.95..2.10 m`)
    for k in 0 ..< 16:
      let seed = uint32(k * 131 + sideIdx * 2027 + 500) + phaseStep * 47'u32
      let u0 = hash01(seed + 3'u32)
      let u1 = hash01(seed + 29'u32)
      let u2 = hash01(seed + 61'u32)
      let px = sgn * (1.42'f32 + (u0 - 0.5'f32) * 0.24'f32)
      let py = 0.96'f32 + u1 * 1.15'f32
      let pz = GuideRailZ + (u2 - 0.5'f32) * 0.95'f32
      let dir = unit(vec3(-sgn * (0.25'f32 + 0.35'f32 * u0), 1.0'f32, (u2 - 0.5'f32) * 0.6'f32))
      let streakLen = clamp(0.055'f32 + u1 * 0.045'f32, 0.048'f32, 0.104'f32)
      let ptA = vec3(px, py, pz)
      let ptB = ptA + dir * streakLen
      let mat = if u1 < 0.35'f32: whiteHot elif u1 < 0.75'f32: orangeHot else: emberRed
      art.put(sparks, "sp_up_" & tag & "_" & $k, streakMesh, mat,
              strutFrame(ptA, ptB) * moveBy(0.0'f32, 0.5'f32, 0.0'f32))

# ---------------------------------------------------------------------------
# 7. Public Scene Emission & Physically Motivated Chiaroscuro Lighting API
# ---------------------------------------------------------------------------

proc emitFreightElevator*(art: var Sculpture, shaftOffsetY: float32,
                          bulbAngleX, bulbAngleZ: float32,
                          bulbFlicker = 1.0'f32,
                          sparkIntensity = 0.0'f32,
                          timeSec = 0.0'f32) =
  ## Emit the complete Vintage Freight Elevator Cab, Scrolling Weathered Brick Shaft,
  ## Vertical Greased T-Guide Rails, Hoist Cables, Left-Wall Control Box, Swinging Bare
  ## Filament Cage-Bulb, and optional Emergency-Catch Spark Burst in cab-local coordinates.
  ensureAssets()
  let setRoot = root().child("set", identity[Local, Local]())
  let cab = setRoot.child("freight_cab", identity[Local, Local]())
  emitCabFloorAndUnderframe(art, cab)
  emitCabWallsAndCage(art, cab)
  emitControlBox(art, cab)
  emitSafetyDogsAndGuideShoes(art, cab)
  emitSwingingCageBulb(art, bulbAngleX, bulbAngleZ, bulbFlicker)
  emitScrollingBrickShaft(art, setRoot, shaftOffsetY)
  emitCatchSparks(art, sparkIntensity, timeSec)

proc darkShaftSky(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  ## Deep cold shaft ambient (zero flat daylight!): faint cool blue-slate glow high up the shaft,
  ## plunging into near-black shaft pit below.
  discard eye
  discard tick
  let up = clamp(ray.rawVec3[1] * 0.5'f32 + 0.5'f32, 0.0'f32, 1.0'f32)
  let topCol = vec3(0.012'f32, 0.016'f32, 0.026'f32)
  let botCol = vec3(0.002'f32, 0.003'f32, 0.006'f32)
  botCol + (topCol - botCol) * (up * up)

proc shaftDustField(p: Point[World], t: Tick): float32 {.nimcall, gcsafe, raises: [].} =
  ## Subtle heterogeneous suspended plaster/coal dust drifting in the elevator shaft.
  let v = p.rawVec3
  let tSec = float32(int64(t)) / 48000.0'f32
  let drift = valueNoise3(vec3(v[0] * 1.15'f32, v[1] * 0.85'f32 + tSec * 0.35'f32, v[2] * 1.15'f32), 0'u32)
  let fine = valueNoise3(vec3(v[0] * 3.4'f32, v[1] * 2.8'f32 - tSec * 0.20'f32, v[2] * 3.4'f32), 0'u32)
  clamp(0.45'f32 + 0.85'f32 * drift + 0.30'f32 * fine, 0.15'f32, 1.55'f32)

proc configureElevatorLight*(light: var Studio, bulbPos: Vec3, bulbFlicker = 1.0'f32) =
  ## Configure physically motivated vintage tungsten chiaroscuro lighting for the freight elevator:
  ## - Warm tungsten point light locked directly to `bulbPos` (`radius = 0.042 m` clears the glass
  ##   envelope while letting the 0.064 m wire guard cage & 1.35 m steel cage bars throw razor-sharp
  ##   sweeping shadows across the brick shaft!).
  ## - Dark cold shaft ambient sky `vec3(0.012, 0.016, 0.026)` — ZERO flat daylight fill.
  ## - `fmAgX`, `bounces = 3`, subtle dusty shaft mist (`calibratedDustDensity`), `bloom = 0.09`,
  ##   `halation = 0.025`, `grain = 0.018`.
  let flk = clamp(bulbFlicker, 0.02'f32, 1.8'f32)
  light = meshLights(bounces = 3)
  light.useMeshLights = true
  light.diffuseBounces = 3
  light.bounceSky = true
  light.shadeReflections = true
  light.environment = darkShaftSky
  light.film = fmAgX
  light.exposure = 1.18'f32
  light.bloom = 0.09'f32
  light.halation = 0.025'f32
  light.grain = 0.018'f32
  light.vignette = 0.34'f32

  # Calibrated subtle shaft dust mist (`tau ~ 0.20` across the 3.7 m shaft -> crisp volumetric halo, never foggy!)
  let dustSigma = calibratedDustDensity(targetTau = 0.20'f32, cloudThicknessM = 3.7'f32)
  light.air = mist(
    low = worldPoint(-1.95'f32, -0.25'f32, -1.95'f32),
    high = worldPoint(1.95'f32, 3.10'f32, 2.25'f32),
    extinction = dustSigma,
    ambient = vec3(0.0025'f32, 0.0038'f32, 0.0068'f32),
    resolution = [40, 34, 40],
    step = metres(0.11'f32),
    albedo = 0.76'f32,
    modulation = shaftDustField,
  )
  # Hero swinging bare tungsten bulb point source (2450K authentic filament warmth;
  # radius = 0.052 m cleanly clears the pear glass tip at 0.048 m so direct golden light pours onto
  # the scuffed steel deck & cart below, while wire guard r=0.063 m & cab bars cast crisp shadows!)
  light.air.pointLight(
    Point[World](bulbPos),
    vec3(24.0'f32, 13.8'f32, 6.2'f32) * flk,
    radius = metres(0.052'f32),
  )

# ---------------------------------------------------------------------------
# 8. Standalone 3-Beat 21:9 Scout Verification (`when isMainModule`)
# ---------------------------------------------------------------------------

when isMainModule:
  type
    ScoutBeat = object
      label: string
      shaftOffsetY: float32
      angleXDeg: float32
      angleZDeg: float32
      flicker: float32
      spark: float32
      timeSec: float32

  const Beats = [
    ScoutBeat(label: "00_calm_vertical",   shaftOffsetY: 0.00'f32,  angleXDeg:  0.0'f32, angleZDeg:   0.0'f32, flicker: 1.00'f32, spark: 0.0'f32, timeSec: 0.00'f32),
    ScoutBeat(label: "01_wild_swing_38d",  shaftOffsetY: -2.45'f32, angleXDeg:  7.0'f32, angleZDeg:  38.0'f32, flicker: 0.94'f32, spark: 0.0'f32, timeSec: 1.85'f32),
    ScoutBeat(label: "02_catch_slam_28d",  shaftOffsetY: -5.12'f32, angleXDeg: -6.0'f32, angleZDeg: -28.0'f32, flicker: 0.72'f32, spark: 1.0'f32, timeSec: 2.68'f32),
  ]

  let outDir = "build/freight_elevator/scout_shaft"
  createDir(outDir)

  # Build a 3-frame ComposedScene (`frames 0, 1, 2`) so `auditScene` and `scoutScene`
  # verify the exact geometry, lighting, volumetric tau, and framing contract!
  let sc = composeScene("freight_elevator_shaft_scout"):
    cameras:
      # Wide 21:9 cinema framing from open front side (`z = +2.24 m`) capturing the ENTIRE vertical
      # storytelling stack: scuffed steel deck (`y = 0.000 m`), left control box & brass dial,
      # hero swinging bare cage-bulb in the upper third, and sweeping bar shadows on the brick shaft!
      cut "cab_cinema", at = secs(0.0),
          eye = (0.08'f32, 1.18'f32, 2.24'f32),
          aim = (-0.04'f32, 1.16'f32, -0.55'f32),
          mm = 19.0'f32, fstop = 4.0'f32
    layer:
      let idx = clamp(int(int64(ctx.tick) div 2000'i64), 0, Beats.high)
      let b = Beats[idx]
      let ax = degToRad(b.angleXDeg)
      let az = degToRad(b.angleZDeg)
      emitFreightElevator(ex.art, b.shaftOffsetY, ax, az,
                          bulbFlicker = b.flicker,
                          sparkIntensity = b.spark,
                          timeSec = b.timeSec)
      let bPos = bulbWorldPos(ax, az)
      configureElevatorLight(ex.light, bPos, bulbFlicker = b.flicker)
      # Add brief incandescent orange bounce point-flashes at both brake inspection slots during catch slam
      if b.spark > 0.05'f32:
        ex.light.air.pointLight(worldPoint(-1.25'f32, 0.24'f32, GuideRailZ),
                                vec3(11.0'f32, 4.2'f32, 0.85'f32) * b.spark,
                                radius = metres(0.08'f32))
        ex.light.air.pointLight(worldPoint(1.25'f32, 0.24'f32, GuideRailZ),
                                vec3(11.0'f32, 4.2'f32, 0.85'f32) * b.spark,
                                radius = metres(0.08'f32))

  # Measure triangle & piece counts across calm and spark states
  var probeCalm, probeSpark: Sculpture
  emitFreightElevator(probeCalm, 0.0'f32, 0.0'f32, 0.0'f32)
  emitFreightElevator(probeSpark, -5.12'f32, degToRad(-6.0'f32), degToRad(-28.0'f32),
                      bulbFlicker = 0.72'f32, sparkIntensity = 1.0'f32, timeSec = 2.68'f32)
  var trisCalm, trisSpark = 0
  for p in probeCalm.pieces: trisCalm += p.mesh.triangles.len
  for p in probeSpark.pieces: trisSpark += p.mesh.triangles.len

  # Verify cab floor top surface exact y = 0.000 m
  var floorTopY = -1e9'f32
  for p in probeCalm.pieces:
    if string(p.id).endsWith("floor_deck"):
      for v in p.mesh.vertices:
        let wy = apply(p.toWorld, v).rawVec3[1]
        if wy > floorTopY: floorTopY = wy

  # Run unified pre-render `auditScene` (`errors = 0` mandatory)
  let audit = auditScene(sc, sampleFrames = [0, 1, 2], fps = 24)
  let auditPath = outDir / "audit.json"
  writeFile(auditPath, audit.toJson().pretty() & "\n")
  echo "auditScene: ok=", audit.ok, " errors=", audit.errorCount, " warns=", audit.warnCount
  for iss in audit.issues:
    echo "  [", iss.severity, "] ", iss.code, " (f", iss.frame, ", ", iss.piece, "): ", iss.message

  # Render 3 dramatic 21:9 scout frames (`672x288`, `4 spp` OIDN + linear `.lin`)
  let t0 = getMonoTime()
  let ed = sc.compileEdit()
  let workers = clamp(countProcessors(), 4, 24)
  let renderTake = take(
    width = 672,
    height = 288,
    samples = 4,
    workers = workers,
    fps = Rate(num: 24, den: 1),
  ).nativeFiltered(oidn.denoise)

  var pngPaths: seq[string]
  var linPaths: seq[string]
  for i, b in Beats:
    let stem = outDir / b.label
    let pngPath = stem & ".png"
    let linPath = stem & ".lin"
    let rf = expose(ed, i, renderTake, linearPath = linPath)
    savePng(rf, pngPath)
    pngPaths.add pngPath
    linPaths.add linPath
    echo "Rendered ", pngPath, " (bulbPos=", bulbWorldPos(degToRad(b.angleXDeg), degToRad(b.angleZDeg)), ")"

  let elapsedMs = float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0
  echo (%*{
    "piecesCalm": probeCalm.pieces.len,
    "trisCalm": trisCalm,
    "piecesSpark": probeSpark.pieces.len,
    "trisSpark": trisSpark,
    "floorTopYM": floorTopY,
    "auditOk": audit.ok,
    "auditErrors": audit.errorCount,
    "auditWarns": audit.warnCount,
    "elapsedMs": elapsedMs,
    "frames": pngPaths,
    "linearFiles": linPaths,
  }).pretty()

  if not audit.ok:
    stderr.writeLine("ERROR: auditScene reported errors!")
    quit(1)
