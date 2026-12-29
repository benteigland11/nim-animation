## Shared in-process vocabulary for the first vertical slice. No wire casts.
## The integration owner alone evolves this file. No backend imports.
type
  Id* = distinct string
  Tick* = distinct int64
  Rate* = object
    num*, den*: int32
  Vec3* = array[3, float32]
  Vec4* = array[4, float32]
  Local* = object
  World* = object
  View* = object
  Point*[S] = distinct Vec3
  Direction*[S] = distinct Vec3
  Normal*[S] = distinct Vec3
  Affine*[A, B] = object
    cols*: array[4, Vec4] # cols[column][row]
  Span* = object
    path*: string
    line*, column*: int32
  Severity* = enum info, warning, error
  Issue* = object
    code*, message*, hint*, stage*: string
    severity*: Severity
    subject*: Id
    source*: Span
    tick*: Tick # -1 when global
  Report*[T] = object
    value*: T # consumable iff there are no error issues
    issues*: seq[Issue]
  Event* = object
    id*, after*: Id # empty after denotes origin
    delta*: Tick
    source*: Span
  Cue* = object
    id*: Id
    tick*: Tick
  Segment* = object
    target*, first*, last*: Id # entity, start event, end event
    a*, b*: Point[World] # linear position endpoints, cubic timing
  Attachment* = object
    parent*, child*, first*, last*: Id
    offset*: Direction[Local] # parent-local translation, no rotation in slice 1
  Box* = object
    id*: Id
    home*: Point[World]
    extent*: Vec3 # full size, metres
    albedo*: Vec3 # linear RGB
  Camera* = object
    eye*, target*: Point[World]
    up*: Direction[World]
    vfovRad*, nearM*, farM*: float32
  Shot* = object
    id*: Id
    rate*: Rate
    frames*: int32
    camera*: Camera
    boxes*: seq[Box]
    events*: seq[Event]
    tracks*: seq[Segment]
    bindings*: seq[Attachment]
  Plan* = object
    shot*: Shot
    cues*: seq[Cue]
  Instance* = object
    id*: Id
    toWorld*: Affine[Local, World]
    extent*, albedo*: Vec3
  Snapshot* = object
    tick*: Tick
    camera*: Camera
    instances*: seq[Instance]
  Image* = object
    width*, height*: int32
    rgba*: seq[Vec4] # top-left, linear, premultiplied
    depthM*: seq[float32] # positive view depth, 0 background
    labels*: seq[uint32] # instance index + 1, 0 background
  Op* = enum inputX, inputY, inputZ, inputT, literal, add, sub, mul
  Instr* = object
    op*: Op
    a*, b*: int32 # prior indices, -1 for unused
    k*: float32 # 0 for non-literals
    source*: Span
  Kernel* = object
    id*: Id
    ops*: seq[Instr] # last index is result
  Jet* = object
    value*: float32
    d*: Vec4 # dx,dy,dz,dt
  Shader* = object
    glsl*: string
    lines*: seq[Span] # index = generated line - 1, empty path for boilerplate
