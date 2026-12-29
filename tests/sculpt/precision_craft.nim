## Verification suite for `sculpt/precision_craft` photorealistic micro-object primitives.
import std/math
import ../../src/sculpt/precision_craft

block knurlChecks:
  let solidKnurl = diamondKnurlMesh(0.012'f32, 0.010'f32, knurlDepth = 0.0009'f32, pitchCount = 24, rows = 4)
  solidKnurl.validate()
  doAssert solidKnurl.triangles.len > 1000, "Expected crisp 3D diamond knurling facets"

  let hollowKnurl = diamondKnurlMesh(0.020'f32, 0.010'f32, knurlDepth = 0.0009'f32,
                                     pitchCount = 28, rows = 4, bore = 0.015'f32)
  hollowKnurl.validate()
  doAssert hollowKnurl.triangles.len > 1500

block threadAndScrewChecks:
  let thread = threadedShaftMesh(0.005'f32, 0.0041'f32, 0.010'f32, turns = 6.0'f32, sides = 28)
  thread.validate()
  doAssert thread.triangles.len > 1000
  # Verify radial variation proves real 3D spiral V-thread depth
  var minR = 1e9'f32
  var maxR = 0.0'f32
  for v in thread.vertices:
    if v.y > 0.003'f32 and v.y < 0.007'f32:
      let r = hypot(v.x, v.z)
      if r > 0.001'f32:
        minR = min(minR, r)
        maxR = max(maxR, r)
  doAssert maxR - minR > 0.0005'f32, "Expected physical 3D V-thread ridge-to-root relief"

  let screw = slottedScrewMesh(headRadius = 0.003'f32, headHeight = 0.0018'f32,
                               slotWidth = 0.0008'f32, slotDepth = 0.0009'f32)
  screw.validate()
  doAssert screw.triangles.len > 80

block opticalGlassChecks:
  let crystal = domedCrystalMesh(0.036'f32, 0.016'f32, 0.005'f32, 0.0014'f32)
  crystal.validate()
  doAssert crystal.triangles.len > 1000

  let lens = biConvexLensMesh(0.015'f32, 0.0068'f32, 0.002'f32)
  lens.validate()
  doAssert lens.triangles.len > 1000

block horologyAssemblyChecks:
  let hand = watchHandMesh(0.024'f32, 0.006'f32, 0.0022'f32, 0.0005'f32, breguetMoon = true)
  hand.validate()
  doAssert hand.triangles.len > 60

  let collar = brazedCollarMesh(0.0045'f32, 0.005'f32, 0.0035'f32)
  collar.validate()

  let dialOpen = dialDiscWithWindowMesh(0.036'f32, 0.0012'f32, 0.0'f32, 0.012'f32, 0.011'f32)
  dialOpen.validate()
  # Verify no dial vertex sits strictly inside the open-heart cutaway radius!
  for v in dialOpen.vertices:
    let d = hypot(v.x, v.z - 0.012'f32)
    doAssert d >= 0.0108'f32, "Open-heart dial cutaway must remain physically unobstructed"

  var art: Sculpture
  let origin = root().child("precisionTest", moveBy(0, 0, 0))
  let brass = enamel(vec3(0.7, 0.5, 0.2), roughness = 0.25'f32, metal = 0.95'f32)
  let steel = enamel(vec3(0.2, 0.3, 0.7), roughness = 0.20'f32, metal = 0.95'f32)
  let ruby = enamel(vec3(0.8, 0.05, 0.1), roughness = 0.08'f32)

  art.addScrewRing(origin.child("screws", moveBy(0, 0, 0)), 0.016'f32, 0.01'f32, count = 4, finish = steel)
  art.addKnuckleHinge(origin.child("hinge", moveBy(0, 0, 0)), brassMat = brass, steelMat = steel)
  art.addJewelBearing(origin.child("jewel", moveBy(0, 0, 0)), goldMat = brass, rubyMat = ruby, steelMat = steel)
  art.addStitchedLeatherStrap(origin.child("strap", moveBy(0, 0, 0)),
                              proc(t: float32): Point[Local] = localPoint(t * 0.1'f32, 0.002'f32, 0'f32),
                              leatherMat = brass, threadMat = steel, stitchCount = 12)
  doAssert art.pieces.len > 30
  for p in art.pieces:
    p.mesh.validate()

echo "PASS precision_craft: diamond knurl, V-threads, slotted screws, solid optical lenses, open-heart dial & stitched leather"
