## IRONCLAD — Heavy-Weight Tracked Armored Crawler / Crane Walker (`Transformer #2`).
## Proves the declarative Transformer Compiler (`rigidAssembly` + `groundedRig` +
## `vehicleShell` + `morphPlan` + `cladPoseTable` + `sceneStage`) in ~212 lines.
from ../transformers/cast_strength import Machine, physicalModel
const crawlerStrength* = physicalModel(Machine.ironclad)
import std/[math, strutils]
import sculpt/[grounded_rig, morph_plan, scene_stage]

const
  ironcladDuration* = Tick(240000) # 5.0 s @ 48 kHz
  ironcladUpperBody* = ["chassis", "turret", "boom", "arm.L", "arm.R"]

  # 1. Zero-coordinate 9-body `nim-physics` crawler -> crane-walker rig.
  ironcladRig* = rigidAssembly(ironcladDuration):
    base "chassis", size = vec3(1.16, 0.50, 1.18), center = vec3(0, 0.72, 0), mass = 0.0
    hinged "chassis", "turret", facePosY, faceNegZ, size = vec3(1.04, 0.50, 1.14), mass = 120.0, gap = 0.025
    hinged "turret", "boom", facePosY, faceNegZ, size = vec3(0.40, 0.28, 1.10), mass = 42.0, gap = 0.025
    mirrored "chassis", "leg", faceNegY, faceNegZ, size = vec3(0.46, 0.38, 1.56), mass = 68.0, gap = 0.025, align = 2.54
    mirrored "leg", "foot", facePosZ, facePosY, size = vec3(0.52, 0.34, 0.64), mass = 34.0, gap = 0.025
    mirrored "turret", "arm", facePosX, facePosZ, size = vec3(0.32, 0.42, 1.06), mass = 38.0, gap = 0.035

    # Phase 1 -> 2 (1.30..1.95 s): drop twin crawler tracks into upright legs & flat boots.
    driveMirrored "leg", Tick(62400), Tick(93600), target = 86.0, torque = 3600.0, frequency = 18.0
    driveMirrored "foot", Tick(62400), Tick(93600), target = 86.0, torque = 1800.0, frequency = 18.0
    # Phase 2 -> 3 (1.85..3.45 s): stand crane torso upright, hoist boom, splay heavy arms.
    drive "turret", Tick(88800), Tick(156000), target = 76.0, torque = 3800.0, frequency = 18.0
    drive "boom", Tick(105600), Tick(163200), target = 12.0, torque = 1600.0, frequency = 18.0
    driveMirrored "arm", Tick(105600), Tick(165600), target = 24.0, torque = 1500.0, frequency = 18.0

  headSlide* = pinnedSlide(
    stroke = 0.22'f32, engagement = 0.020'f32, clearance = 0.010'f32,
    unlock = seconds(2.40'f32), clear = seconds(2.58'f32), depart = seconds(2.65'f32),
    arrive = seconds(3.45'f32), insert = seconds(3.55'f32), locked = seconds(3.72'f32))

proc ironcladStyle*(): RigCladStyle =
  result = defaultRigCladStyle(
    armorFinish = enamel(vec3(0.18, 0.20, 0.23), metal = 0.78, roughness = 0.32).brushedStock,
    frameFinish = enamel(vec3(0.10, 0.11, 0.13), metal = 0.84, roughness = 0.30).turnedSteel,
    accentFinish = enamel(vec3(0.86, 0.56, 0.06), metal = 0.18, roughness = 0.24, coat = 0.85).coachPaint,
    hardwareFinish = enamel(vec3(0.78, 0.62, 0.24), metal = 0.94, roughness = 0.20).turnedSteel,
    rodFinish = enamel(vec3(0.90, 0.92, 0.95), metal = 0.98, roughness = 0.07),
    hullKind = hkLoftedArmor)
  result.addHoses = true
  result.addLouvres = true
  result.addFasteners = false

# 2. Heavy-Weight Grounding: zero floating, zero skating, damped gravity-sag, CoM sway.
proc ironcladGrounding*(): GroundedRigPlan =
  let heavySway = loadTransfer(
    height = 1.65'f32, before = vec3(0, 0, 0),
    support = vec3(0.085, 0, 0.035), after = vec3(0, 0, 0),
    lift = Tick(105600), land = Tick(163200))
  groundedRig:
    floorY = 0.0'f32
    approach(t):
      let rem = 1'f32 - clamp(int64(t).float32 / 62400'f32, 0'f32, 1'f32)
      vec3(0'f32, 0'f32, -4.2'f32 * rem * rem)
    tread "leg.R", activeFrom = Tick(0), activeUntil = Tick(76800)
    tread "leg.L", activeFrom = Tick(0), activeUntil = Tick(76800)
    sole "foot.R", activeFrom = Tick(72000), activeUntil = ironcladDuration
    sole "foot.L", activeFrom = Tick(72000), activeUntil = ironcladDuration
    pin "foot.R", localAnchor = vec3(0, -0.17, 0), pinStart = Tick(96000), pinEnd = ironcladDuration
    pin "foot.L", localAnchor = vec3(0, -0.17, 0), pinStart = Tick(96000), pinEnd = ironcladDuration
    sway heavySway, blendInStart = Tick(96000), blendInEnd = Tick(110400),
         blendOutStart = Tick(172800), blendOutEnd = Tick(196800), gain = 1.0'f32
    weightHit "brake_slam", Tick(62400), sagMeters = 0.075'f32, pitchNodDeg = 3.2'f32,
              freqHz = 2.6'f32, damping = 0.54'f32, impulse = 1.8'f32, supportPart = "leg.R"
    weightHit "foot_plant", Tick(96960), sagMeters = 0.085'f32, pitchNodDeg = 2.4'f32,
              freqHz = 2.4'f32, damping = 0.50'f32, impulse = 2.4'f32, supportPart = "foot.R"
    weightHit "lock_in", Tick(170400), sagMeters = 0.045'f32, pitchNodDeg = 1.4'f32,
              freqHz = 3.0'f32, damping = 0.56'f32, impulse = 1.5'f32, supportPart = "foot.L"

# 3. Vehicle-First Closed Silhouette with Clipped Caterpillar-Amber Livery Bands.
proc ironcladShell*(): VehicleShellPlan =
  let catYellow  = enamel(vec3(0.86, 0.57, 0.06), metal = 0.16, roughness = 0.24, coat = 0.85).coachPaint
  let safetyBand = enamel(vec3(0.96, 0.74, 0.09), metal = 0.10, roughness = 0.20, coat = 0.80)
  let gunmetal   = enamel(vec3(0.15, 0.16, 0.19), metal = 0.80, roughness = 0.32).brushedStock
  let rubber     = enamel(vec3(0.05, 0.05, 0.055), metal = 0.04, roughness = 0.84)
  let env = makeBox([0'f32, 0.92'f32, 0.30'f32], [2.42'f32, 1.84'f32, 2.84'f32], "ironclad_env")
  vehicleShell("ironclad", env):
    livery(0.56'f32, 0.72'f32, safetyBand, thickness = 0.005'f32,
           faces = {facePosX, faceNegX, facePosZ, faceNegZ})
    zone("glacis_hood", makeBox([0'f32, 0.74'f32, 0.92'f32], [1.08'f32, 0.44'f32, 0.68'f32]),
         "chassis", catYellow, trimFinish = gunmetal, hullKind = hkTaperedCap,
         taperFace = facePosZ, taperScaleU = 0.86'f32, taperScaleV = 0.76'f32,
         dockDelta = moveBy(0'f32, -0.22'f32, -0.34'f32) * pitch(radians(1.40'f32)),
         moveStart = Tick(76800), moveEnd = Tick(134400))
    zone("counterweight", makeBox([0'f32, 0.74'f32, -0.82'f32], [1.12'f32, 0.48'f32, 0.44'f32]),
         "chassis", gunmetal, trimFinish = gunmetal,
         addLouvres = true, louvreFace = faceNegZ, louvreCount = 5,
         addFasteners = true, fastenerFace = facePosY)
    zone("cab_canopy", makeBox([0'f32, 1.26'f32, 0.02'f32], [0.96'f32, 0.48'f32, 1.10'f32]),
         "turret", catYellow, trimFinish = gunmetal, hullKind = hkTaperedCap,
         taperFace = facePosY, taperScaleU = 0.82'f32, taperScaleV = 0.80'f32,
         addLouvres = true, louvreFace = faceNegZ, louvreCount = 4)
    zone("crane_jib", makeBox([0'f32, 1.66'f32, 0.22'f32], [0.38'f32, 0.26'f32, 1.64'f32]),
         "boom", catYellow, trimFinish = gunmetal,
         addFasteners = true, fastenerFace = facePosY, useLivery = false)
    mirroredZone("track_skirt", makeBox([0.89'f32, 0.62'f32, 0.19'f32], [0.48'f32, 0.34'f32, 1.52'f32]),
                 "leg", gunmetal, trimFinish = gunmetal,
                 dockDelta = moveBy(0.05'f32, 0.03'f32, 0'f32), moveStart = Tick(72000), moveEnd = Tick(132000),
                 addLouvres = true, louvreFace = facePosX, louvreCount = 5,
                 addFasteners = true, fastenerFace = facePosX)
    mirroredZone("arm_shroud", makeBox([0.74'f32, 1.24'f32, 0.02'f32], [0.34'f32, 0.44'f32, 1.04'f32]),
                 "arm", catYellow, trimFinish = gunmetal, hullKind = hkLoftedArmor,
                 taperFace = facePosX, taperScaleU = 0.82'f32, taperScaleV = 0.82'f32, useLivery = false)
    mirroredZone("crawler_tread", makeBox([0.89'f32, 0.26'f32, 0.19'f32], [0.47'f32, 0.36'f32, 1.54'f32]),
                 "leg", rubber, role = crTread, useLivery = false)
    mirroredZone("boot_tread", makeBox([0.89'f32, 0.27'f32, 1.315'f32], [0.53'f32, 0.32'f32, 0.64'f32]),
                 "foot", rubber, role = crTread, useLivery = false)

# 4. Beat-Anchored Choreography: Rising Head Slide + Flank Peels + Indexed Shoulder Vanes.
proc ironcladMorph*(): MorphPlan =
  let hatchR = panelPeel(seconds(1.65'f32), seconds(1.95'f32), seconds(2.85'f32),
    vec3(0.58, 0, 0), vec3(0.08, 0.02, 0), vec3(0.14, 0.10, -0.06), vec3(0, 48, -12))
  let hatchL = panelPeel(seconds(1.65'f32), seconds(1.95'f32), seconds(2.85'f32),
    vec3(-0.58, 0, 0), vec3(-0.08, 0.02, 0), vec3(-0.14, 0.10, -0.06), vec3(0, -48, 12))
  let vaneR = socketRail(2.10'f32, 3.65'f32,
    [localPoint(0.52, 0.10, 0.20), localPoint(0.68, 0.18, 0.36), localPoint(0.62, 0.24, 0.48)],
    track(cue(seconds(2.10'f32), vec3(0, 0, 0)), cue(seconds(3.65'f32), vec3(0, 20, -18)))
  ).indexedFeed(2.75'f32, 3.05'f32, 0.50'f32)
  let vaneL = socketRail(2.10'f32, 3.65'f32,
    [localPoint(-0.52, 0.10, 0.20), localPoint(-0.68, 0.18, 0.36), localPoint(-0.62, 0.24, 0.48)],
    track(cue(seconds(2.10'f32), vec3(0, 0, 0)), cue(seconds(3.65'f32), vec3(0, -20, 18)))
  ).indexedFeed(2.75'f32, 3.05'f32, 0.50'f32)
  morphPlan("ironclad_morph", ironcladDuration):
    slide("sensor_head", "turret", headSlide, axis = vec3(0, 1, 0),
          actuatorTag = "hoist", detentTag = "detent", seatTag = "pin_seat",
          vfxTag = "dust", vfxRadius = 0.16'f32, seatImpulse = 1.6'f32)
    peel("flank_hatch.R", "chassis", hatchR, actuatorTag = "traverse", seatTag = "catch",
         vfxTag = "dust", vfxRadius = 0.20'f32, seatImpulse = 1.4'f32)
    peel("flank_hatch.L", "chassis", hatchL, actuatorTag = "traverse", seatTag = "catch",
         vfxTag = "dust", vfxRadius = 0.20'f32, seatImpulse = 1.4'f32)
    rail("shoulder_vane.R", "turret", vaneR, actuatorTag = "traverse",
         detentTag = "detent", seatTag = "catch", vfxTag = "dust", vfxRadius = 0.18'f32, seatImpulse = 1.5'f32)
    rail("shoulder_vane.L", "turret", vaneL, actuatorTag = "traverse",
         detentTag = "detent", seatTag = "catch", vfxTag = "dust", vfxRadius = 0.18'f32, seatImpulse = 1.5'f32)

proc ironcladSky(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  lerp(vec3(0.76, 0.62, 0.48), vec3(0.18, 0.28, 0.46), pow(clamp(ray.rawVec3[1], 0'f32, 1'f32), 0.55'f32))

# 5. Low Human Eye-Level Industrial Yard Staging (`sceneStage`).
proc buildIroncladStage*(take: RigidTake): SceneStage =
  let (gp, shell, morph, style) = (ironcladGrounding(), ironcladShell(), ironcladMorph(), ironcladStyle())
  let contacts = groundedContactEvents(gp, ironcladRig, take)
  let concrete  = enamel(vec3(0.28, 0.28, 0.27), metal = 0.0, roughness = 0.86).sandCast
  let curbMat   = enamel(vec3(0.42, 0.41, 0.39), metal = 0.0, roughness = 0.86).sandCast
  let hazard    = enamel(vec3(0.84, 0.56, 0.08), metal = 0.08, roughness = 0.52)
  let visor     = enamel(vec3(0.04, 0.32, 0.40), metal = 0.10, roughness = 0.10, glow = vec3(0.45, 2.40, 3.10))
  let yardFloor = beveledBoxMesh(makeBox([0'f32, -0.05'f32, -1.5'f32], [32.0'f32, 0.10'f32, 32.0'f32], "yard"), 0.002'f32)
  let bollard   = beveledBoxMesh(makeBox([0'f32, 0.50'f32, 0'f32], [0.22'f32, 1.00'f32, 0.22'f32], "bollard"), 0.012'f32)
  let barrier   = beveledBoxMesh(makeBox([0'f32, 0.44'f32, 0'f32], [2.40'f32, 0.88'f32, 0.55'f32], "barrier"), 0.025'f32)
  let hatchMesh = beveledBoxMesh(makeBox([0'f32, 0'f32, 0'f32], [0.06'f32, 0.28'f32, 0.56'f32], "hatch"), 0.006'f32)
  let vaneMesh  = beveledBoxMesh(makeBox([0'f32, 0'f32, 0'f32], [0.10'f32, 0.16'f32, 0.42'f32], "vane"), 0.006'f32)
  let (turretIdx, chassisIdx) = (ironcladRig.partIndex("turret"), ironcladRig.partIndex("chassis"))
  let turretBox = originBox(ironcladRig.parts[turretIdx].size, "turret")
  var yardClimate = defaultEnvClimate()
  yardClimate.sunDir = sunFromAngles(128'f32, 18'f32)
  yardClimate.sunColor = vec3(11.5, 8.2, 5.4)
  yardClimate.sunDiameterDeg = 1.6'f32; yardClimate.exposure = 1.05'f32
  yardClimate.bloom = 0.028'f32; yardClimate.halation = 0.018'f32
  yardClimate.grain = 0.004'f32; yardClimate.vignette = 0.18'f32

  result = sceneStage:
    climate yardClimate, sky = ironcladSky
    opticalPrint printStock(streak = 0.14'f32, span = 0.04'f32, contrast = 1.03'f32)
    shot "vehicle", at = Tick(0), eye = worldPoint(3.15, 1.18, -0.55), aim = worldPoint(0.0, 0.78, -3.95), mm = 32, stop = 5.6
    shot "brace", at = Tick(72000), eye = worldPoint(4.15, 1.25, 4.65), aim = worldPoint(0.0, 1.40, 0.05), mm = 28, stop = 5.6
    shot "standing", at = Tick(168000), eye = worldPoint(3.95, 1.35, 5.55), aim = worldPoint(0.0, 1.85, 0.05), mm = 28, stop = 5.6
    layer:
      ex.art.put(root(), "yard_floor", yardFloor, concrete)
      for bx in [-4.8'f32, -2.6'f32, 2.8'f32, 4.9'f32]:
        ex.art.put(root().child("bollard_" & $bx, moveBy(bx, 0, -6.2)), "post", bollard, hazard)
      for zx in [-3.8'f32, 3.6'f32]:
        ex.art.put(root().child("barrier_" & $zx, moveBy(zx, 0, -7.8)), "block", barrier, curbMat)
      let g = solveGroundedPose(gp, ironcladRig, take, ctx.tick, ironcladUpperBody)
      ex.art.cladPoseTable(root(), ironcladRig, g.poses, style)
      discard ex.art.emitVehicleShell(root(), shell, ironcladRig, g.poses, ctx.tick)
      let (headMount, headBox, _) = ex.art.emitFaceSlide(
        root().child("head_host", g.poses[turretIdx]), turretBox, facePosZ, headSlide, seconds(ctx.seconds),
        vec3(0.42, 0.24, 0.30), style.rodFinish, style.hardwareFinish, name = "ironclad_head")
      spatialAssembly ex.art, headMount, headBox:
        bevel = 0.008
        tapered facePosZ, style.armorFinish, scaleU = 0.80, scaleV = 0.82
        on faceNegY:
          frame(0.068, 0.022, style.frameFinish, visor, bevel = 0.004, inset = 0.004, coreInset = 0.006)
      for tp in morph.sampleMorph(ctx.tick):
        if tp.name.startsWith("flank_hatch"):
          ex.art.put(root().child(tp.name, g.poses[chassisIdx] * tp.localPose), "plate", hatchMesh, style.accentFinish)
        elif tp.name.startsWith("shoulder_vane"):
          ex.art.put(root().child(tp.name, g.poses[turretIdx] * tp.localPose), "vane", vaneMesh, style.frameFinish)

  for c in contacts:
    if c.name in ["brake_slam", "foot_plant"]:
      result.addVfxBurst(c.tick, worldPoint(c.worldPos[0], 0.14'f32, c.worldPos[2]),
                         dustRadius = 1.40'f32, dustDensity = 1.25'f32, dustDuration = 1.1'f32, foleyTag = c.name, impulse = c.impulse)
      if c.name == "foot_plant":
        result.addVfxBurst(c.tick, worldPoint(-c.worldPos[0], 0.14'f32, c.worldPos[2]),
                           dustRadius = 1.35'f32, dustDensity = 1.15'f32, dustDuration = 1.1'f32, foleyTag = "foot_plant_L", impulse = c.impulse)

when isMainModule:
  import std/[os, osproc]
  from sculpt/denoise import cinematic
  let outDir = if paramCount() >= 1: paramStr(1) else: "build/ironclad_demo"
  let baker = getEnv("SCULPT_BAKER", "build/rigid/bake")
  createDir(outDir)
  let (planPath, takePath) = (outDir / "ironclad_plan.json", outDir / "ironclad_take.json")
  ironcladRig.writePlan(planPath)
  if execShellCmd(quoteShell(baker) & " " & quoteShell(planPath) & " " & quoteShell(takePath)) != 0:
    quit "Failed to bake ironcladRig with " & baker
  let stage = buildIroncladStage(ironcladRig.readRigid(takePath))
  let cfg = take(width = 720, samples = 16, workers = 8, height = 440).cinematic
  for item in [(0, "t0_vehicle"), (51, "t1_brace"), (108, "t2_standing")]:
    let prefix = outDir / item[1]
    let rf = stage.renderStageFrame(item[0], cfg, prefix)
    discard execShellCmd("ffmpeg -y -loglevel error -i " & quoteShell(prefix & ".ppm") & " " & quoteShell(prefix & ".png"))
    echo "Rendered ", item[1], ".png (frame=", item[0], ", tris=", rf.faces, ", shot=", rf.cameraCue, ")"
