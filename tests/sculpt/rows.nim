## Work split over the cores must give what one core gives, picture finishing included.
import std/[math, os, strutils, unittest]
import sculpt/[api, forms, studio, rows, atmosphere]

suite "rows":
  test "every row is done once, whatever the number of workers":
    for n in [0, 1, 31, 32, 33, 97, 1080]:
      var seen = newSeq[int32](n)
      let marks = addr seen
      acrossRows(n, proc(first, past: int) {.gcsafe, raises: [ValueError].} =
        for y in first..<past: inc marks[][y])
      for v in seen: check v == 1

  test "an error in any band comes back":
    expect ValueError:
      acrossRows(640, proc(first, past: int) {.gcsafe, raises: [ValueError].} =
        if 500 in first..<past: raise newException(ValueError, "row 500"))

  test "rows inside rows are done too":
    var sum: array[12, int]
    let marks = addr sum
    acrossRows(12, proc(first, past: int) {.gcsafe, raises: [ValueError].} =
      for y in first..<past:
        var inner: array[40, int]
        let at = addr inner
        try:
          {.cast(gcsafe).}:
            acrossRows(40, proc(a, b: int) {.gcsafe, raises: [ValueError].} =
              for k in a..<b: at[k] = k, least = 10)
        except Exception: raise newException(ValueError, "inside")
        for v in inner: marks[][y] += v
    , least = 1)
    for v in sum: check v == 780

  test "scratch memory is used again from one call to the next":
    if fileExists("/proc/self/statm"):
      proc held(): int = readFile("/proc/self/statm").splitWhitespace[1].parseInt * 4096
      proc round() =
        acrossRows(12, proc(first, past: int) {.gcsafe, raises: [ValueError].} =
          var scratch: seq[seq[int]]
          for k in 0..<2000: scratch.add newSeq[int](100 + k mod 50)
          if scratch.len == 0: raise newException(ValueError, "nothing"), least = 1)
      for k in 0..<10: round()
      let before = held()
      for k in 0..<100: round()
      check held() - before < 60_000_000 # It was 2 GB when every call hired new threads.

  test "a tall picture is finished like a short one":
    # Two hundred equal copies of a strip: the threaded picture against the strip alone.
    proc strip(rows: int): Image =
      result.width = 64; result.height = rows.int32
      for y in 0..<rows:
        for x in 0..<64:
          let v = 0.2'f32 + 0.15'f32 * sin(x.float32 * 0.3'f32)
          result.rgba.add [v, v * 0.8'f32, v * 0.6'f32, 1'f32]
    var tall = strip(800); var low = strip(8)
    tall.develop(0.2, halation = 0.1); low.develop(0.2, halation = 0.1)
    for y in [0, 63, 64, 399, 799]:
      for x in 0..<64: check tall.rgba[y * 64 + x] == low.rgba[x]
    tall.rgba[700 * 64][1] = NaN
    expect ValueError: tall.develop(0)

  test "a big dust grid equals the same dust asked for in one thread's size":
    # A field that depends on one axis only, so a coarse grid holds the same nodes.
    let big = mist(worldPoint(0, 0, 0), worldPoint(10, 10, 10), 0.1, vec3(0.3, 0.2, 0.1), resolution = [60, 60, 60])
    let small = mist(worldPoint(0, 0, 0), worldPoint(10, 10, 10), 0.1, vec3(0.3, 0.2, 0.1), resolution = [4, 4, 4])
    var a = big.bake(nil, Tick(0)); var b = small.bake(nil, Tick(0))
    a.lightFromSun(worldDirection(0, 1, 0), vec3(1, 1, 1)); b.lightFromSun(worldDirection(0, 1, 0), vec3(1, 1, 1))
    let p = a.integrate(vec3(5, 5, 0), vec3(0, 0, 1), 0, 10); let q = b.integrate(vec3(5, 5, 0), vec3(0, 0, 1), 0, 10)
    check abs(p.transmission - q.transmission) < 1e-4
    check length(p.radiance - q.radiance) < 0.02
