## A soft voiced onset partway through an outward breath. The actor's
## recorded chest supplies both the amplitude envelope and its timing.
import std/[json,os,math]
import ./score, ./wav

func sigh*(sheet:JsonNode):Utterance[22] =
  if sheet["rate"].getInt!=rate:raise newException(ValueError,"Expected 48 kHz")
  let curve=sheet["controls"]["release"]
  let n=sheet["samples"].getInt
  var first=n
  var last=0
  var peak=0.0
  for row in curve:
    let flow=row[1].getFloat
    if flow>0:
      peak=max(peak,flow)
      first=min(first,row[0].getInt)
      last=max(last,row[0].getInt)
  if first>=last or last>=n:raise newException(ValueError,"Expected an outward breath")
  var keys:seq[Key[22]]
  for row in curve:
    let tick=row[0].getInt
    let u=clamp((tick-first).float64/(last-first).float64,0.0,1.0)
    let release=row[1].getFloat/peak
    let effort=0.29*release*exp(-pow((u-0.38)/0.196,2))
    let hz=207+24*exp(-pow((u-0.291)/0.118,2))-64*u
    var g=pose(resampleAreas[22](uhArea),hz,effort,openness=0.77,breath=0.96,instability=0.71)
    g.velum=0.36+0.44*u
    g.areas[^1]*=0.22-0.158*u
    g.excitation.softness=0.9
    g.excitation.leak=0.89
    keys.add Key[22](tick:tick,pose:g)
  keys.add Key[22](tick:n,pose:keys[^1].pose)
  build(rate,keys)

when isMainModule:
  let dir=paramStr(1)
  let performance=sigh(parseFile(dir/"events.json"))
  var v=voice(performance,wordWalls,seed,Radiation(fold:integratedLF,dampingHz:2850,coupling:0.37))
  var pcm=newSeq[float64](performance.duration)
  for x in pcm.mitems:x=v.nextSample()
  pcm.save("sigh",3.5,dir)
