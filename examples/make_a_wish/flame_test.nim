## Close look at the flame: lit, blown, smoking, relit.
import std/[os, strutils, math]
import sculpt/[cinema, finalrender, candle]

const wick = vec3(0, 0.0065, 0)
let puff = breath(1.0, 0.9, 5, vec3(-0.24, 0.035, 0.02), vec3(0.24, -0.02, -0.02))
let fire = flameTake(wick, 6, [puff], relight = [4.0'f32])
var run = newWaxRun(waxSpec(), seed = 7)
for (a, v) in [(-1.2, 7e-9), (-0.4, 5e-9), (-1.15, 6e-9), (-2.4, 5e-9)]:
  run.spill(a, v)
  run.advance(1.2)
let wax = run.candleWax

proc shot(t: Tick): Exposure =
  let sec = int64(t).float32/48000
  result = composeShot(t, worldPoint(0.02, 0.055, 0.22), worldPoint(0, 0.006, 0))
  result.photograph(lens(60, 24, 5.6), metres(0.226))
  result.light = meshLights(3)
  result.light.film = fmAgX
  result.light.exposure = 1.0
  let now = fire.at(sec)
  result.art.put(root(), "wax", wax, waxFinish(vec3(0.86, 0.80, 0.70), now.power), moveBy(0, 0, 0))
  result.art.put(root(), "wick", ball(1, 12, 16), enamel(vec3(0.02, 0.015, 0.012), 0, 0.9),
                 moveBy(0, 0.0025, 0)*stretch(0.0006, 0.0040, 0.0006))
  result.art.put(root(), "back", ball(1, 32, 16), enamel(vec3(0.3, 0.3, 0.32), 0, 0.6), moveBy(0.05, -0.05, -0.25)*stretch(0.08, 0.08, 0.08))
  result.art.put(root(), "window", ball(1, 12, 8), enamel(vec3(0, 0, 0), 0, 0.5, glow = vec3(3, 5, 9)), moveBy(-0.5, 0.4, -0.3)*stretch(0.12, 0.12, 0.12))
  result.art.addFlameLight("flame", fire, sec)
  result.light.airSamples = fire.flameSamples(sec)

when isMainModule:
  let dir = paramStr(1)
  createDir(dir)
  let w = paramStr(2).parseInt
  let preset = take(w, 16, 12, height = w*3 div 4).finalRender
  # Each test frame starts its own shot, so nothing before it is replayed.
  for part in paramStr(3).split(','):
    let f = part.parseInt
    let cuts = if f > 0: @[cut(Beat(tick: Tick(int64(f)*48000 div 24), name: "look"), shot)] else: @[]
    discard edit(shot, cuts).renderGpuFinal(dir, f, f+1, getEnv("SCULPT_GPU", "7900 XTX"), preset,
      extraMaterialGlsl = flameGlsl, pipeline = true)
