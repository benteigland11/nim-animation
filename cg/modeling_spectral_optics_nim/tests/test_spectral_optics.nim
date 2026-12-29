import std/[unittest, math]
import spectral_optics_lib

suite "Spectral Optics & Filmic Colorimetry":
  test "D65 white furnace maps to unit luminance and neutral sRGB":
    var xyzAcc: Vec3f
    var rgbAcc: Vec3f
    const samples = 256
    for i in 0..<samples:
      let u = (float32(i) + 0.5'f32) / float32(samples)
      let waves = sampleHeroWavelengths(4, u)
      var d65White: HeroSpectrum[4]
      for k in 0..3: d65White[k] = d65Relative(waves[k])
      let xyz = heroToXyz(waves, d65White)
      let rgb = heroToLinearSrgb(waves, d65White)
      for k in 0..2:
        xyzAcc[k] += xyz[k] / float32(samples)
        rgbAcc[k] += rgb[k] / float32(samples)
    check abs(xyzAcc[1] - 1.0'f32) < 0.002'f32
    check abs(rgbAcc[0] - 1.0'f32) < 0.04'f32
    check abs(rgbAcc[1] - 1.0'f32) < 0.04'f32
    check abs(rgbAcc[2] - 1.0'f32) < 0.04'f32

  test "blackbody normalization preserves unit luminance across star temperatures":
    for temp in [2800.0'f32, 4200.0'f32, 5778.0'f32, 9500.0'f32]:
      var yAcc = 0.0'f32
      var rBlue = 0.0'f32
      var rRed = 0.0'f32
      const n = 200
      for i in 0..<n:
        let u = (float32(i) + 0.5'f32) / float32(n)
        let waves = sampleHeroWavelengths(4, u)
        let spec = blackbodyHero(waves, kelvin(temp))
        let xyz = heroToXyz(waves, spec)
        yAcc += xyz[1] / float32(n)
      rBlue = blackbodyRadiance(nm(440.0'f32), kelvin(temp))
      rRed = blackbodyRadiance(nm(660.0'f32), kelvin(temp))
      check abs(yAcc - 1.0'f32) < 0.005'f32
      if temp < 4500.0'f32:
        check rRed > rBlue * 2.0'f32
      elif temp > 9000.0'f32:
        check rBlue > rRed

  test "Cauchy dispersion matches Fraunhofer d-line and Abbe number exactly":
    let iorD = 1.5168'f32 # BK7 crown glass
    let vd = 64.17'f32
    let nD = cauchyIor(iorD, vd, nm(587.56'f32))
    let nF = cauchyIor(iorD, vd, nm(486.13'f32))
    let nC = cauchyIor(iorD, vd, nm(656.27'f32))
    check abs(nD - iorD) < 1e-5'f32
    check nF > nD and nD > nC
    let measuredVd = (nD - 1.0'f32) / (nF - nC)
    check abs(measuredVd - vd) < 1e-3'f32

  test "Airy thin-film interference matches analytical constructive/destructive extrema":
    # Quarter-wave anti-reflection film: n0=1.0, n1=1.38 (MgF2), n2=1.9044 (n1^2), d = lambda/(4*n1)
    let lam = 550.0'f32
    let n1 = 1.38'f32
    let n2 = n1 * n1
    let dQuarter = lam / (4.0'f32 * n1)
    let dHalf = lam / (2.0'f32 * n1)
    let rMin = thinFilmFresnel(1.0'f32, dQuarter, n1, n2, nm(lam))
    let rMax = thinFilmFresnel(1.0'f32, dHalf, n1, n2, nm(lam))
    let rBare = pow((1.0'f32 - n2) / (1.0'f32 + n2), 2.0'f32)
    check rMin < 1e-4'f32
    check abs(rMax - rBare) < 1e-4'f32

  test "RGB spectral upsampling is strictly energy conserving":
    for r in [0.0'f32, 0.25'f32, 0.7'f32, 1.0'f32]:
      for g in [0.0'f32, 0.5'f32, 1.0'f32]:
        for b in [0.0'f32, 0.3'f32, 1.0'f32]:
          for lam in [400.0'f32, 480.0'f32, 550.0'f32, 630.0'f32, 720.0'f32]:
            let v = rgbToReflectance([r, g, b], nm(lam))
            check v >= 0.0'f32 and v <= 1.0'f32
    check abs(rgbToReflectance([1.0'f32, 1.0'f32, 1.0'f32], nm(550.0'f32)) - 1.0'f32) < 1e-6'f32
    check rgbToReflectance([0.0'f32, 0.0'f32, 0.0'f32], nm(550.0'f32)) == 0.0'f32

  test "biophysical skin chromophores scatter red deeper than blue":
    let blue = skinOpticalCoeffs(0.08'f32, 0.03'f32, 0.75'f32, nm(450.0'f32))
    let green = skinOpticalCoeffs(0.08'f32, 0.03'f32, 0.75'f32, nm(542.0'f32))
    let red = skinOpticalCoeffs(0.08'f32, 0.03'f32, 0.75'f32, nm(660.0'f32))
    check red.mfpM > green.mfpM
    check red.mfpM > blue.mfpM
    check red.reflectance > blue.reflectance

  test "AgX preserves highlight hue dramatically better than scalar ACES":
    func hueDeg(c: Vec3f): float32 =
      let mx = max(c[0], max(c[1], c[2]))
      let mn = min(c[0], min(c[1], c[2]))
      let d = mx - mn
      if d < 1e-6'f32: return 0.0'f32
      let h = if mx == c[0]: ((c[1] - c[2]) / d)
              elif mx == c[1]: ((c[2] - c[0]) / d + 2.0'f32)
              else: ((c[0] - c[1]) / d + 4.0'f32)
      ((h * 60.0'f32) + 360.0'f32) mod 360.0'f32

    func angDiff(a, b: float32): float32 =
      let d = abs(a - b) mod 360.0'f32
      min(d, 360.0'f32 - d)

    let hdrAmber: Vec3f = [14.0'f32, 5.2'f32, 1.1'f32]
    let hIn = hueDeg(hdrAmber)
    let agxOut = agxTonemap(hdrAmber)
    let acesOut = legacyAcesTonemap(hdrAmber)
    let agxSkew = angDiff(hIn, hueDeg(agxOut))
    let acesSkew = angDiff(hIn, hueDeg(acesOut))
    check agxSkew < acesSkew
    check agxSkew < 12.0'f32
    check agxOut[0] > agxOut[1] and agxOut[1] > agxOut[2]

  test "AgX preserves exact achromatic neutrality across 12 stops of grey":
    for v in [0.01'f32, 0.18'f32, 1.0'f32, 5.0'f32, 20.0'f32]:
      let o = agxTonemap([v, v, v])
      check abs(o[0] - o[1]) < 2e-3'f32
      check abs(o[1] - o[2]) < 2e-3'f32
      check abs(o[0] - o[2]) < 2e-3'f32

  test "AgX filmic default preserves deep shadow toe without milky lift":
    let dark = agxTonemap([0.01'f32, 0.01'f32, 0.01'f32])
    let acesDark = legacyAcesTonemap([0.01'f32, 0.01'f32, 0.01'f32])
    check dark[0] <= acesDark[0] * 1.05'f32
    let skin = agxTonemap([0.35'f32, 0.14'f32, 0.08'f32])
    check skin[0] > skin[1] * 2.0'f32 and skin[1] > skin[2] * 1.5'f32
