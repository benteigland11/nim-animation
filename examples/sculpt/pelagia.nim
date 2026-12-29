## Pelagia · a drifting colony. Run this file directly with the standard film arguments.
import std/math
import ../../src/sculpt

const
  period = Tick(288000)
  contraction = track(cue(seconds(0), 0'f32, smoother), cue(seconds(0.27), 1'f32, smooth),
                      cue(seconds(0.74), 0.12'f32, smoother), cue(seconds(1), 0'f32))
  dolly = rail([worldPoint(-1.15, -0.7, 7.7), worldPoint(0.1, -0.96, 6.4),
                worldPoint(1.32, -0.52, 7.25), worldPoint(0.28, -0.18, 8.2)], closed = true)
  amber = vec3(1, 0.095, 0.025)
  honey = vec3(1, 0.38, 0.11)
  pearl = vec3(1, 0.8, 0.54)

func water(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.raises: [].} =
  let time = cycle(tick, period)*Turn
  let y = ray.y
  let x = ray.x
  let a = (x-0.3'f32)/(1.38'f32-y)
  let ripples = 0.49'f32+0.18'f32*sin(39*a+time)+0.17'f32*sin(84*a-2*time)+
                0.13'f32*sin(127*a+time)+0.03'f32*sin(359*a+3*time)
  let light = exp(4.3'f32*y-3.4'f32*(x-0.32'f32)*(x-0.32'f32))
  vec3(0.00025, 0.002, 0.008) + vec3(0.003, 0.105, 0.156) * (light*(0.54'f32+0.71'f32*ripples))

func membrane(p: ShadingPoint, s: var SurfaceResponse) {.raises: [].} =
  let a = Turn*p.u
  let v = p.v
  let vein = sin(8*a + 0.23*sin(19*v+4*a)+0.13*sin(43*v+12*a))
  let line = exp(-vein*vein*105)
  let ribs = 0.5'f32+0.5'f32*cos(16*a + 0.5*sin(11*v))
  let edge = pow(max(0'f32, 1-p.facing), 2'f32)
  let lace = 0.5'f32+0.5'f32*cos(64*a+1.6*sin(31*v))
  let dots = max(0'f32, sin(86*a+1.1*sin(65*v))*cos(95*v+sin(73*a)))
  let dust = pow(dots, 12'f32)
  let rim = ease(0.88, 0.995, v)
  let heart = ease(0.55, 0.04, v)
  let stream = 0.5'f32+0.5'f32*cos(15*v-Turn*cycle(p.tick,period)*4+sin(12*a))
  s.opacity = min(1'f32, 0.17'f32+0.33'f32*edge+0.19'f32*ribs+0.41'f32*rim+0.16'f32*line+0.3'f32*dust)
  s.emission = amber*(0.26'f32+0.65'f32*ribs+0.5'f32*line+stream*0.17'f32)+
    honey*(0.34'f32*heart+1.4'f32*rim*lace+1.35'f32*edge) + pearl*(dust*3.5'f32+line*stream*0.74'f32)

func ruffle(p: ShadingPoint, s: var SurfaceResponse) {.raises: [].} =
  let edge = abs(2*p.u-1)
  let fold = 0.5'f32+0.5'f32*sin(p.v*147+edge*6)
  s.emission = (honey*(0.15'f32+edge*0.42'f32)+pearl*pow(edge, 12'f32))*(0.45'f32+fold*0.6'f32)
  s.opacity = 0.4'f32+0.4'f32*edge

const
  jelly = enamel(vec3(0.21, 0.023, 0.007), 0.1, 0.54).coated(shader = membrane)
  frill = enamel(vec3(0.38, 0.075, 0.031), 0.08, 0.52).coated(shader = ruffle)
  nerve = enamel(amber, 0.23, 0.39, glow = honey*1.4'f32)
  cord = enamel(vec3(0.59, 0.15, 0.06), 0.1, 0.61, glow = amber*0.51'f32)
  light = enamel(honey, glow = pearl*2.8'f32)

func pulse(a: float32): float32 =
  let u = a/Turn*3
  contraction.at(seconds(u-floor(u)))

func cap(u, v, time: float32): Point[Local] =
  let a = Turn*u
  let theta = 1.81'f32*v
  let pump = pulse(time-0.09'f32*v)
  let fluting = 0.014'f32*cos(16*a)+0.012'f32*cos(32*a)
  let r = sin(theta)*(1.19'f32+fluting*v-0.27'f32*pump*v*v+0.055'f32*sin(a*4+time)*v)
  let h = (cos(theta)+0.22'f32)*(0.78'f32+0.19'f32*pump) +
    v*v*v*(0.085'f32*cos(a*16)+0.023'f32*cos(a*48)+0.04'f32*cos(5*a+2*time))
  localPoint(r*cos(a), h, r*sin(a))

proc animal(art: var Sculpture, id: string, pose: Pose, time: float32, hero: bool) =
  let base = child(root(), id, pose)
  let segments = if hero: 256 else: 96
  let dome = patch(segments, if hero: 56 else: 18,
    proc(u, v: float32): Point[Local] = cap(u, v, time), true)
  let edge = sweep(proc(t: float32): Point[Local] = cap(t, 1, time), 0.009, segments, 6)
  let core = patch(48, 22, proc(u, v: float32): Point[Local] =
    let a = u*Turn
    let r = 0.165'f32 + 0.091'f32*sin(v*Turn*0.5'f32)
    let k = 0.52'f32+0.074'f32*sin(time*3+a*2)
    localPoint(0.24+r*cos(a), k+0.21*cos(Turn*0.5*v)+0.09*sin(3*a+time), r*sin(a)*0.74), true)
  let bud = ball(0.029, 8, 6)
  assembly art, base:
    part "veil", dome, jelly
    part "scallops", edge, nerve
    radial "lobes", 4, j:
      part "organ", core, frill
    repeatAlong "beads", 48, j, translation[Local, Local](cap(j.float32/48, 1, time).rawVec3):
      part "pearl", bud, light
  let count = if hero: 44 else: 17
  for item in scatter(count, 189):
    let u = item.index.float32/count.float32
    let a = u*Turn
    let span = item.draw(0, 1.58, 4.85)
    let speed = item.draw(1, 2.5, 5.8)
    let thickness = item.draw(2, 0.003, 0.011)
    let wave = item.draw(3, 0, Turn)
    let filament = sweep(proc(v: float32): Point[Local] =
      let s = v*span
      let q = time-s*0.22'f32
      let anchor = cap(u, 1, q)
      let flutter = 0.17'f32*sin(s*speed-2*time+wave)
      anchor+localOffset(v*(flutter+0.42*sin(2*s-time+a)+0.61*sin(time-1.7*s)-0.4),
        -s+v*0.12*sin(4*s-time+wave), v*(0.25*cos(s*2-time+a)+0.33*sin(time-s*2.3+wave))),
      proc(v: float32): float32 = thickness*(1-0.91'f32*v), if hero: 72 else: 26, 5)
    assembly art, base:
      part "filament" & $item.index, filament, (if item.index mod 5 == 0: nerve else: cord)
  for i in 0..<(if hero: 8 else: 4):
    let a = Turn*i.float32/(if hero: 8'f32 else: 4'f32)
    let span = 2.24'f32+0.62'f32*sin(3*a+0.87)
    let arm = skin(proc(v: float32): Point[Local] =
      let s = span*v
      let r = 0.17'f32+0.25'f32*v+0.15'f32*sin(s*4+a+time)
      localPoint(r*cos(a+1.5*s-time)+v*0.34*sin(time-s*1.8), 0.36-s,
                 r*sin(a+1.5*s-time)+v*0.12*cos(time-3*s)),
      proc(u,v: float32): array[2,float32] =
        let w = (2*u-1)*(0.146'f32+0.061'f32*sin(v*17+time+a))*(1-0.9'f32*v)
        let t = 12*v+a+sin(12*v-time)+0.71'f32*sin(107*v+a)*abs(2*u-1)
        [w*cos(t), w*sin(t)], if hero: 150 else: 56, 7, false, vec3(1, 0, 0))
    assembly art, base:
      part "plume" & $i, arm, frill

proc pelagia*(tick: Tick): Exposure =
  let p = cycle(tick, period)
  let t = p*Turn
  let lift = 0.34'f32*sin(t-1.3)+0.135'f32*sin(3*t-0.8)
  let target = worldPoint(0, 0.04+0.78*lift, 0)
  result = composeShot(tick, dolly.travel(p), target, degrees(36))
  result.light.environment = water
  result.light.key = vec3(0.36, 0.45, 0.57)
  result.light.rim = vec3(0.54, 0.73, 0.94)
  result.light.fill = vec3(0.12, 0.21, 0.39)
  result.light.extinction = vec3(0.46, 0.32, 0.21)
  result.light.hazeStart = 6.9
  result.light.aperture = 0.029
  result.light.bloom = 0.16
  result.light.vignette = 0.58
  result.light.exposure = 0.85
  let angle = -0.47'f32+0.16'f32*cos(t)
  result.art.animal("lead", moveBy(0.67+0.31*sin(t), 0.49+lift, 0)*roll(radians(angle))*
    pitch(radians(-0.16+0.22*sin(t)))*yaw(radians(0.42*sin(t))), t, true)
  for i, pos in [vec3(-3.85, -0.69, -4.2), vec3(-2.88, 1.77, -6.9), vec3(4.55, -0.51, -5.5),
                 vec3(3.27, 2.75, -9.2), vec3(-6.2, 0.45, -9.5)]:
    let q = t+i.float32*1.57
    let size = 0.73'f32+0.18'f32*cos(2.6*i.float32)
    result.art.animal("drifter" & $i, moveBy(pos[0]+0.41*sin(q), pos[1]+0.6*cos(q)+0.16*sin(q*3), pos[2])*
      roll(radians(0.43*sin(q+1.3)-0.14))*pitch(radians(0.51*cos(q)))*stretch(size,size,size), q, false)
  let mote = ball(1, 6, 4)
  for v in scatter(1900, 41):
    let a = t+v.draw(0,0,Turn)
    let depth = v.draw(1,-9,4.5)
    let pos = moveBy(v.draw(2,-8,8)+0.45*sin(a), v.draw(3,-4,4)+0.29*cos(a), depth+0.17*cos(2*a))
    let size = v.draw(4,0.003,0.016)
    let shine = 0.084'f32+pow(v.draw(5), 4'f32)*1.67'f32
    let tint = if v.index mod 6 == 0: honey else: vec3(0.19, 0.78, 0.96)
    assembly result.art, root():
      part "plankton" & $v.index, mote, enamel(tint*0.05'f32, glow = tint*shine), pos*stretch(size,size,size)

when isMainModule: film(pelagia)
