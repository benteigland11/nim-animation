## Cylindrical / right-handed Cartesian frame for an axisymmetric vessel.
## Origin: center of the vessel's resting bottom base.
## +Y: vertically upward along the vessel axis of symmetry (metres).
## +X: right in the vessel's local horizontal plane (metres).
## +Z: forward in the vessel's local horizontal plane (metres, right-hand rule).
## Angles are in radians, lengths in metres (or any consistent length unit matching gravity),
## time in seconds, and acceleration in m/s^2.

import std/math

const
  Lambda11* = 1.8411838'f32  ## First root of J1'(x) = 0 for axisymmetric (m=1, n=1) slosh mode.
  J1AtLambda11* = 0.5818652'f32  ## J1(Lambda11), used to normalize mode amplitude at the wall.
  Lambda01* = 3.8317060'f32  ## First positive root of J0'(x) = 0 for concentric (m=0, n=1) ripple.
  J0AtLambda01* = -0.4027594'f32  ## J0(Lambda01) evaluated at the inner wall.
  MeniscusDecayM* = 0.0025'f32  ## Capillary meniscus exponential decay length (metres).

type
  Vec3f* = array[3, float32]  ## 3D vector [x, y, z] in metres or m/s^2.

  CavityStation* = object
    y*: float32       ## Axial height from vessel base (metres, monotonically increasing).
    innerR*: float32  ## Inner liquid cavity radius at height y (metres, >= 0).
    outerR*: float32  ## Outer vessel wall radius at height y (metres, >= innerR).

  CavityProfile* = object
    stations*: seq[CavityStation]  ## Shared axial station profile for both vessel body and liquid.
    baseY*: float32                ## Inner cavity floor height (metres).
    rimY*: float32                 ## Inner cavity rim height (metres, > baseY).

  SloshParams* = object
    fillY*: float32          ## Rest liquid surface height (metres, baseY < fillY < rimY).
    damping*: float32        ## Modal damping ratio zeta for (1,1) slosh (dimensionless, >= 0, default 0.12).
    meniscusM*: float32      ## Capillary perimeter meniscus climb height (metres, >= 0, default 0.0022).
    rippleDamping*: float32  ## Concentric (0,1) ripple damping ratio (dimensionless, >= 0, default 0.22).
    gravity*: float32        ## Nominal gravitational acceleration (m/s^2, > 0, default 9.81).
    maxSlope*: float32       ## Maximum dimensionless modal slope magnitude clamp (default 1.8).

  SloshState* = object
    qx*, qz*: float32     ## Dimensionless modal surface slopes along local +X and +Z.
    vx*, vz*: float32     ## Time derivatives of qx and qz (1/s).
    rAmp*, rVel*: float32 ## Concentric vertical-heave ripple amplitude (metres) and velocity (m/s).
    prevGEff*: float32    ## Previous effective downward gravity magnitude (m/s^2).
    initialized*: bool    ## True after the first integration step.

  SloshSample* = object
    slopeX*, slopeZ*: float32  ## Free-surface slope along local +X and +Z (dimensionless rise/run).
    ripple*: float32           ## Concentric ripple center amplitude (metres).
    peakWallY*: float32        ## Unclamped peak liquid elevation at the inner wall (metres).
    spillRate*: float32        ## Nonnegative spill overflow speed proxy (m/s, > 0 when spilling).
    spillAngleRad*: float32    ## Azimuth angle of highest crest in local XZ plane (radians).
    waveEnergy*: float32       ## Nonnegative specific modal wave energy (J/kg).
    spilling*: bool            ## True when peakWallY exceeds cavity.rimY.

  RawLiquidMesh* = object
    vertices*: seq[Vec3f]              ## Vertex positions [x, y, z] in vessel local space (metres).
    normals*: seq[Vec3f]               ## Unit outward normals [nx, ny, nz].
    uvs*: seq[array[2, float32]]       ## Normalized texture coordinates [u, v] in [0, 1].
    triangles*: seq[array[3, int32]]   ## Counterclockwise triangle vertex indices.

func isFiniteVal(x: float32): bool {.inline.} =
  classify(x) notin {fcNan, fcInf, fcNegInf}

func isFiniteVec(v: Vec3f): bool {.inline.} =
  isFiniteVal(v[0]) and isFiniteVal(v[1]) and isFiniteVal(v[2])

func besselJ0*(x: float32): float32 =
  ## Accurate J0(x) via alternating power series for |x| <= 8.
  let halfX = float64(x) * 0.5
  let sq = -(halfX * halfX)
  var term = 1.0
  var sum = 1.0
  for k in 1..12:
    let kf = float64(k)
    term = term * sq / (kf * kf)
    sum += term
  float32(sum)

func besselJ1*(x: float32): float32 =
  ## Accurate J1(x) via alternating power series for |x| <= 8.
  let halfX = float64(x) * 0.5
  let sq = -(halfX * halfX)
  var term = halfX
  var sum = term
  for k in 1..12:
    let kf = float64(k)
    term = term * sq / (kf * (kf + 1.0))
    sum += term
  float32(sum)

func validateCavity*(c: CavityProfile) =
  ## Validate station ordering, nonnegative radii, and baseY < rimY.
  if c.stations.len < 2:
    raise newException(ValueError, "CavityProfile requires at least 2 stations")
  if not isFiniteVal(c.baseY) or not isFiniteVal(c.rimY) or c.baseY >= c.rimY:
    raise newException(ValueError, "CavityProfile requires finite baseY < rimY")
  for i, st in c.stations:
    if not isFiniteVal(st.y) or not isFiniteVal(st.innerR) or not isFiniteVal(st.outerR):
      raise newException(ValueError, "CavityStation contains non-finite values")
    if st.innerR < 0'f32 or st.outerR < st.innerR:
      raise newException(ValueError, "CavityStation requires 0 <= innerR <= outerR")
    if i > 0 and st.y < c.stations[i - 1].y:
      raise newException(ValueError, "CavityProfile stations must be sorted by ascending y")

func initCavityProfile*(
    stations: openArray[CavityStation],
    baseY = -1'f32,
    rimY = -1'f32
): CavityProfile =
  ## Build and validate a CavityProfile from sorted axial stations (metres).
  ## If baseY or rimY is negative, it is inferred from the station span.
  if stations.len < 2:
    raise newException(ValueError, "Expected at least 2 cavity stations")
  var bY = baseY
  if bY < 0'f32:
    bY = stations[0].y
    for st in stations:
      if st.innerR > 1e-4'f32:
        bY = st.y
        break
  let rY = if rimY < 0'f32: stations[^1].y else: rimY
  result = CavityProfile(stations: @stations, baseY: bY, rimY: rY)
  validateCavity(result)

func initSloshParams*(
    fillY: float32,
    damping = 0.12'f32,
    meniscusM = 0.0022'f32,
    rippleDamping = 0.22'f32,
    gravity = 9.81'f32,
    maxSlope = 1.8'f32
): SloshParams =
  ## Construct validated SloshParams.
  ## fillY: rest surface height (metres), damping: modal zeta (>= 0),
  ## meniscusM: perimeter capillary climb (metres, >= 0),
  ## rippleDamping: concentric ripple zeta (>= 0), gravity: m/s^2 (> 0).
  for v in [fillY, damping, meniscusM, rippleDamping, gravity, maxSlope]:
    if not isFiniteVal(v):
      raise newException(ValueError, "SloshParams requires finite values")
  if damping < 0'f32 or meniscusM < 0'f32 or rippleDamping < 0'f32 or gravity <= 0'f32 or maxSlope <= 0'f32:
    raise newException(ValueError, "Invalid negative or zero SloshParams value")
  SloshParams(
    fillY: fillY,
    damping: damping,
    meniscusM: meniscusM,
    rippleDamping: rippleDamping,
    gravity: gravity,
    maxSlope: maxSlope
  )

func innerRadiusAt*(c: CavityProfile, y: float32): float32 =
  ## Linearly interpolate inner cavity radius (metres) at axial height y (metres).
  if c.stations.len == 0:
    raise newException(ValueError, "Empty CavityProfile")
  if not isFiniteVal(y):
    raise newException(ValueError, "Non-finite height y")
  if y <= c.stations[0].y:
    return c.stations[0].innerR
  if y >= c.stations[^1].y:
    return c.stations[^1].innerR
  for i in 0..<(c.stations.len - 1):
    let a = c.stations[i]
    let b = c.stations[i + 1]
    if y <= b.y:
      let span = b.y - a.y
      if span <= 1e-9'f32:
        return b.innerR
      let t = clamp((y - a.y) / span, 0'f32, 1'f32)
      return a.innerR + (b.innerR - a.innerR) * t
  c.stations[^1].innerR

func outerRadiusAt*(c: CavityProfile, y: float32): float32 =
  ## Linearly interpolate outer vessel radius (metres) at axial height y (metres).
  if c.stations.len == 0:
    raise newException(ValueError, "Empty CavityProfile")
  if not isFiniteVal(y):
    raise newException(ValueError, "Non-finite height y")
  if y <= c.stations[0].y:
    return c.stations[0].outerR
  if y >= c.stations[^1].y:
    return c.stations[^1].outerR
  for i in 0..<(c.stations.len - 1):
    let a = c.stations[i]
    let b = c.stations[i + 1]
    if y <= b.y:
      let span = b.y - a.y
      if span <= 1e-9'f32:
        return b.outerR
      let t = clamp((y - a.y) / span, 0'f32, 1'f32)
      return a.outerR + (b.outerR - a.outerR) * t
  c.stations[^1].outerR

func evalSample(
    state: SloshState,
    cavity: CavityProfile,
    params: SloshParams,
    gEff: float32
): SloshSample =
  let r0 = max(0.004'f32, cavity.innerRadiusAt(params.fillY))
  let depth = max(0.003'f32, params.fillY - cavity.baseY)
  let omega2 = (gEff * Lambda11 / r0) * tanh(Lambda11 * depth / r0)
  let omegaR2 = (gEff * Lambda01 / r0) * tanh(Lambda01 * depth / r0)
  let slopeMag = hypot(state.qx, state.qz)
  let wallRipple = state.rAmp * J0AtLambda01
  let peakY = params.fillY + r0 * slopeMag + max(0'f32, wallRipple) + params.meniscusM
  let excess = peakY - cavity.rimY
  let isSpilling = excess > 0'f32
  let spillRate = if isSpilling:
      excess * sqrt(gEff / r0)
    else:
      0'f32
  let spillAng = if slopeMag > 1e-6'f32: arctan2(state.qz, state.qx) else: 0'f32
  let eSlosh = 0.5'f32 * (
    state.vx * state.vx + state.vz * state.vz +
    omega2 * (state.qx * state.qx + state.qz * state.qz)
  ) * (r0 * r0)
  let eRipple = 0.5'f32 * (state.rVel * state.rVel + omegaR2 * state.rAmp * state.rAmp)
  SloshSample(
    slopeX: state.qx,
    slopeZ: state.qz,
    ripple: state.rAmp,
    peakWallY: peakY,
    spillRate: spillRate,
    spillAngleRad: spillAng,
    waveEnergy: max(0'f32, eSlosh + eRipple),
    spilling: isSpilling
  )

func sampleSlosh*(
    state: SloshState,
    cavity: CavityProfile,
    params: SloshParams
): SloshSample =
  ## Evaluate a SloshSample snapshot from the current SloshState without advancing time.
  validateCavity(cavity)
  let gNom = if params.gravity > 0'f32: params.gravity else: 9.81'f32
  let gEff = if state.initialized and state.prevGEff > 0.5'f32: state.prevGEff else: gNom
  evalSample(state, cavity, params, gEff)

func stepSlosh*(
    state: var SloshState,
    cavity: CavityProfile,
    params: SloshParams,
    gLocal: Vec3f,
    dt: float32,
    verticalImpulse = 0'f32
): SloshSample =
  ## Advance the 3D axisymmetric (1,1) modal slosh and (0,1) concentric heave ripple
  ## by dt seconds under container-local effective gravity gLocal = R_inv * ([0, -g, 0] - aWorld).
  ## verticalImpulse (m/s) injects an instantaneous axial shock (e.g. footstep or set-down).
  validateCavity(cavity)
  if not isFiniteVec(gLocal) or not isFiniteVal(dt) or not isFiniteVal(verticalImpulse):
    raise newException(ValueError, "stepSlosh requires finite gLocal, dt, and verticalImpulse")
  if dt < 0'f32:
    raise newException(ValueError, "stepSlosh requires dt >= 0")
  if params.fillY <= cavity.baseY or params.fillY >= cavity.rimY:
    raise newException(ValueError, "SloshParams.fillY must lie strictly between baseY and rimY")

  let gNom = if params.gravity > 0'f32: params.gravity else: 9.81'f32
  let maxSlp = if params.maxSlope > 0'f32: params.maxSlope else: 1.8'f32
  let r0 = max(0.004'f32, cavity.innerRadiusAt(params.fillY))
  let depth = max(0.003'f32, params.fillY - cavity.baseY)
  let headroom = max(0.002'f32, cavity.rimY - params.fillY)

  # Downward effective gravity along container -Y (clamped positive for numerical stability)
  let rawDown = -gLocal[1]
  let gEff = max(0.5'f32, rawDown)

  # Equilibrium static surface slope perpendicular to gLocal:
  # gLocal[0]*dx + gLocal[1]*dy + gLocal[2]*dz = 0 => dy/dx = gLocal[0]/(-gLocal[1])
  let targetX = clamp(gLocal[0] / gEff, -maxSlp, maxSlp)
  let targetZ = clamp(gLocal[2] / gEff, -maxSlp, maxSlp)

  let omega2 = (gEff * Lambda11 / r0) * tanh(Lambda11 * depth / r0)
  let omega = sqrt(omega2)
  let omegaR2 = (gEff * Lambda01 / r0) * tanh(Lambda01 * depth / r0)
  let omegaR = sqrt(omegaR2)

  # Inject vertical heave change and explicit vertical impulse into concentric (0,1) ripple
  if not state.initialized:
    state.prevGEff = gEff
    state.initialized = true
  else:
    let dg = gEff - state.prevGEff
    state.prevGEff = gEff
    if abs(dg) > 1e-4'f32:
      state.rVel += (dg / gNom) * 0.0045'f32 * omegaR

  if abs(verticalImpulse) > 1e-6'f32:
    state.rVel += verticalImpulse * 0.040'f32

  if dt == 0'f32:
    return evalSample(state, cavity, params, gEff)

  # Substep semi-implicit Euler for unconditional stability across small cups and coarse dt
  let maxSubDt = 0.002'f32
  let subSteps = max(1, int(ceil(dt / maxSubDt)))
  let h = dt / float32(subSteps)
  let zeta = max(0'f32, params.damping)
  let zetaR = max(0'f32, params.rippleDamping)
  let maxRipple = min(depth * 0.35'f32, headroom * 0.45'f32)

  for _ in 0..<subSteps:
    # Mild rim-contact energy dissipation when wave crests at rim
    let slopeMag = hypot(state.qx, state.qz)
    let crestExtra = if (params.fillY + r0 * slopeMag + params.meniscusM) > cavity.rimY: 0.18'f32 else: 0'f32
    let effZeta = zeta + crestExtra

    let ax = -2'f32 * effZeta * omega * state.vx - omega2 * (state.qx - targetX)
    let az = -2'f32 * effZeta * omega * state.vz - omega2 * (state.qz - targetZ)
    state.vx += ax * h
    state.vz += az * h
    state.qx += state.vx * h
    state.qz += state.vz * h

    let curMag = hypot(state.qx, state.qz)
    if curMag > maxSlp:
      let scale = maxSlp / curMag
      state.qx *= scale
      state.qz *= scale
      state.vx *= 0.85'f32
      state.vz *= 0.85'f32

    let ar = -2'f32 * zetaR * omegaR * state.rVel - omegaR2 * state.rAmp
    state.rVel += ar * h
    state.rAmp += state.rVel * h
    if abs(state.rAmp) > maxRipple:
      state.rAmp = clamp(state.rAmp, -maxRipple, maxRipple)
      state.rVel *= 0.5'f32

  evalSample(state, cavity, params, gEff)

func addVec(a, b: Vec3f): Vec3f {.inline.} =
  [a[0] + b[0], a[1] + b[1], a[2] + b[2]]

func subVec(a, b: Vec3f): Vec3f {.inline.} =
  [a[0] - b[0], a[1] - b[1], a[2] - b[2]]

func crossVec(a, b: Vec3f): Vec3f {.inline.} =
  [
    a[1] * b[2] - a[2] * b[1],
    a[2] * b[0] - a[0] * b[2],
    a[0] * b[1] - a[1] * b[0]
  ]

func normVec(v: Vec3f, fallback: Vec3f): Vec3f {.inline.} =
  let len2 = float64(v[0]) * float64(v[0]) +
             float64(v[1]) * float64(v[1]) +
             float64(v[2]) * float64(v[2])
  if len2 <= 1e-24:
    return fallback
  let inv = float32(1.0 / sqrt(len2))
  [v[0] * inv, v[1] * inv, v[2] * inv]

func addTriAccum(
    verts: seq[Vec3f],
    norms: var seq[Vec3f],
    tris: var seq[array[3, int32]],
    a, b, c: int
) =
  let ab = subVec(verts[b], verts[a])
  let ac = subVec(verts[c], verts[a])
  let n = crossVec(ab, ac)
  let area2 = float64(n[0]) * float64(n[0]) +
              float64(n[1]) * float64(n[1]) +
              float64(n[2]) * float64(n[2])
  if area2 <= 1e-28:
    return
  tris.add [int32(a), int32(b), int32(c)]
  norms[a] = addVec(norms[a], n)
  norms[b] = addVec(norms[b], n)
  norms[c] = addVec(norms[c], n)

func buildConformingLiquidMesh*(
    cavity: CavityProfile,
    params: SloshParams,
    sample: SloshSample,
    radialRings = 14,
    angularSides = 40,
    includeVolume = true,
    wallInsetM = 0.00012'f32,
    sideLevels = 5
): RawLiquidMesh =
  ## Generate a 3D liquid mesh strictly conforming to the tapered inner cavity wall.
  ## - Evaluates Bessel J1(Lambda11*rho) slosh tilt + J0(Lambda01*rho) concentric ripple
  ##   + exponential capillary meniscus along the inner wall.
  ## - Clamps every vertex height strictly to [cavity.baseY, cavity.rimY].
  ## - Maps each top vertex's radial coordinate to rho * cavity.innerRadiusAt(y_v), so
  ##   the liquid never pokes through a tapered wall and leaves zero gap at the meniscus.
  ## - When includeVolume = true, appends a crisp-edged side wall and bottom cap inset by
  ##   wallInsetM (metres, default 0.12 mm) for clean refractive rendering inside clear glass.
  validateCavity(cavity)
  if radialRings < 2 or angularSides < 6 or sideLevels < 1:
    raise newException(ValueError, "Expected radialRings >= 2, angularSides >= 6, and sideLevels >= 1")
  if params.fillY <= cavity.baseY or params.fillY >= cavity.rimY:
    raise newException(ValueError, "SloshParams.fillY must lie strictly between baseY and rimY")
  if not isFiniteVal(wallInsetM) or wallInsetM < 0'f32:
    raise newException(ValueError, "wallInsetM must be finite and nonnegative")

  let r0 = max(0.004'f32, cavity.innerRadiusAt(params.fillY))
  let minY = cavity.baseY + min(0.0004'f32, (cavity.rimY - cavity.baseY) * 0.05'f32)
  let maxY = cavity.rimY
  let twoPi = float32(2.0 * PI)

  # Precompute unit angular directions (right-handed CCW looking down -Y: x=cos, z=-sin)
  var dirX = newSeq[float32](angularSides)
  var dirZ = newSeq[float32](angularSides)
  for s in 0..<angularSides:
    let ang = twoPi * float32(s) / float32(angularSides)
    dirX[s] = cos(ang)
    dirZ[s] = -sin(ang)

  # 1. Top free surface: center pole (idx 0) + radialRings concentric rings
  let topVertCount = 1 + radialRings * angularSides
  var verts = newSeqOfCap[Vec3f](topVertCount * 2)
  var uvs = newSeqOfCap[array[2, float32]](topVertCount * 2)
  var norms = newSeqOfCap[Vec3f](topVertCount * 2)
  var tris = newSeqOfCap[array[3, int32]](angularSides * (radialRings * 2 + 10))

  # Center vertex (rho = 0): phi1(0) = 0, J0(0) = 1
  let centerMeniscus = params.meniscusM * exp(-r0 / MeniscusDecayM)
  let centerY = clamp(params.fillY + sample.ripple + centerMeniscus, minY, maxY)
  verts.add [0'f32, centerY, 0'f32]
  uvs.add [0.5'f32, 0.5'f32]
  norms.add [0'f32, 0'f32, 0'f32]

  var perimY = newSeq[float32](angularSides)
  for ring in 1..radialRings:
    # Concentrate slightly more rings near the wall to capture the capillary meniscus smoothly
    let u = float32(ring) / float32(radialRings)
    let rho = if ring == radialRings: 1.0'f32 else: pow(u, 0.88'f32)
    let phi1 = besselJ1(Lambda11 * rho) / J1AtLambda11
    let phi0 = besselJ0(Lambda01 * rho)
    let meniscus = params.meniscusM * exp(-r0 * (1.0'f32 - rho) / MeniscusDecayM)
    for s in 0..<angularSides:
      let dx = dirX[s]
      let dz = dirZ[s]
      let dySlosh = r0 * phi1 * (sample.slopeX * dx + sample.slopeZ * dz)
      let dyRipple = sample.ripple * phi0
      let yV = clamp(params.fillY + dySlosh + dyRipple + meniscus, minY, maxY)
      let rWall = max(0.0005'f32, cavity.innerRadiusAt(yV))
      let rVert = rho * rWall
      verts.add [rVert * dx, yV, rVert * dz]
      uvs.add [0.5'f32 + 0.5'f32 * rho * dx, 0.5'f32 + 0.5'f32 * rho * dz]
      norms.add [0'f32, 0'f32, 0'f32]
      if ring == radialRings:
        perimY[s] = yV

  # Top surface triangles (outward +Y normal)
  for s in 0..<angularSides:
    let nextS = (s + 1) mod angularSides
    addTriAccum(verts, norms, tris, 0, 1 + s, 1 + nextS)

  for ring in 1..<radialRings:
    let rowA = 1 + (ring - 1) * angularSides
    let rowB = 1 + ring * angularSides
    for s in 0..<angularSides:
      let nextS = (s + 1) mod angularSides
      addTriAccum(verts, norms, tris, rowA + s, rowB + s, rowB + nextS)
      addTriAccum(verts, norms, tris, rowA + s, rowB + nextS, rowA + nextS)

  # Normalize top surface normals before adding sharp-creased side/bottom volume
  for i in 0..<topVertCount:
    norms[i] = normVec(norms[i], [0'f32, 1'f32, 0'f32])

  # 2. Optional conforming liquid body skirt & bottom cap (for transparent vessels)
  if includeVolume:
    let sideStart = verts.len
    let botY = cavity.baseY + min(0.0002'f32, (cavity.rimY - cavity.baseY) * 0.02'f32)
    for lvl in 0..sideLevels:
      let vFrac = float32(lvl) / float32(sideLevels) # 0 = top meniscus, 1 = bottom floor
      # Keep exact inner wall at the top contact line; gently apply wallInsetM below
      let inset = if lvl == 0: 0'f32 else: wallInsetM
      for s in 0..<angularSides:
        let yTop = perimY[s]
        let yV = clamp(yTop + (botY - yTop) * vFrac, cavity.baseY, maxY)
        let rWall = cavity.innerRadiusAt(yV)
        let rVert = max(0.0005'f32, rWall - min(inset, rWall * 0.1'f32))
        verts.add [rVert * dirX[s], yV, rVert * dirZ[s]]
        uvs.add [float32(s) / float32(angularSides), 1.0'f32 - vFrac]
        norms.add [0'f32, 0'f32, 0'f32]

    for lvl in 0..<sideLevels:
      let rowTop = sideStart + lvl * angularSides
      let rowBot = sideStart + (lvl + 1) * angularSides
      for s in 0..<angularSides:
        let nextS = (s + 1) mod angularSides
        # Outward radial normals: going down (-Y) x going CCW (+u) -> outward radial
        addTriAccum(verts, norms, tris, rowTop + s, rowBot + s, rowBot + nextS)
        addTriAccum(verts, norms, tris, rowTop + s, rowBot + nextS, rowTop + nextS)

    let sideEnd = verts.len
    for i in sideStart..<sideEnd:
      norms[i] = normVec(norms[i], [1'f32, 0'f32, 0'f32])

    # Bottom cap with crisp downward (-Y) normals
    let capCenterIdx = verts.len
    verts.add [0'f32, botY, 0'f32]
    uvs.add [0.5'f32, 0.5'f32]
    norms.add [0'f32, -1'f32, 0'f32]
    let botRingStart = verts.len
    let botWallR = cavity.innerRadiusAt(botY)
    let botR = max(0.0005'f32, botWallR - min(wallInsetM, botWallR * 0.1'f32))
    for s in 0..<angularSides:
      verts.add [botR * dirX[s], botY, botR * dirZ[s]]
      uvs.add [0.5'f32 + 0.5'f32 * dirX[s], 0.5'f32 + 0.5'f32 * dirZ[s]]
      norms.add [0'f32, -1'f32, 0'f32]
    for s in 0..<angularSides:
      let nextS = (s + 1) mod angularSides
      # Downward (-Y) normal: reverse winding relative to top cap
      tris.add [int32(capCenterIdx), int32(botRingStart + nextS), int32(botRingStart + s)]

  RawLiquidMesh(
    vertices: verts,
    normals: norms,
    uvs: uvs,
    triangles: tris
  )
