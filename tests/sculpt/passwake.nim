import sculpt/passwake
func pass(speed,height:float32):WakeTrail =
  result.tracePass(1,vec3(0,height,-0.5*speed))
  result.tracePass(2,vec3(0,height,0.5*speed))
let seed=variation(231,7)
let origin=vec3(2,0,0)
let fast=pass(30,1).wakeAt(origin,5,30)
let slow=pass(15,1).wakeAt(origin,5,30)
let reverse=pass(-30,1).wakeAt(origin,5,30)
let high=pass(30,7).wakeAt(origin,5,30)
doAssert fast.time==1.5 and fast.strength==2*slow.strength
doAssert pass(0,1).wakeAt(origin,5,30).strength==0
doAssert high.strength==0
doAssert pass(30,1).wakeAt(vec3(4,0,0),5,30).strength<fast.strength
let paper=fast.scatterItem(origin,seed)
let rest=high.scatterItem(origin,seed)
doAssert rest.tumbleAt(10)==rest.tumbleAt(0)
doAssert paper.tumbleAt(fast.time).translationPart==origin
let middle=paper.tumbleAt(2)
doAssert middle.translationPart[1]>0
doAssert paper.tumbleAt(10)==paper.tumbleAt(6)
doAssert paper.tumbleAt(2)==middle
doAssert paper.tumbleAt(10).translationPart[2]>0
doAssert reverse.scatterItem(origin,seed).tumbleAt(10).translationPart[2]<0
doAssert reverse.scatterItem(origin,seed).tumbleAt(10).translationPart[0]>2
var trail=pass(20,1)
try:
  trail.tracePass(2,origin)
  doAssert false
except ValueError:discard
const strip=wakePatch(6,-2,2,0,1,2,5,30)
static:
  doAssert not compiles(block:
    const bad=wakePatch(1,0,1,0,4,2,5,30)
    discard bad)
var row:WakeScatter
row.scatterStrip(trail,strip,789,30,0.02,1,1.4)
row.scatterStrip(trail,strip,789,30,0.02,1,1.4)
doAssert row.len==12
for i in 0..<6:
  doAssert row[i]==row[i+6]
  let x=row[i].item.tumbleAt(0).translationPart[0]
  doAssert abs(x)>=1 and abs(x)<=2 and (x>0)==(i mod 2==0)
