## One grain leaves a scrape at 14 m/s, skips along the ground and cools.
import std/strformat
import spark_flight_lib

let spec = sparkSpec()
let grain = spec.launch(born = 0, at = [0'f32, 1.2, 0], speed = [14'f32, 3, 0], radius = 0.0006, floor = 0, seed = 3)
for i in 0..6:
  let t = grain.life*i.float32/6
  let p = grain.position(t)
  let c = incandescence(grain.temperature(t))
  echo &"{t:.2f} s  {p[0]:5.2f} m along  {p[1]:4.2f} m up  {grain.temperature(t):4.0f} K  red {c[0]:.4f} green {c[1]:.4f}"
echo &"{grain.turns.len} bounces, then {spec.burst(grain, 0.15, 4, 7).len} pieces if it bursts"
