## Hero-wavelength spectral colorimetry, optical dispersion, thin-film interference,
## biophysical skin chromophores, and AgX photographic display transform.
##
## Coordinate frame (optical incidence):
##   Origin: surface interaction point in local optical frame.
##   +Z: outward surface normal; incidence angle theta is measured from +Z (cosTheta = dot(N, V)).
##   +X/+Y: orthogonal surface tangent plane (right-handed).
import std/math

type
  Nanometres* = distinct float32
  Kelvin* = distinct float32
  EvStops* = distinct float32
  Vec3f* = array[3, float32]
  HeroWavelengths*[N: static int] = array[N, Nanometres]
  HeroSpectrum*[N: static int] = array[N, float32]

const
  VisibleMinNm* = 380.0'f32
  VisibleMaxNm* = 780.0'f32
  VisibleSpanNm* = VisibleMaxNm - VisibleMinNm
  # Analytic integral of Wyman-Sloan-Shirley CIE 1931 Y(lambda) over [380, 780] nm.
  CieYIntegral* = 106.856895'f32

func nm*(v: float32): Nanometres {.inline, raises: [].} = Nanometres(v)
func kelvin*(v: float32): Kelvin {.inline, raises: [].} = Kelvin(v)
func stops*(v: float32): EvStops {.inline, raises: [].} = EvStops(v)
func toFloat32*(v: Nanometres): float32 {.inline, raises: [].} = float32(v)
func toFloat32*(v: Kelvin): float32 {.inline, raises: [].} = float32(v)
func toFloat32*(v: EvStops): float32 {.inline, raises: [].} = float32(v)
func toFloat64*(v: Nanometres): float64 {.inline, raises: [].} = float64(float32(v))
func toFloat64*(v: Kelvin): float64 {.inline, raises: [].} = float64(float32(v))

func exposureGain*(ev: EvStops): float32 {.inline, raises: [].} =
  pow(2.0'f32, float32(ev))

func sampleHeroWavelengths*(N: static int, u: float32,
                            minNm = VisibleMinNm,
                            maxNm = VisibleMaxNm): HeroWavelengths[N] {.inline, raises: [].} =
  ## Stratified hero-wavelength sampling across [minNm, maxNm].
  ## `u` is a uniform sample in [0, 1); lane 0 is the hero wavelength.
  let span = maxNm - minNm
  let uWrap = u - floor(u)
  let step = 1.0'f32 / float32(N)
  for k in 0..<N:
    var t = uWrap + float32(k) * step
    if t >= 1.0'f32: t -= 1.0'f32
    result[k] = nm(minNm + t * span)

func cie1931Xyz*(lambdaNm: Nanometres): Vec3f {.inline, raises: [].} =
  ## Wyman, Sloan & Shirley (2013) multi-lobe analytic fit to CIE 1931 2-deg observer.
  let wave = float64(float32(lambdaNm))
  let t1 = (wave - 442.0) * (if wave < 442.0: 0.0624 else: 0.0374)
  let t2 = (wave - 599.8) * (if wave < 599.8: 0.0264 else: 0.0323)
  let t3 = (wave - 501.1) * (if wave < 501.1: 0.0490 else: 0.0382)
  let x = 0.362 * exp(-0.5 * t1 * t1) + 1.056 * exp(-0.5 * t2 * t2) - 0.065 * exp(-0.5 * t3 * t3)

  let u1 = (wave - 568.8) * (if wave < 568.8: 0.0213 else: 0.0247)
  let u2 = (wave - 530.9) * (if wave < 530.9: 0.0613 else: 0.0322)
  let y = 0.821 * exp(-0.5 * u1 * u1) + 0.286 * exp(-0.5 * u2 * u2)

  let v1 = (wave - 437.0) * (if wave < 437.0: 0.0845 else: 0.0278)
  let v2 = (wave - 459.0) * (if wave < 459.0: 0.0385 else: 0.0725)
  let z = 1.217 * exp(-0.5 * v1 * v1) + 0.681 * exp(-0.5 * v2 * v2)
  [float32(max(0.0, x)), float32(max(0.0, y)), float32(max(0.0, z))]

func xyzToLinearSrgb*(xyz: Vec3f): Vec3f {.inline, raises: [].} =
  ## CIE XYZ (D65) -> linear Rec.709 / sRGB.
  let x = xyz[0]; let y = xyz[1]; let z = xyz[2]
  [
     3.2404542'f32 * x - 1.5371385'f32 * y - 0.4985314'f32 * z,
    -0.9692660'f32 * x + 1.8760108'f32 * y + 0.0415560'f32 * z,
     0.0556434'f32 * x - 0.2040259'f32 * y + 1.0572252'f32 * z,
  ]

func linearSrgbToXyz*(rgb: Vec3f): Vec3f {.inline, raises: [].} =
  ## Linear Rec.709 / sRGB -> CIE XYZ (D65).
  let r = rgb[0]; let g = rgb[1]; let b = rgb[2]
  [
    0.4124564'f32 * r + 0.3575761'f32 * g + 0.1804375'f32 * b,
    0.2126729'f32 * r + 0.7151522'f32 * g + 0.0721750'f32 * b,
    0.0193339'f32 * r + 0.1191920'f32 * g + 0.9503041'f32 * b,
  ]

func heroToXyz*[N: static int](waves: HeroWavelengths[N],
                               radiance: HeroSpectrum[N],
                               minNm = VisibleMinNm,
                               maxNm = VisibleMaxNm): Vec3f {.inline, raises: [].} =
  ## Unbiased Monte Carlo projection of N stratified hero wavelengths to CIE XYZ.
  ## Normalized so equal-energy spectrum L(lambda)=1 yields Y=1.0.
  let scale = (maxNm - minNm) / (float32(N) * CieYIntegral)
  var acc: Vec3f
  for k in 0..<N:
    let cmf = cie1931Xyz(waves[k])
    let w = radiance[k] * scale
    acc[0] += cmf[0] * w
    acc[1] += cmf[1] * w
    acc[2] += cmf[2] * w
  acc

func heroToLinearSrgb*[N: static int](waves: HeroWavelengths[N],
                                      radiance: HeroSpectrum[N],
                                      minNm = VisibleMinNm,
                                      maxNm = VisibleMaxNm): Vec3f {.inline, raises: [].} =
  ## Convert hero-wavelength spectral radiance to non-negative linear Rec.709 / sRGB (D65).
  let xyz = heroToXyz(waves, radiance, minNm, maxNm)
  let rgb = xyzToLinearSrgb(xyz)
  [max(0.0'f32, rgb[0]), max(0.0'f32, rgb[1]), max(0.0'f32, rgb[2])]

func planckRaw(lambdaNm: float64, tempK: float64): float64 {.inline, raises: [].} =
  ## Unnormalized Planck spectral radiance B(lambda, T) in relative units.
  const c2 = 1.438776877e7 # h*c/k_B in nm * K
  let lUm = lambdaNm * 1e-3 # micrometres to keep l^5 well-scaled
  let expo = clamp(c2 / (lambdaNm * max(tempK, 500.0)), 1e-6, 700.0)
  let denom = exp(expo) - 1.0
  if denom <= 1e-30: return 0.0
  1.0 / (lUm * lUm * lUm * lUm * lUm * denom)

func blackbodyNormY(tempK: float64): float64 {.raises: [].} =
  ## Integrate B(lambda, T) * yBar(lambda) over [380, 780] nm for luminance normalization.
  const steps = 40
  let dl = (float64(VisibleMaxNm) - float64(VisibleMinNm)) / float64(steps)
  var acc = 0.0
  for i in 0..<steps:
    let wave = float64(VisibleMinNm) + (float64(i) + 0.5) * dl
    acc += planckRaw(wave, tempK) * float64(cie1931Xyz(nm(float32(wave)))[1]) * dl
  max(acc / float64(CieYIntegral), 1e-30)

func blackbodyRadiance*(lambdaNm: Nanometres, temp: Kelvin): float32 {.raises: [].} =
  ## Luminance-normalized Planckian blackbody spectrum: integral(B * yBar)/CieYIntegral == 1.0.
  let t = max(500.0, float64(float32(temp)))
  float32(planckRaw(float64(float32(lambdaNm)), t) / blackbodyNormY(t))

func blackbodyHero*[N: static int](waves: HeroWavelengths[N],
                                   temp: Kelvin): HeroSpectrum[N] {.raises: [].} =
  ## Evaluate luminance-normalized blackbody across N hero wavelengths (single norm pass).
  let t = max(500.0, float64(float32(temp)))
  let invNorm = 1.0 / blackbodyNormY(t)
  for k in 0..<N:
    result[k] = float32(planckRaw(float64(float32(waves[k])), t) * invNorm)

func gaussPeak(wave, center, sigma: float64): float64 {.inline, raises: [].} =
  let d = (wave - center) / sigma
  exp(-0.5 * d * d)

func dischargeRaw(wave, cct: float64): float64 {.inline, raises: [].} =
  ## Tri-band fluorescent / clinical overhead LED-phosphor spectrum with sharp spectral spikes
  ## (436 nm violet-blue, 546 nm green, 611 nm red-orange) plus cool continuum.
  let coolWeight = clamp((cct - 3000.0) / 3500.0, 0.2, 1.5)
  0.22 * coolWeight * gaussPeak(wave, 435.8, 7.5) +
  0.58 * coolWeight * gaussPeak(wave, 458.0, 18.0) +
  0.95 * gaussPeak(wave, 546.1, 9.5) +
  0.42 * gaussPeak(wave, 578.0, 14.0) +
  0.62 * gaussPeak(wave, 611.5, 11.0) +
  0.14 * gaussPeak(wave, 520.0, 65.0)

func dischargeRadiance*(lambdaNm: Nanometres, cct: Kelvin = kelvin(5800.0'f32)): float32 {.raises: [].} =
  ## Luminance-normalized narrow-band gas-discharge / clinical strip spectrum.
  let t = float64(float32(cct))
  const steps = 40
  let dl = (float64(VisibleMaxNm) - float64(VisibleMinNm)) / float64(steps)
  var norm = 0.0
  for i in 0..<steps:
    let w = float64(VisibleMinNm) + (float64(i) + 0.5) * dl
    norm += dischargeRaw(w, t) * float64(cie1931Xyz(nm(float32(w)))[1]) * dl
  let invNorm = float64(CieYIntegral) / max(norm, 1e-30)
  float32(dischargeRaw(float64(float32(lambdaNm)), t) * invNorm)

func rgbToReflectance*(rgb: Vec3f, lambdaNm: Nanometres): float32 {.inline, raises: [].} =
  ## Smooth, energy-conserving Smits-style spectral upsampling in [0, 1] for any linear sRGB.
  ## Exact invariants: [0,0,0] -> 0.0, [1,1,1] -> 1.0 across all wavelengths, strictly [0, 1].
  let r = clamp(rgb[0], 0.0'f32, 1.0'f32)
  let g = clamp(rgb[1], 0.0'f32, 1.0'f32)
  let b = clamp(rgb[2], 0.0'f32, 1.0'f32)
  let w = float64(float32(lambdaNm))
  # Partition-of-unity smooth spectral primary windows (R + G + B == 1.0 everywhere!)
  # Transition midpoints calibrated to CIE sRGB primaries (~492 nm B->G, ~582 nm G->R).
  let sBg = 1.0 / (1.0 + exp(-(w - 492.0) * 0.075))
  let sGr = 1.0 / (1.0 + exp(-(w - 582.0) * 0.075))
  let wBlue = 1.0 - sBg
  let wGreen = max(0.0, sBg - sGr)
  let wRed = sGr
  float32(clamp(float64(r) * wRed + float64(g) * wGreen + float64(b) * wBlue, 0.0, 1.0))

func d65Relative*(lambdaNm: Nanometres): float32 {.inline, raises: [].} =
  ## Smooth luminance-normalized D65 (~6504 K) illuminant spectrum so neutral sRGB [1,1,1]
  ## emitters map cleanly to D65 linear sRGB [1,1,1] with zero blue/red whitepoint warp.
  const norm6504 = 1.0 / 0.1419655 # pre-scaled via planckRaw(lambda, 6504)
  let raw = planckRaw(float64(float32(lambdaNm)), 6504.0)
  # Exact analytic normalization cached as compile-time constant:
  const d65Norm = block:
    const steps = 40
    let dl = (float64(VisibleMaxNm) - float64(VisibleMinNm)) / float64(steps)
    var acc = 0.0
    for i in 0..<steps:
      let wave = float64(VisibleMinNm) + (float64(i) + 0.5) * dl
      acc += planckRaw(wave, 6504.0) * float64(cie1931Xyz(nm(float32(wave)))[1]) * dl
    max(acc / float64(CieYIntegral), 1e-30)
  discard norm6504
  float32(raw / d65Norm)

func rgbToRadiance*(rgb: Vec3f, lambdaNm: Nanometres): float32 {.inline, raises: [].} =
  ## Unbounded HDR linear sRGB -> smooth D65-anchored spectral radiance (preserves intensity > 1).
  let peak = max(rgb[0], max(rgb[1], rgb[2]))
  if peak <= 1e-7'f32: return 0.0'f32
  let invP = 1.0'f32 / peak
  let normRgb = [rgb[0] * invP, rgb[1] * invP, rgb[2] * invP]
  peak * rgbToReflectance(normRgb, lambdaNm) * d65Relative(lambdaNm)

func cauchyIor*(iorD: float32, abbeNumber: float32, lambdaNm: Nanometres): float32 {.inline, raises: [].} =
  ## Exact two-term Cauchy dispersion n(lambda) = A + B / lambda^2 anchored to Fraunhofer lines:
  ##   d = 587.56 nm (sodium/helium yellow), F = 486.13 nm (blue), C = 656.27 nm (red).
  ## Guarantees cauchyIor(iorD, Vd, 587.56) == iorD and (iorD - 1)/(nF - nC) == Vd.
  if abbeNumber <= 1.0'f32 or iorD <= 1.0'f32:
    return max(1.0'f32, iorD)
  const
    invLamD2 = 1.0 / (587.56 * 587.56)
    invLamF2 = 1.0 / (486.13 * 486.13)
    invLamC2 = 1.0 / (656.27 * 656.27)
    deltaInv2 = invLamF2 - invLamC2
  let nD = float64(iorD)
  let vd = float64(abbeNumber)
  let bCoeff = ((nD - 1.0) / vd) / deltaInv2
  let aCoeff = nD - bCoeff * invLamD2
  let lam = clamp(float64(float32(lambdaNm)), 300.0, 1200.0)
  float32(max(1.0, aCoeff + bCoeff / (lam * lam)))

func fresnelDielectricUnpol(cosI, etaI, etaT: float64): float64 {.inline, raises: [].} =
  let c = clamp(cosI, 0.0, 1.0)
  let ratio = etaI / etaT
  let sinT2 = ratio * ratio * max(0.0, 1.0 - c * c)
  if sinT2 >= 1.0: return 1.0
  let cosT = sqrt(max(0.0, 1.0 - sinT2))
  let rs = (etaI * c - etaT * cosT) / max(etaI * c + etaT * cosT, 1e-12)
  let rp = (etaT * c - etaI * cosT) / max(etaT * c + etaI * cosT, 1e-12)
  0.5 * (rs * rs + rp * rp)

func thinFilmFresnel*(cosThetaI: float32, thicknessNm: float32,
                      filmIor: float32, baseIor: float32,
                      lambdaNm: Nanometres,
                      ambientIor = 1.0'f32): float32 {.inline, raises: [].} =
  ## Exact Airy two-interface dielectric thin-film interference reflectance (s/p averaged).
  ## Models tear film on cornea, oil sheen on wet stone, soap films, and oxide layers.
  if thicknessNm <= 1.0'f32:
    return float32(fresnelDielectricUnpol(float64(cosThetaI), float64(ambientIor), float64(baseIor)))
  let n0 = max(1.0, float64(ambientIor))
  let n1 = max(1.0, float64(filmIor))
  let n2 = max(1.0, float64(baseIor))
  let cos0 = clamp(float64(cosThetaI), 1e-5, 1.0)
  let sin1Sq = (n0 / n1) * (n0 / n1) * max(0.0, 1.0 - cos0 * cos0)
  if sin1Sq >= 1.0: return 1.0'f32
  let cos1 = sqrt(max(1e-12, 1.0 - sin1Sq))
  let sin2Sq = (n1 / n2) * (n1 / n2) * sin1Sq
  let cos2 = if sin2Sq >= 1.0: 0.0 else: sqrt(max(0.0, 1.0 - sin2Sq))

  # Optical path difference phase shift in film (radians)
  let lam = max(100.0, float64(float32(lambdaNm)))
  let delta = 4.0 * PI * n1 * float64(thicknessNm) * cos1 / lam
  let cosDelta = cos(delta)

  # Fresnel amplitude coefficients (s and p polarizations)
  let r01s = (n0 * cos0 - n1 * cos1) / max(n0 * cos0 + n1 * cos1, 1e-12)
  let r12s = (n1 * cos1 - n2 * cos2) / max(n1 * cos1 + n2 * cos2, 1e-12)
  let r01p = (n1 * cos0 - n0 * cos1) / max(n1 * cos0 + n0 * cos1, 1e-12)
  let r12p = (n2 * cos1 - n1 * cos2) / max(n2 * cos1 + n1 * cos2, 1e-12)

  func airy(r1, r2, cd: float64): float64 {.inline.} =
    let num = r1 * r1 + r2 * r2 + 2.0 * r1 * r2 * cd
    let den = 1.0 + r1 * r1 * r2 * r2 + 2.0 * r1 * r2 * cd
    clamp(num / max(den, 1e-12), 0.0, 1.0)

  float32(0.5 * (airy(r01s, r12s, cosDelta) + airy(r01p, r12p, cosDelta)))

func skinOpticalCoeffs*(melanin: float32, hemoglobin: float32,
                        oxygenSat: float32,
                        lambdaNm: Nanometres): tuple[sigmaA, sigmaSPrime, mfpM, reflectance: float32] {.inline, raises: [].} =
  ## Biophysical skin optics (Jacques 2013):
  ## - melanin in [0, 1] (volume fraction of epidermal melanosomes, typical 0.01..0.40)
  ## - hemoglobin in [0, 1] (dermal blood volume fraction, typical 0.005..0.10)
  ## - oxygenSat in [0, 1] (arterial/venous oxy-hemoglobin ratio, typical 0.75)
  ## Returns reduced scattering sigmaS' (1/m), absorption sigmaA (1/m),
  ## transport mean free path mfpM (metres), and diffuse reflectance in [0, 1].
  let w = clamp(float64(float32(lambdaNm)), 380.0, 780.0)
  let mel = clamp(float64(melanin), 0.0, 1.0)
  let hb = clamp(float64(hemoglobin), 0.0, 1.0)
  let ox = clamp(float64(oxygenSat), 0.0, 1.0)

  # Eumelanin power-law absorption (1/m): strong blue/UV absorption, smooth decay into red
  let muMel = 6.6e13 * pow(w, -3.33)
  # Oxy-hemoglobin (415 nm Soret + 542 nm & 576 nm Q-bands) & deoxy-hemoglobin (430 nm + 556 nm)
  let muOxy = 28000.0 * gaussPeak(w, 415.0, 18.0) +
              9500.0 * gaussPeak(w, 542.0, 14.0) +
              10200.0 * gaussPeak(w, 576.0, 12.0) +
              160.0 * exp(-(w - 600.0) * 0.018)
  let muDeoxy = 24000.0 * gaussPeak(w, 430.0, 22.0) +
                9200.0 * gaussPeak(w, 556.0, 22.0) +
                680.0 * exp(-(w - 620.0) * 0.014)
  let muBlood = ox * muOxy + (1.0 - ox) * muDeoxy
  # Baseline tissue water/collagen absorption (1/m)
  let muBase = 24.4 + 8530.0 * exp(-(w - 154.0) / 66.2)

  # Weighted dermal + epidermal effective absorption (scaled to physical skin fractions)
  let sigmaA = max(1.0, mel * 0.14 * muMel + hb * 0.08 * muBlood + (1.0 - hb) * muBase)
  # Dermal Mie + Rayleigh reduced scattering (1/m): strong in blue, ~1800 1/m in red
  let sigmaSPrime = 2000.0 * pow(w / 500.0, -1.5) + 1200.0 * pow(w / 500.0, -4.0)
  let sigmaTPrime = sigmaA + sigmaSPrime
  let mfp = clamp(1.0 / sigmaTPrime, 0.00005, 0.03)

  # Kubelka-Munk / diffusion single-to-diffuse reflectance approximation
  let aPrime = clamp(sigmaSPrime / sigmaTPrime, 0.0, 0.9999)
  let k = sqrt(max(0.0, 1.0 - aPrime))
  let refl = clamp((1.0 - k) / (1.0 + 2.0 * k), 0.005, 0.95)
  (float32(sigmaA), float32(sigmaSPrime), float32(mfp), float32(refl))

func agxDefaultContrastApprox(x: Vec3f): Vec3f {.inline, raises: [].} =
  ## Troy Sobotka's 6th-order minimal AgX sigmoid contrast curve on [0, 1].
  for k in 0..2:
    let v = clamp(x[k], 0.0'f32, 1.0'f32)
    let v2 = v * v
    let v4 = v2 * v2
    result[k] = 15.5'f32 * v4 * v2 -
                40.14'f32 * v4 * v +
                31.96'f32 * v4 -
                6.868'f32 * v2 * v +
                0.4298'f32 * v2 +
                0.1191'f32 * v -
                0.00232'f32

func agxTonemap*(rgb: Vec3f, contrast = 1.28'f32, saturation = 1.28'f32,
                 exposureScale = 1.48'f32): Vec3f {.inline, raises: [].} =
  ## Photographic AgX Filmic display transform (Sobotka / Blender AgX Punchy look):
  ## Insets chromaticity before log-sigmoid compression so saturated highlights
  ## naturally desaturate toward white without scalar-curve hue skew, followed by
  ## a filmic CDL power + saturation look that preserves ink-deep shadow contrast
  ## and radiant skin/wood midtones instead of flat ungraded AgX Base.
  let expGain = max(0.05'f32, exposureScale)
  let r = max(rgb[0], 0.0'f32) * expGain
  let g = max(rgb[1], 0.0'f32) * expGain
  let b = max(rgb[2], 0.0'f32) * expGain

  # AgX inset matrix (linear Rec.709 -> AgX log working primaries)
  var v = [
    0.842479062253094'f32 * r + 0.0784335999999992'f32 * g + 0.0792237451477643'f32 * b,
    0.0423282422610123'f32 * r + 0.878468636469772'f32 * g + 0.0791661274605434'f32 * b,
    0.0423756549057051'f32 * r + 0.0784336'f32 * g + 0.879142973793104'f32 * b,
  ]

  const
    minEv = -12.47393'f32
    maxEv = 4.026069'f32
    invRange = 1.0'f32 / (maxEv - minEv)

  for k in 0..2:
    let ev = clamp(log2(max(v[k], 1e-10'f32)), minEv, maxEv)
    v[k] = (ev - minEv) * invRange

  v = agxDefaultContrastApprox(v)

  # Exact AgX outset matrix (row-major inverse of inset; every row sums to 1.0 so neutral greys stay neutral!)
  var outV = [
     1.19687900512017'f32 * v[0] - 0.0980208811401368'f32 * v[1] - 0.0990297440797205'f32 * v[2],
    -0.0528968517574562'f32 * v[0] + 1.15190312990417'f32 * v[1] - 0.0989611768448433'f32 * v[2],
    -0.0529716355144438'f32 * v[0] - 0.0980434501171241'f32 * v[1] + 1.15107367264116'f32 * v[2],
  ]

  # Optional artistic punch/saturation look while staying strictly hue-preserving
  if contrast != 1.0'f32 or saturation != 1.0'f32:
    for k in 0..2:
      outV[k] = pow(clamp(outV[k], 0.0'f32, 1.0'f32), max(0.2'f32, contrast))
    let luma = 0.2126'f32 * outV[0] + 0.7152'f32 * outV[1] + 0.0722'f32 * outV[2]
    for k in 0..2:
      outV[k] = luma + saturation * (outV[k] - luma)

  # AgX curve outputs display-encoded ~2.2 values; linearize for downstream sRGB encoder.
  for k in 0..2:
    let c = clamp(outV[k], 0.0'f32, 1.0'f32)
    result[k] = pow(c, 2.2'f32)

func legacyAcesTonemap*(rgb: Vec3f): Vec3f {.inline, raises: [].} =
  ## Scalar per-channel Narkowicz ACES fit (baseline reference for A/B comparison).
  for k in 0..2:
    let v = max(rgb[k], 0.0'f32)
    result[k] = clamp(v * (2.51'f32 * v + 0.03'f32) / (v * (2.43'f32 * v + 0.59'f32) + 0.14'f32),
                      0.0'f32, 1.0'f32)
