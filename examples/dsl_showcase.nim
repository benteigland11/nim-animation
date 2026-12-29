## G5 Declarative DSL + Differentiable SDF Showcase (SPEC §§2.2, 6, 7.2, 13).
## Demonstrates:
##   1. Compile-time-validated `shot` / `defineShotSpec` / `expect` declarative DSL
##   2. Edit A (1-line parametric delay), Edit B (TIME003 ordering failure + repair),
##      and Edit C (1-line cargo albedo swap)
##   3. Differentiable `sdfField` + DAG CSE optimization + forward vs symbolic AD
##
## Pure core Nim (ZERO GL/EGL dependencies).

import std/math
import ../contracts/v1
import ../src/dsl/api as dslApi
import ../src/clock/api as clockApi
import ../src/sampler/api as samplerApi
import ../src/fields/api as fieldsApi

func cueTick(plan: Plan, name: string): int64 =
  for c in plan.cues:
    if string(c.id) == name:
      return int64(c.tick)
  -1'i64

proc main() =
  # 1. Canonical baseline transfer shot authored in the declarative DSL
  let baseSpec = dslApi.buildTransferSpecDsl()
  let basePlanRep = dslApi.verifyShotSpec(baseSpec)
  doAssert basePlanRep.issues.len == 0, "Baseline DSL shot failed: " & $basePlanRep.issues
  let basePlan = basePlanRep.value
  doAssert cueTick(basePlan, "start") == 0'i64
  doAssert cueTick(basePlan, "contact") == 57600'i64
  doAssert cueTick(basePlan, "locked") == 67200'i64
  doAssert cueTick(basePlan, "lift") == 70400'i64
  doAssert cueTick(basePlan, "park") == 361600'i64

  # Sample frame 114 (tick 182400) — cargo at cross midpoint [0, 1.3, 0]
  let tk114 = clockApi.tickAt(114'i64, basePlan.shot.rate).value
  let snap114 = samplerApi.sample(basePlan, tk114).value
  var foundCargo = false
  for inst in snap114.instances:
    if string(inst.id) == "cargo":
      foundCargo = true
      doAssert abs(inst.toWorld.cols[3][0]) < 1e-5'f32
      doAssert abs(inst.toWorld.cols[3][1] - 1.3'f32) < 1e-5'f32
      doAssert abs(inst.toWorld.cols[3][2]) < 1e-5'f32
  doAssert foundCargo

  # 2. Edit A: 1-line parametric delay (+6 frames = +9600 ticks downstream)
  let editASpec = dslApi.buildTransferSpecDsl(contactFrame = 42)
  let editARep = dslApi.verifyShotSpec(editASpec)
  doAssert editARep.issues.len == 0, "Edit A DSL shot failed: " & $editARep.issues
  doAssert cueTick(editARep.value, "start") == 0'i64
  doAssert cueTick(editARep.value, "contact") == 57600'i64 + 9600'i64
  doAssert cueTick(editARep.value, "locked") == 67200'i64 + 9600'i64
  doAssert cueTick(editARep.value, "lift") == 70400'i64 + 9600'i64
  doAssert cueTick(editARep.value, "park") == 361600'i64 + 9600'i64

  # 3. Edit B: ordering violation caught cleanly as TIME003 via `expect`
  let brokenSpec = dslApi.shotSpec("transfer_edit_b", fps = 30, frames = 240):
    camera eye = (4, 3.3, 7), target = (0, 1, 0), up = (0, 1, 0), vfov = 0.62, near = 0.1, far = 40
    box cargo, at = (-1, 0.3, 0), size = (0.8, 0.6, 0.6), color = (0.9, 0.3, 0.04)
    box floor, at = (0, -0.05, 0), size = (12, 0.1, 12), color = (0.12, 0.15, 0.2)
    box head,  at = (-1, 1.7, 0), size = (0.52, 0.2, 0.46), color = (0.08, 0.55, 0.55)
    at start = 0
    after contact = start + 42
    after locked  = contact + 6
    at lift = 44
    after high = lift + 30
    expect locked <= lift, delta = 2

  let brokenRep = dslApi.verifyShotSpec(brokenSpec)
  doAssert brokenRep.issues.len == 1, "Expected 1 TIME003 issue for Edit B, got " & $brokenRep.issues.len
  doAssert brokenRep.issues[0].code == "TIME003", "Expected TIME003, got " & brokenRep.issues[0].code

  # Localized 1-line repair: `after lift = locked + 2`
  let repairedSpec = dslApi.shotSpec("transfer_edit_b_repaired", fps = 30, frames = 240):
    camera eye = (4, 3.3, 7), target = (0, 1, 0), up = (0, 1, 0), vfov = 0.62, near = 0.1, far = 40
    box cargo, at = (-1, 0.3, 0), size = (0.8, 0.6, 0.6), color = (0.9, 0.3, 0.04)
    box floor, at = (0, -0.05, 0), size = (12, 0.1, 12), color = (0.12, 0.15, 0.2)
    box head,  at = (-1, 1.7, 0), size = (0.52, 0.2, 0.46), color = (0.08, 0.55, 0.55)
    at start = 0
    after contact = start + 42
    after locked  = contact + 6
    after lift    = locked + 2
    after high    = lift + 30
    expect locked <= lift, delta = 2

  let repairedRep = dslApi.verifyShotSpec(repairedSpec)
  doAssert repairedRep.issues.len == 0, "Repaired Edit B should succeed: " & $repairedRep.issues

  # 4. Edit C: 1-line cargo albedo change preserves all cues identically
  let editCSpec = dslApi.buildTransferSpecDsl(cargoAlbedo = [0.18'f32, 0.45'f32, 0.92'f32])
  let editCRep = dslApi.verifyShotSpec(editCSpec)
  doAssert editCRep.issues.len == 0
  doAssert cueTick(editCRep.value, "contact") == cueTick(basePlan, "contact")
  doAssert cueTick(editCRep.value, "park") == cueTick(basePlan, "park")

  # 5. Differentiable `sdfField` + DAG CSE + Forward vs Symbolic AD check
  let rawSdf = fieldsApi.sdfField("dsl_pulsing_blend", fieldsApi.fcConservativeBound,
    smoothUnion(
      sdSphere(translate(vec3(x, y, z), vec3(0.3'f32 * sin(t), 0.0'f32, 0.0'f32)), 0.5'f32),
      sdBox(translate(vec3(x, y, z), vec3(-0.3'f32, 0.0'f32, 0.0'f32)), vec3(0.35'f32, 0.35'f32, 0.35'f32)),
      0.2'f32
    )
  )
  let optRep = fieldsApi.optimizeFieldWithStats(rawSdf)
  doAssert optRep.issues.len == 0
  let symRep = fieldsApi.buildSymbolicGrad(optRep.value.graph)
  doAssert symRep.issues.len == 0

  let pt = [0.25'f32, 0.15'f32, -0.10'f32, 0.4'f32]
  let jf = fieldsApi.evalForward(optRep.value.graph, pt).value
  let js = fieldsApi.evalSymbolic(symRep.value, pt).value
  doAssert abs(jf.value - js.value) < 1e-6'f32
  for k in 0 .. 3:
    doAssert abs(jf.d[k] - js.d[k]) < 1e-5'f32

  echo "PASS examples/dsl_showcase (Baseline + Edit A + Edit B TIME003/repair + Edit C + sdfField ops " &
    $optRep.value.stats.originalOps & "->" & $optRep.value.stats.optimizedOps & ")"

when isMainModule:
  main()
