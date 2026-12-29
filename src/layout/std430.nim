## Explicit std430 storage buffer layout rules for G3 kernel compute buffers.
## Kept strictly separate from std140 uniform block layout rules (see ./std140.nim).

import ./types

type
  BufferAccess* = enum
    baReadOnly  = "readonly"
    baWriteOnly = "writeonly"

  Std430BufferDesc* = object
    binding*: int32
    name*: string
    elementName*: string
    elementKind*: FieldKind
    access*: BufferAccess

  Std430BufferLayout* = object
    binding*: int32
    name*: string
    elementName*: string
    elementKind*: FieldKind
    access*: BufferAccess
    rule*: LayoutRule
    elementAlign*: int32
    elementStride*: int32 ## std430 array stride (NOT rounded up to 16 like std140!)
    scalarWidth*: int32
    components*: int32

func std430BaseAlign*(kind: FieldKind): int32 =
  ## OpenGL 4.3 §7.6.2.2 std430 base alignment rules (in bytes):
  ## Arrays of scalars/vectors are NOT rounded up to vec4 (16-byte) alignment.
  case kind
  of fkFloat: 4'i32
  of fkVec2: 8'i32
  of fkVec3: 16'i32
  of fkVec4: 16'i32

func std430ArrayStride*(kind: FieldKind): int32 =
  let align = std430BaseAlign(kind)
  let elemBytes = componentsForKind(kind) * scalarWidthForKind(kind)
  roundUp(elemBytes, align)

func computeStd430BufferLayout*(desc: Std430BufferDesc): Std430BufferLayout =
  let align = std430BaseAlign(desc.elementKind)
  let stride = std430ArrayStride(desc.elementKind)
  Std430BufferLayout(
    binding: desc.binding,
    name: desc.name,
    elementName: desc.elementName,
    elementKind: desc.elementKind,
    access: desc.access,
    rule: lrStd430,
    elementAlign: align,
    elementStride: stride,
    scalarWidth: scalarWidthForKind(desc.elementKind),
    components: componentsForKind(desc.elementKind)
  )

func computeStd430Layout*(desc: BlockDesc): BlockLayout =
  ## Compute std430 layout for an ordered block descriptor.
  ## Unlike std140, array element strides are NOT rounded up to 16 bytes
  ## (for example float[4] has stride 4 in std430 vs stride 16 in std140).
  result = BlockLayout(
    name: desc.name,
    instanceName: desc.instanceName,
    binding: desc.binding,
    rule: lrStd430,
    totalSize: 0'i32,
    fields: @[]
  )
  var cursor = 0'i32
  var maxAlign = 1'i32
  for f in desc.fields:
    let align = std430BaseAlign(f.kind)
    if align > maxAlign:
      maxAlign = align
    let isArr = f.isArray or f.count > 1
    let count = if f.count < 1: 1'i32 else: f.count
    let offset = roundUp(cursor, align)
    if isArr:
      let stride = std430ArrayStride(f.kind)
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
      let elemBytes = componentsForKind(f.kind) * scalarWidthForKind(f.kind)
      result.fields.add(FieldLayout(
        name: f.name,
        kind: f.kind,
        offset: offset,
        size: elemBytes,
        scalarWidth: scalarWidthForKind(f.kind),
        components: componentsForKind(f.kind),
        arrayCount: 1'i32,
        isArray: false,
        arrayStride: 0'i32,
        glType: glTypeForKind(f.kind)
      ))
      cursor = offset + elemBytes
  result.totalSize = roundUp(cursor, maxAlign)

func expectedKernelBuffersStd430*(): array[3, Std430BufferLayout] =
  ## Exact G3 three-buffer std430 contract (SPEC §8.2):
  ## - binding 0: read-only vec4 samples (stride 16)
  ## - binding 1: write-only float primal values (stride 4)
  ## - binding 2: write-only vec4 derivatives (stride 16)
  [
    computeStd430BufferLayout(Std430BufferDesc(
      binding: 0'i32,
      name: "InSamples",
      elementName: "samples",
      elementKind: fkVec4,
      access: baReadOnly
    )),
    computeStd430BufferLayout(Std430BufferDesc(
      binding: 1'i32,
      name: "OutValues",
      elementName: "values",
      elementKind: fkFloat,
      access: baWriteOnly
    )),
    computeStd430BufferLayout(Std430BufferDesc(
      binding: 2'i32,
      name: "OutDerivs",
      elementName: "derivs",
      elementKind: fkVec4,
      access: baWriteOnly
    ))
  ]

static:
  const bufs = expectedKernelBuffersStd430()
  doAssert bufs[0].binding == 0'i32 and bufs[0].elementStride == 16'i32 and bufs[0].rule == lrStd430
  doAssert bufs[1].binding == 1'i32 and bufs[1].elementStride == 4'i32 and bufs[1].rule == lrStd430
  doAssert bufs[2].binding == 2'i32 and bufs[2].elementStride == 16'i32 and bufs[2].rule == lrStd430
