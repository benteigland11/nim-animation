## Flame sounds land on the recorded events.
import std/math
import sculpt/[candle, candlesound, forms]

proc loud(t: StereoTrack, a, b: float): float =
  for i in int(a*t.rate.float)..<int(b*t.rate.float): result += t.left[i]*t.left[i]+t.right[i]*t.right[i]
  result = sqrt(result/((b-a)*t.rate.float))

let puff = breath(1, 0.8, 6, vec3(0, 0, 0), vec3(0, 0, 1))
let fire = flameTake(vec3(0, 0, 0.2), 4, [puff], relight = [3'f32])
var track = quietRoom(4, level = 0, hum = 0)
track.addFlame(fire)
let gone = fire.outs[0].float
doAssert track.loud(gone, gone+0.05) > 4*track.loud(0.3, 0.9)
doAssert track.loud(2, 2.7) < 1e-3
doAssert track.loud(2.8, 3) > 10*track.loud(2, 2.7) # Crackle first.
doAssert track.loud(3, 3.1) > track.loud(2.8, 3)
echo "PASS flutter, clap, crackle and pop on their frames"

track.settle(peak = 0.5)
var top = 0.0
for v in track.left: top = max(top, abs(v))
for v in track.right: top = max(top, abs(v))
doAssert abs(top-0.5) < 0.02
echo "PASS level"
