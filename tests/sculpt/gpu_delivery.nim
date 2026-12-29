## Test the same upload used by the GL renderer without requiring a display.
import std/[strutils, os]
import ../../src/sculpt/[gpu_trace, gpu_interior, interior, finalrender]

static:
  let full=gpuDeliveryPreset().settings
  let preview=gpuDeliveryPreset(preview=true).settings
  let standard=finalRender().settings
  doAssert (full.width,full.height,full.samples)==(standard.width,standard.height,standard.samples)
  doAssert (preview.width,preview.height,preview.samples)==(960,400,4)
  doAssert full.width*preview.height==preview.width*full.height
  doAssert full.fps==preview.fps and full.slices==preview.slices
  doAssert full.shutter.toFloat32==preview.shutter.toFloat32
  when defined(linux) and defined(sculptDevelopment) and defined(animWithGl):
    doAssert gpuRayQueries == not defined(sculptGlOnly)
  elif not defined(sculptRayQuery):
    doAssert not gpuRayQueries
  doAssert detailBudget(4)==[1,2,4]
  doAssert detailBudget(5)==[2,3,5]
  doAssert detailBudget(1024)==[256,512,1024]
  let noisy=GpuPtTiming(colourSamples:1000,lightProtectedPixels:5,lightDonorPixels:1)
  doAssert noisy.lightReserve(detailBudget(4))==8
  doAssert noisy.lightReserve(detailBudget(5))==8
  doAssert noisy.lightReserve(detailBudget(8))==10
  doAssert GpuPtTiming(colourSamples:1000,lightDonorPixels:3).lightReserve(detailBudget(8))==0
  doAssert feedbackPressure(1,0,100,1000)==1
  doAssert feedbackPressure(2,50,50,1000)==2
  doAssert feedbackPressure(2,60,50,1000)>2
  doAssert feedbackPressure(2,0,0,1000)<2
  doAssert feedbackPressure(12,800,0,1000)==12
for bad in [0,3,1025]:
  var rejected=false
  try:discard detailBudget(bad)
  except ValueError:rejected=true
  doAssert rejected
doAssert "#define ADAPTIVE_DETAIL" in buildPathTracerGlsl(adaptive=true)
doAssert "#define ADAPTIVE_DETAIL" notin buildPathTracerGlsl()
when defined(sculptWavefront):
  for mode in ["gpuResident","gpuPipeline"]:
    const version=when defined(sculptCompactRays):"/wavefront-v2/card" else:"/wavefront-v1/card"
    doAssert gpuTransportId(mode,"card")==mode & version
elif gpuRayQueries:
  when defined(sculptGpuDeform):
    doAssert gpuTransportId("gpuPipeline","card")=="gpuPipeline/ray-query-v3/card"
  else:
    doAssert gpuTransportId("gpuPipeline","card")=="gpuPipeline/ray-query-v2/card"
  doAssert gpuTransportId("gpuResident","card")=="gpuResident/ray-query-v2/card"
else:
  doAssert gpuTransportId("gpuResident","card")=="gpuResident/transport-v5/card"

block hierarchy:
  # Two distant sets of long parallel rows. A longest-axis midpoint
  # below the root would cut each row in half instead of separating them.
  var chart=composeShot(Tick(0),worldPoint(0,0,2),worldPoint(0,0,0))
  let fibre=Mesh(curveVertices: @[[0'f32,0,0,0.02],[0'f32,0,1,0.02]],
                 curveSegments: @[0'i32],uv: @[[0'f32,0],[0'f32,1]])
  for group in 0..1:
    for row in 0..1:
      for column in 0..5:
        let index=group*12+row*6+column
        chart.art.put(root(),"wire" & $index,fibre,enamel(vec3(1,1,1)),
          moveBy(float32(group*100+column*2),float32(row*4),0))
  let tree=buildSahBvh(chart.art)
  let again=buildSahBvh(chart.art)
  doAssert tree.nodes==again.nodes and tree.tris.len==24
  for child in 1..2:
    let left=tree.nodes[child].leftOrFirst
    doAssert left>child.int32
    doAssert tree.nodes[left].bMax[1]<tree.nodes[left+1].bMin[1]
  var visited:array[24,bool]
  var next=0
  proc checkNode(slot,depth:int) =
    let node=tree.nodes[slot]
    doAssert depth<=63
    if node.count==0:
      doAssert node.leftOrFirst>slot.int32
      for child in node.leftOrFirst..node.leftOrFirst+1:
        for axis in 0..2:
          doAssert node.bMin[axis]<=tree.nodes[child].bMin[axis]
          doAssert node.bMax[axis]>=tree.nodes[child].bMax[axis]
        checkNode(child,depth+1)
    else:
      doAssert node.leftOrFirst == -next-1
      for i in next..<next+node.count:
        let owner=cast[uint32](tree.tris[i].v0Piece[3]) and 0x7fffffff'u32
        doAssert not visited[owner]
        visited[owner]=true
        doAssert tree.tris[i].v0Piece[3]==again.tris[i].v0Piece[3]
      next+=node.count
  checkNode(0,0)
  doAssert next==24
  var overlap=composeShot(Tick(0),worldPoint(0,0,2),worldPoint(0,0,0))
  for i in 0..7:
    overlap.art.put(root(),"overlap" & $i,fibre,enamel(vec3(1,1,1)))
  let coincident=buildSahBvh(overlap.art)
  doAssert coincident.nodes.len==1 and coincident.nodes[0].count==8
  echo "PASS deep SAH splits, adjacent siblings, replay and coincident fibres"

proc strand(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe,raises:[].} =
  s.dye = vec3(p.varying[0],0,1-p.varying[0])
  s.roughness = 0.25+0.5*p.v

var scene = composeShot(Tick(0),worldPoint(0,0,2),worldPoint(0,0,0))
let hair = Mesh(curveVertices: @[[0'f32,0,0,0.02],[0'f32,1,0,0.01]],
  curveSegments: @[0'i32], uv: @[[0'f32,0],[0'f32,1]], varying: @[vec3(0,0,0),vec3(1,0,0)])
scene.art.put(root(),"strand",hair,enamel(vec3(1,1,1)).coated(shader=strand),
              moveBy(1,2,3)*stretch(2,2,2))
let bvh = buildSahBvh(scene.art,480)
doAssert bvh.nodes.len == 1 and bvh.tris.len == 1
let tr = bvh.tris[0]
doAssert cast[uint32](tr.v0Piece[3]) == 0x80000000'u32
doAssert abs(bvh.nodes[0].bMin[0]-0.96) < 1e-5
doAssert abs(bvh.nodes[0].bMax[1]-4.02) < 1e-5
doAssert abs(tr.e1U0[3]-0.04) < 1e-5 and abs(tr.e2V0[3]-0.02) < 1e-5
doAssert tr.n0U1[3] == float32(0xff0000) and tr.n1V1[3] == 255
doAssert tr.n0U1[0] < tr.n1V1[0]
doAssert bvh.mats[0].refractIorAbbe[3] == -1
doAssert buildSahBvh(scene.art).mats[0].refractIorAbbe[3] == 0
let wall = blockMesh()
scene.art.put(root(),"tile",wall,zelligeTileWall(),moveBy(0,0,-1))
let tiles = buildSahBvh(scene.art,480,interiorBindings())
doAssert cast[uint32](tiles.mats[1].refractIorAbbe[3]) == 1
doAssert "glaze" in buildPathTracerGlsl(interiorGlsl)
doAssert tiles.tris.len == wall.triangles.len+1
doAssert buildSahBvh(scene.art,480).mats[1].refractIorAbbe[3] == -1
let shot:Composition = proc(t:Tick):Exposure =
  raise newException(ValueError,"A missing GPU must fail before composition")
when not defined(animWithGl):
  try:
    discard edit(shot).renderGpuFinal(getTempDir(),0,1,"7900 XTX")
    doAssert false
  except IOError as err:
    doAssert "CAP001" in err.msg
echo "PASS strand bounds, dye, callback baking, tile binding and device gate"
