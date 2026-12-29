import acoustic_tube_lib
var bore:Tube[4]
let walls=Boundaries(inlet:0.92,outlet: -0.8,carry:0.998)
var peak=0.0
for i in 0..200:
  let value=bore.advance([1.0,2.0,0.6,1.2],float64(ord(i==0)),walls)
  peak=max(peak,abs(value))
doAssert peak>0
