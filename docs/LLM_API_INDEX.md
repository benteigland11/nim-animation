# Nim Animation Compiler — Model-Facing API Index (v1)

## Coordinate & Time Conventions
- **Space:** Right-handed 3D world, `+Y` up; camera looks along `-Z`, `+X` right; column-indexed `Affine.cols[column][row]`; OpenGL NDC depth `[-1, 1]`; image row 0 is top.
- **Units:** Metres (`m`), seconds (`s`), radians (`rad`), linear RGB `[0, 1]`, integer frames normalized to `48,000` ticks/second.
- **Safety:** Explicit typed spaces (`Point[World]`, `Direction[Local]`); no implicit space converters; `Report[T]` is unusable when any `Severity.error` issue exists.

## Core Contract Types (Reflected)
| Name | Nim Type | Meaning |
|---|---|---|
| `Id` | `Id` | Stable case-sensitive ASCII entity/event/kernel identifier |
| `Tick` | `Tick` | Integer timeline instant at 48,000 ticks/second |
| `Rate` | `Rate` | Reduced positive rational frame rate num/den in [1, 240] fps |
| `Point[World]` | `Point[v1.World]` | World-space 3D position (metres, right-handed +Y up) |
| `Direction[Local]` | `Direction[v1.Local]` | Parent-local 3D offset or direction vector (metres) |
| `Affine[Local, World]` | `Affine[v1.Local, v1.World]` | Column-indexed cols[column][row] rigid/affine transform |
| `Shot` | `Shot` | Normalized scene description before cue resolution |
| `Plan` | `Plan` | Immutable validated scene with sorted cues and boxes |
| `Snapshot` | `Snapshot` | Self-contained sampled world poses at a single Tick |
| `Image` | `Image` | Row-major top-left linear RGBA, view depthM, and uint32 labels |
| `Kernel` | `Kernel` | Acyclic float32 scalar field DAG (<= 4,096 instructions) |
| `Issue` | `Issue` | Schema-validated diagnostic record (contracts/diagnostic.schema.json) |
| `ShotSpec` | `ShotSpec` | DSL output bundling Report[Shot] + named OrderRule assertions |

## Public Primitives & DSL Forms

### `shot / shotSpec` (`src/dsl/api.nim`)
- **Signature:** `macro shot(name, fps = 30, frames = 240): Report[Shot] | macro shotSpec(...): ShotSpec`
- **Space / Units:** World (+Y up, right-handed); Local offsets in attach | metres, frames (int64), radians (vfov), linear RGB [0,1]
- **Defaults:** fps = 30, frames = 240, up = (0, 1, 0), near = 0.1, far = 40.0
- **Domain / Bounds:** fps in [1, 240], frames > 0, finite coordinates, unique box/event IDs (max 65,536 records per collection; integer ticks checked against int64)
- **Complexity / Deps:** O(E + T + B) compile-time AST validation + O(E log E) normalization | Deps: src/author/api.nim, src/clock/api.nim, src/math/api.nim, src/inspection/api.nim
- **Editable params:** name, fps, frames, camera, boxes, events, tracks, attachments, expect rules
- **Diagnostics:** `READ001`, `REF001`, `TIME001`, `TIME002`, `TIME003`, `BIND001`, `MATH001`
- **Valid example:**
```nim
shot("demo", fps = 30, frames = 120):
  camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62
  box crate, at = (0, 0.3, 0), size = (0.8, 0.6, 0.6), color = (0.9, 0.3, 0.04)
  at start = 0
```
- **Invalid example:** `shot("bad", fps = 30, frames = 120): ;   camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62 ;   at start = 0 ;   move ghost, start -> endEv, (0, 0, 0) -> (1, 0, 0)`
- **Localized repair:** Declare `box ghost, ...` and `after endEv = start + 30` before `move ghost, ...`.

### `defineShot / defineShotSpec` (`src/dsl/api.nim`)
- **Signature:** `macro defineShot(name, fps = 30, frames = 240): proc fn*(params...): Report[Shot]`
- **Space / Units:** World (+Y up, right-handed) | typed Nim parameters (int64 frames, Vec3 albedo, float32 metres)
- **Defaults:** User-specified typed defaults on proc signature
- **Domain / Bounds:** Any typed Nim parameters; compile-time checks apply to all literal fields and IDs (Same as shot/shotSpec)
- **Complexity / Deps:** O(AST) compile-time lowering; zero runtime macro overhead | Deps: src/dsl/api.nim, src/author/api.nim
- **Editable params:** All named proc parameters with defaults (1-line parametric edits)
- **Diagnostics:** `READ001`, `REF001`, `TIME001`, `TIME002`, `TIME003`, `BIND001`, `MATH001`
- **Valid example:**
```nim
defineShot("transfer", fps = 30, frames = 240):
  proc myTransfer*(contactFrame: int64 = 36): Report[Shot] =
    camera eye = (4, 3.3, 7), target = (0, 1, 0), vfov = 0.62
    box head, at = (-1, 1.7, 0), size = (0.52, 0.2, 0.46), color = (0.08, 0.55, 0.55)
    at start = 0
    after contact = start + contactFrame
```
- **Invalid example:** `myTransfer(contactFrame = -5)`
- **Localized repair:** Pass a nonnegative contactFrame within shot frames (e.g. `contactFrame = 42`).

### `camera (DSL) / makeCamera` (`src/dsl/api.nim, src/math/api.nim`)
- **Signature:** `camera eye = (x,y,z), target = (x,y,z), up = (0,1,0), vfov = 0.62, near = 0.1, far = 40`
- **Space / Units:** World -> View (camera looks along -Z, +X right, +Y up; OpenGL NDC [-1, 1]) | metres (eye, target, near, far), radians (vfov)
- **Defaults:** up = (0, 1, 0), near = 0.1, far = 40.0
- **Domain / Bounds:** eye != target, up not parallel to (target - eye), 0 < vfov < pi, 0 < near < far (Finite float32/float64 coordinates)
- **Complexity / Deps:** O(1) | Deps: src/math/api.nim
- **Editable params:** eye, target, up, vfov, near, far
- **Diagnostics:** `MATH001`, `READ001`
- **Valid example:**
```nim
camera eye = (4, 3.3, 7), target = (0, 1, 0), up = (0, 1, 0), vfov = 0.62, near = 0.1, far = 40
```
- **Invalid example:** `camera eye = (0, 1, 0), target = (0, 1, 0), vfov = 0.62`
- **Localized repair:** Move `eye` away from `target` (e.g. `eye = (4, 3.3, 7)`).

### `box (DSL) / ShotBuilder.box` (`src/dsl/api.nim, src/author/api.nim`)
- **Signature:** `box <id>, at = (x,y,z), size = (sx,sy,sz), color = (r,g,b)`
- **Space / Units:** World (home center); full linear extent along local axes | metres (at, size), linear RGB [0, 1] (color)
- **Defaults:** None (all three fields required)
- **Domain / Bounds:** unique non-empty ID, size > 0, color in [0, 1], finite values (max 65,536 boxes per shot)
- **Complexity / Deps:** O(1) | Deps: src/author/api.nim, src/math/api.nim
- **Editable params:** at (home), size (extent), color (albedo)
- **Diagnostics:** `REF001`, `READ001`, `MATH001`
- **Valid example:**
```nim
box cargo, at = (-1, 0.3, 0), size = (0.8, 0.6, 0.6), color = (0.9, 0.3, 0.04)
```
- **Invalid example:** `box cargo, at = (-1, 0.3, 0), size = (0.8, -0.6, 0.6), color = (0.9, 0.3, 0.04)`
- **Localized repair:** Use strictly positive extents: `size = (0.8, 0.6, 0.6)`.

### `at / after (DSL events)` (`src/dsl/api.nim, src/clock/api.nim`)
- **Signature:** `at <id> = <frame> | after <id> = <pred> + <delta>`
- **Space / Units:** Timeline (integer frames -> 48,000 ticks/sec) | nonnegative integer frames (int64)
- **Defaults:** delta = 0 when omitted in `after id = pred`
- **Domain / Bounds:** unique event ID, declared acyclic predecessor, delta >= 0, resolved frame in [0, frames] (checked int64 tick arithmetic; exact half-tick rounds up)
- **Complexity / Deps:** O(E log E) topological resolution | Deps: src/clock/api.nim, src/author/api.nim
- **Editable params:** predecessor link and integer frame delta
- **Diagnostics:** `REF001`, `TIME001`, `TIME002`
- **Valid example:**
```nim
at start = 0
after contact = start + 36
after locked = contact + 6
```
- **Invalid example:** `after locked = contact + -2`
- **Localized repair:** Use a nonnegative frame delta: `after locked = contact + 6`.

### `move / path (DSL tracks)` (`src/dsl/api.nim, src/author/api.nim`)
- **Signature:** `move <box>, <e1> -> <e2>, (ax,ay,az) -> (bx,by,bz) | path <box>: <e1> -> <e2> at (x,y,z)`
- **Space / Units:** World (metres), cubic smoothstep s = u^2*(3 - 2u) | metres (positions), named event bounds [first, last)
- **Defaults:** path starts from box's declared `at` home position unless `from = (...)` is given
- **Domain / Bounds:** declared box & events, lastTick > firstTick, non-overlapping writers, endpoint continuity <= 1e-6 m (zero velocity at track endpoints; holds previous endpoint in gaps)
- **Complexity / Deps:** O(T log T) planning, O(log T) per-entity sample | Deps: src/author/api.nim, src/planner/api.nim, src/sampler/api.nim
- **Editable params:** event interval and world-space endpoints
- **Diagnostics:** `REF001`, `TIME002`, `TRACK001`, `NUM001`
- **Valid example:**
```nim
path head:
  start -> contact at (-1, 0.7, 0)
  lift  -> high    at (-1, 1.7, 0)
```
- **Invalid example:** `move head, contact -> start, (-1, 0.7, 0) -> (-1, 1.7, 0)`
- **Localized repair:** Order track events chronologically (`start -> contact`) so lastTick > firstTick.

### `attach (DSL bindings)` (`src/dsl/api.nim, src/author/api.nim`)
- **Signature:** `attach <child> to <parent>, <first> .. <last>, offset = (dx, dy, dz)`
- **Space / Units:** Local (offset in parent-local metres) | metres (offset), half-open [first, last) event window
- **Defaults:** None (all fields required)
- **Domain / Bounds:** declared distinct parent/child, no nested bindings, no tracks on bound child, bind gap <= 1e-5 m (child freezes at parent(lastTick) + offset after release)
- **Complexity / Deps:** O(1) cold-seek evaluation at any tick | Deps: src/planner/api.nim, src/sampler/api.nim
- **Editable params:** bind window events and local offset
- **Diagnostics:** `REF001`, `TIME002`, `BIND001`
- **Valid example:**
```nim
attach cargo to head, locked .. release, offset = (0, -0.4, 0)
```
- **Invalid example:** `attach head to head, locked .. release, offset = (0, 0, 0)`
- **Localized repair:** Attach a distinct child box to parent: `attach cargo to head, ...`.

### `expect (DSL ordering assertions)` (`src/dsl/api.nim, src/inspection/api.nim`)
- **Signature:** `expect <earlier> < <later> | expect <earlier> <= <later> [, delta = N]`
- **Space / Units:** Timeline (resolved Cue ticks) | frames (int64 optional recommended delta)
- **Defaults:** delta = -1 (generic hint)
- **Domain / Bounds:** declared distinct event IDs (Prioritized before rendering and secondary binding errors)
- **Complexity / Deps:** O(R) against resolved Plan cues | Deps: src/inspection/api.nim
- **Editable params:** ordering relation (< or <=) and repair hint delta
- **Diagnostics:** `REF001`, `TIME003`
- **Valid example:**
```nim
expect locked <= lift, delta = 2
```
- **Invalid example:** `at lift = 44 (while locked = 48) with `expect locked <= lift, delta = 2``
- **Localized repair:** Set `after lift = locked + 2` so lift follows lock.

### `resolve / sample / draw` (`src/planner/api.nim, src/sampler/api.nim, src/reference/api.nim`)
- **Signature:** `resolve(shot): Report[Plan] | sample(plan, tick): Report[Snapshot] | draw(frame, w, h): Report[Image]`
- **Space / Units:** World -> View -> Image (row 0 = top, linear RGB, positive view depthM) | Tick (48kHz), metres, pixels
- **Defaults:** 640x360 regression, 1280x720 review
- **Domain / Bounds:** tick in [0, tick(frames)), 0 < w*h <= 16,777,216 (Stateless cold-seek sampling; zero heap allocations in pixel loop)
- **Complexity / Deps:** O(N) boxes per ray; ~4.2 ms/frame at 640x360 (3 boxes, release) | Deps: src/math/api.nim, src/clock/api.nim
- **Editable params:** width, height, tick
- **Diagnostics:** `TIME001`, `TIME002`, `TRACK001`, `BIND001`, `MATH001`, `CAP001`
- **Valid example:**
```nim
let plan = resolve(shot).value
let snap = sample(plan, Tick(0)).value
let img = draw(snap, 640, 360).value
```
- **Invalid example:** `sample(plan, Tick(384000)) # == shotEnd for 240f @ 30fps`
- **Localized repair:** Sample within half-open [0, tick(frames)): `Tick(382400)` for frame 239.

### `inspect / transferAssertions / compareShots` (`src/inspection/api.nim`)
- **Signature:** `inspect(frame, img): seq[Issue] | transferAssertions(plan): seq[Issue] | compareShots(...)`
- **Space / Units:** Image pixel space + World metres | pixels (margin >= 2 px), coverage (>= 0.05%), metres (1e-5 m tolerance)
- **Defaults:** minCoverage = 0.0005, minMarginPx = 2, ContactToleranceM = 1e-5
- **Domain / Bounds:** finite RGBA/depth, labels in 0..N, non-floor framing checks (Detects vertical flip, clipping, off-camera, NaN/Inf, wrong labels, penetration)
- **Complexity / Deps:** O(width * height) single-pass image scan | Deps: contracts/v1.nim
- **Editable params:** InspectOptions, OrderRule list, editMode
- **Diagnostics:** `TIME003`, `VIEW001`, `NUM001`, `CONTACT001`, `BIND001`, `CAP001`
- **Valid example:**
```nim
let issues = inspect(snap, img)
```
- **Invalid example:** `inspect(snap, verticallyFlippedImage)`
- **Localized repair:** Use top-down image row 0 (v = 1 - 2*(j+0.5)/height) with at most one origin conversion.

### `field / lower / dispatch / packScene` (`src/kernel/api.nim, src/emitter/api.nim, src/layout/api.nim`)
- **Signature:** `field(id, expr): Kernel | lower(k): Report[Shader] | dispatch(s, samples): Report[seq[Jet]]`
- **Space / Units:** Scalar field R^4 (x, y, z, t) -> value + 4 partials (dx, dy, dz, dt) | metres (x,y,z), seconds (t), IEEE float32 (GPU std430/std140)
- **Defaults:** 64-invocation GLSL 430 compute workgroups; bindings 0/1/2
- **Domain / Bounds:** x, y, z, t, finite float32 literals, +, -, *, unary -; <= 4,096 ops; <= 1 MiB GLSL (abs(err) <= 2e-5 + 3e-6*|ref|; zero GL leaks verified)
- **Complexity / Deps:** O(ops) per sample (forward-mode AD) | Deps: CPU field evaluation and GLSL text lowering; the OpenGL dispatch path was removed
- **Editable params:** scalar expression tree, input Vec4 samples
- **Diagnostics:** `KERN001`, `KERN002`, `LAYOUT001`, `GL001`, `NUM001`, `CAP001`
- **Valid example:**
```nim
let d = field("disk", x * x + y * y - 1.0'f32)
```
- **Invalid example:** `let bad = field("bad", sin(x) / y)`
- **Localized repair:** Keep G3 kernels within (+, -, *) or precompute sin on host (or use G5 src/fields/).

## Diagnostic Codes (All 17)
| Code | Default Stage | Trigger | Required Witness |
|---|---|---|---|
| `READ001` | `read` | Invalid schema, duplicate key, or invalid literal/syntax | Relative source and offending field |
| `REF001` | `plan` | Duplicate or missing entity/event ID | ID and referring record |
| `TIME001` | `plan` | Event dependency cycle | Ordered predecessor path |
| `TIME002` | `plan` | Overflow, out-of-range frame/rate, or nonpositive interval | Frame, rate, and interval |
| `TIME003` | `plan` | Named ordering assertion violated (e.g. Edit B lift < lock) | Both events and frame discrepancy |
| `TRACK001` | `plan` | Conflicting overlapping writers or endpoint discontinuity (> 1e-6 m) | Target, interval, and both writers |
| `BIND001` | `plan` | Invalid attachment ownership, offset, or attach jump (> 1e-5 m) | Parent/child pair and measured gap |
| `MATH001` | `sample` | Invalid transform, singular matrix, camera, or zero normalization | Operation and offending magnitude |
| `KERN001` | `kernel` | Unsupported expression syntax in kernel subset | Operator and original source span |
| `KERN002` | `kernel` | Invalid DAG graph, domain error, or node/shader budget exceeded | Node index and violated limit |
| `LAYOUT001` | `layout` | Host std140/std430 descriptor disagrees with compiler/GL reflection | Field, expected and actual offset or stride |
| `GL001` | `render` | EGL/GL context, shader compile, link, or compute dispatch failure | Driver identity and mapped compiler log |
| `NUM001` | `inspect` | Nonfinite (NaN/Inf) or out-of-tolerance numeric value | Sample/pixel, lane, reference, actual, and tolerance |
| `VIEW001` | `inspect` | Missing, clipped (<2 px), under-covered (<0.05%), wrong-label, or flipped subject | Frame/tick, ID, bounds, and coverage |
| `CONTACT001` | `inspect` | Motion violates floor/body contact or separation while locked (> 1e-5 m) | Pair, time/tick, tolerance, and gap in metres |
| `IO001` | `export` | Output file or cache read/write failure | Relative artifact path and failed operation |
| `CAP001` | `render` | Unsupported backend, mode, or pixel/buffer workload limit | Requested and supported limits |
