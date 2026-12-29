## Switchyard · elevated traffic above a vertical city.
import std/math
import ../../src/sculpt

const
  loop = Tick(192000)
  route = rail([localPoint(-8, 1.5, 3), localPoint(-3, 0.92, 2.1),
    localPoint(0, 0.43, 1.6), localPoint(2.3, 0.3, 0.38), localPoint(2.5, 0.65, -1.56),
    localPoint(0.8, 1.26, -2.8), localPoint(-3.4, 1.64, -3.5), localPoint(-5.76, 1.37, -7.4),
    localPoint(-2, 1.0, -10), localPoint(8, 1.4, -10), localPoint(12,1.3,1.4),
    localPoint(0, 2, 11.9), localPoint(-10, 1.8, 8.3)], closed = true)
  framing = track(cue(seconds(0), degrees(36), smoother), cue(seconds(2.24), degrees(30), smoother),
                  cue(seconds(4), degrees(36)))
  cold = vec3(0.025, 0.61, 1.0)
  sun = vec3(1.0, 0.19, 0.013)
  peach = vec3(1, 0.59, 0.17)
  steel = enamel(vec3(0.075,0.115,0.24), 0.83, 0.36)
  black = enamel(vec3(0.018,0.021,0.055), 0.82, 0.35)
  safety = enamel(vec3(0.58,0.015,0.004), glow = vec3(3.6,0.012,0.001))
  stripe = enamel(cold, glow = cold*1.14'f32)

func skyline(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.raises: [].} =
  let band = exp(-abs(ray.y+0.022'f32)*6.9'f32)
  let glow = exp(-12.0'f32*(ray.x-0.31'f32)*(ray.x-0.31'f32))
  vec3(0.018,0.026,0.098) + vec3(0.12,0.059,0.16)*(band*band) +
    vec3(0.44,0.07,0.013)*(glow*band*band*band)

func windows(p: ShadingPoint, s: var SurfaceResponse) {.raises: [].} =
  if abs(p.normal.y) > 0.85: return
  let x = p.position.x+p.position.z
  let y = p.position.y
  let a = (x+100)*12
  let b = (y+100)*13
  let unit = tile(395, int32(floor(a)), int32(floor(b)))
  let lamp = unit.draw(0)
  let edge = min(p.u,1-p.u)
  if edge < 0.045 or a-floor(a) < 0.26 or b-floor(b) < 0.43: return
  if lamp > 0.64:
    let hue = if unit.draw(1) < 0.6: cold else: peach
    s.emission = hue*(0.045'f32+0.38'f32*pow(unit.draw(2), 5'f32))

func streak(p: ShadingPoint, s: var SurfaceResponse) {.raises: [].} =
  let a = 1-p.v
  s.emission = s.emission*(0.1'f32+a*a)
  s.opacity = 0.62'f32+0.38'f32*a

proc switchyard*(tick: Tick): Exposure =
  let p = cycle(tick, loop)
  let t = p*Turn
  let eye = worldPoint(1.21*sin(t)-0.53, 2.39+0.41*cos(t), 6.74+0.51*cos(t))
  result = composeShot(tick, eye, worldPoint(0.24, 0.55, -0.72), framing.at(seconds(4*p)))
  result.light.environment = skyline
  result.light.key = vec3(0.39, 0.49, 1.14)
  result.light.rim = vec3(0.93, 0.21, 0.055)
  result.light.fill = vec3(0.26, 0.22, 0.52)
  result.light.extinction = vec3(0.109, 0.11, 0.15)
  result.light.hazeStart = 6.4
  result.light.aperture = 0.012
  result.light.bloom = 0.43
  result.light.vignette = 0.71
  result.light.exposure = 0.78
  let tower = blockMesh(bevel = metres(0.035), segments = 1)
  let blocky = blockMesh()
  let bulb = ball(0.017, 8, 4)
  # Leave room for the bridge, including antenna tips on nearby roofs.
  var corridor: array[768, Point[Local]]
  for i, knot in corridor.mpairs: knot = route.travel(i.float32/corridor.len.float32)
  for c in scatter(32*31, 1298):
    let x = (float32(c.index mod 32)-15.5'f32)*0.97'f32 + c.draw(0,-0.08,0.08)
    let z = (3.3'f32-float32(c.index div 32))*0.94'f32 + c.draw(1,-0.14,0.14)
    let high = c.draw(2)
    var y = -0.55'f32-2.8'f32*high+ease(-2,-12,z)*c.draw(3,0,6.35) +
            ease(2.9,4.75,abs(x))*c.draw(4,0,5.8)
    for point in corridor:
      if abs(point.x-x) < 1.11 and abs(point.z-z) < 1.11:
        y = min(y, point.y-1.19'f32)
    let w = c.draw(5,0.38,0.81)
    let d = c.draw(6,0.4,0.76)
    let height = y+5
    let mat = enamel(vec3(0.047,0.064,0.135)*c.draw(7,0.11,1.2),0.73,0.51).coated(shader=windows)
    let base = child(root(), "tower" & $c.index, moveBy(x,y,z))
    assembly result.art, base:
      part "facade", tower, mat, moveBy(0,-height/2,0)*stretch(w,height,d)
      part "crown", blocky, black, stretch(w*1.05,0.064,d*1.05)
      part "roof", blocky, steel, moveBy(0,0.056,0)*stretch(w*0.71,0.087,d*0.61)
    if high < 0.48:
      let h = c.draw(8,0.14,0.76)
      assembly result.art, base:
        part "antenna", blocky, steel, moveBy(0,h/2,0)*stretch(0.015,h,0.015)
        part "beacon", bulb, safety, moveBy(0,h,0)
    if c.draw(9) > 0.72:
      assembly result.art, base:
        part "trim", blocky, (if high < 0.45: safety else: stripe), moveBy(0,-0.09,0)*stretch(w*1.015,0.017,d*1.015)
  let arch = sweep(proc(u: float32): Point[Local] =
    let a = Turn*0.5'f32*u
    localPoint(0.57*cos(a), -0.13+0.69*sin(a), 0), 0.036, 28, 7)
  let halo = sweep(proc(u: float32): Point[Local] =
    let a = Turn*0.5'f32*u
    localPoint(0.522*cos(a), -0.13+0.642*sin(a), 0.012), 0.009, 28, 5)
  proc archLight(i: int): Finish =
    let gate = (i.float32+0.25'f32)/32
    let signal = pow(0.5'f32+0.5'f32*cos(4*Turn*(gate-p)), 10'f32)
    enamel(vec3(0.55,0.26,0.12), glow = vec3(1.7,0.51,0.18)+cold*(signal*6))
  let main = child(root(), "causeway", identity[Local,Local]())
  let deck = patch(700, 1, proc(u, v: float32): Point[Local] =
    apply(route.follow(u), localPoint(0.96*(v-0.5), -0.135, 0)), true)
  assembly result.art, main:
    part "deck", deck, steel
    repeatAlong "station", 32, j, route.follow((j.float32+0.25'f32)/32):
      part "column", tower, steel, moveBy(0,-3.61,0)*stretch(0.24,6.98,0.23)
      part "crosshead", tower, steel, moveBy(0,-0.19,0)*stretch(1.24,0.134,0.21)
      part "beacon", blocky, safety, moveBy(0,-0.21,0)*stretch(1.25,0.029,0.216)
      part "gate", arch, steel
      part "lantern", halo, archLight(j)
  for lane in [-1,1]:
    let sign = lane.float32
    let center = sign*0.226'f32
    let guide = child(root(), "guide" & $lane, identity[Local,Local]())
    for k in [-1,1]:
      let offset = localPoint(center+k.float32*0.176, -0.082, 0)
      let beam = sweep(proc(u: float32): Point[Local] = apply(route.follow(u), offset), 0.021, 520, 6)
      assembly result.art, guide:
        part "rail" & $k, beam, steel
    assembly result.art, guide:
      repeatAlong "tie", 230, j, route.follow(j.float32/230):
        part "brace", blocky, black, moveBy(center,-0.11,0)*stretch(0.409,0.036,0.058)
        part "signal", blocky, (if lane == 1: stripe else: safety),
          moveBy(center*1.81,-0.085,0)*stretch(0.018,0.017,0.056)
    for item in scatter(35, uint32(91+lane)):
      let bias = (item.index.float32+item.draw(0,0,0.67))/35
      let lateral = center+item.draw(1,-0.113,0.113)
      let height = item.draw(2,0.007,0.136)
      let tint = if lane == 1: cold else: (if item.draw(3) < 0.65: sun else: peach)
      let duration = item.draw(4,0.09,0.42)
      let here = localPoint(lateral,height,0)
      let tail = trail(proc(at: Tick): Point[Local] =
        apply(route.follow(bias+sign*cycle(at,loop)), here), tick, seconds(duration))
      let path = sweep(tail, proc(v: float32): float32 = 0.0115'f32*(1-0.86'f32*v), 38, 5)
      let dye = enamel(tint, glow = tint*item.draw(5,3,9)).coated(shader = streak)
      let pos = route.follow(bias+sign*p)*moveBy(lateral,height,0)
      assembly result.art, guide:
        group "vehicle" & $item.index, pos:
          part "hull", tower, black, stretch(0.074,0.048,0.238)
          part "thruster", bulb, enamel(tint,glow = tint*12), moveBy(0,0,-0.089*sign)*stretch(1.5,0.72,1)
        part "stream" & $item.index, path, dye

when isMainModule: film(switchyard)
