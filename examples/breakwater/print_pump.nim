## A separate, reversible print. Keep the ungraded frames for comparison.
import std/[os,strutils]
import sculpt/optical_print
import output/api
const stock=printStock(streak=1.28,span=0.045,falloff=0.198,contrast=1.155,cool=0.69)
let dest=paramStr(2)
if dest!="-":createDir(dest)
for i in paramStr(3).parseInt..paramStr(4).parseInt:
  let name=align($i,4,'0') & ".ppm"
  let plate=readPpmP6(paramStr(1)/name)
  if plate.issues.len>0:quit "Cannot read " & name
  let exposed=plate.value.lensPrint(stock)
  if dest=="-":
    # Streaming PPM keeps the same quantized bytes without a second frame store.
    stdout.write "P6\n",exposed.width," ",exposed.height,"\n255\n"
    if stdout.writeBuffer(unsafeAddr exposed.rgb[0],exposed.rgb.len)!=exposed.rgb.len:
      quit "Short write at " & name
  else:
    let issues=saveRgb8(exposed.width,exposed.height,exposed.rgb,dest/name)
    if issues.len>0:quit "Cannot write " & name & " - " & issues[0].message
