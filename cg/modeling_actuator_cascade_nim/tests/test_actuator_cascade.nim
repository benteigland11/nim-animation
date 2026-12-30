import std/unittest
import actuator_cascade_lib

suite "Overlapping drives":
  test "serial travel and end stops":
    const a = actuatorCascade(1, 4, 0, [2'f32, 1])
    check a[0].seat == 3 and a[1].release == 3
    check a[0].travelAt(-1) == 0 and a[0].travelAt(2) == 0.5
    check a[1].travelAt(5) == 1
  test "longest stroke may finish last":
    const a = actuatorCascade(-1, 3, 0.75, [4'f32, 1, 2])
    check a[0].seat == 3 and a[1].release == 0 and a[2].seat == 2.25
    check actuatorCascade(2, 3, 1, [4'f32,1])[1].release == 2
  test "invalid inputs":
    for invalid in [0'f32, -1, Inf, NaN]:
      expect ValueError: discard actuatorCascade(0, 1, 0, [invalid])
    for invalid in [-1'f32, 2, NaN]:
      expect ValueError: discard actuatorCascade(0, 1, invalid, [1'f32])
    expect ValueError: discard actuatorCascade(2, 2, 0, [1'f32])
    expect ValueError: discard StrokeWindow().travelAt(0)
