## Compile-time-checked declarative Nim animation DSL & LLM Model-Facing API Index
## (Ticket G5-DSL, SPEC §§2.2, 13).
##
## Owns: src/dsl/
## Lowers cleanly to src/author/api.nim (ShotBuilder) and src/inspection/api.nim (OrderRule).
## Stdlib-only, zero GL dependencies, zero shared mutable globals.

import std/[json, macros, math, os, strutils, tables]
import ../../contracts/v1
import ../author/api as authorApi
import ../math/api as mathApi
import ../clock/api as clockApi
import ../inspection/api as inspectionApi
import ../planner/api as plannerApi

export v1.Id, v1.Tick, v1.Rate, v1.Vec3, v1.Vec4, v1.Local, v1.World, v1.View,
       v1.Point, v1.Direction, v1.Normal, v1.Affine, v1.Span, v1.Severity,
       v1.Issue, v1.Report, v1.Event, v1.Cue, v1.Segment, v1.Attachment,
       v1.Box, v1.Camera, v1.Shot, v1.Plan, v1.Instance, v1.Snapshot
export inspectionApi.OrderRule

const
  DslPackageRoot = parentDir(parentDir(parentDir(currentSourcePath())))

type
  ShotSpec* = object
    shot*: Report[Shot]
    rules*: seq[inspectionApi.OrderRule]

# ---------------------------------------------------------------------------
# Runtime conversion helpers used by lowered DSL code (no implicit converters)
# ---------------------------------------------------------------------------

func dslToVec3*(v: Vec3): Vec3 {.inline.} = v
func dslToVec3*(t: (float32, float32, float32)): Vec3 {.inline.} = [t[0], t[1], t[2]]
func dslToVec3*(p: Point[World]): Vec3 {.inline.} = Vec3(p)
func dslToVec3*(d: Direction[World]): Vec3 {.inline.} = Vec3(d)
func dslToVec3*(d: Direction[Local]): Vec3 {.inline.} = Vec3(d)

func dslToWorldPoint*(p: Point[World]): Point[World] {.inline.} = p
func dslToWorldPoint*(v: Vec3): Point[World] {.inline.} = mathApi.worldPoint(v[0], v[1], v[2])
func dslToWorldPoint*(t: (float32, float32, float32)): Point[World] {.inline.} =
  mathApi.worldPoint(t[0], t[1], t[2])

func dslToWorldDir*(d: Direction[World]): Direction[World] {.inline.} = d
func dslToWorldDir*(v: Vec3): Direction[World] {.inline.} = mathApi.worldDirection(v[0], v[1], v[2])
func dslToWorldDir*(t: (float32, float32, float32)): Direction[World] {.inline.} =
  mathApi.worldDirection(t[0], t[1], t[2])

func dslToLocalOffset*(d: Direction[Local]): Direction[Local] {.inline.} = d
func dslToLocalOffset*(v: Vec3): Direction[Local] {.inline.} = mathApi.localOffset(v[0], v[1], v[2])
func dslToLocalOffset*(t: (float32, float32, float32)): Direction[Local] {.inline.} =
  mathApi.localOffset(t[0], t[1], t[2])

func dslHasErrors(issues: openArray[Issue]): bool {.inline.} =
  for iss in issues:
    if iss.severity == Severity.error:
      return true
  false

proc verifyShotSpec*(spec: ShotSpec): Report[Plan] =
  ## Resolves `spec.shot` through `plannerApi.resolve` and validates all declared
  ## `expect` ordering rules via `inspectionApi.checkOrderings` (prioritizing TIME003).
  if dslHasErrors(spec.shot.issues):
    return Report[Plan](issues: spec.shot.issues)
  let planRep = plannerApi.resolve(spec.shot.value)
  if dslHasErrors(planRep.issues):
    return planRep
  let orderIssues = inspectionApi.checkOrderings(planRep.value, spec.rules)
  if dslHasErrors(orderIssues):
    return Report[Plan](issues: orderIssues)
  var combined = planRep.issues
  for iss in orderIssues:
    combined.add iss
  Report[Plan](value: planRep.value, issues: inspectionApi.sortIssues(combined))

# ---------------------------------------------------------------------------
# Compile-time AST utilities for declarative shot macros
# ---------------------------------------------------------------------------

proc normalizeSpanPathCT(rawPath: string): string {.compileTime.} =
  if rawPath.len == 0:
    return ""
  let normPath = rawPath.replace('\\', '/')
  let normRoot = DslPackageRoot.replace('\\', '/').strip(leading = false, trailing = true, chars = {'/'})
  let prefix = normRoot & "/"
  if normPath.startsWith(prefix):
    return normPath[prefix.len .. ^1]
  if not rawPath.isAbsolute():
    return normPath
  extractFilename(normPath)

proc spanLiteralNode(node: NimNode): NimNode {.compileTime.} =
  let li = node.lineInfoObj
  let relPath = normalizeSpanPathCT(li.filename)
  let line1 = if li.line > 0: int32(li.line) else: 1'i32
  let col1 = if li.column >= 0: int32(li.column + 1) else: 1'i32
  let spanSym = bindSym("Span")
  nnkObjConstr.newTree(
    spanSym,
    nnkExprColonExpr.newTree(ident("path"), newLit(relPath)),
    nnkExprColonExpr.newTree(ident("line"), newLit(line1)),
    nnkExprColonExpr.newTree(ident("column"), newLit(col1))
  )

proc tryEvalInt64(n: NimNode): tuple[ok: bool, val: int64] {.compileTime.} =
  case n.kind
  of nnkIntLit..nnkInt64Lit:
    (true, n.intVal)
  of nnkUIntLit..nnkUInt64Lit:
    if n.intVal <= high(int64): (true, n.intVal)
    else: (false, 0'i64)
  of nnkPrefix:
    if n.len == 2 and n[0].kind == nnkIdent:
      let inner = tryEvalInt64(n[1])
      if inner.ok:
        if n[0].strVal == "-": return (true, -inner.val)
        if n[0].strVal == "+": return (true, inner.val)
    (false, 0'i64)
  of nnkPar:
    if n.len == 1: tryEvalInt64(n[0]) else: (false, 0'i64)
  else:
    (false, 0'i64)

proc tryEvalFloat(n: NimNode): tuple[ok: bool, val: float64] {.compileTime.} =
  case n.kind
  of nnkIntLit..nnkUInt64Lit:
    (true, float64(n.intVal))
  of nnkFloatLit..nnkFloat128Lit:
    (true, n.floatVal)
  of nnkPrefix:
    if n.len == 2 and n[0].kind == nnkIdent:
      let inner = tryEvalFloat(n[1])
      if inner.ok:
        if n[0].strVal == "-": return (true, -inner.val)
        if n[0].strVal == "+": return (true, inner.val)
    (false, 0.0)
  of nnkPar:
    if n.len == 1: tryEvalFloat(n[0]) else: (false, 0.0)
  else:
    (false, 0.0)

proc tryEvalVec3(n: NimNode): tuple[ok: bool, val: array[3, float64]] {.compileTime.} =
  if n.kind in {nnkTupleConstr, nnkBracket} and n.len == 3:
    let a = tryEvalFloat(n[0])
    let b = tryEvalFloat(n[1])
    let c = tryEvalFloat(n[2])
    if a.ok and b.ok and c.ok:
      return (true, [a.val, b.val, c.val])
  (false, [0.0, 0.0, 0.0])

proc isFiniteCT(x: float64): bool {.compileTime.} =
  classify(x) notin {fcNan, fcInf, fcNegInf}

proc emitVec3Expr(n: NimNode): NimNode {.compileTime.} =
  if n.kind in {nnkTupleConstr, nnkBracket}:
    if n.len != 3:
      error("READ001: 3D vector literal must have exactly 3 components, got " & $n.len, n)
    return nnkBracket.newTree(
      newCall(ident("float32"), n[0]),
      newCall(ident("float32"), n[1]),
      newCall(ident("float32"), n[2])
    )
  newCall(bindSym("dslToVec3"), n)

proc emitWorldPointExpr(n: NimNode): NimNode {.compileTime.} =
  if n.kind in {nnkTupleConstr, nnkBracket}:
    if n.len != 3:
      error("READ001: 3D world point literal must have exactly 3 components, got " & $n.len, n)
    return newCall(
      bindSym("worldPoint"),
      newCall(ident("float32"), n[0]),
      newCall(ident("float32"), n[1]),
      newCall(ident("float32"), n[2])
    )
  newCall(bindSym("dslToWorldPoint"), n)

proc emitWorldDirExpr(n: NimNode): NimNode {.compileTime.} =
  if n.kind in {nnkTupleConstr, nnkBracket}:
    if n.len != 3:
      error("READ001: 3D world direction literal must have exactly 3 components, got " & $n.len, n)
    return newCall(
      bindSym("worldDirection"),
      newCall(ident("float32"), n[0]),
      newCall(ident("float32"), n[1]),
      newCall(ident("float32"), n[2])
    )
  newCall(bindSym("dslToWorldDir"), n)

proc emitLocalOffsetExpr(n: NimNode): NimNode {.compileTime.} =
  if n.kind in {nnkTupleConstr, nnkBracket}:
    if n.len != 3:
      error("READ001: 3D local offset literal must have exactly 3 components, got " & $n.len, n)
    return newCall(
      bindSym("localOffset"),
      newCall(ident("float32"), n[0]),
      newCall(ident("float32"), n[1]),
      newCall(ident("float32"), n[2])
    )
  newCall(bindSym("dslToLocalOffset"), n)

proc extractName(n: NimNode, kindLabel: string): string {.compileTime.} =
  case n.kind
  of nnkIdent, nnkSym:
    result = n.strVal
  of nnkStrLit..nnkTripleStrLit:
    result = n.strVal
  else:
    error("READ001: expected " & kindLabel & " identifier or string literal, got " & $n.kind, n)
  if result.len == 0:
    error("REF001: " & kindLabel & " identifier must not be empty", n)

proc parseRateExpr(fpsNode: NimNode): NimNode {.compileTime.} =
  ## Parses fps = 30, fps = (30000, 1001), or Rate(...) with compile-time range validation.
  let rateSym = bindSym("Rate")
  if fpsNode.kind == nnkTupleConstr and fpsNode.len == 2:
    let nLit = tryEvalInt64(fpsNode[0])
    let dLit = tryEvalInt64(fpsNode[1])
    if nLit.ok and dLit.ok:
      if nLit.val <= 0 or dLit.val <= 0:
        error("TIME002: rational fps numerator and denominator must be positive", fpsNode)
      if nLit.val < dLit.val or nLit.val > 240'i64 * dLit.val:
        error("TIME002: rational fps must be within [1, 240] fps", fpsNode)
    return nnkObjConstr.newTree(
      rateSym,
      nnkExprColonExpr.newTree(ident("num"), newCall(ident("int32"), fpsNode[0])),
      nnkExprColonExpr.newTree(ident("den"), newCall(ident("int32"), fpsNode[1]))
    )
  let fpsLit = tryEvalInt64(fpsNode)
  if fpsLit.ok:
    if fpsLit.val < 1 or fpsLit.val > 240:
      error("TIME002: shot fps " & $fpsLit.val & " is outside supported range [1, 240]", fpsNode)
    return nnkObjConstr.newTree(
      rateSym,
      nnkExprColonExpr.newTree(ident("num"), newLit(int32(fpsLit.val))),
      nnkExprColonExpr.newTree(ident("den"), newLit(1'i32))
    )
  # Assume integer expression or Rate expression
  return nnkObjConstr.newTree(
    rateSym,
    nnkExprColonExpr.newTree(ident("num"), newCall(ident("int32"), fpsNode)),
    nnkExprColonExpr.newTree(ident("den"), newLit(1'i32))
  )

type
  BoxCompileInfo = object
    sym: NimNode
    homeExpr: NimNode

  EventCompileInfo = object
    sym: NimNode
    pred: string
    hasLitFrame: bool
    litFrame: int64

proc compileShotBody(shotNameNode, rateExprNode, framesExprNode, body: NimNode,
                     returnSpec: bool): NimNode {.compileTime.} =
  let framesLit = tryEvalInt64(framesExprNode)
  if framesLit.ok and framesLit.val <= 0:
    error("TIME002: shot frames must be positive, got " & $framesLit.val, framesExprNode)

  let bSym = genSym(nskVar, "shotBuilder")
  let camRepSym = genSym(nskLet, "camRep")
  let rulesSym = genSym(nskVar, "orderRules")

  var hasCamera = false
  var camCallStmt: NimNode = nil
  var setupStmts = newStmtList()
  var boxes = initTable[string, BoxCompileInfo]()
  var events = initTable[string, EventCompileInfo]()
  var pathCursor = initTable[string, NimNode]()

  let initShotSym = bindSym("initShot")
  let boxProcSym = bindSym("box")
  let atWithSpanSym = bindSym("atWithSpan")
  let afterWithSpanSym = bindSym("afterWithSpan")
  let moveProcSym = bindSym("move")
  let attachProcSym = bindSym("attach")
  let finishProcSym = bindSym("finish")
  let makeCameraSym = bindSym("makeCamera")
  let radiansSym = bindSym("radians")
  let metresSym = bindSym("metres")
  let orderRuleSym = bindSym("OrderRule")
  let idSym = bindSym("Id")
  let dslHasErrorsSym = bindSym("dslHasErrors")
  let reportSym = bindSym("Report")
  let shotSym = bindSym("Shot")
  let shotSpecSym = bindSym("ShotSpec")

  proc processStmt(stmt: NimNode) =
    if stmt.kind in {nnkCommentStmt, nnkEmpty, nnkDiscardStmt}:
      return
    if stmt.kind == nnkStmtList:
      for ch in stmt:
        processStmt(ch)
      return

    if stmt.kind notin {nnkCommand, nnkCall} or stmt.len < 2 or stmt[0].kind != nnkIdent:
      error("READ001: unsupported statement in shot DSL (expected camera, box, at, after, move, path, attach, or expect)", stmt)

    let kw = stmt[0].strVal
    case kw
    of "camera":
      if hasCamera:
        error("READ001: duplicate camera declaration in shot", stmt)
      hasCamera = true
      var eyeNode, targetNode, upNode, vfovNode, nearNode, farNode: NimNode = nil
      for i in 1 ..< stmt.len:
        let arg = stmt[i]
        if arg.kind != nnkExprEqExpr or arg[0].kind != nnkIdent:
          error("READ001: camera arguments must be named (eye=, target=, up=, vfov=, near=, far=)", arg)
        case arg[0].strVal
        of "eye": eyeNode = arg[1]
        of "target": targetNode = arg[1]
        of "up": upNode = arg[1]
        of "vfov", "vfovRad": vfovNode = arg[1]
        of "near", "nearM": nearNode = arg[1]
        of "far", "farM": farNode = arg[1]
        else:
          error("READ001: unknown camera parameter '" & arg[0].strVal & "'", arg)

      if eyeNode.isNil: error("READ001: camera requires 'eye = (x, y, z)'", stmt)
      if targetNode.isNil: error("READ001: camera requires 'target = (x, y, z)'", stmt)
      if vfovNode.isNil: error("READ001: camera requires 'vfov = <radians>'", stmt)
      if upNode.isNil:
        upNode = nnkTupleConstr.newTree(newLit(0.0'f32), newLit(1.0'f32), newLit(0.0'f32))
      if nearNode.isNil:
        nearNode = newLit(0.1'f32)
      if farNode.isNil:
        farNode = newLit(40.0'f32)

      # Compile-time literal checks for camera parameters
      let vfovLit = tryEvalFloat(vfovNode)
      if vfovLit.ok:
        if not isFiniteCT(vfovLit.val) or vfovLit.val <= 0.0 or vfovLit.val >= PI:
          error("MATH001: camera vfov must be finite and strictly within (0, pi), got " & $vfovLit.val, vfovNode)
      let nearLit = tryEvalFloat(nearNode)
      let farLit = tryEvalFloat(farNode)
      if nearLit.ok and (not isFiniteCT(nearLit.val) or nearLit.val <= 0.0):
        error("MATH001: camera near clipping distance must be finite and > 0", nearNode)
      if farLit.ok and (not isFiniteCT(farLit.val) or farLit.val <= 0.0):
        error("MATH001: camera far clipping distance must be finite and > 0", farNode)
      if nearLit.ok and farLit.ok and nearLit.val >= farLit.val:
        error("MATH001: camera requires 0 < near < far (got near=" & $nearLit.val & ", far=" & $farLit.val & ")", stmt)

      let eyeLit = tryEvalVec3(eyeNode)
      let tgtLit = tryEvalVec3(targetNode)
      let upLit = tryEvalVec3(upNode)
      if eyeLit.ok and tgtLit.ok:
        let dx = tgtLit.val[0] - eyeLit.val[0]
        let dy = tgtLit.val[1] - eyeLit.val[1]
        let dz = tgtLit.val[2] - eyeLit.val[2]
        let dLen = sqrt(dx*dx + dy*dy + dz*dz)
        if not isFiniteCT(dLen) or dLen <= 1e-9:
          error("MATH001: camera eye and target must not coincide", stmt)
        if upLit.ok:
          let uLen = sqrt(upLit.val[0]*upLit.val[0] + upLit.val[1]*upLit.val[1] + upLit.val[2]*upLit.val[2])
          if not isFiniteCT(uLen) or uLen <= 1e-9:
            error("MATH001: camera up vector must be nonzero", upNode)
          let fx = dx / dLen; let fy = dy / dLen; let fz = dz / dLen
          let ux = upLit.val[0] / uLen; let uy = upLit.val[1] / uLen; let uz = upLit.val[2] / uLen
          let cx = fy * uz - fz * uy
          let cy = fz * ux - fx * uz
          let cz = fx * uy - fy * ux
          if sqrt(cx*cx + cy*cy + cz*cz) <= 1e-6:
            error("MATH001: camera up vector must not be parallel to view direction", upNode)

      camCallStmt = newLetStmt(
        camRepSym,
        newCall(
          makeCameraSym,
          emitWorldPointExpr(eyeNode),
          emitWorldPointExpr(targetNode),
          emitWorldDirExpr(upNode),
          newCall(radiansSym, newCall(ident("float32"), vfovNode)),
          newCall(metresSym, newCall(ident("float32"), nearNode)),
          newCall(metresSym, newCall(ident("float32"), farNode))
        )
      )

    of "box":
      if stmt.len < 5:
        error("READ001: box requires '<name>, at = (...), size = (...), color = (...)'", stmt)
      let boxName = extractName(stmt[1], "box")
      if boxName in boxes:
        error("REF001: duplicate box '" & boxName & "' in shot", stmt[1])
      var homeNode, sizeNode, colorNode: NimNode = nil
      for i in 2 ..< stmt.len:
        let arg = stmt[i]
        if arg.kind != nnkExprEqExpr or arg[0].kind != nnkIdent:
          error("READ001: box arguments must be named (at=, size=, color=)", arg)
        case arg[0].strVal
        of "at", "home": homeNode = arg[1]
        of "size", "extent": sizeNode = arg[1]
        of "color", "albedo": colorNode = arg[1]
        else:
          error("READ001: unknown box parameter '" & arg[0].strVal & "'", arg)
      if homeNode.isNil: error("READ001: box '" & boxName & "' requires 'at = (x, y, z)'", stmt)
      if sizeNode.isNil: error("READ001: box '" & boxName & "' requires 'size = (sx, sy, sz)'", stmt)
      if colorNode.isNil: error("READ001: box '" & boxName & "' requires 'color = (r, g, b)'", stmt)

      let sizeLit = tryEvalVec3(sizeNode)
      if sizeLit.ok:
        for k in 0..2:
          if not isFiniteCT(sizeLit.val[k]) or sizeLit.val[k] <= 0.0:
            error("MATH001: box '" & boxName & "' size components must be finite and > 0", sizeNode)
      let colLit = tryEvalVec3(colorNode)
      if colLit.ok:
        for k in 0..2:
          if not isFiniteCT(colLit.val[k]) or colLit.val[k] < 0.0 or colLit.val[k] > 1.0:
            error("READ001: box '" & boxName & "' color components must be in [0, 1]", colorNode)

      let boxSym = genSym(nskLet, "box_" & boxName)
      let homeExpr = emitWorldPointExpr(homeNode)
      boxes[boxName] = BoxCompileInfo(sym: boxSym, homeExpr: homeExpr)
      pathCursor[boxName] = homeExpr

      setupStmts.add newLetStmt(
        boxSym,
        newCall(boxProcSym, bSym, newLit(boxName), homeExpr, emitVec3Expr(sizeNode), emitVec3Expr(colorNode))
      )

    of "at":
      var evName: string
      var nameNode, frameNode: NimNode
      if stmt.len == 2 and stmt[1].kind in {nnkExprEqExpr, nnkAsgn}:
        nameNode = stmt[1][0]
        frameNode = stmt[1][1]
        evName = extractName(nameNode, "event")
      elif stmt.len == 3:
        nameNode = stmt[1]
        frameNode = stmt[2]
        evName = extractName(nameNode, "event")
      else:
        error("READ001: expected 'at <event> = <frame>'", stmt)

      if evName in events:
        error("REF001: duplicate event '" & evName & "' in shot", nameNode)

      let fLit = tryEvalInt64(frameNode)
      if fLit.ok:
        if fLit.val < 0:
          error("TIME002: event '" & evName & "' frame must be nonnegative, got " & $fLit.val, frameNode)
        if framesLit.ok and fLit.val > framesLit.val:
          error("TIME002: event '" & evName & "' frame " & $fLit.val & " exceeds shot frames " & $framesLit.val, frameNode)

      let evSym = genSym(nskLet, "ev_" & evName)
      events[evName] = EventCompileInfo(
        sym: evSym,
        pred: "",
        hasLitFrame: fLit.ok,
        litFrame: fLit.val
      )
      setupStmts.add newLetStmt(
        evSym,
        newCall(atWithSpanSym, bSym, newLit(evName), newCall(ident("int64"), frameNode), spanLiteralNode(stmt))
      )

    of "after":
      if stmt.len != 2 or stmt[1].kind notin {nnkExprEqExpr, nnkAsgn}:
        error("READ001: expected 'after <event> = <pred> + <delta>'", stmt)
      let nameNode = stmt[1][0]
      let rhs = stmt[1][1]
      let evName = extractName(nameNode, "event")
      if evName in events:
        error("REF001: duplicate event '" & evName & "' in shot", nameNode)

      var predNode, deltaNode: NimNode
      if rhs.kind == nnkInfix and rhs[0].kind == nnkIdent:
        let op = rhs[0].strVal
        if op == "+":
          predNode = rhs[1]
          deltaNode = rhs[2]
        elif op == "-":
          error("TIME002: event '" & evName & "' frame delta must be nonnegative (cannot subtract frames)", rhs)
        else:
          error("READ001: expected '<pred> + <delta>' in after statement", rhs)
      else:
        predNode = rhs
        deltaNode = newLit(0'i64)

      let predName = extractName(predNode, "predecessor event")
      if predName == evName:
        error("TIME001: event '" & evName & "' cannot depend on itself (self-cycle)", predNode)
      if predName notin events:
        error("REF001: undeclared predecessor event '" & predName & "' referenced by '" & evName & "'", predNode)

      let dLit = tryEvalInt64(deltaNode)
      if dLit.ok and dLit.val < 0:
        error("TIME002: event '" & evName & "' frame delta must be nonnegative, got " & $dLit.val, deltaNode)

      let predInfo = events[predName]
      var hasAbs = false
      var absF = 0'i64
      if predInfo.hasLitFrame and dLit.ok:
        hasAbs = true
        absF = predInfo.litFrame + dLit.val
        if framesLit.ok and absF > framesLit.val:
          error("TIME002: event '" & evName & "' resolves to frame " & $absF & ", outside [0, " & $framesLit.val & "]", stmt)

      let evSym = genSym(nskLet, "ev_" & evName)
      events[evName] = EventCompileInfo(
        sym: evSym,
        pred: predName,
        hasLitFrame: hasAbs,
        litFrame: absF
      )
      setupStmts.add newLetStmt(
        evSym,
        newCall(afterWithSpanSym, bSym, newLit(evName), predInfo.sym,
                newCall(ident("int64"), deltaNode), spanLiteralNode(stmt))
      )

    of "move":
      if stmt.len != 4:
        error("READ001: expected 'move <box>, <first> -> <last>, <from> -> <to>'", stmt)
      let boxName = extractName(stmt[1], "box")
      if boxName notin boxes:
        error("REF001: undeclared box '" & boxName & "' in move statement", stmt[1])

      let evSpan = stmt[2]
      if evSpan.kind != nnkInfix or evSpan[0].kind != nnkIdent or evSpan[0].strVal notin ["->", ".."]:
        error("READ001: expected '<first> -> <last>' event interval in move", evSpan)
      let firstName = extractName(evSpan[1], "event")
      let lastName = extractName(evSpan[2], "event")
      if firstName notin events:
        error("REF001: undeclared start event '" & firstName & "' in move on '" & boxName & "'", evSpan[1])
      if lastName notin events:
        error("REF001: undeclared end event '" & lastName & "' in move on '" & boxName & "'", evSpan[2])
      if firstName == lastName:
        error("TIME002: move on '" & boxName & "' cannot have identical start and end event '" & firstName & "'", evSpan)
      let fInfo = events[firstName]
      let lInfo = events[lastName]
      if fInfo.hasLitFrame and lInfo.hasLitFrame and lInfo.litFrame <= fInfo.litFrame:
        error("TIME002: move on '" & boxName & "' has nonpositive interval " & firstName & "(" & $fInfo.litFrame & ") -> " & lastName & "(" & $lInfo.litFrame & ")", evSpan)

      let posSpan = stmt[3]
      if posSpan.kind != nnkInfix or posSpan[0].kind != nnkIdent or posSpan[0].strVal != "->":
        error("READ001: expected '<from> -> <to>' world positions in move", posSpan)

      let fromExpr = emitWorldPointExpr(posSpan[1])
      let toExpr = emitWorldPointExpr(posSpan[2])
      pathCursor[boxName] = toExpr
      setupStmts.add newCall(moveProcSym, bSym, boxes[boxName].sym, fInfo.sym, lInfo.sym, fromExpr, toExpr)

    of "path":
      if stmt.len < 3 or stmt[^1].kind != nnkStmtList:
        error("READ001: expected 'path <box>: <waypoint statements>'", stmt)
      let boxName = extractName(stmt[1], "box")
      if boxName notin boxes:
        error("REF001: undeclared box '" & boxName & "' in path statement", stmt[1])

      # Optional starting waypoint override: `path head, from = (-1, 1.7, 0):`
      for i in 2 ..< stmt.len - 1:
        let opt = stmt[i]
        if opt.kind == nnkExprEqExpr and opt[0].kind == nnkIdent and opt[0].strVal == "from":
          pathCursor[boxName] = emitWorldPointExpr(opt[1])
        else:
          error("READ001: unknown path option (supported: from = (x, y, z))", opt)

      let bodyList = stmt[^1]
      for step in bodyList:
        if step.kind in {nnkCommentStmt, nnkEmpty}:
          continue
        # Supported step forms:
        #   start -> contact at (-1, 0.7, 0)
        #   start -> contact at (-1, 1.7, 0) -> (-1, 0.7, 0)
        #   start -> contact to (-1, 0.7, 0)
        if step.kind != nnkInfix or step[0].kind != nnkIdent or step[0].strVal != "->":
          error("READ001: path step must have form '<first> -> <last> at <dest>' or '<first> -> <last> at <from> -> <to>'", step)
        let firstName = extractName(step[1], "event")
        let rhs = step[2]
        if rhs.kind != nnkCommand or rhs.len != 2 or rhs[1].kind != nnkCommand or
           rhs[1].len != 2 or rhs[1][0].kind != nnkIdent or rhs[1][0].strVal notin ["at", "to"]:
          error("READ001: path step must specify '<last> at <pos>' or '<last> to <pos>'", rhs)
        let lastName = extractName(rhs[0], "event")
        if firstName notin events:
          error("REF001: undeclared start event '" & firstName & "' in path on '" & boxName & "'", step[1])
        if lastName notin events:
          error("REF001: undeclared end event '" & lastName & "' in path on '" & boxName & "'", rhs[0])
        if firstName == lastName:
          error("TIME002: path step on '" & boxName & "' cannot have identical start and end event '" & firstName & "'", step)
        let fInfo = events[firstName]
        let lInfo = events[lastName]
        if fInfo.hasLitFrame and lInfo.hasLitFrame and lInfo.litFrame <= fInfo.litFrame:
          error("TIME002: path step on '" & boxName & "' has nonpositive interval " & firstName & "(" & $fInfo.litFrame & ") -> " & lastName & "(" & $lInfo.litFrame & ")", step)

        let posSpec = rhs[1][1]
        var fromExpr, toExpr: NimNode
        if posSpec.kind == nnkInfix and posSpec[0].kind == nnkIdent and posSpec[0].strVal == "->":
          fromExpr = emitWorldPointExpr(posSpec[1])
          toExpr = emitWorldPointExpr(posSpec[2])
        else:
          fromExpr = pathCursor[boxName]
          toExpr = emitWorldPointExpr(posSpec)
        pathCursor[boxName] = toExpr
        setupStmts.add newCall(moveProcSym, bSym, boxes[boxName].sym, fInfo.sym, lInfo.sym, fromExpr, toExpr)

    of "attach":
      # Syntax: attach <child> to <parent>, <first> .. <last>, offset = (x, y, z)
      if stmt.len < 4:
        error("READ001: expected 'attach <child> to <parent>, <first> .. <last>, offset = (x, y, z)'", stmt)
      let pairNode = stmt[1]
      if pairNode.kind != nnkCommand or pairNode.len != 2 or
         pairNode[1].kind != nnkCommand or pairNode[1].len != 2 or
         pairNode[1][0].kind != nnkIdent or pairNode[1][0].strVal != "to":
        error("READ001: attach must begin with '<child> to <parent>'", pairNode)
      let childName = extractName(pairNode[0], "child box")
      let parentName = extractName(pairNode[1][1], "parent box")
      if childName notin boxes:
        error("REF001: undeclared child box '" & childName & "' in attach statement", pairNode[0])
      if parentName notin boxes:
        error("REF001: undeclared parent box '" & parentName & "' in attach statement", pairNode[1][1])
      if childName == parentName:
        error("BIND001: box '" & childName & "' cannot attach to itself", pairNode)

      let evSpan = stmt[2]
      if evSpan.kind != nnkInfix or evSpan[0].kind != nnkIdent or evSpan[0].strVal notin ["..", "->"]:
        error("READ001: expected '<first> .. <last>' event interval in attach", evSpan)
      let firstName = extractName(evSpan[1], "event")
      let lastName = extractName(evSpan[2], "event")
      if firstName notin events:
        error("REF001: undeclared bind start event '" & firstName & "' in attach", evSpan[1])
      if lastName notin events:
        error("REF001: undeclared bind end event '" & lastName & "' in attach", evSpan[2])
      if firstName == lastName:
        error("TIME002: attach interval cannot have identical start and end event '" & firstName & "'", evSpan)
      let fInfo = events[firstName]
      let lInfo = events[lastName]
      if fInfo.hasLitFrame and lInfo.hasLitFrame and lInfo.litFrame <= fInfo.litFrame:
        error("TIME002: attach interval " & firstName & ".." & lastName & " must be positive", evSpan)

      var offsetNode: NimNode = nil
      for i in 3 ..< stmt.len:
        let arg = stmt[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent and arg[0].strVal == "offset":
          offsetNode = arg[1]
        else:
          error("READ001: expected 'offset = (dx, dy, dz)' in attach", arg)
      if offsetNode.isNil:
        error("READ001: attach requires 'offset = (dx, dy, dz)'", stmt)

      setupStmts.add newCall(
        attachProcSym, bSym, boxes[parentName].sym, boxes[childName].sym,
        fInfo.sym, lInfo.sym, emitLocalOffsetExpr(offsetNode)
      )

    of "expect":
      # Syntax: expect <earlier> < <later>  |  expect <earlier> <= <later> [, delta = N]
      if stmt.len < 2 or stmt[1].kind != nnkInfix or stmt[1][0].kind != nnkIdent:
        error("READ001: expected 'expect <earlier> < <later>' or 'expect <earlier> <= <later>'", stmt)
      let cmpOp = stmt[1][0].strVal
      if cmpOp notin ["<", "<="]:
        error("READ001: expect supports '<' or '<=' event ordering, got '" & cmpOp & "'", stmt[1][0])
      let earlierName = extractName(stmt[1][1], "event")
      let laterName = extractName(stmt[1][2], "event")
      if earlierName notin events:
        error("REF001: undeclared event '" & earlierName & "' in expect statement", stmt[1][1])
      if laterName notin events:
        error("REF001: undeclared event '" & laterName & "' in expect statement", stmt[1][2])
      if earlierName == laterName:
        error("TIME003: expect cannot compare event '" & earlierName & "' with itself", stmt[1])

      var recDelta = -1'i64
      var minGap = if cmpOp == "<": 1'i64 else: 0'i64
      let isStrict = (cmpOp == "<")
      for i in 2 ..< stmt.len:
        let arg = stmt[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let v = tryEvalInt64(arg[1])
          if not v.ok or v.val < 0:
            error("TIME002: expect '" & arg[0].strVal & "' must be a nonnegative integer literal", arg[1])
          case arg[0].strVal
          of "delta": recDelta = v.val
          of "gap": minGap = v.val
          else:
            error("READ001: unknown expect option '" & arg[0].strVal & "' (supported: delta, gap)", arg)
        else:
          error("READ001: expect options must be named (delta=, gap=)", arg)

      if returnSpec:
        let earlierLbl = if earlierName == "locked": "lock" else: earlierName
        var laterLbl = laterName
        if laterLbl.len > 0:
          laterLbl[0] = toUpperAscii(laterLbl[0])
        setupStmts.add newCall(
          ident("add"),
          rulesSym,
          nnkObjConstr.newTree(
            orderRuleSym,
            nnkExprColonExpr.newTree(ident("earlier"), newCall(idSym, newLit(earlierName))),
            nnkExprColonExpr.newTree(ident("later"), newCall(idSym, newLit(laterName))),
            nnkExprColonExpr.newTree(ident("minGapFrames"), newLit(minGap)),
            nnkExprColonExpr.newTree(ident("strict"), newLit(isStrict)),
            nnkExprColonExpr.newTree(ident("recommendedDeltaFrames"), newLit(recDelta)),
            nnkExprColonExpr.newTree(ident("earlierLabel"), newLit(earlierLbl)),
            nnkExprColonExpr.newTree(ident("laterLabel"), newLit(laterLbl))
          )
        )

    else:
      error("READ001: unknown DSL keyword '" & kw & "' (supported: camera, box, at, after, move, path, attach, expect)", stmt[0])

  processStmt(body)

  if not hasCamera:
    error("READ001: shot is missing a required 'camera' declaration", body)

  # Use if/else expression so `shot(...)` works as an expression inside any proc
  let exprBody = newStmtList()
  exprBody.add camCallStmt

  let okBranch = newStmtList()
  okBranch.add newVarStmt(
    bSym,
    newCall(
      initShotSym,
      shotNameNode,
      rateExprNode,
      newCall(ident("int32"), framesExprNode),
      newDotExpr(camRepSym, ident("value"))
    )
  )
  if returnSpec:
    okBranch.add nnkVarSection.newTree(
      nnkIdentDefs.newTree(
        rulesSym,
        nnkBracketExpr.newTree(ident("seq"), orderRuleSym),
        nnkPrefix.newTree(ident("@"), nnkBracket.newTree())
      )
    )
  for s in setupStmts:
    okBranch.add s

  if returnSpec:
    okBranch.add nnkObjConstr.newTree(
      shotSpecSym,
      nnkExprColonExpr.newTree(ident("shot"), newCall(finishProcSym, bSym)),
      nnkExprColonExpr.newTree(ident("rules"), rulesSym)
    )
  else:
    okBranch.add newCall(finishProcSym, bSym)

  let errBranch =
    if returnSpec:
      nnkObjConstr.newTree(
        shotSpecSym,
        nnkExprColonExpr.newTree(
          ident("shot"),
          nnkObjConstr.newTree(
            nnkBracketExpr.newTree(reportSym, shotSym),
            nnkExprColonExpr.newTree(ident("issues"), newDotExpr(camRepSym, ident("issues")))
          )
        ),
        nnkExprColonExpr.newTree(
          ident("rules"),
          nnkPrefix.newTree(ident("@"), nnkBracket.newTree())
        )
      )
    else:
      nnkObjConstr.newTree(
        nnkBracketExpr.newTree(reportSym, shotSym),
        nnkExprColonExpr.newTree(ident("issues"), newDotExpr(camRepSym, ident("issues")))
      )

  exprBody.add nnkIfExpr.newTree(
    nnkElifExpr.newTree(
      newCall(dslHasErrorsSym, newDotExpr(camRepSym, ident("issues"))),
      errBranch
    ),
    nnkElseExpr.newTree(okBranch)
  )

  result = nnkBlockExpr.newTree(newEmptyNode(), exprBody)

proc parseShotHeaderArgs(args: NimNode, defaultName: string): tuple[
    nameNode, rateNode, framesNode, bodyNode: NimNode] {.compileTime.} =
  if args.len < 1 or args[^1].kind != nnkStmtList:
    error("READ001: shot requires a statement block body", args)
  let bodyNode = args[^1]
  var nameNode: NimNode = nil
  var fpsNode: NimNode = newLit(30'i64)
  var framesNode: NimNode = newLit(240'i32)
  var rateExplicit: NimNode = nil

  for i in 0 ..< args.len - 1:
    let a = args[i]
    if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
      case a[0].strVal
      of "name": nameNode = a[1]
      of "fps": fpsNode = a[1]
      of "rate": rateExplicit = a[1]
      of "frames": framesNode = a[1]
      else:
        error("READ001: unknown shot header option '" & a[0].strVal & "' (supported: name, fps, rate, frames)", a)
    elif i == 0 and nameNode.isNil:
      nameNode = a
    else:
      error("READ001: unexpected positional argument in shot header", a)

  if nameNode.isNil:
    if defaultName.len > 0:
      nameNode = newLit(defaultName)
    else:
      error("READ001: shot requires a name (e.g. shot(\"transfer\", fps = 30, frames = 240):)", args)

  let rateNode = if not rateExplicit.isNil: rateExplicit else: parseRateExpr(fpsNode)
  (nameNode, rateNode, framesNode, bodyNode)

# ---------------------------------------------------------------------------
# Public declarative macros: shot, shotSpec, defineShot, defineShotSpec
# ---------------------------------------------------------------------------

macro shot*(args: varargs[untyped]): untyped =
  ## Declarative compile-time-validated shot expression returning `Report[Shot]`.
  ## Example:
  ##   let rep = shot("transfer", fps = 30, frames = 240):
  ##     camera eye = (4, 3.3, 7), target = (0, 1, 0), up = (0, 1, 0), vfov = 0.62, near = 0.1, far = 40
  ##     box cargo, at = (-1, 0.3, 0), size = (0.8, 0.6, 0.6), color = (0.9, 0.3, 0.04)
  ##     at start = 0
  let (nameNode, rateNode, framesNode, bodyNode) = parseShotHeaderArgs(args, "")
  compileShotBody(nameNode, rateNode, framesNode, bodyNode, returnSpec = false)

macro shotSpec*(args: varargs[untyped]): untyped =
  ## Declarative compile-time-validated shot expression returning `ShotSpec`
  ## (carrying both `shot: Report[Shot]` and `rules: seq[OrderRule]` from `expect` statements).
  let (nameNode, rateNode, framesNode, bodyNode) = parseShotHeaderArgs(args, "")
  compileShotBody(nameNode, rateNode, framesNode, bodyNode, returnSpec = true)

proc compileDefineShot(args: NimNode, forceSpec: bool): NimNode {.compileTime.} =
  if args.len < 2 or args[^1].kind != nnkStmtList:
    error("READ001: defineShot requires header arguments and a body block", args)

  let bodyStmt = args[^1]

  # Form 1 (Decorator):
  #   defineShot("transfer", fps = 30, frames = 240):
  #     proc buildTransferDsl*(contactFrame: int64 = 36): Report[Shot] =
  #       ...
  if bodyStmt.len == 1 and bodyStmt[0].kind == nnkProcDef:
    var pdef = bodyStmt[0].copyNimTree()
    var hdrArgs = nnkArgList.newTree()
    for i in 0 ..< args.len - 1:
      hdrArgs.add args[i]
    hdrArgs.add pdef.body
    let procNameStr =
      if pdef.name.kind == nnkPostfix: pdef.name[1].strVal
      elif pdef.name.kind == nnkIdent: pdef.name.strVal
      else: "shot"
    let (nameNode, rateNode, framesNode, innerBody) = parseShotHeaderArgs(hdrArgs, procNameStr)
    let retType = pdef.params[0]
    let wantsSpec = forceSpec or (retType.kind == nnkIdent and retType.strVal == "ShotSpec")
    pdef.body = compileShotBody(nameNode, rateNode, framesNode, innerBody, returnSpec = wantsSpec)
    return pdef

  # Form 2 (Compact parametric signature):
  #   defineShot myShot(contactFrame = 36'i64, cargoAlbedo = [0.9'f32, 0.3'f32, 0.04'f32]),
  #              name = "transfer", fps = 30, frames = 240:
  #     ...
  let sig = args[0]
  if sig.kind notin {nnkCall, nnkIdent}:
    error("READ001: defineShot expects a proc block or 'defineShot procName(param = default, ...), ...:'", sig)

  let procIdent = if sig.kind == nnkCall: sig[0] else: sig
  if procIdent.kind != nnkIdent:
    error("READ001: defineShot proc name must be an identifier", procIdent)

  let reportSym = bindSym("Report")
  let shotSym = bindSym("Shot")
  let shotSpecSym = bindSym("ShotSpec")
  let retNode = if forceSpec: shotSpecSym else: nnkBracketExpr.newTree(reportSym, shotSym)

  var params = nnkFormalParams.newTree(retNode)
  if sig.kind == nnkCall:
    for i in 1 ..< sig.len:
      let p = sig[i]
      if p.kind == nnkExprEqExpr and p[0].kind == nnkIdent:
        params.add nnkIdentDefs.newTree(
          p[0],
          newCall(ident("typeof"), p[1]),
          p[1]
        )
      elif p.kind == nnkExprColonExpr and p[0].kind == nnkIdent:
        params.add nnkIdentDefs.newTree(p[0], p[1], newEmptyNode())
      else:
        error("READ001: defineShot parameters must have form 'param = defaultVal' or 'param: Type'", p)

  var optArgs = nnkArgList.newTree()
  for i in 1 ..< args.len:
    optArgs.add args[i]
  let (nameNode, rateNode, framesNode, innerBody) = parseShotHeaderArgs(optArgs, procIdent.strVal)
  let compiledBody = compileShotBody(nameNode, rateNode, framesNode, innerBody, returnSpec = forceSpec)

  result = nnkProcDef.newTree(
    nnkPostfix.newTree(ident("*"), procIdent),
    newEmptyNode(),
    newEmptyNode(),
    params,
    newEmptyNode(),
    newEmptyNode(),
    compiledBody
  )

macro defineShot*(args: varargs[untyped]): untyped =
  ## Generates a typed parametric Nim proc returning `Report[Shot]` (or `ShotSpec`
  ## when decorating a proc whose return type is `ShotSpec`).
  compileDefineShot(args, forceSpec = false)

macro defineShotSpec*(args: varargs[untyped]): untyped =
  ## Generates a typed parametric Nim proc returning `ShotSpec`.
  compileDefineShot(args, forceSpec = true)

# ---------------------------------------------------------------------------
# Canonical Transfer Shot authored purely with the declarative DSL (SPEC §6)
# ---------------------------------------------------------------------------

defineShot("transfer", fps = 30, frames = 240):
  proc buildTransferDsl*(contactFrame: int64 = 36,
                         cargoAlbedo: Vec3 = [0.9'f32, 0.3'f32, 0.04'f32]): Report[Shot] =
    camera eye = (4, 3.3, 7), target = (0, 1, 0), up = (0, 1, 0), vfov = 0.62, near = 0.1, far = 40
    box cargo, at = (-1, 0.3, 0), size = (0.8, 0.6, 0.6), color = cargoAlbedo
    box floor, at = (0, -0.05, 0), size = (12, 0.1, 12), color = (0.12, 0.15, 0.2)
    box head,  at = (-1, 1.7, 0), size = (0.52, 0.2, 0.46), color = (0.08, 0.55, 0.55)

    at start = 0
    after contact = start + contactFrame
    after locked  = contact + 6
    after lift    = locked + 2
    after high    = lift + 30
    after cross   = high + 10
    after arrive  = cross + 60
    after lower   = arrive + 10
    after land    = lower + 30
    after release = land + 6
    after clear   = release + 6
    after park    = clear + 30

    path head:
      start -> contact at (-1, 0.7, 0)
      lift  -> high    at (-1, 1.7, 0)
      cross -> arrive  at (1, 1.7, 0)
      lower -> land    at (1, 0.7, 0)
      clear -> park    at (1, 1.7, 0)

    attach cargo to head, locked .. release, offset = (0, -0.4, 0)

    expect start < contact
    expect contact <= locked
    expect locked <= lift, delta = 2
    expect land <= release
    expect release <= clear

defineShotSpec("transfer", fps = 30, frames = 240):
  proc buildTransferSpecDsl*(contactFrame: int64 = 36,
                             cargoAlbedo: Vec3 = [0.9'f32, 0.3'f32, 0.04'f32]): ShotSpec =
    camera eye = (4, 3.3, 7), target = (0, 1, 0), up = (0, 1, 0), vfov = 0.62, near = 0.1, far = 40
    box cargo, at = (-1, 0.3, 0), size = (0.8, 0.6, 0.6), color = cargoAlbedo
    box floor, at = (0, -0.05, 0), size = (12, 0.1, 12), color = (0.12, 0.15, 0.2)
    box head,  at = (-1, 1.7, 0), size = (0.52, 0.2, 0.46), color = (0.08, 0.55, 0.55)

    at start = 0
    after contact = start + contactFrame
    after locked  = contact + 6
    after lift    = locked + 2
    after high    = lift + 30
    after cross   = high + 10
    after arrive  = cross + 60
    after lower   = arrive + 10
    after land    = lower + 30
    after release = land + 6
    after clear   = release + 6
    after park    = clear + 30

    path head:
      start -> contact at (-1, 0.7, 0)
      lift  -> high    at (-1, 1.7, 0)
      cross -> arrive  at (1, 1.7, 0)
      lower -> land    at (1, 0.7, 0)
      clear -> park    at (1, 1.7, 0)

    attach cargo to head, locked .. release, offset = (0, -0.4, 0)

    expect start < contact
    expect contact <= locked
    expect locked <= lift, delta = 2
    expect land <= release
    expect release <= clear

# ---------------------------------------------------------------------------
# Compile-time Single-Source-of-Truth LLM Model-Facing API Index (SPEC §13)
# ---------------------------------------------------------------------------

type
  ApiPrimitiveDoc* = object
    name*: string
    module*: string
    signature*: string
    coordinateSpace*: string
    units*: string
    defaults*: string
    allowedDomain*: string
    complexity*: string
    bounds*: string
    dependencies*: string
    editableParameters*: string
    diagnosticCodes*: seq[string]
    validExample*: string
    invalidExample*: string
    localizedRepair*: string

  DiagnosticDoc* = object
    code*: string
    stage*: string
    trigger*: string
    requiredWitness*: string

template typeNameOf(T: typedesc): string =
  $T

const
  ContractTypeIndex*: array[13, tuple[name, nimType, meaning: string]] = [
    ("Id", typeNameOf(Id), "Stable case-sensitive ASCII entity/event/kernel identifier"),
    ("Tick", typeNameOf(Tick), "Integer timeline instant at 48,000 ticks/second"),
    ("Rate", typeNameOf(Rate), "Reduced positive rational frame rate num/den in [1, 240] fps"),
    ("Point[World]", typeNameOf(Point[World]), "World-space 3D position (metres, right-handed +Y up)"),
    ("Direction[Local]", typeNameOf(Direction[Local]), "Parent-local 3D offset or direction vector (metres)"),
    ("Affine[Local, World]", typeNameOf(Affine[Local, World]), "Column-indexed cols[column][row] rigid/affine transform"),
    ("Shot", typeNameOf(Shot), "Normalized scene description before cue resolution"),
    ("Plan", typeNameOf(Plan), "Immutable validated scene with sorted cues and boxes"),
    ("Snapshot", typeNameOf(Snapshot), "Self-contained sampled world poses at a single Tick"),
    ("Image", typeNameOf(Image), "Row-major top-left linear RGBA, view depthM, and uint32 labels"),
    ("Kernel", typeNameOf(Kernel), "Acyclic float32 scalar field DAG (<= 4,096 instructions)"),
    ("Issue", typeNameOf(Issue), "Schema-validated diagnostic record (contracts/diagnostic.schema.json)"),
    ("ShotSpec", typeNameOf(ShotSpec), "DSL output bundling Report[Shot] + named OrderRule assertions")
  ]

  ApiPrimitives*: array[11, ApiPrimitiveDoc] = [
    ApiPrimitiveDoc(
      name: "shot / shotSpec",
      module: "src/dsl/api.nim",
      signature: "macro shot(name, fps = 30, frames = 240): Report[Shot] | macro shotSpec(...): ShotSpec",
      coordinateSpace: "World (+Y up, right-handed); Local offsets in attach",
      units: "metres, frames (int64), radians (vfov), linear RGB [0,1]",
      defaults: "fps = 30, frames = 240, up = (0, 1, 0), near = 0.1, far = 40.0",
      allowedDomain: "fps in [1, 240], frames > 0, finite coordinates, unique box/event IDs",
      complexity: "O(E + T + B) compile-time AST validation + O(E log E) normalization",
      bounds: "max 65,536 records per collection; integer ticks checked against int64",
      dependencies: "src/author/api.nim, src/clock/api.nim, src/math/api.nim, src/inspection/api.nim",
      editableParameters: "name, fps, frames, camera, boxes, events, tracks, attachments, expect rules",
      diagnosticCodes: @["READ001", "REF001", "TIME001", "TIME002", "TIME003", "BIND001", "MATH001"],
      validExample: "shot(\"demo\", fps = 30, frames = 120):\n  camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62\n  box crate, at = (0, 0.3, 0), size = (0.8, 0.6, 0.6), color = (0.9, 0.3, 0.04)\n  at start = 0",
      invalidExample: "shot(\"bad\", fps = 30, frames = 120):\n  camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62\n  at start = 0\n  move ghost, start -> endEv, (0, 0, 0) -> (1, 0, 0)",
      localizedRepair: "Declare `box ghost, ...` and `after endEv = start + 30` before `move ghost, ...`."
    ),
    ApiPrimitiveDoc(
      name: "defineShot / defineShotSpec",
      module: "src/dsl/api.nim",
      signature: "macro defineShot(name, fps = 30, frames = 240): proc fn*(params...): Report[Shot]",
      coordinateSpace: "World (+Y up, right-handed)",
      units: "typed Nim parameters (int64 frames, Vec3 albedo, float32 metres)",
      defaults: "User-specified typed defaults on proc signature",
      allowedDomain: "Any typed Nim parameters; compile-time checks apply to all literal fields and IDs",
      complexity: "O(AST) compile-time lowering; zero runtime macro overhead",
      bounds: "Same as shot/shotSpec",
      dependencies: "src/dsl/api.nim, src/author/api.nim",
      editableParameters: "All named proc parameters with defaults (1-line parametric edits)",
      diagnosticCodes: @["READ001", "REF001", "TIME001", "TIME002", "TIME003", "BIND001", "MATH001"],
      validExample: "defineShot(\"transfer\", fps = 30, frames = 240):\n  proc myTransfer*(contactFrame: int64 = 36): Report[Shot] =\n    camera eye = (4, 3.3, 7), target = (0, 1, 0), vfov = 0.62\n    box head, at = (-1, 1.7, 0), size = (0.52, 0.2, 0.46), color = (0.08, 0.55, 0.55)\n    at start = 0\n    after contact = start + contactFrame",
      invalidExample: "myTransfer(contactFrame = -5)",
      localizedRepair: "Pass a nonnegative contactFrame within shot frames (e.g. `contactFrame = 42`)."
    ),
    ApiPrimitiveDoc(
      name: "camera (DSL) / makeCamera",
      module: "src/dsl/api.nim, src/math/api.nim",
      signature: "camera eye = (x,y,z), target = (x,y,z), up = (0,1,0), vfov = 0.62, near = 0.1, far = 40",
      coordinateSpace: "World -> View (camera looks along -Z, +X right, +Y up; OpenGL NDC [-1, 1])",
      units: "metres (eye, target, near, far), radians (vfov)",
      defaults: "up = (0, 1, 0), near = 0.1, far = 40.0",
      allowedDomain: "eye != target, up not parallel to (target - eye), 0 < vfov < pi, 0 < near < far",
      complexity: "O(1)",
      bounds: "Finite float32/float64 coordinates",
      dependencies: "src/math/api.nim",
      editableParameters: "eye, target, up, vfov, near, far",
      diagnosticCodes: @["MATH001", "READ001"],
      validExample: "camera eye = (4, 3.3, 7), target = (0, 1, 0), up = (0, 1, 0), vfov = 0.62, near = 0.1, far = 40",
      invalidExample: "camera eye = (0, 1, 0), target = (0, 1, 0), vfov = 0.62",
      localizedRepair: "Move `eye` away from `target` (e.g. `eye = (4, 3.3, 7)`)."
    ),
    ApiPrimitiveDoc(
      name: "box (DSL) / ShotBuilder.box",
      module: "src/dsl/api.nim, src/author/api.nim",
      signature: "box <id>, at = (x,y,z), size = (sx,sy,sz), color = (r,g,b)",
      coordinateSpace: "World (home center); full linear extent along local axes",
      units: "metres (at, size), linear RGB [0, 1] (color)",
      defaults: "None (all three fields required)",
      allowedDomain: "unique non-empty ID, size > 0, color in [0, 1], finite values",
      complexity: "O(1)",
      bounds: "max 65,536 boxes per shot",
      dependencies: "src/author/api.nim, src/math/api.nim",
      editableParameters: "at (home), size (extent), color (albedo)",
      diagnosticCodes: @["REF001", "READ001", "MATH001"],
      validExample: "box cargo, at = (-1, 0.3, 0), size = (0.8, 0.6, 0.6), color = (0.9, 0.3, 0.04)",
      invalidExample: "box cargo, at = (-1, 0.3, 0), size = (0.8, -0.6, 0.6), color = (0.9, 0.3, 0.04)",
      localizedRepair: "Use strictly positive extents: `size = (0.8, 0.6, 0.6)`."
    ),
    ApiPrimitiveDoc(
      name: "at / after (DSL events)",
      module: "src/dsl/api.nim, src/clock/api.nim",
      signature: "at <id> = <frame> | after <id> = <pred> + <delta>",
      coordinateSpace: "Timeline (integer frames -> 48,000 ticks/sec)",
      units: "nonnegative integer frames (int64)",
      defaults: "delta = 0 when omitted in `after id = pred`",
      allowedDomain: "unique event ID, declared acyclic predecessor, delta >= 0, resolved frame in [0, frames]",
      complexity: "O(E log E) topological resolution",
      bounds: "checked int64 tick arithmetic; exact half-tick rounds up",
      dependencies: "src/clock/api.nim, src/author/api.nim",
      editableParameters: "predecessor link and integer frame delta",
      diagnosticCodes: @["REF001", "TIME001", "TIME002"],
      validExample: "at start = 0\nafter contact = start + 36\nafter locked = contact + 6",
      invalidExample: "after locked = contact + -2",
      localizedRepair: "Use a nonnegative frame delta: `after locked = contact + 6`."
    ),
    ApiPrimitiveDoc(
      name: "move / path (DSL tracks)",
      module: "src/dsl/api.nim, src/author/api.nim",
      signature: "move <box>, <e1> -> <e2>, (ax,ay,az) -> (bx,by,bz) | path <box>: <e1> -> <e2> at (x,y,z)",
      coordinateSpace: "World (metres), cubic smoothstep s = u^2*(3 - 2u)",
      units: "metres (positions), named event bounds [first, last)",
      defaults: "path starts from box's declared `at` home position unless `from = (...)` is given",
      allowedDomain: "declared box & events, lastTick > firstTick, non-overlapping writers, endpoint continuity <= 1e-6 m",
      complexity: "O(T log T) planning, O(log T) per-entity sample",
      bounds: "zero velocity at track endpoints; holds previous endpoint in gaps",
      dependencies: "src/author/api.nim, src/planner/api.nim, src/sampler/api.nim",
      editableParameters: "event interval and world-space endpoints",
      diagnosticCodes: @["REF001", "TIME002", "TRACK001", "NUM001"],
      validExample: "path head:\n  start -> contact at (-1, 0.7, 0)\n  lift  -> high    at (-1, 1.7, 0)",
      invalidExample: "move head, contact -> start, (-1, 0.7, 0) -> (-1, 1.7, 0)",
      localizedRepair: "Order track events chronologically (`start -> contact`) so lastTick > firstTick."
    ),
    ApiPrimitiveDoc(
      name: "attach (DSL bindings)",
      module: "src/dsl/api.nim, src/author/api.nim",
      signature: "attach <child> to <parent>, <first> .. <last>, offset = (dx, dy, dz)",
      coordinateSpace: "Local (offset in parent-local metres)",
      units: "metres (offset), half-open [first, last) event window",
      defaults: "None (all fields required)",
      allowedDomain: "declared distinct parent/child, no nested bindings, no tracks on bound child, bind gap <= 1e-5 m",
      complexity: "O(1) cold-seek evaluation at any tick",
      bounds: "child freezes at parent(lastTick) + offset after release",
      dependencies: "src/planner/api.nim, src/sampler/api.nim",
      editableParameters: "bind window events and local offset",
      diagnosticCodes: @["REF001", "TIME002", "BIND001"],
      validExample: "attach cargo to head, locked .. release, offset = (0, -0.4, 0)",
      invalidExample: "attach head to head, locked .. release, offset = (0, 0, 0)",
      localizedRepair: "Attach a distinct child box to parent: `attach cargo to head, ...`."
    ),
    ApiPrimitiveDoc(
      name: "expect (DSL ordering assertions)",
      module: "src/dsl/api.nim, src/inspection/api.nim",
      signature: "expect <earlier> < <later> | expect <earlier> <= <later> [, delta = N]",
      coordinateSpace: "Timeline (resolved Cue ticks)",
      units: "frames (int64 optional recommended delta)",
      defaults: "delta = -1 (generic hint)",
      allowedDomain: "declared distinct event IDs",
      complexity: "O(R) against resolved Plan cues",
      bounds: "Prioritized before rendering and secondary binding errors",
      dependencies: "src/inspection/api.nim",
      editableParameters: "ordering relation (< or <=) and repair hint delta",
      diagnosticCodes: @["REF001", "TIME003"],
      validExample: "expect locked <= lift, delta = 2",
      invalidExample: "at lift = 44 (while locked = 48) with `expect locked <= lift, delta = 2`",
      localizedRepair: "Set `after lift = locked + 2` so lift follows lock."
    ),
    ApiPrimitiveDoc(
      name: "resolve / sample / draw",
      module: "src/planner/api.nim, src/sampler/api.nim, src/reference/api.nim",
      signature: "resolve(shot): Report[Plan] | sample(plan, tick): Report[Snapshot] | draw(frame, w, h): Report[Image]",
      coordinateSpace: "World -> View -> Image (row 0 = top, linear RGB, positive view depthM)",
      units: "Tick (48kHz), metres, pixels",
      defaults: "640x360 regression, 1280x720 review",
      allowedDomain: "tick in [0, tick(frames)), 0 < w*h <= 16,777,216",
      complexity: "O(N) boxes per ray; ~4.2 ms/frame at 640x360 (3 boxes, release)",
      bounds: "Stateless cold-seek sampling; zero heap allocations in pixel loop",
      dependencies: "src/math/api.nim, src/clock/api.nim",
      editableParameters: "width, height, tick",
      diagnosticCodes: @["TIME001", "TIME002", "TRACK001", "BIND001", "MATH001", "CAP001"],
      validExample: "let plan = resolve(shot).value\nlet snap = sample(plan, Tick(0)).value\nlet img = draw(snap, 640, 360).value",
      invalidExample: "sample(plan, Tick(384000)) # == shotEnd for 240f @ 30fps",
      localizedRepair: "Sample within half-open [0, tick(frames)): `Tick(382400)` for frame 239."
    ),
    ApiPrimitiveDoc(
      name: "inspect / transferAssertions / compareShots",
      module: "src/inspection/api.nim",
      signature: "inspect(frame, img): seq[Issue] | transferAssertions(plan): seq[Issue] | compareShots(...)",
      coordinateSpace: "Image pixel space + World metres",
      units: "pixels (margin >= 2 px), coverage (>= 0.05%), metres (1e-5 m tolerance)",
      defaults: "minCoverage = 0.0005, minMarginPx = 2, ContactToleranceM = 1e-5",
      allowedDomain: "finite RGBA/depth, labels in 0..N, non-floor framing checks",
      complexity: "O(width * height) single-pass image scan",
      bounds: "Detects vertical flip, clipping, off-camera, NaN/Inf, wrong labels, penetration",
      dependencies: "contracts/v1.nim",
      editableParameters: "InspectOptions, OrderRule list, editMode",
      diagnosticCodes: @["TIME003", "VIEW001", "NUM001", "CONTACT001", "BIND001", "CAP001"],
      validExample: "let issues = inspect(snap, img)",
      invalidExample: "inspect(snap, verticallyFlippedImage)",
      localizedRepair: "Use top-down image row 0 (v = 1 - 2*(j+0.5)/height) with at most one origin conversion."
    ),
    ApiPrimitiveDoc(
      name: "field / lower / dispatch / packScene",
      module: "src/kernel/api.nim, src/emitter/api.nim, src/layout/api.nim",
      signature: "field(id, expr): Kernel | lower(k): Report[Shader] | dispatch(s, samples): Report[seq[Jet]]",
      coordinateSpace: "Scalar field R^4 (x, y, z, t) -> value + 4 partials (dx, dy, dz, dt)",
      units: "metres (x,y,z), seconds (t), IEEE float32 (GPU std430/std140)",
      defaults: "64-invocation GLSL 430 compute workgroups; bindings 0/1/2",
      allowedDomain: "x, y, z, t, finite float32 literals, +, -, *, unary -; <= 4,096 ops; <= 1 MiB GLSL",
      complexity: "O(ops) per sample (forward-mode AD)",
      bounds: "abs(err) <= 2e-5 + 3e-6*|ref|; zero GL leaks verified",
      dependencies: "CPU field evaluation and GLSL text lowering; the OpenGL dispatch path was removed",
      editableParameters: "scalar expression tree, input Vec4 samples",
      diagnosticCodes: @["KERN001", "KERN002", "LAYOUT001", "GL001", "NUM001", "CAP001"],
      validExample: "let d = field(\"disk\", x * x + y * y - 1.0'f32)",
      invalidExample: "let bad = field(\"bad\", sin(x) / y)",
      localizedRepair: "Keep G3 kernels within (+, -, *) or precompute sin on host (or use G5 src/fields/)."
    )
  ]

  DiagnosticCatalog*: array[17, DiagnosticDoc] = [
    DiagnosticDoc(code: "READ001", stage: "read", trigger: "Invalid schema, duplicate key, or invalid literal/syntax", requiredWitness: "Relative source and offending field"),
    DiagnosticDoc(code: "REF001", stage: "plan", trigger: "Duplicate or missing entity/event ID", requiredWitness: "ID and referring record"),
    DiagnosticDoc(code: "TIME001", stage: "plan", trigger: "Event dependency cycle", requiredWitness: "Ordered predecessor path"),
    DiagnosticDoc(code: "TIME002", stage: "plan", trigger: "Overflow, out-of-range frame/rate, or nonpositive interval", requiredWitness: "Frame, rate, and interval"),
    DiagnosticDoc(code: "TIME003", stage: "plan", trigger: "Named ordering assertion violated (e.g. Edit B lift < lock)", requiredWitness: "Both events and frame discrepancy"),
    DiagnosticDoc(code: "TRACK001", stage: "plan", trigger: "Conflicting overlapping writers or endpoint discontinuity (> 1e-6 m)", requiredWitness: "Target, interval, and both writers"),
    DiagnosticDoc(code: "BIND001", stage: "plan", trigger: "Invalid attachment ownership, offset, or attach jump (> 1e-5 m)", requiredWitness: "Parent/child pair and measured gap"),
    DiagnosticDoc(code: "MATH001", stage: "sample", trigger: "Invalid transform, singular matrix, camera, or zero normalization", requiredWitness: "Operation and offending magnitude"),
    DiagnosticDoc(code: "KERN001", stage: "kernel", trigger: "Unsupported expression syntax in kernel subset", requiredWitness: "Operator and original source span"),
    DiagnosticDoc(code: "KERN002", stage: "kernel", trigger: "Invalid DAG graph, domain error, or node/shader budget exceeded", requiredWitness: "Node index and violated limit"),
    DiagnosticDoc(code: "LAYOUT001", stage: "layout", trigger: "Host std140/std430 descriptor disagrees with compiler/GL reflection", requiredWitness: "Field, expected and actual offset or stride"),
    DiagnosticDoc(code: "GL001", stage: "render", trigger: "EGL/GL context, shader compile, link, or compute dispatch failure", requiredWitness: "Driver identity and mapped compiler log"),
    DiagnosticDoc(code: "NUM001", stage: "inspect", trigger: "Nonfinite (NaN/Inf) or out-of-tolerance numeric value", requiredWitness: "Sample/pixel, lane, reference, actual, and tolerance"),
    DiagnosticDoc(code: "VIEW001", stage: "inspect", trigger: "Missing, clipped (<2 px), under-covered (<0.05%), wrong-label, or flipped subject", requiredWitness: "Frame/tick, ID, bounds, and coverage"),
    DiagnosticDoc(code: "CONTACT001", stage: "inspect", trigger: "Motion violates floor/body contact or separation while locked (> 1e-5 m)", requiredWitness: "Pair, time/tick, tolerance, and gap in metres"),
    DiagnosticDoc(code: "IO001", stage: "export", trigger: "Output file or cache read/write failure", requiredWitness: "Relative artifact path and failed operation"),
    DiagnosticDoc(code: "CAP001", stage: "render", trigger: "Unsupported backend, mode, or pixel/buffer workload limit", requiredWitness: "Requested and supported limits")
  ]

proc generateLlmApiIndex*(): string =
  ## Generates a compact, single-source-of-truth Markdown reference index for LLMs
  ## (SPEC §13) covering coordinate conventions, reflected contract types, public
  ## primitives with valid/invalid examples & repairs, and all 17 diagnostic codes.
  var lines: seq[string] = @[
    "# Nim Animation Compiler — Model-Facing API Index (v1)",
    "",
    "## Coordinate & Time Conventions",
    "- **Space:** Right-handed 3D world, `+Y` up; camera looks along `-Z`, `+X` right; column-indexed `Affine.cols[column][row]`; OpenGL NDC depth `[-1, 1]`; image row 0 is top.",
    "- **Units:** Metres (`m`), seconds (`s`), radians (`rad`), linear RGB `[0, 1]`, integer frames normalized to `48,000` ticks/second.",
    "- **Safety:** Explicit typed spaces (`Point[World]`, `Direction[Local]`); no implicit space converters; `Report[T]` is unusable when any `Severity.error` issue exists.",
    "",
    "## Core Contract Types (Reflected)",
    "| Name | Nim Type | Meaning |",
    "|---|---|---|"
  ]
  for ct in ContractTypeIndex:
    lines.add "| `" & ct.name & "` | `" & ct.nimType & "` | " & ct.meaning & " |"

  lines.add ""
  lines.add "## Public Primitives & DSL Forms"
  for p in ApiPrimitives:
    lines.add ""
    lines.add "### `" & p.name & "` (`" & p.module & "`)"
    lines.add "- **Signature:** `" & p.signature & "`"
    lines.add "- **Space / Units:** " & p.coordinateSpace & " | " & p.units
    lines.add "- **Defaults:** " & p.defaults
    lines.add "- **Domain / Bounds:** " & p.allowedDomain & " (" & p.bounds & ")"
    lines.add "- **Complexity / Deps:** " & p.complexity & " | Deps: " & p.dependencies
    lines.add "- **Editable params:** " & p.editableParameters
    lines.add "- **Diagnostics:** `" & p.diagnosticCodes.join("`, `") & "`"
    lines.add "- **Valid example:**"
    lines.add "```nim"
    lines.add p.validExample
    lines.add "```"
    lines.add "- **Invalid example:** `" & p.invalidExample.replace("\n", " ; ") & "`"
    lines.add "- **Localized repair:** " & p.localizedRepair

  lines.add ""
  lines.add "## Diagnostic Codes (All 17)"
  lines.add "| Code | Default Stage | Trigger | Required Witness |"
  lines.add "|---|---|---|---|"
  for d in DiagnosticCatalog:
    lines.add "| `" & d.code & "` | `" & d.stage & "` | " & d.trigger & " | " & d.requiredWitness & " |"

  lines.join("\n") & "\n"

proc generateLlmApiIndexJson*(): string =
  ## Generates compact machine-readable JSON for the LLM Model-Facing API Index (SPEC §13).
  var typesArr = newJArray()
  for ct in ContractTypeIndex:
    typesArr.add %*{
      "name": ct.name,
      "nimType": ct.nimType,
      "meaning": ct.meaning
    }

  var primsArr = newJArray()
  for p in ApiPrimitives:
    var codesArr = newJArray()
    for c in p.diagnosticCodes:
      codesArr.add %c
    primsArr.add %*{
      "name": p.name,
      "module": p.module,
      "signature": p.signature,
      "coordinateSpace": p.coordinateSpace,
      "units": p.units,
      "defaults": p.defaults,
      "allowedDomain": p.allowedDomain,
      "complexity": p.complexity,
      "bounds": p.bounds,
      "dependencies": p.dependencies,
      "editableParameters": p.editableParameters,
      "diagnosticCodes": codesArr,
      "validExample": p.validExample,
      "invalidExample": p.invalidExample,
      "localizedRepair": p.localizedRepair
    }

  var diagArr = newJArray()
  for d in DiagnosticCatalog:
    diagArr.add %*{
      "code": d.code,
      "stage": d.stage,
      "trigger": d.trigger,
      "requiredWitness": d.requiredWitness
    }

  let root = %*{
    "version": 1,
    "conventions": {
      "handedness": "right-handed",
      "upAxis": "+Y",
      "cameraForward": "-Z",
      "matrixIndexing": "cols[column][row]",
      "ndcDepth": [-1, 1],
      "imageRowZero": "top",
      "ticksPerSecond": clockApi.TicksPerSecond,
      "units": ["metres", "seconds", "radians", "linear-rgb"]
    },
    "contractTypes": typesArr,
    "primitives": primsArr,
    "diagnostics": diagArr
  }
  $root
