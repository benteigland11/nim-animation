## Included by studio.nim.
## Unbiased 4-lane Hero-Wavelength Spectral Path Transport (Wilkie et al. 2014):
## - Stratified 4-wavelength packets [lambda0..lambda3] over [380, 780] nm
## - Physical Planckian blackbody & gas-discharge illuminant spectra
## - Cauchy dispersion with hero-wavelength path splitting (cornea, crown/flint glass)
## - Exact Airy thin-film interference (tear film, damp stone, oxidized brass)
## - Biophysical skin chromophore optics (melanin + oxy/deoxy-hemoglobin spectral SSS)
## - CIE 1931 2-deg observer -> linear Rec.709 / sRGB projection.

func evalEmitterSpectrum(rgb: Vec3, kelvin: float32, discharge: bool,
                         waves: HeroWavelengths[4]): HeroSpectrum[4] {.inline, raises: [].} =
  let lum = float32(emitterLuminance(rgb))
  if lum <= 1e-8'f32: return
  if kelvin > 0'f32:
    if discharge:
      for k in 0..3:
        result[k] = lum * dischargeRadiance(waves[k], kelvin(kelvin))
    else:
      let bb = blackbodyHero(waves, kelvin(kelvin))
      for k in 0..3:
        result[k] = lum * bb[k]
  else:
    for k in 0..3:
      result[k] = rgbToRadiance(rgb, waves[k])

func evalSurfaceSpectrum(s: SurfaceResponse, waves: HeroWavelengths[4]): HeroSpectrum[4] {.inline, raises: [].} =
  if s.melanin > 0'f32 or s.hemoglobin > 0'f32:
    # Preserve authored facial chromophore zones (lips, flush, freckles) while letting
    # biophysical melanin/hemoglobin absorption shape spectral curves gently.
    var bioAvg = 0'f32
    var bioVals: HeroSpectrum[4]
    for k in 0..3:
      bioVals[k] = skinOpticalCoeffs(s.melanin, s.hemoglobin, s.oxygenSat, waves[k]).reflectance
      bioAvg += bioVals[k] * 0.25'f32
    let invBio = 1.0'f32 / max(bioAvg, 0.05'f32)
    for k in 0..3:
      let baseR = rgbToReflectance(s.dye, waves[k])
      let spectralShape = clamp(bioVals[k] * invBio, 0.78'f32, 1.22'f32)
      result[k] = clamp(baseR * (0.88'f32 + 0.12'f32 * spectralShape), 0.002'f32, 0.96'f32)
  else:
    for k in 0..3:
      result[k] = rgbToReflectance(s.dye, waves[k])

func evalBsdfSpectral(n, v, l: Vec3, mat: BsdfParams, s: SurfaceResponse,
                      refl: HeroSpectrum[4], waves: HeroWavelengths[4],
                      includeSssDiffuse = false): HeroSpectrum[4] {.raises: [].} =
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

  var coatDVis = 0.0
  if mat.coat > 0.0:
    let ac = mat.coatRoughness * mat.coatRoughness
    coatDVis = mat.coat * ggxD(ndh, ac) * ggxVis(ndv, ndl, ac)

  var sheenVal = 0.0
  var sheenAtten = 1.0
  if mat.sheen > 0.0:
    let sin2h = max(1.0 - ndh * ndh, 0.001)
    let dSheen = 4.0 * sin2h / (2.0 * PI)
    let vSheen = 1.0 / max(4.0 * (ndl + ndv - ndl * ndv), 0.15)
    sheenVal = 0.30 * mat.sheen * dSheen * vSheen
    let omnv = clamp(1.0 - ndv, 0.0, 1.0)
    sheenAtten = 1.0 - 0.25 * mat.sheen * (omnv * omnv * omnv)

  let hasFilm = s.filmThicknessNm > 1.0'f32
  for k in 0..3:
    let alb = clamp(float64(refl[k]), 0.0, 1.0)
    let fBase =
      if hasFilm and mat.metal < 0.5:
        float64(thinFilmFresnel(float32(vdh), s.filmThicknessNm, s.filmIor, s.ior, waves[k]))
      else:
        let f0 = mat.dielectricF0 * (1.0 - mat.metal) + alb * mat.metal
        f0 + (1.0 - f0) * fresFactor
    var coatSpec = 0.0
    var coatTrans = 1.0
    if mat.coat > 0.0:
      let fc =
        if hasFilm:
          float64(thinFilmFresnel(float32(vdh), s.filmThicknessNm, s.filmIor, 1.5'f32, waves[k]))
        else:
          0.04 + 0.96 * fresFactor
      coatSpec = coatDVis * fc
      coatTrans = underCoat(mat.coat, ndv, ndl, fc)
    let kD = (1.0 - fBase) * (1.0 - mat.metal) * diffKeep * sheenAtten
    let sheenTint = 0.72 + 0.28 * alb
    let baseVal = kD * alb / PI + dBase * visBase * fBase + sheenVal * sheenTint * (1.0 - mat.metal)
    result[k] = float32(max(0.0, baseVal * coatTrans + coatSpec))

func evalHairBsdfSpectral(tangent, wo, wi: Vec3, mat: BsdfParams,
                          refl: HeroSpectrum[4]): HeroSpectrum[4] {.raises: [].} =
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
  let invCos = 1.0 / cosThetaD
  let kajiyaDiff = (0.18 + 0.24 * cosTi) * oneMinusF / PI
  for k in 0..3:
    let alb = clamp(float64(refl[k]), 0.005, 0.98)
    let tFib = pow(alb, 0.72)
    result[k] = float32(max(0.0, (rSpec + ttGeom * tFib + trtGeom * tFib * tFib) * invCos + kajiyaDiff * alb))

type
  WalkResultSpectral = object
    exited: bool
    exitHit: Hit
    weight: HeroSpectrum[4]

proc randomWalkSssSpectral(w: ptr Work, entry: Hit, s: SurfaceResponse,
                           refl: HeroSpectrum[4], waves: HeroWavelengths[4],
                           seed: var uint32): WalkResultSpectral =
  ## 4-lane Hero-Wavelength MIS random-walk subsurface scattering.
  ## Uses biophysical dermal/epidermal optical coefficients when chromophores are active.
  var sigmaT, sigmaS: array[4, float64]
  let useBio = s.melanin > 0'f32 or s.hemoglobin > 0'f32
  for k in 0..3:
    let a = clamp(float64(refl[k]), 0.001, 0.999)
    let alpha = clamp(1.0 - exp(a * (-5.09406 + a * (2.61188 - a * 4.31805))), 0.0, 0.999)
    let d =
      if useBio:
        let baseMfp = max(1e-5, float64(rgbToRadiance(s.sssRadius, waves[k])))
        let bioRef = max(1e-5, float64(skinOpticalCoeffs(s.melanin, s.hemoglobin, s.oxygenSat, nm(580.0'f32)).mfpM))
        let bioCur = max(1e-5, float64(skinOpticalCoeffs(s.melanin, s.hemoglobin, s.oxygenSat, waves[k]).mfpM))
        max(1e-5, baseMfp * clamp(bioCur / bioRef, 0.5, 1.8))
      else:
        max(1e-5, float64(rgbToRadiance(s.sssRadius, waves[k])))
    sigmaT[k] = 1.0 / d
    sigmaS[k] = alpha * sigmaT[k]

  let inNormal = entry.geomNormal * -1'f32
  let axis = if abs(inNormal[0]) < 0.9'f32: vec3(1, 0, 0) else: vec3(0, 1, 0)
  let t = unit(cross(inNormal, axis))
  let b = cross(inNormal, t)
  let u1 = rand(seed)
  let u2 = rand(seed)
  var walkDir = inNormal * sqrt(1'f32 - u2) + (t * cos(Turn * u1) + b * sin(Turn * u1)) * sqrt(u2)
  var pos = entry.pos + inNormal * (rayStart * 4'f32)
  var wt = [1.0, 1.0, 1.0, 1.0]

  for step in 0..<64:
    let wSum = wt[0] + wt[1] + wt[2] + wt[3]
    if wSum <= 1e-12: return
    var probs: array[4, float64]
    for k in 0..3: probs[k] = wt[k] / wSum
    let uCh = float64(rand(seed))
    var ch = 3
    var acc = 0.0
    for k in 0..2:
      acc += probs[k]
      if uCh < acc:
        ch = k
        break
    let dist = float32(-ln(max(1e-7'f64, float64(rand(seed)))) / sigmaT[ch])
    let hit = w.world.trace(pos, walkDir, rayStart, dist)
    if hit.piece == entry.piece:
      let d = float64(hit.dist)
      var e: array[4, float64]
      var pdfExit = 0.0
      for k in 0..3:
        e[k] = exp(-sigmaT[k] * d)
        pdfExit += probs[k] * e[k]
      if pdfExit <= 1e-12: return
      var outW: HeroSpectrum[4]
      for k in 0..3:
        wt[k] *= e[k] / pdfExit
        outW[k] = float32(wt[k])
      var exitHit = hit
      exitHit.normal = hit.normal * -1'f32
      exitHit.geomNormal = hit.geomNormal * -1'f32
      exitHit.frontFace = true
      return WalkResultSpectral(exited: true, exitHit: exitHit, weight: outW)
    if hit.piece >= 0: return

    pos = pos + walkDir * dist
    let d = float64(dist)
    var e: array[4, float64]
    var pdfScatter = 0.0
    for k in 0..3:
      e[k] = exp(-sigmaT[k] * d)
      pdfScatter += probs[k] * sigmaT[k] * e[k]
    if pdfScatter <= 1e-12: return
    var maxW = 0.0
    for k in 0..3:
      wt[k] *= sigmaS[k] * e[k] / pdfScatter
      if wt[k] > maxW: maxW = wt[k]
    walkDir = sampleHenyeyGreenstein(walkDir, 0'f32, rand(seed), rand(seed))
    if step >= 6:
      let survive = min(0.95, maxW)
      if survive < 1e-4 or float64(rand(seed)) > survive: return
      for k in 0..3: wt[k] /= survive

proc sampleOneEmitterSpectral(w: ptr Work, light: EmitterTriangle, pSelect: float64,
                              h: Hit, n, view: Vec3, mat: BsdfParams, s: SurfaceResponse,
                              refl: HeroSpectrum[4], waves: HeroWavelengths[4],
                              useMis, exitLambertOnly: bool, seed: var uint32): HeroSpectrum[4] =
  let r = sqrt(rand(seed))
  let sRnd = rand(seed)
  let delta = (light.p - h.pos) + light.edgeU * (r * (1 - sRnd)) + light.edgeV * (r * sRnd)
  let d2 = dot(delta, delta)
  if d2 <= rayStart * rayStart: return
  let dist = sqrt(d2)
  let dir = delta * (1'f32 / dist)
  let isHair = not exitLambertOnly and isHairHit(h, mat)
  let ndl = dot(n, dir)
  if not isHair and (ndl <= 0 or dot(h.geomNormal, dir) <= 0): return
  if light.shut and dot(light.normal, dir) >= 0: return
  let cosine = abs(dot(light.normal, dir))
  if cosine <= 0: return
  let tolerance = max(rayStart, dist * 0.00001'f32)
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
          let resp = w.response(hit, dir, sat(-dot(hit.normal, dir)), skipRelief = true)
          if resp.refract > 0'f32 and resp.opacity >= 1'f32:
            let r0 = (resp.ior - 1'f32) / (resp.ior + 1'f32)
            weight *= resp.refract * (1'f32 - r0 * r0)
            if weight < 1e-4'f32: return
          elif resp.opacity >= 1'f32:
            return
          else:
            weight *= 1'f32 - resp.opacity
            if weight <= 1e-5'f32: return
          tNear = hit.dist + max(rayStart, hit.dist * 1e-6'f32)
          if tNear >= segFar: break
    let pLight = pSelect * light.invArea * float64(d2) / float64(cosine)
    var bsdf: HeroSpectrum[4]
    if exitLambertOnly:
      let invPi = float32(1.0 / PI)
      bsdf = [invPi, invPi, invPi, invPi]
    elif isHair:
      bsdf = evalHairBsdfSpectral(h.tangent, view, dir, mat, refl)
    else:
      bsdf = evalBsdfSpectral(n, view, dir, mat, s, refl, waves)
    let pBsdf =
      if exitLambertOnly: float64(ndl) / PI
      elif isHair: pdfHairBsdf(h.tangent, view, dir, mat)
      else: pdfBsdf(n, view, dir, mat)
    let misW = if useMis and not lightMat.unseen: misPower2(pLight, pBsdf) else: 1.0
    let cosFactor = if isHair: 1'f32 else: ndl
    let scale = float32(misW / pLight) * weight * cosFactor
    let em = evalEmitterSpectrum(lightMat.glow, lightMat.emitterKelvin, lightMat.emitterDischarge, waves)
    for k in 0..3:
      result[k] = bsdf[k] * em[k] * scale
    return
  let limit = if w.sky.maxLayers == 0: 12 else: w.sky.maxLayers
  for layer in 0..<limit:
    let sh = w.world.traceShadow(rayOrigin, dir, near, traceDist + tolerance)
    if sh.piece < 0: return
    if sh.piece == light.piece and abs(sh.dist - traceDist) <= tolerance:
      var emColor: Vec3
      var emOpacity: float32
      var emKelvin: float32
      var emDischarge: bool
      if constEmitter:
        emColor = lightMat.glow
        emOpacity = 1'f32 - lightMat.transmission
        emKelvin = lightMat.emitterKelvin
        emDischarge = lightMat.emitterDischarge
      else:
        let hit = w.world.trace(rayOrigin, dir, near, traceDist + tolerance)
        if hit.piece != light.piece: return
        let resp = w.response(hit, dir, sat(-dot(hit.normal, dir)), skipRelief = true)
        emColor = resp.emission
        emOpacity = resp.opacity
        emKelvin = resp.emitterKelvin
        emDischarge = resp.emitterDischarge
      let pLight = pSelect * light.invArea * float64(d2) / float64(cosine)
      var bsdf: HeroSpectrum[4]
      if exitLambertOnly:
        let invPi = float32(1.0 / PI)
        bsdf = [invPi, invPi, invPi, invPi]
      elif isHair:
        bsdf = evalHairBsdfSpectral(h.tangent, view, dir, mat, refl)
      else:
        bsdf = evalBsdfSpectral(n, view, dir, mat, s, refl, waves)
      let pBsdf =
        if exitLambertOnly: float64(ndl) / PI
        elif isHair: pdfHairBsdf(h.tangent, view, dir, mat)
        else: pdfBsdf(n, view, dir, mat)
      let misW = if useMis: misPower2(pLight, pBsdf) else: 1.0
      let cosFactor = if isHair: 1'f32 else: ndl
      let scale = float32(misW / pLight) * weight * emOpacity * cosFactor
      let em = evalEmitterSpectrum(emColor, emKelvin, emDischarge, waves)
      for k in 0..3:
        result[k] = bsdf[k] * em[k] * scale
      return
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
      let hit = w.world.trace(rayOrigin, dir, near, traceDist + tolerance)
      if hit.piece < 0: return
      let resp = w.response(hit, dir, sat(-dot(hit.normal, dir)), skipRelief = true)
      if resp.refract > 0'f32 and resp.opacity >= 1'f32:
        let r0 = (resp.ior - 1'f32) / (resp.ior + 1'f32)
        let trans = resp.refract * (1'f32 - r0 * r0)
        weight *= trans
        if weight < 1e-4'f32: return
        near = hit.dist + max(rayStart, hit.dist * 1e-6'f32)
        if near >= traceDist + tolerance: return
        continue
      if resp.opacity >= 1: return
      weight *= 1 - resp.opacity
      near = hit.dist + max(rayStart, hit.dist * 1e-6'f32)
      if near >= traceDist + tolerance: return

proc directSampleSpectral(w: ptr Work, h: Hit, n, view: Vec3, mat: BsdfParams,
                          s: SurfaceResponse, refl: HeroSpectrum[4],
                          waves: HeroWavelengths[4], useMis, exitLambertOnly: bool,
                          seed: var uint32): HeroSpectrum[4] =
  let isHair = not exitLambertOnly and isHairHit(h, mat)
  if w.sources[].len <= allLightsThreshold:
    for i in 0..<w.sources[].len:
      let light = w.sources[][i]
      if not isHair:
        let d0 = light.p - h.pos
        if dot(h.geomNormal, d0) <= 0'f32 and
           dot(h.geomNormal, d0 + light.edgeU) <= 0'f32 and
           dot(h.geomNormal, d0 + light.edgeV) <= 0'f32:
          continue
      let c = w.sampleOneEmitterSpectral(light, 1.0, h, n, view, mat, s, refl, waves, useMis, exitLambertOnly, seed)
      for k in 0..3: result[k] += c[k]
    return
  let total = w.sources[][^1].endWeight
  let key = float64(rand(seed)) * total
  var lo = 0
  var hi = w.sources[].high
  while lo < hi:
    let mid = (lo + hi) div 2
    if key < w.sources[][mid].endWeight: hi = mid
    else: lo = mid + 1
  let light = w.sources[][lo]
  let prevW = if lo == 0: 0.0 else: w.sources[][lo - 1].endWeight
  let pSelect = (light.endWeight - prevW) / total
  w.sampleOneEmitterSpectral(light, pSelect, h, n, view, mat, s, refl, waves, useMis, exitLambertOnly, seed)

proc directSunSpectral(w: ptr Work, h: Hit, n, view: Vec3, mat: BsdfParams,
                       s: SurfaceResponse, refl: HeroSpectrum[4],
                       waves: HeroWavelengths[4], seed: var uint32,
                       diffuseExit = false): HeroSpectrum[4] =
  let sun = w.sky.sun
  let x = rand(seed) * sun.oneMinusCos
  let phi = Turn * rand(seed)
  let ray = sun.axis * (1 - x) + (sun.tangent * cos(phi) + sun.bitangent * sin(phi)) * sqrt(x * (2 - x))
  let cosine = sunWeight(n,h.geomNormal,ray,if diffuseExit: 0'f32 else: mat.sunScatter)
  if cosine == 0: return
  let visibility = w.lightVisibility(h, ray, 1e30'f32)
  if visibility <= 0'f32: return
  var f: HeroSpectrum[4]
  if cosine < 0:
    for k in 0..3: f[k] = refl[k]*float32(1/PI)
  elif diffuseExit:
    let invPi = float32(1.0 / PI)
    f = [invPi, invPi, invPi, invPi]
  else:
    f = evalBsdfSpectral(n, view, ray, mat, s, refl, waves)
  let sunSpec = evalEmitterSpectrum(sun.energy, w.sky.sunKelvin, false, waves)
  let sc = abs(cosine) * visibility
  for k in 0..3: result[k] = f[k] * sunSpec[k] * sc

proc escapedSpectral(w: ptr Work, origin, dir: Vec3, throughput: HeroSpectrum[4],
                     waves: HeroWavelengths[4], throughGlass = false): HeroSpectrum[4] =
  var envSpec: HeroSpectrum[4]
  if w.sky.bounceSky:
    let rgb = w.sky.skyAt(Point[World](origin), Direction[World](dir), w.scene.tick)
    if not isFinite(rgb) or min(rgb[0], min(rgb[1], rgb[2])) < 0:
      raise newException(ValueError, "Invalid environment radiance")
    for k in 0..3: envSpec[k] = rgbToRadiance(rgb, waves[k])
  if throughGlass:
    let dRgb = w.sky.sun.disc(dir)
    if dRgb != default(Vec3):
      let sunSpec = evalEmitterSpectrum(dRgb, w.sky.sunKelvin, false, waves)
      for k in 0..3: envSpec[k] += sunSpec[k]
  for k in 0..3: result[k] = throughput[k] * envSpec[k]

proc transportSpectral(w: ptr Work, primary: Hit, direction: Vec3,
                       seed: var uint32, first: SurfaceResponse): Vec3 =
  ## Hero-wavelength 4-lane spectral path transport returning linear Rec.709 / sRGB.
  var h = primary
  var dir = direction
  var surface = first
  if surface.opacity == 0: return
  let waves = sampleHeroWavelengths(4, rand(seed))
  var specOut = evalEmitterSpectrum(surface.emission, surface.emitterKelvin, surface.emitterDischarge, waves)
  let solar = w.sky.sun.solidAngle > 0
  if w.sources[].len == 0 and not w.sky.air.lit and not solar and not w.sky.bounceSky:
    return heroToLinearSrgb(waves, specOut)

  let totalLight = if w.sources[].len > 0: w.sources[][^1].endWeight else: 0.0
  var throughput: HeroSpectrum[4] = [1'f32, 1'f32, 1'f32, 1'f32]
  var prevPdf = 0.0
  var pathRough = 0.0
  var maxDepth = w.sky.diffuseBounces
  var bonusBudget = 4
  var depth = 0
  var heroOnly = false

  while depth <= maxDepth:
    if depth > 0:
      if surface.emission != default(Vec3):
        let baseDensity = emitterLuminance(w.scene.pieces[h.piece].finish.glow)
        var wBsdf = 1.0
        if baseDensity > 0.0 and totalLight > 0:
          let cosLight = abs(float64(dot(h.geomNormal, dir)))
          if cosLight > 1e-7:
            var pArea = baseDensity / totalLight
            if w.sources[].len <= allLightsThreshold:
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
        let em = evalEmitterSpectrum(surface.emission, surface.emitterKelvin, surface.emitterDischarge, waves)
        var peak = 0'f32
        var contrib: HeroSpectrum[4]
        for k in 0..3:
          contrib[k] = throughput[k] * em[k] * float32(wBsdf)
          if contrib[k] > peak: peak = contrib[k]
        if depth >= 2 and peak > 14'f32:
          let sc = 14'f32 / peak
          for k in 0..3: contrib[k] *= sc
        for k in 0..3: specOut[k] += contrib[k]

    var mat = makeBsdf(surface)
    let refl = evalSurfaceSpectrum(surface, waves)
    let n = surface.normal.rawVec3
    let view = dir * -1'f32

    # Dispersive / non-dispersive dielectric refraction (Cauchy dispersion splits hero wavelength!)
    if mat.refract > 0.0 and float64(rand(seed)) < mat.refract:
      let dispersive = surface.abbe > 1.0'f32
      let heroIor =
        if dispersive: float64(cauchyIor(surface.ior, surface.abbe, waves[0]))
        else: mat.ior
      let etaI = if h.frontFace: 1.0 else: heroIor
      let etaT = if h.frontFace: heroIor else: 1.0
      let axis = if abs(n[0]) < 0.9'f32: vec3(1, 0, 0) else: vec3(0, 1, 0)
      let tangent = unit(cross(n, axis))
      let bitangent = cross(n, tangent)
      var hw = n
      if mat.roughness > 0.06:
        let rDir = sampleGgxVndf(n, tangent, bitangent, view, mat.roughness * mat.roughness, rand(seed), rand(seed))
        let hSum = view + rDir
        if length(hSum) > 1e-5'f32: hw = unit(hSum)
      let cosI = clamp(float64(dot(view, hw)), 0.0, 1.0)
      let fDiel =
        if surface.filmThicknessNm > 1.0'f32:
          float64(thinFilmFresnel(float32(cosI), surface.filmThicknessNm, surface.filmIor, float32(heroIor), waves[0]))
        else:
          fresnelDielectric(cosI, etaI, etaT)
      var nextDir: Vec3
      var offsetSign = 1'f32
      if float64(rand(seed)) < fDiel:
        nextDir = unit(hw * float32(2.0 * cosI) - view)
        offsetSign = 1'f32
      else:
        let eta = etaI / etaT
        let kTerm = 1.0 - eta * eta * (1.0 - cosI * cosI)
        if kTerm <= 0.0:
          nextDir = unit(hw * float32(2.0 * cosI) - view)
          offsetSign = 1'f32
        else:
          nextDir = unit(dir * float32(eta) + hw * float32(eta * cosI - sqrt(kTerm)))
          offsetSign = -1'f32
          if dispersive and not heroOnly:
            # Unbiased Wilkie (2014) hero-wavelength termination on dispersive refraction!
            throughput = [throughput[0] * 4.0'f32, 0'f32, 0'f32, 0'f32]
            heroOnly = true
          if not h.frontFace:
            for k in 0..3: throughput[k] *= refl[k]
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
        if h.piece < 0:
          let esc = w.escapedSpectral(origin, dir, throughput, waves, true)
          for k in 0..3: specOut[k] += esc[k]
          return heroToLinearSrgb(waves, specOut)
        surface = w.response(h, dir, sat(-dot(h.normal, dir)), skipRelief = pathRough > 0.25)
        if surface.opacity == 1 or rand(seed) < surface.opacity:
          found = true
          break
        near = h.dist + max(rayStart, h.dist * 1e-6'f32)
      if not found: break
      if w.sky.openAir.hazy and pathRough <= mirrorLike:
        let v = w.sky.openAir.veil(w.sky.environment, Point[World](origin), dir, h.dist, 0, w.scene.tick)
        for k in 0..3:
          specOut[k] += throughput[k] * rgbToRadiance(v.air, waves[k])
          throughput[k] *= rgbToReflectance(v.clear, waves[k])
      inc depth
      continue

    if depth > 0 and pathRough > 0.25:
      mat.roughness = max(mat.roughness, pathRough * 0.65)
      mat.coatRoughness = max(mat.coatRoughness, pathRough * 0.45)

    let moreBounces = depth < maxDepth
    if solar:
      let sDir = w.directSunSpectral(h, n, view, mat, surface, refl, waves, seed)
      for k in 0..3: specOut[k] += throughput[k] * sDir[k]
    if totalLight > 0:
      let dSpec = w.directSampleSpectral(h, n, view, mat, surface, refl, waves, moreBounces, false, seed)
      var peak = 0'f32
      var contrib: HeroSpectrum[4]
      for k in 0..3:
        contrib[k] = throughput[k] * dSpec[k]
        if contrib[k] > peak: peak = contrib[k]
      if depth > 0 and peak > 14'f32:
        let sc = 14'f32 / peak
        for k in 0..3: contrib[k] *= sc
      for k in 0..3: specOut[k] += contrib[k]
    if w.sky.air.lit:
      for light in w.sky.air.illumination(w.world, h):
        let cosine = dot(n, light.direction)
        if cosine > 0:
          let bsdf = evalBsdfSpectral(n, view, light.direction, mat, surface, refl, waves)
          for k in 0..3:
            specOut[k] += throughput[k] * bsdf[k] * rgbToRadiance(light.radiance, waves[k]) * cosine
    if w.sky.causticCasters.len > 0 and mat.metal < 0.5 and mat.refract <= 0.0:
      # Spectral autodiff SMS caustics: solves refractive manifold per hero wavelength (dispersive rainbow caustics!)
      if w.sources[].len > 0:
        for ei in 0..<min(w.sources[].len, allLightsThreshold):
          let lt = w.sources[][ei]
          let cPos = lt.p + (lt.edgeU + lt.edgeV) * (1.0'f32 / 3.0'f32)
          let area = float32(1.0 / max(lt.invArea, 1e-9))
          let fin = w.scene.pieces[lt.piece].finish
          let emSpec = evalEmitterSpectrum(fin.glow, fin.emitterKelvin, fin.emitterDischarge, waves)
          for k in 0..3:
            let pSpec = emSpec[k] * area
            let caust = evalManifoldCaustics(w.sky.causticCasters, w.world, h.pos, n, cPos,
                                             vec3(pSpec, pSpec, pSpec), waves[k].toFloat32)
            specOut[k] += throughput[k] * refl[k] * float32(1.0 / PI) * caust[0]

    let isHair = isHairHit(h, mat)
    if isHair:
      if not moreBounces: break
      let nextDir = sampleHairBsdf(h.tangent, view, mat, rand(seed), rand(seed), rand(seed))
      let pdf = pdfHairBsdf(h.tangent, view, nextDir, mat)
      if pdf <= 1e-9: break
      let bsdf = evalHairBsdfSpectral(h.tangent, view, nextDir, mat, refl)
      var peakW = 0'f32
      var stepW: HeroSpectrum[4]
      for k in 0..3:
        stepW[k] = bsdf[k] * float32(1.0 / pdf)
        if stepW[k] > peakW: peakW = stepW[k]
      if peakW > 4'f32:
        let sc = 4'f32 / peakW
        for k in 0..3: stepW[k] *= sc
      var maxT = 0'f32
      for k in 0..3:
        throughput[k] *= stepW[k]
        if throughput[k] > maxT: maxT = throughput[k]
      if maxT < 1e-6'f32: break
      prevPdf = pdf
      pathRough = max(pathRough, mat.roughness)
      dir = nextDir
      let origin = h.pos + nextDir * (rayStart * 12'f32)
      var near = rayStart
      let limit = if w.sky.maxLayers == 0: 12 else: w.sky.maxLayers
      var found = false
      for layer in 0..<limit:
        h = w.world.trace(origin, dir, near, 1e30'f32)
        if h.piece < 0:
          let esc = w.escapedSpectral(origin, dir, throughput, waves)
          for k in 0..3: specOut[k] += esc[k]
          return heroToLinearSrgb(waves, specOut)
        surface = w.response(h, dir, sat(-dot(h.normal, dir)), skipRelief = pathRough > 0.25)
        if surface.opacity == 1 or rand(seed) < surface.opacity:
          found = true
          break
        near = h.dist + max(rayStart, h.dist * 1e-6'f32)
      if not found: break
      inc depth
      continue

    if not moreBounces and mat.sss <= 0.0: break

    let axis = if abs(n[0]) < 0.9'f32: vec3(1, 0, 0) else: vec3(0, 1, 0)
    let tangent = unit(cross(n, axis))
    let bitangent = cross(n, tangent)
    let lw = lobeWeights(n, view, mat)
    let choice = float64(rand(seed))

    if lw.pSss > 0.0 and choice < lw.pSss:
      let ndv = max(float64(dot(n, view)), 1e-5)
      let fCoat = mat.coat * fresnelScalar(0.04, ndv)
      let fBase = fresnelScalar(mat.dielectricF0, ndv)
      let entryScale = float32(mat.sss * (1.0 - mat.metal) * (1.0 - fCoat) * (1.0 - fBase) / lw.pSss)
      let profile = surface.scatterProfile(choice / lw.pSss)
      var selected = surface
      selected.sssRadius = profile.radius
      let walk = w.randomWalkSssSpectral(h, selected, refl, waves, seed)
      # Normalize before projecting. The gain can exceed 1 and is a
      # dimensionless ratio, so it must not pick up the D65 illuminant.
      let peak = max(profile.gain[0],max(profile.gain[1],profile.gain[2]))
      if not walk.exited: break
      var peakT = 0'f32
      for k in 0..3:
        let gain = if profile.gain == white(1): 1'f32
                   else: peak * rgbToReflectance(profile.gain*(1/peak),waves[k])
        throughput[k] *= walk.weight[k] * entryScale * gain
        if throughput[k] > peakT: peakT = throughput[k]
      if peakT < 1e-6'f32: break
      if peakT > 8'f32:
        let sc = 8'f32 / peakT
        for k in 0..3: throughput[k] *= sc
      let eh = walk.exitHit
      let en = eh.normal
      if solar:
        let sExit = w.directSunSpectral(eh, en, en, mat, surface, refl, waves, seed, true)
        for k in 0..3: specOut[k] += throughput[k] * sExit[k]
      if totalLight > 0:
        let dExit = w.directSampleSpectral(eh, en, en, mat, surface, refl, waves, moreBounces, true, seed)
        var sPeak = 0'f32
        var contrib: HeroSpectrum[4]
        for k in 0..3:
          contrib[k] = throughput[k] * dExit[k]
          if contrib[k] > sPeak: sPeak = contrib[k]
        if sPeak > 14'f32:
          let sc = 14'f32 / sPeak
          for k in 0..3: contrib[k] *= sc
        for k in 0..3: specOut[k] += contrib[k]
      if not moreBounces: break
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
        if h.piece < 0:
          let esc = w.escapedSpectral(origin, dir, throughput, waves)
          for k in 0..3: specOut[k] += esc[k]
          return heroToLinearSrgb(waves, specOut)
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
    let pdf = pdfBsdf(n, view, nextDir, mat)
    if pdf <= 1e-9: break
    let bsdf = evalBsdfSpectral(n, view, nextDir, mat, surface, refl, waves)
    let scale = float32(float64(ndl) / pdf)
    var maxT = 0'f32
    for k in 0..3:
      throughput[k] *= bsdf[k] * scale
      if throughput[k] > maxT: maxT = throughput[k]
    if maxT < 1e-6'f32: break
    prevPdf = pdf
    dir = nextDir

    let origin = h.pos
    var near = rayStart
    let limit = if w.sky.maxLayers == 0: 12 else: w.sky.maxLayers
    var found = false
    for layer in 0..<limit:
      h = w.world.trace(origin, dir, near, 1e30'f32)
      if h.piece < 0:
        let esc = w.escapedSpectral(origin, dir, throughput, waves)
        for k in 0..3: specOut[k] += esc[k]
        return heroToLinearSrgb(waves, specOut)
      surface = w.response(h, dir, sat(-dot(h.normal, dir)), skipRelief = pathRough > 0.25)
      if surface.opacity == 1 or rand(seed) < surface.opacity:
        found = true
        break
      near = h.dist + max(rayStart, h.dist * 1e-6'f32)
    if not found: break
    if w.sky.openAir.hazy and pathRough <= mirrorLike:
      let v = w.sky.openAir.veil(w.sky.environment, Point[World](origin), dir, h.dist, 0, w.scene.tick)
      for k in 0..3:
        specOut[k] += throughput[k] * rgbToRadiance(v.air, waves[k])
        throughput[k] *= rgbToReflectance(v.clear, waves[k])
    inc depth

  heroToLinearSrgb(waves, specOut)
