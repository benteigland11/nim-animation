import std/[unittest, math]
import strain_displacement_lib

suite "Cauchy Mesh Strain & Adaptive Micro-Displacement":
  test "unstrained mesh yields zero compression and zero stretch":
    let verts = @[
      [0.0'f32, 0.0'f32, 0.0'f32],
      [1.0'f32, 0.0'f32, 0.0'f32],
      [0.0'f32, 1.0'f32, 0.0'f32],
    ]
    let tris = @[[0'i32, 1'i32, 2'i32]]
    let st = computeMeshStrain(verts, verts, tris)
    for s in st:
      check s.compression < 1e-6'f32
      check s.stretch < 1e-6'f32
      check abs(s.meanRatio - 1.0'f32) < 1e-6'f32

  test "stretched mesh drives hemoglobin blanching and compressed mesh deepens wrinkles":
    let rest = @[
      [0.0'f32, 0.0'f32, 0.0'f32],
      [1.0'f32, 0.0'f32, 0.0'f32],
      [0.0'f32, 1.0'f32, 0.0'f32],
    ]
    let stretched = @[
      [0.0'f32, 0.0'f32, 0.0'f32],
      [1.18'f32, 0.0'f32, 0.0'f32],
      [0.0'f32, 1.0'f32, 0.0'f32],
    ]
    let compressed = @[
      [0.0'f32, 0.0'f32, 0.0'f32],
      [0.84'f32, 0.0'f32, 0.0'f32],
      [0.0'f32, 1.0'f32, 0.0'f32],
    ]
    let tris = @[[0'i32, 1'i32, 2'i32]]
    let sStretch = computeMeshStrain(rest, stretched, tris)
    let sComp = computeMeshStrain(rest, compressed, tris)
    check sStretch[0].stretch > 0.8'f32
    check sComp[0].compression > 0.7'f32

    let baseBio = livingSkinResponse(0.04'f32, 0.45'f32, VertexStrain())
    let tautBio = livingSkinResponse(0.04'f32, 0.45'f32, sStretch[0])
    let foldBio = livingSkinResponse(0.04'f32, 0.45'f32, sComp[0])
    check tautBio.hemoglobin < baseBio.hemoglobin * 0.65'f32 # visible knuckle blanching!
    check tautBio.roughness < baseBio.roughness
    check foldBio.wrinkleHeightM < -0.0003'f32 # compression deepens micro-wrinkle!

  test "view-adaptive micro-displacement refines and displaces real geometric silhouette":
    let verts = @[
      [-0.1'f32, 0.0'f32, -0.1'f32],
      [ 0.1'f32, 0.0'f32, -0.1'f32],
      [ 0.1'f32, 0.0'f32,  0.1'f32],
      [-0.1'f32, 0.0'f32,  0.1'f32],
    ]
    let norms = @[
      [0.0'f32, 1.0'f32, 0.0'f32],
      [0.0'f32, 1.0'f32, 0.0'f32],
      [0.0'f32, 1.0'f32, 0.0'f32],
      [0.0'f32, 1.0'f32, 0.0'f32],
    ]
    let uvs = @[[0.0'f32, 0.0'f32], [1.0'f32, 0.0'f32], [1.0'f32, 1.0'f32], [0.0'f32, 1.0'f32]]
    let tris = @[[0'i32, 1'i32, 2'i32], [0'i32, 2'i32, 3'i32]]
    let hf: HeightCallback = proc(p, n: Vec3f, uv: Uv2): float32 {.raises: [].} =
      0.006'f32 * sin(p[0] * 60.0'f32) * cos(p[2] * 60.0'f32)
    let dm = displaceAdaptive(verts, norms, uvs, tris, hf, eyePos = [0.0'f32, 0.08'f32, 0.4'f32],
                              maxEdgeAt1m = 0.025'f32, maxLevels = 3)
    check dm.triangles.len > tris.len * 8
    var maxY = -1.0'f32
    var minY = 1.0'f32
    for v in dm.vertices:
      if v[1] > maxY: maxY = v[1]
      if v[1] < minY: minY = v[1]
    check (maxY - minY) > 0.008'f32 # genuine silhouette height displacement!

suite "Directional strain in the reference frame":
  let a:Vec3f=[0'f32,0,0]
  let x:Vec3f=[1'f32,0,0]
  let y:Vec3f=[0'f32,1,0]
  let z:Vec3f=[0'f32,0,1]
  let tri=[[0'i32,1,2]]
  test "rigid rotation, translation and a change of winding":
    let m=surfaceMetrics([a,x,y],[x,[1'f32,0,1],[1'f32,1,0]],[[0'i32,2,1]])
    for v in [x,y,z]:check abs(m[1].directionalStrain(v))<1e-6
  test "simultaneous shortening and lengthening on different axes":
    let m=surfaceMetrics([a,x,y],[a,[0.8'f32,0,0],[0'f32,1.3,0]],tri)
    let t=interpolateMetric(m[0],m[1],m[2],0.35,0.45)
    check abs(t.directionalStrain(x)+0.2)<1e-6
    check abs(t.directionalStrain(y)-0.3)<1e-6
    check t.directionalStrain(z)==0
    check t.directionalStrain(a)==0
    check abs(t.directionalStrain([1'f32,1,0])+1-sqrt(1.165))<1e-6
  test "skewed rest triangle and shear distinguish the diagonals":
    let m=surfaceMetrics([a,x,[0.5'f32,1,0]],[a,x,[1'f32,1,0]],tri)
    check m[0].directionalStrain([1'f32,1,0])>0
    check m[0].directionalStrain([1'f32,-1,0])<0
    check m[0].directionalStrain(x)==m[0].directionalStrain([-3'f32,0,0])
  test "invalid topology and singular triangles":
    check surfaceMetrics([a,a,a],[x,y,z],tri)[0]==default(StrainMetric)
    expect ValueError: discard surfaceMetrics([a,x],[a,x,y],tri)
    expect ValueError: discard surfaceMetrics([a,x],[a,x],tri)
    expect ValueError: discard surfaceMetrics([a,x,y],[a,x,[NaN.float32,0,0]],tri)
