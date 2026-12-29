# Two-node cycle, no external roots on return. This tests explicit collection.
var destroyed = 0
type
  Node = ref Payload
  Payload = object
    link: Node
proc `=destroy`(x: Payload) =
  inc destroyed
  `=destroy`(x.link)
proc connect() {.noinline.} =
  let a = Node()
  let b = Node()
  a.link = b
  b.link = a
connect()
let before = destroyed
GC_fullCollect()
doAssert destroyed == 2
echo "ORC cycle: destroyed on return ", before, ", after explicit collection ", destroyed
