## Tests for declarative `propAssembly` & `latheMesh` grammar (`sculpt/prop_assembly`):
## - Typed Layer 1 primitives (`PropAnchors`, `pivotPose`, `buildRingPoses`, `buildRowPoses`, `mirrorMeshX`, `latheTurnedMesh`)
## - Inline `latheMesh` & `lathe` profiles (including flutes, twist, and recessed negative-height cavities)
## - Named `socket`, `at`, `pivot`, `stack` + `advance`, `ring`, `row`, `mirrorX`, `mirrorZ`, `group`, `emit`
## - Compile-time hygiene and bounds rejection (`not compiles`)
import std/[math, strutils]
import ../../src/sculpt/[api, prop_assembly, asset_craft]

# ---------------------------------------------------------------------------
# 1. Compile-time negative checks (`not compiles`)
# ---------------------------------------------------------------------------
static:
  # Undeclared socket referenced by `at`
  doAssert not compiles(block:
    var a: Sculpture
    let m = enamel(vec3(0.5, 0.5, 0.5))
    propAssembly(a, root()):
      at "nonexistent":
        part "p", blockMesh(vec3(0.1, 0.1, 0.1)), m)

  # Duplicate socket declaration
  doAssert not compiles(block:
    var a: Sculpture
    propAssembly(a, root()):
      socket "top", moveBy(0, 0.2, 0)
      socket "top", moveBy(0, 0.4, 0))

  # Duplicate sibling part
  doAssert not compiles(block:
    var a: Sculpture
    let m = enamel(vec3(0.5, 0.5, 0.5))
    propAssembly(a, root()):
      part "cap", blockMesh(vec3(0.1, 0.1, 0.1)), m
      part "cap", blockMesh(vec3(0.2, 0.1, 0.1)), m)

  # `advance` outside `stack`
  doAssert not compiles(block:
    var a: Sculpture
    let m = enamel(vec3(0.5, 0.5, 0.5))
    propAssembly(a, root()):
      part "p", blockMesh(vec3(0.1, 0.1, 0.1)), m, advance = 0.1)

  # Standalone `advance` outside `stack`
  doAssert not compiles(block:
    var a: Sculpture
    propAssembly(a, root()):
      advance 0.05)

  # Invalid ring count (< 1)
  doAssert not compiles(block:
    var a: Sculpture
    let m = enamel(vec3(0.5, 0.5, 0.5))
    propAssembly(a, root()):
      ring "bolts", count = 0, radius = 0.1:
        part "b", blockMesh(vec3(0.01, 0.01, 0.01)), m)

  # Invalid lathe sides (< 8)
  doAssert not compiles(block:
    discard latheMesh(start = (0.01, 0.0), sides = 4):
      step 0.02
      fillet 0.05)

  # Negative fillet height in lathe
  doAssert not compiles(block:
    discard latheMesh(start = (0.01, 0.0), sides = 24):
      step 0.02
      fillet -0.05)

  # Unknown lathe segment
  doAssert not compiles(block:
    discard latheMesh(start = (0.01, 0.0), sides = 24):
      zigZag 0.05)

  # Unknown propAssembly directive
  doAssert not compiles(block:
    var a: Sculpture
    propAssembly(a, root()):
      teleport "x", moveBy(0, 1, 0))

# ---------------------------------------------------------------------------
# 2. Layer 1 Typed Data Model & Plain Procs
# ---------------------------------------------------------------------------
block testTypedLayer:
  let r = root().child("base", moveBy(1.0, 2.0, -3.0))
  var anc = initPropAnchors(r)
  anc.addSocket("deck", r.child("deck", moveBy(0, 0.5, 0)))
  doAssert anc.hasSocket("deck") and not anc.hasSocket("missing")
  doAssert anc.socketNames == @["deck"]
  let wp = anc.worldPoint("deck", vec3(0, 0.25, 0))
  doAssert abs(wp[0] - 1.0'f32) < 1e-5'f32
  doAssert abs(wp[1] - 2.75'f32) < 1e-5'f32
  doAssert abs(wp[2] - (-3.0'f32)) < 1e-5'f32

  var missingCaught = false
  try: discard anc["nope"]
  except KeyError: missingCaught = true
  doAssert missingCaught

  var dupCaught = false
  try: anc.addSocket("deck", r)
  except ValueError: dupCaught = true
  doAssert dupCaught

  # pivotPose keeps pivot origin invariant and swings opposite point 90 deg cleanly
  let piv = pivotPose(vec3(-0.05, 0.02, 0.0), rollRad = float32(PI) * 0.5'f32)
  let stay = apply(piv, localPoint(-0.05, 0.02, 0.0)).rawVec3
  doAssert length(stay - vec3(-0.05, 0.02, 0.0)) < 1e-5'f32
  let swung = apply(piv, localPoint(0.0, 0.02, 0.0)).rawVec3
  doAssert abs(swung[0] - (-0.05'f32)) < 1e-4'f32 and abs(swung[1] - 0.07'f32) < 1e-4'f32

  # mirrorMeshX reflects X and preserves valid outward normals
  let wedge = blockMesh(vec3(0.04, 0.02, 0.03))
  for i in 0..<wedge.vertices.len:
    let p = wedge.vertices[i].rawVec3
    wedge.vertices[i] = localPoint(p[0] + 0.1'f32, p[1], p[2])
  let mirrored = mirrorMeshX(wedge)
  mirrored.validate()
  var minX = 1e9'f32; var maxX = -1e9'f32
  for v in mirrored.vertices:
    minX = min(minX, v.x); maxX = max(maxX, v.x)
  doAssert maxX < -0.07'f32 and minX > -0.13'f32

  # Inline latheMesh with flutes & negative chamfer cavity
  let housing = latheMesh(start = (0.002, 0.0), sides = 36, flutes = 16,
                          fluteDepth = 0.002, fluteStartY = 0.02, fluteEndY = 0.08):
    step 0.040
    ovolo 0.005, 0.006, steps = 6
    fillet 0.090
    chamfer -0.008, 0.008
    step -0.006
    chamfer 0.0, -0.025
    step -0.028
  housing.validate()
  doAssert housing.triangles.len > 400
  echo "PASS typed Layer 1 primitives (PropAnchors, pivotPose, mirrorMeshX, latheMesh)"

# ---------------------------------------------------------------------------
# 3. Full `propAssembly` Grammar End-to-End Test
# ---------------------------------------------------------------------------
block testPropAssemblyGrammar:
  var art: Sculpture
  let site = root().child("valve_prop", moveBy(0.5, 0.0, -0.25))
  let steel = enamel(vec3(0.28, 0.30, 0.32), metal = 0.9, roughness = 0.30)
  let brass = enamel(vec3(0.76, 0.56, 0.22), metal = 0.94, roughness = 0.22)
  let finMesh = blockMesh(vec3(0.03, 0.015, 0.006))

  let anchors = propAssembly(art, site):
    lathe "body", steel, start = (0.002, 0.0), sides = 40, flutes = 12,
          fluteDepth = 0.002, fluteStartY = 0.02, fluteEndY = 0.08:
      step 0.042
      fillet 0.10
      chamfer -0.008, 0.012
      step -0.036

    socket "top_deck", moveBy(0, 0.112, 0)
    socket "side_port", moveBy(0.042, 0.055, 0) * roll(radians(-float32(PI) * 0.5))

    ring "fins", count = 4, radius = 0.045, y = 0.05, phase = 0.25:
      part "blade", finMesh, steel

    row "rivets", count = 5, start = vec3(-0.02, 0.015, 0.043), stop = vec3(0.02, 0.015, 0.043):
      part "pin", cylinderMesh(0.002, 0.004, sides = 10), brass

    mirrorX "lugs", offset = vec3(0.052, 0.02, 0), flipYaw = true:
      part "tab", blockMesh(vec3(0.018, 0.012, 0.018)), brass

    mirrorZ "guards", offset = vec3(0, 0.03, 0.048):
      part "bumper", blockMesh(vec3(0.02, 0.01, 0.008)), steel

    at "side_port":
      stack "nozzle", start = 0.0:
        part "collar", cylinderMesh(0.012, 0.008, sides = 20), brass, advance = 0.008
        part "neck", cylinderMesh(0.009, 0.016, sides = 20), steel, advance = 0.016
        gap 0.002
        socket "nozzle_tip"
        part "cap", cylinderMesh(0.011, 0.006, sides = 20), brass

    at "top_deck":
      emit "top_bolts":
        art.addBoltRing(mount, ringRadius = 0.028, yPos = 0.0, count = 6,
                        acrossFlats = 0.008, headHeight = 0.005, finish = brass)

    pivot "hatch_lid", origin = vec3(-0.036, 0.112, 0), roll = 1.2:
      part "plate", cylinderMesh(0.036, 0.006, sides = 32), brass, moveBy(0, 0.115, 0)

  # Verify returned sockets & nested stack socket!
  doAssert anchors.hasSocket("top_deck")
  doAssert anchors.hasSocket("side_port")
  doAssert anchors.hasSocket("nozzle_tip")
  doAssert anchors.hasSocket("hatch_lid")

  # Verify top_deck world height = 0.112, and nozzle_tip moved 0.026 m along +X from side_port!
  let topPt = anchors.worldPoint("top_deck")
  doAssert abs(topPt[0] - 0.5'f32) < 1e-4'f32 and abs(topPt[1] - 0.112'f32) < 1e-4'f32
  let tipPt = anchors.worldPoint("nozzle_tip")
  doAssert abs(tipPt[0] - (0.5'f32 + 0.042'f32 + 0.026'f32)) < 1e-4'f32
  doAssert abs(tipPt[1] - 0.055'f32) < 1e-4'f32

  # Secondary attachment using returned `PropAnchors` directly via `at anchors["nozzle_tip"]`
  propAssembly(art, site):
    at anchors["nozzle_tip"]:
      part "hose_barb", cylinderMesh(0.006, 0.012, sides = 16), steel, moveBy(0, 0.006, 0)

  var sawBody, sawFin, sawRivet, sawLugPos, sawLugNeg, sawHatch, sawBarb = false
  for p in art.pieces:
    p.mesh.validate()
    let id = string(p.id)
    if id.endsWith("/body"): sawBody = true
    if "/fins_3/blade" in id: sawFin = true
    if "/rivets_4/pin" in id: sawRivet = true
    if "/lugs_pos/tab" in id: sawLugPos = true
    if "/lugs_neg/tab" in id: sawLugNeg = true
    if "/hatch_lid/plate" in id: sawHatch = true
    if id.endsWith("/hose_barb"): sawBarb = true
  doAssert sawBody and sawFin and sawRivet and sawLugPos and sawLugNeg and sawHatch and sawBarb
  echo "PASS propAssembly grammar (", art.pieces.len, " validated pieces, ", anchors.sockets.len, " sockets)"

echo "ALL PASS prop_assembly"
