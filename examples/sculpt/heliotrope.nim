## An enamel orrery. All objects and movements derive from a sampled tick.
import std/math
import ../../src/sculpt/studio

proc cloisonne(u, v: float32, tick: Tick, dye, emission: var Vec3) {.raises: [].} =
  # Chased lines curve along each blade. Vary the enamel thickness from root to tip.
  let side = abs(v*2-1)
  let cut = u*25 - side*3.4'f32 + side*side*0.9'f32
  let vein = pow(0.5'f32+0.5'f32*cos(Turn*cut), 9'f32)
  let glint = sin(0.5'f32*Turn*u)*sin(0.5'f32*Turn*u)
  let inset = ease(0.02, 0.09, side)*ease(0.97, 0.87, side)
  dye = dye*(0.36'f32 + 0.58'f32*glint + 0.12'f32*u - 0.28'f32*vein*inset)
  let band = abs(side-0.88'f32-0.045'f32*sin(Turn*u))
  if band < 0.009 and u > 0.1 and u < 0.93:
    dye = vec3(0.72, 0.38, 0.09)
  let wave = 0.5'f32-0.5'f32*cos(float32((int64(tick) mod 384000 + 384000) mod 384000)/384000'f32*Turn)
  let glow = ease(0.11, 0.44, wave)*pow(max(0'f32, 1-abs(cut-29*wave+2)*0.24'f32), 3'f32)
  emission = vec3(0.06, 0.62, 0.52)*(inset*vein*glow)

proc plasma(u, v: float32, tick: Tick, dye, emission: var Vec3) {.raises: [].} =
  let a = Turn*float32((int64(tick) mod 384000 + 384000) mod 384000)/384000'f32
  let q = 6*Turn*u + 3*sin(4*Turn*v+a)+3*a
  let f = 0.5'f32+0.5'f32*cos(Turn*v*16+2.5*sin(q)+3*sin(2*Turn*u-a))
  emission = vec3(1, 0.4+0.33*f, 0.09+0.15*f)*(1.45'f32+1.6'f32*f+0.7'f32*sin(q))

const
  gold = enamel(vec3(0.92, 0.49, 0.145), 0.94, 0.19)
  brass = enamel(vec3(0.51, 0.238, 0.077), 0.88, 0.34)
  obsidian = enamel(vec3(0.023, 0.041, 0.055), 0.88, 0.21)
  veining = enamel(vec3(0.035, 0.35, 0.34), 0.72, 0.26)
  sun = enamel(vec3(1, 0.56, 0.11), 0.25, 0.23, glow = vec3(4.8, 1.85, 0.29), pigment = plasma)
  pearl = enamel(vec3(0.82, 0.53, 0.22), 0.73, 0.2, glow = vec3(1.65, 0.64, 0.12))
  glaze = [
    enamel(vec3(0.009, 0.067, 0.145), 0.75, 0.26, vec3(0.07, 0.36, 0.47), 0.6, pigment = cloisonne),
    enamel(vec3(0.009, 0.17, 0.235), 0.68, 0.24, vec3(0.055, 0.53, 0.43), 0.7, pigment = cloisonne),
    enamel(vec3(0.026, 0.29, 0.31), 0.64, 0.22, vec3(0.38, 0.62, 0.33), 0.65, pigment = cloisonne)]

proc leafAt(u, v: float32): Point[Local] =
  let s = sin(0.5'f32*Turn*u)
  let w = 0.015'f32 + 0.37'f32*pow(s.max(0), 0.82'f32)*(0.68'f32+0.68'f32*u)
  let x = 1.88'f32*u
  let y = 0.25'f32*s + 0.12'f32*u*u + w*(0.59'f32*v*v - 0.18'f32*abs(v)) - 0.27'f32*u*v*w
  localPoint(x, y, w*v)

proc threadAt(v: float32, thickness: float32): Mesh =
  sweep(proc(u: float32): Point[Local] = leafAt(u, v)+localOffset(0, thickness*0.28'f32, 0),
        thickness, 40, 6)

proc flower*(tick: Tick): tuple[art: Sculpture, light: Studio] =
  let angle = Turn*phase(tick, Tick(384000))
  let bloom = 0.5'f32-0.5'f32*cos(angle)
  let lift = ease(0.08, 0.94, bloom)
  let az = 0.58'f32+0.38'f32*sin(angle)
  let alt = 0.32'f32+0.78'f32*lift
  let radius = 6.15'f32+4.55'f32*ease(0.08, 0.76, bloom)
  let target = 0.86'f32-1.06'f32*ease(0.06, 0.74, bloom)
  var art = Sculpture(tick: tick, camera: Camera(
    eye: worldPoint(radius*cos(alt)*sin(az), target+radius*sin(alt), radius*cos(alt)*cos(az)),
    target: worldPoint(0, target, 0), up: worldDirection(0, 1, 0), vfovRad: 0.53, nearM: 0.05, farM: 60))
  let leaf = patch(42, 24, proc(u, v: float32): Point[Local] = leafAt(u, 2*v-1))
  let spine = threadAt(0, 0.010)
  let right = threadAt(1, 0.010)
  let left = threadAt(-1, 0.010)
  let stripe = threadAt(0.8, 0.004)
  let bead = ball(0.026, 12, 8)
  let small = ball(0.012, 10, 6)
  let lens = ball(0.29, 96, 60)
  let base = revolve(@[(0.03'f32, -1.68'f32), (0.42'f32, -1.46'f32),
    (0.68'f32, -1.19'f32), (0.81'f32, -0.94'f32), (0.81'f32, -0.86'f32),
    (0.77'f32, -0.79'f32), (0.49'f32, -0.6'f32), (0.41'f32, -0.37'f32),
    (0.5'f32, -0.26'f32), (0.65'f32, -0.18'f32), (0.65'f32, -0.12'f32), (0.01'f32, -0.12'f32)])
  let orbit = torus(0.49, 0.014, 100, 10)
  let mark = sweep(proc(u: float32): Point[Local] = localPoint(0.75+0.065*u, -0.79-0.07*u, 0), 0.007, 2, 6)
  let stalk = sweep(proc(u: float32): Point[Local] =
    localPoint(0.32+0.23*u, 0.01+0.53*u, 0.14*sin(u*3.14)), 0.006, 18, 6)
  let sunHeight = 0.55'f32+0.38'f32*lift
  assembly art, root():
    group "calyx", yaw(radians(-angle)):
      part "shell", base, obsidian
      part "lip", torus(0.648, 0.035), gold, moveBy(0, -0.144, 0)
      part "crown", torus(0.8, 0.034), brass, moveBy(0, -0.875, 0)
      part "rim", torus(0.79, 0.017), gold, moveBy(0, -0.98, 0)
      radial "indices", 100, index:
        part "cut", mark, gold
      radial "pins", 40, pin:
        part "bead", bead, brass, moveBy(0.81, -0.93, 0)
    group "sun", moveBy(0, sunHeight, 0)*yaw(radians(angle)):
      part "light", lens, sun
      part "equator", orbit, gold, roll(radians(0.42+angle))
      part "meridian", orbit, brass, pitch(radians(1.15-angle))*stretch(1.14, 1.14, 1.14)
      group "astrolabe", roll(radians(0.42+angle)):
        radial "hour", 24, i:
          part "stone", bead, pearl, moveBy(0.49, 0, 0)
    group "pistil", yaw(radians(angle)):
      radial "filament", 30, k:
        part "wire", stalk, gold
        part "tip", bead, pearl, moveBy(0.55, 0.54, 0)
  for layer in 0..2:
    let k = layer.float32
    let open = ease(0.025+0.14*k, 0.69+0.145*k, bloom)
    let size = 1'f32-k*0.18'f32
    let spread = 1.26'f32-0.025'f32*k-open*(1.41'f32-0.31'f32*k)
    let basePose = yaw(radians(k*0.237+0.18*sin(angle)+k*open*0.32))
    assembly art, root():
      group "whorl" & $layer, basePose:
        radial "blade", 14, i:
          group "hinge", moveBy(0.61-0.1*k, -0.1+0.092*k, 0)*roll(radians(spread+0.023*sin(
              i.float32*Turn/7+angle)))*pitch(radians(0.48-0.27*open))*stretch(size, size, size):
            part "enamel", leaf, glaze[layer]
            part "ridge", spine, gold
            part "edgeA", right, gold
            part "edgeB", left, brass
            part "fillet", stripe, veining
            part "tip", bead, gold, moveBy(1.88, 0.12, 0)
            repeatAlong "stud", 7, j, translation[Local, Local](leafAt(0.25+0.075*j.float32,
                -0.82).rawVec3):
              part "dot", small, gold
  let track = torus(3.05, 0.009, 220, 8)
  let rail = torus(3.14, 0.006, 220, 8)
  let marker = sweep(proc(u: float32): Point[Local] = localPoint(3.05+u*0.09, 0, 0), 0.006, 1, 6)
  let satellite = ball(0.065, 16, 10)
  let axis = pitch(radians(0.19+0.16*cos(angle)))*roll(radians(-0.22))*yaw(radians(angle))
  assembly art, root():
    group "ecliptic", moveBy(0, -0.25, 0)*axis:
      part "track", track, brass
      part "rail", rail, brass
      radial "gradations", 144, markIndex:
        part "degree", marker, gold
      radial "phases", 12, moon:
        part "moon", satellite, gold, moveBy(3.05, 0, 0)
        part "pin", bead, pearl, moveBy(3.05, 0.062, 0)
    group "orbit", moveBy(0, -0.52, 0)*pitch(radians(-0.21))*roll(radians(0.18))*yaw(radians(-angle)):
      part "rail", rail, brass, stretch(1.15, 1.15, 1.15)
      radial "moons", 6, m:
        part "stone", satellite, pearl, moveBy(3.61, 0, 0)
        part "satellite", small, gold, moveBy(3.607, 0, 0.18)
  # Fine airborne brass filings on independent, periodic paths.
  var seed = 427'u32
  proc rand(): float32 =
    seed = seed*1664525'u32+1013904223'u32
    float32(seed shr 8)*(1'f32/16777216)
  let dust = ball(1, 6, 4)
  for i in 0..<450:
    let a = rand()*Turn + sin(angle+float32(i))*0.2
    let r = 2.7'f32+rand()*4.6'f32
    let h = rand()*6-3.7'f32+sin(angle+a)*0.32'f32
    let size = (0.0025'f32+0.009'f32*rand())*(0.52'f32+0.46'f32*sin(2*a+angle))
    let pos = moveBy(r*cos(a), h, r*sin(a))
    let c = if i mod 3 == 0: vec3(0.3, 0.77, 0.95) else: vec3(1.0, 0.57, 0.21)
    let shine = 0.12'f32+1.9'f32*pow(rand(), 3'f32)
    art.put(root(), "dust" & $i, dust, enamel(c, glow = c*shine), pos*stretch(size, size, size))
  var sky = atelier()
  sky.focus = radius-0.37
  sky.aperture = 0.043
  sky.bloom = 0.13
  sky.zenith = vec3(0.001, 0.0018, 0.005)
  sky.horizon = vec3(0.019, 0.047, 0.066)
  sky.vignette = 0.78
  sky.bulb = vec3(0, sunHeight, 0)
  sky.power = vec3(1.1, 0.46, 0.14)
  sky.exposure = 0.8
  (art, sky)
