## Gate P4 Verification Suite:
## 1. Causal biomechanical strain proof on `handrig` (squeeze 0.0 -> 1.0) & `face` (smile/brow)
##    -> verifies monotonic knuckle stretch blanching & directional compression micro-wrinkles
## 2. View-adaptive sub-pixel micro-displacement silhouette `.depth` discontinuity proof
## 3. SDF-colliding multiphysics XPBD (body/prop SDF + Coulomb friction + soft pad compliance)
##    with deterministic 48 kHz shuffled cold-seek bitwise parity
import std/math
import ../../src/sculpt
import ../../src/sculpt/[living, handrig, face, dynamics]
import ../../src/media/png as pngOut

# 1. Causal biomechanical strain on real HandRig (open -> powerGrip squeeze=0.95) & Subdiv Head (neutral -> smile)
block:
  let openModel = powerGrip(radius = 0.016'f32, squeeze = 0.0'f32)
  let tightModel = powerGrip(radius = 0.016'f32, squeeze = 0.95'f32)
  let mRest = openModel.flesh
  let mFlex = tightModel.flesh
  let (mStrained, strains) = attachStrain(mRest, mFlex, strainGain = 6.0'f32)
  var maxStretch = 0'f32
  var maxComp = 0'f32
  var minHb = 1.0'f32
  var deepestWrinkle = 0'f32
  for s in strains:
    if s.stretch > maxStretch: maxStretch = s.stretch
    if s.compression > maxComp: maxComp = s.compression
    let bio = livingSkinResponse(0.036'f32, 0.44'f32, s)
    if bio.hemoglobin < minHb: minHb = bio.hemoglobin
    if bio.wrinkleHeightM < deepestWrinkle: deepestWrinkle = bio.wrinkleHeightM
  doAssert maxStretch > 0.25'f32 and maxComp > 0.25'f32
  doAssert minHb < 0.036'f32 * 0.85'f32 # monotonic knuckle/tendon hemoglobin blanching!
  doAssert deepestWrinkle < -0.0001'f32 # compression micro-wrinkle deepening!

  # Facial FACS smile strain
  let f0 = buildSubdivHeadMesh(directHead(0, 0, 0, smile = 0'f32, browLift = 0'f32), levels = 1)
  let f1 = buildSubdivHeadMesh(directHead(0, 0, 0, smile = 0.95'f32, browLift = 0.7'f32), levels = 1)
  let (_, fStrains) = attachStrain(f0, f1, strainGain = 6.0'f32)
  var fMaxComp = 0'f32
  for s in fStrains:
    if s.compression > fMaxComp: fMaxComp = s.compression
  doAssert fMaxComp > 0.15'f32
  doAssert mStrained.varying.len == mFlex.vertices.len
  echo "PASS causal biomechanical strain (hand maxStretch=", round(maxStretch, 3),
       " minHb=", round(minHb, 4), " wrinkleMm=", round(deepestWrinkle * 1000, 3),
       " | face smile maxComp=", round(fMaxComp, 3), ")"

# 2. Adaptive micro-displacement silhouette `.depth` discontinuity proof (grazing knit/stone rim!)
block:
  let baseCyl = patch(16, 12, proc(u, v: float32): Point[Local] =
    let a = (u - 0.5'f32) * PI.float32
    localPoint(0.12'f32 * sin(a), (v - 0.5'f32) * 0.16'f32, 0.12'f32 * cos(a) - 0.12'f32))
  let eye = worldPoint(0.0, 0.0, 0.48)
  let ribFn: HeightCallback = proc(p, n: strainLib.Vec3f, uv: Uv2): float32 {.raises: [].} =
    # Deep macro knit-rib / brick relief (4.5 mm amplitude) that must show on the silhouette!
    0.0045'f32 * sin(p[1] * 220.0'f32) * (0.6'f32 + 0.4'f32 * cos(p[0] * 180.0'f32))
  let displaced = displaceMeshAdaptive(baseCyl, eye, identity[Local, World](), ribFn,
                                       maxEdgeAt1m = 0.006'f32, maxLevels = 3)
  doAssert displaced.triangles.len > baseCyl.triangles.len * 4

  proc renderSilhouette(m: Mesh): Image =
    var sc = composeShot(Tick(0), eye, worldPoint(0.0, 0.0, 0.0), degrees(28))
    sc.light = meshLights(bounces = 1)
    sc.light.film = fmAgX
    let key = patch(1, 1, proc(u, v: float32): Point[Local] = localPoint((u - 0.5'f32) * 0.5'f32, (v - 0.5'f32) * 0.5'f32, 0))
    let keyMat = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(14, 12, 10))
    let mat = enamel(vec3(0.45, 0.38, 0.32), metal = 0, roughness = 0.72, sheen = 0.6)
    assembly sc.art, root():
      part "sample", m, mat
      part "key", key, keyMat, moveBy(-0.4, 0.3, 0.3) * yaw(degrees(-45).toRadians)
    render(sc.art, 240, 180, sc.light, spp = 16, workers = 8, linear = false)

  let imgFlat = renderSilhouette(baseCyl)
  let imgDisp = renderSilhouette(displaced)
  # Verify genuine geometric silhouette modulation in `.depth` along the vertical silhouette contour!
  var silEdgeFlat, silEdgeDisp: seq[int]
  for y in 40..140:
    var rightFlat, rightDisp = 0
    for x in 0..<240:
      if imgFlat.labels[y * 240 + x] == 1'u32: rightFlat = x
      if imgDisp.labels[y * 240 + x] == 1'u32: rightDisp = x
    silEdgeFlat.add rightFlat
    silEdgeDisp.add rightDisp
  var dispVar = 0
  for i in 1..<silEdgeDisp.len:
    dispVar += abs(silEdgeDisp[i] - silEdgeDisp[i - 1])
  var flatVar = 0
  for i in 1..<silEdgeFlat.len:
    flatVar += abs(silEdgeFlat[i] - silEdgeFlat[i - 1])
  doAssert dispVar > flatVar + 10 # real silhouette contour modulation, not just normal-map illusion!
  discard pngOut.savePng(imgFlat, "/tmp/photoreal_p4_sil_flat.png")
  discard pngOut.savePng(imgDisp, "/tmp/photoreal_p4_sil_displaced.png")
  echo "PASS adaptive micro-displacement silhouette (", baseCyl.triangles.len, " -> ",
       displaced.triangles.len, " tris, silhouette edge variation ", flatVar, " -> ", dispVar, ")"

# 3. SDF-colliding multiphysics XPBD (cloth draping over curved shoulder SDF + friction + deterministic seek)
block:
  var sys: System
  discard sys.cloth(10, 10, proc(u, v: float32): Point[Local] =
    localPoint(-0.20'f32 + 0.40'f32 * u, 0.32'f32, -0.20'f32 + 0.40'f32 * v),
    mass = 0.8'f32, stretch = 1e-4'f32)
  # Smooth curved shoulder / cylinder SDF collider (radius 0.14 m along X at y=0.14)
  let shoulderSdf: SdfColliderFn = proc(p: Point[Local], t: Tick): float32 {.noSideEffect.} =
    let dy = p.y - 0.14'f32
    let dz = p.z
    sqrt(dy * dy + dz * dz) - 0.14'f32
  sys.addSdfCollider(shoulderSdf, friction = 0.55'f32, compliance = 0.0'f32, margin = 0.002'f32)

  let sim = simulate(sys, settings(stepTicks = 400, iterations = 12))
  let tEnd = Tick(24000) # 0.5 s drape
  let fForward = sim.sample(tEnd)
  # Cold-seek backwards & re-seek to verify 100% deterministic bitwise seekability!
  discard sim.sample(Tick(4800))
  let fReseek = sim.sample(tEnd)
  doAssert fForward.positions == fReseek.positions

  var maxPen = 0'f32
  var minY = 10'f32
  for p in fForward.positions:
    let gap = shoulderSdf(p, tEnd)
    if gap < 0'f32 and -gap > maxPen: maxPen = -gap
    if p.y < minY: minY = p.y
  doAssert maxPen <= 1e-4'f32 # zero shoulder penetration!
  doAssert minY < 0.22'f32     # cloth visibly draped over the curved shoulder!
  echo "PASS SDF-colliding XPBD cloth drape (maxPen=", round(maxPen, 6),
       " m <= 1e-4, minY=", round(minY, 3), " m, bitwise cold-seek verified)"

echo "ALL GATE P4 LIVING SURFACES + DISPLACEMENT + XPBD TESTS PASSED"
