## Progressive-Disclosure Integrated Stage Demo (`sculpt/scene_stage`).
## Unifies `room_dsl` architecture, `cinemaLookClimate`, `nim-physics` `cladRigidTake`,
## heterogeneous volumetric dust shafts, procedural entropy, finish overrides,
## multi-cut `effects.Edit`, `optical_print`, and camera-tracked 48 kHz `SoundStage`.
import std/math
import sculpt/[scene_stage, room_dsl, spatial_grammar]
from ./spatial_rig_demo import podAssembly, rigDuration, addPedestalConsole, addMastSensorPod, rigStyle

architecturalRoom goldenAtelierHall:
  style = baroqueMuseumStyle()
  size = (7.2.m, 8.6.m, 4.4.m)
  ceiling = ckCoffered
  chandelier = true
  floor = fkInlaidMarble
  tileSize = 0.60.m
  wall left:  frenchArchWindows(count = 2, drapes = true, streetBackdrop = true)
  wall back:  walnutBoiserie(mirror = true, sconces = true)
  wall right: enclosedPlaster()
  wall rear:  enclosedPlaster()

proc dustShaftDensity(p: Point[World], t: Tick): float32 {.nimcall, gcsafe, noSideEffect, raises: [].} =
  let v = p.rawVec3
  let drift = float32(int64(t)) / 48000'f32 * 0.12'f32
  # Slanted golden sunbeam shaft entering through the left French arched windows
  let beamDist = abs((v[1] - 1.35'f32) + (v[0] + 0.45'f32) * 0.38'f32)
  let zEnv = exp(-0.45'f32 * v[2] * v[2])
  let mote = 0.65'f32 + 0.35'f32 * sin(v[0] * 3.1'f32 + drift) * cos(v[1] * 2.7'f32 - drift * 0.7'f32)
  0.045'f32 * exp(-1.6'f32 * beamDist * beamDist) * zEnv * mote

proc buildIntegratedStage*(take: RigidTake): SceneStage =
  let style = rigStyle()
  let gildedWing = enamel(vec3(0.78, 0.58, 0.22), metal = 0.94, roughness = 0.20)
  sceneStage:
    climate cinemaLookClimate(clGoldenHourAtelier, wsLeft)
    entropy 0.08
    opticalPrint printStock(streak = 0.20, span = 0.05, contrast = 1.04)
    anchor "atelier", root().child("atelier", moveBy(0, 0, 0))
    anchor "pod", root().child("pod", moveBy(0.0, 0.0, 0.15)), keepOut = 0.85
    channel "lampPulse", proc(t: Tick): float32 =
      1.0'f32 + 0.08'f32 * sin(float32(int64(t)) / 48000'f32 * 3.5'f32)
    volume makeVolume("sunDustShaft", worldPoint(-2.8, 0.15, -1.8), worldPoint(1.8, 3.4, 1.8),
                      0.055'f32, albedo = vec3(0.98, 0.88, 0.70), anisotropy = 0.72'f32,
                      density = dustShaftDensity)
    overrideFinish "/pod/wing.R", gildedWing
    shot "wide", at = Tick(0),
         eye = worldPoint(1.95, 1.38, 2.65), aim = worldPoint(-0.12, 0.84, 0.08),
         mm = 32, stop = 4.0
    shot "closeup", at = Tick(48000),
         eye = (proc(t: Tick): Point[World] =
           let u = clamp((float32(int64(t)) / 48000'f32 - 1.0'f32) * 0.5'f32, 0'f32, 1'f32)
           worldPoint(1.22'f32 - 0.30'f32 * u, 1.12'f32, 1.58'f32 - 0.15'f32 * u)),
         aim = worldPoint(0.0, 0.86, 0.15),
         mm = 48, stop = 2.8
    rigidFoley take, material = "steel", minImpulse = 0.05
    layer:
      ex.art.goldenAtelierHall(ctx.anchor("atelier"))
      let pulse = ctx.channelValue("lampPulse", 1.0'f32)
      ex.light.air.pointLight(worldPoint(0.0, 2.95, 0.0), vec3(32.0, 19.0, 8.0) * pulse, metres(0.32))
      ex.art.addPedestalConsole(ctx.anchor("pod"))
      ex.art.cladRigidTake(ctx.anchor("pod"), podAssembly, take, ctx.tick, style)
      ex.art.addMastSensorPod(ctx.anchor("pod"), take, ctx.tick, style)

when isMainModule:
  import std/[json, os]
  if paramCount() < 1:
    quit "Usage: integrated_stage_demo PLAN.json [TAKE.json OUT_PREFIX]"
  podAssembly.writePlan(paramStr(1))
  if paramCount() >= 3:
    let take = podAssembly.readRigid(paramStr(2))
    let stage = buildIntegratedStage(take)
    let sound = stage.compileSoundStage(rigDuration)
    let cfg = take(width = 640, samples = 8, workers = 8, height = 360)
    discard stage.renderStageFrame(0, cfg, paramStr(3) & "_wide")
    discard stage.renderStageFrame(36, cfg, paramStr(3) & "_closeup")
    echo "Rendered integrated_stage_demo | audio impacts: ", sound.cueSheet()["impacts"].len
