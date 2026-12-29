## Chipped. Four mugs, one shelf, no people. The light tells the time.
##
## Timing and light come from beats.nim. Change a beat there and the cuts,
## the mug's scoots, the sun and the sound all move with it.
##   nim c -d:release --path:src --path:. -o:build/chipped/chipped examples/chipped/chipped.nim
##   build/chipped/chipped --frames=0,40,107 --width=640 --out=build/chipped/scout
import std/[math, os, streams, strutils]
import sculpt/[compose, story, interior, cafecraft, atmosphere, surface, livedin]
import sculpt/denoise as oidn
import ../../cg/universal_foley_sampler_nim/src/foley_sampler_lib as fl
import ./beats

type
  Opening = enum panes, branches, doorway, none
  Setup = object
    eye, aim: Vec3
    fromLeft: bool
    opening: Opening
    spread: float32       # Angular size of the source. An overcast sky is wide.

const
  ShelfY = 1.40'f32
  Hero = vec3(0.12, ShelfY, -0.01)
  Sill = vec3(6.0, 1.0, 0.0)
  Setups = [
    Setup(eye: vec3(0.05, 1.62, 1.56), aim: vec3(0.0, 1.468, -0.05), fromLeft: true, opening: panes, spread: 0.9),
    Setup(eye: vec3(0.20, 1.52, 0.66), aim: vec3(0.10, 1.443, 0.0), fromLeft: true, opening: panes, spread: 0.9),
    Setup(eye: vec3(0.05, 1.62, 1.56), aim: vec3(0.0, 1.468, -0.05), fromLeft: true, opening: panes, spread: 9),
    Setup(eye: vec3(-0.16, 1.63, 1.12), aim: vec3(-0.02, 1.445, -0.03), fromLeft: true, opening: panes, spread: 1.0),
    Setup(eye: vec3(0.05, 1.62, 1.56), aim: vec3(0.0, 1.468, -0.05), fromLeft: true, opening: panes, spread: 5),
    Setup(eye: vec3(0.00, 1.535, 0.98), aim: vec3(0.075, 1.462, -0.02), fromLeft: true, opening: branches, spread: 0.8),
    Setup(eye: vec3(0.00, 1.535, 0.98), aim: vec3(0.075, 1.462, -0.02), fromLeft: false, opening: doorway, spread: 1.4),
    Setup(eye: vec3(0.17, 1.515, 0.56), aim: vec3(0.115, 1.442, 0.0), fromLeft: false, opening: doorway, spread: 1.4),
    Setup(eye: vec3(6.09, 1.232, 0.72), aim: vec3(5.995, 1.074, 0.0), fromLeft: true, opening: none, spread: 1.2)]

static: doAssert Setups.len == plan.beats.len

func keyOf(i: int): Vec3 {.compileTime.} =
  plan.beats[i].light.keyDirection(Setups[i].eye, Setups[i].aim, Setups[i].fromLeft)

const
  Count = plan.beats.len
  Starts = (block:
    var a: array[Count, int64]
    for i, b in plan.beats: a[i] = int64(plan.at(b.name))
    a)
  Keys = (block:
    var a: array[Count, Vec3]
    for i in 0 ..< Count: a[i] = keyOf(i)
    a)
  Fills = (block:
    var a: array[Count, Vec3]
    for i, b in plan.beats:
      # Fill takes some of the key's colour, then leans cool like open sky.
      let c = b.light.keyTint
      let g = 0.30'f32 * b.light.fillGain
      a[i] = vec3(g * (0.45'f32 * c[0] + 0.50'f32), g * (0.45'f32 * c[1] + 0.55'f32), g * (0.45'f32 * c[2] + 0.66'f32))
    a)
  Glows = (block:
    var a: array[Count, Vec3]
    for i, b in plan.beats: a[i] = b.light.keyTint * (2.6'f32 * b.light.keyGain)
    a)

func beatOf(t: Tick): int {.raises: [].} =
  for i in countdown(Count - 1, 0):
    if int64(t) >= Starts[i]: return i

func across(d: Vec3): Vec3 {.raises: [].} =
  let n = max(1e-5'f32, sqrt(d[0]*d[0] + d[2]*d[2]))
  vec3(d[2] / n, 0, -d[0] / n)

func above(d, u: Vec3): Vec3 {.raises: [].} =
  vec3(d[1]*u[2] - d[2]*u[1], d[2]*u[0] - d[0]*u[2], d[0]*u[1] - d[1]*u[0])

proc room(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  ## What bare surfaces and glazes see: a dim room and one bright opening.
  let i = beatOf(t)
  let r = ray.rawVec3
  if Setups[i].opening == none:
    # Dawn over a soft tree line.
    let y = r[1] + 0.02'f32 * valueNoise3(vec3(r[0]*9, 0.4, r[2]*9), 5) + 0.012'f32 * valueNoise3(vec3(r[0]*31, 0.4, r[2]*31), 9)
    if r[2] < 0:
      let sky = lerp(vec3(2.1, 0.98, 0.42), vec3(0.42, 0.58, 0.92), smoothstep(-0.15, 0.10, r[1]))
      return lerp(vec3(0.055, 0.062, 0.070), sky, smoothstep(-0.165, -0.130, y))
    return Fills[i] * lerp(0.35'f32, 0.70'f32, saturate(r[1] + 0.3'f32))
  result = Fills[i] * 0.22'f32   # Only the gaps between walls see this.
  let d = Keys[i]
  let facing = dot(r, d)
  if facing > 0.2:
    let u = across(d)
    let v = above(d, u)
    let a = abs(dot(r, u) / facing)
    let b = dot(r, v) / facing
    let wide = if Setups[i].opening == doorway: 0.13'f32 else: 0.36'f32
    let tall = if Setups[i].opening == doorway: 0.70'f32 else: 0.30'f32
    if a < wide and abs(b) < tall and
        (Setups[i].opening == doorway or (a > 0.018 and abs(abs(b) - 0.10'f32) > 0.012)):
      result = result + Glows[i]

# ---- Props ------------------------------------------------------------------

const
  Rim = 0.0760'f32
  ChipHalf = 0.0125'f32
  Section = [(0.0300, 0.0), (0.0345, 0.0006), (0.0385, 0.0060), (0.0415, 0.0160), (0.0430, 0.0320),
             (0.0430, 0.0520), (0.0427, 0.0700), (0.0425, 0.0742), (0.0418, 0.0757), (0.0410, 0.0760),
             (0.0402, 0.0757), (0.0396, 0.0742), (0.0394, 0.0680), (0.0392, 0.0400), (0.0380, 0.0160),
             (0.0320, 0.0085), (0.0160, 0.0076), (0.0004, 0.0075)]

func chipDepth(s: float32): float32 =
  ## Depth of the break at arc distance `s` metres from its middle.
  let x = s / ChipHalf
  let ragged = 1 + 0.17'f32 * valueNoise3(vec3(s * 430, 0.3, 1.7), 3) + 0.035'f32 * valueNoise3(vec3(s * 1300, 0.9, 0.1), 7)
  if abs(x) >= 1: 0'f32 else: 0.0118'f32 * pow(1 - x*x, 0.62'f32) * ragged

func profileAt(v: float32): (float32, float32) =
  let x = clamp(v, 0'f32, 1'f32) * float32(Section.high)
  let i = min(int(x), Section.high - 1)
  let f = x - float32(i)
  template p(k: int): untyped = Section[clamp(k, 0, Section.high)]
  func c(a, b, c, d, f: float32): float32 =
    0.5'f32 * (2*b + (c - a)*f + (2*a - 5*b + 4*c - d)*f*f + (3*b - a - 3*c + d)*f*f*f)
  (max(0.0004'f32, c(p(i-1)[0].float32, p(i)[0].float32, p(i+1)[0].float32, p(i+2)[0].float32, f)),
   max(0'f32, c(p(i-1)[1].float32, p(i)[1].float32, p(i+1)[1].float32, p(i+2)[1].float32, f)))

proc mugBody(chipped: bool): Mesh =
  patch(if chipped: 420 else: 160, 150, proc(u, v: float32): Point[Local] =
    # Crowd the samples around the chip, which sits on local +Z.
    let t = 2*u - 1
    let turn = if chipped: float32(PI) * (0.22'f32*t + 0.78'f32*t*t*t) else: float32(PI) * t
    var (r, y) = profileAt(v)
    if chipped:
      let depth = chipDepth(turn * 0.0425'f32)
      let inward = clamp((0.0428'f32 - r) / 0.0034'f32, 0'f32, 1'f32)
      if r > 0.0385: y = min(y, Rim - depth * (1 - 0.62'f32 * inward))
    r *= 1 + 0.0065'f32 * sin(2 * turn + 0.7'f32) + 0.0030'f32 * valueNoise3(vec3(sin(turn) * 2, y * 60, cos(turn) * 2), 101)
    localPoint(r * sin(turn), y, r * cos(turn)))

proc brokenFace(): Mesh =
  ## Bare clay where the glaze came away.
  patch(90, 14, proc(u, v: float32): Point[Local] =
    let s = (2*u - 1) * ChipHalf * 0.985'f32
    let turn = s / 0.0425'f32
    let depth = chipDepth(s)
    let r = lerp(0.0431'f32, 0.0396'f32, v)
    let grit = 0.00030'f32 * valueNoise3(vec3(s * 700, v * 3.5'f32, 0.2), 11) + 0.00010'f32 * valueNoise3(vec3(s * 2300, v * 11, 0.2), 13)
    let rr = r * (1 + 0.0065'f32 * sin(2 * turn + 0.7'f32) + 0.0030'f32 * valueNoise3(vec3(sin(turn) * 2, Rim * 60, cos(turn) * 2), 101))
    localPoint(rr * sin(turn), Rim - depth * (1 - 0.62'f32 * v) + 0.00030'f32 + grit, rr * cos(turn)))

func fract01(x: float32): float32 {.inline, raises: [].} = x - floor(x)

material bareClay:
  stationary
  base:
    albedo = vec3(0.40, 0.17, 0.085)
    roughness = 0.92
    metal = 0.0
  surface:
    let grit = valueNoise3(local * 2600'f32, seed = 21'u32) * 0.5'f32 + 0.5'f32
    let stain = fbm3(local * 240'f32, 3, seed = 23'u32) * 0.5'f32 + 0.5'f32
    albedo = lerp(vec3(0.27, 0.125, 0.070), vec3(0.47, 0.245, 0.145), 0.45'f32 * grit + 0.55'f32 * stain)

material paintedBoards:
  # Brushed eggshell paint, rubbed at the board edges.
  stationary
  base:
    albedo = vec3(0.23, 0.31, 0.29)
    roughness = 0.55
    metal = 0.0
    coat = 0.18
    coatRoughness = 0.38
  field:
    let p = world
    let column = floor((p[0] + 1.40525'f32) / 0.0905'f32)
    let x = p[0] - (-1.36'f32 + 0.0905'f32 * column)
    let sag = fbm3(vec3(p[0] * 21'f32, p[1] * 5'f32, column), 3, seed = 31'u32)
    let bristle = valueNoise3(vec3(p[0] * 1150'f32 + sag * 5'f32, p[1] * 13'f32, column * 3.1'f32), seed = 37'u32) +
                  0.6'f32 * valueNoise3(vec3(p[0] * 2300'f32, p[1] * 31'f32, column), seed = 39'u32)
    let edge = smoothstep(0.0365'f32, 0.0428'f32, abs(x) + 0.0024'f32 * fbm3(vec3(p[0] * 60'f32, p[1] * 42'f32, column), 3, seed = 41'u32))
  surface:
    let tone = fract01(sin(column * 12.99'f32) * 437.5'f32)
    let bare = edge * smoothstep(0.08'f32, 0.38'f32, fbm3(p * 15'f32, 4, seed = 43'u32))
    let soot = smoothstep(0.10'f32, 0.0'f32, p[1] - 1.40'f32) * smoothstep(-0.02'f32, 0.0'f32, p[1] - 1.40'f32)
    var c = lerp(vec3(0.182, 0.262, 0.240), vec3(0.262, 0.342, 0.312), 0.45'f32 + 0.42'f32 * sag + 0.05'f32 * bristle)
    c = c * (0.93'f32 + 0.12'f32 * tone)
    c = lerp(c, vec3(0.27, 0.205, 0.14), bare * 0.80'f32)
    c = lerp(c, c * 0.62'f32, soot * (0.45'f32 + 0.30'f32 * sag))
    albedo = c
    roughness = clamp(0.50'f32 + 0.10'f32 * bristle + 0.22'f32 * bare, 0.3'f32, 0.95'f32)
    coat = 0.18'f32 * (1'f32 - bare)
  relief(eps = 0.0005'f32):
    0.000045'f32 * bristle + 0.00035'f32 * sag

material sillPaint:
  # Old white gloss: brush marks, hairline cracks, rain spots and a little dirt.
  stationary
  base:
    albedo = vec3(0.60, 0.575, 0.52)
    roughness = 0.42
    metal = 0.0
    coat = 0.35
    coatRoughness = 0.20
  field:
    let p = world
    let age = fbm3(p * 8'f32, 4, seed = 151'u32) * 0.5'f32 + 0.5'f32
    let bristle = valueNoise3(vec3(p[0] * 17'f32, p[1] * 700'f32, p[2] * 900'f32), seed = 153'u32)
    let bend = vec3(fbm3(p * 41'f32, 4, seed = 159'u32), fbm3(p * 41'f32, 4, seed = 160'u32), fbm3(p * 41'f32, 4, seed = 161'u32))
    let net = voronoi3(vec3(p[0] * 21'f32, p[1] * 44'f32, p[2] * 47'f32) + bend * 0.75'f32, 0.95'f32, seed = 157'u32)
    let crack = (1'f32 - smoothstep(0.002'f32, 0.011'f32, net.edgeDist)) * smoothstep(0.54'f32, 0.72'f32, age + 0.10'f32 * bend[0])
  surface:
    let spot = voronoi3((p + bend * 0.0022'f32) * 74'f32, 0.95'f32, seed = 163'u32)
    let dried = smoothstep(0.80'f32, 0.86'f32, spot.cellId) * smoothstep(0.17'f32, 0.21'f32, spot.dist) * (1'f32 - smoothstep(0.22'f32, 0.27'f32, spot.dist))
    let corner = smoothstep(-0.055'f32, -0.092'f32, p[2]) * smoothstep(1.025'f32, 1.0'f32, p[1])
    var c = lerp(vec3(0.54, 0.505, 0.435), vec3(0.655, 0.635, 0.59), age)
    c = lerp(c, vec3(0.24, 0.195, 0.145), crack * 0.55'f32)
    c = lerp(c, vec3(0.40, 0.355, 0.285), dried * 0.24'f32 * age)
    c = lerp(c, vec3(0.24, 0.205, 0.155), corner * (0.35'f32 + 0.35'f32 * age))
    albedo = c
    roughness = clamp(0.34'f32 + 0.16'f32 * age + 0.06'f32 * bristle + 0.2'f32 * dried, 0.2'f32, 0.9'f32)
    coatRoughness = 0.12'f32 + 0.22'f32 * age
  relief(eps = 0.0005'f32):
    0.00007'f32 * bristle + 0.0005'f32 * (age - 0.5'f32) - 0.00022'f32 * crack

material shelfWood:
  # Oiled oak with rings, pores, scratches, mug stains and settled dust.
  stationary
  base:
    albedo = vec3(0.22, 0.13, 0.075)
    roughness = 0.55
    metal = 0.0
    coat = 0.22
    coatRoughness = 0.30
  field:
    let p = world
    let bow = fbm3(vec3(p[0] * 2.6'f32, p[1] * 5'f32, p[2] * 7'f32), 3, seed = 51'u32)
    let pith = sqrt((p[1] - 1.335'f32) * (p[1] - 1.335'f32) * 1.6'f32 + (p[2] + 0.035'f32) * (p[2] + 0.035'f32)) + 0.012'f32 * bow
    let ringPhase = fract01(pith * 215'f32)
    let ringLine = smoothstep(0.10'f32, 0.80'f32, ringPhase) * (1'f32 - smoothstep(0.88'f32, 1.0'f32, ringPhase))
    let pore = smoothstep(0.36'f32, 0.78'f32, valueNoise3(vec3(p[0] * 58'f32, p[1] * 950'f32, p[2] * 1250'f32), seed = 53'u32)) * (0.35'f32 + 0.65'f32 * ringLine)
    let scratchField = abs(valueNoise3(vec3(p[0] * 9'f32 + p[2] * 31'f32, 2.1'f32, p[2] * 210'f32 - p[0] * 37'f32), seed = 61'u32))
    let scratch = (1'f32 - smoothstep(0.004'f32, 0.018'f32, scratchField)) * smoothstep(0.1'f32, 0.5'f32, fbm3(p * 13'f32, 2, seed = 63'u32))
  surface:
    let fibre = valueNoise3(vec3(p[0] * 21'f32, p[1] * 420'f32, p[2] * 560'f32), seed = 55'u32) * 0.5'f32 + 0.5'f32
    var c = lerp(vec3(0.262, 0.172, 0.103), vec3(0.140, 0.082, 0.045), 0.72'f32 * ringLine + 0.18'f32 * fibre)
    c = c * (0.86'f32 + 0.30'f32 * (bow * 0.5'f32 + 0.5'f32))
    c = lerp(c, vec3(0.045, 0.022, 0.012), pore * 0.75'f32)
    let top = smoothstep(0.7'f32, 0.95'f32, normal[1])
    # Mugs have stood here for years.
    var stain = 0'f32
    for s in [vec3(0.052, 0.0355, 0.036), vec3(0.215, 0.0360, 0.052), vec3(-0.21, 0.0350, 0.030), vec3(-0.29, 0.0358, 0.060)]:
      let q = sqrt((p[0] - s[0]) * (p[0] - s[0]) + (p[2] - s[2]) * (p[2] - s[2]))
      stain = max(stain, (1'f32 - smoothstep(0.0004'f32, 0.0019'f32, abs(q - s[1]))) * smoothstep(-0.25'f32, 0.35'f32, fbm3(p * 48'f32, 2, seed = 67'u32)))
    c = lerp(c, vec3(0.055, 0.026, 0.013), top * stain * 0.55'f32)
    c = lerp(c, vec3(0.33, 0.215, 0.13), scratch * 0.55'f32)
    let rubbed = smoothstep(0.1035'f32, 0.1125'f32, p[2] + 0.004'f32 * bow) * smoothstep(1.388'f32, 1.398'f32, p[1])
    c = lerp(c, vec3(0.36, 0.235, 0.14), rubbed * 0.55'f32)
    let settled = smoothstep(-0.35'f32, 0.55'f32, fbm3(vec3(p[0] * 13'f32, 0.2'f32, p[2] * 19'f32), 4, seed = 57'u32)) * (0.35'f32 + 0.65'f32 * smoothstep(0.10'f32, -0.06'f32, p[2]))
    let fluff = valueNoise3(p * 1500'f32, seed = 58'u32) * 0.5'f32 + 0.5'f32
    let dust = top * settled * (0.50'f32 + 0.30'f32 * fluff)
    c = lerp(c, vec3(0.42, 0.385, 0.34), dust)
    albedo = c
    roughness = clamp(0.40'f32 + 0.16'f32 * fibre + 0.40'f32 * dust + 0.12'f32 * scratch, 0.2'f32, 0.95'f32)
    coat = 0.30'f32 * (1'f32 - min(1'f32, dust * 2.2'f32))
  relief(eps = 0.00035'f32):
    -0.00016'f32 * pore - 0.00010'f32 * scratch + 0.00012'f32 * ringLine

func scoots(u: float32; steps: int): float32 =
  ## A heavy cup turns in short pushes, not one smooth spin.
  let x = clamp(u, 0'f32, 1'f32) * float32(steps)
  let i = min(floor(x), float32(steps - 1))
  (i + smoothstep(0.12, 0.88, x - i)) / float32(steps)

func rocking(u: float32; steps: int): float32 =
  if u <= 0 or u >= 1: 0'f32 else: sin(2 * float32(PI) * u * float32(steps)) * 0.028'f32

proc ring(points: openArray[(float, float)]): Mesh =
  var profile: seq[Profile]
  for (r, y) in points: profile.add (radius: float32(r), height: float32(y))
  revolve(profile, 120)

const
  Shown = -0.42'f32   # Chip toward the lens and a little into the window light.
  Settle = 0.35       # Seconds on a new shot before the mug moves.

proc heroTurn(t: Tick): tuple[angle, tilt: float32] =
  ## The plan says when and for how long. This says how.
  func done(beat: string): float32 =
    let b = plan.beats[plan.find(beat)]
    clamp(float32((float(int64(t)) / 48000 - plan.start(beat) - Settle) / b.action), 0, 1)
  let away = done("hide")
  let back = done("turn")
  if back <= 0:
    return (Shown + float32(PI) * scoots(away, 4), rocking(away, 4))
  # One small test, a pause, then the rest.
  let rest = clamp((back - 0.40'f32) / 0.60'f32, 0, 1)
  let turned = 0.16'f32 * smoothstep(0.0, 0.16, back) + 0.84'f32 * scoots(rest, 3)
  (lerp(Shown + float32(PI), -Shown, turned),
   if back < 0.16: rocking(back / 0.16'f32, 1) else: rocking(rest, 3))

proc addMug(art: var Sculpture; site: Mount; name: string; body, handle: Mesh; glaze: Finish; at: Pose) =
  let mug = site.child(name, at)
  art.put(mug, "body", body, glaze)
  art.put(mug, "handle", handle, glaze)

proc gobo(art: var Sculpture; i: int; seconds: float32) =
  ## Stands between the light and the shelf, outside the picture.
  let d = Keys[i]
  let u = across(d)
  let v = above(d, u)
  let centre = vec3(0.02, ShelfY + 0.055, -0.03) + d * 1.35'f32
  let black = enamel(vec3(0.34, 0.33, 0.30), metal = 0, roughness = 0.95)   # The window wall. It bounces light too.
  let site = root().child("opening", moveBy(0, 0, 0))
  proc bar(art: var Sculpture; name: string; x, y, w, h: float32) =
    let mesh = patch(1, 1, proc(a, b: float32): Point[Local] =
      let p = centre + u * (x + (a - 0.5'f32) * w) + v * (y + (b - 0.5'f32) * h)
      localPoint(p[0], p[1], p[2]))
    art.put(site, name, mesh, black)
  let half = if Setups[i].opening == doorway: 0.17'f32 else: 0.50'f32
  let tall = if Setups[i].opening == doorway: 0.60'f32 else: 0.27'f32
  art.bar("left", -half - 0.6'f32, 0, 1.2, 3.0)
  art.bar("right", half + 0.6'f32, 0, 1.2, 3.0)
  art.bar("top", 0, tall + 0.6'f32, 2*half, 1.2)
  art.bar("bottom", 0, -tall - 0.6'f32, 2*half, 1.2)
  if Setups[i].opening in {panes, branches}:
    art.bar("mullion", 0, 0, 0.032, 2*tall)
    art.bar("rail", 0, 0.0, 2*half, 0.028)
    art.bar("stile_a", -half*0.52'f32, 0, 0.024, 2*tall)
    art.bar("stile_b", half*0.52'f32, 0, 0.024, 2*tall)
  if Setups[i].opening == branches:
    for k in 0 ..< 7:
      let phase = float32(k) * 1.7'f32
      let sway = 0.055'f32 * sin(seconds * 3.1'f32 + phase) + 0.030'f32 * sin(seconds * 7.3'f32 + phase * 2)
      let x0 = -0.62'f32 + 0.19'f32 * float32(k)
      let lean = 0.22'f32 * sin(phase * 1.3'f32)
      proc limb(q: float32): Vec3 =
        centre - d * 0.45'f32 + u * (x0 + lean * q + sway * q * q) + v * (-0.36'f32 + 0.78'f32 * q)
      art.put(site, "limb" & $k, sweep(proc(q: float32): Point[Local] = (let p = limb(q); localPoint(p[0], p[1], p[2])),
        proc(q: float32): float32 = 0.013'f32 * (1 - 0.75'f32 * q), 24, 6), black)
      for m in 0 ..< 9:
        let q = 0.25'f32 + 0.083'f32 * float32(m)
        let base = limb(q)
        let side = (if (m and 1) == 0: 1'f32 else: -1'f32)
        let flutter = 0.35'f32 * sin(seconds * 9.1'f32 + float32(m * 3 + k))
        let leaf = patch(8, 4, proc(a, b: float32): Point[Local] =
          let along = 0.115'f32 * a
          let wide = (0.001'f32 + 0.030'f32 * sin(float32(PI) * a)) * (b - 0.5'f32) * 2
          let p = base + u * (side * along * cos(0.6'f32 + flutter) + wide * 0.4'f32) + v * (along * sin(0.6'f32 + flutter) + wide)
          localPoint(p[0], p[1], p[2]))
        art.put(site, "leaf" & $k & "_" & $m, leaf, black)

# ---- The two sets -----------------------------------------------------------

let
  plain = mugBody(false)
  chipped = mugBody(true)
  broken = brokenFace()
  handle = pulledMugHandle()
  board = blockMesh(vec3(2.6, 0.030, 0.235), metres(0.003))
  plank = blockMesh(vec3(0.0875, 2.2, 0.02), metres(0.004), 3)
  clean = ring([(0.0002, 0.0004), (0.0300, 0.0004), (0.0330, 0.0002), (0.0338, -0.0004)])
  bowl = ring([(0.0005, 0.004), (0.030, 0.004), (0.031, 0.0), (0.036, 0.0), (0.037, 0.006),
                   (0.060, 0.020), (0.076, 0.045), (0.078, 0.047), (0.075, 0.047),
                   (0.058, 0.024), (0.030, 0.010), (0.0005, 0.009)])
  tin = ring([(0.0005, 0.0), (0.046, 0.0), (0.048, 0.002), (0.048, 0.118), (0.0495, 0.119),
                  (0.0495, 0.134), (0.047, 0.137), (0.012, 0.139), (0.010, 0.146),
                  (0.012, 0.153), (0.0005, 0.156)])
  coffee = ring([(0.0002, 0.0628), (0.0360, 0.0628), (0.0393, 0.0635)])

proc addRoom(ex: var Exposure; i: int) =
  ## Never on screen. Walls darken the fill and colour it, as a real kitchen does.
  let window = if Setups[i].fromLeft: left else: right
  ex.art.unseenRoom(root(), "room", vec3(-1.95, -0.02, -0.20), vec3(1.95, 2.62, 3.40), open = {window, front}, sunGap = 1.25)
  ex.art.put(root(), "counter", blockMesh(vec3(2.8, 0.04, 0.62)), enamel(vec3(0.46, 0.43, 0.38), metal = 0, roughness = 0.35), moveBy(0, 0.90, 0.18))
  # The neighbouring window has no sun in it, only sky.
  ex.art.skyPane("skylight", Hero + vec3(-0.08, 0.05, 0), vec3(Keys[i][0] * 0.80'f32, 0.10, 1.0), 1.5, Fills[i] * 5.2'f32)

proc addShelf(ex: var Exposure; i: int; t: Tick; seconds: float32) =
  let site = root().child("kitchen", moveBy(0, 0, 0))
  ex.art.put(site, "board", board, shelfWood(), moveBy(0, ShelfY - 0.015'f32, -0.005))
  ex.art.put(site, "backing", board, bareClay(), moveBy(0, 1.55, -0.160) * stretch(1.2, 80, 0.1))
  for k in 0 ..< 31:
    ex.art.put(site, "plank" & $k, plank, paintedBoards(), moveBy(-1.36'f32 + 0.0905'f32 * float32(k) + 0.0007'f32 * sin(float32(k) * 5.1'f32), 1.55, -0.135'f32 + 0.0011'f32 * sin(float32(k) * 2.7'f32)) * yaw(radians(0.012'f32 * sin(float32(k) * 3.9'f32))) * roll(radians(0.0006'f32 * sin(float32(k) * 7.7'f32))))
  for x in [-0.70'f32, 0.70'f32]:
    ex.art.put(site, "bracket" & $x, forgedShelfBracket(), forgedSteelBracket(), moveBy(x, ShelfY - 0.031'f32, -0.115))
  for k in 0 ..< 3:
    ex.art.put(site, "bowl" & $k, bowl, creamStoneware(), moveBy(-0.76, ShelfY + 0.0165'f32 * float32(k), -0.02) * yaw(radians(float32(k) * 1.1'f32)))
  ex.art.put(site, "tin", tin, enamelHex("#A8543A", coat = 0.7), moveBy(0.545, ShelfY, -0.03))
  # Taken in this order. The clean wood stays behind.
  let spots = [(-0.36'f32, tealStoneware(), 2), (-0.12'f32, terracottaStoneware(), 4), (0.36'f32, inkGlaze(), 3)]
  for k, (x, glaze, goneBy) in spots:
    let at = moveBy(x, ShelfY, -0.01 + 0.006'f32 * float32(k - 1))
    if i >= goneBy: ex.art.put(site, "clean" & $k, clean, oiledWalnutWood(), at)
    else: ex.art.addMug(site, "mug" & $k, plain, handle, glaze, at * yaw(radians(0.35'f32 - 0.22'f32 * float32(k))))
  let turn = heroTurn(t)
  let mug = site.child("hero", moveBy(Hero[0], Hero[1] + 0.034'f32 * abs(turn.tilt), Hero[2]) * yaw(radians(turn.angle)) * roll(radians(turn.tilt)))
  ex.art.put(mug, "body", chipped, agedGlaze())
  ex.art.put(mug, "handle", handle, agedGlaze())
  ex.art.put(mug, "break", broken, bareClay())
  ex.art.gobo(i, seconds)
  ex.addRoom(i)

proc addSill(ex: var Exposure; seconds: float32) =
  let site = root().child("window", moveBy(Sill[0], Sill[1], Sill[2]))
  let paint = sillPaint()
  template piece(name: string; x, y, z, w, h, d: float32) =
    ex.art.put(site, name, blockMesh(vec3(w, h, d), metres(0.004), 3), paint, moveBy(x, y, z))
  piece("sill", 0, -0.02, 0.0, 1.8, 0.04, 0.26)
  piece("bottom", 0, 0.035, -0.115, 1.8, 0.07, 0.045)
  piece("mullion", -0.27, 0.5, -0.115, 0.045, 1.0, 0.04)
  piece("mullion2", 0.33, 0.5, -0.115, 0.045, 1.0, 0.04)
  piece("rail", 0, 0.42, -0.115, 1.8, 0.03, 0.034)
  # Last night's rain, still on the glass.
  for k in 0 ..< 190:
    let h = valueNoise3(vec3(float32(k) * 3.17'f32, 0.5, 0.5), 71)
    let g = valueNoise3(vec3(0.5, float32(k) * 2.71'f32, 0.5), 73)
    let r = 0.0013'f32 + 0.0040'f32 * abs(valueNoise3(vec3(0.5, 0.5, float32(k) * 1.93'f32), 79))
    ex.art.put(site, "drop" & $k, ball(1, 14, 9), cafeWater(),
      moveBy(0.60'f32 * h, 0.25'f32 + 0.25'f32 * g, -0.112) * stretch(r, r * 1.15'f32, r * 0.5'f32))
  let mug = site.child("hero", yaw(radians(0.30'f32)))
  ex.art.put(mug, "body", chipped, agedGlaze())
  ex.art.put(mug, "handle", handle, agedGlaze())
  ex.art.put(mug, "break", broken, bareClay())
  ex.art.put(mug, "coffee", coffee, espressoCrema())
  const wall = vec3(0.34, 0.31, 0.26)
  ex.art.unseenRoom(site, "room", vec3(-1.9, -1.0, -0.08), vec3(1.9, 1.6, 2.9), open = {front},
    paint = [wall, vec3(0.16, 0.10, 0.06), wall, wall, wall, vec3(0.21, 0.27, 0.25)])
  # Only the steam sees this lamp. It stands in for sun through the window.
  var air = mist(worldPoint(Sill[0] - 0.13, Sill[1] + 0.05, -0.11), worldPoint(Sill[0] + 0.13, Sill[1] + 0.33, 0.11),
                 0.0, vec3(0.25, 0.24, 0.23), [72, 80, 60], metres(0.006), 0.96)
  air.spotlight(worldPoint(Sill[0] - 0.55, Sill[1] + 0.35, -0.75), worldPoint(Sill[0], Sill[1] + 0.14, 0), vec3(9.5, 7.6, 5.6), degrees(38))
  for strand in 0 ..< 4:
    let seed = float32(strand) * 5.1'f32
    for k in 0 ..< 34:
      # Each puff keeps its own path as it rises, so the wisps drift and break.
      let life = (float32(k) + seconds * 6.0'f32 + seed) / 34
      let age = life - floor(life)
      let born = floor(life) * 34 - float32(k)
      let rise = 0.060'f32 + 0.225'f32 * pow(age, 0.85'f32)
      let drift = 0.004'f32 + 0.052'f32 * age
      let root = 0.021'f32 * valueNoise3(vec3(seed, 0.3, 0.1), 81)
      let x = root + drift * (valueNoise3(vec3(rise * 21 - seconds * 1.0'f32, seed, 0.2), 83) + 0.25'f32 * valueNoise3(vec3(rise * 60 - seconds * 1.9'f32, seed, 3.1), 87))
      let z = root * 0.6'f32 + drift * valueNoise3(vec3(rise * 18 - seconds * 0.9'f32, seed, 7.7), 89)
      let thin = 0.35'f32 + 0.65'f32 * smoothstep(-0.35, 0.45, valueNoise3(vec3(born * 0.23'f32, seed, 0.6), 91))
      let dense = 46'f32 * thin * smoothstep(0, 0.25, age) * pow(1 - age, 1.25'f32)
      air.puff(worldPoint(Sill[0] + x, Sill[1] + rise, z), metres(0.0065'f32 + 0.017'f32 * age), dense)
  ex.light.air = air

proc shoot(stage: SceneStage; i: int) =
  let b = plan.beats[i]
  let s = Setups[i]
  let first = plan.start(b.name)
  let near = b.size >= medium
  let push = if b.name == "sill": 0.10'f32 elif b.size >= close: 0.055'f32 else: 0.035'f32
  let subject = (if b.name == "sill": Sill else: Hero) + vec3(0, 0.06, 0.03)
  discard stage.addShot(b.name, plan.at(b.name),
    proc(t: Tick): Point[World] =
      # A slow move in, so no shot is frozen and none calls attention.
      let u = push * float32(float(int64(t)) / 48000 - first) / 4
      let p = s.eye + (s.aim - s.eye) * u
      worldPoint(p[0], p[1], p[2]),
    worldPoint(s.aim[0], s.aim[1], s.aim[2]),
    mm = 50, stop = (if b.size >= close or b.name == "sill": 4.0'f32 else: 5.6'f32),
    focusDist = (if near: length(s.eye - subject) else: 0'f32))

proc film(): SceneStage =
  let stage = initSceneStage()
  var base = defaultEnvClimate()
  base.sunColor = vec3(6.4, 6.4, 6.4)
  base.film = fmAgX
  base.bounces = 5
  base.bloom = 0.045
  base.halation = 0.010
  base.grain = 0.010
  base.vignette = 0.22
  discard stage.withClimate(base, room)
  for i, b in plan.beats:
    if b.cut: stage.shoot(i)
  discard stage.addLayer(proc(ex: var Exposure, ctx: SceneContext) =
    let i = beatOf(ctx.tick)
    var lit = base.relight(plan.beats[i].light, Setups[i].eye, Setups[i].aim, Setups[i].fromLeft)
    lit.sunDiameterDeg = Setups[i].spread
    ex.light.applyClimate(lit, room)
    if plan.beats[i].name == "sill": ex.addSill(ctx.seconds) else: ex.addShelf(i, ctx.tick, ctx.seconds))
  stage

# ---- Sound ------------------------------------------------------------------

proc writeSound(path: string) =
  ## Offscreen sound carries the people we never see.
  const Library = "departments/sound-design/foley_lib"
  var bank = fl.initBank()
  var sheet = fl.FoleySheet(name: "chipped", durationSec: plan.duration)
  proc cue(atom: string; at, gain: float; rate = 1.0, pan = 0.0, lp = 0.0, hp = 0.0, start = 0.0, dur = 0.0, fadeIn = 3.0, fadeOut = 60.0) =
    if at < 0 or at >= plan.duration: return
    bank.loadAtomIntoBank(atom, Library / (atom & ".wav"))
    sheet.addCue fl.FoleyCue(atomName: atom, startSec: at, gain: gain, rate: rate, pan: pan, lpHz: lp, hpHz: hp,
      sliceStartSec: start, sliceDurSec: dur, fadeInMs: fadeIn, fadeOutMs: fadeOut)
  proc bed(atom: string; first, last, gain, length: float; rate = 1.0, lp = 0.0, hp = 0.0) =
    # Overlap short beds so no loop seam is heard.
    var t = first
    var k = 0
    while t < last:
      let span = min(length, last - t + 0.5)
      cue(atom, t, gain, rate = rate * (1 + 0.03 * float(k mod 3 - 1)), pan = 0.25 * float(k mod 3 - 1),
          lp = lp, hp = hp, dur = span, fadeIn = 550, fadeOut = 600)
      t += length - 0.6
      inc k
  proc scoot(at, gain: float; pitch = 1.0) =
    cue("cafe/cloth_brush_soft", at, 0.50 * gain, rate = 0.62 * pitch, pan = 0.1, lp = 3200, hp = 260, dur = 0.30, fadeIn = 25, fadeOut = 90)
    cue("cafe/cup_clink_soft", at + 0.20, 0.30 * gain, rate = 0.70 * pitch, pan = 0.1, lp = 4200)
    cue("cafe/table_tap_wood", at + 0.22, 0.26 * gain, rate = 0.80 * pitch, pan = 0.1, lp = 1500)

  # Room air under everything, with rain in the night.
  bed("outdoors/rain_window_bed", 0, plan.start("storm"), 0.085, 3.0, rate = 0.8, lp = 420)
  let night = plan.start("storm")
  let dawn = plan.start("sill")
  bed("outdoors/rain_window_bed", night - 0.5, dawn, 0.34, 2.9, lp = 5200)
  bed("outdoors/woods_rain_bed", night - 0.3, plan.start("turn"), 0.16, 3.0, lp = 2600)
  cue("outdoors/thunder_rumble_bed", night + 0.15, 0.62, rate = 0.8, fadeIn = 60, fadeOut = 900)
  bed("outdoors/rain_window_bed", dawn - 0.2, plan.duration - 0.6, 0.060, 3.0, rate = 0.8, lp = 420)

  # The same far bell opens and closes the film.
  cue("scifi/distant_campus_bell", 0.35, 0.16, rate = 0.94, pan = -0.4, lp = 2600, fadeOut = 1200)
  cue("scifi/distant_campus_bell", dawn + 2.0, 0.15, rate = 0.94, pan = -0.4, lp = 2600, dur = 2.3, fadeOut = 1200)

  # The mug, on the same clock as its turns.
  let hide = plan.beats[plan.find("hide")].action
  for k in 0 ..< 4: scoot(plan.start("hide") + Settle + hide * (float(k) + 0.15) / 4, 0.9, 1 + 0.04 * float(k mod 2))
  let back = plan.beats[plan.find("turn")].action
  let turn = plan.start("turn") + Settle
  scoot(turn + 0.02, 0.55, 1.08)
  for k in 0 ..< 3: scoot(turn + back * (0.40 + 0.60 * (float(k) + 0.15) / 3), 1.0, 1 - 0.03 * float(k))

  # Someone takes a mug at each cut, just before we see the gap.
  cue("cafe/cup_clink_soft", plan.start("three") - 0.10, 0.42, rate = 1.05, pan = -0.5, lp = 7000)
  cue("cafe/cup_clink_soft", plan.start("two") - 0.10, 0.42, rate = 0.96, pan = 0.5, lp = 7000)
  cue("cafe/cup_clink_soft", plan.start("alone") - 0.10, 0.42, rate = 1.00, pan = -0.2, lp = 7000)
  cue("cafe/cafe_door_close_1", plan.start("alone") + 0.75, 0.30, rate = 0.85, pan = 0.6, lp = 900)

  # Then someone comes.
  let lamp = plan.start("lamp")
  for k, at in [-1.05, -0.50]:
    cue("outdoors/wood_step_dry", lamp + at, 0.26 + 0.09 * float(k), rate = 0.82, pan = 0.65, lp = 1300)
  cue("scifi/console_switch_click", lamp - 0.02, 0.50, rate = 0.9, pan = 0.55, lp = 5200, dur = 0.25)
  for k, at in [0.45, 0.98]:
    cue("outdoors/wood_step_dry", lamp + at, 0.42 + 0.10 * float(k), rate = 0.84, pan = 0.5 - 0.15 * float(k), lp = 2000)

  # We hear the pour before we see the cup.
  cue("cafe/water_pour_bed", dawn - 0.75, 0.50, rate = 0.92, pan = 0.05, lp = 5200, dur = 2.2, fadeIn = 90, fadeOut = 420)
  cue("cafe/cup_clink_soft", dawn + 1.75, 0.32, rate = 0.9, lp = 6000)
  cue("cafe/table_tap_wood", dawn + 1.77, 0.22, rate = 0.85, lp = 1600)

  var pcm = fl.renderFoleySheet(bank, sheet, sampleRate = 48000, tailSec = 0.0, roomWet = 0.16, roomDecay = 0.42)
  let count = min(pcm.left.len, int(plan.duration * 48000))
  pcm.left.setLen(count)
  pcm.right.setLen(count)
  var peak = 1e-6
  for i in 0 ..< count: peak = max(peak, max(abs(float(pcm.left[i])), abs(float(pcm.right[i]))))
  for i in 0 ..< count:
    pcm.left[i] = pcm.left[i] * typeof(pcm.left[i])(0.80 / peak)
    pcm.right[i] = pcm.right[i] * typeof(pcm.right[i])(0.80 / peak)
  fl.applyEdgeFades(pcm, 60.0, 900.0)
  createDir(path.parentDir)
  let f = newFileStream(path, fmWrite)
  defer: f.close()
  let bytes = uint32(count * 4)
  f.write("RIFF"); f.write(36'u32 + bytes); f.write("WAVEfmt "); f.write(16'u32); f.write(1'u16); f.write(2'u16)
  f.write(48000'u32); f.write(192000'u32); f.write(4'u16); f.write(16'u16); f.write("data"); f.write(bytes)
  for i in 0 ..< count:
    f.write(int16(clamp(pcm.left[i] * 32767, -32767, 32767)))
    f.write(int16(clamp(pcm.right[i] * 32767, -32767, 32767)))

when isMainModule:
  var frames: seq[int]
  var outDir = "build/chipped/scout"
  var width = 640
  var samples = 8
  var workers = 24
  var finish = "fast"
  for a in commandLineParams():
    let parts = a.split('=', 1)
    case parts[0]
    of "--frames": (for f in parts[1].split(','): frames.add parseInt(f))
    of "--range":
      let r = parts[1].split("..")
      for f in parseInt(r[0]) .. parseInt(r[1]): frames.add f
    of "--film": (for f in 0 ..< plan.frameCount: frames.add f)
    of "--out": outDir = parts[1]
    of "--width": width = parseInt(parts[1])
    of "--spp": samples = parseInt(parts[1])
    of "--finish": finish = parts[1]   # fast, fine or raw
    of "--workers": workers = parseInt(parts[1])
    of "--sound":
      writeSound(parts[1])
      quit(0)
    else: discard
  if frames.len == 0: frames = plan.reviewFrames
  createDir(outDir)
  let movie = film()
  let capture = take(width = width, samples = samples, workers = workers)
  let settings = case finish
    of "fast": capture.nativeFiltered(oidn.denoise)
    of "fine": capture.cinematic   # Denoise at twice the size, then resolve.
    of "raw": capture
    else: raise newException(ValueError, "--finish is fast, fine or raw")
  for f in frames:
    let path = outDir / ("frame_" & align($f, 4, '0') & ".png")
    if not fileExists(path): savePng(movie.renderStageFrame(f, settings), path)
