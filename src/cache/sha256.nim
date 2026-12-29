## Pure-Nim FIPS 180-4 SHA-256 implementation for content-addressed caching.
## Self-contained (stdlib-only, zero mutable globals, zero external deps).

const
  K256: array[64, uint32] = [
    0x428a2f98'u32, 0x71374491'u32, 0xb5c0fbcf'u32, 0xe9b5dba5'u32,
    0x3956c25b'u32, 0x59f111f1'u32, 0x923f82a4'u32, 0xab1c5ed5'u32,
    0xd807aa98'u32, 0x12835b01'u32, 0x243185be'u32, 0x550c7dc3'u32,
    0x72be5d74'u32, 0x80deb1fe'u32, 0x9bdc06a7'u32, 0xc19bf174'u32,
    0xe49b69c1'u32, 0xefbe4786'u32, 0x0fc19dc6'u32, 0x240ca1cc'u32,
    0x2de92c6f'u32, 0x4a7484aa'u32, 0x5cb0a9dc'u32, 0x76f988da'u32,
    0x983e5152'u32, 0xa831c66d'u32, 0xb00327c8'u32, 0xbf597fc7'u32,
    0xc6e00bf3'u32, 0xd5a79147'u32, 0x06ca6351'u32, 0x14292967'u32,
    0x27b70a85'u32, 0x2e1b2138'u32, 0x4d2c6dfc'u32, 0x53380d13'u32,
    0x650a7354'u32, 0x766a0abb'u32, 0x81c2c92e'u32, 0x92722c85'u32,
    0xa2bfe8a1'u32, 0xa81a664b'u32, 0xc24b8b70'u32, 0xc76c51a3'u32,
    0xd192e819'u32, 0xd6990624'u32, 0xf40e3585'u32, 0x106aa070'u32,
    0x19a4c116'u32, 0x1e376c08'u32, 0x2748774c'u32, 0x34b0bcb5'u32,
    0x391c0cb3'u32, 0x4ed8aa4a'u32, 0x5b9cca4f'u32, 0x682e6ff3'u32,
    0x748f82ee'u32, 0x78a5636f'u32, 0x84c87814'u32, 0x8cc70208'u32,
    0x90befffa'u32, 0xa4506ceb'u32, 0xbef9a3f7'u32, 0xc67178f2'u32,
  ]
  HexDigits = "0123456789abcdef"

func rotr32(x: uint32, n: uint32): uint32 {.inline.} =
  (x shr n) or (x shl (32'u32 - n))

proc compressBlock(state: var array[8, uint32], blk: array[64, byte]) =
  var w: array[64, uint32]
  for i in 0 ..< 16:
    let j = i * 4
    w[i] = (uint32(blk[j]) shl 24) or (uint32(blk[j + 1]) shl 16) or
           (uint32(blk[j + 2]) shl 8) or uint32(blk[j + 3])
  for i in 16 ..< 64:
    let s0 = rotr32(w[i - 15], 7'u32) xor rotr32(w[i - 15], 18'u32) xor (w[i - 15] shr 3)
    let s1 = rotr32(w[i - 2], 17'u32) xor rotr32(w[i - 2], 19'u32) xor (w[i - 2] shr 10)
    w[i] = w[i - 16] + s0 + w[i - 7] + s1

  var
    a = state[0]
    b = state[1]
    c = state[2]
    d = state[3]
    e = state[4]
    f = state[5]
    g = state[6]
    h = state[7]

  for i in 0 ..< 64:
    let s1 = rotr32(e, 6'u32) xor rotr32(e, 11'u32) xor rotr32(e, 25'u32)
    let ch = (e and f) xor ((not e) and g)
    let temp1 = h + s1 + ch + K256[i] + w[i]
    let s0 = rotr32(a, 2'u32) xor rotr32(a, 13'u32) xor rotr32(a, 22'u32)
    let maj = (a and b) xor (a and c) xor (b and c)
    let temp2 = s0 + maj

    h = g
    g = f
    f = e
    e = d + temp1
    d = c
    c = b
    b = a
    a = temp1 + temp2

  state[0] += a
  state[1] += b
  state[2] += c
  state[3] += d
  state[4] += e
  state[5] += f
  state[6] += g
  state[7] += h

proc sha256Bytes*(data: openArray[byte]): array[32, byte] =
  var state: array[8, uint32] = [
    0x6a09e667'u32, 0xbb67ae85'u32, 0x3c6ef372'u32, 0xa54ff53a'u32,
    0x510e527f'u32, 0x9b05688c'u32, 0x1f83d9ab'u32, 0x5be0cd19'u32,
  ]

  let totalLen = data.len
  var pos = 0
  var blk: array[64, byte]

  while pos + 64 <= totalLen:
    for i in 0 ..< 64:
      blk[i] = data[pos + i]
    compressBlock(state, blk)
    pos += 64

  for i in 0 ..< 64:
    blk[i] = 0'u8
  let rem = totalLen - pos
  for i in 0 ..< rem:
    blk[i] = data[pos + i]
  blk[rem] = 0x80'u8

  if rem >= 56:
    compressBlock(state, blk)
    for i in 0 ..< 64:
      blk[i] = 0'u8

  let bitLen = uint64(totalLen) * 8'u64
  for i in 0 ..< 8:
    blk[56 + i] = byte((bitLen shr uint64((7 - i) * 8)) and 0xFF'u64)
  compressBlock(state, blk)

  for i in 0 ..< 8:
    let word = state[i]
    result[i * 4] = byte((word shr 24) and 0xFF'u32)
    result[i * 4 + 1] = byte((word shr 16) and 0xFF'u32)
    result[i * 4 + 2] = byte((word shr 8) and 0xFF'u32)
    result[i * 4 + 3] = byte(word and 0xFF'u32)

proc toHexLower*(digest: array[32, byte]): string =
  result = newString(64)
  for i in 0 ..< 32:
    let b = digest[i]
    result[i * 2] = HexDigits[int(b shr 4)]
    result[i * 2 + 1] = HexDigits[int(b and 0x0F'u8)]

proc sha256Hex*(data: openArray[byte]): string =
  toHexLower(sha256Bytes(data))

proc sha256Hex*(s: string): string =
  if s.len == 0:
    return sha256Hex(openArray[byte](@[]))
  var buf = newSeq[byte](s.len)
  for i in 0 ..< s.len:
    buf[i] = byte(s[i])
  sha256Hex(buf)
