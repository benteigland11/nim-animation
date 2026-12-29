## Exact multi-element sequential optical lens ray tracer (Kolb, Mitchell & Hanrahan 1995).
##
## Coordinate frame (cylindrical optical axis):
##   Origin: rear-most optical vertex of the lens assembly (z = 0 mm).
##   +Z: forward along the optical axis toward object space (world scene).
##   -Z: backward toward the film/sensor plane (z = -sensorDistMm).
##   +X: right on sensor; +Y: up on sensor (right-handed).
##   Lengths are in millimetres (mm); angles in radians unless noted.
import std/math

type
  Vec3f* = array[3, float32]

  LensSurface* = object
    ## Radius of curvature in mm (0 = flat/stop; >0 center at +Z toward object; <0 center at -Z).
    radiusMm*: float32
    ## Axial distance in mm to the next surface toward the sensor (going front->rear),
    ## or thickness in mm to the next surface when listed front-to-back.
    thicknessMm*: float32
    ## Refractive index at Fraunhofer d-line (587.56 nm) on the rear side of this surface (1.0 = air).
    iorD*: float32
    ## Abbe number Vd for Cauchy chromatic dispersion (0 = non-dispersive).
    abbe*: float32
    ## Clear mechanical semi-aperture radius in mm.
    apertureRadiusMm*: float32
    ## True if this surface is the variable iris diaphragm stop.
    isStop*: bool
    ## Optional anamorphic horizontal-only curvature radius in mm (0 = spherical).
    cylRadiusXMm*: float32

  OpticalPrescription* = object
    name*: string
    surfaces*: seq[LensSurface]   ## Ordered from object side (front, index 0) to sensor side (rear, high).
    blades*: int                  ## Diaphragm blade count (0 = circular, >=5 = polygonal bokeh).
    stopRadiusMm*: float32        ## Active iris stop semi-aperture in mm.
    focalLengthMm*: float32       ## Solved paraxial effective focal length (mm).
    rearPrincipalZMm*: float32    ## Rear principal plane Z relative to rear vertex (mm).
    frontPrincipalZMm*: float32   ## Front principal plane Z relative to rear vertex (mm).
    totalLengthMm*: float32       ## Distance from front vertex to rear vertex (mm).

  LensRay* = object
    originMm*: Vec3f
    dir*: Vec3f
    weight*: float32
    valid*: bool

func vDot(a, b: Vec3f): float32 {.inline, raises: [].} =
  a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

func vNorm(a: Vec3f): Vec3f {.inline, raises: [].} =
  let l = sqrt(max(1e-20'f32, vDot(a, a)))
  [a[0] / l, a[1] / l, a[2] / l]

func lensCauchyIor*(iorD, abbe, lambdaNm: float32): float32 {.inline, raises: [].} =
  if abbe <= 1.0'f32 or iorD <= 1.0'f32: return max(1.0'f32, iorD)
  const
    invD2 = 1.0 / (587.56 * 587.56)
    invF2 = 1.0 / (486.13 * 486.13)
    invC2 = 1.0 / (656.27 * 656.27)
    dInv2 = invF2 - invC2
  let b = ((float64(iorD) - 1.0) / float64(abbe)) / dInv2
  let a = float64(iorD) - b * invD2
  let lam = clamp(float64(lambdaNm), 360.0, 820.0)
  float32(max(1.0, a + b / (lam * lam)))

func inPolygonalAperture*(x, y, radiusMm: float32, blades: int): bool {.inline, raises: [].} =
  let r2 = x * x + y * y
  if r2 > radiusMm * radiusMm: return false
  if blades < 5: return true
  let halfStep = PI / float64(blades)
  let apothem = float64(radiusMm) * cos(halfStep)
  let ang = arctan2(float64(y), float64(x))
  let sector = 2.0 * halfStep
  var localAng = ang - floor((ang + halfStep) / sector) * sector
  if localAng < -halfStep: localAng += sector
  if localAng > halfStep: localAng -= sector
  let r = sqrt(float64(r2))
  r * cos(localAng) <= apothem + 1e-6

func intersectSpherical(o, d: Vec3f, zCenter, radiusMm: float32,
                        tHit: var float32, nOut: var Vec3f): bool {.inline, raises: [].} =
  ## Exact ray-sphere intersection for a spherical optical surface centered at (0, 0, zCenter).
  let oc = [o[0], o[1], o[2] - zCenter]
  let b = vDot(oc, d)
  let c = vDot(oc, oc) - radiusMm * radiusMm
  let disc = b * b - c
  if disc < 0.0'f32: return false
  let root = sqrt(disc)
  let t0 = -b - root
  let t1 = -b + root
  # Pick the cap facing the optical propagation direction:
  # When tracing sensor->object (+Z), R > 0 means center is at zSurf + R (rear cap is closer -> smaller z),
  # R < 0 means center is at zSurf + R (front cap is farther -> larger z).
  let pickNear = (d[2] > 0.0'f32) == (radiusMm > 0.0'f32)
  tHit = if pickNear: t0 else: t1
  if tHit <= 1e-6'f32:
    tHit = if pickNear: t1 else: t0
  if tHit <= 1e-6'f32: return false
  let p = [o[0] + d[0] * tHit, o[1] + d[1] * tHit, o[2] + d[2] * tHit]
  let invR = 1.0'f32 / radiusMm
  var n = [p[0] * invR, p[1] * invR, (p[2] - zCenter) * invR]
  if vDot(n, d) > 0.0'f32:
    n = [-n[0], -n[1], -n[2]]
  nOut = vNorm(n)
  true

func refractRay(d, n: Vec3f, etaI, etaT: float32, outD: var Vec3f): bool {.inline, raises: [].} =
  let cosI = clamp(-vDot(d, n), 0.0'f32, 1.0'f32)
  let eta = etaI / etaT
  let sinT2 = eta * eta * max(0.0'f32, 1.0'f32 - cosI * cosI)
  if sinT2 >= 1.0'f32: return false
  let cosT = sqrt(max(0.0'f32, 1.0'f32 - sinT2))
  outD = vNorm([
    eta * d[0] + (eta * cosI - cosT) * n[0],
    eta * d[1] + (eta * cosI - cosT) * n[1],
    eta * d[2] + (eta * cosI - cosT) * n[2],
  ])
  true

func surfaceZPositions*(surfaces: openArray[LensSurface]): seq[float32] {.raises: [].} =
  ## Compute Z coordinate (mm) of every surface relative to rear vertex (z = 0, object side is +Z).
  let n = surfaces.len
  result = newSeq[float32](n)
  var z = 0.0'f32
  for i in countdown(n - 1, 0):
    result[i] = z
    if i > 0:
      z += surfaces[i - 1].thicknessMm

func traceFromSensor*(lens: OpticalPrescription, sensorPosMm: Vec3f, dir: Vec3f,
                      lambdaNm = 587.56'f32): LensRay {.raises: [].} =
  ## Trace a ray sequentially from sensor space (-Z) through all lens elements into object space (+Z).
  ## Returns valid=false if clipped by any mechanical barrel aperture, diaphragm blade, or TIR.
  let zPos = surfaceZPositions(lens.surfaces)
  let nSurf = lens.surfaces.len
  var o = sensorPosMm
  var d = vNorm(dir)
  if d[2] <= 1e-6'f32: return LensRay(valid: false)

  var transWeight = 1.0'f32
  for i in countdown(nSurf - 1, 0):
    let s = lens.surfaces[i]
    let zSurf = zPos[i]
    var tHit: float32
    var n: Vec3f
    if abs(s.radiusMm) < 1e-4'f32:
      # Flat surface or iris diaphragm stop
      if abs(d[2]) < 1e-7'f32: return LensRay(valid: false)
      tHit = (zSurf - o[2]) / d[2]
      if tHit <= 1e-6'f32: return LensRay(valid: false)
      n = [0.0'f32, 0.0'f32, -1.0'f32]
    else:
      let zCenter = zSurf + s.radiusMm
      if not intersectSpherical(o, d, zCenter, s.radiusMm, tHit, n):
        return LensRay(valid: false)

    let p = [o[0] + d[0] * tHit, o[1] + d[1] * tHit, o[2] + d[2] * tHit]
    # Check mechanical barrel or polygonal diaphragm aperture
    let maxR = if s.isStop: min(s.apertureRadiusMm, lens.stopRadiusMm) else: s.apertureRadiusMm
    if s.isStop:
      if not inPolygonalAperture(p[0], p[1], maxR, lens.blades):
        return LensRay(valid: false)
    else:
      if p[0] * p[0] + p[1] * p[1] > maxR * maxR:
        return LensRay(valid: false)

    # Optional cylindrical anamorphic normal bend on X axis
    if abs(s.cylRadiusXMm) > 1e-3'f32:
      let nx = p[0] / s.cylRadiusXMm
      n = vNorm([n[0] + nx, n[1], n[2]])
      if vDot(n, d) > 0.0'f32: n = [-n[0], -n[1], -n[2]]

    # Refractive indices across interface: rear side (i) -> front side (i-1, or air 1.0 at i=0)
    let etaRear = if s.iorD > 1.0'f32: lensCauchyIor(s.iorD, s.abbe, lambdaNm) else: 1.0'f32
    let etaFront = if i == 0: 1.0'f32
                   elif lens.surfaces[i - 1].iorD > 1.0'f32:
                     lensCauchyIor(lens.surfaces[i - 1].iorD, lens.surfaces[i - 1].abbe, lambdaNm)
                   else: 1.0'f32
    if abs(etaRear - etaFront) > 1e-5'f32:
      var nextD: Vec3f
      if not refractRay(d, n, etaRear, etaFront, nextD):
        return LensRay(valid: false)
      # Anti-reflective coated Fresnel transmission loss (MgF2 single-layer ~1.2% max per air-glass)
      let cosI = clamp(-vDot(d, n), 0.0'f32, 1.0'f32)
      let r0 = pow((etaRear - etaFront) / (etaRear + etaFront), 2.0'f32)
      let rF = (r0 + (1.0'f32 - r0) * pow(1.0'f32 - cosI, 5.0'f32)) * 0.35'f32
      transWeight *= max(0.0'f32, 1.0'f32 - rF)
      d = nextD
    o = p

  LensRay(originMm: o, dir: d, weight: transWeight, valid: true)

func traceFromObject*(lens: OpticalPrescription, objPosMm: Vec3f, dir: Vec3f,
                      lambdaNm = 587.56'f32): LensRay {.raises: [].} =
  ## Trace a ray from object space (+Z going -Z) through all elements to rear vertex space.
  let zPos = surfaceZPositions(lens.surfaces)
  let nSurf = lens.surfaces.len
  var o = objPosMm
  var d = vNorm(dir)
  if d[2] >= -1e-6'f32: return LensRay(valid: false)

  for i in 0..<nSurf:
    let s = lens.surfaces[i]
    let zSurf = zPos[i]
    var tHit: float32
    var n: Vec3f
    if abs(s.radiusMm) < 1e-4'f32:
      tHit = (zSurf - o[2]) / d[2]
      if tHit <= 1e-6'f32: return LensRay(valid: false)
      n = [0.0'f32, 0.0'f32, 1.0'f32]
    else:
      let zCenter = zSurf + s.radiusMm
      if not intersectSpherical(o, d, zCenter, s.radiusMm, tHit, n):
        return LensRay(valid: false)
    let p = [o[0] + d[0] * tHit, o[1] + d[1] * tHit, o[2] + d[2] * tHit]
    let etaFront = if i == 0: 1.0'f32
                   elif lens.surfaces[i - 1].iorD > 1.0'f32:
                     lensCauchyIor(lens.surfaces[i - 1].iorD, lens.surfaces[i - 1].abbe, lambdaNm)
                   else: 1.0'f32
    let etaRear = if s.iorD > 1.0'f32: lensCauchyIor(s.iorD, s.abbe, lambdaNm) else: 1.0'f32
    if abs(etaFront - etaRear) > 1e-5'f32:
      var nextD: Vec3f
      if not refractRay(d, n, etaFront, etaRear, nextD):
        return LensRay(valid: false)
      d = nextD
    o = p
  LensRay(originMm: o, dir: d, weight: 1.0'f32, valid: true)

func solveCardinalPoints*(lens: var OpticalPrescription, lambdaNm = 587.56'f32) {.raises: [].} =
  ## Compute exact paraxial focal length and front/rear principal planes via marginal paraxial ray.
  let zPos = surfaceZPositions(lens.surfaces)
  if zPos.len == 0: return
  lens.totalLengthMm = zPos[0]
  const h = 0.25'f32 # tiny paraxial height (mm)
  # 1. Parallel ray from +infinity (object -> sensor) finds rear focal point fz & rear principal plane pz
  let rRear = traceFromObject(lens, [h, 0.0'f32, lens.totalLengthMm + 20.0'f32], [0.0'f32, 0.0'f32, -1.0'f32], lambdaNm)
  if rRear.valid and abs(rRear.dir[0]) > 1e-7'f32:
    let tFocus = -rRear.originMm[0] / rRear.dir[0]
    let fz = rRear.originMm[2] + tFocus * rRear.dir[2]
    let tPrinc = (h - rRear.originMm[0]) / rRear.dir[0]
    let pz = rRear.originMm[2] + tPrinc * rRear.dir[2]
    lens.rearPrincipalZMm = pz
    lens.focalLengthMm = abs(pz - fz)
  # 2. Parallel ray from -infinity (sensor -> object) finds front principal plane
  let rFront = traceFromSensor(lens, [h, 0.0'f32, -20.0'f32], [0.0'f32, 0.0'f32, 1.0'f32], lambdaNm)
  if rFront.valid and abs(rFront.dir[0]) > 1e-7'f32:
    let tPrinc = (h - rFront.originMm[0]) / rFront.dir[0]
    lens.frontPrincipalZMm = rFront.originMm[2] + tPrinc * rFront.dir[2]

func sensorZForFocus*(lens: OpticalPrescription, focusDistMm: float32): float32 {.inline, raises: [].} =
  ## Thick-lens Gaussian focus equation: returns sensor Z (mm, <= 0) for an object at `focusDistMm`
  ## measured forward from the front vertex. Includes true physical focus breathing!
  let sObj = max(lens.focalLengthMm * 1.15'f32, (focusDistMm + lens.totalLengthMm) - lens.frontPrincipalZMm)
  let sImg = 1.0'f32 / max(1e-6'f32, 1.0'f32 / max(lens.focalLengthMm, 1.0'f32) - 1.0'f32 / sObj)
  lens.rearPrincipalZMm - sImg

func doubleGauss50mm*(fNumber = 2.0'f32, blades = 7): OpticalPrescription {.raises: [].} =
  ## Classic 6-element Double-Gauss 50 mm cinema prime (Planar/Panchro optical family).
  ## Surfaces ordered front (object side) to rear (sensor side), dimensions in mm.
  let fn = clamp(fNumber, 1.4'f32, 22.0'f32)
  result = OpticalPrescription(
    name: "Double-Gauss 50mm",
    blades: blades,
    surfaces: @[
      LensSurface(radiusMm:  29.475'f32, thicknessMm: 3.760'f32, iorD: 1.6700'f32, abbe: 47.2'f32, apertureRadiusMm: 12.6'f32),
      LensSurface(radiusMm:  84.830'f32, thicknessMm: 0.120'f32, iorD: 1.0000'f32, abbe:  0.0'f32, apertureRadiusMm: 12.6'f32),
      LensSurface(radiusMm:  19.275'f32, thicknessMm: 4.025'f32, iorD: 1.6700'f32, abbe: 47.2'f32, apertureRadiusMm: 11.5'f32),
      LensSurface(radiusMm:  40.770'f32, thicknessMm: 3.275'f32, iorD: 1.6990'f32, abbe: 30.1'f32, apertureRadiusMm: 10.5'f32),
      LensSurface(radiusMm:  12.750'f32, thicknessMm: 5.705'f32, iorD: 1.0000'f32, abbe:  0.0'f32, apertureRadiusMm:  9.1'f32),
      LensSurface(radiusMm:   0.000'f32, thicknessMm: 4.500'f32, iorD: 1.0000'f32, abbe:  0.0'f32, apertureRadiusMm:  8.5'f32, isStop: true),
      LensSurface(radiusMm: -14.495'f32, thicknessMm: 1.180'f32, iorD: 1.6030'f32, abbe: 38.0'f32, apertureRadiusMm:  9.0'f32),
      LensSurface(radiusMm:  40.770'f32, thicknessMm: 6.065'f32, iorD: 1.6580'f32, abbe: 57.3'f32, apertureRadiusMm: 10.5'f32),
      LensSurface(radiusMm: -20.385'f32, thicknessMm: 0.190'f32, iorD: 1.0000'f32, abbe:  0.0'f32, apertureRadiusMm: 11.2'f32),
      LensSurface(radiusMm:  98.745'f32, thicknessMm: 3.220'f32, iorD: 1.7170'f32, abbe: 48.0'f32, apertureRadiusMm: 11.8'f32),
      LensSurface(radiusMm: -39.590'f32, thicknessMm: 0.000'f32, iorD: 1.0000'f32, abbe:  0.0'f32, apertureRadiusMm: 11.8'f32),
    ],
  )
  result.stopRadiusMm = 8.5'f32
  result.solveCardinalPoints()
  # Approximate internal stop radius from target f-number (entrance pupil ~= 1.48 * stop)
  result.stopRadiusMm = min(8.5'f32, (result.focalLengthMm / (2.0'f32 * fn)) / 1.48'f32)

func cookeTriplet40mm*(fNumber = 2.8'f32, blades = 6): OpticalPrescription {.raises: [].} =
  ## Classic 3-element Cooke Triplet 40 mm cinema prime (compact, expressive field curvature).
  let fn = clamp(fNumber, 2.0'f32, 22.0'f32)
  result = OpticalPrescription(
    name: "Cooke Triplet 40mm",
    blades: blades,
    surfaces: @[
      LensSurface(radiusMm:  17.61'f32, thicknessMm: 2.60'f32, iorD: 1.6204'f32, abbe: 60.3'f32, apertureRadiusMm: 8.4'f32),
      LensSurface(radiusMm: 141.60'f32, thicknessMm: 4.80'f32, iorD: 1.0000'f32, abbe:  0.0'f32, apertureRadiusMm: 8.4'f32),
      LensSurface(radiusMm: -17.67'f32, thicknessMm: 1.10'f32, iorD: 1.6166'f32, abbe: 36.6'f32, apertureRadiusMm: 6.4'f32),
      LensSurface(radiusMm:  16.36'f32, thicknessMm: 1.60'f32, iorD: 1.0000'f32, abbe:  0.0'f32, apertureRadiusMm: 6.4'f32),
      LensSurface(radiusMm:   0.00'f32, thicknessMm: 3.10'f32, iorD: 1.0000'f32, abbe:  0.0'f32, apertureRadiusMm: 6.2'f32, isStop: true),
      LensSurface(radiusMm:  63.40'f32, thicknessMm: 2.80'f32, iorD: 1.6204'f32, abbe: 60.3'f32, apertureRadiusMm: 8.2'f32),
      LensSurface(radiusMm: -15.96'f32, thicknessMm: 0.00'f32, iorD: 1.0000'f32, abbe:  0.0'f32, apertureRadiusMm: 8.2'f32),
    ],
  )
  result.stopRadiusMm = 6.2'f32
  result.solveCardinalPoints()
  result.stopRadiusMm = min(6.2'f32, (result.focalLengthMm / (2.0'f32 * fn)) / 1.15'f32)

func anamorphic50mm*(fNumber = 2.4'f32, blades = 7): OpticalPrescription {.raises: [].} =
  ## Double-Gauss 50 mm paired with a front cylindrical anamorphic adapter for vertical oval bokeh.
  result = doubleGauss50mm(fNumber, blades)
  result.name = "Anamorphic 50mm"
  result.surfaces[0].cylRadiusXMm = 68.0'f32
