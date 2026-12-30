## Typed, deliberately small lowering for existing Nim material functions.
## Keep these shaders callable as ordinary Nim, including their CPU tests.
## Included by the hardware renderer. No runtime reflection or source parsing.
import std/[macros,strutils]

proc hitExpr(n:NimNode):string {.compileTime.} =
  case n.kind
  of nnkSym:
    if n.eqIdent("true") or n.eqIdent("false"):return n.strVal
    return "h_" & n.strVal
  of nnkIntLit..nnkInt64Lit:return $n.intVal & ".0"
  of nnkFloatLit..nnkFloat64Lit:return formatFloat(n.floatVal,ffScientific,9)
  of nnkHiddenStdConv,nnkHiddenSubConv,nnkHiddenDeref,nnkConv,nnkPar:
    return hitExpr(n[^1])
  of nnkStmtListExpr:
    for i in 0..<n.len-1:
      if n[i].kind!=nnkEmpty:error("Unexpected hit expression prelude",n[i])
    return hitExpr(n[^1])
  of nnkDotExpr:return hitExpr(n[0]) & "." & (if n[1].eqIdent("varying"):"payload" else:n[1].strVal)
  of nnkBracketExpr:
    let index=if n[1].kind==nnkHiddenStdConv:n[1][^1] else:n[1]
    if index.kind!=nnkIntLit or index.intVal notin 0..2:error("Expected a constant component",n)
    return hitExpr(n[0]) & "[" & $index.intVal & "]"
  of nnkPrefix:
    if not n[0].eqIdent("-"):error("Expected unary minus",n)
    return "(-" & hitExpr(n[1]) & ")"
  of nnkInfix:
    let op=n[0].strVal
    if op notin ["+","-","*","/","<","<=",">",">="]:error("Unknown hit operator",n)
    return "(" & hitExpr(n[1]) & " " & op & " " & hitExpr(n[2]) & ")"
  of nnkIfExpr:
    result=hitExpr(n[^1][0])
    for i in countdown(n.len-2,0):
      result="(" & hitExpr(n[i][0]) & " ? " & hitExpr(n[i][1]) & " : " & result & ")"
  of nnkCall:
    let name=n[0].strVal
    let fn=case name
      of "rawVec3":return hitExpr(n[1])
      of "apply":return "(" & hitExpr(n[1]) & "*" & hitExpr(n[2]) & ")"
      of "arctan2":"atan"
      of "unit":"normalize"
      of "cross":"cross"
      of "ease":"dualEase"
      of "lerp":"mix"
      of "noise3":"hitNoise"
      of "min","max","clamp","dot","sqrt","abs","sin","cos","vec3","irisSample","irisDye":name
      else:error("No hit lowering for " & name,n)
    var args:seq[string]
    for i in 1..<n.len:args.add hitExpr(n[i])
    return fn & "(" & args.join(",") & ")"
  else:error("Unsupported hit expression " & $n.kind,n)

proc hitStmt(n:NimNode):string {.compileTime.} =
  case n.kind
  of nnkStmtList:
    for x in n:result.add hitStmt(x)
  of nnkConstSection:
    # Nim folds scalar constants into their uses. A vector is left as a name.
    for d in n:
      if d[0].getTypeInst.repr=="Vec3":error("Use `let` for a vector in a hit program, not `const`",d)
  of nnkCommentStmt,nnkEmpty,nnkTemplateDef:discard
  of nnkLetSection,nnkVarSection:
    for d in n:
      let typ=case d[0].getTypeInst.repr
        of "Vec3":"vec3"
        of "float","float32","float64":"float"
        else:error("Unknown hit local " & d[0].getTypeInst.repr,d)
      let rhs=if d[2].kind==nnkEmpty:typ & "(0)" else:hitExpr(d[2])
      result.add typ & " " & hitExpr(d[0]) & "=" & rhs & ";\n"
  of nnkAsgn:
    if n[0].eqIdent("result") and n[1].kind==nnkStmtListExpr:
      let body=n[1]
      for i in 0..<body.len-1:result.add hitStmt(body[i])
      result.add "return " & hitExpr(body[^1]) & ";\n"
    else:result.add hitExpr(n[0]) & "=" & hitExpr(n[1]) & ";\n"
  of nnkIfStmt:
    for i,branch in n:
      if i>0:result.add "else "
      if branch.kind==nnkElifBranch:result.add "if (" & hitExpr(branch[0]) & ")"
      result.add "{\n" & hitStmt(branch[^1]) & "}\n"
  of nnkCaseStmt:
    result="switch(" & hitExpr(n[0]) & "){\n"
    for i in 1..<n.len:
      let b=n[i]
      if b.kind!=nnkOfBranch or b.len!=2:error("Expected single enum case",b)
      result.add "case " & $b[0].intVal & ": {\n" & hitStmt(b[1]) & "break;}\n"
    result.add "}\n"
  else:error("Unsupported hit statement " & $n.kind,n)

macro hitBody*(fn:typed):untyped =
  newLit(hitStmt(fn.getImpl.body))

import ./api
template withHitProgram*(base:Finish,callback:untyped,body:static[string]):Finish =
  block:
    var value=base
    when defined(animWithGl):
      func source():string {.nimcall,gcsafe,raises:[].}=body
      value.hitProgram=SurfaceProgram(host:callback,glsl:source)
    value

template fibreFinish*(base:Finish,callback:untyped):Finish =
  base.coated(shader=callback).withHitProgram(callback,hitBody(callback))

template fibreProgram*(callback:untyped):SurfaceProgram =
  ## Preserve the native shader when building a CPU player.
  block:
    when defined(animWithGl):
      func source():string {.nimcall,gcsafe,raises:[].}=hitBody(callback)
      SurfaceProgram(host:callback,glsl:source)
    else:
      SurfaceProgram(host:callback)
