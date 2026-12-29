## Parse and order relative cues without executing user expressions.
import std/macros

type CueTree* = object
  marks*, drives*: seq[NimNode]

func position*(marks:openArray[NimNode], key:NimNode):int =
  key.expectKind nnkIdent
  for i,m in marks:
    if m[1].eqIdent(key): return i
  -1

proc visit(all:seq[NimNode], i:int, state:var seq[int], ordered:var seq[NimNode]) =
  if state[i]==2: return
  let n=all[i]
  state[i]=1
  if n[0].eqIdent("after"):
    let parent=all.position(n[2])
    if parent<0: error("Unresolved mark " & n[2].strVal,n[2])
    if state[parent]==1:
      error("Cyclic mark " & n[2].strVal & " declared at " & all[parent][1].lineInfo,n[2])
    visit(all,parent,state,ordered)
  state[i]=2
  ordered.add n

proc cueTree*(body:NimNode):CueTree =
  ## mark id, time / after id, parent, offset /
  ## drive actor, channel, id, attack, hold, release, weight, mode
  body.expectKind nnkStmtList
  var all:seq[NimNode]
  for n in body:
    if n.kind notin nnkCallKinds or n[0].kind!=nnkIdent: error("Expected cue",n)
    if n[0].eqIdent("mark") or n[0].eqIdent("after"):
      n.expectLen(if n[0].eqIdent("mark"):3 else:4)
      let prev=all.position(n[1])
      if prev>=0: error("Duplicate mark, first at " & all[prev][1].lineInfo,n[1])
      all.add n
    elif n[0].eqIdent("drive"):
      n.expectLen 9
      result.drives.add n
    else: error("Unknown cue " & n[0].strVal,n)
  if all.len==0: error("Missing marks",body)
  var state=newSeq[int](all.len)
  for i in 0..<all.len: visit(all,i,state,result.marks)
  for d in result.drives:
    if result.marks.position(d[3])<0: error("Unresolved drive mark " & d[3].strVal,d[3])
