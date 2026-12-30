## Unit tests for natural candlelight portrait grade (`sculpt/aov_comp`).
import std/[math, unittest]
import sculpt/aov_comp

suite "aov_comp candlelight portrait grade":
  test "gradeCandlelight disables anamorphic streak, uses AgX, and sets intimate portrait tuning":
    let g = gradeCandlelight()
    check g.anamorphicStreak == 0.0'f32
    check g.useAgx == true
    check abs(g.bloomStrength - 0.036'f32) < 1e-6'f32
    check abs(g.bloomThreshold - 1.45'f32) < 1e-6'f32
    check abs(g.exposureStops - 0.14'f32) < 1e-6'f32
    check abs(g.saturation - 0.96'f32) < 1e-6'f32
    check abs(g.vignette - 0.16'f32) < 1e-6'f32
    check abs(g.chromaAberration - 0.16'f32) < 1e-6'f32
    check g.gain[0] > g.gain[1] and g.gain[1] > g.gain[2]
    check g.lift[2] > g.lift[0]

  test "gradeCandlelight applies cleanly to HDR candle flame without horizontal flare bars":
    const W = 64
    const H = 36
    let n = W * H
    var bundle = AovBundle(
      width: W,
      height: H,
      beauty: newSeq[Vec3](n),
      albedo: newSeq[Vec3](n),
      normal: newSeq[Vec3](n),
      depth: newSeq[float32](n),
      farSkyDepthM: DefaultFarSkyDepthM,
    )
    for i in 0 ..< n:
      bundle.beauty[i] = vec3(0.01'f32, 0.008'f32, 0.007'f32)
      bundle.albedo[i] = vec3(0.25'f32, 0.20'f32, 0.18'f32)
      bundle.normal[i] = vec3(0.0'f32, 0.0'f32, 1.0'f32)
      bundle.depth[i] = 1.5'f32

    # Bright HDR candle flame point in the center of the frame
    let cy = H div 2
    let cx = W div 2
    for dy in -1..1:
      for dx in -1..1:
        bundle.beauty[(cy + dy) * W + (cx + dx)] = vec3(24.0'f32, 13.0'f32, 3.5'f32)

    let candleGrade = gradeCandlelight()
    let (candleLin, candleImg) = applyCompGrade(bundle, candleGrade)
    check candleLin.len == n
    check candleImg.rgba.len == n
    for p in candleLin:
      check isFinite(p)

    # Compare against anamorphic streak enabled: far-horizontal pixel on flame row must NOT streak
    var streakGrade = candleGrade
    streakGrade.anamorphicStreak = 0.65'f32
    let (streakLin, _) = applyCompGrade(bundle, streakGrade)
    let farPixelIdx = cy * W + 4
    let candleFarLuma = candleLin[farPixelIdx][0] + candleLin[farPixelIdx][1] + candleLin[farPixelIdx][2]
    let streakFarLuma = streakLin[farPixelIdx][0] + streakLin[farPixelIdx][1] + streakLin[farPixelIdx][2]
    check candleFarLuma < 0.08'f32
    check streakFarLuma > candleFarLuma + 0.02'f32
