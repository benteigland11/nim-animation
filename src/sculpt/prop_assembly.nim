## Declarative Prop & Mechanism Assembly Grammar (`sculpt/prop_assembly`).
##
## Elevates multi-part procedural props, lathed hardware, and articulated mechanisms
## out of imperative `art.put` / `mp.initMouldingSpec` / manual `for k in 0..<N` loops
## into one typed, compile-time checked blueprint DSL:
##
## - **Typed Anchor Graph (`PropAnchors`)**: declares named `socket` / `pivot` mounts
##   once, mounts nested children via `at "socket":`, and returns all sockets to the
##   caller for secondary sub-assemblies, live kinematics, physics, or audio contacts.
## - **Inline Turned Lathe (`latheMesh` & `lathe`)**: declares sharp-crease revolved
##   profiles (`step`, `fillet`, `chamfer`, `ovolo`, `cavetto`, `cymaRecta`,
##   `cymaReversa`, `torus`, `scotia`, `astragal`) directly via Cartograph
##   `cg/modeling_moulding_profile_nim` with optional flutes & twist.
## - **Composable Layouts (`stack`, `ring`, `row`, `mirrorX`, `mirrorZ`, `pivot`)**:
##   automatic axial cursor stacks, radial rings (`cg/modeling_ornament_layout_nim`),
##   linear rows, positive-determinant mirror pairs, articulated pivots, and direct
##   `emit` interop with existing craft helpers (`addBoltRing`, `addKnuckleHinge`, etc.).
import std/[macros, math, sets, strutils]
import ./[api, forms, architecture]
import ../../cg/modeling_moulding_profile_nim/src/moulding_profile_lib as mp
from ../../cg/modeling_moulding_profile_nim/src/moulding_profile_lib import
  initMouldingSpec, addSegment, stepSeg, filletSeg, chamferSeg, ovoloSeg,
  cavettoSeg, cymaRectaSeg, cymaReversaSeg, torusSeg, scotiaSeg, astragalSeg
import ../../cg/modeling_ornament_layout_nim/src/ornament_layout_lib as ol
export api, forms, architecture

type
  PropSocket* = object
    name*: string
    mount*: Mount

  PropAnchors* = object
    root*: Mount
    sockets*: seq[PropSocket]

  StackAxis* = enum
    saX
    saY
    saZ

# ---------------------------------------------------------------------------
# 1. Typed Anchor Graph & Plain Layout Primitives (Testable Without Macros)
# ---------------------------------------------------------------------------
proc initPropAnchors*(origin: Mount): PropAnchors =
  PropAnchors(root: origin, sockets: @[])

proc hasSocket*(a: PropAnchors, name: string): bool =
  for s in a.sockets:
    if s.name == name:
      return true
  false

proc socketNames*(a: PropAnchors): seq[string] =
  result = newSeqOfCap[string](a.sockets.len)
  for s in a.sockets:
    result.add s.name

proc addSocket*(a: var PropAnchors, name: string, m: Mount) =
  if name.len == 0:
    raise newException(ValueError, "Prop socket name cannot be empty")
  if a.hasSocket(name):
    raise newException(ValueError, "Duplicate prop socket `" & name & "`")
  a.sockets.add PropSocket(name: name, mount: m)

proc `[]`*(a: PropAnchors, name: string): Mount =
  for s in a.sockets:
    if s.name == name:
      return s.mount
  raise newException(KeyError,
    "Unknown prop socket `" & name & "` (available: " & a.socketNames.join(", ") & ")")

proc worldPoint*(a: PropAnchors, name: string, localOffset = vec3(0'f32, 0'f32, 0'f32)): Vec3 =
  a[name].worldPoint(localPoint(localOffset[0], localOffset[1], localOffset[2])).rawVec3

proc localize*(a: PropAnchors, name: string, worldPos: Vec3): Vec3 =
  a[name].localize(worldPoint(worldPos[0], worldPos[1], worldPos[2])).rawVec3

proc mergeSockets*(dst: var PropAnchors, prefix: string, child: PropAnchors) =
  for s in child.sockets:
    let fullName = if prefix.len > 0: prefix & "/" & s.name else: s.name
    dst.addSocket(fullName, s.mount)

proc finishPropAnchors*(a: PropAnchors): PropAnchors {.discardable, inline.} =
  a

func stackOffset*(axis: StackAxis, distance: float32): Pose {.inline.} =
  case axis
  of saX: moveBy(distance, 0'f32, 0'f32)
  of saY: moveBy(0'f32, distance, 0'f32)
  of saZ: moveBy(0'f32, 0'f32, distance)

func pivotPose*(pivotAt: Vec3, pitchRad = 0'f32, yawRad = 0'f32, rollRad = 0'f32): Pose =
  ## Rigid rotation around `pivotAt` in the parent frame (leaving children authored
  ## in their closed/rest parent coordinates).
  if not (isFinite(pivotAt) and isFinite(pitchRad) and isFinite(yawRad) and isFinite(rollRad)):
    raise newException(ValueError, "pivotPose expects finite origin and angles")
  moveBy(pivotAt[0], pivotAt[1], pivotAt[2]) *
    yaw(radians(yawRad)) * roll(radians(rollRad)) * pitch(radians(pitchRad)) *
    moveBy(-pivotAt[0], -pivotAt[1], -pivotAt[2])

proc buildRingPoses*(count: int, radius = 0'f32, y = 0'f32, phaseRad = 0'f32,
                     faceOut = true): seq[tuple[pose: Pose, angle: float32, frac: float32]] =
  ## Radial distribution poses in the XZ plane powered by `cg/modeling_ornament_layout_nim`.
  if count < 1 or count > 4096:
    raise newException(ValueError, "ring count must be in 1..4096 (got " & $count & ")")
  if not (isFinite(radius) and isFinite(y) and isFinite(phaseRad)):
    raise newException(ValueError, "ring parameters must be finite")
  let frames = ol.computeRingFrames(radius, count, y, phaseRad)
  result = newSeqOfCap[tuple[pose: Pose, angle: float32, frac: float32]](frames.len)
  for f in frames:
    let base = moveBy(f.pos[0], f.pos[1], f.pos[2])
    let p = if faceOut: base * yaw(radians(f.angleRad)) else: base
    result.add (p, f.angleRad, f.t)

proc buildRowPoses*(count: int, startPt, stopPt: Vec3, alignToPath = false,
                    upDir = vec3(0'f32, 1'f32, 0'f32)): seq[tuple[pose: Pose, frac: float32]] =
  ## Linearly distribute `count` poses from `startPt` to `stopPt`.
  if count < 1 or count > 4096:
    raise newException(ValueError, "row count must be in 1..4096 (got " & $count & ")")
  if not (isFinite(startPt) and isFinite(stopPt) and isFinite(upDir)):
    raise newException(ValueError, "row endpoints must be finite")
  let delta = stopPt - startPt
  let segLen = length(delta)
  var orient = identity[Local, Local]()
  if alignToPath and segLen > 1e-6'f32:
    orient = yaw(radians(arctan2(-delta[2], delta[0])))
  result = newSeqOfCap[tuple[pose: Pose, frac: float32]](count)
  for i in 0..<count:
    let t = if count == 1: 0.5'f32 else: float32(i) / float32(count - 1)
    let pt = startPt + delta * t
    result.add (moveBy(pt[0], pt[1], pt[2]) * orient, t)

proc mirrorMeshX*(mesh: Mesh): Mesh =
  ## True geometric reflection across X = 0 preserving valid outward normals & triangle winding.
  mesh.validate()
  result = Mesh(
    vertices: newSeq[Point[Local]](mesh.vertices.len),
    normals: newSeq[Normal[Local]](mesh.normals.len),
    uv: mesh.uv,
    triangles: newSeq[array[3, int32]](mesh.triangles.len),
    varying: mesh.varying,
    wrapU: mesh.wrapU,
    wrapV: mesh.wrapV,
  )
  for i, v in mesh.vertices:
    let rv = v.rawVec3
    result.vertices[i] = localPoint(-rv[0], rv[1], rv[2])
  for i, n in mesh.normals:
    let rn = n.rawVec3
    result.normals[i] = Normal[Local](vec3(-rn[0], rn[1], rn[2]))
  for i, tri in mesh.triangles:
    result.triangles[i] = [tri[0], tri[2], tri[1]]
  result.validate()

proc latheTurnedMesh*(spec: mp.MouldingSpec, sides = 40, flutes = 0,
                      fluteDepth = 0'f32, fluteStartY = 0'f32,
                      fluteEndY = 1e6'f32, twistRadPerUnit = 0'f32): Mesh =
  ## Revolve a sharp-crease `MouldingSpec` around +Y with optional axial flutes/knurling.
  if spec.segments.len == 0:
    raise newException(ValueError, "lathe profile requires at least one segment")
  if sides < 8 or sides > 512:
    raise newException(ValueError, "lathe sides must be in 8..512 (got " & $sides & ")")
  if flutes < 0 or flutes > 128:
    raise newException(ValueError, "lathe flutes must be in 0..128 (got " & $flutes & ")")
  if not (isFinite(fluteDepth) and fluteDepth >= 0'f32 and
          isFinite(fluteStartY) and isFinite(fluteEndY) and isFinite(twistRadPerUnit)):
    raise newException(ValueError, "lathe flute parameters must be finite and non-negative")
  result = toSculptMesh(mp.revolveFluted(
    mp.sampleProfile(spec),
    sides = sides,
    flutes = flutes,
    fluteDepth = fluteDepth,
    fluteStartY = fluteStartY,
    fluteEndY = fluteEndY,
    twistRadPerUnit = twistRadPerUnit,
    entasisAmp = 0'f32,
  ))

# ---------------------------------------------------------------------------
# 2. Compile-Time AST Helpers
# ---------------------------------------------------------------------------
proc tryPropFloat(n: NimNode): tuple[ok: bool, val: float64] {.compileTime.} =
  case n.kind
  of nnkFloatLit..nnkFloat64Lit: (true, n.floatVal)
  of nnkIntLit..nnkUInt64Lit: (true, float64(n.intVal))
  of nnkPrefix:
    if n.len == 2 and n[0].kind == nnkIdent:
      let inner = tryPropFloat(n[1])
      if inner.ok:
        if n[0].strVal == "-": return (true, -inner.val)
        if n[0].strVal == "+": return (true, inner.val)
    (false, 0.0)
  of nnkDotExpr:
    if n.len == 2 and n[1].kind == nnkIdent:
      let inner = tryPropFloat(n[0])
      if inner.ok:
        case n[1].strVal
        of "mm": return (true, inner.val * 0.001)
        of "cm": return (true, inner.val * 0.01)
        of "m": return (true, inner.val)
        else: discard
    (false, 0.0)
  else: (false, 0.0)

proc checkPropBound(label: string, n: NimNode, lo, hi: float64) {.compileTime.} =
  let c = tryPropFloat(n)
  if c.ok and (c.val < lo or c.val > hi):
    error("Compile-time propAssembly error: `" & label & "` = " & $c.val &
          " outside valid range [" & $lo & " .. " & $hi & "]", n)

proc checkPropPositive(label: string, n: NimNode) {.compileTime.} =
  let c = tryPropFloat(n)
  if c.ok and c.val <= 0.0:
    error("Compile-time propAssembly error: `" & label & "` must be positive (got " & $c.val & ")", n)

proc parseStartPair(n: NimNode): tuple[r, y: NimNode] {.compileTime.} =
  if n.kind in {nnkTupleConstr, nnkPar} and n.len == 2:
    return (n[0], n[1])
  error("Expected `start = (radius, y)` tuple", n)

proc getLatheKw(kwArgs: seq[tuple[k: string, v: NimNode]], key: string): NimNode {.compileTime.} =
  for kv in kwArgs:
    if kv.k == key: return kv.v
  nil

proc checkLatheKws(kwArgs: seq[tuple[k: string, v: NimNode]], cmd: string,
                   allowed: openArray[string], st: NimNode) {.compileTime.} =
  for kv in kwArgs:
    if kv.k notin allowed:
      error("Unknown parameter `" & kv.k & "` for lathe segment `" & cmd & "`", st)

proc buildLatheExpr(startR, startY, sidesN, flutesN, depthN, startYN, endYN, twistN,
                    body: NimNode): NimNode {.compileTime.} =
  if body.kind != nnkStmtList or body.len == 0:
    error("lathe profile body must contain at least one segment", body)

  checkPropBound("sides", sidesN, 8.0, 512.0)
  checkPropBound("flutes", flutesN, 0.0, 128.0)
  checkPropBound("fluteDepth", depthN, 0.0, 10.0)

  var r0 = startR
  var y0 = startY
  var sawStart = false
  var segAdds = newStmtList()
  var segCount = 0
  let specSym = genSym(nskVar, "latheSpec")

  let initSpecFn = bindSym"initMouldingSpec"
  let addSegFn = bindSym"addSegment"
  let stepFn = bindSym"stepSeg"
  let filletFn = bindSym"filletSeg"
  let chamferFn = bindSym"chamferSeg"
  let ovoloFn = bindSym"ovoloSeg"
  let cavettoFn = bindSym"cavettoSeg"
  let cymaRFn = bindSym"cymaRectaSeg"
  let cymaRevFn = bindSym"cymaReversaSeg"
  let torusFn = bindSym"torusSeg"
  let scotiaFn = bindSym"scotiaSeg"
  let astragalFn = bindSym"astragalSeg"

  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind notin {nnkCall, nnkCommand} or st.len < 2 or st[0].kind != nnkIdent:
      error("Expected lathe segment (`start`, `step`, `fillet`, `chamfer`, `ovolo`, `cavetto`, `cymaRecta`, `cymaReversa`, `torus`, `scotia`, `astragal`)", st)
    let cmd = st[0].strVal
    var posArgs: seq[NimNode]
    var kwArgs: seq[tuple[k: string, v: NimNode]]
    for i in 1..<st.len:
      let a = st[i]
      if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
        kwArgs.add (a[0].strVal, a[1])
      else:
        posArgs.add a

    case cmd
    of "start":
      if sawStart: error("Duplicate `start` in lathe profile", st)
      sawStart = true
      checkLatheKws(kwArgs, cmd, ["radius", "outward", "y", "height"], st)
      if posArgs.len == 2:
        r0 = posArgs[0]; y0 = posArgs[1]
      elif posArgs.len == 0:
        let kr = getLatheKw(kwArgs, "radius")
        let ko = getLatheKw(kwArgs, "outward")
        let ky = getLatheKw(kwArgs, "y")
        let kh = getLatheKw(kwArgs, "height")
        if kr != nil: r0 = kr
        elif ko != nil: r0 = ko
        if ky != nil: y0 = ky
        elif kh != nil: y0 = kh
      else:
        error("Expected `start radius, y` or `start radius = ..., y = ...`", st)
    of "step":
      checkLatheKws(kwArgs, cmd, [], st)
      if posArgs.len != 1: error("`step` expects 1 projection argument", st)
      let dr = posArgs[0]
      let addStmt = quote do: `addSegFn`(`specSym`, `stepFn`(float32(`dr`)))
      addStmt.copyLineInfo(st)
      segAdds.add addStmt
      inc segCount
    of "fillet":
      checkLatheKws(kwArgs, cmd, [], st)
      if posArgs.len != 1: error("`fillet` expects 1 height argument", st)
      checkPropPositive("fillet height", posArgs[0])
      let dh = posArgs[0]
      let addStmt = quote do: `addSegFn`(`specSym`, `filletFn`(float32(`dh`)))
      addStmt.copyLineInfo(st)
      segAdds.add addStmt
      inc segCount
    of "chamfer":
      checkLatheKws(kwArgs, cmd, [], st)
      if posArgs.len != 2: error("`chamfer` expects `(dr, dh)` arguments", st)
      let dr = posArgs[0]; let dh = posArgs[1]
      let addStmt = quote do: `addSegFn`(`specSym`, `chamferFn`(float32(`dr`), float32(`dh`)))
      addStmt.copyLineInfo(st)
      segAdds.add addStmt
      inc segCount
    of "ovolo":
      checkLatheKws(kwArgs, cmd, ["steps"], st)
      if posArgs.len != 2: error("`ovolo` expects `(dr, dh [, steps = 8])`", st)
      let dr = posArgs[0]; let dh = posArgs[1]
      let kSteps = getLatheKw(kwArgs, "steps")
      let stepsN = if kSteps != nil: kSteps else: newLit(8)
      let addStmt = quote do: `addSegFn`(`specSym`, `ovoloFn`(float32(`dr`), float32(`dh`), int(`stepsN`)))
      addStmt.copyLineInfo(st)
      segAdds.add addStmt
      inc segCount
    of "cavetto":
      checkLatheKws(kwArgs, cmd, ["steps"], st)
      if posArgs.len != 2: error("`cavetto` expects `(dr, dh [, steps = 8])`", st)
      let dr = posArgs[0]; let dh = posArgs[1]
      let kSteps = getLatheKw(kwArgs, "steps")
      let stepsN = if kSteps != nil: kSteps else: newLit(8)
      let addStmt = quote do: `addSegFn`(`specSym`, `cavettoFn`(float32(`dr`), float32(`dh`), int(`stepsN`)))
      addStmt.copyLineInfo(st)
      segAdds.add addStmt
      inc segCount
    of "cymaRecta":
      checkLatheKws(kwArgs, cmd, ["steps", "amp"], st)
      if posArgs.len != 2: error("`cymaRecta` expects `(dr, dh [, steps = 12, amp = 0.145])`", st)
      let dr = posArgs[0]; let dh = posArgs[1]
      let kSteps = getLatheKw(kwArgs, "steps"); let kAmp = getLatheKw(kwArgs, "amp")
      let stepsN = if kSteps != nil: kSteps else: newLit(12)
      let ampN = if kAmp != nil: kAmp else: newLit(0.145'f32)
      let addStmt = quote do:
        `addSegFn`(`specSym`, `cymaRFn`(float32(`dr`), float32(`dh`), int(`stepsN`), float32(`ampN`)))
      addStmt.copyLineInfo(st)
      segAdds.add addStmt
      inc segCount
    of "cymaReversa":
      checkLatheKws(kwArgs, cmd, ["steps", "amp"], st)
      if posArgs.len != 2: error("`cymaReversa` expects `(dr, dh [, steps = 12, amp = 0.145])`", st)
      let dr = posArgs[0]; let dh = posArgs[1]
      let kSteps = getLatheKw(kwArgs, "steps"); let kAmp = getLatheKw(kwArgs, "amp")
      let stepsN = if kSteps != nil: kSteps else: newLit(12)
      let ampN = if kAmp != nil: kAmp else: newLit(0.145'f32)
      let addStmt = quote do:
        `addSegFn`(`specSym`, `cymaRevFn`(float32(`dr`), float32(`dh`), int(`stepsN`), float32(`ampN`)))
      addStmt.copyLineInfo(st)
      segAdds.add addStmt
      inc segCount
    of "torus":
      checkLatheKws(kwArgs, cmd, ["height", "steps"], st)
      if posArgs.len != 1: error("`torus` expects `(radius [, height = ..., steps = 8])`", st)
      checkPropPositive("torus radius", posArgs[0])
      let rad = posArgs[0]
      let kH = getLatheKw(kwArgs, "height"); let kSteps = getLatheKw(kwArgs, "steps")
      let hN = if kH != nil: kH else: newLit(0.0'f32)
      let stepsN = if kSteps != nil: kSteps else: newLit(8)
      let addStmt = quote do: `addSegFn`(`specSym`, `torusFn`(float32(`rad`), float32(`hN`), int(`stepsN`)))
      addStmt.copyLineInfo(st)
      segAdds.add addStmt
      inc segCount
    of "scotia":
      checkLatheKws(kwArgs, cmd, ["height", "steps"], st)
      if posArgs.len != 1: error("`scotia` expects `(depth [, height = ..., steps = 8])`", st)
      checkPropPositive("scotia depth", posArgs[0])
      let dep = posArgs[0]
      let kH = getLatheKw(kwArgs, "height"); let kSteps = getLatheKw(kwArgs, "steps")
      let hN = if kH != nil: kH else: newLit(0.0'f32)
      let stepsN = if kSteps != nil: kSteps else: newLit(8)
      let addStmt = quote do: `addSegFn`(`specSym`, `scotiaFn`(float32(`dep`), float32(`hN`), int(`stepsN`)))
      addStmt.copyLineInfo(st)
      segAdds.add addStmt
      inc segCount
    of "astragal":
      checkLatheKws(kwArgs, cmd, ["steps"], st)
      if posArgs.len != 1: error("`astragal` expects `(radius [, steps = 8])`", st)
      checkPropPositive("astragal radius", posArgs[0])
      let rad = posArgs[0]
      let kSteps = getLatheKw(kwArgs, "steps")
      let stepsN = if kSteps != nil: kSteps else: newLit(8)
      let addStmt = quote do: `addSegFn`(`specSym`, `astragalFn`(float32(`rad`), int(`stepsN`)))
      addStmt.copyLineInfo(st)
      segAdds.add addStmt
      inc segCount
    else:
      error("Unknown lathe segment `" & cmd & "`", st[0])

  if segCount == 0:
    error("lathe profile must declare at least one geometry segment", body)

  let buildFn = bindSym"latheTurnedMesh"
  result = quote do:
    block:
      var `specSym` = `initSpecFn`(float32(`r0`), float32(`y0`))
      `segAdds`
      `buildFn`(`specSym`, sides = int(`sidesN`), flutes = int(`flutesN`),
                fluteDepth = float32(`depthN`), fluteStartY = float32(`startYN`),
                fluteEndY = float32(`endYN`), twistRadPerUnit = float32(`twistN`))

# ---------------------------------------------------------------------------
# 3. Inline `latheMesh` Expression Macro
# ---------------------------------------------------------------------------
macro latheMesh*(args: varargs[untyped]): untyped =
  ## Compile-time checked inline turned-lathe mesh expression.
  ## Example:
  ##   let cap = latheMesh(start = (0.002, 0.0), sides = 40):
  ##     step 0.034
  ##     fillet 0.020
  ##     chamfer -0.014, 0.018
  ##     step -0.020
  if args.len == 0 or args[^1].kind != nnkStmtList:
    error("latheMesh expects optional keyword options followed by a profile block", args)
  var startR = newLit(0.0'f32)
  var startY = newLit(0.0'f32)
  var sidesN = newLit(40)
  var flutesN = newLit(0)
  var depthN = newLit(0.0'f32)
  var startYN = newLit(0.0'f32)
  var endYN = newLit(1e6'f32)
  var twistN = newLit(0.0'f32)

  for i in 0 ..< args.len - 1:
    let a = args[i]
    if a.kind != nnkExprEqExpr or a[0].kind != nnkIdent:
      error("Expected named option (`start`, `sides`, `flutes`, `fluteDepth`, `fluteStartY`, `fluteEndY`, `twist`) in latheMesh", a)
    case a[0].strVal
    of "start":
      let pair = parseStartPair(a[1])
      startR = pair.r; startY = pair.y
    of "sides": sidesN = a[1]
    of "flutes": flutesN = a[1]
    of "fluteDepth": depthN = a[1]
    of "fluteStartY": startYN = a[1]
    of "fluteEndY": endYN = a[1]
    of "twist": twistN = a[1]
    else:
      error("Unknown latheMesh option `" & a[0].strVal & "`", a[0])

  result = buildLatheExpr(startR, startY, sidesN, flutesN, depthN, startYN, endYN, twistN, args[^1])

# ---------------------------------------------------------------------------
# 4. Unified `propAssembly` Macro (Returns Discardable `PropAnchors`)
# ---------------------------------------------------------------------------
type
  PropExpandCtx = object
    artPtrSym: NimNode
    anchorsSym: NimNode
    declaredSockets: HashSet[string]

proc combineStackPose(basePose: NimNode, inStack: bool,
                      cursorSym, axisSym: NimNode): NimNode {.compileTime.} =
  if not inStack:
    return basePose
  let offFn = bindSym"stackOffset"
  if basePose == nil:
    return quote do: `offFn`(`axisSym`, `cursorSym`)
  quote do: `offFn`(`axisSym`, `cursorSym`) * (`basePose`)

proc trackPropSibling(siblingNames: var HashSet[string], nameNode, site: NimNode) {.compileTime.} =
  if nameNode.kind == nnkStrLit and siblingNames.containsOrIncl(nameNode.strVal):
    error("Duplicate sibling `" & nameNode.strVal & "` in propAssembly", site)

proc expandPropBody(ctx: var PropExpandCtx, body, parentSym: NimNode,
                    inStack: bool, cursorSym, axisSym: NimNode): NimNode {.compileTime.} =
  result = newStmtList()
  var siblingNames = initHashSet[string]()
  let artExpr = newTree(nnkBracketExpr, ctx.artPtrSym)

  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind notin {nnkCall, nnkCommand} or st[0].kind != nnkIdent:
      error("Expected propAssembly directive (`part`, `lathe`, `socket`, `at`, `group`, `pivot`, `stack`, `ring`, `row`, `mirrorX`, `mirrorZ`, `advance`, `emit`)", st)
    let verb = st[0].strVal
    template trackSibling(nameNode: NimNode) =
      trackPropSibling(siblingNames, nameNode, st)

    case verb
    of "advance", "gap":
      if not inStack:
        error("`" & verb & "` can only be used inside a `stack` block", st)
      if st.len != 2:
        error("Expected `" & verb & " <delta>`", st)
      let delta = st[1]
      let adv = quote do: `cursorSym` += float32(`delta`)
      adv.copyLineInfo(st)
      result.add adv

    of "part":
      # part name, mesh, finish [, pose] [, advance = delta]
      var posArgs: seq[NimNode]
      var poseExpr: NimNode = nil
      var advExpr: NimNode = nil
      for i in 1..<st.len:
        let a = st[i]
        if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
          case a[0].strVal
          of "pose": poseExpr = a[1]
          of "advance": advExpr = a[1]
          else: error("Unknown `part` option `" & a[0].strVal & "` (expected `pose` or `advance`)", a[0])
        else:
          posArgs.add a
      if posArgs.len notin [3, 4]:
        error("Expected `part name, mesh, finish [, pose] [, advance = delta]`", st)
      if posArgs.len == 4:
        if poseExpr != nil: error("Specify `pose` either positionally or by keyword, not both", st)
        poseExpr = posArgs[3]
      if advExpr != nil and not inStack:
        error("`advance = ...` is only valid inside a `stack` block", st)
      let nameN = posArgs[0]
      let meshN = posArgs[1]
      let finN = posArgs[2]
      trackSibling(nameN)
      let loc = st.lineInfoObj
      let spanLit = newLit(Span(path: loc.filename.replace('\\', '/').split('/')[^1],
                                line: loc.line.int32, column: int32(loc.column + 1)))
      let fullPose =
        if poseExpr == nil and not inStack:
          quote do: identity[Local, Local]()
        else:
          combineStackPose(poseExpr, inStack, cursorSym, axisSym)
      let putCall = quote do:
        try:
          put(`artExpr`, `parentSym`, `nameN`, `meshN`, `finN`, `fullPose`, `spanLit`)
        except ValueError as issue:
          raise newException(ValueError, `spanLit`.path & "(" & $ `spanLit`.line & "): " & issue.msg)
      putCall.copyLineInfo(st)
      result.add putCall
      if advExpr != nil:
        result.add quote do: `cursorSym` += float32(`advExpr`)

    of "lathe":
      # lathe name, finish [, pose = ...] [, advance = ...] [, start = (r, y), sides = ..., flutes = ...]: <segs>
      if st.len < 4 or st[^1].kind != nnkStmtList:
        error("Expected `lathe name, finish [, options...]: <segments>`", st)
      var posArgs: seq[NimNode]
      var poseExpr: NimNode = nil
      var advExpr: NimNode = nil
      var startR = newLit(0.0'f32)
      var startY = newLit(0.0'f32)
      var sidesN = newLit(40)
      var flutesN = newLit(0)
      var depthN = newLit(0.0'f32)
      var startYN = newLit(0.0'f32)
      var endYN = newLit(1e6'f32)
      var twistN = newLit(0.0'f32)
      for i in 1 ..< st.len - 1:
        let a = st[i]
        if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
          case a[0].strVal
          of "pose": poseExpr = a[1]
          of "advance": advExpr = a[1]
          of "start":
            let pair = parseStartPair(a[1])
            startR = pair.r; startY = pair.y
          of "sides": sidesN = a[1]
          of "flutes": flutesN = a[1]
          of "fluteDepth": depthN = a[1]
          of "fluteStartY": startYN = a[1]
          of "fluteEndY": endYN = a[1]
          of "twist": twistN = a[1]
          else: error("Unknown `lathe` option `" & a[0].strVal & "`", a[0])
        else:
          posArgs.add a
      if posArgs.len notin [2, 3]:
        error("Expected `lathe name, finish [, pose] [, options...]: <segments>`", st)
      if posArgs.len == 3:
        if poseExpr != nil: error("Specify `pose` either positionally or by keyword, not both", st)
        poseExpr = posArgs[2]
      if advExpr != nil and not inStack:
        error("`advance = ...` is only valid inside a `stack` block", st)
      let nameN = posArgs[0]
      let finN = posArgs[1]
      trackSibling(nameN)
      let meshExpr = buildLatheExpr(startR, startY, sidesN, flutesN, depthN, startYN, endYN, twistN, st[^1])
      let loc = st.lineInfoObj
      let spanLit = newLit(Span(path: loc.filename.replace('\\', '/').split('/')[^1],
                                line: loc.line.int32, column: int32(loc.column + 1)))
      let fullPose =
        if poseExpr == nil and not inStack:
          quote do: identity[Local, Local]()
        else:
          combineStackPose(poseExpr, inStack, cursorSym, axisSym)
      let putCall = quote do:
        try:
          put(`artExpr`, `parentSym`, `nameN`, `meshExpr`, `finN`, `fullPose`, `spanLit`)
        except ValueError as issue:
          raise newException(ValueError, `spanLit`.path & "(" & $ `spanLit`.line & "): " & issue.msg)
      putCall.copyLineInfo(st)
      result.add putCall
      if advExpr != nil:
        result.add quote do: `cursorSym` += float32(`advExpr`)

    of "socket":
      # socket name [, pose] [, advance = delta] [: children]
      let hasBody = st[^1].kind == nnkStmtList
      let argEnd = if hasBody: st.len - 1 else: st.len
      var posArgs: seq[NimNode]
      var poseExpr: NimNode = nil
      var advExpr: NimNode = nil
      for i in 1 ..< argEnd:
        let a = st[i]
        if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
          case a[0].strVal
          of "pose": poseExpr = a[1]
          of "advance": advExpr = a[1]
          else: error("Unknown `socket` option `" & a[0].strVal & "`", a[0])
        else:
          posArgs.add a
      if posArgs.len notin [1, 2]:
        error("Expected `socket name [, pose] [, advance = delta]`", st)
      if posArgs.len == 2:
        if poseExpr != nil: error("Specify `pose` either positionally or by keyword, not both", st)
        poseExpr = posArgs[1]
      if advExpr != nil and not inStack:
        error("`advance = ...` is only valid inside a `stack` block", st)
      let nameN = posArgs[0]
      trackSibling(nameN)
      let sockSym = genSym(nskLet, "propSock")
      if nameN.kind == nnkStrLit:
        if ctx.declaredSockets.containsOrIncl(nameN.strVal):
          error("Duplicate socket `" & nameN.strVal & "` in propAssembly", st)
      let fullPose =
        if poseExpr == nil and not inStack:
          quote do: identity[Local, Local]()
        else:
          combineStackPose(poseExpr, inStack, cursorSym, axisSym)
      let anchorsSym = ctx.anchorsSym
      let addSockFn = bindSym"addSocket"
      let declStmt = quote do:
        let `sockSym` = child(`parentSym`, `nameN`, `fullPose`)
        `addSockFn`(`anchorsSym`, `nameN`, `sockSym`)
      declStmt.copyLineInfo(st)
      result.add declStmt
      if hasBody:
        let inner = expandPropBody(ctx, st[^1], sockSym, false, nil, nil)
        result.add inner
      if advExpr != nil:
        result.add quote do: `cursorSym` += float32(`advExpr`)

    of "at":
      # at "socketName": ... OR at someMountExpr: ...
      if st.len != 3 or st[2].kind != nnkStmtList:
        error("Expected `at \"socketName\": ...` or `at mountExpr: ...`", st)
      let target = st[1]
      let anchorsSym = ctx.anchorsSym
      if target.kind == nnkStrLit:
        if target.strVal notin ctx.declaredSockets:
          error("Unknown propAssembly socket `" & target.strVal &
                "` — declare `socket \"" & target.strVal & "\", ...` before `at \"" & target.strVal & "\":`", target)
        let mountSym = genSym(nskLet, "atSockMount")
        let inner = expandPropBody(ctx, st[2], mountSym, false, nil, nil)
        let blk = quote do:
          block:
            let `mountSym` = `anchorsSym`[`target`]
            `inner`
        blk.copyLineInfo(st)
        result.add blk
      else:
        let mountSym = genSym(nskLet, "atMount")
        let inner = expandPropBody(ctx, st[2], mountSym, false, nil, nil)
        let blk = quote do:
          block:
            let `mountSym` = `target`
            `inner`
        blk.copyLineInfo(st)
        result.add blk

    of "group":
      # group name [, pose] [, advance = delta]: ...
      if st.len < 3 or st[^1].kind != nnkStmtList:
        error("Expected `group name [, pose]: ...`", st)
      var posArgs: seq[NimNode]
      var poseExpr: NimNode = nil
      var advExpr: NimNode = nil
      for i in 1 ..< st.len - 1:
        let a = st[i]
        if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
          case a[0].strVal
          of "pose": poseExpr = a[1]
          of "advance": advExpr = a[1]
          else: error("Unknown `group` option `" & a[0].strVal & "`", a[0])
        else:
          posArgs.add a
      if posArgs.len notin [1, 2]:
        error("Expected `group name [, pose]: ...`", st)
      if posArgs.len == 2:
        if poseExpr != nil: error("Specify `pose` either positionally or by keyword, not both", st)
        poseExpr = posArgs[1]
      if advExpr != nil and not inStack:
        error("`advance = ...` is only valid inside a `stack` block", st)
      let nameN = posArgs[0]
      trackSibling(nameN)
      let grpSym = genSym(nskLet, "propGroup")
      let fullPose =
        if poseExpr == nil and not inStack:
          quote do: identity[Local, Local]()
        else:
          combineStackPose(poseExpr, inStack, cursorSym, axisSym)
      let inner = expandPropBody(ctx, st[^1], grpSym, false, nil, nil)
      let blk = quote do:
        block:
          let `grpSym` = child(`parentSym`, `nameN`, `fullPose`)
          `inner`
      blk.copyLineInfo(st)
      result.add blk
      if advExpr != nil:
        result.add quote do: `cursorSym` += float32(`advExpr`)

    of "pivot":
      # pivot name, origin = vec3(...), [pitch = ..., yaw = ..., roll = ...]: ...
      if st.len < 3 or st[^1].kind != nnkStmtList:
        error("Expected `pivot name, origin = vec3(...), [pitch/yaw/roll = ...]: ...`", st)
      var posArgs: seq[NimNode]
      var originExpr: NimNode = nil
      var pitchExpr = newLit(0.0'f32)
      var yawExpr = newLit(0.0'f32)
      var rollExpr = newLit(0.0'f32)
      for i in 1 ..< st.len - 1:
        let a = st[i]
        if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
          case a[0].strVal
          of "origin", "at": originExpr = a[1]
          of "pitch": pitchExpr = a[1]
          of "yaw": yawExpr = a[1]
          of "roll": rollExpr = a[1]
          else: error("Unknown `pivot` option `" & a[0].strVal & "`", a[0])
        else:
          posArgs.add a
      if posArgs.len != 1 or originExpr == nil:
        error("Expected `pivot name, origin = vec3(...), [pitch/yaw/roll = ...]: ...`", st)
      let nameN = posArgs[0]
      trackSibling(nameN)
      let pivSym = genSym(nskLet, "propPivot")
      if nameN.kind == nnkStrLit:
        if ctx.declaredSockets.containsOrIncl(nameN.strVal):
          error("Duplicate socket/pivot `" & nameN.strVal & "` in propAssembly", st)
      let pivFn = bindSym"pivotPose"
      let rawPose = quote do:
        `pivFn`(`originExpr`, pitchRad = float32(`pitchExpr`),
                yawRad = float32(`yawExpr`), rollRad = float32(`rollExpr`))
      let fullPose = combineStackPose(rawPose, inStack, cursorSym, axisSym)
      let anchorsSym = ctx.anchorsSym
      let addSockFn = bindSym"addSocket"
      let inner = expandPropBody(ctx, st[^1], pivSym, false, nil, nil)
      let decl = quote do:
        let `pivSym` = child(`parentSym`, `nameN`, `fullPose`)
        `addSockFn`(`anchorsSym`, `nameN`, `pivSym`)
        block:
          `inner`
      decl.copyLineInfo(st)
      result.add decl

    of "stack":
      # stack name [, start = 0.0, axis = saY, pose = ...]: ...
      if st.len < 3 or st[^1].kind != nnkStmtList:
        error("Expected `stack name [, start = 0.0, axis = saY, pose = ...]: ...`", st)
      var posArgs: seq[NimNode]
      var startExpr = newLit(0.0'f32)
      var axisExpr = bindSym"saY"
      var poseExpr: NimNode = nil
      for i in 1 ..< st.len - 1:
        let a = st[i]
        if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
          case a[0].strVal
          of "start": startExpr = a[1]
          of "axis": axisExpr = a[1]
          of "pose": poseExpr = a[1]
          else: error("Unknown `stack` option `" & a[0].strVal & "`", a[0])
        else:
          posArgs.add a
      if posArgs.len != 1:
        error("Expected `stack name [, start = 0.0, axis = saY, pose = ...]: ...`", st)
      let nameN = posArgs[0]
      trackSibling(nameN)
      let stackMount = genSym(nskLet, "stackMount")
      let newCursor = genSym(nskVar, "stackCursor")
      let newAxis = genSym(nskLet, "stackAxis")
      let fullPose =
        if poseExpr == nil and not inStack:
          quote do: identity[Local, Local]()
        else:
          combineStackPose(poseExpr, inStack, cursorSym, axisSym)
      let inner = expandPropBody(ctx, st[^1], stackMount, true, newCursor, newAxis)
      let blk = quote do:
        block:
          let `stackMount` = child(`parentSym`, `nameN`, `fullPose`)
          let `newAxis` = `axisExpr`
          var `newCursor` = float32(`startExpr`)
          `inner`
      blk.copyLineInfo(st)
      result.add blk

    of "ring":
      # ring name, count = N [, radius = 0.0, y = 0.0, phase = 0.0, faceOut = true]: ...
      if st.len < 3 or st[^1].kind != nnkStmtList:
        error("Expected `ring name, count = N [, radius, y, phase, faceOut]: ...`", st)
      var posArgs: seq[NimNode]
      var countExpr: NimNode = nil
      var radiusExpr = newLit(0.0'f32)
      var yExpr = newLit(0.0'f32)
      var phaseExpr = newLit(0.0'f32)
      var faceOutExpr = newLit(true)
      for i in 1 ..< st.len - 1:
        let a = st[i]
        if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
          case a[0].strVal
          of "count": countExpr = a[1]
          of "radius": radiusExpr = a[1]
          of "y": yExpr = a[1]
          of "phase": phaseExpr = a[1]
          of "faceOut": faceOutExpr = a[1]
          else: error("Unknown `ring` option `" & a[0].strVal & "`", a[0])
        else:
          posArgs.add a
      if posArgs.len == 2 and countExpr == nil:
        countExpr = posArgs[1]
      elif posArgs.len != 1 or countExpr == nil:
        error("Expected `ring name, count = N [, radius, y, phase, faceOut]: ...`", st)
      checkPropBound("ring count", countExpr, 1.0, 4096.0)
      let nameN = posArgs[0]
      trackSibling(nameN)
      let ringFn = bindSym"buildRingPoses"
      let posesSym = genSym(nskLet, "ringPoses")
      let entrySym = genSym(nskForVar, "ringEntry")
      let idxIdent = ident"index"
      let angIdent = ident"angle"
      let fracIdent = ident"frac"
      let slotSym = genSym(nskLet, "ringSlot")
      let inner = expandPropBody(ctx, st[^1], slotSym, false, nil, nil)
      let slotPose = combineStackPose(quote do: `entrySym`.pose, inStack, cursorSym, axisSym)
      let blk = quote do:
        block:
          let `posesSym` = `ringFn`(int(`countExpr`), radius = float32(`radiusExpr`),
                                    y = float32(`yExpr`), phaseRad = float32(`phaseExpr`),
                                    faceOut = bool(`faceOutExpr`))
          for `idxIdent`, `entrySym` in `posesSym`:
            let `angIdent` {.used.} = `entrySym`.angle
            let `fracIdent` {.used.} = `entrySym`.frac
            let `slotSym` = child(`parentSym`, `nameN` & "_" & $ `idxIdent`, `slotPose`)
            `inner`
      blk.copyLineInfo(st)
      result.add blk

    of "row":
      # row name, count = N, start = p0, stop = p1 [, align = false, up = vec3(0,1,0)]: ...
      if st.len < 4 or st[^1].kind != nnkStmtList:
        error("Expected `row name, count = N, start = p0, stop = p1 [, align, up]: ...`", st)
      var posArgs: seq[NimNode]
      var countExpr: NimNode = nil
      var startExpr: NimNode = nil
      var stopExpr: NimNode = nil
      var alignExpr = newLit(false)
      var upExpr = quote do: vec3(0'f32, 1'f32, 0'f32)
      for i in 1 ..< st.len - 1:
        let a = st[i]
        if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
          case a[0].strVal
          of "count": countExpr = a[1]
          of "start": startExpr = a[1]
          of "stop": stopExpr = a[1]
          of "align": alignExpr = a[1]
          of "up": upExpr = a[1]
          else: error("Unknown `row` option `" & a[0].strVal & "`", a[0])
        else:
          posArgs.add a
      if posArgs.len != 1 or countExpr == nil or startExpr == nil or stopExpr == nil:
        error("Expected `row name, count = N, start = p0, stop = p1 [, align, up]: ...`", st)
      checkPropBound("row count", countExpr, 1.0, 4096.0)
      let nameN = posArgs[0]
      trackSibling(nameN)
      let rowFn = bindSym"buildRowPoses"
      let posesSym = genSym(nskLet, "rowPoses")
      let entrySym = genSym(nskForVar, "rowEntry")
      let idxIdent = ident"index"
      let fracIdent = ident"frac"
      let slotSym = genSym(nskLet, "rowSlot")
      let inner = expandPropBody(ctx, st[^1], slotSym, false, nil, nil)
      let slotPose = combineStackPose(quote do: `entrySym`.pose, inStack, cursorSym, axisSym)
      let blk = quote do:
        block:
          let `posesSym` = `rowFn`(int(`countExpr`), `startExpr`, `stopExpr`,
                                   alignToPath = bool(`alignExpr`), upDir = `upExpr`)
          for `idxIdent`, `entrySym` in `posesSym`:
            let `fracIdent` {.used.} = `entrySym`.frac
            let `slotSym` = child(`parentSym`, `nameN` & "_" & $ `idxIdent`, `slotPose`)
            `inner`
      blk.copyLineInfo(st)
      result.add blk

    of "mirrorX", "mirrorZ":
      # mirrorX name [, offset = vec3(...), flipYaw = false]: ...
      if st.len < 3 or st[^1].kind != nnkStmtList:
        error("Expected `" & verb & " name [, offset = vec3(...), flipYaw = false]: ...`", st)
      var posArgs: seq[NimNode]
      var offsetExpr = quote do: vec3(0'f32, 0'f32, 0'f32)
      var flipYawExpr = newLit(false)
      for i in 1 ..< st.len - 1:
        let a = st[i]
        if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
          case a[0].strVal
          of "offset": offsetExpr = a[1]
          of "flipYaw": flipYawExpr = a[1]
          else: error("Unknown `" & verb & "` option `" & a[0].strVal & "`", a[0])
        else:
          posArgs.add a
      if posArgs.len != 1:
        error("Expected `" & verb & " name [, offset = vec3(...), flipYaw = false]: ...`", st)
      let nameN = posArgs[0]
      trackSibling(nameN)
      let offSym = genSym(nskLet, "mirOff")
      let sideIdent = ident"side"
      let tagSym = genSym(nskForVar, "mirTag")
      let slotSym = genSym(nskLet, "mirSlot")
      let rawMirPose =
        if verb == "mirrorX":
          quote do:
            moveBy(`sideIdent` * `offSym`[0], `offSym`[1], `offSym`[2]) *
              (if bool(`flipYawExpr`) and `sideIdent` < 0'f32: yaw(radians(float32(PI))) else: identity[Local, Local]())
        else:
          quote do:
            moveBy(`offSym`[0], `offSym`[1], `sideIdent` * `offSym`[2]) *
              (if bool(`flipYawExpr`) and `sideIdent` < 0'f32: yaw(radians(float32(PI))) else: identity[Local, Local]())
      let slotPose = combineStackPose(rawMirPose, inStack, cursorSym, axisSym)
      let inner = expandPropBody(ctx, st[^1], slotSym, false, nil, nil)
      let blk = quote do:
        block:
          let `offSym` = `offsetExpr`
          for (`sideIdent`, `tagSym`) in [(1'f32, "pos"), (-1'f32, "neg")]:
            let `slotSym` = child(`parentSym`, `nameN` & "_" & `tagSym`, `slotPose`)
            `inner`
      blk.copyLineInfo(st)
      result.add blk

    of "emit":
      # emit [name [, pose] [, advance = delta]]: <nim statements with `art`, `mount`, `anchors`>
      if st.len < 2 or st[^1].kind != nnkStmtList:
        error("Expected `emit [name [, pose] [, advance = delta]]: <statements>`", st)
      var posArgs: seq[NimNode]
      var poseExpr: NimNode = nil
      var advExpr: NimNode = nil
      for i in 1 ..< st.len - 1:
        let a = st[i]
        if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
          case a[0].strVal
          of "pose": poseExpr = a[1]
          of "advance": advExpr = a[1]
          else: error("Unknown `emit` option `" & a[0].strVal & "`", a[0])
        else:
          posArgs.add a
      if posArgs.len > 2:
        error("Expected `emit [name [, pose] [, advance = delta]]: <statements>`", st)
      if posArgs.len == 2:
        if poseExpr != nil: error("Specify `pose` either positionally or by keyword, not both", st)
        poseExpr = posArgs[1]
      if advExpr != nil and not inStack:
        error("`advance = ...` is only valid inside a `stack` block", st)
      let artIdent = ident"art"
      let mountIdent = ident"mount"
      let anchorsIdent = ident"anchors"
      let rawBody = st[^1]
      let anchorsSym = ctx.anchorsSym
      let artPtrSym = ctx.artPtrSym
      let mountSetup =
        if posArgs.len >= 1:
          let nameN = posArgs[0]
          trackSibling(nameN)
          let fullPose =
            if poseExpr == nil and not inStack:
              quote do: identity[Local, Local]()
            else:
              combineStackPose(poseExpr, inStack, cursorSym, axisSym)
          quote do: child(`parentSym`, `nameN`, `fullPose`)
        elif poseExpr != nil or inStack:
          error("Named `emit \"name\", pose:` is required when applying a pose or inside a `stack`", st)
        else:
          parentSym
      let blk = quote do:
        block:
          template `artIdent`(): var Sculpture {.used.} = `artPtrSym`[]
          let `mountIdent` {.used.} = `mountSetup`
          template `anchorsIdent`(): var PropAnchors {.used.} = `anchorsSym`
          `rawBody`
      blk.copyLineInfo(st)
      result.add blk
      if advExpr != nil:
        result.add quote do: `cursorSym` += float32(`advExpr`)

    else:
      error("Unknown propAssembly directive `" & verb & "`", st[0])

macro propAssembly*(art: var Sculpture, origin: Mount, body: untyped): untyped =
  ## Declarative prop & mechanism assembly DSL returning discardable `PropAnchors`.
  ## Directives: `part`, `lathe`, `socket`, `at`, `group`, `pivot`, `stack`, `advance`,
  ## `ring`, `row`, `mirrorX`, `mirrorZ`, and `emit`.
  if body.kind != nnkStmtList or body.len == 0:
    error("propAssembly body cannot be empty", body)
  let artPtrSym = genSym(nskLet, "propArtPtr")
  let originSym = genSym(nskLet, "propOrigin")
  let anchorsSym = genSym(nskVar, "propAnchors")
  var ctx = PropExpandCtx(
    artPtrSym: artPtrSym,
    anchorsSym: anchorsSym,
    declaredSockets: initHashSet[string](),
  )
  let expanded = expandPropBody(ctx, body, originSym, false, nil, nil)
  let initFn = bindSym"initPropAnchors"
  let finishFn = bindSym"finishPropAnchors"
  result = quote do:
    `finishFn`(block:
      let `artPtrSym` = addr(`art`)
      let `originSym` = `origin`
      var `anchorsSym` = `initFn`(`originSym`)
      `expanded`
      `anchorsSym`)
