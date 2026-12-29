import std/math
type Jet = object
  value: float32
  d: array[4, float32]
func seed(v: float32, k: int): Jet =
  result.value = v
  result.d[k] = 1
func `+`(a, b: Jet): Jet =
  result.value = a.value+b.value
  for i in 0..3: result.d[i] = a.d[i]+b.d[i]
func `-`(a, b: Jet): Jet =
  result.value = a.value-b.value
  for i in 0..3: result.d[i] = a.d[i]-b.d[i]
func `*`(a, b: Jet): Jet =
  result.value = a.value*b.value
  for i in 0..3: result.d[i] = a.d[i]*b.value+a.value*b.d[i]
func surface(x, y, z, t: Jet): Jet =
  let dx = x - Jet(value: 2)*t
  let r = Jet(value: 1) + Jet(value: 0.5)*t
  dx*dx + y*y + z*z - r*r
func speed(x, y, z, t: float32): float32 =
  let f = surface(seed(x, 0), seed(y, 1), seed(z, 2), seed(t, 3))
  doAssert abs(f.value) < 1e-4
  let g = f.d
  let magnitude = sqrt(g[0]*g[0]+g[1]*g[1]+g[2]*g[2])
  doAssert magnitude > 1e-7
  -g[3]/magnitude
static:
  doAssert speed(1, 0, 0, 0) == 2.5
  doAssert speed(-1, 0, 0, 0) == -1.5
  doAssert speed(0, 1, 0, 0) == 0.5
var worst = 0'f32
for i in 0..<60:
  let t = float32(i)/30
  let r = 1+0.5'f32*t
  for j in 0..<64:
    let theta = float32(j)*2*PI.float32/64
    let phi = float32(j)*0.7'f32
    let nx = cos(theta)*cos(phi)
    let v = speed(2*t+r*nx, r*sin(theta)*cos(phi), r*sin(phi), t)
    let expected = 2*nx + 0.5'f32
    worst = max(worst, abs(expected-v))
    doAssert abs(expected-v) < 2e-6
echo "3840 samples, max abs error ", worst
