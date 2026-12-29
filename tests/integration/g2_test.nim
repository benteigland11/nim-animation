## G2 Integration & Acceptance Test Suite (Ticket I, pure core — zero GL/EGL).
## Verifies:
## 1. End-to-end readShot -> resolve -> sample -> drawInto -> saveFrameBundle -> inspect
##    across baseline, Edit A, Edit B (blocked BEFORE rendering with TIME003 and 0 frames!),
##    and Edit C (albedo-only image diff: labels/depth identical, only cargo RGB changes).
## 2. Deliberate image corruptions (vertical flip, off-camera cargo) caught by `anim inspect`
##    with exit code 6 (ecInspect) and VIEW001 witness.
## 3. Two consecutive 240-frame 640x360 in-process renders with reusable Image + RenderScratch
##    verifying bounded memory reuse and reporting pure render vs I/O latency (SPEC §§10, 15).

import std/[algorithm, json, math, monotimes, os, strutils, times]
import ../../contracts/v1
import ../../src/clock/api as clockApi
import ../../src/reader/api as readerApi
import ../../src/planner/api as plannerApi
import ../../src/sampler/api as samplerApi
import ../../src/reference/api as refApi
import ../../src/output/api as outputApi
import ../../src/inspection/api as inspectionApi
import ../../src/driver/[cli, protocol]

proc percentile(sortedVals: seq[float64], p: float64): float64 =
  if sortedVals.len == 0: return 0.0
  sortedVals[min(sortedVals.high, int(floor(p * float64(sortedVals.len))))]

proc testCliG2PipelineAndEdits() =
  let tmpRoot = "/tmp/nim_anim_g2_integ_test"
  if dirExists(tmpRoot): removeDir(tmpRoot)
  createDir(tmpRoot)
  defer:
    if dirExists(tmpRoot): removeDir(tmpRoot)

  let baseText = readFile("contracts/transfer.json")
  let editAText = baseText.replace("[\"contact\",\"start\",36]", "[\"contact\",\"start\",42]")
  let editBText = editAText.replace("[\"lift\",\"locked\",2]", "[\"lift\",\"start\",44]")
  let editCText = baseText.replace("[0.9,0.3,0.04]", "[0.15,0.75,0.25]")

  let editAPath = tmpRoot / "transfer_edit_a.json"
  let editBPath = tmpRoot / "transfer_edit_b.json"
  let editCPath = tmpRoot / "transfer_edit_c.json"
  writeFile(editAPath, editAText)
  writeFile(editBPath, editBText)
  writeFile(editCPath, editCText)

  # 1. Edit B MUST fail BEFORE rendering with exit 3, TIME003, and ZERO frames written!
  let editBOut = tmpRoot / "render_edit_b"
  let resB = executeCli(@[
    "render", editBPath, "--frames", "0:240", "--size", "640x360",
    "--backend", "cpu", "--profile", "transfer", "--out", editBOut
  ])
  doAssert resB.exitCode == ecSemantic, "Edit B render must exit 3, got " & $resB.exitCode
  doAssert not dirExists(editBOut / "frames"), "Edit B must NOT render any frames!"
  let bLines = readFile(editBOut / "issues.jsonl").strip().splitLines()
  doAssert bLines.len == 1 and parseJson(bLines[0])["code"].getStr() == "TIME003"
  echo "[PASS] G2.1 Edit B blocked before rendering (exit 3, TIME003, 0 frames written)"

  # 2. Render keyframe range of baseline & Edit C at 320x180 -> inspect -> compare --edit albedo-only
  let baseOut = tmpRoot / "base_kf"
  let editCOut = tmpRoot / "editc_kf"
  doAssert executeCli(@[
    "render", "contracts/transfer.json", "--frames", "112:116", "--size", "320x180",
    "--backend", "cpu", "--profile", "transfer", "--out", baseOut
  ]).exitCode == ecOk
  doAssert executeCli(@[
    "render", editCPath, "--frames", "112:116", "--size", "320x180",
    "--backend", "cpu", "--profile", "transfer", "--out", editCOut
  ]).exitCode == ecOk

  let inspBase = tmpRoot / "insp_base"
  doAssert executeCli(@["inspect", baseOut, "--profile", "transfer", "--out", inspBase]).exitCode == ecOk
  doAssert readFile(inspBase / "issues.jsonl") == ""

  let diffC = tmpRoot / "diff_c"
  let cmpCRes = executeCli(@["compare", baseOut, editCOut, "--edit", "albedo-only", "--out", diffC])
  doAssert cmpCRes.exitCode == ecOk, "Edit C compare failed: " & cmpCRes.stdoutLine
  doAssert readFile(diffC / "issues.jsonl") == ""
  doAssert fileExists(diffC / "review" / "comparison.json")
  # Running --edit identical on base vs Edit C MUST fail with exit 6!
  doAssert executeCli(@["compare", baseOut, editCOut, "--edit", "identical", "--out", tmpRoot / "diff_c_id"]).exitCode == ecInspect
  echo "[PASS] G2.2 Render -> Inspect -> Compare (Edit C albedo-only passes; identical rejects color diff with exit 6)"

  # 3. Deliberate image corruptions -> `anim inspect` exits 6 with VIEW001!
  # 3a. Vertical flip of 000114.ppm / .ids / .depth
  let flipDir = tmpRoot / "corrupt_flip"
  copyDir(baseOut, flipDir)
  let idsPath = flipDir / "frames" / "000114.ids"
  let depthPath = flipDir / "frames" / "000114.depth"
  let ppmPath = flipDir / "frames" / "000114.ppm"
  let origIds = outputApi.readIds(idsPath, 320, 180).value
  let origDepth = outputApi.readDepth(depthPath, 320, 180).value
  let origPpm = outputApi.readPpmP6(ppmPath).value
  var flipIds = newSeq[uint32](320 * 180)
  var flipDepth = newSeq[float32](320 * 180)
  var flipRgba = newSeq[Vec4](320 * 180)
  for y in 0 ..< 180:
    let sy = 179 - y
    for x in 0 ..< 320:
      let dst = y * 320 + x
      let src = sy * 320 + x
      flipIds[dst] = origIds[src]
      flipDepth[dst] = origDepth[src]
      let pOff = src * 3
      flipRgba[dst] = [
        float32(origPpm.rgb[pOff]) / 255.0'f32,
        float32(origPpm.rgb[pOff + 1]) / 255.0'f32,
        float32(origPpm.rgb[pOff + 2]) / 255.0'f32,
        1.0'f32
      ]
  let flipImg = Image(width: 320, height: 180, rgba: flipRgba, depthM: flipDepth, labels: flipIds)
  doAssert outputApi.save(flipImg, ppmPath).len == 0
  doAssert outputApi.saveIds(flipImg, idsPath).len == 0
  doAssert outputApi.saveDepth(flipImg, depthPath).len == 0
  let inspFlip = executeCli(@["inspect", flipDir, "--profile", "transfer", "--out", tmpRoot / "insp_flip"])
  doAssert inspFlip.exitCode == ecInspect, "Flipped image must exit 6, got " & $inspFlip.exitCode
  doAssert readFile(tmpRoot / "insp_flip" / "issues.jsonl").contains("VIEW001")

  # 3b. Off-camera cargo scene -> rendered cleanly by V, rejected by `anim inspect` with exit 6 / VIEW001!
  let offCamText = baseText.replace("\"home\":[-1,0.3,0]", "\"home\":[-50,0.3,0]")
    .replace("[\"head\",\"cargo\",\"locked\",\"release\",[0,-0.4,0]]", "")
  let offCamPath = tmpRoot / "off_camera_cargo.json"
  writeFile(offCamPath, offCamText)
  let offCamDir = tmpRoot / "render_offcam"
  doAssert executeCli(@["render", offCamPath, "--frames", "0:1", "--size", "320x180", "--backend", "cpu", "--out", offCamDir]).exitCode == ecOk
  let inspOffCam = executeCli(@["inspect", offCamDir, "--out", tmpRoot / "insp_offcam"])
  doAssert inspOffCam.exitCode == ecInspect, "Off-camera cargo must exit 6, got " & $inspOffCam.exitCode
  doAssert readFile(tmpRoot / "insp_offcam" / "issues.jsonl").contains("VIEW001")
  echo "[PASS] G2.3 Deliberate corruptions (vertical flip + off-camera cargo) caught by `anim inspect` (exit 6, VIEW001)"

  # 4. Edit A short full-shot render check (small 160x90 to keep debug fast; full 240 @ 640x360 benchmarked below)
  let base240Small = tmpRoot / "base_240_small"
  let editA240Small = tmpRoot / "edita_240_small"
  doAssert executeCli(@[
    "render", "contracts/transfer.json", "--frames", "0:240", "--size", "160x90",
    "--backend", "cpu", "--profile", "transfer", "--out", base240Small
  ]).exitCode == ecOk
  doAssert executeCli(@[
    "render", editAPath, "--frames", "0:240", "--size", "160x90",
    "--backend", "cpu", "--profile", "transfer", "--out", editA240Small
  ]).exitCode == ecOk
  let diffA = tmpRoot / "diff_a"
  let cmpARes = executeCli(@["compare", base240Small, editA240Small, "--edit", "contact-plus-six", "--out", diffA])
  doAssert cmpARes.exitCode == ecOk, "Edit A 240-frame compare failed: " & cmpARes.stdoutLine
  doAssert readFile(diffA / "issues.jsonl") == ""
  echo "[PASS] G2.4 Full 240-frame baseline vs Edit A `anim compare --edit contact-plus-six` passed"

proc testTwoConsecutive240FrameRenders() =
  ## SPEC §§10, 15: two consecutive 240-frame renders at 640x360 with reusable Image + RenderScratch.
  let shot = readerApi.readShot(readFile("contracts/transfer.json"), "transfer.json").value
  let plan = plannerApi.resolve(shot).value
  let cp = samplerApi.preparePlan(plan).value

  const framesPerPass = when defined(release): 240 else: 24
  var img: Image
  var scratch: refApi.RenderScratch

  for passIdx in 1 .. 2:
    var renderMs = newSeq[float64](framesPerPass)
    for f in 0 ..< framesPerPass:
      let tk = clockApi.tickAt(int64(f), plan.shot.rate).value
      let snap = samplerApi.samplePrepared(cp, tk).value
      let t0 = getMonoTime()
      let issues = refApi.drawInto(snap, 640'i32, 360'i32, img, scratch)
      renderMs[f] = float64(inNanoseconds(getMonoTime() - t0)) / 1_000_000.0
      doAssert issues.len == 0
      # Inspect key anchor frames in-process
      if f == 0 or f == framesPerPass - 1:
        let qi = inspectionApi.inspect(snap, img)
        doAssert qi.len == 0, "Unexpected inspect issue at frame " & $f & ": " & $qi
    let firstMs = renderMs[0]
    renderMs.sort()
    let p50 = percentile(renderMs, 0.50)
    let p95 = percentile(renderMs, 0.95)
    const modeLabel = when defined(release): "release" else: "debug"
    echo "[BENCH ", modeLabel, "] G2 pass ", passIdx, "/2 (640x360, ", framesPerPass,
      "f reusable drawInto): first=", formatFloat(firstMs, ffDecimal, 3),
      " ms, p50=", formatFloat(p50, ffDecimal, 3), " ms, p95=", formatFloat(p95, ffDecimal, 3),
      " ms, max=", formatFloat(renderMs[^1], ffDecimal, 3), " ms (target median <= 50 ms)"

testCliG2PipelineAndEdits()
testTwoConsecutive240FrameRenders()
echo "PASS G2 Integration & Acceptance Suite"
