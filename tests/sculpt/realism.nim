## Scenes get everyday surfaces, clean light and a place without asking.
import std/[strutils, unittest]
import sculpt/[compose, preflight, realism]

proc table(pristine = false; keep = ""): ComposedScene =
  result = composeScene("table"):
    look lookIndustrialYard()
    cameras:
      cut "main", at = secs(0.0), eye = (1.4, 1.2, 1.8), aim = (0.0, 0.7, 0.0), mm = 40, fstop = 5.6
    layer:
      ex.art.put(root(), "top", blockMesh(vec3(1.2, 0.05, 0.8)), enamel(vec3(0.3, 0.3, 0.3), 0, 0.5), moveBy(0, 0.7, 0))
      ex.art.put(root(), "box_a", blockMesh(vec3(0.2, 0.2, 0.2)), enamel(vec3(0.3, 0.1, 0.1), 0, 0.5), moveBy(-0.3, 0.83, 0))
      ex.art.put(root(), "box_b", blockMesh(vec3(1, 1, 1)), enamel(vec3(0.3, 0.1, 0.1), 0, 0.5), moveBy(0.3, 0.83, 0) * stretch(0.2, 0.2, 0.2))
      ex.art.put(root(), "mirror", blockMesh(vec3(0.1, 0.1, 0.01)), enamel(vec3(0.9, 0.9, 0.9), 1, 0.03), moveBy(0, 0.9, -0.2))
      # Rebuilt every frame in world space, like cloth.
      let lift = 0.02'f32 * sin(ctx.seconds * 9)
      ex.art.put(root(), "flag", patch(4, 4, proc(u, v: float32): Point[Local] =
        localPoint(u * 0.2'f32, 0.95'f32 + lift * u, v * 0.2'f32)), enamel(vec3(0.1, 0.2, 0.3), 0, 0.8))
  if pristine: result.stage.withPristine()
  if keep.len > 0: result.stage.withPristine(keep)

proc exposureOf(sc: ComposedScene; t = Tick(0)): Exposure = sc.compileEdit().compositionAt(t)(t)
proc piece(ex: Exposure; name: string): Piece =
  for p in ex.art.pieces:
    if string(p.id) == "/" & name or string(p.id) == name: return p
  raise newException(KeyError, name)
proc codes(issues: seq[PreflightIssue]): seq[string] =
  for i in issues: result.add i.code

suite "default realism":
  test "plain finishes are livened, differently on repeats and in metres":
    let ex = table().exposureOf
    let a = ex.piece("box_a").finish
    let b = ex.piece("box_b").finish
    check not ex.piece("top").finish.isPlain
    check not a.isPlain and not b.isPlain
    check a.params[0] != b.params[0]
    check a.params[1] == 1 and abs(b.params[1] - 0.2'f32) < 1e-5
    check a.base == vec3(0.3, 0.1, 0.1)
  test "moving meshes and mirrors keep their finish at every time":
    for t in [0, 2000, 30000, 90000]:
      let ex = table().exposureOf(Tick(t))
      check ex.piece("flag").finish.isPlain
      check ex.piece("mirror").finish.isPlain
      check not ex.piece("top").finish.isPlain
  test "opting out":
    check table(pristine = true).exposureOf.piece("top").finish.isPlain
    let some = table(keep = "box_a").exposureOf
    check some.piece("box_a").finish.isPlain and not some.piece("top").finish.isPlain
  test "the wear is subtle, varies and stays physical":
    let f = enamel(vec3(0.3, 0.3, 0.3), 0, 0.5).everyday("x")
    var low = 9'f32
    var high = 0'f32
    var shine: seq[float32]
    for i in 0..400:
      let at = vec3(i.float32 * 0.013'f32, 0.2, 0.1)
      var r = SurfaceResponse(dye: f.base, roughness: f.roughness)
      f.shader(ShadingPoint(local: Point[Local](at), params: f.params, pixelSpan: 0.001), r)
      low = min(low, r.dye[1]); high = max(high, r.dye[1])
      shine.add r.roughness
    check low > 0.22 and high < 0.38 and high - low > 0.02
    check max(shine) - min(shine) > 0.03
  test "the audit names a plain floating set, and a yard clears it":
    let bad = table(pristine = true).auditScene([0]).issues.codes
    check "PLAIN_SURFACES" in bad
    check "FLOATING_SET" in bad
    check "PLAIN_SURFACES" notin table().auditScene([0]).issues.codes
    proc inYard(around: bool): seq[string] =
      let sc = composeScene("yard"):
        look lookIndustrialYard()
        set:
          yard size = 20.0, surroundings = around
        cameras:
          cut "main", at = secs(0.0), eye = (2.4, 1.4, 3.0), aim = (0.0, 0.9, 0.0), mm = 32, fstop = 5.6
        layer:
          ex.art.put(root(), "crate", blockMesh(vec3(0.8, 0.8, 0.8)), enamel(vec3(0.2, 0.12, 0.06), 0, 0.7), moveBy(0, 0.4, 0))
      sc.auditScene([0]).issues.codes
    check "EMPTY_PLACE" in inYard(false)
    check "EMPTY_PLACE" notin inYard(true)
    check "FLOATING_SET" notin inYard(false)
  test "picture faults":
    proc shade(f: proc(x: float32): Vec4): Image =
      result = Image(width: 100, height: 100, rgba: newSeq[Vec4](10000))
      for i in 0..<10000: result.rgba[i] = f(float32(i mod 100) / 99)
    let good = shade(proc(x: float32): Vec4 = [0.5'f32 * x, 0.45'f32 * x, 0.4'f32 * x + 0.02'f32 * (1 - x), 1'f32])
    check auditPicture(good).len == 0
    check "MILKY_BLACKS" in auditPicture(shade(proc(x: float32): Vec4 = [0.2'f32 + 0.3'f32 * x, 0.2'f32 + 0.3'f32 * x, 0.2'f32 + 0.3'f32 * x, 1'f32])).codes
    check "BLANK_WHITES" in auditPicture(shade(proc(x: float32): Vec4 = [2 * x, 2 * x, 2 * x, 1'f32])).codes
    check "ONE_HUE" in auditPicture(shade(proc(x: float32): Vec4 = [0.7'f32 * x, 0.35'f32 * x, 0.06'f32 * x, 1'f32])).codes
  test "surroundings stay clear of the set and do not shade it":
    var art = Sculpture()
    let sun = unit(vec3(0.8, 0.35, 0.2))
    art.neighbours(root(), 12, sun)
    let k = sun[1] / length(vec3(sun[0], 0, sun[2]))
    for p in art.pieces:
      check "backdrop" in string(p.id)
      if "country" in string(p.id): continue  # Land, stones and trees, too low or far to shade the set.
      for v in p.mesh.vertices:
        let w = apply(p.toWorld, v).rawVec3
        check length(vec3(w[0], 0, w[2])) > 10
        # Shadow of this point on the ground, against a 4 m circle around the set.
        let hit = vec3(w[0] - sun[0] / sun[1] * w[1], 0, w[2] - sun[2] / sun[1] * w[1])
        if "pole" notin string(p.id): check length(hit) > 4
    check k > 0
