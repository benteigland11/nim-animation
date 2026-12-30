## "Sympathetic": a bow draws rising notes from a brass plate. Sand finds the
## still lines. One drop of water ignores two notes, shatters into ripples on
## the third, splits on the fourth and mends itself in the silence.
##
## Build: see README.md. Physics is recorded once to build/sympathetic/cache.
import std/[math, os, strutils]
import sculpt/[studio, effects, director, cinema, motion, finalrender, resonance]
import ./score

const
  plateTop = 0.0'f32
  brass = enamel(vec3(0.40, 0.215, 0.075), metal = 1, roughness = 0.21)
  brassEdge = enamel(vec3(0.62, 0.36, 0.12), metal = 1, roughness = 0.2)
  steel = enamel(vec3(0.33, 0.33, 0.35), metal = 1, roughness = 0.24)
  felt = enamel(vec3(0.05, 0.012, 0.012), metal = 0, roughness = 0.95, sheen = 0.6)
  bench = enamel(vec3(0.006, 0.005, 0.0045), metal = 0, roughness = 0.8)
  sandstone = enamel(vec3(0.84, 0.76, 0.62), metal = 0, roughness = 0.75)
  water = enamel(vec3(1, 1, 1), metal = 0, roughness = 0.03, refract = 1, ior = 1.333)
  pernambuco = enamel(vec3(0.16, 0.035, 0.012), metal = 0, roughness = 0.3, coat = 0.8, coatRoughness = 0.12)
  ebony = enamel(vec3(0.010, 0.009, 0.009), metal = 0, roughness = 0.3, coat = 0.4)
  silver = enamel(vec3(0.7, 0.68, 0.64), metal = 1, roughness = 0.2)
  horsehair = enamel(vec3(0.72, 0.66, 0.54), metal = 0, roughness = 0.45, sheen = 0.3)

let
  music = plateScore()
  drops = music.water
  grains = music.sand(drops)

proc smooth(a, b, x: float64): float32 = ease(float32(a), float32(b), float32(x))

# ------------------------------------------------------------------ the bow
const hairLength = 0.62'f32

proc bowMesh(): tuple[stick, hair, frog, tip: Mesh] =
  ## Hair lies in the plane z = 0 and runs along Y. The stick bows away toward +Z.
  result.stick = sweep(proc(t: float32): Point[Local] =
    let y = (t-0.5'f32)*(hairLength+0.07'f32)
    localPoint(0, y, 0.0205'f32-0.010'f32*(1-4*(t-0.5'f32)*(t-0.5'f32))),
    proc(t: float32): float32 = 0.0043'f32-0.0014'f32*t, 96, 20)
  var hair = Mesh()
  for i in 0..<150:
    let x = (float32(i mod 75)/74-0.5'f32)*0.0098'f32
    let z = float32(i div 75)*0.00018'f32
    let wander = 0.00012'f32*sin(float32(i)*12.9898'f32)
    let first = int32(hair.curveVertices.len)
    for k in 0..12:
      let u = float32(k)/12
      hair.curveVertices.add [x*(0.82'f32+0.18'f32*(1-u))+wander*sin(u*9+float32(i)), (u-0.5'f32)*hairLength,
                              z+0.0001'f32*sin(float32(i)*3.1'f32+u*5), 0.000085'f32]
      hair.uv.add [u, float32(i)/150]
      if k > 0: hair.curveSegments.add first+int32(k-1)
  result.hair = hair
  result.frog = blockMesh(vec3(0.011, 0.046, 0.021), bevel = metres(0.0022), segments = 4)
  result.tip = blockMesh(vec3(0.0085, 0.024, 0.021), bevel = metres(0.003), segments = 4)

let bow = bowMesh()

proc strokeAt(t: float64): float32 =
  ## Bow travel along its own length, physical seconds. Each note is one stroke
  ## and the bow turns around in the gaps between notes.
  const speed = 0.135
  var at = -0.23
  var way = 1.0
  let ends = [(2.85, music.notes[0].stop+0.2), (music.notes[1].start-0.12, music.notes[1].stop+0.2),
              (music.notes[2].start-0.12, music.notes[3].stop), (music.notes[4].start, music.notes[^1].stop+0.12)]
  for i, e in ends:
    if i != 3: way = (if i mod 2 == 0: 1.0 else: -1.0) else: way = -1.0
    let span = min(max(t-e[0], 0.0), e[1]-e[0])
    let ramp = 0.12
    # Constant speed with short eased ends.
    let full = e[1]-e[0]
    let u = clamp(span/full, 0.0, 1.0)
    at += way*speed*full*(if full < 2*ramp: u*u*(3-2*u) else: u)
  float32(at)

proc addBow(art: var Sculpture, t: float64) =
  let arrive = smooth(0.7, 2.85, t)
  let leave = smooth(music.notes[^1].stop, music.notes[^1].stop+0.75, t)
  let away = (1-arrive)*0.26'f32+leave*0.30'f32
  let sway = 0.05'f32*(1-arrive)-0.10'f32*leave
  # The hair touches the plate's front edge at the driving point.
  let site = root().child("bow", moveBy(float32(music.bow[0]), strokeAt(t)+sway+0.10'f32*leave, float32(side/2)+0.0013'f32+away)*
    roll(radians(0.05'f32+0.12'f32*leave))*pitch(radians(-0.10'f32*(1-arrive)+0.16'f32*leave)))
  art.put(site, "stick", bow.stick, pernambuco)
  art.put(site, "hair", bow.hair, horsehair)
  art.put(site, "frog", bow.frog, ebony, moveBy(0, -hairLength/2-0.012'f32, 0.0105'f32))
  art.put(site, "ferrule", bow.frog, silver, moveBy(0, -hairLength/2+0.014'f32, 0.004'f32)*stretch(1.06, 0.2, 0.5))
  art.put(site, "tip", bow.tip, pernambuco, moveBy(0, hairLength/2+0.008'f32, 0.0095'f32))

# ------------------------------------------------------------------ the set
let studioSet = staticSet(art):
  let base = root()
  art.put(base, "plate", blockMesh(vec3(float32(side), 0.0022, float32(side)), bevel = metres(0.0005), segments = 3),
          brass, moveBy(0, plateTop-0.0011'f32, 0))
  for i, p in posts:
    let foot = base.child("post" & $i, moveBy(float32(p.x), 0, float32(p.z)))
    art.put(foot, "pad", revolve(@[(0.0001'f32, -0.0023'f32), (0.0055'f32, -0.0024'f32), (0.0062'f32, -0.0045'f32),
      (0.0055'f32, -0.0080'f32), (0.0001'f32, -0.0081'f32)], 40), felt)
    art.put(foot, "pin", revolve(@[(0.0001'f32, -0.0080'f32), (0.0040'f32, -0.0081'f32), (0.0040'f32, -0.0300'f32),
      (0.0065'f32, -0.0340'f32), (0.0065'f32, -0.0420'f32), (0.0040'f32, -0.0460'f32), (0.0040'f32, -0.0700'f32),
      (0.0001'f32, -0.0701'f32)], 40), steel)
  # A turned pedestal keeps the edges free for the bow.
  art.put(base, "spider", blockMesh(vec3(0.150, 0.010, 0.150), bevel = metres(0.004), segments = 4), steel, moveBy(0, -0.074, 0))
  art.put(base, "column", revolve(@[(0.0001'f32, -0.079'f32), (0.030'f32, -0.0791'f32), (0.024'f32, -0.095'f32), (0.015'f32, -0.120'f32),
    (0.013'f32, -0.260'f32), (0.018'f32, -0.330'f32), (0.045'f32, -0.372'f32), (0.085'f32, -0.388'f32), (0.090'f32, -0.3985'f32),
    (0.0001'f32, -0.3986'f32)], 72), brassEdge)
  art.put(base, "bench", blockMesh(vec3(4.0, 0.04, 3.0), bevel = metres(0.004)), bench, moveBy(0, -0.4195, 0))
  # The room's one window stands behind the bow, high, and lies in the brass.
  art.lightPanel(base, "window", metres(1.10), metres(0.30), vec3(11.0, 8.7, 6.1),
                 moveBy(0.06, 0.98, 1.20)*pitch(radians(-0.72)))
  # Low side cards graze the grains. The polished plate throws them away from
  # an overhead camera, so figures read bright on dark metal.
  art.lightPanel(base, "left", metres(0.16), metres(0.9), vec3(9.0, 11.5, 15.0),
                 moveBy(-1.15, 0.17, -0.05)*yaw(radians(1.5708))*roll(radians(1.5708)))
  art.lightPanel(base, "right", metres(0.13), metres(0.8), vec3(13.0, 9.6, 6.4),
                 moveBy(1.15, 0.14, -0.15)*yaw(radians(1.5708))*roll(radians(1.5708)))

# ------------------------------------------------------------------ the camera
type View = object
  eye, aim: array[3, float32]
  mm, stop: float32
  focus: float32 ## Distance along the view, zero for the aim point.

func mix(a, b: View, u: float32): View =
  for i in 0..2:
    result.eye[i] = a.eye[i]+(b.eye[i]-a.eye[i])*u
    result.aim[i] = a.aim[i]+(b.aim[i]-a.aim[i])*u
  result.mm = a.mm+(b.mm-a.mm)*u
  result.stop = a.stop+(b.stop-a.stop)*u

type Shot = object
  name: string
  at, until: float64
  exposure: float32
  a, b: View

const shots = [
  Shot(name: "dark", at: 0, until: 3.6, exposure: 1.5,
    a: View(eye: [-0.33, 0.120, -0.50], aim: [0.010, 0.010, 0.02], mm: 50, stop: 4),
    b: View(eye: [-0.28, 0.140, -0.46], aim: [0.012, 0.006, 0.03], mm: 50, stop: 4)),
  Shot(name: "waves", at: 3.6, until: 7.0, exposure: 0.95,
    a: View(eye: [0.26, 0.30, -0.36], aim: [0.0, 0.004, 0.010], mm: 50, stop: 5.6),
    b: View(eye: [0.17, 0.35, -0.35], aim: [0.0, 0.002, 0.005], mm: 50, stop: 5.6)),
  Shot(name: "cross", at: 7.0, until: 10.5, exposure: 2.1,
    a: View(eye: [0.03, 0.64, -0.12], aim: [0, 0, 0.0], mm: 50, stop: 5.6),
    b: View(eye: [-0.03, 0.60, -0.10], aim: [0, 0, 0.0], mm: 50, stop: 5.6)),
  Shot(name: "lattice", at: 10.5, until: 13.1, exposure: 1.15,
    a: View(eye: [-0.135, 0.066, -0.170], aim: [0.0, 0.002, 0.0], mm: 60, stop: 5.6),
    b: View(eye: [-0.105, 0.054, -0.130], aim: [0.0, 0.002, 0.0], mm: 60, stop: 5.6)),
  Shot(name: "gem", at: 13.1, until: 16.6, exposure: 0.95,
    a: View(eye: [-0.080, 0.062, -0.115], aim: [0.0, 0.0022, 0.0], mm: 70, stop: 11),
    b: View(eye: [-0.050, 0.070, -0.116], aim: [0.0, 0.0022, 0.0], mm: 70, stop: 11)),
  Shot(name: "split", at: 16.6, until: 19.5, exposure: 0.85,
    a: View(eye: [0.010, 0.066, -0.135], aim: [0.0, 0.0015, 0.0], mm: 60, stop: 11),
    b: View(eye: [-0.006, 0.090, -0.165], aim: [0.0, 0.0015, 0.0], mm: 60, stop: 11)),
  Shot(name: "grid", at: 19.5, until: 21.7, exposure: 2.1,
    a: View(eye: [-0.02, 0.60, -0.10], aim: [0, 0, 0.0], mm: 50, stop: 5.6),
    b: View(eye: [0.01, 0.63, -0.11], aim: [0, 0, 0.0], mm: 50, stop: 5.6)),
  Shot(name: "mend", at: 21.7, until: filmSeconds, exposure: 1.0,
    a: View(eye: [0.050, 0.075, -0.200], aim: [0.0, 0.003, 0.002], mm: 60, stop: 8),
    b: View(eye: [0.020, 0.052, -0.150], aim: [0.0, 0.003, 0.002], mm: 60, stop: 8))]

proc view(shot: Shot): Composition =
  result = proc(tick: Tick): Exposure =
    let s = float64(int64(tick))/48000.0
    let f = clamp(int(s*fps+1e-6), 0, frames-1)
    let t = times[f]
    let u = clamp((s-shot.at)/(shot.until-shot.at), 0.0, 1.0)
    let v = mix(shot.a, shot.b, float32(u))
    let eye = vec3(v.eye[0], v.eye[1], v.eye[2])
    let aim = vec3(v.aim[0], v.aim[1], v.aim[2])
    result = composeShot(tick, Point[World](eye), Point[World](aim), near = metres(0.004), far = metres(20))
    result.light = meshLights(4)
    result.light.exposure = shot.exposure
    result.light.film = fmAgX
    # Bloom keeps only channels above one, so bright brass would glow red.
    result.light.bloom = 0.008
    result.light.halation = 0
    result.light.grain = 0.010
    result.light.vignette = 0.22
    result.photograph(lens(v.mm, 24, v.stop), metres(length(eye-aim)))
    result.art.placeSet(studioSet)
    result.art.addBow(t)
    result.art.put(root(), "sand", grains.sandMesh(f, grain), sandstone)
    let liquid = drops.liquidMesh(f, underside = false)
    if liquid != nil: result.art.put(root(), "water", liquid, water)

proc film*(): Edit =
  var cuts: seq[Cut]
  for i in 1..<shots.len:
    cuts.add cut(Beat(tick: Tick(int64(round(shots[i].at*48000))), name: shots[i].name), view(shots[i]))
  edit(view(shots[0]), cuts)

when isMainModule:
  var mode = "stills"
  var dir = "build/sympathetic/stills"
  var list = @[60, 160, 245, 305, 372, 445, 510, 640]
  var width = 480
  var samples = 4
  var first = 0
  var past = frames
  var i = 1
  while i < paramCount():
    let value = paramStr(i+1)
    case paramStr(i)
    of "--mode": mode = value
    of "--out": dir = value
    of "--width": width = parseInt(value)
    of "--samples": samples = parseInt(value)
    of "--first": first = parseInt(value)
    of "--past": past = parseInt(value)
    of "--frames":
      list = @[]
      for v in value.split(','): list.add parseInt(v)
    else: quit "Unknown option " & paramStr(i)
    inc i, 2
  let device = getEnv("SCULPT_GPU", "7900 XTX")
  # The cinematic preset traces twice this size, then filters down.
  let preset = take(width, samples, 12, height = width*9 div 16).finalRender
  createDir(dir)
  if mode == "movie":
    discard film().renderGpuFinal(dir, first, past, device, preset, hip = false, resident = true, pipeline = false, resume = true)
  else:
    for f in list:
      # Each still stands alone, without history from the rest of its shot.
      var at = 0
      for k in 0..<shots.len:
        if float64(f)/fps >= shots[k].at-1e-6: at = k
      discard edit(view(shots[at]), cut(Beat(tick: Tick(int64(f)*48000 div fps), name: shots[at].name), view(shots[at]))).renderGpuFinal(
        dir, f, f+1, device, preset, hip = false, resident = true, pipeline = false, resume = true)
