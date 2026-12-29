import std/unittest
import pixel_resolve_lib

suite "Linear pixel resolve":
  test "area average across rows, paired depths, coverage and ties":
    var pixels = newSeq[array[4,float32]](16)
    for i in 0..15: pixels[i] = [i.float32, 2, 4, 0.5]
    var ids = @[0'u32,1,2,2, 0,1,3,2, 4,5,0,0, 6,7,8,0]
    var z = @[0'f32,4,9,7, 0,2,1,8, 8,3,0,0, 6,5,1,0]
    resolve2x(4,4,pixels,ids,z)
    check ids == @[1'u32,2,5,0]
    check z == @[2'f32,7,3,0]
    check pixels.len == 4
    for i, v in [2.5'f32,4.5,10.5,12.5]:
      check pixels[i] == [v,2,4,0.5]
  test "reject incomplete rasters before changing them":
    var p = newSeq[array[4,float32]](4)
    var ids = newSeq[uint32](4)
    var z = newSeq[float32](4)
    for w in [0, -2, 1, 3, 4, int.high-1]:
      expect ValueError: resolve2x(w,2,p,ids,z)
    expect ValueError: resolve2x(2,1,p,ids,z)
    ids.setLen(3)
    expect ValueError: resolve2x(2,2,p,ids,z)
    ids.setLen(4)
    z.setLen(0)
    expect ValueError: resolve2x(2,2,p,ids,z)
    check p.len == 4
