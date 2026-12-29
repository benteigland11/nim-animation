import ../../src/sculpt/bridge
import ../../src/mesh/geometry
import ../../src/fields/types

# Deliberately test the interchange format independently of the field DSL.
proc op(kind: FieldOp, a = -1'i32, b = -1'i32, k = 0'f32): FieldInstr =
  FieldInstr(op: kind, a: a, b: b, c: -1, k: k,
             source: Span(path: "tests/sculpt/bridge.nim", line: 7, column: 1))

# x*x + y*y + z*z + 0.06*sin(7*x+t) - 1
let program = FieldGraph(id: Id("ripples"), class: fcGeneralImplicit, ops: @[
  op(fInputX), op(fInputY), op(fInputZ), op(fInputT),
  op(fMul, 0, 0), op(fMul, 1, 1), op(fMul, 2, 2),
  op(fAdd, 4, 5), op(fAdd, 7, 6),
  op(fLiteral, k = 7), op(fMul, 9, 0), op(fAdd, 10, 3), op(fSin, 11),
  op(fLiteral, k = 0.06), op(fMul, 13, 12), op(fAdd, 8, 14),
  op(fLiteral, k = 1), op(fSub, 15, 16)])
let a = contour(volume(program), localPoint(-1.5, -1.5, -1.5), localPoint(1.5, 1.5, 1.5), 25, seconds(0.1))
let b = contour(volume(program, true), localPoint(-1.5, -1.5, -1.5), localPoint(1.5, 1.5, 1.5), 25,
    seconds(0.1))
doAssert a.triangles == b.triangles
for i, n in a.normals:
  doAssert dot(n.rawVec3, b.normals[i].rawVec3) > 0.99999
let crease = FieldGraph(id: Id("crease"), class: fcGeneralImplicit,
                         ops: @[op(fInputX), op(fAbs, 0)])
for symbolic in [false, true]:
  let sample = volume(crease, symbolic)
  var rejected = false
  try:
    discard sample(@[default(Vec4)])
  except ValueError as error:
    rejected = error.msg == "Undefined field derivative at grid sample 0"
  doAssert rejected
let box = makeBoxMesh("box")
let form = toSculpt(box)
doAssert form.triangles.len == 12
for geom in [form, torus(1, 0.2), a]:
  let foreign = geom.toIndexed("study", MeshProvenance(generator: "sculpt"))
  doAssert validateMesh(foreign).len == 0
  let imported = foreign.toSculpt()
  doAssert imported.triangles.len == geom.triangles.len
  if geom.wrapU and geom.wrapV:
    doAssert imported.vertices.len > geom.vertices.len
    for face in imported.triangles:
      for k in 0..2:
        for axis in 0..1:
          doAssert abs(imported.uv[face[k]][axis] - imported.uv[face[(k+1) mod 3]][axis]) < 0.5
  for i, tri in geom.triangles:
    for k in 0..2:
      doAssert geom.vertices[tri[k]] == imported.vertices[imported.triangles[i][k]]
echo "PASS G5 forward vs symbolic normals, UV seams, mesh validation and round trips"
