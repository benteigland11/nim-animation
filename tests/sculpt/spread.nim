## Copies of the program give the same answers as one, in order, and pass their faults on.
import std/[json, jsonutils, os, times, strutils]
import sculpt/[spread, quickread, rows]

type
  Kind = enum plain, odd
  Row = object
    name: string
    kind: Kind
    at: array[3, float32]
    deep: seq[seq[float32]]

let table = (block:
  var t: seq[ref int]
  for i in 0..99: (var r: ref int; new r; r[] = i * i; t.add r)
  t)
proc work(i: int): Row =
  # Uses what was loaded before, references and all.
  Row(name: "n" & $table[i][], kind: Kind(i mod 2), at: [i.float32, -0.0, 0.1], deep: @[@[i.float32], @[], @[1'f32, 2]])

let one = spread(100, work, hands = 1)
for hands in [2, 7, 100, 400]: doAssert spread(100, work, hands = hands) == one
doAssert spread(100, work) == one
doAssert spread(0, work).len == 0
doAssert handsFor(3) in 1..3
putEnv("SCULPT_HANDS", "2")
doAssert handsFor(100) in 1..2
delEnv("SCULPT_HANDS")

# Large answers do not fill a pipe for ever, and stopping early leaves nobody behind.
var seen = 0
for big in inTurn(20, (proc(i: int): seq[uint8] = newSeq[uint8](3_000_000 + i)), hands = 5):
  doAssert big.len == 3_000_000 + seen
  inc seen
  if seen == 9: break

# A copy may still split rows, by itself, and may itself ask for a spread.
let sums = spread(6, (proc(i: int): int =
  var total = 0
  let t = addr total
  acrossRows(1000, proc(first, past: int) = (for k in first..<past: t[] += k * i))
  for q in spread(3, proc(k: int): int = k): total += q
  total), hands = 3)
for i, s in sums: doAssert s == 499500 * i + 3

try:
  discard spread(10, (proc(i: int): int = (if i == 6: raise newException(IOError, "no such take"); i)), hands = 4)
  doAssert false
except ValueError as e: doAssert "At 6" in e.msg and "no such take" in e.msg
doAssertRaises(IOError): discard spread(4, (proc(i: int): int = (if i == 2: quit(3); i)), hands = 4)

# A big file is parsed once, and again when it is written again.
let path = getTempDir() / "sculpt_quickread_test.json"
var rows0: seq[Row]
for i in 0..99: rows0.add one[i]
writeFile(path, $rows0.toJson)
doAssert quickRead(path, seq[Row], least = 10) == rows0
doAssert fileExists(path & ".quick")
doAssert quickRead(path, seq[Row], least = 10) == rows0
let whole = readFile(path & ".quick")
for cut in [0, 5, whole.len div 2, whole.len - 1]:
  writeFile(path & ".quick", whole[0 ..< cut])
  doAssert quickRead(path, seq[Row], least = 10) == rows0
rows0[3].name = "changed"
writeFile(path, $rows0.toJson)
setLastModificationTime(path, getTime() + initDuration(seconds = 5))
doAssert quickRead(path, seq[Row], least = 10)[3].name == "changed"
removeFile path
removeFile path & ".quick"
echo "PASS spread"
