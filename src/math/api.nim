## Spatial math boundary for the Nim animation compiler (SPEC §3).
##
## Conventions:
## - Right-handed world space (+Y up); camera looks along local -Z, +X right.
## - Column vectors and column-indexed 4x4 matrices: cols[column][row].
## - Transform application reads right to left: view * model maps Local -> View.
## - Distinct semantic spaces (Local, World, View) and explicit unit types
##   (Radians, Degrees, Metres, Seconds) with NO implicit converters.
## - Float64 used internally for sensitive reductions and inversions; float32
##   stored on GPU-facing contract records.

import std/math
import ../../contracts/v1

type
  Radians* = distinct float32
  Degrees* = distinct float32
  Metres* = distinct float32
  Seconds* = distinct float32

  CameraBasis* = object
    eye*: Point[World]
    forward*: Direction[World]
    right*: Direction[World]
    correctedUp*: Direction[World]

  Projection* = object
    cols*: array[4, Vec4] ## cols[column][row], OpenGL NDC depth [-1, 1]

const
  DefaultZeroEps* = 1e-12'f64
  DefaultParallelEps* = 1e-6'f64
  DefaultMaxCondition* = 1e6'f64
  DefaultAffineRowEps* = 1e-5'f64

# ---------------------------------------------------------------------------
# Report & diagnostic helpers (never shadow Severity.error)
# ---------------------------------------------------------------------------

func okReport*[T](v: T): Report[T] {.inline.} =
  Report[T](value: v, issues: @[])

func failReport*[T](issue: Issue): Report[T] {.inline.} =
  Report[T](issues: @[issue])

func hasErrors*[T](r: Report[T]): bool {.inline.} =
  for issue in r.issues:
    if issue.severity == Severity.error:
      return true
  false

func isOk*[T](r: Report[T]): bool {.inline.} =
  not r.hasErrors()

func mathIssue*(
    message, hint: string,
    stage: string = "sample",
    subject: Id = Id(""),
    source: Span = Span(path: "", line: 0, column: 0),
    tick: Tick = Tick(-1)
): Issue {.inline.} =
  Issue(
    code: "MATH001",
    message: message,
    hint: hint,
    stage: stage,
    severity: Severity.error,
    subject: subject,
    source: source,
    tick: tick,
  )

# ---------------------------------------------------------------------------
# Finiteness & tolerance checks (SPEC §3.3)
# ---------------------------------------------------------------------------

func isFinite*(x: float32): bool {.inline.} =
  # Straight from the bits: every vertex of every frame is asked this.
  when nimvm: classify(x) notin {fcNan, fcInf, fcNegInf}
  else: (cast[uint32](x) and 0x7f800000'u32) != 0x7f800000'u32

func isFinite*(x: float64): bool {.inline.} =
  when nimvm: classify(x) notin {fcNan, fcInf, fcNegInf}
  else: (cast[uint64](x) and 0x7ff0000000000000'u64) != 0x7ff0000000000000'u64

func isFinite*(v: Vec3): bool {.inline.} =
  isFinite(v[0]) and isFinite(v[1]) and isFinite(v[2])

func isFinite*(v: Vec4): bool {.inline.} =
  isFinite(v[0]) and isFinite(v[1]) and isFinite(v[2]) and isFinite(v[3])

func isFinite*[S](p: Point[S]): bool {.inline.} =
  isFinite(Vec3(p))

func isFinite*[S](d: Direction[S]): bool {.inline.} =
  isFinite(Vec3(d))

func isFinite*[S](n: Normal[S]): bool {.inline.} =
  isFinite(Vec3(n))

func isFinite*[A, B](m: Affine[A, B]): bool {.inline.} =
  for c in 0..3:
    if not isFinite(m.cols[c]):
      return false
  true

func isFinite*(p: Projection): bool {.inline.} =
  for c in 0..3:
    if not isFinite(p.cols[c]):
      return false
  true

func approxEq*(a, b: float64, absTol: float64 = 1e-6, relTol: float64 = 1e-5): bool {.inline.} =
  if not isFinite(a) or not isFinite(b):
    return false
  let scale = max(abs(a), abs(b))
  abs(a - b) <= absTol + relTol * scale

func approxEq*(a, b: float32, absTol: float64 = 1e-6, relTol: float64 = 1e-5): bool {.inline.} =
  approxEq(float64(a), float64(b), absTol, relTol)

func approxEq*(a, b: Vec3, absTol: float64 = 1e-6, relTol: float64 = 1e-5): bool {.inline.} =
  approxEq(a[0], b[0], absTol, relTol) and
  approxEq(a[1], b[1], absTol, relTol) and
  approxEq(a[2], b[2], absTol, relTol)

func approxEq*(a, b: Vec4, absTol: float64 = 1e-6, relTol: float64 = 1e-5): bool {.inline.} =
  approxEq(a[0], b[0], absTol, relTol) and
  approxEq(a[1], b[1], absTol, relTol) and
  approxEq(a[2], b[2], absTol, relTol) and
  approxEq(a[3], b[3], absTol, relTol)

func approxEq*[S](a, b: Point[S], absTol: float64 = 1e-6, relTol: float64 = 1e-5): bool {.inline.} =
  approxEq(Vec3(a), Vec3(b), absTol, relTol)

func approxEq*[S](a, b: Direction[S], absTol: float64 = 1e-6, relTol: float64 = 1e-5): bool {.inline.} =
  approxEq(Vec3(a), Vec3(b), absTol, relTol)

func approxEq*[S](a, b: Normal[S], absTol: float64 = 1e-6, relTol: float64 = 1e-5): bool {.inline.} =
  approxEq(Vec3(a), Vec3(b), absTol, relTol)

func approxEq*[A, B](a, b: Affine[A, B], absTol: float64 = 1e-6, relTol: float64 = 1e-5): bool =
  for c in 0..3:
    if not approxEq(a.cols[c], b.cols[c], absTol, relTol):
      return false
  true

func approxEq*(a, b: Projection, absTol: float64 = 1e-6, relTol: float64 = 1e-5): bool =
  for c in 0..3:
    if not approxEq(a.cols[c], b.cols[c], absTol, relTol):
      return false
  true

# ---------------------------------------------------------------------------
# Distinct unit types: constructors, explicit conversions, same-unit ops
# ---------------------------------------------------------------------------

func radians*(v: float32): Radians {.inline.} = Radians(v)
func degrees*(v: float32): Degrees {.inline.} = Degrees(v)
func metres*(v: float32): Metres {.inline.} = Metres(v)
func seconds*(v: float32): Seconds {.inline.} = Seconds(v)

func toFloat32*(v: Radians): float32 {.inline.} = float32(v)
func toFloat32*(v: Degrees): float32 {.inline.} = float32(v)
func toFloat32*(v: Metres): float32 {.inline.} = float32(v)
func toFloat32*(v: Seconds): float32 {.inline.} = float32(v)

func toFloat64*(v: Radians): float64 {.inline.} = float64(float32(v))
func toFloat64*(v: Degrees): float64 {.inline.} = float64(float32(v))
func toFloat64*(v: Metres): float64 {.inline.} = float64(float32(v))
func toFloat64*(v: Seconds): float64 {.inline.} = float64(float32(v))

func toRadians*(d: Degrees): Radians {.inline.} =
  Radians(float32(float64(float32(d)) * (PI / 180.0)))

func toDegrees*(r: Radians): Degrees {.inline.} =
  Degrees(float32(float64(float32(r)) * (180.0 / PI)))

func `==`*(a, b: Radians): bool {.inline.} = float32(a) == float32(b)
func `<`*(a, b: Radians): bool {.inline.} = float32(a) < float32(b)
func `<=`*(a, b: Radians): bool {.inline.} = float32(a) <= float32(b)
func `+`*(a, b: Radians): Radians {.inline.} = Radians(float32(a) + float32(b))
func `-`*(a, b: Radians): Radians {.inline.} = Radians(float32(a) - float32(b))
func `-`*(a: Radians): Radians {.inline.} = Radians(-float32(a))
func `*`*(a: Radians, s: float32): Radians {.inline.} = Radians(float32(a) * s)
func `*`*(s: float32, a: Radians): Radians {.inline.} = Radians(s * float32(a))

func `==`*(a, b: Degrees): bool {.inline.} = float32(a) == float32(b)
func `<`*(a, b: Degrees): bool {.inline.} = float32(a) < float32(b)
func `<=`*(a, b: Degrees): bool {.inline.} = float32(a) <= float32(b)
func `+`*(a, b: Degrees): Degrees {.inline.} = Degrees(float32(a) + float32(b))
func `-`*(a, b: Degrees): Degrees {.inline.} = Degrees(float32(a) - float32(b))
func `-`*(a: Degrees): Degrees {.inline.} = Degrees(-float32(a))
func `*`*(a: Degrees, s: float32): Degrees {.inline.} = Degrees(float32(a) * s)
func `*`*(s: float32, a: Degrees): Degrees {.inline.} = Degrees(s * float32(a))

func `==`*(a, b: Metres): bool {.inline.} = float32(a) == float32(b)
func `<`*(a, b: Metres): bool {.inline.} = float32(a) < float32(b)
func `<=`*(a, b: Metres): bool {.inline.} = float32(a) <= float32(b)
func `+`*(a, b: Metres): Metres {.inline.} = Metres(float32(a) + float32(b))
func `-`*(a, b: Metres): Metres {.inline.} = Metres(float32(a) - float32(b))
func `-`*(a: Metres): Metres {.inline.} = Metres(-float32(a))
func `*`*(a: Metres, s: float32): Metres {.inline.} = Metres(float32(a) * s)
func `*`*(s: float32, a: Metres): Metres {.inline.} = Metres(s * float32(a))

func `==`*(a, b: Seconds): bool {.inline.} = float32(a) == float32(b)
func `<`*(a, b: Seconds): bool {.inline.} = float32(a) < float32(b)
func `<=`*(a, b: Seconds): bool {.inline.} = float32(a) <= float32(b)
func `+`*(a, b: Seconds): Seconds {.inline.} = Seconds(float32(a) + float32(b))
func `-`*(a, b: Seconds): Seconds {.inline.} = Seconds(float32(a) - float32(b))
func `-`*(a: Seconds): Seconds {.inline.} = Seconds(-float32(a))
func `*`*(a: Seconds, s: float32): Seconds {.inline.} = Seconds(float32(a) * s)
func `*`*(s: float32, a: Seconds): Seconds {.inline.} = Seconds(s * float32(a))

# ---------------------------------------------------------------------------
# Semantic space constructors & explicit accessors
# ---------------------------------------------------------------------------

func vec3*(x, y, z: float32): Vec3 {.inline.} =
  [x, y, z]

func vec4*(x, y, z, w: float32): Vec4 {.inline.} =
  [x, y, z, w]

func point*[S](x, y, z: float32): Point[S] {.inline.} =
  Point[S]([x, y, z])

func point*[S](v: Vec3): Point[S] {.inline.} =
  Point[S](v)

func worldPoint*(x, y, z: float32): Point[World] {.inline.} =
  Point[World]([x, y, z])

func localPoint*(x, y, z: float32): Point[Local] {.inline.} =
  Point[Local]([x, y, z])

func viewPoint*(x, y, z: float32): Point[View] {.inline.} =
  Point[View]([x, y, z])

func direction*[S](x, y, z: float32): Direction[S] {.inline.} =
  Direction[S]([x, y, z])

func direction*[S](v: Vec3): Direction[S] {.inline.} =
  Direction[S](v)

func localOffset*(x, y, z: float32): Direction[Local] {.inline.} =
  Direction[Local]([x, y, z])

func worldDirection*(x, y, z: float32): Direction[World] {.inline.} =
  Direction[World]([x, y, z])

func viewDirection*(x, y, z: float32): Direction[View] {.inline.} =
  Direction[View]([x, y, z])

func normal*[S](x, y, z: float32): Normal[S] {.inline.} =
  Normal[S]([x, y, z])

func normal*[S](v: Vec3): Normal[S] {.inline.} =
  Normal[S](v)

func localNormal*(x, y, z: float32): Normal[Local] {.inline.} =
  Normal[Local]([x, y, z])

func worldNormal*(x, y, z: float32): Normal[World] {.inline.} =
  Normal[World]([x, y, z])

func viewNormal*(x, y, z: float32): Normal[View] {.inline.} =
  Normal[View]([x, y, z])

func rawVec3*[S](p: Point[S]): Vec3 {.inline.} = Vec3(p)
func rawVec3*[S](d: Direction[S]): Vec3 {.inline.} = Vec3(d)
func rawVec3*[S](n: Normal[S]): Vec3 {.inline.} = Vec3(n)

func x*[S](p: Point[S]): float32 {.inline.} = Vec3(p)[0]
func y*[S](p: Point[S]): float32 {.inline.} = Vec3(p)[1]
func z*[S](p: Point[S]): float32 {.inline.} = Vec3(p)[2]

func x*[S](d: Direction[S]): float32 {.inline.} = Vec3(d)[0]
func y*[S](d: Direction[S]): float32 {.inline.} = Vec3(d)[1]
func z*[S](d: Direction[S]): float32 {.inline.} = Vec3(d)[2]

func x*[S](n: Normal[S]): float32 {.inline.} = Vec3(n)[0]
func y*[S](n: Normal[S]): float32 {.inline.} = Vec3(n)[1]
func z*[S](n: Normal[S]): float32 {.inline.} = Vec3(n)[2]

func `==`*[S](a, b: Point[S]): bool {.inline.} = Vec3(a) == Vec3(b)
func `==`*[S](a, b: Direction[S]): bool {.inline.} = Vec3(a) == Vec3(b)
func `==`*[S](a, b: Normal[S]): bool {.inline.} = Vec3(a) == Vec3(b)

# ---------------------------------------------------------------------------
# Raw Vec3 arithmetic (internal / low-level packing & lighting boundary)
# ---------------------------------------------------------------------------

func `+`*(a, b: Vec3): Vec3 {.inline.} =
  [a[0] + b[0], a[1] + b[1], a[2] + b[2]]

func `-`*(a, b: Vec3): Vec3 {.inline.} =
  [a[0] - b[0], a[1] - b[1], a[2] - b[2]]

func `-`*(a: Vec3): Vec3 {.inline.} =
  [-a[0], -a[1], -a[2]]

func `*`*(a: Vec3, s: float32): Vec3 {.inline.} =
  [a[0] * s, a[1] * s, a[2] * s]

func `*`*(s: float32, a: Vec3): Vec3 {.inline.} =
  [s * a[0], s * a[1], s * a[2]]

func dot64*(a, b: Vec3): float64 {.inline.} =
  float64(a[0]) * float64(b[0]) +
  float64(a[1]) * float64(b[1]) +
  float64(a[2]) * float64(b[2])

func dot*(a, b: Vec3): float32 {.inline.} =
  float32(dot64(a, b))

func cross*(a, b: Vec3): Vec3 {.inline.} =
  let
    ax = float64(a[0])
    ay = float64(a[1])
    az = float64(a[2])
    bx = float64(b[0])
    by = float64(b[1])
    bz = float64(b[2])
  [
    float32(ay * bz - az * by),
    float32(az * bx - ax * bz),
    float32(ax * by - ay * bx),
  ]

func length64*(v: Vec3): float64 {.inline.} =
  sqrt(dot64(v, v))

func length*(v: Vec3): float32 {.inline.} =
  float32(length64(v))

func normalize*(v: Vec3, minLen: float64 = DefaultZeroEps): Report[Vec3] =
  if not isFinite(v):
    return failReport[Vec3](mathIssue(
      message = "normalize failed on nonfinite Vec3: [" & $v[0] & ", " & $v[1] & ", " & $v[2] & "].",
      hint = "Ensure vector components are finite before normalizing.",
    ))
  let len64 = length64(v)
  if not isFinite(len64) or len64 <= minLen:
    return failReport[Vec3](mathIssue(
      message = "normalize failed on degenerate Vec3 with length " & $len64 & " (threshold " & $minLen & ").",
      hint = "Provide a nonzero vector before normalizing.",
    ))
  let invLen = 1.0 / len64
  okReport([
    float32(float64(v[0]) * invLen),
    float32(float64(v[1]) * invLen),
    float32(float64(v[2]) * invLen),
  ])

# ---------------------------------------------------------------------------
# Semantic Point / Direction / Normal operations (SPEC §3.2)
# ---------------------------------------------------------------------------

func `-`*[S](a, b: Point[S]): Direction[S] {.inline.} =
  let va = Vec3(a)
  let vb = Vec3(b)
  Direction[S]([
    float32(float64(va[0]) - float64(vb[0])),
    float32(float64(va[1]) - float64(vb[1])),
    float32(float64(va[2]) - float64(vb[2])),
  ])

func `+`*[S](p: Point[S], d: Direction[S]): Point[S] {.inline.} =
  let vp = Vec3(p)
  let vd = Vec3(d)
  Point[S]([
    float32(float64(vp[0]) + float64(vd[0])),
    float32(float64(vp[1]) + float64(vd[1])),
    float32(float64(vp[2]) + float64(vd[2])),
  ])

func `-`*[S](p: Point[S], d: Direction[S]): Point[S] {.inline.} =
  let vp = Vec3(p)
  let vd = Vec3(d)
  Point[S]([
    float32(float64(vp[0]) - float64(vd[0])),
    float32(float64(vp[1]) - float64(vd[1])),
    float32(float64(vp[2]) - float64(vd[2])),
  ])

func lerp*[S](a, b: Point[S], s: float64): Point[S] {.inline.} =
  ## Exact endpoint affine interpolation in float64.
  if s == 0.0:
    return a
  if s == 1.0:
    return b
  let va = Vec3(a)
  let vb = Vec3(b)
  Point[S]([
    float32(float64(va[0]) + s * (float64(vb[0]) - float64(va[0]))),
    float32(float64(va[1]) + s * (float64(vb[1]) - float64(va[1]))),
    float32(float64(va[2]) + s * (float64(vb[2]) - float64(va[2]))),
  ])

func `+`*[S](a, b: Direction[S]): Direction[S] {.inline.} =
  Direction[S](Vec3(a) + Vec3(b))

func `-`*[S](a, b: Direction[S]): Direction[S] {.inline.} =
  Direction[S](Vec3(a) - Vec3(b))

func `-`*[S](d: Direction[S]): Direction[S] {.inline.} =
  Direction[S](-Vec3(d))

func `*`*[S](d: Direction[S], s: float32): Direction[S] {.inline.} =
  Direction[S](Vec3(d) * s)

func `*`*[S](s: float32, d: Direction[S]): Direction[S] {.inline.} =
  Direction[S](s * Vec3(d))

func `-`*[S](n: Normal[S]): Normal[S] {.inline.} =
  Normal[S](-Vec3(n))

func dot*[S](a, b: Direction[S]): float32 {.inline.} =
  dot(Vec3(a), Vec3(b))

func dot*[S](a: Normal[S], b: Direction[S]): float32 {.inline.} =
  dot(Vec3(a), Vec3(b))

func dot*[S](a: Direction[S], b: Normal[S]): float32 {.inline.} =
  dot(Vec3(a), Vec3(b))

func dot*[S](a, b: Normal[S]): float32 {.inline.} =
  dot(Vec3(a), Vec3(b))

func cross*[S](a, b: Direction[S]): Direction[S] {.inline.} =
  Direction[S](cross(Vec3(a), Vec3(b)))

func length64*[S](d: Direction[S]): float64 {.inline.} =
  length64(Vec3(d))

func length*[S](d: Direction[S]): float32 {.inline.} =
  length(Vec3(d))

func length64*[S](n: Normal[S]): float64 {.inline.} =
  length64(Vec3(n))

func length*[S](n: Normal[S]): float32 {.inline.} =
  length(Vec3(n))

func normalize*[S](d: Direction[S], minLen: float64 = DefaultZeroEps): Report[Direction[S]] =
  let res = normalize(Vec3(d), minLen)
  if res.hasErrors():
    return Report[Direction[S]](issues: res.issues)
  okReport(Direction[S](res.value))

func normalize*[S](n: Normal[S], minLen: float64 = DefaultZeroEps): Report[Normal[S]] =
  let res = normalize(Vec3(n), minLen)
  if res.hasErrors():
    return Report[Normal[S]](issues: res.issues)
  okReport(Normal[S](res.value))

func unitNormal*[S](x, y, z: float32, minLen: float64 = DefaultZeroEps): Report[Normal[S]] =
  normalize(Normal[S]([x, y, z]), minLen)

# ---------------------------------------------------------------------------
# Column-indexed Affine[A, B] constructors & operations (cols[column][row])
# ---------------------------------------------------------------------------

func fromColumns*[A, B](c0, c1, c2, c3: Vec4): Affine[A, B] {.inline.} =
  ## Construct a column-indexed Affine[A, B] from explicit columns cols[0..3].
  Affine[A, B](cols: [c0, c1, c2, c3])

func identity*[A, B](): Affine[A, B] {.inline.} =
  Affine[A, B](cols: [
    [1'f32, 0'f32, 0'f32, 0'f32],
    [0'f32, 1'f32, 0'f32, 0'f32],
    [0'f32, 0'f32, 1'f32, 0'f32],
    [0'f32, 0'f32, 0'f32, 1'f32],
  ])

func translation*[A, B](t: Vec3): Affine[A, B] {.inline.} =
  ## Translation with identity linear part in column-indexed layout cols[column][row].
  Affine[A, B](cols: [
    [1'f32, 0'f32, 0'f32, 0'f32],
    [0'f32, 1'f32, 0'f32, 0'f32],
    [0'f32, 0'f32, 1'f32, 0'f32],
    [t[0],  t[1],  t[2],  1'f32],
  ])

func translation*[A, B](x, y, z: float32): Affine[A, B] {.inline.} =
  translation[A, B]([x, y, z])

func translation*[A, B](offset: Direction[B]): Affine[A, B] {.inline.} =
  translation[A, B](Vec3(offset))

func scaling*[A, B](sx, sy, sz: float32): Affine[A, B] {.inline.} =
  Affine[A, B](cols: [
    [sx,    0'f32, 0'f32, 0'f32],
    [0'f32, sy,    0'f32, 0'f32],
    [0'f32, 0'f32, sz,    0'f32],
    [0'f32, 0'f32, 0'f32, 1'f32],
  ])

func scaling*[A, B](s: Vec3): Affine[A, B] {.inline.} =
  scaling[A, B](s[0], s[1], s[2])

func rotationX*[A, B](angle: Radians): Affine[A, B] {.inline.} =
  let a = toFloat64(angle)
  let c = float32(cos(a))
  let s = float32(sin(a))
  Affine[A, B](cols: [
    [1'f32, 0'f32, 0'f32, 0'f32],
    [0'f32, c,     s,     0'f32],
    [0'f32, -s,    c,     0'f32],
    [0'f32, 0'f32, 0'f32, 1'f32],
  ])

func rotationY*[A, B](angle: Radians): Affine[A, B] {.inline.} =
  let a = toFloat64(angle)
  let c = float32(cos(a))
  let s = float32(sin(a))
  Affine[A, B](cols: [
    [c,     0'f32, -s,    0'f32],
    [0'f32, 1'f32, 0'f32, 0'f32],
    [s,     0'f32, c,     0'f32],
    [0'f32, 0'f32, 0'f32, 1'f32],
  ])

func rotationZ*[A, B](angle: Radians): Affine[A, B] {.inline.} =
  let a = toFloat64(angle)
  let c = float32(cos(a))
  let s = float32(sin(a))
  Affine[A, B](cols: [
    [c,     s,     0'f32, 0'f32],
    [-s,    c,     0'f32, 0'f32],
    [0'f32, 0'f32, 1'f32, 0'f32],
    [0'f32, 0'f32, 0'f32, 1'f32],
  ])

func translationPart*[A, B](m: Affine[A, B]): Vec3 {.inline.} =
  [m.cols[3][0], m.cols[3][1], m.cols[3][2]]

func apply*[A, B](m: Affine[A, B], p: Point[A]): Point[B] {.inline.} =
  ## Apply affine transform to a point (homogeneous w = 1).
  let vp = Vec3(p)
  let px = float64(vp[0]); let py = float64(vp[1]); let pz = float64(vp[2])
  var r: Vec3
  for row in 0..2:
    r[row] = float32(
      float64(m.cols[0][row]) * px +
      float64(m.cols[1][row]) * py +
      float64(m.cols[2][row]) * pz +
      float64(m.cols[3][row])
    )
  Point[B](r)

func apply*[A, B](m: Affine[A, B], d: Direction[A]): Direction[B] {.inline.} =
  ## Apply affine transform to a direction (homogeneous w = 0).
  let vd = Vec3(d)
  let dx = float64(vd[0]); let dy = float64(vd[1]); let dz = float64(vd[2])
  var r: Vec3
  for row in 0..2:
    r[row] = float32(
      float64(m.cols[0][row]) * dx +
      float64(m.cols[1][row]) * dy +
      float64(m.cols[2][row]) * dz
    )
  Direction[B](r)

func compose*[A, B, C](bc: Affine[B, C], ab: Affine[A, B]): Affine[A, C] =
  ## Right-to-left composition: apply(compose(bc, ab), p) == apply(bc, apply(ab, p)).
  for col in 0..3:
    for row in 0..3:
      var acc = 0.0'f64
      for k in 0..3:
        acc += float64(bc.cols[k][row]) * float64(ab.cols[col][k])
      result.cols[col][row] = float32(acc)

# ---------------------------------------------------------------------------
# Linear 3x3 inversion, Affine inverse, and Normal transformation
# ---------------------------------------------------------------------------

type
  Mat3f64 = array[3, array[3, float64]] # cols[col][row]

func extractLinear3x3[A, B](m: Affine[A, B]): Mat3f64 {.inline.} =
  for c in 0..2:
    for r in 0..2:
      result[c][r] = float64(m.cols[c][r])

func norm1(a: Mat3f64): float64 {.inline.} =
  ## Matrix 1-norm (maximum absolute column sum).
  var best = 0.0'f64
  for c in 0..2:
    let colSum = abs(a[c][0]) + abs(a[c][1]) + abs(a[c][2])
    if colSum > best:
      best = colSum
  best

func invertLinear3x3(
    lin: Mat3f64,
    opName: string,
    maxCond: float64 = DefaultMaxCondition
): Report[Mat3f64] =
  let n1 = norm1(lin)
  if not isFinite(n1) or n1 <= DefaultZeroEps:
    return failReport[Mat3f64](mathIssue(
      message = opName & " failed: linear 3x3 submatrix is zero or nonfinite (norm1=" & $n1 & ").",
      hint = "Provide a nonsingular affine transform with finite, nonzero scale.",
    ))

  # Cofactors c[col][row] for entry at (row, col)
  let
    a00 = lin[0][0]
    a01 = lin[1][0]
    a02 = lin[2][0]
    a10 = lin[0][1]
    a11 = lin[1][1]
    a12 = lin[2][1]
    a20 = lin[0][2]
    a21 = lin[1][2]
    a22 = lin[2][2]

    c00 = a11 * a22 - a12 * a21
    c01 = -(a10 * a22 - a12 * a20)
    c02 = a10 * a21 - a11 * a20

    c10 = -(a01 * a22 - a02 * a21)
    c11 = a00 * a22 - a02 * a20
    c12 = -(a00 * a21 - a01 * a20)

    c20 = a01 * a12 - a02 * a11
    c21 = -(a00 * a12 - a02 * a10)
    c22 = a00 * a11 - a01 * a10

    det = a00 * c00 + a01 * c01 + a02 * c02

  let detScaleTol = 1e-30'f64 * n1 * n1 * n1
  if not isFinite(det) or abs(det) <= detScaleTol:
    return failReport[Mat3f64](mathIssue(
      message = opName & " failed: singular linear transform (det=" & $det & ", norm1=" & $n1 & ").",
      hint = "Avoid zero scale or linearly dependent basis axes before inverting or transforming normals.",
    ))

  let invDet = 1.0'f64 / det
  # L^-1 = adj(L) / det = cofactor(L)^T / det
  # Entry at (row r, col c) of L^-1 is cof(c, r) / det -> stored at inv[c][r]
  var inv: Mat3f64
  inv[0][0] = c00 * invDet; inv[1][0] = c10 * invDet; inv[2][0] = c20 * invDet
  inv[0][1] = c01 * invDet; inv[1][1] = c11 * invDet; inv[2][1] = c21 * invDet
  inv[0][2] = c02 * invDet; inv[1][2] = c12 * invDet; inv[2][2] = c22 * invDet

  for c in 0..2:
    for r in 0..2:
      if not isFinite(inv[c][r]):
        return failReport[Mat3f64](mathIssue(
          message = opName & " failed: inverse overflowed to nonfinite value (det=" & $det & ").",
          hint = "Use a better-conditioned linear transform.",
        ))

  let invN1 = norm1(inv)
  let cond1 = n1 * invN1
  if not isFinite(cond1) or cond1 > maxCond:
    return failReport[Mat3f64](mathIssue(
      message = opName & " failed: ill-conditioned linear transform (cond1=" & $cond1 & ", limit=" & $maxCond & ").",
      hint = "Reduce extreme scale disparity or near-coplanar shear in the transform.",
    ))

  okReport(inv)

func inverse*[A, B](
    m: Affine[A, B],
    maxCond: float64 = DefaultMaxCondition
): Report[Affine[B, A]] =
  if not isFinite(m):
    return failReport[Affine[B, A]](mathIssue(
      message = "inverse failed: Affine matrix contains nonfinite entries.",
      hint = "Ensure all transform entries are finite float32 values.",
    ))
  if abs(float64(m.cols[0][3])) > DefaultAffineRowEps or
     abs(float64(m.cols[1][3])) > DefaultAffineRowEps or
     abs(float64(m.cols[2][3])) > DefaultAffineRowEps or
     abs(float64(m.cols[3][3]) - 1.0'f64) > DefaultAffineRowEps:
    return failReport[Affine[B, A]](mathIssue(
      message = "inverse failed: bottom row is not affine [0, 0, 0, 1] (got [" &
        $m.cols[0][3] & ", " & $m.cols[1][3] & ", " & $m.cols[2][3] & ", " & $m.cols[3][3] & "]).",
      hint = "Only affine transforms may be inverted with inverse(Affine).",
    ))

  let invLinRep = invertLinear3x3(extractLinear3x3(m), "inverse", maxCond)
  if invLinRep.hasErrors():
    return Report[Affine[B, A]](issues: invLinRep.issues)

  let invLin = invLinRep.value
  let tx = float64(m.cols[3][0])
  let ty = float64(m.cols[3][1])
  let tz = float64(m.cols[3][2])

  var res: Affine[B, A]
  for c in 0..2:
    for r in 0..2:
      res.cols[c][r] = float32(invLin[c][r])
    res.cols[c][3] = 0'f32

  for r in 0..2:
    let tr = -(invLin[0][r] * tx + invLin[1][r] * ty + invLin[2][r] * tz)
    if not isFinite(tr):
      return failReport[Affine[B, A]](mathIssue(
        message = "inverse failed: inverted translation overflowed to nonfinite value.",
        hint = "Keep translation and scale magnitudes within finite float32 range.",
      ))
    res.cols[3][r] = float32(tr)
  res.cols[3][3] = 1'f32

  if not isFinite(res):
    return failReport[Affine[B, A]](mathIssue(
      message = "inverse failed: resulting float32 Affine contains nonfinite entries.",
      hint = "Reduce transform magnitudes to fit within float32 range.",
    ))
  okReport(res)

func transformNormal*[A, B](
    m: Affine[A, B],
    n: Normal[A],
    maxCond: float64 = DefaultMaxCondition
): Report[Normal[B]] =
  ## Transform a surface normal by the inverse transpose of the 3x3 linear part
  ## of `m` and normalize to unit length. Rejects nonfinite inputs, degenerate
  ## normals, and singular or ill-conditioned transforms with MATH001.
  if not isFinite(m):
    return failReport[Normal[B]](mathIssue(
      message = "transformNormal failed: Affine matrix contains nonfinite entries.",
      hint = "Ensure all transform entries are finite before transforming normals.",
    ))
  if not isFinite(n):
    return failReport[Normal[B]](mathIssue(
      message = "transformNormal failed: input Normal contains nonfinite entries.",
      hint = "Ensure normal components are finite before transforming.",
    ))
  let inLen = length64(n)
  if not isFinite(inLen) or inLen <= DefaultZeroEps:
    return failReport[Normal[B]](mathIssue(
      message = "transformNormal failed: input Normal is degenerate (length=" & $inLen & ").",
      hint = "Supply a nonzero normal vector.",
    ))

  let invLinRep = invertLinear3x3(extractLinear3x3(m), "transformNormal", maxCond)
  if invLinRep.hasErrors():
    return Report[Normal[B]](issues: invLinRep.issues)

  let invLin = invLinRep.value
  let vn = Vec3(n)
  let nx = float64(vn[0]); let ny = float64(vn[1]); let nz = float64(vn[2])

  # (L^-T * n)[r] = sum_c (L^-1)[r][c_row = c] * n[c] -> in cols[col][row]: invLin[r][c]
  var out64: array[3, float64]
  for r in 0..2:
    out64[r] = invLin[r][0] * nx + invLin[r][1] * ny + invLin[r][2] * nz

  let outLen = sqrt(out64[0] * out64[0] + out64[1] * out64[1] + out64[2] * out64[2])
  if not isFinite(outLen) or outLen <= DefaultZeroEps:
    return failReport[Normal[B]](mathIssue(
      message = "transformNormal failed: transformed normal has degenerate length " & $outLen & ".",
      hint = "Check transform conditioning and input normal.",
    ))

  let invLen = 1.0'f64 / outLen
  let res = Normal[B]([
    float32(out64[0] * invLen),
    float32(out64[1] * invLen),
    float32(out64[2] * invLen),
  ])
  if not isFinite(res):
    return failReport[Normal[B]](mathIssue(
      message = "transformNormal failed: normalized float32 normal is nonfinite.",
      hint = "Check transform and input normal magnitudes.",
    ))
  okReport(res)

# ---------------------------------------------------------------------------
# Camera basis, view matrix, perspective projection & clip divide (SPEC §3.1)
# ---------------------------------------------------------------------------

func validateCameraScalars(vfovRad, nearM, farM: float64, opName: string): seq[Issue] =
  if not isFinite(vfovRad) or vfovRad <= 0.0'f64 or vfovRad >= PI:
    result.add mathIssue(
      message = opName & " failed: vertical FOV " & $vfovRad & " rad is outside open interval (0, pi).",
      hint = "Set vfovRad strictly between 0 and pi radians.",
    )
    return
  let halfTan = tan(0.5'f64 * vfovRad)
  if not isFinite(halfTan) or halfTan <= DefaultZeroEps:
    result.add mathIssue(
      message = opName & " failed: tan(vfov/2) is degenerate (" & $halfTan & ") for vfovRad=" & $vfovRad & ".",
      hint = "Choose a vertical field of view well inside (0, pi).",
    )
    return
  if not isFinite(nearM) or not isFinite(farM) or nearM <= 0.0'f64 or nearM >= farM:
    result.add mathIssue(
      message = opName & " failed: clipping interval fails 0 < near < far (near=" & $nearM & ", far=" & $farM & ").",
      hint = "Ensure 0 < nearM < farM with finite values in metres.",
    )

func cameraBasis*(cam: Camera): Report[CameraBasis] =
  ## Construct orthonormal right-handed camera basis per SPEC §3.1:
  ## forward = normalize(target - eye)
  ## right = normalize(cross(forward, up))
  ## correctedUp = cross(right, forward)
  if not isFinite(cam.eye) or not isFinite(cam.target) or not isFinite(cam.up):
    return failReport[CameraBasis](mathIssue(
      message = "cameraBasis failed: camera eye, target, or up contains nonfinite values.",
      hint = "Supply finite world coordinates for camera eye, target, and up.",
    ))

  let scalarIssues = validateCameraScalars(
    float64(cam.vfovRad), float64(cam.nearM), float64(cam.farM), "cameraBasis"
  )
  if scalarIssues.len > 0:
    return Report[CameraBasis](issues: scalarIssues)

  let eyeV = Vec3(cam.eye)
  let tgtV = Vec3(cam.target)
  let upV = Vec3(cam.up)

  let fx = float64(tgtV[0]) - float64(eyeV[0])
  let fy = float64(tgtV[1]) - float64(eyeV[1])
  let fz = float64(tgtV[2]) - float64(eyeV[2])
  let dist = sqrt(fx * fx + fy * fy + fz * fz)
  if not isFinite(dist) or dist <= DefaultZeroEps:
    return failReport[CameraBasis](mathIssue(
      message = "cameraBasis failed: coincident eye and target (distance=" & $dist & " m).",
      hint = "Separate camera eye and target to define a valid viewing direction.",
    ))
  let fwd64 = [fx / dist, fy / dist, fz / dist]

  let ux = float64(upV[0]); let uy = float64(upV[1]); let uz = float64(upV[2])
  let upLen = sqrt(ux * ux + uy * uy + uz * uz)
  if not isFinite(upLen) or upLen <= DefaultZeroEps:
    return failReport[CameraBasis](mathIssue(
      message = "cameraBasis failed: up vector is degenerate (length=" & $upLen & ").",
      hint = "Provide a nonzero up hint vector.",
    ))
  let upUnit = [ux / upLen, uy / upLen, uz / upLen]

  # right = normalize(cross(forward, up))
  let rx = fwd64[1] * upUnit[2] - fwd64[2] * upUnit[1]
  let ry = fwd64[2] * upUnit[0] - fwd64[0] * upUnit[2]
  let rz = fwd64[0] * upUnit[1] - fwd64[1] * upUnit[0]
  let rLen = sqrt(rx * rx + ry * ry + rz * rz)
  if not isFinite(rLen) or rLen <= DefaultParallelEps:
    return failReport[CameraBasis](mathIssue(
      message = "cameraBasis failed: up vector is parallel to forward direction (|cross|=" & $rLen & ").",
      hint = "Choose an up hint not collinear with (target - eye).",
    ))
  let right64 = [rx / rLen, ry / rLen, rz / rLen]

  # correctedUp = cross(right, forward)
  let cux = right64[1] * fwd64[2] - right64[2] * fwd64[1]
  let cuy = right64[2] * fwd64[0] - right64[0] * fwd64[2]
  let cuz = right64[0] * fwd64[1] - right64[1] * fwd64[0]
  let cuLen = sqrt(cux * cux + cuy * cuy + cuz * cuz)
  if not isFinite(cuLen) or cuLen <= DefaultZeroEps:
    return failReport[CameraBasis](mathIssue(
      message = "cameraBasis failed: corrected up vector is degenerate (length=" & $cuLen & ").",
      hint = "Check camera eye, target, and up vectors.",
    ))
  let cup64 = [cux / cuLen, cuy / cuLen, cuz / cuLen]

  okReport(CameraBasis(
    eye: cam.eye,
    forward: Direction[World]([float32(fwd64[0]), float32(fwd64[1]), float32(fwd64[2])]),
    right: Direction[World]([float32(right64[0]), float32(right64[1]), float32(right64[2])]),
    correctedUp: Direction[World]([float32(cup64[0]), float32(cup64[1]), float32(cup64[2])]),
  ))

func makeCamera*(
    eye, target: Point[World],
    up: Direction[World],
    vfov: Radians,
    nearM, farM: Metres
): Report[Camera] =
  ## Type-safe boundary constructor using explicit Radians and Metres units.
  let cam = Camera(
    eye: eye,
    target: target,
    up: up,
    vfovRad: toFloat32(vfov),
    nearM: toFloat32(nearM),
    farM: toFloat32(farM),
  )
  let basisRep = cameraBasis(cam)
  if basisRep.hasErrors():
    return Report[Camera](issues: basisRep.issues)
  okReport(cam)

func viewMatrix*(basis: CameraBasis): Affine[World, View] =
  ## Build World -> View transform from a validated CameraBasis.
  ## Camera looks along -Z, +X right, +Y up.
  let r = Vec3(basis.right)
  let u = Vec3(basis.correctedUp)
  let f = Vec3(basis.forward)
  let e = Vec3(basis.eye)

  let tx = -dot64(r, e)
  let ty = -dot64(u, e)
  let tz = dot64(f, e)

  Affine[World, View](cols: [
    [r[0], u[0], -f[0], 0'f32],
    [r[1], u[1], -f[1], 0'f32],
    [r[2], u[2], -f[2], 0'f32],
    [float32(tx), float32(ty), float32(tz), 1'f32],
  ])

func viewMatrix*(cam: Camera): Report[Affine[World, View]] =
  let basisRep = cameraBasis(cam)
  if basisRep.hasErrors():
    return Report[Affine[World, View]](issues: basisRep.issues)
  okReport(viewMatrix(basisRep.value))

func perspective*(
    vfov: Radians,
    aspect: float32,
    nearM, farM: Metres
): Report[Projection] =
  ## OpenGL right-handed perspective projection (vertical FOV, NDC depth [-1, 1]).
  let vfov64 = toFloat64(vfov)
  let near64 = toFloat64(nearM)
  let far64 = toFloat64(farM)
  let asp64 = float64(aspect)

  let scalarIssues = validateCameraScalars(vfov64, near64, far64, "perspective")
  if scalarIssues.len > 0:
    return Report[Projection](issues: scalarIssues)
  if not isFinite(asp64) or asp64 <= DefaultZeroEps:
    return failReport[Projection](mathIssue(
      message = "perspective failed: invalid aspect ratio " & $asp64 & ".",
      hint = "Provide a finite positive width/height aspect ratio.",
    ))

  let f = 1.0'f64 / tan(0.5'f64 * vfov64)
  let invRange = 1.0'f64 / (far64 - near64)
  let m00 = f / asp64
  let m11 = f
  let m22 = -(far64 + near64) * invRange
  let m23 = -(2.0'f64 * far64 * near64) * invRange

  let proj = Projection(cols: [
    [float32(m00), 0'f32,        0'f32,        0'f32],
    [0'f32,        float32(m11), 0'f32,        0'f32],
    [0'f32,        0'f32,        float32(m22), -1'f32],
    [0'f32,        0'f32,        float32(m23), 0'f32],
  ])
  if not isFinite(proj):
    return failReport[Projection](mathIssue(
      message = "perspective failed: resulting projection matrix contains nonfinite entries.",
      hint = "Adjust vfov, aspect, nearM, and farM to avoid float32 overflow.",
    ))
  okReport(proj)

func projectionMatrix*(cam: Camera, aspect: float32): Report[Projection] =
  let basisRep = cameraBasis(cam)
  if basisRep.hasErrors():
    return Report[Projection](issues: basisRep.issues)
  perspective(radians(cam.vfovRad), aspect, metres(cam.nearM), metres(cam.farM))

func project*(p: Point[View], proj: Projection): Vec4 {.inline.} =
  ## Project a view-space point to 4-component clip coordinates before division.
  let vp = Vec3(p)
  let px = float64(vp[0]); let py = float64(vp[1]); let pz = float64(vp[2])
  var clip: Vec4
  for row in 0..3:
    clip[row] = float32(
      float64(proj.cols[0][row]) * px +
      float64(proj.cols[1][row]) * py +
      float64(proj.cols[2][row]) * pz +
      float64(proj.cols[3][row])
    )
  clip

func project*(proj: Projection, p: Point[View]): Vec4 {.inline.} =
  ## Convenience argument-order overload for projecting a view-space point.
  project(p, proj)

func perspectiveDivide*(clip: Vec4, minW: float64 = DefaultZeroEps): Report[Vec3] =
  ## Explicit checked perspective division (SPEC §3.1) from clip space to NDC [-1, 1].
  if not isFinite(clip):
    return failReport[Vec3](mathIssue(
      message = "perspectiveDivide failed: clip coordinate contains nonfinite entries.",
      hint = "Verify camera, view transform, and projection inputs are finite.",
    ))
  let w = float64(clip[3])
  if abs(w) <= minW:
    return failReport[Vec3](mathIssue(
      message = "perspectiveDivide failed: clip w magnitude " & $abs(w) & " is too close to zero (threshold " & $minW & ").",
      hint = "Clip or reject points on the camera plane (w = 0) before dividing.",
    ))
  let invW = 1.0'f64 / w
  let ndc = [
    float32(float64(clip[0]) * invW),
    float32(float64(clip[1]) * invW),
    float32(float64(clip[2]) * invW),
  ]
  if not isFinite(ndc):
    return failReport[Vec3](mathIssue(
      message = "perspectiveDivide failed: resulting NDC coordinates overflowed to nonfinite values.",
      hint = "Clip points close to the camera plane before perspective division.",
    ))
  okReport(ndc)

func ndcToPixel*(ndc: Vec3, width, height: int32): array[2, float32] {.inline.} =
  ## Map OpenGL NDC x,y in [-1, 1] to image pixel coordinates with row 0 at top (SPEC §3.1).
  let px = (float64(ndc[0]) + 1.0'f64) * 0.5'f64 * float64(width)
  let py = (1.0'f64 - float64(ndc[1])) * 0.5'f64 * float64(height)
  [float32(px), float32(py)]
