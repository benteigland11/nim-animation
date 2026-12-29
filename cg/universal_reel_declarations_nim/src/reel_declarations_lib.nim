import std/macros

type
  ClipNode* = object
    key*, callback*, count*, settings*, origin*, available*: NimNode
    marks*, contacts*: seq[NimNode]

proc unique(keys: seq[NimNode], key: NimNode) =
  key.expectKind nnkIdent
  for old in keys:
    if old.eqIdent(key): error("Duplicate " & key.strVal & ", first at " & old.lineInfo, key)

proc readClips*(body:NimNode): seq[ClipNode] =
  body.expectKind nnkStmtList
  if body.len==0: error("Empty reel",body)
  var keys: seq[NimNode]
  for n in body:
    if n.kind notin nnkCallKinds or not n[0].eqIdent("clip"):
      error("Expected clip",n)
    let nested = n[^1].kind == nnkStmtList
    let size = n.len - ord(nested)
    if size notin [5,7]: error("Expected id, callback, duration, profile and optional trim pair",n)
    unique(keys,n[1])
    keys.add n[1]
    var c = ClipNode(key:n[1],callback:n[2],count:n[3],settings:n[4])
    if size == 7:
      c.origin = n[5]
      c.available = n[6]
    if nested:
      var names: seq[NimNode]
      for row in n[^1]:
        if row.kind notin nnkCallKinds: error("Expected mark or touch",row)
        if row[0].eqIdent("mark"):
          row.expectLen 3
          unique(names,row[1])
          names.add row[1]
          c.marks.add row
        elif row[0].eqIdent("touch"):
          row.expectLen 6
          for i in 3..4:
            row[i].expectKind nnkIdent
            var found = false
            for name in names:
              if name.eqIdent(row[i]): found = true
            if not found: error("Unknown or forward mark " & row[i].strVal,row[i])
          c.contacts.add row
        else: error("Unknown clip declaration",row)
    result.add c

proc typedCallbacks*(clips:seq[ClipNode], signature:NimNode):NimNode =
  result = newNimNode(nnkBracket)
  for c in clips:
    let local = genSym(nskLet,"callback")
    let target = c.callback
    result.add quote do:
      block:
        let `local`: `signature` = `target`
        `local`
