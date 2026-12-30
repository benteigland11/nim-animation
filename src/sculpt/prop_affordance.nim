## Typed Prop Affordances, Safe Grip Solving, and Live 3D Vessel Slosh (`sculpt/prop_affordance`).
##
## Unifies three tightly coupled physical contracts into a single source of truth (`PropSpec`):
## 1. Geometry (`CavityProfile` stations + optional `handleTorus`) drives both the vessel body mesh
##    and the live conforming liquid mesh (`buildConformingLiquidMesh`), preventing wall poke-through
##    or meniscus gaps on tapered cups and tumblers.
## 2. Typed `GripSocket`s + analytical `keepOutCyl` clearance prevent hands from grabbing hot mug
##    barrels or clipping through vessel walls (`selectGripSocket` + `solveSocketGrip`).
## 3. Any 6-DOF `Pose(t)` trajectory records live 3D inertial slosh (`recordContainerSlosh`) and
##    emits synchronized 48 kHz continuous slosh energy + discrete splash/spill cues (`addSloshFoley`).

import std/math
import ./[api, forms, foley]
import ../../cg/modeling_container_slosh_nim/src/container_slosh_lib

export container_slosh_lib

type
  GripKind* = enum
    gkHandleLoop
    gkCylinderWrap
    gkRimPinch
    gkFlatPinch
    gkShaftPower
    gkCradleSupport

  HandSide* = enum
    hsRight
    hsLeft

  GripSocket* = object
    name*: string
    kind*: GripKind
    localPos*: Vec3      ## Grasp contact anchor in prop local space (metres).
    approachDir*: Vec3   ## Unit outward vector along which the hand approaches (prop local).
    palmNormal*: Vec3    ## Unit vector pointing out of palm toward the gripped surface (prop local).
    axisU*: Vec3         ## Unit grip / finger-wrap axis (prop local).
    upV*: Vec3           ## Unit thumb-up / hand-up axis (prop local).
    aperture*: Vec3      ## Grasp opening / object span (width, height, thickness) in metres.
    sides*: set[HandSide]
    priority*: int       ## Higher value preferred when otherwise equally safe.
    hotSafe*: bool       ## True if socket keeps fingers clear of hot vessel walls.

  RestBase* = object
    footprintRadius*: float32  ## Resting circular footprint radius on support surface (metres).
    hold*, drag*: float32      ## Static breakaway / hold factor and kinetic friction drag coefficient.

  LiquidSpec* = object
    fillY*: float32       ## Rest liquid level in prop local space (metres).
    damping*: float32     ## Modal slosh damping ratio zeta (dimensionless).
    meniscusM*: float32   ## Capillary wall meniscus height (metres).
    finish*: Finish       ## Sculpt surface finish for the liquid mesh.
    foleyTag*: string     ## Cue stem used by addSloshFoley (e.g. "coffee", "water").

  PropSpec* = object
    name*: string
    boundsCenter*, boundsSize*: Vec3
    rest*: RestBase
    massKg*: float32
    hot*: bool
    sockets*: seq[GripSocket]
    hasCavity*: bool
    cavity*: CavityProfile
    liquid*: LiquidSpec
    keepOutCyl*: tuple[r, yMin, yMax: float32]
    handleTorus*: tuple[hasHandle: bool, center: Vec3, majorR, minorR: float32]

  SolvedGrip* = object
    socket*: GripSocket
    wristWorld*: Pose       ## Full 6-DOF world wrist pose (Local -> World).
    approachWorld*: Vec3    ## Clear world-space pre-grasp approach point.
    palmPoint*: Vec3        ## World-space palm contact anchor.
    fingerClearanceM*: float32  ## Analytical clearance outside barrel/keep-out volume (metres).

  SloshTrack* = object
    stepTicks*: int64
    duration*: Tick
    samples*: seq[SloshSample]

  ClinkPlan* = object
    poseA*, poseB*: Pose
    gripWorldA*, gripWorldB*: Vec3
    contactPoint*: Vec3
    bowlGapM*: float32

# ---------------------------------------------------------------------------
# Default Liquid Finishes
# ---------------------------------------------------------------------------

func defaultCoffeeFinish*(): Finish =
  ## Dark roasted drip coffee with glossy wet surface sheen.
  enamel(
    vec3(0.048, 0.018, 0.007),
    metal = 0.0'f32,
    roughness = 0.07'f32,
    coat = 0.90'f32,
    coatRoughness = 0.035'f32,
    ior = 1.34'f32
  )

func defaultWaterFinish*(): Finish =
  ## Clear refractive chilled water (IOR 1.333) with subtle cool tint.
  enamel(
    vec3(0.78, 0.90, 0.96),
    metal = 0.0'f32,
    roughness = 0.025'f32,
    coat = 0.35'f32,
    coatRoughness = 0.02'f32,
    refract = 0.92'f32,
    ior = 1.333'f32
  )

# ---------------------------------------------------------------------------
# Prop Validation
# ---------------------------------------------------------------------------

func validatePropSpec*(spec: PropSpec) =
  ## Validate geometric, cavity, handle bore, and socket keep-out invariants.
  if spec.name.len == 0:
    raise newException(ValueError, "PropSpec requires a non-empty name")
  if not isFinite(spec.boundsCenter) or not isFinite(spec.boundsSize) or
     min(spec.boundsSize[0], min(spec.boundsSize[1], spec.boundsSize[2])) <= 0'f32:
    raise newException(ValueError, "PropSpec requires positive finite boundsSize")
  if not isFinite(spec.massKg) or spec.massKg <= 0'f32:
    raise newException(ValueError, "PropSpec requires positive finite massKg")
  if spec.sockets.len == 0:
    raise newException(ValueError, "PropSpec requires at least one GripSocket")

  if spec.hasCavity:
    validateCavity(spec.cavity)
    if not (spec.cavity.baseY < spec.liquid.fillY and spec.liquid.fillY < spec.cavity.rimY):
      raise newException(
        ValueError,
        "PropSpec liquid fillY must satisfy baseY < fillY < rimY"
      )
    if spec.liquid.damping < 0'f32 or spec.liquid.meniscusM < 0'f32:
      raise newException(ValueError, "PropSpec liquid damping and meniscusM must be nonnegative")

  if spec.handleTorus.hasHandle:
    let boreHeight = 2.0'f32 * (spec.handleTorus.majorR - spec.handleTorus.minorR)
    if boreHeight < 0.018'f32:
      raise newException(
        ValueError,
        "Handle loop bore height must be >= 18 mm (0.018 m) for finger entry"
      )
    if spec.handleTorus.minorR <= 0'f32:
      raise newException(ValueError, "Handle minorR must be positive")

  for s in spec.sockets:
    if s.name.len == 0 or s.sides == {}:
      raise newException(ValueError, "GripSocket requires a non-empty name and at least one HandSide")
    discard unit(s.approachDir)
    discard unit(s.palmNormal)
    discard unit(s.axisU)
    discard unit(s.upV)
    if spec.keepOutCyl.r > 0'f32:
      let inYBand = s.localPos[1] >= spec.keepOutCyl.yMin and s.localPos[1] <= spec.keepOutCyl.yMax
      if inYBand:
        let radial = hypot(s.localPos[0], s.localPos[2])
        if radial < spec.keepOutCyl.r - 1e-4'f32:
          raise newException(
            ValueError,
            "GripSocket '" & s.name & "' lies inside keepOutCyl"
          )
      let appPt = s.localPos + unit(s.approachDir) * 0.06'f32
      let appInY = appPt[1] >= spec.keepOutCyl.yMin and appPt[1] <= spec.keepOutCyl.yMax
      if appInY and hypot(appPt[0], appPt[2]) <= spec.keepOutCyl.r:
        raise newException(
          ValueError,
          "GripSocket '" & s.name & "' approach point intersects keepOutCyl"
        )

# ---------------------------------------------------------------------------
# Parametric Single-Source-of-Truth Prop Builders
# ---------------------------------------------------------------------------

func ceramicMugSpec*(
    height = 0.095'f32,
    baseR = 0.036'f32,
    rimR = 0.044'f32,
    fillFraction = 0.78'f32,
    hot = true,
    liquidFinish = defaultCoffeeFinish(),
    foleyTag = "coffee"
): PropSpec =
  ## Hand-thrown tapered stoneware ceramic mug with ear handle on -X.
  ## Geometry, inner CavityProfile, keepOutCyl, and GripSockets share one source of truth.
  if height < 0.055'f32 or baseR < 0.020'f32 or rimR < 0.022'f32 or
     fillFraction <= 0.05'f32 or fillFraction >= 0.96'f32:
    raise newException(ValueError, "Invalid ceramic mug dimensions or fillFraction")

  let wallT = 0.0042'f32
  let baseY = max(0.008'f32, height * 0.095'f32)
  let rimY = height - 0.0015'f32

  # Single station profile driving both ceramic body and sloshing liquid cavity
  var stations = newSeqOfCap[CavityStation](11)
  let fracY = [0.00'f32, 0.035'f32, 0.095'f32, 0.16'f32, 0.30'f32, 0.48'f32,
               0.66'f32, 0.82'f32, 0.93'f32, 0.985'f32, 1.00'f32]
  for i, f in fracY:
    let y = f * height
    # Subtle footed stoneware profile flaring gently from baseR to rimR
    let footPinch = if i == 0: -0.0022'f32 elif i == 1: -0.0008'f32 else: 0'f32
    let belly = 0.0014'f32 * sin(f * float32(PI))
    let outerR = baseR + (rimR - baseR) * pow(f, 0.85'f32) + belly + footPinch
    let innerR = if y < baseY - 1e-4'f32: 0'f32 else: max(0.005'f32, outerR - wallT)
    stations.add CavityStation(y: y, innerR: innerR, outerR: outerR)

  let cavity = initCavityProfile(stations, baseY = baseY, rimY = rimY)
  let fillY = baseY + (rimY - baseY) * fillFraction
  let maxBarrelR = max(baseR, rimR) + 0.0015'f32

  # Handle centered on -X, sized so inner bore >= 30 mm (>= 18 mm requirement)
  let handleY = height * 0.52'f32
  let midOuterR = cavity.outerRadiusAt(handleY)
  let handleMinorR = clamp(height * 0.056'f32, 0.0045'f32, 0.0068'f32)
  let handleMajorR = max(0.019'f32, height * 0.23'f32)
  let handleCenterX = -(midOuterR + handleMajorR * 0.72'f32)
  let handleCenter = vec3(handleCenterX, handleY, 0'f32)
  let handleSpineX = handleCenterX - handleMajorR
  let boreDiam = 2.0'f32 * (handleMajorR - handleMinorR)

  let handleSocket = GripSocket(
    name: "handle",
    kind: gkHandleLoop,
    localPos: vec3(handleSpineX, handleY, 0'f32),
    approachDir: vec3(-1'f32, 0'f32, 0'f32),
    palmNormal: vec3(1'f32, 0'f32, 0'f32),
    axisU: vec3(0'f32, 0'f32, 1'f32),
    upV: vec3(0'f32, 1'f32, 0'f32),
    aperture: vec3(boreDiam, boreDiam, handleMinorR * 2.0'f32),
    sides: {hsRight, hsLeft},
    priority: 100,
    hotSafe: true
  )

  let bodySocket = GripSocket(
    name: "body",
    kind: gkCylinderWrap,
    localPos: vec3(maxBarrelR + 0.004'f32, height * 0.50'f32, 0'f32),
    approachDir: vec3(1'f32, 0'f32, 0'f32),
    palmNormal: vec3(-1'f32, 0'f32, 0'f32),
    axisU: vec3(0'f32, 0'f32, 1'f32),
    upV: vec3(0'f32, 1'f32, 0'f32),
    aperture: vec3(midOuterR * 2.0'f32, height * 0.55'f32, midOuterR * 2.0'f32),
    sides: {hsRight, hsLeft},
    priority: 40,
    hotSafe: false
  )

  let rimSocket = GripSocket(
    name: "rim",
    kind: gkRimPinch,
    localPos: vec3(rimR + 0.004'f32, height + 0.006'f32, 0'f32),
    approachDir: vec3(0'f32, 1'f32, 0'f32),
    palmNormal: vec3(0'f32, -1'f32, 0'f32),
    axisU: vec3(0'f32, 0'f32, 1'f32),
    upV: vec3(-1'f32, 0'f32, 0'f32),
    aperture: vec3(wallT * 2.0'f32, 0.016'f32, 0.030'f32),
    sides: {hsRight, hsLeft},
    priority: 10,
    hotSafe: false
  )

  let minX = handleSpineX - handleMinorR
  let maxX = maxBarrelR
  result = PropSpec(
    name: "ceramic_mug",
    boundsCenter: vec3(0.5'f32 * (minX + maxX), 0.5'f32 * height, 0'f32),
    boundsSize: vec3(maxX - minX, height, maxBarrelR * 2.0'f32),
    rest: RestBase(footprintRadius: baseR, hold: 0.42'f32, drag: 0.34'f32),
    massKg: 0.34'f32 + 0.24'f32 * fillFraction,
    hot: hot,
    sockets: @[handleSocket, bodySocket, rimSocket],
    hasCavity: true,
    cavity: cavity,
    liquid: LiquidSpec(
      fillY: fillY,
      damping: 0.13'f32,
      meniscusM: 0.0022'f32,
      finish: liquidFinish,
      foleyTag: foleyTag
    ),
    keepOutCyl: (r: maxBarrelR, yMin: 0'f32, yMax: height),
    handleTorus: (hasHandle: true, center: handleCenter, majorR: handleMajorR, minorR: handleMinorR)
  )
  validatePropSpec(result)

func tumblerSpec*(
    height = 0.088'f32,
    baseR = 0.026'f32,
    rimR = 0.036'f32,
    fillFraction = 0.75'f32,
    liquidFinish = defaultWaterFinish(),
    foleyTag = "water"
): PropSpec =
  ## Tapered bistro water tumbler (weighted glass base, flared smooth upper rim).
  ## No handle; primary grip is a calibrated cylinder wrap on the glass barrel.
  if height < 0.050'f32 or baseR < 0.016'f32 or rimR < 0.020'f32 or
     fillFraction <= 0.05'f32 or fillFraction >= 0.96'f32:
    raise newException(ValueError, "Invalid tumbler dimensions or fillFraction")

  let wallT = 0.0028'f32
  let baseY = max(0.011'f32, height * 0.142'f32)
  let rimY = height - 0.0012'f32

  var stations = newSeqOfCap[CavityStation](10)
  let fracY = [0.00'f32, 0.04'f32, 0.142'f32, 0.25'f32, 0.42'f32,
               0.60'f32, 0.72'f32, 0.86'f32, 0.96'f32, 1.00'f32]
  for i, f in fracY:
    let y = f * height
    let outerR = if i == 0: baseR - 0.0006'f32
                 else: baseR + (rimR - baseR) * pow(f, 0.90'f32)
    let innerR = if y < baseY - 1e-4'f32: 0'f32 else: max(0.004'f32, outerR - wallT)
    stations.add CavityStation(y: y, innerR: innerR, outerR: outerR)

  let cavity = initCavityProfile(stations, baseY = baseY, rimY = rimY)
  let fillY = baseY + (rimY - baseY) * fillFraction
  let gripY = height * 0.56'f32
  let gripR = cavity.outerRadiusAt(gripY)

  let bodySocket = GripSocket(
    name: "body",
    kind: gkCylinderWrap,
    localPos: vec3(gripR + 0.004'f32, gripY, 0'f32),
    approachDir: vec3(1'f32, 0'f32, 0'f32),
    palmNormal: vec3(-1'f32, 0'f32, 0'f32),
    axisU: vec3(0'f32, 0'f32, 1'f32),
    upV: vec3(0'f32, 1'f32, 0'f32),
    aperture: vec3(gripR * 2.0'f32, height * 0.50'f32, gripR * 2.0'f32),
    sides: {hsRight, hsLeft},
    priority: 100,
    hotSafe: true
  )

  let rimSocket = GripSocket(
    name: "rim",
    kind: gkRimPinch,
    localPos: vec3(rimR + 0.004'f32, height + 0.005'f32, 0'f32),
    approachDir: vec3(0'f32, 1'f32, 0'f32),
    palmNormal: vec3(0'f32, -1'f32, 0'f32),
    axisU: vec3(0'f32, 0'f32, 1'f32),
    upV: vec3(-1'f32, 0'f32, 0'f32),
    aperture: vec3(wallT * 2.0'f32, 0.015'f32, 0.028'f32),
    sides: {hsRight, hsLeft},
    priority: 20,
    hotSafe: true
  )

  let maxR = max(baseR, rimR)
  result = PropSpec(
    name: "water_tumbler",
    boundsCenter: vec3(0'f32, 0.5'f32 * height, 0'f32),
    boundsSize: vec3(maxR * 2.0'f32, height, maxR * 2.0'f32),
    rest: RestBase(footprintRadius: baseR, hold: 0.35'f32, drag: 0.25'f32),
    massKg: 0.21'f32 + 0.20'f32 * fillFraction,
    hot: false,
    sockets: @[bodySocket, rimSocket],
    hasCavity: true,
    cavity: cavity,
    liquid: LiquidSpec(
      fillY: fillY,
      damping: 0.09'f32,
      meniscusM: 0.0024'f32,
      finish: liquidFinish,
      foleyTag: foleyTag
    ),
    keepOutCyl: (r: gripR, yMin: 0'f32, yMax: height),
    handleTorus: (hasHandle: false, center: vec3(0, 0, 0), majorR: 0'f32, minorR: 0'f32)
  )
  validatePropSpec(result)

func hardcoverBookSpec*(
    width = 0.16'f32,
    thickness = 0.055'f32,
    depth = 0.184'f32,
    massKg = 2.4'f32
): PropSpec =
  ## Heavy hardcover book resting flat on y = 0 with spine (-X), sides (+X), and cradle sockets.
  if width <= 0.04'f32 or thickness <= 0.008'f32 or depth <= 0.05'f32 or massKg <= 0'f32:
    raise newException(ValueError, "Invalid hardcover book dimensions or mass")

  let spineSocket = GripSocket(
    name: "spine",
    kind: gkFlatPinch,
    localPos: vec3(-width * 0.5'f32 - 0.004'f32, thickness * 0.5'f32, 0'f32),
    approachDir: vec3(-1'f32, 0'f32, 0'f32),
    palmNormal: vec3(1'f32, 0'f32, 0'f32),
    axisU: vec3(0'f32, 0'f32, 1'f32),
    upV: vec3(0'f32, 1'f32, 0'f32),
    aperture: vec3(width, thickness, depth),
    sides: {hsRight, hsLeft},
    priority: 100,
    hotSafe: true
  )

  let sidesSocket = GripSocket(
    name: "sides",
    kind: gkFlatPinch,
    localPos: vec3(width * 0.5'f32 + 0.004'f32, thickness * 0.5'f32, 0'f32),
    approachDir: vec3(1'f32, 0'f32, 0'f32),
    palmNormal: vec3(-1'f32, 0'f32, 0'f32),
    axisU: vec3(0'f32, 0'f32, 1'f32),
    upV: vec3(0'f32, 1'f32, 0'f32),
    aperture: vec3(width, thickness, depth),
    sides: {hsRight, hsLeft},
    priority: 80,
    hotSafe: true
  )

  let cradleSocket = GripSocket(
    name: "cradle",
    kind: gkCradleSupport,
    localPos: vec3(0'f32, -0.004'f32, 0'f32),
    approachDir: vec3(0'f32, -1'f32, 0'f32),
    palmNormal: vec3(0'f32, 1'f32, 0'f32),
    axisU: vec3(1'f32, 0'f32, 0'f32),
    upV: vec3(0'f32, 0'f32, 1'f32),
    aperture: vec3(width, thickness, depth),
    sides: {hsRight, hsLeft},
    priority: 50,
    hotSafe: true
  )

  result = PropSpec(
    name: "hardcover_book",
    boundsCenter: vec3(0'f32, thickness * 0.5'f32, 0'f32),
    boundsSize: vec3(width, thickness, depth),
    rest: RestBase(footprintRadius: 0.5'f32 * min(width, depth), hold: 0.55'f32, drag: 0.48'f32),
    massKg: massKg,
    hot: false,
    sockets: @[spineSocket, sidesSocket, cradleSocket],
    hasCavity: false,
    keepOutCyl: (r: 0'f32, yMin: 0'f32, yMax: 0'f32),
    handleTorus: (hasHandle: false, center: vec3(0, 0, 0), majorR: 0'f32, minorR: 0'f32)
  )
  validatePropSpec(result)

# ---------------------------------------------------------------------------
# Grip Socket Selection & 6-DOF Analytical Clearance Solving
# ---------------------------------------------------------------------------

func selectGripSocket*(spec: PropSpec, side: HandSide, preferred = ""): GripSocket =
  ## Auto-select the highest-priority safe socket for `side`.
  ## When `spec.hot` is true, `hotSafe` / `gkHandleLoop` sockets are strongly preferred over
  ## bare barrel wraps so hands never grab a scalding mug by the middle.
  if spec.sockets.len == 0:
    raise newException(ValueError, "PropSpec has no grip sockets: " & spec.name)

  if preferred.len > 0:
    for s in spec.sockets:
      if s.name == preferred and side in s.sides:
        return s
    raise newException(ValueError, "No socket '" & preferred & "' compatible with " & $side)

  var found = false
  var bestScore = low(int)
  for s in spec.sockets:
    if side notin s.sides:
      continue
    var score = s.priority
    if spec.hot:
      if s.hotSafe:
        score += 1000
      else:
        score -= 1000
      if s.kind == gkHandleLoop:
        score += 500
    if not found or score > bestScore:
      found = true
      bestScore = score
      result = s

  if not found:
    raise newException(ValueError, "No grip socket available for " & $side & " on " & spec.name)

func computeFingerClearance(spec: PropSpec, s: GripSocket): float32 =
  ## Analytical minimum clearance (metres) between the engaged finger envelope and the barrel
  ## keep-out cylinder (or prop bounding face for non-cylindrical props).
  if spec.keepOutCyl.r > 0'f32:
    let radial = hypot(s.localPos[0], s.localPos[2])
    case s.kind
    of gkHandleLoop:
      # Inner finger pad sits inside the outer loop strap (~14 mm inward from outer strap spine)
      let innerFingerOffset = if spec.handleTorus.hasHandle:
          min(0.014'f32, max(0.006'f32, spec.handleTorus.majorR - spec.handleTorus.minorR))
        else:
          0.012'f32
      let barrelR = if spec.hasCavity:
          max(spec.keepOutCyl.r, spec.cavity.outerRadiusAt(s.localPos[1]))
        else:
          spec.keepOutCyl.r
      return radial - innerFingerOffset - barrelR
    of gkRimPinch:
      let aboveTop = s.localPos[1] - spec.keepOutCyl.yMax
      let outSide = radial - spec.keepOutCyl.r
      return max(aboveTop, outSide)
    else:
      return radial - spec.keepOutCyl.r
  else:
    # Box-like prop: signed distance outside the closest axis-aligned face
    let half = spec.boundsSize * 0.5'f32
    let rel = s.localPos - spec.boundsCenter
    let dx = abs(rel[0]) - half[0]
    let dy = abs(rel[1]) - half[1]
    let dz = abs(rel[2]) - half[2]
    max(dx, max(dy, dz))

func solveSocketGrip*(
    spec: PropSpec,
    propPose: Pose,
    side: HandSide,
    preferred = "",
    approachDist = 0.06'f32
): SolvedGrip =
  ## Solve full 6-DOF world wrist pose, pre-grasp approach point, palm anchor, and
  ## analytical finger-vs-barrel clearance for grabbing `spec` at `propPose`.
  if not isFinite(propPose) or not isFinite(approachDist) or approachDist <= 0'f32:
    raise newException(ValueError, "solveSocketGrip requires finite propPose and positive approachDist")

  let sock = selectGripSocket(spec, side, preferred)
  let appDir = unit(sock.approachDir)
  let zAxis = unit(sock.palmNormal)
  let rawUp = sock.upV - zAxis * dot(sock.upV, zAxis)
  let yAxis = if length(rawUp) > 1e-5'f32:
      unit(rawUp)
    else:
      unit(cross(zAxis, if abs(zAxis[1]) < 0.85'f32: vec3(0, 1, 0) else: vec3(1, 0, 0)))
  let sideSign = if side == hsRight: 1'f32 else: -1'f32
  let xAxis = unit(cross(yAxis, zAxis)) * sideSign
  let orthoY = unit(cross(zAxis, xAxis))

  let wristBack = case sock.kind
    of gkHandleLoop, gkCylinderWrap, gkShaftPower: 0.046'f32
    of gkRimPinch, gkFlatPinch: 0.036'f32
    of gkCradleSupport: 0.040'f32

  let wristLocal = sock.localPos + appDir * wristBack
  let localPose = fromColumns[Local, Local](
    vec4(xAxis[0], xAxis[1], xAxis[2], 0'f32),
    vec4(orthoY[0], orthoY[1], orthoY[2], 0'f32),
    vec4(zAxis[0], zAxis[1], zAxis[2], 0'f32),
    vec4(wristLocal[0], wristLocal[1], wristLocal[2], 1'f32)
  )

  let palmWorld = apply(propPose, localPoint(sock.localPos[0], sock.localPos[1], sock.localPos[2])).rawVec3
  let appLocal = sock.localPos + appDir * approachDist
  let appWorld = apply(propPose, localPoint(appLocal[0], appLocal[1], appLocal[2])).rawVec3

  SolvedGrip(
    socket: sock,
    wristWorld: propPose * localPose,
    approachWorld: appWorld,
    palmPoint: palmWorld,
    fingerClearanceM: computeFingerClearance(spec, sock)
  )

# ---------------------------------------------------------------------------
# Exact Prop-to-Prop Clink & Prop-Mastered Hand Placement
# ---------------------------------------------------------------------------

func measureOuterRadiusAtY*(mesh: Mesh, yMin, yMax: float32): tuple[maxRadius, contactY: float32] =
  ## Scan all vertices of `mesh` with `v.y in [yMin, yMax]` and return the exact
  ## maximum horizontal radius `sqrt(v.x^2 + v.z^2)` and its `y` height (e.g. widest
  ## belly of a revolved wine glass bowl).
  if mesh == nil or mesh.vertices.len == 0:
    raise newException(ValueError, "measureOuterRadiusAtY requires a non-empty mesh")
  if not (isFinite(yMin) and isFinite(yMax) and yMin <= yMax):
    raise newException(ValueError, "measureOuterRadiusAtY requires finite yMin <= yMax")
  var found = false
  var bestR = -1.0'f32
  var bestY = 0.0'f32
  for v in mesh.vertices:
    let p = v.rawVec3
    if p[1] >= yMin and p[1] <= yMax:
      let r = hypot(p[0], p[2])
      if not found or r > bestR:
        found = true
        bestR = r
        bestY = p[1]
  if not found:
    raise newException(ValueError, "measureOuterRadiusAtY found no vertices in [yMin, yMax]")
  (maxRadius: bestR, contactY: bestY)

proc planGlassClink*(
    meshA, meshB: Mesh,
    restA, restB, clinkCenter: Vec3,
    lift: float32,
    tiltRad = 0.105'f32,
    clinkImpulse = 0.0'f32,
    gripLocalY = 0.068'f32,
    contactGapM = 0.001'f32,
    bowlYMin = 0.10'f32,
    bowlYMax = 0.24'f32
): ClinkPlan =
  ## Plan exact crystal-to-crystal glass clink poses from measured bowl geometry.
  ## Glass A tilts inward with `roll(-tiltRad)` (left -> +X) and glass B tilts inward
  ## with `roll(+tiltRad)` (right -> -X) so that at `lift = 1.0` and `clinkImpulse = 0.0`
  ## their innermost tilted bowl surfaces meet at `clinkCenter` with exact clearance
  ## `contactGapM` (zero gap, zero interpenetration).
  if meshA == nil or meshB == nil or meshA.vertices.len == 0 or meshB.vertices.len == 0:
    raise newException(ValueError, "planGlassClink requires non-empty meshA and meshB")
  if not (isFinite(restA) and isFinite(restB) and isFinite(clinkCenter) and
          isFinite(lift) and isFinite(tiltRad) and isFinite(clinkImpulse) and
          isFinite(gripLocalY) and isFinite(contactGapM) and contactGapM >= 0'f32 and
          isFinite(bowlYMin) and isFinite(bowlYMax) and bowlYMin <= bowlYMax):
    raise newException(ValueError, "planGlassClink requires finite parameters and contactGapM >= 0")

  # Validate bowl bands & measure exact widest radii on both glasses
  discard measureOuterRadiusAtY(meshA, bowlYMin, bowlYMax)
  discard measureOuterRadiusAtY(meshB, bowlYMin, bowlYMax)

  let fullRotA = roll(radians(-tiltRad))
  let fullRotB = roll(radians(tiltRad))

  # Collect bowl vertices and find the exact innermost horizontal extreme of each tilted bowl
  var bowlA = newSeqOfCap[Point[Local]](meshA.vertices.len)
  var maxXA = -Inf.float32
  var contactYA = 0.0'f32
  var contactIdxA = 0
  for v in meshA.vertices:
    let y = v.rawVec3[1]
    if y >= bowlYMin and y <= bowlYMax:
      let idx = bowlA.len
      bowlA.add v
      let rv = apply(fullRotA, v).rawVec3
      if rv[0] > maxXA:
        maxXA = rv[0]
        contactYA = rv[1]
        contactIdxA = idx

  var bowlB = newSeqOfCap[Point[Local]](meshB.vertices.len)
  var minXB = Inf.float32
  var contactYB = 0.0'f32
  var contactIdxB = 0
  for v in meshB.vertices:
    let y = v.rawVec3[1]
    if y >= bowlYMin and y <= bowlYMax:
      let idx = bowlB.len
      bowlB.add v
      let rv = apply(fullRotB, v).rawVec3
      if rv[0] < minXB:
        minXB = rv[0]
        contactYB = rv[1]
        contactIdxB = idx

  # Exact X/Y offsets so rotated extreme points touch at clinkCenter with gap = contactGapM
  let halfGap = contactGapM * 0.5'f32
  let dxA = -(maxXA + halfGap)
  let dxB = -minXB + halfGap
  let targetPosA = vec3(clinkCenter[0] + dxA, clinkCenter[1] - contactYA, clinkCenter[2])
  let targetPosB = vec3(clinkCenter[0] + dxB, clinkCenter[1] - contactYB, clinkCenter[2])

  let u = clamp(lift, 0.0'f32, 1.0'f32)
  let recoil = 0.003'f32 * clinkImpulse
  let posA = restA + (targetPosA - restA) * u - vec3(recoil, 0.0'f32, 0.0'f32)
  let posB = restB + (targetPosB - restB) * u + vec3(recoil, 0.0'f32, 0.0'f32)
  let tilt = tiltRad * u

  let poseA = moveBy(posA[0], posA[1], posA[2]) * roll(radians(-tilt))
  let poseB = moveBy(posB[0], posB[1], posB[2]) * roll(radians(tilt))

  let gripLocal = localPoint(0.0'f32, gripLocalY, 0.0'f32)
  let gripWorldA = apply(poseA, gripLocal).rawVec3
  let gripWorldB = apply(poseB, gripLocal).rawVec3

  # Transform bowl vertices into world space and compute exact minimum vertex-to-vertex gap
  var wA = newSeq[Vec3](bowlA.len)
  var maxWorldXA = -Inf.float32
  for i, v in bowlA:
    let p = apply(poseA, v).rawVec3
    wA[i] = p
    if p[0] > maxWorldXA: maxWorldXA = p[0]

  var wB = newSeq[Vec3](bowlB.len)
  var minWorldXB = Inf.float32
  for i, v in bowlB:
    let p = apply(poseB, v).rawVec3
    wB[i] = p
    if p[0] < minWorldXB: minWorldXB = p[0]

  let seedA = wA[contactIdxA]
  let seedB = wB[contactIdxB]
  let seedDiff = seedB - seedA
  var minDist2 = dot(seedDiff, seedDiff)
  var bestA = seedA
  var bestB = seedB

  for a in wA:
    if a[0] < minWorldXB:
      let dx = minWorldXB - a[0]
      if dx * dx >= minDist2:
        continue
    for b in wB:
      let dx = b[0] - a[0]
      let dx2 = dx * dx
      if dx2 >= minDist2:
        continue
      let dy = b[1] - a[1]
      let dz = b[2] - a[2]
      let d2 = dx2 + dy * dy + dz * dz
      if d2 < minDist2:
        minDist2 = d2
        bestA = a
        bestB = b

  ClinkPlan(
    poseA: poseA,
    poseB: poseB,
    gripWorldA: gripWorldA,
    gripWorldB: gripWorldB,
    contactPoint: (bestA + bestB) * 0.5'f32,
    bowlGapM: sqrt(max(0.0'f32, minDist2))
  )

func wristPoseForPropGrip*(
    gripWorld, forearmDir, palmHintDir: Vec3,
    pinchLocalInHand: Vec3,
    leftHand: bool
): Pose =
  ## Prop-mastered hand placement matching `HandModel` local axes:
  ## `+Y` follows `forearmDir`, `+Z` follows orthogonalized `palmHintDir`, and X is
  ## reflected for the right hand (`leftHand = false`). Translates the wrist so that
  ## `apply(result, pinchLocalInHand) == gripWorld` to `< 1e-5 m`, keeping prop contact
  ## mathematically locked while the hand and arm meet the stem.
  if not (isFinite(gripWorld) and isFinite(forearmDir) and isFinite(palmHintDir) and
          isFinite(pinchLocalInHand)):
    raise newException(ValueError, "wristPoseForPropGrip requires finite vectors")
  if length(forearmDir) <= 1e-6'f32:
    raise newException(ValueError, "wristPoseForPropGrip requires non-zero forearmDir")

  let yAxis = unit(forearmDir)
  let rawZ = palmHintDir - yAxis * dot(palmHintDir, yAxis)
  let zAxis = if length(rawZ) > 1e-5'f32:
      unit(rawZ)
    else:
      unit(cross(yAxis, if abs(yAxis[1]) < 0.85'f32: vec3(0'f32, 1'f32, 0'f32) else: vec3(1'f32, 0'f32, 0'f32)))
  let rawX = unit(cross(yAxis, zAxis))
  let xAxis = if leftHand: rawX else: rawX * -1.0'f32

  let rotatedPinch = xAxis * pinchLocalInHand[0] +
                     yAxis * pinchLocalInHand[1] +
                     zAxis * pinchLocalInHand[2]
  let wristPos = gripWorld - rotatedPinch

  fromColumns[Local, Local](
    vec4(xAxis[0], xAxis[1], xAxis[2], 0'f32),
    vec4(yAxis[0], yAxis[1], yAxis[2], 0'f32),
    vec4(zAxis[0], zAxis[1], zAxis[2], 0'f32),
    vec4(wristPos[0], wristPos[1], wristPos[2], 1'f32)
  )

# ---------------------------------------------------------------------------
# Live 3D Trajectory Slosh Recording & Sampling
# ---------------------------------------------------------------------------

proc recordContainerSlosh*(
    spec: PropSpec,
    poseAt: proc(t: Tick): Pose {.closure.},
    duration: Tick,
    stepTicks = 480,
    gravity = 9.81'f32
): SloshTrack =
  ## Integrate live 3D inertial liquid slosh along ANY 6-DOF Pose(t) trajectory.
  ## Computes world acceleration aWorld via second differences, transforms effective gravity
  ## gLocal = R_inv * ([0, -g, 0] - aWorld) into the moving/tilting container frame, and
  ## records SloshSamples at fixed `stepTicks` intervals (default 480 ticks = 10 ms at 48 kHz).
  if not spec.hasCavity:
    raise newException(ValueError, "recordContainerSlosh requires a PropSpec with hasCavity = true")
  if int64(duration) <= 0 or stepTicks <= 0:
    raise newException(ValueError, "Expected positive duration and stepTicks")
  if poseAt == nil:
    raise newException(ValueError, "Expected non-nil poseAt trajectory callback")

  let nSteps = int((int64(duration) + int64(stepTicks) - 1) div int64(stepTicks))
  let dt = float32(stepTicks) / 48000.0'f32
  let invDt2 = 1.0'f32 / (dt * dt)

  var poses = newSeq[Pose](nSteps + 1)
  var pos = newSeq[Vec3](nSteps + 1)
  for k in 0..nSteps:
    let t = Tick(min(int64(duration), int64(k) * int64(stepTicks)))
    let p = poseAt(t)
    if not isFinite(p):
      raise newException(ValueError, "Non-finite Pose at step " & $k)
    poses[k] = p
    pos[k] = p.translationPart

  let params = initSloshParams(
    fillY = spec.liquid.fillY,
    damping = spec.liquid.damping,
    meniscusM = spec.liquid.meniscusM,
    gravity = gravity
  )
  var state: SloshState
  var samples = newSeq[SloshSample](nSteps + 1)

  for k in 0..nSteps:
    let aWorld =
      if k == 0 or nSteps < 2:
        vec3(0'f32, 0'f32, 0'f32)
      elif k < nSteps:
        (pos[k + 1] - pos[k] * 2.0'f32 + pos[k - 1]) * invDt2
      else:
        (pos[k] - pos[k - 1] * 2.0'f32 + pos[k - 2]) * invDt2

    let gWorldEff = vec3(0'f32, -gravity, 0'f32) - aWorld
    let invP = inverse(poses[k])
    if invP.issues.len > 0:
      raise newException(ValueError, "Singular container pose at step " & $k)
    let gLoc = apply(invP.value, Direction[Local](gWorldEff)).rawVec3
    let stepDt = if k == 0: 0'f32 else: dt
    samples[k] = stepSlosh(state, spec.cavity, params, [gLoc[0], gLoc[1], gLoc[2]], stepDt)

  SloshTrack(stepTicks: int64(stepTicks), duration: duration, samples: samples)

func sloshAt*(track: SloshTrack, t: Tick): SloshSample =
  ## Smoothly sample a recorded SloshTrack at any 48 kHz tick.
  if track.samples.len == 0 or track.stepTicks <= 0:
    return default(SloshSample)
  let clamped = clamp(int64(t), 0'i64, int64(track.duration))
  let fIdx = float64(clamped) / float64(track.stepTicks)
  let i0 = min(track.samples.len - 1, max(0, int(floor(fIdx))))
  let i1 = min(track.samples.len - 1, i0 + 1)
  let u = float32(clamp(fIdx - float64(i0), 0.0, 1.0))
  let a = track.samples[i0]
  let b = track.samples[i1]
  let sx = a.slopeX + (b.slopeX - a.slopeX) * u
  let sz = a.slopeZ + (b.slopeZ - a.slopeZ) * u
  let sr = a.spillRate + (b.spillRate - a.spillRate) * u
  SloshSample(
    slopeX: sx,
    slopeZ: sz,
    ripple: a.ripple + (b.ripple - a.ripple) * u,
    peakWallY: a.peakWallY + (b.peakWallY - a.peakWallY) * u,
    spillRate: sr,
    spillAngleRad: if hypot(sx, sz) > 1e-6'f32: arctan2(sz, sx) else: 0'f32,
    waveEnergy: max(0'f32, a.waveEnergy + (b.waveEnergy - a.waveEnergy) * u),
    spilling: sr > 0'f32 or (a.spilling and b.spilling)
  )

# ---------------------------------------------------------------------------
# Unified Geometry & Liquid Mesh Emission
# ---------------------------------------------------------------------------

proc vesselBodyMesh*(spec: PropSpec, sides = 72): Mesh =
  ## Build a watertight revolved vessel mesh directly from `spec.cavity.stations`.
  if not spec.hasCavity:
    raise newException(ValueError, "vesselBodyMesh requires spec.hasCavity = true")
  let st = spec.cavity.stations
  var profile = newSeqOfCap[Profile](st.len * 2 + 6)
  # Bottom center -> outer wall up -> rounded rim -> inner cavity down -> inner floor center
  profile.add (0.0008'f32, st[0].y)
  for s in st:
    profile.add (max(0.001'f32, s.outerR), s.y)
  let top = st[^1]
  let lipMidR = 0.5'f32 * (top.outerR + top.innerR)
  profile.add (lipMidR, top.y + 0.0010'f32)
  profile.add (max(0.001'f32, top.innerR), top.y)
  for i in countdown(st.len - 2, 0):
    if st[i].y > spec.cavity.baseY + 0.0004'f32 and st[i].innerR > 0.001'f32:
      profile.add (st[i].innerR, st[i].y)
  let floorR = max(0.002'f32, spec.cavity.innerRadiusAt(spec.cavity.baseY))
  profile.add (floorR, spec.cavity.baseY)
  profile.add (0.0008'f32, spec.cavity.baseY)
  result = revolve(profile, sides)

proc vesselHandleMesh*(spec: PropSpec, sides = 18, steps = 32): Mesh =
  ## Build a smooth pulled-strap ear handle directly from `spec.handleTorus`.
  if not spec.handleTorus.hasHandle:
    raise newException(ValueError, "vesselHandleMesh requires handleTorus.hasHandle = true")
  let cx0 = spec.handleTorus.center[0]
  let cy0 = spec.handleTorus.center[1]
  let cz0 = spec.handleTorus.center[2]
  let maj = spec.handleTorus.majorR
  let minR = spec.handleTorus.minorR
  let angStart = 0.15'f32 * float32(PI)
  let angEnd = 1.85'f32 * float32(PI)

  patch(sides, steps, proc(u, v: float32): Point[Local] =
    let angU = u * Turn
    let cosU = cos(angU)
    let sinU = -sin(angU) # right-handed outward normal when swept from angStart to angEnd
    let ang = angStart + (angEnd - angStart) * v
    let cosAng = cos(ang)
    let sinAng = sin(ang)
    # Slight graceful vertical ear elongation
    let px = cx0 + maj * cosAng
    let py = cy0 + maj * 1.06'f32 * sinAng
    # Tangent dP/dAng = (-maj*sin, maj*1.06*cos)
    let tx = -sinAng
    let ty = 1.06'f32 * cosAng
    let tLen = max(1e-5'f32, hypot(tx, ty))
    # Outward radial normal in XY plane = (ty/tLen, -tx/tLen)
    let nx = ty / tLen
    let ny = -tx / tLen
    # Flared clay fillets near the wall join, tucking cleanly inside wall thickness at v=0/1
    let fillet = 1.0'f32 + 0.32'f32 * (exp(-pow((v - 0.08'f32) * 10.0'f32, 2.0'f32)) +
                                      exp(-pow((v - 0.92'f32) * 10.0'f32, 2.0'f32)))
    let endTuck = ease(0.0'f32, 0.05'f32, v) * ease(0.0'f32, 0.05'f32, 1.0'f32 - v)
    let rRad = minR * (0.28'f32 + 0.44'f32 * endTuck) * fillet
    let rWid = minR * (0.65'f32 + 0.65'f32 * endTuck) * (1.0'f32 + 0.20'f32 * (fillet - 1.0'f32))
    localPoint(px + nx * rRad * cosU, py + ny * rRad * cosU, cz0 + rWid * sinU),
    wrapU = true
  )

proc boxPropMesh*(center, size: Vec3): Mesh =
  ## Crisp 6-face outward-normal box mesh centered at `center` with dimensions `size`.
  let hx = size[0] * 0.5'f32
  let hy = size[1] * 0.5'f32
  let hz = size[2] * 0.5'f32
  let cx = center[0]; let cy = center[1]; let cz = center[2]
  result = Mesh()
  template addQuad(p0, p1, p2, p3: Point[Local], n: Normal[Local]) =
    let base = result.vertices.len.int32
    result.vertices.add [p0, p1, p2, p3]
    result.normals.add [n, n, n, n]
    result.uv.add [[0'f32, 0'f32], [1'f32, 0'f32], [1'f32, 1'f32], [0'f32, 1'f32]]
    result.triangles.add [base, base + 1, base + 2]
    result.triangles.add [base, base + 2, base + 3]

  # +Z front
  addQuad(
    localPoint(cx - hx, cy - hy, cz + hz), localPoint(cx + hx, cy - hy, cz + hz),
    localPoint(cx + hx, cy + hy, cz + hz), localPoint(cx - hx, cy + hy, cz + hz),
    localNormal(0, 0, 1))
  # -Z back
  addQuad(
    localPoint(cx + hx, cy - hy, cz - hz), localPoint(cx - hx, cy - hy, cz - hz),
    localPoint(cx - hx, cy + hy, cz - hz), localPoint(cx + hx, cy + hy, cz - hz),
    localNormal(0, 0, -1))
  # +X right
  addQuad(
    localPoint(cx + hx, cy - hy, cz + hz), localPoint(cx + hx, cy - hy, cz - hz),
    localPoint(cx + hx, cy + hy, cz - hz), localPoint(cx + hx, cy + hy, cz + hz),
    localNormal(1, 0, 0))
  # -X left
  addQuad(
    localPoint(cx - hx, cy - hy, cz - hz), localPoint(cx - hx, cy - hy, cz + hz),
    localPoint(cx - hx, cy + hy, cz + hz), localPoint(cx - hx, cy + hy, cz - hz),
    localNormal(-1, 0, 0))
  # +Y top
  addQuad(
    localPoint(cx - hx, cy + hy, cz + hz), localPoint(cx + hx, cy + hy, cz + hz),
    localPoint(cx + hx, cy + hy, cz - hz), localPoint(cx - hx, cy + hy, cz - hz),
    localNormal(0, 1, 0))
  # -Y bottom
  addQuad(
    localPoint(cx - hx, cy - hy, cz - hz), localPoint(cx + hx, cy - hy, cz - hz),
    localPoint(cx + hx, cy - hy, cz + hz), localPoint(cx - hx, cy - hy, cz + hz),
    localNormal(0, -1, 0))
  result.validate()

proc liquidMesh*(
    spec: PropSpec,
    slosh: SloshSample,
    radialRings = 14,
    angularSides = 40
): Mesh =
  ## Convert `buildConformingLiquidMesh` into a validated Sculpt `Mesh`.
  if not spec.hasCavity:
    raise newException(ValueError, "liquidMesh requires spec.hasCavity = true")
  let params = initSloshParams(
    fillY = spec.liquid.fillY,
    damping = spec.liquid.damping,
    meniscusM = spec.liquid.meniscusM
  )
  let raw = buildConformingLiquidMesh(
    spec.cavity, params, slosh,
    radialRings = radialRings,
    angularSides = angularSides
  )
  result = Mesh(
    vertices: newSeq[Point[Local]](raw.vertices.len),
    normals: newSeq[Normal[Local]](raw.normals.len),
    uv: raw.uvs,
    triangles: raw.triangles
  )
  for i, v in raw.vertices:
    result.vertices[i] = localPoint(v[0], v[1], v[2])
  for i, n in raw.normals:
    result.normals[i] = localNormal(n[0], n[1], n[2])
  result.validate()

proc emitProp*(
    art: var Sculpture,
    site: Mount,
    spec: PropSpec,
    propPose: Pose,
    bodyFinish: Finish,
    slosh = default(SloshSample),
    handleFinish = bodyFinish,
    mountName = ""
) =
  ## Emit the vessel/prop body, optional handle, and live wall-conforming liquid mesh
  ## into `art` under `site` at `propPose`.
  validatePropSpec(spec)
  let name = if mountName.len > 0: mountName else: spec.name
  let propMount = site.child(name, propPose)
  if spec.hasCavity:
    art.put(propMount, "body", vesselBodyMesh(spec), bodyFinish)
    if spec.handleTorus.hasHandle:
      art.put(propMount, "handle", vesselHandleMesh(spec), handleFinish)
    art.put(propMount, "liquid", liquidMesh(spec, slosh), spec.liquid.finish)
  else:
    art.put(propMount, "body", boxPropMesh(spec.boundsCenter, spec.boundsSize), bodyFinish)

# ---------------------------------------------------------------------------
# 48 kHz Slosh & Spill Foley Emission
# ---------------------------------------------------------------------------

proc addSloshFoley*(
    stage: var SoundStage,
    spec: PropSpec,
    track: SloshTrack,
    poseAt: proc(t: Tick): Pose {.closure.},
    mic = listener(worldPoint(0, 1.5, 2.0), worldPoint(0, 0.85, 0)),
    splashEnergyThreshold = 0.0025'f32
) =
  ## Emit 48 kHz continuous slosh control energy (`slosh.<tag>`) and discrete rim-splash
  ## (`splash.<tag>`) and spill (`spill.<tag>`) impacts into `foley.SoundStage`.
  if not spec.hasCavity or track.samples.len == 0:
    return
  if poseAt == nil:
    raise newException(ValueError, "addSloshFoley requires a non-nil poseAt callback")

  let tag = if spec.liquid.foleyTag.len > 0: spec.liquid.foleyTag else: spec.name
  let sloshId = "slosh." & tag
  let spillRateId = "spill_rate." & tag
  let splashId = "splash." & tag
  let spillId = "spill." & tag
  let rimR = spec.cavity.innerRadiusAt(spec.cavity.rimY)
  let durTicks = int64(track.duration)
  let splashCooldown = 5760'i64  # 120 ms refractory window at 48 kHz
  let spillCooldown = 7200'i64   # 150 ms spill pulse interval at 48 kHz

  var lastSplashTick = -splashCooldown
  var lastSpillTick = -spillCooldown
  var prevSpilling = false
  var prevEnergy = 0'f32
  var lastEmittedTick = -1'i64

  for k, s in track.samples:
    let rawTick = int64(k) * track.stepTicks
    if rawTick >= durTicks or rawTick <= lastEmittedTick:
      continue
    let t = Tick(rawTick)
    lastEmittedTick = rawTick

    let pose = poseAt(t)
    let liquidPtLocal = localPoint(0'f32, spec.liquid.fillY, 0'f32)
    let liquidWorldVec = apply(pose, liquidPtLocal).rawVec3
    let liquidWorld = worldPoint(liquidWorldVec[0], liquidWorldVec[1], liquidWorldVec[2])

    # Continuous slosh energy control curve
    stage.control(sloshId, t, max(0'f32, s.waveEnergy), mic, liquidWorld)

    # Continuous spill rate control curve
    if s.spillRate > 0'f32 or prevSpilling:
      stage.control(spillRateId, t, max(0'f32, s.spillRate), mic, liquidWorld)

    # Discrete rim-splash impact on rising wave energy spikes
    let risingPeak = s.waveEnergy >= splashEnergyThreshold and s.waveEnergy > prevEnergy * 1.15'f32
    if risingPeak and (rawTick - lastSplashTick >= splashCooldown):
      let crestLocal = localPoint(
        rimR * cos(s.spillAngleRad),
        min(spec.cavity.rimY, s.peakWallY),
        -rimR * sin(s.spillAngleRad)
      )
      let crestVec = apply(pose, crestLocal).rawVec3
      let crestWorld = worldPoint(crestVec[0], crestVec[1], crestVec[2])
      let imp = clamp(sqrt(s.waveEnergy) * 0.45'f32, 0.02'f32, 1.0'f32)
      stage.impact(splashId, t, imp, mic, crestWorld)
      lastSplashTick = rawTick

    # Discrete spill impact on spill onset and sustained overflow pulses
    if s.spilling and ((not prevSpilling) or (rawTick - lastSpillTick >= spillCooldown)):
      let rimLocal = localPoint(
        rimR * cos(s.spillAngleRad),
        spec.cavity.rimY,
        -rimR * sin(s.spillAngleRad)
      )
      let rimVec = apply(pose, rimLocal).rawVec3
      let rimWorld = worldPoint(rimVec[0], rimVec[1], rimVec[2])
      let imp = clamp(0.08'f32 + s.spillRate * 0.60'f32, 0.05'f32, 1.5'f32)
      stage.impact(spillId, t, imp, mic, rimWorld)
      lastSpillTick = rawTick

    prevSpilling = s.spilling
    prevEnergy = s.waveEnergy
