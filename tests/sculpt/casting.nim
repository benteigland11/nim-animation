import sculpt/[cinema,casting]
import ../../examples/outskirts/[rell,tovin]

template rejected(op:untyped) =
  block:
    var caught = false
    try:discard op
    except ValueError:caught = true
    doAssert caught

block identity:
  let neutral = adultBasis.sculptFace(FaceShape())
  rejected readBasis(neutral,"1 0 0")
  rejected readBasis(neutral,$neutral.restCount & " 0 1\nwrong 0")
  rejected adultBasis.sculptFace(FaceShape(underEye:NaN))
  rejected adultBasis.sculptFace(FaceShape(jaw:1.1))
  let jaw = adultBasis.sculptFace(FaceShape(jaw:1))
  let opposite = adultBasis.sculptFace(FaceShape(jaw: -1))
  let repeat = adultBasis.sculptFace(FaceShape())
  var largest:float32
  for i in 0..<neutral.restCount:
    let p = neutral.restPoint(i)
    doAssert p==repeat.restPoint(i)
    let delta = jaw.restPoint(i)-p
    largest = max(largest,length(delta))
    doAssert length(p-opposite.restPoint(i)-delta)<0.000001
  doAssert largest>0.001
  echo "PASS signed offsets, neutral replay and input validation. Peak jaw travel in mm ",1000*largest

block expression:
  let role = tovinRell.role
  let still = role.perform(expression())
  let action = role.perform(expression(blink=1,jaw=0.32))
  doAssert action.varying==still.varying and action.uv==still.uv
  var left,right,drop:float32
  for i,p in still.vertices:
    let q = p.rawVec3
    let dy = q[1]-action.vertices[i].rawVec3[1]
    if abs(q[1]-role.eyes[0][1])<0.013 and q[2]>0.06:
      if q[0]>0:left = max(left,dy)
      else:right = max(right,dy)
    if q[1] < -0.14 and q[2]>0.053:drop = max(drop,dy)
  doAssert left>0.006 and right>0.006 and drop>0.003
  echo "PASS both eyelids and jaw move while bind coordinates stay fixed"

block boundLayout:
  let role=tovinRell.role
  for level in 1..2:
    let (neutral,layout)=role.bindFaceLayout(level)
    for e in [expression(blink=1,jaw=0.32),expression(smile=0.55),expression()]:
      let rebuilt=role.perform(e,level)
      let bound=role.perform(e,level,layout=layout)
      doAssert bound.vertices==rebuilt.vertices and bound.normals==rebuilt.normals
      doAssert bound.varying==rebuilt.varying and bound.uv==rebuilt.uv
      doAssert bound.triangles==neutral.triangles
    rejected role.perform(expression(),3-level,layout=layout)
    rejected role.perform(expression(),level,layout=FaceLayout())
    rejected adultBasis.sculptFace(FaceShape()).perform(expression(),level,layout=layout)
  echo "PASS persistent face layout keeps neutral indices and exact posed positions and normals"

block takeReplay:
  for i in [47,11,0,51]:
    let a = expose(screenTest,i,take(112,1,1,height=72),true)
    let b = expose(screenTest,i,take(112,1,4,height=72),true)
    doAssert a.image.rgba==b.image.rgba and a.image.depthM==b.image.depthM
    doAssert a.image.labels==b.image.labels
  echo "PASS one and four worker replay through blink, turn and recast"

block restingAperture:
  let base = adultBasis.sculptFace(rellShape)
  let original = base.perform(expression())
  let closed = base.perform(expression(blink=1))
  rejected base.withLidLift(NaN,0)
  rejected base.withLidLift(0,0.3)
  let raised = base.withLidLift(0.15,0.09)
  let opened = raised.perform(expression())
  let shut = raised.perform(expression(blink=1))
  var travel:array[2,float32]
  for i,p in opened.vertices:
    let side = ord(p.x>0)
    travel[side] = max(travel[side],p.y-original.vertices[i].y)
    doAssert length(shut.vertices[i].rawVec3-closed.vertices[i].rawVec3)<0.000001
  doAssert travel[1]>travel[0] and travel[0]>0.0005
  doAssert base.perform(expression()).varying==original.varying
  echo "PASS asymmetric upper lid travel in mm ", travel[0]*1000,", ",travel[1]*1000," with unchanged full closure"

block follicleBinding:
  let role = tovinRell.role
  let rest = role.perform(expression())
  let talking = role.perform(expression(jaw=0.35,smile=0.17))
  let color = vec3(0.024,0.014,0.012)
  let seam = vec3(0,-0.17,0.10)
  rejected bindStubble(rest,seam,color,NaN)
  let beard = bindStubble(rest,seam,color,1)
  rejected beard.stubbleMesh(role.perform(expression(),0))
  let a = beard.stubbleMesh(rest)
  let b = beard.stubbleMesh(talking)
  doAssert a.varying==b.varying and a.curveSegments==b.curveSegments
  doAssert a.curveVertices.len>3000
  var shift:float32
  for i in countup(0,a.curveVertices.high,3):
    let p = a.curveVertices[i]
    let q = b.curveVertices[i]
    doAssert p[3]>0 and p[3]==q[3]
    shift = max(shift,p[1]-q[1])
  doAssert shift>0.002
  doAssert a.curveVertices==beard.stubbleMesh(rest).curveVertices
  echo "PASS ",a.curveVertices.len div 3," stable hair roots under jaw and smile deformation"

block eyeOcclusion:
  let open = screenTest(Tick(47*2000))
  let shut = screenTest(Tick(11*2000))
  var eyes = 0
  var firstEye:Mesh
  var hairCount = 0
  for i,part in open.art.pieces:
    if string(part.id)=="/cast/stubble":
      hairCount = part.mesh.curveVertices.len div 3
      doAssert part.mesh.varying==shut.art.pieces[i].mesh.varying
    if string(part.id) notin ["/cast/eye0","/cast/eye1"]:continue
    if eyes==0:firstEye = part.mesh
    else:doAssert firstEye!=part.mesh and firstEye.varying!=part.mesh.varying
    inc eyes
    let other = shut.art.pieces[i]
    doAssert other.id.string==part.id.string
    doAssert other.mesh!=part.mesh
    doAssert part.mesh.varying.len==part.mesh.vertices.len
    var wide,narrow:float32
    for k,dist in part.mesh.varying:
      doAssert isFinite(dist) and dist[2]==1
      wide = max(wide,min(dist[0],dist[1]))
      let d = other.mesh.varying[k]
      narrow = max(narrow,min(d[0],d[1]))
    doAssert wide>0.002 and narrow<0.0005
    var p = ShadingPoint(local:localPoint(0.007,0,0.0115),
      normal:Normal[World](vec3(0,0,1)),view:Direction[World](vec3(0,0,1)),
      worldToLocal:identity[World,Local](),varying:vec3(0,0.004,1))
    var edge = SurfaceResponse(dye:part.finish.base)
    var center = edge
    part.finish.shader(p,edge)
    p.varying = vec3(0.005,0.004,1)
    part.finish.shader(p,center)
    doAssert edge.dye[0]<center.dye[0] and edge.coat==center.coat
    doAssert center.emission==vec3(0,0,0) and edge.emission==center.emission
  doAssert eyes==2 and hairCount>1000
  echo "PASS Tovin groom with ",hairCount," bound hairs"
  echo "PASS moving lid occlusion and non-emitting tear film on both eyes"
