import std/macros
import reel_declarations_lib
type Callback = proc():int
proc number():int = 3
macro callbacks(body:untyped):untyped =
  typedCallbacks(readClips(body),bindSym"Callback")
let calls = callbacks:
  clip intro, number, 4, 1
doAssert calls[0]() == 3
