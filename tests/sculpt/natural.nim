## Every way of building a scene gets the default realism, and can refuse it.
import std/[math, strutils, unittest]
import sculpt/[compose, preflight, realism, natural, openair, livedin]

proc fade(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  lerp(vec3(0.8, 0.7, 0.6), vec3(0.2, 0.3, 0.5), max(0'f32, ray.rawVec3[1]))

proc handMade(t: Tick): Exposure =
  result = composeShot(t, worldPoint(0, 1.6, 5), worldPoint(0, 0.6, 0))
  result.light.illuminate(sunlight(worldDirection(0.6, 0.5, 0.3), vec3(9, 8, 6), degrees(1.0)), fade, 3)
  result.light.exposure = 0.8
  result.art.put(root(), "box", blockMesh(vec3(1, 1, 1)), enamel(vec3(0.3, 0.1, 0.1), 0, 0.5), moveBy(0, 0.5, 0))
  let lift = 0.1'f32 * sin(float32(int64(t)) * 1e-4'f32)
  result.art.put(root(), "flag", patch(4, 4, proc(u, v: float32): Point[Local] = localPoint(u, 1 + lift * u, v)),
    enamel(vec3(0.1, 0.2, 0.3), 0, 0.8))

func rise(x, z: float32): float32 {.raises: [].} = 0.4'f32 * sin(0.1'f32 * x) + 0.01'f32 * z

proc terrain(finish: Finish; lift = 0'f32): Piece =
  var art = Sculpture()
  art.put(root(), "ground", patch(60, 40, proc(u, v: float32): Point[Local] =
    let x = 20 + 90 * (u - 0.5'f32)
    let z = -10 + 60 * (v - 0.5'f32)
    localPoint(x, rise(x, z) + lift, z)), finish)
  art.pieces[0]

let soil = enamel(vec3(0.12, 0.10, 0.07), 0, 0.95)

environment testWorld:
  climate:
    skyHorizon = vec3(0.7, 0.6, 0.5)
  ground(x, z):
    rise(x, z)
  marks:
    start:
      at = worldPoint(0.0, 0.4, 0.0)
      facing = worldDirection(0, 0, -1)
  setups:
    wide:
      eye = worldPoint(0.6, 2.4, 3.2)
      aim = start
      mm = 35.0
      stop = 4.0
      duration = 3.0
  static:
    art.pieces.add terrain(soil)

proc finishOf(ex: Exposure; name: string): Finish =
  for p in ex.art.pieces:
    if string(p.id).endsWith(name): return p.finish
  raise newException(KeyError, name)
proc has(ex: Exposure; name: string): bool =
  for p in ex.art.pieces:
    if name in string(p.id): return true
proc at0(sc: ComposedScene): Exposure = sc.compileEdit().compositionAt(Tick(0))(Tick(0))

suite "hand-lit films":
  test "one call adds wear, clouds and haze and keeps the light":
    let old = handMade(Tick(0))
    let film = natural(edit(handMade, cut(Beat(name: "two", tick: Tick(48000)), handMade)))
    for t in [0, 30000, 48000, 90000]:
      let ex = film.compositionAt(Tick(t))(Tick(t))
      check not ex.finishOf("box").isPlain
      check ex.finishOf("flag").isPlain  # It bends, so a fixed pattern would slide.
      check ex.light.openAir.cover > 0 and ex.light.openAir.hazy and ex.art.camera.farM > 5000
      check ex.light.sun == old.light.sun and ex.light.exposure == old.light.exposure
      check ex.art.camera.eye == old.art.camera.eye
    check film.cameraAt(Tick(50000)).name == "two"
  test "refusals and mistakes":
    check natural(handMade, keep = @["box"])(Tick(0)).finishOf("box").isPlain
    let clear = natural(handMade, clouds = 0, visibility = 0)(Tick(0)).light.openAir
    check clear.cover == 0 and not clear.hazy
    var studio = atelier()
    studio.addOpenAir()
    check studio.openAir == default(OpenAir)
    expect ValueError: discard natural(handMade, clouds = 2)(Tick(0))
    expect ValueError: discard natural(Composition(nil))

suite "scenes without a look":
  test "outdoors gets side-lit daylight for the first shot":
    let sc = composeScene("plain"):
      set:
        yard size = 20.0
      cameras:
        cut "a", at = secs(0.0), eye = (9.0, 1.7, 0.0), aim = (0.0, 1.0, 0.0), mm = 35, fstop = 5.6
    let ex = sc.at0
    check ex.light.useMeshLights and ex.light.openAir.cover > 0
    let sun = ex.light.sun.axis
    check sun[1] > 0.3 and sun[1] < 0.8 and abs(sun[2]) > 0.6  # Across the lens, not behind it.
    for code in ex.auditLook: check code.code notin ["BLANK_SKY", "CRISP_DISTANCE", "FEW_BOUNCES"]
  test "a layer that lights itself is left alone, and so is pristine":
    let sc = composeScene("own"):
      cameras:
        cut "a", at = secs(0.0), eye = (0.0, 1.7, 5.0), aim = (0.0, 1.0, 0.0), mm = 35, fstop = 5.6
      layer:
        ex.light.key = vec3(1, 2, 3)
    check not sc.at0.light.useMeshLights and sc.at0.light.key == vec3(1, 2, 3)
    let still = composeScene("still"):
      set:
        yard size = 20.0
      cameras:
        cut "a", at = secs(0.0), eye = (0.0, 1.7, 5.0), aim = (0.0, 1.0, 0.0), mm = 35, fstop = 5.6
    still.stage.withPristine()
    check still.at0.light.openAir == default(OpenAir) and not still.at0.light.useMeshLights

suite "worlds":
  test "a world gets the same air, earth and land on its own and in a scene":
    let w = testWorld()
    let alone = w.renderSetup(wide, Tick(0))
    let sc = composeScene("w"):
      set:
        world w
      cameras:
        cut "a", at = secs(0.0), eye = (0.0, 1.7, 5.0), aim = (0.0, 1.0, 0.0), mm = 35, fstop = 5.6
    for ex in [alone, sc.at0]:
      check ex.light.openAir.fade and ex.light.openAir.horizon == vec3(0.7, 0.6, 0.5)
      check not ex.finishOf("ground").isPlain
      check ex.has("country/land") and ex.has("country/trees")
    let bare = testWorld()
    bare.pristine = true
    let ex = bare.renderSetup(wide, Tick(0))
    check ex.light.openAir == default(OpenAir) and ex.finishOf("ground").isPlain and not ex.has("country")
    let none = composeScene("n"):
      set:
        world w, country = false
      cameras:
        cut "a", at = secs(0.0), eye = (0.0, 1.7, 5.0), aim = (0.0, 1.0, 0.0), mm = 35, fstop = 5.6
    check not none.at0.has("country")
  test "land joins an off-centre, oblong terrain":
    var seen = 0
    for p in landAround([terrain(soil)], rise):
      if not string(p.id).endsWith("land"): continue
      for v in p.mesh.vertices:
        let w = apply(p.toWorld, v).rawVec3
        let dx = max(0'f32, abs(w[0] - 20) - 45)
        let dz = max(0'f32, abs(w[2] + 10) - 30)
        if dx == 0 and dz == 0:
          inc seen
          check w[1] < rise(w[0], w[2])
        elif dx + dz < 1.5: check abs(w[1] - rise(w[0], w[2])) < 0.4
    check seen > 100
  test "land stays out of places it does not belong":
    check landAround([terrain(soil)], rise).len > 3
    check landAround([terrain(soil)], rise, waterLevel = 0).len == 0           # Sea or swamp.
    check landAround([terrain(soil)], nil).len == 0                           # Space.
    check landAround([terrain(soil, lift = 3)], rise).len == 0                # A deck, not the ground.
    check landAround([terrain(weatheredAsphalt())], rise).len == 0            # The author chose a material.
    var art = Sculpture()
    art.put(root(), "roof", blockMesh(vec3(200, 1, 200)), soil, moveBy(20, 12, -10))
    check landAround([terrain(soil), art.pieces[0]], rise).len == 0           # A cave or hall.
    for p in landAround([terrain(enamel(vec3(0.7, 0.72, 0.75), 0, 0.9))], rise):
      check not string(p.id).endsWith("trees") and not string(p.id).endsWith("weeds")  # Snow.
  test "nothing grows through a building":
    var art = Sculpture()
    art.put(root(), "hut", blockMesh(vec3(6, 3, 6)), soil, moveBy(20, 1.5, -10))
    for p in landAround([terrain(soil), art.pieces[0]], rise):
      if string(p.id).endsWith("weeds") or string(p.id).endsWith("stones"):
        for v in p.mesh.vertices:
          let w = apply(p.toWorld, v).rawVec3
          check max(abs(w[0] - 20), abs(w[2] + 10)) > 2.4
