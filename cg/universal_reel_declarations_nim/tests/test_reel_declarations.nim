import std/unittest
import std/macros
import reel_declarations_lib
macro countRows(body:untyped):untyped =
  let clips = readClips(body)
  newLit(clips[0].marks.len+clips[0].contacts.len)
suite "reel":
  test "local references":
    const rows = countRows:
      clip a, f, 4, settings, 0, 7:
        mark first, 0
        mark last, 2
        touch "a","b",first,last,1
    check rows == 3
  test "duplicate":
    check not compiles(block:
      discard countRows:
        clip xY, f, 4, settings
        clip x_y, f, 5, settings)
