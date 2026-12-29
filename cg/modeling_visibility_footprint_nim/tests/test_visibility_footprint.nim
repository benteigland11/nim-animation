import std/unittest
import visibility_footprint_lib

suite "Subpixel visibility":
  let ids = [1'u32,1,1,1]
  let z = [2'f32,2,2,2]
  test "fractional centres reproduce an affine ramp":
    let taps = visibleFootprint(2,2,ids,z,0.25,0.5,1,2,0)
    check taps.count == 4 and taps.coverage == 1
    var value = 0'f32
    for t in taps.taps: value += t.index.float32*t.weight
    check value == 1.25
  test "reject individual labels, occluders, missing and nonfinite depths":
    let hits = visibleFootprint(2,2,[1'u32,2,1,1],[2'f32,2,0.5,NaN],0.5,0.5,1,2,0.1)
    check hits.count == 1 and hits.coverage == 0.25 and hits.taps[0].index == 0
    check visibleFootprint(1,1,[0'u32],[0'f32],0,0,0,1,2).count == 0
  test "edges retain partial area without duplicating taps":
    check visibleFootprint(2,2,ids,z,-0.25,1,1,2,0).coverage == 0.75
    check visibleFootprint(2,2,ids,z,1,1,1,2,0).count == 1
    for x in [-1'f32, 2, NaN, Inf]:
      check visibleFootprint(2,2,ids,z,x,0,1,2,0).coverage == 0
  test "bad extents or tolerance":
    expect ValueError: discard visibleFootprint(0,2,ids,z,0,0,1,2,0)
    expect ValueError: discard visibleFootprint(1,2,ids,z,0,0,1,2,0)
    expect ValueError: discard visibleFootprint(2,2,ids,[2'f32],0,0,1,2,0)
    expect ValueError: discard visibleFootprint(2,2,ids,z,0,0,1,2,-1)
