## Standalone test suite for Ticket G5-CACHE (src/cache/api.nim, SPEC §11).
import std/[math, os, strformat, strutils]
import ../../contracts/v1
import ../../src/cache/api as cacheApi

proc hasErrors(issues: seq[Issue]): bool =
  for iss in issues:
    if iss.severity == Severity.error:
      return true
  false

proc assertIssueCode(issues: seq[Issue], code: string, sev: Severity = Severity.error) =
  for iss in issues:
    doAssert iss.stage in ["bake", "plan", "read", "sample", "kernel", "layout", "render", "inspect", "export"]
    doAssert iss.message.len > 0 and iss.hint.len > 0
    if iss.code == code and iss.severity == sev:
      return
  doAssert false, "Expected issue code " & code & " (" & $sev & "), got: " & $issues

proc toBytes(s: string): seq[byte] =
  result = newSeq[byte](s.len)
  for i in 0 ..< s.len:
    result[i] = byte(s[i])

# ---------------------------------------------------------------------------
# Test 1: Pure-Nim FIPS 180-4 SHA-256 vectors
# ---------------------------------------------------------------------------
proc testSha256() =
  doAssert cacheApi.sha256Hex("") ==
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
  doAssert cacheApi.sha256Hex("abc") ==
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
  doAssert cacheApi.sha256Hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq") ==
    "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
  # 55-byte, 56-byte, 64-byte boundary checks
  doAssert cacheApi.sha256Hex("a".repeat(55)).len == 64
  doAssert cacheApi.sha256Hex("a".repeat(56)).len == 64
  doAssert cacheApi.sha256Hex("a".repeat(64)).len == 64

# ---------------------------------------------------------------------------
# Test 2: NimVM Bake vs Native Generator & Policy Thresholds
# ---------------------------------------------------------------------------
proc testNimVmBakeFixtureAndCaps() =
  # 64-sample NimVM const vs runtime native generator
  let fix = cacheApi.verifyBakedFixture64(1e-6'f64)
  doAssert not hasErrors(fix.issues), "Fixture check failed: " & $fix.issues
  doAssert fix.value.intExactMatches == 64
  doAssert fix.value.floatSamples == 64
  doAssert fix.value.floatMaxErr <= 1e-6'f64
  doAssert cacheApi.BakedIntTable64[0] == 0'i64
  doAssert cacheApi.BakedIntTable64[63] == 65536'i64

  # Policy threshold unit checks (SPEC §11: 64 KiB / 100 ms)
  doAssert cacheApi.recommendBakeMode(1024, 5.0) == bmNimVmConst
  doAssert cacheApi.recommendBakeMode(64 * 1024, 100.0) == bmNimVmConst
  doAssert cacheApi.recommendBakeMode(64 * 1024 + 1, 1.0) == bmCachedNativeJob
  doAssert cacheApi.recommendBakeMode(1024, 100.01) == bmCachedNativeJob

  # Unbounded precomputation rejections -> CAP001
  assertIssueCode(cacheApi.checkedGenerateIntTable(0).issues, "CAP001")
  assertIssueCode(cacheApi.checkedGenerateIntTable(-10).issues, "CAP001")
  assertIssueCode(cacheApi.checkedGenerateIntTable(200_000).issues, "CAP001") # 1.6 MiB > 1 MiB
  assertIssueCode(cacheApi.checkedGenerateFloatTable(int(cacheApi.MaxBakeEntries) + 1).issues, "CAP001")
  assertIssueCode(cacheApi.runBakePolicyExperiment("/tmp/nim_cache_cap_unused", @[2048], 1).issues, "CAP001")

  # Bounded valid calls pass
  let okInt = cacheApi.checkedGenerateIntTable(128)
  doAssert not hasErrors(okInt.issues) and okInt.value.len == 128
  let okFloat = cacheApi.checkedGenerateFloatTable(128)
  doAssert not hasErrors(okFloat.issues) and okFloat.value.len == 128

  echo fmt"[BAKE FIXTURE] intExact=64/64 floatMaxErr={fix.value.floatMaxErr:.3e} (tol=1.000e-06)"

proc testNimVmBakeExperiment() =
  let workDir = "/tmp/nim_cache_test_bake_" & $getCurrentProcessId()
  if dirExists(workDir): removeDir(workDir)
  defer:
    if dirExists(workDir): removeDir(workDir)

  let rep = cacheApi.runBakePolicyExperiment(
    workDir = workDir,
    sizesKiB = @[1, 16, 64, 256, 512],
    repeats = 3,
  )
  doAssert not hasErrors(rep.issues), "Bake experiment failed: " & $rep.issues
  doAssert rep.value.points.len == 5

  echo "[BAKE SWEEP] Nim " & rep.value.nimVersion & " (repeats=3, policy: <=64 KiB & <=100 ms -> NimVM const):"
  echo "  Size     | Entries | Median(ms) | Delta(ms) | BinDelta(B) | PeakRSS(KiB) | Recommended"
  for pt in rep.value.points:
    let modeStr = if pt.recommendedMode == bmNimVmConst: "NimVM const" else: "Cached native job"
    echo fmt"  {pt.sizeLabel:<8} | {pt.entryCount:>7} | {pt.medianCompileMs:>10.1f} | {pt.compileDeltaMs:>+9.1f} | {pt.binarySizeDeltaBytes:>+11} | {pt.peakRssKiB:>12} | {modeStr}"

  # Verify binary size grows substantially at 256 KiB / 512 KiB and policy routes them to cached native job
  doAssert rep.value.points[3].binarySizeDeltaBytes >= 250 * 1024
  doAssert rep.value.points[4].binarySizeDeltaBytes >= 500 * 1024
  doAssert rep.value.points[3].recommendedMode == bmCachedNativeJob
  doAssert rep.value.points[4].recommendedMode == bmCachedNativeJob
  # Peak RSS should be positive when /usr/bin/time is present
  if fileExists("/usr/bin/time"):
    doAssert rep.value.points[0].peakRssKiB > 0

# ---------------------------------------------------------------------------
# Test 3: Content-addressed key canonicalization & atomic disk cache
# ---------------------------------------------------------------------------
proc testCacheKeyCanonicalization() =
  let base = CacheKeyInput(
    schemaVersion: 1,
    generatorDigest: "ABCD0123",
    dependencyDigests: @["dep_b", "dep_a"],
    canonicalInputs: @[
      paramFloat("z_zero", -0.0'f64),
      paramRate("rate", Rate(num: 60, den: 2)),
      paramInt("frames", 240),
      paramString("mode", "direct"),
    ],
    seed: 42'u64,
    compilerVersion: "2.2.10",
    numericProfile: "f32-f64",
    targetFeatures: @["avx2", "sse4"],
    sourceAssetDigests: @[
      SourceAssetDigest(logicalName: "b.mesh", sha256: "2222"),
      SourceAssetDigest(logicalName: "a.mesh", sha256: "1111"),
    ],
  )

  # Reordered keys/deps/features/assets, reduced rate 30/1, +0.0, lowercase hex -> EXACT SAME key
  let equiv = CacheKeyInput(
    schemaVersion: 1,
    generatorDigest: "abcd0123",
    dependencyDigests: @["DEP_A", "DEP_B"],
    canonicalInputs: @[
      paramString("mode", "direct"),
      paramInt("frames", 240),
      paramRate("rate", Rate(num: 30, den: 1)),
      paramFloat("z_zero", 0.0'f64),
    ],
    seed: 42'u64,
    compilerVersion: "2.2.10",
    numericProfile: "f32-f64",
    targetFeatures: @["sse4", "avx2"],
    sourceAssetDigests: @[
      SourceAssetDigest(logicalName: "a.mesh", sha256: "1111"),
      SourceAssetDigest(logicalName: "b.mesh", sha256: "2222"),
    ],
  )

  let k1 = cacheApi.computeCacheKey(base)
  let k2 = cacheApi.computeCacheKey(equiv)
  doAssert not hasErrors(k1.issues) and not hasErrors(k2.issues)
  doAssert cacheApi.isValidSha256Hex(k1.value)
  doAssert k1.value == k2.value, "Canonical equivalent inputs must yield identical SHA-256 key"

  # Fractional unreduced rate 90000/3003 == 30000/1001
  var f1 = base
  f1.canonicalInputs[1] = paramRate("rate", Rate(num: 90000, den: 3003))
  var f2 = base
  f2.canonicalInputs[1] = paramRate("rate", Rate(num: 30000, den: 1001))
  doAssert cacheApi.computeCacheKey(f1).value == cacheApi.computeCacheKey(f2).value

  # Any semantic change changes the key
  var diffSeed = base; diffSeed.seed = 43'u64
  doAssert cacheApi.computeCacheKey(diffSeed).value != k1.value

  var diffGen = base; diffGen.generatorDigest = "abcd0124"
  doAssert cacheApi.computeCacheKey(diffGen).value != k1.value

  var diffSchema = base; diffSchema.schemaVersion = 2
  doAssert cacheApi.computeCacheKey(diffSchema).value != k1.value

  var diffAsset = base; diffAsset.sourceAssetDigests[0].sha256 = "9999"
  doAssert cacheApi.computeCacheKey(diffAsset).value != k1.value

  # Reject invalid key inputs
  var badNan = base; badNan.canonicalInputs[0] = paramFloat("z_zero", NaN)
  assertIssueCode(cacheApi.computeCacheKey(badNan).issues, "NUM001")

  var badRate = base; badRate.canonicalInputs[1] = paramRate("rate", Rate(num: 0, den: 1))
  assertIssueCode(cacheApi.computeCacheKey(badRate).issues, "TIME002")

  var dupParam = base; dupParam.canonicalInputs.add(paramInt("frames", 240))
  assertIssueCode(cacheApi.computeCacheKey(dupParam).issues, "IO001")

proc testAtomicDiskCache() =
  let rootDir = "/tmp/nim_cache_test_store_" & $getCurrentProcessId()
  if dirExists(rootDir): removeDir(rootDir)
  defer:
    if dirExists(rootDir): removeDir(rootDir)

  let store = cacheApi.initCacheStore(rootDir, enabled = true)
  let key = cacheApi.sha256Hex("sample_artifact_key_1")
  let payload = toBytes("deterministic-payload-bytes-0123456789")

  # Initial miss
  let m0 = store.get(key)
  doAssert m0.kind == ckMiss and m0.issues.len == 0

  # Interrupted write temp sibling must be ignored by get()
  let finalPath = store.entryPath(key)
  createDir(parentDir(finalPath))
  let orphanTmp = finalPath & ".tmp.999999.12345"
  writeFile(orphanTmp, "partial-interrupted-write-garbage")
  let m1 = store.get(key)
  doAssert m1.kind == ckMiss, "get() must ignore interrupted-write .tmp.* sibling files"
  removeFile(orphanTmp)

  # Atomic put + hit
  let putIssues = store.put(key, payload)
  doAssert not hasErrors(putIssues)
  let h0 = store.get(key)
  doAssert h0.kind == ckHit
  doAssert h0.payload == payload
  doAssert h0.byteCount == int64(payload.len)
  doAssert h0.payloadSha256 == cacheApi.sha256Hex(payload)

  # Verify no leftover .tmp files in shard dir
  for kind, path in walkDir(parentDir(finalPath)):
    doAssert ".tmp." notin extractFilename(path), "Leftover temp file found: " & path

  # Empty payload round-trip
  let emptyKey = cacheApi.sha256Hex("empty_payload_key")
  doAssert not hasErrors(store.put(emptyKey, @[]))
  let hEmpty = store.get(emptyKey)
  doAssert hEmpty.kind == ckHit and hEmpty.payload.len == 0 and hEmpty.byteCount == 0

  # Corruption 1: flipped byte in payload -> ckCorrupt + warning IO001 + quarantine + clean recovery
  block:
    var raw = readFile(finalPath)
    raw[^1] = char(ord(raw[^1]) xor 0x01)
    writeFile(finalPath, raw)
    let c = store.get(key)
    doAssert c.kind == ckCorrupt
    assertIssueCode(c.issues, "IO001", Severity.warning)
    # Quarantined -> next lookup is clean miss
    doAssert store.get(key).kind == ckMiss
    # Recovery put -> clean hit
    doAssert not hasErrors(store.put(key, payload))
    doAssert store.get(key).kind == ckHit

  # Corruption 2: truncated file -> ckCorrupt
  block:
    writeFile(finalPath, "CGBK0001short")
    let c = store.get(key)
    doAssert c.kind == ckCorrupt
    assertIssueCode(c.issues, "IO001", Severity.warning)

  # Corruption 3: bad magic -> ckCorrupt
  block:
    doAssert not hasErrors(store.put(key, payload))
    var raw = readFile(finalPath)
    raw[0] = 'X'
    writeFile(finalPath, raw)
    let c = store.get(key)
    doAssert c.kind == ckCorrupt

  # Invalid key traversal rejected with IO001
  assertIssueCode(store.put("../escape", payload), "IO001")
  assertIssueCode(store.get("../escape").issues, "IO001")

  # Disabled cache never hits or writes
  let disabledRoot = rootDir & "_disabled"
  let dis = cacheApi.initCacheStore(disabledRoot, enabled = false)
  doAssert dis.put(key, payload).len == 0
  doAssert dis.get(key).kind == ckMiss
  doAssert not dirExists(disabledRoot)

# ---------------------------------------------------------------------------
# Test 4: 5-row SPEC §11 Invalidation Matrix + Cold vs Warm Bitwise Parity
# ---------------------------------------------------------------------------
proc testInvalidationMatrix() =
  let cacheDir = "/tmp/nim_cache_test_matrix_" & $getCurrentProcessId()
  if dirExists(cacheDir): removeDir(cacheDir)
  defer:
    if dirExists(cacheDir): removeDir(cacheDir)

  let rep = cacheApi.runInvalidationMatrix(cacheDir)
  doAssert not hasErrors(rep.issues), "Invalidation matrix failed: " & $rep.issues
  doAssert rep.value.rows.len == 5

  echo "[INVALIDATION MATRIX] 5 SPEC §11 scenarios (warm vs cold bitwise parity):"
  for row in rep.value.rows:
    let recompStr = row.recomputed.join(", ")
    let reuseStr = row.reused.join(", ")
    echo fmt"  - {row.changeName:<24} | recomputed=[{recompStr}] | reused=[{reuseStr}] | coldBitwise={row.bitwiseMatchesCold} | pass={row.passed}"
    doAssert row.passed, "Matrix row failed: " & row.changeName

  doAssert rep.value.corruptionDetected, "Matrix corruption test failed to detect corrupt entry"
  doAssert rep.value.corruptionRecoveredBitwise, "Matrix corruption test failed to recover cleanly"
  echo "[CORRUPTION RECOVERY] detected=true recoveredBitwise=true postRecoveryAllHit=true"

when isMainModule:
  testSha256()
  testNimVmBakeFixtureAndCaps()
  testNimVmBakeExperiment()
  testCacheKeyCanonicalization()
  testAtomicDiskCache()
  testInvalidationMatrix()
  echo "PASS: cache suite (SHA-256, NimVM bake 64-fixture + 1..512 KiB sweep, canonical keys, atomic disk cache + corruption recovery, 5-row SPEC §11 matrix)"
