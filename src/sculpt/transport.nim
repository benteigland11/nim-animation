## Included by studio.nim. Multi-lobe GGX + clearcoat + sheen + random-walk
## subsurface scattering + dielectric refraction path transport with MIS.
func meshLights*(bounces = 1): Studio =
  if bounces notin 0..8: raise newException(ValueError, "Expected 0..8 diffuse bounces")
  Studio(useMeshLights: true, diffuseBounces: bounces, exposure: 1)

func emitterLuminance(c: Vec3): float64 {.inline.} =
  0.2126*float64(c[0]) + 0.7152*float64(c[1]) + 0.0722*float64(c[2])

proc emitters(scene: Sculpture): seq[EmitterTriangle] =
  var total = 0.0
  for index, piece in scene.pieces:
    let density = emitterLuminance(piece.finish.glow)
    if density <= 0: continue
    let from0 = result.len
    var open: Vec3
    var skin, volume = 0'f32
    for f in piece.mesh.triangles:
      let p = apply(piece.toWorld, piece.mesh.vertices[f[0]])
      let a = (apply(piece.toWorld, piece.mesh.vertices[f[1]])-p).rawVec3
      let b = (apply(piece.toWorld, piece.mesh.vertices[f[2]])-p).rawVec3
      let crossAB = cross(a, b)
      let area2 = length(crossAB)
      if area2 <= 0: continue
      total += 0.5*float64(area2)*density
      if not isFinite(total): raise newException(ValueError, "Nonfinite area light weight")
      result.add EmitterTriangle(p: p.rawVec3, edgeU: a, edgeV: b,
        normal: crossAB*(1'f32/area2), piece: index, endWeight: total, density: density,
        invArea: 2.0/float64(area2))
      open = open + crossAB
      skin += area2
      volume += dot(p.rawVec3 - apply(piece.toWorld, piece.mesh.vertices[piece.mesh.triangles[0][0]]).rawVec3, crossAB)
    # An unseen lamp is not in the ray structure, so it cannot cover its own far side.
    # The sides of a closed shape cancel out. Its triangles then shine outward only.
    if piece.finish.unseen and skin > 0 and length(open) < 1e-3'f32 * skin:
      for k in from0..<result.len:
        result[k].shut = true
        if volume < 0: result[k].normal = result[k].normal * -1'f32

const
  rayStart = 0.00002'f32
  minCoatRoughness = 0.025'f64

type
  BsdfParams = object
    albedo: Vec3
    sunScatter: float32
    dielectricF0, metal, roughness, coat, coatRoughness, sheen, sss, refract, ior: float64
  LobeWeights = object
    pDiff, pSss, pSpec, pCoat: float64
  WalkResult = object
    exited: bool
    exitHit: Hit
    weight: Vec3

func makeBsdf(s: SurfaceResponse): BsdfParams {.inline.} =
  let maxRad = max(s.sssRadius[0], max(s.sssRadius[1], s.sssRadius[2]))
  let ior = max(1.0, float64(s.ior))
  let ratio = (ior-1)/(ior+1)
  BsdfParams(
    dielectricF0: (if s.specularFromIor: ratio*ratio else: 0.04),
    albedo: [sat(s.dye[0]), sat(s.dye[1]), sat(s.dye[2])],
    sunScatter: s.sunScatter,
    metal: clamp(float64(s.metal), 0.0, 1.0),
    roughness: max(float64(pbr.MinRoughness), clamp(float64(s.roughness), 0.0, 1.0)),
    coat: clamp(float64(s.coat), 0.0, 1.0),
    coatRoughness: max(minCoatRoughness, clamp(float64(s.coatRoughness), 0.0, 1.0)),
    sheen: clamp(float64(s.sheen), 0.0, 1.0),
    sss: if maxRad > 1e-5'f32: clamp(float64(s.sss), 0.0, 1.0) else: 0.0,
    refract: clamp(float64(s.refract), 0.0, 1.0),
    ior: ior,
  )

func fresnelScalar(f0, cosTheta: float64): float64 {.inline.} =
  let om = clamp(1.0 - cosTheta, 0.0, 1.0)
  let om2 = om * om
  f0 + (1.0 - f0) * (om2 * om2 * om)

func fresnelDielectric(cosI, etaI, etaT: float64): float64 {.inline.} =
  let c = clamp(cosI, 0.0, 1.0)
  let ratio = etaI / etaT
  let sinT2 = ratio * ratio * max(0.0, 1.0 - c * c)
  if sinT2 >= 1.0: return 1.0
  let cosT = sqrt(max(0.0, 1.0 - sinT2))
  let rs = (etaI * c - etaT * cosT) / max(etaI * c + etaT * cosT, 1e-12)
  let rp = (etaT * c - etaI * cosT) / max(etaT * c + etaI * cosT, 1e-12)
  0.5 * (rs * rs + rp * rp)

func lobeWeights(n, v: Vec3, mat: BsdfParams): LobeWeights {.inline.} =
  let ndv = max(float64(dot(n, v)), 1e-5)
  let wCoat = mat.coat * fresnelScalar(0.04, ndv)
  let trans = 1.0 - wCoat
  let albAvg = (float64(mat.albedo[0]) + float64(mat.albedo[1]) + float64(mat.albedo[2])) / 3.0
  let f0Avg = mat.dielectricF0 * (1.0 - mat.metal) + albAvg * mat.metal
  let fBase = fresnelScalar(f0Avg, ndv)
  let wSpec = trans * max(fBase, mat.metal * 0.9)
  let wDiffTot = trans * (1.0 - mat.metal) * (1.0 - fBase) * max(0.05, albAvg)
  let wSss = wDiffTot * mat.sss
  let wDiff = wDiffTot * (1.0 - mat.sss)
  let s = wCoat + wSpec + wDiff + wSss
  if s <= 1e-9: return LobeWeights(pDiff: 1.0)
  LobeWeights(pDiff: wDiff / s, pSss: wSss / s, pSpec: wSpec / s, pCoat: wCoat / s)

func ggxD(ndh, alpha: float64): float64 {.inline.} =
  let a2 = alpha * alpha
  let denom = ndh * ndh * (a2 - 1.0) + 1.0
  a2 / max(PI * denom * denom, 1e-30)

func ggxVis(ndv, ndl, alpha: float64): float64 {.inline.} =
  let a2 = alpha * alpha
  let lamV = ndl * sqrt(ndv * ndv * (1.0 - a2) + a2)
  let lamL = ndv * sqrt(ndl * ndl * (1.0 - a2) + a2)
  0.5 / max(lamV + lamL, 1e-12)

func pdfGgxVndf(ndv, ndh, alpha: float64): float64 {.inline.} =
  if ndv <= 1e-7 or ndh <= 1e-7: return 0.0
  let a2 = alpha * alpha
  let g1v = 2.0 * ndv / (ndv + sqrt(a2 + (1.0 - a2) * ndv * ndv))
  g1v * ggxD(ndh, alpha) / (4.0 * ndv)

func underCoat(coat, ndv, ndl, half: float64): float64 {.inline.} =
  ## Light that gets in through a clear layer and out again. `half` is the layer's
  ## reflectance at the half angle, which alone would let wet ground and car paint
  ## give back more light at a glancing angle than they receive.
  when defined(sculptPristine): 1.0 - coat * half
  else: (1.0 - coat * fresnelScalar(0.04, ndv)) * (1.0 - coat * fresnelScalar(0.04, ndl))

func evalBsdf(n, v, l: Vec3, mat: BsdfParams, includeSssDiffuse = false): Vec3 =
  ## Energy-conserving BSDF f(v, l) (base GGX + Lambert + grazing sheen + clearcoat).
  ## When `includeSssDiffuse == false`, the `mat.sss` fraction of diffuse is deferred
  ## to random-walk subsurface transport so diffuse energy is never double-counted.
  let ndl = float64(dot(n, l))
  if ndl <= 0.0: return
  let ndv = max(float64(dot(n, v)), 1e-5)
  let hSum = v + l
  let hLen = length(hSum)
  if hLen <= 1e-6'f32: return
  let h = hSum * (1'f32 / hLen)
  let ndh = max(float64(dot(n, h)), 0.0)
  let vdh = clamp(float64(dot(v, h)), 0.0, 1.0)
  let omv = 1.0 - vdh
  let omv2 = omv * omv
  let fresFactor = omv2 * omv2 * omv

  let alpha = mat.roughness * mat.roughness
  let dBase = ggxD(ndh, alpha)
  let visBase = ggxVis(ndv, ndl, alpha)
  let diffKeep = if includeSssDiffuse: 1.0 else: 1.0 - mat.sss

  var coatSpec = 0.0
  var coatTrans = 1.0
  if mat.coat > 0.0:
    let ac = mat.coatRoughness * mat.coatRoughness
    let fc = 0.04 + 0.96 * fresFactor
    coatSpec = mat.coat * ggxD(ndh, ac) * ggxVis(ndv, ndl, ac) * fc
    coatTrans = underCoat(mat.coat, ndv, ndl, fc)

  var sheenVal = 0.0
  var sheenAtten = 1.0
  if mat.sheen > 0.0:
    # Soft Charlie-style microfiber grazing sheen (vellus hair / peach fuzz / velvet).
    let sin2h = max(1.0 - ndh * ndh, 0.001)
    let dSheen = 4.0 * sin2h / (2.0 * PI)
    let vSheen = 1.0 / max(4.0 * (ndl + ndv - ndl * ndv), 0.15)
    sheenVal = 0.30 * mat.sheen * dSheen * vSheen
    let omnv = clamp(1.0 - ndv, 0.0, 1.0)
    sheenAtten = 1.0 - 0.25 * mat.sheen * (omnv * omnv * omnv)

  for c in 0..2:
    let alb = float64(mat.albedo[c])
    let f0 = mat.dielectricF0 * (1.0 - mat.metal) + alb * mat.metal
    let f = f0 + (1.0 - f0) * fresFactor
    let kD = (1.0 - f) * (1.0 - mat.metal) * diffKeep * sheenAtten
    let sheenTint = 0.72 + 0.28 * alb
    let baseVal = kD * alb / PI + dBase * visBase * f + sheenVal * sheenTint * (1.0 - mat.metal)
    result[c] = float32(baseVal * coatTrans + coatSpec)

func evalAndPdfBsdf(n, v, l: Vec3, mat: BsdfParams, lw: LobeWeights,
                    includeSssDiffuse = false): tuple[bsdf: Vec3, pdf: float64] {.inline.} =
  ## Fused BSDF + PDF evaluation sharing half-vector, GGX D, and precomputed lobe weights.
  let ndl = float64(dot(n, l))
  if ndl <= 0.0: return
  let ndv = max(float64(dot(n, v)), 1e-5)
  let hSum = v + l
  let hLen = length(hSum)
  if hLen <= 1e-6'f32: return
  let h = hSum * (1'f32 / hLen)
  let ndh = max(float64(dot(n, h)), 0.0)
  let vdh = clamp(float64(dot(v, h)), 0.0, 1.0)
  let omv = 1.0 - vdh
  let omv2 = omv * omv
  let fresFactor = omv2 * omv2 * omv

  let alpha = mat.roughness * mat.roughness
  let dBase = ggxD(ndh, alpha)
  let visBase = ggxVis(ndv, ndl, alpha)
  let diffKeep = if includeSssDiffuse: 1.0 else: 1.0 - mat.sss

  var coatSpec = 0.0
  var coatTrans = 1.0
  var dCoat = 0.0
  var ac = 0.0
  if mat.coat > 0.0:
    ac = mat.coatRoughness * mat.coatRoughness
    let fc = 0.04 + 0.96 * fresFactor
    dCoat = ggxD(ndh, ac)
    coatSpec = mat.coat * dCoat * ggxVis(ndv, ndl, ac) * fc
    coatTrans = underCoat(mat.coat, ndv, ndl, fc)

  var sheenVal = 0.0
  var sheenAtten = 1.0
  if mat.sheen > 0.0:
    let sin2h = max(1.0 - ndh * ndh, 0.001)
    let dSheen = 4.0 * sin2h / (2.0 * PI)
    let vSheen = 1.0 / max(4.0 * (ndl + ndv - ndl * ndv), 0.15)
    sheenVal = 0.30 * mat.sheen * dSheen * vSheen
    let omnv = clamp(1.0 - ndv, 0.0, 1.0)
    sheenAtten = 1.0 - 0.25 * mat.sheen * (omnv * omnv * omnv)

  for c in 0..2:
    let alb = float64(mat.albedo[c])
    let f0 = mat.dielectricF0 * (1.0 - mat.metal) + alb * mat.metal
    let f = f0 + (1.0 - f0) * fresFactor
    let kD = (1.0 - f) * (1.0 - mat.metal) * diffKeep * sheenAtten
    let sheenTint = 0.72 + 0.28 * alb
    let baseVal = kD * alb / PI + dBase * visBase * f + sheenVal * sheenTint * (1.0 - mat.metal)
    result.bsdf[c] = float32(baseVal * coatTrans + coatSpec)

  var pdf = lw.pDiff * (ndl / PI)
  if ndv > 1e-7 and ndh > 1e-7:
    if lw.pSpec > 0.0:
      let a2 = alpha * alpha
      let g1v = 2.0 * ndv / (ndv + sqrt(a2 + (1.0 - a2) * ndv * ndv))
      pdf += lw.pSpec * (g1v * dBase / (4.0 * ndv))
    if lw.pCoat > 0.0:
      let ac2 = ac * ac
      let g1c = 2.0 * ndv / (ndv + sqrt(ac2 + (1.0 - ac2) * ndv * ndv))
      pdf += lw.pCoat * (g1c * dCoat / (4.0 * ndv))
  result.pdf = pdf

func pdfBsdf(n, v, l: Vec3, mat: BsdfParams): float64 =
  let ndl = float64(dot(n, l))
  if ndl <= 0.0: return 0.0
  let ndv = max(float64(dot(n, v)), 1e-5)
  let hSum = v + l
  let hLen = length(hSum)
  if hLen <= 1e-6'f32: return 0.0
  let h = hSum * (1'f32 / hLen)
  let ndh = max(float64(dot(n, h)), 0.0)
  let w = lobeWeights(n, v, mat)
  result = w.pDiff * (ndl / PI)
  if w.pSpec > 0.0:
    result += w.pSpec * pdfGgxVndf(ndv, ndh, mat.roughness * mat.roughness)
  if w.pCoat > 0.0:
    result += w.pCoat * pdfGgxVndf(ndv, ndh, mat.coatRoughness * mat.coatRoughness)

proc sampleGgxVndf(n, t, b, v: Vec3, alpha: float64, u1, u2: float32): Vec3 =
  ## Heitz (2018) isotropic GGX VNDF half-vector sampling, reflected to outgoing dir.
  let vx = float64(dot(v, t))
  let vy = float64(dot(v, b))
  let vz = max(float64(dot(v, n)), 1e-5)
  let sx = alpha * vx
  let sy = alpha * vy
  let sz = vz
  let sLen = sqrt(sx * sx + sy * sy + sz * sz)
  let vhx = sx / sLen; let vhy = sy / sLen; let vhz = sz / sLen
  let lensq = vhx * vhx + vhy * vhy
  var t1x, t1y: float64
  if lensq > 1e-12:
    let inv = 1.0 / sqrt(lensq)
    t1x = -vhy * inv; t1y = vhx * inv
  else:
    t1x = 1.0; t1y = 0.0
  let t2x = -vhz * t1y
  let t2y = vhz * t1x
  let t2z = vhx * t1y - vhy * t1x
  let r = sqrt(float64(u1))
  let phi = 2.0 * PI * float64(u2)
  let p1 = r * cos(phi)
  let s = 0.5 * (1.0 + vhz)
  let p2 = (1.0 - s) * sqrt(max(0.0, 1.0 - p1 * p1)) + s * (r * sin(phi))
  let pz = sqrt(max(0.0, 1.0 - p1 * p1 - p2 * p2))
  let nhx = t1x * p1 + t2x * p2 + vhx * pz
  let nhy = t1y * p1 + t2y * p2 + vhy * pz
  let nhz = max(1e-6, t2z * p2 + vhz * pz)
  let hx = alpha * nhx; let hy = alpha * nhy; let hz = nhz
  let hInv = 1.0 / sqrt(hx * hx + hy * hy + hz * hz)
  let hw = t * float32(hx * hInv) + b * float32(hy * hInv) + n * float32(hz * hInv)
  let vdh = dot(v, hw)
  unit(hw * (2'f32 * vdh) - v)

proc sampleHenyeyGreenstein(dir: Vec3, g: float32, u1, u2: float32): Vec3 =
  ## Sample scattering direction inside subsurface tissue (forward g ~ 0.25 for dermis).
  let cosTheta =
    if abs(g) < 1e-3'f32: 1'f32 - 2'f32 * u1
    else:
      let sqr = (1'f32 - g * g) / (1'f32 - g + 2'f32 * g * u1)
      (1'f32 + g * g - sqr * sqr) / (2'f32 * g)
  let sinTheta = sqrt(max(0'f32, 1'f32 - cosTheta * cosTheta))
  let phi = Turn * u2
  let axis = if abs(dir[0]) < 0.9'f32: vec3(1, 0, 0) else: vec3(0, 1, 0)
  let t = unit(cross(dir, axis))
  let b = cross(dir, t)
  unit(dir * cosTheta + (t * cos(phi) + b * sin(phi)) * sinTheta)

func misPower2(a, b: float64): float64 {.inline.} =
  let a2 = a * a
  let b2 = b * b
  if a2 + b2 <= 1e-30: 0.0 else: a2 / (a2 + b2)

func isHairHit(h: Hit, mat: BsdfParams): bool {.inline.} =
  ## Cylindrical dielectric fibers (Embree native curves) use Marschner/Chiang fiber scattering.
  dot(h.tangent, h.tangent) > 0.5'f32 and mat.metal < 0.5

func gaussLobe(x, sigma: float64): float64 {.inline.} =
  let s = max(sigma, 0.03)
  exp(-0.5 * (x * x) / (s * s)) / (sqrt(2.0 * PI) * s)

func evalHairBsdf(tangent, wo, wi: Vec3, mat: BsdfParams): Vec3 =
  ## Marschner (2003) / Chiang (2016) cylindrical dielectric hair fiber BCSDF:
  ## combines tilted-cuticle R specular reflection, backlit forward TT cortex transmission,
  ## colored TRT internal bounce, and energy-conserving dual-scattering ambient mass.
  let sinTo = clamp(float64(dot(wo, tangent)), -0.999, 0.999)
  let sinTi = clamp(float64(dot(wi, tangent)), -0.999, 0.999)
  let cosTo = sqrt(max(1e-6, 1.0 - sinTo * sinTo))
  let cosTi = sqrt(max(1e-6, 1.0 - sinTi * sinTi))
  let thetaO = arcsin(sinTo)
  let thetaI = arcsin(sinTi)
  let thetaH = thetaI + thetaO
  let cosThetaD = max(0.45, cos(0.5 * (thetaI - thetaO)))

  let woPerp = wo - tangent * float32(sinTo)
  let wiPerp = wi - tangent * float32(sinTi)
  let cosPhi = clamp(float64(dot(woPerp, wiPerp)) / max(cosTo * cosTi, 1e-5), -1.0, 1.0)
  let phi = arccos(cosPhi)

  # Cuticle scale tilt (~3 deg toward root) separates colorless R sheen from colored TRT lobe.
  const alpha = 0.052
  let betaR = max(0.10, mat.roughness * 0.65)
  let betaTT = max(0.07, betaR * 0.55)
  let betaTRT = max(0.18, betaR * 1.90)

  let cosHalf = sqrt(max(0.0, 0.5 * (1.0 + clamp(float64(dot(wo, wi)), -1.0, 1.0))))
  let fR = fresnelDielectric(cosHalf, 1.0, 1.55)
  let f0 = fresnelDielectric(max(0.25, cosThetaD * cos(0.5 * phi)), 1.0, 1.55)
  let oneMinusF = 1.0 - f0

  let mR = gaussLobe(thetaH - 2.0 * alpha, betaR)
  let nR = 0.25 * cos(0.5 * phi)
  let rSpec = fR * mR * nR * (0.55 + 0.55 * mat.coat)

  let mTT = gaussLobe(thetaH + alpha, betaTT)
  let sTT = 0.34 + 0.44 * mat.roughness
  let dPhi = PI - phi
  let nTT = exp(-0.5 * (dPhi * dPhi) / (sTT * sTT)) / (sqrt(2.0 * PI) * sTT)
  let ttGeom = oneMinusF * oneMinusF * mTT * nTT * (0.75 + 0.65 * mat.sss)

  let mTRT = gaussLobe(thetaH + 4.0 * alpha, betaTRT)
  let nTRT = (0.65 + 0.35 * cosPhi) / (2.0 * PI)
  let trtGeom = oneMinusF * oneMinusF * f0 * mTRT * nTRT * 1.45

  # Soft cylindrical multi-scatter ambient term (prevents dark hair bundles from crushing black).
  let invCos = 1.0 / cosThetaD
  let kajiyaDiff = (0.18 + 0.24 * cosTi) * oneMinusF / PI
  for c in 0..2:
    let alb = clamp(float64(mat.albedo[c]), 0.005, 0.98)
    let tFib = pow(alb, 0.72)
    let val = (rSpec + ttGeom * tFib + trtGeom * tFib * tFib) * invCos + kajiyaDiff * alb
    result[c] = float32(max(0.0, val))

func pdfHairBsdf(tangent, wo, wi: Vec3, mat: BsdfParams): float64 =
  let sinTo = clamp(float64(dot(wo, tangent)), -0.999, 0.999)
  let sinTi = clamp(float64(dot(wi, tangent)), -0.999, 0.999)
  let cosTo = sqrt(max(1e-6, 1.0 - sinTo * sinTo))
  let cosTi = sqrt(max(1e-6, 1.0 - sinTi * sinTi))
  let thetaO = arcsin(sinTo)
  let thetaI = arcsin(sinTi)
  let thetaH = thetaI + thetaO
  let woPerp = wo - tangent * float32(sinTo)
  let wiPerp = wi - tangent * float32(sinTi)
  let cosPhi = clamp(float64(dot(woPerp, wiPerp)) / max(cosTo * cosTi, 1e-5), -1.0, 1.0)
  let phi = arccos(cosPhi)
  let betaR = max(0.10, mat.roughness * 0.65)
  let betaTT = max(0.07, betaR * 0.55)
  let sTT = 0.34 + 0.44 * mat.roughness
  let dPhi = PI - phi
  let pR = gaussLobe(thetaH - 0.104, betaR) * (0.25 * cos(0.5 * phi)) / max(0.25, cosTi)
  let pTT = gaussLobe(thetaH + 0.052, betaTT) *
            (exp(-0.5 * (dPhi * dPhi) / (sTT * sTT)) / (sqrt(2.0 * PI) * sTT)) / max(0.25, cosTi)
  let pIso = 1.0 / (4.0 * PI)
  0.32 * pR + 0.33 * pTT + 0.35 * pIso

proc sampleHairBsdf(tangent, wo: Vec3, mat: BsdfParams, u0, u1, u2: float32): Vec3 =
  ## Full-sphere importance sampling for cylindrical hair fibers (R cone, TT backlit cone, isotropic).
  let sinTo = clamp(float64(dot(wo, tangent)), -0.999, 0.999)
  let thetaO = arcsin(sinTo)
  let woPerp = wo - tangent * float32(sinTo)
  let perpLen = length(woPerp)
  let uAxis = if perpLen > 1e-5'f32: woPerp * (1'f32 / perpLen)
              else:
                let a = if abs(tangent[0]) < 0.9'f32: vec3(1, 0, 0) else: vec3(0, 1, 0)
                unit(cross(tangent, a))
  let vAxis = cross(tangent, uAxis)
  if u0 > 0.65'f32:
    # Uniform sphere multi-scatter sample
    let cosT = 1'f32 - 2'f32 * u1
    let sinT = sqrt(max(0'f32, 1'f32 - cosT * cosT))
    let ph = Turn * u2
    return unit(tangent * cosT + (uAxis * cos(ph) + vAxis * sin(ph)) * sinT)
  let betaR = max(0.10, mat.roughness * 0.65)
  # Box-Muller Gaussian pair from (u1, u2)
  let rG = sqrt(-2.0 * ln(max(1e-6, float64(u1))))
  let g1 = rG * cos(2.0 * PI * float64(u2))
  let g2 = rG * sin(2.0 * PI * float64(u2))
  var thetaI, phi: float64
  if u0 < 0.32'f32:
    # R specular cone
    thetaI = clamp(-thetaO + 0.104 + g1 * betaR, -1.52, 1.52)
    phi = clamp(g2 * 0.9, -PI, PI)
  else:
    # TT forward transmission cone (centered near phi = PI)
    let betaTT = max(0.07, betaR * 0.55)
    let sTT = 0.34 + 0.44 * mat.roughness
    thetaI = clamp(-thetaO - 0.052 + g1 * betaTT, -1.52, 1.52)
    phi = PI + clamp(g2 * sTT, -PI, PI)
  let sinTi = float32(sin(thetaI))
  let cosTi = float32(cos(thetaI))
  unit(tangent * sinTi + (uAxis * float32(cos(phi)) + vAxis * float32(sin(phi))) * cosTi)

const
  allLightsThreshold = 12

proc sampleOneEmitter(w: ptr Work, light: EmitterTriangle, pSelect: float64,
                      h: Hit, n, view: Vec3, mat: BsdfParams,
                      useMis, exitLambertOnly: bool, seed: var uint32): Vec3 =
  let r = sqrt(rand(seed))
  let s = rand(seed)
  let delta = (light.p-h.pos)+light.edgeU*(r*(1-s))+light.edgeV*(r*s)
  let d2 = dot(delta, delta)
  if d2 <= rayStart*rayStart: return
  let dist = sqrt(d2)
  let dir = delta*(1'f32/dist)
  let isHair = not exitLambertOnly and isHairHit(h, mat)
  let ndl = dot(n, dir)
  if not isHair and (ndl <= 0 or dot(h.geomNormal, dir) <= 0): return
  if light.shut and dot(light.normal, dir) >= 0: return
  let cosine = abs(dot(light.normal, dir)) # two-sided emission
  if cosine <= 0: return
  let tolerance = max(rayStart, dist*0.00001'f32)
  let rayOrigin = if isHair: h.pos + dir * (rayStart * 12'f32) else: h.pos
  let traceDist = if isHair: max(rayStart, dist - rayStart * 12'f32) else: dist
  var near = rayStart
  var weight = 1'f32
  let lightMat = w.scene.pieces[light.piece].finish
  let constEmitter = lightMat.shader == nil and lightMat.pigment == nil and lightMat.dermis == nil
  if lightMat.unseen:
    weight = lightMat.reaches(h.piece)
    if weight == 0: return
  if constEmitter and (lightMat.unseen or opaqueShadowPiece(lightMat)) and traceDist - tolerance > near:
    if w.world.occluded(rayOrigin, dir, near, traceDist - tolerance, mask = 1'u32): return
    if w.world.hasTransGeom:
      let limit = if w.sky.maxLayers == 0: 12 else: w.sky.maxLayers
      let segFar = traceDist - tolerance
      var tNear = near
      for layer in 0..<limit:
        let sh = w.world.traceShadow(rayOrigin, dir, tNear, segFar, mask = 2'u32)
        if sh.piece < 0: break
        case w.shadowKinds[][sh.piece]
        of skOpaque:
          return
        of skRefract:
          weight *= w.shadowTrans[][sh.piece]
          if weight < 1e-4'f32: return
          tNear = sh.dist + max(rayStart, sh.dist * 1e-6'f32)
          if tNear >= segFar: break
        of skConstTrans:
          weight *= w.shadowTrans[][sh.piece]
          if weight <= 1e-5'f32: return
          tNear = sh.dist + max(rayStart, sh.dist * 1e-6'f32)
          if tNear >= segFar: break
        of skDynamic:
          let hit = w.world.trace(rayOrigin, dir, tNear, segFar, mask = 2'u32)
          if hit.piece < 0: break
          let response = w.response(hit, dir, sat(-dot(hit.normal, dir)), skipRelief = true)
          if response.refract > 0'f32 and response.opacity >= 1'f32:
            let r0 = (response.ior - 1'f32) / (response.ior + 1'f32)
            weight *= response.refract * (1'f32 - r0 * r0)
            if weight < 1e-4'f32: return
          elif response.opacity >= 1'f32:
            return
          else:
            weight *= 1'f32 - response.opacity
            if weight <= 1e-5'f32: return
          tNear = hit.dist + max(rayStart, hit.dist * 1e-6'f32)
          if tNear >= segFar: break
    let pLight = pSelect * light.invArea * float64(d2) / float64(cosine)
    var bsdf: Vec3
    var pBsdf: float64
    if exitLambertOnly:
      bsdf = white(float32(1.0 / PI))
      pBsdf = float64(ndl) / PI
    elif isHair:
      bsdf = evalHairBsdf(h.tangent, view, dir, mat)
      pBsdf = if useMis: pdfHairBsdf(h.tangent, view, dir, mat) else: 0.0
    elif useMis:
      let ep = evalAndPdfBsdf(n, view, dir, mat, lobeWeights(n, view, mat))
      bsdf = ep.bsdf
      pBsdf = ep.pdf
    else:
      bsdf = evalBsdf(n, view, dir, mat)
      pBsdf = 0.0
    let misW = if useMis and not lightMat.unseen: misPower2(pLight, pBsdf) else: 1.0
    let cosFactor = if isHair: 1'f32 else: ndl
    let scale = float32(misW / pLight) * weight * cosFactor
    return had(bsdf, lightMat.glow) * scale
  let limit = if w.sky.maxLayers == 0: 12 else: w.sky.maxLayers
  for layer in 0..<limit:
    let sh = w.world.traceShadow(rayOrigin, dir, near, traceDist+tolerance)
    if sh.piece < 0: return
    if sh.piece == light.piece and abs(sh.dist-traceDist) <= tolerance:
      let (emColor, emOpacity) =
        if constEmitter:
          (lightMat.glow, 1'f32 - lightMat.transmission)
        else:
          let hit = w.world.trace(rayOrigin, dir, near, traceDist+tolerance)
          if hit.piece != light.piece: return
          let response = w.response(hit, dir, sat(-dot(hit.normal, dir)), skipRelief = true)
          (response.emission, response.opacity)
      let pLight = pSelect * light.invArea * float64(d2) / float64(cosine)
      let bsdf =
        if exitLambertOnly:
          white(float32(1.0 / PI))
        elif isHair:
          evalHairBsdf(h.tangent, view, dir, mat)
        else:
          evalBsdf(n, view, dir, mat)
      let pBsdf =
        if exitLambertOnly: float64(ndl) / PI
        elif isHair: pdfHairBsdf(h.tangent, view, dir, mat)
        else: pdfBsdf(n, view, dir, mat)
      let misW = if useMis: misPower2(pLight, pBsdf) else: 1.0
      let cosFactor = if isHair: 1'f32 else: ndl
      let scale = float32(misW / pLight) * weight * emOpacity * cosFactor
      return had(bsdf, emColor) * scale
    case w.shadowKinds[][sh.piece]
    of skOpaque:
      return
    of skRefract:
      weight *= w.shadowTrans[][sh.piece]
      if weight < 1e-4'f32: return
      near = sh.dist + max(rayStart, sh.dist * 1e-6'f32)
      if near >= traceDist + tolerance: return
    of skConstTrans:
      weight *= w.shadowTrans[][sh.piece]
      if weight <= 1e-5'f32: return
      near = sh.dist + max(rayStart, sh.dist * 1e-6'f32)
      if near >= traceDist + tolerance: return
    of skDynamic:
      let hit = w.world.trace(rayOrigin, dir, near, traceDist+tolerance)
      if hit.piece < 0: return
      let response = w.response(hit, dir, sat(-dot(hit.normal, dir)), skipRelief = true)
      if response.refract > 0'f32 and response.opacity >= 1'f32:
        let r0 = (response.ior - 1'f32) / (response.ior + 1'f32)
        let trans = response.refract * (1'f32 - r0 * r0)
        weight *= trans
        if weight < 1e-4'f32: return
        near = hit.dist + max(rayStart, hit.dist * 1e-6'f32)
        if near >= traceDist + tolerance: return
        continue
      if response.opacity >= 1: return
      weight *= 1-response.opacity
      near = hit.dist+max(rayStart, hit.dist*1e-6'f32)
      if near >= traceDist+tolerance: return

proc directSample(w: ptr Work, h: Hit, n, view: Vec3, mat: BsdfParams,
                  useMis, exitLambertOnly: bool, seed: var uint32): Vec3 =
  let isHair = not exitLambertOnly and isHairHit(h, mat)
  if w.sources[].len <= allLightsThreshold:
    # Deterministic all-visible-light evaluation for studio rigs: eliminates inter-light
    # selection noise on shadow-side fill while keeping per-triangle MIS 100% unbiased.
    for i in 0..<w.sources[].len:
      let light = w.sources[][i]
      if not isHair:
        let d0 = light.p - h.pos
        if dot(h.geomNormal, d0) <= 0'f32 and
           dot(h.geomNormal, d0 + light.edgeU) <= 0'f32 and
           dot(h.geomNormal, d0 + light.edgeV) <= 0'f32:
          continue
      result = result + w.sampleOneEmitter(light, 1.0, h, n, view, mat, useMis, exitLambertOnly, seed)
    return
  let total = w.sources[][^1].endWeight
  let key = float64(rand(seed))*total
  var lo = 0
  var hi = w.sources[].high
  while lo < hi:
    let mid = (lo+hi) div 2
    if key < w.sources[][mid].endWeight: hi = mid
    else: lo = mid+1
  let light = w.sources[][lo]
  let prevW = if lo == 0: 0.0 else: w.sources[][lo - 1].endWeight
  let pSelect = (light.endWeight - prevW) / total
  w.sampleOneEmitter(light, pSelect, h, n, view, mat, useMis, exitLambertOnly, seed)

proc localLight(w: ptr Work, h: Hit, n, view: Vec3, mat: BsdfParams, exitLambertOnly = false): Vec3 =
  for light in w.sky.air.illumination(w.world, h):
    let cosine = dot(n, light.direction)
    if cosine > 0:
      let bsdf = if exitLambertOnly: white(float32(1.0 / PI)) else: evalBsdf(n, view, light.direction, mat)
      result = result + had(light.radiance, bsdf) * cosine

func scatterProfile*(s:SurfaceResponse,u:float64):tuple[radius,gain:Vec3] =
  ## Reuse the conditional uniform variate within the SSS lobe. One walk
  ## samples a mixture of two profiles. The two expected gains sum to
  ## one in every band, even when red travels deeper than blue.
  let f=s.shallowShare
  let prob=(float64(f[0])+float64(f[1])+float64(f[2]))/3
  if prob<=0:return (s.sssRadius,white(1))
  if prob>=1:return (s.shallowRadius,white(1))
  if u<prob:
    (s.shallowRadius,f*float32(1/prob))
  else:
    (s.sssRadius,(white(1)-f)*float32(1/(1-prob)))

proc randomWalkSss(w: ptr Work, entry: Hit, albedo, radius: Vec3, seed: var uint32): WalkResult =
  ## Hero-channel MIS random-walk subsurface scattering (Christensen-Burley 2015).
  ## Enters closed geometry and scatters with per-channel RGB mean free path in metres,
  ## yielding warm crimson backlighting through thin ears/fingers and soft shadow terminators.
  var sigmaT, sigmaS: array[3, float64]
  for c in 0..2:
    let a = clamp(float64(albedo[c]), 0.001, 0.999)
    # Christensen-Burley single-scattering albedo inversion matching diffuse surface reflectance.
    let alpha = clamp(1.0 - exp(a * (-5.09406 + a * (2.61188 - a * 4.31805))), 0.0, 0.999)
    let d = max(float64(radius[c]), 1e-5)
    sigmaT[c] = 1.0 / d
    sigmaS[c] = alpha * sigmaT[c]

  let inNormal = entry.geomNormal * -1'f32
  let axis = if abs(inNormal[0]) < 0.9'f32: vec3(1, 0, 0) else: vec3(0, 1, 0)
  let t = unit(cross(inNormal, axis))
  let b = cross(inNormal, t)
  let u1 = rand(seed)
  let u2 = rand(seed)
  var walkDir = inNormal * sqrt(1'f32 - u2) + (t * cos(Turn * u1) + b * sin(Turn * u1)) * sqrt(u2)
  var pos = entry.pos + inNormal * (rayStart * 4'f32)
  var wt = [1.0, 1.0, 1.0]

  for step in 0..<64:
    # Importance-weight hero channel by surviving spectral throughput so extinguished
    # channels (e.g. blue deep inside skin) stop inflating red variance.
    let wSum = wt[0] + wt[1] + wt[2]
    if wSum <= 1e-12: return
    let p0 = wt[0] / wSum
    let p1 = wt[1] / wSum
    let p2 = wt[2] / wSum
    let uCh = float64(rand(seed))
    let ch = if uCh < p0: 0 elif uCh < p0 + p1: 1 else: 2
    let dist = float32(-ln(max(1e-7'f64, float64(rand(seed)))) / sigmaT[ch])
    let hit = w.world.trace(pos, walkDir, rayStart, dist)
    if hit.piece == entry.piece:
      let d = float64(hit.dist)
      let e0 = exp(-sigmaT[0] * d)
      let e1 = exp(-sigmaT[1] * d)
      let e2 = exp(-sigmaT[2] * d)
      let pdfExit = p0 * e0 + p1 * e1 + p2 * e2
      if pdfExit <= 1e-12: return
      wt[0] *= e0 / pdfExit
      wt[1] *= e1 / pdfExit
      wt[2] *= e2 / pdfExit
      var exitHit = hit
      # Ray approached boundary from inside, so outward normal opposes trace's facing normal.
      exitHit.normal = hit.normal * -1'f32
      exitHit.geomNormal = hit.geomNormal * -1'f32
      exitHit.frontFace = true
      return WalkResult(exited: true, exitHit: exitHit,
        weight: [float32(wt[0]), float32(wt[1]), float32(wt[2])])
    if hit.piece >= 0:
      # Encountered a different embedded object; terminate cleanly.
      return

    pos = pos + walkDir * dist
    let d = float64(dist)
    let e0 = exp(-sigmaT[0] * d)
    let e1 = exp(-sigmaT[1] * d)
    let e2 = exp(-sigmaT[2] * d)
    let pdfScatter = p0 * sigmaT[0] * e0 + p1 * sigmaT[1] * e1 + p2 * sigmaT[2] * e2
    if pdfScatter <= 1e-12: return
    wt[0] *= sigmaS[0] * e0 / pdfScatter
    wt[1] *= sigmaS[1] * e1 / pdfScatter
    wt[2] *= sigmaS[2] * e2 / pdfScatter
    # Exact isotropic similarity-reduced scatter matching Christensen-Burley's alpha(A)
    # inversion — prevents photons diving excessively deep inside thick volumes like heads.
    walkDir = sampleHenyeyGreenstein(walkDir, 0'f32, rand(seed), rand(seed))
    if step >= 6:
      let survive = min(0.95, max(wt[0], max(wt[1], wt[2])))
      if survive < 1e-4 or float64(rand(seed)) > survive: return
      wt[0] /= survive; wt[1] /= survive; wt[2] /= survive

func sunlight*(toward: Direction[World], irradiance: Vec3, diameter: Degrees): Sun =
  ## Uniform distant disc. Irradiance is RGB energy on a plane facing its center.
  ## Changing apparent diameter softens shadows at constant normal irradiance.
  if not (diameter.toFloat32 >= 0.01 and diameter.toFloat32 <= 90 and
          isFinite(irradiance) and min(irradiance[0],min(irradiance[1],irradiance[2])) >= 0):
    raise newException(ValueError,"Invalid irradiance or apparent solar diameter")
  result.axis = unit(toward.rawVec3)
  let a = if abs(result.axis[0]) < 0.9: vec3(1,0,0) else: vec3(0,1,0)
  result.tangent = unit(cross(result.axis,a))
  result.bitangent = cross(result.axis,result.tangent)
  result.oneMinusCos = 2*sq(sin(diameter.toRadians.toFloat32*0.25'f32))
  result.solidAngle = Turn*result.oneMinusCos
  result.energy = irradiance*(2/(2-result.oneMinusCos))
  if not isFinite(result.energy*(1/result.solidAngle)):
    raise newException(ValueError,"Solar radiance exceeds scene range")

func disc(s: Sun, dir: Vec3): Vec3 {.inline.} =
  if s.solidAngle > 0 and dot(s.axis-dir,s.axis-dir) <= 2*s.oneMinusCos:
    return s.energy*(1/s.solidAngle)

func sunWeight(n, geom, ray: Vec3, share: float32): float32 {.inline.} =
  # Negative weights select back-side diffuse transport. Both normals
  # must agree on the incident hemisphere to avoid leaking across folds.
  let cosine = dot(n,ray)
  let face = dot(geom,ray)
  if cosine > 0 and face > 0: cosine*(1-share)
  elif cosine < 0 and face < 0: cosine*share
  else: 0'f32

proc lightVisibility(w:ptr Work,h:Hit,ray:Vec3,limit:float32):float32 =
  var near = max(rayStart, max(abs(h.pos[0]),max(abs(h.pos[1]),abs(h.pos[2])))*1e-6'f32)
  if w.world.occluded(h.pos, ray, near, limit, mask = 1'u32):
    return 0'f32
  if not w.world.hasTransGeom:
    return 1'f32
  var visibility = 1'f32
  for layer in 0..<(if w.sky.maxLayers == 0: 12 else: w.sky.maxLayers):
    let sh = w.world.traceShadow(h.pos, ray, near, limit, mask = 2'u32)
    if sh.piece < 0: return visibility
    case w.shadowKinds[][sh.piece]
    of skOpaque:
      return 0'f32
    of skRefract, skConstTrans:
      visibility *= w.shadowTrans[][sh.piece]
      if visibility <= 1e-5'f32: return 0'f32
      near = sh.dist + max(rayStart, sh.dist * 1e-6'f32)
    of skDynamic:
      let cover = w.world.trace(h.pos, ray, near, limit, mask = 2'u32)
      if cover.piece < 0: return visibility
      let other = w.response(cover, ray, sat(-dot(cover.normal, ray)), skipRelief = true)
      if other.refract > 0'f32 and other.opacity >= 1'f32:
        let r0 = (other.ior - 1'f32) / (other.ior + 1'f32)
        visibility *= other.refract * (1'f32 - r0 * r0)
      else:
        visibility *= 1-other.opacity
      if visibility <= 1e-5'f32: return 0'f32
      near = cover.dist+max(rayStart,cover.dist*1e-6'f32)

proc directSun(w: ptr Work, h: Hit, n, view: Vec3, mat: BsdfParams,
               seed: var uint32, diffuseExit = false): Vec3 =
  let sun = w.sky.sun
  # Uniform solid angle. Keep 1-cos separately for small angular radii.
  let x = rand(seed)*sun.oneMinusCos
  let phi = Turn*rand(seed)
  let ray = sun.axis*(1-x)+(sun.tangent*cos(phi)+sun.bitangent*sin(phi))*sqrt(x*(2-x))
  let cosine = sunWeight(n,h.geomNormal,ray,if diffuseExit: 0'f32 else: mat.sunScatter)
  if cosine == 0: return
  let visibility=w.lightVisibility(h,ray,1e30'f32)
  if visibility<=0:return
  let f = if cosine < 0: mat.albedo*float32(1/PI)
          elif diffuseExit: white(float32(1/PI))
          else: evalBsdf(n,view,ray,mat)
  had(f,sun.energy)*(abs(cosine)*visibility)

func cornealWeight(n,view,ray:Vec3,r2,radius,rough,f0:float32):float32 =
  # GGX around the half-vector. Approximate the apparent disc by widening
  # the lobe in slope space. Its angular radius halves in the half-vector.
  let halfSum=view+ray
  let nh=clamp(dot(n,halfSum)/sqrt(max(0.000001'f32,dot(halfSum,halfSum))),0'f32,1'f32)
  let alpha=rough*rough
  let spread=alpha*alpha+0.25'f32*radius*radius/r2
  let denom=(1'f32-nh*nh)+spread*nh*nh
  let cosine=max(0.25'f32,dot(n,view))
  f0*spread/(12.56637061'f32*r2*cosine*denom*denom)

proc catchlightAt(w:ptr Work,h:Hit,view:Vec3,s:SurfaceResponse):Vec3 =
  let lamp=w.sky.catchlight
  let delta=lamp.position-h.pos
  let d2=dot(delta,delta)
  if d2<=lamp.radius*lamp.radius:return
  let distance=sqrt(d2)
  let ray=delta*(1'f32/distance)
  let n=s.normal.rawVec3
  if dot(h.geomNormal,ray)<=0 or dot(n,ray)<=0:return
  let strength=cornealWeight(n,view,ray,d2,lamp.radius,s.roughness,s.cornealF0)
  lamp.intensity*(strength*w.lightVisibility(h,ray,distance))

const mirrorLike = 0.25  ## Reflections up to this roughness show the haze in front of what they reflect.

proc escaped(w: ptr Work, origin, dir, throughput: Vec3, throughGlass = false): Vec3 =
  # The sun already has its own direct estimator at non-delta surfaces.
  var radiance: Vec3
  if w.sky.bounceSky:
    radiance = w.sky.skyAt(Point[World](origin),Direction[World](dir),w.scene.tick)
    if not isFinite(radiance) or min(radiance[0],min(radiance[1],radiance[2])) < 0:
      raise newException(ValueError,"Invalid environment radiance")
  if throughGlass: radiance = radiance+w.sky.sun.disc(dir)
  had(throughput,radiance)

proc transport(w: ptr Work, primary: Hit, direction: Vec3,
               seed: var uint32, first: SurfaceResponse): Vec3 =
  var h = primary
  var dir = direction
  var surface = first
  if surface.opacity == 0: return
  # Primary hit always adds direct visible emission.
  result = surface.emission
  let solar = w.sky.sun.solidAngle > 0
  if w.sources[].len == 0 and not w.sky.air.lit and not solar and not w.sky.bounceSky: return
  let totalLight = if w.sources[].len > 0: w.sources[][^1].endWeight else: 0.0
  var throughput = white(1)
  var prevPdf = 0.0
  var pathRough = 0.0
  var maxDepth = w.sky.diffuseBounces
  var bonusBudget = 4 # Extra bounce budget for refractive media (e.g., cornea -> iris)
  var depth = 0
  while depth <= maxDepth:
    if depth > 0:
      # MIS-weighted emission when a BSDF bounce ray lands on an emitter.
      if surface.emission != default(Vec3):
        let baseDensity = emitterLuminance(w.scene.pieces[h.piece].finish.glow)
        var wBsdf = 1.0
        if baseDensity > 0.0 and totalLight > 0:
          let cosLight = abs(float64(dot(h.geomNormal, dir)))
          if cosLight > 1e-7:
            var pArea = baseDensity / totalLight
            if w.sources[].len <= allLightsThreshold:
              # Match per-triangle deterministic evaluation in `directSample`.
              var bestDist = 1e30'f32
              for i in 0..<w.sources[].len:
                let lt = w.sources[][i]
                if lt.piece != h.piece: continue
                let c = lt.p + (lt.edgeU + lt.edgeV) * (1'f32 / 3'f32)
                let dPlane = abs(dot(h.pos - lt.p, lt.normal))
                let dc = dPlane * 100'f32 + length(h.pos - c)
                if dc < bestDist:
                  bestDist = dc
                  pArea = lt.invArea
            let pLight = pArea * float64(h.dist * h.dist) / cosLight
            wBsdf = misPower2(prevPdf, pLight)
        var contrib = had(throughput, surface.emission) * float32(wBsdf)
        if depth >= 2:
          let peak = max(contrib[0], max(contrib[1], contrib[2]))
          if peak > 12'f32: contrib = contrib * (12'f32 / peak)
        result = result + contrib

    var mat = makeBsdf(surface)
    let n = surface.normal.rawVec3
    let view = dir * -1'f32

    # Dielectric refraction / transmission (e.g., human cornea, tear film, glass).
    if mat.refract > 0.0 and float64(rand(seed)) < mat.refract:
      let etaI = if h.frontFace: 1.0 else: mat.ior
      let etaT = if h.frontFace: mat.ior else: 1.0
      let axis = if abs(n[0]) < 0.9'f32: vec3(1, 0, 0) else: vec3(0, 1, 0)
      let tangent = unit(cross(n, axis))
      let bitangent = cross(n, tangent)
      var hw = n
      if mat.roughness > 0.06:
        # Perturb microfacet normal for frosted glass.
        let rDir = sampleGgxVndf(n, tangent, bitangent, view, mat.roughness * mat.roughness, rand(seed), rand(seed))
        let hSum = view + rDir
        if length(hSum) > 1e-5'f32: hw = unit(hSum)
      let cosI = clamp(float64(dot(view, hw)), 0.0, 1.0)
      let fDiel = fresnelDielectric(cosI, etaI, etaT)
      var nextDir: Vec3
      var offsetSign = 1'f32
      if float64(rand(seed)) < fDiel:
        # Crisp Fresnel reflection (corneal catchlights / glass reflection).
        nextDir = unit(hw * float32(2.0 * cosI) - view)
        offsetSign = 1'f32
      else:
        let eta = etaI / etaT
        let k = 1.0 - eta * eta * (1.0 - cosI * cosI)
        if k <= 0.0:
          nextDir = unit(hw * float32(2.0 * cosI) - view)
          offsetSign = 1'f32
        else:
          nextDir = unit(dir * float32(eta) + hw * float32(eta * cosI - sqrt(k)))
          offsetSign = -1'f32
          if not h.frontFace:
            throughput = had(throughput, mat.albedo)
      if bonusBudget > 0:
        inc maxDepth
        dec bonusBudget
      if depth >= maxDepth: break
      prevPdf = if mat.roughness <= 0.06: 1e6 else: 1.0 / (mat.roughness * mat.roughness)
      dir = nextDir
      let origin = h.pos + h.geomNormal * (rayStart * 2'f32 * offsetSign)
      var near = rayStart
      let limit = if w.sky.maxLayers == 0: 12 else: w.sky.maxLayers
      var found = false
      for layer in 0..<limit:
        h = w.world.trace(origin, dir, near, 1e30'f32)
        if h.piece < 0: return result+w.escaped(origin,dir,throughput,true)
        surface = w.response(h, dir, sat(-dot(h.normal, dir)), skipRelief = pathRough > 0.25)
        if surface.opacity == 1 or rand(seed) < surface.opacity:
          found = true
          break
        near = h.dist + max(rayStart, h.dist * 1e-6'f32)
      if not found: break
      if w.sky.openAir.hazy and pathRough <= mirrorLike:
        let v = w.sky.openAir.veil(w.sky.environment, Point[World](origin), dir, h.dist, 0, w.scene.tick)
        result = result + had(throughput, v.air)
        throughput = had(throughput, v.clear)
      inc depth
      continue

    # Path-space roughness regularization: keep primary glossy/clearcoat reflections
    # sharp while suppressing diffuse->glossy->emitter caustic fireflies.
    if depth > 0 and pathRough > 0.25:
      mat.roughness = max(mat.roughness, pathRough * 0.65)
      mat.coatRoughness = max(mat.coatRoughness, pathRough * 0.45)

    let moreBounces = depth < maxDepth
    if solar:
      result = result + had(throughput,w.directSun(h,n,view,mat,seed))
    if totalLight > 0:
      var direct = had(throughput, w.directSample(h, n, view, mat, moreBounces, false, seed))
      if depth > 0:
        let peak = max(direct[0], max(direct[1], direct[2]))
        if peak > 12'f32: direct = direct * (12'f32 / peak)
      result = result + direct
    if w.sky.air.lit:
      result = result + had(throughput, w.localLight(h, n, view, mat, false))
    if w.sky.causticCasters.len > 0 and mat.metal < 0.5 and mat.refract <= 0.0:
      # Autodiff Specular Manifold Sampling (SMS / MNEE) for focused refractive caustics
      if w.sources[].len > 0:
        for ei in 0..<min(w.sources[].len, allLightsThreshold):
          let lt = w.sources[][ei]
          let cPos = lt.p + (lt.edgeU + lt.edgeV) * (1.0'f32 / 3.0'f32)
          let area = float32(1.0 / max(lt.invArea, 1e-9))
          let lPow = w.scene.pieces[lt.piece].finish.glow * area
          let caust = evalManifoldCaustics(w.sky.causticCasters, w.world, h.pos, n, cPos, lPow)
          if caust != default(Vec3):
            result = result + had(throughput, had(mat.albedo * float32(1.0 / PI), caust))
      if solar:
        let sunFar = h.pos + w.sky.sun.axis * 100.0'f32
        let caust = evalManifoldCaustics(w.sky.causticCasters, w.world, h.pos, n, sunFar, w.sky.sun.energy * 10000.0'f32)
        if caust != default(Vec3):
          result = result + had(throughput, had(mat.albedo * float32(1.0 / PI), caust))
    let isHair = isHairHit(h, mat)
    if isHair:
      if not moreBounces: break
      let nextDir = sampleHairBsdf(h.tangent, view, mat, rand(seed), rand(seed), rand(seed))
      let pdf = pdfHairBsdf(h.tangent, view, nextDir, mat)
      if pdf <= 1e-9: break
      let bsdf = evalHairBsdf(h.tangent, view, nextDir, mat)
      var stepWeight = bsdf * float32(1.0 / pdf)
      let peakW = max(stepWeight[0], max(stepWeight[1], stepWeight[2]))
      if peakW > 4'f32: stepWeight = stepWeight * (4'f32 / peakW)
      throughput = had(throughput, stepWeight)
      if max(throughput[0], max(throughput[1], throughput[2])) < 1e-6'f32: break
      prevPdf = pdf
      pathRough = max(pathRough, mat.roughness)
      dir = nextDir
      let origin = h.pos + nextDir * (rayStart * 12'f32)
      var near = rayStart
      let limit = if w.sky.maxLayers == 0: 12 else: w.sky.maxLayers
      var found = false
      for layer in 0..<limit:
        h = w.world.trace(origin, dir, near, 1e30'f32)
        if h.piece < 0: return result+w.escaped(origin,dir,throughput)
        surface = w.response(h, dir, sat(-dot(h.normal, dir)), skipRelief = pathRough > 0.25)
        if surface.opacity == 1 or rand(seed) < surface.opacity:
          found = true
          break
        near = h.dist+max(rayStart, h.dist*1e-6'f32)
      if not found: break
      inc depth
      continue

    if not moreBounces and mat.sss <= 0.0: break

    # Sample next bounce direction from multi-lobe BSDF (clearcoat + GGX + SSS + diffuse).
    let axis = if abs(n[0]) < 0.9'f32: vec3(1, 0, 0) else: vec3(0, 1, 0)
    let tangent = unit(cross(n, axis))
    let bitangent = cross(n, tangent)
    let lw = lobeWeights(n, view, mat)
    let choice = float64(rand(seed))

    if lw.pSss > 0.0 and choice < lw.pSss:
      # Random-walk subsurface scattering through dermal tissue / translucent media.
      let ndv = max(float64(dot(n, view)), 1e-5)
      let fCoat = mat.coat * fresnelScalar(0.04, ndv)
      let fBase = fresnelScalar(mat.dielectricF0, ndv)
      let entryScale = float32(mat.sss * (1.0 - mat.metal) * (1.0 - fCoat) * (1.0 - fBase) / lw.pSss)
      let profile = surface.scatterProfile(choice / lw.pSss)
      let walk = w.randomWalkSss(h, mat.albedo, profile.radius, seed)
      if not walk.exited: break
      throughput = had(throughput, had(walk.weight, profile.gain)) * entryScale
      let peakT = max(throughput[0], max(throughput[1], throughput[2]))
      if peakT < 1e-6'f32: break
      if peakT > 8'f32: throughput = throughput * (8'f32 / peakT)
      let eh = walk.exitHit
      let en = eh.normal
      if solar:
        result = result + had(throughput,w.directSun(eh,en,en,mat,seed,true))
      if totalLight > 0:
        var sssDirect = had(throughput, w.directSample(eh, en, en, mat, moreBounces, true, seed))
        let sPeak = max(sssDirect[0], max(sssDirect[1], sssDirect[2]))
        if sPeak > 12'f32: sssDirect = sssDirect * (12'f32 / sPeak)
        result = result + sssDirect
      if w.sky.air.lit:
        result = result + had(throughput, w.localLight(eh, en, en, mat, true))
      if not moreBounces: break
      # Cosine hemisphere bounce outward from the SSS exit point to pick up indirect GI.
      let eAxis = if abs(en[0]) < 0.9'f32: vec3(1, 0, 0) else: vec3(0, 1, 0)
      let eT = unit(cross(en, eAxis))
      let eB = cross(en, eT)
      let eu1 = rand(seed); let eu2 = rand(seed)
      let exitDir = en * sqrt(1'f32 - eu2) + (eT * cos(Turn * eu1) + eB * sin(Turn * eu1)) * sqrt(eu2)
      let eNdl = dot(en, exitDir)
      if eNdl <= 1e-6'f32 or dot(eh.geomNormal, exitDir) <= 1e-6'f32: break
      prevPdf = float64(eNdl) / PI
      pathRough = 1.0
      dir = exitDir
      let origin = eh.pos + eh.geomNormal * rayStart
      var near = rayStart
      let limit = if w.sky.maxLayers == 0: 12 else: w.sky.maxLayers
      var found = false
      for layer in 0..<limit:
        h = w.world.trace(origin, dir, near, 1e30'f32)
        if h.piece < 0: return result+w.escaped(origin,dir,throughput)
        surface = w.response(h, dir, sat(-dot(h.normal, dir)), skipRelief = true)
        if surface.opacity == 1 or rand(seed) < surface.opacity:
          found = true
          break
        near = h.dist + max(rayStart, h.dist * 1e-6'f32)
      if not found: break
      inc depth
      continue

    if not moreBounces: break
    let u1 = rand(seed)
    let u2 = rand(seed)
    var nextDir: Vec3
    var sampledRough = mat.roughness
    let remChoice = choice - lw.pSss
    if remChoice < lw.pCoat:
      sampledRough = mat.coatRoughness
      nextDir = sampleGgxVndf(n, tangent, bitangent, view, mat.coatRoughness * mat.coatRoughness, u1, u2)
    elif remChoice < lw.pCoat + lw.pSpec:
      sampledRough = mat.roughness
      nextDir = sampleGgxVndf(n, tangent, bitangent, view, mat.roughness * mat.roughness, u1, u2)
    else:
      sampledRough = 1.0
      let angle = Turn * u1
      nextDir = n * sqrt(1'f32 - u2) + (tangent * cos(angle) + bitangent * sin(angle)) * sqrt(u2)
    pathRough = max(pathRough, sampledRough)

    let ndl = dot(n, nextDir)
    if ndl <= 1e-6'f32 or dot(h.geomNormal, nextDir) <= 1e-6'f32: break
    let ep = evalAndPdfBsdf(n, view, nextDir, mat, lw)
    if ep.pdf <= 1e-9: break
    let stepWeight = ep.bsdf * float32(float64(ndl) / ep.pdf)
    throughput = had(throughput, stepWeight)
    if max(throughput[0], max(throughput[1], throughput[2])) < 1e-6'f32: break
    prevPdf = ep.pdf
    dir = nextDir

    let origin = h.pos
    var near = rayStart
    let limit = if w.sky.maxLayers == 0: 12 else: w.sky.maxLayers
    var found = false
    for layer in 0..<limit:
      h = w.world.trace(origin, dir, near, 1e30'f32)
      if h.piece < 0: return result+w.escaped(origin,dir,throughput)
      surface = w.response(h, dir, sat(-dot(h.normal, dir)), skipRelief = pathRough > 0.25)
      if surface.opacity == 1 or rand(seed) < surface.opacity:
        found = true
        break
      near = h.dist+max(rayStart, h.dist*1e-6'f32)
    if not found: break
    if w.sky.openAir.hazy and pathRough <= mirrorLike:
      # Far hills are as pale in a wet floor or a window as they are in the open.
      let v = w.sky.openAir.veil(w.sky.environment, Point[World](origin), dir, h.dist, 0, w.scene.tick)
      result = result + had(throughput, v.air)
      throughput = had(throughput, v.clear)
    inc depth
