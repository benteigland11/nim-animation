import crimped_tuft_lib
let sample=tuft()
var strokes:seq[seq[FibrePoint]]
for i in 0..<12:
  strokes.add sample.fibre(0.7,30.0*i.float64,75,0.9,65,25)
doAssert strokes.len==12 and strokes[0].len==25
echo strokes[0][^1]
