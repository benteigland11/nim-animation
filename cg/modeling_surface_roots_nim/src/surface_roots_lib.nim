## Reusable barycentric anchors. Cartesian, right handed. Origin: mesh datum.
## +X right, +Y up, +Z toward the viewer. Use any consistent length unit.
import std/math

type SurfaceRoot* = object
  triangle*:int              ## Triangle index in the original topology.
  weight*:array[3,float32]   ## Dimensionless weights, ordered like the corners.

func draw(seed:uint32,index:int,lane:uint32):float64 =
  var x=seed xor (index.uint32*0x9e3779b9'u32) xor (lane*0x85ebca6b'u32)
  x=(x xor (x shr 16))*0x7feb352d'u32
  x=(x xor (x shr 15))*0x846ca68b'u32
  ((x xor (x shr 16)).float64+0.5)/4294967296.0

func surfaceRoots*(areas:openArray[float32],count:int,seed=0'u32):seq[SurfaceRoot] =
  ## Nonnegative triangle areas in squared mesh units, optionally weighted by a
  ## density mask. One stratified draw per interval. Zero-area faces are skipped.
  ## Save these anchors once at rest and reuse them through deformation.
  if count<0 or count>high(int32).int:raise newException(ValueError,"Invalid root count")
  var total=0.0
  for area in areas:
    if not (area>=0 and area<Inf):raise newException(ValueError,"Invalid triangle area")
    total+=area.float64
  if count==0:return
  if total<=0:raise newException(ValueError,"Expected a positive surface area")
  var tri=0
  var edge=areas[0].float64
  result=newSeq[SurfaceRoot](count)
  for i in 0..<count:
    let target=(i.float64+draw(seed,i,1))/count.float64*total
    while edge<=target and edge<total:
      inc tri
      edge+=areas[tri].float64
    let u=sqrt(draw(seed,i,2))
    let v=draw(seed,i,3)
    result[i]=SurfaceRoot(triangle:tri,weight:[(1-u).float32,(u*(1-v)).float32,(u*v).float32])
