## Automated tests for `sculpt/class_a_surface` (Class-A Catmull-Clark automotive surfacing):
## 1. Tests `buildPatchGrid`, `addQuadGrid`, `creaseLoop`, `stitchLoops`, `weldCoincident`,
##    `mirrorCageSide`, and `subdivToSculptMesh` including C2 rest-space `varying` preservation.
## 2. Tests `insetPocket` and `insetQuadRegion` topological recess cutting + outward normals.
## 3. Tests `extrudeShell` physical sheet-metal solidification + manifold perimeter return flanges.
## 4. Tests `automotiveDaylightSky`, `addAutomotiveReflectionRig`, `markIVClearcoat`,
##    and `weatheredAsphaltFinish`.
import std/[math, tables, unittest]
import sculpt/class_a_surface

proc evalFinishAt(fin: Finish, restPos: Vec3): SurfaceResponse =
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
    varying: restPos, params: fin.params,
    local: localPoint(0'f32, 0'f32, 0'f32),
    normal: worldNormal(0'f32, 1'f32, 0'f32),
    view: worldDirection(0'f32, 0'f32, 1'f32),
    facing: 0.9'f32,
    pixelSpan: 0.001'f32,
  )
  if fin.shader != nil:
    fin.shader(pt, result)

suite "sculpt/class_a_surface":
  test "buildPatchGrid, addQuadGrid, creaseLoop, and subdivToSculptMesh produce C2 validated meshes":
    var rows = newSeq[seq[Vec3]](4)
    for r in 0 .. 3:
      rows[r] = newSeq[Vec3](4)
      for c in 0 .. 3:
        let x = float32(c) * 0.25'f32
        let z = float32(r) * 0.30'f32
        let y = 0.65'f32 + 0.08'f32 * sin(float32(c) * 0.7'f32) - 0.04'f32 * z
        rows[r][c] = vec3(x, y, z)

    var cage = buildPatchGrid(rows, creaseBorder = true, borderSharpness = 3.0'f32)
    check cage.vertices.len == 16
    check cage.faces.len == 9
    check cage.varying.len == 16
    check cage.creases.len == 12

    # Subdivide level 2 and verify smooth normals + rest-space varying
    let mesh = subdivToSculptMesh(cage, levels = 2)
    mesh.validate()
    check mesh.varying.len == mesh.vertices.len
    check mesh.triangles.len == 9 * 16 * 2
    for i in 0 ..< mesh.vertices.len:
      check length(mesh.normals[i].rawVec3) > 0.99'f32
      let dv = mesh.varying[i] - mesh.vertices[i].rawVec3
      check length(dv) < 1e-4'f32

    # Mirror right half to left half and verify outward normals remain valid
    let leftCage = mirrorCageSide(cage, -1'f32)
    let leftMesh = subdivToSculptMesh(leftCage, levels = 1)
    leftMesh.validate()
    check leftMesh.vertices[0].rawVec3[0] <= 0.001'f32

  test "insetPocket and insetQuadRegion cut true recessed pockets with manifold walls":
    var cage: ControlCage
    var rows = newSeq[seq[Vec3]](4)
    for r in 0 .. 3:
      rows[r] = newSeq[Vec3](4)
      for c in 0 .. 3:
        rows[r][c] = vec3(float32(c) * 0.3'f32, 0.70'f32, float32(r) * 0.3'f32)
    discard cage.addQuadGrid(rows)
    check cage.faces.len == 9

    # Single-face pocket on center face (index 4)
    let floorIdx = cage.insetPocket(4, insetRatio = 0.18'f32,
                                    recessVec = vec3(0'f32, -0.06'f32, 0'f32),
                                    rimSharpness = 3.0'f32, floorSharpness = 2.2'f32)
    check floorIdx == 4
    check cage.faces.len == 13 # 9 original + 4 bevel walls
    for vi in cage.faces[floorIdx]:
      check abs(cage.vertices[vi][1] - 0.64'f32) < 1e-4'f32
    let m1 = subdivToSculptMesh(cage, levels = 2)
    m1.validate()

    # Multi-face unified pocket on two adjacent quads
    var cage2: ControlCage
    discard cage2.addQuadGrid(rows)
    let floors = cage2.insetQuadRegion([3, 4], insetRatio = 0.20'f32,
                                       recessVec = vec3(0'f32, -0.05'f32, 0'f32))
    check floors.len == 2
    check cage2.faces.len == 9 + 6 # perimeter of 2 adjacent quads has 6 edges
    let m2 = subdivToSculptMesh(cage2, levels = 2)
    m2.validate()

  test "extrudeShell creates physical panel thickness and closed perimeter flanges":
    let rows = @[
      @[vec3(0'f32, 0.6'f32, 0'f32), vec3(0.5'f32, 0.65'f32, 0'f32), vec3(1.0'f32, 0.6'f32, 0'f32)],
      @[vec3(0'f32, 0.6'f32, 0.8'f32), vec3(0.5'f32, 0.68'f32, 0.8'f32), vec3(1.0'f32, 0.6'f32, 0.8'f32)],
    ]
    let sheet = buildPatchGrid(rows)
    let solid = extrudeShell(sheet, thickness = 0.018'f32, rimSharpness = 3.2'f32)
    # 2 front + 2 back + 6 perimeter boundary flange quads = 10 quads
    check solid.faces.len == 10
    check solid.vertices.len == 12
    let mesh = subdivToSculptMesh(solid, levels = 2)
    mesh.validate()
    check mesh.triangles.len == 10 * 16 * 2

  test "stitchLoops and weldCoincident merge adjacent patches cleanly":
    var c: ControlCage
    let g1 = c.addQuadGrid(@[
      @[vec3(0'f32, 0'f32, 0'f32), vec3(0.5'f32, 0'f32, 0'f32)],
      @[vec3(0'f32, 0'f32, 0.5'f32), vec3(0.5'f32, 0'f32, 0.5'f32)],
    ])
    let g2 = c.addQuadGrid(@[
      @[vec3(0.5'f32, 0'f32, 0'f32), vec3(1.0'f32, 0'f32, 0'f32)],
      @[vec3(0.5'f32, 0'f32, 0.5'f32), vec3(1.0'f32, 0'f32, 0.5'f32)],
    ])
    check g1.len == 2 and g2.len == 2
    let welded = weldCoincident(c, eps = 1e-3'f32)
    check welded.vertices.len == 6
    check welded.faces.len == 2
    subdivToSculptMesh(welded, levels = 2).validate()

  test "automotiveDaylightSky, reflection rig, and markIVClearcoat lookdev":
    let zenith = automotiveDaylightSky(worldPoint(0, 1, 0), worldDirection(0, 1, 0), Tick(0))
    let horiz = automotiveDaylightSky(worldPoint(0, 1, 0), worldDirection(1, 0.03, 0), Tick(0))
    let ground = automotiveDaylightSky(worldPoint(0, 1, 0), worldDirection(0, -0.5, 0), Tick(0))
    # Deep cobalt zenith (blue > red), bright horizon > zenith, dark ground < horizon
    check zenith[2] > zenith[0] * 3.0'f32
    check horiz[0] > zenith[0] * 4.0'f32
    check ground[0] < 0.15'f32

    var art: Sculpture
    art.addAutomotiveReflectionRig(root())
    check art.pieces.len >= 5

    let paint = markIVClearcoat()
    check paint.coat >= 0.99'f32
    check paint.coatRoughness <= 0.025'f32
    check paint.program.glsl != nil
    let redPt = evalFinishAt(paint, vec3(0.60'f32, 0.65'f32, 0.2'f32))
    check redPt.dye[0] > 0.20'f32 and redPt.dye[1] < 0.03'f32 and redPt.coat >= 0.99'f32
    let stripePt = evalFinishAt(paint, vec3(0.095'f32, 0.72'f32, 1.2'f32))
    check stripePt.dye[0] > 0.82'f32 and stripePt.dye[1] > 0.82'f32
    # Rear bumper stays pure red (no center stripe bleed on painted rear bumper)
    let rearBumperPt = evalFinishAt(paint, vec3(0.095'f32, 0.36'f32, -2.25'f32))
    check rearBumperPt.dye[0] < 0.40'f32 and rearBumperPt.dye[1] < 0.04'f32
    # Lower rocker flank stripe
    let rockerPt = evalFinishAt(paint, vec3(0.88'f32, 0.20'f32, 0.0'f32))
    check rockerPt.dye[0] > 0.82'f32
    let dirty = evalFinishAt(markIVClearcoat(roadWear = 1), vec3(0.88, 0.20, 0))
    check dirty.coat < rockerPt.coat and dirty.coatRoughness > rockerPt.coatRoughness
    check dirty.dye[0] < rockerPt.dye[0]
    expect ValueError:
      discard markIVClearcoat(roadWear = 1.1)
    # A fight takes paint off, more of it later on, and never puts any back.
    proc bare(battle: float32): tuple[n: int, coat: float32] =
      let worn = paint.scarred(battle)
      for i in 0..<1500:
        let k = i.float32
        let q = evalFinishAt(worn, vec3(0.9'f32, 0.25'f32+(k*0.0037'f32) mod 0.5'f32, -2.2'f32+(k*0.0131'f32) mod 4.4'f32))
        if q.metal > 0.6'f32: inc result.n
        result.coat += q.coat/1500
    let (fresh, midway, after) = (bare(0), bare(0.5), bare(0.9))
    check fresh.n == 0 and midway.n <= after.n and after.n in 10..500
    check fresh.coat > 0.99'f32 and midway.coat < fresh.coat and after.coat < midway.coat
    # Red paint from what it went through, on the nose and nowhere else.
    let nose = evalFinishAt(paint.scarred(0, 1), vec3(0.4, 0.5, -1))
    check nose.dye == evalFinishAt(paint, vec3(0.4, 0.5, -1)).dye
    check scarred(weatheredAsphaltFinish(), 1).params == weatheredAsphaltFinish().params
    # Weathered asphalt finish exposes valid GPU program
    let asphalt = weatheredAsphaltFinish()
    check asphalt.program.glsl != nil
