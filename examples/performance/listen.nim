## Print an inferred score for one or more isolated stems without a screenplay.
import std/[json,os]
import sculpt/prosody

when isMainModule:
  if paramCount()==0:quit "listen MONO_48K_PCM16.wav [...]",2
  var takes=newJArray()
  for path in commandLineParams():
    let plan=readDelivery(readFile(path))
    takes.add %*{"file":path.extractFilename,"rate":48000,"accents":plan.accents,
      "pause":{"first":plan.pause.first,"past":plan.pause.past}}
  echo pretty(takes)
