import std/[sets, unittest]
import structural_fingerprint_lib

type
  Metres = distinct float32
  Colour = enum red, green
  Shape = ref object
    corners: seq[array[3, float32]]
    closed: bool
  Callback = proc(x: int): int {.nimcall.}
  Item = object
    name: string
    size: Metres
    colour: Colour
    shape: Shape
    tags: set[Colour]
    change: Callback
    parts: seq[Item]
  Choice = object
    case large: bool
    of true: height: float64
    of false: count: uint8

func absorb(f: var Fingerprint, x: Item) = f.absorbFields(x, ["change"])

func example(corner = 1'f32): Item =
  Item(name: "a longer name", size: Metres(2), shape: Shape(corners: @[[0'f32, corner, 2], [3'f32, 4, 5]]),
    parts: @[Item(name: "part")])

suite "fingerprints":
  test "equal contents agree wherever they live":
    check fingerprint(example()) == fingerprint(example())
    check fingerprint(1'f32) != fingerprint(2'f32)
    check fingerprint([1'f32, 2, 3]) == fingerprint([1'f32, 2, 3])

  test "every part counts":
    let was = fingerprint(example())
    var seen = [was].toHashSet
    template changed(body: untyped) =
      block:
        var it {.inject.} = example()
        body
        check not seen.containsOrIncl(fingerprint(it))
    changed: it.name.add "!"
    changed: it.name[^1] = 'E'
    changed: it.size = Metres(2.0000002)
    changed: it.colour = green
    changed: it.tags = {green}
    changed: it.shape = nil
    changed: it.shape.closed = true
    changed: it.shape.corners[1][2] = 5.0000005
    changed: swap(it.shape.corners[0], it.shape.corners[1])
    changed: discard it.shape.corners.pop
    changed: it.parts[0].name = "Part"
    changed: it.parts.add Item()

  test "where one list ends and the next begins counts":
    check fingerprint((@[1, 2], @[3])) != fingerprint((@[1], @[2, 3]))
    check fingerprint(("ab", "c")) != fingerprint(("a", "bc"))

  test "sign flips do not cancel out":
    var seen: HashSet[uint64]
    for i in 0 .. 63:
      for j in 0 .. i:
        var a: array[64, float32]
        for k in 0 .. 63: a[k] = float32(k + 1)
        a[i] = -a[i]
        if j != i: a[j] = -a[j]
        check not seen.containsOrIncl(fingerprint(a))

  test "variants, signs, characters and wide numbers":
    check fingerprint(Choice(large: true, height: 1)) != fingerprint(Choice(large: false, count: 1))
    check fingerprint(-1) != fingerprint(1)
    check fingerprint(high(uint64)) != fingerprint(0'u64)
    check fingerprint('a') != fingerprint('b')
    check fingerprint([1, 2]) != fingerprint([2, 1])

  test "a step at a time":
    var f: Fingerprint
    f.absorb 1
    let one = f.digest
    f.absorb 2
    check f.digest != one
    check ($f).len == 16

  test "the same while compiling as while running":
    const early = fingerprint((@[[1'f32, 2, 3]], "words", 2.5'f64, -4))
    check early == fingerprint((@[[1'f32, 2, 3]], "words", 2.5'f64, -4))

  test "what cannot be compared does not compile":
    var f: Fingerprint
    var call: Callback
    var place: pointer
    check not compiles(f.absorb(call))
    check not compiles(f.absorb(place))
    check not compiles(f.absorbFields(Item(), ["renamed"]))
