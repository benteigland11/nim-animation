## Reproducible breath groups with staggered face and torso responses.
import sculpt/[laughter,tailoring]

const puff:LaughPuff=(1'f32,0.25'f32,1'f32)
const laugh=chuckle([puff,(1.25'f32,0.16'f32,0.7'f32)])

static:
  template invalid(p:untyped) =
    block:
      var caught=false
      try:discard chuckle(p)
      except ValueError:caught=true
      doAssert caught
  invalid([])
  invalid([puff,puff])
  invalid([(NaN.float32,0.15'f32,0.5'f32)])
  invalid([(0'f32,0.07'f32,0.5'f32)])
  invalid([(0'f32,0.2'f32,1.2'f32)])

let poised=laugh.laughAt(Tick(46600))
doAssert poised.jaw>0 and poised.air==0 and poised.bounce==0
let puffed=laugh.laughAt(Tick(50760))
doAssert puffed.air==1 and puffed.bounce<1
let late=laugh.laughAt(Tick(54480))
doAssert late.squeeze==1 and late.bounce==1 and late.air<1
let pose=Stance().laughing(late)
doAssert pose.shoulders==[shoulderPose(0.087,0.039),shoulderPose(0.063,0.042)]
doAssert pose.incline>0
let face=expression(press=0.6).laughing(late)
doAssert face[partLips]>0 and face[seal]<0.6 and face[narrowL]>0
doAssert laugh.laughAt(Tick(60000)).bounce>0
doAssert laugh.laughAt(Tick(85000))==LaughSample()
for tick in countup(40000,86000,20):
  let p=laugh.laughAt(Tick(tick))
  for w in [p.jaw,p.air,p.squeeze,p.bounce]:doAssert w in 0'f32..1'f32
  expression(jaw=0.93,smile=1).laughing(p).validate()
doAssert laugh.laughAt(Tick(46600))==poised
echo "PASS staggered chuckle, bounded overlap and random access"
