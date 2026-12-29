import std/unittest
import reel_compiler_lib
type Callback = proc(i:int):int
proc sample(i:int):int = i+1
suite "compiled reel":
  test "scoped cues and camera":
    let film = reel(Callback,24):
      clip one, sample, frames(3), profile(1,1):
        mark a, frame(1)
        mark b, frame(3)
        touch "x","y",a,b,0.1
    check film.plan.index.length==3
    check film.callbacks[0](2)==3
    check int(film.plan.entries[0].contacts[0].past)==3
