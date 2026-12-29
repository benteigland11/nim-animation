## Forward-mode autodiff GGX + Lambert + Clearcoat BSDF and Adam inverse-rendering
## material calibrator emitting editable Nim physical material definitions.
##
## Coordinate frame (local tangent shading hemisphere):
##   Origin: surface shading point.
##   +Z: unit surface normal N; view vector V and light vector L lie in the +Z hemisphere.
##   +X/+Y: orthogonal surface tangent plane (right-handed).
import std/[math, strutils]

type
  Vec3f* = array[3, float32]

  Dual64 = object
    v, d: float64

  MaterialParams* = object
    albedo*: Vec3f          ## Linear sRGB diffuse/base reflectance in [0, 1]^3.
    roughness*: float32     ## GGX roughness in [0.04, 1.0].
    metal*: float32         ## Metallic weight in [0, 1].
    coat*: float32          ## Dielectric clearcoat weight in [0, 1].
    coatRoughness*: float32 ## Clearcoat roughness in [0.03, 0.8].

  BrdfObservation* = object
    normal*: Vec3f          ## Unit surface normal.
    view*: Vec3f            ## Unit direction toward camera.
    light*: Vec3f           ## Unit direction toward light source.
    irradiance*: Vec3f      ## Incident linear RGB light irradiance (E * ndl pre-multiplied or raw E).
    observedRgb*: Vec3f     ## Target linear RGB radiance from reference photo or MERL slice.

  CalibrationResult* = object
    params*: MaterialParams
    initialLoss*: float64
    finalLoss*: float64
    iterations*: int

func dc(c: float64): Dual64 {.inline, raises: [].} = Dual64(v: c, d: 0.0)
func `+`(a, b: Dual64): Dual64 {.inline, raises: [].} = Dual64(v: a.v + b.v, d: a.d + b.d)
func `-`(a, b: Dual64): Dual64 {.inline, raises: [].} = Dual64(v: a.v - b.v, d: a.d - b.d)
func `*`(a, b: Dual64): Dual64 {.inline, raises: [].} = Dual64(v: a.v * b.v, d: a.d * b.v + a.v * b.d)
func `/`(a, b: Dual64): Dual64 {.inline, raises: [].} =
  let inv = 1.0 / b.v
  Dual64(v: a.v * inv, d: (a.d * b.v - a.v * b.d) * inv * inv)
func dSqrt(a: Dual64): Dual64 {.inline, raises: [].} =
  let r = sqrt(max(1e-18, a.v))
  Dual64(v: r, d: a.d * (0.5 / r))

func vDot(a, b: Vec3f): float64 {.inline, raises: [].} =
  float64(a[0]) * float64(b[0]) + float64(a[1]) * float64(b[1]) + float64(a[2]) * float64(b[2])

func evalBsdfDual(n, v, l, irr: Vec3f, p: array[7, Dual64]): array[3, Dual64] {.raises: [].} =
  ## p[0..2] = albedo RGB, p[3] = roughness, p[4] = metal, p[5] = coat, p[6] = coatRoughness
  let ndl = vDot(n, l)
  if ndl <= 1e-6: return [dc(0.0), dc(0.0), dc(0.0)]
  let ndv = max(vDot(n, v), 1e-5)
  let hx = float64(v[0]) + float64(l[0])
  let hy = float64(v[1]) + float64(l[1])
  let hz = float64(v[2]) + float64(l[2])
  let hLen = sqrt(hx * hx + hy * hy + hz * hz)
  if hLen <= 1e-7: return [dc(0.0), dc(0.0), dc(0.0)]
  let invH = 1.0 / hLen
  let ndh = max((float64(n[0]) * hx + float64(n[1]) * hy + float64(n[2]) * hz) * invH, 0.0)
  let vdh = clamp((float64(v[0]) * hx + float64(v[1]) * hy + float64(v[2]) * hz) * invH, 0.0, 1.0)
  let om = 1.0 - vdh
  let fres = om * om * om * om * om

  let rough = p[3]
  let metal = p[4]
  let coat = p[5]
  let cRough = p[6]

  let alpha = rough * rough
  let a2 = alpha * alpha
  let dDen = dc(ndh * ndh) * (a2 - dc(1.0)) + dc(1.0)
  let dBase = a2 / (dc(PI) * dDen * dDen)
  let lamV = dc(ndl) * dSqrt(dc(ndv * ndv) * (dc(1.0) - a2) + a2)
  let lamL = dc(ndv) * dSqrt(dc(ndl * ndl) * (dc(1.0) - a2) + a2)
  let visBase = dc(0.5) / (lamV + lamL + dc(1e-9))

  let ac = cRough * cRough
  let ac2 = ac * ac
  let cDen = dc(ndh * ndh) * (ac2 - dc(1.0)) + dc(1.0)
  let dCoat = ac2 / (dc(PI) * cDen * cDen)
  let cLamV = dc(ndl) * dSqrt(dc(ndv * ndv) * (dc(1.0) - ac2) + ac2)
  let cLamL = dc(ndv) * dSqrt(dc(ndl * ndl) * (dc(1.0) - ac2) + ac2)
  let visCoat = dc(0.5) / (cLamV + cLamL + dc(1e-9))
  let fc = 0.04 + 0.96 * fres
  let coatSpec = coat * dCoat * visCoat * dc(fc)
  let coatTrans = dc(1.0) - coat * dc(fc)

  for c in 0..2:
    let alb = p[c]
    let f0 = dc(0.04) * (dc(1.0) - metal) + alb * metal
    let f = f0 + (dc(1.0) - f0) * dc(fres)
    let kD = (dc(1.0) - f) * (dc(1.0) - metal)
    let fVal = (kD * alb / dc(PI) + dBase * visBase * f) * coatTrans + coatSpec
    result[c] = fVal * dc(float64(irr[c]) * ndl)

func packParams(m: MaterialParams): array[7, float64] {.inline, raises: [].} =
  [float64(m.albedo[0]), float64(m.albedo[1]), float64(m.albedo[2]),
   float64(m.roughness), float64(m.metal), float64(m.coat), float64(m.coatRoughness)]

func unpackParams(v: array[7, float64]): MaterialParams {.inline, raises: [].} =
  MaterialParams(
    albedo: [float32(clamp(v[0], 0.005, 0.98)),
             float32(clamp(v[1], 0.005, 0.98)),
             float32(clamp(v[2], 0.005, 0.98))],
    roughness: float32(clamp(v[3], 0.04, 0.99)),
    metal: float32(clamp(v[4], 0.0, 1.0)),
    coat: float32(clamp(v[5], 0.0, 1.0)),
    coatRoughness: float32(clamp(v[6], 0.03, 0.80)),
  )

func predictRadiance*(m: MaterialParams, obs: BrdfObservation): Vec3f {.raises: [].} =
  ## Forward physical radiance evaluation matching the differentiable model exactly.
  let pv = packParams(m)
  var pd: array[7, Dual64]
  for i in 0..6: pd[i] = dc(pv[i])
  let r = evalBsdfDual(obs.normal, obs.view, obs.light, obs.irradiance, pd)
  [float32(r[0].v), float32(r[1].v), float32(r[2].v)]

func lossAndGrad(pv: array[7, float64], obs: openArray[BrdfObservation]):
                 tuple[loss: float64, grad: array[7, float64]] {.raises: [].} =
  if obs.len == 0: return
  let invN = 1.0 / float64(obs.len * 3)
  var pd: array[7, Dual64]
  for paramIdx in 0..6:
    for j in 0..6:
      pd[j] = Dual64(v: pv[j], d: if j == paramIdx: 1.0 else: 0.0)
    var lSum = 0.0
    var gSum = 0.0
    for o in obs:
      let pred = evalBsdfDual(o.normal, o.view, o.light, o.irradiance, pd)
      for c in 0..2:
        # Log-radiance loss ln(1 + L) balances diffuse midtones and sharp specular/coat spikes!
        let pVal = max(0.0, pred[c].v)
        let oVal = max(0.0, float64(o.observedRgb[c]))
        let lp = ln(1.0 + pVal)
        let lo = ln(1.0 + oVal)
        let diff = lp - lo
        lSum += diff * diff
        gSum += 2.0 * diff * (pred[c].d / (1.0 + pVal))
    if paramIdx == 0: result.loss = lSum * invN
    result.grad[paramIdx] = gSum * invN

func calibrateMaterial*(observations: openArray[BrdfObservation],
                        initial = MaterialParams(albedo: [0.4'f32, 0.4'f32, 0.4'f32],
                                                 roughness: 0.5'f32, metal: 0.1'f32,
                                                 coat: 0.1'f32, coatRoughness: 0.12'f32),
                        steps = 400, learningRate = 0.035'f64,
                        beta1 = 0.9'f64, beta2 = 0.999'f64,
                        eps = 1e-8'f64): CalibrationResult {.raises: [].} =
  ## Fit interpretable physical BSDF parameters via exact forward-mode autodiff + Adam optimizer.
  var x = packParams(initial)
  var m, v: array[7, float64]
  let boundsLo = [0.005, 0.005, 0.005, 0.04, 0.0, 0.0, 0.03]
  let boundsHi = [0.98, 0.98, 0.98, 0.99, 1.0, 1.0, 0.80]
  let initEval = lossAndGrad(x, observations)
  result.initialLoss = initEval.loss
  var lastLoss = initEval.loss
  var iters = 0

  for step in 1..max(1, steps):
    iters = step
    let ev = lossAndGrad(x, observations)
    lastLoss = ev.loss
    if lastLoss < 1e-11: break
    let lr = learningRate * (0.2 + 0.8 * 0.5 * (1.0 + cos(PI * float64(step) / float64(steps))))
    let b1t = 1.0 - pow(beta1, float64(step))
    let b2t = 1.0 - pow(beta2, float64(step))
    for i in 0..6:
      m[i] = beta1 * m[i] + (1.0 - beta1) * ev.grad[i]
      v[i] = beta2 * v[i] + (1.0 - beta2) * ev.grad[i] * ev.grad[i]
      let mHat = m[i] / b1t
      let vHat = v[i] / b2t
      x[i] = clamp(x[i] - lr * mHat / (sqrt(vHat) + eps), boundsLo[i], boundsHi[i])

  result.params = unpackParams(x)
  result.finalLoss = lastLoss
  result.iterations = iters

func emitMaterialCode*(name: string, p: MaterialParams): string {.raises: [].} =
  ## Emit a clean, human-editable Nim `material` DSL declaration from calibrated physical constants.
  proc fmt(x: float32): string = formatFloat(float64(x), ffDecimal, 4)
  "material pub " & name & ":\n" &
  "  base:\n" &
  "    albedo = vec3(" & fmt(p.albedo[0]) & ", " & fmt(p.albedo[1]) & ", " & fmt(p.albedo[2]) & ")\n" &
  "    roughness = " & fmt(p.roughness) & "\n" &
  "    metal = " & fmt(p.metal) & "\n" &
  "    coat = " & fmt(p.coat) & "\n" &
  "    coatRoughness = " & fmt(p.coatRoughness) & "\n"
