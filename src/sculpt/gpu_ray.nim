## Included only in the experimental resident Vulkan delivery build.
{.compile:"gpu_ray.cpp".}
{.passL:"-lvulkan -lshaderc_shared -lstdc++".}

type RayBatch {.bycopy.}=object
  first,count,strands,dirty,opaque:uint32

proc sculpt_ray_begin(state:ptr pointer,pt:ptr CSculptGpuPt,sizes:ptr uint64,wavefront,compact:cint,
  err:cstring,cap:cint):int32 {.importc,cdecl.}
proc sculpt_ray_images(state:pointer,ptrs:ptr pointer,bytes:uint64,
  err:cstring,cap:cint):int32 {.importc,cdecl.}
proc sculpt_ray_headroom(state:pointer):uint64 {.importc,cdecl.}
proc sculpt_ray_submit(state:pointer,pt:ptr CSculptGpuPt,source,pack:cstring,
  batches:ptr RayBatch,count,gx,gy,rows:uint32,shared,cold,queued:cint,splitSamples:uint32,imageBytes:uint64,
  err:cstring,cap:cint):int32 {.importc,cdecl.}
proc sculpt_ray_profile(state:pointer,ms,buildMs,classifyMs,setupMs,stages:ptr cdouble,
  hits,compiles:ptr uint32,err:cstring,cap:cint):int32 {.importc,cdecl.}
proc sculpt_ray_close(state:pointer,pt:ptr CSculptGpuPt) {.importc,cdecl.}

func gpuOpaqueShadowPiece(m:Finish):bool {.inline.} =
  ## On GPU, `coverage()` only varies opacity for unseen lights, transmission>0,
  ## refractive glass, or dualSurfaces that explicitly write opacity.
  not m.unseen and m.transmission==0'f32 and m.refract==0'f32 and
  (m.program.glsl==nil or not m.program.writesOpacity)

# Consecutive pieces share an acceleration structure, partitioned cleanly by
# (strands, opaque) so hardware RT cores can run masked terminate-on-first-hit
# opaque shadow queries even in scenes with glass or unseen lights. Keep the
# partition independent of which poses moved this frame.
proc rayBatches(scene:Sculpture,poses:openArray[PoseStream]):seq[RayBatch] =
  var first=0
  for i,p in scene.pieces:
    if not activePiece(p):continue
    let n=p.mesh.triangles.len+p.mesh.curveSegments.len
    if n==0:continue
    let strands=uint32(p.mesh.curveSegments.len!=0)
    let opaque=uint32(gpuOpaqueShadowPiece(p.finish))
    if result.len==0 or result[^1].strands!=strands or result[^1].opaque!=opaque or result[^1].count.int+n>65536:
      if first>=1 shl 24:raise newException(ValueError,"Ray instance index exceeds 24 bits")
      result.add RayBatch(first:first.uint32,strands:strands,opaque:opaque)
    result[^1].count+=n.uint32
    if poses[i].updates[1]!=0:result[^1].dirty=1
    first+=n

const packSource="""#version 460
layout(local_size_x=128) in;
layout(push_constant) uniform Dispatch { uint start, count; };
struct GpuTri {
""" & transportFields(GpuTri()) & """
};
layout(std430,binding=2) readonly buffer Stream { GpuTri tris[]; };
layout(std430,binding=1) writeonly buffer Build { float data[]; };
void store3(uint i,vec3 v) {data[i]=v.x;data[i+1]=v.y;data[i+2]=v.z;}
void main() {
  uint j=gl_GlobalInvocationID.x;
  if (j>=count) return;
  uint id=start+j;
  GpuTri t=tris[id];
  vec3 a=t.v0Piece.xyz,b=a+t.e1U0.xyz;
  uint k=12*id;
  if ((floatBitsToUint(t.v0Piece.w)&0x80000000u)!=0u) {
    store3(k,min(a-t.e1U0.w,b-t.e2V0.w));
    store3(k+3,max(a+t.e1U0.w,b+t.e2V0.w));
  } else {
    store3(k,a);store3(k+4,b);store3(k+8,a+t.e2V0.xyz);
  }
}
"""
