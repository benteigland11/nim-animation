import std/[algorithm, math, unittest]
import pavement_break_lib

func area(p: Plate): float32 =
  for i in 0..p.outline.high:
    let a = p.outline[i]
    let b = p.outline[(i + 1) mod p.outline.len]
    result += 0.5'f32 * (b[0] * a[1] - a[0] * b[1])

let road = breakUp([-6'f32, -5], [6'f32, 9],
  [stamp(-2, 0, 1, 1.4, 0.4, heave = 0.2, hop = 2, chunks = 60),
   drag(2, -2, 2, 6, 2, 3, 0.8, 0.25, heave = 0.18, chunks = 80)])

suite "pavement break":
  test "plates tile the sheet exactly and are finer where it will be hit":
    var sum = 0'f32
    var near, far: tuple[size: float32, n: int]
    for p in road.plates:
      check p.outline.len >= 3
      check p.area > 0
      sum += p.area
      let d = hypot(p.centre[0] + 2, p.centre[1])
      if d < 0.8: near = (near.size + p.size, near.n + 1)
      if p.centre[0] < -4.5 and p.centre[1] > 5: far = (far.size + p.size, far.n + 1)
    check abs(sum - 12 * 14) < 0.25
    check far.size / far.n.float32 > 2.5 * near.size / near.n.float32

  test "pavement is whole before the blow and stays broken after it":
    for i in 0..road.plates.high:
      let s = road.stateAt(i, 0.99)
      check s.offset == [0'f32, 0, 0]
      check s.shrink == 1
    check road.chunksAt(0.9).len == 0
    check abs(road.heightAt(-2, 0, 1.5) + 0.4) < 0.01
    check abs(road.heightAt(-2, 0, 60) + 0.4) < 0.01
    check road.heightAt(-2 + 1.4 * 1.13, 0, 5) > 0.15
    check road.heightAt(-5.8, -4.8, 60) == 0

  test "the rim hops with the shock and settles":
    var top, rest = 0'f32
    for i, p in road.plates:
      if abs(hypot(p.centre[0] + 2, p.centre[1]) - 1.5) < 0.3 and p.centre[0] < -1:
        top = max(top, road.stateAt(i, 1.14).offset[1])
        rest = max(rest, road.stateAt(i, 1.9).offset[1])
    check top > rest + 0.03

  test "a drag cuts its trench as the load passes and piles up at the end":
    check road.heightAt(2, 0, 2.02) == 0
    check road.heightAt(2, 0, 2.6) < -0.2
    check road.heightAt(2, 5.8, 2.5) == 0
    check road.heightAt(2, 6 + 0.8 * 1.13, 4) > road.heightAt(2 + 0.8 * 1.13, 2, 4) + 0.05

  test "chunks fly, land on the broken surface and stop":
    let a = road.chunksAt(20)
    let b = road.chunksAt(21)
    check a.len == 140
    for i in 0..a.high:
      check hypot(a[i].at[0] - b[i].at[0], a[i].at[2] - b[i].at[2]) < 0.001
      check a[i].at[1] >= road.heightAt(a[i].at[0], a[i].at[2], 20)
    var highest = 0'f32
    for c in road.chunksAt(1.25): highest = max(highest, c.at[1])
    check highest > 0.4

  test "ragged plates still tile, and mixed ones are more and less even":
    let rough = breakUp(road.lo, road.hi, road.blows, mixed = 0.8, ragged = 0.2, crumbs = 12)
    var sum = 0'f32
    for p in rough.plates:
      check p.area > 0
      sum += p.area
      # The border is straight, so a surface with a matching hole in it meets the sheet.
      for v in p.outline:
        for k in 0..1:
          check p.centre[k] + v[k] > rough.lo[k] - 0.003
          check p.centre[k] + v[k] < rough.hi[k] + 0.003
    check abs(sum - 12 * 14) < 0.01
    # How much bigger the big ones by the hole are than the small ones.
    func spread(road: Pavement): float32 =
      var sizes: seq[float32]
      for p in road.plates:
        if hypot(p.centre[0] + 2, p.centre[1]) < 0.7: sizes.add p.size
      sizes.sort
      sizes[sizes.high * 9 div 10] / sizes[sizes.len div 10]
    check rough.spread > 1.1 * road.spread
    check rough.plates.len > 3 * road.plates.len div 2

  test "crumbs are many and small, lie on their plates and ride them when hit again":
    let twice = breakUp([-4'f32, -4], [4'f32, 4],
      [stamp(0, 0, 1, 1, 0.2, heave = 0.1, chunks = 30), stamp(0.4, 0, 9, 1.2, 0.6)], crumbs = 12)
    check twice.crumbs.len in 300..360
    var sank = 0
    for i, c in twice.crumbs:
      let p = twice.plates[c.plate]
      template at(t: float32): untyped = twice.crumbAt(i, twice.stateAt(c.plate, t), t)
      check not at(1).thrown
      check c.size < 0.05
      check hypot(at(8).at[0] - c.resting[0], at(8).at[2] - c.resting[1]) < 0.001
      check abs(at(8).at[1] - p.levelAt(twice.stateAt(c.plate, 8), c.resting[0], c.resting[1]) - c.size * 0.3) < 0.001
      if at(12).at[1] < at(8).at[1] - 0.2: inc sank
    check sank > 80

  test "the ground under the plates is one sheet":
    var seen: seq[tuple[at: V2, y: float32]]
    for i, p in road.plates:
      if hypot(p.centre[0] + 2, p.centre[1]) > 1.2: continue
      for v in p.outline: seen.add ([p.centre[0] + v[0], p.centre[1] + v[1]], road.bedAt(i, v, 5))
    for i in countup(0, seen.high, 7):
      for b in seen:
        if hypot(b.at[0] - seen[i].at[0], b.at[1] - seen[i].at[1]) < 0.001: check abs(b.y - seen[i].y) < 0.01

  test "it repeats, and rejects nonsense":
    let again = breakUp(road.lo, road.hi, road.blows)
    check again.plates.len == road.plates.len
    check again.plates[7].outline == road.plates[7].outline
    expect ValueError: discard breakUp([1'f32, 0], [0'f32, 1], [])
    expect ValueError: discard breakUp([0'f32, 0], [4'f32, 4], [stamp(1, 1, 0, -1, 0.1)])
    expect ValueError: discard breakUp([0'f32, 0], [4'f32, 4], [], ragged = 0.9)
