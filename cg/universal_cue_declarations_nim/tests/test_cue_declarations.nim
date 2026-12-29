import std/[macros,unittest]
import cue_declarations_lib
macro order(body:untyped):untyped =
  let c=cueTree(body)
  var s=""
  for m in c.marks: s.add m[1].strVal
  newLit(s)
suite "relative declaration order":
  test "forward references":
    let s=order:
      after c, b, 2
      after b, a, 4
      mark a, 2
      drive x, y, c, 1, 0, 2, 1, exclusive
    check s=="abc"
  test "rejected graphs":
    check not compiles(order do:
      after a, b, 1
      after b, a, 1)
    check not compiles(order do:
      mark itemOne, 0
      mark item_one, 1)
    check not compiles(order do:
      mark a, 0
      drive x, y, b, 1, 0, 2, 1, exclusive)
