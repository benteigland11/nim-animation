import std/unittest
import clip_frame_index_lib
suite "index":
  test "repeated source":
    let a = spec("a","x",frames(2))
    let idx = buildIndex([a,spec("b","x",frames(3),frame(5),frames(8))])
    check idx.length == 5 and idx.startAt(1) == 2
    check idx.locate(FilmFrame(1)).slot == 0
    check int(idx.locate(FilmFrame(2)).local) == 5
    for i in [-1,5]:
      expect ValueError: discard idx.locate(FilmFrame(i))
    expect ValueError: discard buildIndex([a,a])
    expect ValueError: discard buildIndex([a,spec("b","z",frames(high(int)))])
    expect ValueError: discard buildIndex([spec("b","z",frames(2),frame(3),frames(4))])
    expect ValueError: discard buildIndex([])
