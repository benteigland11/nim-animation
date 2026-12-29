import std/[unittest, math]
import optical_lens_lib

suite "Multi-Element Optical Lens Ray Tracer":
  test "Double-Gauss 50mm and Cooke Triplet 40mm solve valid cardinal points and image focus":
    let dg = doubleGauss50mm(fNumber = 2.0'f32)
    let ct = cookeTriplet40mm(fNumber = 2.8'f32)
    check dg.focalLengthMm > 42.0'f32 and dg.focalLengthMm < 58.0'f32
    check ct.focalLengthMm > 34.0'f32 and ct.focalLengthMm < 46.0'f32

    # Trace two rays from on-axis sensor point focused at 2000 mm: they must converge near z = 2000 mm!
    let focusMm = 2000.0'f32
    let zSens = sensorZForFocus(dg, focusMm)
    let rA = traceFromSensor(dg, [0.0'f32, 0.0'f32, zSens], [0.02'f32, 0.0'f32, 1.0'f32])
    let rB = traceFromSensor(dg, [0.0'f32, 0.0'f32, zSens], [-0.02'f32, 0.0'f32, 1.0'f32])
    check rA.valid and rB.valid
    # Intersection of symmetric rays with optical axis x=0
    let tCross = -rA.originMm[0] / rA.dir[0]
    let zFocusHit = rA.originMm[2] + tCross * rA.dir[2] - dg.totalLengthMm
    check abs(zFocusHit - focusMm) / focusMm < 0.02'f32

  test "off-axis corner rays exhibit mechanical cat's-eye vignetting":
    let dg = doubleGauss50mm(fNumber = 2.0'f32)
    let zSens = sensorZForFocus(dg, 3000.0'f32)
    proc pupilTransmission(sensorX: float32): float32 =
      var hits = 0
      var total = 0
      for iy in -8..8:
        for ix in -8..8:
          let px = float32(ix) * 1.1'f32
          let py = float32(iy) * 1.1'f32
          let d = [px - sensorX, py, -zSens]
          let r = traceFromSensor(dg, [sensorX, 0.0'f32, zSens], d)
          inc total
          if r.valid: inc hits
      float32(hits) / float32(total)

    let centerT = pupilTransmission(0.0'f32)
    let cornerT = pupilTransmission(16.0'f32)
    check centerT > 0.10'f32
    check cornerT < centerT # real off-axis cat's-eye mechanical clipping!

  test "dispersive glass separates blue (450 nm) and red (650 nm) focal planes":
    let dg = doubleGauss50mm(fNumber = 2.0'f32)
    let zSens = sensorZForFocus(dg, 1500.0'f32)
    let rBlue = traceFromSensor(dg, [8.0'f32, 0.0'f32, zSens], [-0.05'f32, 0.0'f32, 1.0'f32], lambdaNm = 450.0'f32)
    let rRed  = traceFromSensor(dg, [8.0'f32, 0.0'f32, zSens], [-0.05'f32, 0.0'f32, 1.0'f32], lambdaNm = 650.0'f32)
    check rBlue.valid and rRed.valid
    let angDiff = abs(rBlue.dir[0] - rRed.dir[0])
    check angDiff > 1e-4'f32 # authentic lateral/longitudinal chromatic aberration

  test "polygonal diaphragm blades clip circular corner regions":
    check inPolygonalAperture(0.0'f32, 0.0'f32, 5.0'f32, 6)
    # At angle = 0 deg (flat midpoint of hexagon), apothem = 5 * cos(30 deg) = 4.33 mm
    check not inPolygonalAperture(4.7'f32, 0.0'f32, 5.0'f32, 6)
    check inPolygonalAperture(4.7'f32, 0.0'f32, 5.0'f32, 0) # circular stop passes
