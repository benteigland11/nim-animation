## A hammer blow on a small piece of road, sampled before, during and after.
import std/strformat
import pavement_break_lib

let road = breakUp([-4'f32, -4], [4'f32, 4],
  [stamp(0, 0, 1, 1.5, 0.45, heave = 0.22, hop = 2.4, chunks = 40, throwing = 5)])
echo &"{road.plates.len} plates"
for t in [0.5'f32, 1.05, 1.3, 3]:
  var moved = 0
  for i in 0..road.plates.high:
    if road.stateAt(i, t).shrink < 1: inc moved
  echo &"{t:.2f} s: middle {road.heightAt(0, 0, t):.2f} m, rim {road.heightAt(1.7, 0, t):.2f} m, " &
    &"{moved} plates broken, {road.chunksAt(t).len} chunks"
