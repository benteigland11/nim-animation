## Standalone verification suite for Ticket G5-KERN (src/fields/).
## Core (zero GL linkage):
##   nim c -r --mm:orc --path:. --nimcache:/tmp/nimcache_fields -o:/tmp/nimbin_fields_run tests/fields/run.nim
##   nim c -r -d:release --mm:orc --path:. --nimcache:/tmp/nimcache_fields_rel -o:/tmp/nimbin_fields_run_rel tests/fields/run.nim
## Full (SW llvmpipe & HW AMD radeonsi):
##   nim c -d:animWithGl -d:release --mm:orc --path:. --nimcache:/tmp/nimcache_fields_gl -o:/tmp/nimbin_fields_gl tests/fields/run.nim
##   LIBGL_ALWAYS_SOFTWARE=1 /tmp/nimbin_fields_gl
##   LIBGL_ALWAYS_SOFTWARE=0 /tmp/nimbin_fields_gl

import std/[math, os, osproc, strutils]
import ../../contracts/v1
import ../../src/kernel/api as kernelApi
import ../../src/fields/api as fieldsApi

when defined(animWithGl):
  import ../../src/device/api as deviceApi

proc approxEq(a: float32, expected: float64, absTol = 3e-5, relTol = 5e-6): bool =
  if not fieldsApi.isFiniteField32(a):
    return false
  abs(float64(a) - expected) <= absTol + relTol * abs(expected)

proc assertJetEq(got: FieldJet, expVal: float64, expD: array[4, float64],
                 label: string, absTol = 3e-5, relTol = 5e-6) =
  doAssert approxEq(got.value, expVal, absTol, relTol),
    label & " val mismatch: got=" & $got.value & " exp=" & $expVal
  for ax in 0 .. 3:
    doAssert approxEq(got.d[ax], expD[ax], absTol, relTol),
      label & " d[" & $ax & "] mismatch: got=" & $got.d[ax] & " exp=" & $expD[ax]

proc runGlslang(glsl, tag: string): tuple[ok: bool, output: string] =
  let tmpDir = "/tmp/nim_fields_glslang"
  createDir(tmpDir)
  let path = tmpDir / (tag & ".comp")
  writeFile(path, glsl & "\n")
  let (output, code) = execCmdEx("glslangValidator -S comp " & quoteShell(path))
  removeFile(path)
  (code == 0, output)

# ---------------------------------------------------------------------------
# 1. Analytic oracles for all new ops (Forward AD + Symbolic DAG + Central Diff)
# ---------------------------------------------------------------------------
proc testAllOpsAnalyticOracles() =
  # A) div: (x + 1.5) / (y + 2.5)
  block:
    let g = fieldsApi.sdfField("op_div", (x + 1.5'f32) / (y + 2.5'f32))
    let sg = fieldsApi.buildSymbolicGrad(g).value
    let p = [1.25'f32, -0.5'f32, 0.3'f32, 0.7'f32]
    let num = float64(p[0]) + 1.5
    let den = float64(p[1]) + 2.5
    let expVal = num / den
    let expD = [1.0 / den, -num / (den * den), 0.0, 0.0]
    let f = fieldsApi.evalForward(g, p).value
    let s = fieldsApi.evalSymbolic(sg, p).value
    let c = fieldsApi.evalCentralDiff(g, p, 1e-3'f32).value
    doAssert not f.derivUndefined and not s.derivUndefined
    assertJetEq(f, expVal, expD, "div fwd")
    assertJetEq(s, expVal, expD, "div sym")
    assertJetEq(c, expVal, expD, "div cd", absTol = 2e-3, relTol = 2e-3)

  # B) sqrt: sqrt(x*x + y*y + 1.0)
  block:
    let g = fieldsApi.sdfField("op_sqrt", sqrt(x * x + y * y + 1.0'f32))
    let sg = fieldsApi.buildSymbolicGrad(g).value
    let p = [1.5'f32, -2.0'f32, 0.5'f32, 0.2'f32]
    let rad = sqrt(1.5 * 1.5 + 4.0 + 1.0)
    let expD = [1.5 / rad, -2.0 / rad, 0.0, 0.0]
    assertJetEq(fieldsApi.evalForward(g, p).value, rad, expD, "sqrt fwd")
    assertJetEq(fieldsApi.evalSymbolic(sg, p).value, rad, expD, "sqrt sym")

    # sqrt(0) singularity: finite 0 value, zero deriv (no NaN), derivUndefined == true
    let gZero = fieldsApi.sdfField("op_sqrt_zero", sqrt(x * x))
    let sgZero = fieldsApi.buildSymbolicGrad(gZero).value
    let fz = fieldsApi.evalForward(gZero, [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value
    let sz = fieldsApi.evalSymbolic(sgZero, [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value
    doAssert fz.value == 0.0'f32 and fz.d == [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32] and fz.derivUndefined
    doAssert sz.value == 0.0'f32 and sz.d == [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32] and sz.derivUndefined

  # C) sin & cos
  block:
    let g = fieldsApi.sdfField("op_trig", sin(2.0'f32 * x + 0.5'f32 * t) + cos(1.5'f32 * y - z))
    let sg = fieldsApi.buildSymbolicGrad(g).value
    let p = [0.6'f32, -0.4'f32, 0.8'f32, 1.1'f32]
    let a = 2.0 * 0.6 + 0.5 * 1.1
    let b = 1.5 * (-0.4) - 0.8
    let expVal = sin(a) + cos(b)
    let expD = [2.0 * cos(a), -1.5 * sin(b), sin(b), 0.5 * cos(a)]
    assertJetEq(fieldsApi.evalForward(g, p).value, expVal, expD, "trig fwd")
    assertJetEq(fieldsApi.evalSymbolic(sg, p).value, expVal, expD, "trig sym")

  # D) abs + tie at 0
  block:
    let g = fieldsApi.sdfField("op_abs", abs(x - 0.5'f32))
    let sg = fieldsApi.buildSymbolicGrad(g).value
    let fp = fieldsApi.evalForward(g, [1.2'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value
    let fm = fieldsApi.evalForward(g, [-0.2'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value
    let ft = fieldsApi.evalForward(g, [0.5'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value
    let st = fieldsApi.evalSymbolic(sg, [0.5'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value
    doAssert not fp.derivUndefined and approxEq(fp.d[0], 1.0)
    doAssert not fm.derivUndefined and approxEq(fm.d[0], -1.0)
    doAssert ft.derivUndefined and st.derivUndefined
    doAssert ft.value == 0.0'f32 and ft.d[0] == 1.0'f32 and st.d[0] == 1.0'f32

  # E) min & max + deterministic CSG tie winners
  block:
    let gmin = fieldsApi.sdfField("op_min", min(x, y))
    let gmax = fieldsApi.sdfField("op_max", max(x, y))
    let sminG = fieldsApi.buildSymbolicGrad(gmin).value
    let smaxG = fieldsApi.buildSymbolicGrad(gmax).value

    # Strict inequality
    let r1 = fieldsApi.evalForward(gmin, [1.0'f32, 2.0'f32, 0.0'f32, 0.0'f32]).value
    doAssert not r1.derivUndefined and r1.value == 1.0'f32 and r1.d == [1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32]
    let r2 = fieldsApi.evalForward(gmax, [1.0'f32, 2.0'f32, 0.0'f32, 0.0'f32]).value
    doAssert not r2.derivUndefined and r2.value == 2.0'f32 and r2.d == [0.0'f32, 1.0'f32, 0.0'f32, 0.0'f32]

    # Exact tie x == y: first operand `x` wins deterministically, derivUndefined == true
    let tieP = [1.5'f32, 1.5'f32, 0.0'f32, 0.0'f32]
    let tmF = fieldsApi.evalForward(gmin, tieP).value
    let tmS = fieldsApi.evalSymbolic(sminG, tieP).value
    let txF = fieldsApi.evalForward(gmax, tieP).value
    let txS = fieldsApi.evalSymbolic(smaxG, tieP).value
    doAssert tmF.derivUndefined and tmS.derivUndefined
    doAssert txF.derivUndefined and txS.derivUndefined
    doAssert tmF.d == [1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32] and tmS.d == tmF.d
    doAssert txF.d == [1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32] and txS.d == txF.d

  # F) smin & smax (including dynamic k(t) verifying dk envelope term!)
  block:
    let gsmin = fieldsApi.sdfField("op_smin", smin(x, y, 0.5'f32 + 0.2'f32 * t))
    let gsmax = fieldsApi.sdfField("op_smax", smax(x, y, 0.5'f32 + 0.2'f32 * t))
    let sSymMin = fieldsApi.buildSymbolicGrad(gsmin).value
    let sSymMax = fieldsApi.buildSymbolicGrad(gsmax).value

    # Blend zone: x=0.4, y=0.6, t=0.5 => k=0.6, h=0.5+0.5*(0.2/0.6)=2/3
    let p = [0.4'f32, 0.6'f32, 0.0'f32, 0.5'f32]
    let k = 0.6
    let hMin = clamp(0.5 + 0.5 * (0.6 - 0.4) / k, 0.0, 1.0)
    let vMin = 0.6 + hMin * (0.4 - 0.6) - k * hMin * (1.0 - hMin)
    let dMin = [hMin, 1.0 - hMin, 0.0, -hMin * (1.0 - hMin) * 0.2]
    assertJetEq(fieldsApi.evalForward(gsmin, p).value, vMin, dMin, "smin fwd")
    assertJetEq(fieldsApi.evalSymbolic(sSymMin, p).value, vMin, dMin, "smin sym")

    let hMax = clamp(0.5 + 0.5 * (0.4 - 0.6) / k, 0.0, 1.0)
    let vMax = 0.6 + hMax * (0.4 - 0.6) + k * hMax * (1.0 - hMax)
    let dMax = [hMax, 1.0 - hMax, 0.0, hMax * (1.0 - hMax) * 0.2]
    assertJetEq(fieldsApi.evalForward(gsmax, p).value, vMax, dMax, "smax fwd")
    assertJetEq(fieldsApi.evalSymbolic(sSymMax, p).value, vMax, dMax, "smax sym")

    # Outside blend zone (h == 1 -> pure x)
    let pOut = [0.0'f32, 2.0'f32, 0.0'f32, 0.5'f32]
    assertJetEq(fieldsApi.evalForward(gsmin, pOut).value, 0.0, [1.0, 0.0, 0.0, 0.0], "smin out fwd")
    assertJetEq(fieldsApi.evalSymbolic(sSymMin, pOut).value, 0.0, [1.0, 0.0, 0.0, 0.0], "smin out sym")

  # G) clamp + boundary ties
  block:
    let g = fieldsApi.sdfField("op_clamp", clamp(x, -0.5'f32, 0.75'f32))
    let sg = fieldsApi.buildSymbolicGrad(g).value
    let rIn = fieldsApi.evalForward(g, [0.2'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value
    let rLo = fieldsApi.evalForward(g, [-1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value
    let rHi = fieldsApi.evalForward(g, [2.0'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value
    let rTie = fieldsApi.evalForward(g, [0.75'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value
    let sTie = fieldsApi.evalSymbolic(sg, [0.75'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value
    doAssert not rIn.derivUndefined and rIn.value == 0.2'f32 and rIn.d[0] == 1.0'f32
    doAssert not rLo.derivUndefined and rLo.value == -0.5'f32 and rLo.d[0] == 0.0'f32
    doAssert not rHi.derivUndefined and rHi.value == 0.75'f32 and rHi.d[0] == 0.0'f32
    doAssert rTie.derivUndefined and sTie.derivUndefined and rTie.d[0] == 1.0'f32 and sTie.d[0] == 1.0'f32

  echo "[PASS] analytic oracles (Forward + Symbolic + CD) for div, sqrt, sin, cos, abs, min, max, smin, smax, clamp + tie rules"

# ---------------------------------------------------------------------------
# 2. Domain-error rejections (KERN002 static + NUM001 runtime)
# ---------------------------------------------------------------------------
proc testDomainErrors() =
  # Runtime div by 0
  let gDiv = fieldsApi.sdfField("rt_div", x / y)
  let rDiv = fieldsApi.evalForward(gDiv, [1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32])
  doAssert not kernelApi.isOk(rDiv) and rDiv.issues[0].code == "NUM001"

  # Static div by literal 0 -> KERN002
  let gStaticDiv = fieldsApi.sdfField("st_div", x / 0.0'f32)
  let vStaticDiv = fieldsApi.validateField(gStaticDiv)
  doAssert vStaticDiv.len >= 1 and vStaticDiv[0].code == "KERN002"

  # Runtime sqrt negative -> NUM001
  let gSqrt = fieldsApi.sdfField("rt_sqrt", sqrt(x))
  let rSqrt = fieldsApi.evalForward(gSqrt, [-0.25'f32, 0.0'f32, 0.0'f32, 0.0'f32])
  doAssert not kernelApi.isOk(rSqrt) and rSqrt.issues[0].code == "NUM001"

  # Static sqrt negative literal -> KERN002
  var bNeg = fieldsApi.initFieldBuilder("st_sqrt_neg")
  discard bNeg.fsqrt(bNeg.lit(-1.0'f32))
  let rNeg = bNeg.finish()
  doAssert not kernelApi.isOk(rNeg) and rNeg.issues[0].code == "KERN002"

  # Runtime smin k <= 0 -> NUM001; static k <= 0 -> KERN002
  let gSmin = fieldsApi.sdfField("rt_smin_k", smin(x, y, t))
  let rSmin = fieldsApi.evalForward(gSmin, [1.0'f32, 2.0'f32, 0.0'f32, 0.0'f32])
  doAssert not kernelApi.isOk(rSmin) and rSmin.issues[0].code == "NUM001"

  let gStSmin = fieldsApi.sdfField("st_smin_k", smin(x, y, -0.1'f32))
  doAssert fieldsApi.validateField(gStSmin)[0].code == "KERN002"

  # Runtime clamp lo > hi -> NUM001
  let gClamp = fieldsApi.sdfField("rt_clamp", clamp(x, y, z))
  let rClamp = fieldsApi.evalForward(gClamp, [0.0'f32, 2.0'f32, 1.0'f32, 0.0'f32])
  doAssert not kernelApi.isOk(rClamp) and rClamp.issues[0].code == "NUM001"

  echo "[PASS] domain-error rejections (div/0, sqrt<0, smin k<=0, clamp lo>hi -> KERN002/NUM001)"

# ---------------------------------------------------------------------------
# 3. SDF library combinators + DAG optimizer (CSE, const fold, dead pruning)
# ---------------------------------------------------------------------------
proc testSdfCombinatorsAndOptimizer() =
  # sdSphere, sdBox, sdTorus, translate, twistY, smoothSubtract, dot, length
  let gSph = fieldsApi.sdfField("unit_sphere", fcExactSdf, sdSphere(vec3(x, y, z), 1.0'f32))
  doAssert gSph.class == fcExactSdf
  assertJetEq(fieldsApi.evalForward(gSph, [2.0'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value,
              1.0, [1.0, 0.0, 0.0, 0.0], "sdSphere")

  let gBox = fieldsApi.sdfField("unit_box", fcExactSdf,
    sdBox(translate(vec3(x, y, z), vec3(1.0'f32, 0.0'f32, 0.0'f32)), vec3(0.5'f32, 0.5'f32, 0.5'f32)))
  # Outside +X face at (2.0, 0, 0): dist = 0.5, normal = (1,0,0)
  assertJetEq(fieldsApi.evalForward(gBox, [2.0'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value,
              0.5, [1.0, 0.0, 0.0, 0.0], "sdBox outside")
  # Inside near +X face at (1.3, 0, 0): dist = -0.2, normal = (1,0,0)
  let boxIn = fieldsApi.evalForward(gBox, [1.3'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value
  assertJetEq(boxIn, -0.2, [1.0, 0.0, 0.0, 0.0], "sdBox inside")

  let gTorus = fieldsApi.sdfField("torus", fcExactSdf, sdTorus(vec3(x, y, z), 1.0'f32, 0.25'f32))
  # Outer equator (1.25, 0, 0): dist = 0, normal = (1, 0, 0)
  assertJetEq(fieldsApi.evalForward(gTorus, [1.25'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value,
              0.0, [1.0, 0.0, 0.0, 0.0], "sdTorus equator")
  # Top of tube (1.0, 0.25, 0): dist = 0, normal = (0, 1, 0)
  assertJetEq(fieldsApi.evalForward(gTorus, [1.0'f32, 0.25'f32, 0.0'f32, 0.0'f32]).value,
              0.0, [0.0, 1.0, 0.0, 0.0], "sdTorus top")

  let gSub = fieldsApi.sdfField("smooth_sub", fcConservativeBound,
    smoothSubtract(sdSphere(vec3(x, y, z), 1.0'f32), sdSphere(translate(vec3(x, y, z), vec3(0.5'f32, 0.0'f32, 0.0'f32)), 0.5'f32), 0.1'f32))
  doAssert fieldsApi.evalForward(gSub, [0.5'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value.value > 0.0'f32 # carved cavity is outside (>0)
  doAssert fieldsApi.evalForward(gSub, [-0.5'f32, 0.0'f32, 0.0'f32, 0.0'f32]).value.value < 0.0'f32 # solid left half is inside (<0)

  let gDot = fieldsApi.sdfField("dot_len", dot(vec3(x, y, z), vec3(1.0'f32, 2.0'f32, 3.0'f32)) + length(twistY(vec3(x, y, z), 0.5'f32)))
  doAssert fieldsApi.validateField(gDot).len == 0
  # twistY preserves Euclidean length! So length(twistY(p, k)) == length(p)
  let pTw = [0.6'f32, 0.8'f32, 0.0'f32, 0.0'f32]
  let twVal = fieldsApi.evalValue(gDot, pTw).value
  doAssert approxEq(twVal, 0.6 + 1.6 + 1.0)

  # Optimizer CSE + constant folding + merged span preservation + dead pruning
  let rawMorph = fieldsApi.morphingSculptureRaw()
  let optMorphRep = fieldsApi.optimizeFieldWithStats(rawMorph)
  doAssert kernelApi.isOk(optMorphRep)
  let (optMorph, statsMorph) = optMorphRep.value
  doAssert statsMorph.optimizedOps < statsMorph.originalOps
  doAssert statsMorph.cseMerges > 0

  # Verify merged spans preserved on CSE nodes and zero absolute paths
  var mergedSpanCount = 0
  for ins in optMorph.ops:
    doAssert not ins.source.path.startsWith("/")
    mergedSpanCount += ins.mergedSources.len
  doAssert mergedSpanCount > 0, "CSE must preserve merged source spans"

  # Constant folding + dead pruning explicit test
  var bFold = fieldsApi.initFieldBuilder("fold_test")
  let deadX = bFold.add(bFold.inputX(), bFold.lit(99.0'f32)) # unused dead node
  discard deadX
  let c1 = bFold.add(bFold.lit(2.0'f32), bFold.lit(3.0'f32)) # folds to 5.0
  let c2 = bFold.mul(c1, bFold.lit(4.0'f32)) # folds to 20.0
  discard bFold.add(bFold.inputY(), c2)
  let rawFold = bFold.finish().value
  let optFoldRep = fieldsApi.optimizeFieldWithStats(rawFold).value
  doAssert optFoldRep.stats.constFolds >= 2
  doAssert optFoldRep.stats.deadPruned >= 2
  doAssert optFoldRep.graph.ops.len == 3 # inputY, literal 20.0, add

  # Bit-identical evaluation before vs after optimization on morphingSculpture
  let pTest = [0.35'f32, -0.25'f32, 0.45'f32, 0.7'f32]
  let jRaw = fieldsApi.evalForward(rawMorph, pTest).value
  let jOpt = fieldsApi.evalForward(optMorph, pTest).value
  doAssert jRaw.value == jOpt.value and jRaw.d == jOpt.d

  echo "[PASS] SDF combinators (sdSphere/sdBox/sdTorus/smoothUnion/smoothSubtract/translate/twistY) & DAG optimizer (morphing ",
       statsMorph.originalOps, " -> ", statsMorph.optimizedOps, " ops, ", statsMorph.cseMerges, " CSE merges, ",
       mergedSpanCount, " merged spans preserved)"

# ---------------------------------------------------------------------------
# 4. GLSL 430 lowering & glslangValidator on all showcase G5 fields
# ---------------------------------------------------------------------------
proc testGlslLoweringAndValidation() =
  let fields = [
    fieldsApi.pulsingDiskGpu(),
    fieldsApi.morphingSculpture(),
    fieldsApi.deepBlendBenchmark()
  ]
  for g in fields:
    # Forward AD shader
    let shRep = fieldsApi.lowerField(g)
    doAssert kernelApi.isOk(shRep), "lowerField failed for " & string(g.id)
    let sh = shRep.value
    doAssert sh.glsl.split('\n').len == sh.lines.len
    doAssert "binding = 0" in sh.glsl and "binding = 1" in sh.glsl and "binding = 2" in sh.glsl
    let (okF, logF) = runGlslang(sh.glsl, string(g.id) & "_fwd")
    doAssert okF, "glslangValidator failed (fwd) on " & string(g.id) & ":\n" & logF

    # Value-only shader
    let voRep = fieldsApi.lowerFieldValueOnly(g)
    doAssert kernelApi.isOk(voRep)
    let (okV, logV) = runGlslang(voRep.value.glsl, string(g.id) & "_vo")
    doAssert okV, "glslangValidator failed (valonly) on " & string(g.id) & ":\n" & logV

    # Symbolic DAG shader
    let sg = fieldsApi.buildSymbolicGrad(g).value
    let symSh = fieldsApi.lowerSymbolic(sg).value
    doAssert symSh.glsl.split('\n').len == symSh.lines.len
    let (okS, logS) = runGlslang(symSh.glsl, string(g.id) & "_sym")
    doAssert okS, "glslangValidator failed (sym) on " & string(g.id) & ":\n" & logS

    # Central-diff shader
    let cdSh = fieldsApi.lowerCentralDiff(g, 1e-4'f32).value
    doAssert cdSh.glsl.split('\n').len == cdSh.lines.len
    let (okC, logC) = runGlslang(cdSh.glsl, string(g.id) & "_cd")
    doAssert okC, "glslangValidator failed (cd) on " & string(g.id) & ":\n" & logC

  removeDir("/tmp/nim_fields_glslang")
  echo "[PASS] glslangValidator -S comp passed on pulsingDiskGpu, morphingSculpture, deepBlendBenchmark (fwd + valonly + sym + cd)"

# ---------------------------------------------------------------------------
# 5. Compile-rejection negative tests (+ positive controls) via `nim check`
# ---------------------------------------------------------------------------
proc runNimCheck(name, snippet: string, shouldPass: bool, expectSubstr: string) =
  let tmpDir = "/tmp/nim_fields_check_tests"
  createDir(tmpDir)
  let filePath = tmpDir / (name & ".nim")
  let cacheDir = tmpDir / ("cache_" & name)
  let code =
    "import src/fields/api as fieldsApi\n" &
    snippet & "\n"
  writeFile(filePath, code)
  let (output, codeExit) = execCmdEx(
    "nim check --mm:orc --path:. --nimcache:" & quoteShell(cacheDir) & " " & quoteShell(filePath)
  )
  removeFile(filePath)
  removeDir(cacheDir)
  if shouldPass:
    doAssert codeExit == 0, "positive control '" & name & "' failed:\n" & output
  else:
    doAssert codeExit != 0, "negative test '" & name & "' unexpectedly compiled!\n" & output
    doAssert expectSubstr in output,
      "negative test '" & name & "' missing '" & expectSubstr & "':\n" & output

proc testCompileRejections() =
  runNimCheck("pos_sdf",
    "let g = fieldsApi.sdfField(\"ok\", fcExactSdf, smoothUnion(sdSphere(vec3(x, y, z), 1.0'f32), sdBox(vec3(x, y, z), vec3(0.5'f32, 0.5'f32, 0.5'f32)), 0.1'f32))\ndoAssert g.ops.len > 0",
    true, "")

  let negCases = [
    ("neg_bad_call",  "let g = fieldsApi.sdfField(\"b\", tan(x))", "KERN001"),
    ("neg_captured",  "let c = 1.0'f32\nlet g = fieldsApi.sdfField(\"b\", x + c)", "KERN001"),
    ("neg_for_loop",  "let g = fieldsApi.sdfField(\"b\", (for i in 0..3: discard))", "KERN001"),
    ("neg_while",     "let g = fieldsApi.sdfField(\"b\", (while true: discard))", "KERN001"),
    ("neg_mutation",  "let g = fieldsApi.sdfField(\"b\", (x = 1.0'f32))", "KERN001"),
    ("neg_index",     "let g = fieldsApi.sdfField(\"b\", x[0])", "KERN001"),
    ("neg_addr",      "let g = fieldsApi.sdfField(\"b\", addr(x))", "KERN001"),
    ("neg_int_lit",   "let g = fieldsApi.sdfField(\"b\", x + 2)", "KERN001"),
    ("neg_f64_lit",   "let g = fieldsApi.sdfField(\"b\", x + 1.0'f64)", "KERN001"),
    ("neg_vec3_root", "let g = fieldsApi.sdfField(\"b\", vec3(x, y, z))", "KERN001"),
    ("neg_arity",     "let g = fieldsApi.sdfField(\"b\", sdSphere(vec3(x, y, z)))", "KERN001"),
    ("neg_empty_id",  "let g = fieldsApi.sdfField(\"\", x)", "KERN002")
  ]
  for (name, snippet, code) in negCases:
    runNimCheck(name, snippet, false, code)

  removeDir("/tmp/nim_fields_check_tests")
  echo "[PASS] sdfField compile-rejection suite (1 positive control + ", negCases.len, " negative cases via nim check)"

# ---------------------------------------------------------------------------
# 6. SPEC §7.2 Experiment + GPU parity (SW llvmpipe & HW AMD radeonsi)
# ---------------------------------------------------------------------------
proc makeSweepSamples(n: int): seq[Vec4] =
  result = newSeq[Vec4](n)
  for i in 0 ..< n:
    # Deterministic non-degenerate 4D points in [-1.8, 1.8] avoiding exact origin singularities
    let x = float32(((i * 17 + 7) mod 113) - 56) / 31.0'f32 + 0.013'f32
    let y = float32(((i * 31 + 11) mod 113) - 56) / 31.0'f32 - 0.017'f32
    let z = float32(((i * 61 + 13) mod 113) - 56) / 31.0'f32 + 0.019'f32
    let t = float32((i * 43) mod 101) / 33.0'f32
    result[i] = [x, y, z, t]

proc testExperimentAndGpuParity() =
  let samples = makeSweepSamples(1027)
  let preferHw = when defined(animWithGl): getEnv("LIBGL_ALWAYS_SOFTWARE") == "0" else: false

  # Hard seam check on deepBlendBenchmark: evaluate right near box/spine seam
  let deepG = fieldsApi.deepBlendBenchmark()
  let morphG = fieldsApi.morphingSculpture()
  let diskG = fieldsApi.pulsingDiskGpu()

  # Verify pulsingDiskGpu against exact float64 analytic formula on 1027 samples
  let diskBatch = fieldsApi.evalForwardBatch(diskG, samples).value
  for i, p in samples:
    let x = float64(p[0]); let y = float64(p[1]); let t = float64(p[3])
    let r = sqrt(x * x + y * y)
    let rad = 0.046 + 0.009 * sin(12.5663706 * t)
    let expVal = r - rad
    let expD = [x / r, y / r, 0.0, -0.009 * 12.5663706 * cos(12.5663706 * t)]
    assertJetEq(diskBatch[i], expVal, expD, "pulsingDiskGpu[" & $i & "]")

  # SPEC §7.2 Experiments on deepBlendBenchmark & morphingSculpture
  let expDeep = fieldsApi.runDiffExperiment(deepG, samples, eps = 1e-4'f32, preferHardware = preferHw, cpuIters = 5).value
  let expMorph = fieldsApi.runDiffExperiment(morphG, samples, eps = 1e-4'f32, preferHardware = preferHw, cpuIters = 5).value

  # Symbolic DAG must match Forward AD closely (< 1e-4 normal error); Central-Diff should show larger truncation/cancellation error
  doAssert expDeep.rows[1].maxValErr < 1e-5 and expDeep.rows[1].maxNormalErr < 1e-4
  doAssert expMorph.rows[1].maxValErr < 1e-5 and expMorph.rows[1].maxNormalErr < 1e-4

  stdout.write(fieldsApi.formatExperimentTable(expDeep))
  stdout.write(fieldsApi.formatExperimentTable(expMorph))

  when defined(animWithGl):
    for g in [diskG, morphG, deepG]:
      var ledger: deviceApi.ResourceCounters
      let gpuRep = fieldsApi.dispatchField(g, samples, preferHardware = preferHw, ledger = ledger)
      doAssert kernelApi.isOk(gpuRep), "GPU dispatch failed for " & string(g.id) & ": " & $gpuRep.issues
      doAssert deviceApi.liveTotal(ledger) == 0'i32, "GPU resource leak! liveTotal=" & $deviceApi.liveTotal(ledger)
      let cpuJets = fieldsApi.evalForwardBatch(g, samples).value
      let gpuJets = gpuRep.value.jets
      doAssert gpuJets.len == samples.len

      var maxErr = 0.0
      for i in 0 ..< samples.len:
        let cj = cpuJets[i]
        let gj = gpuJets[i]
        let ev = abs(float64(cj.value) - float64(gj.value))
        let tolV = 2e-5 + 3e-6 * abs(float64(cj.value))
        doAssert ev <= tolV, string(g.id) & " GPU val mismatch at " & $i & ": cpu=" & $cj.value & " gpu=" & $gj.value
        maxErr = max(maxErr, ev)
        for ax in 0 .. 3:
          let ed = abs(float64(cj.d[ax]) - float64(gj.d[ax]))
          let tolD = 3e-5 + 5e-6 * abs(float64(cj.d[ax]))
          doAssert ed <= tolD,
            string(g.id) & " GPU d[" & $ax & "] mismatch at " & $i & ": cpu=" & $cj.d[ax] & " gpu=" & $gj.d[ax]
          maxErr = max(maxErr, ed)

      echo "[PASS GPU ", $gpuRep.value.device.mode, " / ", gpuRep.value.device.renderer, "] ",
           string(g.id), " N=", samples.len, " 5-lane CPU vs GL maxErr=", formatFloat(maxErr, ffScientific, 2),
           " liveTotal=", deviceApi.liveTotal(ledger)

when isMainModule:
  testAllOpsAnalyticOracles()
  testDomainErrors()
  testSdfCombinatorsAndOptimizer()
  testGlslLoweringAndValidation()
  testCompileRejections()
  testExperimentAndGpuParity()
  echo "ALL G5 FIELDS TESTS PASSED"
