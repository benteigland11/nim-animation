## Cars at real speeds, the cameras that chase them, and a check on how fast a shot
## will feel. Speed on film is not the number on the dial. People judge it by how many
## lens heights of ground go by each second and by how often near things flick past,
## so a car at 200 seen from three metres up looks slower than one at 100 seen from
## the door sill. `readDrive` measures both before anything is rendered.
##
## Everything is a plain function of time, so any frame can be rendered on its own.
import std/[math, strformat]
import ./[api, forms, surface]

type
  LensView* = tuple[eye, aim: Vec3, mm: float32]
  Drive* = object
    ## Flat out, then hard on the brakes to a mark. Time and place of the stop are
    ## fixed, since that is what the acting after it depends on.
    stop*: Vec3
    toward*: float32       ## Heading, radians about Y from +Z.
    at*: float32           ## Second at which it stands still.
    cruise*: float32       ## Metres per second.
    brake*: float32        ## Metres per second squared. Slicks manage 14, downforce 20.
  PathAt* = proc(t: float32): Vec3 {.closure.}
  DriveReading* = object
    ## One shot as the audience feels it.
    seconds*: float32
    kmh*: float32          ## Top speed of the car.
    height*: float32       ## Mean height of the lens over the ground.
    ground*: float32       ## Lens heights of ground passed each second.
    flybys*: float32       ## Things that go past within eight metres of the lens, each second.
    crossing*: float32     ## Fastest move of the car over the frame, frame widths a second.
    pan*: float32          ## Fastest turn of the lens, frame widths a second.
    fill*: float32         ## Mean height of the car in the frame, 1 is all of it.
    lost*: float32         ## Share of the shot with the car's middle out of frame.
    beneath*: float32      ## Lowest clearance of the lens over the ground.
    roam*: float32         ## How far the car wanders over the frame, in widths, its change of size included.
    ride*: float32         ## Mean speed of the lens itself, metres per second.

func kmh*(speed: float32): float32 = speed * 3.6'f32
func mps*(kmh: float32): float32 = kmh / 3.6'f32

func drive*(stop: Vec3; at, cruise: float32; brake = 14'f32; toward = 0'f32): Drive =
  if not (cruise > 0 and brake > 0 and isFinite(at)): raise newException(ValueError, "A drive needs a speed and a brake above zero")
  Drive(stop: stop, toward: toward, at: at, cruise: cruise, brake: brake)

func left*(d: Drive; t: float32): float32 =
  ## Metres still to go.
  let s = max(0'f32, d.at - t)
  let slow = d.cruise / d.brake
  if s <= slow: 0.5'f32 * d.brake * s * s
  else: 0.5'f32 * d.brake * slow * slow + d.cruise * (s - slow)
func speed*(d: Drive; t: float32): float32 = min(d.cruise, d.brake * max(0'f32, d.at - t))
func ahead*(d: Drive): Vec3 = vec3(sin(d.toward), 0, cos(d.toward))
func place*(d: Drive; t: float32): Vec3 = d.stop - d.ahead * d.left(t)
func brakesOn*(d: Drive): float32 = d.at - d.cruise / d.brake
func dive*(d: Drive; t: float32): float32 =
  ## How hard the nose is down, 0 to 1, with the rock back after it stops.
  let on = smoothstep(d.brakesOn, d.brakesOn + 0.35'f32, t)
  if t < d.at: on else: exp(-(t - d.at) * 5) * cos((t - d.at) * 11)

func buzz*(t, speed: float32; rough = 1'f32; seed = 1'u32): tuple[eye, aim: Vec3] =
  ## What the road does to a camera on a car. It grows with speed. Add `eye` to the
  ## lens and `aim` to a point ten metres ahead of it.
  let k = rough * min(1.6'f32, speed / 45)
  func n(hz, lane: float32): float32 = valueNoise3(vec3(t * hz, lane, 0.5), seed)
  result.eye = vec3(0.004'f32 * n(9, 1.5), 0.009'f32 * n(7, 2.5) + 0.004'f32 * n(19, 3.5), 0) * k
  result.aim = result.eye + vec3(0.035'f32 * n(5, 4.5) + 0.018'f32 * n(17, 5.5), 0.055'f32 * n(6, 6.5) + 0.030'f32 * n(21, 7.5), 0) * k

proc cameraCar*(path: PathAt; t: float32; from0: Vec3; look = vec3(0, 0.7, 0); mm = 28'f32; lag = 0.45'f32;
                toward = 0'f32; speed = 45'f32; rough = 1'f32; play = 1'f32; seed = 1'u32): LensView =
  ## A lens on an arm that drives with the car. `from0` and `look` are right-handed
  ## offsets with +Z along `toward`. The driver answers `lag` seconds late, so the car
  ## surges in the frame when it brakes or goes. Two drivers never hold a gap either, so
  ## it opens and closes by about `play` metres. A lens tied rigidly to the car makes the
  ## car look parked in front of a moving screen. Move `from0` with time as well when the
  ## shot should gain on the car or be left behind.
  let c = cos(toward); let s = sin(toward)
  func turned(v: Vec3): Vec3 = vec3(v[0] * c + v[2] * s, v[1], v[2] * c - v[0] * s)
  proc late(shift: float32): Vec3 =
    const steps = 12
    for i in 0..steps: result = result + path(t - shift - lag * i.float32 / steps) * (1 / float32(steps + 1))
    # Hold the gap at a steady speed.
    result = result + (path(t - shift - lag) - path(t - shift - lag * 2)) * 0.5'f32
  let shake = buzz(t, speed, rough)
  let base = late(0)
  func sway(hz, lane: float32): float32 = valueNoise3(vec3(t * hz, lane, 0.5), seed + 40)
  let gap = vec3(0.35'f32 * sway(0.7, 1.5), 0.05'f32 * sway(0.9, 2.5), 1.3'f32 * sway(0.55, 3.5)) * play
  let miss = vec3(0.10'f32 * sway(1.3, 4.5), 0.10'f32 * sway(1.7, 5.5), 0.75'f32 * sway(0.9, 6.5)) * play
  result.eye = base + turned(from0 + gap) + turned(shake.eye)
  # The operator on the arm keeps the car in frame, nearly.
  result.aim = path(t) * 0.8'f32 + base * 0.2'f32 + turned(look + miss) + turned(shake.aim)
  result.mm = mm

proc trackside*(path: PathAt; t, start: float32; eye: Vec3; look = vec3(0, 0.6, 0); mm = 35'f32;
                reaction = 0.10'f32; fastest = 5.5'f32): LensView =
  ## An operator at the edge of the track who pans with the car. A close pass is too
  ## quick for anyone, so the lens falls behind, swings, and finds the car again.
  ## `start` is the first second of the shot and `fastest` the quickest turn of the
  ## head in radians a second.
  const hz = 240'f32
  proc bearing(at: float32): array[2, float32] =
    let d = path(at) + look - eye
    [arctan2(d[0], d[2]), arctan2(d[1], sqrt(d[0] * d[0] + d[2] * d[2]))]
  var now = bearing(start)
  var turn: array[2, float32]
  let steps = max(0, int((t - start) * hz))
  for i in 1..steps:
    let goal = bearing(start + i.float32 / hz - reaction)
    for k in 0..1:
      var off = goal[k] - now[k]
      if k == 0:
        while off > PI: off -= Turn
        while off < -PI: off += Turn
      # A fluid head: a spring toward the car with a little too much follow-through.
      turn[k] = clamp(turn[k] + (off * 150 - turn[k] * 17) / hz, -fastest, fastest)
      now[k] += turn[k] / hz
  result.eye = eye
  result.aim = eye + vec3(sin(now[0]) * cos(now[1]), sin(now[1]), cos(now[0]) * cos(now[1])) * 10
  result.mm = mm

proc readDrive*(view: proc(t: float32): LensView; car: PathAt; start, stop: float32; scenery: openArray[Vec3] = [];
                tall = 1.4'f32; ground = 0'f32; aspect = 2.4'f32; gate = 24'f32): DriveReading =
  ## Measures a shot at 48 samples a second. `scenery` is where the things beside the
  ## road stand: posts, cars, markers. `gate` is the sensor height in millimetres.
  if stop <= start: raise newException(ValueError, "A shot has to last some time")
  const hz = 48'f32
  let n = max(2, int((stop - start) * hz))
  func on(v: LensView; p: Vec3): tuple[x, y, deep: float32] =
    let f = unit(v.aim - v.eye)
    let r = unit(cross(f, vec3(0, 1, 0)))
    let u = cross(r, f)
    let d = p - v.eye
    let deep = dot(d, f)
    let scale = v.mm / gate / max(0.05'f32, deep)  # Frame heights.
    (dot(d, r) * scale / aspect, dot(d, u) * scale, deep)
  result.seconds = stop - start
  result.beneath = 1e9
  var last: LensView
  var lastOn: tuple[x, y, deep: float32]
  var low = [1e9'f32, 1e9, 1e9]
  var high = [-1e9'f32, -1e9, -1e9]
  for i in 0..n:
    let t = start + (stop - start) * i.float32 / n.float32
    let v = view(t)
    let p = car(t)
    let dt = (stop - start) / n.float32
    let over = v.eye[1] - ground
    result.height += over / float32(n + 1)
    result.beneath = min(result.beneath, over)
    let at = v.on(p + vec3(0, tall * 0.5'f32, 0))
    if at.deep <= 0 or abs(at.x) > 0.5'f32 or abs(at.y) > 0.5'f32: result.lost += 1 / float32(n + 1)
    else: result.fill += min(1'f32, tall * v.mm / gate / at.deep) / float32(n + 1)
    if at.deep > 0:
      for k, q in [at.x, at.y / aspect, ln(at.deep) * 0.25'f32]:
        low[k] = min(low[k], q); high[k] = max(high[k], q)
    if i > 0:
      result.kmh = max(result.kmh, kmh(length(p - car(t - dt)) / dt))
      let moved = v.eye - last.eye
      result.ground += sqrt(moved[0] * moved[0] + moved[2] * moved[2]) / max(0.05'f32, over) / (stop - start)
      result.ride += length(moved) / (stop - start)
      if at.deep > 0 and lastOn.deep > 0 and max(abs(at.x), abs(lastOn.x)) < 0.75'f32:
        result.crossing = max(result.crossing, abs(at.x - lastOn.x) / dt)
      let a = unit(v.aim - v.eye); let b = unit(last.aim - last.eye)
      let wide = 2 * arctan(gate * aspect * 0.5'f32 / v.mm)
      result.pan = max(result.pan, arccos(clamp(dot(a, b), -1'f32, 1'f32)) / dt / wide)
      for s in scenery:
        # It went from in front of the lens to behind it, close by, on either's account.
        let f = unit(vec3(a[0], 0, a[2]))
        let g = unit(vec3(b[0], 0, b[2]))
        if length(vec3(s[0] - v.eye[0], 0, s[2] - v.eye[2])) < 8 and dot(s - v.eye, f) * dot(s - last.eye, g) < 0: result.flybys += 1 / (stop - start)
    last = v
    lastOn = at
  if high[0] > low[0]: result.roam = max(high[0] - low[0], max(high[1] - low[1], high[2] - low[2]))
  result.fill = result.fill / max(0.01'f32, 1 - result.lost)

func whole(x: float32): int = int(round(x))

func notes*(r: DriveReading): seq[string] =
  ## What to change, in the order it matters.
  let moving = r.kmh > 15  # Standing still is a scene, not a slow chase.
  if moving and r.kmh < 90: result.add &"The car does {whole(r.kmh)} km/h, which is traffic. Racing starts at about 150. Fix this before the camera."
  if r.beneath < 0.06: result.add &"The lens goes to {r.beneath:.2f} m over the ground and will cut into it."
  if moving and r.ground < 40 and r.flybys < 4 and r.crossing < 1.2:
    let speed = r.ground * r.height
    let low = max(0.25'f32, speed / 60)
    if speed > 5: result.add &"It will feel slow: {whole(r.ground)} lens heights of ground a second. Bring the lens from {r.height:.1f} m down to {low:.1f} m, or run it past posts and parked cars."
    else: result.add &"The lens stands still and the car crosses at {r.crossing:.1f} frame widths a second. Go closer to the line, or let the car come past the lens."
  if moving and r.ride > 8 and r.lost < 0.3 and r.roam < 0.05'f32 * min(1.5'f32, r.seconds):
    result.add "The car is nailed to one spot in the frame and will look parked in front of a screen. Let the lens gain on it or drop back during the shot, or give `cameraCar` more `play`."
  if r.lost > 0.3: result.add &"The car is out of frame for {whole(r.lost * 100)}% of the shot."
  if r.fill < 0.06 and r.lost < 1: result.add &"The car is {whole(r.fill * 100)}% of the frame height. A longer lens or a nearer one."
  if r.pan in 0.15'f32..0.9'f32 and r.crossing > r.pan * 0.6'f32: result.add &"The background slides {r.pan:.1f} frame widths a second without following the car. It will stutter. Pan with the car, take seven seconds over it, or whip."

func `$`*(r: DriveReading): string =
  &"{r.seconds:.1f} s  {whole(r.kmh)} km/h  lens {r.height:.2f} m  ground {whole(r.ground)}/s  flybys {r.flybys:.1f}/s  crossing {r.crossing:.1f}  pan {r.pan:.1f}  car {whole(r.fill * 100)}% of frame  roam {r.roam:.2f}  lost {whole(r.lost * 100)}%"
