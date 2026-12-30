## Salt flats: shapes, a clear layer that never gives back more light than it
## gets, and haze in reflections. A GPU build also compares the card with the CPU.
import std/[math, os, unittest]
import sculpt/[compose, finalrender, render_device]

proc white(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} = vec3(1, 1, 1)
proc blue(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} = vec3(0.3, 0.5, 0.9)

proc sheet(x, z0, z1: float32; y = 0'f32): Mesh =
  Mesh(vertices: @[localPoint(-x, y, z0), localPoint(x, y, z0), localPoint(x, y, z1), localPoint(-x, y, z1)],
    normals: @[localNormal(0, 1, 0), localNormal(0, 1, 0), localNormal(0, 1, 0), localNormal(0, 1, 0)],
    uv: @[[0'f32, 0], [1'f32, 0], [1'f32, 1], [0'f32, 1]], triangles: @[[0'i32, 1, 2], [0'i32, 2, 3]])

type Kind = enum glancing, farWall, flooded, driedOut, lowSun, lamplit, panelLit

proc shot(kind: Kind): Composition =
  result = proc(t: Tick): Exposure =
    result = composeShot(t, worldPoint(0, 1, 0), worldPoint(0, 0, -7))
    result.art.camera.farM = 2000
    result.light = meshLights(2)
    result.light.environment = white
    case kind
    of glancing:
      # A white wet sheet in a white world is white, or a little darker.
      result.art.put(root(), "sheet", sheet(300, 5, -900), enamel(vec3(0.9, 0.9, 0.9), 0, 0.9, coat = 1, coatRoughness = 0.03))
    of farWall:
      result = composeShot(t, worldPoint(0, 1, 0), worldPoint(0, 0.98, -7))
      result.art.camera.farM = 2000
      result.light = meshLights(2)
      result.light.environment = blue
      result.light.openAir = airOver(blue, vec3(0.4, 0.5, -1), vec3(0, 0, 0), clouds = 0, visibility = 900)
      result.art.put(root(), "sheet", sheet(400, 5, -900), enamel(vec3(0, 0, 0), 0, 0.9, coat = 1, coatRoughness = 0.025))
      result.art.put(root(), "wall", blockMesh(vec3(800, 300, 2)), enamel(vec3(0, 0, 0), 0, 1, glow = vec3(2, 0.4, 0.1)), moveBy(0, 0, -600))
    of flooded, driedOut:
      result.art.put(root(), "sheet", saltFlat(mountains = false).ground, saltCrust(water = (if kind == flooded: 0.012'f32 else: -0.03'f32)))
      result.light.environment = blue
    of lowSun, lamplit, panelLit:
      # One big triangle must not shade itself.
      result.light = meshLights(1)
      result.light.environment = blue
      result.art.put(root(), "sheet", sheet(300, 5, -900), enamel(vec3(0.5, 0.5, 0.5), 0, 0.9))
      case kind
      of lowSun: result.light.sun = sunlight(Direction[World](sunFromAngles(70, 3)), vec3(90, 90, 90), degrees(0.5))
      of lamplit: result.light.air.pointLight(worldPoint(3, 1.2, -5), vec3(30, 24, 18), metres(0.05))
      else: result.art.put(root(), "panel", blockMesh(vec3(1, 0.02, 1)), enamel(vec3(0, 0, 0), 0, 1, glow = vec3(20, 16, 12)), moveBy(0, 1.6, -4))
    result.light.bounceSky = kind notin {lowSun, lamplit, panelLit}

let cfg = take(96, 32, 4, height = 72)
func at(im: Image; x, y: float): Vec3 =
  ## Mean of a small patch.
  let (w, h) = (im.width.int, im.height.int)
  var n = 0'f32
  for j in max(0, int(y * h.float) - 2)..min(h - 1, int(y * h.float) + 2):
    for i in max(0, int(x * w.float) - 12)..min(w - 1, int(x * w.float) + 12):
      for k in 0..2: result[k] += im.rgba[j * w + i][k].float32
      n += 1
  result = result * (1 / n)

suite "salt flat":
  test "sand stands no steeper than it can, and ends on flat ground":
    let m = duneWall(300, 900, detail = 0.4)
    m.validate()
    var top = 0'f32
    var steep, sand = 0
    for t in m.triangles:
      let a = m.vertices[t[0]].rawVec3
      let n = cross(m.vertices[t[1]].rawVec3 - a, m.vertices[t[2]].rawVec3 - a)
      if min(a[1], min(m.vertices[t[1]].rawVec3[1], m.vertices[t[2]].rawVec3[1])) < 0: continue
      inc sand
      check n[1] > 0
      if n[1] / length(n) < cos(degToRad(36'f32)): inc steep
    for v in m.vertices: top = max(top, v.rawVec3[1])
    check top in 250'f32..330'f32
    check steep * 100 < sand
    for i, v in m.varying: check v[0] in 0'f32..1'f32

  test "ground is level to the horizon and a wall is optional":
    let open = saltFlat()
    for v in open.ground.vertices: check v.rawVec3[1] == 0
    check open.dunes == nil and saltFlat(wallAt = 500).dunes != nil
    expect ValueError: discard saltCrust(water = 2)
    expect ValueError: discard saltFlat(wallAt = -1)

  test "plates have borders at zero and even widths":
    var lo = 1'f32
    var hi = 0'f32
    for i in 0..<4000:
      let d = dualPlates(vec3(float32(i mod 80) * 0.11'f32, float32(i div 80) * 0.13'f32, 0.5))
      check d >= 0
      lo = min(lo, d); hi = max(hi, d)
    check lo < 0.02 and hi in 0.35'f32..0.95'f32

  test "a clear layer never gives back more than it gets":
    let im = shot(glancing).expose(0, cfg, true).image
    for y in [0.30, 0.4, 0.6, 0.9]:
      let c = im.at(0.5, y)
      checkpoint $y & " " & $c
      when not defined(sculptPristine): check c[1] < 1.03
      check c[1] > 0.55

  test "a wet floor shows far things as hazy as they are":
    let im = shot(farWall).expose(0, cfg, true).image
    let wall = im.at(0.5, 0.44)
    let mirrored = im.at(0.5, 0.52)
    check wall[0] > 0.1  # The wall is in the picture.
    checkpoint $wall & " " & $mirrored
    for k in 0..2: check abs(wall[k] - mirrored[k]) < 0.12 * wall[k] + 0.02

when defined(animWithGl) and defined(sculptDevelopment) and not defined(sculptPristine):
  suite "salt flat on the GPU":
    test "matches the CPU":
      let card = openRenderer(RenderDevice.gpuResident, getEnv("SCULPT_GPU", "7900 XTX"))
      for kind in Kind:
        let cpu = shot(kind).expose(0, cfg, true).image
        let gpu = shot(kind).expose(0, cfg.usingRenderer(card), true).image
        for y in [0.2, 0.4, 0.44, 0.53, 0.6, 0.75, 0.9]:
          let a = cpu.at(0.5, y); let b = gpu.at(0.5, y)
          echo kind, " ", y, " cpu ", a, " gpu ", b
          for k in 0..2: check abs(a[k] - b[k]) < (if kind == glancing: 0.01 else: 0.04) * max(a[k], b[k]) + 0.002
      card.close()
