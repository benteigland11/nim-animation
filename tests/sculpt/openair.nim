## Outdoor scenes get clouds, distance haze, worn ground and land without asking.
import std/[math, strutils, unittest]
import sculpt/[compose, preflight, realism, livedin, openair, palette]

proc fade(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  let h = max(0'f32, ray.rawVec3[1])
  vec3(0.8, 0.7, 0.6) * (1 - h) + vec3(0.2, 0.3, 0.5) * h
proc striped(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  let s = 0.5'f32 + 0.3'f32 * sin(23 * arctan2(ray.rawVec3[0], ray.rawVec3[2]))
  vec3(s, s, s)

func air(cover = 0.4'f32; sunX = 0.6'f32): OpenAir =
  OpenAir(cover: cover, sunDir: unit(vec3(sunX, 0.5, 0.3)), sunColor: vec3(10, 8, 6),
    haze: hazeFor(3000), hazeHeight: 260, wind: vec3(5, 0, 0))
func luma(c: Vec3): float32 = 0.2126'f32 * c[0] + 0.7152'f32 * c[1] + 0.0722'f32 * c[2]
func look(turn, up: float32): Direction[World] =
  Direction[World](vec3(cos(up) * sin(turn), sin(up), cos(up) * cos(turn)))
const eye = worldPoint(0, 1.5, 0)

proc yardScene(pristine = false; sky: Environment = nil): ComposedScene =
  var lk = lookIndustrialYard()
  if sky != nil: lk.sky = sky
  result = composeScene("yard"):
    look lk
    cameras:
      cut "main", at = secs(0.0), eye = (0.0, 1.7, 9.0), aim = (0.0, 3.0, -4.0), mm = 24, fstop = 8.0
  if pristine: result.stage.withPristine()
  result.addYardFloor(size = 24)

proc exposureOf(sc: ComposedScene; t = Tick(0)): Exposure = sc.compileEdit().compositionAt(t)(t)
proc codes(issues: seq[PreflightIssue]): seq[string] =
  for i in issues: result.add i.code

suite "open air":
  test "a plain fade is blank, clouds are not":
    check fade.isBlankSky and lookNightPort().sky.isBlankSky and lookDesertDusk().sky.isBlankSky
    check lookIndustrialYard().sky.isBlankSky
    check not striped.isBlankSky
    check not lateAfternoonCloudSky.isBlankSky and not overcastCloudSky.isBlankSky
    check not goldenSunsetCloudSky.isBlankSky
  test "clouds vary the sky, follow the sun, drift and stay physical":
    var spread, sunMoved, drifted = 0'f32
    for i in 0..<200:
      let d = look(i.float32 * 0.031'f32, 0.15'f32 + 0.006'f32 * i.float32)
      let c = air().skyThrough(fade, eye, d, Tick(0))
      for k in 0..2: check c[k] >= 0 and c[k] < 60
      spread = max(spread, abs(luma(c) - luma(fade(eye, d, Tick(0)))))
      sunMoved = max(sunMoved, abs(luma(c) - luma(air(sunX = -0.6).skyThrough(fade, eye, d, Tick(0)))))
      drifted = max(drifted, abs(luma(c) - luma(air().skyThrough(fade, eye, d, Tick(48000 * 30)))))
      check c == air().skyThrough(fade, eye, d, Tick(0))
    check spread > 0.15 and sunMoved > 0.1 and drifted > 0.05
  test "nothing set changes nothing":
    var s = Studio(environment: fade)
    let d = look(1, 0.4)
    check s.skyAt(eye, d, Tick(0)) == fade(eye, d, Tick(0))
    check not s.openAir.hazy
  test "haze grows with distance, thins upward and ends at the horizon colour":
    let a = air()
    let level = vec3(0, 0, -1)
    let dark = vec3(0, 0, 0)
    var last = 0'f32
    for far in [20'f32, 200, 800, 3000, 9000]:
      let c = luma(a.hazed(dark, fade, eye, level, far, 0, Tick(0)))
      check c > last
      last = c
    check luma(a.hazed(dark, fade, eye, level, 20, 0, Tick(0))) < 0.03
    let horizon = fade(eye, Direction[World](unit(vec3(0, 0.02, -1))), Tick(0))
    check abs(last - luma(horizon)) < 0.02
    let climbing = unit(vec3(0, 0.6, -0.8))
    check luma(a.hazed(dark, fade, eye, climbing, 3000, 0, Tick(0))) < luma(a.hazed(dark, fade, eye, level, 3000, 0, Tick(0)))
    check a.hazed(dark, fade, eye, level, 5, 8, Tick(0)) == dark

suite "outdoor defaults":
  test "the stage fills in air, and pristine leaves it out":
    let ex = yardScene().exposureOf
    check ex.light.openAir.cover > 0 and ex.light.openAir.hazy and ex.art.camera.farM > 5000
    let old = yardScene(pristine = true).exposureOf
    check old.light.openAir == default(OpenAir) and old.art.camera.farM == 100
    check yardScene(sky = lateAfternoonCloudSky).exposureOf.light.openAir.cover == 0
  test "a world without a sky uses the climate's own colours":
    var c = defaultEnvClimate()
    c.skyHorizon = vec3(0.7, 0.6, 0.5)
    let sc = yardScene()
    sc.stage.withClimate(c, sky = defaultEnvSky)
    let air = sc.exposureOf.light.openAir
    check air.fade and air.horizon == c.skyHorizon and air.cover > 0
  test "land gets earth, floors get slabs":
    let ex = yardScene().exposureOf
    var seen = 0
    for p in ex.art.pieces:
      let name = string(p.id)
      if name.endsWith("country/land"):
        inc seen
        check p.finish.program.host == enamel(vec3(0.1, 0.1, 0.1), 0, 0.9).onGround.program.host
      if name.endsWith("yard_floor"):
        inc seen
        check p.finish.program.host == slabPaving().program.host
    check seen == 2
  test "country is repeatable, sits under the yard and joins your own ground":
    let a = openCountry(12)
    let b = openCountry(12)
    check a.land.vertices == b.land.vertices and a.stones.vertices == b.stones.vertices
    check a.trees.triangles.len > 1000 and a.weeds.triangles.len > 100
    for v in a.land.vertices:
      let p = v.rawVec3
      if max(abs(p[0]), abs(p[2])) < 12: check p[1] < 0
    proc hill(x, z: float32): float32 = 3 + 0.02'f32 * x
    let c = openCountry(6, inner = 50, ground = hill)
    for i in 0..<420:
      let p = c.land.vertices[i].rawVec3
      check abs(p[1] - hill(p[0], p[2])) < 0.05
    expect ValueError: discard openCountry(0.5)
    expect ValueError: discard slabPaving(joints = 0)

suite "outdoor warnings":
  test "the default yard is quiet":
    let found = yardScene().exposureOf.auditLook.codes
    for code in ["BLANK_SKY", "CRISP_DISTANCE", "BARE_GROUND", "EMPTY_PLACE", "PLAIN_SURFACES"]:
      check code notin found
  test "each fault is named":
    var ex = yardScene().exposureOf
    ex.light.openAir.cover = 0
    ex.light.openAir.haze = vec3(0, 0, 0)
    let found = ex.auditLook.codes
    check "BLANK_SKY" in found
    var bare = yardScene().exposureOf
    var kept: seq[Piece]
    for p in bare.art.pieces:
      if string(p.id).endsWith("country/land"): kept.add p
    bare.art.pieces = kept
    # A yard's land starts at the edge of its floor.
    bare.art.camera.eye = worldPoint(0, 1.7, 30)
    bare.art.camera.target = worldPoint(0, 0.6, 45)
    check "BARE_GROUND" in bare.auditLook.codes
    bare.light.openAir.haze = vec3(0, 0, 0)
    bare.art.camera.eye = worldPoint(0, 30, 9)
    bare.art.camera.target = worldPoint(0, 26, -60)
    check "CRISP_DISTANCE" in bare.auditLook.codes
