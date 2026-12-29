## One scalar expression tree, two lowerings. Reject unsupported operations at
## the source line instead of baking a different material on the other device.
# Included by surface.nim to share the procedural noise primitives.
import std/[strutils,tables]

func withSurface*(base:Finish,program:SurfaceProgram):Finish =
  ## Keep the conventional Shader entry point for Embree and CPU probes.
  if program.host==nil or program.glsl==nil:
    raise newException(ValueError,"Incomplete dual surface")
  if base.shader!=nil or base.pigment!=nil or base.dermis!=nil or
     base.transmission!=0 or base.sheen!=0:
    raise newException(ValueError,"Dual surfaces require an opaque base without additional callbacks or sheen")
  result=base
  result.shader=program.host
  result.program=program

func withSurface*(base:Finish,program:SurfaceProgram,params:array[4,float32]):Finish =
  ## Attach a `dualSurface` program together with up to 4 custom finite float32 parameters (`param0..param3`).
  result=withSurface(base,program).withParams(params)

type Scalar = tuple[host:NimNode,device:string]

proc lower(n:NimNode,env:Table[string,Scalar]):Scalar {.compileTime.} =
  case n.kind
  of nnkIntLit..nnkInt64Lit,nnkFloatLit..nnkFloat64Lit:
    let x=if n.kind<=nnkInt64Lit:n.intVal.float32 else:n.floatVal.float32
    if classify(x) in {fcNan,fcInf,fcNegInf}:error("Expected a finite float32",n)
    result=(newLit(x),formatFloat(x,ffScientific,9))
  of nnkIdent:
    if n.strVal notin env:error("Unknown dual surface input: " & n.strVal,n)
    result=env[n.strVal]
  of nnkPar:
    if n.len!=1:error("Expected one scalar",n)
    result=lower(n[0],env)
  of nnkPrefix:
    if not n[0].eqIdent("-"):error("Only unary minus is supported",n)
    let x=lower(n[1],env)
    result=(newCall(bindSym"-",x.host),"(-" & x.device & ")")
  of nnkInfix:
    let x=lower(n[1],env)
    let y=lower(n[2],env)
    let op=n[0].strVal
    let fn=case op
      of "+":bindSym"+"
      of "-":bindSym"-"
      of "*":bindSym"*"
      of "/":bindSym"/"
      else:error("Unsupported dual arithmetic: " & op,n)
    result=(newCall(fn,x.host,y.host),"(" & x.device & " " & op & " " & y.device & ")")
  of nnkCall:
    if n[0].kind!=nnkIdent:error("Use a supported dual surface function",n)
    let name=n[0].strVal
    var args:seq[NimNode]
    var gl:seq[string]
    for i in 1..<n.len:
      let a=lower(n[i],env)
      args.add a.host
      gl.add a.device
    let arity=case name
      of "sin","cos","exp","abs","sqrt","floor":1
      of "min","max":2
      of "clamp","ease","noise":3
      else:error("Function has no device lowering: " & name,n)
    if args.len!=arity:error("Wrong number of arguments for " & name,n)
    if name=="noise":
      return (newCall(bindSym"valueNoise3",newCall(bindSym"vec3",args)),
              "valueNoise3(vec3(" & gl.join(",") & "),0u)")
    let fn=case name
      of "sin":bindSym"sin"
      of "cos":bindSym"cos"
      of "exp":bindSym"exp"
      of "abs":bindSym"abs"
      of "sqrt":bindSym"sqrt"
      of "floor":bindSym"floor"
      of "min":bindSym"min"
      of "max":bindSym"max"
      of "clamp":bindSym"clamp"
      else:bindSym"ease"
    result=(newCall(fn,args),(if name=="ease":"dualEase" else:name) & "(" & gl.join(",") & ")")
  else:error("Unsupported dual surface expression",n)

macro dualSurface*(name,body:untyped):untyped =
  ## Locals and arithmetic use float32 on both targets. Outputs are mutable
  ## scalar channels. Local names are hygienic even for GLSL reserved words.
  if name.kind notin {nnkIdent,nnkSym}:error("Expected a surface name",name)
  let p=genSym(nskParam,"point")
  let s=genSym(nskParam,"response")
  var env:Table[string,Scalar]
  var outputs:seq[string]
  for i,axis in ["x","y","z"]:
    env[axis]=(newTree(nnkBracketExpr,newCall(bindSym"rawVec3",newDotExpr(p,ident"local")),newLit(i)),"localP." & axis)
  # World metres for patterns continuous across stationary instances.
  # Use x,y,z instead to keep a finish attached to moving objects.
  for i,axis in ["worldX","worldY","worldZ"]:
    env[axis]=(newTree(nnkBracketExpr,newCall(bindSym"rawVec3",newDotExpr(p,ident"position")),newLit(i)),"worldP." & ["x","y","z"][i])
  # Per-vertex rest-space `mesh.varying` interpolated across triangles on both CPU & GPU.
  for i,axis in ["varyingX","varyingY","varyingZ"]:
    env[axis]=(newTree(nnkBracketExpr,newDotExpr(p,ident"varying"),newLit(i)),"varyingP." & ["x","y","z"][i])
  # Custom typed float parameters from `Finish.params` (param0..param3).
  for i,paramName in ["param0","param1","param2","param3"]:
    env[paramName]=(newTree(nnkBracketExpr,newDotExpr(p,ident"params"),newLit(i)),"medium.params." & ["x","y","z","w"][i])
  for input in ["u","v","facing","pixelSpan"]:
    env[input]=(newDotExpr(p,ident(input)),input)
  for i,channel in ["red","green","blue","emitRed","emitGreen","emitBlue"]:
    let field=if i<3:"dye" else:"emission"
    let buffer=if i<3:"albedo" else:"glow"
    env[channel]=(newTree(nnkBracketExpr,newDotExpr(s,ident(field)),newLit(i mod 3)),buffer & "[" & $(i mod 3) & "]")
    outputs.add channel
  for field in ["roughness","metal","coat","coatRoughness"]:
    env[field]=(newDotExpr(s,ident(field)),field)
    outputs.add field
  for (field,lane) in [("sss","coatSheenSss.w"),("opacity","shareOpacity.w"),("sunScatter","shallowSun.w")]:
    env[field]=(newDotExpr(s,ident(field)),"medium." & lane)
    outputs.add field
  for (prefix,field,lane) in [("deep","sssRadius","deepF0"),("shallow","shallowRadius","shallowSun"),
                               ("share","shallowShare","shareOpacity")]:
    for i,suffix in ["Red","Green","Blue"]:
      let channel=prefix & suffix
      env[channel]=(newTree(nnkBracketExpr,newDotExpr(s,ident(field)),newLit(i)),
                    "medium." & lane & "[" & $i & "]")
      outputs.add channel
  var native=newStmtList()
  var glsl=""
  var writes=0
  for node in body:
    case node.kind
    of nnkLetSection:
      for d in node:
        if d.len!=3 or d[0].kind!=nnkIdent or d[1].kind!=nnkEmpty:
          error("Use let name = scalar",d)
        let key=d[0].strVal
        if key in env:error("Duplicate dual surface name: " & key,d)
        let value=lower(d[2],env)
        let sym=genSym(nskLet,key)
        let local="scalar" & $env.len
        native.add newLetStmt(sym,value.host)
        glsl.add "float " & local & " = " & value.device & ";\n"
        env[key]=(sym,local)
    of nnkAsgn:
      if node[0].kind!=nnkIdent or node[0].strVal notin outputs:
        error("Expected a writable dual surface channel",node[0])
      let dst=env[node[0].strVal]
      let value=lower(node[1],env)
      native.add newAssignment(dst.host,value.host)
      glsl.add dst.device & " = " & value.device & ";\n"
      inc writes
    else:error("Use scalar let bindings and channel assignments in a dual surface",node)
  if writes==0:error("A dual surface must write a channel",body)
  # Physical or negative cap coordinates need no UNORM packing when neither
  # texture coordinate participates in the lowered program.
  proc readsUV(node:NimNode):bool =
    if node.kind==nnkIdent and node.strVal in ["u","v"]:return true
    for child in node:
      if readsUV(child):return true
  proc readsVarying(node:NimNode):bool =
    if node.kind==nnkIdent and node.strVal in ["varyingX","varyingY","varyingZ"]:return true
    for child in node:
      if readsVarying(child):return true
  let independent=newLit(not readsUV(body))
  let usesVarying=newLit(readsVarying(body))
  let code=newLit(glsl)
  let shade=genSym(nskProc,"shade")
  let source=genSym(nskFunc,"source")
  result=quote do:
    proc `shade`(`p`:ShadingPoint,`s`:var SurfaceResponse) {.nimcall,gcsafe,raises:[].} =
      `native`
    func `source`():string {.nimcall,gcsafe,raises:[].} = `code`
    const `name`=SurfaceProgram(host:`shade`,glsl:`source`,independentOfUV:`independent`,readsVarying:`usesVarying`)
