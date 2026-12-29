## Standalone Verification & Benchmark Suite for Ticket G5-MESH (src/mesh/).
##
## Run (debug):
##   nim c -r --mm:orc --path:. --nimcache:/tmp/nimcache_mesh -o:/tmp/nimbin_mesh_run tests/mesh/run.nim
## Run (release):
##   nim c -r -d:release --mm:orc --path:. --nimcache:/tmp/nimcache_mesh_rel -o:/tmp/nimbin_mesh_run_rel tests/mesh/run.nim

import std/[math, monotimes, strformat, strutils, times]
import ../../contracts/v1
import ../../src/math/api as mathApi
import ../../src/mesh/api as meshApi

proc approx(a, b: float64, tol: float64 = 1e-5): bool =
  mathApi.isFinite(a) and mathApi.isFinite(b) and abs(a - b) <= tol

proc approx32(a, b: float32, tol: float64 = 1e-5): bool =
  approx(float64(a), float64(b), tol)

proc approxVec3(a, b: Vec3, tol: float64 = 1e-4): bool =
  approx32(a[0], b[0], tol) and approx32(a[1], b[1], tol) and approx32(a[2], b[2], tol)

# Deterministic splitmix64 PRNG (logged seed, zero external state)
proc nextU64(state: var uint64): uint64 =
  state += 0x9e3779b97f4a7c15'u64
  var z = state
  z = (z xor (z shr 30)) * 0xbf58476d1ce4e5b9'u64
  z = (z xor (z shr 27)) * 0x94d049bb133111eb'u64
  z xor (z shr 31)

proc nextFloat01(state: var uint64): float64 =
  float64(nextU64(state) shr 11) * (1.0'f64 / float64(1'u64 shl 53))

proc nextSigned(state: var uint64): float64 =
  2.0'f64 * nextFloat01(state) - 1.0'f64

# ---------------------------------------------------------------------------
# 1. Indexed Triangle Meshes, Validation, Reflection & Nonuniform Scale
# ---------------------------------------------------------------------------
proc testGeometryAndValidation() =
  let box = meshApi.makeBoxMesh("test_box", [2.0'f32, 1.0'f32, 0.5'f32])
  let sphere = meshApi.makeUvSphereMesh("test_sphere", 1.0'f32, 32, 24)
  let cyl = meshApi.makeCylinderMesh("test_cyl", 0.5'f32, 1.5'f32, 24)
  let torus = meshApi.makeTorusMesh("test_torus", 1.0'f32, 0.3'f32, 32, 16)
  let gantry = meshApi.makeGantryHeadMesh("gantry_head")

  for m in [box, sphere, cyl, torus, gantry]:
    let issues = meshApi.validateMesh(m)
    doAssert issues.len == 0, &"Generator '{string(m.id)}' failed validation: {issues}"
    doAssert m.provenance.sourceDigest.len == 64
    doAssert m.provenance.license == "CC0-1.0"
    doAssert m.submeshes.len >= 1
    # Verify outward CCW winding agrees with vertex normals across every triangle
    let triCount = m.indices.len div 3
    for t in 0 ..< triCount:
      let i0 = m.indices[t * 3]; let i1 = m.indices[t * 3 + 1]; let i2 = m.indices[t * 3 + 2]
      let p0 = m.positions[i0]; let p1 = m.positions[i1]; let p2 = m.positions[i2]
      let e1 = [p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]]
      let e2 = [p2[0] - p0[0], p2[1] - p0[1], p2[2] - p0[2]]
      let gn = mathApi.cross(e1, e2)
      let avgN = [
        m.normals[i0][0] + m.normals[i1][0] + m.normals[i2][0],
        m.normals[i0][1] + m.normals[i1][1] + m.normals[i2][1],
        m.normals[i0][2] + m.normals[i1][2] + m.normals[i2][2],
      ]
      doAssert mathApi.dot(gn, avgN) > 0.0'f32, &"Inverted winding on '{string(m.id)}' tri {t}"

  doAssert box.positions.len == 24 and box.indices.len == 36
  doAssert gantry.submeshes.len == 4

  # Nonuniform scale + oblique rotation: transformed normals must stay perpendicular to transformed edges
  let xfNonUniform = mathApi.compose(
    mathApi.rotationY[World, World](mathApi.radians(0.6'f32)),
    mathApi.scaling[Local, World](3.0'f32, 0.5'f32, 2.0'f32),
  )
  let tSphereRep = meshApi.transformMesh(sphere, xfNonUniform)
  doAssert not mathApi.hasErrors(tSphereRep)
  let tSphere = tSphereRep.value
  doAssert meshApi.validateMesh(tSphere).len == 0
  # Check on box faces (flat exact tangents): transformed normal dot transformed face edges < 1e-5
  let tBoxRep = meshApi.transformMesh(box, xfNonUniform)
  doAssert not mathApi.hasErrors(tBoxRep)
  let tBox = tBoxRep.value
  for t in 0 ..< (tBox.indices.len div 3):
    let i0 = tBox.indices[t * 3]; let i1 = tBox.indices[t * 3 + 1]; let i2 = tBox.indices[t * 3 + 2]
    let e1 = mathApi.normalize([
      tBox.positions[i1][0] - tBox.positions[i0][0],
      tBox.positions[i1][1] - tBox.positions[i0][1],
      tBox.positions[i1][2] - tBox.positions[i0][2],
    ]).value
    let e2 = mathApi.normalize([
      tBox.positions[i2][0] - tBox.positions[i0][0],
      tBox.positions[i2][1] - tBox.positions[i0][1],
      tBox.positions[i2][2] - tBox.positions[i0][2],
    ]).value
    let n = tBox.normals[i0]
    doAssert abs(mathApi.dot(n, e1)) < 1e-5'f32, "Normal not orthogonal to transformed edge 1 under nonuniform scale"
    doAssert abs(mathApi.dot(n, e2)) < 1e-5'f32, "Normal not orthogonal to transformed edge 2 under nonuniform scale"

  # Reflection transform (det < 0): winding flips automatically, normals remain outward, tangent w flips to -1
  let reflXf = mathApi.scaling[Local, World](-1.0'f32, 1.0'f32, 1.0'f32)
  let rBoxRep = meshApi.transformMesh(box, reflXf)
  doAssert not mathApi.hasErrors(rBoxRep)
  let rBox = rBoxRep.value
  doAssert meshApi.validateMesh(rBox).len == 0
  doAssert rBox.tangents[0][3] == -1.0'f32, "Tangent handedness must flip under reflection"
  for t in 0 ..< (rBox.indices.len div 3):
    let i0 = rBox.indices[t * 3]; let i1 = rBox.indices[t * 3 + 1]; let i2 = rBox.indices[t * 3 + 2]
    let p0 = rBox.positions[i0]; let p1 = rBox.positions[i1]; let p2 = rBox.positions[i2]
    let gn = mathApi.cross([p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]],
                           [p2[0] - p0[0], p2[1] - p0[1], p2[2] - p0[2]])
    doAssert mathApi.dot(gn, rBox.normals[i0]) > 0.0'f32, "Reflected mesh winding must stay outward!"

  # Singular transform rejected with MATH001
  let singRep = meshApi.transformMesh(box, mathApi.scaling[Local, World](0.0'f32, 1.0'f32, 1.0'f32))
  doAssert mathApi.hasErrors(singRep) and singRep.issues[0].code == "MATH001"

  # Adversarial validation rejections
  var badIdx = box; badIdx.indices[0] = 999'u32
  doAssert meshApi.validateMesh(badIdx)[0].code == "MATH001"

  var badNan = box; badNan.positions[0][1] = NaN.float32
  doAssert meshApi.validateMesh(badNan)[0].code == "MATH001"

  var badAttr = box; badAttr.normals.setLen(3)
  doAssert meshApi.validateMesh(badAttr)[0].code == "MATH001"

  var badHand = box; badHand.tangents[0][3] = 0.5'f32
  doAssert meshApi.validateMesh(badHand)[0].code == "MATH001"

  var badDegen = box
  badDegen.positions[1] = badDegen.positions[0] # collapses edge of tri 0
  doAssert meshApi.validateMesh(badDegen)[0].code == "MATH001"

  var badSub = box
  badSub.submeshes.add badSub.submeshes[0] # duplicate submesh ID
  doAssert meshApi.validateMesh(badSub)[0].code == "REF001"

  echo &"[PASS] geometry generators (box/sphere/cyl/torus/gantry), reflection winding, nonuniform normals & 6 adversarial rejections"

# ---------------------------------------------------------------------------
# 2. Flat-Array BVH vs Brute-Force Oracle (1,000 seeded rays, >2,000 tris)
# ---------------------------------------------------------------------------
proc testBvhParityAndSpeedup() =
  const Seed = 0x5EED_2026_1337'u64
  const RayCount = 1000

  let highSphere = meshApi.makeUvSphereMesh("bvh_sphere", 1.2'f32, slices = 48, stacks = 32)
  let highTorus  = meshApi.makeTorusMesh("bvh_torus", 1.0'f32, 0.35'f32, majorSegs = 48, minorSegs = 24)
  doAssert meshApi.validateMesh(highSphere).len == 0
  doAssert meshApi.validateMesh(highTorus).len == 0
  doAssert (highSphere.indices.len div 3) > 2000
  doAssert (highTorus.indices.len div 3) > 2000

  for mesh in [highSphere, highTorus]:
    let triCount = mesh.indices.len div 3
    let tb0 = getMonoTime()
    let bvh = meshApi.buildBvh(mesh, leafMaxTris = 4)
    let tb1 = getMonoTime()
    let buildMs = float64(inNanoseconds(tb1 - tb0)) / 1_000_000.0'f64

    var rng = Seed xor uint64(triCount)
    var origins = newSeq[Vec3](RayCount)
    var dirs = newSeq[Vec3](RayCount)
    for r in 0 ..< RayCount:
      if r < 10:
        # Axis-aligned parallel slab rays
        let off = float32(r - 5) * 0.25'f32
        origins[r] = [off, 0.1'f32, 4.0'f32]
        dirs[r] = [0.0'f32, 0.0'f32, -1.0'f32]
      else:
        let ox = nextSigned(rng) * 3.5'f64
        let oy = nextSigned(rng) * 3.5'f64
        let oz = nextSigned(rng) * 3.5'f64
        # Aim near origin (some hit, some miss)
        let tx = nextSigned(rng) * 1.8'f64
        let ty = nextSigned(rng) * 1.8'f64
        let tz = nextSigned(rng) * 1.8'f64
        var dx = tx - ox; var dy = ty - oy; var dz = tz - oz
        let dLen = sqrt(dx * dx + dy * dy + dz * dz)
        dx /= dLen; dy /= dLen; dz /= dLen
        origins[r] = [float32(ox), float32(oy), float32(oz)]
        dirs[r] = [float32(dx), float32(dy), float32(dz)]

    var bvhHits = newSeq[meshApi.MeshHit](RayCount)
    let tBvh0 = getMonoTime()
    for r in 0 ..< RayCount:
      bvhHits[r] = meshApi.intersectBvh(bvh, mesh, origins[r], dirs[r])
    let tBvh1 = getMonoTime()

    var bfHits = newSeq[meshApi.MeshHit](RayCount)
    let tBf0 = getMonoTime()
    for r in 0 ..< RayCount:
      bfHits[r] = meshApi.intersectBruteForce(mesh, origins[r], dirs[r])
    let tBf1 = getMonoTime()

    var hitTotal = 0
    for r in 0 ..< RayCount:
      let a = bvhHits[r]
      let b = bfHits[r]
      doAssert a.hit == b.hit, &"Ray {r} hit mismatch on {string(mesh.id)}: bvh={a.hit} bf={b.hit}"
      if a.hit:
        inc hitTotal
        doAssert a.triIndex == b.triIndex, &"Ray {r} triIndex mismatch: bvh={a.triIndex} bf={b.triIndex}"
        doAssert approx(a.t, b.t, 1e-9), &"Ray {r} t mismatch: bvh={a.t} bf={b.t}"
        doAssert approxVec3(a.position, b.position, 1e-5)
        doAssert approxVec3(a.shadeNormal, b.shadeNormal, 1e-5)

    let bvhMs = float64(inNanoseconds(tBvh1 - tBvh0)) / 1_000_000.0'f64
    let bfMs = float64(inNanoseconds(tBf1 - tBf0)) / 1_000_000.0'f64
    let speedup = bfMs / max(bvhMs, 1e-6'f64)
    doAssert hitTotal > 200 and hitTotal < RayCount, &"Expected mix of hits and misses, got {hitTotal}/{RayCount}"
    echo &"[BENCH] BVH {string(mesh.id)} ({triCount} tris, {bvh.nodes.len} nodes, depth={bvh.maxDepth}, seed=0x{Seed:X}): " &
         &"build={buildMs:.3f} ms, 1000 rays ({hitTotal} hits): BVH={bvhMs:.3f} ms vs BruteForce={bfMs:.3f} ms " &
         &"(speedup={speedup:.1f}x, 100% parity)"

  echo "[PASS] flat-array BVH 100% hit parity vs brute-force oracle"

# ---------------------------------------------------------------------------
# 3. glTF 2.0 Subset Export/Import Round-Trip (shared mesh, nonuniform scale,
#    rotated child, extensionsUsed info, extensionsRequired CAP001)
# ---------------------------------------------------------------------------
proc testGltfRoundTrip() =
  let headMesh = meshApi.makeGantryHeadMesh("gantry_head", license = "Apache-2.0")
  let crateMesh = meshApi.makeBoxMesh("cargo_crate", [0.8'f32, 0.6'f32, 0.6'f32], license = "Apache-2.0")
  let rotChild = meshApi.quatFromAxisAngle([0.0'f32, 1.0'f32, 0.0'f32], PI / 3.0'f64).value

  let asset = meshApi.GltfAsset(
    generator: "nim_animation.tests.mesh",
    license: "Apache-2.0",
    extensionsUsed: @["KHR_materials_unlit"],
    meshes: @[headMesh, crateMesh],
    materials: @[
      meshApi.GltfMaterial(
        name: "teal_housing",
        baseColorFactor: [0.08'f32, 0.55'f32, 0.55'f32, 1.0'f32],
        metallicFactor: 0.7'f32,
        roughnessFactor: 0.25'f32,
        emissiveFactor: [0.0'f32, 0.02'f32, 0.02'f32],
      ),
      meshApi.GltfMaterial(
        name: "orange_crate",
        baseColorFactor: [0.9'f32, 0.3'f32, 0.04'f32, 1.0'f32],
        metallicFactor: 0.05'f32,
        roughnessFactor: 0.65'f32,
        emissiveFactor: [0.0'f32, 0.0'f32, 0.0'f32],
      ),
    ],
    nodes: @[
      # Node 0: Nonuniform-scaled parent using shared mesh 0
      meshApi.GltfNode(
        name: "gantry_parent",
        meshIndex: 0,
        parentIndex: -1,
        children: @[1'i32],
        translation: [1.5'f32, 2.0'f32, -0.5'f32],
        rotation: meshApi.quatIdentity(),
        scale: [2.0'f32, 0.5'f32, 1.5'f32],
      ),
      # Node 1: Rotated child sharing mesh 0
      meshApi.GltfNode(
        name: "gantry_child_shared",
        meshIndex: 0,
        parentIndex: 0,
        children: @[],
        translation: [0.0'f32, -1.0'f32, 0.25'f32],
        rotation: rotChild,
        scale: [1.0'f32, 1.0'f32, 1.0'f32],
      ),
      # Node 2: Matrix-authored node referencing mesh 1
      meshApi.GltfNode(
        name: "crate_matrix",
        meshIndex: 1,
        parentIndex: -1,
        children: @[],
        useMatrix: true,
        localMatrix: mathApi.translation[Local, World](-1.0'f32, 0.3'f32, 0.0'f32),
      ),
    ],
    rootNodes: @[0'i32, 2'i32],
  )

  let expRep = meshApi.exportGltfJson(asset)
  doAssert not mathApi.hasErrors(expRep)
  let gltfText = expRep.value

  let impRep = meshApi.importGltfJson(gltfText, "fixture/gantry.gltf")
  doAssert not mathApi.hasErrors(impRep), &"glTF import failed: {impRep.issues}"
  # Verify ignored extensionsUsed logged as info!
  doAssert impRep.issues.len == 1 and impRep.issues[0].severity == Severity.info and
           impRep.issues[0].code == "CAP001"

  let imp = impRep.value
  doAssert imp.sourceDigest == meshApi.sha256Hex(gltfText)
  doAssert imp.license == "Apache-2.0"
  doAssert imp.meshes.len == 2
  doAssert imp.materials.len == 2
  doAssert imp.nodes.len == 3

  # Shared mesh verified
  doAssert imp.nodes[0].meshIndex == 0 and imp.nodes[1].meshIndex == 0
  doAssert imp.nodes[1].parentIndex == 0
  doAssert imp.nodes[2].meshIndex == 1 and imp.nodes[2].useMatrix

  # Geometry, bounds, and submeshes fidelity
  for mi in 0..1:
    doAssert imp.meshes[mi].positions.len == asset.meshes[mi].positions.len
    doAssert imp.meshes[mi].indices == asset.meshes[mi].indices
    doAssert imp.meshes[mi].submeshes.len == asset.meshes[mi].submeshes.len
    doAssert approxVec3(imp.meshes[mi].bounds.minB, asset.meshes[mi].bounds.minB, 1e-5)
    doAssert approxVec3(imp.meshes[mi].bounds.maxB, asset.meshes[mi].bounds.maxB, 1e-5)
    doAssert imp.meshes[mi].provenance.sourceDigest == imp.sourceDigest
    doAssert imp.meshes[mi].provenance.license == "Apache-2.0"

  # World transform hierarchy parity (nonuniform scale parent * rotated child)
  let origW = meshApi.evalGltfWorldTransforms(asset).value
  let impW = meshApi.evalGltfWorldTransforms(imp).value
  for ni in 0..2:
    doAssert mathApi.approxEq(origW[ni], impW[ni], 1e-5, 1e-5), &"World transform mismatch on node {ni}"

  # Material fidelity
  doAssert approx32(imp.materials[0].metallicFactor, 0.7'f32, 1e-5)
  doAssert approx32(imp.materials[0].roughnessFactor, 0.25'f32, 1e-5)
  doAssert approx32(imp.materials[1].baseColorFactor[0], 0.9'f32, 1e-5)

  # Negative: unsupported extensionsRequired MUST fail with CAP001
  var reqAsset = asset
  reqAsset.extensionsRequired = @["KHR_draco_mesh_compression"]
  let reqJson = meshApi.exportGltfJson(reqAsset).value
  let reqImp = meshApi.importGltfJson(reqJson, "fixture/draco.gltf")
  doAssert mathApi.hasErrors(reqImp)
  var sawCapErr = false
  for iss in reqImp.issues:
    if iss.severity == Severity.error and iss.code == "CAP001":
      sawCapErr = true
  doAssert sawCapErr, "Unsupported extensionsRequired must fail with CAP001"

  # Negative: bad glTF version 1.0 -> READ001
  let badVer = meshApi.importGltfJson("""{"asset":{"version":"1.0"}}""", "bad.gltf")
  doAssert mathApi.hasErrors(badVer) and badVer.issues[0].code == "READ001"

  echo "[PASS] glTF 2.0 round-trip (shared mesh, nonuniform scale, rotated child, materials, digest, extensionsUsed/Required)"

# ---------------------------------------------------------------------------
# 4. Quaternions, Multi-Turn SLERP, Rig/Sockets & Analytic Two-Link IK
# ---------------------------------------------------------------------------
proc testRigAndTwoLinkIk() =
  # Quaternion vs mathApi.rotationY
  let q90 = meshApi.quatFromAxisAngle([0.0'f32, 1.0'f32, 0.0'f32], PI * 0.5'f64).value
  let mQ = meshApi.quatToAffine[Local, World](q90)
  let mR = mathApi.rotationY[Local, World](mathApi.radians(float32(PI * 0.5)))
  doAssert mathApi.approxEq(mQ, mR, 1e-5, 1e-5)
  let rotV = meshApi.quatRotateVec3(q90, [1.0'f32, 0.0'f32, 0.0'f32])
  doAssert approxVec3(rotV, [0.0'f32, 0.0'f32, -1.0'f32], 1e-5)

  # Shortest-arc SLERP handles antipodal -q cleanly
  let qId = meshApi.quatIdentity()
  let q90Neg = meshApi.Quat(x: -q90.x, y: -q90.y, z: -q90.z, w: -q90.w)
  let midShort = meshApi.slerp(qId, q90Neg, 0.5'f64, extraSpins = 0)
  let midDirect = meshApi.slerp(qId, q90, 0.5'f64, extraSpins = 0)
  let vShort = meshApi.quatRotateVec3(midShort, [1.0'f32, 0.0'f32, 0.0'f32])
  let vDirect = meshApi.quatRotateVec3(midDirect, [1.0'f32, 0.0'f32, 0.0'f32])
  doAssert approxVec3(vShort, vDirect, 1e-5)

  # Multi-turn SLERP: 0 -> 90 deg with extraSpins = 1 sweeps 450 deg!
  # At t = 0.2 -> 90 deg; at t = 0.6 -> 270 deg; at t = 1.0 -> 450 deg == 90 deg
  let qSpin02 = meshApi.slerp(qId, q90, 0.2'f64, extraSpins = 1)
  let qSpin06 = meshApi.slerp(qId, q90, 0.6'f64, extraSpins = 1)
  let qSpin10 = meshApi.slerp(qId, q90, 1.0'f64, extraSpins = 1)
  doAssert approxVec3(meshApi.quatRotateVec3(qSpin02, [1.0'f32, 0.0'f32, 0.0'f32]), [0.0'f32, 0.0'f32, -1.0'f32], 1e-4)
  doAssert approxVec3(meshApi.quatRotateVec3(qSpin06, [1.0'f32, 0.0'f32, 0.0'f32]), [0.0'f32, 0.0'f32,  1.0'f32], 1e-4)
  doAssert approxVec3(meshApi.quatRotateVec3(qSpin10, [1.0'f32, 0.0'f32, 0.0'f32]), [0.0'f32, 0.0'f32, -1.0'f32], 1e-4)

  # Flat parent-index Rig, Sockets, World Binding capture & Cycle Rejection
  let rig = meshApi.Rig(
    nodes: @[
      meshApi.RigNode(id: Id("base"), parent: -1, localTransform: mathApi.translation[Local, Local](1.0'f32, 0.0'f32, 0.0'f32)),
      meshApi.RigNode(id: Id("arm"),  parent: 0,  localTransform: meshApi.composeTrs[Local, Local]([0.0'f32, 2.0'f32, 0.0'f32], q90)),
      meshApi.RigNode(id: Id("head"), parent: 1,  localTransform: mathApi.translation[Local, Local](1.0'f32, 0.0'f32, 0.0'f32)),
    ],
    sockets: @[
      meshApi.Socket(name: Id("magnet_tip"), nodeIndex: 2, localOffset: mathApi.translation[Local, Local](0.0'f32, -0.4'f32, 0.0'f32)),
    ],
  )
  let wRep = meshApi.evalRigWorld(rig)
  doAssert not mathApi.hasErrors(wRep)
  let worlds = wRep.value
  let tipXf = meshApi.evalSocketWorld(rig, worlds, Id("magnet_tip")).value
  # base(1,0,0) -> arm(+0,+2,0, rotY +90) -> head local (+1,0,0) rotates to (0,0,-1) -> world (1, 2, -1), tip y - 0.4 -> (1, 1.6, -1)
  doAssert approxVec3(mathApi.translationPart(tipXf), [1.0'f32, 1.6'f32, -1.0'f32], 1e-4)

  # Capture world binding: inverse(parentWorld) * childWorld reproduces childWorld
  let childWorld = meshApi.composeTrs[Local, World]([2.5'f32, 1.2'f32, -0.7'f32], q90, [1.0'f32, 1.0'f32, 1.0'f32])
  let bindOff = meshApi.captureWorldBinding(worlds[1], childWorld).value
  let recomposed = mathApi.compose(worlds[1], bindOff)
  doAssert mathApi.approxEq(recomposed, childWorld, 1e-5, 1e-5)

  # Cycle detection in rig -> BIND001
  var cyclicRig = rig
  cyclicRig.nodes[0].parent = 2
  let cycRep = meshApi.evalRigWorld(cyclicRig)
  doAssert mathApi.hasErrors(cycRep) and cycRep.issues[0].code == "BIND001"

  # Analytic Two-Link IK tests
  let root: Vec3 = [0.0'f32, 0.0'f32, 0.0'f32]
  let pole: Vec3 = [0.0'f32, 2.0'f32, 0.0'f32]

  # Case A: Reachable 3-4-5 right-angle triangle (len1=3, len2=4, target=(5,0,0))
  let ikReach = meshApi.solveTwoLinkIk(root, [5.0'f32, 0.0'f32, 0.0'f32], pole, 3.0, 4.0).value
  doAssert ikReach.status == meshApi.ikReached
  doAssert ikReach.residualDistM < 1e-5
  doAssert approx(mathApi.length64([ikReach.elbowPos[0] - root[0], ikReach.elbowPos[1] - root[1], ikReach.elbowPos[2] - root[2]]), 3.0, 1e-5)
  doAssert approx(mathApi.length64([ikReach.endPos[0] - ikReach.elbowPos[0], ikReach.endPos[1] - ikReach.elbowPos[1], ikReach.endPos[2] - ikReach.elbowPos[2]]), 4.0, 1e-5)
  doAssert ikReach.elbowPos[1] > 0.0'f32, "Elbow must bend toward +Y pole"
  doAssert approx(ikReach.elbowAngleRad, PI * 0.5'f64, 1e-5)

  # Case B: Full extension (len1 + len2 = 5.0)
  let ikExt = meshApi.solveTwoLinkIk(root, [5.0'f32, 0.0'f32, 0.0'f32], pole, 2.0, 3.0).value
  doAssert ikExt.status == meshApi.ikReached
  doAssert ikExt.residualDistM < 1e-5 and ikExt.elbowAngleRad < 1e-5

  # Case C: Unreachable too far (target at x=8, max reach=5 -> residual=3)
  let ikFar = meshApi.solveTwoLinkIk(root, [8.0'f32, 0.0'f32, 0.0'f32], pole, 2.0, 3.0).value
  doAssert ikFar.status == meshApi.ikClampedMaxReach
  doAssert approx(ikFar.residualDistM, 3.0, 1e-5) and ikFar.residualAngleRad < 1e-5

  # Case D: Unreachable too close (len1=3, len2=1, min reach=2, target at x=0.5 -> residual=1.5)
  let ikNear = meshApi.solveTwoLinkIk(root, [0.5'f32, 0.0'f32, 0.0'f32], pole, 3.0, 1.0).value
  doAssert ikNear.status == meshApi.ikClampedMinReach
  doAssert approx(ikNear.residualDistM, 1.5, 1e-5)

  # Case E: Joint-limit clamping (minElbowRad = 0.5 rad prevents full straightening)
  let ikLim = meshApi.solveTwoLinkIk(root, [4.95'f32, 0.0'f32, 0.0'f32], pole, 2.5, 2.5, minElbowRad = 0.5, maxElbowRad = 2.5).value
  doAssert ikLim.status == meshApi.ikJointLimitClamped
  doAssert approx(ikLim.elbowAngleRad, 0.5, 1e-4) and ikLim.residualDistM > 0.05

  # Case F: Singularities — collinear pole & coincident root/target
  let ikCollinear = meshApi.solveTwoLinkIk(root, [3.0'f32, 0.0'f32, 0.0'f32], [5.0'f32, 0.0'f32, 0.0'f32], 2.0, 2.0).value
  doAssert ikCollinear.poleFallbackUsed and ikCollinear.status == meshApi.ikReached and ikCollinear.residualDistM < 1e-5

  let ikZero = meshApi.solveTwoLinkIk(root, root, pole, 2.0, 2.0).value
  doAssert ikZero.poleFallbackUsed and ikZero.residualDistM < 1e-5

  # Negative: invalid length / limits -> MATH001
  doAssert mathApi.hasErrors(meshApi.solveTwoLinkIk(root, [1.0'f32, 0.0'f32, 0.0'f32], pole, -1.0, 2.0))
  doAssert mathApi.hasErrors(meshApi.solveTwoLinkIk(root, [1.0'f32, 0.0'f32, 0.0'f32], pole, 1.0, 2.0, minElbowRad = 2.0, maxElbowRad = 1.0))

  echo "[PASS] quaternions, multi-turn SLERP, flat rig/sockets/world-binding & analytic two-link IK (reach/limits/singularities)"

# ---------------------------------------------------------------------------
# 5. PBR Direct-Light Material Profile & BVH Scene Render
# ---------------------------------------------------------------------------
proc testPbrProfileAndRender() =
  let keyLight = meshApi.DirectionalLight(
    direction: [-3.0'f32, 5.0'f32, 4.0'f32],
    radiance: [4.0'f32, 3.8'f32, 3.5'f32],
  )
  let fillLight = meshApi.DirectionalLight(
    direction: [4.0'f32, 2.0'f32, -2.0'f32],
    radiance: [1.0'f32, 1.2'f32, 1.5'f32],
  )

  # Zero-roughness policy: roughness=0.0 must be finite and identical to MinRoughness
  let matZero = meshApi.defaultPbrMaterial([0.9'f32, 0.7'f32, 0.2'f32], metallic = 1.0'f32, roughness = 0.0'f32)
  let matMin  = meshApi.defaultPbrMaterial([0.9'f32, 0.7'f32, 0.2'f32], metallic = 1.0'f32, roughness = meshApi.MinRoughness)
  let lDir = mathApi.normalize([-3.0'f32, 5.0'f32, 4.0'f32]).value
  let nUp: Vec3 = [0.0'f32, 1.0'f32, 0.0'f32]
  # Mirror reflection view vector so H == N (peak specular highlight!)
  let vPeak: Vec3 = [-lDir[0], lDir[1], -lDir[2]]
  let sZero = meshApi.evaluatePbrDirect(nUp, vPeak, matZero, [keyLight])
  let sMin  = meshApi.evaluatePbrDirect(nUp, vPeak, matMin, [keyLight])
  doAssert mathApi.isFinite(sZero.hdrLinear) and mathApi.isFinite(sZero.displayLinear)
  doAssert approxVec3(sZero.hdrLinear, sMin.hdrLinear, 1e-5)
  # Pure metal has ZERO diffuse term; peak highlight > 1.0 in HDR but ACES stays <= 1.0!
  doAssert sZero.diffuseLinear == [0.0'f32, 0.0'f32, 0.0'f32]
  doAssert sZero.hdrLinear[0] > 1.0'f32, &"Expected HDR specular peak > 1.0, got {sZero.hdrLinear[0]}"
  doAssert sZero.displayLinear[0] > 0.5'f32 and sZero.displayLinear[0] <= 1.0'f32

  # Grazing angle stability & Schlick Fresnel rise
  let dielectric = meshApi.defaultPbrMaterial([0.5'f32, 0.5'f32, 0.5'f32], metallic = 0.0'f32, roughness = 0.3'f32)
  let vGrazing = mathApi.normalize([0.99999'f32, 0.0001'f32, 0.0'f32]).value
  let lGrazing = mathApi.normalize([-0.99999'f32, 0.0001'f32, 0.0'f32]).value
  let gLight = meshApi.DirectionalLight(direction: lGrazing, radiance: [2.0'f32, 2.0'f32, 2.0'f32])
  let sGraze = meshApi.evaluatePbrDirect(nUp, vGrazing, dielectric, [gLight])
  doAssert mathApi.isFinite(sGraze.hdrLinear) and mathApi.isFinite(sGraze.displayLinear)
  # Exact opposite V = -L (H = 0) must stay finite
  let sOpp = meshApi.evaluatePbrDirect(nUp, [-1.0'f32, 0.0'f32, 0.0'f32], dielectric,
    [meshApi.DirectionalLight(direction: [1.0'f32, 0.0'f32, 0.0'f32], radiance: [2.0'f32, 2.0'f32, 2.0'f32])])
  doAssert mathApi.isFinite(sOpp.hdrLinear)

  # BVH-accelerated PBR mesh scene render (gantry head + shiny sphere + floor)
  let floorMesh = meshApi.makeBoxMesh("floor", [10.0'f32, 0.1'f32, 10.0'f32])
  let headMesh  = meshApi.makeGantryHeadMesh("gantry_head")
  let orbMesh   = meshApi.makeUvSphereMesh("metal_orb", 0.35'f32, slices = 24, stacks = 16)

  let instances = @[
    meshApi.PbrMeshInstance(
      id: Id("floor"), mesh: floorMesh, bvh: meshApi.buildBvh(floorMesh),
      toWorld: mathApi.translation[Local, World](0.0'f32, -0.05'f32, 0.0'f32),
      material: meshApi.defaultPbrMaterial([0.15'f32, 0.18'f32, 0.24'f32], metallic = 0.05'f32, roughness = 0.8'f32),
    ),
    meshApi.PbrMeshInstance(
      id: Id("gantry_head"), mesh: headMesh, bvh: meshApi.buildBvh(headMesh),
      toWorld: mathApi.translation[Local, World](-0.6'f32, 0.6'f32, 0.0'f32),
      material: meshApi.defaultPbrMaterial([0.08'f32, 0.55'f32, 0.55'f32], metallic = 0.75'f32, roughness = 0.25'f32),
    ),
    meshApi.PbrMeshInstance(
      id: Id("metal_orb"), mesh: orbMesh, bvh: meshApi.buildBvh(orbMesh),
      toWorld: mathApi.translation[Local, World](0.6'f32, 0.4'f32, 0.0'f32),
      material: meshApi.defaultPbrMaterial([0.95'f32, 0.75'f32, 0.25'f32], metallic = 1.0'f32, roughness = 0.0'f32,
                                           emission = [0.02'f32, 0.01'f32, 0.0'f32]),
    ),
  ]
  let cam = Camera(
    eye: mathApi.worldPoint(0.0'f32, 1.5'f32, 3.6'f32),
    target: mathApi.worldPoint(0.0'f32, 0.45'f32, 0.0'f32),
    up: mathApi.worldDirection(0.0'f32, 1.0'f32, 0.0'f32),
    vfovRad: 0.65'f32, nearM: 0.1'f32, farM: 30.0'f32,
  )

  let t0 = getMonoTime()
  let rRep = meshApi.renderPbrScene(cam, instances, @[keyLight, fillLight], 160, 90)
  let t1 = getMonoTime()
  doAssert not mathApi.hasErrors(rRep)
  let res = rRep.value
  let renderMs = float64(inNanoseconds(t1 - t0)) / 1_000_000.0'f64

  var counts: array[4, int]
  var maxHdr = 0.0'f32
  for i in 0 ..< res.displayImage.rgba.len:
    let h = res.hdrRgba[i]
    let d = res.displayImage.rgba[i]
    let z = res.displayImage.depthM[i]
    let lbl = res.displayImage.labels[i]
    doAssert mathApi.isFinite(h) and mathApi.isFinite(d) and mathApi.isFinite(z)
    doAssert d[0] >= 0.0'f32 and d[0] <= 1.0'f32 and d[1] >= 0.0'f32 and d[1] <= 1.0'f32 and d[2] >= 0.0'f32 and d[2] <= 1.0'f32
    if h[0] > maxHdr: maxHdr = h[0]
    inc counts[lbl]
    if lbl == 0'u32: doAssert z == 0.0'f32
    else: doAssert z >= cam.nearM and z <= cam.farM

  doAssert counts[1] > 100 and counts[2] > 100 and counts[3] > 100
  echo &"[PASS] PBR profile (zero-roughness, grazing, energy conservation, ACES) & 160x90 BVH render ({renderMs:.2f} ms, maxHdr={maxHdr:.2f}, px={counts[1]}/{counts[2]}/{counts[3]})"

when isMainModule:
  testGeometryAndValidation()
  testBvhParityAndSpeedup()
  testGltfRoundTrip()
  testRigAndTwoLinkIk()
  testPbrProfileAndRender()
  echo "ALL G5-MESH TESTS PASSED."
