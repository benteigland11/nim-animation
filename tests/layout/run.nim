## Standalone acceptance tests for Ticket L (src/layout).
## Compiles and runs without any OpenGL/EGL libraries.

import std/[strutils]
import ../../contracts/v1
import ../../contracts/ports
import ../../src/layout/api as layout

proc assertValidIssue(iss: Issue, expectedCode: string) =
  doAssert iss.code == expectedCode, "expected " & expectedCode & ", got " & iss.code
  doAssert iss.severity == Severity.error
  doAssert iss.stage == "layout"
  doAssert iss.message.len > 0
  doAssert iss.hint.len > 0
  doAssert int64(iss.tick) >= -1'i64
  doAssert iss.source.line >= 0'i32
  doAssert iss.source.column >= 0'i32

proc testPortAssignment() =
  let checkPack: ports.PackScene = layout.packScene
  let bytes = checkPack(0'f32, [0'f32, 0'f32, 0'f32], [[0'f32, 0'f32, 0'f32], [0'f32, 0'f32, 0'f32]])
  doAssert bytes.len == 64

proc testStd140VsStd430Separation() =
  # Verify std140 and std430 compute genuinely distinct array strides for float[4].
  let floatArrDesc = BlockDesc(
    name: "FloatArrayProbe",
    instanceName: "probe",
    binding: 0'i32,
    fields: @[
      FieldDesc(name: "vals", kind: fkFloat, count: 4'i32, isArray: true)
    ]
  )
  let s140 = computeStd140Layout(floatArrDesc)
  let s430 = computeStd430Layout(floatArrDesc)
  doAssert s140.rule == lrStd140
  doAssert s430.rule == lrStd430
  doAssert s140.fields[0].arrayStride == 16'i32
  doAssert s140.totalSize == 64'i32
  doAssert s430.fields[0].arrayStride == 4'i32
  doAssert s430.totalSize == 16'i32

  # Verify G3 three-buffer std430 contract.
  let kernelBufs = expectedKernelBuffersStd430()
  doAssert kernelBufs[0].binding == 0'i32 and kernelBufs[0].elementStride == 16'i32 and kernelBufs[0].access == baReadOnly
  doAssert kernelBufs[1].binding == 1'i32 and kernelBufs[1].elementStride == 4'i32 and kernelBufs[1].access == baWriteOnly
  doAssert kernelBufs[2].binding == 2'i32 and kernelBufs[2].elementStride == 16'i32 and kernelBufs[2].access == baWriteOnly

proc testByteForBytePackScene() =
  # Distinct positive and negative IEEE-754 float32 test values.
  let timeVal = 1.5'f32                               # 0x3FC00000 -> LE: 00 00 C0 3F
  let eyeVal: Vec3 = [-2.25'f32, 3.75'f32, -0.125'f32]
  let lightsVal: array[2, Vec3] = [
    [12.5'f32, -42.125'f32, 0.0625'f32],
    [-1024.75'f32, 7.25'f32, -99.5'f32]
  ]

  let packed = layout.packScene(timeVal, eyeVal, lightsVal)
  doAssert packed.len == 64

  # Verify explicit little-endian byte representation for time (1.5f = 0x3FC00000).
  doAssert packed[0] == 0x00'u8
  doAssert packed[1] == 0x00'u8
  doAssert packed[2] == 0xC0'u8
  doAssert packed[3] == 0x3F'u8

  # Verify exact zero padding at bytes 4..15.
  for i in 4 .. 15:
    doAssert packed[i] == 0'u8, "non-zero pad byte at " & $i

  # Verify explicit little-endian byte representation for eye.x (-2.25f = 0xC0100000).
  doAssert packed[16] == 0x00'u8
  doAssert packed[17] == 0x00'u8
  doAssert packed[18] == 0x10'u8
  doAssert packed[19] == 0xC0'u8

  # Verify all eye components at bytes 16..27.
  doAssert readFloat32LE(packed, 16) == eyeVal[0]
  doAssert readFloat32LE(packed, 20) == eyeVal[1]
  doAssert readFloat32LE(packed, 24) == eyeVal[2]

  # Verify exact zero padding at bytes 28..31.
  for i in 28 .. 31:
    doAssert packed[i] == 0'u8, "non-zero pad byte at " & $i

  # Verify lights[0] at bytes 32..43.
  doAssert readFloat32LE(packed, 32) == lightsVal[0][0]
  doAssert readFloat32LE(packed, 36) == lightsVal[0][1]
  doAssert readFloat32LE(packed, 40) == lightsVal[0][2]

  # Verify exact zero padding at bytes 44..47.
  for i in 44 .. 47:
    doAssert packed[i] == 0'u8, "non-zero pad byte at " & $i

  # Verify lights[1] at bytes 48..59.
  doAssert readFloat32LE(packed, 48) == lightsVal[1][0]
  doAssert readFloat32LE(packed, 52) == lightsVal[1][1]
  doAssert readFloat32LE(packed, 56) == lightsVal[1][2]

  # Verify exact zero padding at bytes 60..63.
  for i in 60 .. 63:
    doAssert packed[i] == 0'u8, "non-zero pad byte at " & $i

  # Verify exact bit equality across all 10 float slots.
  doAssert cast[uint32](readFloat32LE(packed, 0)) == cast[uint32](timeVal)
  for k in 0 .. 2:
    doAssert cast[uint32](readFloat32LE(packed, 16 + k * 4)) == cast[uint32](eyeVal[k])
    doAssert cast[uint32](readFloat32LE(packed, 32 + k * 4)) == cast[uint32](lightsVal[0][k])
    doAssert cast[uint32](readFloat32LE(packed, 48 + k * 4)) == cast[uint32](lightsVal[1][k])

proc testGlslEmissionAndIndependentReflection() =
  let blockGlsl = emitSceneBlockGlsl()
  doAssert "layout(std140, binding = 0) uniform Scene {" in blockGlsl
  doAssert "float time;" in blockGlsl
  doAssert "vec3 eye;" in blockGlsl
  doAssert "vec3 lights[2];" in blockGlsl
  doAssert "} scene;" in blockGlsl

  let expected = expectedSceneLayout()

  # Independent SPIR-V reflection via glslangValidator on vertex reflection shader.
  let vertReflRep = reflectWithGlslang(emitSceneReflectionVertGlsl(), "vert", "Scene")
  doAssert vertReflRep.issues.len == 0, "vert reflection failed: " & $vertReflRep.issues
  let vertIssues = validateReflectedLayout(expected, vertReflRep.value)
  doAssert vertIssues.len == 0, "vert layout validation failed: " & $vertIssues

  # Independent SPIR-V reflection via glslangValidator on compute sentinel shader.
  let compReflRep = reflectWithGlslang(emitSceneSentinelComputeGlsl(), "comp", "Scene")
  doAssert compReflRep.issues.len == 0, "comp reflection failed: " & $compReflRep.issues
  let compIssues = validateReflectedLayout(expected, compReflRep.value)
  doAssert compIssues.len == 0, "comp layout validation failed: " & $compIssues

  # Verify exact reflected properties from SPIR-V compiler.
  let refl = compReflRep.value
  doAssert refl.name == "Scene"
  doAssert refl.size == 64'i32
  doAssert refl.binding == 0'i32
  doAssert refl.fields.len == 3

  # Adversarial mutations against real reflected layout MUST trigger LAYOUT001.
  block badStride:
    let mutated = mutateFieldStride(expected, "lights", 12'i32)
    let issues = validateReflectedLayout(mutated, refl)
    doAssert issues.len == 1, "expected 1 LAYOUT001 for bad stride, got " & $issues.len
    assertValidIssue(issues[0], "LAYOUT001")
    doAssert "lights" in issues[0].message and "12" in issues[0].message and "16" in issues[0].message

  block badOffset:
    let mutated = mutateFieldOffset(expected, "eye", 12'i32)
    let issues = validateReflectedLayout(mutated, refl)
    doAssert issues.len == 1, "expected 1 LAYOUT001 for bad offset, got " & $issues.len
    assertValidIssue(issues[0], "LAYOUT001")
    doAssert "eye" in issues[0].message and "12" in issues[0].message and "16" in issues[0].message

  block badBlockSize:
    let mutated = mutateBlockSize(expected, 48'i32)
    let issues = validateReflectedLayout(mutated, refl)
    doAssert issues.len == 1
    assertValidIssue(issues[0], "LAYOUT001")
    doAssert "48" in issues[0].message and "64" in issues[0].message

  block badScalarWidth:
    let mutated = mutateFieldScalarWidth(expected, "time", 8'i32)
    let issues = validateReflectedLayout(mutated, refl)
    doAssert issues.len == 1
    assertValidIssue(issues[0], "LAYOUT001")
    doAssert "scalar width" in issues[0].message

  block badArrayCount:
    let mutated = mutateFieldArrayCount(expected, "lights", 3'i32)
    let issues = validateReflectedLayout(mutated, refl)
    doAssert issues.len == 1
    assertValidIssue(issues[0], "LAYOUT001")
    doAssert "array count" in issues[0].message

  block badFieldName:
    let mutated = mutateFieldName(expected, "eye", "cameraPos")
    let issues = validateReflectedLayout(mutated, refl)
    doAssert issues.len >= 1
    for iss in issues:
      assertValidIssue(iss, "LAYOUT001")

  block missingField:
    var stripped = refl
    stripped.fields = stripped.fields[0 .. 1]
    let issues = validateReflectedLayout(expected, stripped)
    doAssert issues.len >= 1
    for iss in issues:
      assertValidIssue(iss, "LAYOUT001")

proc main() =
  testPortAssignment()
  testStd140VsStd430Separation()
  testByteForBytePackScene()
  testGlslEmissionAndIndependentReflection()
  echo "PASS layout tests: ports.PackScene, std140/std430 separation, 64B packing, glslang reflection, 7 LAYOUT001 mutations"

main()
