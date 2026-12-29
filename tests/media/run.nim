## Standalone test suite for Ticket G5-OUT (src/media/).
## Run:
##   nim c -r --mm:orc --path:. --nimcache:/tmp/nimcache_media -o:/tmp/nimbin_media_run tests/media/run.nim
##   nim c -r -d:release --mm:orc --path:. --nimcache:/tmp/nimcache_media_rel -o:/tmp/nimbin_media_run_rel tests/media/run.nim

import std/[math, os, osproc, strformat, strutils]
import contracts/v1
import src/output/api as outputApi
import src/author/api as authorApi
import src/planner/api as plannerApi
import src/sampler/api as samplerApi
import src/reference/api as refApi
import src/media/api as mediaApi

const
  TmpMediaDir = "/tmp/nim_media_test_out"

proc assertHasCode(issues: seq[Issue], code: string, ctx: string) =
  doAssert issues.len > 0, "expected error " & code & " for " & ctx
  doAssert issues[0].code == code, "expected " & code & " for " & ctx & ", got " & issues[0].code & ": " & issues[0].message
  doAssert issues[0].severity == Severity.error

proc testChecksumsAndZlib() =
  # Standard IEEE CRC-32 vector: "123456789" -> 0xCBF43926
  let vecCrc = @[byte('1'), byte('2'), byte('3'), byte('4'), byte('5'), byte('6'), byte('7'), byte('8'), byte('9')]
  doAssert mediaApi.crc32(vecCrc) == 0xCBF43926'u32

  # Standard Adler-32 vector: "Wikipedia" -> 0x11E60398
  let wikiStr = "Wikipedia"
  var wikiBytes = newSeq[byte](wikiStr.len)
  for i, ch in wikiStr: wikiBytes[i] = byte(ord(ch))
  doAssert mediaApi.adler32(wikiBytes) == 0x11E60398'u32

  # Round-trip: empty, 1-byte, repetitive, multi-window (>64 KiB), incompressible pseudo-random
  var emptyBytes: seq[byte] = @[]
  let zEmpty = mediaApi.zlibCompress(emptyBytes)
  let dEmpty = mediaApi.zlibDecompress(zEmpty)
  doAssert dEmpty.issues.len == 0 and dEmpty.value.len == 0

  let oneByte = @[0x42'u8]
  doAssert mediaApi.zlibDecompress(mediaApi.zlibCompress(oneByte)).value == oneByte

  var bigRep = newSeq[byte](100_000)
  for i in 0 ..< bigRep.len:
    bigRep[i] = byte((i div 37) and 0xFF)
  let zBigRep = mediaApi.zlibCompress(bigRep)
  doAssert zBigRep.len < bigRep.len div 10
  let dBigRep = mediaApi.zlibDecompress(zBigRep)
  doAssert dBigRep.issues.len == 0 and dBigRep.value == bigRep

  # Pseudo-random incompressible bytes (tests stored-block fallback & exact round-trip)
  var randBytes = newSeq[byte](80_000)
  var state = 0x12345678'u32
  for i in 0 ..< randBytes.len:
    state = state xor (state shl 13)
    state = state xor (state shr 17)
    state = state xor (state shl 5)
    randBytes[i] = byte(state and 0xFF'u32)
  let zRand = mediaApi.zlibCompress(randBytes)
  let dRand = mediaApi.zlibDecompress(zRand)
  doAssert dRand.issues.len == 0 and dRand.value == randBytes

  # Cross-check with Python stdlib zlib (both directions: our compress -> py decompress, py level=9 dynamic Huffman -> our decompress)
  createDir(TmpMediaDir)
  let ourZPath = TmpMediaDir / "our_zlib.bin"
  let pyZPath = TmpMediaDir / "py_dyn_zlib.bin"
  let rawPath = TmpMediaDir / "raw_payload.bin"
  doAssert outputApi.writeBytesFileAtomic(rawPath, bigRep, "raw").len == 0
  doAssert outputApi.writeBytesFileAtomic(ourZPath, zBigRep, "zlib").len == 0

  let pyCmd = "python3 -c \"import zlib; raw=open('" & rawPath & "','rb').read(); " &
    "dec=zlib.decompress(open('" & ourZPath & "','rb').read()); assert dec==raw, 'mismatch'; " &
    "open('" & pyZPath & "','wb').write(zlib.compress(raw, 9)); print('PY_ZLIB_OK')\""
  let (pyOut, pyCode) = execCmdEx(pyCmd)
  doAssert pyCode == 0 and "PY_ZLIB_OK" in pyOut, "Python zlib interop failed: " & pyOut

  let pyDynStr = readFile(pyZPath)
  var pyDynBytes = newSeq[byte](pyDynStr.len)
  copyMem(addr pyDynBytes[0], unsafeAddr pyDynStr[0], pyDynStr.len)
  let dFromPy = mediaApi.zlibDecompress(pyDynBytes)
  doAssert dFromPy.issues.len == 0 and dFromPy.value == bigRep, "Dynamic Huffman inflate failed!"

  # Corruption & limit negative tests
  var badAdler = zBigRep
  badAdler[^1] = badAdler[^1] xor 0xFF'u8
  assertHasCode(mediaApi.zlibDecompress(badAdler).issues, "IO001", "bad adler32")
  assertHasCode(mediaApi.zlibDecompress(zBigRep[0 ..< 4]).issues, "IO001", "truncated zlib")
  assertHasCode(mediaApi.zlibDecompress(zBigRep, maxOutputBytes = 1000).issues, "CAP001", "maxOutputBytes cap")

  echo "[PASS] CRC-32, Adler-32, pure-Nim LZ77/Fixed-Huffman deflate & Dynamic-Huffman inflate + Python zlib interop"

proc renderTransferFrame(plan: Plan, frameIdx: int): Image =
  let snapRep = samplerApi.sample(plan, Tick(int64(frameIdx) * 1600'i64))
  doAssert snapRep.issues.len == 0
  let imgRep = refApi.draw(snapRep.value, 640'i32, 360'i32)
  doAssert imgRep.issues.len == 0
  imgRep.value

proc testRealTransferFramePngAndCompactSidecars() =
  createDir(TmpMediaDir)
  let shotRep = authorApi.buildShot()
  doAssert shotRep.issues.len == 0
  let planRep = plannerApi.resolve(shotRep.value)
  doAssert planRep.issues.len == 0
  let plan = planRep.value

  let img114 = renderTransferFrame(plan, 114)
  let ppmPath = TmpMediaDir / "f000114.ppm"
  let pngPath = TmpMediaDir / "f000114.png"
  let pngSpacePath = TmpMediaDir / "frame 114 copy.png"
  let idsRawPath = TmpMediaDir / "f000114.ids"
  let idsRlePath = TmpMediaDir / "f000114.ids.rle"
  let depthRawPath = TmpMediaDir / "f000114.depth"
  let depthZPath = TmpMediaDir / "f000114.depth.z"

  doAssert outputApi.save(img114, ppmPath).len == 0
  doAssert mediaApi.savePng(img114, pngPath).len == 0
  doAssert mediaApi.savePng(img114, pngSpacePath).len == 0
  doAssert outputApi.saveIds(img114, idsRawPath).len == 0
  doAssert mediaApi.saveIdsRle(img114, idsRlePath).len == 0
  doAssert outputApi.saveDepth(img114, depthRawPath).len == 0
  doAssert mediaApi.saveDepthZlib(img114, depthZPath).len == 0

  # Verify pure-Nim PNG validation & decoding matches P6 PPM BITWISE IDENTICALLY
  let ppmRep = outputApi.readPpmP6(ppmPath)
  doAssert ppmRep.issues.len == 0
  let pngStr = readFile(pngPath)
  var pngBytes = newSeq[byte](pngStr.len)
  copyMem(addr pngBytes[0], unsafeAddr pngStr[0], pngStr.len)

  let verRep = mediaApi.verifyPngBytes(pngBytes)
  doAssert verRep.issues.len == 0
  doAssert verRep.value.width == 640'i32 and verRep.value.height == 360'i32
  doAssert verRep.value.bitDepth == 8'u8 and verRep.value.colorType == mediaApi.PngColorRgb

  let decRep = mediaApi.decodePngBytes(pngBytes)
  doAssert decRep.issues.len == 0
  doAssert decRep.value.width == 640'i32 and decRep.value.height == 360'i32 and decRep.value.channels == 3'i32
  doAssert decRep.value.pixels.len == ppmRep.value.rgb.len
  doAssert decRep.value.pixels == ppmRep.value.rgb, "PNG decoded pixels differ from PPM!"

  # External decoder interop #1: Python Pillow decodes PNG & compares pixel-for-pixel to PPM
  let pilCmd = "python3 -c \"from PIL import Image; " &
    "a=Image.open('" & pngPath & "'); b=Image.open('" & ppmPath & "'); " &
    "assert a.mode=='RGB' and a.size==(640,360); " &
    "assert a.tobytes()==b.tobytes(), 'PIL pixel mismatch'; " &
    "print('PIL_PNG_EXACT_MATCH')\""
  let (pilOut, pilCode) = execCmdEx(pilCmd)
  doAssert pilCode == 0 and "PIL_PNG_EXACT_MATCH" in pilOut, "Pillow PNG interop failed: " & pilOut

  # External decoder interop #2: ffmpeg decodes PNG to raw rgb24 and matches PPM payload byte-for-byte
  let ffRawPath = TmpMediaDir / "ff_f000114.rgb24"
  let ffCmd = "ffmpeg -v error -y -i " & quoteShell(pngPath) & " -f rawvideo -pix_fmt rgb24 " & quoteShell(ffRawPath)
  let (ffOut, ffCode) = execCmdEx(ffCmd)
  doAssert ffCode == 0, "ffmpeg PNG decode failed: " & ffOut
  let ffRawStr = readFile(ffRawPath)
  doAssert ffRawStr.len == ppmRep.value.rgb.len
  for i in 0 ..< ppmRep.value.rgb.len:
    doAssert uint8(ffRawStr[i]) == ppmRep.value.rgb[i], "ffmpeg decoded byte mismatch at " & $i

  # Verify .ids.rle decodes bitwise-identically to raw .ids
  let rawIdsRep = outputApi.readIds(idsRawPath, 640'i32, 360'i32)
  doAssert rawIdsRep.issues.len == 0
  let rleIdsRep = mediaApi.loadIdsRle(idsRlePath)
  doAssert rleIdsRep.issues.len == 0
  doAssert rleIdsRep.value.width == 640'i32 and rleIdsRep.value.height == 360'i32
  doAssert rleIdsRep.value.labels == rawIdsRep.value

  # Verify .depth.z decodes bitwise-identically (uint32 bit pattern!) to raw .depth
  let rawDepthRep = outputApi.readDepth(depthRawPath, 640'i32, 360'i32)
  doAssert rawDepthRep.issues.len == 0
  let zDepthRep = mediaApi.loadDepthZlib(depthZPath)
  doAssert zDepthRep.issues.len == 0
  doAssert zDepthRep.value.width == 640'i32 and zDepthRep.value.height == 360'i32
  doAssert zDepthRep.value.depthM.len == rawDepthRep.value.len
  for i in 0 ..< rawDepthRep.value.len:
    doAssert cast[uint32](zDepthRep.value.depthM[i]) == cast[uint32](rawDepthRep.value[i]),
      "depth.z bitwise mismatch at pixel " & $i

  # Measure and enforce compression ratios on transfer frame 114
  let ppmBytes = getFileSize(ppmPath)
  let pngSize = getFileSize(pngPath)
  let idsRawSize = getFileSize(idsRawPath)
  let idsRleSize = getFileSize(idsRlePath)
  let depthRawSize = getFileSize(depthRawPath)
  let depthZSize = getFileSize(depthZPath)

  let pngRatio = float64(ppmBytes) / float64(pngSize)
  let idsRatio = float64(idsRawSize) / float64(idsRleSize)
  let depthRatio = float64(depthRawSize) / float64(depthZSize)
  let rawTotal = ppmBytes + idsRawSize + depthRawSize
  let compactTotal = pngSize + idsRleSize + depthZSize
  let totalRatio = float64(rawTotal) / float64(compactTotal)

  echo fmt"[METRIC] Transfer f000114 (640x360): PPM={ppmBytes}B -> PNG={pngSize}B ({pngRatio:.1f}x)"
  echo fmt"[METRIC] Transfer f000114 (640x360): IDS={idsRawSize}B -> IDS.RLE={idsRleSize}B ({idsRatio:.1f}x)"
  echo fmt"[METRIC] Transfer f000114 (640x360): DEPTH={depthRawSize}B -> DEPTH.Z={depthZSize}B ({depthRatio:.1f}x)"
  echo fmt"[METRIC] Transfer f000114 bundle: {rawTotal}B -> {compactTotal}B ({totalRatio:.1f}x; ~{float64(compactTotal) * 240.0 / (1024.0 * 1024.0):.1f} MiB vs ~{float64(rawTotal) * 240.0 / (1024.0 * 1024.0):.1f} MiB for 240 frames)"

  doAssert pngRatio >= 10.0, "PNG compression ratio below 10x: " & $pngRatio
  doAssert idsRatio >= 50.0, "IDS.RLE compression ratio below 50x: " & $idsRatio
  doAssert depthRatio >= 5.0, "DEPTH.Z compression ratio below 5x: " & $depthRatio

  echo "[PASS] real transfer f000114 PNG/PPM bitwise match (Nim + Pillow + ffmpeg) & compact sidecars"

proc testPngEdgeCasesAndNegatives() =
  # Non-square RGBA synthetic image with smooth gradients + checkerboard exercising all filters
  let w = 37'i32
  let h = 29'i32
  var img = Image(
    width: w, height: h,
    rgba: newSeq[Vec4](int(w * h)),
    depthM: newSeq[float32](int(w * h)),
    labels: newSeq[uint32](int(w * h)),
  )
  for y in 0 ..< int(h):
    for x in 0 ..< int(w):
      let idx = y * int(w) + x
      let r = float32(x) / float32(w - 1)
      let g = float32(y) / float32(h - 1)
      let b = if ((x xor y) and 1) == 0: 0.002'f32 else: 0.75'f32
      let a = float32((x + y) mod 5) / 4.0'f32
      img.rgba[idx] = [r, g, b, a]

  let rgbaPath = TmpMediaDir / "gradient_rgba.png"
  doAssert mediaApi.savePngRgba(img, rgbaPath).len == 0
  let rgbaRep = mediaApi.encodePngRgba(img)
  doAssert rgbaRep.issues.len == 0
  let decRgba = mediaApi.decodePngBytes(rgbaRep.value)
  doAssert decRgba.issues.len == 0 and decRgba.value.channels == 4'i32
  for i in 0 ..< int(w * h):
    doAssert decRgba.value.pixels[i * 4] == outputApi.linearToSrgbByte(img.rgba[i][0])
    doAssert decRgba.value.pixels[i * 4 + 1] == outputApi.linearToSrgbByte(img.rgba[i][1])
    doAssert decRgba.value.pixels[i * 4 + 2] == outputApi.linearToSrgbByte(img.rgba[i][2])

  let pilRgba = execCmdEx("python3 -c \"from PIL import Image; im=Image.open('" & rgbaPath & "'); assert im.mode=='RGBA' and im.size==(37,29); print('RGBA_OK')\"")
  doAssert pilRgba.exitCode == 0 and "RGBA_OK" in pilRgba.output

  # Negative PNG validation tests
  var badSig = rgbaRep.value
  badSig[0] = 0'u8
  assertHasCode(mediaApi.verifyPngBytes(badSig).issues, "IO001", "bad PNG signature")

  var badCrc = rgbaRep.value
  badCrc[16] = badCrc[16] xor 0x01'u8
  assertHasCode(mediaApi.verifyPngBytes(badCrc).issues, "IO001", "bad PNG CRC-32")

  var trailing = rgbaRep.value
  trailing.add(0xAA'u8)
  assertHasCode(mediaApi.verifyPngBytes(trailing).issues, "IO001", "trailing PNG byte")

  # Negative image / path tests
  var badDims = Image(width: 0, height: 10, rgba: @[])
  assertHasCode(mediaApi.savePng(badDims, TmpMediaDir / "bad.png"), "IO001", "zero width")
  var hugeDims = Image(width: 5000, height: 5000, rgba: @[])
  assertHasCode(mediaApi.savePng(hugeDims, TmpMediaDir / "huge.png"), "CAP001", "oversized dims")
  var nanImg = img
  nanImg.rgba[5][1] = float32(NaN)
  assertHasCode(mediaApi.savePng(nanImg, TmpMediaDir / "nan.png"), "NUM001", "NaN RGBA")
  assertHasCode(mediaApi.savePng(img, "/nonexistent_dir_g5_media/out.png"), "IO001", "missing dir")

  echo "[PASS] PNG RGBA, non-square filter coverage, and IO001/CAP001/NUM001 negative tests"

proc testContactSheetFontAndZoomInset() =
  let shotRep = authorApi.buildShot()
  doAssert shotRep.issues.len == 0
  let plan = plannerApi.resolve(shotRep.value).value

  let keyframes = [
    (0,   "f0000 start"),
    (36,  "f0036 contact"),
    (42,  "f0042 lock"),
    (59,  "f0059 lift_mid"),
    (114, "f0114 cross-mid"),
    (169, "f0169 desc (50%)"),
    (190, "f0190 release"),
    (239, "f0239 park:end."),
  ]
  var tiles: seq[tuple[label: string, image: Image]] = @[]
  var frame42Img: Image
  for (f, lbl) in keyframes:
    let im = renderTransferFrame(plan, f)
    if f == 42: frame42Img = im
    tiles.add((lbl, im))

  let sheetRep = mediaApi.buildContactSheet(tiles, cols = 4'i32, tileWidth = 320'i32, tileHeight = 180'i32, padPx = 4'i32)
  doAssert sheetRep.issues.len == 0
  let sheet = sheetRep.value
  # Expected dimensions: 4*320 + 5*4 = 1300, 2*180 + 3*4 = 372
  doAssert sheet.width == 1300'i32 and sheet.height == 372'i32
  doAssert sheet.rgba.len == 1300 * 372

  # Verify every character in A-Z, a-z, 0-9, :-./()_ has non-zero bitmap glyph
  for ch in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789:-./()_+=#,%":
    let g = mediaApi.glyph5x7(ch)
    var bitsOr = 0'u8
    for row in g: bitsOr = bitsOr or row
    doAssert bitsOr != 0'u8, "empty glyph for char: " & $ch

  # Verify bright foreground text badge pixels were drawn inside top-left of tile 0
  var brightCount = 0
  for y in 7 ..< 24:
    for x in 7 ..< 80:
      let px = sheet.rgba[y * int(sheet.width) + x]
      if px[0] > 0.9'f32 and px[1] > 0.9'f32 and px[2] > 0.9'f32:
        inc brightCount
  doAssert brightCount > 40, "expected crisp bitmap text pixels in tile 0 badge, got " & $brightCount

  let sheetPngPath = TmpMediaDir / "contact_sheet_transfer.png"
  doAssert mediaApi.savePng(sheet, sheetPngPath).len == 0
  let pilSheet = execCmdEx("python3 -c \"from PIL import Image; im=Image.open('" & sheetPngPath & "'); assert im.mode=='RGB' and im.size==(1300,372); print('SHEET_OK')\"")
  doAssert pilSheet.exitCode == 0 and "SHEET_OK" in pilSheet.output

  # Zoom inset test (4x nearest-neighbor magnification)
  let zoomRep = mediaApi.buildZoomInset(frame42Img, cropX = 180, cropY = 120, cropW = 80, cropH = 60, scale = 4)
  doAssert zoomRep.issues.len == 0
  let zoom = zoomRep.value
  doAssert zoom.width == 320'i32 and zoom.height == 240'i32
  # Verify exact nearest-neighbor replication of rgba, depthM, and labels
  for cy in 0 ..< 60:
    for cx in 0 ..< 80:
      let srcIdx = (120 + cy) * 640 + (180 + cx)
      for sy in 0 ..< 4:
        for sx in 0 ..< 4:
          let dstIdx = (cy * 4 + sy) * 320 + (cx * 4 + sx)
          doAssert zoom.rgba[dstIdx] == frame42Img.rgba[srcIdx]
          doAssert zoom.depthM[dstIdx] == frame42Img.depthM[srcIdx]
          doAssert zoom.labels[dstIdx] == frame42Img.labels[srcIdx]

  let zoomPngPath = TmpMediaDir / "zoom_inset_f0042.png"
  doAssert mediaApi.savePng(zoom, zoomPngPath).len == 0
  let pilZoom = execCmdEx("python3 -c \"from PIL import Image; im=Image.open('" & zoomPngPath & "'); assert im.size==(320,240); print('ZOOM_OK')\"")
  doAssert pilZoom.exitCode == 0 and "ZOOM_OK" in pilZoom.output

  # Negative sheet/zoom tests
  var emptyTiles: seq[tuple[label: string, image: Image]] = @[]
  assertHasCode(mediaApi.buildContactSheet(emptyTiles, 2, 64, 64).issues, "IO001", "empty tiles")
  assertHasCode(mediaApi.buildContactSheet(tiles, 0, 64, 64).issues, "IO001", "zero cols")
  assertHasCode(mediaApi.buildContactSheet(tiles, 4, 4000, 4000).issues, "CAP001", "oversized sheet")
  assertHasCode(mediaApi.buildZoomInset(frame42Img, 600, 300, 100, 100, 2).issues, "IO001", "out of bounds crop")
  assertHasCode(mediaApi.buildZoomInset(frame42Img, 0, 0, 640, 360, 10).issues, "CAP001", "oversized zoom")

  echo "[PASS] native Nim contact sheet (1300x372, 5x7 bitmap badges), 4x zoom inset & negative tests"

proc testCompactSidecarEdgeCasesAndNegatives() =
  # Arbitrary uint32 labels including LEB128 boundaries and high(uint32)
  let specialLabels: seq[uint32] = @[
    0'u32, 0'u32, 1'u32, 127'u32, 128'u32, 128'u32, 128'u32,
    16383'u32, 16384'u32, 0x00FF_FFFF'u32, high(uint32), high(uint32)
  ]
  let encIds = mediaApi.encodeIdsRle(4'i32, 3'i32, specialLabels)
  doAssert encIds.issues.len == 0
  let decIds = mediaApi.decodeIdsRle(encIds.value)
  doAssert decIds.issues.len == 0 and decIds.value.labels == specialLabels

  # Corrupt .ids.rle checks
  var badIdsCrc = encIds.value
  badIdsCrc[20] = badIdsCrc[20] xor 0xFF'u8
  assertHasCode(mediaApi.decodeIdsRle(badIdsCrc).issues, "IO001", "corrupt ids.rle CRC")
  var badIdsMagic = encIds.value
  badIdsMagic[0] = byte('X')
  assertHasCode(mediaApi.decodeIdsRle(badIdsMagic).issues, "IO001", "bad ids.rle magic")

  # Special IEEE float32 bit patterns for .depth.z
  let specialDepths: seq[float32] = @[
    0.0'f32, 0.0'f32, 1e-30'f32, 0.1'f32, 0.10000001'f32,
    3.1415927'f32, 8.712345'f32, 40.0'f32, 1e30'f32, 0.0'f32, 12.5'f32, 12.5'f32
  ]
  let encDep = mediaApi.encodeDepthZlib(4'i32, 3'i32, specialDepths)
  doAssert encDep.issues.len == 0
  let decDep = mediaApi.decodeDepthZlib(encDep.value)
  doAssert decDep.issues.len == 0
  for i in 0 ..< specialDepths.len:
    doAssert cast[uint32](decDep.value.depthM[i]) == cast[uint32](specialDepths[i])

  # Corrupt & negative .depth.z checks
  var badDepCrc = encDep.value
  badDepCrc[22] = badDepCrc[22] xor 0xFF'u8
  assertHasCode(mediaApi.decodeDepthZlib(badDepCrc).issues, "IO001", "corrupt depth.z CRC")
  assertHasCode(mediaApi.encodeDepthZlib(2'i32, 1'i32, @[-0.1'f32, 1.0'f32]).issues, "NUM001", "negative depth")
  assertHasCode(mediaApi.encodeDepthZlib(2'i32, 1'i32, @[float32(NaN), 1.0'f32]).issues, "NUM001", "NaN depth")
  assertHasCode(mediaApi.loadIdsRle("/nonexistent_g5_media/missing.ids.rle").issues, "IO001", "missing ids.rle")
  assertHasCode(mediaApi.loadDepthZlib("/nonexistent_g5_media/missing.depth.z").issues, "IO001", "missing depth.z")

  echo "[PASS] compact sidecar LEB128/float32 bit-exact edge cases & corruption rejections"

when isMainModule:
  testChecksumsAndZlib()
  testRealTransferFramePngAndCompactSidecars()
  testPngEdgeCasesAndNegatives()
  testContactSheetFontAndZoomInset()
  testCompactSidecarEdgeCasesAndNegatives()
  echo "ALL MEDIA (G5-OUT) TESTS PASSED"
