## Blur from known motion must match a real open shutter: many sharp pictures averaged.
import std/[math, unittest]
import sculpt/[api, forms, surface, director, chasecam, shutterblur]

const w = 480
const h = 200
const mm = 24'f32

proc paint(view: LensView; car: float32; spin = 0'f32): Image =
  ## A plain picture made by hand: a striped floor, posts beyond it, and a box that moves.
  result.width = w; result.height = h
  result.rgba.setLen(w * h); result.depthM.setLen(w * h)
  let f = unit(view.aim - view.eye); let r = unit(cross(f, vec3(0, 1, 0))); let u = cross(r, f)
  let k = mm / 24 * h.float32
  for y in 0..<h:
    for x in 0..<w:
      let d = f + r * ((x.float32 + 0.5'f32 - w / 2) / k) + u * ((h / 2 - y.float32 - 0.5'f32) / k)
      var deep = 0'f32
      var c = vec3(0.5, 0.55, 0.6)
      if d[1] < -1e-4:
        let s = -view.eye[1] / d[1]
        let p = view.eye + d * s
        deep = s
        let stripe = 0.5'f32 + 0.5'f32 * sin(p[2] * 3) * clamp(12 / s, 0'f32, 1'f32)
        c = vec3(0.1, 0.1, 0.1) + vec3(0.4, 0.3, 0.2) * stripe
      if d[0] != 0:
        let s = (6 - view.eye[0]) / d[0]
        let p = view.eye + d * s
        if s > 0 and (deep == 0 or s < deep) and p[1] in 0'f32..3'f32 and p[2] - floor(p[2] / 4) * 4 < 0.35'f32:
          deep = s; c = vec3(0.05, 0.05, 0.06)
      if d[0] != 0:
        # The side of the car, with a lamp on it.
        let s = (2 - view.eye[0]) / d[0]
        let p = view.eye + d * s
        if s > 0 and (deep == 0 or s < deep) and p[1] in 0.1'f32..1.2'f32 and abs(p[2] - car) < 2:
          deep = s; c = (if abs(p[2] - car - 1.5'f32) < 0.12'f32 and abs(p[1] - 0.7'f32) < 0.12'f32: vec3(6, 6, 8) else: vec3(0.1, 0.25, 0.3))
      result.rgba[y * w + x] = [c[0], c[1], c[2], 1'f32]
      result.depthM[y * w + x] = deep

proc apart(a, b: Image): float32 =
  ## Mean difference inside the outer tenth. At the rim a streak begins outside the
  ## picture, and nothing made from the picture alone can know what was there.
  var n = 0
  for y in h div 10..<h - h div 10:
    for x in w div 10..<w - w div 10:
      for k in 0..2:
        result += abs(min(a.rgba[y * w + x][k].float32, 1) - min(b.rgba[y * w + x][k].float32, 1))
        inc n
  result = result / n.float32

const open = 1 / 48'f32
proc real(view: proc(t: float32): LensView; car: proc(t: float32): float32): Image =
  const n = 48
  for i in 0..<n:
    let t = ((i.float32 + 0.5'f32) / n - 0.5'f32) * open
    let one = paint(view(t), car(t))
    if i == 0: result = one
    else:
      for p in 0..<w * h:
        for k in 0..2: result.rgba[p][k] = result.rgba[p][k] + one.rgba[p][k]
  for p in 0..<w * h:
    for k in 0..2: result.rgba[p][k] = result.rgba[p][k] / n

proc trial(view: proc(t: float32): LensView; car: proc(t: float32): float32): tuple[sharp, blurred: float32] =
  let want = real(view, car)
  var got = paint(view(0), car(0))
  result.sharp = apart(got, want)
  let body = mover((proc(t: float32): Pose = moveBy(2, 0, car(t))), vec3(-0.3, 0.05, -2.1), vec3(0.3, 1.4, 2.1))
  got.blurShutter(view, [body], 0, open, longest = 0.4)
  result.blurred = apart(got, want)

suite "shutter blur":
  test "a camera car at 200 km/h: the world streaks and the car stays sharp":
    let v = mps(200)
    proc view(t: float32): LensView = (vec3(-1.5, 0.6, -5 + v * t), vec3(2.0, 0.7, 1.5 + v * t), mm)
    let r = trial(view, proc(t: float32): float32 = v * t)
    echo "  tracking: sharp ", r.sharp, "  blurred ", r.blurred
    check r.blurred < r.sharp * 0.5
    var got = paint(view(0), 0)
    let before = got
    got.blurShutter(view, [mover((proc(t: float32): Pose = moveBy(2, 0, v * t)), vec3(-0.3, 0.05, -2.1), vec3(0.3, 1.4, 2.1))], 0, open)
    # The lamp on the car has not moved in the frame.
    var most = 0'f32
    for i in 0..<w * h:
      if before.rgba[i][2] > 7: most = max(most, abs(got.rgba[i][2].float32 - before.rgba[i][2].float32))
    check most < 2.5

  test "a car that goes by a still lens streaks alone":
    let v = mps(200)
    proc view(t: float32): LensView = (vec3(-6, 0.8, 0), vec3(2, 0.8, 0), mm)
    let r = trial(view, proc(t: float32): float32 = v * t)
    echo "  passing: sharp ", r.sharp, "  blurred ", r.blurred
    check r.blurred < r.sharp * 0.5
    var got = paint(view(0), 0)
    let before = got
    got.blurShutter(view, [mover((proc(t: float32): Pose = moveBy(2, 0, v * t)), vec3(-0.3, 0.05, -2.1), vec3(0.3, 1.4, 2.1))], 0, open)
    for y in [10, h - 10]:
      for x in 0..<w: check got.rgba[y * w + x] == before.rgba[y * w + x]

  test "a whip pan smears everything alike":
    proc view(t: float32): LensView = (vec3(-3, 0.8, 0), vec3(-3 + 10 * sin(1.2'f32 + 4 * t), 0.8, 10 * cos(1.2'f32 + 4 * t)), mm)
    let r = trial(view, proc(t: float32): float32 = 1)
    echo "  whip: sharp ", r.sharp, "  blurred ", r.blurred
    check r.blurred < r.sharp * 0.45

  test "a still camera and a shut shutter change nothing":
    proc view(t: float32): LensView = (vec3(-3, 0.8, 0), vec3(3, 0.8, 4), mm)
    var a = paint(view(0), 1)
    let b = a
    a.blurShutter(view, [], 0, open)
    check a.rgba == b.rgba
    a.blurShutter(view, [], 0, 0)
    check a.rgba == b.rgba

  test "spokes turn into a disc and the hub stays":
    proc view(t: float32): LensView = (vec3(-3, 0.8, 0), vec3(2, 0.8, 0), mm)
    var im = paint(view(0), 0)
    # Paint spokes over the car's side, round a hub at (2, .7, 0).
    let at = wheel((proc(t: float32): Pose = moveBy(2, 0, 0)), vec3(0, 0.7, 0), 0.5, 0.4, 40)
    var ring: seq[int]
    for y in 0..<h:
      for x in 0..<w:
        let i = y * w + x
        let k = mm / 24 * h.float32
        let p = vec3(2, 0.8'f32 + (h / 2 - y.float32 - 0.5'f32) / k * 5, (x.float32 + 0.5'f32 - w / 2) / k * 5)
        let d = hypot(p[1] - 0.7'f32, p[2])
        if d < 0.45:
          let on = sin(arctan2(p[1] - 0.7'f32, p[2]) * 5) > 0
          im.rgba[i] = (if on: [0.8'f32, 0.8, 0.8, 1] else: [0.05'f32, 0.05, 0.05, 1])
          if d in 0.25'f32..0.38'f32: ring.add i
    proc spread(im: Image): float32 =
      var lo = 9'f32; var hi = 0'f32
      for i in ring: lo = min(lo, im.rgba[i][0]); hi = max(hi, im.rgba[i][0])
      hi - lo
    check spread(im) > 0.7
    im.blurShutter(view, [at], 0, open)
    check spread(im) < 0.45
    expect ValueError: discard mover(at.pose, vec3(1, 0, 0), vec3(0, 1, 1))
