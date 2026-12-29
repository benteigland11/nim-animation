## Incremental port assignment and driver verification harness (Ticket I).
## Assigns ALL 13/13 ports in contracts/ports.nim:
## - 12/13 ports in --core (zero GL/EGL headers or libraries), including ports.Draw (V).
## - 13/13 ports in --full (-d:animWithGl), adding ports.Dispatch (D).

import std/[json, os, strutils]
import ../../contracts/v1
import ../../contracts/ports
import ../../src/math/api as mathApi
import ../../src/clock/api as clockApi
import ../../src/reader/api as readerApi
import ../../src/author/api as authorApi
import ../../src/planner/api as plannerApi
import ../../src/sampler/api as samplerApi
import ../../src/reference/api as refApi
import ../../src/output/api as outputApi
import ../../src/inspection/api as inspectionApi
import ../../src/kernel/api as kernelApi
import ../../src/emitter/api as emitterApi
import ../../src/layout/api as layoutApi
when defined(animWithGl):
  import ../../src/device/api as deviceApi
import ../../src/driver/[cli, digest, protocol]

proc `==`(a, b: Id): bool {.inline.} = string(a) == string(b)
proc `==`(a, b: Tick): bool {.inline.} = int64(a) == int64(b)

proc verifyPortAssignments() =
  ## Direct port assignments matching contracts/ports.nim exactly (13/13 ports).
  let
    pReadShot: ports.ReadShot = readerApi.readShot
    pBuildShot: ports.BuildShot = authorApi.buildShot
    pResolve: ports.Resolve = plannerApi.resolve
    pSample: ports.Sample = samplerApi.sample
    pDraw: ports.Draw = refApi.draw
    pInspect: ports.Inspect = inspectionApi.inspect
    pSave: ports.Save = outputApi.save
    pEncode: ports.Encode = outputApi.encode
    pValidate: ports.Validate = kernelApi.validate
    pEvaluate: ports.Evaluate = kernelApi.evaluate
    pLower: ports.Lower = emitterApi.lower
    pPackScene: ports.PackScene = layoutApi.packScene

  when defined(animWithGl):
    let pDispatch: ports.Dispatch = deviceApi.dispatch
    doAssert pDispatch != nil
  else:
    var pDispatch: ports.Dispatch = nil
    doAssert pDispatch == nil

  doAssert pReadShot != nil
  doAssert pBuildShot != nil
  doAssert pResolve != nil
  doAssert pSample != nil
  doAssert pDraw != nil
  doAssert pInspect != nil
  doAssert pSave != nil
  doAssert pEncode != nil
  doAssert pValidate != nil
  doAssert pEvaluate != nil
  doAssert pLower != nil
  doAssert pPackScene != nil

  # Smoke test G1+G2 pipeline through ports: ReadShot & BuildShot -> Resolve -> Sample -> Draw -> Inspect -> Save
  let jsonText = readFile("contracts/transfer.json")
  let rShot = pReadShot(jsonText, "contracts/transfer.json")
  let aShot = pBuildShot()
  doAssert rShot.issues.len == 0 and aShot.issues.len == 0

  let rPlan = pResolve(rShot.value)
  let aPlan = pResolve(aShot.value)
  doAssert rPlan.issues.len == 0 and aPlan.issues.len == 0

  let t114 = clockApi.tickAt(114'i64, Rate(num: 30, den: 1))
  doAssert t114.issues.len == 0
  let sR = pSample(rPlan.value, t114.value)
  let sA = pSample(aPlan.value, t114.value)
  doAssert sR.issues.len == 0 and sA.issues.len == 0
  doAssert sR.value == sA.value

  # Smoke test math helper + Draw + Inspect + Save
  doAssert mathApi.isOk(mathApi.cameraBasis(sR.value.camera))
  let imgRep = pDraw(sR.value, 320'i32, 180'i32)
  doAssert imgRep.issues.len == 0
  let inspOk = pInspect(sR.value, imgRep.value)
  doAssert inspOk.len == 0, "unexpected inspect issue on clean frame 114: " & $inspOk

  let canonical = Issue(
    code: "TIME003",
    message: "Lift starts at frame 44, four frames before lock at 48.",
    hint: "Set lift.after to locked and lift.delta to 2 frames.",
    stage: "plan",
    severity: Severity.error,
    subject: Id("lift"),
    source: Span(path: "transfer.json", line: 11, column: 6),
    tick: Tick(70400)
  )
  doAssert pEncode(canonical) == readFile("contracts/issue.json").strip()
  let ppmPath = "/tmp/nim_anim_ports_check.ppm"
  defer:
    if fileExists(ppmPath): removeFile(ppmPath)
  doAssert pSave(imgRep.value, ppmPath).len == 0 and fileExists(ppmPath)

  # Smoke test G3 ports: Validate, Evaluate, Lower, PackScene (and Dispatch in --full)
  let sph = kernelApi.sphere()
  doAssert pValidate(sph).len == 0
  let jet = pEvaluate(sph, [1'f32, 0'f32, 0'f32, 0'f32])
  doAssert jet.issues.len == 0 and abs(jet.value.value) < 1e-6'f32 and abs(jet.value.d[0] - 2'f32) < 1e-6'f32
  let shd = pLower(sph)
  doAssert shd.issues.len == 0 and shd.value.glsl.contains("#version 430 core")
  let packed = pPackScene(1.5'f32, [4'f32, 3.3'f32, 7'f32], [[-3'f32, 5'f32, 4'f32], [1'f32, 2'f32, 3'f32]])
  doAssert packed.len == 64
  doAssert layoutApi.readFloat32LE(packed, 0) == 1.5'f32
  doAssert layoutApi.readFloat32LE(packed, 16) == 4'f32
  when defined(animWithGl):
    let emptyDisp = pDispatch(shd.value, @[])
    doAssert emptyDisp.issues.len == 0 and emptyDisp.value.len == 0

proc verifyDigestAndDriverCli() =
  doAssert sha256Hex("") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
  doAssert sha256Hex("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

  let tmpBase = "/tmp/nim_anim_ports_cli_test with spaces"
  if dirExists(tmpBase): removeDir(tmpBase)
  createDir(tmpBase)
  defer:
    if dirExists(tmpBase): removeDir(tmpBase)

  # doctor
  let docDir = tmpBase / "doctor run"
  doAssert executeCli(@["doctor", "--json", "--out", docDir]).exitCode == ecOk
  doAssert executeCli(@["doctor", "--json", "--out", docDir]).exitCode == ecBadInput
  doAssert executeCli(@["doctor", "--json", "--out", docDir, "--replace"]).exitCode == ecOk

  # check, plan, sample
  let chkDir = tmpBase / "check run"
  doAssert executeCli(@["check", "contracts/transfer.json", "--profile", "transfer", "--out", chkDir]).exitCode == ecOk
  doAssert readFile(chkDir / "issues.jsonl") == ""

  let planDir = tmpBase / "plan run"
  doAssert executeCli(@["plan", "contracts/transfer.json", "--profile", "transfer", "--out", planDir]).exitCode == ecOk
  doAssert parseJson(readFile(planDir / "plan.json"))["cues"].len == 12

  let sampDir = tmpBase / "sample 114"
  doAssert executeCli(@["sample", "contracts/transfer.json", "--frame", "114", "--out", sampDir]).exitCode == ecOk
  doAssert fileExists(sampDir / "frames" / "000114.json")

  # render, inspect, compare (live G2 CLI!)
  let renDir = tmpBase / "render 2f"
  let renRes = executeCli(@["render", "contracts/transfer.json", "--frames", "114:116", "--size", "320x180", "--backend", "cpu", "--profile", "transfer", "--out", renDir])
  doAssert renRes.exitCode == ecOk
  doAssert fileExists(renDir / "frames" / "000114.ppm")
  doAssert fileExists(renDir / "frames" / "000114.ids")
  doAssert fileExists(renDir / "frames" / "000114.depth")
  doAssert fileExists(renDir / "frames" / "000114.json")

  let inspDir = tmpBase / "inspect 2f"
  doAssert executeCli(@["inspect", renDir, "--profile", "transfer", "--out", inspDir]).exitCode == ecOk
  doAssert readFile(inspDir / "issues.jsonl") == ""

  let cmpDir = tmpBase / "compare id"
  doAssert executeCli(@["compare", renDir, renDir, "--edit", "identical", "--out", cmpDir]).exitCode == ecOk
  doAssert fileExists(cmpDir / "review" / "comparison.json")

  # render with unsupported backend -> CAP001 / exit 4 (no silent fallback)
  doAssert executeCli(@["render", "contracts/transfer.json", "--frames", "0:1", "--backend", "gl"]).exitCode == ecCapability

  # kernel cpu with --dump
  let kDir = tmpBase / "kernel cpu"
  doAssert executeCli(@["kernel", "sphere", "--dump", "--backend", "cpu", "--out", kDir]).exitCode == ecOk
  doAssert fileExists(kDir / "kernels" / "reflection.json")

  when not defined(animWithGl):
    doAssert executeCli(@["kernel", "sphere", "--dump", "--backend", "gl"]).exitCode == ecCapability

  # Bad invocations exit 2
  doAssert executeCli(@["bogus"]).exitCode == ecBadInput
  doAssert executeCli(@["sample", "contracts/transfer.json"]).exitCode == ecBadInput
  doAssert executeCli(@["compare", renDir, renDir]).exitCode == ecBadInput

verifyPortAssignments()
verifyDigestAndDriverCli()
when defined(animWithGl):
  echo "PASS ports_check (13/13 ports assigned: G1+G2+G3 complete including Draw & Dispatch)"
else:
  echo "PASS ports_check (12/13 core ports assigned: G1+G2+G3 core complete incl. Draw, zero GL; Dispatch in --full)"
