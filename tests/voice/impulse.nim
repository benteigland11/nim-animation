import tract_voice_lib
import std/[os,strutils]
import ../../examples/voice/areas

proc probe[N:static int](area:array[N,float64],label:string) =
  var tube:Tube[N]
  let walls=Boundaries(inlet:0.976,outlet: -0.983,carry:0.996)
  var output=newStringOfCap(480000)
  for i in 0..<12000:
    let y=tube.advance(area,float64(ord(i==0)),walls)
    output.add formatFloat(y,ffScientific,10) & "\n"
  doAssert tube.energy<1e-16
  writeFile(paramStr(1)/label & ".txt",output)
var plain:array[24,float64]
for v in plain.mitems:v=1.0
probe(plain,"cylinder")
probe(ahArea,"ah")
probe(resampleAreas[22](ahArea),"short")
probe(eeArea,"ee")
probe(ooArea,"oo")
probe(ihArea,"ih")
probe(uhArea,"uh")
