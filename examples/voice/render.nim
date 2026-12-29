import std/[os,times]
import ./score, ./wav

template vowel(area,hzValue,air,opening:untyped):untyped =
  block:
    const
      off=pose(area,hzValue,0,openness=opening,breath=air)
      on=pose(area,hzValue,0.6,openness=opening,breath=air)
    utterance(area.len,rate):
      key rest,0,off
      key attack,2880,on
      key sustain,24000,on
      key release,27840,off
      key next,36000,off

if paramCount()!=1: quit "render OUTPUT_DIR",2
createDir(paramStr(1))
var controls,readings:seq[float64]
let start=cpuTime()
controls.append vowel(ahArea,125,0,0.62)
controls.append vowel(eeArea,125,0,0.62)
controls.append vowel(ooArea,125,0,0.62)
controls.append vowel(ahArea,125,0,0.62)
controls.append vowel(ahArea,185,0,0.62)
controls.append vowel(resampleAreas[22](ahArea),125,0,0.62)
controls.append vowel(ahArea,125,0.78,0.62)
for s in [direct,guarded,urgent]: readings.append(s,wordWalls)
echo "Synthesis CPU seconds ",cpuTime()-start
controls.save("controls",1.7)
readings.save("budget",2.0)
