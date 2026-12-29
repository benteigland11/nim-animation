## Wave 3 UX Surface-Network Bodywork Proof — Mark IV Red GT Front-End Study
## Compound-curved supercar front-end via `surfaceNetwork` + `mech_kit` + `palette` (~178 LOC).
import std/[json, os, strutils]
import sculpt/[compose, preflight, surface_network, mech_kit, class_a_surface]
from sculpt/auto_body import addAutoWheel

proc buildFrontEndNetwork*(): SurfaceNetwork =
  surfaceNetwork("mark_iv_gt_front"):
    curve centerline,  bezier((0.00, 0.36, 2.26), (0.00, 0.58, 1.88), (0.00, 0.72, 1.28), (0.00, 0.78, 0.42))
    curve fenderSeam,  bezier((0.58, 0.39, 2.15), (0.64, 0.65, 1.76), (0.66, 0.75, 1.22), (0.68, 0.79, 0.42))
    curve fenderOuter, bezier((0.88, 0.34, 2.02), (0.98, 0.74, 1.66), (0.99, 0.82, 1.18), (0.95, 0.66, 0.42))
    curve noseLip,     bezier((0.00, 0.36, 2.26), (0.21, 0.37, 2.25), (0.42, 0.38, 2.21), (0.58, 0.39, 2.15))
    curve cowlLine,    bezier((0.00, 0.78, 0.42), (0.24, 0.785, 0.42), (0.48, 0.79, 0.42), (0.68, 0.79, 0.42))
    curve fenderNoseR, bezier((0.58, 0.39, 2.15), (0.70, 0.38, 2.12), (0.80, 0.36, 2.08), (0.88, 0.34, 2.02))
    curve fenderCowlR, bezier((0.68, 0.79, 0.42), (0.79, 0.76, 0.42), (0.89, 0.72, 0.42), (0.95, 0.66, 0.42))
    curve noseCenter,  bezier((0.00, 0.36, 2.26), (0.00, 0.30, 2.33), (0.00, 0.21, 2.32), (0.00, 0.14, 2.24))
    curve noseEdgeR,   bezier((0.58, 0.39, 2.15), (0.60, 0.32, 2.21), (0.60, 0.22, 2.20), (0.58, 0.14, 2.12))
    curve chinLip,     bezier((0.00, 0.14, 2.24), (0.21, 0.14, 2.23), (0.42, 0.14, 2.19), (0.58, 0.14, 2.12))
    curve cheekOuterR, bezier((0.88, 0.34, 2.02), (0.90, 0.28, 2.06), (0.89, 0.20, 2.04), (0.86, 0.14, 1.98))
    curve cheekChinR,  bezier((0.58, 0.14, 2.12), (0.69, 0.14, 2.09), (0.78, 0.14, 2.04), (0.86, 0.14, 1.98))
    # Rear-of-wheel lower side sill sharing exact upper crest `subCurve(fenderOuter, 0.76, 1.0)`
    curve sideCrest,   subCurve(fenderOuter, 0.76, 1.0)
    curve sillLine,    bezier((0.93, 0.14, 0.921), (0.94, 0.14, 0.75), (0.94, 0.14, 0.58), (0.92, 0.14, 0.42))
    curve sillFrontR,  bezier((0.9696, 0.7326, 0.921), (0.975, 0.52, 0.921), (0.96, 0.31, 0.921), (0.93, 0.14, 0.921))
    curve sillRearR,   bezier((0.95, 0.66, 0.42), (0.96, 0.48, 0.42), (0.95, 0.30, 0.42), (0.92, 0.14, 0.42))
    curve fenderSeamL,  mirrorX(fenderSeam)
    curve fenderOuterL, mirrorX(fenderOuter)
    curve fenderNoseL,  reverse(mirrorX(fenderNoseR))
    curve fenderCowlL,  reverse(mirrorX(fenderCowlR))
    curve noseEdgeL,    mirrorX(noseEdgeR)
    curve cheekOuterL,  mirrorX(cheekOuterR)
    curve cheekChinL,   reverse(mirrorX(cheekChinR))
    curve sideCrestL,   reverse(mirrorX(sideCrest))
    curve sillLineL,    reverse(mirrorX(sillLine))
    curve sillFrontL,   mirrorX(sillFrontR)
    curve sillRearL,    mirrorX(sillRearR)

    panel hood:
      bounds centerline, fenderSeam, noseLip, cowlLine; grid 8, 8; gap 0.004; flange 0.015; subdiv 2; mirrorX true
    panel fenderR:
      bounds fenderSeam, fenderOuter, fenderNoseR, fenderCowlR; grid 6, 8; gap 0.004; flange 0.015; subdiv 2
    panel fenderL:
      bounds fenderOuterL, fenderSeamL, fenderNoseL, fenderCowlL; grid 6, 8; gap 0.004; flange 0.015; subdiv 2
    panel noseBumper:
      bounds noseCenter, noseEdgeR, noseLip, chinLip; grid 8, 6; gap 0.004; flange 0.015; subdiv 2; mirrorX true; flipNormal true
    panel cheekR:
      bounds noseEdgeR, cheekOuterR, fenderNoseR, cheekChinR; grid 5, 5; gap 0.004; flange 0.015; subdiv 2; flipNormal true
    panel cheekL:
      bounds cheekOuterL, noseEdgeL, fenderNoseL, cheekChinL; grid 5, 5; gap 0.004; flange 0.015; subdiv 2; flipNormal true
    panel sideSill:
      bounds sillFrontR, sillRearR, sideCrest, sillLine; grid 6, 6; gap 0.004; flange 0.015; subdiv 2; flipNormal true
    panel sideSillL:
      bounds sillRearL, sillFrontL, sideCrestL, sillLineL; grid 6, 6; gap 0.004; flange 0.015; subdiv 2; flipNormal true

    recess hoodVent:
      on hood; uv 0.28..0.82, 0.34..0.64; depth 0.048
    recess headlampR:
      on fenderR; uv 0.16..0.84, 0.08..0.34; depth 0.056
    recess headlampL:
      on fenderL; uv 0.16..0.84, 0.08..0.34; depth 0.056
    recess grilleMouth:
      on noseBumper; uv 0.06..0.78, 0.32..0.76; depth 0.055

proc emitHeadlampOptics(art: var Sculpture, car: Mount, net: SurfaceNetwork, recessName: string) =
  let bucket = car.child(recessName & "_optics", inOpening(net, recessName, offset = 0.001'f32))
  let dark = paintMatteBlack(); let chrome = chromeTrim(); let glass = clearGlass()
  let amber = enamelHex("#FF9800", roughness = 0.14'f32, glow = vec3(2.8'f32, 0.96'f32, 0.08'f32))
  let xenon = enamelHex("#EAF4FF", roughness = 0.08'f32, glow = vec3(3.4'f32, 3.5'f32, 3.8'f32))
  art.put(bucket, "housing", assemblyPlate(0.08'f32), dark, moveBy(0, 0.004, 0) * stretch(0.112, 0.008, 0.190))
  art.put(bucket, "bezel_main", torus(0.032, 0.005, sides = 24, slices = 8), chrome, moveBy(0.0, 0.014, -0.040))
  art.put(bucket, "proj_bulb", ball(0.018'f32, sides = 18, slices = 10), xenon, moveBy(0.0, 0.012, -0.040))
  art.put(bucket, "lens_main", ball(0.028'f32, sides = 24, slices = 12), glass, moveBy(0.0, 0.018, -0.040) * stretch(1.0, 0.48, 1.0))
  art.put(bucket, "bezel_hi", torus(0.022, 0.004, sides = 20, slices = 8), chrome, moveBy(0.0, 0.013, 0.024))
  art.put(bucket, "lens_hi", ball(0.019'f32, sides = 20, slices = 10), glass, moveBy(0.0, 0.016, 0.024) * stretch(1.0, 0.48, 1.0))
  art.put(bucket, "turn_bulb", cylinderMesh(0.011, 0.009, sides = 16), amber, moveBy(0.0, 0.011, 0.068))
  art.put(bucket, "cover_lens", assemblyPlate(0.14'f32), glass, moveBy(0.0, 0.026, 0.0) * stretch(0.116, 0.005, 0.196))

proc emitGtFrontEnd*(art: var Sculpture, site: Mount, net: SurfaceNetwork) =
  let car = site.child("gt_front", identityPose())
  let bodyPaint = markIVClearcoat(stripeHalfWidth = 0.125'f32, stripeGap = 0.040'f32, rockerYMax = 0.23'f32)
  let dark = paintMatteBlack(); let steel = brushedAluminum(); let chrome = chromeTrim(); let white = paintWarmWhite()
  art.emitNetwork(car, net, defaultFinish = bodyPaint)
  art.put(car, "chassis_core", assemblyPlate(0.04'f32), dark, moveBy(0.0, 0.26, 1.16) * stretch(1.14, 0.24, 1.38))
  art.put(car, "bulkhead", assemblyPlate(0.04'f32), dark, moveBy(0.0, 0.42, 0.46) * stretch(1.78, 0.54, 0.08))
  art.put(car, "aero_splitter", assemblyPlate(0.10'f32), dark, moveBy(0.0, 0.128, 2.04) * stretch(1.68, 0.022, 0.34))
  art.emitHeadlampOptics(car, net, "headlampR")
  art.emitHeadlampOptics(car, net, "headlampL")
  let ventR = inOpening(net, "hoodVent", offset = 0.006'f32) * pitchDeg(-90'f32)
  let ventL = inOpening(net, "hoodVent", offset = 0.006'f32, mirrorSide = true) * pitchDeg(-90'f32)
  let grilleR = inOpening(net, "grilleMouth", offset = 0.006'f32) * pitchDeg(-90'f32)
  let grilleL = inOpening(net, "grilleMouth", offset = 0.006'f32, mirrorSide = true) * pitchDeg(-90'f32)
  let badgePose = onSurface(net, "hood", 0.0'f32, 0.08'f32, offset = 0.001'f32) * pitchDeg(-90'f32)
  let sillR = onSurface(net, "sideSill", 0.50'f32, 0.52'f32, offset = 0.002'f32) * pitchDeg(-90'f32)
  let sillL = onSurface(net, "sideSillL", 0.50'f32, 0.52'f32, offset = 0.002'f32) * pitchDeg(-90'f32)
  let b0 = apply(alongSeam(net, "chinLip", 0.10'f32, vec3(0, 0, 1), offset = 0.004'f32), localPoint(0, 0, 0)).rawVec3
  let b1 = apply(alongSeam(net, "chinLip", 0.90'f32, vec3(0, 0, 1), offset = 0.004'f32), localPoint(0, 0, 0)).rawVec3
  detailPass art, car:
    louvreBank "hood_louvres_r", ventR, 0.28'f32, 0.40'f32, 7, 26'f32, 0.022'f32, dark
    louvreBank "hood_louvres_l", ventL, 0.28'f32, 0.40'f32, 7, 26'f32, 0.022'f32, dark
    louvreBank "grille_r", grilleR, 0.36'f32, 0.09'f32, 4, 8'f32, 0.020'f32, dark
    louvreBank "grille_l", grilleL, 0.36'f32, 0.09'f32, 4, 8'f32, 0.020'f32, dark
    layeredStack "nose_badge", badgePose, 0.042'f32, 0.012'f32, 6, paintMarkIVRed(), steel, chrome
    boltRow "splitter_bolts_r", b0, b1, vec3(0, 0.25, 1), 6, 0.006'f32, 0.005'f32, chrome
    boltRow "splitter_bolts_l", vec3(-b0[0], b0[1], b0[2]), vec3(-b1[0], b1[1], b1[2]), vec3(0, 0.25, 1), 6, 0.006'f32, 0.005'f32, chrome
    louvreBank "sill_vent_r", sillR, 0.18'f32, 0.22'f32, 5, 22'f32, 0.016'f32, dark
    louvreBank "sill_vent_l", sillL, 0.18'f32, 0.22'f32, 5, 22'f32, 0.016'f32, dark
    clippedDecal "sill_stripe_r", sillR, [-0.19'f32, -0.22'f32], [0.19'f32, 0.22'f32],
                 angledStripePoly(0'f32, -0.15'f32, 0.24'f32, 0.022'f32, 0'f32), white, 0.002'f32, 0.001'f32
    clippedDecal "sill_stripe_l", sillL, [-0.19'f32, -0.22'f32], [0.19'f32, 0.22'f32],
                 angledStripePoly(0'f32, -0.15'f32, 0.24'f32, 0.022'f32, 0'f32), white, 0.002'f32, 0.001'f32
  for side in [(-1'f32, "wheel_FL"), (1'f32, "wheel_FR")]:
    let wMount = car.child(side[1], moveBy(side[0] * 0.77'f32, 0.328'f32, 1.32'f32))
    art.addAutoWheel(wMount, "assy", outerR = 0.328'f32, width = 0.245'f32, sideSign = side[0])

proc buildUxSurfaceProof*(net: SurfaceNetwork): ComposedScene =
  var cl = defaultEnvClimate()
  cl.sunDir = sunFromAngles(55'f32, 24'f32)
  cl.sunColor = vec3(15.2'f32, 12.4'f32, 9.0'f32); cl.sunDiameterDeg = 1.4'f32; cl.sunKelvin = 4800'f32
  cl.skyHorizon = vec3(1.52'f32, 1.58'f32, 1.70'f32); cl.skyZenith = vec3(0.06'f32, 0.18'f32, 0.54'f32)
  cl.film = fmAgX; cl.bounces = 3; cl.exposure = 0.96'f32
  cl.bloom = 0.05'f32; cl.halation = 0.01'f32; cl.grain = 0.01'f32; cl.vignette = 0.12'f32; cl.contactRange = 0.45'f32
  let grade = printStock(streak = 0.08'f32, span = 0.028'f32, contrast = 1.04'f32)
  let lk = SceneLook(name: "gt_golden_tarmac", climate: checkedClimate(cl), sky: automotiveDaylightSky,
                     hasPrintStock: true, printGrade: grade)
  composeScene("ux_surface_network_proof"):
    look lk
    set:
      yard size = 180.0, finish = weatheredAsphalt(), centerZ = 1.2
    fx:
      opticalPrint grade
    cameras:
      cut "front34",          at = Tick(0),    eye = (3.05, 0.92, 4.30), aim = (-0.02, 0.38, 1.30), mm = 42, fstop = 5.6
      cut "headlamp_closeup", at = Tick(2000), eye = (1.68, 0.72, 3.25), aim = (0.04, 0.35, 1.48), mm = 26, fstop = 5.6
      cut "high_34",          at = Tick(4000), eye = (2.65, 2.38, 4.10), aim = (0.00, 0.28, 1.32), mm = 32, fstop = 5.6
    layer:
      ex.art.emitGtFrontEnd(root(), net)
      let rig = root().child("auto_refl_rig", identityPose())
      ex.art.stripSoftbox(rig, "overhead_spine", moveBy(0.25'f32, 6.2'f32, 1.35'f32) * pitchDeg(90'f32),
                          width = 1.6'f32, height = 4.6'f32, radiance = vec3(6.6, 6.7, 7.0), blades = 2, gap = 0.20'f32)
      ex.art.stripSoftbox(rig, "shoulder_ribbon", moveBy(-3.8'f32, 5.2'f32, 1.20'f32) * yawDeg(90'f32) * pitchDeg(48'f32),
                          width = 4.2'f32, height = 0.8'f32, radiance = vec3(4.2, 4.4, 4.8), blades = 2, gap = 0.16'f32)

proc parseFrames(): seq[int] =
  var raw = "0,1,2"
  for i in 1 .. paramCount():
    if paramStr(i).startsWith("--frames="): raw = paramStr(i)["--frames=".len .. ^1]
  for tok in raw.split(','):
    if tok.strip().len > 0: result.add parseInt(tok.strip())
  if result.len == 0: result = @[0, 1, 2]

proc buildAuditJson(scRep: SceneAuditReport, seamRep: NetworkAuditReport): JsonNode =
  result = scRep.toJson()
  var maxErrMm = 0.0'f32
  for s in seamRep.seamChecks: maxErrMm = max(maxErrMm, s.maxErrorM * 1000'f32)
  result["seamAudit"] = %*{"ok": seamRep.ok, "panelCount": seamRep.panelCount, "totalTriangles": seamRep.totalTriangles,
    "seamCount": seamRep.seamChecks.len, "maxGapErrorMm": maxErrMm, "errors": seamRep.errors}
  result["ok"] = %(scRep.ok and seamRep.ok)

when isMainModule:
  let net = buildFrontEndNetwork()
  let seamRep = auditNetworkSeams(net, maxGapErrorM = 0.0015'f32, samples = 17)
  let scene = buildUxSurfaceProof(net)
  var inspectMode = false
  for i in 1 .. paramCount(): (if paramStr(i) == "--inspect": inspectMode = true)
  let scRep = auditScene(scene, sampleFrames = if inspectMode: parseFrames() else: @[0, 1, 2])
  let auditPayload = buildAuditJson(scRep, seamRep).pretty() & "\n"
  if inspectMode:
    echo auditPayload
    if not (scRep.ok and seamRep.ok): quit(1)
  else:
    const outDir = "build/ux_surface_proof"
    createDir(outDir)
    writeFile(outDir / "audit.json", auditPayload)
    doAssert seamRep.ok, "Seam audit failed: " & seamRep.errors.join("; ")
    doAssert scRep.ok and scRep.warnCount == 0, formatReport(scRep)
    let cfg = take(width = 640, samples = 22, workers = 8, height = 360).cinematic
    for item in [(0, "front34"), (1, "headlamp_closeup"), (2, "high_34")]:
      let rf = scene.renderFrame(item[0], cfg, outDir / item[1], exportPng = true)
      echo "Rendered ", outDir / item[1], ".png (tris=", rf.faces, ", shot=", rf.cameraCue, ")"
