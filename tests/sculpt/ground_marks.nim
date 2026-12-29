## Use ground queries for prop and foot placement. Check the actual mesh
## at grid vertices and the analytic slope between them on a planar ramp.
import sculpt/terrain
var spec=defaultBiomeSpec()
spec.cols=23
spec.rows=17
spec.originX= -1.5
spec.originZ= -2
spec.widthX=3.25
spec.depthZ=2
spec.erosion.droplets=0
spec.erosion.thermalIters=0
func ramp(x,z:float32):float32 = 0.27+0.13*x-0.18*z
let path=buildGroundPatch(spec,ramp)
let up=unit(vec3(-0.13,1,0.18))
for pt in path.mesh.vertices:
  let q=path.sampleGround(pt.x,pt.z)
  doAssert abs(q.height-pt.y)<1e-6
  doAssert length(up-q.normal)<1e-5
for i in 0..37:
  let x= -0.03+0.021*i.float32
  let z= -0.47-0.031*i.float32
  let q=path.sampleGround(x,z)
  doAssert abs(q.height-ramp(x,z))<1e-6
  doAssert length(up-q.normal)<1e-5
echo "PASS ground height and normal at ",path.mesh.vertices.len," vertices and 38 interior marks"
