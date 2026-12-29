import std/math
import sculpt/flight

var topology:seq[int]
for i in 0..16:
  let s = Stroke(phase:Turn*i.float32/16,effort:0.91,trim:0.11)
  let left = s.wingtip(-1)
  let right = s.wingtip(1)
  doAssert abs(left[0]+right[0]) < 1e-5
  doAssert left[1]==right[1] and left[2]==right[2]
  var art:Sculpture
  art.addRaptor(root(),s)
  var sizes:seq[int]
  var matches = 0
  for piece in art.pieces:
    piece.mesh.validate()
    sizes.add piece.mesh.triangles.len
    # Both edges of the terminal feather row straddle the measured tip.
    if string(piece.id) in ["/left/primary8","/right/primary8"]:
      let v = piece.mesh.vertices
      let p = (v[14].rawVec3+v[^1].rawVec3)*0.5'f32
      let expected = if string(piece.id)=="/left/primary8": left else: right
      doAssert length(p-expected)<0.002
      inc matches
  doAssert matches==2
  if i==0: topology=sizes
  else: doAssert topology==sizes
echo "PASS mirrored strokes, stable topology and measured wingtip landmarks"

# At zero incidence, forward follows velocity and lift is perpendicular
# to the wing axis, even in a climbing turn.
let origin=vec3(-1,2,4)
for v in [vec3(0,0,-8),vec3(7,2,-4),vec3(-6,-1,4)]:
  for a in [vec3(0,0,0),vec3(3,1,2),vec3(-4,-1,0)]:
    let pose=bankedFlight(origin,v,a,0)
    let fwd=apply(pose,localOffset(0,0,-1)).rawVec3
    let right=apply(pose,localOffset(1,0,0)).rawVec3
    let up=apply(pose,localOffset(0,1,0)).rawVec3
    doAssert length(apply(pose,localPoint(0,0,0)).rawVec3-origin)<1e-6
    doAssert length(fwd-unit(v))<1e-5
    doAssert abs(dot(right,a+vec3(0,9.81,0)))<1e-5
    doAssert dot(up,a+vec3(0,9.81,0))>0
for v in [vec3(0,0,0),vec3(0,1,0),vec3(0,NaN,1)]:
  var rejected=false
  try:discard bankedFlight(origin,v,vec3(0,0,0))
  except ValueError:rejected=true
  doAssert rejected
echo "PASS bank, heading and lift in rising and descending turns"
