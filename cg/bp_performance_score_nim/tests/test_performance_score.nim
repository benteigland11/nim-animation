import std/unittest
import performance_score_lib
type
  Actor=enum lead,other
  Lane=enum tilt,look
const demo=performance(Actor,Lane,100):
  after focus, beat, 10
  mark beat, 20
  drive lead, tilt, beat, 10, 10, 10, 0.7, additive
  drive lead, tilt, beat, 10, 10, 10, 0.6, additive
  drive lead, tilt, focus, 5, 2, 5, 0.3, overrideValue
  drive other, look, beat, 10, 0, 10, 1, exclusive
suite "typed channel score":
  test "hold, saturation, override, rest":
    check demo.atMark("focus")==30
    check demo.sampleAt(lead,29)[tilt]==1
    check demo.sampleAt(lead,35)[tilt]==0.3'f32
    check demo.sampleAt(lead,50)[tilt]==0
    check demo.sampleAt(other,25)[look]==0.5
    check demo.sampleAt(other,-10)[look]==0
  test "writer conflicts":
    check not compiles(performance(Actor,Lane,20) do:
      mark start, 0
      drive lead, look, start, 2, 4, 2, 1, exclusive
      drive lead, look, start, 2, 4, 2, 1, additive)
