## Layout descriptors and reflection types shared across std140 and std430 modules.
## No GL headers or link dependencies.

type
  LayoutRule* = enum
    lrStd140 = "std140"
    lrStd430 = "std430"

  FieldKind* = enum
    fkFloat ## IEEE-754 32-bit float (GL_FLOAT, 0x1406)
    fkVec2  ## 2x float32 vector (GL_FLOAT_VEC2, 0x8b50)
    fkVec3  ## 3x float32 vector (GL_FLOAT_VEC3, 0x8b51)
    fkVec4  ## 4x float32 vector (GL_FLOAT_VEC4, 0x8b52)

  FieldDesc* = object
    name*: string
    kind*: FieldKind
    count*: int32     ## 1 for non-array, >= 1 for arrays
    isArray*: bool

  BlockDesc* = object
    name*: string
    instanceName*: string
    binding*: int32
    fields*: seq[FieldDesc]

  FieldLayout* = object
    name*: string
    kind*: FieldKind
    offset*: int32
    size*: int32        ## Byte span occupied in block
    scalarWidth*: int32 ## 4 for float32
    components*: int32  ## 1..4
    arrayCount*: int32  ## 1 for non-array, N for arrays
    isArray*: bool
    arrayStride*: int32 ## 0 for non-array, stride in bytes for arrays
    glType*: uint32     ## OpenGL type enum

  BlockLayout* = object
    name*: string
    instanceName*: string
    binding*: int32
    rule*: LayoutRule
    totalSize*: int32
    fields*: seq[FieldLayout]

  ReflectedField* = object
    name*: string
    offset*: int32
    glType*: uint32
    scalarWidth*: int32
    components*: int32
    arrayCount*: int32
    arrayStride*: int32

  ReflectedBlock* = object
    name*: string
    binding*: int32
    size*: int32
    fields*: seq[ReflectedField]

const
  GlFloat* = 0x1406'u32
  GlFloatVec2* = 0x8B50'u32
  GlFloatVec3* = 0x8B51'u32
  GlFloatVec4* = 0x8B52'u32
  GlDouble* = 0x140A'u32
  GlInt* = 0x1404'u32
  GlUnsignedInt* = 0x1405'u32

func roundUp*(value, alignment: int32): int32 =
  if alignment <= 1:
    return value
  let rem = value mod alignment
  if rem == 0: value else: value + (alignment - rem)

func glslTypeName*(kind: FieldKind): string =
  case kind
  of fkFloat: "float"
  of fkVec2: "vec2"
  of fkVec3: "vec3"
  of fkVec4: "vec4"

func componentsForKind*(kind: FieldKind): int32 =
  case kind
  of fkFloat: 1'i32
  of fkVec2: 2'i32
  of fkVec3: 3'i32
  of fkVec4: 4'i32

func scalarWidthForKind*(kind: FieldKind): int32 =
  case kind
  of fkFloat, fkVec2, fkVec3, fkVec4: 4'i32

func glTypeForKind*(kind: FieldKind): uint32 =
  case kind
  of fkFloat: GlFloat
  of fkVec2: GlFloatVec2
  of fkVec3: GlFloatVec3
  of fkVec4: GlFloatVec4

func scalarWidthForGlType*(glType: uint32): int32 =
  case glType
  of GlFloat, GlFloatVec2, GlFloatVec3, GlFloatVec4, GlInt, GlUnsignedInt: 4'i32
  of GlDouble: 8'i32
  else: 0'i32

func componentsForGlType*(glType: uint32): int32 =
  case glType
  of GlFloat, GlDouble, GlInt, GlUnsignedInt: 1'i32
  of GlFloatVec2: 2'i32
  of GlFloatVec3: 3'i32
  of GlFloatVec4: 4'i32
  else: 0'i32
