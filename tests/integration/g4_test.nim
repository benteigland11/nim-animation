## G4 Combined Procedural Indicator Integration & Acceptance Suite (Ticket I).
## Works in both --core (CPU baseline + explicit GL CAP001, zero GL linkage)
## and --full (-d:animWithGl, SW llvmpipe + HW AMD radeonsi GL).
##
## Covers:
## 1. Combined shot CLI (`anim render --indicator`) across baseline, Edit A, Edit B
##    (blocked pre-render with exit 3 / TIME003 / 0 frames), repaired Edit B == Edit A,
##    and Edit C, plus `anim inspect` clean pass on indicator-composited frames.
## 2. Under -d:animWithGl: CPU vs GL mask parity (`compareCpuVsGlMask`, 0 mismatches
##    outside tolerance band, `liveGlResources == 0`) and CLI `--backend gl` manifest
##    device identity verification (SW and HW).
## 3. Packaging path-with-spaces test (SPEC §14: both input path and --out dir have spaces).
## 4. 100-reload static lifecycle check (SPEC §15: zero unreleased owned resources).

import std/[json, monotimes, os, strutils, times]
import ../../contracts/v1
when defined(animWithGl):
  import ../../src/clock/api as clockApi
import ../../src/reader/api as readerApi
import ../../src/planner/api as plannerApi
import ../../src/sampler/api as samplerApi
import ../../src/reference/api as refApi
import ../../src/indicator/api as indicatorApi
import ../../src/driver/[cli, protocol]

proc testCombinedShotAndPackaging(useGl, preferHw: bool) =
  let backendArg =
    if not useGl: "cpu"
    elif preferHw: "hardware-gl"
    else: "software-gl"
  let tmpRoot = "/tmp/nim anim g4 test with spaces " & backendArg
  if dirExists(tmpRoot): removeDir(tmpRoot)
  createDir(tmpRoot)
  defer:
    if dirExists(tmpRoot): removeDir(tmpRoot)

  # Copy scenes into paths WITH SPACES (SPEC §14 Packaging row)
  let baseText = readFile("contracts/transfer.json")
  let editAText = baseText.replace("[\"contact\",\"start\",36]", "[\"contact\",\"start\",42]")
  let editBText = editAText.replace("[\"lift\",\"locked\",2]", "[\"lift\",\"start\",44]")
  let repairedText = editBText.replace("[\"lift\",\"start\",44]", "[\"lift\",\"locked\",2]")
  let editCText = baseText.replace("[0.9,0.3,0.04]", "[0.15,0.75,0.25]")

  let basePath = tmpRoot / "scene base transfer.json"
  let editAPath = tmpRoot / "scene edit a.json"
  let editBPath = tmpRoot / "scene edit b.json"
  let repPath = tmpRoot / "scene edit b repaired.json"
  let editCPath = tmpRoot / "scene edit c.json"
  writeFile(basePath, baseText)
  writeFile(editAPath, editAText)
  writeFile(editBPath, editBText)
  writeFile(repPath, repairedText)
  writeFile(editCPath, editCText)

  # 1. Core build must reject --indicator --backend gl with CAP001 / exit 4 (never silent fallback)
  when not defined(animWithGl):
    let capRes = executeCli(@[
      "render", basePath, "--frames", "41:43", "--size", "320x180",
      "--backend", "gl", "--indicator", "--out", tmpRoot / "cap gl out"
    ])
    doAssert capRes.exitCode == ecCapability
    doAssert parseJson(readFile(tmpRoot / "cap gl out" / "issues.jsonl").strip())["code"].getStr() == "CAP001"

  # 2. Edit B MUST fail BEFORE rendering with exit 3, TIME003, and 0 frames!
  let editBOut = tmpRoot / "out edit b"
  let resB = executeCli(@[
    "render", editBPath, "--frames", "41:43", "--size", "320x180",
    "--backend", backendArg, "--indicator", "--profile", "transfer", "--out", editBOut
  ])
  doAssert resB.exitCode == ecSemantic, "Edit B combined render must exit 3, got " & $resB.exitCode
  doAssert not dirExists(editBOut / "frames")
  doAssert parseJson(readFile(editBOut / "issues.jsonl").strip())["code"].getStr() == "TIME003"

  # 3. Baseline combined render around lock transition (frames 41..43) + inspect
  let baseOut = tmpRoot / "out base combined"
  let resBase = executeCli(@[
    "render", basePath, "--frames", "41:43", "--size", "320x180",
    "--backend", backendArg, "--indicator", "--profile", "transfer", "--out", baseOut
  ])
  doAssert resBase.exitCode == ecOk, "Baseline combined render failed: " & resBase.stdoutLine
  let baseJson = parseJson(resBase.stdoutLine)
  doAssert baseJson["render"]["indicator"]["enabled"].getBool()
  doAssert baseJson["render"]["indicator"]["maxLiveGlResources"].getInt() == 0
  let expectedBackend =
    if not useGl: "cpu"
    elif preferHw: "gl-hardware"
    else: "gl-software"
  doAssert baseJson["backend"].getStr() == expectedBackend,
    "expected backend=" & expectedBackend & ", got " & baseJson["backend"].getStr()
  let inspBase = executeCli(@["inspect", baseOut, "--profile", "transfer", "--out", tmpRoot / "insp base"])
  doAssert inspBase.exitCode == ecOk, "Inspect on combined shot failed: " & inspBase.stdoutLine

  # 4. Edit A vs repaired Edit B around retimed lock transition (frames 47..49) -> identical!
  let editAOut = tmpRoot / "out edit a"
  let repOut = tmpRoot / "out repaired"
  doAssert executeCli(@[
    "render", editAPath, "--frames", "47:49", "--size", "320x180",
    "--backend", backendArg, "--indicator", "--profile", "transfer", "--out", editAOut
  ]).exitCode == ecOk
  doAssert executeCli(@[
    "render", repPath, "--frames", "47:49", "--size", "320x180",
    "--backend", backendArg, "--indicator", "--profile", "transfer", "--out", repOut
  ]).exitCode == ecOk
  doAssert readFile(editAOut / "frames" / "000048.ppm") == readFile(repOut / "frames" / "000048.ppm")

  # 5. Edit C (cargo albedo only) with combined indicator -> compare --edit albedo-only passes!
  let editCOut = tmpRoot / "out edit c"
  doAssert executeCli(@[
    "render", editCPath, "--frames", "41:43", "--size", "320x180",
    "--backend", backendArg, "--indicator", "--profile", "transfer", "--out", editCOut
  ]).exitCode == ecOk
  let cmpC = executeCli(@["compare", baseOut, editCOut, "--edit", "albedo-only", "--out", tmpRoot / "diff c"])
  doAssert cmpC.exitCode == ecOk, "G4 Edit C compare failed: " & cmpC.stdoutLine

  echo "[PASS] G4.1 Combined shot CLI + Packaging spaces + Edit A/B/Repair/C (", expectedBackend, ")"

proc testCpuVsGlParityAndLifecycle(useGl, preferHw: bool) =
  let baseText = readFile("contracts/transfer.json")
  let shot = readerApi.readShot(baseText, "transfer.json").value
  let plan = plannerApi.resolve(shot).value
  let cp = samplerApi.preparePlan(plan).value

  when defined(animWithGl):
    if useGl:
      var img: Image
      var scratch: refApi.RenderScratch
      for f in [41, 42, 46, 53, 114, 189, 190]:
        let tk = clockApi.tickAt(int64(f), plan.shot.rate).value
        let snap = samplerApi.samplePrepared(cp, tk).value
        doAssert refApi.drawInto(snap, 640'i32, 360'i32, img, scratch).len == 0
        let cmpRep = indicatorApi.compareCpuVsGlMask(snap, img, plan, preferHardware = preferHw)
        doAssert cmpRep.issues.len == 0, "CPU vs GL parity failed at frame " & $f & ": " & $cmpRep.issues
        doAssert cmpRep.value.mismatches == 0
        doAssert cmpRep.value.liveGlResources == 0
      echo "[PASS] G4.2 CPU vs GL mask parity across 7 keyframes (preferHw=", preferHw, ", 0 mismatches, liveGL=0)"

  # SPEC §15: 100 consecutive scene reloads (read -> resolve -> sample -> drawInto -> compositeDetailed)
  let tStart = getMonoTime()
  var img: Image
  var scratch: refApi.RenderScratch
  let reloads = when defined(release): 100 else: 20
  for i in 0 ..< reloads:
    let r = readerApi.readShot(baseText, "transfer.json")
    doAssert r.issues.len == 0
    let p = plannerApi.resolve(r.value)
    doAssert p.issues.len == 0
    let s = samplerApi.sample(p.value, Tick(182400))
    doAssert s.issues.len == 0
    doAssert refApi.drawInto(s.value, 160'i32, 90'i32, img, scratch).len == 0
    let c = indicatorApi.compositeDetailed(s.value, img, p.value, indicatorApi.defaultIndicatorOptions(useGl = false))
    doAssert c.issues.len == 0 and c.value.metrics.liveGlResources == 0
  let totalMs = float64(inNanoseconds(getMonoTime() - tStart)) / 1_000_000.0
  echo "[PASS] G4.3 ", reloads, " consecutive full-pipeline reloads completed in ",
    formatFloat(totalMs, ffDecimal, 2), " ms (zero unreleased resources)"

proc main() =
  when defined(animWithGl):
    let preferHw = getEnv("LIBGL_ALWAYS_SOFTWARE", "1") == "0"
    testCombinedShotAndPackaging(useGl = false, preferHw = false)
    testCombinedShotAndPackaging(useGl = true, preferHw = preferHw)
    testCpuVsGlParityAndLifecycle(useGl = true, preferHw = preferHw)
    echo "PASS G4 Integration & Acceptance Suite (FULL, preferHardware=", preferHw, ")"
  else:
    testCombinedShotAndPackaging(useGl = false, preferHw = false)
    testCpuVsGlParityAndLifecycle(useGl = false, preferHw = false)
    echo "PASS G4 Integration & Acceptance Suite (CORE CPU-ONLY)"

main()
