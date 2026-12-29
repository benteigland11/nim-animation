import sculpt/snatch

const cue=snatchCue(0,1,2,3,4,5)
static:
  doAssert not compiles(snatchCue(0,1,2,2,4,5))
  doAssert not compiles(snatchCue(0,1,2,3,2,5))

template rejects(body:untyped) =
  block:
    var caught=false
    try:discard body
    except ValueError:caught=true
    doAssert caught

rejects snatch(-Inf,1,2,3,4,5)
rejects snatch(0,1,0.9,2,3,4)
rejects cue.sample(NaN)
doAssert cue.sample(-1)==cue.sample(6)
doAssert cue.sample(1)==cue.sample(2)
doAssert cue.sample(3)==cue.sample(4)
doAssert cue.sample(0.19).pose.indexProx.flex < cue.sample(0).pose.indexProx.flex
doAssert cue.sample(0.19).pose.pinkyProx==cue.sample(0).pose.pinkyProx
doAssert cue.sample(2.1).pose.pinkyProx.flex > cue.sample(2).pose.pinkyProx.flex
doAssert cue.sample(2.1).pose.indexProx==cue.sample(2).pose.indexProx
doAssert cue.sample(2.1).pose.pinkyDist==cue.sample(2).pose.pinkyDist
block thumb:
  # Check the actual cast lengths. A valid joint pose can still leave the
  # thumb pointing alongside the index or crossing it during the miss.
  let open=castHand(cue.sample(1).pose,0).skeleton
  let tip=open.tipPose("thumbDist").translationPart
  let base=open.bonePose("indexProx").translationPart
  doAssert tip[0]<base[0]-0.06 and tip[1]<base[1]-0.015
  let early=cue.sample(2.33).pose
  doAssert early.thumbMeta.twist>cue.sample(2).pose.thumbMeta.twist
  doAssert early.thumbDist==cue.sample(2).pose.thumbDist
  doAssert cue.sample(2.6).pose.thumbDist.flex>early.thumbDist.flex
  doAssert cue.sample(4.06).pose.thumbDist.flex<cue.sample(4).pose.thumbDist.flex
  doAssert cue.sample(4.06).pose.thumbMeta==cue.sample(4).pose.thumbMeta
  var gap=1'f32
  for i in 0..40:
    let hand=castHand(cue.sample(2+i.float32/40).pose,0).skeleton
    let a=hand.tipPose("thumbDist").translationPart
    let b=hand.tipPose("indexDist").translationPart
    gap=min(gap,length(a-b))
  doAssert gap>0.03 and gap<0.05
let instant=snatch(0,1,1,2,2,3)
doAssert instant.sample(2).closure==1 and instant.sample(3).closure==0
var previous=0'f32
var nearest=1'f32
for k in 0..1500:
  let s=k.float32/300
  let action=cue.sample(s)
  let hand=solve(action.pose,false)
  doAssert action.closure in 0'f32..1'f32
  if s<=3:doAssert action.closure>=previous
  else:doAssert action.closure<=previous
  previous=action.closure
  const tips=["thumbDist","indexDist","middleDist","ringDist","pinkyDist"]
  for i,a in tips:
    let tip=hand.tipPose(a).translationPart
    for j in 0..<i:
      nearest=min(nearest,length(tip-hand.tipPose(tips[j]).translationPart))
echo "Closest distal tips ",nearest*1000," mm"
doAssert nearest>0.012

block edge:
  const thin=cue.pinchEdge
  let open=thin.sample(1).pose
  let early=thin.sample(2.1).pose
  doAssert open.pinkyMid.flex>cue.sample(1).pose.pinkyMid.flex
  doAssert early.indexProx.flex>open.indexProx.flex and early.pinkyProx==open.pinkyProx
  doAssert early.thumbMeta.twist>open.thumbMeta.twist and early.thumbDist==open.thumbDist
  doAssert thin.sample(0)==thin.sample(5) and thin.sample(0)==cue.sample(0)
  doAssert thin.sample(3).closure==1 and thin.sample(3)==thin.sample(4)
  var previous=0'f32
  var closest=1'f32
  for k in 0..1500:
    let s=k.float32/300
    let action=thin.sample(s)
    let hand=solve(action.pose,false)
    if s<=3:doAssert action.closure>=previous
    else:doAssert action.closure<=previous
    previous=action.closure
    const tips=["thumbDist","indexDist","middleDist","ringDist","pinkyDist"]
    for i,a in tips:
      let tip=hand.tipPose(a).translationPart
      for j in 0..<i:
        closest=min(closest,length(tip-hand.tipPose(tips[j]).translationPart))
  let closed=castHand(thin.sample(3).pose,0).skeleton
  let gap=length(closed.tipPose("thumbDist").translationPart-closed.tipPose("indexDist").translationPart)
  echo "Edge pinch ",gap*1000," mm, minimum tip separation ",closest*1000," mm"
  doAssert closest>0.012 and gap in 0.016'f32..0.021'f32
