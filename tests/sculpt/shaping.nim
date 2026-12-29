import sculpt/fittedcast
from ../../examples/outskirts/layer_check import skinGap
import ../../examples/outskirts/[womenswear,collection,principals,passage,ensemble]

static:
  doAssert not compiles(block:
    const draft=princessSeams jersey:
      balance 11
      intake 14
      flare 18
      band 16)
  doAssert not compiles(block:
    const draft=princessSeams jersey:
      balance 11
      intake 6
      flare 16)
  doAssert not compiles(block:
    const invalid=bustResponse(0,0.8,7))
  doAssert not compiles(block:
    const jacket=clayChore.topPiece.tailoredBodice(princessCut(6,12,18,20)))
  doAssert Woman.miraSen.princessLook.topPiece==
    outfits[Woman.miraSen].topPiece.tailoredBodice(princessCut(8,14,26,30))

func movement(t:Tick):TorsoPose =
  let s=int64(t).float32/48000
  let pulse=ease(0.11,0.18,s)*ease(0.39,0.28,s)
  TorsoPose(collar:moveBy(0,0.024*pulse,0)*yaw(radians(0.19*pulse)),breath:0.5)

block response:
  let form=forms[Woman.miraSen]
  let grade=form.style.grade
  let last=Tick(48000)
  let shared=bakeBody(form.build,grade,movement,last)
  let pads=bakeBody(form.build,grade.withBustResponse(bustResponse()),movement,last)
  var peak,split,skin:float32
  for i in 0..120:
    let t=Tick(i*bodyStep)
    let frame=pads.bodySample(t)
    doAssert frame.skeleton==shared.bonesAt(t)
    doAssert frame.layers[fascia]==shared.bodyLayer(t,fascia)
    let old=shared.bodyLayer(t)
    for j,v in frame.layers[adipose]:
      let d=length(v.rawVec3-old[j].rawVec3)
      if j div drapeCols>=18:doAssert d==0
      skin=max(skin,d)
    let delta=frame.bustShift
    split=max(split,length(delta[0]-delta[1]))
    for v in delta:
      peak=max(peak,length(v))
      if i<10 or i==120:doAssert length(v)<0.00005
  echo "Paired pad travel, side difference, skin change mm ",peak*1000," ",split*1000," ",skin*1000
  doAssert peak>0.001 and peak<=0.012 and split>0.001 and skin>0.001

for male in [false,true]:
  let who=Woman.miraSen
  let actor=if male:WalkingModel(face:castList[edrinVale],skin:edrinVale.handSkin,
      form:ModelBlock(build:builds[edrinVale],style:styles[edrinVale]))
    else:who.responsiveModel(500)
  let intent=if male:walkingIntent(manners[edrinVale]) else:intentions[who]
  let walk=actor.walkModel(intent,68)
  let h=walk.human
  let look=who.princessLook
  let pants=sewTrousers(h.body,h.legs,h.motion,h.last,look.legPattern)
  var contrasts:seq[float32]
  for n in [52,57,63,67]:
    let t=Tick(n*2000)
    let pose=h.motion(t)
    let section=h.body.torsoSection(t)
    let tissue=h.legs.sampleLegs(t)
    let body=lowerBody(pose,section,tissue)
    let p=body.seatProfile
    let difference=0.5*(p[6].left+p[6].right)-p[6].centre
    contrasts.add difference
    echo "Male ",male," frame ",n," seat mm ",p[6]," relief ",difference
    let shell=pants.dressedLegs(body,t)
    shell.validate()
    doAssert skinGap(body.surface,shell).distance>0
    doAssert difference>4 and difference<70
    doAssert body.surface.vertices.len==shell.vertices.len
    for i,leg in pose.gait.legs:
      let form=section.glutealForm(leg,i==1,tissue)
      doAssert form.fold<0 and form.peak>form.fold and form.projection>0
      let thigh=body.thighSection(i==1,120)
      doAssert thigh.areaCm2>130
  doAssert contrasts.max-contrasts.min>0.01
  if not male:
    let t=Tick(57*2000)
    let a=walk.fitOutfit(outfits[who])
    let b=walk.fitOutfit(look)
    let refit=look.changePieces(fit=knitFit)
    doAssert refit.outerGarment.pattern==look.outerGarment.pattern
    let prior=h.body.bodyLayer(t)
    let plain=a.drape.sampleDrape(t)
    let shaped=b.drape.sampleDrape(t)
    doAssert plain.garment!=shaped.garment and prior==h.body.bodyLayer(t)
    var art:Sculpture
    art.addModel(root(),b,t)
    var seamCount=0
    for item in art.pieces:
      if item.id.string in ["/tailoring/waistSeam","/tailoring/peplum","/tailoring/princess1-0"]:
        item.mesh.validate()
        inc seamCount
    doAssert seamCount==3
