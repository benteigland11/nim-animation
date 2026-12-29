import reel_compiler_lib
type Callback = proc(i:int):int
proc sample(i:int):int = i
let film = reel(Callback,24):
  clip opening, sample, frames(4), profile(1,1)
  clip detail, sample, frames(2), profile(2,2), frame(7), frames(9)
let p = film.plan.index.locate(FilmFrame(5))
doAssert film.callbacks[p.slot](int(p.local))==8
