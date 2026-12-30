## Motion blur for fast shots at the price of one frame. A film shutter stands open for
## about half of each frame, and a car at 200 km/h goes a metre in that time. Rendered
## frozen, posts and ground stay sharp and the car looks parked in front of them.
##
## The lens path is known and so is the path of everything rigid that moves, so the
## streak of every pixel follows from its depth. No second trace is needed. Bodies that
## bend within a frame still want real slices, see `followMotion`. So does a shot whose
## subject is at the very rim, since a streak that begins outside the frame is unknown.
##
## Use it on a render:  preset.withOverlay("shutter", shutterBlur(lensAt, moversAt))
import std/math
import ./[forms, surface, director, chasecam]

type
  Mover* = object
    ## A rigid thing on the move, as a box in its own frame. What the picture shows
    ## inside the box moves with it. Later movers win, so put a wheel after its car.
    pose*: proc(t: float32): Pose {.closure.}
    low*, high*: Vec3
    spin*: float32         ## Turns about its own X as well, radians a second.
  Frame = object
    origin: Vec3
    axes: array[3, Vec3]
  Body = object
    at, before, after: Frame
    low, high: Vec3
    spin: float32
  Glass = object
    eye, right, up, fwd: Vec3
    scale: float32
  Job = object
    ## Shared by the threads of one pass. Each writes only its own rows.
    w, h, first, past, pass: int
    src, dst: ptr UncheckedArray[Vec4]
    deep: ptr UncheckedArray[float32]
    vel: ptr UncheckedArray[array[2, float32]]
    who: ptr UncheckedArray[int16]
    tiles: ptr UncheckedArray[array[2, float32]]
    bodies: ptr UncheckedArray[Body]
    many: int
    now, before, after: Glass
    open, longest: float32

const tile = 32
const beyond = 1e5'f32

func mover*(pose: proc(t: float32): Pose {.closure.}; low, high: Vec3; spin = 0'f32): Mover =
  for k in 0..2:
    if not (low[k] < high[k]): raise newException(ValueError, "A mover's box needs a low corner below its high one")
  Mover(pose: pose, low: low, high: high, spin: spin)

func wheel*(pose: proc(t: float32): Pose {.closure.}; at: Vec3; radius, wide, speed: float32): Mover =
  ## A wheel at `at` in the frame of its car, rolling forward along +Z at `speed` m/s.
  if not (radius > 0 and wide > 0): raise newException(ValueError, "A wheel needs a radius and a width above zero")
  let hub: Pose = moveBy(at[0], at[1], at[2])
  Mover(pose: (proc(t: float32): Pose = pose(t) * hub), low: vec3(-wide * 0.5'f32, -radius, -radius),
        high: vec3(wide * 0.5'f32, radius, radius), spin: speed / radius)

func frameOf(p: Pose): Frame =
  result.origin = p.apply(localPoint(0, 0, 0)).rawVec3
  for k in 0..2:
    var e: Vec3
    e[k] = 1
    result.axes[k] = unit(p.apply(Point[Local](e)).rawVec3 - result.origin)
func into(f: Frame; p: Vec3): Vec3 =
  let d = p - f.origin
  vec3(dot(d, f.axes[0]), dot(d, f.axes[1]), dot(d, f.axes[2]))
func outOf(f: Frame; q: Vec3): Vec3 = f.origin + f.axes[0] * q[0] + f.axes[1] * q[1] + f.axes[2] * q[2]

func glass(v: LensView; h: int; gate: float32): Glass =
  result.eye = v.eye
  result.fwd = unit(v.aim - v.eye)
  result.right = unit(cross(result.fwd, vec3(0, 1, 0)))
  result.up = cross(result.right, result.fwd)
  result.scale = v.mm / gate * h.float32
func seen(g: Glass; p: Vec3; w, h: int): tuple[x, y, deep: float32] {.inline.} =
  let d = p - g.eye
  let deep = dot(d, g.fwd)
  let k = g.scale / max(deep, 0.02'f32)
  (w.float32 * 0.5'f32 + dot(d, g.right) * k, h.float32 * 0.5'f32 - dot(d, g.up) * k, deep)
func point(g: Glass; x, y, deep: float32; w, h: int): Vec3 {.inline.} =
  g.eye + (g.fwd + g.right * ((x - w.float32 * 0.5'f32) / g.scale) + g.up * ((h.float32 * 0.5'f32 - y) / g.scale)) * deep

func owner(j: Job; p: Vec3): int {.inline.} =
  result = -1
  for k in countdown(j.many - 1, 0):
    let b = addr j.bodies[k]
    let q = b.at.into(p)
    if q[0] < b.low[0] or q[0] > b.high[0] or q[1] < b.low[1] or q[1] > b.high[1] or q[2] < b.low[2] or q[2] > b.high[2]: continue
    if b.spin != 0 and q[1] * q[1] + q[2] * q[2] > b.high[1] * b.high[1]: continue
    return k

func jitter(x, y: int): float32 {.inline.} =
  ## Interleaved gradient noise. Fixed in the frame, so nothing crawls.
  let f = 0.06711056'f32 * x.float32 + 0.00583715'f32 * y.float32
  let g = 52.9829189'f32 * (f - floor(f))
  g - floor(g)

func motion(j: Job; x, y: int) =
  ## How far each pixel travels while the shutter is open.
  let i = y * j.w + x
  let deep = if j.deep[i] > 0 and j.deep[i] < beyond: j.deep[i] else: beyond
  let p = j.now.point(x.float32 + 0.5'f32, y.float32 + 0.5'f32, deep, j.w, j.h)
  let k = if deep < beyond: j.owner(p) else: -1
  j.who[i] = k.int16
  var a = p
  var b = p
  if k >= 0:
    let q = j.bodies[k].at.into(p)
    a = j.bodies[k].before.outOf(q)
    b = j.bodies[k].after.outOf(q)
  let s = j.before.seen(a, j.w, j.h)
  let e = j.after.seen(b, j.w, j.h)
  # Both ends were taken an eighth of the shutter apart, so that a post beside the
  # lens is still in front of it at both.
  var v = [(e.x - s.x) * 8, (e.y - s.y) * 8]
  if s.deep <= 0.05'f32 or e.deep <= 0.05'f32: v = [0'f32, 0'f32]
  let long = hypot(v[0], v[1])
  if long > j.longest: v = [v[0] * j.longest / long, v[1] * j.longest / long]
  j.vel[i] = v

func turned(j: Job; x, y: int) =
  ## Rubber and spokes smear along their arc, not along a line.
  let i = y * j.w + x
  j.dst[i] = j.src[i]
  let k = j.who[i].int
  if k < 0 or j.bodies[k].spin == 0: return
  let body = addr j.bodies[k]
  let angle = clamp(body.spin * j.open, -float32(2 * PI), float32(2 * PI))
  let q = body.at.into(j.now.point(x.float32 + 0.5'f32, y.float32 + 0.5'f32, j.deep[i], j.w, j.h))
  let taps = 32
  var sum = j.src[i]
  var n = 1'f32
  let shift = jitter(x, y)
  for t in 0..<taps:
    let a = angle * ((t.float32 + shift) / taps.float32 - 0.5'f32)
    let c = cos(a); let s = sin(a)
    let at = j.now.seen(body.at.outOf(vec3(q[0], q[1] * c - q[2] * s, q[1] * s + q[2] * c)), j.w, j.h)
    let sx = int(floor(at.x)); let sy = int(floor(at.y))
    if sx < 0 or sy < 0 or sx >= j.w or sy >= j.h: continue
    let m = sy * j.w + sx
    if j.who[m].int != k: continue
    for c in 0..3: sum[c] += j.src[m][c]
    n += 1
  for c in 0..3: j.dst[i][c] = sum[c] / n

func smear(j: Job; x, y: int) =
  ## A pixel takes its own streak first. Whatever stands clearly in front and swept
  ## across it is then laid over, for as much of the exposure as it was there. The tiles
  ## are McGuire's, see "A Reconstruction Filter for Plausible Motion Blur", 2012.
  let i = y * j.w + x
  j.dst[i] = j.src[i]
  let tw = (j.w + tile - 1) div tile
  let th = (j.h + tile - 1) div tile
  let dither = jitter(x, y)
  # Step across tile borders at random, so tiles do not show.
  let tx = clamp(int((x.float32 + (dither - 0.5'f32) * tile * 0.5'f32) / tile), 0, tw - 1)
  let ty = clamp(int((y.float32 + (jitter(y, x) - 0.5'f32) * tile * 0.5'f32) / tile), 0, th - 1)
  let most = j.tiles[ty * tw + tx]
  let far = hypot(most[0], most[1])
  let own = j.vel[i]
  let mine = hypot(own[0], own[1])
  if far <= 0.75'f32 and mine <= 0.75'f32: return
  # One over depth is linear across the picture for any flat surface, so the surface
  # under this pixel can be followed along the streak. Ground runs far deeper than
  # any fixed tolerance would allow.
  func inverse(j: Job; m: int): float32 {.inline.} =
    if j.deep[m] > 0 and j.deep[m] < beyond: 1 / j.deep[m] else: 1 / beyond
  func smaller(a, b: float32): float32 {.inline.} = (if abs(a) < abs(b): a else: b)
  let iz = j.inverse(i)
  let gx = smaller(j.inverse(y * j.w + min(j.w - 1, x + 1)) - iz, iz - j.inverse(y * j.w + max(0, x - 1)))
  let gy = smaller(j.inverse(min(j.h - 1, y + 1) * j.w + x) - iz, iz - j.inverse(max(0, y - 1) * j.w + x))
  template nearer(a, b: float32): float32 = clamp((b - a) / (0.05'f32 * min(a, b)) - 0.5'f32, 0'f32, 1'f32)  # a clearly before b
  template tap(v: array[2, float32]; f: float32; body: untyped) =
    let ox {.inject.} = v[0] * f
    let oy {.inject.} = v[1] * f
    let sx = int(floor(x.float32 + 0.5'f32 + ox)); let sy = int(floor(y.float32 + 0.5'f32 + oy))
    if sx >= 0 and sy >= 0 and sx < j.w and sy < j.h:
      let m {.inject.} = sy * j.w + sx
      let zm {.inject.} = 1 / j.inverse(m)
      let z {.inject.} = 1 / max(1 / beyond, iz + gx * ox + gy * oy)
      body
  var trail = j.src[i]
  if mine > 0.75'f32:
    var n = 1'f32
    let taps = clamp(int(mine * 0.45'f32), 6, 48)
    for t in 0..<taps:
      tap(own, (t.float32 + dither) / taps.float32 - 0.5'f32):
        # Something nearer has its own way to go and is not part of this streak.
        let ok = 1 - nearer(zm, z)
        for c in 0..3: trail[c] += j.src[m][c] * ok
        n += ok
    for c in 0..3: trail[c] = trail[c] / n
  if far <= 0.75'f32:
    j.dst[i] = trail
    return
  let taps = clamp(int(far * 0.45'f32), 8, 56)
  var over: Vec4
  var n, cover = 0'f32
  for t in 0..<taps:
    n += 1
    tap(most, (t.float32 + dither) / taps.float32 - 0.5'f32):
      let its = j.vel[m]
      let fast = hypot(its[0], its[1])
      let d = hypot(ox, oy)
      # Only light travelling along this line, and this far, can have crossed here.
      let along = if d < 0.5'f32 or fast < 0.5'f32: 1'f32 else: abs(its[0] * ox + its[1] * oy) / (fast * d)
      let swept = nearer(zm, z) * (1 - smoothstep(0.47'f32 * fast, 0.53'f32 * fast + 0.5'f32, d)) * smoothstep(0.7'f32, 0.95'f32, along)
      for c in 0..3: over[c] += j.src[m][c] * swept
      cover += swept
  for c in 0..3: j.dst[i][c] = trail[c] * (1 - cover / n) + over[c] / n

proc work(j: ptr Job) {.thread.} =
  for y in j.first..<j.past:
    for x in 0..<j.w:
      case j.pass
      of 0: j[].motion(x, y)
      of 1: j[].turned(x, y)
      else: j[].smear(x, y)

proc run(job: Job; pass, workers: int) =
  var jobs = newSeq[Job](workers)
  var pool = newSeq[Thread[ptr Job]](workers)
  for k in 0..<workers:
    jobs[k] = job
    jobs[k].pass = pass
    jobs[k].first = job.h * k div workers
    jobs[k].past = job.h * (k + 1) div workers
    createThread(pool[k], work, addr jobs[k])
  joinThreads(pool)

proc blurShutter*(image: var Image; lensAt: proc(t: float32): LensView {.closure.}; movers: openArray[Mover];
                  seconds, open: float32; gate = 24'f32; longest = 0.16'f32; workers = 12) =
  ## Blurs a finished linear picture as a shutter open for `open` seconds about
  ## `seconds` would. `longest` caps a streak, as a share of the picture's width.
  let w = image.width.int
  let h = image.height.int
  if image.depthM.len != w * h or image.rgba.len != w * h: raise newException(ValueError, "Blur needs the picture's depth")
  if not (open >= 0 and longest > 0 and gate > 0 and workers in 1..64): raise newException(ValueError, "Invalid shutter")
  if open == 0 or w < 2 or h < 2: return
  let tiny = open / 16
  let mid = lensAt(seconds)
  # A cut inside the exposure is an edit, not a move. The lens stays in this shot
  # because `lensAt` is asked only a sixteenth of the shutter away.
  var bodies: seq[Body]
  for m in movers:
    bodies.add Body(at: m.pose(seconds).frameOf, before: m.pose(seconds - tiny).frameOf, after: m.pose(seconds + tiny).frameOf,
                    low: m.low, high: m.high, spin: m.spin)
  var vel = newSeq[array[2, float32]](w * h)
  var who = newSeq[int16](w * h)
  var spare = newSeq[Vec4](w * h)
  template raw(s: untyped; T: typedesc): untyped = cast[ptr UncheckedArray[T]](addr s[0])
  var job = Job(w: w, h: h, src: raw(image.rgba, Vec4), dst: raw(spare, Vec4), deep: raw(image.depthM, float32),
                vel: raw(vel, array[2, float32]), who: raw(who, int16), many: bodies.len,
                now: mid.glass(h, gate), before: lensAt(seconds - tiny).glass(h, gate), after: lensAt(seconds + tiny).glass(h, gate),
                open: open, longest: longest * w.float32)
  if bodies.len > 0: job.bodies = raw(bodies, Body)
  let hands = min(workers, h)
  job.run(0, hands)
  var spinning = false
  for b in bodies: spinning = spinning or b.spin != 0
  if spinning:
    job.run(1, hands)
    swap(job.src, job.dst)
  # The fastest move near each tile.
  let tw = (w + tile - 1) div tile
  let th = (h + tile - 1) div tile
  var most = newSeq[array[2, float32]](tw * th)
  var top = 0'f32
  template long(v: array[2, float32]): float32 = v[0] * v[0] + v[1] * v[1]
  for y in 0..<h:
    for x in 0..<w:
      let v = vel[y * w + x]
      let m = addr most[(y div tile) * tw + x div tile]
      if long(v) > long(m[]): m[] = v
      top = max(top, long(v))
  let ring = int(ceil(sqrt(top) * 0.5'f32 / tile))
  var near = most
  for ty in 0..<th:
    for tx in 0..<tw:
      for ny in max(0, ty - ring)..min(th - 1, ty + ring):
        for nx in max(0, tx - ring)..min(tw - 1, tx + ring):
          let v = most[ny * tw + nx]
          # Only what can reach this tile: near enough for its own streak.
          let gap = hypot(float32(max(0, abs(nx - tx) - 1)), float32(max(0, abs(ny - ty) - 1))) * tile
          if long(v) > long(near[ty * tw + tx]) and gap <= sqrt(long(v)) * 0.5'f32: near[ty * tw + tx] = v
  job.tiles = raw(near, array[2, float32])
  job.run(2, hands)
  if job.dst == raw(spare, Vec4): swap(image.rgba, spare)

proc shutterBlur*(lensAt: proc(t: float32): LensView {.closure.}; moversAt: proc(t: float32): seq[Mover] {.closure.} = nil;
                  gate = 24'f32; angle = 180'f32; longest = 0.16'f32): LinearOverlay =
  ## Motion blur for `withOverlay`. `lensAt` is the camera of the whole film in
  ## seconds, `moversAt` the rigid things on the move at a moment. `angle` is the
  ## shutter in degrees of the frame: 180 for film, 90 for the hard look of a fight.
  if lensAt == nil or not (angle in 0'f32..360'f32): raise newException(ValueError, "A shutter needs a lens and 0 to 360 degrees")
  result = proc(image: var Image; frame: int; open, close: Tick) =
    let t = float32(float64(int64(open) + int64(close)) / 96000)
    let movers = if moversAt == nil: newSeq[Mover]() else: moversAt(t)
    image.blurShutter(lensAt, movers, t, angle / 360 / 24, gate, longest)
