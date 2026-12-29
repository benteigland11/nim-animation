## Internal contract between the actor binder and resident geometry stream.
## A packed root is four vec4 rows, read by attachedSegment in gpu_refit.
import ./forms

proc shapeStrand*(point,normal,flow:Vec3,lean,size,curl,calibre:float32,
                  base,mid,tip:var Vec3) {.inline.} =
  ## One local-space rule for CPU curves and the resident refit shader.
  let n=unit(normal)
  let along=flow-n*dot(n,flow)
  tip=point+unit(n*lean+along)*size
  let curve=n*0.083+cross(n,along)*curl
  base=point-n*calibre
  mid=(point+tip)*0.5+curve*size

type StrandPose* = ref object
  neutral*:Mesh
  triangles*:seq[array[3,int32]]
  rows*:seq[Vec4]

var captureStrands* {.threadvar.}:bool

template withStrandCapture*(body:untyped) =
  ## Only the resident pipeline consumes attachments. Keep regular compositions,
  ## CPU renders and custom tracers on fully materialized curves.
  block:
    let previous=captureStrands
    captureStrands=true
    try:body
    finally:captureStrands=previous
