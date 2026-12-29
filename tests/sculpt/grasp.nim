## Fit on the subdivided cast, in socket coordinates (metres).
import sculpt/grasp

template rejects(body:untyped) =
  block:
    var caught=false
    try:discard body
    except ValueError:caught=true
    doAssert caught

const tips=["thumbDist","indexDist","middleDist","ringDist","pinkyDist"]
for mm in 34..38:
  let r=mm.float32/1000
  let socket=ballSocket(metres(r))
  var nearest=1'f32
  for i in 0..10:
    let h=ballGrip(i.float32/10,metres(r),if i==10:2 else:1)
    doAssert h.integratedNails
    for b in h.skeleton.bones:
      let start=b.startPos+socket.translationPart
      let dir=b.endPos-b.startPos
      let t=clamp(-dot(start,dir)/dot(dir,dir),0'f32,1'f32)
      nearest=min(nearest,length(start+dir*t)-r)
    var pads:array[5,int]
    var contacts=0
    for j,v in h.flesh.vertices:
      let q=apply(socket,v)
      let distance=length(q.rawVec3)
      doAssert distance>=r-1e-7'f32
      if distance>r+0.00001:continue
      inc contacts
      doAssert h.flesh.varying[j][2]<0.5, "nail in contact"
      for k,name in tips:
        let tip=h.skeleton.tipPose(name).translationPart
        if length(v.rawVec3-tip)<0.019:inc pads[k]
    if i==0:doAssert pads==default(array[5,int])
    if i==10:
      echo mm," mm, ",contacts," contacts, samples near each distal bone ",pads
      for n in pads:doAssert n>0
  doAssert nearest>0, "bone centreline entered the sphere"
  echo "  minimum centreline clearance ",nearest*1000," mm"

block approach:
  # The actual object is still out of reach. Moving the socket through
  # empty space must not flatten the open palm against an absent sphere.
  let open=ballGrip(0,levels=1,offset=vec3(0,0,0.14))
  let touching=ballGrip(0,levels=1)
  doAssert open.flesh.vertices!=touching.flesh.vertices
  let again=ballGrip(0,levels=1,offset=vec3(0,0,0.14))
  doAssert open.flesh.vertices==again.flesh.vertices
  doAssert open.flesh.normals==again.flesh.normals
  doAssert open.flesh.varying==touching.flesh.varying

rejects ballGrip(-0.1)
rejects ballGrip(1.1)
rejects ballGrip(NaN)
rejects ballSocket(metres(0.033))
rejects ballSocket(metres(0.039))
rejects ballSocket(metres(NaN))
rejects ballGrip(0.5,levels=4)
rejects ballGrip(0.5,offset=vec3(NaN,0,0))
rejects ballGrip(1,offset=vec3(0,0,-0.02))
echo "PASS five-finger contact, free approach, replay and fit limits"

block finish:
  let skin=wornSkin()
  var response=SurfaceResponse(dye:skin.base)
  let restPoint=ShadingPoint(u: -0.033,v:0.137,normal:Normal[World](vec3(0,0,1)),
    varying:vec3(0.3,0.026,1))
  skin.shader(restPoint,response)
  doAssert response.roughness<0.35 and response.coat>0.2
  doAssert abs(length(response.normal.rawVec3)-1)<1e-5
  let nail=response.dye
  var flesh=restPoint
  flesh.varying[2]=0
  response=SurfaceResponse(dye:skin.base)
  skin.shader(flesh,response)
  doAssert response.dye!=nail and response.roughness>0.4
  echo "PASS nail and skin optics"
