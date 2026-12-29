## Native Nim Contact-Sheet Builder, Zoom Inset Helper, and 5x7 Bitmap Font Overlay.
## Zero external dependencies (no Python/Pillow/ImageMagick/ffmpeg), zero mutable globals.

import std/math
import ../../contracts/v1
import ../output/api as outputApi

const
  GlyphWidth* = 5'i32
  GlyphHeight* = 7'i32
  GlyphAdvance* = 6'i32

  DefaultSheetBg*: Vec4 = [0.015'f32, 0.018'f32, 0.025'f32, 1.0'f32]
  DefaultBorderColor*: Vec4 = [0.12'f32, 0.14'f32, 0.18'f32, 1.0'f32]
  DefaultBadgeBg*: Vec4 = [0.01'f32, 0.012'f32, 0.018'f32, 1.0'f32]
  DefaultBadgeFg*: Vec4 = [0.95'f32, 0.97'f32, 1.0'f32, 1.0'f32]

type
  Glyph5x7 = array[7, uint8] ## 5-bit rows (bit 4 = leftmost pixel, bit 0 = rightmost)

func makeSheetIssue(code, subject, message, hint: string): Issue {.inline.} =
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

func glyph5x7*(ch: char): Glyph5x7 =
  ## Crisp 5x7 bitmap font covering A-Z, a-z, 0-9, and :-./()_+=#, % space.
  case ch
  of ' ': [0x00'u8, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]
  of '0': [0x0E'u8, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E]
  of '1': [0x04'u8, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E]
  of '2': [0x0E'u8, 0x11, 0x01, 0x06, 0x08, 0x10, 0x1F]
  of '3': [0x1F'u8, 0x02, 0x04, 0x02, 0x01, 0x11, 0x0E]
  of '4': [0x02'u8, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02]
  of '5': [0x1F'u8, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E]
  of '6': [0x06'u8, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E]
  of '7': [0x1F'u8, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08]
  of '8': [0x0E'u8, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E]
  of '9': [0x0E'u8, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C]
  of 'A': [0x0E'u8, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11]
  of 'B': [0x1E'u8, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E]
  of 'C': [0x0E'u8, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E]
  of 'D': [0x1C'u8, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1C]
  of 'E': [0x1F'u8, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F]
  of 'F': [0x1F'u8, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10]
  of 'G': [0x0E'u8, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F]
  of 'H': [0x11'u8, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11]
  of 'I': [0x0E'u8, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E]
  of 'J': [0x07'u8, 0x02, 0x02, 0x02, 0x12, 0x12, 0x0C]
  of 'K': [0x11'u8, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11]
  of 'L': [0x10'u8, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F]
  of 'M': [0x11'u8, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11]
  of 'N': [0x11'u8, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11]
  of 'O': [0x0E'u8, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E]
  of 'P': [0x1E'u8, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10]
  of 'Q': [0x0E'u8, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D]
  of 'R': [0x1E'u8, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11]
  of 'S': [0x0F'u8, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E]
  of 'T': [0x1F'u8, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04]
  of 'U': [0x11'u8, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E]
  of 'V': [0x11'u8, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04]
  of 'W': [0x11'u8, 0x11, 0x11, 0x15, 0x15, 0x1B, 0x11]
  of 'X': [0x11'u8, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11]
  of 'Y': [0x11'u8, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04]
  of 'Z': [0x1F'u8, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F]
  of 'a': [0x00'u8, 0x00, 0x0E, 0x01, 0x0F, 0x11, 0x0F]
  of 'b': [0x10'u8, 0x10, 0x1E, 0x11, 0x11, 0x11, 0x1E]
  of 'c': [0x00'u8, 0x00, 0x0E, 0x10, 0x10, 0x11, 0x0E]
  of 'd': [0x01'u8, 0x01, 0x0F, 0x11, 0x11, 0x11, 0x0F]
  of 'e': [0x00'u8, 0x00, 0x0E, 0x11, 0x1F, 0x10, 0x0E]
  of 'f': [0x06'u8, 0x08, 0x1E, 0x08, 0x08, 0x08, 0x08]
  of 'g': [0x00'u8, 0x00, 0x0F, 0x11, 0x0F, 0x01, 0x0E]
  of 'h': [0x10'u8, 0x10, 0x1E, 0x11, 0x11, 0x11, 0x11]
  of 'i': [0x04'u8, 0x00, 0x0C, 0x04, 0x04, 0x04, 0x0E]
  of 'j': [0x02'u8, 0x00, 0x06, 0x02, 0x02, 0x12, 0x0C]
  of 'k': [0x10'u8, 0x10, 0x12, 0x14, 0x18, 0x14, 0x12]
  of 'l': [0x0C'u8, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E]
  of 'm': [0x00'u8, 0x00, 0x1A, 0x15, 0x15, 0x15, 0x11]
  of 'n': [0x00'u8, 0x00, 0x1E, 0x11, 0x11, 0x11, 0x11]
  of 'o': [0x00'u8, 0x00, 0x0E, 0x11, 0x11, 0x11, 0x0E]
  of 'p': [0x00'u8, 0x00, 0x1E, 0x11, 0x1E, 0x10, 0x10]
  of 'q': [0x00'u8, 0x00, 0x0F, 0x11, 0x0F, 0x01, 0x01]
  of 'r': [0x00'u8, 0x00, 0x16, 0x19, 0x10, 0x10, 0x10]
  of 's': [0x00'u8, 0x00, 0x0F, 0x10, 0x0E, 0x01, 0x1E]
  of 't': [0x08'u8, 0x08, 0x1E, 0x08, 0x08, 0x09, 0x06]
  of 'u': [0x00'u8, 0x00, 0x11, 0x11, 0x11, 0x13, 0x0D]
  of 'v': [0x00'u8, 0x00, 0x11, 0x11, 0x11, 0x0A, 0x04]
  of 'w': [0x00'u8, 0x00, 0x11, 0x11, 0x15, 0x15, 0x0A]
  of 'x': [0x00'u8, 0x00, 0x11, 0x0A, 0x04, 0x0A, 0x11]
  of 'y': [0x00'u8, 0x00, 0x11, 0x11, 0x0F, 0x01, 0x0E]
  of 'z': [0x00'u8, 0x00, 0x1F, 0x02, 0x04, 0x08, 0x1F]
  of ':': [0x00'u8, 0x04, 0x04, 0x00, 0x04, 0x04, 0x00]
  of '-': [0x00'u8, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00]
  of '.': [0x00'u8, 0x00, 0x00, 0x00, 0x00, 0x0C, 0x0C]
  of '/': [0x01'u8, 0x01, 0x02, 0x04, 0x08, 0x10, 0x10]
  of '(': [0x02'u8, 0x04, 0x08, 0x08, 0x08, 0x04, 0x02]
  of ')': [0x08'u8, 0x04, 0x02, 0x02, 0x02, 0x04, 0x08]
  of '_': [0x00'u8, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1F]
  of '+': [0x00'u8, 0x04, 0x04, 0x1F, 0x04, 0x04, 0x00]
  of '=': [0x00'u8, 0x00, 0x1F, 0x00, 0x1F, 0x00, 0x00]
  of '#': [0x0A'u8, 0x0A, 0x1F, 0x0A, 0x1F, 0x0A, 0x0A]
  of ',': [0x00'u8, 0x00, 0x00, 0x00, 0x06, 0x04, 0x08]
  of '%': [0x19'u8, 0x19, 0x02, 0x04, 0x08, 0x13, 0x13]
  else:   [0x0E'u8, 0x11, 0x02, 0x04, 0x04, 0x00, 0x04] # '?' fallback

proc fillRect(image: var Image, x0, y0, w, h: int32, color: Vec4) =
  let xStart = max(0'i32, x0)
  let yStart = max(0'i32, y0)
  let xEnd = min(image.width, x0 + w)
  let yEnd = min(image.height, y0 + h)
  let imgW = int(image.width)
  for y in yStart ..< yEnd:
    let rowBase = int(y) * imgW
    for x in xStart ..< xEnd:
      image.rgba[rowBase + int(x)] = color

proc drawTextBadge*(
    image: var Image,
    x, y: int32,
    text: string,
    scale: int32 = 1,
    fg: Vec4 = DefaultBadgeFg,
    bg: Vec4 = DefaultBadgeBg,
    padPx: int32 = 3
) =
  ## Draws a dark backdrop badge and crisp 5x7 pixel bitmap text into `image`.
  if text.len == 0 or image.width <= 0 or image.height <= 0:
    return
  let s = max(1'i32, scale)
  let pad = max(0'i32, padPx)
  let textW = int32(text.len) * GlyphAdvance * s - s
  let textH = GlyphHeight * s
  let boxW = textW + pad * 2
  let boxH = textH + pad * 2

  fillRect(image, x, y, boxW, boxH, bg)

  let imgW = int(image.width)
  let imgH = int(image.height)
  var cursorX = x + pad
  let startY = y + pad

  for ch in text:
    let g = glyph5x7(ch)
    for row in 0'i32 ..< GlyphHeight:
      let bits = g[row]
      for col in 0'i32 ..< GlyphWidth:
        if ((bits shr (4 - col)) and 1'u8) != 0'u8:
          for sy in 0'i32 ..< s:
            let py = int(startY + row * s + sy)
            if py < 0 or py >= imgH:
              continue
            let rowBase = py * imgW
            for sx in 0'i32 ..< s:
              let px = int(cursorX + col * s + sx)
              if px >= 0 and px < imgW:
                image.rgba[rowBase + px] = fg
    cursorX += GlyphAdvance * s

proc validateSourceImage(img: Image, label: string): seq[Issue] =
  if img.width <= 0'i32 or img.height <= 0'i32:
    return @[makeSheetIssue(
      "IO001", label,
      "Tile '" & label & "' has nonpositive dimensions " & $img.width & "x" & $img.height & ".",
      "Ensure every input image has positive width and height."
    )]
  let pixCount = int64(img.width) * int64(img.height)
  if int64(img.rgba.len) != pixCount:
    return @[makeSheetIssue(
      "IO001", label,
      "Tile '" & label & "' rgba buffer length " & $img.rgba.len & " != " & $pixCount & ".",
      "Provide a complete row-major RGBA buffer."
    )]
  for i in 0 ..< img.rgba.len:
    let px = img.rgba[i]
    if not (isFiniteF32(px[0]) and isFiniteF32(px[1]) and isFiniteF32(px[2]) and isFiniteF32(px[3])):
      return @[makeSheetIssue(
        "NUM001", label,
        "Tile '" & label & "' contains nonfinite RGBA values at pixel index " & $i & ".",
        "Ensure rendered tiles contain finite linear RGBA values."
      )]
  @[]

proc sampleTileArea(src: Image, dstX, dstY, tileW, tileH: int32): Vec4 {.inline.} =
  ## Exact 1:1 copy when matching, box-area average when downscaling, nearest when upscaling.
  if src.width == tileW and src.height == tileH:
    return src.rgba[int(dstY) * int(src.width) + int(dstX)]

  let x0 = int((int64(dstX) * int64(src.width)) div int64(tileW))
  let x1 = max(x0 + 1, int(((int64(dstX) + 1'i64) * int64(src.width)) div int64(tileW)))
  let y0 = int((int64(dstY) * int64(src.height)) div int64(tileH))
  let y1 = max(y0 + 1, int(((int64(dstY) + 1'i64) * int64(src.height)) div int64(tileH)))

  let sxEnd = min(int(src.width), x1)
  let syEnd = min(int(src.height), y1)
  var r, g, b, a = 0.0'f64
  var count = 0
  let sw = int(src.width)
  for sy in y0 ..< syEnd:
    let base = sy * sw
    for sx in x0 ..< sxEnd:
      let px = src.rgba[base + sx]
      r += float64(px[0])
      g += float64(px[1])
      b += float64(px[2])
      a += float64(px[3])
      inc count
  if count <= 0:
    return src.rgba[min(y0, int(src.height) - 1) * sw + min(x0, sw - 1)]
  let inv = 1.0'f64 / float64(count)
  [float32(r * inv), float32(g * inv), float32(b * inv), float32(a * inv)]

proc buildContactSheet*(
    tiles: seq[tuple[label: string, image: Image]],
    cols: int32,
    tileWidth, tileHeight: int32,
    padPx: int32 = 4
): Report[Image] =
  ## Builds a pure-Nim grid contact sheet with downscaled/copied tiles and crisp
  ## 5x7 bitmap label badges in the top-left corner of each tile.
  if tiles.len == 0:
    return Report[Image](issues: @[makeSheetIssue(
      "IO001", "", "Cannot build contact sheet from empty tile sequence.",
      "Supply at least one (label, image) tile."
    )])
  if cols <= 0'i32 or tileWidth <= 0'i32 or tileHeight <= 0'i32 or padPx < 0'i32:
    return Report[Image](issues: @[makeSheetIssue(
      "IO001", "", "Invalid contact sheet geometry (cols, tileWidth, tileHeight must be > 0; padPx >= 0).",
      "Provide positive cols, tileWidth, tileHeight and nonnegative padPx."
    )])

  for idx, t in tiles:
    let issues = validateSourceImage(t.image, if t.label.len > 0: t.label else: "tile_" & $idx)
    if issues.len > 0:
      return Report[Image](issues: issues)

  let rows = int32((tiles.len + int(cols) - 1) div int(cols))
  let outW64 = int64(cols) * int64(tileWidth) + int64(cols + 1) * int64(padPx)
  let outH64 = int64(rows) * int64(tileHeight) + int64(rows + 1) * int64(padPx)
  if outW64 <= 0'i64 or outH64 <= 0'i64 or outW64 > int64(high(int32)) or outH64 > int64(high(int32)) or
     outH64 > outputApi.MaxImagePixels div outW64:
    return Report[Image](issues: @[makeSheetIssue(
      "CAP001", "",
      "Contact sheet dimensions " & $outW64 & "x" & $outH64 & " exceed maximum limit of " & $outputApi.MaxImagePixels & " pixels.",
      "Reduce tile count, tileWidth/tileHeight, or cols."
    )])

  let outW = int32(outW64)
  let outH = int32(outH64)
  let totalPix = int(outW64 * outH64)

  var outImg = Image(
    width: outW,
    height: outH,
    rgba: newSeq[Vec4](totalPix),
    depthM: newSeq[float32](totalPix),
    labels: newSeq[uint32](totalPix),
  )
  for i in 0 ..< totalPix:
    outImg.rgba[i] = DefaultSheetBg

  let fontScale = if tileWidth >= 480'i32: 2'i32 else: 1'i32

  for idx, t in tiles:
    let c = int32(idx mod int(cols))
    let r = int32(idx div int(cols))
    let ox = padPx + c * (tileWidth + padPx)
    let oy = padPx + r * (tileHeight + padPx)

    # Subtle 1px border around each tile if padding allows
    if padPx >= 1'i32:
      fillRect(outImg, ox - 1, oy - 1, tileWidth + 2, tileHeight + 2, DefaultBorderColor)

    for ty in 0'i32 ..< tileHeight:
      let dstRow = int(oy + ty) * int(outW)
      for tx in 0'i32 ..< tileWidth:
        outImg.rgba[dstRow + int(ox + tx)] = sampleTileArea(t.image, tx, ty, tileWidth, tileHeight)

    if t.label.len > 0:
      drawTextBadge(outImg, ox + 3, oy + 3, t.label, scale = fontScale)

  Report[Image](value: outImg, issues: @[])

proc buildZoomInset*(
    image: Image,
    cropX, cropY, cropW, cropH, scale: int32
): Report[Image] =
  ## Extracts a crop region and magnifies it by integer `scale` using crisp
  ## nearest-neighbor replication (preserving pixel edges, depth, and labels).
  let srcIssues = validateSourceImage(image, "zoom_source")
  if srcIssues.len > 0:
    return Report[Image](issues: srcIssues)
  if cropW <= 0'i32 or cropH <= 0'i32 or scale <= 0'i32:
    return Report[Image](issues: @[makeSheetIssue(
      "IO001", "", "Zoom inset cropW, cropH, and scale must be positive.",
      "Provide positive crop dimensions and magnification scale."
    )])
  if cropX < 0'i32 or cropY < 0'i32 or
     int64(cropX) + int64(cropW) > int64(image.width) or
     int64(cropY) + int64(cropH) > int64(image.height):
    return Report[Image](issues: @[makeSheetIssue(
      "IO001", "",
      "Zoom inset crop [" & $cropX & "," & $cropY & " +" & $cropW & "x" & $cropH &
        "] lies outside source image " & $image.width & "x" & $image.height & ".",
      "Keep the crop rectangle inside [0, width] x [0, height]."
    )])

  let outW64 = int64(cropW) * int64(scale)
  let outH64 = int64(cropH) * int64(scale)
  if outW64 > int64(high(int32)) or outH64 > int64(high(int32)) or
     outH64 > outputApi.MaxImagePixels div outW64:
    return Report[Image](issues: @[makeSheetIssue(
      "CAP001", "",
      "Zoom inset output " & $outW64 & "x" & $outH64 & " exceeds maximum limit of " & $outputApi.MaxImagePixels & " pixels.",
      "Reduce crop size or scale factor."
    )])

  let outW = int32(outW64)
  let outH = int32(outH64)
  let totalPix = int(outW64 * outH64)
  let hasDepth = image.depthM.len == image.rgba.len
  let hasLabels = image.labels.len == image.rgba.len

  var outImg = Image(
    width: outW,
    height: outH,
    rgba: newSeq[Vec4](totalPix),
    depthM: newSeq[float32](totalPix),
    labels: newSeq[uint32](totalPix),
  )

  let srcW = int(image.width)
  let dstW = int(outW)
  let s = int(scale)

  for cy in 0 ..< int(cropH):
    let srcRow = (int(cropY) + cy) * srcW
    for cx in 0 ..< int(cropW):
      let srcIdx = srcRow + int(cropX) + cx
      let rgbaVal = image.rgba[srcIdx]
      let depthVal = if hasDepth: image.depthM[srcIdx] else: 0.0'f32
      let labelVal = if hasLabels: image.labels[srcIdx] else: 0'u32
      let dstY0 = cy * s
      let dstX0 = cx * s
      for sy in 0 ..< s:
        let dstRow = (dstY0 + sy) * dstW + dstX0
        for sx in 0 ..< s:
          let dstIdx = dstRow + sx
          outImg.rgba[dstIdx] = rgbaVal
          outImg.depthM[dstIdx] = depthVal
          outImg.labels[dstIdx] = labelVal

  Report[Image](value: outImg, issues: @[])
