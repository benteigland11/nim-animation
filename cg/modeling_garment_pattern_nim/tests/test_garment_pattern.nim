import std/[math, unittest]
import ../src/garment_pattern_lib

suite "modeling-garment-pattern-nim":
  test "crew neck keeps chest while V-neck and scoop carve front neckline":
    let crew = GarmentCutSpec(neckline: nkCrew, sleeves: slShortTee, hem: hmHip, lower: lcAthleticShort)
    let vneck = GarmentCutSpec(neckline: nkVNeck, sleeves: slNone, hem: hmFloorGown, lower: lcNone)
    let scoop = GarmentCutSpec(neckline: nkScoop, sleeves: slRacerTank, hem: hmHip, lower: lcAthleticShort)

    # Mid-upper chest (u=0, v=0.22): kept on crew, carved out on V-neck and deep scoop
    check evaluateTorsoCutout(crew, 0.0'f32, 0.22'f32).keep
    check not evaluateTorsoCutout(vneck, 0.0'f32, 0.22'f32).keep
    check not evaluateTorsoCutout(scoop, 0.0'f32, 0.18'f32).keep
    # Lower sternum (u=0, v=0.45): kept on all three
    check evaluateTorsoCutout(crew, 0.0'f32, 0.45'f32).keep
    check evaluateTorsoCutout(vneck, 0.0'f32, 0.45'f32).keep
    check evaluateTorsoCutout(scoop, 0.0'f32, 0.45'f32).keep

  test "sleeveless and racerback muscle tank preserve over-the-shoulder straps and carve closed oval armholes":
    let tee = GarmentCutSpec(neckline: nkCrew, sleeves: slShortTee, hem: hmHip, lower: lcAthleticShort)
    let tank = GarmentCutSpec(neckline: nkRacerback, sleeves: slRacerTank, hem: hmHip, lower: lcAthleticShort)
    let gown = GarmentCutSpec(neckline: nkVNeck, sleeves: slNone, hem: hmFloorGown, lower: lcNone)

    # Over-the-shoulder straps (u = 0.25 and 0.75, v = 0.12) MUST stay intact on sleeveless garments!
    check evaluateTorsoCutout(tank, 0.25'f32, 0.12'f32).keep
    check evaluateTorsoCutout(tank, 0.75'f32, 0.12'f32).keep
    check evaluateTorsoCutout(gown, 0.25'f32, 0.12'f32).keep
    check evaluateTorsoCutout(gown, 0.75'f32, 0.12'f32).keep
    # Armhole openings below the strap (u = 0.25 and 0.75, v = 0.32): kept on tee, carved on tank & gown
    check evaluateTorsoCutout(tee, 0.25'f32, 0.32'f32).keep
    check not evaluateTorsoCutout(tank, 0.25'f32, 0.32'f32).keep
    check not evaluateTorsoCutout(tank, 0.75'f32, 0.32'f32).keep
    check not evaluateTorsoCutout(gown, 0.25'f32, 0.32'f32).keep
    # Racerback leaves center spine strap (u = 0.50, v = 0.25) while carving shoulder blades (u = 0.39)
    check evaluateTorsoCutout(tank, 0.50'f32, 0.25'f32).keep
    check not evaluateTorsoCutout(tank, 0.39'f32, 0.25'f32).keep

  test "sleeve and lower cut ranges cover full wardrobe algebra":
    check not evaluateSleeveCut(GarmentCutSpec(sleeves: slNone)).active
    check not evaluateSleeveCut(GarmentCutSpec(sleeves: slRacerTank)).active
    let shortTee = evaluateSleeveCut(GarmentCutSpec(sleeves: slShortTee))
    check shortTee.active
    check shortTee.vMax > 0.35'f32 and shortTee.vMax < 0.50'f32

    let swim = evaluateLowerCut(GarmentCutSpec(lower: lcSwimTrunk))
    let shorts = evaluateLowerCut(GarmentCutSpec(lower: lcAthleticShort))
    let dress = evaluateLowerCut(GarmentCutSpec(lower: lcNone))
    check swim.active and swim.vMin > shorts.vMin
    check shorts.active and shorts.vMin > 0.50'f32
    check not dress.active

  test "pleated skirt grid builds outward normals and responds to live leg stride":
    const nCols = 48
    var ring = newSeq[Vec3f](nCols)
    var norms = newSeq[Vec3f](nCols)
    for i in 0 ..< nCols:
      let a = TwoPi * i.float32 / nCols.float32
      ring[i] = [0.16'f32 * sin(a), 0.98'f32, 0.13'f32 * cos(a)]
      norms[i] = [sin(a), 0.0'f32, cos(a)]

    let restSkirt = generateSkirtGrid(ring, norms, lengthM = 0.85'f32, flareM = 0.24'f32,
                                      pleatCount = 16, pleatDepthM = 0.022'f32,
                                      legSwingL = 0.0'f32, legSwingR = 0.0'f32, rows = 20)
    let strideSkirt = generateSkirtGrid(ring, norms, lengthM = 0.85'f32, flareM = 0.24'f32,
                                        pleatCount = 16, pleatDepthM = 0.022'f32,
                                        legSwingL = 0.24'f32, legSwingR = -0.20'f32, rows = 20)

    check restSkirt.vertices.len == (nCols + 1) * 21
    check restSkirt.triangles.len == nCols * 20 * 2
    check restSkirt.normals.len == restSkirt.vertices.len
    check restSkirt.uvs.len == restSkirt.vertices.len

    # Verify outward normals on bottom hem ring
    var outwardCount = 0
    for c in 0 ..< nCols:
      let idx = 20 * (nCols + 1) + c
      let p = restSkirt.vertices[idx]
      let n = restSkirt.normals[idx]
      if p[0] * n[0] + p[2] * n[2] > 0.0'f32:
        inc outwardCount
    check outwardCount > nCols * 3 div 4

    # Verify left front hem moves forward (+Z) when left leg advances
    var maxDeltaZ = 0.0'f32
    for i in 0 ..< restSkirt.vertices.len:
      maxDeltaZ = max(maxDeltaZ, strideSkirt.vertices[i][2] - restSkirt.vertices[i][2])
    check maxDeltaZ > 0.14'f32

  test "validateCutSpec catches out-of-range garment parameters":
    check validateCutSpec(GarmentCutSpec(skirtFlareM: 0.25'f32, pleatCount: 16, pleatDepthM: 0.02'f32))
    check not validateCutSpec(GarmentCutSpec(skirtFlareM: -0.1'f32))
    check not validateCutSpec(GarmentCutSpec(pleatCount: -2))
    check not validateCutSpec(GarmentCutSpec(pleatDepthM: 0.5'f32))
