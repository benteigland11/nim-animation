## Dust that hides a tower hides the edge of the sun as well. Both tracers have to agree,
## and clear air keeps its disc.
import std/os
import sculpt/[finalrender, render_device, cinema]

proc even(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} = vec3(0.2, 0.2, 0.2)

proc sky(sight: float32): Composition =
  (proc(t: Tick): Exposure =
    result = composeShot(t, worldPoint(0, 1, 0), worldPoint(0, 5, -8))
    result.light = meshLights(1)
    result.light.illuminate(sunlight(Direction[World](unit(vec3(0, 4, -8))), vec3(0.9, 0.6, 0.4), degrees(12)), even, 1)
    result.light.extinction = vec3(1, 1, 1) * (3.912'f32 / sight)
    result.art.put(root(), "stone", ball(0.2, 12, 8), enamel(vec3(0.4, 0.4, 0.4), 0, 0.6), moveBy(0, 0, -4)))

proc brightest(im: Image): float32 =
  for p in im.rgba: result = max(result, p[1].float32)

let cfg = take(120, 8, 4, height = 68)
proc judge(name: string; cfg: Take) =
  let clear = brightest(sky(20000).expose(0, cfg, true).image)
  let storm = brightest(sky(200).expose(0, cfg, true).image)
  echo name, " clear ", clear, " storm ", storm
  doAssert clear > 2, "clear air lost its sun"
  when defined(sculptPristine): doAssert storm > 2, "a finished film would change"
  else: doAssert storm < 0.6, "the sun shows a hard disc through the storm"
judge("CPU", cfg)
when defined(animWithGl) and defined(sculptDevelopment):
  judge("GPU", cfg.usingRenderer(openRenderer(RenderDevice.gpuResident, if paramCount() > 0: paramStr(1) else: getEnv("SCULPT_GPU", "7900 XTX"))))
echo "PASS the storm hides the sun"
