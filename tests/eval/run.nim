## Standalone test suite for Ticket G5-EVAL (src/eval/api.nim).
## Run:
##   nim c -r --mm:orc --path:. --nimcache:/tmp/nimcache_eval -o:/tmp/nimbin_eval_run tests/eval/run.nim
##   nim c -r -d:release --mm:orc --path:. --nimcache:/tmp/nimcache_eval_rel -o:/tmp/nimbin_eval_run_rel tests/eval/run.nim

import std/[json, os, strutils, tables]
import ../../src/eval/api
import ../../src/output/api as outputApi

proc main() =
  let report = api.runEvalSuite(
    width = api.DefaultEvalWidth,
    height = api.DefaultEvalHeight,
    seed = api.DefaultEvalSeed
  )

  # 1. Verify all 6 SPEC §16 held-out briefs executed and passed
  doAssert report.version == api.EvalReportVersion
  doAssert report.briefs.len == 6

  let expectedIds = @[
    "hinged_door",
    "gripper_transfer",
    "flexing_fin",
    "localized_material",
    "orbit_visibility",
    "moving_implicit"
  ]

  for i, br in report.briefs:
    doAssert br.id == expectedIds[i], "Unexpected brief id: " & br.id
    doAssert br.baseline.passed, br.id & " baseline failed: " & $br.baseline.violations
    doAssert br.revision1.passed, br.id & " rev1 failed: " & $br.revision1.violations
    doAssert br.revision2.passed, br.id & " rev2 failed: " & $br.revision2.violations
    doAssert br.adversarialTrap.caught, br.id & " adversarial trap was NOT caught!"
    doAssert br.adversarialTrap.localized, br.id & " adversarial trap was NOT localized!"
    doAssert br.antiCheatCaught, br.id & " anti-cheat object deletion was NOT caught!"
    doAssert br.passed, br.id & " overall failed"

  doAssert report.allBriefsPassed
  doAssert report.allAntiCheatPassed
  doAssert report.totalFramesRendered > 0
  echo "[PASS] All 6 SPEC §16 held-out briefs (baseline + 2 revisions + adversarial trap + anti-cheat)"

  # 2. Verify all 4 ablation conditions and full-loop dominance over ablations
  doAssert report.ablations.len == 4
  var byCond = initTable[AblationCondition, AblationConditionSummary]()
  for ab in report.ablations:
    byCond[ab.condition] = ab
    doAssert ab.totalInjected == 12

  let fullLoop = byCond[acFullLoop]
  let noDiag   = byCond[acNoDiagnostics]
  let noRender = byCond[acNoRenderFeedback]
  let naive    = byCond[acNaiveUnchecked]

  doAssert fullLoop.caughtCount == 12
  doAssert fullLoop.localizedCount == 12
  doAssert abs(fullLoop.catchRate - 1.0) < 1e-9
  doAssert abs(fullLoop.meanRepairSteps - 1.0) < 1e-9

  doAssert noDiag.caughtCount == 6
  doAssert noRender.caughtCount == 6
  doAssert naive.caughtCount == 0
  doAssert fullLoop.catchRate > noDiag.catchRate
  doAssert fullLoop.catchRate > noRender.catchRate
  doAssert noDiag.catchRate > naive.catchRate
  doAssert noRender.catchRate > naive.catchRate
  doAssert fullLoop.meanRepairSteps < noDiag.meanRepairSteps
  doAssert fullLoop.meanRepairSteps < noRender.meanRepairSteps
  doAssert noDiag.meanRepairSteps < naive.meanRepairSteps

  # Verify all 7 failure taxonomy categories appear across the 12 ablation cases
  var seenCats = initTable[FailureCategory, int]()
  for c in fullLoop.cases:
    seenCats[c.category] = seenCats.getOrDefault(c.category, 0) + 1
  for cat in FailureCategory:
    doAssert seenCats.getOrDefault(cat, 0) >= 1,
      "FailureCategory not exercised in ablation matrix: " & api.categoryName(cat)
  echo "[PASS] 4-condition ablation matrix & all 7 SPEC §16 failure categories verified"

  # 3. Verify deterministic JSON and Markdown report serialization & atomic write
  let jsonText = api.encodeEvalReportJson(report)
  doAssert jsonText.endsWith("\n") and '\r' notin jsonText
  let parsed = parseJson(jsonText)
  doAssert parsed["version"].getInt() == 1
  doAssert parsed["allBriefsPassed"].getBool()
  doAssert parsed["allAntiCheatPassed"].getBool()
  doAssert parsed["briefs"].len == 6
  doAssert parsed["ablations"].len == 4
  doAssert parsed["ablations"][0]["condition"].getStr() == "full_typed_diag_visual"
  doAssert parsed["ablations"][0]["caughtCount"].getInt() == 12

  let mdText = api.encodeEvalReportMd(report)
  doAssert mdText.endsWith("\n") and '\r' notin mdText
  doAssert "hinged_door" in mdText
  doAssert "gripper_transfer" in mdText
  doAssert "flexing_fin" in mdText
  doAssert "localized_material" in mdText
  doAssert "orbit_visibility" in mdText
  doAssert "moving_implicit" in mdText
  doAssert "full_typed_diag_visual" in mdText
  doAssert "naive_unchecked" in mdText

  let tmpDir = joinPath(getTempDir(), "nim_anim_test_eval_" & $getCurrentProcessId())
  createDir(tmpDir)
  try:
    let jsonPath = joinPath(tmpDir, "eval_report.json")
    let mdPath = joinPath(tmpDir, "eval_report.md")
    doAssert outputApi.writeTextFileAtomic(jsonPath, jsonText, "eval JSON").len == 0
    doAssert outputApi.writeTextFileAtomic(mdPath, mdText, "eval MD").len == 0
    doAssert readFile(jsonPath) == jsonText
    doAssert readFile(mdPath) == mdText
  finally:
    if dirExists(tmpDir):
      removeDir(tmpDir)

  echo "[PASS] Deterministic JSON & Markdown report generation + atomic write"
  echo ""
  echo mdText.strip()
  echo "ALL G5-EVAL TESTS PASSED"

main()
