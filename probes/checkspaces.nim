type
  World = object
  View = object
  Local = object
  Vec3 = array[3, float32]
  Point[S] = distinct Vec3
  Normal[S] = distinct Vec3
  Transform[A, B] = object
    m: array[4, array[4, float32]]
  RawBlock = object
    time: float32
    eye: Point[World]
    lights: array[2, Point[World]]
  GpuBlock = object
    time: float32
    pad: array[3, float32]
    eye: array[4, float32]
    lights: array[2, array[4, float32]]

func apply[A, B](t: Transform[A, B], p: Point[A]): Point[B] =
  var r: Vec3
  for i in 0..2:
    r[i] = t.m[i][3]
    for j in 0..2: r[i] += t.m[i][j]*Vec3(p)[j]
  Point[B](r)

func compose[A, B, C](after: Transform[B, C], before: Transform[A,
    B]): Transform[A, C] =
  for i in 0..3:
    for j in 0..3:
      for k in 0..3:
        result.m[i][j] += after.m[i][k]*before.m[k][j]

const camera = Transform[World, View](m: [[1'f32, 0, 0, -5], [0'f32, 1, 0, 0], [
    0'f32, 0, 1, 0], [0'f32, 0, 0, 1]])
const model = Transform[Local, World](m: [[1'f32, 0, 0, 0], [0'f32, 1, 0, 0], [
    0'f32, 0, 1, 0], [0'f32, 0, 0, 1]])
const baked = block:
  var frames: array[60, Point[View]]
  for i in 0..<60:
    frames[i] = apply(compose(camera, model), Point[Local]([float32(i), 0, 0]))
  frames

static:
  doAssert sizeof(Point[World]) == 12
  doAssert Vec3(baked[59])[0] == 54
  doAssert not compiles(apply(camera, Point[Local]([1'f32, 0, 0])))
  doAssert not compiles(apply(camera, Normal[World]([1'f32, 0, 0])))
  doAssert not compiles(compose(model, camera))
  doAssert not compiles(apply(camera, baked[0]))
  doAssert offsetOf(GpuBlock, eye) == 16 and offsetOf(GpuBlock, lights) == 32
  doAssert sizeof(GpuBlock) == 64
  echo "passed type and compile time checks, Point[World] size ", sizeof(Point[World])
  echo "raw eye, lights, stride, total ", offsetOf(RawBlock, eye), " ",
      offsetOf(RawBlock, lights), " ", sizeof(Point[World]), " ", sizeof(RawBlock)
  echo "padded eye, lights, stride, total ", offsetOf(GpuBlock, eye), " ",
      offsetOf(GpuBlock, lights), " ", sizeof(array[4, float32]), " ", sizeof(GpuBlock)

for i in 0..<60: doAssert Vec3(baked[i])[0] == float32(i-5)
