## Dressed Human Picking Up & Carrying a Hot Ceramic Coffee Mug with Live 3D Slosh.
##
## Uses `directScene` + `prop` (`ceramicMugSpec(hot = true)`) + `bindStageCast` /
## `rehearseStage` / `playStage` (with `StageDressHooks`) + `propSlosh` + `emitProp` +
## `addStageSloshFoley`.
##
## Renders two proof PPM frames into `build/human_cup_demo/`:
##   - `build/human_cup_demo/grab.ppm`        -> converted to `grab.png`
##   - `build/human_cup_demo/carry_slosh.ppm` -> converted to `carry_slosh.png`

import std/[os, math, json, strformat]
import sculpt/[stagecast, cinema, handrig]
import ../../examples/outskirts/principals

type
  DemoActor = enum host
  DemoProp = enum coffeeMug
  DemoView = enum grabCam, carryCam

const
  actorBuild = TorsoBuild.compact
  actorStyle = walkStyle(
    0.562, 0.21, 0.24, 0.057, scale = 1.025,
    grade = fittedTorso(
      actorBuild, sockets = 362, eyeToSocket = 245, upperArm = 302,
      forearm = 248, chest = 306, waist = 304, eyeToHem = 734, hips = 342
    ).fitHips(232, 578).fitNeck(382),
    balance = strideBalance(follow = 0.90),
    carriage = armCarriage(lead = 0.062, room = 29)
  ).standingFit(1643, 908, 493)

  smartCasual = makeOutfit(
    garment(CoatCut.pullover, support = ShoulderSupport.responsive),
    fitProfile(
      chest = 17, waist = 12, hem = 16, front = 15, blade = 15, shortenFront = 10,
      sleeve = 5, crown = 2.92, underarm = 5.36, scye = 0.59, roll = 4
    ),
    suiting(vec3(0.09, 0.14, 0.22), weight = 0.92, flex = 1.18, sheen = 0.18),
    trousers = vec3(0.055, 0.05, 0.048),
    shoes = vec3(0.11, 0.055, 0.025)
  )

proc studioSky(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  let up = clamp(ray.rawVec3[1], 0'f32, 1'f32)
  let warmLow = vec3(0.84, 0.78, 0.70)
  let coolHigh = vec3(0.46, 0.56, 0.70)
  warmLow * (1'f32 - up) + coolHigh * up

proc linearToSrgbByte(v: float32): byte =
  let c = clamp(v, 0'f32, 1'f32)
  let s = if c <= 0.0031308'f32: 12.92'f32 * c else: 1.055'f32 * pow(c, 1.0'f32 / 2.4'f32) - 0.055'f32
  byte(clamp(int(round(s * 255.0'f32)), 0, 255))

proc savePpm(img: Image, path: string) =
  let w = int(img.width)
  let h = int(img.height)
  var header = "P6\n" & $w & " " & $h & "\n255\n"
  var data = newSeq[byte](w * h * 3)
  for i in 0..<(w * h):
    let px = img.rgba[i]
    data[i * 3 + 0] = linearToSrgbByte(px[0])
    data[i * 3 + 1] = linearToSrgbByte(px[1])
    data[i * 3 + 2] = linearToSrgbByte(px[2])
  let f = open(path, fmWrite)
  defer: f.close()
  f.write(header)
  discard f.writeBuffer(addr data[0], data.len)

proc main() =
  let outDir = "build/human_cup_demo"
  createDir(outDir)

  # 1. Single-source-of-truth hot ceramic coffee mug
  let coffeeFinish = enamel(
    vec3(0.055, 0.020, 0.006),
    metal = 0.0'f32, roughness = 0.05'f32,
    coat = 0.94'f32, coatRoughness = 0.025'f32, ior = 1.34'f32
  )
  let mugSpec = ceramicMugSpec(
    height = 0.095'f32, baseR = 0.036'f32, rimR = 0.044'f32,
    fillFraction = 0.80'f32, hot = true,
    liquidFinish = coffeeFinish, foleyTag = "coffee"
  )

  const tableTopY = 0.771'f32
  let cupStartCenter = vec3(-0.08'f32, tableTopY + mugSpec.boundsCenter[1], 0.40'f32)
  let role = StageRole(
    style: actorStyle,
    build: actorBuild,
    mark: stageMark(vec3(0'f32, 0'f32, 0'f32), 0'f32)
  )

  # 2. Direct the scene: approach/pick up hot mug by its handle, lift, walk away while sloshing
  let plan = directScene(DemoActor, DemoProp, DemoView):
    castAt host, role, actorProfile(61, Temperament.antsy)
    prop coffeeMug, mugSpec
    resting coffeeMug, cupStartCenter
    cutTo grabCam
    pauseFor 0.25
    labelBeat "grab"
    host.picksUp coffeeMug, rightHandle, seconds = 0.78
    cutTo carryCam
    labelBeat "walk"
    host.walkTo stageMark(vec3(-1.05'f32, 0'f32, -0.35'f32), -1.15'f32)
    pauseFor 0.40

  # 3. Record live 3D inertial coffee slosh directly from plan.propPose(coffeeMug, t)
  let sloshTrack = plan.propSlosh(coffeeMug, stepTicks = 480)

  # 4. Emit synchronized 48 kHz contacts + live slosh foley cues
  let mic = listener(worldPoint(-0.45, 1.35, 1.2), worldPoint(-0.1, 0.95, 0.2))
  var sound = plan.stageSound(mic)
  sound.addStageSloshFoley(plan, coffeeMug, sloshTrack, mic)
  writeFile(outDir / "foley_cues.json", pretty(sound.cueSheet) & "\n")

  # Pick proof ticks:
  # - grabTick: right after grip lock while fingers cleanly thread the handle loop on the table
  let grabTick = Tick(int64(plan.beatAt("grab")) + 24500)
  # - sloshTick: strong, physically realistic mid-stride slosh wave during the walking carry
  let walkStart = int64(plan.beatAt("walk"))
  var sloshTick = Tick(walkStart + 24000)
  var bestScore = -1'f32
  for n in countup(walkStart + 10000, int64(plan.stageDuration) - 24000, 960'i64):
    let s = sloshAt(sloshTrack, Tick(n))
    let mag = hypot(s.slopeX, s.slopeZ)
    # Prefer a vivid, realistic 18-30 deg wave (slope ~0.35-0.55) without uncovering the mug floor
    let score = if mag <= 0.55'f32: mag else: 0.55'f32 - 0.5'f32 * (mag - 0.55'f32)
    if score > bestScore:
      bestScore = score
      sloshTick = Tick(n)

  let grabGrip = plan.propGripAt(coffeeMug, grabTick, hsRight)
  let carrySlosh = sloshAt(sloshTrack, sloshTick)
  echo fmt"Grab grip: socket='{grabGrip.socket.name}' kind={grabGrip.socket.kind} clearance={grabGrip.fingerClearanceM*1000:.1f}mm"
  echo fmt"Peak carry slosh at t={float32(int64(sloshTick))/48000.0:.2f}s: slope=({carrySlosh.slopeX:.3f}, {carrySlosh.slopeZ:.3f}), ripple={carrySlosh.ripple*1000:.2f}mm, energy={carrySlosh.waveEnergy:.4f}"

  # 5. Bind dressed human cast + static room/table set + StageDressHooks
  let cfg = take(width = 720, height = 500, samples = 40, workers = 8, slices = 1)
  let preset = cfg.finalRender()
  let skin = castSkin(vec3(0.38, 0.19, 0.116))
  let castBinding = preset.bindStageCast(castList[edrinVale], smartCasual, skin, spectacles = true)

  let floorFinish = enamel(vec3(0.30, 0.25, 0.20), metal = 0.0'f32, roughness = 0.65'f32)
  let wallFinish = enamel(vec3(0.76, 0.72, 0.66), metal = 0.0'f32, roughness = 0.80'f32)
  let tableFinish = enamel(vec3(0.24, 0.135, 0.075), metal = 0.0'f32, roughness = 0.38'f32, coat = 0.28'f32, coatRoughness = 0.18'f32)
  let ceramicFinish = enamel(vec3(0.88, 0.83, 0.76), metal = 0.0'f32, roughness = 0.20'f32, coat = 0.72'f32, coatRoughness = 0.10'f32)
  let handleFinish = enamel(vec3(0.82, 0.76, 0.68), metal = 0.0'f32, roughness = 0.24'f32, coat = 0.62'f32, coatRoughness = 0.12'f32)
  let brassFinish = enamel(vec3(0.85, 0.68, 0.26), metal = 0.90'f32, roughness = 0.22'f32)

  let floorMesh = boxPropMesh(vec3(-0.5'f32, -0.02'f32, 0.0'f32), vec3(8.0'f32, 0.04'f32, 8.0'f32))
  let backWallMesh = boxPropMesh(vec3(-0.5'f32, 1.6'f32, -2.4'f32), vec3(8.0'f32, 3.4'f32, 0.08'f32))
  let sideWallMesh = boxPropMesh(vec3(1.8'f32, 1.6'f32, 0.0'f32), vec3(0.08'f32, 3.4'f32, 8.0'f32))
  let tableTopMesh = boxPropMesh(vec3(0.0'f32, tableTopY - 0.025'f32, 0.62'f32), vec3(1.25'f32, 0.05'f32, 0.62'f32))
  let legMesh = boxPropMesh(vec3(0'f32, (tableTopY - 0.05'f32) * 0.5'f32, 0'f32), vec3(0.055'f32, tableTopY - 0.05'f32, 0.055'f32))
  let pinMesh = ball(0.007'f32, sides = 14, slices = 8)

  let hooks = StageDressHooks(
    afterBody: proc(art: var Sculpture, site: Mount, actorIndex: int, t: Tick) {.closure.} =
      # Subtle brass cuff button / lapel accent via progressive-disclosure dress hook
      art.put(site, "lapel_pin", pinMesh, brassFinish, moveBy(0.075, 1.33, 0.13))
  )

  proc renderProof(sampleTick: Tick, outPpm: string, closeCarry: bool) =
    let rig = plan.rehearseStage(host, castBinding, sampleTick, Tick(4000), still = true)
    let mPose = plan.propPose(coffeeMug, sampleTick)
    let cupPos = mPose.translationPart + vec3(0'f32, mugSpec.boundsCenter[1], 0'f32)
    let slosh = sloshAt(sloshTrack, sampleTick)

    # Compute camera in mug/actor-relative frame so both the handle grip AND coffee surface are crystal clear!
    let pose = plan.stageAt(host, sampleTick)
    let actorFwd = unit(apply(pose.body.placement, Direction[Local](vec3(0'f32, 0'f32, 1'f32))).rawVec3)
    let actorRight = unit(apply(pose.body.placement, Direction[Local](vec3(-1'f32, 0'f32, 0'f32))).rawVec3)

    let (eyePos, aimPos, fovDeg) =
      if not closeCarry:
        # Elevated right-front 3/4 view showing right hand threading the handle loop cleanly above the table
        (
          cupPos + actorRight * 0.42'f32 + actorFwd * 0.34'f32 + vec3(0'f32, 0.34'f32, 0'f32),
          cupPos - actorRight * 0.02'f32 + vec3(0'f32, 0.03'f32, 0'f32),
          36'f32
        )
      else:
        # Closer high-angle 3/4 macro on the carried mug & gripping right hand showing live coffee slosh wave
        (
          cupPos + actorRight * 0.28'f32 + actorFwd * 0.25'f32 + vec3(0'f32, 0.28'f32, 0'f32),
          cupPos - actorRight * 0.01'f32 + vec3(0'f32, 0.025'f32, 0'f32),
          34'f32
        )

    proc shot(t: Tick): Exposure =
      result = composeShot(t, worldPoint(eyePos[0], eyePos[1], eyePos[2]), worldPoint(aimPos[0], aimPos[1], aimPos[2]), fov = degrees(fovDeg))
      result.light.illuminate(
        sunlight(worldDirection(0.45, 0.78, 0.42), vec3(4.6, 4.3, 3.8), degrees(6'f32)),
        studioSky,
        bounces = 2
      )
      result.light.film = fmAgXPunchy
      result.light.exposure = 1.18

      let room = root().child("room", identity[Local, Local]())
      result.art.put(room, "floor", floorMesh, floorFinish)
      result.art.put(room, "back_wall", backWallMesh, wallFinish)
      result.art.put(room, "side_wall", sideWallMesh, wallFinish)
      result.art.put(room, "table_top", tableTopMesh, tableFinish)
      for lx in [-0.55'f32, 0.55'f32]:
        for lz in [0.38'f32, 0.86'f32]:
          result.art.put(room, fmt"leg_{lx:.2f}_{lz:.2f}", legMesh, tableFinish, moveBy(lx, 0'f32, lz))

      result.art.playStage("host", rig, sampleTick, hooks = hooks)
      result.art.emitProp(
        root(),
        mugSpec,
        mPose,
        ceramicFinish,
        slosh = slosh,
        handleFinish = handleFinish,
        mountName = "coffee_mug"
      )

    let frameNum = int(int64(sampleTick) * 24 div 48000)
    let rendered = expose(shot, frameNum, cfg)
    savePpm(rendered.image, outPpm)
    echo fmt"Rendered {outPpm} (t={float32(int64(sampleTick))/48000.0:.2f}s, slope=({slosh.slopeX:.3f},{slosh.slopeZ:.3f}), {rendered.faces} tris)"

  renderProof(grabTick, outDir / "grab.ppm", closeCarry = false)
  renderProof(sloshTick, outDir / "carry_slosh.ppm", closeCarry = true)

when isMainModule:
  main()
