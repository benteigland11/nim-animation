## Casting, landmarks, shared skin coordinates and blink invariants.
import std/strutils
import sculpt/[subtext,portraitcast,cinema]
import ../../examples/outskirts/[binding,principals,tovin]

template rejected(op:untyped) =
  block:
    var caught=false
    try:discard op
    except ValueError:caught=true
    doAssert caught

block bake:
  let data=static(staticRead("../../examples/outskirts/vale.acting"))
  let mesh=static(staticRead("../../examples/outskirts/vale.mesh"))
  let split=data.find("face-fit-v1")
  doAssert split>0
  let legacy=readPerformer(mesh,data[0..<split])
  doAssert legacy.anatomy==nil
  doAssert legacy.perform(expression()).vertices==vale.perform(expression()).vertices
  rejected readPerformer(mesh,data[0..<split] & "face-fit-v1 0.5\n0")
  rejected readPerformer(mesh,data.replace("face-fit-v1 0.81000000","face-fit-v1 1.2"))
  rejected readPerformer(mesh,data.replace("537 472 470","999999 472 470"))
  echo "PASS legacy cast, missing and invalid landmark data"

block fit:
  for i,actor in company:
    let role=actor.role
    let face=role.anatomy
    doAssert face!=nil and face.maturity in 0'f32..1'f32
    doAssert face.mouth==(role.restPoint(537)+role.restPoint(520))*0.5
    doAssert length(face[].lipSpace(face.mouth))<0.00001
    for j,side in face.side:
      let lids=side.lidSection(side.eye[0])
      doAssert lids.upper-lids.lower in 0.005'f32..0.011'f32
      doAssert isFinite(role.globeCentre(j)) and side.mobility in 0.75'f32..1.35'f32
      doAssert abs(abs(face[].lipSpace(side.seam[5])[0])-0.022)<1e-6
      for landmark in side.seam:
        let line=side.lipSection(landmark[0])
        doAssert abs(line.centre-landmark[1])<1e-6
    var found=false
    for part in fittingShot(i,Tick(0)).art.pieces:
      if part.id.string.endsWith("/face"):
        doAssert part.anatomy==face
        found=true
    doAssert found
  echo "PASS four principals and independent fifth identity, rest contours reach the skin"

block reshapeAndShade:
  let role=adultBasis.sculptFace(FaceShape())
  var offsets=newSeq[Vec3](role.restCount)
  let step=vec3(0,0.003,0.002)
  for id in [537,520]:offsets[id]=step
  let remodel=role.reshape(offsets)
  doAssert length(remodel.anatomy.mouth-role.anatomy.mouth-step)<1e-6
  doAssert remodel.anatomy.side[0].upper==role.anatomy.side[0].upper
  doAssert role.anatomy.side[1].seam[5]==remodel.anatomy.side[1].seam[5]
  let q=role.anatomy.mouth+vec3(0,-0.004,0.004)
  var p=ShadingPoint(varying:q,local:Point[Local](q),normal:Normal[World](vec3(0,0,1)),
    worldToLocal:identity[World,Local]())
  var a,b:SurfaceResponse
  p.anatomy=addr role.anatomy[]
  dermalResponse(vec3(0.28,0.12,0.08),p,a)
  p.anatomy=addr remodel.anatomy[]
  dermalResponse(vec3(0.28,0.12,0.08),p,b)
  doAssert a.coat>b.coat and a.dye!=b.dye
  let full=adultBasis.sculptFace(FaceShape(hollow: -0.94,cheekbones:0.7))
  doAssert abs(full.anatomy.side[0].mobility-role.anatomy.side[0].mobility)>1e-5
  echo "PASS moving the seam moves the wet mask, cheek sculpt changes mobility"

block lids:
  let original=corin.withLidLift(0.145,0.112)
  let adjusted=original.fittedLids
  func openings(r:Performer):array[2,float32] =
    for i,s in r.anatomy.side:
      let line=s.lidSection(s.eye[0])
      result[i]=line.upper-line.lower
  let a=original.openings
  let b=adjusted.openings
  doAssert b[0]<a[0] and b[1]<a[1] and b[1]-b[0]>0.0002
  let shut=expression(blink=1)
  let before=original.perform(shut)
  let after=adjusted.perform(shut)
  for i,v in before.vertices:
    doAssert length(v.rawVec3-after.vertices[i].rawVec3)<1e-6
  for i,actor in company:
    let frame=[12,29,19,36,15][i]
    var eyes=0
    for part in fittingShot(i,Tick(frame*2000)).art.pieces:
      if part.id.string.endsWith("/eye0") or part.id.string.endsWith("/eye1"):
        var gap=0'f32
        for q in part.mesh.varying:gap=max(gap,min(q[0],q[1]))
        echo labels[i]," closed gap (mm) ",gap*1000
        doAssert gap<0.0005
        inc eyes
    doAssert eyes==2
  echo "PASS preserved resting asymmetry and sub-micron agreement at full closure"

block lips:
  for i in 0..3:
    doAssert company[i].role.lipClearance<=0.00205
  let base=adultBasis.sculptFace(FaceShape(lip: -0.45,lowerLip:0.34))
  doAssert base.lipClearance>0.00205
  let seated=base.fittedContact
  echo "Roll spacing in mm ",base.lipClearance*1000," to ",seated.lipClearance*1000
  doAssert seated.lipClearance>=0 and seated.lipClearance<=0.00205
  doAssert seated.fittedContact==seated
  doAssert seated.anatomy.mouth==base.anatomy.mouth
  doAssert seated.anatomy.side[0].upper==base.anatomy.side[0].upper
  # Compare the image ID pass with the moving and fixed camera setups.
  proc countTeeth(still:bool,frame:int):int =
    proc sample(t:Tick):Exposure=fittingShot(4,t,still)
    let img=expose(sample,frame,take(400,1,4,height=300))
    for label in img.image.labels:
      if label!=0 and "/mouth/" in img.names[int(label)-1].string:inc result
  let resting=countTeeth(true,0)
  let speaking=countTeeth(false,29)
  doAssert resting<10 and speaking>40
  echo "PASS thin-lip rest and opening, dental pixels ",resting," / ",speaking

block portrait:
  let actor=castPortrait(adultBasis,FaceShape(lip:0.6),levels=2,hairs=200,filmSkin=true)
  doAssert actor.anatomy.mouth[1] in -0.07'f32.. -0.04'f32
  doAssert actor.anatomy.side[0].seam[5][0] < -0.018
  doAssert actor.anatomy.side[1].seam[5][0] > 0.018
  var art:Sculpture
  art.addCastHead(root(),actor,expression(),worldPoint(0,0,1))
  var found=false
  for part in art.pieces:
    if part.id.string.endsWith("/skin"):
      doAssert part.anatomy!=nil and part.anatomy.mouth[1] < -0.14
      found=true
  doAssert found
  echo "PASS procedural lip and lid loops use their own local and film coordinates"
