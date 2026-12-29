## Tests for the real human portrait engine modules:
## - Topology-aware implicit skinning (`anatomy.nim`: non-adjacent digit groups never fuse!)
## - Collision-draped full-crown hair/brow/lash groom (`groom.nim`)
## - Parametric head, Newton zero-level projection, coupled eye-orbit, and director (`face.nim`)
import std/[math, strutils]
import ../../src/sculpt
import ../../examples/sculpt/portrait

# 1. Topology-aware implicit skinning: two separate limb groups close together must
#    maintain crisp separation (no melted bridge at midpoint between non-adjacent groups).
rig TwoDigits:
  bone palm:
    length = 0.03'f32
    radius = 0.02'f32
    blend = 0.01'f32
  bone digitA, parent = palm:
    offset = vec3(-0.014'f32, 0'f32, 0'f32)
    length = 0.05'f32
    radius = 0.008'f32
    blend = 0.012'f32
    group = 1
  bone digitB, parent = palm:
    offset = vec3(0.014'f32, 0'f32, 0'f32)
    length = 0.05'f32
    radius = 0.008'f32
    blend = 0.012'f32
    group = 2

block:
  let skel = solve(defaultTwoDigitsPose())
  let m = buildAnatomyMesh(skel, cells = 36)
  # Check that no vertex sits inside the air gap directly between the two finger tips (x=0, y=0.065).
  var gapHits = 0
  for v in m.vertices:
    if abs(v.x) < 0.003'f32 and v.y > 0.055'f32 and v.y < 0.078'f32 and abs(v.z) < 0.005'f32:
      inc gapHits
  doAssert gapHits == 0
  echo "PASS topology-aware implicit skinning keeps non-adjacent digits cleanly separated"

# 2. Parametric head mesh Newton zero-crossing accuracy, facial zone varying, and full-crown hair.
block:
  let st = directHead(gazeYawDeg = -14'f32, gazePitchDeg = 2'f32, time = 0'f32, smile = 0.25'f32)
  doAssert abs(st.headYawDeg + st.gazeYawDeg - (-14'f32)) < 1e-4'f32 # Head + eye gaze sum to target!
  let headMesh = buildHeadMesh(st, cells = 48)
  doAssert headMesh.varying.len == headMesh.vertices.len
  var maxSdfErr = 0'f32
  var hasLipZone, hasFlushZone = false
  for i, v in headMesh.vertices:
    let d = abs(evalHeadAnatomy(v.rawVec3, st).d)
    if d > maxSdfErr: maxSdfErr = d
    if headMesh.varying[i][2] > 0.7'f32: hasLipZone = true
    if headMesh.varying[i][0] > 0.5'f32: hasFlushZone = true
  doAssert maxSdfErr < 0.0015'f32 # Newton projection keeps vertices tightly on the exact SDF surface
  doAssert hasLipZone and hasFlushZone

  # Full-crown collision-draped native Embree curve hair check: crown has hair AND zero clips!
  let col = headCollider(st)
  let hair = groomScalpHair(col, DefaultHeadMetrics.headCenter, strandCount = 320)
  doAssert hair.curveSegments.len > 1000
  var crownVerts = 0
  var deepInside = 0
  for v4 in hair.curveVertices:
    let p = [v4[0], v4[1], v4[2]]
    if p[1] > DefaultHeadMetrics.headCenter[1] + 0.095'f32: inc crownVerts
    if col(p) < -0.004'f32: inc deepInside
  doAssert crownVerts > 100
  doAssert deepInside == 0
  echo "PASS parametric head Newton SDF err=", maxSdfErr, " crownHairVerts=", crownVerts,
       " deepClips=", deepInside

# 3. Catmull-Clark subdivision + compile-time `facs` macro + FACS expression delta checks.
static:
  doAssert not compiles(block:
    facs BadDup:
      unit a = 0.0..1.0
      unit a = 0.0..1.0)
  doAssert not compiles(block:
    facs BadInv:
      unit a = 1.0..0.0)
  doAssert not compiles(block:
    facs BadEmpty:
      discard)

block:
  let neutral = directHead(0'f32, 0'f32, 0'f32, smile = 0'f32, browLift = 0'f32)
  let smiling = directHead(0'f32, 0'f32, 0'f32, smile = 1'f32, browLift = 0.8'f32)
  let m0 = buildSubdivHeadMesh(neutral, levels = 2)
  let m1 = buildSubdivHeadMesh(smiling, levels = 2)
  doAssert m0.vertices.len == m1.vertices.len and m0.triangles.len == m1.triangles.len
  doAssert m0.varying.len == m0.vertices.len
  var maxDisp = 0'f32
  for i in 0..<m0.vertices.len:
    let d = length((m1.vertices[i] - m0.vertices[i]).rawVec3)
    if d > maxDisp: maxDisp = d
  doAssert maxDisp > 0.004'f32 # FACS AU6+AU12+AU1/2 deform the coarse cage cleanly!
  for pose,mesh in [m0,m1]:
    var surface=mesh
    let sdf=headCollider(if pose==0:neutral else:smiling)
    template brows(fast:bool):untyped =
      groomEyebrows(sdf,DefaultHeadMetrics.leftEye,DefaultHeadMetrics.rightEye,
        targetMesh=addr surface,strandsPerBrow=103,seed=391,
        liftBySide=[0'f32,0.8],tailBySide=[0.5'f32,0],indexed=fast)
    let exact=brows(false)
    let indexed=brows(true)
    doAssert indexed.curveVertices.len>0 and indexed.curveVertices==exact.curveVertices
    doAssert indexed.curveSegments==exact.curveSegments and indexed.varying==exact.varying
  echo "PASS indexed eyebrow roots and tips match exhaustive projection on both poses"
  echo "PASS Catmull-Clark subdiv + FACS macro (", m0.triangles.len, " tris, maxFacsDisp=", maxDisp, " m)"

block reusableSubdivision:
  var cage:ControlCage
  for y in 0..2:
    for x in 0..2:
      let p=vec3(float32(x),float32(y),0)
      discard cage.addVertex(p,[float32(x)*0.5'f32,float32(y)*0.5'f32],p)
  for k in [0'i32,1,3,4]:cage.addQuad(k,k+1,k+4,k+3)
  cage.setCrease(1,4,1.5)
  cage.setCrease(4,7,0.75)
  for level in 0..3:
    let plan=cage.bindSubdivision(level)
    var posed=cage
    for height in [0.7'f32,-0.3,0]:
      posed.vertices[4][2]=height
      doAssert plan.matchesSubdivision(posed)
      let points=plan.refinePositions(posed.vertices)
      doAssert points==posed.subdivide(level).vertices
      let cached=plan.posedMesh(points)
      let fresh=posed.toMesh(level)
      doAssert cached.triangles==fresh.triangles and cached.normals==fresh.normals
      doAssert cached.uv==fresh.uv and cached.varying==fresh.varying
    posed.varying[0][2]=1
    doAssert not plan.matchesSubdivision(posed)
    posed=cage
    posed.setCrease(3,4,0.3)
    doAssert not plan.matchesSubdivision(posed)
    posed=cage
    swap(posed.faces[0],posed.faces[1])
    doAssert not plan.matchesSubdivision(posed)
  echo "PASS bound Catmull-Clark replay, open edges, fractional creases and invalidation"

# 4. End-to-end coordinated portrait render check (frame 0 vs frame 48).
block:
  let cfg = take(width = 128, samples = 24, workers = 8, slices = 1)
  let f0 = expose(proc(t: Tick): Exposure = portrait(t, cells = 48, hairStrands = 600, bounces = 1), 0, cfg, linearOutput = true)
  let f1 = expose(proc(t: Tick): Exposure = portrait(t, cells = 48, hairStrands = 600, bounces = 1), 48, cfg, linearOutput = true)
  doAssert f0.names.len == 26 and f1.names.len == 26
  var hasTear, hasCaruncle, hasVellus, hasBaby = false
  for nm in f0.names:
    let s = string(nm)
    if s.endsWith("_tearMeniscus"): hasTear = true
    elif s.endsWith("_caruncle"): hasCaruncle = true
    elif s.endsWith("/vellus"): hasVellus = true
    elif s.endsWith("/babyHairs"): hasBaby = true
  doAssert hasTear and hasCaruncle and hasVellus and hasBaby
  doAssert f0.image.rgba != f1.image.rgba
  for c in f0.image.rgba: doAssert isFinite(c)
  echo "PASS coordinated portrait render (", f0.names.len, " parts, ", f0.faces, " tris)"
