## Reuse the normal function signature and type checker for a block DSL.
import std/macros

proc directiveCall*(callee,body:NimNode,required,optional:openArray[string],
                    positional:varargs[NimNode]):NimNode =
  ## Keep argument expressions intact. No evaluation or string parsing.
  body.expectKind nnkStmtList
  result=newCall(callee)
  result.copyLineInfo(body)
  for item in positional:result.add item
  var fields:seq[string]
  for group in [@required,@optional]:
    for name in group:
      for known in fields:
        if ident(known).eqIdent(name):error("Repeated directive in schema " & name,body)
      fields.add name
  var seen=newSeq[NimNode](fields.len)
  for line in body:
    if line.kind notin {nnkCall,nnkCommand} or line.len!=2 or line[0].kind!=nnkIdent or
        line[1].kind==nnkStmtList:
      error("Expected a directive and one value",line)
    var slot= -1
    for i,name in fields:
      if line[0].eqIdent(name):slot=i
    if slot<0:error("Unknown directive " & line[0].strVal,line[0])
    if seen[slot]!=nil:
      error("Repeated " & fields[slot] & ", first at " & seen[slot].lineInfo,line)
    seen[slot]=line
    let arg=nnkExprEqExpr.newTree(line[0],line[1])
    arg.copyLineInfo(line)
    result.add arg
  for i,name in required:
    if seen[i]==nil:error("Missing " & name,body)
