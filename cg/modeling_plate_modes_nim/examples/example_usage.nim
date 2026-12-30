## Drive a brass plate at three resonances and print each still-line figure.
import std/strutils
import plate_modes_lib

let modes = plateModes(plateSpec())
for mode in [8, 14, 22]:
  let map = modes.amplitudeMap(modes.drive(0.12, 0.0, 1.0, modes.hertz[mode]), 33, 33)
  echo formatFloat(modes.hertz[mode], ffDecimal, 1), " Hz"
  for r in 0..<33:
    var line = ""
    for c in 0..<33: line.add(if map.values[r*33+c] < 0.12*map.peak: "# " else: ". ")
    echo line
