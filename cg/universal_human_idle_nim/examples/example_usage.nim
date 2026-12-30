## Print ten seconds of a person listening on their feet.
import std/strformat
import human_idle_lib

const person = 42'u32
let eyes = gazeTiming(listening)
let feet = standingHabit()
for i in 0..20:
  let t = i.float32*0.5
  let look = eyes.lookAt(person, t, scan = 2.5)
  let lids = blinkClosure(eyes.blinksPerMinute, person, t)
  let weight = feet.weightAt(person, t)
  echo &"{t:4.1f}s  eyes {look.side:5.1f} {look.up:5.1f} deg  lids {lids:3.1f}  left leg {50 + 50*weight:3.0f}%"
