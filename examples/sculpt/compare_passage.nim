## Check the actual two shooting paths without running a renderer.
import std/sets
import sculpt/breakup
import ./passage, ./detour

proc compare() =
  let a = crossing()
  let b = crossing(alternate)
  doAssert a.ice.fragments == b.ice.fragments
  var initial, changed: HashSet[int]
  for i in 0..<a.ice.fragments:
    doAssert a.ice.fragment(i,Tick(0)) == b.ice.fragment(i,Tick(0))
  for hit in a.ice.strikes: initial.incl hit.piece
  for hit in b.ice.strikes: changed.incl hit.piece
  doAssert initial.len > 0 and changed.len > 0 and initial != changed
  echo "Starting cells ",a.ice.fragments,". Direct contacts ",initial.len," and ",changed.len,
       ". In both sets ",(initial*changed).len,"."
  for p in [0'f32,-3.8'f32]:
    let first = a.bay.at(Tick(334000)).disturbance(0,p)
    let second = b.bay.at(Tick(334000)).disturbance(0,p)
    echo "Foam at x=0, z=",p," m, frame 167  ",first.foam," and ",second.foam
    if p == 0: doAssert first.foam > second.foam
    else: doAssert second.foam > first.foam

when isMainModule: compare()
