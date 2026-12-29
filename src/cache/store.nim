## Content-addressed atomic disk cache with integrity verification (SPEC §11).
## Pure Nim stdlib, zero GL deps, zero mutable globals.
import std/[algorithm, math, monotimes, os, strutils]
import ../../contracts/v1
import ../clock/api as clockApi
import ./sha256

const
  CacheEntryMagic* = "CGBK0001"
  CacheHeaderSize* = 8 + 64 + 8 + 64  ## 144 bytes

type
  CacheInputValueKind* = enum
    cvInt,
    cvFloat64,
    cvString,
    cvRate,
    cvBytesHex

  CacheInputParam* = object
    name*: string
    kind*: CacheInputValueKind
    intVal*: int64
    floatVal*: float64
    strVal*: string
    rateVal*: Rate

  SourceAssetDigest* = object
    logicalName*: string
    sha256*: string

  CacheKeyInput* = object
    schemaVersion*: int32
    generatorDigest*: string
    dependencyDigests*: seq[string]
    canonicalInputs*: seq[CacheInputParam]
    seed*: uint64
    compilerVersion*: string
    numericProfile*: string
    targetFeatures*: seq[string]
    sourceAssetDigests*: seq[SourceAssetDigest]

  CacheLookupKind* = enum
    ckHit,
    ckMiss,
    ckCorrupt

  CacheLookup* = object
    kind*: CacheLookupKind
    payload*: seq[byte]
    byteCount*: int64
    payloadSha256*: string
    issues*: seq[Issue]

  CacheStore* = object
    rootDir*: string
    enabled*: bool

proc paramInt*(name: string, v: int64): CacheInputParam =
  CacheInputParam(name: name, kind: cvInt, intVal: v)

proc paramFloat*(name: string, v: float64): CacheInputParam =
  CacheInputParam(name: name, kind: cvFloat64, floatVal: v)

proc paramString*(name: string, v: string): CacheInputParam =
  CacheInputParam(name: name, kind: cvString, strVal: v)

proc paramRate*(name: string, r: Rate): CacheInputParam =
  CacheInputParam(name: name, kind: cvRate, rateVal: r)

proc paramBytesHex*(name: string, hex: string): CacheInputParam =
  CacheInputParam(name: name, kind: cvBytesHex, strVal: hex.toLowerAscii())

proc initCacheStore*(rootDir: string, enabled: bool = true): CacheStore =
  CacheStore(rootDir: rootDir, enabled: enabled)

proc makeStoreIssue(
    code, message, hint: string,
    severity: Severity = Severity.error,
    subject: Id = Id(""),
): Issue =
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: "bake",
    severity: severity,
    subject: subject,
    source: Span(path: "", line: 0'i32, column: 0'i32),
    tick: Tick(-1'i64),
  )

proc asciiCmp(a, b: string): int =
  let n = min(a.len, b.len)
  for i in 0 ..< n:
    let ca = ord(a[i])
    let cb = ord(b[i])
    if ca != cb:
      return if ca < cb: -1 else: 1
  if a.len < b.len: -1
  elif a.len > b.len: 1
  else: 0

proc isValidSha256Hex*(s: string): bool =
  if s.len != 64:
    return false
  for ch in s:
    if ch notin {'0'..'9', 'a'..'f'}:
      return false
  true

proc float64ToLeHex(x: float64): string =
  var v = if x == 0.0'f64: 0.0'f64 else: x # Canonicalize -0.0 -> +0.0
  var bits = cast[uint64](v)
  const digits = "0123456789abcdef"
  result = newString(16)
  for i in 0 ..< 8:
    let b = byte((bits shr uint64(i * 8)) and 0xFF'u64)
    result[i * 2] = digits[int(b shr 4)]
    result[i * 2 + 1] = digits[int(b and 0x0F'u8)]

proc writeU64LE(buf: var seq[byte], offset: int, val: uint64) =
  for i in 0 ..< 8:
    buf[offset + i] = byte((val shr uint64(i * 8)) and 0xFF'u64)

proc readU64LE(buf: openArray[byte], offset: int): uint64 =
  result = 0'u64
  for i in 0 ..< 8:
    result = result or (uint64(buf[offset + i]) shl uint64(i * 8))

proc appendTagged(dst: var string, tag, val: string) =
  dst.add(tag)
  dst.add(':')
  dst.add($val.len)
  dst.add(':')
  dst.add(val)
  dst.add('\n')

proc canonicalizeKeyInput*(inp: CacheKeyInput): Report[string] =
  ## Canonicalizes CacheKeyInput into a deterministic, unambiguous byte string:
  ## - Sorted keys, dependency digests, target features, and source assets
  ## - Reduced rational rates (via clockApi.reduceRate)
  ## - Finite IEEE-754 little-endian floats (-0.0 -> +0.0)
  ## - Excludes wall timestamps, machine paths, and log text.
  if inp.schemaVersion <= 0'i32:
    result.issues.add(
      makeStoreIssue(
        code = "IO001",
        message = "Invalid cache key schemaVersion " & $inp.schemaVersion & "; expected positive integer.",
        hint = "Set schemaVersion >= 1.",
      )
    )
    return

  if inp.generatorDigest.len == 0:
    result.issues.add(
      makeStoreIssue(
        code = "IO001",
        message = "Cache key generatorDigest is empty.",
        hint = "Supply a deterministic generator content digest.",
      )
    )
    return

  var s = newStringOfCap(512)
  appendTagged(s, "schema", $inp.schemaVersion)
  appendTagged(s, "gen", inp.generatorDigest.toLowerAscii())

  var deps = inp.dependencyDigests
  for i in 0 ..< deps.len:
    deps[i] = deps[i].toLowerAscii()
  deps.sort(asciiCmp)
  appendTagged(s, "deps.len", $deps.len)
  for d in deps:
    appendTagged(s, "dep", d)

  var params = inp.canonicalInputs
  params.sort(proc(a, b: CacheInputParam): int =
    result = asciiCmp(a.name, b.name)
    if result != 0: return
    result = cmp(ord(a.kind), ord(b.kind))
  )
  appendTagged(s, "inputs.len", $params.len)
  for i, p in params:
    if i > 0 and params[i - 1].name == p.name:
      result.issues.add(
        makeStoreIssue(
          code = "IO001",
          message = "Duplicate canonical input parameter name '" & p.name & "' in cache key.",
          hint = "Provide unique names in CacheKeyInput.canonicalInputs.",
        )
      )
      return
    appendTagged(s, "in.name", p.name)
    case p.kind
    of cvInt:
      appendTagged(s, "in.i64", $p.intVal)
    of cvFloat64:
      if classify(p.floatVal) in {fcNan, fcInf, fcNegInf}:
        result.issues.add(
          makeStoreIssue(
            code = "NUM001",
            message = "Nonfinite float64 value for cache key input '" & p.name & "'.",
            hint = "Reject NaN/Inf before computing cache keys.",
          )
        )
        return
      appendTagged(s, "in.f64le", float64ToLeHex(p.floatVal))
    of cvString:
      appendTagged(s, "in.str", p.strVal)
    of cvRate:
      let rr = clockApi.reduceRate(p.rateVal)
      var hasErr = false
      for iss in rr.issues:
        if iss.severity == Severity.error:
          hasErr = true
      if hasErr:
        result.issues = rr.issues
        return
      appendTagged(s, "in.rate", $rr.value.num & "/" & $rr.value.den)
    of cvBytesHex:
      appendTagged(s, "in.hex", p.strVal.toLowerAscii())

  appendTagged(s, "seed", $inp.seed)
  appendTagged(s, "compiler", inp.compilerVersion)
  appendTagged(s, "profile", inp.numericProfile)

  var feats = inp.targetFeatures
  feats.sort(asciiCmp)
  appendTagged(s, "features.len", $feats.len)
  for f in feats:
    appendTagged(s, "feat", f)

  var assets = inp.sourceAssetDigests
  assets.sort(proc(a, b: SourceAssetDigest): int =
    result = asciiCmp(a.logicalName, b.logicalName)
    if result != 0: return
    result = asciiCmp(a.sha256.toLowerAscii(), b.sha256.toLowerAscii())
  )
  appendTagged(s, "assets.len", $assets.len)
  for a in assets:
    appendTagged(s, "asset.name", a.logicalName)
    appendTagged(s, "asset.sha", a.sha256.toLowerAscii())

  result.value = s

proc computeCacheKey*(inp: CacheKeyInput): Report[string] =
  ## Computes the deterministic 64-char lowercase SHA-256 cache key for `inp`.
  let canon = canonicalizeKeyInput(inp)
  for iss in canon.issues:
    if iss.severity == Severity.error:
      result.issues = canon.issues
      return
  result.value = sha256Hex(canon.value)

proc entryPath*(store: CacheStore, key: string): string =
  ## Returns the sharded path `<rootDir>/<key[0..1]>/<key>.cgbake`.
  if key.len < 2:
    return joinPath(store.rootDir, key & ".cgbake")
  joinPath(store.rootDir, key[0 .. 1], key & ".cgbake")

proc writeAllBytes(path: string, data: openArray[byte]) =
  var f = open(path, fmWrite)
  defer: f.close()
  if data.len > 0:
    let written = f.writeBuffer(unsafeAddr data[0], data.len)
    if written != data.len:
      raise newException(IOError, "Short write to '" & path & "' (" & $written & " of " & $data.len & " bytes)")
  f.flushFile()

proc readAllBytes(path: string): seq[byte] =
  var f = open(path, fmRead)
  defer: f.close()
  let sz = getFileSize(f)
  if sz < 0:
    raise newException(IOError, "Negative file size for '" & path & "'")
  result = newSeq[byte](int(sz))
  if sz > 0:
    let got = f.readBuffer(addr result[0], int(sz))
    if got != int(sz):
      raise newException(IOError, "Short read from '" & path & "' (" & $got & " of " & $sz & " bytes)")

proc parseAndVerifyEntry(
    raw: openArray[byte],
    expectedKey: string,
): tuple[ok: bool, payload: seq[byte], byteCount: int64, payloadSha: string, reason: string] =
  if raw.len < CacheHeaderSize:
    return (false, @[], 0'i64, "", "truncated entry (" & $raw.len & " bytes < " & $CacheHeaderSize & "-byte header)")

  for i in 0 ..< 8:
    if char(raw[i]) != CacheEntryMagic[i]:
      return (false, @[], 0'i64, "", "invalid cache entry magic header")

  var embeddedKey = newString(64)
  for i in 0 ..< 64:
    embeddedKey[i] = char(raw[8 + i])
  if embeddedKey != expectedKey:
    return (false, @[], 0'i64, "", "embedded key mismatch (" & embeddedKey & " != " & expectedKey & ")")

  let byteCountU = readU64LE(raw, 72)
  if byteCountU > uint64(high(int)) or int(byteCountU) != raw.len - CacheHeaderSize:
    return (false, @[], 0'i64, "", "byteCount mismatch (header=" & $byteCountU & ", actual=" & $(raw.len - CacheHeaderSize) & ")")

  var headerSha = newString(64)
  for i in 0 ..< 64:
    headerSha[i] = char(raw[80 + i])
  if not isValidSha256Hex(headerSha):
    return (false, @[], 0'i64, "", "invalid payload SHA-256 hex in header")

  let payloadLen = int(byteCountU)
  var payload = newSeq[byte](payloadLen)
  if payloadLen > 0:
    for i in 0 ..< payloadLen:
      payload[i] = raw[CacheHeaderSize + i]

  let actualSha = sha256Hex(payload)
  if actualSha != headerSha:
    return (false, @[], 0'i64, "", "payload SHA-256 mismatch (header=" & headerSha & ", actual=" & actualSha & ")")

  (true, payload, int64(payloadLen), headerSha, "")

proc put*(store: CacheStore, key: string, payload: openArray[byte]): seq[Issue] =
  ## Stages a cache entry into a unique temporary sibling file, verifies its
  ## size and SHA-256 digest on disk, and atomically publishes it via rename.
  if not store.enabled:
    return @[]

  if not isValidSha256Hex(key):
    return @[
      makeStoreIssue(
        code = "IO001",
        message = "Refused cache put for invalid SHA-256 key '" & key & "'.",
        hint = "Use computeCacheKey() to generate a 64-character lowercase hex key.",
        subject = Id(key),
      )
    ]

  let finalPath = entryPath(store, key)
  let shardDir = parentDir(finalPath)
  let stamp = getMonoTime().ticks
  let pid = getCurrentProcessId()
  var tmpPath = finalPath & ".tmp." & $pid & "." & $stamp
  var nonce = 0
  while fileExists(tmpPath):
    inc nonce
    tmpPath = finalPath & ".tmp." & $pid & "." & $stamp & "." & $nonce

  let payloadSha = sha256Hex(payload)
  var buf = newSeq[byte](CacheHeaderSize + payload.len)
  for i in 0 ..< 8:
    buf[i] = byte(CacheEntryMagic[i])
  for i in 0 ..< 64:
    buf[8 + i] = byte(key[i])
  writeU64LE(buf, 72, uint64(payload.len))
  for i in 0 ..< 64:
    buf[80 + i] = byte(payloadSha[i])
  for i in 0 ..< payload.len:
    buf[CacheHeaderSize + i] = payload[i]

  try:
    createDir(shardDir)
    writeAllBytes(tmpPath, buf)

    # Verify staged temp sibling before atomic publish (SPEC §11)
    let stagedBytes = readAllBytes(tmpPath)
    let check = parseAndVerifyEntry(stagedBytes, key)
    if not check.ok:
      if fileExists(tmpPath):
        removeFile(tmpPath)
      return @[
        makeStoreIssue(
          code = "IO001",
          message = "Staged cache entry verification failed for key " & key & ": " & check.reason & ".",
          hint = "Check disk space and filesystem integrity in cache directory.",
          subject = Id(key),
        )
      ]

    moveFile(tmpPath, finalPath)
  except CatchableError as e:
    try:
      if fileExists(tmpPath):
        removeFile(tmpPath)
    except CatchableError:
      discard
    return @[
      makeStoreIssue(
        code = "IO001",
        message = "Failed to atomically publish cache entry '" & key & "' at '" & finalPath & "': " & e.msg,
        hint = "Verify cache root directory is writable and on a single filesystem.",
        subject = Id(key),
      )
    ]
  @[]

proc get*(store: CacheStore, key: string): CacheLookup =
  ## Looks up `key` in the cache store, verifying byte count and payload SHA-256.
  ## Ignores temporary `.tmp.*` sibling files. On corruption, safely quarantines
  ## the corrupt entry and reports `ckCorrupt` with a warning issue so callers
  ## cleanly recompute and recover.
  if not store.enabled:
    return CacheLookup(kind: ckMiss)

  if not isValidSha256Hex(key):
    return CacheLookup(
      kind: ckMiss,
      issues: @[
        makeStoreIssue(
          code = "IO001",
          message = "Invalid SHA-256 cache key '" & key & "' passed to cache get.",
          hint = "Use computeCacheKey() to produce a valid 64-character hex key.",
          subject = Id(key),
        )
      ],
    )

  let finalPath = entryPath(store, key)
  if not fileExists(finalPath):
    return CacheLookup(kind: ckMiss)

  var raw: seq[byte]
  try:
    raw = readAllBytes(finalPath)
  except CatchableError as e:
    return CacheLookup(
      kind: ckCorrupt,
      issues: @[
        makeStoreIssue(
          code = "IO001",
          message = "Cache read failure for key '" & key & "': " & e.msg,
          hint = "Evict the unreadable cache entry and recompute.",
          severity = Severity.warning,
          subject = Id(key),
        )
      ],
    )

  let check = parseAndVerifyEntry(raw, key)
  if not check.ok:
    # Quarantine / evict corrupt entry cleanly so recovery publish succeeds
    let quarantinePath = finalPath & ".corrupt." & $getMonoTime().ticks
    try:
      moveFile(finalPath, quarantinePath)
    except CatchableError:
      try:
        removeFile(finalPath)
      except CatchableError:
        discard
    return CacheLookup(
      kind: ckCorrupt,
      issues: @[
        makeStoreIssue(
          code = "IO001",
          message = "Corrupt cache entry detected for key '" & key & "': " & check.reason & "; quarantined for clean recomputation.",
          hint = "Recompute the artifact and overwrite the cache entry.",
          severity = Severity.warning,
          subject = Id(key),
        )
      ],
    )

  CacheLookup(
    kind: ckHit,
    payload: check.payload,
    byteCount: check.byteCount,
    payloadSha256: check.payloadSha,
  )
