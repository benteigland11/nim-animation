## One scalar expression tree, two lowerings. Reject unsupported operations at
## the source line instead of baking a different material on the other device.
# Included by surface.nim to share the procedural noise primitives.
import std/[strutils,tables]

func dualFbm3*(p: Vec3): float32 {.inline, raises: [].} =
  ## 4-octave fractional Brownian motion in `[-1, 1]`, matching GLSL `dualFbm3`.
  const off = vec3(13.7'f32, -9.2'f32, 5.3'f32)
  let p1 = p * 2.03'f32 + off
  let p2 = p1 * 2.03'f32 + off
  let p3 = p2 * 2.03'f32 + off
  (valueNoise3(p, 0'u32) +
   valueNoise3(p1, 101'u32) * 0.5'f32 +
   valueNoise3(p2, 202'u32) * 0.25'f32 +
   valueNoise3(p3, 303'u32) * 0.125'f32) * (1'f32 / 1.875'f32)

func dualFbm2*(p: Vec3): float32 {.inline, raises: [].} =
  ## 2-octave fractional Brownian motion in `[-1, 1]`, matching GLSL `dualFbm2`.
  const off = vec3(13.7'f32, -9.2'f32, 5.3'f32)
  (valueNoise3(p, 0'u32) + valueNoise3(p * 2.03'f32 + off, 101'u32) * 0.5'f32) * (1'f32 / 1.5'f32)

func dualRidged3*(p: Vec3): float32 {.inline, raises: [].} =
  ## 4-octave ridged multifractal in `[0, 1]`, matching GLSL `dualRidged3`.
  const off = vec3(-7.4'f32, 11.9'f32, -3.1'f32)
  let r0 = 1'f32 - abs(valueNoise3(p, 0'u32))
  let p1 = p * 2.1'f32 + off
  let r1 = 1'f32 - abs(valueNoise3(p1, 137'u32))
  let p2 = p1 * 2.1'f32 + off
  let r2 = 1'f32 - abs(valueNoise3(p2, 274'u32))
  let p3 = p2 * 2.1'f32 + off
  let r3 = 1'f32 - abs(valueNoise3(p3, 411'u32))
  (r0 * r0 + r1 * r1 * 0.5'f32 + r2 * r2 * 0.25'f32 + r3 * r3 * 0.125'f32) * (1'f32 / 1.875'f32)

func dualRidged2*(p: Vec3): float32 {.inline, raises: [].} =
  ## 2-octave ridged multifractal in `[0, 1]`, matching GLSL `dualRidged2`.
  const off = vec3(-7.4'f32, 11.9'f32, -3.1'f32)
  let r0 = 1'f32 - abs(valueNoise3(p, 0'u32))
  let r1 = 1'f32 - abs(valueNoise3(p * 2.1'f32 + off, 137'u32))
  (r0 * r0 + r1 * r1 * 0.5'f32) * (1'f32 / 1.5'f32)

func dualVoronoi2*(p: Vec3): float32 {.raises: [].} =
  ## 2D cellular F1 distance in `(p[0], p[1])` on slice `floor(p[2])` (jitter = 0.75,
  ## 9 cells vs 27 in 3D), matching GLSL `dualVoronoi2` bit-for-bit.
  let fx = floor(p[0]); let fy = floor(p[1]); let fz = floor(p[2])
  let ix = int32(fx); let iy = int32(fy); let iz = int32(fz)
  let px = p[0] - fx; let py = p[1] - fy
  var minD2 = 1e9'f32
  for oy in -1'i32..1'i32:
    for ox in -1'i32..1'i32:
      let cx = ix + ox; let cy = iy + oy
      let rx = 0.5'f32 + (hashFloat(cx, cy, iz, 0x11'u32) - 0.5'f32) * 0.75'f32
      let ry = 0.5'f32 + (hashFloat(cx, cy, iz, 0x29'u32) - 0.5'f32) * 0.75'f32
      let dx = float32(ox) + rx - px
      let dy = float32(oy) + ry - py
      let d2 = dx * dx + dy * dy
      if d2 < minD2: minD2 = d2
  clamp(sqrt(max(minD2, 0'f32)), 0'f32, 1'f32)

func dualVoronoi2Cell*(p: Vec3): float32 {.raises: [].} =
  ## Deterministic `[0, 1]` hash of the nearest 2D Voronoi cell (matching `dualVoronoi2`
  ## sites and GLSL `dualVoronoi2Cell` bit-for-bit).
  let fx = floor(p[0]); let fy = floor(p[1]); let fz = floor(p[2])
  let ix = int32(fx); let iy = int32(fy); let iz = int32(fz)
  let px = p[0] - fx; let py = p[1] - fy
  var minD2 = 1e9'f32
  var bestX = ix; var bestY = iy
  for oy in -1'i32..1'i32:
    for ox in -1'i32..1'i32:
      let cx = ix + ox; let cy = iy + oy
      let rx = 0.5'f32 + (hashFloat(cx, cy, iz, 0x11'u32) - 0.5'f32) * 0.75'f32
      let ry = 0.5'f32 + (hashFloat(cx, cy, iz, 0x29'u32) - 0.5'f32) * 0.75'f32
      let dx = float32(ox) + rx - px
      let dy = float32(oy) + ry - py
      let d2 = dx * dx + dy * dy
      if d2 < minD2:
        minD2 = d2
        bestX = cx; bestY = cy
  hashFloat(bestX, bestY, iz, 0x71'u32)

func dualVoronoi3*(p: Vec3): float32 {.raises: [].} =
  ## 3D cellular F1 distance-to-nearest-feature in `[0, 1]` (jitter = 0.75),
  ## matching GLSL `dualVoronoi3` bit-for-bit.
  let fx = floor(p[0]); let fy = floor(p[1]); let fz = floor(p[2])
  let ix = int32(fx); let iy = int32(fy); let iz = int32(fz)
  let px = p[0] - fx; let py = p[1] - fy; let pz = p[2] - fz
  var minD2 = 1e9'f32
  for oz in -1'i32..1'i32:
    for oy in -1'i32..1'i32:
      for ox in -1'i32..1'i32:
        let cx = ix + ox; let cy = iy + oy; let cz = iz + oz
        let rx = 0.5'f32 + (hashFloat(cx, cy, cz, 0x11'u32) - 0.5'f32) * 0.75'f32
        let ry = 0.5'f32 + (hashFloat(cx, cy, cz, 0x29'u32) - 0.5'f32) * 0.75'f32
        let rz = 0.5'f32 + (hashFloat(cx, cy, cz, 0x53'u32) - 0.5'f32) * 0.75'f32
        let dx = float32(ox) + rx - px
        let dy = float32(oy) + ry - py
        let dz = float32(oz) + rz - pz
        let d2 = dx * dx + dy * dy + dz * dz
        if d2 < minD2: minD2 = d2
  clamp(sqrt(max(minD2, 0'f32)), 0'f32, 1'f32)

func dualVoronoiCell*(p: Vec3): float32 {.raises: [].} =
  ## Deterministic `[0, 1]` hash of the nearest 3D Voronoi cell (matching `dualVoronoi3`
  ## sites and GLSL `dualVoronoiCell` bit-for-bit).
  let fx = floor(p[0]); let fy = floor(p[1]); let fz = floor(p[2])
  let ix = int32(fx); let iy = int32(fy); let iz = int32(fz)
  let px = p[0] - fx; let py = p[1] - fy; let pz = p[2] - fz
  var minD2 = 1e9'f32
  var bestX = ix; var bestY = iy; var bestZ = iz
  for oz in -1'i32..1'i32:
    for oy in -1'i32..1'i32:
      for ox in -1'i32..1'i32:
        let cx = ix + ox; let cy = iy + oy; let cz = iz + oz
        let rx = 0.5'f32 + (hashFloat(cx, cy, cz, 0x11'u32) - 0.5'f32) * 0.75'f32
        let ry = 0.5'f32 + (hashFloat(cx, cy, cz, 0x29'u32) - 0.5'f32) * 0.75'f32
        let rz = 0.5'f32 + (hashFloat(cx, cy, cz, 0x53'u32) - 0.5'f32) * 0.75'f32
        let dx = float32(ox) + rx - px
        let dy = float32(oy) + ry - py
        let dz = float32(oz) + rz - pz
        let d2 = dx * dx + dy * dy + dz * dz
        if d2 < minD2:
          minD2 = d2
          bestX = cx; bestY = cy; bestZ = cz
  hashFloat(bestX, bestY, bestZ, 0x71'u32)

func dualFract*(x: float32): float32 {.inline, raises: [].} =
  x - floor(x)

func dualPow*(a, b: float32): float32 {.inline, raises: [].} =
  if a <= 0'f32:
    (if b == 0'f32: 1'f32 else: 0'f32)
  else:
    pow(a, b)

func dualStep*(edge, x: float32): float32 {.inline, raises: [].} =
  if x < edge: 0'f32 else: 1'f32

func dualAtan2*(y, x: float32): float32 {.inline, raises: [].} =
  if y == 0'f32 and x == 0'f32: 0'f32 else: arctan2(y, x)

func dualPlates*(p: Vec3): float32 {.raises: [].} =
  ## Distance to the nearest border between irregular plates about one unit wide,
  ## on the plane `(p[0], p[1])`. `p[2]` picks the pattern. Zero on a border, so it
  ## gives ridges, cracks and joints an even width. Matches GLSL `dualPlates`.
  let ix = int32(floor(p[0])); let iy = int32(floor(p[1])); let own = int32(floor(p[2]))
  let px = p[0] - floor(p[0]); let py = p[1] - floor(p[1])
  template middle(cx, cy: int32): tuple[x, y: float32] =
    (0.5'f32 + (hashFloat(ix + cx, iy + cy, own, 0x35'u32) - 0.5'f32) * 0.86'f32 + float32(cx) - px,
     0.5'f32 + (hashFloat(ix + cx, iy + cy, own, 0x4d'u32) - 0.5'f32) * 0.86'f32 + float32(cy) - py)
  var best = 1e9'f32
  var home: tuple[x, y: float32]
  var hx, hy = 0'i32
  for oy in -1'i32..1'i32:
    for ox in -1'i32..1'i32:
      let r = middle(ox, oy)
      let d2 = r.x * r.x + r.y * r.y
      if d2 < best: (best, home, hx, hy) = (d2, r, ox, oy)
  result = 1e9'f32
  for oy in hy - 2..hy + 2:
    for ox in hx - 2..hx + 2:
      if ox == hx and oy == hy: continue
      let r = middle(ox, oy)
      let ax = r.x - home.x; let ay = r.y - home.y
      let far = max(1e-6'f32, sqrt(ax * ax + ay * ay))
      result = min(result, 0.5'f32 * ((home.x + r.x) * ax + (home.y + r.y) * ay) / far)
  result = clamp(result, 0'f32, 1'f32)

func dualWorldOffsetToLocal*(xf: Affine[World, Local], v: Vec3): Vec3 {.inline, raises: [].} =
  ## Map a world-space tangent offset into local space, falling back to identity
  ## when `xf` is default-initialized (e.g. direct unit-test `ShadingPoint()` calls).
  let c = xf.cols
  let mag2 = c[0][0]*c[0][0] + c[0][1]*c[0][1] + c[0][2]*c[0][2] +
             c[1][0]*c[1][0] + c[1][1]*c[1][1] + c[1][2]*c[1][2] +
             c[2][0]*c[2][0] + c[2][1]*c[2][1] + c[2][2]*c[2][2]
  if mag2 > 1e-12'f32:
    [c[0][0]*v[0] + c[1][0]*v[1] + c[2][0]*v[2],
     c[0][1]*v[0] + c[1][1]*v[1] + c[2][1]*v[2],
     c[0][2]*v[0] + c[1][2]*v[1] + c[2][2]*v[2]]
  else:
    v

func dualPerturbNormal*(n, geoN, t, b: Vec3, dhDu, dhDv: float32): Vec3 {.inline, raises: [].} =
  ## Perturb shading normal `n` by height gradients `(dhDu, dhDv)` along tangent basis `(t, b)`,
  ## clamping safely inside the geometric hemisphere (`dot(result, geoN) >= 0.08`).
  let raw = n - t * dhDu - b * dhDv
  let r2 = dot(raw, raw)
  var outN = if r2 > 1e-12'f32: raw * (1'f32 / sqrt(r2)) else: n
  let ng = dot(outN, geoN)
  if ng < 0.08'f32:
    let perp = outN - geoN * ng
    let p2 = dot(perp, perp)
    if p2 < 1e-12'f32:
      outN = geoN
    else:
      const minDot = 0.085'f32
      const sinMax = 0.99638095'f32 # sqrt(1.0 - 0.085^2)
      outN = geoN * minDot + perp * (sinMax / sqrt(p2))
  outN

func dualResolveNormals*(respN, pointN: Normal[World]): tuple[baseN, geoN: Vec3] {.inline, raises: [].} =
  let rn = rawVec3(respN)
  let pn = rawVec3(pointN)
  let hasR = dot(rn, rn) > 1e-12'f32
  let hasP = dot(pn, pn) > 1e-12'f32
  let baseN =
    if hasR: rn * (1'f32 / sqrt(dot(rn, rn)))
    elif hasP: pn * (1'f32 / sqrt(dot(pn, pn)))
    else: vec3(0'f32, 1'f32, 0'f32)
  let geoN =
    if hasP: pn * (1'f32 / sqrt(dot(pn, pn)))
    else: baseN
  (baseN, geoN)

func withSurface*(base:Finish,program:SurfaceProgram):Finish =
  ## Keep the conventional Shader entry point for Embree and CPU probes.
  if program.host==nil or program.glsl==nil:
    raise newException(ValueError,"Incomplete dual surface")
  if base.shader!=nil or base.pigment!=nil or base.dermis!=nil or
     base.transmission!=0:
    raise newException(ValueError,"Dual surfaces require an opaque base without additional callbacks")
  result=base
  result.shader=program.host
  result.program=program

template stackSurface*(under,over:untyped):SurfaceProgram =
  ## Compose two `dualSurface` programs sequentially on both CPU and GPU.
  ## Preserves `independentOfUV`, `readsVarying`, and chained micro-normal relief.
  block:
    proc host(p:ShadingPoint,r:var SurfaceResponse) {.nimcall,gcsafe,raises:[].} =
      under.host(p,r)
      var nextPt=p
      let rn=rawVec3(r.normal)
      if dot(rn,rn)>1e-12'f32:
        nextPt.normal=r.normal
      over.host(nextPt,r)
    func code():string {.nimcall,gcsafe,raises:[].} =
      "{\n" & under.glsl() & "}\n{\n" & over.glsl() & "}\n"
    SurfaceProgram(
      host:host,
      glsl:code,
      independentOfUV:under.independentOfUV and over.independentOfUV,
      readsVarying:under.readsVarying or over.readsVarying,
      writesOpacity:under.writesOpacity or over.writesOpacity,
      writesTissue:under.writesTissue or over.writesTissue,
    )

func withSurface*(base:Finish,program:SurfaceProgram,params:array[4,float32]):Finish =
  ## Attach a `dualSurface` program together with up to 4 custom finite float32 parameters (`param0..param3`).
  result=withSurface(base,program).withParams(params)

type
  Scalar = tuple[host:NimNode,device:string]
  DualLetBinding = object
    key: string
    expr: NimNode
    refs: HashSet[string]

proc dualNodeName(n: NimNode): tuple[ok: bool, name: string] {.compileTime.} =
  case n.kind
  of nnkIdent, nnkSym:
    (true, n.strVal)
  of nnkOpenSymChoice, nnkClosedSymChoice:
    if n.len > 0: (true, n[0].strVal) else: (false, "")
  else:
    (false, "")

proc collectDualIdents(node: NimNode, acc: var HashSet[string]) {.compileTime.} =
  case node.kind
  of nnkIdent, nnkSym:
    acc.incl node.strVal
  of nnkCall, nnkInfix, nnkPrefix:
    for i in 1..<node.len:
      collectDualIdents(node[i], acc)
  else:
    for child in node:
      collectDualIdents(child, acc)

proc lower(n:NimNode,env:Table[string,Scalar]):Scalar {.compileTime.} =
  case n.kind
  of nnkIntLit..nnkInt64Lit,nnkFloatLit..nnkFloat64Lit:
    let x=if n.kind<=nnkInt64Lit:n.intVal.float32 else:n.floatVal.float32
    if classify(x) in {fcNan,fcInf,fcNegInf}:error("Expected a finite float32",n)
    result=(newLit(x),formatFloat(x,ffScientific,9))
  of nnkIdent, nnkSym:
    if n.strVal notin env:error("Unknown dual surface input: " & n.strVal,n)
    result=env[n.strVal]
  of nnkPar:
    if n.len!=1:error("Expected one scalar",n)
    result=lower(n[0],env)
  of nnkPrefix:
    let opInfo = dualNodeName(n[0])
    if not opInfo.ok or opInfo.name != "-":error("Only unary minus is supported",n)
    let x=lower(n[1],env)
    result=(newCall(bindSym"-",x.host),"(-" & x.device & ")")
  of nnkInfix:
    let opInfo = dualNodeName(n[0])
    if not opInfo.ok:error("Unsupported dual arithmetic",n)
    let x=lower(n[1],env)
    let y=lower(n[2],env)
    let op=opInfo.name
    let fn=case op
      of "+":bindSym"+"
      of "-":bindSym"-"
      of "*":bindSym"*"
      of "/":bindSym"/"
      else:error("Unsupported dual arithmetic: " & op,n)
    result=(newCall(fn,x.host,y.host),"(" & x.device & " " & op & " " & y.device & ")")
  of nnkCall:
    let fnInfo = dualNodeName(n[0])
    if not fnInfo.ok:error("Use a supported dual surface function",n)
    let name=fnInfo.name
    var args:seq[NimNode]
    var gl:seq[string]
    for i in 1..<n.len:
      let a=lower(n[i],env)
      args.add a.host
      gl.add a.device
    let arity=case name
      of "sin","cos","exp","abs","sqrt","floor","fract","saturate":1
      of "min","max","pow","step","atan2":2
      of "clamp","ease","smoothstep","mix","noise","fbm","fbm2","ridged","ridged2","voronoi","voronoiCell","voronoi2","voronoi2Cell","plates":3
      else:error("Function has no device lowering: " & name,n)
    if args.len!=arity:error("Wrong number of arguments for " & name,n)
    if name=="noise":
      return (newCall(bindSym"valueNoise3",newCall(bindSym"vec3",args)),
              "valueNoise3(vec3(" & gl.join(",") & "),0u)")
    if name=="fbm":
      return (newCall(bindSym"dualFbm3",newCall(bindSym"vec3",args)),
              "dualFbm3(vec3(" & gl.join(",") & "))")
    if name=="fbm2":
      return (newCall(bindSym"dualFbm2",newCall(bindSym"vec3",args)),
              "dualFbm2(vec3(" & gl.join(",") & "))")
    if name=="ridged":
      return (newCall(bindSym"dualRidged3",newCall(bindSym"vec3",args)),
              "dualRidged3(vec3(" & gl.join(",") & "))")
    if name=="ridged2":
      return (newCall(bindSym"dualRidged2",newCall(bindSym"vec3",args)),
              "dualRidged2(vec3(" & gl.join(",") & "))")
    if name=="voronoi":
      return (newCall(bindSym"dualVoronoi3",newCall(bindSym"vec3",args)),
              "dualVoronoi3(vec3(" & gl.join(",") & "))")
    if name=="voronoiCell":
      return (newCall(bindSym"dualVoronoiCell",newCall(bindSym"vec3",args)),
              "dualVoronoiCell(vec3(" & gl.join(",") & "))")
    if name=="voronoi2":
      return (newCall(bindSym"dualVoronoi2",newCall(bindSym"vec3",args)),
              "dualVoronoi2(vec3(" & gl.join(",") & "))")
    if name=="voronoi2Cell":
      return (newCall(bindSym"dualVoronoi2Cell",newCall(bindSym"vec3",args)),
              "dualVoronoi2Cell(vec3(" & gl.join(",") & "))")
    if name=="plates":
      return (newCall(bindSym"dualPlates",newCall(bindSym"vec3",args)),
              "dualPlates(vec3(" & gl.join(",") & "))")
    if name=="saturate":
      return (newCall(bindSym"saturate",args),
              "clamp(" & gl[0] & ",0.0,1.0)")
    let fn=case name
      of "sin":bindSym"sin"
      of "cos":bindSym"cos"
      of "exp":bindSym"exp"
      of "abs":bindSym"abs"
      of "sqrt":bindSym"sqrt"
      of "floor":bindSym"floor"
      of "fract":bindSym"dualFract"
      of "min":bindSym"min"
      of "max":bindSym"max"
      of "pow":bindSym"dualPow"
      of "step":bindSym"dualStep"
      of "atan2":bindSym"dualAtan2"
      of "clamp":bindSym"clamp"
      of "mix":bindSym"lerp"
      else:bindSym"ease"
    let glName=case name
      of "ease","smoothstep":"dualEase"
      of "pow":"dualPow"
      of "atan2":"dualAtan2"
      else:name
    result=(newCall(fn,args),glName & "(" & gl.join(",") & ")")
  else:error("Unsupported dual surface expression",n)

macro dualSurface*(name,body:untyped):untyped =
  ## Locals and arithmetic use float32 on both targets. Outputs are mutable
  ## scalar channels (including optional `relief = <height in metres>` for
  ## automatic 3-tap finite-difference micro-normal perturbation).
  ## Noise intrinsics: `noise(x,y,z)` in `[-1,1]`, `fbm(x,y,z)` (4-oct) in `[-1,1]`,
  ## `ridged(x,y,z)` (4-oct) in `[0,1]`, `voronoi(x,y,z)` (3D F1) in `[0,1]`,
  ## `plates(a,b,pattern)` distance to the border of plates one unit wide.
  ## Local names are hygienic even for GLSL reserved words.
  if name.kind notin {nnkIdent,nnkSym}:error("Expected a surface name",name)
  let p=genSym(nskParam,"point")
  let s=genSym(nskParam,"response")
  var baseEnv:Table[string,Scalar]
  var outputs:seq[string]
  for i,axis in ["x","y","z"]:
    baseEnv[axis]=(newTree(nnkBracketExpr,newCall(bindSym"rawVec3",newDotExpr(p,ident"local")),newLit(i)),"localP." & axis)
  # World metres for patterns continuous across stationary instances.
  # Use x,y,z instead to keep a finish attached to moving objects.
  for i,axis in ["worldX","worldY","worldZ"]:
    baseEnv[axis]=(newTree(nnkBracketExpr,newCall(bindSym"rawVec3",newDotExpr(p,ident"position")),newLit(i)),"worldP." & ["x","y","z"][i])
  # Per-vertex rest-space `mesh.varying` interpolated across triangles on both CPU & GPU.
  for i,axis in ["varyingX","varyingY","varyingZ"]:
    baseEnv[axis]=(newTree(nnkBracketExpr,newDotExpr(p,ident"varying"),newLit(i)),"varyingP." & ["x","y","z"][i])
  # Shading normal components (world space) for up/down slope masks (moss, dust, snow).
  for i,axis in ["normalX","normalY","normalZ"]:
    baseEnv[axis]=(newTree(nnkBracketExpr,newCall(bindSym"rawVec3",newDotExpr(p,ident"normal")),newLit(i)),"n." & ["x","y","z"][i])
  # Custom typed float parameters from `Finish.params` (param0..param3).
  for i,paramName in ["param0","param1","param2","param3"]:
    baseEnv[paramName]=(newTree(nnkBracketExpr,newDotExpr(p,ident"params"),newLit(i)),"medium.params." & ["x","y","z","w"][i])
  for input in ["u","v","facing","pixelSpan"]:
    baseEnv[input]=(newDotExpr(p,ident(input)),input)
  var env=baseEnv
  for i,channel in ["red","green","blue","emitRed","emitGreen","emitBlue"]:
    let field=if i<3:"dye" else:"emission"
    let buffer=if i<3:"albedo" else:"glow"
    env[channel]=(newTree(nnkBracketExpr,newDotExpr(s,ident(field)),newLit(i mod 3)),buffer & "[" & $(i mod 3) & "]")
    outputs.add channel
  for field in ["roughness","metal","coat","coatRoughness","sheen"]:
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
  var assignsOpacity=false
  var assignsTissue=false
  var letBindings:seq[DualLetBinding]
  var hasRelief=false
  var reliefExpr:NimNode=nil
  var reliefLetCount=0
  let h0Sym=genSym(nskLet,"dualH0")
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
        var refs=initHashSet[string]()
        collectDualIdents(d[2],refs)
        letBindings.add DualLetBinding(key:key,expr:d[2],refs:refs)
    of nnkAsgn:
      if node[0].kind!=nnkIdent:
        error("Expected a writable dual surface channel",node[0])
      let target=node[0].strVal
      if target=="relief":
        if hasRelief:error("Duplicate relief assignment in dual surface",node)
        if "relief" in env:error("Cannot assign relief output after binding local relief",node)
        hasRelief=true
        reliefExpr=node[1]
        reliefLetCount=letBindings.len
        let value=lower(node[1],env)
        native.add newLetStmt(h0Sym,value.host)
        glsl.add "float dualH0 = " & value.device & ";\n"
        env["relief"]=(h0Sym,"dualH0")
        inc writes
      else:
        if target notin outputs:
          error("Expected a writable dual surface channel",node[0])
        if target=="opacity": assignsOpacity=true
        elif target in ["sss","deepRed","deepGreen","deepBlue","shallowRed","shallowGreen","shallowBlue","shareRed","shareGreen","shareBlue"]:
          assignsTissue=true
        let dst=env[target]
        let value=lower(node[1],env)
        native.add newAssignment(dst.host,value.host)
        glsl.add dst.device & " = " & value.device & ";\n"
        inc writes
    else:error("Use scalar let bindings and channel assignments in a dual surface",node)
  if writes==0:error("A dual surface must write a channel",body)
  if hasRelief:
    # Slice only the transitive `let` bindings required by `relief`, rejecting
    # dependencies on mutable surface output channels so the height field is pure.
    var needed=initHashSet[string]()
    collectDualIdents(reliefExpr,needed)
    var keep=newSeq[bool](reliefLetCount)
    for i in countdown(reliefLetCount-1,0):
      if letBindings[i].key in needed:
        keep[i]=true
        for r in letBindings[i].refs:
          needed.incl r
    for ch in outputs:
      if ch in needed:
        error("relief cannot depend on mutable surface channel: " & ch, reliefExpr)
    let wTSym=genSym(nskLet,"dualWT")
    let wBSym=genSym(nskLet,"dualWB")
    let lTSym=genSym(nskLet,"dualLT")
    let lBSym=genSym(nskLet,"dualLB")
    var envT=baseEnv
    var envB=baseEnv
    for i,axis in ["x","y","z"]:
      envT[axis]=(newTree(nnkBracketExpr,lTSym,newLit(i)),"dualLocalT." & axis)
      envB[axis]=(newTree(nnkBracketExpr,lBSym,newLit(i)),"dualLocalB." & axis)
    for i,axis in ["worldX","worldY","worldZ"]:
      let comp=["x","y","z"][i]
      envT[axis]=(newTree(nnkBracketExpr,wTSym,newLit(i)),"dualWorldT." & comp)
      envB[axis]=(newTree(nnkBracketExpr,wBSym,newLit(i)),"dualWorldB." & comp)
    var tapTNative=newStmtList()
    var tapBNative=newStmtList()
    var tapTGlsl=""
    var tapBGlsl=""
    for i in 0..<reliefLetCount:
      if not keep[i]:continue
      let b=letBindings[i]
      let vT=lower(b.expr,envT)
      let symT=genSym(nskLet,b.key & "T")
      let nameT="dualT_s" & $i
      tapTNative.add newLetStmt(symT,vT.host)
      tapTGlsl.add "  float " & nameT & " = " & vT.device & ";\n"
      envT[b.key]=(symT,nameT)
      let vB=lower(b.expr,envB)
      let symB=genSym(nskLet,b.key & "B")
      let nameB="dualB_s" & $i
      tapBNative.add newLetStmt(symB,vB.host)
      tapBGlsl.add "  float " & nameB & " = " & vB.device & ";\n"
      envB[b.key]=(symB,nameB)
    let hTVal=lower(reliefExpr,envT)
    let hBVal=lower(reliefExpr,envB)
    let resolveSym=bindSym"dualResolveNormals"
    let frameFn=bindSym"tangentFrame"
    let offFn=bindSym"dualWorldOffsetToLocal"
    let perturbFn=bindSym"dualPerturbNormal"
    let clampFn=bindSym"clamp"
    let rawFn=bindSym"rawVec3"
    let addFn=bindSym"+"
    let subFn=bindSym"-"
    let mulFn=bindSym"*"
    let divFn=bindSym"/"
    let normType=bindSym"Normal"
    let worldType=bindSym"World"
    let normsSym=genSym(nskLet,"dualNorms")
    let frameSym=genSym(nskLet,"dualFrame")
    let epsSym=genSym(nskLet,"dualEps")
    let hTSym=genSym(nskLet,"dualHT")
    let hBSym=genSym(nskLet,"dualHB")
    let dhDuSym=genSym(nskLet,"dualDhDu")
    let dhDvSym=genSym(nskLet,"dualDhDv")
    let hTHost=hTVal.host
    let hBHost=hBVal.host
    native.add quote do:
      if not `p`.skipRelief:
        let `normsSym` = `resolveSym`(`s`.normal, `p`.normal)
        let `frameSym` = `frameFn`(`normsSym`.baseN)
        let `epsSym` = `clampFn`(`mulFn`(`p`.pixelSpan, 0.125'f32), 0.0008'f32, 0.003'f32)
        let `wTSym` = `addFn`(`rawFn`(`p`.position), `mulFn`(`frameSym`.t, `epsSym`))
        let `wBSym` = `addFn`(`rawFn`(`p`.position), `mulFn`(`frameSym`.b, `epsSym`))
        let `lTSym` = `addFn`(`rawFn`(`p`.local), `offFn`(`p`.worldToLocal, `mulFn`(`frameSym`.t, `epsSym`)))
        let `lBSym` = `addFn`(`rawFn`(`p`.local), `offFn`(`p`.worldToLocal, `mulFn`(`frameSym`.b, `epsSym`)))
        `tapTNative`
        let `hTSym` = `hTHost`
        `tapBNative`
        let `hBSym` = `hBHost`
        let `dhDuSym` = `divFn`(`subFn`(`hTSym`, `h0Sym`), `epsSym`)
        let `dhDvSym` = `divFn`(`subFn`(`hBSym`, `h0Sym`), `epsSym`)
        `s`.normal = `normType`[`worldType`](`perturbFn`(`normsSym`.baseN, `normsSym`.geoN, `frameSym`.t, `frameSym`.b, `dhDuSym`, `dhDvSym`))
    glsl.add "if (doRelief) {\n"
    glsl.add "  vec3 dualAxis = abs(n.x) < 0.9 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);\n"
    glsl.add "  vec3 dualT = normalize(cross(n, dualAxis));\n"
    glsl.add "  vec3 dualB = cross(n, dualT);\n"
    glsl.add "  float dualEps = clamp(pixelSpan * 0.125, 0.0008, 0.003);\n"
    glsl.add "  vec3 dualWorldT = worldP + dualT * dualEps;\n"
    glsl.add "  vec3 dualWorldB = worldP + dualB * dualEps;\n"
    glsl.add "  vec3 dualLocalT = localP + vec3(dot(medium.invCol0.xyz, dualT), dot(medium.invCol1.xyz, dualT), dot(medium.invCol2.xyz, dualT)) * dualEps;\n"
    glsl.add "  vec3 dualLocalB = localP + vec3(dot(medium.invCol0.xyz, dualB), dot(medium.invCol1.xyz, dualB), dot(medium.invCol2.xyz, dualB)) * dualEps;\n"
    glsl.add tapTGlsl
    glsl.add "  float dualHT = " & hTVal.device & ";\n"
    glsl.add tapBGlsl
    glsl.add "  float dualHB = " & hBVal.device & ";\n"
    glsl.add "  float dualDhDu = (dualHT - dualH0) / dualEps;\n"
    glsl.add "  float dualDhDv = (dualHB - dualH0) / dualEps;\n"
    glsl.add "  n = dualPerturbNormal(n, geoN, dualT, dualB, dualDhDu, dualDhDv);\n"
    glsl.add "}\n"
  # Physical or negative cap coordinates need no UNORM packing when neither
  # texture coordinate participates in the lowered program.
  proc readsUV(node:NimNode):bool =
    if node.kind in {nnkIdent,nnkSym} and node.strVal in ["u","v"]:return true
    for child in node:
      if readsUV(child):return true
  proc readsVarying(node:NimNode):bool =
    if node.kind in {nnkIdent,nnkSym} and node.strVal in ["varyingX","varyingY","varyingZ"]:return true
    for child in node:
      if readsVarying(child):return true
  let independent=newLit(not readsUV(body))
  let usesVarying=newLit(readsVarying(body))
  let opLit=newLit(assignsOpacity)
  let tissueLit=newLit(assignsTissue)
  let code=newLit(glsl)
  let shade=genSym(nskProc,"shade")
  let source=genSym(nskFunc,"source")
  result=quote do:
    proc `shade`(`p`:ShadingPoint,`s`:var SurfaceResponse) {.nimcall,gcsafe,noSideEffect,raises:[].} =
      `native`
    func `source`():string {.nimcall,gcsafe,raises:[].} = `code`
    const `name`=SurfaceProgram(host:`shade`,glsl:`source`,independentOfUV:`independent`,readsVarying:`usesVarying`,writesOpacity:`opLit`,writesTissue:`tissueLit`)
