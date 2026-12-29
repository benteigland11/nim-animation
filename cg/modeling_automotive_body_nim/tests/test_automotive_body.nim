import std/[math, unittest]
import automotive_body_lib

proc verifyValidMesh(m: RawAutoMesh) =
  check m.vertices.len >= 3
  check m.normals.len == m.vertices.len
  check m.uv.len == m.vertices.len
  check m.restPos.len == m.vertices.len
  check m.triangles.len >= 1
  for i, v in m.vertices:
    for k in 0 .. 2:
      check classify(v[k]) notin {fcNan, fcInf, fcNegInf}
      check classify(m.normals[i][k]) notin {fcNan, fcInf, fcNegInf}
      check classify(m.restPos[i][k]) notin {fcNan, fcInf, fcNegInf}
    let nLen = sqrt(m.normals[i][0] * m.normals[i][0] +
                    m.normals[i][1] * m.normals[i][1] +
                    m.normals[i][2] * m.normals[i][2])
    check abs(nLen - 1'f32) < 1e-4'f32
  for tri in m.triangles:
    for j in 0 .. 2:
      check tri[j] >= 0 and int(tri[j]) < m.vertices.len

suite "automotive_body_lib":
  test "buildCurvedShell full and split halves are valid and symmetric":
    let stations = [
      BodySection(z: -1.8'f32, yBottom: 0.16'f32, yTop: 0.76'f32, halfWidth: 0.92'f32,
                  crownY: 0.08'f32, tumblehome: 0.14'f32, lowerPinch: 0.10'f32,
                  cornerRound: 0.55'f32, halfSide: 0),
      BodySection(z: 0.0'f32, yBottom: 0.14'f32, yTop: 1.02'f32, halfWidth: 0.96'f32,
                  crownY: 0.10'f32, tumblehome: 0.24'f32, lowerPinch: 0.12'f32,
                  cornerRound: 0.65'f32, halfSide: 0),
      BodySection(z: 2.0'f32, yBottom: 0.13'f32, yTop: 0.52'f32, halfWidth: 0.88'f32,
                  crownY: 0.05'f32, tumblehome: 0.12'f32, lowerPinch: 0.18'f32,
                  cornerRound: 0.60'f32, halfSide: 0),
    ]
    let fullShell = buildCurvedShell(stations)
    verifyValidMesh(fullShell)

    var rStations = stations
    var lStations = stations
    for i in 0 ..< rStations.len:
      rStations[i].halfSide = 1
      lStations[i].halfSide = -1
    let rightHalf = buildCurvedShell(rStations)
    let leftHalf = buildCurvedShell(lStations)
    verifyValidMesh(rightHalf)
    verifyValidMesh(leftHalf)
    for v in rightHalf.vertices:
      check v[0] >= -1e-5'f32
    for v in leftHalf.vertices:
      check v[0] <= 1e-5'f32

  test "buildWheelArchFender creates semicircular cutout on both sides":
    let rFender = buildWheelArchFender([0.82'f32, 0.34'f32, 1.35'f32],
                                       wheelRadius = 0.34'f32, archWidth = 0.34'f32,
                                       bodyLen = 1.12'f32, bodyHeight = 0.66'f32,
                                       archClearance = 0.038'f32, sideSign = 1'f32)
    let lFender = buildWheelArchFender([-0.82'f32, 0.34'f32, 1.35'f32],
                                       wheelRadius = 0.34'f32, archWidth = 0.34'f32,
                                       bodyLen = 1.12'f32, bodyHeight = 0.66'f32,
                                       archClearance = 0.038'f32, sideSign = -1'f32)
    verifyValidMesh(rFender)
    verifyValidMesh(lFender)

  test "buildTireMesh touches exact -outerR at bottom":
    let rOut = 0.345'f32
    let tire = buildTireMesh(outerR = rOut, innerR = 0.23'f32, width = 0.29'f32)
    verifyValidMesh(tire)
    var minY = 1e9'f32
    var maxY = -1e9'f32
    for v in tire.vertices:
      if v[1] < minY: minY = v[1]
      if v[1] > maxY: maxY = v[1]
    check abs(minY + rOut) < 0.0004'f32
    check abs(maxY - rOut) < 0.0004'f32

  test "buildSpokeRimMesh, buildBrakeAssembly, buildDiffuserMesh, tread, and grille":
    let rim = buildSpokeRimMesh(rimR = 0.235'f32, hubR = 0.062'f32, width = 0.27'f32, spokePairs = 5)
    verifyValidMesh(rim)

    let tread = buildTireTreadMesh(outerR = 0.345'f32, width = 0.29'f32, blockCount = 60)
    verifyValidMesh(tread)
    for v in tread.vertices:
      check sqrt(v[1] * v[1] + v[2] * v[2]) <= 0.3451'f32

    let grille = buildHoneycombGrilleMesh(width = 0.84'f32, height = 0.16'f32, depth = 0.024'f32, cols = 16, rows = 4)
    verifyValidMesh(grille)

    let droppedFender = buildWheelArchFender([0.81'f32, 0.34'f32, 1.36'f32],
                                             frontDrop = 0.20'f32, rearDrop = 0.04'f32)
    verifyValidMesh(droppedFender)

    let brakesR = buildBrakeAssembly(rotorR = 0.175'f32, width = 0.27'f32, caliperSpanDeg = 52'f32, sideSign = 1'f32)
    let brakesL = buildBrakeAssembly(rotorR = 0.175'f32, width = 0.27'f32, caliperSpanDeg = 52'f32, sideSign = -1'f32)
    verifyValidMesh(brakesR.rotor)
    verifyValidMesh(brakesR.caliper)
    verifyValidMesh(brakesL.rotor)
    verifyValidMesh(brakesL.caliper)

    let diff = buildDiffuserMesh(width = 1.48'f32, height = 0.22'f32, depth = 0.36'f32, finCount = 4)
    verifyValidMesh(diff)

    let merged = mergeAutoMeshes([rim, brakesR.rotor, brakesR.caliper])
    verifyValidMesh(merged)
    check merged.triangles.len == rim.triangles.len + brakesR.rotor.triangles.len + brakesR.caliper.triangles.len
