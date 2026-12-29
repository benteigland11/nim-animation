import std/macros
import cue_declarations_lib
macro first(body:untyped):untyped =
  let nodes=cueTree(body)
  newLit(nodes.marks[0][1].strVal)
let key=first:
  after fade, start, 100
  mark start, 0
doAssert key=="start"
