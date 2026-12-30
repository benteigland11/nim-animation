## A lamp gliding through dust must not flicker as it crosses the grid that holds it.
import std/strformat
import sculpt/[api, atmosphere]

proc glow(x: float32; spot: bool): float32 =
  ## All the lamp light a wide view collects from the dust, for one lamp position.
  var air = mist(worldPoint(-6, -4, -6), worldPoint(6, 4, 12), 0.02, vec3(0, 0, 0), [27, 25, 41], metres(0.2), 0.9)
  let at = worldPoint(x, 0.37'f32 * x, 0.6'f32 * x)
  if spot: air.spotlight(at, worldPoint(x, 0.37'f32 * x, 20), vec3(100, 0, 0), degrees(13), 0.7, metres(0.09))
  else: air.pointLight(at, vec3(100, 0, 0), metres(0.09))
  let grid = air.bake(nil, Tick(0))
  for i in -20 .. 20:
    for j in -40 .. 40:
      result += grid.integrate(vec3(i.float32 * 0.2'f32, -4, 2.6'f32 + j.float32 * 0.15'f32), vec3(0, 1, 0), 0, 8).radiance[0]

for spot in [false, true]:
  var low = Inf.float32
  var high = 0'f32
  for k in 0 .. 24:
    let g = glow(k.float32 * 0.04'f32, spot)
    low = min(low, g)
    high = max(high, g)
  echo &"spot {spot}: dimmest {low:.1f} brightest {high:.1f} ratio {high / low:.3f}"
  doAssert high / low < 1.10, "The glow round a moving lamp pulses with the dust grid"
echo "lamp drift ok"
