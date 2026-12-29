## NimVM compile-time baking vs cached native generator experiment (SPEC §11).
## Pure Nim stdlib, zero GL deps, zero mutable globals.
import std/[algorithm, math, monotimes, os, osproc, streams, strutils, times]
import ../../contracts/v1

const
  DefaultBakeSizeThresholdBytes* = 64'i64 * 1024'i64
  DefaultBakeCompileThresholdMs* = 100.0'f64
  MaxNimVmBakeBytes* = 1024'i64 * 1024'i64  ## 1 MiB hard cap against unbounded precomputation
  MaxBakeEntries* = 262_144'i64             ## Hard entry cap against unbounded precomputation

type
  BakeMode* = enum
    bmNimVmConst,
    bmCachedNativeJob

  BakePolicy* = object
    maxBytes*: int64
    maxCompileDeltaMs*: float64

  BakeSamplePoint* = object
    sizeLabel*: string
    payloadBytes*: int64
    entryCount*: int
    baselineCompileMs*: float64
    medianCompileMs*: float64
    compileDeltaMs*: float64
    baselineBinaryBytes*: int64
    binaryBytes*: int64
    binarySizeDeltaBytes*: int64
    peakRssKiB*: int64
    recommendedMode*: BakeMode

  BakeExperimentReport* = object
    nimVersion*: string
    repeats*: int
    policy*: BakePolicy
    points*: seq[BakeSamplePoint]

  FixtureCheckResult* = object
    intExactMatches*: int
    floatSamples*: int
    floatMaxErr*: float64
    floatTolerance*: float64

proc defaultBakePolicy*(): BakePolicy =
  BakePolicy(
    maxBytes: DefaultBakeSizeThresholdBytes,
    maxCompileDeltaMs: DefaultBakeCompileThresholdMs,
  )

proc makeBakeIssue(code, message, hint: string, severity: Severity = Severity.error): Issue =
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: "bake",
    severity: severity,
    subject: Id(""),
    source: Span(path: "", line: 0'i32, column: 0'i32),
    tick: Tick(-1'i64),
  )

proc recommendBakeMode*(
    bytes: int64,
    compileDeltaMs: float64,
    policy: BakePolicy = defaultBakePolicy(),
): BakeMode =
  ## SPEC §11 initial policy: move candidates over 64 KiB of output or
  ## 100 ms of added median compilation into the cached native job path.
  if bytes > policy.maxBytes or compileDeltaMs > policy.maxCompileDeltaMs:
    bmCachedNativeJob
  else:
    bmNimVmConst

# ---------------------------------------------------------------------------
# Pure deterministic table generators (callable in BOTH NimVM & native C)
# ---------------------------------------------------------------------------
proc generateIntTable*(n: int): seq[int64] =
  ## Deterministic Q16 fixed-point cubic Hermite smoothstep table:
  ## s(u) = u^2 * (3 - 2u) in [0, 65536]. Safe from int64 overflow for all valid n.
  result = newSeq[int64](n)
  if n <= 0:
    return
  if n == 1:
    result[0] = 0'i64
    return
  let denom = int64(n - 1)
  for i in 0 ..< n:
    let u = (int64(i) shl 16) div denom
    let u2 = (u * u) shr 16
    let threeMinus2u = (3'i64 shl 16) - (2'i64 * u)
    result[i] = (u2 * threeMinus2u) shr 16

proc generateFloatTable*(n: int): seq[float32] =
  ## Deterministic smoothstep + Schlick-Fresnel BRDF lookup table in float64 -> float32.
  ## Callable identically in NimVM and native C.
  result = newSeq[float32](n)
  if n <= 0:
    return
  if n == 1:
    result[0] = 0.04'f32
    return
  let inv = 1.0'f64 / float64(n - 1)
  for i in 0 ..< n:
    let u = float64(i) * inv
    let smooth = u * u * (3.0'f64 - 2.0'f64 * u)
    let oneMinusU = 1.0'f64 - u
    let om2 = oneMinusU * oneMinusU
    let schlick = 0.04'f64 + 0.96'f64 * (om2 * om2 * oneMinusU)
    result[i] = float32(0.5'f64 * smooth + 0.5'f64 * schlick)

# Actual NimVM compile-time baked 64-sample fixtures (SPEC §11)
const
  BakedIntTable64* = generateIntTable(64)
  BakedFloatTable64* = generateFloatTable(64)

proc checkedGenerateIntTable*(n: int): Report[seq[int64]] =
  ## Bounds-checked table generator rejecting unbounded precomputation with CAP001.
  if n <= 0:
    result.issues.add(
      makeBakeIssue(
        code = "CAP001",
        message = "Requested bake table entry count " & $n & " is nonpositive; expected 1.." & $MaxBakeEntries & ".",
        hint = "Request a positive bounded entry count.",
      )
    )
    return
  let n64 = int64(n)
  let bytes = n64 * 8'i64
  if n64 > MaxBakeEntries or bytes > MaxNimVmBakeBytes:
    result.issues.add(
      makeBakeIssue(
        code = "CAP001",
        message = "Requested integer bake table (" & $n & " entries, " & $bytes &
          " bytes) exceeds safety limits (max entries=" & $MaxBakeEntries &
          ", max bytes=" & $MaxNimVmBakeBytes & ").",
        hint = "Reduce table size or route large precomputation through an explicit cached native job.",
      )
    )
    return
  result.value = generateIntTable(n)

proc checkedGenerateFloatTable*(n: int): Report[seq[float32]] =
  ## Bounds-checked float table generator rejecting unbounded precomputation with CAP001.
  if n <= 0:
    result.issues.add(
      makeBakeIssue(
        code = "CAP001",
        message = "Requested float bake table entry count " & $n & " is nonpositive; expected 1.." & $MaxBakeEntries & ".",
        hint = "Request a positive bounded entry count.",
      )
    )
    return
  let n64 = int64(n)
  let bytes = n64 * 4'i64
  if n64 > MaxBakeEntries or bytes > MaxNimVmBakeBytes:
    result.issues.add(
      makeBakeIssue(
        code = "CAP001",
        message = "Requested float bake table (" & $n & " entries, " & $bytes &
          " bytes) exceeds safety limits (max entries=" & $MaxBakeEntries &
          ", max bytes=" & $MaxNimVmBakeBytes & ").",
        hint = "Reduce table size or route large precomputation through an explicit cached native job.",
      )
    )
    return
  result.value = generateFloatTable(n)

proc verifyBakedFixture64*(floatTol: float64 = 1e-6'f64): Report[FixtureCheckResult] =
  ## Compares the 64-sample NimVM const fixtures against the native runtime generators:
  ## exact bitwise equality for integers, declared tolerance for float32.
  let runtimeInt = generateIntTable(64)
  let runtimeFloat = generateFloatTable(64)

  var exactCount = 0
  for i in 0 ..< 64:
    if BakedIntTable64[i] != runtimeInt[i]:
      result.issues.add(
        makeBakeIssue(
          code = "NUM001",
          message = "NimVM vs native integer bake mismatch at sample " & $i &
            ": vm=" & $BakedIntTable64[i] & ", native=" & $runtimeInt[i] & ".",
          hint = "Keep integer bake math overflow-free and independent of host word quirks.",
        )
      )
      return
    inc exactCount

  var maxErr = 0.0'f64
  for i in 0 ..< 64:
    let a = float64(BakedFloatTable64[i])
    let b = float64(runtimeFloat[i])
    if classify(a) in {fcNan, fcInf, fcNegInf} or classify(b) in {fcNan, fcInf, fcNegInf}:
      result.issues.add(
        makeBakeIssue(
          code = "NUM001",
          message = "Nonfinite float in NimVM vs native bake comparison at sample " & $i & ".",
          hint = "Verify float table generator domain avoids NaN/Inf.",
        )
      )
      return
    let err = abs(a - b)
    if err > maxErr:
      maxErr = err
    if err > floatTol:
      result.issues.add(
        makeBakeIssue(
          code = "NUM001",
          message = "NimVM vs native float bake error " & $err & " at sample " & $i &
            " exceeds tolerance " & $floatTol & " (vm=" & $a & ", native=" & $b & ").",
          hint = "Check float rounding parity between NimVM and native C codegen.",
        )
      )
      return

  result.value = FixtureCheckResult(
    intExactMatches: exactCount,
    floatSamples: 64,
    floatMaxErr: maxErr,
    floatTolerance: floatTol,
  )

# ---------------------------------------------------------------------------
# Isolated NimVM compile-time, binary-size & peak-RSS sweep harness
# ---------------------------------------------------------------------------
proc emitProbeSource(entryCount: int): string =
  if entryCount == 0:
    return """
proc main() =
  var acc = 0'u64
  for i in 0 ..< 64:
    acc += uint64(i)
  echo acc
main()
"""
  let nStr = $entryCount
  """
proc buildTable(n: static[int]): array[n, uint32] =
  let denom = int64(n - 1)
  for i in 0 ..< n:
    let u = (int64(i) shl 16) div denom
    let u2 = (u * u) shr 16
    let threeMinus2u = (3'i64 shl 16) - (2'i64 * u)
    result[i] = uint32((u2 * threeMinus2u) shr 16)

const BakedTable = buildTable(""" & nStr & """)

proc main() =
  var acc = 0'u64
  for i in 0 ..< BakedTable.len:
    acc += uint64(BakedTable[i])
  echo acc
main()
"""

proc medianFloat(vals: seq[float64]): float64 =
  if vals.len == 0:
    return 0.0
  var s = vals
  s.sort()
  let mid = s.len div 2
  if (s.len and 1) == 1: s[mid]
  else: 0.5'f64 * (s[mid - 1] + s[mid])

proc medianInt64(vals: seq[int64]): int64 =
  if vals.len == 0:
    return 0'i64
  var s = vals
  s.sort()
  s[s.len div 2]

proc compileOnceMeasured(
    srcPath, outBin, nimcacheDir, rssFile: string,
    useUsrBinTime: bool,
): tuple[ok: bool, compileMs: float64, binBytes: int64, peakRssKiB: int64, errMsg: string] =
  if dirExists(nimcacheDir):
    removeDir(nimcacheDir)
  if fileExists(outBin):
    removeFile(outBin)
  if fileExists(rssFile):
    removeFile(rssFile)

  let t0 = getMonoTime()
  var exitCode = -1
  var output = ""
  if useUsrBinTime:
    let p = startProcess(
      "/usr/bin/time",
      args = @[
        "-f", "%M",
        "-o", rssFile,
        "nim", "c", "-d:release", "--mm:orc", "--hints:off", "--warnings:off",
        "--nimcache:" & nimcacheDir,
        "-o:" & outBin,
        srcPath,
      ],
      options = {poStdErrToStdOut},
    )
    output = p.outputStream.readAll()
    exitCode = p.waitForExit()
    p.close()
  else:
    let p = startProcess(
      "nim",
      args = @[
        "c", "-d:release", "--mm:orc", "--hints:off", "--warnings:off",
        "--nimcache:" & nimcacheDir,
        "-o:" & outBin,
        srcPath,
      ],
      options = {poUsePath, poStdErrToStdOut},
    )
    output = p.outputStream.readAll()
    exitCode = p.waitForExit()
    p.close()

  let t1 = getMonoTime()
  let elapsedMs = float64((t1 - t0).inNanoseconds) / 1_000_000.0'f64

  if exitCode != 0:
    return (false, elapsedMs, 0'i64, 0'i64, "nim compile failed (exit " & $exitCode & "): " & output.strip())

  let binBytes = if fileExists(outBin): getFileSize(outBin) else: 0'i64
  var rssKiB = 0'i64
  if useUsrBinTime and fileExists(rssFile):
    let rssText = readFile(rssFile).strip()
    try:
      rssKiB = parseBiggestInt(rssText)
    except ValueError:
      rssKiB = 0'i64

  (true, elapsedMs, binBytes, rssKiB, "")

proc runBakePolicyExperiment*(
    workDir: string,
    sizesKiB: seq[int] = @[1, 16, 64, 256, 512],
    repeats: int = 3,
    policy: BakePolicy = defaultBakePolicy(),
): Report[BakeExperimentReport] =
  ## Measures median compile time delta, binary size delta, and peak RSS across
  ## increasing NimVM baked const table sizes in isolated /tmp workDir.
  if repeats <= 0:
    result.issues.add(
      makeBakeIssue(
        code = "CAP001",
        message = "Bake experiment repeats must be positive, got " & $repeats & ".",
        hint = "Pass repeats >= 1 (default 3).",
      )
    )
    return

  for sz in sizesKiB:
    let payloadBytes = int64(sz) * 1024'i64
    let entryCount = sz * 256 # uint32 = 4 bytes
    if sz <= 0 or payloadBytes > MaxNimVmBakeBytes or int64(entryCount) > MaxBakeEntries:
      result.issues.add(
        makeBakeIssue(
          code = "CAP001",
          message = "Requested bake sweep size " & $sz & " KiB (" & $entryCount &
            " uint32 entries) is outside allowed bounds (1.." & $(MaxNimVmBakeBytes div 1024) & " KiB).",
          hint = "Keep NimVM bake experiment sizes within configured safety bounds.",
        )
      )
      return

  try:
    createDir(workDir)
  except OSError as e:
    result.issues.add(
      makeBakeIssue(
        code = "IO001",
        message = "Failed to create bake experiment directory '" & workDir & "': " & e.msg,
        hint = "Provide a writable temporary directory such as /tmp/nim_bake_exp.",
      )
    )
    return

  let useUsrBinTime = fileExists("/usr/bin/time")

  # Measure baseline (0-byte table)
  let baseSrc = joinPath(workDir, "probe_base.nim")
  let baseBin = joinPath(workDir, "probe_base_bin")
  let baseCache = joinPath(workDir, "nimcache_base")
  let rssFile = joinPath(workDir, "rss.txt")
  writeFile(baseSrc, emitProbeSource(0))

  # Unmeasured warmup compile to eliminate cold OS page-cache skew on baseline timing
  discard compileOnceMeasured(baseSrc, baseBin, baseCache, rssFile, useUsrBinTime)

  var baseTimes = newSeqOfCap[float64](repeats)
  var baseBinBytes = 0'i64
  for r in 0 ..< repeats:
    let m = compileOnceMeasured(baseSrc, baseBin, baseCache, rssFile, useUsrBinTime)
    if not m.ok:
      result.issues.add(
        makeBakeIssue(
          code = "IO001",
          message = "Baseline bake probe compilation failed: " & m.errMsg,
          hint = "Verify Nim compiler is on PATH and workDir is writable.",
        )
      )
      return
    baseTimes.add(m.compileMs)
    baseBinBytes = m.binBytes

  let baselineCompileMs = medianFloat(baseTimes)

  var points = newSeqOfCap[BakeSamplePoint](sizesKiB.len)
  for sz in sizesKiB:
    let payloadBytes = int64(sz) * 1024'i64
    let entryCount = sz * 256 # 4 bytes per uint32
    let srcPath = joinPath(workDir, "probe_" & $sz & "k.nim")
    let binPath = joinPath(workDir, "probe_" & $sz & "k_bin")
    let cacheDir = joinPath(workDir, "nimcache_" & $sz & "k")
    writeFile(srcPath, emitProbeSource(entryCount))

    var runTimes = newSeqOfCap[float64](repeats)
    var runRss = newSeqOfCap[int64](repeats)
    var binBytes = 0'i64

    for r in 0 ..< repeats:
      let m = compileOnceMeasured(srcPath, binPath, cacheDir, rssFile, useUsrBinTime)
      if not m.ok:
        result.issues.add(
          makeBakeIssue(
            code = "IO001",
            message = "Bake probe compilation failed for " & $sz & " KiB: " & m.errMsg,
            hint = "Inspect Nim compiler output and temporary directory permissions.",
          )
        )
        return
      runTimes.add(m.compileMs)
      runRss.add(m.peakRssKiB)
      binBytes = m.binBytes

    let medMs = medianFloat(runTimes)
    let deltaMs = medMs - baselineCompileMs
    let medRss = medianInt64(runRss)
    let mode = recommendBakeMode(payloadBytes, deltaMs, policy)

    points.add(
      BakeSamplePoint(
        sizeLabel: $sz & " KiB",
        payloadBytes: payloadBytes,
        entryCount: entryCount,
        baselineCompileMs: baselineCompileMs,
        medianCompileMs: medMs,
        compileDeltaMs: deltaMs,
        baselineBinaryBytes: baseBinBytes,
        binaryBytes: binBytes,
        binarySizeDeltaBytes: binBytes - baseBinBytes,
        peakRssKiB: medRss,
        recommendedMode: mode,
      )
    )

    if dirExists(cacheDir): removeDir(cacheDir)
    if fileExists(binPath): removeFile(binPath)
    if fileExists(srcPath): removeFile(srcPath)

  if dirExists(baseCache): removeDir(baseCache)
  if fileExists(baseBin): removeFile(baseBin)
  if fileExists(baseSrc): removeFile(baseSrc)
  if fileExists(rssFile): removeFile(rssFile)

  result.value = BakeExperimentReport(
    nimVersion: NimVersion,
    repeats: repeats,
    policy: policy,
    points: points,
  )
