## UX Unified Multi-Domain Scene Proof (`sculpt/compose` + `preflight` + `mech_kit` + 48 kHz Foley)
import std/[json, math, os, streams, strutils]
import sculpt/[compose, preflight, mech_kit]
import cg/universal_foley_sampler_nim/src/foley_sampler_lib as fl

const
  OutDir = "build/ux_proof_scene"
  FoleyDir = "departments/sound-design/foley_lib"
  KeyFrames = [0, 24, 48]

architecturalRoom workshopCafe:
  size = (6.0, 6.4, 3.6)
  ceiling = ckCoffered
  chandelier = false
  floor = fkInlaidMarble
  tileSize = 0.62
  wall left:  frenchArchWindows(count = 1, drapes = false, streetBackdrop = false)
  wall back:  walnutBoiserie(mirror = false, sconces = true)
  wall right: enclosedPlaster()
  wall rear:  enclosedPlaster()

proc buildScene*(): ComposedScene =
  var pal = defaultRoomPalette()
  pal.plaster = plasterWall(); pal.marbleFloor = rawConcrete()
  pal.wainscot = warmOak(); pal.walnut = warmOak(); pal.brass = agedBrass()
  let roomOv = RoomOverrides(palette: pal, hasPalette: true)
  var lk = lookGoldenHourSalon(wsLeft)
  lk.climate.film = fmAgX; lk.climate.bounces = 3; lk.climate.exposure = 0.94'f32
  lk.climate.bloom = 0.05'f32; lk.climate.halation = 0.012'f32; lk.climate.grain = 0.012'f32
  let tableSite = root().child("counter", moveBy(0.74'f32, 0.0'f32, -0.04'f32))
  let pressSite = root().child("press", moveBy(1.06'f32, 0.761'f32, -0.06'f32))
  let plate = assemblyPlate()

  composeScene("ux_unified_scene_proof"):
    look lk
    set:
      room workshopCafeSpec(), overrides = roomOv, sunShaft = false, practicalLights = true
    hero:
      vessel "mug", at = (0.50, 0.7601, 0.18), finish = ceramicWhite()
    actors:
      actor "maya", at = (-0.35, 0.0, 1.35), facing = (0.50, 0.0, 0.18), outfit = ofBarista, build = abAverage
      walk  "maya", to = (0.58, 0.0, 0.50), fromSec = 0.0, toSec = 1.1
      grab  "maya", prop = "mug", atSec = 1.1
      lookAt "maya", "mug"
      say   "maya", "Fresh press ready.", atSec = 0.25, duration = 1.3
    fx:
      entropy 0.06
      opticalPrint printStock(streak = 0.09'f32, span = 0.032'f32, contrast = 1.02'f32)
    cameras:
      cut "wide", at = secs(0.0), eye = (2.45, 1.52, 2.85), aim = (0.42, 0.88, 0.35), mm = 24, fstop = 4.0
      cut "hero", at = secs(1.5), eye = (2.60, 1.22, 1.95), aim = (0.68, 0.88, 0.14), mm = 20, fstop = 2.8
    layer:
      ex.art.addTurnedBistroTable(tableSite, width = 1.18'f32, depth = 0.68'f32, height = 0.76'f32,
                                  topFinish = ceramicWhite(), woodFinish = warmOak(), brassFinish = agedBrass())
      let stroke = 0.075'f32 * (0.5'f32 - 0.5'f32 * cos(clamp(ctx.seconds, 0'f32, 2'f32) * float32(PI) * 0.5'f32))
      ex.art.put(pressSite, "plinth", plate, castIron(), moveBy(0'f32, 0.018'f32, 0'f32) * stretch(0.32'f32, 0.036'f32, 0.28'f32))
      ex.art.put(pressSite, "col_l", plate, machinedSteel(), moveBy(-0.125'f32, 0.24'f32, 0'f32) * stretch(0.038'f32, 0.42'f32, 0.055'f32))
      ex.art.put(pressSite, "col_r", plate, machinedSteel(), moveBy( 0.125'f32, 0.24'f32, 0'f32) * stretch(0.038'f32, 0.42'f32, 0.055'f32))
      ex.art.put(pressSite, "yoke", plate, paintMarkIVRed(), moveBy(0'f32, 0.46'f32, 0'f32) * stretch(0.32'f32, 0.07'f32, 0.12'f32))
      ex.art.put(pressSite, "platen", plate, agedBrass(), moveBy(0'f32, 0.19'f32 - stroke, 0'f32) * stretch(0.18'f32, 0.032'f32, 0.16'f32))
      ex.art.layeredStack(pressSite, "brew_boss", moveBy(0'f32, 0.46'f32, 0.06'f32), 0.058'f32, 0.048'f32,
                          boltCount = 8, primaryFinish = paintMarkIVRed(), metalFinish = brushedAluminum(), boltFinish = chromeTrim())
      ex.art.hydraulicRam(pressSite, "press_ram", vec3(0'f32, 0.425'f32, 0'f32), vec3(0'f32, 0.206'f32 - stroke, 0'f32),
                          boreRadius = 0.028'f32, rodRadius = 0.015'f32, withSpring = true, springCoils = 6,
                          barrelFinish = machinedSteel(), chromeFinish = chromeTrim(), glandFinish = agedBrass())
      ex.art.emitBoltRing(pressSite, "base_bolts", vec3(0'f32, 0.037'f32, 0'f32), vec3(0'f32, 1'f32, 0'f32),
                          0.105'f32, 8, 0.0065'f32, 0.008'f32, chromeTrim())

proc writeWav16(path: string, pcm: fl.StereoPcm) =
  let n = pcm.left.len; let dataBytes = uint32(n * 4)
  var fs = newFileStream(path, fmWrite)
  fs.write("RIFF"); fs.write(uint32(36 + dataBytes)); fs.write("WAVEfmt ")
  fs.write(16'u32); fs.write(1'u16); fs.write(2'u16); fs.write(uint32(pcm.sampleRate))
  fs.write(uint32(pcm.sampleRate * 4)); fs.write(4'u16); fs.write(16'u16); fs.write("data"); fs.write(dataBytes)
  for i in 0 ..< n:
    fs.write(int16(clamp(round(pcm.left[i] * 32767.0), -32767.0, 32767.0)))
    fs.write(int16(clamp(round(pcm.right[i] * 32767.0), -32767.0, 32767.0)))
  fs.close()

proc synthesizeSceneWav(sc: ComposedScene, wavPath: string) =
  var bank = fl.initBank()
  for rel in ["cafe/wood_knock_1", "cafe/wood_knock_2", "cafe/cup_clink_soft", "cafe/table_tap_wood",
              "cafe/water_splash_pour_1", "cafe/espresso_steam_bed", "cafe/cloth_brush_soft",
              "mech/hydraulic_motor_bed", "mech/hydraulic_clunk_1"]:
    bank.loadAtomIntoBank(rel, FoleyDir / (rel & ".wav"))
  let cue = sc.compileAudio(secs(3.0)).cueSheet()
  var sheet = fl.FoleySheet(name: sc.name, durationSec: 2.8)
  sheet.addCue fl.FoleyCue(atomName: "cafe/espresso_steam_bed", startSec: 0.08, rate: 1.05, pan: 0.35, gain: 0.20, lpHz: 7800.0, hpHz: 320.0, sliceDurSec: 2.1, fadeInMs: 45.0, fadeOutMs: 140.0)
  sheet.addCue fl.FoleyCue(atomName: "mech/hydraulic_motor_bed", startSec: 0.15, rate: 0.92, pan: 0.42, gain: 0.24, lpHz: 3400.0, hpHz: 90.0, sliceDurSec: 1.85, fadeInMs: 50.0, fadeOutMs: 120.0)
  sheet.addCue fl.FoleyCue(atomName: "mech/hydraulic_clunk_1", startSec: 1.98, rate: 0.96, pan: 0.42, gain: 0.62, fadeInMs: 2.0, fadeOutMs: 40.0)
  var stepIdx = 0
  for h in cue["impacts"]:
    let id = h["id"].getStr; let t = float64(h["tick"].getBiggestInt) / 48000.0
    let pan = clamp(h["pan"].getFloat, -0.8, 0.8); let g = clamp(h["impulse"].getFloat, 0.25, 1.0)
    if id.startsWith("sole"):
      let atom = if (stepIdx and 1) == 0: "cafe/wood_knock_1" else: "cafe/wood_knock_2"
      sheet.addCue fl.FoleyCue(atomName: atom, startSec: t, rate: 0.72 + 0.05 * float64(stepIdx mod 3), pan: pan, gain: 0.58 * g, lpHz: 1100.0, hpHz: 70.0, sliceDurSec: 0.22, fadeInMs: 2.0, fadeOutMs: 35.0)
      sheet.addCue fl.FoleyCue(atomName: "cafe/cloth_brush_soft", startSec: t + 0.03, rate: 0.95, pan: pan, gain: 0.22 * g, sliceDurSec: 0.25, fadeInMs: 8.0, fadeOutMs: 40.0)
      inc stepIdx
    elif id.startsWith("grip"):
      sheet.addCue fl.FoleyCue(atomName: "cafe/cup_clink_soft", startSec: t, rate: 0.98, pan: pan, gain: 0.72, lpHz: 8500.0, hpHz: 300.0, fadeInMs: 2.0, fadeOutMs: 45.0)
      sheet.addCue fl.FoleyCue(atomName: "cafe/table_tap_wood", startSec: t + 0.02, rate: 0.85, pan: pan, gain: 0.42, fadeInMs: 2.0, fadeOutMs: 35.0)
    else:
      sheet.addCue fl.FoleyCue(atomName: "cafe/water_splash_pour_1", startSec: t, rate: 1.02, pan: pan, gain: 0.46 * g, sliceDurSec: 0.35, fadeInMs: 8.0, fadeOutMs: 60.0)
  var pcm = fl.renderFoleySheet(bank, sheet, sampleRate = 48000, tailSec = 0.35, roomWet = 0.14, roomDecay = 0.34)
  var dcL, dcR, sqSum = 0.0
  for i in 0 ..< pcm.left.len: dcL += pcm.left[i]; dcR += pcm.right[i]
  dcL /= float64(pcm.left.len); dcR /= float64(pcm.right.len)
  for i in 0 ..< pcm.left.len:
    pcm.left[i] -= dcL; pcm.right[i] -= dcR
    sqSum += 0.5 * (pcm.left[i] * pcm.left[i] + pcm.right[i] * pcm.right[i])
  let rms = sqrt(max(1e-12, sqSum / float64(pcm.left.len)))
  let gainScale = pow(10.0, -14.5 / 20.0) / rms
  for i in 0 ..< pcm.left.len:
    pcm.left[i] = 0.85 * tanh(pcm.left[i] * gainScale / 0.85)
    pcm.right[i] = 0.85 * tanh(pcm.right[i] * gainScale / 0.85)
  fl.applyEdgeFades(pcm, 15.0, 140.0)
  writeWav16(wavPath, pcm)

when isMainModule:
  let scene = buildScene()
  var isInspect = false; var framesRaw = "0,24,48"
  for i in 1 .. paramCount():
    let a = paramStr(i)
    if a == "--inspect": isInspect = true
    elif a.startsWith("--frames="): framesRaw = a[9 .. ^1]
    elif a == "--frames" and i < paramCount(): framesRaw = paramStr(i + 1)
  var frames: seq[int]
  for tok in framesRaw.split(','):
    if tok.strip().len > 0: frames.add parseInt(tok.strip())
  let audit = auditScene(scene, sampleFrames = frames)
  if isInspect:
    let st = scene.compileAudio(secs(3.0)).audioSummary()
    var js = audit.toJson(); js["audioImpacts"] = %st.impacts; js["audioControls"] = %st.controlTracks
    echo js.pretty()
    if not audit.ok: quit(1)
  else:
    createDir(OutDir)
    writeFile(OutDir / "audit.json", audit.toJson().pretty() & "\n")
    synthesizeSceneWav(scene, OutDir / "scene.wav")
    let cfg = take(width = 640, samples = 20, workers = 8, height = 360).cinematic
    for f in KeyFrames:
      discard scene.renderFrame(f, cfg, outPrefix = OutDir / ("frame_" & align($f, 4, '0')), exportPng = true)
