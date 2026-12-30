## Real speeds, cameras that chase, and a reading that tells fast shots from slow ones.
import std/[math, strutils, unittest]
import sculpt/[api, forms, surface, chasecam]

let run = drive(vec3(1, 0, -20), 10, mps(180), brake = 14)
let path: PathAt = proc(t: float32): Vec3 = run.place(t)
var posts: seq[Vec3]
for i in 0..200: posts.add vec3(-3, 0.8, -620 + i.float32 * 4)

suite "chase camera":
  test "a drive stops on its mark and its speed is the slope of its place":
    check length(run.place(10) - run.stop) < 1e-5 and length(run.place(14) - run.stop) < 1e-5
    for i in 1..95:
      let t = i.float32 * 0.1'f32
      let slope = (run.place(t + 0.01) - run.place(t - 0.01))[2] / 0.02'f32
      check abs(slope - run.speed(t)) < 0.25
    check abs(run.speed(0).kmh - 180) < 0.01
    check run.brakesOn in 6.3'f32..6.5'f32
    check run.dive(5) < 0.01 and run.dive(8) > 0.99 and abs(run.dive(12.5)) < 0.01

  test "the same car reads slow from high up and fast from the sill":
    let high = readDrive((proc(t: float32): LensView = cameraCar(path, t, vec3(-14, 3.2, 0))), path, 0, 3)
    let low = readDrive((proc(t: float32): LensView = cameraCar(path, t, vec3(-3.4, 0.4, 6'f32 - t))), path, 0, 3, posts)
    check abs(high.kmh - 180) < 3 and abs(low.kmh - 180) < 3
    check low.ground > high.ground * 6
    check low.flybys > 8
    check low.notes.len == 0
    check high.notes.join(" ").contains("feel slow")
    check high.lost < 0.01 and low.lost < 0.01

  test "a car nailed to the frame is called out":
    let glued = readDrive((proc(t: float32): LensView = (path(t) + vec3(-3.4, 0.4, 4), path(t) + vec3(0, 0.7, 0), 28'f32)), path, 0, 3, posts)
    check glued.roam < 0.01 and glued.notes.join(" ").contains("nailed")
    let free = readDrive((proc(t: float32): LensView = cameraCar(path, t, vec3(-3.4, 0.4, 6'f32 - t), play = 0.8)), path, 0, 3, posts); echo "  ", free
    check free.roam > 0.06 and free.notes.len == 0

  test "town speed is called out before the camera":
    let crawl = drive(vec3(0, 0, 0), 20, mps(35))
    let at: PathAt = proc(t: float32): Vec3 = crawl.place(t)
    let r = readDrive((proc(t: float32): LensView = cameraCar(at, t, vec3(-4, 1.3, 5))), at, 0, 3)
    check r.notes[0].contains("35 km/h")

  test "standing still is a scene and not a slow chase":
    let still: PathAt = proc(t: float32): Vec3 = vec3(0, 0, 0)
    check readDrive((proc(t: float32): LensView = (vec3(0, 1, -7), vec3(0, 0.8, 0), 30'f32)), still, 0, 3).notes.len == 0

  test "a camera car keeps the gap and lags when the car brakes":
    proc gap(t: float32): float32 = cameraCar(path, t, vec3(0, 1, -8), rough = 0).eye[2] - path(t)[2]
    check abs(gap(2) + 8) < 0.1
    check gap(7.2) > gap(2) + 0.4  # Carried forward, it closes on a braking car.

  test "an operator loses a close pass and finds the car again":
    let eye = vec3(-2.5, 0.4, -300)
    proc off(t: float32): float32 =
      let v = trackside(path, t, 1, eye)
      let a = unit(v.aim - v.eye); let b = unit(path(t) + vec3(0, 0.6, 0) - eye)
      arccos(clamp(dot(a, b), -1'f32, 1'f32))
    var pass = 1'f32
    while path(pass)[2] < eye[2]: pass += 0.01
    check off(pass - 0.9'f32) < 0.05
    check off(pass + 0.05'f32) > 0.5
    check off(pass + 1.6'f32) < 0.08
    # A whip, not a wobble.
    var turn = 0'f32
    for i in 0..100:
      let a = trackside(path, pass - 0.5'f32 + i.float32 * 0.01'f32, 1, eye); let b = trackside(path, pass - 0.49'f32 + i.float32 * 0.01'f32, 1, eye)
      turn = max(turn, arccos(clamp(dot(unit(a.aim - a.eye), unit(b.aim - b.eye)), -1'f32, 1'f32)) * 100)
    check turn in 3'f32..7.9'f32  # Both axes at their limit.

  test "road shake grows with speed and stays small":
    var slow, fast = 0'f32
    for i in 0..400:
      let t = i.float32 * 0.01'f32
      slow = max(slow, length(buzz(t, 10).eye)); fast = max(fast, length(buzz(t, 60).eye))
    check fast > slow * 3 and fast < 0.04
    expect ValueError: discard drive(vec3(0, 0, 0), 1, 0)
