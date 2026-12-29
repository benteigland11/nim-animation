import std/unittest
import performance_cues_lib
suite "clock":
  test "fixed and shifted regions":
    let d = delay(5,10,15)
    check [d.local(-1),d.local(5),d.local(9),d.local(16)] == [-1'i64,5,7,11]
    expect ValueError: discard delay(5,10,9)
  test "writers":
    let a = Window[int](key:1,first:0,past:4,span:"a")
    var b = a
    b.span = "b"
    expect ValueError: discard checked([a,b])
    b.first = 4
    b.past = 6
    check checked([a,b]).len==2
  test "baked lag and anticipation preserve constants and linear ramps":
    for offset in -2..2:
      let kernel=cueKernel(9,-4,offset,3)
      var integral,moment:float32
      for i,w in kernel.weights:
        integral+=w
        moment+=float32(i-4)*w
      check integral==9
      check integral==kernel.total
      check moment/integral==offset.float32
    expect ValueError: discard cueKernel(5,-2,1,3)
    expect ValueError: discard cueKernel(5,-2,0,0)
    expect ValueError: discard cueKernel(5,high(int),0,1)
    const impulse=cueKernel(1,0,0,1)
    check impulse.weights==[1'f32]
  test "eased rate changes hit endpoints and never reverse":
    const slow = rateChange(36,60,12)
    check [slow.local(61), slow.local(-2), slow.local(12), slow.local(30)] == [37'i64,-2,9,18]
    for source in [13,35,36,59,60,83]:
      for screen in [24,55,60]:
        let r = rateChange(source, screen, 12)
        check r.local(0)==0 and r.local(screen)==source
        for i in 1..screen:
          check r.local(i)>=r.local(i-1)
    expect ValueError: discard rateChange(1,60,12)
    expect ValueError: discard rateChange(60,10,6)
    expect ValueError: discard rateChange(60,10,0)
    expect ValueError: discard rateChange(high(int64),60,12)
    expect ValueError: discard rateChange(90,60,12).local(high(int64))
