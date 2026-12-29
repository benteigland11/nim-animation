import sculpt/optical_print
import output/api
var plate=PpmImage(width:101,height:5,rgb:newSeq[byte](101*5*3))
for i in 0..<plate.rgb.len:plate.rgb[i]=byte(i mod 256)
doAssert plate.lensPrint(printStock()).rgb==plate.rgb
for i in 0..<plate.rgb.len:plate.rgb[i]=0
let centre=(2*101+50)*3
for i in 0..2:plate.rgb[centre+i]=255
let flashed=plate.lensPrint(printStock(streak=2,span=0.04))
doAssert flashed.rgb[centre+3]==flashed.rgb[centre-3]
doAssert flashed.rgb[centre+5]>flashed.rgb[centre+3]
doAssert flashed.rgb[centre+5]>flashed.rgb[centre+17]
doAssert flashed.rgb[centre+5]>flashed.rgb[centre+101*3+2]
doAssert flashed.rgb[centre+2]==255 and flashed.rgb[0]==0
doAssert plate.rgb[centre+5]==0
try:
  discard printStock(span=0)
  doAssert false
except ValueError:discard
echo "PASS neutral print, highlight spread, edge and colour bounds"
