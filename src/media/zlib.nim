## Pure-Nim stdlib RFC 1950 (zlib), RFC 1951 (DEFLATE), IEEE CRC-32, and Adler-32.
## Zero external dependencies, zero mutable globals.

import ../../contracts/v1

const
  DefaultMaxDecompressBytes* = 128 * 1024 * 1024 ## 128 MiB safety cap
  WinSize = 32768
  WinMask = WinSize - 1
  HashBits = 15
  HashSize = 1 shl HashBits
  HashMask = HashSize - 1
  MinMatch = 3
  MaxMatch = 258
  MaxChain = 32

  LenBases: array[29, int] = [
    3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
    35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258
  ]
  LenExtra: array[29, int] = [
    0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
    3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0
  ]
  DistBases: array[30, int] = [
    1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
    257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145,
    8193, 12289, 16385, 24577
  ]
  DistExtra: array[30, int] = [
    0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
    7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13
  ]
  CodeLenOrder: array[19, int] = [
    16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15
  ]

const Crc32Table: array[256, uint32] = block:
  var tbl: array[256, uint32]
  for n in 0 .. 255:
    var c = uint32(n)
    for k in 0 .. 7:
      if (c and 1'u32) != 0'u32:
        c = 0xEDB88320'u32 xor (c shr 1)
      else:
        c = c shr 1
    tbl[n] = c
  tbl

func makeZlibIssue(code, message, hint: string): Issue {.inline.} =
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: "export",
    severity: Severity.error,
    subject: Id(""),
    source: Span(path: "", line: 0'i32, column: 0'i32),
    tick: Tick(-1'i64),
  )

# ---------------------------------------------------------------------------
# Checksums: IEEE 802.3 CRC-32 & RFC 1950 Adler-32
# ---------------------------------------------------------------------------

func crc32Update*(crc: uint32, data: openArray[byte]): uint32 =
  var c = not crc
  for b in data:
    c = Crc32Table[int((c xor uint32(b)) and 0xFF'u32)] xor (c shr 8)
  not c

func crc32*(data: openArray[byte]): uint32 {.inline.} =
  crc32Update(0'u32, data)

func adler32*(data: openArray[byte]): uint32 =
  const ModAdler = 65521'u32
  var s1 = 1'u32
  var s2 = 0'u32
  var i = 0
  let n = data.len
  while i < n:
    let chunkEnd = min(i + 5552, n)
    while i < chunkEnd:
      s1 += uint32(data[i])
      s2 += s1
      inc i
    s1 = s1 mod ModAdler
    s2 = s2 mod ModAdler
  (s2 shl 16) or s1

# ---------------------------------------------------------------------------
# Bit writer (LSB-first) & Fixed Huffman emitter (RFC 1951)
# ---------------------------------------------------------------------------

type
  BitWriter = object
    buf: seq[byte]
    bitBuf: uint64
    bitCount: int

proc putBits(w: var BitWriter, val: uint32, count: int) {.inline.} =
  w.bitBuf = w.bitBuf or (uint64(val) shl w.bitCount)
  w.bitCount += count
  while w.bitCount >= 8:
    w.buf.add(byte(w.bitBuf and 0xFF'u64))
    w.bitBuf = w.bitBuf shr 8
    w.bitCount -= 8

proc putHuffCode(w: var BitWriter, code: uint32, bits: int) {.inline.} =
  # RFC 1951 Huffman codes are written MSB-first into the LSB-first stream.
  var rev = 0'u32
  var c = code
  for i in 0 ..< bits:
    rev = (rev shl 1) or (c and 1'u32)
    c = c shr 1
  w.putBits(rev, bits)

proc flushBits(w: var BitWriter) {.inline.} =
  if w.bitCount > 0:
    w.buf.add(byte(w.bitBuf and 0xFF'u64))
    w.bitBuf = 0'u64
    w.bitCount = 0

proc emitFixedLitLen(w: var BitWriter, sym: int) {.inline.} =
  if sym <= 143:
    w.putHuffCode(uint32(0x30 + sym), 8)
  elif sym <= 255:
    w.putHuffCode(uint32(0x190 + (sym - 144)), 9)
  elif sym <= 279:
    w.putHuffCode(uint32(sym - 256), 7)
  else:
    w.putHuffCode(uint32(0xC0 + (sym - 280)), 8)

proc emitFixedMatch(w: var BitWriter, matchLen, dist: int) {.inline.} =
  # Find length symbol 257..285
  var lIdx = 28
  if matchLen < 258:
    for i in 0 .. 27:
      if matchLen < LenBases[i + 1]:
        lIdx = i
        break
  w.emitFixedLitLen(257 + lIdx)
  let lExtra = LenExtra[lIdx]
  if lExtra > 0:
    w.putBits(uint32(matchLen - LenBases[lIdx]), lExtra)

  # Find distance symbol 0..29
  var dIdx = 29
  for i in 0 .. 28:
    if dist < DistBases[i + 1]:
      dIdx = i
      break
  w.putHuffCode(uint32(dIdx), 5)
  let dExtra = DistExtra[dIdx]
  if dExtra > 0:
    w.putBits(uint32(dist - DistBases[dIdx]), dExtra)

func hash3(data: openArray[byte], pos: int): int {.inline.} =
  int(((uint32(data[pos]) shl 10) xor (uint32(data[pos + 1]) shl 5) xor uint32(data[pos + 2])) and HashMask)

proc deflateStored(data: openArray[byte]): seq[byte] =
  let n = data.len
  if n == 0:
    return @[0x01'u8, 0x00'u8, 0x00'u8, 0xFF'u8, 0xFF'u8]
  let blockCount = (n + 65534) div 65535
  result = newSeqOfCap[byte](n + blockCount * 5)
  var pos = 0
  while pos < n:
    let chunk = min(65535, n - pos)
    let isLast = (pos + chunk == n)
    result.add(if isLast: 0x01'u8 else: 0x00'u8)
    let len16 = uint16(chunk)
    let nlen16 = not len16
    result.add(byte(len16 and 0xFF'u16))
    result.add(byte((len16 shr 8) and 0xFF'u16))
    result.add(byte(nlen16 and 0xFF'u16))
    result.add(byte((nlen16 shr 8) and 0xFF'u16))
    for i in 0 ..< chunk:
      result.add(data[pos + i])
    pos += chunk

proc deflateCompress*(data: openArray[byte]): seq[byte] =
  ## Pure-Nim RFC 1951 DEFLATE compressor using 32 KiB LZ77 hash chains +
  ## Fixed Huffman coding (falling back to stored blocks if incompressible).
  let n = data.len
  if n == 0:
    var w = BitWriter(buf: newSeqOfCap[byte](4))
    w.putBits(1'u32, 1) # BFINAL = 1
    w.putBits(1'u32, 2) # BTYPE = 01 (fixed Huffman)
    w.emitFixedLitLen(256) # EOB
    w.flushBits()
    return w.buf

  var w = BitWriter(buf: newSeqOfCap[byte](max(64, n div 4)))
  w.putBits(1'u32, 1) # BFINAL = 1
  w.putBits(1'u32, 2) # BTYPE = 01 (fixed Huffman)

  var head = newSeq[int32](HashSize)
  var prev = newSeq[int32](WinSize)
  for i in 0 ..< HashSize: head[i] = -1'i32
  for i in 0 ..< WinSize: prev[i] = -1'i32

  var pos = 0
  while pos < n:
    var bestLen = 0
    var bestDist = 0

    if pos + MinMatch <= n:
      let maxLen = min(MaxMatch, n - pos)
      let b0 = data[pos]
      let b1 = data[pos + 1]
      let b2 = data[pos + 2]

      # Fast RLE check at dist = 1 so flat runs never degrade to short stale matches
      if pos > 0 and data[pos - 1] == b0 and b1 == b0 and b2 == b0:
        var rle = MinMatch
        while rle < maxLen and data[pos + rle] == b0:
          inc rle
        bestLen = rle
        bestDist = 1

      let h = hash3(data, pos)
      var cand = int(head[h])
      # Only record run starts / non-constant triples so long runs never flood the hash chain
      let isMidConstantRun = (pos > 0 and data[pos - 1] == b0 and b1 == b0 and b2 == b0)
      if not isMidConstantRun:
        prev[pos and WinMask] = head[h]
        head[h] = int32(pos)

      var chain = 0
      while bestLen < maxLen and cand >= 0 and chain < MaxChain:
        let dist = pos - cand
        if dist <= 0 or dist > WinSize:
          break
        if data[cand] == b0 and data[cand + 1] == b1 and data[cand + 2] == b2:
          if bestLen < MinMatch or data[cand + bestLen] == data[pos + bestLen]:
            var l = MinMatch
            while l < maxLen and data[cand + l] == data[pos + l]:
              inc l
            if l > bestLen:
              bestLen = l
              bestDist = dist
              if bestLen == maxLen:
                break
        let nextCand = int(prev[cand and WinMask])
        if nextCand >= cand:
          break
        cand = nextCand
        inc chain

    if bestLen >= MinMatch:
      w.emitFixedMatch(bestLen, bestDist)
      # Insert non-constant intermediate triples into hash chain (skipping middle of flat runs)
      let insertLimit = min(pos + bestLen, n - MinMatch + 1)
      let stepLimit = min(pos + 64, insertLimit)
      for k in (pos + 1) ..< stepLimit:
        let kb0 = data[k]
        if data[k - 1] == kb0 and data[k + 1] == kb0 and data[k + 2] == kb0:
          continue
        let hk = hash3(data, k)
        prev[k and WinMask] = head[hk]
        head[hk] = int32(k)
      pos += bestLen
    else:
      w.emitFixedLitLen(int(data[pos]))
      inc pos

  w.emitFixedLitLen(256) # End of block
  w.flushBits()

  let storedBound = n + ((n + 65534) div 65535) * 5
  if w.buf.len > storedBound:
    return deflateStored(data)
  w.buf

proc zlibCompress*(data: openArray[byte]): seq[byte] =
  ## Wraps DEFLATE payload in a standard RFC 1950 zlib header + Adler-32 trailer.
  let deflated = deflateCompress(data)
  let adler = adler32(data)
  result = newSeqOfCap[byte](2 + deflated.len + 4)
  result.add(0x78'u8) # CMF: deflate, 32K window
  result.add(0x01'u8) # FLG: no dict, check bits (0x7801 mod 31 == 0)
  for b in deflated:
    result.add(b)
  result.add(byte((adler shr 24) and 0xFF'u32))
  result.add(byte((adler shr 16) and 0xFF'u32))
  result.add(byte((adler shr 8) and 0xFF'u32))
  result.add(byte(adler and 0xFF'u32))

# ---------------------------------------------------------------------------
# Bit reader & Canonical Huffman decoder (RFC 1951: stored, fixed, dynamic)
# ---------------------------------------------------------------------------

type
  BitReader = object
    pos: int
    bitBuf: uint64
    bitCount: int

  HuffTree = object
    counts: array[16, int]
    symbols: seq[uint16]

proc ensureBits(r: var BitReader, data: openArray[byte], need: int): bool {.inline.} =
  while r.bitCount < need:
    if r.pos >= data.len:
      return false
    r.bitBuf = r.bitBuf or (uint64(data[r.pos]) shl r.bitCount)
    inc r.pos
    r.bitCount += 8
  true

proc readBits(r: var BitReader, data: openArray[byte], count: int, outVal: var uint32): bool {.inline.} =
  if count == 0:
    outVal = 0'u32
    return true
  if not r.ensureBits(data, count):
    return false
  let mask = (1'u64 shl count) - 1'u64
  outVal = uint32(r.bitBuf and mask)
  r.bitBuf = r.bitBuf shr count
  r.bitCount -= count
  true

proc alignByte(r: var BitReader) {.inline.} =
  let drop = r.bitCount and 7
  if drop > 0:
    r.bitBuf = r.bitBuf shr drop
    r.bitCount -= drop

proc readAlignedByte(r: var BitReader, data: openArray[byte], outByte: var byte): bool {.inline.} =
  if r.bitCount >= 8:
    outByte = byte(r.bitBuf and 0xFF'u64)
    r.bitBuf = r.bitBuf shr 8
    r.bitCount -= 8
    return true
  if r.pos >= data.len:
    return false
  outByte = data[r.pos]
  inc r.pos
  true

proc buildHuffTree(lengths: openArray[int], tree: var HuffTree): bool =
  for i in 0 .. 15:
    tree.counts[i] = 0
  var total = 0
  for l in lengths:
    if l < 0 or l > 15:
      return false
    if l > 0:
      inc tree.counts[l]
      inc total
  # Check oversubscription (allow single-symbol degenerate tree too)
  var left = 1
  for bits in 1 .. 15:
    left = left shl 1
    left -= tree.counts[bits]
    if left < 0:
      return false
  var offsets: array[16, int]
  var off = 0
  for bits in 1 .. 15:
    offsets[bits] = off
    off += tree.counts[bits]
  tree.symbols = newSeq[uint16](total)
  for sym, l in lengths:
    if l > 0:
      tree.symbols[offsets[l]] = uint16(sym)
      inc offsets[l]
  true

proc decodeSym(r: var BitReader, data: openArray[byte], tree: HuffTree, sym: var int): bool =
  var code = 0
  var first = 0
  var index = 0
  for bits in 1 .. 15:
    var b: uint32
    if not r.readBits(data, 1, b):
      return false
    code = (code shl 1) or int(b)
    let count = tree.counts[bits]
    if code - count < first:
      sym = int(tree.symbols[index + (code - first)])
      return true
    index += count
    first = (first + count) shl 1
  false

proc buildFixedTrees(litTree, distTree: var HuffTree) =
  var litLens: array[288, int]
  for i in 0 .. 143: litLens[i] = 8
  for i in 144 .. 255: litLens[i] = 9
  for i in 256 .. 279: litLens[i] = 7
  for i in 280 .. 287: litLens[i] = 8
  discard buildHuffTree(litLens, litTree)

  var distLens: array[32, int]
  for i in 0 .. 31: distLens[i] = 5
  discard buildHuffTree(distLens, distTree)

proc deflateDecompress*(
    data: openArray[byte],
    maxOutputBytes: int = DefaultMaxDecompressBytes
): Report[seq[byte]] =
  ## Pure-Nim RFC 1951 DEFLATE decompressor supporting stored, fixed, and dynamic blocks.
  var r = BitReader(pos: 0, bitBuf: 0'u64, bitCount: 0)
  var output = newSeqOfCap[byte](min(maxOutputBytes, max(64, data.len * 4)))

  var fixedBuilt = false
  var fixedLit, fixedDist: HuffTree

  while true:
    var bfinal, btype: uint32
    if not r.readBits(data, 1, bfinal) or not r.readBits(data, 2, btype):
      return Report[seq[byte]](issues: @[makeZlibIssue(
        "IO001", "Unexpected end of DEFLATE stream while reading block header.",
        "Ensure the compressed stream is complete and unmodified."
      )])

    if btype == 0'u32:
      # Stored block
      r.alignByte()
      var b0, b1, b2, b3: byte
      if not r.readAlignedByte(data, b0) or not r.readAlignedByte(data, b1) or
         not r.readAlignedByte(data, b2) or not r.readAlignedByte(data, b3):
        return Report[seq[byte]](issues: @[makeZlibIssue(
          "IO001", "Truncated DEFLATE stored block header.",
          "Ensure the compressed stream is complete."
        )])
      let blkLen = int(uint16(b0) or (uint16(b1) shl 8))
      let blkNlen = uint16(b2) or (uint16(b3) shl 8)
      if uint16(blkLen) != (not blkNlen):
        return Report[seq[byte]](issues: @[makeZlibIssue(
          "IO001", "Corrupt DEFLATE stored block LEN/NLEN mismatch.",
          "Verify the compressed data integrity."
        )])
      if output.len + blkLen > maxOutputBytes:
        return Report[seq[byte]](issues: @[makeZlibIssue(
          "CAP001", "Decompressed DEFLATE payload exceeds maxOutputBytes limit.",
          "Increase maxOutputBytes or inspect the input stream."
        )])
      for i in 0 ..< blkLen:
        var bx: byte
        if not r.readAlignedByte(data, bx):
          return Report[seq[byte]](issues: @[makeZlibIssue(
            "IO001", "Truncated DEFLATE stored block payload.",
            "Ensure the compressed stream is complete."
          )])
        output.add(bx)
    elif btype == 1'u32 or btype == 2'u32:
      var litTree, distTree: HuffTree
      if btype == 1'u32:
        if not fixedBuilt:
          buildFixedTrees(fixedLit, fixedDist)
          fixedBuilt = true
        litTree = fixedLit
        distTree = fixedDist
      else:
        var hlitU, hdistU, hclenU: uint32
        if not r.readBits(data, 5, hlitU) or not r.readBits(data, 5, hdistU) or not r.readBits(data, 4, hclenU):
          return Report[seq[byte]](issues: @[makeZlibIssue(
            "IO001", "Truncated DEFLATE dynamic Huffman header.",
            "Ensure the compressed stream is complete."
          )])
        let hlit = int(hlitU) + 257
        let hdist = int(hdistU) + 1
        let hclen = int(hclenU) + 4
        if hlit > 286 or hdist > 30:
          return Report[seq[byte]](issues: @[makeZlibIssue(
            "IO001", "Invalid DEFLATE dynamic Huffman symbol counts.",
            "Verify the compressed stream is valid RFC 1951."
          )])
        var clLens: array[19, int]
        for i in 0 ..< hclen:
          var v: uint32
          if not r.readBits(data, 3, v):
            return Report[seq[byte]](issues: @[makeZlibIssue(
              "IO001", "Truncated DEFLATE code-length alphabet.",
              "Ensure the compressed stream is complete."
            )])
          clLens[CodeLenOrder[i]] = int(v)
        var clTree: HuffTree
        if not buildHuffTree(clLens, clTree):
          return Report[seq[byte]](issues: @[makeZlibIssue(
            "IO001", "Invalid DEFLATE code-length Huffman tree.",
            "Verify the compressed stream integrity."
          )])
        var allLens = newSeq[int](hlit + hdist)
        var idx = 0
        while idx < hlit + hdist:
          var sym: int
          if not r.decodeSym(data, clTree, sym):
            return Report[seq[byte]](issues: @[makeZlibIssue(
              "IO001", "Failed decoding DEFLATE dynamic code lengths.",
              "Verify the compressed stream integrity."
            )])
          if sym < 16:
            allLens[idx] = sym
            inc idx
          elif sym == 16:
            if idx == 0:
              return Report[seq[byte]](issues: @[makeZlibIssue(
                "IO001", "Invalid DEFLATE repeat-previous code length at index 0.",
                "Verify the compressed stream integrity."
              )])
            var extra: uint32
            if not r.readBits(data, 2, extra):
              return Report[seq[byte]](issues: @[makeZlibIssue(
                "IO001", "Truncated DEFLATE code-length repeat count.",
                "Ensure the compressed stream is complete."
              )])
            let rep = 3 + int(extra)
            let prevVal = allLens[idx - 1]
            if idx + rep > hlit + hdist:
              return Report[seq[byte]](issues: @[makeZlibIssue(
                "IO001", "DEFLATE code-length repeat overflows table.",
                "Verify the compressed stream integrity."
              )])
            for _ in 0 ..< rep:
              allLens[idx] = prevVal
              inc idx
          elif sym == 17:
            var extra: uint32
            if not r.readBits(data, 3, extra):
              return Report[seq[byte]](issues: @[makeZlibIssue(
                "IO001", "Truncated DEFLATE zero-repeat count (17).",
                "Ensure the compressed stream is complete."
              )])
            let rep = 3 + int(extra)
            if idx + rep > hlit + hdist:
              return Report[seq[byte]](issues: @[makeZlibIssue(
                "IO001", "DEFLATE zero-repeat (17) overflows table.",
                "Verify the compressed stream integrity."
              )])
            idx += rep
          elif sym == 18:
            var extra: uint32
            if not r.readBits(data, 7, extra):
              return Report[seq[byte]](issues: @[makeZlibIssue(
                "IO001", "Truncated DEFLATE zero-repeat count (18).",
                "Ensure the compressed stream is complete."
              )])
            let rep = 11 + int(extra)
            if idx + rep > hlit + hdist:
              return Report[seq[byte]](issues: @[makeZlibIssue(
                "IO001", "DEFLATE zero-repeat (18) overflows table.",
                "Verify the compressed stream integrity."
              )])
            idx += rep
          else:
            return Report[seq[byte]](issues: @[makeZlibIssue(
              "IO001", "Invalid DEFLATE code-length symbol " & $sym & ".",
              "Verify the compressed stream integrity."
            )])
        if not buildHuffTree(allLens.toOpenArray(0, hlit - 1), litTree) or
           not buildHuffTree(allLens.toOpenArray(hlit, hlit + hdist - 1), distTree):
          return Report[seq[byte]](issues: @[makeZlibIssue(
            "IO001", "Invalid DEFLATE dynamic lit/dist Huffman trees.",
            "Verify the compressed stream integrity."
          )])

      while true:
        var sym: int
        if not r.decodeSym(data, litTree, sym):
          return Report[seq[byte]](issues: @[makeZlibIssue(
            "IO001", "Failed decoding DEFLATE literal/length symbol.",
            "Verify the compressed stream integrity."
          )])
        if sym < 256:
          if output.len >= maxOutputBytes:
            return Report[seq[byte]](issues: @[makeZlibIssue(
              "CAP001", "Decompressed DEFLATE payload exceeds maxOutputBytes limit.",
              "Increase maxOutputBytes or inspect the input stream."
            )])
          output.add(byte(sym))
        elif sym == 256:
          break
        elif sym <= 285:
          let lIdx = sym - 257
          var lExtraVal: uint32
          if not r.readBits(data, LenExtra[lIdx], lExtraVal):
            return Report[seq[byte]](issues: @[makeZlibIssue(
              "IO001", "Truncated DEFLATE length extra bits.",
              "Ensure the compressed stream is complete."
            )])
          let matchLen = LenBases[lIdx] + int(lExtraVal)

          var dSym: int
          if not r.decodeSym(data, distTree, dSym) or dSym < 0 or dSym >= 30:
            return Report[seq[byte]](issues: @[makeZlibIssue(
              "IO001", "Invalid DEFLATE distance symbol.",
              "Verify the compressed stream integrity."
            )])
          var dExtraVal: uint32
          if not r.readBits(data, DistExtra[dSym], dExtraVal):
            return Report[seq[byte]](issues: @[makeZlibIssue(
              "IO001", "Truncated DEFLATE distance extra bits.",
              "Ensure the compressed stream is complete."
            )])
          let dist = DistBases[dSym] + int(dExtraVal)
          if dist <= 0 or dist > output.len:
            return Report[seq[byte]](issues: @[makeZlibIssue(
              "IO001", "DEFLATE back-reference distance " & $dist & " exceeds output size " & $output.len & ".",
              "Verify the compressed stream integrity."
            )])
          if output.len + matchLen > maxOutputBytes:
            return Report[seq[byte]](issues: @[makeZlibIssue(
              "CAP001", "Decompressed DEFLATE payload exceeds maxOutputBytes limit.",
              "Increase maxOutputBytes or inspect the input stream."
            )])
          for _ in 0 ..< matchLen:
            let b = output[output.len - dist]
            output.add(b)
        else:
          return Report[seq[byte]](issues: @[makeZlibIssue(
            "IO001", "Invalid DEFLATE symbol " & $sym & ".",
            "Verify the compressed stream integrity."
          )])
    else:
      return Report[seq[byte]](issues: @[makeZlibIssue(
        "IO001", "Invalid DEFLATE block type 3.",
        "Verify the compressed stream integrity."
      )])

    if bfinal == 1'u32:
      break

  Report[seq[byte]](value: output, issues: @[])

proc zlibDecompress*(
    data: openArray[byte],
    maxOutputBytes: int = DefaultMaxDecompressBytes
): Report[seq[byte]] =
  ## Validates RFC 1950 zlib header and Adler-32 trailer and inflates payload.
  if data.len < 6:
    return Report[seq[byte]](issues: @[makeZlibIssue(
      "IO001", "Zlib stream too short (" & $data.len & " bytes; minimum 6).",
      "Provide a valid RFC 1950 zlib byte stream."
    )])
  let cmf = uint32(data[0])
  let flg = uint32(data[1])
  if (cmf and 0x0F'u32) != 8'u32:
    return Report[seq[byte]](issues: @[makeZlibIssue(
      "IO001", "Unsupported zlib compression method " & $(cmf and 0x0F'u32) & " (expected 8).",
      "Provide a DEFLATE-compressed zlib stream."
    )])
  if ((cmf shl 8) or flg) mod 31'u32 != 0'u32:
    return Report[seq[byte]](issues: @[makeZlibIssue(
      "IO001", "Invalid zlib header FCHECK checksum.",
      "Verify the zlib stream is not corrupted."
    )])
  if (flg and 0x20'u32) != 0'u32:
    return Report[seq[byte]](issues: @[makeZlibIssue(
      "IO001", "Unsupported zlib preset dictionary (FDICT=1).",
      "Provide a standard zlib stream without a preset dictionary."
    )])

  let payloadEnd = data.len - 4
  let infRep = deflateDecompress(data.toOpenArray(2, payloadEnd - 1), maxOutputBytes)
  if infRep.issues.len > 0:
    return infRep

  let expectedAdler =
    (uint32(data[payloadEnd]) shl 24) or
    (uint32(data[payloadEnd + 1]) shl 16) or
    (uint32(data[payloadEnd + 2]) shl 8) or
    uint32(data[payloadEnd + 3])
  let actualAdler = adler32(infRep.value)
  if actualAdler != expectedAdler:
    return Report[seq[byte]](issues: @[makeZlibIssue(
      "IO001", "Zlib Adler-32 mismatch: expected 0x" & $expectedAdler & ", got 0x" & $actualAdler & ".",
      "Verify the compressed data was not corrupted."
    )])

  infRep
