## Standalone 21:9 Candlelit Bistro Set & Lighting Scout ("Table for Two").
##
## Renders 3 key 21:9 (840x350, 4 spp OIDN) verification angles into `build/dinner_date/scout_set/`:
##   1. `01_two_shot`   — Intimate profile-3/4 two-shot across the flickering taper candle
##   2. `02_ots_claire` — OTS from Lucas's shoulder toward Claire's seat (boiserie + sconces + bg table bokeh)
##   3. `03_ots_lucas`  — OTS from Claire's shoulder toward Lucas's seat (dusk arch windows + golden bokeh orbs)
##
## Supports BOTH GPU (`-d:sculptDevelopment -d:animWithGl` with volumetric `bistroFlameGlsl`)
## and CPU (`-d:sculptDevelopment` fallback with visible teardrop flame).
import std/[os, strutils, monotimes, times]
import ../../src/sculpt/[cinema, finalrender]
from ../../src/sculpt/denoise import cinematic
import ./bistro_set

const
  OutDir = "build/dinner_date/scout_set"
  ScoutW = 840
  ScoutH = 350

proc writeLin1(path: string, img: Image) =
  ## Dump pre-tonemap linear float32 RGB image in LookDev `metrics.py` LIN1 format.
  var f = open(path, fmWrite)
  defer: f.close()
  var magic = ['L', 'I', 'N', '1']
  discard f.writeBuffer(addr magic[0], 4)
  var w32 = int32(img.width)
  var h32 = int32(img.height)
  discard f.writeBuffer(addr w32, 4)
  discard f.writeBuffer(addr h32, 4)
  var rgb = newSeq[array[3, float32]](img.rgba.len)
  for i, px in img.rgba:
    rgb[i] = [px[0], px[1], px[2]]
  if rgb.len > 0:
    discard f.writeBuffer(unsafeAddr rgb[0], rgb.len * 12)

let rig = newBistroRig(durationSec = 13.0'f32, bakeAo = true, seed = 1894'u32)

proc buildScoutExposure(shotIdx: int, tick: Tick, cpuFallback: bool): Exposure =
  let lay = rig.layout
  let t = 2.4'f32 + float32(shotIdx) * 1.1'f32
  var eye, aim, focusPt: Vec3
  var mm, stopVal: float32
  case shotIdx
  of 0:
    # 1. Hero 21:9 Two-Shot across the candlelit table
    eye = vec3(0.02'f32, 1.16'f32, 1.72'f32)
    aim = vec3(0.00'f32, 0.96'f32, -0.05'f32)
    focusPt = lay.candleWickPos
    mm = 42.0'f32
    stopVal = 2.2'f32
  of 1:
    # 2. OTS toward Claire's seat (warm walnut boiserie + sconces + rear-right table bokeh)
    eye = vec3(-0.78'f32, 1.24'f32, 0.64'f32)
    aim = vec3(0.54'f32, 1.09'f32, -0.03'f32)
    focusPt = lay.claireEyePos
    mm = 50.0'f32
    stopVal = 2.0'f32
  else:
    # 3. OTS toward Lucas's seat (dusk French arch windows + golden streetlamp bokeh orbs)
    eye = vec3(0.78'f32, 1.24'f32, 0.64'f32)
    aim = vec3(-0.54'f32, 1.09'f32, -0.03'f32)
    focusPt = lay.lucasEyePos
    mm = 50.0'f32
    stopVal = 2.0'f32

  result = composeShot(tick, Point[World](eye), Point[World](aim))
  let forward = unit(aim - eye)
  let focusDist = max(0.35'f32, dot(focusPt - eye, forward))
  result.photograph(lens(mm, 24.0'f32, stopVal), metres(focusDist))
  result.applyBistroLighting(rig, t)
  result.art.emitBistroSet(rig, t, visibleFlameFallback = cpuFallback)

when isMainModule:
  let dir = if paramCount() >= 1: paramStr(1) else: OutDir
  let spp = if paramCount() >= 2: parseInt(paramStr(2)) else: 4
  createDir(dir)

  let shotNames = ["01_two_shot", "02_ots_claire", "03_ots_lucas"]
  let t0 = getMonoTime()

  when defined(sculptDevelopment) and defined(animWithGl):
    echo "Rendering 21:9 Bistro Set Scout via GPU (volumetric bistroFlameGlsl, ", ScoutW, "x", ScoutH, " @ ", spp, " spp)..."
    let basePreset = take(ScoutW div 2, spp, 12, height = ScoutH div 2).finalRender.nativeDelivery(spp)
    let dev = getEnv("SCULPT_GPU", "7900 XTX")
    for idx, name in shotNames:
      let subDir = dir / ("tmp_" & name)
      createDir(subDir)
      let ts = getMonoTime()
      let capturedIdx = idx
      let linPath = dir / (name & ".lin")
      let preset = basePreset.withPostLinear(proc(img: var Image) = writeLin1(linPath, img), "dump_lin1")
      let comp: Composition = proc(tk: Tick): Exposure = buildScoutExposure(capturedIdx, tk, false)
      discard edit(comp).renderGpuFinal(subDir, 0, 1, dev, preset,
                                        extraMaterialGlsl = bistroFlameGlsl, pipeline = true)
      let dstPpm = dir / (name & ".ppm")
      var moved = false
      for p in walkFiles(subDir / "*.ppm"):
        moveFile(p, dstPpm)
        moved = true
        break
      if not moved:
        raise newException(IOError, "renderGpuFinal produced no .ppm in " & subDir)
      removeDir(subDir)
      echo "Rendered GPU ", name, " -> ", dstPpm, " + ", linPath, " (", inMilliseconds(getMonoTime() - ts), " ms)"
  else:
    echo "Rendering 21:9 Bistro Set Scout via CPU OIDN (", ScoutW, "x", ScoutH, " @ ", spp, " spp)..."
    let cfg = take(width = ScoutW, samples = spp, workers = 12, slices = 1, height = ScoutH).cinematic
    for idx, name in shotNames:
      let ts = getMonoTime()
      let capturedIdx = idx
      let comp: Composition = proc(tk: Tick): Exposure = buildScoutExposure(capturedIdx, tk, true)
      let rf = expose(comp, 0, cfg)
      writeFrame(rf, dir / name)
      echo "Rendered CPU ", name, " -> ", dir / (name & ".ppm"),
           " (", rf.faces, " tris, ", inMilliseconds(getMonoTime() - ts), " ms)"

  echo "All 3 scout angles finished in ", inMilliseconds(getMonoTime() - t0), " ms"
