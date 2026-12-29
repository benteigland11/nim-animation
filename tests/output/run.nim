## Standalone test suite for Ticket O (src/output/api.nim).
## Run:
##   nim c -r --mm:orc --path:. --nimcache:/tmp/nimcache_output -o:/tmp/nimbin_output_run tests/output/run.nim
##   nim c -r -d:release --mm:orc --path:. --nimcache:/tmp/nimcache_output_rel -o:/tmp/nimbin_output_run_rel tests/output/run.nim

import std/[json, math, os, osproc, strutils]
import ../../contracts/v1
import ../../contracts/ports
import ../../src/output/api

# 1. Compile-time port assignment checks (SWARM.md Global Rule 3)
let checkSave: ports.Save = api.save
let checkEncode: ports.Encode = api.encode
doAssert not checkSave.isNil
doAssert not checkEncode.isNil

proc refSrgbByte(c: float64): uint8 =
  let cl = max(0.0, min(1.0, c))
  let enc =
    if cl <= 0.0031308: 12.92 * cl
    else: 1.055 * pow(cl, 1.0 / 2.4) - 0.055
  uint8(max(0, min(255, int(floor(255.0 * enc + 0.5)))))

proc makeTranslation(x, y, z: float32): Affine[Local, World] =
  Affine[Local, World](cols: [
    [1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],
    [0.0'f32, 1.0'f32, 0.0'f32, 0.0'f32],
    [0.0'f32, 0.0'f32, 1.0'f32, 0.0'f32],
    [x, y, z, 1.0'f32]
  ])

proc testSrgbTransfer() =
  # Exact threshold behavior (below / at / above 0.0031308)
  let belowF = api.linearToSrgbFloat(0.001)
  doAssert abs(belowF - (12.92 * 0.001)) < 1e-12
  let atF = api.linearToSrgbFloat(0.0031308)
  doAssert abs(atF - (12.92 * 0.0031308)) < 1e-12
  let aboveF = api.linearToSrgbFloat(0.0031309)
  let expectedAboveF = 1.055 * pow(0.0031309, 1.0 / 2.4) - 0.055
  doAssert abs(aboveF - expectedAboveF) < 1e-12

  # Byte quantization across threshold, midrange, and endpoints
  let samples = [
    -100.0'f32, -0.5'f32, -0.0'f32, 0.0'f32,
    0.0001'f32, 0.001'f32, 0.003'f32, 0.0031307'f32,
    0.0031308'f32, 0.0031309'f32, 0.005'f32, 0.025'f32,
    0.035'f32, 0.055'f32, 0.21404114'f32, 0.5'f32,
    0.9'f32, 1.0'f32, 1.0001'f32, 2.5'f32, 1e6'f32
  ]
  for v in samples:
    doAssert api.linearToSrgbByte(v) == refSrgbByte(float64(v)),
      "sRGB mismatch for " & $v

  # Spot checks
  doAssert api.linearToSrgbByte(-0.25'f32) == 0'u8
  doAssert api.linearToSrgbByte(0.0'f32) == 0'u8
  doAssert api.linearToSrgbByte(0.0031308'f32) == 10'u8
  doAssert api.linearToSrgbByte(0.21404114'f32) == 128'u8
  doAssert api.linearToSrgbByte(0.5'f32) == 188'u8
  doAssert api.linearToSrgbByte(1.0'f32) == 255'u8
  doAssert api.linearToSrgbByte(1.75'f32) == 255'u8
  for code in 1..255:
    let edge=api.srgbByteStarts[code]
    doAssert edge>api.srgbByteStarts[code-1]
    doAssert refSrgbByte(float64(cast[float32](edge-1)))==uint8(code-1)
    doAssert refSrgbByte(float64(cast[float32](edge)))==uint8(code)
  echo "[PASS] sRGB threshold, quantization, and clipping"

proc testPpmRowOrderPitchAndSpaces(tmpRoot: string) =
  let spacedDir = joinPath(tmpRoot, "dir with spaces")
  createDir(spacedDir)
  let ppmPath = joinPath(spacedDir, "non square frame 01.ppm")

  let w = 5'i32
  let h = 3'i32
  var rgba = newSeq[Vec4](int(w * h))
  for y in 0 ..< int(h):
    for x in 0 ..< int(w):
      # Distinct values per (x, y, ch) plus clipping on corners
      let r = if x == 0 and y == 0: -0.2'f32 else: float32(x) / 4.0'f32
      let g = if x == 4 and y == 2: 1.5'f32 else: float32(y) / 2.0'f32
      let b = float32(y * int(w) + x) / 14.0'f32
      rgba[y * int(w) + x] = [r, g, b, 1.0'f32]

  let img = Image(width: w, height: h, rgba: rgba, depthM: @[], labels: @[])
  let issues = checkSave(img, ppmPath)
  doAssert issues.len == 0, "Expected clean PPM save, got: " & $issues
  doAssert fileExists(ppmPath)

  let raw = readFile(ppmPath)
  let expectedHeader = "P6\n5 3\n255\n"
  doAssert raw.startsWith(expectedHeader)
  doAssert raw.len == expectedHeader.len + int(w * h * 3)

  var offset = expectedHeader.len
  for y in 0 ..< int(h):
    for x in 0 ..< int(w):
      let px = rgba[y * int(w) + x]
      doAssert uint8(raw[offset + 0]) == api.linearToSrgbByte(px[0])
      doAssert uint8(raw[offset + 1]) == api.linearToSrgbByte(px[1])
      doAssert uint8(raw[offset + 2]) == api.linearToSrgbByte(px[2])
      offset += 3

  # Verify reader round-trip
  let parsed = api.readPpmP6(ppmPath)
  doAssert parsed.issues.len == 0
  doAssert parsed.value.width == w
  doAssert parsed.value.height == h
  doAssert parsed.value.rgb.len == int(w * h * 3)
  let packed=spacedDir/"packed.ppm"
  doAssert api.saveRgb8(w,h,parsed.value.rgb,packed).len==0
  doAssert readFile(packed)==raw
  doAssert api.saveRgb8(w,h,[0'u8,1,2],packed).len>0
  doAssert api.saveRgb8(0,h,parsed.value.rgb,packed).len>0
  doAssert readFile(packed)==raw
  # Check top-left clipped R=0 and bottom-right clipped G=255
  doAssert parsed.value.rgb[0] == 0'u8
  doAssert parsed.value.rgb[((2 * 5) + 4) * 3 + 1] == 255'u8
  echo "[PASS] PPM P6 row order, pitch (5x3), clipping, and spaces in path"

proc testPpmThresholds(tmpRoot:string) =
  # Compare the accelerated writer with the scalar formula at every
  # transition and either end of each float bucket, including HDR input.
  var img=Image(height:1)
  template includeSample(bits:uint32) =
    img.rgba.add [cast[float32](bits),-1'f32,2'f32,1'f32]
  for code in 1..255:
    let edge=api.srgbByteStarts[code]
    includeSample(edge-1)
    includeSample(edge)
    includeSample(edge+1)
  for bucket in 0'u32..0x3f80'u32:
    includeSample(bucket shl 16)
    includeSample((bucket shl 16) or 65535'u32)
  img.width=int32(img.rgba.len)
  let path=tmpRoot/"thresholds.ppm"
  doAssert checkSave(img,path).len==0
  let parsed=api.readPpmP6(path)
  doAssert parsed.issues.len==0
  for i,pixel in img.rgba:
    for k in 0..2:
      doAssert parsed.value.rgb[3*i+k]==refSrgbByte(float64(pixel[k]))
  echo "[PASS] Exact fast export across all byte thresholds and float buckets"

proc testEncodeAndJsonl(tmpRoot: string) =
  # Exact Edit B record compared against contracts/issue.json
  let editB = Issue(
    code: "TIME003",
    message: "Lift starts at frame 44, four frames before lock at 48.",
    hint: "Set lift.after to locked and lift.delta to 2 frames.",
    stage: "plan",
    severity: Severity.error,
    subject: Id("lift"),
    source: Span(path: "transfer.json", line: 11, column: 6),
    tick: Tick(70400)
  )
  let encodedEditB = checkEncode(editB)
  doAssert not encodedEditB.endsWith("\n")
  doAssert not encodedEditB.endsWith("\r")
  doAssert '\n' notin encodedEditB
  doAssert '\r' notin encodedEditB

  let expectedContract = readFile("contracts/issue.json").strip(leading = false, trailing = true, chars = {'\n', '\r'})
  doAssert encodedEditB == expectedContract,
    "Edit B JSON mismatch:\n  got:      " & encodedEditB & "\n  expected: " & expectedContract

  # Edit B with Nim source path variant
  var editBNim = editB
  editBNim.source = Span(path: "examples/transfer.nim", line: 27, column: 12)
  let encodedEditBNim = checkEncode(editBNim)
  let parsedNim = parseJson(encodedEditBNim)
  doAssert parsedNim["source"]["path"].getStr() == "examples/transfer.nim"
  doAssert parsedNim["code"].getStr() == "TIME003"
  doAssert parsedNim["tick"].getInt() == 70400

  # UTF-8, quotes, backslashes, and control characters
  let trickyMsg = "Quote:\" Slash:\\ Tab:\t LF:\n CR:\r BS:\b FF:\f NUL:\x00 ESC:\x1b UTF8: café − × ≤ 日本語 🚀"
  let trickyHint = "Inspect \"path\\with spaces\" and line\nbreaks."
  let trickyIssue = Issue(
    code: "READ001",
    message: trickyMsg,
    hint: trickyHint,
    stage: "read",
    severity: Severity.warning,
    subject: Id("crate_é"),
    source: Span(path: "dir with spaces/scene \"1\".json", line: 3, column: 19),
    tick: Tick(-1)
  )
  let encodedTricky = checkEncode(trickyIssue)
  doAssert '\n' notin encodedTricky
  doAssert '\r' notin encodedTricky
  doAssert "\\u0000" in encodedTricky
  doAssert "\\u001b" in encodedTricky
  let parsedTricky = parseJson(encodedTricky)
  doAssert parsedTricky["version"].getInt() == 1
  doAssert parsedTricky["severity"].getStr() == "warning"
  doAssert parsedTricky["stage"].getStr() == "read"
  doAssert parsedTricky["code"].getStr() == "READ001"
  doAssert parsedTricky["subject"].getStr() == "crate_é"
  doAssert parsedTricky["tick"].getInt() == -1
  doAssert parsedTricky["source"]["path"].getStr() == "dir with spaces/scene \"1\".json"
  doAssert parsedTricky["message"].getStr() == trickyMsg
  doAssert parsedTricky["hint"].getStr() == trickyHint

  # Invalid UTF-8 byte sequence produces valid JSON with \ufffd replacement
  let badUtf8Issue = Issue(
    code: "READ001",
    message: "Bad byte: \xFF\xFE ok",
    hint: "Use valid UTF-8.",
    stage: "read",
    severity: Severity.info,
    subject: Id(""),
    source: Span(path: "", line: 0, column: 0),
    tick: Tick(-1)
  )
  let encodedBadUtf8 = checkEncode(badUtf8Issue)
  let parsedBadUtf8 = parseJson(encodedBadUtf8)
  doAssert parsedBadUtf8["severity"].getStr() == "info"
  doAssert "\\ufffd" in encodedBadUtf8

  # Sorting per SPEC §12: stage order, tick, subject, code, span
  let unsorted = @[editB, trickyIssue, badUtf8Issue]
  let sorted = api.sortIssues(unsorted)
  doAssert sorted[0].stage == "read" and string(sorted[0].subject) == ""
  doAssert sorted[1].stage == "read" and string(sorted[1].subject) == "crate_é"
  doAssert sorted[2].stage == "plan"

  # issues.jsonl empty file test
  let emptyJsonlPath = joinPath(tmpRoot, "empty_issues.jsonl")
  let emptyRes = api.writeIssuesJsonl(@[], emptyJsonlPath)
  doAssert emptyRes.len == 0
  doAssert fileExists(emptyJsonlPath)
  doAssert readFile(emptyJsonlPath) == ""

  # issues.jsonl multi-record test with LF endings
  let jsonlPath = joinPath(tmpRoot, "dir with spaces", "issues.jsonl")
  let allIssues = @[editB, editBNim, trickyIssue, badUtf8Issue]
  let writeRes = api.writeIssuesJsonl(allIssues, jsonlPath)
  doAssert writeRes.len == 0
  let rawJsonl = readFile(jsonlPath)
  doAssert '\r' notin rawJsonl
  doAssert rawJsonl.endsWith("\n")
  let lines = rawJsonl.splitLines()
  # splitLines on trailing LF gives len = allIssues.len + 1 with empty last element
  doAssert lines.len == allIssues.len + 1
  doAssert lines[^1] == ""
  for i in 0 ..< allIssues.len:
    doAssert lines[i] == checkEncode(allIssues[i])

  echo "[PASS] Issue encode, exact Edit B match, UTF-8/control escaping, sort, and issues.jsonl"

proc testFailureModes(tmpRoot: string) =
  let validImg = Image(
    width: 2, height: 2,
    rgba: @[
      [0.1'f32, 0.2'f32, 0.3'f32, 1.0'f32],
      [0.4'f32, 0.5'f32, 0.6'f32, 1.0'f32],
      [0.7'f32, 0.8'f32, 0.9'f32, 1.0'f32],
      [1.0'f32, 1.0'f32, 1.0'f32, 1.0'f32]
    ],
    depthM: @[1.0'f32, 2.0'f32, 3.0'f32, 4.0'f32],
    labels: @[1'u32, 2'u32, 3'u32, 0'u32]
  )

  # Nonexistent parent directory -> IO001
  let missingDirIssues = checkSave(validImg, joinPath(tmpRoot, "does_not_exist", "out.ppm"))
  doAssert missingDirIssues.len == 1
  doAssert missingDirIssues[0].code == "IO001"
  doAssert missingDirIssues[0].stage == "export"
  doAssert missingDirIssues[0].severity == Severity.error

  # Empty path -> IO001
  let emptyPathIssues = checkSave(validImg, "")
  doAssert emptyPathIssues.len == 1 and emptyPathIssues[0].code == "IO001"

  # Existing directory as target -> IO001
  let dirTargetIssues = checkSave(validImg, tmpRoot)
  doAssert dirTargetIssues.len == 1 and dirTargetIssues[0].code == "IO001"

  # Read-only directory -> IO001 (skip only if running as root where chmod 0555 is ignored)
  let roDir = joinPath(tmpRoot, "readonly_dir")
  createDir(roDir)
  setFilePermissions(roDir, {fpUserRead, fpUserExec})
  let roTarget = joinPath(roDir, "blocked.ppm")
  let roIssues = checkSave(validImg, roTarget)
  setFilePermissions(roDir, {fpUserRead, fpUserWrite, fpUserExec})
  if not fileExists(roTarget):
    doAssert roIssues.len == 1 and roIssues[0].code == "IO001"

  # Zero dimensions -> IO001
  let zeroImg = Image(width: 0, height: 4, rgba: @[], depthM: @[], labels: @[])
  let zeroIssues = checkSave(zeroImg, joinPath(tmpRoot, "zero.ppm"))
  doAssert zeroIssues.len == 1 and zeroIssues[0].code == "IO001"

  # Over 16,777,216 pixels -> CAP001 (checked product before allocation, including high(int32))
  let hugeImg = Image(width: 4097, height: 4097, rgba: @[], depthM: @[], labels: @[])
  let hugeIssues = checkSave(hugeImg, joinPath(tmpRoot, "huge.ppm"))
  doAssert hugeIssues.len == 1 and hugeIssues[0].code == "CAP001"
  let maxIntImg = Image(width: high(int32), height: high(int32), rgba: @[], depthM: @[], labels: @[])
  let maxIntIssues = checkSave(maxIntImg, joinPath(tmpRoot, "maxint.ppm"))
  doAssert maxIntIssues.len == 1 and maxIntIssues[0].code == "CAP001"

  # Malformed PPM header rejection
  let badPpmPath = joinPath(tmpRoot, "bad_header.ppm")
  writeFile(badPpmPath, "P6\n9999999999 2\n255\n")
  let badPpmRep = api.readPpmP6(badPpmPath)
  doAssert badPpmRep.issues.len == 1 and badPpmRep.issues[0].code == "IO001"

  # Length mismatch -> IO001
  let badLenImg = Image(width: 2, height: 2, rgba: @[[0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32]], depthM: @[], labels: @[])
  let badLenIssues = checkSave(badLenImg, joinPath(tmpRoot, "badlen.ppm"))
  doAssert badLenIssues.len == 1 and badLenIssues[0].code == "IO001"

  # Non-finite RGBA -> NUM001
  var nanImg = validImg
  nanImg.rgba[2][1] = NaN.float32
  let nanPath = joinPath(tmpRoot, "nan.ppm")
  let nanIssues = checkSave(nanImg, nanPath)
  doAssert nanIssues.len == 1 and nanIssues[0].code == "NUM001"
  doAssert not fileExists(nanPath)

  var infImg = validImg
  infImg.rgba[1][0] = Inf.float32
  let infIssues = checkSave(infImg, joinPath(tmpRoot, "inf.ppm"))
  doAssert infIssues.len == 1 and infIssues[0].code == "NUM001"

  # Non-finite and negative depth -> NUM001
  var negDepthImg = validImg
  negDepthImg.depthM[1] = -0.5'f32
  let negDepthIssues = api.saveDepth(negDepthImg, joinPath(tmpRoot, "neg.depth"))
  doAssert negDepthIssues.len == 1 and negDepthIssues[0].code == "NUM001"

  var nanDepthImg = validImg
  nanDepthImg.depthM[0] = NaN.float32
  let nanDepthIssues = api.saveDepth(nanDepthImg, joinPath(tmpRoot, "nan.depth"))
  doAssert nanDepthIssues.len == 1 and nanDepthIssues[0].code == "NUM001"

  # Write all generated failure issues to a JSONL file for jsonschema validation
  let errJsonlPath = joinPath(tmpRoot, "export_errors.jsonl")
  let errWrite = api.writeIssuesJsonl(
    missingDirIssues & emptyPathIssues & dirTargetIssues & hugeIssues & nanIssues & negDepthIssues,
    errJsonlPath
  )
  doAssert errWrite.len == 0
  echo "[PASS] Write failures (IO001), pixel cap (CAP001), and non-finite checks (NUM001)"

proc testSidecarsAndMeasurements(tmpRoot: string) =
  let w = 5'i32
  let h = 3'i32
  let n = int(w * h)
  var rgba = newSeq[Vec4](n)
  var labels = newSeq[uint32](n)
  var depthM = newSeq[float32](n)
  for i in 0 ..< n:
    rgba[i] = [float32(i) / 14.0'f32, 0.25'f32, 0.75'f32, 1.0'f32]
    labels[i] = uint32(i mod 4)
    depthM[i] = if i == 0: -0.0'f32 else: float32(i) * 1.25'f32
  # Put distinctive multi-byte values to verify exact little-endian layout
  labels[1] = 0x12345678'u32
  labels[2] = 0xDEADBEEF'u32
  depthM[1] = 1.0'f32 # IEEE 754 float32 1.0 = 0x3F800000 -> LE [0x00, 0x00, 0x80, 0x3F]
  depthM[2] = 7.854321'f32

  let img = Image(width: w, height: h, rgba: rgba, depthM: depthM, labels: labels)
  let snap = Snapshot(
    tick: Tick(182400),
    camera: Camera(
      eye: Point[World]([4.0'f32, 3.3'f32, 7.0'f32]),
      target: Point[World]([0.0'f32, 1.0'f32, 0.0'f32]),
      up: Direction[World]([0.0'f32, 1.0'f32, 0.0'f32]),
      vfovRad: 0.62'f32,
      nearM: 0.1'f32,
      farM: 40.0'f32
    ),
    instances: @[
      Instance(id: Id("cargo"), toWorld: makeTranslation(0.0'f32, 1.3'f32, 0.0'f32), extent: [0.8'f32, 0.6'f32, 0.6'f32], albedo: [0.9'f32, 0.3'f32, 0.04'f32]),
      Instance(id: Id("floor"), toWorld: makeTranslation(0.0'f32, -0.05'f32, 0.0'f32), extent: [12.0'f32, 0.1'f32, 12.0'f32], albedo: [0.12'f32, 0.15'f32, 0.2'f32]),
      Instance(id: Id("head"), toWorld: makeTranslation(0.0'f32, 1.7'f32, 0.0'f32), extent: [0.52'f32, 0.2'f32, 0.46'f32], albedo: [0.08'f32, 0.55'f32, 0.55'f32])
    ]
  )

  doAssert api.frameStem(114) == "000114"
  doAssert api.frameStem(0) == "000000"

  let framesDir = joinPath(tmpRoot, "dir with spaces", "frames")
  createDir(framesDir)
  let basePath = joinPath(framesDir, api.frameStem(114))
  let bundleIssues = api.saveFrameBundle(snap, img, basePath)
  doAssert bundleIssues.len == 0, "Frame bundle failed: " & $bundleIssues

  # Verify raw endianness of .ids
  let idsRaw = readFile(basePath & ".ids")
  doAssert idsRaw.len == n * 4
  # labels[1] = 0x12345678 -> LE bytes [0x78, 0x56, 0x34, 0x12]
  doAssert uint8(idsRaw[4]) == 0x78'u8
  doAssert uint8(idsRaw[5]) == 0x56'u8
  doAssert uint8(idsRaw[6]) == 0x34'u8
  doAssert uint8(idsRaw[7]) == 0x12'u8
  # labels[2] = 0xDEADBEEF -> LE bytes [0xEF, 0xBE, 0xAD, 0xDE]
  doAssert uint8(idsRaw[8]) == 0xEF'u8
  doAssert uint8(idsRaw[9]) == 0xBE'u8
  doAssert uint8(idsRaw[10]) == 0xAD'u8
  doAssert uint8(idsRaw[11]) == 0xDE'u8

  let idsRead = api.readIds(basePath & ".ids", w, h)
  doAssert idsRead.issues.len == 0
  doAssert idsRead.value == labels

  # Verify raw endianness of .depth
  let depthRaw = readFile(basePath & ".depth")
  doAssert depthRaw.len == n * 4
  # depthM[0] = -0.0 canonicalized to +0.0 -> [0x00, 0x00, 0x00, 0x00]
  doAssert uint8(depthRaw[0]) == 0x00'u8 and uint8(depthRaw[1]) == 0x00'u8 and
           uint8(depthRaw[2]) == 0x00'u8 and uint8(depthRaw[3]) == 0x00'u8
  # depthM[1] = 1.0f -> [0x00, 0x00, 0x80, 0x3F]
  doAssert uint8(depthRaw[4]) == 0x00'u8
  doAssert uint8(depthRaw[5]) == 0x00'u8
  doAssert uint8(depthRaw[6]) == 0x80'u8
  doAssert uint8(depthRaw[7]) == 0x3F'u8

  let depthRead = api.readDepth(basePath & ".depth", w, h)
  doAssert depthRead.issues.len == 0
  doAssert depthRead.value.len == n
  for i in 0 ..< n:
    let expected = if i == 0: 0.0'f32 else: depthM[i]
    doAssert depthRead.value[i] == expected

  # Verify wrong-dimension readIds / readDepth rejects cleanly
  let wrongIds = api.readIds(basePath & ".ids", 4, 4)
  doAssert wrongIds.issues.len == 1 and wrongIds.issues[0].code == "IO001"
  let wrongDepth = api.readDepth(basePath & ".depth", 4, 4)
  doAssert wrongDepth.issues.len == 1 and wrongDepth.issues[0].code == "IO001"

  # Verify frame sidecar .json
  let sidecarRaw = readFile(basePath & ".json")
  doAssert sidecarRaw.endsWith("\n") and '\r' notin sidecarRaw
  let sidecarJson = parseJson(sidecarRaw)
  doAssert sidecarJson["version"].getInt() == 1
  doAssert sidecarJson["tick"].getInt() == 182400
  doAssert sidecarJson["size"]["width"].getInt() == 5
  doAssert sidecarJson["size"]["height"].getInt() == 3
  doAssert sidecarJson["planes"]["ids"]["format"].getStr() == "uint32_le"
  doAssert sidecarJson["planes"]["ids"]["bytes"].getInt() == 60
  doAssert sidecarJson["planes"]["depth"]["format"].getStr() == "float32_le"
  doAssert sidecarJson["planes"]["depth"]["bytes"].getInt() == 60
  doAssert sidecarJson["labels"].len == 4
  doAssert sidecarJson["labels"][0]["label"].getInt() == 0
  doAssert sidecarJson["labels"][0]["id"].getStr() == ""
  doAssert sidecarJson["labels"][1]["id"].getStr() == "cargo"
  doAssert sidecarJson["labels"][3]["id"].getStr() == "head"
  doAssert sidecarJson["poses"].len == 3
  doAssert abs(sidecarJson["poses"][0]["center"][1].getFloat() - 1.3) < 1e-5
  doAssert abs(sidecarJson["poses"][2]["toWorldCols"][3][1].getFloat() - 1.7) < 1e-5

  # Non-finite camera in sidecar rejected cleanly
  var badSnap = snap
  badSnap.camera.vfovRad = NaN.float32
  let badSidecar = api.encodeFrameSidecar(badSnap, w, h)
  doAssert badSidecar.issues.len == 1 and badSidecar.issues[0].code == "NUM001"

  # Verify measurements.json
  let meas = Measurements(
    timings: @[
      StageTiming(stage: "plan", elapsedMs: 0.42),
      StageTiming(stage: "render", elapsedMs: 12.75)
    ],
    bounds: @[
      SubjectBounds(
        id: Id("cargo"), pixelCount: 1500, coverage: 0.0065,
        minX: 120, maxX: 180, minY: 140, maxY: 190,
        minDepthM: 6.2'f32, maxDepthM: 7.4'f32
      )
    ],
    counts: @[
      MeasurementCount(name: "framesRendered", value: 240),
      MeasurementCount(name: "errorCount", value: 0)
    ],
    tolerances: @[
      ToleranceEntry(name: "contact_gap_m", absTol: 1e-5, relTol: 0.0)
    ],
    failureIntervals: @[
      FailureInterval(
        code: "VIEW001", subject: Id("cargo"),
        firstTick: Tick(0), lastTick: Tick(1600),
        count: 2, worstTick: Tick(1600), worstValue: 0.0001
      )
    ]
  )
  let measPath = joinPath(tmpRoot, "dir with spaces", "measurements.json")
  let measIssues = api.writeMeasurements(meas, measPath)
  doAssert measIssues.len == 0
  let measRaw = readFile(measPath)
  doAssert measRaw.endsWith("\n") and '\r' notin measRaw
  let measJson = parseJson(measRaw)
  doAssert measJson["version"].getInt() == 1
  doAssert measJson["timings"].len == 2
  doAssert measJson["bounds"][0]["id"].getStr() == "cargo"
  doAssert measJson["counts"]["framesRendered"].getInt() == 240
  doAssert measJson["tolerances"][0]["name"].getStr() == "contact_gap_m"
  doAssert measJson["failureIntervals"][0]["code"].getStr() == "VIEW001"

  # Non-finite measurement rejected
  var badMeas = meas
  badMeas.timings[0].elapsedMs = Inf
  let badMeasRep = api.encodeMeasurements(badMeas)
  doAssert badMeasRep.issues.len == 1 and badMeasRep.issues[0].code == "NUM001"

  echo "[PASS] Sidecars (.ids LE, .depth LE, .json), frame bundle, and measurements.json"

proc testJsonSchemaValidation(tmpRoot: string) =
  let jsonlFiles = @[
    joinPath(tmpRoot, "dir with spaces", "issues.jsonl"),
    joinPath(tmpRoot, "export_errors.jsonl")
  ]
  let pyCode = """
import json, sys
import jsonschema

with open("contracts/diagnostic.schema.json", "r", encoding="utf-8") as f:
    schema = json.load(f)
validator = jsonschema.Draft202012Validator(schema)

total = 0
for path in sys.argv[1:]:
    with open(path, "r", encoding="utf-8") as f:
        for lineno, line in enumerate(f, 1):
            assert line.endswith("\n"), f"{path}:{lineno} missing LF"
            obj = json.loads(line)
            validator.validate(obj)
            total += 1
assert total >= 8, f"expected >= 8 records, got {total}"
print(f"jsonschema validated {total} records cleanly")
"""
  let pyScript = joinPath(tmpRoot, "validate_schema.py")
  writeFile(pyScript, pyCode)
  let (output, exitCode) = execCmdEx(
    "python3 " & quoteShell(pyScript) & " " &
    quoteShell(jsonlFiles[0]) & " " & quoteShell(jsonlFiles[1])
  )
  doAssert exitCode == 0, "python3 jsonschema validation failed:\n" & output
  echo "[PASS] Independent jsonschema validation: " & output.strip()

proc main() =
  let tmpRoot = joinPath(getTempDir(), "nim_anim_test_output_" & $getCurrentProcessId())
  if dirExists(tmpRoot):
    removeDir(tmpRoot)
  createDir(tmpRoot)
  try:
    testSrgbTransfer()
    testPpmRowOrderPitchAndSpaces(tmpRoot)
    testPpmThresholds(tmpRoot)
    testEncodeAndJsonl(tmpRoot)
    testFailureModes(tmpRoot)
    testSidecarsAndMeasurements(tmpRoot)
    testJsonSchemaValidation(tmpRoot)
    echo "ALL OUTPUT TESTS PASSED"
  finally:
    if dirExists(tmpRoot):
      removeDir(tmpRoot)

main()
