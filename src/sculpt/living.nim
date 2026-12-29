## Gate P4 Living Surfaces Bridge:
## Connects `modeling-strain-displacement-nim` to Sculpt `Mesh` & `Sculpture`:
## - Cauchy per-vertex strain attachment (`attachStrain`) for dynamic knuckle blanching & facial wrinkles
## - View-adaptive sub-pixel geometric micro-displacement (`displaceMeshAdaptive`)
import std/math
import ./api
import ../../cg/modeling_strain_displacement_nim/src/strain_displacement_lib as strainLib
export strainLib

proc travelMap*(control,posed:Mesh,fullScale:Metres):Mesh =
  ## Independent mesh for a false-colour pass. Varying holds displacement
  ## vectors in units of fullScale, measured in the shared local frame.
  let extent=fullScale.toFloat32
  if control==nil or posed==nil or control.vertices.len!=posed.vertices.len or
      control.triangles!=posed.triangles or not (extent>0 and isFinite(extent)):
    raise newException(ValueError,"Travel requires matching topology and positive scale")
  new result
  result[]=posed[]
  result.varying=newSeq[Vec3](posed.vertices.len)
  for i,p in posed.vertices:
    result.varying[i]=(p-control.vertices[i]).rawVec3*(1'f32/extent)

func travelDye*(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  ## Slate at rest, turquoise near a quarter of full scale, amber at peak.
  let d=clamp(length(p.varying),0'f32,1'f32)
  let cool=ease(0,0.27,d)
  let warm=ease(0.26,1,d)
  let colour=vec3(0.012,0.51,0.65)*(1-warm)+vec3(1,0.36,0.038)*warm
  s.dye=s.dye*(1-cool)+colour*cool
  s.emission=colour*(0.42*cool)

proc bindMetrics*(rest,posed:Mesh) =
  ## Update the posed surface only. Never overwrite rest coordinates,
  ## texture coordinates, scalar strain or normals.
  if rest==nil or posed==nil or rest.vertices.len!=posed.vertices.len or
      rest.triangles!=posed.triangles:
    raise newException(ValueError,"Directional strain requires matching surface topology")
  var a,b=newSeq[strainLib.Vec3f](rest.vertices.len)
  for i in 0..<a.len:
    a[i]=rest.vertices[i].rawVec3
    b[i]=posed.vertices[i].rawVec3
  posed.metrics=surfaceMetrics(a,b,rest.triangles)

proc attachStrain*(rest, deformed: Mesh, strainGain = 5.0'f32): tuple[mesh: Mesh, strains: seq[VertexStrain]] =
  ## Compute per-vertex Cauchy deformation strain between `rest` and `deformed` meshes,
  ## returning a new `Mesh` whose `varying` carries `[compression, stretch, meanRatio]`.
  let n = deformed.vertices.len
  var rVerts = newSeq[strainLib.Vec3f](rest.vertices.len)
  var dVerts = newSeq[strainLib.Vec3f](n)
  for i, v in rest.vertices: rVerts[i] = v.rawVec3
  for i, v in deformed.vertices: dVerts[i] = v.rawVec3
  let strains = computeMeshStrain(rVerts, dVerts, deformed.triangles, strainGain = strainGain)

  var m = new(Mesh)
  m.vertices = deformed.vertices
  m.normals = deformed.normals
  m.uv = deformed.uv
  m.triangles = deformed.triangles
  m.wrapU = deformed.wrapU
  m.wrapV = deformed.wrapV
  m.varying.setLen(n)
  for i in 0..<n:
    m.varying[i] = [strains[i].compression, strains[i].stretch, strains[i].meanRatio]
  (m, strains)

proc displaceMeshAdaptive*(mesh: Mesh, eye: Point[World],
                           toWorld: Affine[Local, World] = identity[Local, World](),
                           heightFn: HeightCallback,
                           maxEdgeAt1m = 0.004'f32, maxLevels = 2,
                           maxTriangles = 160_000): Mesh =
  ## View-adaptive sub-pixel micro-displacement tessellation producing genuine displaced
  ## geometric silhouettes (visible in `.depth` and grazing angles, not just normal maps).
  let invRes = inverse(toWorld)
  let eyeLocal = if invRes.issues.len == 0: apply(invRes.value, eye).rawVec3 else: eye.rawVec3
  var verts = newSeq[strainLib.Vec3f](mesh.vertices.len)
  var norms = newSeq[strainLib.Vec3f](mesh.normals.len)
  for i, v in mesh.vertices: verts[i] = v.rawVec3
  for i, n in mesh.normals: norms[i] = n.rawVec3
  let dm = displaceAdaptive(verts, norms, mesh.uv, mesh.triangles, heightFn,
                            eyePos = eyeLocal, maxEdgeAt1m = maxEdgeAt1m,
                            maxLevels = maxLevels, maxTriangles = maxTriangles)
  result = new(Mesh)
  result.vertices.setLen(dm.vertices.len)
  result.normals.setLen(dm.normals.len)
  for i, v in dm.vertices: result.vertices[i] = Point[Local](v)
  for i, n in dm.normals: result.normals[i] = Normal[Local](n)
  result.uv = dm.uvs
  result.triangles = dm.triangles
  result.wrapU = mesh.wrapU
  result.wrapV = mesh.wrapV
