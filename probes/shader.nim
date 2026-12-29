# A deliberately tiny expression subset. No Shady dependency.
import std/[macros]
when not defined(readback): import std/os

func emit(n: NimNode): string {.compileTime.} =
  case n.kind
  of nnkPar:
    result = emit(n[0])
  of nnkIdent:
    if n.strVal notin ["x", "y", "z", "t"]:
      error("unknown field variable", n)
    result = n.strVal
  of nnkInfix:
    if n[0].strVal notin ["+", "-", "*"]:
      error("unsupported field operation", n)
    result = "(" & emit(n[1]) & n[0].strVal & emit(n[2]) & ")"
  of nnkFloatLit, nnkFloat32Lit:
    result = $n.floatVal
  else:
    error("outside field subset", n)

macro field(x, y, z, t, expr: untyped): untyped =
  let shader = newLit(emit(expr))
  result = quote do:
    func cpu(`x`, `y`, `z`, `t`: float32): float32 {.inject.} = `expr`
    const glsl {.inject.} = `shader`

when defined(badKernel):
  field(x, y, z, t, x / y)
else:
  field(x, y, z, t, (x - 2'f32*t)*(x - 2'f32*t) + y*y + z*z -
    (1'f32 + 0.5'f32*t)*(1'f32 + 0.5'f32*t))

const source = """#version 430
layout(local_size_x=64) in;
layout(std430, binding=0) readonly buffer InData { vec4 p[]; };
layout(std430, binding=1) writeonly buffer OutData { float value[]; };
void main() {
  uint i = gl_GlobalInvocationID.x;
  if (i >= p.length()) return;
  float x=p[i].x, y=p[i].y, z=p[i].z, t=p[i].w;
  value[i] = """ & glsl & """;
}
"""
const count = 1027
type Sample = array[4, float32]
var points: array[count, Sample]
for i in 0..<count:
  for j, m in [17, 31, 61, 43]:
    points[i][j] = float32((i*m) mod 113 - 56) / 19'f32

when defined(readback):
  {.compile: "dispatch.c".}
  {.passL: "-lEGL -lGL".}
  proc dispatch(code: cstring, points, values: pointer, n: cint): cint {.importc.}
  var values: array[count, float32]
  doAssert dispatch(source, addr points, addr values, count) == 0
  var worst = 0.0
  for i, p in points:
    let a = cpu(p[0], p[1], p[2], p[3])
    let b = values[i]
    let d = float64(p[0]) - 2.0*float64(p[3])
    let r = 1.0 + 0.5*float64(p[3])
    let reference = d*d + float64(p[1])*p[1] + float64(p[2])*p[2] - r*r
    let tol = 2e-5 + 3e-6*abs(reference)
    doAssert abs(a-reference) <= tol and abs(b-reference) <= tol, "sample " & $i
    worst = max(worst, abs(float64(a)-b))
  echo count, " samples against float64 reference, max CPU vs GL abs delta ", worst
else:
  doAssert cpu(2, 0, 0, 1) == -2.25'f32
  writeFile(paramStr(1), source)
