## The Unasked, Scene 4. Millimetre contact checks in the actual shot spaces.
import std/[math,strutils]
import ../../examples/outskirts/catalogue
import ../../examples/outskirts/records as film

block handle:
  var contact = 0
  for v in grip.flesh.vertices:
    let q = apply(gripSocket(),v)
    let d = sqrt(q.y*q.y+q.z*q.z)
    doAssert d>=0.015999
    if abs(q.x)<0.042 and d<0.01601:inc contact
  doAssert contact>100
  doAssert grip.flesh.varying.len==grip.flesh.vertices.len
  var rejected = false
  try: discard powerGrip(0.025)
  except ValueError:rejected = true
  doAssert rejected
  echo "PASS cylindrical grip, ",contact," vertices within 10 microns of the handle"

func radialDistance(a,b:Vec3):float32 =
  # Closest point on the entire phalanx centreline to the +X shaft.
  let d = b-a
  let den = d[1]*d[1]+d[2]*d[2]
  let u = clamp(-(a[1]*d[1]+a[2]*d[2])/max(den,1e-12'f32),0'f32,1'f32)
  sqrt((a[1]+u*d[1])^2+(a[2]+u*d[2])^2)

block anatomy:
  var clearance = 1'f32
  for r in [0.014'f32,0.016,0.018]:
    for load in [0'f32,0.5,1]:
      let hand = powerGrip(r,64,load)
      doAssert hand.integratedNails
      var nailVerts, contact:int
      for i,v in hand.flesh.vertices:
        let pt = apply(gripSocket(),v).rawVec3
        let d = radialDistance(pt,pt)
        doAssert d>=r-0.000001
        if d<r+0.00001:inc contact
        if hand.flesh.varying[i][2]>0.8:inc nailVerts
      doAssert nailVerts>20 and contact>40
      for bone in hand.skeleton.bones:
        let a = apply(gripSocket(),Point[Local](bone.startPos)).rawVec3
        let b = apply(gripSocket(),Point[Local](bone.endPos)).rawVec3
        clearance = min(clearance,radialDistance(a,b)-r)
  echo "Minimum joint axis clearance ",clearance*1000," mm"
  doAssert clearance>0
  let tight = powerGrip(squeeze=1)
  doAssert tight.flesh.uv==grip.flesh.uv
  # Subdivision triangulates quads on the shorter diagonal for each pose.
  # Compare the oriented boundary, which must retain the same vertex IDs.
  doAssert tight.flesh.triangles.len==grip.flesh.triangles.len
  func boundary(m:Mesh,i:int):array[4,int32] =
    let a = m.triangles[i]
    let b = m.triangles[i+1]
    doAssert a[0]==b[0] and a[2]==b[1]
    let loop = [a[0],a[1],a[2],b[2]]
    var first = 0
    for j in 1..3:
      if loop[j]<loop[first]:first=j
    for j in 0..3:result[j]=loop[(first+j) mod 4]
  for i in countup(0,grip.flesh.triangles.high,2):
    doAssert boundary(tight.flesh,i)==boundary(grip.flesh,i)
  doAssert tight.flesh.varying==grip.flesh.varying
  let pinky = grip.skeleton.findBone("pinkyDist")
  doAssert length(grip.skeleton.bones[pinky].endPos-tight.skeleton.bones[pinky].endPos)>0.001
  for load in [-0.1'f32,1.1]:
    var rejected = false
    try: discard powerGrip(squeeze=load)
    except ValueError:rejected = true
    doAssert rejected
  echo "PASS grip tightens without topology or nail drift"

block handedness:
  # At rest, the right hand wraps from above and its thumb supports the shaft.
  let a = action(Tick(60*2000))
  let h = grip.skeleton
  let thumb = apply(a.gripPose,Point[Local](h.bones[h.findBone("thumbDist")].endPos))
  let index = apply(a.gripPose,Point[Local](h.bones[h.findBone("indexProx")].endPos))
  doAssert thumb.y<screwY and index.y>screwY
  let wound = expose(film.records,96,take(144,1,2,height=60),true)
  for name in wound.names:
    doAssert not string(name).endsWith("/nail")
  echo "PASS overhand support and integrated nails"

block travel:
  let centre = apply(inverse(gripSocket()).value,localPoint(0,0,0))
  var last = 0.027'f32
  var peak = 0'f32
  for i in 0..<catalogue.count:
    let t = Tick(i*2000)
    let a = action(t)
    let actual = apply(a.gripPose,centre).rawVec3
    let target = apply(a.toolPose,localPoint(0,0,0.144)).rawVec3
    doAssert length(actual-target)<0.000002
    if secs(t)<=release:
      doAssert abs(a.travel-0.027)<0.000001
    if a.withdraw==0:
      let tip = apply(a.toolPose,localPoint(0,0,0)).rawVec3
      doAssert length(tip-vec3(screwX,screwY,a.travel+0.008))<0.000002
    if a.push>0 and a.push<1:
      doAssert a.contact==1 and a.travel<last
    peak = max(peak,a.travel)
    last = a.travel
  doAssert peak>0.091 and peak<0.1 and last==0
  echo "PASS no grip drift, driver seated until withdrawal, peak travel ",peak," m and flush close"

block pressContact:
  # Shortest distance to the renderer's actual handle surface at the pad.
  let a = action(Tick(135*2000))
  let shot = records(Tick(135*2000))
  var handle, palm:seq[Vec3]
  for piece in shot.art.pieces:
    case string(piece.id)
    of "/file17/handle":
      for p in piece.mesh.vertices:handle.add apply(piece.toWorld,p).rawVec3
    of "/steadyHand/flesh":
      for p in piece.mesh.vertices:
        let q = apply(piece.toWorld,p).rawVec3
        if abs(q[1]-0.636)<0.01 and abs(q[0])<0.05:palm.add q
    else:discard
  doAssert handle.len>0 and palm.len>0 and a.contact==1
  var gap = 1'f32
  for p in palm:
    for v in handle:gap = min(gap,length(p-v))
  doAssert gap<0.001
  echo "PASS palm and pull within ",gap*1000," mm at frame 135"

block replay:
  for i in [cut-1,cut,102,135,catalogue.count-1]:
    let a = expose(film.records,i,take(168,2,1,height=70),true)
    let b = expose(film.records,i,take(168,2,6,height=70),true)
    doAssert a.image.rgba==b.image.rgba and a.image.depthM==b.image.depthM
    doAssert a.image.labels==b.image.labels and a.names.len==b.names.len
    var heads,tools:int
    for k,id in a.names:
      doAssert string(id)==string(b.names[k])
      if string(id) in ["/Corin/neckPivot/head/skin","/Vale/torso/neckPivot/head/skin"]:inc heads
      if string(id)=="/screwdriver/tip":inc tools
    doAssert heads==(if i<cut:2 else:0) and tools==1
  echo "PASS both actors before the cut, one tool, deterministic one and six worker renders"
