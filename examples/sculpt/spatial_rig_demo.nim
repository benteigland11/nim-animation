## Zero-Coordinate Transforming Rig & Modular Console (`spatial-grammar`).
##
## Demonstrates the full procedural Nim middle layer without hand-typed part offsets:
##   1. `rigidAssembly` builds a 6-body mirrored mechanism by attaching faces & edges
##      directly into a compile-time validated `nim-physics` `const Recipe`.
##   2. `cladRigidTake` automatically dresses every moving rigid body from the baked
##      `nim-physics` take with lofted/tapered armor hulls, recessed face frames, angled
##      cooling louvres, perimeter hex bolts, fluted hinge collars, live telescoping
##      hydraulic struts, AND live-bending ribbed hydraulic service hoses!
##   3. `emitFaceSlide` rides a telescoping `pinnedSlide` tapered sensor pod on top of
##      the moving `nim-physics` mast, while `spatialAssembly` builds the modular pedestal.
import sculpt/[spatial_grammar, director, cinema, industrial]

const
  rigDuration* = Tick(192000) # 4.0 s at 48 kHz

  podAssembly* = rigidAssembly(rigDuration):
    base "core", size = vec3(0.54, 0.44, 0.48), center = vec3(0, 0.56, 0)
    hinged "core", "mast", facePosY, faceNegZ,
           size = vec3(0.22, 0.52, 0.22), mass = 18.0, gap = 0.012
    mirrored "core", "wing", facePosX, facePosY,
             size = vec3(0.09, 0.40, 0.42), mass = 6.5, gap = 0.012
    mirrored "wing", "flap", faceNegY, facePosX,
             size = vec3(0.08, 0.26, 0.36), mass = 3.2, gap = 0.012
    drive "mast", Tick(12000), Tick(72000), target = -38.0, torque = 800.0, frequency = 24.0
    drive "mast", Tick(120000), Tick(176000), target = 0.0, torque = 800.0, frequency = 24.0
    driveMirrored "wing", Tick(16000), Tick(84000), target = 78.0, torque = 320.0, frequency = 24.0
    driveMirrored "wing", Tick(112000), Tick(172000), target = 0.0, torque = 320.0, frequency = 24.0
    driveMirrored "flap", Tick(48000), Tick(104000), target = -55.0, torque = 140.0, frequency = 24.0
    driveMirrored "flap", Tick(112000), Tick(164000), target = 0.0, torque = 140.0, frequency = 24.0

  sensorSlide* = pinnedSlide(
    stroke = 0.16'f32, engagement = 0.016'f32, clearance = 0.008'f32,
    unlock = seconds(0.45'f32), clear = seconds(0.60'f32),
    depart = seconds(0.65'f32), arrive = seconds(1.65'f32),
    insert = seconds(1.75'f32), locked = seconds(1.90'f32))

proc addPedestalConsole*(art: var Sculpture, site: Mount) =
  ## Modular industrial pedestal derived directly from `core`'s bottom face—zero raw XYZ offsets!
  let paint = enamel(vec3(0.14, 0.17, 0.21), metal = 0.25, roughness = 0.38).sandCast
  let trim = enamel(vec3(0.32, 0.34, 0.38), metal = 0.88, roughness = 0.32).turnedSteel
  let screen = enamel(vec3(0.03, 0.12, 0.16), metal = 0.10, roughness = 0.16, glow = vec3(0.25, 0.65, 0.82))
  let brass = enamel(vec3(0.76, 0.60, 0.28), metal = 0.92, roughness = 0.28)
  let corePart = podAssembly.parts[podAssembly.partIndex("core")]
  let coreBox = makeBox(corePart.center, corePart.size, "core")
  let baseBox = attachOn(coreBox, faceNegY, vec3(0.48, 0.30, 0.46), tag = "pedestal")
  spatialAssembly art, site, baseBox:
    bevel = 0.008
    emit paint
    on facePosZ:
      frame(0.042, 0.018, trim, screen, bevel = 0.004, inset = 0.004, coreInset = 0.008)
      fasteners(brass, insetFromEdge = 0.020, pitch = 0.12, acrossFlats = 0.012, headHeight = 0.006)
    on facePosX:
      louvres(5, trim, slatDepth = 0.018, slatThickness = 0.005, tiltDeg = 34, marginU = 0.04, marginV = 0.04)
    on faceNegX:
      louvres(5, trim, slatDepth = 0.018, slatThickness = 0.005, tiltDeg = 34, marginU = 0.04, marginV = 0.04)
    on faceNegZ:
      grid(3, 2, 0.016, trim, gapU = 0.016, gapV = 0.016, inset = 0.004, marginU = 0.04, marginV = 0.04)
    attach faceNegY, vec3(0.60, 0.045, 0.58), inset = 0.001, tag = "plinth":
      bevel = 0.006
      tapered facePosY, trim, scaleU = 0.86, scaleV = 0.86

proc addMastSensorPod*(art: var Sculpture, rootMount: Mount, take: RigidTake,
                       t: Tick, style: RigCladStyle) =
  ## Guided `pinnedSlide` tapered sensor turret riding directly on the moving `nim-physics` mast!
  let mastIdx = podAssembly.partIndex("mast")
  let mastPart = podAssembly.parts[mastIdx]
  let mastMount = rootMount.child("mast_slide_host", take.rigidPose(mastIdx, t))
  let mastBox = originBox(mastPart.size, "mast")
  let sec = seconds(int64(t).float32 / 48000'f32)
  let (podMount, podBox, _) = art.emitFaceSlide(
    mastMount, mastBox, facePosY, sensorSlide, sec,
    carriageSize = vec3(0.20, 0.15, 0.22),
    railFinish = style.rodFinish, pinFinish = style.hardwareFinish, name = "sensor")
  let optic = enamel(vec3(0.04, 0.14, 0.18), metal = 0.10, roughness = 0.12, glow = vec3(0.42, 0.95, 1.15))
  spatialAssembly art, podMount, podBox:
    bevel = 0.006
    tapered facePosY, style.accentFinish, scaleU = 0.72, scaleV = 0.76, shiftV = -0.15
    on facePosZ:
      frame(0.024, 0.012, style.frameFinish, optic, bevel = 0.003, inset = 0.003, coreInset = 0.005)
      fasteners(style.hardwareFinish, insetFromEdge = 0.012, pitch = 0.09, acrossFlats = 0.008, headHeight = 0.004)

proc rigStyle*(): RigCladStyle =
  result = defaultRigCladStyle(
    armorFinish = enamel(vec3(0.13, 0.14, 0.17), metal = 0.65, roughness = 0.36).sandCast,
    frameFinish = enamel(vec3(0.28, 0.31, 0.36), metal = 0.88, roughness = 0.30).turnedSteel,
    accentFinish = enamel(vec3(0.66, 0.15, 0.09), metal = 0.22, roughness = 0.32),
    hardwareFinish = enamel(vec3(0.76, 0.62, 0.30), metal = 0.94, roughness = 0.24).turnedSteel,
    rodFinish = enamel(vec3(0.88, 0.90, 0.93), metal = 0.98, roughness = 0.10),
    hullKind = hkLoftedArmor)
  result.addHoses = true
  result.addLouvres = true

when isMainModule:
  import std/os
  if paramCount() < 1:
    quit "Usage: spatial_rig_demo PLAN.json [TAKE.json OUT_PREFIX]"
  podAssembly.writePlan(paramStr(1))
  echo "Wrote rigid plan -> ", paramStr(1), " (", podAssembly.parts.len, " parts, ",
       podAssembly.hinges.len, " hinges, ", podAssembly.drives.len, " drives)"
  if paramCount() >= 3:
    let take = podAssembly.readRigid(paramStr(2))
    let style = rigStyle()
    let floorMat = enamel(vec3(0.24, 0.25, 0.27), metal = 0.0, roughness = 0.78)
    let floorMesh = beveledBoxMesh(makeBox(vec3(0, -0.025, 0), vec3(8.0, 0.05, 8.0), "floor"), 0.002)
    proc studioSky(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
      let up = clamp(ray.rawVec3[1], 0'f32, 1'f32)
      vec3(0.62, 0.66, 0.72) * (1'f32 - up) + vec3(0.32, 0.42, 0.58) * up
    proc shot(t: Tick): Exposure =
      result = composeShot(t, worldPoint(1.55, 1.38, 2.15), worldPoint(0.0, 0.72, 0.0))
      result.light.illuminate(sunlight(worldDirection(0.62, 0.58, 0.52), vec3(4.5, 4.2, 3.8), degrees(4)),
                              studioSky, 2)
      result.light.film = fmAgX
      result.art.put(root(), "floor", floorMesh, floorMat)
      result.art.addPedestalConsole(root())
      result.art.cladRigidTake(root(), podAssembly, take, t, style)
      result.art.addMastSensorPod(root(), take, t, style)
    let cfg = take(width = 560, samples = 10, workers = 8, height = 380)
    for f in [0, 48]:
      let frame = expose(shot, f, cfg)
      let outPath = paramStr(3) & "_" & $f
      writeFrame(frame, outPath)
      echo "Rendered dressed nim-physics frame ", f, " -> ", outPath & ".ppm (", frame.faces, " tris)"
