## A study in pleats. Traveling deformation, no state or numerical integration.
import std/math
import ../../src/sculpt/studio

proc jacquard(u, v: float32, tick: Tick, dye, glow: var Vec3) {.raises: [].} =
  let hem = min(v, 1-v)
  let line = 0.5'f32 + 0.5'f32*cos(150*Turn*v)
  let weft = 0.5'f32 + 0.5'f32*sin(Turn*(u*110+v*2))
  dye = dye*(0.78'f32 + 0.15'f32*line + 0.07'f32*weft)
  if abs(hem-0.038) < 0.002 or hem < 0.005:
    dye = vec3(0.95, 0.43, 0.135)
  elif hem < 0.032:
    dye = dye*0.45'f32

proc onyx(u, v: float32, tick: Tick, dye, emission: var Vec3) {.raises: [].} =
  let a = Turn*u
  let seam = sin(Turn*v*4+sin(4*a)+0.5*sin(9*a+v*17)) + 0.35*sin(a*3+59*v)
  dye = dye*(0.84'f32+0.36'f32*seam)
  let band = abs(v-0.5'f32)
  if abs(band-0.26) < 0.0017 or abs(band-0.269) < 0.0008 or
     (band > 0.045 and band < 0.066 and cos(a*96) > 0.86):
    dye = vec3(0.66, 0.24, 0.065)
    emission = dye*0.32'f32

const
  silk = [
    enamel(vec3(0.53, 0.004, 0.002), 0.09, 0.58, vec3(1, 0.082, 0.012), 0.84, pigment = jacquard),
    enamel(vec3(0.077, 0.0015, 0.006), 0.22, 0.46, vec3(0.5, 0.003, 0.001), 0.83, pigment = jacquard),
    enamel(vec3(0.71, 0.012, 0.003), 0.1, 0.62, vec3(0.93, 0.128, 0.014), 0.75, pigment = jacquard)]
  hair = enamel(vec3(0.85, 0.32, 0.075), 0.86, 0.18)
  lacquer = enamel(vec3(0.008, 0.007, 0.011), 0.77, 0.19, pigment = onyx)
  coral = enamel(vec3(0.65, 0.016, 0.002), 0.45, 0.33)

proc silkPoint(layer: int, u, v, time: float32): Point[Local] =
  let t = (u-0.5'f32)*18
  let i = float32(layer)
  let ripple = 0.32'f32*sin(time-0.97*t+2*i)
  let wave = 0.84'f32*sin(t*0.89-time+3.0*i)+0.35'f32*sin(t*1.4-time*2+i)
  let tilt = 1.7'f32*sin(0.76*t-time+1.7*i)+ripple+0.84'f32*i
  let span = (v*2-1)*(1.15'f32+0.33'f32*cos(0.96*t-time*2+i))
  let bias = 0.48'f32*cos(span*2+time-t*0.77)
  let pleat = sin(24*Turn*v+0.8*sin(t-time)+bias)
  let fold = 0.021'f32*pleat+0.14'f32*sin(4*Turn*v+0.52*t-time)+0.16'f32*span*span
  let x = t+span*0.36'f32*sin(time-0.37*t)
  let y = wave + span*cos(tilt)-fold*sin(tilt)
  let z = span*sin(tilt)+fold*cos(tilt)
  case layer
  of 0: localPoint(x, y*0.69-1.23-0.15*t, z*0.65+1.96)
  of 1: localPoint(x, y*0.91+0.36+0.16*t, z*0.69-2.0)
  else: localPoint(x, y+0.85-0.1*t, z*0.72-3.86)

proc fibre(layer, index: int, time: float32): Mesh =
  let i = float32(index)
  sweep(proc(u: float32): Point[Local] =
    let pt = silkPoint(layer, u, 1, time)
    let t = Turn*u
    let f = 0.05'f32+0.038'f32*i
    pt + localOffset(0, f*(sin(2*t-time+i*0.07)+1.4), f*cos(t*2-time)),
    0.0045'f32, 216, 5)

proc textile*(tick: Tick): tuple[art: Sculpture, light: Studio] =
  let time = Turn*phase(tick, Tick(288000))
  let eye = worldPoint(0.57*sin(time), 0.35*cos(time), 10.6+0.45*sin(time))
  var art = Sculpture(tick: tick, camera: Camera(eye: eye, target: worldPoint(0, 0, 0),
    up: worldDirection(0, 1, 0), vfovRad: 0.51, nearM: 0.1, farM: 65))
  let center = moveBy(0.23*sin(time), 0.25+0.18*cos(time), 0)
  let moon = ball(0.91, 96, 60)
  let circle = torus(0.916, 0.008, 160, 8)
  let bead = ball(0.092, 24, 16)
  assembly art, root():
    group "eclipse", center*roll(radians(0.57+0.35*cos(time)))*pitch(radians(0.38*sin(time))):
      part "lacquer", moon, lacquer, yaw(radians(time))
      part "longitude", circle, hair
      part "meridian", circle, hair, moveBy(0, 0.065, 0)
      group "grains", yaw(radians(-time)):
        radial "satellite", 7, i:
          part "seed", bead, coral, moveBy(1.16, 0, 0)
  for layer in 0..2:
    let ribbon = patch(240, 216, proc(u, v: float32): Point[Local] = silkPoint(layer, u, v, time))
    assembly art, root():
      group "fabric" & $layer, identity[Local, Local]():
        part "silk", ribbon, silk[layer]
        repeatAlong "warp", 7, j, identity[Local, Local]():
          part "gold", fibre(layer, j, time), hair
  var sky = atelier()
  sky.zenith = vec3(0.98, 0.84, 0.71)
  sky.horizon = vec3(1.82, 1.53, 1.27)
  sky.key = vec3(1.87, 1.73, 1.61)
  sky.fill = vec3(0.94, 0.63, 0.48)
  sky.rim = vec3(1.89, 1.21, 0.87)
  sky.focus = 9.7
  sky.aperture = 0.035
  sky.exposure = 0.93
  sky.vignette = 0.23
  sky.bloom = 0.022
  (art, sky)
