## Ticket O: Output and Repair Evidence.
## Implements binary P6 PPM writing with sRGB transfer, strict JSONL Issue
## serialization, little-endian uint32/float32 debug planes, frame sidecar JSON,
## and measurements JSON with atomic file publishing.

import std/[endians, math, monotimes, os, strutils, algorithm]
import ../../contracts/v1
import ../media/zlib as zlibMod

const
  MaxImagePixels* = 16_777_216'i64
  DiagnosticVersion* = 1'i32
  SidecarVersion* = 1'i32
  MeasurementsVersion* = 1'i32

type
  StageTiming* = object
    stage*: string
    elapsedMs*: float64

  SubjectBounds* = object
    id*: Id
    pixelCount*: int64
    coverage*: float64
    minX*, maxX*, minY*, maxY*: int32
    minDepthM*, maxDepthM*: float32

  FailureInterval* = object
    code*: string
    subject*: Id
    firstTick*, lastTick*: Tick
    count*: int64
    worstTick*: Tick
    worstValue*: float64

  ToleranceEntry* = object
    name*: string
    absTol*, relTol*: float64

  MeasurementCount* = object
    name*: string
    value*: int64

  Measurements* = object
    timings*: seq[StageTiming]
    bounds*: seq[SubjectBounds]
    counts*: seq[MeasurementCount]
    tolerances*: seq[ToleranceEntry]
    failureIntervals*: seq[FailureInterval]

  PpmImage* = object
    width*, height*: int32
    rgb*: seq[uint8]

proc makeExportIssue(code, subject, message, hint: string, tick: Tick = Tick(-1)): Issue =
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: "export",
    severity: Severity.error,
    subject: Id(subject),
    source: Span(path: "", line: 0, column: 0),
    tick: tick
  )

proc isFiniteFloat32(v: float32): bool {.inline.} =
  classify(v) notin {fcNan, fcInf, fcNegInf}

proc isFiniteFloat64(v: float64): bool {.inline.} =
  classify(v) notin {fcNan, fcInf, fcNegInf}

proc normalizeZero(v: float64): float64 {.inline.} =
  if v == 0.0: 0.0 else: v

proc formatJsonFloat(v: float64): string =
  let n = normalizeZero(v)
  $n

proc formatJsonFloat32(v: float32): string =
  let n = if v == 0.0'f32: 0.0'f32 else: v
  $n

proc hexNibbleLower(v: uint8): char {.inline.} =
  const digits = "0123456789abcdef"
  digits[int(v and 0x0F'u8)]

proc escapeJsonString*(s: string): string =
  ## RFC 8259 strict UTF-8 JSON string quoting and escaping.
  ## Escapes '"', '\\', and all U+0000..U+001F control characters.
  ## Preserves valid multibyte UTF-8 sequences verbatim and replaces malformed
  ## byte sequences with \ufffd so emitted JSON is always valid UTF-8.
  result = newStringOfCap(s.len + 8)
  result.add('"')
  var i = 0
  let n = s.len
  while i < n:
    let b0 = uint8(s[i])
    if b0 < 0x80'u8:
      case char(b0)
      of '"': result.add("\\\"")
      of '\\': result.add("\\\\")
      of '\b': result.add("\\b")
      of '\f': result.add("\\f")
      of '\n': result.add("\\n")
      of '\r': result.add("\\r")
      of '\t': result.add("\\t")
      else:
        if b0 < 0x20'u8:
          result.add("\\u00")
          result.add(hexNibbleLower(b0 shr 4))
          result.add(hexNibbleLower(b0))
        else:
          result.add(char(b0))
      inc i
    elif b0 >= 0xC2'u8 and b0 <= 0xDF'u8:
      if i + 1 < n and (uint8(s[i + 1]) and 0xC0'u8) == 0x80'u8:
        result.add(s[i])
        result.add(s[i + 1])
        i += 2
      else:
        result.add("\\ufffd")
        inc i
    elif b0 >= 0xE0'u8 and b0 <= 0xEF'u8:
      if i + 2 < n:
        let b1 = uint8(s[i + 1])
        let b2 = uint8(s[i + 2])
        let validB1 =
          if b0 == 0xE0'u8: (b1 >= 0xA0'u8 and b1 <= 0xBF'u8)
          elif b0 == 0xED'u8: (b1 >= 0x80'u8 and b1 <= 0x9F'u8)
          else: (b1 >= 0x80'u8 and b1 <= 0xBF'u8)
        if validB1 and (b2 and 0xC0'u8) == 0x80'u8:
          result.add(s[i])
          result.add(s[i + 1])
          result.add(s[i + 2])
          i += 3
        else:
          result.add("\\ufffd")
          inc i
      else:
        result.add("\\ufffd")
        inc i
    elif b0 >= 0xF0'u8 and b0 <= 0xF4'u8:
      if i + 3 < n:
        let b1 = uint8(s[i + 1])
        let b2 = uint8(s[i + 2])
        let b3 = uint8(s[i + 3])
        let validB1 =
          if b0 == 0xF0'u8: (b1 >= 0x90'u8 and b1 <= 0xBF'u8)
          elif b0 == 0xF4'u8: (b1 >= 0x80'u8 and b1 <= 0x8F'u8)
          else: (b1 >= 0x80'u8 and b1 <= 0xBF'u8)
        if validB1 and (b2 and 0xC0'u8) == 0x80'u8 and (b3 and 0xC0'u8) == 0x80'u8:
          result.add(s[i])
          result.add(s[i + 1])
          result.add(s[i + 2])
          result.add(s[i + 3])
          i += 4
        else:
          result.add("\\ufffd")
          inc i
      else:
        result.add("\\ufffd")
        inc i
    else:
      result.add("\\ufffd")
      inc i
  result.add('"')

proc severityToString*(s: Severity): string =
  case s
  of Severity.info: "info"
  of Severity.warning: "warning"
  of Severity.error: "error"

proc stageOrder(stage: string): int =
  case stage
  of "read": 0
  of "plan": 1
  of "sample": 2
  of "kernel": 3
  of "layout": 4
  of "render": 5
  of "inspect": 6
  of "export": 7
  of "bake": 8
  else: 9

proc cmpIssue(a, b: Issue): int =
  result = cmp(stageOrder(a.stage), stageOrder(b.stage))
  if result != 0: return
  result = cmp(a.stage, b.stage)
  if result != 0: return
  result = cmp(int64(a.tick), int64(b.tick))
  if result != 0: return
  result = cmp(string(a.subject), string(b.subject))
  if result != 0: return
  result = cmp(a.code, b.code)
  if result != 0: return
  result = cmp(a.source.path, b.source.path)
  if result != 0: return
  result = cmp(a.source.line, b.source.line)
  if result != 0: return
  result = cmp(a.source.column, b.source.column)

proc sortIssues*(issues: openArray[Issue]): seq[Issue] =
  ## Returns a deterministically sorted copy of issues per SPEC §12:
  ## stage order, tick, subject, code, and source span.
  result = @issues
  result.sort(cmpIssue)

proc encode*(issue: Issue): string =
  ## Matches contracts/ports.Encode.
  ## Emits one strict JSON object conforming to contracts/diagnostic.schema.json
  ## with NO trailing newline (the caller adds LF).
  result = newStringOfCap(256)
  result.add("{\"version\":")
  result.add($DiagnosticVersion)
  result.add(",\"severity\":")
  result.add(escapeJsonString(severityToString(issue.severity)))
  result.add(",\"stage\":")
  result.add(escapeJsonString(issue.stage))
  result.add(",\"code\":")
  result.add(escapeJsonString(issue.code))
  result.add(",\"subject\":")
  result.add(escapeJsonString(string(issue.subject)))
  result.add(",\"tick\":")
  result.add($int64(issue.tick))
  result.add(",\"source\":{\"path\":")
  result.add(escapeJsonString(issue.source.path))
  result.add(",\"line\":")
  result.add($issue.source.line)
  result.add(",\"column\":")
  result.add($issue.source.column)
  result.add("},\"message\":")
  result.add(escapeJsonString(issue.message))
  result.add(",\"hint\":")
  result.add(escapeJsonString(issue.hint))
  result.add("}")

proc encodeIssuesJsonl*(issues: openArray[Issue]): string =
  ## Serializes issues as UTF-8 JSONL with LF line endings.
  ## Empty input yields an empty string (0-byte file).
  if issues.len == 0:
    return ""
  result = newStringOfCap(issues.len * 256)
  for issue in issues:
    result.add(encode(issue))
    result.add('\n')

proc linearToSrgbFloat*(c: float64): float64 =
  ## Exact IEC 61966-2-1 sRGB transfer after clamping linear input to [0, 1].
  if classify(c) in {fcNan, fcNegInf}:
    return 0.0
  if classify(c) == fcInf:
    return 1.0
  let clamped =
    if c <= 0.0: 0.0
    elif c >= 1.0: 1.0
    else: c
  if clamped <= 0.0031308:
    12.92 * clamped
  else:
    1.055 * pow(clamped, 1.0 / 2.4) - 0.055

proc linearToSrgbByte*(c: float32): uint8 =
  ## Applies exact sRGB transfer to a linear component clamped to [0, 1]
  ## and quantizes via floor(255.0 * encoded + 0.5) clamped to 0..255.
  let encoded = linearToSrgbFloat(float64(c))
  let q = int(floor(255.0 * encoded + 0.5))
  if q <= 0: 0'u8
  elif q >= 255: 255'u8
  else: uint8(q)

const srgbByteStarts* = block:
  ## First positive float32 bit pattern mapping to each nonzero sRGB byte.
  ## Generate from the scalar writer to avoid device pow rounding differences.
  var starts:array[256,uint32]
  for code in 1..255:
    var lo=starts[code-1]
    var hi=cast[uint32](1'f32)
    while lo<hi:
      let mid=lo+(hi-lo) div 2
      if linearToSrgbByte(cast[float32](mid)).int<code:lo=mid+1
      else:hi=mid
    starts[code]=lo
  starts

const
  # The exponent and seven leading mantissa bits select a short interval.
  # Prove at compile time that it contains at most one byte transition.
  firstBucket=int(srgbByteStarts[1] shr 16)
  lastBucket=int(srgbByteStarts[255] shr 16)
  srgbBase=block:
    var base:array[lastBucket-firstBucket+1,byte]
    var code=0
    for bucket in firstBucket..lastBucket:
      while code<254 and int(srgbByteStarts[code+1] shr 16)<bucket:inc code
      doAssert code==254 or int(srgbByteStarts[code+2] shr 16)>bucket
      base[bucket-firstBucket]=byte(code)
    base

func finiteSrgbByte(c:float32):byte {.inline.} =
  # The writer checks finiteness before calling this. Negative values,
  # including negative zero, have their sign bit set.
  let bits=cast[uint32](c)
  if bits>=0x80000000'u32 or bits<srgbByteStarts[1]:return 0
  if bits>=srgbByteStarts[255]:return 255
  let base=srgbBase[int(bits shr 16)-firstBucket]
  base+byte(bits>=srgbByteStarts[int(base)+1])

proc validateOutputPath(path, kind: string): seq[Issue] =
  if path.len == 0:
    return @[makeExportIssue(
      "IO001", "",
      "Cannot write " & kind & " artifact: output path is empty.",
      "Specify a non-empty relative or explicit file path."
    )]
  if dirExists(path):
    return @[makeExportIssue(
      "IO001", path,
      "Cannot write " & kind & " artifact to '" & path & "': target is an existing directory.",
      "Provide a file path rather than a directory path."
    )]
  let (dir, name, ext) = splitFile(path)
  if name.len == 0 and ext.len == 0:
    return @[makeExportIssue(
      "IO001", path,
      "Cannot write " & kind & " artifact to '" & path & "': missing filename.",
      "Provide a complete file path including a filename."
    )]
  if dir.len > 0 and not dirExists(dir):
    return @[makeExportIssue(
      "IO001", path,
      "Cannot write " & kind & " artifact to '" & path & "': parent directory '" & dir & "' does not exist.",
      "Create the parent directory before writing output artifacts."
    )]
  @[]

proc makeSiblingTempPath(path: string): string =
  let (dir, name, ext) = splitFile(path)
  let stamp = $getCurrentProcessId() & "." & $getMonoTime().ticks
  let tmpName = "." & name & ext & ".tmp." & stamp
  if dir.len == 0: tmpName
  else: joinPath(dir, tmpName)

proc writeBytesFileAtomic*(path: string, data: openArray[byte], kind: string = "binary"): seq[Issue] =
  ## Atomically stages bytes into a sibling temporary file and renames it to path.
  ## Returns IO001 on any invalid path or I/O failure without raising.
  let pathIssues = validateOutputPath(path, kind)
  if pathIssues.len > 0:
    return pathIssues

  let tmpPath = makeSiblingTempPath(path)
  var f: File
  var opened = false
  try:
    if not open(f, tmpPath, fmWrite):
      return @[makeExportIssue(
        "IO001", path,
        "Failed to open temporary file for " & kind & " artifact '" & path & "'.",
        "Check directory write permissions and available disk space."
      )]
    opened = true
    if data.len > 0:
      let written = f.writeBuffer(unsafeAddr data[0], data.len)
      if written != data.len:
        close(f)
        opened = false
        try: removeFile(tmpPath)
        except OSError: discard
        return @[makeExportIssue(
          "IO001", path,
          "Short write on " & kind & " artifact '" & path & "': wrote " & $written & " of " & $data.len & " bytes.",
          "Check available disk space and filesystem quota."
        )]
    flushFile(f)
    close(f)
    opened = false
    moveFile(tmpPath, path)
    @[]
  except IOError, OSError:
    let errMsg = getCurrentExceptionMsg()
    if opened:
      try: close(f)
      except IOError, OSError: discard
    if fileExists(tmpPath):
      try: removeFile(tmpPath)
      except OSError: discard
    @[makeExportIssue(
      "IO001", path,
      "Failed to write " & kind & " artifact '" & path & "': " & errMsg,
      "Verify the destination directory is writable and has sufficient free space."
    )]

proc writeTextFileAtomic*(path, content: string, kind: string = "text"): seq[Issue] =
  ## Atomically writes UTF-8 text to path. Returns IO001 on failure.
  if content.len == 0:
    var empty: seq[byte] = @[]
    return writeBytesFileAtomic(path, empty, kind)
  var bytes = newSeq[byte](content.len)
  copyMem(addr bytes[0], unsafeAddr content[0], content.len)
  writeBytesFileAtomic(path, bytes, kind)

proc validateImageDims(width, height: int32, subject: string): tuple[ok: bool, pixels: int64, issues: seq[Issue]] =
  if width <= 0 or height <= 0:
    return (false, 0'i64, @[makeExportIssue(
      "IO001", subject,
      "Invalid image dimensions: width=" & $width & ", height=" & $height & " (both must be positive).",
      "Provide an Image with positive width and height."
    )])
  let w64 = int64(width)
  let h64 = int64(height)
  if h64 > MaxImagePixels div w64:
    let requested = w64 * h64
    return (false, 0'i64, @[makeExportIssue(
      "CAP001", subject,
      "Image dimensions " & $width & "x" & $height & " (" & $requested & " pixels) exceed maximum limit of " & $MaxImagePixels & " pixels.",
      "Use dimensions whose product is at most " & $MaxImagePixels & " pixels."
    )])
  (true, w64 * h64, @[])

proc saveRgb8*(width,height:int32,rgb:openArray[byte],path:string):seq[Issue] =
  ## Already quantized sRGB bytes in scanline order. Publish with the same
  ## dimension checks and atomic replacement as the floating-point writer.
  let dims=validateImageDims(width,height,path)
  if not dims.ok:return dims.issues
  if dims.pixels*3!=rgb.len:
    return @[makeExportIssue("IO001",path,"Invalid RGB8 buffer length.",
      "Supply exactly three bytes per pixel.")]
  let header="P6\n" & $width & " " & $height & "\n255\n"
  var buf=newSeqUninit[byte](header.len+rgb.len)
  copyMem(addr buf[0],unsafeAddr header[0],header.len)
  copyMem(addr buf[header.len],unsafeAddr rgb[0],rgb.len)
  writeBytesFileAtomic(path,buf,"PPM")

proc save*(image: Image, path: string): seq[Issue] =
  ## Matches contracts/ports.Save.
  ## Validates image dimensions, buffer length, and finite RGBA values, then
  ## writes a binary P6 PPM with exact sRGB transfer atomically to path.
  let dimCheck = validateImageDims(image.width, image.height, path)
  if not dimCheck.ok:
    return dimCheck.issues
  let pixelCount = dimCheck.pixels

  if int64(image.rgba.len) != pixelCount:
    return @[makeExportIssue(
      "IO001", path,
      "Image rgba buffer length " & $image.rgba.len & " does not match width * height (" & $pixelCount & ").",
      "Populate image.rgba with exactly width * height Vec4 pixels in row-major order."
    )]

  let pathIssues = validateOutputPath(path, "PPM")
  if pathIssues.len > 0:
    return pathIssues

  let header = "P6\n" & $image.width & " " & $image.height & "\n255\n"
  let totalBytes = header.len + int(pixelCount * 3)
  var buf = newSeq[byte](totalBytes)
  copyMem(addr buf[0], unsafeAddr header[0], header.len)

  var outIdx = header.len
  let w = int(image.width)
  for idx in 0 ..< int(pixelCount):
    let px = image.rgba[idx]
    for ch in 0 .. 3:
      if not isFiniteFloat32(px[ch]):
        let x = idx mod w
        let y = idx div w
        return @[makeExportIssue(
          "NUM001", path,
          "Non-finite RGBA component at pixel (" & $x & "," & $y & ") channel " & $ch & " while saving PPM.",
          "Ensure all rendered RGBA components are finite before exporting."
        )]
    buf[outIdx] = finiteSrgbByte(px[0])
    buf[outIdx + 1] = finiteSrgbByte(px[1])
    buf[outIdx + 2] = finiteSrgbByte(px[2])
    outIdx += 3

  writeBytesFileAtomic(path, buf, "PPM")

const
  PngSignatureBytes: array[8, byte] = [137'u8, 80'u8, 78'u8, 71'u8, 13'u8, 10'u8, 26'u8, 10'u8]

func pngPaethPredictor(a, b, c: uint8): uint8 {.inline.} =
  let ia = int(a)
  let ib = int(b)
  let ic = int(c)
  let p = ia + ib - ic
  let pa = abs(p - ia)
  let pb = abs(p - ib)
  let pc = abs(p - ic)
  if pa <= pb and pa <= pc: a
  elif pb <= pc: b
  else: c

proc pngPutBe32(dst: var seq[byte], v: uint32) {.inline.} =
  dst.add(byte((v shr 24) and 0xFF'u32))
  dst.add(byte((v shr 16) and 0xFF'u32))
  dst.add(byte((v shr 8) and 0xFF'u32))
  dst.add(byte(v and 0xFF'u32))

proc pngAppendChunk(dst: var seq[byte], chunkType: array[4, char], payload: openArray[byte]) =
  dst.pngPutBe32(uint32(payload.len))
  let typeStart = dst.len
  for ch in chunkType:
    dst.add(byte(ord(ch)))
  for b in payload:
    dst.add(b)
  let crc = zlibMod.crc32(dst.toOpenArray(typeStart, dst.len - 1))
  dst.pngPutBe32(crc)

proc pngFilterScanlines(width, height, bpp: int, raw: openArray[uint8]): seq[byte] =
  let stride = width * bpp
  result = newSeqOfCap[byte](height * (1 + stride))
  var cand = newSeq[byte](stride)
  var bestRow = newSeq[byte](stride)
  for y in 0 ..< height:
    let rowOff = y * stride
    let prevOff = (y - 1) * stride
    var bestFilter = 0'u8
    var bestScore = high(int)
    for fType in 0 .. 4:
      var score = 0
      for i in 0 ..< stride:
        let cur = raw[rowOff + i]
        let a = if i >= bpp: raw[rowOff + i - bpp] else: 0'u8
        let b = if y > 0: raw[prevOff + i] else: 0'u8
        let c = if y > 0 and i >= bpp: raw[prevOff + i - bpp] else: 0'u8
        let pred =
          case fType
          of 0: 0'u8
          of 1: a
          of 2: b
          of 3: uint8((int(a) + int(b)) shr 1)
          else: pngPaethPredictor(a, b, c)
        let fv = uint8((int(cur) - int(pred)) and 0xFF)
        cand[i] = fv
        let signedVal = if fv >= 128'u8: 256 - int(fv) else: int(fv)
        score += signedVal
        if score >= bestScore:
          break
      if score < bestScore:
        bestScore = score
        bestFilter = uint8(fType)
        for i in 0 ..< stride:
          bestRow[i] = cand[i]
    result.add(bestFilter)
    for i in 0 ..< stride:
      result.add(bestRow[i])

proc encodePngBytesInternal(image: Image, path: string, withAlpha: bool): Report[seq[byte]] =
  let dimCheck = validateImageDims(image.width, image.height, path)
  if not dimCheck.ok:
    return Report[seq[byte]](issues: dimCheck.issues)
  let pixelCount = dimCheck.pixels
  if int64(image.rgba.len) != pixelCount:
    return Report[seq[byte]](issues: @[makeExportIssue(
      "IO001", path,
      "Image rgba buffer length " & $image.rgba.len & " does not match width * height (" & $pixelCount & ").",
      "Populate image.rgba with exactly width * height Vec4 pixels in row-major order."
    )])
  let pathIssues = validateOutputPath(path, "PNG")
  if pathIssues.len > 0:
    return Report[seq[byte]](issues: pathIssues)

  let w = int(image.width)
  let h = int(image.height)
  let bpp = if withAlpha: 4 else: 3
  var raw = newSeq[uint8](int(pixelCount) * bpp)
  var o = 0
  for idx in 0 ..< int(pixelCount):
    let px = image.rgba[idx]
    for ch in 0 .. 3:
      if not isFiniteFloat32(px[ch]):
        return Report[seq[byte]](issues: @[makeExportIssue(
          "NUM001", path,
          "Non-finite RGBA component at pixel (" & $(idx mod w) & "," & $(idx div w) & ") channel " & $ch & " while saving PNG.",
          "Ensure all rendered RGBA components are finite before exporting."
        )])
    raw[o] = finiteSrgbByte(px[0])
    raw[o + 1] = finiteSrgbByte(px[1])
    raw[o + 2] = finiteSrgbByte(px[2])
    if withAlpha:
      let a = clamp(float64(px[3]), 0.0'f64, 1.0'f64)
      let qa = int(floor(255.0'f64 * a + 0.5'f64))
      raw[o + 3] = if qa <= 0: 0'u8 elif qa >= 255: 255'u8 else: uint8(qa)
    o += bpp

  let filtered = pngFilterScanlines(w, h, bpp, raw)
  let zData = zlibMod.zlibCompress(filtered)
  var pngBytes = newSeqOfCap[byte](8 + 25 + 12 + zData.len + 12)
  for b in PngSignatureBytes:
    pngBytes.add(b)
  var ihdr = newSeqOfCap[byte](13)
  ihdr.pngPutBe32(uint32(image.width))
  ihdr.pngPutBe32(uint32(image.height))
  ihdr.add(8'u8)
  ihdr.add(if withAlpha: 6'u8 else: 2'u8)
  ihdr.add(0'u8)
  ihdr.add(0'u8)
  ihdr.add(0'u8)
  pngBytes.pngAppendChunk(['I', 'H', 'D', 'R'], ihdr)
  pngBytes.pngAppendChunk(['I', 'D', 'A', 'T'], zData)
  var empty: array[0, byte]
  pngBytes.pngAppendChunk(['I', 'E', 'N', 'D'], empty)
  Report[seq[byte]](value: pngBytes, issues: @[])

proc savePng*(image: Image, path: string): seq[Issue] =
  ## Pure-Nim lossless 8-bit RGB PNG export with exact IEC 61966-2-1 sRGB transfer
  ## (bitwise identical RGB pixels to `save` PPM) and atomic file publishing.
  let enc = encodePngBytesInternal(image, path, withAlpha = false)
  if enc.issues.len > 0:
    return enc.issues
  writeBytesFileAtomic(path, enc.value, "PNG")

proc savePng*(path: string, image: Image): seq[Issue] {.inline.} =
  ## Argument-order convenience overload for `savePng(image, path)`.
  savePng(image, path)

proc savePngRgba*(image: Image, path: string): seq[Issue] =
  ## Pure-Nim lossless 8-bit RGBA PNG export with sRGB RGB and linear 8-bit alpha.
  let enc = encodePngBytesInternal(image, path, withAlpha = true)
  if enc.issues.len > 0:
    return enc.issues
  writeBytesFileAtomic(path, enc.value, "PNG")

proc writeIssuesJsonl*(issues: openArray[Issue], path: string): seq[Issue] =
  ## Writes issues.jsonl with LF line endings (including an empty file when issues is empty).
  let content = encodeIssuesJsonl(issues)
  writeTextFileAtomic(path, content, "issues.jsonl")

proc saveIds*(image: Image, path: string): seq[Issue] =
  ## Writes row-major little-endian uint32 label plane (width * height * 4 bytes).
  let dimCheck = validateImageDims(image.width, image.height, path)
  if not dimCheck.ok:
    return dimCheck.issues
  let pixelCount = dimCheck.pixels
  if int64(image.labels.len) != pixelCount:
    return @[makeExportIssue(
      "IO001", path,
      "Image labels buffer length " & $image.labels.len & " does not match width * height (" & $pixelCount & ").",
      "Populate image.labels with exactly width * height uint32 labels in row-major order."
    )]
  var buf = newSeq[byte](int(pixelCount * 4))
  for i in 0 ..< int(pixelCount):
    var src = image.labels[i]
    littleEndian32(addr buf[i * 4], addr src)
  writeBytesFileAtomic(path, buf, "ids plane")

proc saveDepth*(image: Image, path: string): seq[Issue] =
  ## Writes row-major little-endian IEEE float32 view-depth plane (width * height * 4 bytes).
  let dimCheck = validateImageDims(image.width, image.height, path)
  if not dimCheck.ok:
    return dimCheck.issues
  let pixelCount = dimCheck.pixels
  if int64(image.depthM.len) != pixelCount:
    return @[makeExportIssue(
      "IO001", path,
      "Image depthM buffer length " & $image.depthM.len & " does not match width * height (" & $pixelCount & ").",
      "Populate image.depthM with exactly width * height float32 depths in row-major order."
    )]
  var buf = newSeq[byte](int(pixelCount * 4))
  let w = int(image.width)
  for i in 0 ..< int(pixelCount):
    var d = image.depthM[i]
    if not isFiniteFloat32(d):
      let x = i mod w
      let y = i div w
      return @[makeExportIssue(
        "NUM001", path,
        "Non-finite depth value at pixel (" & $x & "," & $y & ") while saving depth plane.",
        "Ensure all depthM values are finite and nonnegative (0 for background)."
      )]
    if d < 0.0'f32:
      let x = i mod w
      let y = i div w
      return @[makeExportIssue(
        "NUM001", path,
        "Negative depth value " & $d & " at pixel (" & $x & "," & $y & ") while saving depth plane.",
        "Depth values must be 0 for background or positive linear view depth."
      )]
    if d == 0.0'f32:
      d = 0.0'f32 # canonicalize -0.0 to +0.0
    var bits: uint32
    copyMem(addr bits, addr d, 4)
    littleEndian32(addr buf[i * 4], addr bits)
  writeBytesFileAtomic(path, buf, "depth plane")

proc appendVec3Json(dst: var string, v: Vec3, label: string, issues: var seq[Issue], tick: Tick) =
  for i in 0 .. 2:
    if not isFiniteFloat32(v[i]):
      issues.add(makeExportIssue(
        "NUM001", label,
        "Non-finite float in " & label & "[" & $i & "] while encoding JSON.",
        "Provide finite float32 coordinates before exporting sidecar JSON.",
        tick
      ))
      return
  dst.add('[')
  dst.add(formatJsonFloat32(v[0]))
  dst.add(',')
  dst.add(formatJsonFloat32(v[1]))
  dst.add(',')
  dst.add(formatJsonFloat32(v[2]))
  dst.add(']')

proc appendVec4Json(dst: var string, v: Vec4, label: string, issues: var seq[Issue], tick: Tick) =
  for i in 0 .. 3:
    if not isFiniteFloat32(v[i]):
      issues.add(makeExportIssue(
        "NUM001", label,
        "Non-finite float in " & label & "[" & $i & "] while encoding JSON.",
        "Provide finite float32 transform values before exporting sidecar JSON.",
        tick
      ))
      return
  dst.add('[')
  dst.add(formatJsonFloat32(v[0]))
  dst.add(',')
  dst.add(formatJsonFloat32(v[1]))
  dst.add(',')
  dst.add(formatJsonFloat32(v[2]))
  dst.add(',')
  dst.add(formatJsonFloat32(v[3]))
  dst.add(']')

proc encodeFrameSidecar*(frame: Snapshot, width, height: int32): Report[string] =
  ## Encodes frame sidecar JSON (SPEC §12.1): tick, size, binary plane metadata,
  ## camera, label table, and per-ID poses with LF ending.
  let dimCheck = validateImageDims(width, height, "frame")
  if not dimCheck.ok:
    return Report[string](value: "", issues: dimCheck.issues)
  let pixelCount = dimCheck.pixels
  var issues: seq[Issue] = @[]

  if not isFiniteFloat32(frame.camera.vfovRad) or
     not isFiniteFloat32(frame.camera.nearM) or
     not isFiniteFloat32(frame.camera.farM):
    issues.add(makeExportIssue(
      "NUM001", "camera",
      "Non-finite scalar parameter in camera while encoding frame sidecar.",
      "Ensure camera vfovRad, nearM, and farM are finite.",
      frame.tick
    ))
    return Report[string](value: "", issues: issues)

  var s = newStringOfCap(1024)
  s.add("{\"version\":")
  s.add($SidecarVersion)
  s.add(",\"tick\":")
  s.add($int64(frame.tick))
  s.add(",\"size\":{\"width\":")
  s.add($width)
  s.add(",\"height\":")
  s.add($height)
  s.add("},\"planes\":{\"ids\":{\"format\":\"uint32_le\",\"elements\":")
  s.add($pixelCount)
  s.add(",\"bytes\":")
  s.add($(pixelCount * 4))
  s.add("},\"depth\":{\"format\":\"float32_le\",\"elements\":")
  s.add($pixelCount)
  s.add(",\"bytes\":")
  s.add($(pixelCount * 4))
  s.add("}},\"camera\":{\"eye\":")
  appendVec3Json(s, Vec3(frame.camera.eye), "camera.eye", issues, frame.tick)
  s.add(",\"target\":")
  appendVec3Json(s, Vec3(frame.camera.target), "camera.target", issues, frame.tick)
  s.add(",\"up\":")
  appendVec3Json(s, Vec3(frame.camera.up), "camera.up", issues, frame.tick)
  s.add(",\"vfovRad\":")
  s.add(formatJsonFloat32(frame.camera.vfovRad))
  s.add(",\"nearM\":")
  s.add(formatJsonFloat32(frame.camera.nearM))
  s.add(",\"farM\":")
  s.add(formatJsonFloat32(frame.camera.farM))
  s.add("},\"labels\":[{\"label\":0,\"id\":\"\"}")
  for idx, inst in frame.instances:
    s.add(",{\"label\":")
    s.add($(idx + 1))
    s.add(",\"id\":")
    s.add(escapeJsonString(string(inst.id)))
    s.add("}")
  s.add("],\"poses\":[")
  for idx, inst in frame.instances:
    if idx > 0:
      s.add(',')
    let idStr = string(inst.id)
    s.add("{\"label\":")
    s.add($(idx + 1))
    s.add(",\"id\":")
    s.add(escapeJsonString(idStr))
    s.add(",\"center\":")
    let center: Vec3 = [inst.toWorld.cols[3][0], inst.toWorld.cols[3][1], inst.toWorld.cols[3][2]]
    appendVec3Json(s, center, idStr & ".center", issues, frame.tick)
    s.add(",\"extent\":")
    appendVec3Json(s, inst.extent, idStr & ".extent", issues, frame.tick)
    s.add(",\"albedo\":")
    appendVec3Json(s, inst.albedo, idStr & ".albedo", issues, frame.tick)
    s.add(",\"toWorldCols\":[")
    for c in 0 .. 3:
      if c > 0:
        s.add(',')
      appendVec4Json(s, inst.toWorld.cols[c], idStr & ".toWorld.cols[" & $c & "]", issues, frame.tick)
    s.add("]}")
  s.add("]}\n")

  if issues.len > 0:
    return Report[string](value: "", issues: issues)
  Report[string](value: s, issues: @[])

proc saveFrameSidecar*(frame: Snapshot, width, height: int32, path: string): seq[Issue] =
  ## Encodes and atomically writes a frame sidecar JSON file.
  let encoded = encodeFrameSidecar(frame, width, height)
  if encoded.issues.len > 0:
    return encoded.issues
  writeTextFileAtomic(path, encoded.value, "frame sidecar")

proc frameStem*(frameIndex: int): string =
  ## Formats a 6-digit zero-padded frame stem per SPEC §12.1 (e.g. 114 -> "000114").
  if frameIndex < 0:
    "-" & align($(-frameIndex), 6, '0')
  else:
    align($frameIndex, 6, '0')

proc saveFrameBundle*(frame: Snapshot, image: Image, basePathNoExt: string): seq[Issue] =
  ## Writes <base>.ppm, <base>.ids, <base>.depth, and <base>.json atomically.
  result = @[]
  result.add(save(image, basePathNoExt & ".ppm"))
  result.add(saveIds(image, basePathNoExt & ".ids"))
  result.add(saveDepth(image, basePathNoExt & ".depth"))
  result.add(saveFrameSidecar(frame, image.width, image.height, basePathNoExt & ".json"))

proc encodeMeasurements*(m: Measurements): Report[string] =
  ## Encodes measurements.json (SPEC §12.1) with timing, bounds, counts,
  ## tolerances, and failure intervals using LF line ending.
  var issues: seq[Issue] = @[]
  var s = newStringOfCap(1024)
  s.add("{\"version\":")
  s.add($MeasurementsVersion)

  s.add(",\"timings\":[")
  for i, t in m.timings:
    if i > 0: s.add(',')
    if not isFiniteFloat64(t.elapsedMs):
      issues.add(makeExportIssue(
        "NUM001", t.stage,
        "Non-finite elapsedMs for stage '" & t.stage & "' in measurements.",
        "Ensure all timing measurements are finite."
      ))
      return Report[string](value: "", issues: issues)
    s.add("{\"stage\":")
    s.add(escapeJsonString(t.stage))
    s.add(",\"elapsedMs\":")
    s.add(formatJsonFloat(t.elapsedMs))
    s.add("}")
  s.add("]")

  s.add(",\"bounds\":[")
  for i, b in m.bounds:
    if i > 0: s.add(',')
    if not isFiniteFloat64(b.coverage) or not isFiniteFloat32(b.minDepthM) or not isFiniteFloat32(b.maxDepthM):
      issues.add(makeExportIssue(
        "NUM001", string(b.id),
        "Non-finite bound metric for subject '" & string(b.id) & "' in measurements.",
        "Ensure coverage, minDepthM, and maxDepthM are finite."
      ))
      return Report[string](value: "", issues: issues)
    s.add("{\"id\":")
    s.add(escapeJsonString(string(b.id)))
    s.add(",\"pixelCount\":")
    s.add($b.pixelCount)
    s.add(",\"coverage\":")
    s.add(formatJsonFloat(b.coverage))
    s.add(",\"minX\":")
    s.add($b.minX)
    s.add(",\"maxX\":")
    s.add($b.maxX)
    s.add(",\"minY\":")
    s.add($b.minY)
    s.add(",\"maxY\":")
    s.add($b.maxY)
    s.add(",\"minDepthM\":")
    s.add(formatJsonFloat32(b.minDepthM))
    s.add(",\"maxDepthM\":")
    s.add(formatJsonFloat32(b.maxDepthM))
    s.add("}")
  s.add("]")

  s.add(",\"counts\":{")
  for i, c in m.counts:
    if i > 0: s.add(',')
    s.add(escapeJsonString(c.name))
    s.add(':')
    s.add($c.value)
  s.add("}")

  s.add(",\"tolerances\":[")
  for i, tol in m.tolerances:
    if i > 0: s.add(',')
    if not isFiniteFloat64(tol.absTol) or not isFiniteFloat64(tol.relTol):
      issues.add(makeExportIssue(
        "NUM001", tol.name,
        "Non-finite tolerance value for '" & tol.name & "' in measurements.",
        "Ensure absTol and relTol are finite."
      ))
      return Report[string](value: "", issues: issues)
    s.add("{\"name\":")
    s.add(escapeJsonString(tol.name))
    s.add(",\"abs\":")
    s.add(formatJsonFloat(tol.absTol))
    s.add(",\"rel\":")
    s.add(formatJsonFloat(tol.relTol))
    s.add("}")
  s.add("]")

  s.add(",\"failureIntervals\":[")
  for i, fi in m.failureIntervals:
    if i > 0: s.add(',')
    if not isFiniteFloat64(fi.worstValue):
      issues.add(makeExportIssue(
        "NUM001", string(fi.subject),
        "Non-finite worstValue in failure interval for '" & fi.code & "'.",
        "Ensure failure interval witness values are finite."
      ))
      return Report[string](value: "", issues: issues)
    s.add("{\"code\":")
    s.add(escapeJsonString(fi.code))
    s.add(",\"subject\":")
    s.add(escapeJsonString(string(fi.subject)))
    s.add(",\"firstTick\":")
    s.add($int64(fi.firstTick))
    s.add(",\"lastTick\":")
    s.add($int64(fi.lastTick))
    s.add(",\"count\":")
    s.add($fi.count)
    s.add(",\"worstTick\":")
    s.add($int64(fi.worstTick))
    s.add(",\"worstValue\":")
    s.add(formatJsonFloat(fi.worstValue))
    s.add("}")
  s.add("]}\n")

  Report[string](value: s, issues: @[])

proc writeMeasurements*(m: Measurements, path: string): seq[Issue] =
  ## Encodes and atomically writes measurements.json.
  let encoded = encodeMeasurements(m)
  if encoded.issues.len > 0:
    return encoded.issues
  writeTextFileAtomic(path, encoded.value, "measurements.json")

proc readFileBytes(path, kind: string): Report[seq[byte]] =
  if path.len == 0 or not fileExists(path):
    return Report[seq[byte]](
      value: @[],
      issues: @[makeExportIssue(
        "IO001", path,
        "Cannot read " & kind & " artifact '" & path & "': file does not exist.",
        "Verify the file path exists before reading."
      )]
    )
  try:
    let raw = readFile(path)
    var bytes = newSeq[byte](raw.len)
    if raw.len > 0:
      copyMem(addr bytes[0], unsafeAddr raw[0], raw.len)
    Report[seq[byte]](value: bytes, issues: @[])
  except IOError, OSError:
    let errMsg = getCurrentExceptionMsg()
    Report[seq[byte]](
      value: @[],
      issues: @[makeExportIssue(
        "IO001", path,
        "Failed to read " & kind & " artifact '" & path & "': " & errMsg,
        "Check file permissions and integrity."
      )]
    )

proc readIds*(path: string, width, height: int32): Report[seq[uint32]] =
  ## Reads a row-major little-endian uint32 label plane and verifies exact byte length.
  let dimCheck = validateImageDims(width, height, path)
  if not dimCheck.ok:
    return Report[seq[uint32]](value: @[], issues: dimCheck.issues)
  let bytesRep = readFileBytes(path, "ids plane")
  if bytesRep.issues.len > 0:
    return Report[seq[uint32]](value: @[], issues: bytesRep.issues)
  let expectedBytes = int(dimCheck.pixels * 4)
  if bytesRep.value.len != expectedBytes:
    return Report[seq[uint32]](
      value: @[],
      issues: @[makeExportIssue(
        "IO001", path,
        "ids plane '" & path & "' has " & $bytesRep.value.len & " bytes, expected " & $expectedBytes & ".",
        "Ensure width and height match the written ids plane."
      )]
    )
  var vals = newSeq[uint32](int(dimCheck.pixels))
  for i in 0 ..< int(dimCheck.pixels):
    var dst: uint32
    littleEndian32(addr dst, unsafeAddr bytesRep.value[i * 4])
    vals[i] = dst
  Report[seq[uint32]](value: vals, issues: @[])

proc readDepth*(path: string, width, height: int32): Report[seq[float32]] =
  ## Reads a row-major little-endian IEEE float32 depth plane and verifies exact byte length.
  let dimCheck = validateImageDims(width, height, path)
  if not dimCheck.ok:
    return Report[seq[float32]](value: @[], issues: dimCheck.issues)
  let bytesRep = readFileBytes(path, "depth plane")
  if bytesRep.issues.len > 0:
    return Report[seq[float32]](value: @[], issues: bytesRep.issues)
  let expectedBytes = int(dimCheck.pixels * 4)
  if bytesRep.value.len != expectedBytes:
    return Report[seq[float32]](
      value: @[],
      issues: @[makeExportIssue(
        "IO001", path,
        "depth plane '" & path & "' has " & $bytesRep.value.len & " bytes, expected " & $expectedBytes & ".",
        "Ensure width and height match the written depth plane."
      )]
    )
  var vals = newSeq[float32](int(dimCheck.pixels))
  for i in 0 ..< int(dimCheck.pixels):
    var bits: uint32
    littleEndian32(addr bits, unsafeAddr bytesRep.value[i * 4])
    var f: float32
    copyMem(addr f, addr bits, 4)
    vals[i] = f
  Report[seq[float32]](value: vals, issues: @[])

proc readPpmP6*(path: string): Report[PpmImage] =
  ## Reads a binary P6 PPM written by save(), verifying header and exact payload size.
  let bytesRep = readFileBytes(path, "PPM")
  if bytesRep.issues.len > 0:
    return Report[PpmImage](issues: bytesRep.issues)
  let data = bytesRep.value
  var pos = 0
  proc nextToken(tok: var string): bool =
    tok = ""
    while pos < data.len:
      let ch = char(data[pos])
      if ch in {' ', '\t', '\r', '\n'}:
        inc pos
      elif ch == '#':
        while pos < data.len and char(data[pos]) != '\n':
          inc pos
      else:
        break
    while pos < data.len:
      let ch = char(data[pos])
      if ch in {' ', '\t', '\r', '\n', '#'}:
        break
      tok.add(ch)
      inc pos
    tok.len > 0

  var magic, wStr, hStr, maxStr: string
  if not (nextToken(magic) and nextToken(wStr) and nextToken(hStr) and nextToken(maxStr)):
    return Report[PpmImage](issues: @[makeExportIssue(
      "IO001", path,
      "Truncated PPM header in '" & path & "'.",
      "Verify the file is a valid binary P6 PPM."
    )])
  if magic != "P6" or maxStr != "255":
    return Report[PpmImage](issues: @[makeExportIssue(
      "IO001", path,
      "Unsupported PPM header in '" & path & "': magic='" & magic & "', maxval='" & maxStr & "'.",
      "Expected binary P6 PPM with maxval 255."
    )])
  if pos >= data.len or char(data[pos]) notin {' ', '\t', '\r', '\n'}:
    return Report[PpmImage](issues: @[makeExportIssue(
      "IO001", path,
      "Missing single whitespace delimiter after PPM maxval in '" & path & "'.",
      "PPM P6 requires one whitespace byte between maxval and pixel data."
    )])
  inc pos
  var w64, h64: int64
  try:
    w64 = parseBiggestInt(wStr)
    h64 = parseBiggestInt(hStr)
  except ValueError:
    return Report[PpmImage](issues: @[makeExportIssue(
      "IO001", path,
      "Invalid integer dimensions in PPM header of '" & path & "'.",
      "Verify PPM width and height are positive integers."
    )])
  if w64 <= 0 or h64 <= 0 or w64 > int64(high(int32)) or h64 > int64(high(int32)):
    return Report[PpmImage](issues: @[makeExportIssue(
      "IO001", path,
      "Out-of-range PPM dimensions " & wStr & "x" & hStr & " in '" & path & "'.",
      "Verify PPM width and height fit positive 32-bit integers."
    )])
  let w = int32(w64)
  let h = int32(h64)
  let dimCheck = validateImageDims(w, h, path)
  if not dimCheck.ok:
    return Report[PpmImage](issues: dimCheck.issues)
  let expectedPayload = int(dimCheck.pixels * 3)
  let actualPayload = data.len - pos
  if actualPayload != expectedPayload:
    return Report[PpmImage](issues: @[makeExportIssue(
      "IO001", path,
      "PPM payload length mismatch in '" & path & "': got " & $actualPayload & " bytes, expected " & $expectedPayload & ".",
      "Verify the PPM file was not truncated or corrupted."
    )])
  var rgb = newSeq[uint8](expectedPayload)
  for i in 0 ..< expectedPayload:
    rgb[i] = uint8(data[pos + i])
  Report[PpmImage](value: PpmImage(width: w, height: h, rgb: rgb), issues: @[])
