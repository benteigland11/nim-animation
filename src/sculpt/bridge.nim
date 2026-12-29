## Optional adapters to the swarm's G5 ports. Keeps the core assembly API standalone.
import std/tables
import ./implicit
import ../mesh/geometry as geometry
import ../fields/types as fieldTypes
import ../fields/diff as diff
export implicit

proc volume*(program: FieldGraph, symbolic = false): Volume =
  ## Reject samples with undefined gradients instead of losing that flag in Jet.
  var gradient: SymbolicGrad
  if symbolic:
    let g = diff.buildSymbolicGrad(program)
    if g.issues.len > 0: raise newException(ValueError, g.issues[0].message)
    gradient = g.value
  result = proc(inputs: seq[Vec4]): seq[Jet] =
    let batch = if symbolic: diff.evalSymbolicBatch(gradient, inputs)
                else: diff.evalForwardBatch(program, inputs)
    if batch.issues.len > 0: raise newException(ValueError, batch.issues[0].message)
    result.setLen(batch.value.len)
    for i, j in batch.value:
      if j.derivUndefined:
        raise newException(ValueError, "Undefined field derivative at grid sample " & $i)
      result[i] = Jet(value: j.value, d: j.d)

proc toSculpt*(source: TriangleMesh): Mesh =
  ## A single draw gets a single finish. Keep submesh material decisions explicit.
  let issues = geometry.validateMesh(source)
  if issues.len > 0: raise newException(ValueError, issues[0].message)
  result = Mesh(uv: source.uvs)
  for p in source.positions: result.vertices.add Point[Local](p)
  for n in source.normals: result.normals.add Normal[Local](unit(n))
  for i in countup(0, source.indices.high, 3):
    result.triangles.add [source.indices[i].int32, source.indices[i+1].int32, source.indices[i+2].int32]
  result.validate()

proc toIndexed*(m: Mesh, name: string, provenance: MeshProvenance): TriangleMesh =
  ## Split UV wraps only at the triangles that cross a periodic edge. Derive
  ## a tangent frame from UV partials, with an orthogonal fallback at poles.
  m.validate()
  result.id = Id(name)
  result.provenance = provenance
  var ids = initTable[(int32, int), uint32]()
  var du, dv: seq[Vec3]
  for face in m.triangles:
    var corners: array[3, uint32]
    var uv = [m.uv[face[0]], m.uv[face[1]], m.uv[face[2]]]
    var masks: array[3, int]
    for k, wrapped in [m.wrapU, m.wrapV]:
      if not wrapped: continue
      let a = uv[0][k]
      let b = uv[1][k]
      let c = uv[2][k]
      if max(a, max(b, c))-min(a, min(b, c)) > 0.5:
        for j in 0..2:
          if uv[j][k] < 0.5:
            uv[j][k] += 1
            masks[j] = masks[j] or (1 shl k)
    for j, index in face:
      let key = (index, masks[j])
      if key notin ids:
        ids[key] = result.positions.len.uint32
        result.positions.add m.vertices[index].rawVec3
        result.normals.add m.normals[index].rawVec3
        result.uvs.add uv[j]
        du.add default(Vec3)
        dv.add default(Vec3)
      corners[j] = ids[key]
      result.indices.add corners[j]
    let e1 = (m.vertices[face[1]]-m.vertices[face[0]]).rawVec3
    let e2 = (m.vertices[face[2]]-m.vertices[face[0]]).rawVec3
    let u1 = uv[1][0]-uv[0][0]
    let v1 = uv[1][1]-uv[0][1]
    let u2 = uv[2][0]-uv[0][0]
    let v2 = uv[2][1]-uv[0][1]
    let det = u1*v2-u2*v1
    if abs(det) > 1e-12:
      for i in corners:
        du[i] = du[i]+(e1*v2-e2*v1)*(1'f32/det)
        dv[i] = dv[i]+(e2*u1-e1*u2)*(1'f32/det)
  for i, n in result.normals:
    var t = du[i]-n*dot(n, du[i])
    if length(t) < 1e-6:
      t = cross(n, if abs(n[0]) < 0.85: vec3(1, 0, 0) else: vec3(0, 1, 0))
    t = unit(t)
    result.tangents.add [t[0], t[1], t[2], if dot(cross(n, t), dv[i]) < 0: -1'f32 else: 1'f32]
  result.submeshes.add Submesh(id: Id(name & "_surface"), indexOffset: 0,
                                 indexCount: int32(result.indices.len), materialIndex: -1)
  result.bounds = geometry.computeBounds(result.positions)
  let errors = geometry.validateMesh(result)
  if errors.len > 0: raise newException(ValueError, errors[0].message)
