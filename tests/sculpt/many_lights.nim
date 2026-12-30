## Any number of lights must give the same picture on the GPU as on the CPU, and
## one more light must not multiply the cost. There used to be a cliff: up to 12
## glowing triangles each took a shadow ray on every bounce, so 6 panels traced
## four times slower than 7.
import std/[os, strutils, math]
import sculpt/[finalrender, render_device]
from sculpt/gpu_trace import buildPathTracerGlsl

let glsl = buildPathTracerGlsl()
doAssert "aimAt" in glsl and "emitterDensity" in glsl
doAssert "countsFlags.x <= 12u" notin glsl, "the small-count light branch is back"
echo "PASS one light sampler in the shader"

let quad = Mesh(vertices: @[localPoint(-0.5,-0.5,0),localPoint(0.5,-0.5,0),localPoint(0.5,0.5,0),localPoint(-0.5,0.5,0)],
  normals: @[localNormal(0,0,1),localNormal(0,0,1),localNormal(0,0,1),localNormal(0,0,1)],
  uv: @[[0'f32,0],[1'f32,0],[1'f32,1],[0'f32,1]],triangles: @[[0'i32,1,2],[0'i32,2,3]])

proc room(kind: string, n: int): Composition =
  ## Floor and back wall, a blocker, and n lights that add up to the same power.
  result = proc(t: Tick): Exposure =
    result = composeShot(t, worldPoint(0,1.4,5), worldPoint(0,0.8,0))
    result.light = meshLights(1)
    let paint = enamel(vec3(0.6,0.55,0.5))
    let down = pitch(radians(float32(PI/2)))
    result.art.put(root(), "floor", quad, paint, pitch(radians(float32(-PI/2)))*stretch(10,10,1))
    result.art.put(root(), "back", quad, paint, moveBy(0,2,-3)*stretch(10,4,1))
    result.art.put(root(), "card", quad, paint, moveBy(0.6,0.6,-0.5)*stretch(0.8,1.2,1))
    for i in 0..<n:
      let x = (i.float32+0.5)/n.float32*6-3
      let share = 1'f32/n.float32
      let tint = [vec3(1,0.7,0.4), vec3(0.5,0.7,1), vec3(1,0.95,0.9)][i mod 3]*share
      if kind == "panel":
        result.art.put(root(), "lamp" & $i, quad, enamel(vec3(0,0,0), glow = tint*40),
          moveBy(x,2.6,0.5)*down*stretch(0.6,0.6,1))
      else:
        result.light.air.pointLight(worldPoint(x,2.4,0.5), tint*14, metres(0.06))

when defined(animWithGl) and defined(sculptDevelopment) and not defined(sculptPristine):
  let card = openRenderer(RenderDevice.gpuResident,
    (if paramCount() > 0: paramStr(1) else: getEnv("SCULPT_GPU", "7900 XTX")))
  let cfg = take(160, 256, 8, height = 100)
  proc level(im: Image, x0, x1: float): Vec3 =
    let w = im.width.int
    let h = im.height.int
    var n = 0'f32
    for y in h div 3..<h:
      for x in int(x0*w.float)..<int(x1*w.float):
        for k in 0..2: result[k] += min(im.rgba[y*w+x][k].float32, 4)
        n += 1
    result = result*(1/n)
  for (kind, n) in [("panel",1), ("panel",6), ("panel",7), ("panel",20), ("point",1), ("point",9)]:
    let scene = room(kind, n)
    let cpu = scene.expose(0, cfg, true).image
    let gpu = scene.expose(0, cfg.usingRenderer(card), true).image
    var worst = 0'f32
    for band in [(0.0,0.34), (0.34,0.67), (0.67,1.0)]:
      let a = level(cpu, band[0], band[1])
      let b = level(gpu, band[0], band[1])
      for k in 0..2: worst = max(worst, abs(a[k]-b[k])/max(a[k],0.01))
    echo kind, " x", n, " largest difference from the CPU ", formatFloat(worst*100, ffDecimal, 2), "%"
    doAssert worst < 0.025, kind & " x" & $n & " is lit differently on the GPU"
  card.close()
  echo "PASS lights match the CPU at every count"
