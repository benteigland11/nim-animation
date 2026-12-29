## Public entry point for Ticket L (GPU Layout).
## Implements ports.PackScene, canonical std140 Scene block descriptor/emitter,
## separate std430 kernel buffer rules, and independent reflection validation.
## Free of OpenGL/EGL headers and link dependencies.

import ../../contracts/v1
import ./types
import ./std140
import ./std430
import ./reflection

export types
export std140
export std430
export reflection

func writeFloat32LE*(buf: var openArray[byte], byteOffset: int, val: float32) {.inline.} =
  ## Explicitly encode IEEE-754 float32 in little-endian byte order.
  let bits = cast[uint32](val)
  buf[byteOffset + 0] = byte(bits and 0xFF'u32)
  buf[byteOffset + 1] = byte((bits shr 8) and 0xFF'u32)
  buf[byteOffset + 2] = byte((bits shr 16) and 0xFF'u32)
  buf[byteOffset + 3] = byte((bits shr 24) and 0xFF'u32)

func readFloat32LE*(buf: openArray[byte], byteOffset: int): float32 {.inline.} =
  ## Explicitly decode little-endian IEEE-754 float32 bytes.
  let bits =
    uint32(buf[byteOffset + 0]) or
    (uint32(buf[byteOffset + 1]) shl 8) or
    (uint32(buf[byteOffset + 2]) shl 16) or
    (uint32(buf[byteOffset + 3]) shl 24)
  cast[float32](bits)

func writeVec3LE*(buf: var openArray[byte], byteOffset: int, v: Vec3) {.inline.} =
  writeFloat32LE(buf, byteOffset + 0, v[0])
  writeFloat32LE(buf, byteOffset + 4, v[1])
  writeFloat32LE(buf, byteOffset + 8, v[2])

proc packScene*(time: float32, eye: Vec3, lights: array[2, Vec3]): array[64, byte] {.nimcall.} =
  ## Pack the canonical std140 Scene block into exactly 64 little-endian bytes
  ## using offsets and strides derived directly from expectedSceneLayout():
  ##   0..3   : time (float32)
  ##   4..15  : zero padding
  ##   16..27 : eye xyz (3 x float32)
  ##   28..31 : zero padding
  ##   32..43 : lights[0] xyz (3 x float32)
  ##   44..47 : zero padding
  ##   48..59 : lights[1] xyz (3 x float32)
  ##   60..63 : zero padding
  const manifest = expectedSceneLayout()
  const timeOff = int(manifest.fields[0].offset)
  const eyeOff = int(manifest.fields[1].offset)
  const lightsOff = int(manifest.fields[2].offset)
  const lightsStride = int(manifest.fields[2].arrayStride)

  static:
    doAssert manifest.totalSize == 64'i32
    doAssert timeOff == 0
    doAssert eyeOff == 16
    doAssert lightsOff == 32
    doAssert lightsStride == 16

  # Zero-initialize entire 64-byte buffer so all padding regions are exact zero.
  var buf: array[64, byte]
  writeFloat32LE(buf, timeOff, time)
  writeVec3LE(buf, eyeOff, eye)
  writeVec3LE(buf, lightsOff, lights[0])
  writeVec3LE(buf, lightsOff + lightsStride, lights[1])
  result = buf
