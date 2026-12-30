## Render the film's sound from the recorded takes: sound OUT.wav
import std/os
import sculpt/platesound
import ./score

let music = plateScore()
let drops = music.water
let grains = music.sand(drops)
music.plateSound(clock, grains, drops, fps).saveWav(paramStr(1))
for e in drops.dropEvents: echo "frame ", e.frame, " at ", e.frame/fps, " s: ", e.before, " to ", e.after, " drops"
