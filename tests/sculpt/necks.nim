## Neck casting and collar ease must remain independent of costume transfers.
import sculpt/[costume,subtext,dynamics]
import ../../examples/outskirts/[principals,gestures,ensemble]

static:
  doAssert not compiles(block:
    const invalid=neckShape(1.3,0.75,5)
    discard invalid)
  const close=dress corinDace:
    wear ValeSuit
    fit closeFit
  doAssert close.garment.pattern.collarEase==1
  doAssert ValeSuit.pattern.collarEase==2
  doAssert costumeFor(corinDace,ValeSuit,relaxedFit).garment.pattern.collarEase==3.5
  doAssert withCollarEase(ValeSuit.pattern,3).collarEase==3

for v in [NaN.float32,Inf.float32,-1'f32,15'f32]:
  var caught=false
  try:discard neckShape(0.9,0.78,v)
  except ValueError:caught=true
  doAssert caught
  caught=false
  try:discard withCollarEase(ValeSuit.pattern,v)
  except ValueError:caught=true
  doAssert caught

for who,base in [vale,corin,solt]:
  let role=base.withNeck(necks[Player(who)])
  let original=base.perform(expression(),0)
  let revised=role.perform(expression(),0)
  let eyes=(base.eyes[0]+base.eyes[1])*0.5
  doAssert base.eyes==role.eyes
  doAssert original.uv==revised.uv and original.varying==revised.varying
  var widened=0
  for i,p in original.vertices:
    let q=revised.vertices[i]
    let restVertex=original.varying[i]
    let drop=eyes[1]-restVertex[1]
    if drop<0.067 or restVertex[2]>0.045:doAssert q.rawVec3==restVertex
    if drop in 0.10..0.128 and abs(restVertex[0]) in 0.035..0.05 and
       abs(restVertex[2])<0.019 and abs(q.x)>abs(p.x)+0.004:inc widened
  doAssert widened>5
  doAssert base.perform(expression(),0).vertices==original.vertices
  echo "PASS ",Player(who)," widened lower neck with fixed face and bind coordinates"

proc unilateral() =
  let role=castList[corinDace].role
  let rest=direction(corinDace,role,Tick(0))
  let pose=Stance(shoulders:[shoulderPose(0.24,0.12),ShoulderPose()])
  let up=rest.carry(pose,builds[corinDace])
  proc meshMotion(note:ActingPose):TissueMotion=role.reactionMotion(note.body,note.crown)
  let a=role.perform(rest.body.face,0,meshMotion(rest))
  let b=role.perform(up.body.face,0,meshMotion(up))
  var rise:float32
  for i,v in a.vertices:
    if a.varying[i][0]>0:doAssert v==b.vertices[i]
    rise=max(rise,b.vertices[i].y-v.y)
  doAssert rise>0.003
  echo "PASS unilateral trapezius lift (mm) ",1000*rise
unilateral()

func midline(f:CollarFrame):float32 =
  # Trace a closed shirt course rather than a projected width. The two
  # sides can move differently when the actor tilts or raises a shoulder.
  const row=neckCols*(neckRows div 2)
  for i in 0..<neckCols:
    result+=length(f.shirt[row+i]-f.shirt[row+(i+1) mod neckCols])

let close=rehearse(costumeFor(corinDace,charcoalCorin.garment,closeFit))
let loose=rehearse(costumeFor(corinDace,charcoalCorin.garment,relaxedFit))
for n in [0,26,71]:
  let t=Tick(n*2000)
  let a=close.sampleCollars(t)
  let b=loose.sampleCollars(t)
  doAssert a.skin==b.skin and a.shirt!=b.shirt and a.jacket!=b.jacket
  doAssert a.midline<b.midline
  echo "Frame ",n," shirt circumference (mm), close and relaxed ",1000*a.midline," ",1000*b.midline
  for layer in [a,b]:doAssert layer.report.metrics.maxPenetration<1e-6
echo "PASS independent cutting ease on the same moving neck"
