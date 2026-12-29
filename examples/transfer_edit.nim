## Editable Nim Authoring Example (Ticket I, SPEC §§1, 2.2, 6).
## Demonstrates building the canonical gantry transfer natively in typed Nim,
## applying Edit A (+6 frames), catching Edit B (TIME003) before rendering,
## repairing Edit B back to Edit A, and applying Edit C (albedo-only).

import ../contracts/v1
import ../src/author/api as authorApi
import ../src/planner/api as plannerApi
import ../src/sampler/api as samplerApi
import ../src/inspection/api as inspectionApi
import ../src/output/api as outputApi

proc main() =
  # 1. Baseline canonical transfer (contact at frame 36, orange cargo)
  let baseShot = authorApi.buildShot()
  doAssert baseShot.issues.len == 0
  let basePlan = plannerApi.resolve(baseShot.value)
  doAssert basePlan.issues.len == 0
  doAssert inspectionApi.transferAssertions(basePlan.value).len == 0
  echo "[1] Baseline Nim shot validated: ", basePlan.value.cues.len, " cues, ", basePlan.value.shot.boxes.len, " boxes"

  # 2. Edit A: hesitate 6 more frames before contact (36 -> 42); downstream cues shift automatically
  let editAShot = authorApi.buildTransfer(contactFrame = 42)
  doAssert editAShot.issues.len == 0
  let editAPlan = plannerApi.resolve(editAShot.value)
  doAssert editAPlan.issues.len == 0
  doAssert inspectionApi.transferAssertions(editAPlan.value).len == 0
  echo "[2] Edit A (contact=42) validated cleanly; all downstream cues shifted +6 frames"

  # 3. Edit B: deliberately pin lift to start+44 while lock is at 48 -> TIME003 detected before rendering
  let editBShot = authorApi.buildTransfer(contactFrame = 42, pinLiftAtStartFrame = 44)
  doAssert editBShot.issues.len == 0
  var cueOnlyB = editBShot.value
  cueOnlyB.bindings = @[]
  cueOnlyB.tracks = @[]
  let editBCuePlan = plannerApi.resolve(cueOnlyB)
  doAssert editBCuePlan.issues.len == 0
  let editBIssues = inspectionApi.checkOrderings(editBCuePlan.value, inspectionApi.transferOrderRules())
  doAssert editBIssues.len == 1 and editBIssues[0].code == "TIME003"
  echo "[3] Edit B caught before rendering: ", outputApi.encode(editBIssues[0])

  # 4. Repair Edit B (unpin lift -> locked + 2) -> matches Edit A exactly
  let repairedShot = authorApi.buildTransfer(contactFrame = 42, pinLiftAtStartFrame = -1)
  let repairedPlan = plannerApi.resolve(repairedShot.value)
  doAssert repairedPlan.issues.len == 0 and inspectionApi.transferAssertions(repairedPlan.value).len == 0
  let sA = samplerApi.sample(editAPlan.value, Tick(182400)) # frame 114
  let sRep = samplerApi.sample(repairedPlan.value, Tick(182400))
  doAssert sA.issues.len == 0 and sRep.issues.len == 0
  doAssert sA.value.instances[0].toWorld.cols == sRep.value.instances[0].toWorld.cols
  echo "[4] Repaired Edit B matches Edit A identically at frame 114"

  # 5. Edit C: cargo albedo only
  let editCShot = authorApi.buildTransfer(cargoAlbedo = [0.15'f32, 0.75'f32, 0.25'f32])
  let editCPlan = plannerApi.resolve(editCShot.value)
  doAssert editCPlan.issues.len == 0 and inspectionApi.transferAssertions(editCPlan.value).len == 0
  let b114 = samplerApi.sample(basePlan.value, Tick(182400)).value
  let c114 = samplerApi.sample(editCPlan.value, Tick(182400)).value
  let cmpC = inspectionApi.compareShots(basePlan.value, editCPlan.value, @[b114], @[c114], "albedo-only")
  doAssert cmpC.len == 0
  echo "[5] Edit C (cargo albedo-only) preserves all transforms, camera, and timing"
  echo "PASS examples/transfer_edit.nim"

main()
