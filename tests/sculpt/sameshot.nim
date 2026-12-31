## A frame's print moves when its picture would, and only then.
import std/[os, sequtils, sets, tempfiles]
import sculpt/[sameshot, studio, director]

proc sky(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  vec3(ray.rawVec3[1], 0.2, float32(int64(tick)) * 1e-6)
proc otherSky(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  vec3(ray.rawVec3[1], 0.2001, float32(int64(tick)) * 1e-6)
proc bound(p: ShadingPoint, r: var SurfaceResponse) {.nimcall, gcsafe, raises: [].} = discard
proc loose(p: ShadingPoint, r: var SurfaceResponse) {.nimcall, gcsafe, raises: [].} = discard
proc fog(p: Point[World], t: Tick): float32 {.nimcall, gcsafe, raises: [].} = 1

let block1 = blockMesh()
block1.keep
proc shot(tick = Tick(2000), extra: proc(e: var Exposure) = nil): Exposure =
  result = composeShot(tick, worldPoint(0, 1, 5), worldPoint(0, 0, 0))
  result.light.environment = sky
  let site = root().child("site", moveBy(0, 0, 0))
  result.art.put(site, "still", block1, enamel(vec3(0.3, 0.2, 0.1)), moveBy(1, 0, 0))
  result.art.put(site, "live", ball(0.5, 12, 8), Finish(shader: bound, base: vec3(0.1, 0.1, 0.1), roughness: 0.4), moveBy(-1, 0, 0))
  if extra != nil: extra(result)

const film = "float haze=1.;\nvec4(1) //@ 0.5 1.5\n,vec4(2) //@ 7 9\nfloat last=2.;"
let cfg = take(64, height = 32, slices = 2)
let p = printer(7, film, [Finish(shader: bound).shader])
let was = p.print(shot(), 1, cfg)

proc moved(change: proc(e: var Exposure)): set[Aspect] =
  let now = p.print(shot(extra = change), 1, cfg)
  for a in Aspect:
    if now[a] != was[a]: result.incl a

# The same scene made again, by another printer, prints the same.
doAssert moved(nil) == {}
doAssert printer(7, film, [Finish(shader: bound).shader]).print(shot(), 1, cfg) == was
doAssert was.allIt(it != 0)

# Whatever changes the picture changes the print, and says where.
doAssert moved(proc(e: var Exposure) = e.art.camera.vfovRad += 1e-6) == {lens}
doAssert moved(proc(e: var Exposure) = e.light.exposure += 1e-6) == {light}
doAssert moved(proc(e: var Exposure) = e.light.environment = otherSky) == {light}
doAssert moved(proc(e: var Exposure) = e.art.pieces[0].finish.base[2] += 1e-6) == {shapes}
doAssert moved(proc(e: var Exposure) = e.art.pieces[1].mesh.vertices[5] = localPoint(0, 0, 0)) == {shapes}
doAssert moved(proc(e: var Exposure) = e.art.pieces[1].finish.shader = nil) == {shapes}
doAssert moved(proc(e: var Exposure) = e.art.pieces.setLen 1) == {shapes}
doAssert moved(proc(e: var Exposure) = swap(e.art.pieces[0], e.art.pieces[1])) == {shapes}
# What nobody can see does not.
doAssert moved(proc(e: var Exposure) =
  e.art.pieces[0].id = Id("/renamed")
  e.art.pieces[0].source.line += 40) == {}

# What is laid over the picture, across the exposure.
proc drawn(gain: float32): LinearOverlay =
  result = proc(image: var Image, frame: int, open, close: Tick) = image.rgba[frame][0] += gain * float32(int64(close - open))
doAssert p.print(shot(), 1, cfg, [drawn(1)])[drawnOver] == p.print(shot(), 1, cfg, [drawn(1)])[drawnOver]
doAssert p.print(shot(), 1, cfg, [drawn(1)])[drawnOver] != p.print(shot(), 1, cfg, [drawn(1.001)])[drawnOver]
doAssert p.print(shot(), 1, take(64, height = 32, slices = 3))[shutter] != was[shutter]

# A puff of dust counts while it is in the air and not before or after.
proc airOf(glsl: string, frame: int): uint64 =
  printer(7, glsl, [Finish(shader: bound).shader]).print(shot(Tick(frame*2000)), frame, cfg)[air]
const later = "float haze=1.;\nvec4(1) //@ 0.5 1.5\n,vec4(2.5) //@ 7 9\n,vec4(3) //@ 30 31\nfloat last=2.;"
doAssert airOf(film, 24) == airOf(later, 24)
doAssert airOf(film, 24*8) != airOf(later, 24*8)
doAssert airOf(film, 24) != airOf(film, 24*4)
doAssert printer(7, film, []).base == printer(7, later, []).base
doAssert printer(7, film, []).base != printer(7, "float haze=2.;", []).base
doAssert printer(7, film, []).base != printer(8, film, []).base

# One flat sheet cut two ways looks the same. A copy of its mesh makes no such promise.
proc strip(cuts: int, sheet: uint64): Exposure =
  result = composeShot(Tick(0), worldPoint(0, 1, 5), worldPoint(0, 0, 0))
  for i in 0 ..< cuts:
    let m = blockMesh(vec3(6 / cuts, 0.1, 1))
    if sheet != 0: m.keep(sheet)
    result.art.put(root(), "part." & $i, m, enamel(vec3(0.1, 0.1, 0.1)), moveBy(0, 0, 0))
doAssert p.print(strip(2, 9), 0, cfg)[shapes] == p.print(strip(3, 9), 0, cfg)[shapes]
doAssert p.print(strip(2, 9), 0, cfg)[shapes] != p.print(strip(2, 8), 0, cfg)[shapes]
doAssert p.print(strip(2, 0), 0, cfg)[shapes] != p.print(strip(3, 0), 0, cfg)[shapes]
let copied = Mesh()
copied[] = strip(2, 9).art.pieces[0].mesh[]
doAssert copied.sheetOf == 0

# Code cannot be compared, so such a scene is never called the same.
doAssert p.print(shot(extra = proc(e: var Exposure) = e.art.pieces[0].finish.shader = loose), 1, cfg) == default(Print)
doAssert p.print(shot(extra = proc(e: var Exposure) =
  e.light.air = mist(worldPoint(0, 0, 0), worldPoint(1, 1, 1), 0.1, vec3(0, 0, 0), modulation = fog)), 1, cfg) == default(Print)

# Prints on disk.
let dir = createTempDir("sameshot", "")
try:
  dir.start(10, p.base)
  for f in 10 .. 13: dir.write(10, f, was)
  let a = album(dir, p.base)
  doAssert a.holds(10, 14) and not a.holds(10, 15) and not a.holds(9, 14)
  doAssert a.changes(12, was) == {}
  var other = was
  other[light] = 5
  doAssert a.changes(12, other) == {light}
  doAssert a.changes(12, default(Print)) == {Aspect.low .. Aspect.high}
  # Another renderer's prints say nothing, and nor does a frame rendered over.
  doAssert not album(dir, p.base + 1).holds(10, 14)
  dir.start(12, p.base)
  dir.write(12, 12, other)
  doAssert not album(dir, p.base).holds(10, 14) and album(dir, p.base).holds(10, 12)
finally: removeDir(dir)

for (first, past) in [(0, 1), (3, 5), (7, 60)]:
  let order = toSeq(likeliest(first, past))
  doAssert order.len == past - first and order.toHashSet == toSeq(first ..< past).toHashSet
doAssert toSeq(likeliest(7, 60))[0] == 59
doAssert engine != 0 and engineFiles > 30
echo "same shot: ", engineFiles, " drawing files, every aspect told apart"
