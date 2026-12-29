import performance_cues_lib
let d = delay(10,20,25)
doAssert d.local(30)==25

const anticipation = cueKernel(7,-3,1,3)
var ramp=0'f32
for i,w in anticipation.weights:ramp+=float32(i-3)*w
doAssert ramp/anticipation.total==1

# Place 36 source units in 60 output units, easing for 12 on either side.
const slow = rateChange(36,60,12)
doAssert slow.local(30)==18 and slow.local(63)==39
