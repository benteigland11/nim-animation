## Lean a candle flame in a draught, blow it out, watch the smoke, then relight it.
import std/math
import candle_flame_lib

func mm(v: float64): float64 = round(v*1000, 1)

var flame = newFlame(flameSpec(), wick = [0.0, 0.0, 0.0], seed = 4)
let draught = proc(p: Vec, t: float64): Vec = [0.15*sin(5*t), 0.0, 0.0]
flame.advance(1.0, draught)
echo "burning: ", mm(flame.sections(16)[^1].p[1]), " mm tall, light ", round(flame.power, 2)

let breath = proc(p: Vec, t: float64): Vec = [2.0, 0.0, 0.0]
var held = 0.0
while flame.lit:
  flame.advance(1/120, breath)
  held += 1/120
echo "blown out after ", mm(held), " ms"

flame.advance(1.5)
var top = 0.0
for knot in flame.smoke(64):
  if knot.amount > 0: top = max(top, knot.p[1])
echo "smoke ", mm(top), " mm up, wick heat ", round(flame.heat, 2)

flame.ignite()
flame.advance(0.5)
echo "relit: light ", round(flame.power, 2)
