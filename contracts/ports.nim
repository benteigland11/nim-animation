## Exact signatures for the first integration. Tests assign exported procs
## to these types. Production callers may call the implementation directly.
import ./v1
type
  ReadShot* = proc(text, path: string): Report[Shot] {.nimcall.}
  BuildShot* = proc(): Report[Shot] {.nimcall.}
  Resolve* = proc(shot: Shot): Report[Plan] {.nimcall.}
  Sample* = proc(plan: Plan, at: Tick): Report[Snapshot] {.nimcall.}
  Draw* = proc(frame: Snapshot, width, height: int32): Report[Image] {.nimcall.}
  Inspect* = proc(frame: Snapshot, image: Image): seq[Issue] {.nimcall.}
  Save* = proc(image: Image, path: string): seq[Issue] {.nimcall.}
  Encode* = proc(issue: Issue): string {.nimcall.}
  Validate* = proc(kernel: Kernel): seq[Issue] {.nimcall.}
  Evaluate* = proc(kernel: Kernel, xyzt: Vec4): Report[Jet] {.nimcall.}
  Lower* = proc(kernel: Kernel): Report[Shader] {.nimcall.}
  Dispatch* = proc(shader: Shader, inputs: seq[Vec4]): Report[seq[Jet]] {.nimcall.}
  PackScene* = proc(time: float32, eye: Vec3, lights: array[2, Vec3]): array[64, byte] {.nimcall.}
