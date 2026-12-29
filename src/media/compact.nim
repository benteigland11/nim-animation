## Compact Lossless Sidecars: RLE Label Plane (.ids.rle) and Zlib Depth Plane (.depth.z).
##
## Guarantees:
## - Bitwise-identical round-trip to raw uint32 `.ids` and IEEE-754 float32 `.depth`.
## - Self-describing versioned headers + IEEE CRC-32 integrity trailers.
## - Atomic sibling-temp writes via `src/output/api.nim`.
## - Pure Nim stdlib, zero external dependencies, zero mutable globals.

import std/[math, os]
import ../../contracts/v1
import ../output/api as outputApi
import ./zlib as zlibMod

const
  IdsRleMagic*: array[4, byte] = [byte('A'), byte('I'), byte('D'), byte('R')]
  DepthZlibMagic*: array[4, byte] = [byte('A'), byte('D'), byte('P'), byte('Z')]
  CompactSidecarVersion* = 1'u32
  DepthFlagByteShuffleDelta* = 1'u32

type
  IdsPlane* = object
    width*, height*: int32
    labels*: seq[uint32]

  DepthPlane* = object
    width*, height*: int32
    depthM*: seq[float32]

func makeCompactIssue(code, subject, message, hint: string): Issue {.inline.} =
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: "export",
    severity: Severity.error,
    subject: Id(subject),
    source: Span(path: "", line: 0'i32, column: 0'i32),
    tick: Tick(-1'i64),
  )

func isFiniteF32(v: float32): bool {.inline.} =
  classify(v) notin {fcNan, fcInf, fcNegInf}

proc putLe32(dst: var seq[byte], v: uint32) {.inline.} =
  dst.add(byte(v and 0xFF'u32))
  dst.add(byte((v shr 8) and 0xFF'u32))
  dst.add(byte((v shr 16) and 0xFF'u32))
  dst.add(byte((v shr 24) and 0xFF'u32))

func getLe32(src: openArray[byte], pos: int): uint32 {.inline.} =
  uint32(src[pos]) or
  (uint32(src[pos + 1]) shl 8) or
  (uint32(src[pos + 2]) shl 16) or
  (uint32(src[pos + 3]) shl 24)

proc putVarUint(dst: var seq[byte], val: uint32) {.inline.} =
  var v = val
  while v >= 0x80'u32:
    dst.add(byte((v and 0x7F'u32) or 0x80'u32))
    v = v shr 7
  dst.add(byte(v))

proc readVarUint(src: openArray[byte], pos: var int, limit: int, outVal: var uint32): bool {.inline.} =
  var res = 0'u32
  var shift = 0'u32
  while pos < limit and shift < 35'u32:
    let b = src[pos]
    inc pos
    res = res or (uint32(b and 0x7F'u8) shl shift)
    if (b and 0x80'u8) == 0'u8:
      outVal = res
      return true
    shift += 7'u32
  false

proc readFileBytes(path, kind: string): Report[seq[byte]] =
  if path.len == 0 or not fileExists(path):
    return Report[seq[byte]](issues: @[makeCompactIssue(
      "IO001", path,
      "Cannot read " & kind & " file '" & path & "': file does not exist.",
      "Provide an existing " & kind & " file path."
    )])
  try:
    let s = readFile(path)
    var buf = newSeq[byte](s.len)
    if s.len > 0:
      copyMem(addr buf[0], unsafeAddr s[0], s.len)
    Report[seq[byte]](value: buf, issues: @[])
  except IOError, OSError:
    Report[seq[byte]](issues: @[makeCompactIssue(
      "IO001", path,
      "Failed to read " & kind & " file '" & path & "': " & getCurrentExceptionMsg(),
      "Check file permissions and integrity."
    )])

proc validateDims(width, height: int32, subject: string): tuple[ok: bool, pixels: int64, issues: seq[Issue]] =
  if width <= 0'i32 or height <= 0'i32:
    return (false, 0'i64, @[makeCompactIssue(
      "IO001", subject,
      "Invalid plane dimensions " & $width & "x" & $height & ".",
      "Provide positive width and height."
    )])
  let w64 = int64(width)
  let h64 = int64(height)
  if h64 > outputApi.MaxImagePixels div w64:
    return (false, 0'i64, @[makeCompactIssue(
      "CAP001", subject,
      "Plane dimensions " & $width & "x" & $height & " exceed pixel limit " & $outputApi.MaxImagePixels & ".",
      "Reduce image dimensions."
    )])
  (true, w64 * h64, @[])

# ---------------------------------------------------------------------------
# Lossless RLE Label Plane (.ids.rle)
# ---------------------------------------------------------------------------

proc encodeIdsRle*(width, height: int32, labels: openArray[uint32]): Report[seq[byte]] =
  ## Encodes a row-major uint32 label plane into compact checksummed LEB128 RLE bytes.
  let dim = validateDims(width, height, "")
  if not dim.ok:
    return Report[seq[byte]](issues: dim.issues)
  if int64(labels.len) != dim.pixels:
    return Report[seq[byte]](issues: @[makeCompactIssue(
      "IO001", "",
      "Label buffer length " & $labels.len & " does not match width * height (" & $dim.pixels & ").",
      "Populate image.labels with width * height uint32 elements."
    )])

  var payload = newSeqOfCap[byte](max(64, labels.len div 16))
  var runCount = 0'u32
  var i = 0
  let n = labels.len
  while i < n:
    let val = labels[i]
    var runLen = 1'u32
    inc i
    while i < n and labels[i] == val and runLen < high(uint32):
      inc runLen
      inc i
    payload.putVarUint(runLen)
    payload.putVarUint(val)
    inc runCount

  var outBytes = newSeqOfCap[byte](20 + payload.len + 4)
  for b in IdsRleMagic: outBytes.add(b)
  outBytes.putLe32(CompactSidecarVersion)
  outBytes.putLe32(uint32(width))
  outBytes.putLe32(uint32(height))
  outBytes.putLe32(runCount)
  for b in payload: outBytes.add(b)
  let crc = zlibMod.crc32(outBytes)
  outBytes.putLe32(crc)

  Report[seq[byte]](value: outBytes, issues: @[])

proc decodeIdsRle*(data: openArray[byte], subject: string = ""): Report[IdsPlane] =
  ## Verifies header + CRC-32 and decodes `.ids.rle` bytes losslessly.
  if data.len < 24:
    return Report[IdsPlane](issues: @[makeCompactIssue(
      "IO001", subject, "RLE label stream too short (" & $data.len & " bytes).",
      "Provide a complete .ids.rle file."
    )])
  for i in 0 .. 3:
    if data[i] != IdsRleMagic[i]:
      return Report[IdsPlane](issues: @[makeCompactIssue(
        "IO001", subject, "Invalid .ids.rle magic header.",
        "Verify the file is a valid .ids.rle artifact."
      )])

  let crcOff = data.len - 4
  let expectedCrc = getLe32(data, crcOff)
  let actualCrc = zlibMod.crc32(data.toOpenArray(0, crcOff - 1))
  if actualCrc != expectedCrc:
    return Report[IdsPlane](issues: @[makeCompactIssue(
      "IO001", subject, "CRC-32 mismatch in .ids.rle payload.",
      "Verify the .ids.rle file was not corrupted."
    )])

  let version = getLe32(data, 4)
  if version != CompactSidecarVersion:
    return Report[IdsPlane](issues: @[makeCompactIssue(
      "CAP001", subject, "Unsupported .ids.rle version " & $version & ".",
      "Only version " & $CompactSidecarVersion & " is supported."
    )])

  let wU = getLe32(data, 8)
  let hU = getLe32(data, 12)
  let runCount = getLe32(data, 16)
  if wU == 0'u32 or hU == 0'u32 or wU > uint32(high(int32)) or hU > uint32(high(int32)):
    return Report[IdsPlane](issues: @[makeCompactIssue(
      "IO001", subject, "Invalid dimensions in .ids.rle header.",
      "Verify header integrity."
    )])
  let dim = validateDims(int32(wU), int32(hU), subject)
  if not dim.ok:
    return Report[IdsPlane](issues: dim.issues)

  let totalPixels = int(dim.pixels)
  var labels = newSeq[uint32](totalPixels)
  var pos = 20
  var outIdx = 0
  for r in 0'u32 ..< runCount:
    var runLen, labelVal: uint32
    if not readVarUint(data, pos, crcOff, runLen) or not readVarUint(data, pos, crcOff, labelVal):
      return Report[IdsPlane](issues: @[makeCompactIssue(
        "IO001", subject, "Truncated RLE run at index " & $r & ".",
        "Verify .ids.rle integrity."
      )])
    if runLen == 0'u32 or int64(outIdx) + int64(runLen) > dim.pixels:
      return Report[IdsPlane](issues: @[makeCompactIssue(
        "IO001", subject, "RLE run length overflows target pixel count.",
        "Verify .ids.rle integrity."
      )])
    for _ in 0'u32 ..< runLen:
      labels[outIdx] = labelVal
      inc outIdx

  if outIdx != totalPixels or pos != crcOff:
    return Report[IdsPlane](issues: @[makeCompactIssue(
      "IO001", subject,
      "Decoded .ids.rle pixel count (" & $outIdx & ") or stream offset mismatch.",
      "Verify .ids.rle integrity."
    )])

  Report[IdsPlane](
    value: IdsPlane(width: int32(wU), height: int32(hU), labels: labels),
    issues: @[]
  )

proc saveIdsRle*(image: Image, path: string): seq[Issue] =
  ## Atomically saves `image.labels` as a lossless `.ids.rle` sidecar.
  let enc = encodeIdsRle(image.width, image.height, image.labels)
  if enc.issues.len > 0:
    return enc.issues
  outputApi.writeBytesFileAtomic(path, enc.value, "IDS-RLE")

proc loadIdsRle*(path: string): Report[IdsPlane] =
  ## Reads and losslessly decodes an `.ids.rle` sidecar from disk.
  let rawRep = readFileBytes(path, "IDS-RLE")
  if rawRep.issues.len > 0:
    return Report[IdsPlane](issues: rawRep.issues)
  decodeIdsRle(rawRep.value, path)

# ---------------------------------------------------------------------------
# Lossless Byte-Shuffled Zlib Depth Plane (.depth.z)
# ---------------------------------------------------------------------------

proc encodeDepthZlib*(width, height: int32, depthM: openArray[float32]): Report[seq[byte]] =
  ## Encodes a row-major IEEE-754 float32 depth plane losslessly via 4-plane
  ## byte-shuffling + byte-delta + RFC 1950 zlib compression + CRC-32 trailer.
  let dim = validateDims(width, height, "")
  if not dim.ok:
    return Report[seq[byte]](issues: dim.issues)
  if int64(depthM.len) != dim.pixels:
    return Report[seq[byte]](issues: @[makeCompactIssue(
      "IO001", "",
      "Depth buffer length " & $depthM.len & " does not match width * height (" & $dim.pixels & ").",
      "Populate image.depthM with width * height float32 elements."
    )])

  let n = depthM.len
  for i in 0 ..< n:
    if not isFiniteF32(depthM[i]) or depthM[i] < 0.0'f32:
      return Report[seq[byte]](issues: @[makeCompactIssue(
        "NUM001", "",
        "Invalid depth value " & $depthM[i] & " at pixel index " & $i & " (expected finite >= 0).",
        "Ensure all depth samples are finite and nonnegative."
      )])

  # Byte-plane shuffle (b0 plane, b1 plane, b2 plane, b3 plane) + per-plane byte delta
  var shuffled = newSeq[byte](n * 4)
  var prev: array[4, byte]
  for i in 0 ..< n:
    let bits = cast[uint32](depthM[i])
    let b0 = byte(bits and 0xFF'u32)
    let b1 = byte((bits shr 8) and 0xFF'u32)
    let b2 = byte((bits shr 16) and 0xFF'u32)
    let b3 = byte((bits shr 24) and 0xFF'u32)
    shuffled[i]         = byte((int(b0) - int(prev[0])) and 0xFF)
    shuffled[n + i]     = byte((int(b1) - int(prev[1])) and 0xFF)
    shuffled[2 * n + i] = byte((int(b2) - int(prev[2])) and 0xFF)
    shuffled[3 * n + i] = byte((int(b3) - int(prev[3])) and 0xFF)
    prev = [b0, b1, b2, b3]

  let zData = zlibMod.zlibCompress(shuffled)

  var outBytes = newSeqOfCap[byte](20 + zData.len + 4)
  for b in DepthZlibMagic: outBytes.add(b)
  outBytes.putLe32(CompactSidecarVersion)
  outBytes.putLe32(uint32(width))
  outBytes.putLe32(uint32(height))
  outBytes.putLe32(DepthFlagByteShuffleDelta)
  for b in zData: outBytes.add(b)
  let crc = zlibMod.crc32(outBytes)
  outBytes.putLe32(crc)

  Report[seq[byte]](value: outBytes, issues: @[])

proc decodeDepthZlib*(data: openArray[byte], subject: string = ""): Report[DepthPlane] =
  ## Verifies header + CRC-32 + zlib Adler-32 and decodes `.depth.z` bitwise-identically.
  if data.len < 24:
    return Report[DepthPlane](issues: @[makeCompactIssue(
      "IO001", subject, "Compressed depth stream too short (" & $data.len & " bytes).",
      "Provide a complete .depth.z file."
    )])
  for i in 0 .. 3:
    if data[i] != DepthZlibMagic[i]:
      return Report[DepthPlane](issues: @[makeCompactIssue(
        "IO001", subject, "Invalid .depth.z magic header.",
        "Verify the file is a valid .depth.z artifact."
      )])

  let crcOff = data.len - 4
  let expectedCrc = getLe32(data, crcOff)
  let actualCrc = zlibMod.crc32(data.toOpenArray(0, crcOff - 1))
  if actualCrc != expectedCrc:
    return Report[DepthPlane](issues: @[makeCompactIssue(
      "IO001", subject, "CRC-32 mismatch in .depth.z payload.",
      "Verify the .depth.z file was not corrupted."
    )])

  let version = getLe32(data, 4)
  if version != CompactSidecarVersion:
    return Report[DepthPlane](issues: @[makeCompactIssue(
      "CAP001", subject, "Unsupported .depth.z version " & $version & ".",
      "Only version " & $CompactSidecarVersion & " is supported."
    )])

  let wU = getLe32(data, 8)
  let hU = getLe32(data, 12)
  let flags = getLe32(data, 16)
  if wU == 0'u32 or hU == 0'u32 or wU > uint32(high(int32)) or hU > uint32(high(int32)):
    return Report[DepthPlane](issues: @[makeCompactIssue(
      "IO001", subject, "Invalid dimensions in .depth.z header.",
      "Verify header integrity."
    )])
  if flags != DepthFlagByteShuffleDelta:
    return Report[DepthPlane](issues: @[makeCompactIssue(
      "CAP001", subject, "Unsupported .depth.z encoding flags " & $flags & ".",
      "Only byte-shuffled delta zlib (flags=1) is supported."
    )])

  let dim = validateDims(int32(wU), int32(hU), subject)
  if not dim.ok:
    return Report[DepthPlane](issues: dim.issues)

  let n = int(dim.pixels)
  let expectedBytes = n * 4
  let zRep = zlibMod.zlibDecompress(data.toOpenArray(20, crcOff - 1), maxOutputBytes = expectedBytes + 64)
  if zRep.issues.len > 0:
    return Report[DepthPlane](issues: zRep.issues)
  if zRep.value.len != expectedBytes:
    return Report[DepthPlane](issues: @[makeCompactIssue(
      "IO001", subject,
      "Decompressed .depth.z byte count " & $zRep.value.len & " != expected " & $expectedBytes & ".",
      "Verify .depth.z integrity."
    )])

  let shuffled = zRep.value
  var depthM = newSeq[float32](n)
  var acc: array[4, byte]
  for i in 0 ..< n:
    acc[0] = byte((int(acc[0]) + int(shuffled[i])) and 0xFF)
    acc[1] = byte((int(acc[1]) + int(shuffled[n + i])) and 0xFF)
    acc[2] = byte((int(acc[2]) + int(shuffled[2 * n + i])) and 0xFF)
    acc[3] = byte((int(acc[3]) + int(shuffled[3 * n + i])) and 0xFF)
    let bits =
      uint32(acc[0]) or
      (uint32(acc[1]) shl 8) or
      (uint32(acc[2]) shl 16) or
      (uint32(acc[3]) shl 24)
    depthM[i] = cast[float32](bits)

  Report[DepthPlane](
    value: DepthPlane(width: int32(wU), height: int32(hU), depthM: depthM),
    issues: @[]
  )

proc saveDepthZlib*(image: Image, path: string): seq[Issue] =
  ## Atomically saves `image.depthM` as a lossless `.depth.z` sidecar.
  let enc = encodeDepthZlib(image.width, image.height, image.depthM)
  if enc.issues.len > 0:
    return enc.issues
  outputApi.writeBytesFileAtomic(path, enc.value, "DEPTH-ZLIB")

proc loadDepthZlib*(path: string): Report[DepthPlane] =
  ## Reads and losslessly decodes a `.depth.z` sidecar from disk.
  let rawRep = readFileBytes(path, "DEPTH-ZLIB")
  if rawRep.issues.len > 0:
    return Report[DepthPlane](issues: rawRep.issues)
  decodeDepthZlib(rawRep.value, path)
