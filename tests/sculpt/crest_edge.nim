## A smooth ridge against an even sky must not end in a black line. Past the crest the
## smoothed normal faces away from the lens, and both tracers have to bend it back.
import std/[algorithm, os]
import sculpt/[finalrender, render_device, dunes]

proc even(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} = vec3(0.6, 0.6, 0.6)

let ridge = groundMesh(proc(x, z: float32): float32 = 1.6'f32 / (1 + (z + 9) * (z + 9) * 0.8'f32) + 0.12'f32 * x * 0.1'f32,
  0, 0, around = 60, inner = 1, reach = 60)

proc shot(t: Tick): Exposure =
  result = composeShot(t, worldPoint(0, 1.3, 1), worldPoint(0, 1.35, -9))
  result.light = meshLights(1)
  result.light.environment = even
  result.light.bounceSky = true
  result.art.put(root(), "ridge", ridge, enamel(vec3(0.4, 0.4, 0.4), 0, 0.6))

proc darkest(im: Image): float32 =
  ## The darkest pixel of the picture against the middle one of the ground.
  var all: seq[float32]
  for p in im.rgba: all.add p[1].float32
  all.sort()
  all[0] / all[all.len div 4]

let cfg = take(160, 96, 4, height = 90)
let cpu = darkest(shot.expose(0, cfg, true).image)
echo "CPU darkest ", cpu
when defined(sculptPristine): doAssert cpu < 0.71, "the old line has gone, so this test no longer looks at it"
else: doAssert cpu > 0.73, "a dark line runs along the crest"
when defined(animWithGl) and defined(sculptDevelopment) and not defined(sculptPristine):
  let card = openRenderer(RenderDevice.gpuResident, if paramCount() > 0: paramStr(1) else: getEnv("SCULPT_GPU", "7900 XTX"))
  let gpu = darkest(shot.expose(0, cfg.usingRenderer(card), true).image)
  echo "GPU darkest ", gpu
  doAssert gpu > 0.73, "a dark line runs along the crest on the GPU"
echo "PASS crest edges stay light"
