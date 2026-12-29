## Comprehensive tests for `sculpt/mech_kit`, `hkPressedShell`, surface-projected
## fasteners, under-sole strut guards, `auditMassHierarchy`, `hingeDirectionSummary`,
## and `vehicle_shell` angled stripe / clipped decal support.
import std/[math, strutils]
import sculpt/[mech_kit, vehicle_shell]

const
  redCoach = enamel(vec3(0.22'f32, 0.025'f32, 0.015'f32), metal = 0.24'f32, roughness = 0.21'f32,
                    coat = 0.96'f32, coatRoughness = 0.09'f32).coachPaint
  steelMat = enamel(vec3(0.42'f32, 0.45'f32, 0.48'f32), metal = 0.94'f32, roughness = 0.20'f32).brushedStock
  chromeMat = enamel(vec3(0.84'f32, 0.86'f32, 0.88'f32), metal = 0.98'f32, roughness = 0.08'f32)
  brassMat = enamel(vec3(0.60'f32, 0.36'f32, 0.12'f32), metal = 0.95'f32, roughness = 0.19'f32).brushedStock
  stripeMat = enamel(vec3(0.95'f32, 0.85'f32, 0.24'f32), metal = 0.12'f32, roughness = 0.22'f32)
  darkMat = enamel(vec3(0.08'f32, 0.09'f32, 0.10'f32), metal = 0.72'f32, roughness = 0.34'f32)

# Helper: exact minimum distance from point `p` to triangle `(a, b, c)` in 3D.
func pointToTriDist(p, a, b, c: Vec3): float32 =
  let ab = b - a
  let ac = c - a
  let ap = p - a
  let d1 = dot(ab, ap); let d2 = dot(ac, ap)
  if d1 <= 0'f32 and d2 <= 0'f32: return length(p - a)
  let bp = p - b
  let d3 = dot(ab, bp); let d4 = dot(ac, bp)
  if d3 >= 0'f32 and d4 <= d3: return length(p - b)
  let vc = d1 * d4 - d3 * d2
  if vc <= 0'f32 and d1 >= 0'f32 and d3 <= 0'f32:
    let v = d1 / (d1 - d3)
    return length(p - (a + ab * v))
  let cp = p - c
  let d5 = dot(ab, cp); let d6 = dot(ac, cp)
  if d6 >= 0'f32 and d5 <= d6: return length(p - c)
  let vb = d5 * d2 - d1 * d6
  if vb <= 0'f32 and d2 >= 0'f32 and d6 <= 0'f32:
    let w = d2 / (d2 - d6)
    return length(p - (a + ac * w))
  let va = d3 * d6 - d5 * d4
  if va <= 0'f32 and (d4 - d3) >= 0'f32 and (d5 - d6) >= 0'f32:
    let w = (d4 - d3) / ((d4 - d3) + (d5 - d6))
    return length(p - (b + (c - b) * w))
  let denom = 1'f32 / (va + vb + vc)
  let v = vb * denom
  let w = vc * denom
  length(p - (a + ab * v + ac * w))

func pointToMeshWorldDist(p: Vec3, piece: Piece): float32 =
  result = Inf.float32
  for tri in piece.mesh.triangles:
    let a = apply(piece.toWorld, piece.mesh.vertices[tri[0]]).rawVec3
    let b = apply(piece.toWorld, piece.mesh.vertices[tri[1]]).rawVec3
    let c = apply(piece.toWorld, piece.mesh.vertices[tri[2]]).rawVec3
    let d = pointToTriDist(p, a, b, c)
    if d < result: result = d

proc pieceWorldYBounds(piece: Piece): tuple[minY, maxY: float32] =
  result = (Inf.float32, -Inf.float32)
  for v in piece.mesh.vertices:
    let wy = apply(piece.toWorld, v).rawVec3[1]
    if wy < result.minY: result.minY = wy
    if wy > result.maxY: result.maxY = wy

# ---------------------------------------------------------------------------
# 1. assemblyPlate & layeredStack
# ---------------------------------------------------------------------------
block testAssemblyPlateAndLayeredStack:
  let plate = assemblyPlate()
  plate.validate()
  var minV = vec3(Inf.float32, Inf.float32, Inf.float32)
  var maxV = vec3(-Inf.float32, -Inf.float32, -Inf.float32)
  for v in plate.vertices:
    let q = v.rawVec3
    for k in 0 .. 2:
      minV[k] = min(minV[k], q[k])
      maxV[k] = max(maxV[k], q[k])
  for k in 0 .. 2:
    doAssert abs(minV[k] - (-0.5'f32)) < 1e-4'f32, "assemblyPlate must span [-0.5, 0.5]"
    doAssert abs(maxV[k] - 0.5'f32) < 1e-4'f32, "assemblyPlate must span [-0.5, 0.5]"

  var art: Sculpture
  art.put(root(), "door_skin", plate, redCoach,
          moveBy(0'f32, 0.5'f32, 0'f32) * stretch(0.90'f32, 0.52'f32, 0.04'f32))
  art.layeredStack(root(), "bearing_boss", moveBy(0'f32, 0.5'f32, 0.02'f32),
                   radius = 0.16'f32, height = 0.075'f32, boltCount = 8,
                   primaryFinish = redCoach, metalFinish = steelMat, boltFinish = chromeMat)
  # 1 door + 6 concentric rings/drums + 8 bolts + 8 catch tabs = 23 pieces
  doAssert art.pieces.len == 23, "Expected 23 pieces from plate + layeredStack, got " & $art.pieces.len
  for p in art.pieces:
    p.mesh.validate()

echo "PASS assemblyPlate & layeredStack"

# ---------------------------------------------------------------------------
# 2. hydraulicRam (2 anchor separations: rod extension & regenerating spring wire)
# ---------------------------------------------------------------------------
block testHydraulicRam:
  var artShort, artLong: Sculpture
  let a = vec3(0'f32, 0.20'f32, 0'f32)
  let bShort = vec3(0'f32, 0.62'f32, 0'f32) # span = 0.42 m
  let bLong = vec3(0'f32, 1.06'f32, 0'f32)  # span = 0.86 m

  artShort.hydraulicRam(root(), "damper", a, bShort,
                        boreRadius = 0.032'f32, rodRadius = 0.018'f32,
                        glandCount = 3, withSpring = true, springCoils = 7,
                        barrelFinish = steelMat, chromeFinish = chromeMat, glandFinish = brassMat)
  artLong.hydraulicRam(root(), "damper", a, bLong,
                       boreRadius = 0.032'f32, rodRadius = 0.018'f32,
                       glandCount = 3, withSpring = true, springCoils = 7,
                       barrelFinish = steelMat, chromeFinish = chromeMat, glandFinish = brassMat)

  # rod + barrel + 3 glands + 1 spring = 6 pieces each
  doAssert artShort.pieces.len == 6 and artLong.pieces.len == 6
  for p in artShort.pieces: p.mesh.validate()
  for p in artLong.pieces: p.mesh.validate()

  proc findPiece(s: Sculpture, suffix: string): Piece =
    for p in s.pieces:
      if string(p.id).endsWith(suffix): return p
    raise newException(ValueError, "Missing piece " & suffix)

  let rodShort = pieceWorldYBounds(findPiece(artShort, "/rod"))
  let rodLong = pieceWorldYBounds(findPiece(artLong, "/rod"))
  doAssert abs((rodShort.maxY - rodShort.minY) - 0.42'f32) < 1e-3'f32
  doAssert abs((rodLong.maxY - rodLong.minY) - 0.86'f32) < 1e-3'f32
  doAssert (rodLong.maxY - rodLong.minY) > (rodShort.maxY - rodShort.minY) + 0.40'f32

  # Verify regenerating spring extends cleanly with moving seat gap & has unscaled rigid frame!
  let sprShortPiece = findPiece(artShort, "/spring")
  let sprLongPiece = findPiece(artLong, "/spring")
  let sprShort = pieceWorldYBounds(sprShortPiece)
  let sprLong = pieceWorldYBounds(sprLongPiece)
  let hShort = sprShort.maxY - sprShort.minY
  let hLong = sprLong.maxY - sprLong.minY
  doAssert hLong > hShort + 0.15'f32,
    "Expected spring mesh to regenerate taller at longer span: short=" & $hShort & ", long=" & $hLong
  # Rigid frame check: Y column length of spring toWorld must be exactly 1.0 (zero squash/stretch!)
  for sp in [sprShortPiece, sprLongPiece]:
    let colY = vec3(sp.toWorld.cols[1][0], sp.toWorld.cols[1][1], sp.toWorld.cols[1][2])
    doAssert abs(length(colY) - 1'f32) < 1e-5'f32,
      "Spring must sit in an unscaled rigid frame so wire stays round, colY len=" & $length(colY)

echo "PASS hydraulicRam extension & regenerating round-wire spring"

# ---------------------------------------------------------------------------
# 3. clippedDecalMesh across 4 split panels (zero overflow) + concave chevron
# ---------------------------------------------------------------------------
block testClippedDecal:
  # Angled diagonal racing stripe tilted 24 deg crossing 4 adjacent split panels spanning x in [0..2], y in [0..1]
  let stripe = angledStripePoly(centerU = 1.0'f32, centerV = 0.5'f32,
                                halfLength = 1.4'f32, halfWidth = 0.11'f32,
                                angleDeg = 24'f32)
  let panels = [
    ([0.0'f32, 0.0'f32], [0.5'f32, 0.5'f32]),
    ([0.5'f32, 0.0'f32], [1.0'f32, 0.5'f32]),
    ([1.0'f32, 0.5'f32], [1.5'f32, 1.0'f32]),
    ([1.5'f32, 0.5'f32], [2.0'f32, 1.0'f32])
  ]
  var art: Sculpture
  var emittedCount = 0
  for idx, rect in panels:
    let (rMin, rMax) = rect
    let m = clippedDecalMesh(rMin, rMax, stripe, thickness = 0.002'f32, normalOffset = 0.001'f32)
    doAssert m != nil, "Diagonal stripe should intersect panel " & $idx
    m.validate()
    # Assert ZERO overflow past panel bounds on X, Y, and exact Z thickness range!
    for v in m.vertices:
      let q = v.rawVec3
      doAssert q[0] >= rMin[0] - 1e-5'f32 and q[0] <= rMax[0] + 1e-5'f32,
        "Panel " & $idx & " X overflow: " & $q[0] & " outside [" & $rMin[0] & ", " & $rMax[0] & "]"
      doAssert q[1] >= rMin[1] - 1e-5'f32 and q[1] <= rMax[1] + 1e-5'f32,
        "Panel " & $idx & " Y overflow: " & $q[1] & " outside [" & $rMin[1] & ", " & $rMax[1] & "]"
      doAssert q[2] >= 0.001'f32 - 1e-5'f32 and q[2] <= 0.003'f32 + 1e-5'f32,
        "Panel " & $idx & " Z out of range: " & $q[2]
    if art.emitClippedDecal(root(), "panel_decal_" & $idx, identity[Local, Local](),
                            rMin, rMax, stripe, stripeMat):
      inc emittedCount
  doAssert emittedCount == 4

  # Non-overlapping panel returns nil cleanly
  let miss = clippedDecalMesh([5.0'f32, 5.0'f32], [6.0'f32, 6.0'f32], stripe)
  doAssert miss == nil

  # Concave V-chevron polygon clips cleanly across a split panel boundary too
  let chevron = @[
    [0.1'f32, 0.2'f32], [0.5'f32, 0.6'f32], [0.9'f32, 0.2'f32],
    [0.9'f32, 0.36'f32], [0.5'f32, 0.76'f32], [0.1'f32, 0.36'f32]
  ]
  let chevLeft = clippedDecalMesh([0.0'f32, 0.0'f32], [0.5'f32, 1.0'f32], chevron)
  let chevRight = clippedDecalMesh([0.5'f32, 0.0'f32], [1.0'f32, 1.0'f32], chevron)
  doAssert chevLeft != nil and chevRight != nil
  chevLeft.validate()
  chevRight.validate()

echo "PASS clippedDecalMesh across 4 split panels & concave chevron"

# ---------------------------------------------------------------------------
# 4. Detail Distribution Operators & `detailPass` Macro
# ---------------------------------------------------------------------------
block testDetailOperators:
  var art: Sculpture
  let fp = moveBy(0'f32, 0.4'f32, 0.2'f32)
  let pipePts = @[
    vec3(-0.30'f32, 0.10'f32, 0.05'f32),
    vec3(-0.30'f32, 0.35'f32, 0.05'f32),
    vec3( 0.25'f32, 0.35'f32, 0.05'f32),
    vec3( 0.25'f32, 0.35'f32, 0.30'f32)
  ]
  detailPass art, root():
    boltRow "seam_bolts", vec3(-0.3, 0.1, 0.2), vec3(0.3, 0.1, 0.2), vec3(0, 0, 1),
            6, 0.008'f32, 0.005'f32, chromeMat
    boltRing "hatch_ring", vec3(0, 0.4, 0.2), vec3(0, 0, 1), 0.14'f32,
             8, 0.007'f32, 0.004'f32, brassMat
    louvreBank "intake", fp, 0.38'f32, 0.22'f32, 5, 32'f32, 0.018'f32, darkMat
    ribArray "stiffeners", fp * moveBy(0, -0.25, 0), 0.46'f32, 0.18'f32, 5, 0.012'f32, 0.022'f32, steelMat
    pipingRun "coolant_line", pipePts, 0.011'f32, brassMat

  # 6 bolts + 8 ring bolts + 5 louvres + 5 ribs + (1 tube + 2 collars) = 27 pieces
  doAssert art.pieces.len == 27, "Expected 27 detailPass pieces, got " & $art.pieces.len
  for p in art.pieces:
    p.mesh.validate()

echo "PASS emitBoltRow, emitBoltRing, emitLouvreBank, emitRibArray, emitPipingRun & detailPass"

# ---------------------------------------------------------------------------
# 5. hkPressedShell Cladding + VehicleShell Angled Stripes + Surface-Projected Bolts
# ---------------------------------------------------------------------------
block testPressedShellAndProjectedBolts:
  # A) Heavily tapered hull through `cladPoseTable` — assert EVERY bolt sits within 2 mm of surface!
  const taperRig = rigidAssembly(Tick(48000)):
    base "turret", size = vec3(0.84'f32, 0.56'f32, 0.84'f32), center = vec3(0'f32, 0.50'f32, 0'f32), mass = 0'f32

  var taperStyle = defaultRigCladStyle(redCoach, steelMat, darkMat, brassMat, chromeMat,
                                       hullKind = hkTaperedCap)
  taperStyle.taperScaleU = 0.46'f32 # Heavy 54% taper!
  taperStyle.taperScaleV = 0.48'f32
  taperStyle.addFacePanels = false
  taperStyle.addFasteners = true
  taperStyle.addCollars = false
  taperStyle.addStruts = false
  taperStyle.fastenerPitch = 0.16'f32

  var taperArt: Sculpture
  taperArt.cladPoseTable(root(), taperRig, [moveBy(0'f32, 0.50'f32, 0'f32)], taperStyle)

  var shellPiece: Piece
  var foundShell = false
  var boltCount = 0
  var maxBoltDist = 0'f32
  for p in taperArt.pieces:
    p.mesh.validate()
    if string(p.id).endsWith("_shell"):
      shellPiece = p
      foundShell = true
  doAssert foundShell
  for p in taperArt.pieces:
    if "_bolt_" in string(p.id):
      inc boltCount
      let boltOrigin = p.toWorld.translationPart
      let dist = pointToMeshWorldDist(boltOrigin, shellPiece)
      if dist > maxBoltDist: maxBoltDist = dist
      doAssert dist < 0.002'f32,
        "Floating bolt detected (" & string(p.id) & "): dist = " & $(dist * 1000'f32) & " mm"
  doAssert boltCount >= 20, "Expected >= 20 surface-projected bolts on tapered hull, got " & $boltCount

  # B) Pressed shell (`hkPressedShell`) cladding via `cladPoseTable` with surface-projected bolts!
  var pressStyle = defaultRigCladStyle(redCoach, steelMat, darkMat, brassMat, chromeMat,
                                       hullKind = hkPressedShell)
  pressStyle.addFacePanels = false
  pressStyle.addFasteners = true
  pressStyle.addCollars = false
  pressStyle.addStruts = false
  var pressArt: Sculpture
  pressArt.cladPoseTable(root(), taperRig, [moveBy(0'f32, 0.50'f32, 0'f32)], pressStyle)
  var pressShellPiece: Piece
  var foundPress = false
  var pressBolts = 0
  var maxPressBoltDist = 0'f32
  for p in pressArt.pieces:
    p.mesh.validate()
    if string(p.id).endsWith("_shell"):
      pressShellPiece = p
      foundPress = true
  doAssert foundPress
  for p in pressArt.pieces:
    if "_bolt_" in string(p.id):
      inc pressBolts
      let d = pointToMeshWorldDist(p.toWorld.translationPart, pressShellPiece)
      if d > maxPressBoltDist: maxPressBoltDist = d
      doAssert d < 0.002'f32, "Floating bolt on hkPressedShell: " & $(d * 1000'f32) & " mm"
  doAssert pressBolts >= 12

  # C) `vehicleShell` with `hkPressedShell`, `angledStripes` on `LiveryBand`, and `clippedDecal`!
  const shellRig = rigidAssembly(Tick(48000)):
    base "chassis", size = vec3(1.20'f32, 0.40'f32, 2.00'f32), center = vec3(0'f32, 0.50'f32, 0'f32), mass = 0'f32
  let diagStripe = @[angledStripePoly(0.0'f32, 0.50'f32, 1.5'f32, 0.09'f32, 22'f32)[0],
                     angledStripePoly(0.0'f32, 0.50'f32, 1.5'f32, 0.09'f32, 22'f32)[1],
                     angledStripePoly(0.0'f32, 0.50'f32, 1.5'f32, 0.09'f32, 22'f32)[2],
                     angledStripePoly(0.0'f32, 0.50'f32, 1.5'f32, 0.09'f32, 22'f32)[3]]
  let envBox = makeBox([0'f32, 0.50'f32, 0'f32], [1.40'f32, 0.60'f32, 2.20'f32], "env")
  let vShell = vehicleShell("pressed_gt", envBox):
    livery(0.0'f32, 0.0'f32, stripeMat, thickness = 0.0025'f32,
           faces = {facePosX, faceNegX}, angledStripes = @[diagStripe])
    clippedDecal(diagStripe, chromeMat, thickness = 0.002'f32, normalOffset = 0.001'f32,
                 faces = {facePosY})
    zone("front_cowling", makeBox([0'f32, 0.50'f32, 0.52'f32], [1.20'f32, 0.44'f32, 0.96'f32]),
         "chassis", redCoach, hullKind = hkPressedShell, taperFace = facePosY,
         taperScaleU = 0.72'f32, taperScaleV = 0.88'f32,
         addFasteners = true, fastenerFace = facePosX)
    zone("rear_cowling", makeBox([0'f32, 0.50'f32, -0.52'f32], [1.20'f32, 0.44'f32, 0.96'f32]),
         "chassis", redCoach, hullKind = hkTaperedCap, taperFace = facePosY,
         taperScaleU = 0.52'f32, taperScaleV = 0.52'f32,
         addFasteners = true, fastenerFace = facePosX)
  var vArt: Sculpture
  let tagged = vArt.emitVehicleShell(root(), vShell, shellRig, [moveBy(0'f32, 0.50'f32, 0'f32)], Tick(0))
  doAssert tagged.len == 2
  var vLiveryClips, vDecalClips, vBolts = 0
  for p in vArt.pieces:
    p.mesh.validate()
    let id = string(p.id)
    if "_livery_" in id: inc vLiveryClips
    if "_decal_" in id: inc vDecalClips
    if "_bolt_" in id: inc vBolts
  doAssert vLiveryClips >= 2 and vDecalClips >= 1 and vBolts >= 8

  echo "PASS hkPressedShell & surface-projected bolts (maxTaperDist=",
       maxBoltDist * 1000'f32, " mm, maxPressDist=", maxPressBoltDist * 1000'f32, " mm)"

# ---------------------------------------------------------------------------
# 6. Flipped Boot-Strut Underground Guard (`minY >= -0.001`)
# ---------------------------------------------------------------------------
block testBootStrutUndergroundGuard:
  # Reproduce APEX-GT flipped boot joint: in vehicle rest pose, `leg` and `boot` are hinged
  # along `faceNegZ, faceNegY` so `buildRigEnvelopes` places the actuator lug on `boot`'s
  # `local +Y` face. When `leg` swings 90 deg down and `boot` rotates 180 deg onto the floor,
  # that `local +Y` face becomes the bottom sole at `y = 0` pointing straight down (`normal.y = -1`)!
  const apexLikeRig = rigidAssembly(Tick(48000)):
    base "chassis", size = vec3(0.56'f32, 0.20'f32, 0.54'f32), center = vec3(0'f32, 0.34'f32, -0.10'f32), mass = 0'f32
    hinged "chassis", "leg", faceNegZ, faceNegY, size = vec3(0.28'f32, 0.22'f32, 1.10'f32), mass = 56'f32, gap = 0.025'f32
    hinged "leg", "boot", faceNegZ, faceNegY, size = vec3(0.32'f32, 0.20'f32, 0.36'f32), mass = 26'f32, gap = 0.025'f32

  # Leg pitched -90 deg (vertical), boot pitched 180 deg so its local +Y sole rests at y = 0.0!
  let flippedPoses = [
    moveBy(0'f32, 1.40'f32, 0'f32),
    moveBy(0'f32, 0.72'f32, 0'f32) * pitch(radians(-float32(PI) * 0.5'f32)),
    moveBy(0'f32, 0.10'f32, 0.08'f32) * pitch(radians(float32(PI)))
  ]

  # Confirm the raw boot strut lug really sits under the sole (y < 0.05, normal.y < -0.5)
  let (_, rawStruts) = rigEnvelopes(apexLikeRig)
  var sawRawBootLugUnderSole = false
  for st in rawStruts:
    if st.load == "boot":
      let ib = apexLikeRig.partIndex("boot")
      let wb = posePoint(flippedPoses[ib], st.loadLug.fromSg)
      let wn = unit(poseDir(flippedPoses[ib], vec3(0'f32, 1'f32, 0'f32)))
      if isUnderSoleMount(wb, wn):
        sawRawBootLugUnderSole = true
  doAssert sawRawBootLugUnderSole, "Fixture must place boot strut lug under the flipped sole"

  var flippedStyle = defaultRigCladStyle(redCoach, steelMat, darkMat, brassMat, chromeMat,
                                         hullKind = hkBeveledBox)
  flippedStyle.addStruts = true
  flippedStyle.addHoses = true
  flippedStyle.addCollars = true
  flippedStyle.addFacePanels = true
  flippedStyle.addFasteners = true

  var flippedArt: Sculpture
  flippedArt.cladPoseTable(root(), apexLikeRig, flippedPoses, flippedStyle)

  var flippedMinY = Inf.float32
  var hasLegStrut = false
  var hasBootStrut = false
  for p in flippedArt.pieces:
    p.mesh.validate()
    let id = string(p.id)
    if "/strut_" in id and "_leg/" in id: hasLegStrut = true
    if "/strut_" in id and "_boot/" in id: hasBootStrut = true
    let yb = pieceWorldYBounds(p)
    if yb.minY < flippedMinY: flippedMinY = yb.minY

  doAssert flippedMinY >= -0.001'f32,
    "Flipped APEX-GT boot poked underground: flippedMinY = " & $flippedMinY & " m"
  doAssert hasLegStrut, "Upper chassis->leg strut above ground should still be emitted"
  doAssert not hasBootStrut, "Flipped under-sole leg->boot strut near y = 0 must be skipped"

  echo "PASS under-sole boot strut guard (flippedMinY=", flippedMinY, " m)"

# ---------------------------------------------------------------------------
# 7. auditMassHierarchy & hingeDirectionSummary Guardrails
# ---------------------------------------------------------------------------
block testGuardrails:
  # Clean descending mass hierarchy (static base mass 0 -> 50 -> 25 -> 12): 0 issues!
  const goodRig = rigidAssembly(Tick(48000)):
    maxMassRatio = 1.25
    base "chassis", size = vec3(0.6'f32, 0.2'f32, 0.6'f32), center = vec3(0'f32, 0.5'f32, 0'f32), mass = 0'f32
    hinged "chassis", "thigh", faceNegY, faceNegZ, size = vec3(0.2'f32, 0.4'f32, 0.2'f32), mass = 50'f32
    hinged "thigh", "shin", faceNegY, faceNegZ, size = vec3(0.18'f32, 0.4'f32, 0.18'f32), mass = 25'f32
    hinged "shin", "foot", faceNegY, facePosZ, size = vec3(0.22'f32, 0.12'f32, 0.30'f32), mass = 12'f32

  static:
    doAssert auditMassHierarchy(goodRig).len == 0

  # Unbalanced rig: child boot (28 kg) outweighs dynamic parent shin (12 kg), ratio = 2.33 > 1.25!
  const unbalancedRig = rigidAssembly(Tick(48000)):
    base "chassis", size = vec3(0.6'f32, 0.2'f32, 0.6'f32), center = vec3(0'f32, 0.5'f32, 0'f32), mass = 0'f32
    hinged "chassis", "shin", faceNegY, faceNegZ, size = vec3(0.18'f32, 0.4'f32, 0.18'f32), mass = 12'f32
    hinged "shin", "boot", faceNegY, facePosZ, size = vec3(0.22'f32, 0.12'f32, 0.30'f32), mass = 28'f32

  let issues = auditMassHierarchy(unbalancedRig, maxChildToParentRatio = 1.25'f32)
  doAssert issues.len == 1, "Expected 1 mass hierarchy issue, got " & $issues.len
  doAssert issues[0].parent == "shin" and issues[0].child == "boot"
  doAssert abs(issues[0].ratio - (28'f32 / 12'f32)) < 1e-4'f32
  doAssert "shin" in issues[0].message and "boot" in issues[0].message

  # Compile-time guardrail inside `rigidAssembly` rejects unbalanced mass when `maxMassRatio` is set!
  static:
    doAssert not compiles(block:
      const badMassRig = rigidAssembly(Tick(48000)):
        maxMassRatio = 1.25
        base "chassis", size = vec3(0.6'f32, 0.2'f32, 0.6'f32), center = vec3(0'f32, 0.5'f32, 0'f32), mass = 0'f32
        hinged "chassis", "shin", faceNegY, faceNegZ, size = vec3(0.18'f32, 0.4'f32, 0.18'f32), mass = 12'f32
        hinged "shin", "boot", faceNegY, facePosZ, size = vec3(0.22'f32, 0.12'f32, 0.30'f32), mass = 28'f32
      discard badMassRig
    )

  # `hingeDirectionSummary`: check all 24 orthogonal (face, edge) pairs + reject parallel pairs!
  var checkedOrthogonal = 0
  for face in FaceDir:
    for edge in FaceDir:
      if faceAxisIndex(face) == faceAxisIndex(edge):
        var raised = false
        try:
          discard hingeDirectionSummary(face, edge)
        except ValueError:
          raised = true
        doAssert raised, "Parallel face/edge must raise ValueError"
      else:
        let summary = hingeDirectionSummary(face, edge)
        inc checkedOrthogonal
        doAssert abs(length(summary.axis) - 1'f32) < 1e-5'f32
        doAssert summary.positiveSwingsOutward,
          "Expected +angle to swing outward for (" & $face & ", " & $edge & ")"
  doAssert checkedOrthogonal == 24

  # Verify specific well-known axes match `hingedAttachment` exactly
  let wingSummary = hingeDirectionSummary(facePosX, facePosY)
  doAssert length(wingSummary.axis - vec3(0'f32, 0'f32, 1'f32)) < 1e-5'f32
  doAssert wingSummary.positiveSwingsOutward
  let torsoSummary = hingeDirectionSummary(facePosZ, facePosY)
  doAssert length(torsoSummary.axis - vec3(-1'f32, 0'f32, 0'f32)) < 1e-5'f32
  doAssert torsoSummary.positiveSwingsOutward

echo "PASS auditMassHierarchy & hingeDirectionSummary"

# ---------------------------------------------------------------------------
# 8. Breakwater Craft Foundry (`CaseworkKind`, `caseworkMesh`, `emitCasework`, `emitDial`, `emitBeam`)
# ---------------------------------------------------------------------------
block testCraftFoundry:
  # Verify all 5 CaseworkKind pre-normalized meshes validate and fit within ~[-0.5, 0.5]
  for kind in CaseworkKind:
    let m = caseworkMesh(kind)
    m.validate()
    doAssert m.vertices.len >= 16 and m.triangles.len >= 12,
      "caseworkMesh(" & $kind & ") unexpectedly sparse"
    var lo = vec3(Inf.float32, Inf.float32, Inf.float32)
    var hi = vec3(-Inf.float32, -Inf.float32, -Inf.float32)
    for v in m.vertices:
      let q = v.rawVec3
      for k in 0 .. 2:
        lo[k] = min(lo[k], q[k])
        hi[k] = max(hi[k], q[k])
    # Normalized X/Z span [-0.5, 0.5] (Y may crown slightly from pressProfile)
    doAssert abs(lo[0] - (-0.5'f32)) < 0.05'f32 and abs(hi[0] - 0.5'f32) < 0.05'f32,
      "caseworkMesh(" & $kind & ") X bounds out of normalized range: " & $lo[0] & ".." & $hi[0]
    doAssert abs(lo[2] - (-0.5'f32)) < 0.05'f32 and abs(hi[2] - 0.5'f32) < 0.05'f32,
      "caseworkMesh(" & $kind & ") Z bounds out of normalized range: " & $lo[2] & ".." & $hi[2]

  var art: Sculpture
  let scales = [
    vec3(0.60'f32, 0.40'f32, 0.06'f32),
    vec3(0.50'f32, 0.30'f32, 0.80'f32),
    vec3(0.72'f32, 0.24'f32, 0.90'f32),
    vec3(0.45'f32, 0.32'f32, 0.62'f32),
    vec3(0.36'f32, 0.28'f32, 0.48'f32),
  ]
  for kind in CaseworkKind:
    let idx = ord(kind)
    art.emitCasework(root(), "armor_" & $kind, kind,
                     moveBy(float32(idx) * 1.2'f32, 0.6'f32, 0'f32),
                     scales[idx], redCoach)

  # emitDial: chamfered drum of radius 0.14 m, axial thickness 0.05 m along +Z
  art.emitDial(root(), "hub_dial", moveBy(0'f32, 0.8'f32, 0.3'f32),
               radius = 0.14'f32, height = 0.05'f32, finish = brassMat)

  # emitBeam: diagonal structural beam spanning exact moving sockets a -> b
  let sockA = vec3(-0.35'f32, 0.20'f32, -0.10'f32)
  let sockB = vec3( 0.45'f32, 0.80'f32,  0.30'f32)
  let expectedSpan = length(sockB - sockA)
  art.emitBeam(root(), "brace_beam", sockA, sockB,
               width = 0.06'f32, height = 0.04'f32, finish = steelMat)

  # Also test detailPass declarative directives for casework / dial / beam
  detailPass art, root():
    casework "dp_cowl", ckCowl, moveBy(0, 1.2, 0), vec3(0.4, 0.2, 0.5), redCoach
    dial "dp_dial", moveBy(0, 1.2, 0.3), 0.09'f32, 0.03'f32, chromeMat
    beam "dp_beam", vec3(0, 0.1, 0), vec3(0, 0.9, 0), 0.05'f32, 0.05'f32, steelMat

  # 5 casework + 1 dial + 1 beam + 3 detailPass = 10 pieces
  doAssert art.pieces.len == 10, "Expected 10 craft foundry pieces, got " & $art.pieces.len
  for p in art.pieces:
    p.mesh.validate()

  # Check emitDial bounds (diameter = 0.28 m in X/Y, thickness = 0.05 m in Z)
  var dialLo = vec3(Inf.float32, Inf.float32, Inf.float32)
  var dialHi = vec3(-Inf.float32, -Inf.float32, -Inf.float32)
  for v in art.pieces[5].mesh.vertices:
    let wp = apply(art.pieces[5].toWorld, v).rawVec3
    for k in 0 .. 2:
      dialLo[k] = min(dialLo[k], wp[k])
      dialHi[k] = max(dialHi[k], wp[k])
  doAssert abs((dialHi[0] - dialLo[0]) - 0.28'f32) < 0.006'f32
  doAssert abs((dialHi[1] - dialLo[1]) - 0.28'f32) < 0.006'f32
  doAssert abs((dialHi[2] - dialLo[2]) - 0.05'f32) < 0.002'f32

  # Check emitBeam exact socket-to-socket projection length along unit(sockB - sockA)
  let beamAxis = unit(sockB - sockA)
  var minProj = Inf.float32
  var maxProj = -Inf.float32
  for v in art.pieces[6].mesh.vertices:
    let wp = apply(art.pieces[6].toWorld, v).rawVec3
    let proj = dot(wp - sockA, beamAxis)
    if proj < minProj: minProj = proj
    if proj > maxProj: maxProj = proj
  doAssert abs(minProj) < 1e-3'f32, "Beam start should anchor at sockA, got " & $minProj
  doAssert abs(maxProj - expectedSpan) < 1e-3'f32,
    "Beam end should anchor at sockB (" & $expectedSpan & "), got " & $maxProj

echo "PASS CaseworkKind, caseworkMesh, emitCasework, emitDial & emitBeam"
echo "PASS mech_kit"
