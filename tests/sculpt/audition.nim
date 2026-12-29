## A character declaration must work on a second rig, without shot overrides.
import std/[math,strutils]
import sculpt/[casting,cinema]
import ../../examples/outskirts/[adult,mira,nell]

static:
  doAssert compiles(newFace(faceDesign(),femaleAdult))
  doAssert not compiles(newFace(faceDesign(orbit=OrbitFit(heightMm:4.1)),femaleAdult))
  doAssert not compiles(newFace(faceDesign(orbit=OrbitFit(depthMm: -3.1)),femaleAdult))
  doAssert not compiles(newFace(faceDesign(orbit=OrbitFit(lidBias:0.23)),femaleAdult))
  const reference=faceDesign(haircut=hairPlan(highBun))
  const matched=miraDesign.matchedStyling(reference)
  doAssert matched.haircut==reference.haircut and matched.brow.tint==reference.brow.tint
  doAssert matched.shape==miraDesign.shape and matched.structure==miraDesign.structure
  doAssert matched.brow.archMm==miraDesign.brow.archMm and matched.lidLift==miraDesign.lidLift
  doAssert not compiles(newFace(faceDesign(spacingMm=40),femaleAdult))
  doAssert not compiles(newFace(faceDesign(shape=FaceShape(jaw:1.3)),femaleAdult))
  doAssert not compiles(newFace(faceDesign(maturity= -0.1),originalAdult))
  doAssert not compiles(newFace(faceDesign(iris=vec3(1,2,0)),femaleAdult))
  doAssert not compiles(newFace(faceDesign(structure=FacialStructure(bridge:1.01))))
  doAssert not compiles(newFace(faceDesign(pattern=SkinPattern(freckles: -0.1))))

template rejected(op:untyped) =
  block:
    var caught=false
    try:discard op
    except ValueError:caught=true
    doAssert caught

block signedShapes:
  let original=newFace(faceDesign(shape=FaceShape(jaw: -1)))
  doAssert original.role.identityKey!=newFace(FaceShape(jaw: -1)).role.identityKey
  doAssert pairedAdultBasis.sculptFace(FaceShape(jaw:1)).identityKey==
    adultBasis.sculptFace(FaceShape(jaw:1)).identityKey
  let refFace=femaleBasis.sculptFace(FaceShape())
  let wide=femaleBasis.sculptFace(FaceShape(jaw:1))
  let narrow=femaleBasis.sculptFace(FaceShape(jaw: -1))
  var asymmetric=0'f32
  for i in 0..<refFace.restCount:
    asymmetric=max(asymmetric,length(wide.restPoint(i)+narrow.restPoint(i)-refFace.restPoint(i)*2))
  doAssert asymmetric>0.0001
  let source=static(staticRead("../../examples/outskirts/adult_f.shapes"))
  rejected readBasis(refFace,source.replace("-jaw ","-unknown "))
  rejected readBasis(refFace,source[0..<source.find("-chin ")])
  rejected refFace.withOrbits(NaN,0)
  rejected refFace.withOrbits(0,7)
  rejected refFace.withMaturity(1.1)
  echo "PASS paired sculpts, malformed bank rejection, invalid dimensions"

block proportions:
  let change=FacialStructure(mouthWidth:0.5)
  rejected adultBasis.sculptFace(FaceShape(),change)
  rejected femaleBasis.sculptFace(FaceShape(),FacialStructure(earFlare:NaN))
  rejected castDesign(femaleBasis,faceDesign(pattern=SkinPattern(flush:NaN)),baseSkin)
  const bank=staticRead("../../examples/outskirts/adult_f.shapes")
  let plain=readBasis(femaleBasis.sculptFace(FaceShape()),bank)
  rejected readBasis(plain.sculptFace(FaceShape()),bank & "structure 3\n")
  rejected readBasis(plain.sculptFace(FaceShape()),bank & "structure 4412\nbreadth 0\n")
  doAssert plain.sculptFace(miraDesign.shape).identityKey==femaleBasis.sculptFace(miraDesign.shape).identityKey
  for basis in [pairedAdultBasis,femaleBasis]:
    let neutral=basis.sculptFace(FaceShape())
    var spec:FacialStructure
    for name,weight in fieldPairs(spec):
      for sign in [-1'f32,1'f32]:
        weight=sign
        let actor=basis.sculptFace(FaceShape(),spec)
        weight=0
        var peak=0'f32
        for i in 0..<neutral.restCount:
          peak=max(peak,length(actor.restPoint(i)-neutral.restPoint(i)))
        doAssert peak>0.00005,name
        for i,side in actor.anatomy.side:
          let source=neutral.anatomy.side[i]
          doAssert source.eye==side.eye
          for j in 0..8:
            doAssert length(source.upper[j]-side.upper[j])<1e-6,name
            doAssert length(source.lower[j]-side.lower[j])<1e-6,name
    func span(s:FacialStructure,b:FaceBasis):float32 =
      let sides=b.sculptFace(FaceShape(),s).anatomy.side
      1000*(sides[1].seam[5][0]-sides[0].seam[5][0])
    let compact=span(miraDesign.structure,basis)
    let standard=span(FacialStructure(),basis)
    let long=span(nellDesign.structure,basis)
    echo "Mouth spans in mm ",compact," / ",standard," / ",long
    doAssert compact<standard-1 and long>standard+1
  echo "PASS signed proportions on both banks, unchanged lids and legacy compatibility"

block orbit:
  for basis in [adultBasis,femaleBasis]:
    let base=basis.sculptFace(FaceShape())
    let oldEyes=base.eyes
    let oldKey=base.identityKey
    let blink=expression(blink=1)
    let oldAction=base.controlOffsets(closeR)
    doAssert base.withOrbits(0,0)==base
    for (spacing,tilt) in [(-2.5'f32,-2.2'f32),(4.6'f32,3.4'f32)]:
      let moved=base.withOrbits(spacing,tilt)
      let separation=moved.eyes[1][0]-moved.eyes[0][0]
      doAssert abs(separation-(oldEyes[1][0]-oldEyes[0][0])-spacing*0.001)<1e-7
      doAssert moved.anatomy.mouth==base.anatomy.mouth and moved.identityKey!=oldKey
      let lifted=moved.withLidLift(0.08,-0.05)
      let a=moved.perform(blink)
      let b=lifted.perform(blink)
      for k,p in a.vertices:doAssert length(p.rawVec3-b.vertices[k].rawVec3)<1e-6
      for i,side in moved.anatomy.side:
        doAssert side.eye==moved.eyes[i]
        let old=base.anatomy.side[i]
        let angle=tilt*(if i==0: -1'f32 else:1'f32)*PI.float32/180
        for k in 0..8:
          let offset=old.upper[k]-old.eye
          let expected=vec3(cos(angle)*offset[0]-sin(angle)*offset[1],
            sin(angle)*offset[0]+cos(angle)*offset[1],offset[2])
          doAssert length(side.upper[k]-side.eye-expected)<0.00001
    doAssert base.identityKey==oldKey and base.eyes==oldEyes
    doAssert base.controlOffsets(closeR)==oldAction
  echo "PASS both foundations, measured pivot and lid transforms, closure and immutable source"

block lidContours:
  for basis in [femaleBasis,pairedAdultBasis]:
    let base=basis.sculptFace(FaceShape())
    rejected base.withOrbits(0,0,OrbitFit(depthMm:NaN))
    let oldKey=base.identityKey
    for sign in [-1'f32,1'f32]:
      var fit=OrbitFit(heightMm:3*sign,depthMm:2*sign)
      let control=base.withOrbits(1.8,3,fit)
      fit.lidBias=0.21*sign
      let biased=base.withOrbits(1.8,3,fit)
      for i,side in biased.anatomy.side:
        let delta=side.eye-base.eyes[i]
        doAssert abs(delta[1]-0.003*sign)<1e-6 and abs(delta[2]+0.002*sign)<1e-6
        let refSide=control.anatomy.side[i]
        for j in [2,6]:
          let change=(side.upper[j]-side.lower[j])-(refSide.upper[j]-refSide.lower[j])
          doAssert sign*(j-4).float32*change[1]>0.0001
      let a=control.perform(expression(blink=1))
      let b=biased.withLidLift(-0.07,0.12).perform(expression(blink=1))
      for i,p in a.vertices:doAssert length(p.rawVec3-b.vertices[i].rawVec3)<1e-6
    doAssert base.identityKey==oldKey
  echo "PASS socket height, depth, inner and outer lid response and complete blink"

proc pose(actor:CastFace,blink,jaw:float32):Sculpture =
  result.stillFaces=true
  result.addCastHead(root(),actor,expression(blink=blink,jaw=jaw),worldPoint(0,0,1))

block transfer:
  let copy=newFace(miraDesign,femaleAdult)
  let runtime=castDesign(femaleBasis,miraDesign,baseSkin)
  doAssert copy.role.identityKey==miraSen.role.identityKey
  doAssert runtime.role.identityKey==copy.role.identityKey
  doAssert nellArvo.role.identityKey!=miraSen.role.identityKey
  doAssert miraSen.role.anatomy.maturity==miraDesign.maturity
  for actor in [miraSen,nellArvo]:
    let rest=actor.pose(0,0)
    let active=actor.pose(1,0.31)
    var faces,eyes,grooms:int
    echo "Neutral lip spacing in mm ",1000*actor.role.lipClearance
    doAssert actor.role.lipClearance in 0'f32..0.00205'f32
    for i,part in rest.pieces:
      let other=active.pieces[i]
      doAssert part.id.string==other.id.string
      case part.id.string
      of "/face":
        inc faces
        doAssert part.anatomy==actor.role.anatomy and part.finish.dermis==photographicSkin
        doAssert part.mesh.varying==other.mesh.varying and part.mesh.vertices!=other.mesh.vertices
        let q=part.anatomy.side[0].cheek
        let p=ShadingPoint(anatomy:addr part.anatomy[],varying:q,normal:Normal[World](vec3(0,0,1)),
          worldToLocal:identity[World,Local](),facing:1,u:0.5,v:0.5)
        var response=SurfaceResponse(dye:part.finish.base,sss:part.finish.sss)
        part.finish.shader(p,response)
        part.finish.dermis(p,response)
        doAssert response.melanin>0 and response.shallowShare[0]>0 and isFinite(response.dye)
      of "/eye0","/eye1":
        inc eyes
        var gap=0'f32
        for v in other.mesh.varying:gap=max(gap,min(v[0],v[1]))
        echo "Closed gap in mm ",gap*1000
        doAssert gap<0.0005
      of "/hair","/brows","/lashes","/babyHairs":
        inc grooms
        doAssert part.mesh.curveSegments.len>0 and part.mesh.varying==other.mesh.varying
      else:discard
    doAssert eyes==2 and faces==1 and grooms==4
  echo "PASS both auditions inherit skin, groom, fitted eyelids, lip seal and expression"
