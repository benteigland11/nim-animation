## Standalone verification suite for Ticket K (src/kernel/api.nim).
## Run:
##   nim c -r --mm:orc --path:. --nimcache:/tmp/nimcache_kernel -o:/tmp/nimbin_kernel_run tests/kernel/run.nim
##   nim c -r -d:release --mm:orc --path:. --nimcache:/tmp/nimcache_kernel_rel -o:/tmp/nimbin_kernel_run_rel tests/kernel/run.nim

import std/[macros, math, monotimes, os, osproc, strutils, times]
import ../../contracts/v1
import ../../contracts/ports
import ../../src/kernel/api as kapi

# ---------------------------------------------------------------------------
# 1. Compile-time port contract verification + macro expansion readability test
# ---------------------------------------------------------------------------
let checkVal: ports.Validate = kapi.validate
let checkEval: ports.Evaluate = kapi.evaluate

macro captureExpanded(body: typed): string =
  newLit(repr(body))

const ExpandedFieldRepr = captureExpanded(kapi.field("exp_test", x * x - 1.0'f32))

# ---------------------------------------------------------------------------
# Independent float64 analytic oracles (never share code with src/kernel)
# ---------------------------------------------------------------------------
proc sphereOracle64(p: Vec4): tuple[val: float64, d: array[4, float64]] =
  let x = float64(p[0])
  let y = float64(p[1])
  let z = float64(p[2])
  let t = float64(p[3])
  let q = x - 2.0 * t
  let r = 1.0 + 0.5 * t
  let val = q * q + y * y + z * z - r * r
  let dx = 2.0 * q
  let dy = 2.0 * y
  let dz = 2.0 * z
  let dt = -4.0 * q - r
  (val, [dx, dy, dz, dt])

proc diskOracle64(p: Vec4): tuple[val: float64, d: array[4, float64]] =
  let x = float64(p[0])
  let y = float64(p[1])
  (x * x + y * y - 1.0, [2.0 * x, 2.0 * y, 0.0, 0.0])

proc approxEq(actual: float32, expected: float64, absTol = 2e-5, relTol = 3e-6): bool =
  if not kapi.isFinite32(actual):
    return false
  let diff = abs(float64(actual) - expected)
  diff <= absTol + relTol * abs(expected)

proc assertJetMatches(got: Jet, expVal: float64, expD: array[4, float64], label: string) =
  doAssert approxEq(got.value, expVal),
    label & " value mismatch: got=" & $got.value & " expected=" & $expVal
  for i in 0 .. 3:
    doAssert approxEq(got.d[i], expD[i]),
      label & " d[" & $i & "] mismatch: got=" & $got.d[i] & " expected=" & $expD[i]

proc checkIssueSchemaFields(iss: Issue) =
  doAssert iss.code.len >= 4, "invalid code: " & iss.code
  doAssert iss.stage == "kernel", "expected stage 'kernel', got: " & iss.stage
  doAssert iss.message.len > 0, "empty issue message"
  doAssert iss.hint.len > 0, "empty issue hint"
  doAssert int64(iss.tick) == -1'i64, "expected global tick -1"
  doAssert iss.source.line >= 0'i32 and iss.source.column >= 0'i32, "negative span coordinates"
  doAssert not iss.source.path.startsWith("/"), "absolute path leaked into span: " & iss.source.path

# ---------------------------------------------------------------------------
# 2. Test sphere() against float64 analytic oracle + poles + center
# ---------------------------------------------------------------------------
proc testSphereOracle() =
  let sp = kapi.sphere()
  doAssert string(sp.id) == "sphere"
  doAssert checkVal(sp).len == 0, "sphere() failed validation"
  doAssert sp.ops.len > 0 and sp.ops.len <= int(kapi.MaxKernelOps)

  # Verify source spans on sphere() are package-relative and populated
  for idx, ins in sp.ops:
    doAssert ins.source.path == "src/kernel/api.nim",
      "unexpected span path on sphere op " & $idx & ": " & ins.source.path
    doAssert ins.source.line > 0'i32 and ins.source.column > 0'i32,
      "missing line/col on sphere op " & $idx

  # Curated test points: zeros, negatives, off-surface, both sides of boundary, poles
  let testPoints = [
    [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],       # center at t=0 (inside, zero grad)
    [1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],       # +X pole at t=0 (surface)
    [-1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],      # -X pole at t=0 (surface)
    [0.0'f32, 1.0'f32, 0.0'f32, 0.0'f32],       # +Y pole at t=0 (surface)
    [0.0'f32, 0.0'f32, -1.0'f32, 0.0'f32],      # -Z pole at t=0 (surface)
    [0.99'f32, 0.0'f32, 0.0'f32, 0.0'f32],      # just inside +X
    [1.01'f32, 0.0'f32, 0.0'f32, 0.0'f32],      # just outside +X
    [2.0'f32, 0.0'f32, 0.0'f32, 1.0'f32],       # moving center at t=1 (F = -2.25)
    [3.5'f32, 0.0'f32, 0.0'f32, 1.0'f32],       # +X pole at t=1 (r = 1.5)
    [0.5'f32, 0.0'f32, 0.0'f32, 1.0'f32],       # -X pole at t=1
    [2.0'f32, 1.5'f32, 0.0'f32, 1.0'f32],       # +Y pole at t=1
    [-3.25'f32, -1.5'f32, -2.75'f32, -0.5'f32], # all negative coordinates
    [4.125'f32, -0.375'f32, 1.625'f32, 2.25'f32] # arbitrary off-surface
  ]

  for idx, p in testPoints:
    let rep = checkEval(sp, p)
    doAssert kapi.isOk(rep), "evaluate failed at curated point " & $idx
    let oracle = sphereOracle64(p)
    assertJetMatches(rep.value, oracle.val, oracle.d, "sphere curated[" & $idx & "]")

    let valOnly = kapi.evaluateValue(sp, p)
    doAssert kapi.isOk(valOnly)
    doAssert valOnly.value == rep.value.value,
      "evaluateValue diverged from evaluate primal at point " & $idx

  # Deterministic 1027-sample sweep matching SPEC §8.3 fixture distribution
  var sweep = newSeq[Vec4](1027)
  for i in 0 ..< 1027:
    for j, m in [17, 31, 61, 43]:
      sweep[i][j] = float32((i * m) mod 113 - 56) / 19.0'f32

  let batchRep = kapi.evaluateBatch(sp, sweep)
  doAssert kapi.isOk(batchRep) and batchRep.value.len == 1027
  let batchValRep = kapi.evaluateValueBatch(sp, sweep)
  doAssert kapi.isOk(batchValRep) and batchValRep.value.len == 1027

  var maxErr = 0.0
  for i, p in sweep:
    let oracle = sphereOracle64(p)
    assertJetMatches(batchRep.value[i], oracle.val, oracle.d, "sphere sweep[" & $i & "]")
    doAssert batchValRep.value[i] == batchRep.value[i].value
    maxErr = max(maxErr, abs(float64(batchRep.value[i].value) - oracle.val))
    for k in 0 .. 3:
      maxErr = max(maxErr, abs(float64(batchRep.value[i].d[k]) - oracle.d[k]))

  # Poles normal & signed normal speed at t = 0 (SPEC §7.2)
  block:
    let jpX = kapi.evaluate(sp, [1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value
    let ns = kapi.normalAndSpeed(jpX, subject = sp.id)
    doAssert kapi.isOk(ns)
    doAssert approxEq(ns.value.normal[0], 1.0) and approxEq(ns.value.normal[1], 0.0) and approxEq(ns.value.normal[2], 0.0)
    doAssert approxEq(ns.value.speed, 2.5), "expected +X pole speed 2.5, got " & $ns.value.speed

  block:
    let jmX = kapi.evaluate(sp, [-1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value
    let ns = kapi.normalAndSpeed(jmX, subject = sp.id)
    doAssert kapi.isOk(ns)
    doAssert approxEq(ns.value.normal[0], -1.0) and approxEq(ns.value.normal[1], 0.0) and approxEq(ns.value.normal[2], 0.0)
    doAssert approxEq(ns.value.speed, -1.5), "expected -X pole speed -1.5, got " & $ns.value.speed

  block:
    let jpY = kapi.evaluate(sp, [0.0'f32, 1.0'f32, 0.0'f32, 0.0'f32]).value
    let ns = kapi.normalAndSpeed(jpY, subject = sp.id)
    doAssert kapi.isOk(ns)
    doAssert approxEq(ns.value.normal[0], 0.0) and approxEq(ns.value.normal[1], 1.0) and approxEq(ns.value.normal[2], 0.0)
    doAssert approxEq(ns.value.speed, 0.5), "expected +Y pole speed 0.5, got " & $ns.value.speed

  # Poles at t = 1.0 (moving & expanding)
  block:
    let jpX1 = kapi.evaluate(sp, [3.5'f32, 0.0'f32, 0.0'f32, 1.0'f32]).value
    let ns = kapi.normalAndSpeed(jpX1, subject = sp.id)
    doAssert kapi.isOk(ns) and approxEq(ns.value.speed, 2.5)
    let jpY1 = kapi.evaluate(sp, [2.0'f32, 1.5'f32, 0.0'f32, 1.0'f32]).value
    let nsY = kapi.normalAndSpeed(jpY1, subject = sp.id)
    doAssert kapi.isOk(nsY) and approxEq(nsY.value.speed, 0.5)

  # Zero-gradient rejection at center (t=0 and t=1)
  for centerPt in [[0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32], [2.0'f32, 0.0'f32, 0.0'f32, 1.0'f32]]:
    let jc = kapi.evaluate(sp, centerPt).value
    let nsc = kapi.normalAndSpeed(jc, subject = sp.id)
    doAssert not kapi.isOk(nsc), "center must reject zero-gradient normal"
    doAssert nsc.issues.len == 1 and nsc.issues[0].code == "MATH001"
    checkIssueSchemaFields(nsc.issues[0])

  echo "[PASS] sphere() oracle (13 curated + 1027 sweep, max abs err = ", maxErr, "), poles (+2.5, -1.5, +0.5), center MATH001"

# ---------------------------------------------------------------------------
# 3. Independent finite-difference perturbation test away from singularities
# ---------------------------------------------------------------------------
proc testFiniteDifferencePerturbation() =
  let sp = kapi.sphere()
  let dk = kapi.disk()
  let poly = kapi.field("cubic_poly", (x * y - z * t) * (x + 0.25'f32 * y) - (-z * z))
  doAssert kapi.validate(poly).len == 0

  let h = 1e-3'f32
  let pts = [
    [1.3'f32, -0.7'f32, 0.4'f32, 0.6'f32],
    [-2.1'f32, 1.5'f32, -0.9'f32, -0.3'f32],
    [0.8'f32, 0.9'f32, 1.1'f32, 1.4'f32]
  ]

  for kernel in [sp, dk, poly]:
    for p in pts:
      let jetRep = kapi.evaluate(kernel, p)
      doAssert kapi.isOk(jetRep)
      for axis in 0 .. 3:
        var pPlus = p
        var pMinus = p
        pPlus[axis] += h
        pMinus[axis] -= h
        let vp = kapi.evaluateValue(kernel, pPlus)
        let vm = kapi.evaluateValue(kernel, pMinus)
        doAssert kapi.isOk(vp) and kapi.isOk(vm)
        let fd = (float64(vp.value) - float64(vm.value)) / (2.0 * float64(h))
        let ad = float64(jetRep.value.d[axis])
        # Central diff truncation + float32 cancellation tolerance
        let tol = 5e-3 + 2e-3 * abs(ad)
        doAssert abs(ad - fd) <= tol,
          "FD mismatch for " & string(kernel.id) & " axis " & $axis &
          ": AD=" & $ad & " FD=" & $fd & " diff=" & $abs(ad - fd)

  echo "[PASS] independent central-difference perturbation checks across sphere, disk, and cubic_poly"

# ---------------------------------------------------------------------------
# 4. Test disk() kernel (G4)
# ---------------------------------------------------------------------------
proc testDisk() =
  let dk = kapi.disk()
  doAssert string(dk.id) == "disk"
  doAssert checkVal(dk).len == 0
  for ins in dk.ops:
    doAssert ins.source.path == "src/kernel/api.nim"
    doAssert ins.source.line > 0'i32 and ins.source.column > 0'i32

  let pts = [
    [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],
    [1.0'f32, 0.0'f32, 5.0'f32, 3.0'f32],
    [0.6'f32, 0.8'f32, -2.0'f32, 1.25'f32],
    [-1.2'f32, 0.5'f32, 0.0'f32, -4.0'f32]
  ]
  for i, p in pts:
    let rep = checkEval(dk, p)
    doAssert kapi.isOk(rep)
    let oracle = diskOracle64(p)
    assertJetMatches(rep.value, oracle.val, oracle.d, "disk[" & $i & "]")
    doAssert rep.value.d[2] == 0.0'f32 and rep.value.d[3] == 0.0'f32

  # Inside disk <= 0, outside > 0
  doAssert kapi.evaluateValue(dk, [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value == -1.0'f32
  doAssert kapi.evaluateValue(dk, [0.6'f32, 0.8'f32, 0.0'f32, 0.0'f32]).value <= 1e-6'f32
  doAssert kapi.evaluateValue(dk, [1.2'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value > 0.0'f32

  # Normal at (0.6, 0.8, 0, 0) -> (0.6, 0.8, 0), speed = 0; at (0,0,0,0) -> MATH001
  let nEdge = kapi.normalAndSpeed(kapi.evaluate(dk, [0.6'f32, 0.8'f32, 0.0'f32, 0.0'f32]).value, subject = dk.id)
  doAssert kapi.isOk(nEdge)
  doAssert approxEq(nEdge.value.normal[0], 0.6) and approxEq(nEdge.value.normal[1], 0.8) and approxEq(nEdge.value.speed, 0.0)
  let nZero = kapi.normalAndSpeed(kapi.evaluate(dk, [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value, subject = dk.id)
  doAssert not kapi.isOk(nZero) and nZero.issues[0].code == "MATH001"

  echo "[PASS] disk() G4 kernel oracle, z/t invariance, boundary sign, and normalAndSpeed"

# ---------------------------------------------------------------------------
# 5. Plain typed KernelBuilder + macro equivalence + unary neg lowering
# ---------------------------------------------------------------------------
proc testBuilderAndMacroEquivalence() =
  # Build DAG-shared sphere via typed builder
  var b = kapi.initKernelBuilder("sphere_dag")
  let vx = b.inputX()
  let vy = b.inputY()
  let vz = b.inputZ()
  let vt = b.inputT()
  let two = b.lit(2.0'f32)
  let half = b.lit(0.5'f32)
  let one = b.lit(1.0'f32)
  let q = b.sub(vx, b.mul(two, vt))
  let r = b.add(one, b.mul(half, vt))
  let q2 = b.mul(q, q)
  let y2 = b.mul(vy, vy)
  let z2 = b.mul(vz, vz)
  let r2 = b.mul(r, r)
  discard b.sub(b.add(b.add(q2, y2), z2), r2)
  let builtRep = b.finish()
  doAssert kapi.isOk(builtRep)
  let built = builtRep.value

  # Verify caller source spans are captured and package-relative
  for idx, ins in built.ops:
    doAssert ins.source.path == "tests/kernel/run.nim",
      "expected tests/kernel/run.nim on builder op " & $idx & ", got " & ins.source.path
    doAssert ins.source.line > 0'i32 and ins.source.column > 0'i32

  # Compare DAG-shared builder against macro sphere()
  let sp = kapi.sphere()
  for p in [
    [1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],
    [-2.5'f32, 1.25'f32, -0.75'f32, 0.5'f32],
    [3.0'f32, -4.0'f32, 2.0'f32, 1.5'f32]
  ]:
    let r1 = kapi.evaluate(sp, p)
    let r2 = kapi.evaluate(built, p)
    doAssert kapi.isOk(r1) and kapi.isOk(r2)
    doAssert r1.value.value == r2.value.value
    doAssert r1.value.d == r2.value.d

  # Verify unary negation lowering as 0.0 - x in BOTH builder and macro
  var nb = kapi.initKernelBuilder("neg_builder")
  let nx = nb.inputX()
  discard nb.neg(nx)
  let negBuilt = nb.finish()
  doAssert kapi.isOk(negBuilt)
  doAssert negBuilt.value.ops.len == 3
  doAssert negBuilt.value.ops[0].op == Op.inputX
  doAssert negBuilt.value.ops[1].op == Op.literal and negBuilt.value.ops[1].k == 0.0'f32
  doAssert negBuilt.value.ops[2].op == Op.sub and negBuilt.value.ops[2].a == 1'i32 and negBuilt.value.ops[2].b == 0'i32

  let negMacro = kapi.field("neg_macro", -x)
  doAssert kapi.validate(negMacro).len == 0
  doAssert negMacro.ops.len == 3
  doAssert negMacro.ops[0].op == Op.literal and negMacro.ops[0].k == 0.0'f32
  doAssert negMacro.ops[1].op == Op.inputX
  doAssert negMacro.ops[2].op == Op.sub and negMacro.ops[2].a == 0'i32 and negMacro.ops[2].b == 1'i32

  let eBuilt = kapi.evaluate(negBuilt.value, [3.25'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value
  let eMacro = kapi.evaluate(negMacro, [3.25'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value
  doAssert eBuilt.value == -3.25'f32 and eMacro.value == -3.25'f32
  doAssert eBuilt.d == [-1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32]
  doAssert eMacro.d == [-1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32]

  # Verify macro expansion readability & record structure (SPEC §2.2)
  doAssert "Kernel(" in ExpandedFieldRepr
  doAssert "Id(\"exp_test\")" in ExpandedFieldRepr
  doAssert "Instr(" in ExpandedFieldRepr
  doAssert "inputX" in ExpandedFieldRepr and "mul" in ExpandedFieldRepr and "sub" in ExpandedFieldRepr
  doAssert "tests/kernel/run.nim" in ExpandedFieldRepr

  echo "[PASS] KernelBuilder span preservation, macro expansion check, DAG equivalence, and unary '-' -> (0 - x) lowering"

# ---------------------------------------------------------------------------
# 6. Compile-rejection negative tests (+ positive controls) via `nim check`
# ---------------------------------------------------------------------------
proc runNimCheckSnippet(name, snippet: string, shouldPass: bool, expectSubstr: string) =
  let tmpDir = "/tmp/nim_kernel_check_tests"
  createDir(tmpDir)
  let filePath = tmpDir / (name & ".nim")
  let cacheDir = tmpDir / ("cache_" & name)
  let code =
    "import src/kernel/api as kapi\n" &
    "import contracts/v1\n" &
    snippet & "\n"
  writeFile(filePath, code)
  let (output, exitCode) = execCmdEx(
    "nim check --mm:orc --path:. --nimcache:" & quoteShell(cacheDir) & " " & quoteShell(filePath)
  )
  removeFile(filePath)
  removeDir(cacheDir)
  if shouldPass:
    doAssert exitCode == 0, "positive control '" & name & "' failed unexpectedly:\n" & output
  else:
    doAssert exitCode != 0, "negative test '" & name & "' unexpectedly compiled!\n" & output
    doAssert expectSubstr in output,
      "negative test '" & name & "' missing expected '" & expectSubstr & "':\n" & output

proc testCompileRejections() =
  # Positive controls (must succeed so missing imports cannot fake negative passes)
  runNimCheckSnippet("pos_basic",
    "let k: Kernel = kapi.field(\"ok1\", (x - 2.0'f32 * t) * y + (-z))\ndoAssert k.ops.len > 0",
    shouldPass = true, expectSubstr = "")
  runNimCheckSnippet("pos_floatlit",
    "let k: Kernel = kapi.field(\"ok2\", 0.5 * x - 1.25'f32 + 2'f32 * z)\ndoAssert k.ops.len > 0",
    shouldPass = true, expectSubstr = "")

  # Negative tests (each must fail compilation with KERN001 or KERN002 + source location)
  let negCases = [
    ("neg_division",   "let k = kapi.field(\"bad\", x / y)", "KERN001"),
    ("neg_call",       "let k = kapi.field(\"bad\", sin(x))", "KERN001"),
    ("neg_captured",   "let c = 1.0'f32\nlet k = kapi.field(\"bad\", x + c)", "KERN001"),
    ("neg_indexing",   "let k = kapi.field(\"bad\", x[0])", "KERN001"),
    ("neg_loop_for",   "let k = kapi.field(\"bad\", (for i in 0..3: discard))", "KERN001"),
    ("neg_loop_while", "let k = kapi.field(\"bad\", (while true: discard))", "KERN001"),
    ("neg_int_lit",    "let k = kapi.field(\"bad\", x + 2)", "KERN001"),
    ("neg_int_cast",   "let k = kapi.field(\"bad\", x + float32(2))", "KERN001"),
    ("neg_f64_lit",    "let k = kapi.field(\"bad\", x + 2.0'f64)", "KERN001"),
    ("neg_mutation",   "let k = kapi.field(\"bad\", (x = 1.0'f32))", "KERN001"),
    ("neg_pointer",    "let k = kapi.field(\"bad\", addr(x))", "KERN001"),
    ("neg_tuple",      "let k = kapi.field(\"bad\", (x, y))", "KERN001"),
    ("neg_unary_plus", "let k = kapi.field(\"bad\", +x)", "KERN001"),
    ("neg_inf_lit",    "let k = kapi.field(\"bad\", x + 1e300)", "KERN002"),
    ("neg_empty_id",   "let k = kapi.field(\"\", x)", "KERN002")
  ]
  for (name, snippet, code) in negCases:
    runNimCheckSnippet(name, snippet, shouldPass = false, expectSubstr = code)

  removeDir("/tmp/nim_kernel_check_tests")
  echo "[PASS] compile-rejection suite (2 positive controls + ", negCases.len, " negative cases via nim check)"

# ---------------------------------------------------------------------------
# 7. Runtime parseFieldExpr positive & KERN001 negative tests
# ---------------------------------------------------------------------------
proc testParseFieldExpr() =
  let spParsed = kapi.parseFieldExpr(
    "sphere",
    "(x - 2.0'f32 * t) * (x - 2.0'f32 * t) + y * y + z * z - (1.0'f32 + 0.5'f32 * t) * (1.0'f32 + 0.5'f32 * t)",
    sourcePath = "tests/kernel/inline.expr",
    baseLine = 10'i32,
    baseCol = 1'i32
  )
  doAssert kapi.isOk(spParsed)
  let pt = [1.25'f32, -0.5'f32, 0.75'f32, 0.4'f32]
  let rParsed = kapi.evaluate(spParsed.value, pt)
  let rMacro = kapi.evaluate(kapi.sphere(), pt)
  doAssert kapi.isOk(rParsed) and kapi.isOk(rMacro)
  doAssert rParsed.value.value == rMacro.value.value
  doAssert rParsed.value.d == rMacro.value.d

  let badExprs = [
    ("x / y", "KERN001", 3'i32),
    ("sin(x)", "KERN001", 1'i32),
    ("x + alpha", "KERN001", 5'i32),
    ("x[0]", "KERN001", 2'i32),
    ("x = 1.0", "KERN001", 3'i32),
    ("addr(x)", "KERN001", 1'i32),
    ("x + 2", "KERN001", 5'i32),
    ("for i in 0..3", "KERN001", 1'i32),
    ("while x", "KERN001", 1'i32),
    ("x + 1.0'f64", "KERN001", 5'i32),
    ("x + 1e300", "KERN002", 5'i32)
  ]
  for (exprStr, expectedCode, expectedCol) in badExprs:
    let rep = kapi.parseFieldExpr("bad_rt", exprStr, "tests/kernel/bad.expr", 7'i32, 1'i32)
    doAssert not kapi.isOk(rep), "expected failure for runtime expr: " & exprStr
    doAssert rep.issues.len >= 1
    let iss = rep.issues[0]
    doAssert iss.code == expectedCode, "expected " & expectedCode & " for '" & exprStr & "', got " & iss.code
    doAssert iss.source.path == "tests/kernel/bad.expr"
    doAssert iss.source.line == 7'i32
    doAssert iss.source.column == expectedCol,
      "expected col " & $expectedCol & " for '" & exprStr & "', got " & $iss.source.column
    checkIssueSchemaFields(iss)

  echo "[PASS] runtime parseFieldExpr positive equivalence + ", badExprs.len, " structured KERN001/KERN002 span checks"

# ---------------------------------------------------------------------------
# 8. Invalid graph tests (KERN002) and runtime non-finite tests (NUM001)
# ---------------------------------------------------------------------------
proc testInvalidGraphsAndNonFinite() =
  # Empty ops
  block:
    let k = Kernel(id: Id("empty"), ops: @[])
    let iss = checkVal(k)
    doAssert iss.len == 1 and iss[0].code == "KERN002"
    checkIssueSchemaFields(iss[0])
    let er = checkEval(k, [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32])
    doAssert not kapi.isOk(er) and er.issues[0].code == "KERN002"

  # Empty id
  block:
    let k = Kernel(id: Id(""), ops: @[Instr(op: Op.inputX, a: -1'i32, b: -1'i32, k: 0.0'f32)])
    let iss = checkVal(k)
    doAssert iss.len == 1 and iss[0].code == "KERN002"
    checkIssueSchemaFields(iss[0])

  # Exactly 4096 ops succeeds; 4097 ops fails with KERN002
  block:
    var ops4096 = newSeq[Instr](4096)
    ops4096[0] = Instr(op: Op.inputX, a: -1'i32, b: -1'i32, k: 0.0'f32)
    for i in 1 ..< 4096:
      ops4096[i] = Instr(op: Op.add, a: int32(i - 1), b: 0'i32, k: 0.0'f32)
    let kOk = Kernel(id: Id("max_ok"), ops: ops4096)
    doAssert checkVal(kOk).len == 0
    var ops4097 = ops4096
    ops4097.add(Instr(op: Op.add, a: 4095'i32, b: 0'i32, k: 0.0'f32))
    let kTooBig = Kernel(id: Id("too_big"), ops: ops4097)
    let iss = checkVal(kTooBig)
    doAssert iss.len >= 1 and iss[0].code == "KERN002"
    checkIssueSchemaFields(iss[0])

  # Input with non-(-1) operand or non-zero k
  block:
    let k1 = Kernel(id: Id("bad_in_ab"), ops: @[Instr(op: Op.inputX, a: 0'i32, b: -1'i32, k: 0.0'f32)])
    doAssert checkVal(k1)[0].code == "KERN002"
    let k2 = Kernel(id: Id("bad_in_k"), ops: @[Instr(op: Op.inputY, a: -1'i32, b: -1'i32, k: 1.0'f32)])
    doAssert checkVal(k2)[0].code == "KERN002"

  # Literal with non-(-1) operand or NaN/Inf/-Inf
  block:
    let k1 = Kernel(id: Id("bad_lit_a"), ops: @[Instr(op: Op.literal, a: 0'i32, b: -1'i32, k: 1.0'f32)])
    doAssert checkVal(k1)[0].code == "KERN002"
    for badK in [NaN.float32, Inf.float32, NegInf.float32]:
      let kBad = Kernel(id: Id("bad_lit_nf"), ops: @[Instr(op: Op.literal, a: -1'i32, b: -1'i32, k: badK)])
      let iss = checkVal(kBad)
      doAssert iss.len == 1 and iss[0].code == "KERN002"
      checkIssueSchemaFields(iss[0])

  # Binary op with negative, self, forward, out-of-bounds index, or non-zero k
  block:
    let xNode = Instr(op: Op.inputX, a: -1'i32, b: -1'i32, k: 0.0'f32)
    let badBinaries = [
      Kernel(id: Id("bad_neg_a"), ops: @[xNode, Instr(op: Op.add, a: -1'i32, b: 0'i32, k: 0.0'f32)]),
      Kernel(id: Id("bad_self_a"), ops: @[xNode, Instr(op: Op.add, a: 1'i32, b: 0'i32, k: 0.0'f32)]),
      Kernel(id: Id("bad_fwd_b"), ops: @[xNode, Instr(op: Op.mul, a: 0'i32, b: 2'i32, k: 0.0'f32), xNode]),
      Kernel(id: Id("bad_oob_b"), ops: @[xNode, Instr(op: Op.sub, a: 0'i32, b: 99'i32, k: 0.0'f32)]),
      Kernel(id: Id("bad_bin_k"), ops: @[xNode, Instr(op: Op.add, a: 0'i32, b: 0'i32, k: 2.0'f32)])
    ]
    for bk in badBinaries:
      let iss = checkVal(bk)
      doAssert iss.len >= 1 and iss[0].code == "KERN002", "expected KERN002 for " & string(bk.id)
      checkIssueSchemaFields(iss[0])

  # Non-finite input coordinates -> NUM001
  block:
    let sp = kapi.sphere()
    for badP in [
      [NaN.float32, 0.0'f32, 0.0'f32, 0.0'f32],
      [0.0'f32, Inf.float32, 0.0'f32, 0.0'f32],
      [0.0'f32, 0.0'f32, 0.0'f32, NegInf.float32]
    ]:
      let r1 = checkEval(sp, badP)
      doAssert not kapi.isOk(r1) and r1.issues[0].code == "NUM001"
      checkIssueSchemaFields(r1.issues[0])
      let r2 = kapi.evaluateValue(sp, badP)
      doAssert not kapi.isOk(r2) and r2.issues[0].code == "NUM001"

  # Runtime float32 overflow -> NUM001 with localized span
  block:
    let ovf = kapi.field("overflow_sq", x * x)
    let r1 = checkEval(ovf, [1e25'f32, 0.0'f32, 0.0'f32, 0.0'f32])
    doAssert not kapi.isOk(r1) and r1.issues[0].code == "NUM001"
    doAssert r1.issues[0].source.path == "tests/kernel/run.nim"
    checkIssueSchemaFields(r1.issues[0])
    let r2 = kapi.evaluateValue(ovf, [1e25'f32, 0.0'f32, 0.0'f32, 0.0'f32])
    doAssert not kapi.isOk(r2) and r2.issues[0].code == "NUM001"

  echo "[PASS] invalid graph KERN002 matrix (empty, >4096, bad indices, NaN/Inf, non-zero k) + NUM001 runtime checks"

# ---------------------------------------------------------------------------
# 9. Graph dump & float literal round-trip check + E handoff sample
# ---------------------------------------------------------------------------
proc testDumpAndFloatRoundTrip() =
  let sp = kapi.sphere()
  let dk = kapi.disk()
  let spDump = kapi.dumpGraph(sp)
  let dkDump = kapi.dumpGraph(dk)
  doAssert "kernel sphere (ops: " & $sp.ops.len in spDump
  doAssert "kernel disk (ops: " & $dk.ops.len in dkDump
  doAssert '\r' notin spDump and spDump.endsWith("\n")
  doAssert "src/kernel/api.nim:" in spDump

  # Verify dumpGraph handles broken graphs cleanly without crashing
  let bad = Kernel(id: Id("broken"), ops: @[Instr(op: Op.add, a: 0'i32, b: 1'i32, k: 0.0'f32)])
  let badDump = kapi.dumpGraph(bad)
  doAssert "# validation:" in badDump and "KERN002" in badDump

  # Verify formatFloat32Literal round-trips exactly for representative float32 values
  for v in [0.0'f32, 1.0'f32, -2.0'f32, 0.5'f32, 0.1'f32, 1e-7'f32, 3.1415927'f32]:
    let s = kapi.formatFloat32Literal(v)
    doAssert '.' in s or 'e' in s or 'E' in s
    let back = float32(parseFloat(s))
    doAssert back == v, "float32 round-trip failed for " & $v & " via " & s

  echo "[PASS] dumpGraph (valid + invalid) and float32 literal round-trip"
  echo "--- Sample dumpGraph(sphere()) ---"
  stdout.write(spDump)
  echo "--- Sample dumpGraph(disk()) ---"
  stdout.write(dkDump)

# ---------------------------------------------------------------------------
# 10. Benchmark: evaluateValue vs evaluate (single-call and batch)
# ---------------------------------------------------------------------------
proc testTimingComparison() =
  let sp = kapi.sphere()
  const BatchN = 4096
  when defined(release):
    const SingleN = 100_000
    const BatchIters = 100
  else:
    const SingleN = 20_000
    const BatchIters = 20

  var pts = newSeq[Vec4](BatchN)
  for i in 0 ..< BatchN:
    pts[i] = [
      float32((i * 17) mod 113 - 56) / 19.0'f32,
      float32((i * 31) mod 113 - 56) / 19.0'f32,
      float32((i * 61) mod 113 - 56) / 19.0'f32,
      float32((i * 43) mod 113 - 56) / 19.0'f32
    ]

  var sinkVal = 0.0'f32
  var sinkJet = 0.0'f32

  let t0 = getMonoTime()
  for i in 0 ..< SingleN:
    sinkVal += kapi.evaluateValue(sp, pts[i and (BatchN - 1)]).value
  let t1 = getMonoTime()
  for i in 0 ..< SingleN:
    let j = kapi.evaluate(sp, pts[i and (BatchN - 1)]).value
    sinkJet += j.value + j.d[0]
  let t2 = getMonoTime()

  let singleValMs = float64(inNanoseconds(t1 - t0)) / 1e6
  let singleJetMs = float64(inNanoseconds(t2 - t1)) / 1e6

  let t3 = getMonoTime()
  for iter in 0 ..< BatchIters:
    let r = kapi.evaluateValueBatch(sp, pts)
    sinkVal += r.value[iter and (BatchN - 1)]
  let t4 = getMonoTime()
  for iter in 0 ..< BatchIters:
    let r = kapi.evaluateBatch(sp, pts)
    let j = r.value[iter and (BatchN - 1)]
    sinkJet += j.value + j.d[0]
  let t5 = getMonoTime()

  let batchValMs = float64(inNanoseconds(t4 - t3)) / 1e6
  let batchJetMs = float64(inNanoseconds(t5 - t4)) / 1e6
  let totalBatchSamples = BatchN * BatchIters

  doAssert kapi.isFinite32(sinkVal) and kapi.isFinite32(sinkJet)
  let buildMode = when defined(release): "release" else: "debug"
  echo "[BENCH ", buildMode, "] single (", SingleN, " calls): evaluateValue=",
       formatFloat(singleValMs, ffDecimal, 2), " ms vs evaluate(Jet)=",
       formatFloat(singleJetMs, ffDecimal, 2), " ms (ratio=",
       formatFloat(singleJetMs / max(singleValMs, 1e-9), ffDecimal, 2), "x)"
  echo "[BENCH ", buildMode, "] batch  (", totalBatchSamples, " samples): evaluateValueBatch=",
       formatFloat(batchValMs, ffDecimal, 2), " ms vs evaluateBatch(Jet)=",
       formatFloat(batchJetMs, ffDecimal, 2), " ms (ratio=",
       formatFloat(batchJetMs / max(batchValMs, 1e-9), ffDecimal, 2), "x)"

proc printReferenceSamplesForEmitter() =
  let sp = kapi.sphere()
  let dk = kapi.disk()
  echo "--- Reference test vectors for Ticket E ---"
  for p in [
    [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],
    [1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],
    [-1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],
    [0.0'f32, 1.0'f32, 0.0'f32, 0.0'f32],
    [2.0'f32, 0.0'f32, 0.0'f32, 1.0'f32],
    [-3.25'f32, -1.5'f32, -2.75'f32, -0.5'f32]
  ]:
    let j = kapi.evaluate(sp, p).value
    echo "sphere(", p[0], ", ", p[1], ", ", p[2], ", ", p[3], ") -> val=", j.value, " d=", j.d
  for p in [
    [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],
    [0.6'f32, 0.8'f32, 0.0'f32, 0.0'f32],
    [-1.2'f32, 0.5'f32, 0.0'f32, 0.0'f32]
  ]:
    let j = kapi.evaluate(dk, p).value
    echo "disk(", p[0], ", ", p[1], ", ", p[2], ", ", p[3], ") -> val=", j.value, " d=", j.d

when isMainModule:
  testSphereOracle()
  testFiniteDifferencePerturbation()
  testDisk()
  testBuilderAndMacroEquivalence()
  testCompileRejections()
  testParseFieldExpr()
  testInvalidGraphsAndNonFinite()
  testDumpAndFloatRoundTrip()
  testTimingComparison()
  printReferenceSamplesForEmitter()
  echo "ALL KERNEL TESTS PASSED"
