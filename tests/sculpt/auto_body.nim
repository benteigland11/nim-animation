## Automated tests for `sculpt/auto_body` (Class-A Catmull-Clark automotive bodywork kit):
## 1. Validates every procedural & Catmull-Clark mesh (`buildCurvedShell`, `buildWheelArchFender`,
##    `buildTireMesh`, `buildTireTreadMesh`, `buildSpokeRimMesh`, `buildBrakeAssembly`,
##    `buildDiffuserMesh`, `buildHoneycombGrilleMesh`, and full Class-A `emitFordGtVehicle`)
##    against Sculpt's `Mesh.validate()`.
## 2. Verifies exact `y_min == 0.0` tire grounding (< 0.5 mm) across all 4 wheels and
##    Breakwater-grade triangle density (>= 140k tris on full Ford GT).
## 3. Verifies all 10 modular per-panel subassembly emitters independently (including signed
##    rest-space `varying` across X=0 for razor-sharp center pinstripes).
## 4. Verifies `leMansRedPaint` / `markIVClearcoat` mirror-sharp Mark IV crimson (`coat = 1.0`,
##    `coatRoughness <= 0.025`), twin pearl-white Le Mans stripes, solid-red rear bumper,
##    and pin-bordered white lower rocker stripe via `p.varying`.
import std/[math, strutils, unittest]
import sculpt/auto_body

proc evalPaintAt(fin: Finish, restPos: Vec3): SurfaceResponse =
  result = SurfaceResponse(
    dye: fin.base,
    emission: fin.glow,
    opacity: 1'f32 - fin.transmission,
    roughness: fin.roughness,
    metal: fin.metal,
    coat: fin.coat,
    coatRoughness: fin.coatRoughness,
    sheen: fin.sheen,
    sss: fin.sss,
    sssRadius: fin.sssRadius,
    normal: worldNormal(0'f32, 1'f32, 0'f32),
  )
  let pt = ShadingPoint(
    position: worldPoint(restPos[0], restPos[1], restPos[2]),
    varying: restPos,
    local: localPoint(0'f32, 0'f32, 0'f32), # deliberately offset to prove `p.varying` drives stripes!
    normal: worldNormal(0'f32, 1'f32, 0'f32),
    view: worldDirection(0'f32, 0'f32, 1'f32),
    facing: 0.85'f32,
    pixelSpan: 0.001'f32,
  )
  if fin.shader != nil:
    fin.shader(pt, result)

suite "sculpt/auto_body":
  test "all procedural auto_body meshes validate and carry restPos in varying":
    let stations = [
      BodySection(z: -1.5'f32, yBottom: 0.16'f32, yTop: 0.80'f32, halfWidth: 0.90'f32,
                  crownY: 0.06'f32, tumblehome: 0.14'f32, lowerPinch: 0.10'f32, cornerRound: 0.55'f32),
      BodySection(z: 1.5'f32, yBottom: 0.14'f32, yTop: 0.54'f32, halfWidth: 0.86'f32,
                  crownY: 0.05'f32, tumblehome: 0.16'f32, lowerPinch: 0.14'f32, cornerRound: 0.62'f32),
    ]
    let shell = toSculptAutoMesh(buildCurvedShell(stations))
    shell.validate()
    check shell.varying.len == shell.vertices.len

    let fender = toSculptAutoMesh(buildWheelArchFender([0.81'f32, 0.34'f32, 1.36'f32], frontDrop = 0.22'f32))
    fender.validate()
    check fender.varying.len == fender.vertices.len

    toSculptAutoMesh(buildTireMesh(outerR = 0.334'f32, innerR = 0.232'f32, width = 0.245'f32)).validate()
    toSculptAutoMesh(buildTireTreadMesh(outerR = 0.334'f32, width = 0.245'f32, blockCount = 60)).validate()
    toSculptAutoMesh(buildSpokeRimMesh(rimR = 0.232'f32, hubR = 0.062'f32, width = 0.23'f32)).validate()
    let brakes = buildBrakeAssembly(rotorR = 0.175'f32, width = 0.23'f32, caliperSpanDeg = 54'f32, sideSign = 1'f32)
    toSculptAutoMesh(brakes.rotor).validate()
    toSculptAutoMesh(brakes.caliper).validate()
    toSculptAutoMesh(buildDiffuserMesh()).validate()
    toSculptAutoMesh(buildHoneycombGrilleMesh()).validate()

  test "mirrored trimmed panels keep outward normals and rest-space paint":
    let left = bodySkin(4,3,proc(u,v:float32):Point[Local] =
      localPoint(-u,v,2),reverse=true)
    let right = bodySkin(4,3,proc(u,v:float32):Point[Local] =
      localPoint(u,v,2))
    for panel in [left,right]:
      panel.validate()
      check panel.varying.len == panel.vertices.len
      for i,v in panel.vertices:
        check panel.varying[i] == v.rawVec3
        check panel.normals[i].rawVec3[2] > 0.99

  test "rear lamps ride the fascia, bumper has a second slide, wheel arch stays put":
    var body, unfolded:Sculpture
    body.emitFordGtRearQuarter(root(),1)
    unfolded.emitFordGtRearQuarter(root(),1,tailPose=moveBy(0,0.15,0),bumperPose=moveBy(0,0,0.08))
    var lamps,blades,arches=0
    for i,p in body.pieces:
      let id=p.id.string
      let q=unfolded.pieces[i]
      check q.id.string==id
      let delta=apply(q.toWorld,q.mesh.vertices[0]).rawVec3-apply(p.toWorld,p.mesh.vertices[0]).rawVec3
      if "/taillight/" in id:
        check length(delta-vec3(0,0.15,0))<0.00001
        inc lamps
      elif "/bumper/" in id:
        check length(delta-vec3(0,0.15,0.08))<0.00001
        inc blades
      elif id.endsWith("/rear_fender"):
        check length(delta)<0.00001
        inc arches
    check lamps>0 and blades>0 and arches==1
    for v in fordGtUnderpan().vertices: check v.rawVec3[2]<2.04

  test "Ford GT vehicle validates all pieces, reaches Breakwater density, and grounds all 4 tires at y = 0":
    let spec = fordGtSpec()
    check abs(spec.lengthM - 4.64'f32) < 1e-4'f32
    check abs(spec.widthM - 1.95'f32) < 1e-4'f32
    check abs(spec.heightM - 1.12'f32) < 1e-4'f32

    var art: Sculpture
    art.emitFordGtVehicle(root())
    check art.pieces.len >= 200

    var tireCount = 0
    var totalTris = 0
    var vehicleMinY = 1e9'f32
    for piece in art.pieces:
      piece.mesh.validate()
      totalTris += piece.mesh.triangles.len
      var pieceMinY = 1e9'f32
      for v in piece.mesh.vertices:
        let wp = apply(piece.toWorld, v).rawVec3
        if wp[1] < pieceMinY: pieceMinY = wp[1]
        if wp[1] < vehicleMinY: vehicleMinY = wp[1]
      if piece.id.string.endsWith("/tire"):
        inc tireCount
        check abs(pieceMinY) < 0.0005'f32
    check tireCount == 4
    check abs(vehicleMinY) < 0.0005'f32
    check totalTris >= 140_000

    var openArt: Sculpture
    openArt.emitFordGtVehicle(root(), wheelAngleRad = 0.6'f32,
                              hoodOpenRad = 0.52'f32,
                              clamshellOpenRad = 0.65'f32,
                              doorOpenRad = 0.58'f32)
    check openArt.pieces.len == art.pieces.len

  test "all 10 per-panel Ford GT subassembly emitters build standalone valid meshes with rest varying":
    let red = leMansRedPaint()
    let trim = carbonTrimFinish()
    let glass = autoGlassFinish()
    let chrome = exhaustChromeFinish()

    var sub: Sculpture
    sub.emitFordGtNose(root(), red, trim)
    sub.emitFordGtHood(root(), red, trim)
    sub.emitFordGtCockpit(root(), trim)
    sub.emitFordGtGreenhouse(root(), red, trim, glass)
    sub.emitFordGtEngineBay(root(), trim)
    sub.emitFordGtClamshell(root(), red, trim, glass)
    for sgn in [-1'f32, 1'f32]:
      sub.emitFordGtFrontFender(root(), sgn, red, trim, glass)
      sub.emitFordGtDoor(root(), sgn, red, trim, glass)
      sub.emitFordGtRearQuarter(root(), sgn, red, trim, glass)
      sub.emitFordGtDiffuserHalf(root(), sgn, trim, chrome)
    check sub.pieces.len >= 120
    var varyingCount = 0
    for piece in sub.pieces:
      piece.mesh.validate()
      if piece.mesh.varying.len == piece.mesh.vertices.len:
        inc varyingCount
    check varyingCount >= 18

  test "leMansRedPaint renders deep Mark IV red, twin white Le Mans center stripes, and white rocker":
    let paint = leMansRedPaint(stripeHalfWidth = 0.145'f32, stripeGap = 0.045'f32, rockerYMax = 0.25'f32)
    check paint.program.glsl != nil
    check paint.program.host == paint.shader
    check paint.program.independentOfUV

    # 1. Center red pinstripe gap (deep Mark IV linear crimson!)
    let centerGap = evalPaintAt(paint, vec3(0.0'f32, 0.75'f32, 1.2'f32))
    check centerGap.dye[0] > 0.18'f32 and centerGap.dye[0] < 0.34'f32
    check centerGap.dye[1] < 0.05'f32
    check centerGap.dye[2] < 0.05'f32
    check centerGap.coat >= 0.95'f32
    check centerGap.sssRadius == vec3(0'f32, 0'f32, 0'f32)

    # 2. Starboard & port twin pearl-white Le Mans stripes
    for sgn in [-1'f32, 1'f32]:
      let stripe = evalPaintAt(paint, vec3(sgn * 0.095'f32, 0.75'f32, 1.2'f32))
      check stripe.dye[0] > 0.80'f32
      check stripe.dye[1] > 0.80'f32
      check stripe.dye[2] > 0.76'f32

    # 3. Painted red flank / fender outside stripes
    let flank = evalPaintAt(paint, vec3(0.60'f32, 0.65'f32, 0.2'f32))
    check flank.dye[0] > 0.18'f32 and flank.dye[0] < 0.34'f32
    check flank.dye[1] < 0.05'f32
    check flank.dye[2] < 0.05'f32

    # 4. White lower rocker band along side door sill
    let rocker = evalPaintAt(paint, vec3(0.88'f32, 0.20'f32, 0.0'f32))
    check rocker.dye[0] > 0.78'f32
    check rocker.dye[1] > 0.78'f32
    check rocker.dye[2] > 0.75'f32

    # 5. Solid Mark IV crimson rear painted bumper (no white stripe bleed on rear bumper!)
    let rearBumper = evalPaintAt(paint, vec3(0.095'f32, 0.37'f32, -2.26'f32))
    check rearBumper.dye[0] > 0.18'f32 and rearBumper.dye[0] < 0.36'f32
    check rearBumper.dye[1] < 0.05'f32
    check paint.coat >= 0.99'f32
    check paint.coatRoughness <= 0.025'f32

    # Verify companion dualSurface finishes expose GPU programs cleanly
    for fin in [autoSmokedGlassFinish(), tireRubberFinish(), tireTreadFinish(),
                forgedAlloyFinish(), caliperRedFinish(), carbonTrimFinish()]:
      check fin.program.glsl != nil
      check fin.program.host == fin.shader

suite "racing bend":
  test "tangents and wheel distances around both directions":
    for r in [-36'f32,36]:
      let bend=racingBend(r,90)
      let entry= -abs(r)*PI.float32/2
      check length(bend.roadFrame(0).translationPart)<0.00001
      check length(bend.roadFrame(entry).translationPart-vec3(r,0,-abs(r)))<0.0001
      for d in [entry,0'f32]:
        let p=bend.roadFrame(d).translationPart
        let l=bend.roadFrame(d-0.01).translationPart
        let h=bend.roadFrame(d+0.01).translationPart
        check length((h-p)-(p-l))<0.00003
      check abs(abs(bend.wheelRun(entry,1)-bend.wheelRun(entry,-1))-PI.float32)<0.0001
  test "reject zero radius":
    expect ValueError:discard racingBend(0,90)
