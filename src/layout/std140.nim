## Explicit std140 uniform block layout rules and canonical Scene descriptor.
## Kept strictly separate from std430 buffer layout rules (see ./std430.nim).

import ./types

func std140BaseAlign(kind: FieldKind): int32 =
  ## OpenGL 4.3 §7.6.2.2 std140 base alignment rules (in bytes):
  ## - scalar float (N=4): 4
  ## - vec2: 8
  ## - vec3: 16 (4N)
  ## - vec4: 16 (4N)
  case kind
  of fkFloat: 4'i32
  of fkVec2: 8'i32
  of fkVec3: 16'i32
  of fkVec4: 16'i32

func std140ElemSize(kind: FieldKind): int32 =
  componentsForKind(kind) * scalarWidthForKind(kind)

func computeStd140Layout*(desc: BlockDesc): BlockLayout =
  ## Compute exact std140 field offsets, array strides, and total block size
  ## from one ordered BlockDesc.
  result = BlockLayout(
    name: desc.name,
    instanceName: desc.instanceName,
    binding: desc.binding,
    rule: lrStd140,
    totalSize: 0'i32,
    fields: @[]
  )
  var cursor = 0'i32
  for f in desc.fields:
    let elemAlign = std140BaseAlign(f.kind)
    let elemSize = std140ElemSize(f.kind)
    let isArr = f.isArray or f.count > 1
    let count = if f.count < 1: 1'i32 else: f.count
    if isArr:
      # std140 rule 4: array element alignment and stride are rounded UP
      # to the base alignment of vec4 (16 bytes).
      let arrAlign = roundUp(elemAlign, 16'i32)
      let stride = roundUp(elemSize, arrAlign)
      let offset = roundUp(cursor, arrAlign)
      let totalFieldBytes = stride * count
      result.fields.add(FieldLayout(
        name: f.name,
        kind: f.kind,
        offset: offset,
        size: totalFieldBytes,
        scalarWidth: scalarWidthForKind(f.kind),
        components: componentsForKind(f.kind),
        arrayCount: count,
        isArray: true,
        arrayStride: stride,
        glType: glTypeForKind(f.kind)
      ))
      cursor = offset + totalFieldBytes
    else:
      let offset = roundUp(cursor, elemAlign)
      result.fields.add(FieldLayout(
        name: f.name,
        kind: f.kind,
        offset: offset,
        size: elemSize,
        scalarWidth: scalarWidthForKind(f.kind),
        components: componentsForKind(f.kind),
        arrayCount: 1'i32,
        isArray: false,
        arrayStride: 0'i32,
        glType: glTypeForKind(f.kind)
      ))
      cursor = offset + elemSize
  # std140 block total size is rounded up to a multiple of vec4 alignment (16 bytes).
  result.totalSize = roundUp(cursor, 16'i32)

func sceneBlockDesc*(): BlockDesc =
  ## Single ordered descriptor for the canonical std140 Scene block (SPEC §8.2):
  ##   float time;
  ##   vec3 eye;
  ##   vec3 lights[2];
  BlockDesc(
    name: "Scene",
    instanceName: "scene",
    binding: 0'i32,
    fields: @[
      FieldDesc(name: "time", kind: fkFloat, count: 1'i32, isArray: false),
      FieldDesc(name: "eye", kind: fkVec3, count: 1'i32, isArray: false),
      FieldDesc(name: "lights", kind: fkVec3, count: 2'i32, isArray: true)
    ]
  )

func expectedSceneLayout*(): BlockLayout =
  ## Expected std140 layout manifest derived directly from sceneBlockDesc().
  computeStd140Layout(sceneBlockDesc())

func emitBlockGlsl*(desc: BlockDesc): string =
  ## Emit a GLSL std140 uniform interface block declaration from BlockDesc.
  result = "layout(std140, binding = " & $desc.binding & ") uniform " & desc.name & " {\n"
  for f in desc.fields:
    let ty = glslTypeName(f.kind)
    if f.isArray or f.count > 1:
      result.add("  " & ty & " " & f.name & "[" & $f.count & "];\n")
    else:
      result.add("  " & ty & " " & f.name & ";\n")
  if desc.instanceName.len > 0:
    result.add("} " & desc.instanceName & ";\n")
  else:
    result.add("};\n")

func emitSceneBlockGlsl*(): string =
  ## Emit the canonical std140 Scene interface block declaration from sceneBlockDesc().
  emitBlockGlsl(sceneBlockDesc())

func emitSceneReflectionVertGlsl*(): string =
  ## Standalone GLSL 450 vertex shader that references every member of Scene
  ## so no compiler optimization can eliminate unused fields during reflection.
  result = "#version 450\n"
  result.add(emitSceneBlockGlsl())
  result.add("void main() {\n")
  result.add("  vec3 sum = scene.eye + scene.lights[0] + scene.lights[1];\n")
  result.add("  gl_Position = vec4(sum, scene.time);\n")
  result.add("}\n")

func emitSceneSentinelComputeGlsl*(): string =
  ## Standalone GLSL 430 compute shader that reads EVERY component of the
  ## canonical std140 Scene block (time, eye, lights[0], lights[1]) and writes
  ## all 10 float32 values to an output std430 SSBO at binding 1.
  result = "#version 430\n"
  result.add("layout(local_size_x = 1) in;\n")
  result.add(emitSceneBlockGlsl())
  result.add("layout(std430, binding = 1) writeonly buffer SceneSentinelOut {\n")
  result.add("  float outVals[];\n")
  result.add("};\n")
  result.add("void main() {\n")
  result.add("  if (gl_GlobalInvocationID.x > 0u) return;\n")
  result.add("  outVals[0] = scene.time;\n")
  result.add("  outVals[1] = scene.eye.x;\n")
  result.add("  outVals[2] = scene.eye.y;\n")
  result.add("  outVals[3] = scene.eye.z;\n")
  result.add("  outVals[4] = scene.lights[0].x;\n")
  result.add("  outVals[5] = scene.lights[0].y;\n")
  result.add("  outVals[6] = scene.lights[0].z;\n")
  result.add("  outVals[7] = scene.lights[1].x;\n")
  result.add("  outVals[8] = scene.lights[1].y;\n")
  result.add("  outVals[9] = scene.lights[1].z;\n")
  result.add("}\n")

# Compile-time static size, offset, count, and stride assertions (SPEC §8.2).
static:
  const manifest = expectedSceneLayout()
  doAssert manifest.rule == lrStd140
  doAssert manifest.name == "Scene"
  doAssert manifest.binding == 0'i32
  doAssert manifest.totalSize == 64'i32
  doAssert manifest.fields.len == 3

  doAssert manifest.fields[0].name == "time"
  doAssert manifest.fields[0].offset == 0'i32
  doAssert manifest.fields[0].size == 4'i32
  doAssert manifest.fields[0].scalarWidth == 4'i32
  doAssert manifest.fields[0].arrayCount == 1'i32
  doAssert manifest.fields[0].arrayStride == 0'i32

  doAssert manifest.fields[1].name == "eye"
  doAssert manifest.fields[1].offset == 16'i32
  doAssert manifest.fields[1].size == 12'i32
  doAssert manifest.fields[1].scalarWidth == 4'i32
  doAssert manifest.fields[1].arrayCount == 1'i32
  doAssert manifest.fields[1].arrayStride == 0'i32

  doAssert manifest.fields[2].name == "lights"
  doAssert manifest.fields[2].offset == 32'i32
  doAssert manifest.fields[2].size == 32'i32
  doAssert manifest.fields[2].scalarWidth == 4'i32
  doAssert manifest.fields[2].arrayCount == 2'i32
  doAssert manifest.fields[2].arrayStride == 16'i32

  doAssert sizeof(array[64, byte]) == 64
