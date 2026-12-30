## Check the unloaded body first, then the dressed meshes.
import sculpt/[fittedcast,contacts,dermis]
import ../../examples/outskirts/[womenswear,collection]

static:
  doAssert not compiles(block:
    discard WalkingModel().withSkinProfile(DermisProfile(depth:2)))
  doAssert not compiles(block:
    const incomplete=measurements:
      build TorsoBuild.regular)
  doAssert not compiles(block:
    const duplicate=measurements:
      build TorsoBuild.regular
      build TorsoBuild.broad
      torso forms[Woman.miraSen].style.grade
      stride forms[Woman.miraSen].style
      standing (1555'f32,853'f32,466'f32))
  doAssert not compiles(block:
    const bad=measurements:
      build TorsoBuild.byCut
      torso forms[Woman.miraSen].style.grade
      stride forms[Woman.miraSen].style
      standing (1555'f32,853'f32,466'f32))
  doAssert not compiles(block:
    const bad=figureShape(45,95,142,-12))
  doAssert not compiles(block:
    const bad=groom:
      cut pixie
      lengthMm 465)
  doAssert not compiles(block:
    const bad=groom:
      cut waistLength
      lengthMm 850)

func neutralPose(t:Tick):TorsoPose =
  TorsoPose(collar:identity[Local,Local](),breath:0.5)

block:
  let form=forms[Woman.miraSen]
  let grade=form.style.grade
  let control=grade.withFigure(figureShape(0,151,154,-23,0.83))
  let t=Tick(1600)
  let a=bakeBody(form.build,control,neutralPose,t)
  let b=bakeBody(form.build,grade,neutralPose,t)
  doAssert a.bonesAt(t)==b.bonesAt(t)
  for layer in [fascia,contractile]:
    doAssert a.bodyLayer(t,layer)==b.bodyLayer(t,layer)
  let before=a.bodyLayer(t)
  var peak:float32
  for i,p in b.bodyLayer(t):
    peak=max(peak,length(p.rawVec3-before[i].rawVec3))
  echo "Mira added surface depth mm ",peak*1000
  doAssert peak in 0.035'f32..0.049'f32

proc hair(art:Sculpture):Mesh =
  for part in art.pieces:
    if part.id.string=="/subject/cast/hair":return part.mesh
  raise newException(ValueError,"Missing groom")

var faces:array[Woman,ref FaceAnatomy]
for who in Woman:
  let walk=who.model(1100).walkModel(intentions[who],21)
  let role=walk.actor.face.role
  faces[who]=role.anatomy
  doAssert role.lipClearance in 0'f32..0.00206'f32
  var closed:Sculpture
  closed.addCastHead(root(),walk.actor.face,expression(blink=1),worldPoint(0,0,1))
  var eyes=0
  for part in closed.pieces:
    if part.id.string in ["/eye0","/eye1"]:
      inc eyes
      for v in part.mesh.varying:doAssert min(v[0],v[1])<0.0005
  doAssert eyes==2
  let fit=walk.fitOutfit(outfits[who])
  let site=root().child("subject",identity[Local,Local]())
  var held:Mesh
  for n in [12,19,12]:
    let t=Tick(n*2000)
    var art:Sculpture
    art.addModel(site,fit,t)
    let locks=art.hair
    var extent=0'f32
    for p in locks.curveVertices:extent=max(extent,-p[1])
    let guard=walk.acting(t).body.clothGuard(fit.drape.sampleDrape(t))
    var worst=1'f32
    for span in locks.curveMotion:
      for k in span.a+1..span.b:
        let p=locks.curveVertices[k]
        if p[1] < -0.24:worst=min(worst,guard(vec3(p[0],p[1],p[2])))
    echo who," frame ",n," hair depth mm ",extent*1000," guard clearance mm ",worst*1000
    doAssert worst >= -0.0001 and worst<0.1
    let expected=[465,540,382][who.ord]
    doAssert abs(1000*extent-expected.float32)<32
    if held==nil:held=locks
    elif n==12:doAssert held.curveVertices==locks.curveVertices
    else:doAssert held.curveVertices!=locks.curveVertices
    for i in 0..1:
      let arm="/subject/bareArm" & $i
      let hand="/subject/hand" & $i & "/flesh"
      let leg="/subject/trouser" & $i
      if who!=Woman.lenaHart:
        doAssert art.surfaceGap("/subject/tailoring/sleeve" & $(2*i-1),arm).toFloat32>0
        doAssert art.surfaceGap(arm,hand).toFloat32<0.0001
      if who==Woman.inesVale:
        doAssert art.surfaceGap(leg,"/subject/bareLeg" & $i).toFloat32>0
      doAssert art.surfaceGap(leg,hand).toFloat32>0
  if who==Woman.miraSen:
    let t=Tick(24000)
    let sunlit=walk.actor.withSkinProfile(naturalDermis)
    doAssert sunlit.face!=walk.actor.face
    doAssert sunlit.face.role.identityKey==walk.actor.face.role.identityKey
    let mark=walk.faceMark(t)
    let posed=root().child("subject",walk.human.motion(t).placement)
    let eyes=posed.eyeMark(role,walk.acting(t))
    doAssert length(eyes.rawVec3-(mark.at+mark.forward*0.07))<1e-5
    proc breeze(time:Tick,p:Point[World]):Vec3=vec3(2.5,0,0.5)
    var windy:Sculpture
    windy.addModel(site,fit,t,wind=breeze)
    doAssert windy.hair.curveVertices!=held.curveVertices
    let before=walk.human.body.bodyLayer(t)
    let other=walk.fitOutfit(bretonKnit)
    doAssert other.drape.sampleDrape(t).garment!=fit.drape.sampleDrape(t).garment
    doAssert before==walk.human.body.bodyLayer(t)

# Check anatomical landmarks on the actual walking cast, independent of the
# hair, complexion, wardrobe and expression. All coordinates are in metres.
func mouthSpan(f:ref FaceAnatomy):float32=f.side[1].seam[5][0]-f.side[0].seam[5][0]
func jawSpan(f:ref FaceAnatomy):float32=f.side[1].jaw[0]-f.side[0].jaw[0]
func lowerFace(f:ref FaceAnatomy):float32=f.side[0].eye[1]-f.chin[1]
for who,f in faces:
  echo who," jaw, mouth and eye-to-chin in mm ",jawSpan(f)*1000," ",mouthSpan(f)*1000," ",lowerFace(f)*1000
let mira=faces[Woman.miraSen]
let lena=faces[Woman.lenaHart]
let ines=faces[Woman.inesVale]
doAssert mouthSpan(mira)+0.002<mouthSpan(lena) and mouthSpan(lena)+0.006<mouthSpan(ines)
doAssert lowerFace(lena)>max(lowerFace(mira),lowerFace(ines))+0.004
doAssert min(jawSpan(ines),jawSpan(mira))>jawSpan(lena)+0.010
