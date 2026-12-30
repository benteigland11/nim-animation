## A dark machine in thick air is a cut-out until it has a light behind it and one beside
## the lens. Those lights leave the ground alone, and the CPU and the GPU agree.
import std/[os, strutils]
import sculpt/[cinema, standout, finalrender, render_device]

proc even(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} = vec3(0.12, 0.085, 0.055)

const (w, h) = (120, 90)
let eye = vec3(0, 1, 6)
proc shotOf(lit: bool; side = 1'f32; spill = 0'f32; ground = false): Exposure =
  result = composeShot(Tick(0), Point[World](eye), worldPoint(0, 1, 0))
  result.light = meshLights(1)
  result.light.illuminate(sunlight(Direction[World](unit(vec3(0.3, 1, 0.2))), vec3(0.02, 0.02, 0.02), degrees(12)), even, 1)
  result.art.put(root(), "machine", ball(1, 40, 24), enamel(vec3(0.05, 0.05, 0.06), 0, 0.45), moveBy(0, 1, 0))
  if ground: result.art.put(root(), "ground", blockMesh(vec3(20, 0.1, 20)), enamel(vec3(0.5, 0.3, 0.15), 0, 0.9), moveBy(0, -0.6, 0))
  if lit: result.standOut(Subject(at: vec3(0, 1, 0), size: 2), eye, "/machine", side = side, spill = spill)
proc lampOver(kind: int): Exposure =
  result = composeShot(Tick(0), worldPoint(0, 0.5, 1.2), worldPoint(0, 0.1, 0))
  result.light = meshLights(1)
  result.art.put(root(), "floor", blockMesh(vec3(2, 0.02, 2)), enamel(vec3(0.6, 0.6, 0.6), 0, 0.8), moveBy(0, -0.01, 0))
  let glow = enamel(vec3(0, 0, 0), 0, 0.5, glow = vec3(20, 20, 20))
  result.art.put(root(), "lamp", ball(0.08, 16, 10), (if kind == 1: glow.unseenLight else: glow), moveBy(0, 0.25, 0))

proc total(im: Image; label: uint32; also: Image; rows = 0..<h; cols = 0..<w): float64 =
  for y in rows:
    for x in cols:
      if im.labels[y * w + x] == label and also.labels[y * w + x] == label: result += im.rgba[y * w + x][2].float64

proc judge(name: string; cfg: Take) =
  proc picture(ex: Exposure): Image =
    let made = ex
    Composition(proc(t: Tick): Exposure = made).expose(0, cfg, true).image
  proc read(im: Image): StandoutReading = im.readStandout(proc(label: uint32): bool = label == 1)
  let plain = picture(shotOf(false))
  let lit = picture(shotOf(true))
  let (a, b) = (plain.read, lit.read)
  echo name, " plain ", a, "\n  ", a.notes.join("\n  "), "\n", name, " lit   ", b, "\n  ", b.notes.join("\n  ")
  doAssert b.form > a.form + 1 and b.form > 2, "the lights must show its shape"
  doAssert a.notes.len > 0
  # The lens looks through the panels, so the air behind is untouched.
  doAssert abs(plain.rgba[5 * w + 5][1].float32 - lit.rgba[5 * w + 5][1].float32) < 0.01
  # Linked lights leave the ground. It may only gain what the machine reflects.
  let bare = picture(shotOf(false, ground = true))
  let ground = picture(shotOf(true, ground = true)).total(2, bare) / bare.total(2, bare)
  let spilt = picture(shotOf(true, spill = 1, ground = true)).total(2, bare) / bare.total(2, bare)
  echo name, " ground ", ground, " of itself linked, ", spilt, " unlinked"
  doAssert ground in 0.95..1.10 and spilt > 2, "a light for the machine lit the ground"
  let right = lit.total(1, plain, 20..<50, 60..<w) / lit.total(1, plain, 20..<50, 0..<60)
  let other = picture(shotOf(true, side = -1))
  let left = other.total(1, plain, 20..<50, 0..<60) / other.total(1, plain, 20..<50, 60..<w)
  doAssert right > 1.2 and left > 1.2, "`side` picks the edge that is lit"
  # An unseen lamp gives a floor what the same lamp gives in plain sight.
  let shown = picture(lampOver(0))
  let hidden = picture(lampOver(1))
  let ratio = hidden.total(1, shown) / shown.total(1, shown)
  echo name, " unseen lamp gives ", ratio, " of a plain one"
  doAssert abs(ratio - 1) < 0.05

let cfg = take(w, 32, 4, height = h)
judge("CPU", cfg)
when defined(animWithGl) and defined(sculptDevelopment):
  judge("GPU", cfg.usingRenderer(openRenderer(RenderDevice.gpuResident, if paramCount() > 0: paramStr(1) else: getEnv("SCULPT_GPU", "7900 XTX"))))
var ex = shotOf(false)
doAssertRaises(ValueError): ex.standOut(Subject(at: vec3(0, 1, 0), size: 0), eye, "/machine")
doAssertRaises(ValueError): ex.standOut(Subject(at: vec3(0, 1, 0), size: 2), eye, "/nobody")
doAssertRaises(ValueError): discard enamel(vec3(0, 0, 0), 0, 1, glow = vec3(1, 1, 1)).lightOnly(0'i32..1'i32)
echo "PASS standout"
