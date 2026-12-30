## Point lights, spotlights and distance haze must act on the GPU as they do on
## the CPU. Without a GPU build this checks only what is sent to the card.
import std/[os, strutils]
import sculpt/[finalrender, render_device]
from sculpt/gpu_trace import gpuAir, missingOnGpu, buildPathTracerGlsl

let wall = Mesh(vertices: @[localPoint(-2,-2,0),localPoint(2,-2,0),localPoint(2,2,0),localPoint(-2,2,0)],
  normals: @[localNormal(0,0,1),localNormal(0,0,1),localNormal(0,0,1),localNormal(0,0,1)],
  uv: @[[0'f32,0],[1'f32,0],[1'f32,1],[0'f32,1]],triangles: @[[0'i32,1,2],[0'i32,2,3]])

let ground = Mesh(vertices: @[localPoint(-600,0,5),localPoint(600,0,5),localPoint(600,0,-900),localPoint(-600,0,-900)],
  normals: @[localNormal(0,1,0),localNormal(0,1,0),localNormal(0,1,0),localNormal(0,1,0)],
  uv: @[[0'f32,0],[1'f32,0],[1'f32,1],[0'f32,1]],triangles: @[[0'i32,1,2],[0'i32,2,3]])

proc dusk(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  ## Warm on one side, so a fade toward the wrong part of the sky shows up.
  let d = ray.rawVec3
  vec3(0.5+0.3*d[0],0.5,0.6+0.3*d[1])

type Kind = enum bulb, cone, throughMist, shadowed, none, thinAir, farAir, clouds

proc shot(kind: Kind): Composition =
  result = proc(t: Tick): Exposure =
    result = composeShot(t, worldPoint(0,0,3), worldPoint(0,0,0))
    result.light = meshLights(0)
    result.art.put(root(), "wall", wall, enamel(vec3(0.6,0.5,0.4)), moveBy(0,0,0))
    if kind == throughMist:
      result.light.air = mist(worldPoint(-3,-3,-1),worldPoint(3,3,2),0.4,vec3(0,0,0),[3,3,3])
    if kind == shadowed:
      result.art.put(root(), "card", wall, enamel(vec3(0.5,0.5,0.5)),
        moveBy(0.45,0,0.4)*stretch(0.1,0.1,1))
    if kind == clouds:
      result = composeShot(t, worldPoint(40,2,-25), worldPoint(39.2,2.7,-26.2))
      result.light = meshLights(0)
      result.light.environment = dusk
      result.light.openAir = airOver(dusk, vec3(0.4,0.5,-1), vec3(9,7,5), clouds = 0.5,
                                     wind = vec3(6,0,2), visibility = 0)
      result.art.put(root(), "ground", ground, enamel(vec3(0,0,0)), moveBy(0,0,0))
    if kind in {thinAir, farAir}:
      # Ground running from the camera's feet to 900 m, under an open sky. It
      # glows and takes no skylight, so only the haze can differ.
      result = composeShot(t, worldPoint(0,2,0), worldPoint(-0.3,1.2,-10))
      result.art.camera.farM = 2000
      result.light = meshLights(0)
      result.light.environment = dusk
      result.art.put(root(), "ground", ground, enamel(vec3(0,0,0),glow=vec3(0.3,0.2,0.1)),
        moveBy(0,0,0))
      if kind == thinAir:
        result.light.extinction = vec3(0.004,0.006,0.009)
        result.light.hazeStart = 5
      else:
        result.light.openAir = airOver(dusk, vec3(0.4,0.5,-1), vec3(0,0,0), clouds = 0, visibility = 900)
    case kind
    of none, thinAir, farAir, clouds: discard
    of cone: result.light.air.spotlight(worldPoint(0.6,0.4,1.2),worldPoint(0,0,0),vec3(3,2,1),degrees(24))
    else: result.light.air.pointLight(worldPoint(0.5,0.3,0.8),vec3(1.5,0.9,0.4),metres(0.08))

when defined(sculptPristine):
  doAssert not gpuAir
else:
  doAssert gpuAir
  doAssert "directLamps" in buildPathTracerGlsl()
  let lit = shot(cone)(Tick(0))
  let lanes = lit.light.air.lampLanes
  doAssert lanes.len == 1 and lanes[0][3][0] == 1 and lanes[0][2][0] == 3
  doAssert lanes[0][1][3] < lanes[0][2][3], "outer cone must be wider than the inner"
  doAssert "atmosphere" notin gpuLimitations(lit.art, lit.light)
  let misty = shot(throughMist)(Tick(0))
  let drawsMist = missingOnGpu(misty.light) == ""
  doAssert drawsMist or "atmosphere" in gpuLimitations(misty.art, misty.light)
  doAssert missingOnGpu(lit.light) == ""
  doAssert missingOnGpu(shot(farAir)(Tick(0)).light) == ""
  doAssert drawsMist or "mist" in missingOnGpu(misty.light)
  doAssert missingOnGpu(misty.light, ownAir = true) == ""
echo "PASS lamps reach the GPU buffers"

when defined(animWithGl) and defined(sculptDevelopment) and not defined(sculptPristine):
  let model = if paramCount() > 0: paramStr(1) else: getEnv("SCULPT_GPU", "7900 XTX")
  let card = openRenderer(RenderDevice.gpuResident, model)
  let cfg = take(96, 16, 4, height = 72)
  proc level(im: Image, x0, x1: float): Vec3 =
    ## Mean colour of a vertical band.
    let w = im.width.int
    let h = im.height.int
    var n = 0'f32
    for y in h div 4..<h*3 div 4:
      for x in int(x0*w.float)..<int(x1*w.float):
        let p = im.rgba[y*w+x]
        for k in 0..2: result[k] += p[k].float32
        n += 1
    result = result*(1/n)
  for kind in [bulb, cone, shadowed]:
    let scene = shot(kind)
    let cpu = scene.expose(0, cfg, true).image
    let gpu = scene.expose(0, cfg.usingRenderer(card), true).image
    for band in [(0.05,0.3),(0.3,0.7),(0.7,0.95)]:
      let a = level(cpu, band[0], band[1])
      let b = level(gpu, band[0], band[1])
      echo kind, " ", band, " cpu ", a, " gpu ", b
      for k in 0..2: doAssert abs(a[k]-b[k]) < 0.02*max(a[k],b[k])+0.0005, $kind & " differs between CPU and GPU"
  for kind in [thinAir, farAir]:
    let scene = shot(kind)
    let cpu = scene.expose(0, cfg, true).image
    let gpu = scene.expose(0, cfg.usingRenderer(card), true).image
    let w = cpu.width.int
    var worst = 0'f32
    for y in cpu.height.int*2 div 5..<cpu.height.int*9 div 10:
      var a, b: Vec3
      for x in 0..<w:
        for k in 0..2:
          a[k] += cpu.rgba[y*w+x][k].float32/w.float32
          b[k] += gpu.rgba[y*w+x][k].float32/w.float32
      for k in 0..2: worst = max(worst, abs(a[k]-b[k])/max(a[k],0.01))
    echo kind, " largest row difference ", worst
    doAssert worst < 0.015, $kind & " fades differently on the GPU"
  block:
    let scene = shot(clouds)
    let at = 48000 * 24 div 48000 * 30  # Half a minute in, so the wind has moved them.
    let cpu = scene.expose(at, cfg, true).image
    let gpu = scene.expose(at, cfg.usingRenderer(card), true).image
    var worst, lo, hi = 0'f32
    lo = 9
    for i, p in cpu.rgba:
      worst = max(worst, abs(p[1].float32-gpu.rgba[i][1].float32)/max(p[1].float32, 0.05))
      if p[1].float32 > 0: lo = min(lo, p[1].float32); hi = max(hi, p[1].float32)
    echo "clouds largest pixel difference ", worst, " brightness ", lo, " to ", hi
    doAssert hi > lo*1.25, "the test sky has no clouds"
    doAssert worst < 0.05, "clouds differ between CPU and GPU"
  let dark = level(shot(none).expose(0, cfg.usingRenderer(card), true).image, 0.3, 0.7)
  let bright = level(shot(bulb).expose(0, cfg.usingRenderer(card), true).image, 0.3, 0.7)
  doAssert bright[0] > dark[0]+0.05, "the lamp adds no light on the GPU"
  let dimmed = level(shot(throughMist).expose(0, cfg.usingRenderer(card), true).image, 0.3, 0.7)
  if drawsMist:
    let cpu = level(shot(throughMist).expose(0, cfg, true).image, 0.3, 0.7)
    echo "mist cpu ", cpu, " gpu ", dimmed
    for k in 0..2: doAssert abs(cpu[k]-dimmed[k]) < 0.03*cpu[k]+0.0005, "mist differs between CPU and GPU"
  else:
    # The light still dims on its way through mist the GPU does not draw:
    # exp(-0.4 per metre) over the 0.8 to 1.3 m between the lamp and this band.
    doAssert dimmed[0]/bright[0] in 0.6'f32..0.74'f32, $(dimmed[0]/bright[0])
  card.close()
  echo "PASS lamps and distance haze match the CPU on the GPU"
