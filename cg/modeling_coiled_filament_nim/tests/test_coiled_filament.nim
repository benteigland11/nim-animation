import std/[math, unittest]
import coiled_filament_lib

suite "Coiled filament":
  test "Contour, signed winding and axial travel":
    for turns in [-3'f32, 3]:
      var p, first, second: array[3,float32]
      var n = 0
      for step in coilSteps(0.4,0.6,turns,0,45):
        if n == 0: first = step
        if n == 1: second = step
        inc n
        var square = 0'f32
        for j in 0..2:
          p[j] += step[j]
          square += step[j]*step[j]
        check abs(sqrt(square)-0.4/45) < 1e-7
      check n == 45 and abs(p[2]-0.24) < 1e-6
      check abs(p[0])+abs(p[1]) < 1e-6
      check (first[0]*second[1]-first[1]*second[0])*turns > 0
  test "Straight limit":
    for step in coilSteps(1,1,0,1,4):
      check step == [0'f32,0,0.25]
  test "Reject non-finite and undersampled curves":
    template fails(a,b,c,d,e:untyped) =
      expect ValueError:
        for step in coilSteps(a,b,c,d,e):discard
    fails(0,1,1,0,6)
    fails(1,1.1,1,0,6)
    fails(1,1,3,0,6)
    fails(1,1,0,NaN,6)
    fails(1,1,0,0,0)
