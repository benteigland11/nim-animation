## Real cast and real camera, including a cut and a closed lid on each side.
import ../../src/sculpt
import ../../examples/outskirts/quiet as film

template rejected(op:untyped) =
  block:
    var rejectedInput = false
    try:discard op
    except ValueError:rejectedInput = true
    doAssert rejectedInput

block direction:
  doAssert beat(0,1,1,2,1)==1 and beat(0,1,1,2,2)==0
  doAssert blinkAt(0.071,0)==1 and blinkAt(0.177,0)==0
  rejected beat(1,0,2,3,0)
  rejected lineTo(vec3(0,0,0),vec3(0,0,0))
  let child = root().child("body",moveBy(3,0,-2)).child("head",moveBy(0,1,0))
  doAssert child.localize(worldPoint(3,1,0)).rawVec3==vec3(0,0,2)
  rejected root().child("flat",stretch(1,0,1)).localize(worldPoint(0,0,1))
  rejected film.vale.perform(expression(press=1.01))
  rejected film.corin.perform(expression(jaw=NaN))
  rejected pigmentMap("truncated")
  rejected readPerformer("1\n0 0 0","1 1 1")
  rejected readPerformer("","")
  rejected beat(0,1,1,2,NaN)
  for role in [film.vale,film.corin]:
    let book = vec3(0,-0.29,0.48)
    let a = lineTo(role.eyes[0],book)
    let b = lineTo(role.eyes[1],book)
    doAssert a.yaw>0 and b.yaw<0 and a.pitch<0 and b.pitch<0
  echo "PASS convergence and invalid direction, timing, materials and poses"

block binding:
  for role in [film.vale,film.corin]:
    let rest = role.perform(expression())
    let open = role.perform(expression(jaw=0.203))
    var wink = expression()
    wink[closeL] = 1
    let left = role.perform(wink)
    let again = role.perform(expression())
    doAssert rest.uv==open.uv and rest.varying==left.varying
    var jaw,lid,other:float32
    for i,p in rest.vertices:
      let q = p.rawVec3
      doAssert again.vertices[i].rawVec3==q
      if q[1] < -0.14 and q[2]>0.053:
        jaw = max(jaw,q[1]-open.vertices[i].rawVec3[1])
      if abs(q[1]-role.eyes[1][1])<0.013 and q[2]>0.06:
        let drop = q[1]-left.vertices[i].rawVec3[1]
        if q[0]>0:lid = max(lid,drop)
        else:other = max(other,drop)
    doAssert jaw>0.003 and lid>0.006 and other<0.0001
    echo "PASS bind coordinates, exact rest replay, jaw drop ",jaw*1000," mm, isolated lid drop ",lid*1000," mm"

block articulation:
  let bite = Bite(landmark:vec3(0,-0.169,0.089),width:0.036,drop:0.028,recede:0.018)
  var rest,opening:Sculpture
  rest.addDentition(root(),bite,expression())
  opening.addDentition(root(),bite,expression(jaw=0.25))
  doAssert rest.pieces.len==14 and opening.pieces.len==14
  for i,piece in rest.pieces:
    let a = apply(piece.toWorld,localPoint(0,0,0)).rawVec3
    let b = apply(opening.pieces[i].toWorld,localPoint(0,0,0)).rawVec3
    if i>=12:doAssert b[1]<a[1] and b[2]<a[2]
    elif i mod 2==0:doAssert a==b
    else:doAssert length(a-b-vec3(0,0.007,0.0045))<0.000001
  echo "PASS maxilla fixed, lower arch and tongue follow the jaw"

block cornealOptics:
  let axis = vec3(0,0,1)
  let apex = vec3(0,0,0.01431)
  let straight = irisSample(apex,axis,axis)
  let left = irisSample(apex,axis,vec3(-0.6,0,0.8))
  let right = irisSample(apex,axis,vec3(0.6,0,0.8))
  doAssert abs(straight[2]-0.01115)<0.000001 and straight[0]==0
  doAssert abs(left[0]+right[0])<0.000001 and left[0]>0
  doAssert abs(right[2]-straight[2])<0.000001
  let internal = unit(apex-left)
  doAssert abs(abs(internal[0])*1.376-0.6)<0.00001
  echo "PASS refracted iris parallax, symmetry and Snell's law"

block eyeMaterials:
  let shot = film.quiet(Tick(26*2000))
  var eyes,lids,lenses:int
  for part in shot.art.pieces:
    case string(part.id)
    of "/Vale/eye0","/Vale/eye1":
      inc eyes
      var apex = 0'f32
      for v in part.mesh.vertices:apex = max(apex,v.z)
      doAssert abs(apex-0.01431)<0.00001
      for ray in [vec3(0,0,1),vec3(0.6,0,0.8)]:
        for x in [0'f32,0.003,0.0057,0.01]:
          let point = ShadingPoint(local:localPoint(x,0,0.01431),
            normal:Normal[World](vec3(0,0,1)),view:Direction[World](ray),
            worldToLocal:identity[World,Local]())
          var s = SurfaceResponse(dye:part.finish.base)
          part.finish.shader(point,s)
          doAssert isFinite(s.dye) and s.emission==vec3(0,0,0)
          doAssert s.coat>0 and s.coatRoughness>0
    of "/Vale/tear0","/Vale/tear1":
      inc lids
      doAssert part.mesh.triangles.len>0 and part.finish.coat>0
    of "/Vale/lens0","/Vale/lens1":
      inc lenses
      var a,b:SurfaceResponse
      part.finish.shader(ShadingPoint(facing:1),a)
      part.finish.shader(ShadingPoint(facing:0.15),b)
      doAssert a.opacity>0 and a.opacity<0.02 and b.opacity>a.opacity
    else:discard
  doAssert eyes==2 and lids==2 and lenses==2
  echo "PASS non-emitting corneas, two lower waterlines and grazing lens reflections"

block mobileFolds:
  # At the same rest coordinate, brow lift should deepen a forehead crease.
  let m = default(PigmentMap)
  let q = vec3(0,-0.063,0.073)
  var p = ShadingPoint(local:Point[Local](q),varying:q,normal:Normal[World](vec3(0,0,1)),
    worldToLocal:identity[World,Local]())
  var rest,lift:SurfaceResponse
  m.complexion(p,rest)
  p.local = Point[Local](q+vec3(0,0.002,0))
  m.complexion(p,lift)
  doAssert lift.dye[0]<rest.dye[0]
  echo "PASS brow lift changes fold shading without sliding the texture"

block timing:
  doAssert film.endFrame-film.reverse==3*24
  var starts:int
  var answering = false
  for i in 0..<film.endFrame:
    let a = film.reading(Tick(i*2000))
    doAssert a.her==(i>=film.reverse)
    let open = a.emotion[partLips]>0
    doAssert open==(i in 12..41)
    if open and not answering:inc starts
    if a.her:doAssert not open and a.emotion[corners]==0
    answering = open
  doAssert starts==1
  doAssert film.reading(Tick(36*2000)).emotion[closeR]>0.85
  doAssert film.reading(Tick(113*2000)).emotion[closeL]>0.85
  echo "PASS one interrupted answer, two blinks and three seconds of waiting"

block replay:
  for i in [131,36,60,59,113,26,0]:
    let a = expose(film.quiet,i,take(192,2,1,height=80),true)
    let b = expose(film.quiet,i,take(192,2,6,height=80),true)
    doAssert a.image.rgba==b.image.rgba and a.image.depthM==b.image.depthM
    doAssert a.image.labels==b.image.labels and a.names.len==b.names.len
    var heads,glasses:int
    for k,id in a.names:
      doAssert string(id)==string(b.names[k])
      if string(id) in ["/Corin/face","/Vale/face"]:inc heads
      if string(id)=="/Vale/bridge":inc glasses
    doAssert heads==1 and glasses==ord(i<film.reverse)
  echo "PASS one and six worker colour, depth and IDs in nonchronological order"
