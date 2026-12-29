## Pure-Nim RFC 2083 Lossless PNG Encoder, Validator, and Decoder.
##
## Uses exact `outputApi.linearToSrgbByte` transfer so every RGB pixel in `.png`
## is bitwise identical to `.ppm` from `src/output/api.nim`.
## Uses adaptive per-scanline filtering (None/Sub/Up/Average/Paeth) + RFC 1950
## zlib/LZ77/Fixed-Huffman compression for >10x-30x reduction on synthetic frames.

import std/math
import ../../contracts/v1
import ../output/api as outputApi
import ./zlib as zlibMod

const
  PngSignature*: array[8, byte] = [137'u8, 80'u8, 78'u8, 71'u8, 13'u8, 10'u8, 26'u8, 10'u8]
  PngColorRgb* = 2'u8
  PngColorRgba* = 6'u8

type
  PngInfo* = object
    width*, height*: int32
    bitDepth*, colorType*: uint8
    idatBytes*: int
    chunkCount*: int

  DecodedPng* = object
    width*, height*: int32
    channels*: int32
    pixels*: seq[uint8]

func makePngIssue(code, subject, message, hint: string): Issue {.inline.} =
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

func alphaToByte(a: float32): uint8 {.inline.} =
  let c = clamp(float64(a), 0.0'f64, 1.0'f64)
  let q = int(floor(255.0'f64 * c + 0.5'f64))
  if q <= 0: 0'u8
  elif q >= 255: 255'u8
  else: uint8(q)

func paethPredictor(a, b, c: uint8): uint8 {.inline.} =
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

proc putBe32(dst: var seq[byte], v: uint32) {.inline.} =
  dst.add(byte((v shr 24) and 0xFF'u32))
  dst.add(byte((v shr 16) and 0xFF'u32))
  dst.add(byte((v shr 8) and 0xFF'u32))
  dst.add(byte(v and 0xFF'u32))

func getBe32(src: openArray[byte], pos: int): uint32 {.inline.} =
  (uint32(src[pos]) shl 24) or
  (uint32(src[pos + 1]) shl 16) or
  (uint32(src[pos + 2]) shl 8) or
  uint32(src[pos + 3])

proc appendChunk(dst: var seq[byte], chunkType: array[4, char], payload: openArray[byte]) =
  dst.putBe32(uint32(payload.len))
  let typeStart = dst.len
  for ch in chunkType:
    dst.add(byte(ord(ch)))
  for b in payload:
    dst.add(b)
  let crc = zlibMod.crc32(dst.toOpenArray(typeStart, dst.len - 1))
  dst.putBe32(crc)

proc validateImageForPng(image: Image, subject: string): seq[Issue] =
  if image.width <= 0'i32 or image.height <= 0'i32:
    return @[makePngIssue(
      "IO001", subject,
      "Invalid image dimensions: width=" & $image.width & ", height=" & $image.height & " (both must be positive).",
      "Provide an Image with positive width and height."
    )]
  let w64 = int64(image.width)
  let h64 = int64(image.height)
  if h64 > outputApi.MaxImagePixels div w64:
    return @[makePngIssue(
      "CAP001", subject,
      "Image dimensions " & $image.width & "x" & $image.height & " exceed maximum limit of " & $outputApi.MaxImagePixels & " pixels.",
      "Use dimensions whose product is at most " & $outputApi.MaxImagePixels & " pixels."
    )]
  let pixelCount = w64 * h64
  if int64(image.rgba.len) != pixelCount:
    return @[makePngIssue(
      "IO001", subject,
      "Image rgba buffer length " & $image.rgba.len & " does not match width * height (" & $pixelCount & ").",
      "Populate image.rgba with width * height Vec4 pixels."
    )]
  let w = int(image.width)
  for idx in 0 ..< int(pixelCount):
    let px = image.rgba[idx]
    for ch in 0 .. 3:
      if not isFiniteF32(px[ch]):
        return @[makePngIssue(
          "NUM001", subject,
          "Non-finite RGBA component at pixel (" & $(idx mod w) & "," & $(idx div w) & ") channel " & $ch & " while encoding PNG.",
          "Ensure all rendered RGBA components are finite before exporting."
        )]
  @[]

proc filterScanlines(width, height, bpp: int, raw: openArray[uint8]): seq[byte] =
  ## Applies PNG adaptive per-scanline filtering (None/Sub/Up/Average/Paeth)
  ## choosing the filter minimizing sum of signed byte magnitudes per row.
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
          else: paethPredictor(a, b, c)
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

proc encodePngFromRaw(width, height: int32, colorType: uint8, raw: openArray[uint8]): Report[seq[byte]] =
  let bpp = if colorType == PngColorRgb: 3 else: 4
  if width <= 0'i32 or height <= 0'i32:
    return Report[seq[byte]](issues: @[makePngIssue(
      "IO001", "", "Invalid PNG dimensions.", "Provide positive width and height."
    )])
  let w64 = int64(width)
  let h64 = int64(height)
  if h64 > outputApi.MaxImagePixels div w64:
    return Report[seq[byte]](issues: @[makePngIssue(
      "CAP001", "", "PNG dimensions exceed pixel limit.", "Reduce image dimensions."
    )])
  if int64(raw.len) != w64 * h64 * int64(bpp):
    return Report[seq[byte]](issues: @[makePngIssue(
      "IO001", "", "Raw pixel buffer length mismatch for PNG encoding.", "Supply width * height * bpp bytes."
    )])

  let filtered = filterScanlines(int(width), int(height), bpp, raw)
  let zData = zlibMod.zlibCompress(filtered)

  var pngBytes = newSeqOfCap[byte](8 + 25 + 12 + zData.len + 12)
  for b in PngSignature:
    pngBytes.add(b)

  var ihdr = newSeqOfCap[byte](13)
  ihdr.putBe32(uint32(width))
  ihdr.putBe32(uint32(height))
  ihdr.add(8'u8)       # bit depth 8
  ihdr.add(colorType)  # 2 = RGB, 6 = RGBA
  ihdr.add(0'u8)       # compression method 0 (deflate)
  ihdr.add(0'u8)       # filter method 0 (adaptive)
  ihdr.add(0'u8)       # interlace 0 (none)
  pngBytes.appendChunk(['I', 'H', 'D', 'R'], ihdr)
  pngBytes.appendChunk(['I', 'D', 'A', 'T'], zData)
  var empty: array[0, byte]
  pngBytes.appendChunk(['I', 'E', 'N', 'D'], empty)

  Report[seq[byte]](value: pngBytes, issues: @[])

proc encodePngRawRgb*(width, height: int32, rgb: openArray[uint8]): Report[seq[byte]] =
  ## Encodes already-quantized row-major 8-bit RGB bytes into a lossless PNG.
  encodePngFromRaw(width, height, PngColorRgb, rgb)

proc encodePngRgb*(image: Image): Report[seq[byte]] =
  ## Encodes Image to standard 8-bit truecolor RGB PNG using exact
  ## `outputApi.linearToSrgbByte` transfer (bitwise identical to PPM RGB).
  let issues = validateImageForPng(image, "")
  if issues.len > 0:
    return Report[seq[byte]](issues: issues)
  let pixelCount = int(image.width) * int(image.height)
  var raw = newSeq[uint8](pixelCount * 3)
  var o = 0
  for i in 0 ..< pixelCount:
    let px = image.rgba[i]
    raw[o]     = outputApi.linearToSrgbByte(px[0])
    raw[o + 1] = outputApi.linearToSrgbByte(px[1])
    raw[o + 2] = outputApi.linearToSrgbByte(px[2])
    o += 3
  encodePngFromRaw(image.width, image.height, PngColorRgb, raw)

proc encodePngRgba*(image: Image): Report[seq[byte]] =
  ## Encodes Image to standard 8-bit truecolor RGBA PNG using exact sRGB transfer
  ## on RGB and linear quantized alpha.
  let issues = validateImageForPng(image, "")
  if issues.len > 0:
    return Report[seq[byte]](issues: issues)
  let pixelCount = int(image.width) * int(image.height)
  var raw = newSeq[uint8](pixelCount * 4)
  var o = 0
  for i in 0 ..< pixelCount:
    let px = image.rgba[i]
    raw[o]     = outputApi.linearToSrgbByte(px[0])
    raw[o + 1] = outputApi.linearToSrgbByte(px[1])
    raw[o + 2] = outputApi.linearToSrgbByte(px[2])
    raw[o + 3] = alphaToByte(px[3])
    o += 4
  encodePngFromRaw(image.width, image.height, PngColorRgba, raw)

proc savePng*(image: Image, path: string): seq[Issue] =
  ## Encodes Image as lossless 8-bit RGB PNG and writes atomically to `path`.
  let valIssues = validateImageForPng(image, path)
  if valIssues.len > 0:
    return valIssues
  let encRep = encodePngRgb(image)
  if encRep.issues.len > 0:
    return encRep.issues
  outputApi.writeBytesFileAtomic(path, encRep.value, "PNG")

proc savePngRgba*(image: Image, path: string): seq[Issue] =
  ## Encodes Image as lossless 8-bit RGBA PNG and writes atomically to `path`.
  let valIssues = validateImageForPng(image, path)
  if valIssues.len > 0:
    return valIssues
  let encRep = encodePngRgba(image)
  if encRep.issues.len > 0:
    return encRep.issues
  outputApi.writeBytesFileAtomic(path, encRep.value, "PNG")

# ---------------------------------------------------------------------------
# Pure-Nim PNG validator & full decoder (CRC-32, zlib, Adler-32, unfiltering)
# ---------------------------------------------------------------------------

proc decodeAndVerifyInternal(
    data: openArray[byte],
    decodePixels: bool
): Report[tuple[info: PngInfo, decoded: DecodedPng]] =
  if data.len < 8 + 25 + 12:
    return Report[tuple[info: PngInfo, decoded: DecodedPng]](issues: @[makePngIssue(
      "IO001", "", "PNG stream too short (" & $data.len & " bytes).",
      "Provide a complete RFC 2083 PNG byte stream."
    )])
  for i in 0 .. 7:
    if data[i] != PngSignature[i]:
      return Report[tuple[info: PngInfo, decoded: DecodedPng]](issues: @[makePngIssue(
        "IO001", "", "Invalid PNG 8-byte signature.",
        "Verify the file is a valid PNG."
      )])

  var pos = 8
  var seenIhdr = false
  var seenIend = false
  var info: PngInfo
  var idatBuf = newSeqOfCap[byte](data.len)

  while pos < data.len:
    if pos + 12 > data.len:
      return Report[tuple[info: PngInfo, decoded: DecodedPng]](issues: @[makePngIssue(
        "IO001", "", "Truncated PNG chunk header at offset " & $pos & ".",
        "Ensure the PNG stream is complete."
      )])
    let chunkLenU = getBe32(data, pos)
    if chunkLenU > 0x7FFF_FFFF'u32:
      return Report[tuple[info: PngInfo, decoded: DecodedPng]](issues: @[makePngIssue(
        "IO001", "", "Invalid PNG chunk length exceeding 2^31-1.",
        "Verify PNG integrity."
      )])
    let chunkLen = int(chunkLenU)
    let typeOff = pos + 4
    let dataOff = pos + 8
    let crcOff = dataOff + chunkLen
    if crcOff + 4 > data.len:
      return Report[tuple[info: PngInfo, decoded: DecodedPng]](issues: @[makePngIssue(
        "IO001", "", "Truncated PNG chunk payload at offset " & $pos & ".",
        "Ensure the PNG stream is complete."
      )])

    let expectedCrc = getBe32(data, crcOff)
    let actualCrc = zlibMod.crc32(data.toOpenArray(typeOff, crcOff - 1))
    if actualCrc != expectedCrc:
      return Report[tuple[info: PngInfo, decoded: DecodedPng]](issues: @[makePngIssue(
        "IO001", "", "PNG chunk CRC-32 mismatch at offset " & $pos & ".",
        "Verify the PNG data has not been corrupted."
      )])

    let cType = [char(data[typeOff]), char(data[typeOff + 1]), char(data[typeOff + 2]), char(data[typeOff + 3])]
    inc info.chunkCount

    if not seenIhdr:
      if cType != ['I', 'H', 'D', 'R'] or chunkLen != 13:
        return Report[tuple[info: PngInfo, decoded: DecodedPng]](issues: @[makePngIssue(
          "IO001", "", "First PNG chunk must be a 13-byte IHDR.",
          "Provide a valid RFC 2083 PNG."
        )])
      let wU = getBe32(data, dataOff)
      let hU = getBe32(data, dataOff + 4)
      if wU == 0'u32 or hU == 0'u32 or wU > uint32(high(int32)) or hU > uint32(high(int32)):
        return Report[tuple[info: PngInfo, decoded: DecodedPng]](issues: @[makePngIssue(
          "IO001", "", "Invalid PNG IHDR dimensions.",
          "Ensure width and height are positive 32-bit integers."
        )])
      info.width = int32(wU)
      info.height = int32(hU)
      if int64(info.height) > outputApi.MaxImagePixels div int64(info.width):
        return Report[tuple[info: PngInfo, decoded: DecodedPng]](issues: @[makePngIssue(
          "CAP001", "", "PNG dimensions exceed maximum pixel limit.",
          "Reduce image dimensions."
        )])
      info.bitDepth = data[dataOff + 8]
      info.colorType = data[dataOff + 9]
      let compMethod = data[dataOff + 10]
      let filtMethod = data[dataOff + 11]
      let interlace = data[dataOff + 12]
      if info.bitDepth != 8'u8 or (info.colorType != PngColorRgb and info.colorType != PngColorRgba) or
         compMethod != 0'u8 or filtMethod != 0'u8 or interlace != 0'u8:
        return Report[tuple[info: PngInfo, decoded: DecodedPng]](issues: @[makePngIssue(
          "CAP001", "", "Unsupported PNG IHDR format (only 8-bit non-interlaced RGB/RGBA supported).",
          "Provide an 8-bit non-interlaced RGB or RGBA PNG."
        )])
      seenIhdr = true
    elif cType == ['I', 'D', 'A', 'T']:
      for i in 0 ..< chunkLen:
        idatBuf.add(data[dataOff + i])
      info.idatBytes += chunkLen
    elif cType == ['I', 'E', 'N', 'D']:
      if chunkLen != 0:
        return Report[tuple[info: PngInfo, decoded: DecodedPng]](issues: @[makePngIssue(
          "IO001", "", "PNG IEND chunk must have 0-byte payload.",
          "Verify PNG integrity."
        )])
      seenIend = true
      pos = crcOff + 4
      break

    pos = crcOff + 4

  if not seenIhdr or not seenIend or idatBuf.len == 0:
    return Report[tuple[info: PngInfo, decoded: DecodedPng]](issues: @[makePngIssue(
      "IO001", "", "PNG is missing required IHDR, IDAT, or IEND chunk.",
      "Ensure the PNG stream is complete."
    )])
  if pos != data.len:
    return Report[tuple[info: PngInfo, decoded: DecodedPng]](issues: @[makePngIssue(
      "IO001", "", "Trailing bytes after PNG IEND chunk (" & $(data.len - pos) & " bytes).",
      "Remove trailing data after IEND."
    )])

  let bpp = if info.colorType == PngColorRgb: 3 else: 4
  let stride = int(info.width) * bpp
  let expectedRawLen = int(info.height) * (1 + stride)
  let zRep = zlibMod.zlibDecompress(idatBuf, maxOutputBytes = expectedRawLen + 64)
  if zRep.issues.len > 0:
    return Report[tuple[info: PngInfo, decoded: DecodedPng]](issues: zRep.issues)
  if zRep.value.len != expectedRawLen:
    return Report[tuple[info: PngInfo, decoded: DecodedPng]](issues: @[makePngIssue(
      "IO001", "", "PNG decompressed scanline byte length mismatch: got " &
        $zRep.value.len & ", expected " & $expectedRawLen & ".",
      "Verify PNG IDAT stream integrity."
    )])

  var decoded: DecodedPng
  if decodePixels:
    decoded.width = info.width
    decoded.height = info.height
    decoded.channels = int32(bpp)
    decoded.pixels = newSeq[uint8](int(info.height) * stride)
    let raw = zRep.value
    for y in 0 ..< int(info.height):
      let srcRow = y * (1 + stride)
      let fType = raw[srcRow]
      let dstRow = y * stride
      let prevRow = (y - 1) * stride
      for i in 0 ..< stride:
        let x = raw[srcRow + 1 + i]
        let a = if i >= bpp: decoded.pixels[dstRow + i - bpp] else: 0'u8
        let b = if y > 0: decoded.pixels[prevRow + i] else: 0'u8
        let c = if y > 0 and i >= bpp: decoded.pixels[prevRow + i - bpp] else: 0'u8
        let recon =
          case fType
          of 0'u8: x
          of 1'u8: uint8((int(x) + int(a)) and 0xFF)
          of 2'u8: uint8((int(x) + int(b)) and 0xFF)
          of 3'u8: uint8((int(x) + ((int(a) + int(b)) shr 1)) and 0xFF)
          of 4'u8: uint8((int(x) + int(paethPredictor(a, b, c))) and 0xFF)
          else:
            return Report[tuple[info: PngInfo, decoded: DecodedPng]](issues: @[makePngIssue(
              "IO001", "", "Invalid PNG scanline filter type " & $fType & " at row " & $y & ".",
              "Verify PNG IDAT integrity."
            )])
        decoded.pixels[dstRow + i] = recon

  Report[tuple[info: PngInfo, decoded: DecodedPng]](value: (info, decoded), issues: @[])

proc verifyPngBytes*(data: openArray[byte]): Report[PngInfo] =
  ## Validates PNG signature, every chunk CRC-32, IHDR/IDAT/IEND structure,
  ## RFC 1950 zlib + Adler-32 checksum, and decompressed scanline length.
  let r = decodeAndVerifyInternal(data, decodePixels = false)
  if r.issues.len > 0:
    return Report[PngInfo](issues: r.issues)
  Report[PngInfo](value: r.value.info, issues: @[])

proc decodePngBytes*(data: openArray[byte]): Report[DecodedPng] =
  ## Fully verifies and decodes an 8-bit RGB or RGBA PNG into raw row-major bytes.
  let r = decodeAndVerifyInternal(data, decodePixels = true)
  if r.issues.len > 0:
    return Report[DecodedPng](issues: r.issues)
  Report[DecodedPng](value: r.value.decoded, issues: @[])
