## What a person does while doing nothing: where the eyes go, when the lids
## close, and which leg carries the weight. Every value comes from published
## measurements, listed beside it. Seconds, degrees and metres.
##
## All functions take a seed and a time and can be sampled in any order. The
## same seed always gives the same person.
import std/math

type
  GazeHabit* = enum
    ## What the person is busy with.
    listening, talking, thinking
  GazeTiming* = object
    ## Lengths of looking at the mark and away from it, mean and spread.
    hold*, holdSpread*, away*, awaySpread*: float32
    limit*: float32            ## Largest glance, degrees. Up and down get half.
    blinksPerMinute*: float32
    headings*: array[8, float32] ## Weights every 45 degrees: up, up-right, right, ...
  Fixation* = object
    start*, side*, up*: float32  ## Degrees from the mark. Side is to the person's own left.
    away*: bool                  ## A glance off the mark, not a look within it.
  Look* = object
    side*, up*: float32
    away*: bool
    moving*: bool
  StandingHabit* = object
    oneLeg*: float32         ## Share of the time spent resting on one leg.
    shiftsPerMinute*: float32 ## Changes of leg or back to both.
    fidgetsPerMinute*: float32 ## Brief moves that return to the same place.
    load*: float32           ## Weight difference between the legs at rest, 0.8 is 90 to 10.

const
  saccadeFloor* = 0.025'f32  ## Seconds. Shortest eye movement.
  saccadeSlope* = 0.0024'f32 ## Seconds per degree. Lee, Badler and Badler (2002) give 0.002 to 0.0027.
  blinkGap = 0.5'f32
  closing = 0.41'f32 ## Share of a blink. Lids close 40 to 47% faster than they open (optoelectronic study, 2008).

func gazeTiming*(habit: GazeHabit): GazeTiming =
  ## Lee, Badler and Badler, "Eyes Alive" (SIGGRAPH 2002), counted there in frames
  ## at 30 a second, with the thinking mode and size limits of SmartBody. Blink
  ## rates from Bentivoglio and others (1997): 17 at rest, 26 in conversation.
  const social = [15.54'f32, 6.46, 17.69, 7.44, 16.80, 7.89, 20.38, 7.79]
  case habit
  of listening:
    GazeTiming(hold: 237.5/30, holdSpread: 47.1/30, away: 13.0/30, awaySpread: 7.1/30,
      limit: 10, blinksPerMinute: 17, headings: social)
  of talking:
    GazeTiming(hold: 93.9/30, holdSpread: 94.9/30, away: 27.8/30, awaySpread: 24.0/30,
      limit: 12, blinksPerMinute: 26, headings: social)
  of thinking:
    GazeTiming(hold: 2.0, holdSpread: 1.0, away: 180.0/30, awaySpread: 47.0/30,
      limit: 12, blinksPerMinute: 17,
      headings: [5.46'f32, 10.54, 24.69, 6.44, 6.89, 12.80, 26.38, 6.79])

func standingHabit*(oneLeg = 0.33'f32): StandingHabit =
  ## Relaxed standing. Prado-Rico and Duarte (2019), 41 adults: weight sits near
  ## even or near 90 to 10, about 0.33 apart on average. Duarte, Harvey and
  ## Zatsiorsky (2000): just under two posture changes a minute, most of them
  ## fidgets, two to three for every lasting shift.
  StandingHabit(oneLeg: oneLeg, shiftsPerMinute: 0.5, fidgetsPerMinute: 1.25, load: 0.8)

func unit(seed, item, channel: uint32): float32 =
  ## Uniform in 0..<1, addressed by item and channel.
  var x = seed xor (item*0x9e3779b9'u32) xor ((channel + 1)*0x85ebca6b'u32)
  x = (x xor (x shr 16))*0x7feb352d'u32
  x = (x xor (x shr 15))*0x846ca68b'u32
  x = x xor (x shr 16)
  float32(x shr 8)/16777216'f32

func bell(seed, item, channel: uint32; mean, spread, least: float32): float32 =
  ## Normal draw held above `least`.
  let u = max(1e-6'f32, unit(seed, item, channel))
  let v = unit(seed, item, channel + 100)
  max(least, mean + spread*sqrt(-2*ln(u))*cos(2*PI.float32*v))

func smooth(a, b, t: float32): float32 =
  let u = clamp((t - a)/(b - a), 0'f32, 1'f32)
  u*u*(3 - 2*u)

func saccadeSeconds*(degrees: float32): float32 =
  ## Time the eyes take to jump this far.
  saccadeFloor + saccadeSlope*abs(degrees)

func glanceSize*(u, limit: float32): float32 =
  ## Size in degrees for a uniform draw `u` in 0..1. Small glances are far more
  ## common than large ones. Eyes Alive, equation for saccade magnitude.
  clamp(-6.9'f32*ln(max(u, 1e-4'f32)*15/15.7'f32), 0'f32, limit)

func glance(timing: GazeTiming; seed, item: uint32): tuple[side, up: float32] =
  var total = 0'f32
  for w in timing.headings: total += w
  var pick = unit(seed, item, 3)*total
  var heading = 7
  for i, w in timing.headings:
    if pick < w:
      heading = i
      break
    pick -= w
  let angle = heading.float32*PI.float32/4
  let limit = timing.limit*(1 - 0.25'f32*float32(heading mod 4 != 2) - 0.25'f32*float32(heading mod 4 == 0))
  let size = max(2'f32, glanceSize(unit(seed, item, 4), limit))
  (-size*sin(angle), size*cos(angle))

iterator fixations*(timing: GazeTiming; seed: uint32; scan: float32; until: float32;
                    glances = true): Fixation =
  ## Every resting place of the eyes from zero until just past `until`. `scan` is
  ## how far apart, in degrees, the eyes and mouth of the person watched appear;
  ## the look moves between them. Without `glances` it never leaves the mark.
  if not (timing.hold > 0 and timing.away > 0 and scan >= 0):
    raise newException(ValueError, "Expected positive looking times and a scan size of zero or more")
  # Join part way through a look, so that two people never start together.
  var t = -unit(seed, 0, 0)*timing.hold
  var item, step = 0'u32
  while t <= until:
    inc item
    let stop = t + bell(seed, item, 1, timing.hold, timing.holdSpread, 0.6)
    while t < stop and t <= until:
      inc step
      # The look rests on one eye, then the other, then the mouth.
      let part = int(unit(seed, step, 5)*3)
      yield Fixation(start: t,
        side: scan*([-0.5'f32, 0.5, 0][part] + 0.16*(unit(seed, step, 6) - 0.5)),
        up: scan*([0.1'f32, 0.1, -0.9][part]*0.8 + 0.16*(unit(seed, step, 7) - 0.5)))
      t += 0.35 + 1.5*unit(seed, step, 8)^2
    t = stop
    if glances and t <= until:
      let to = timing.glance(seed, item)
      yield Fixation(start: t, side: to.side, up: to.up, away: true)
      t += bell(seed, item, 2, timing.away, timing.awaySpread, 0.18)

func lookAt*(timing: GazeTiming; seed: uint32; t, scan: float32; glances = true): Look =
  ## Where the eyes point at time `t`, in degrees from the mark.
  var last, now: Fixation
  var first = true
  for f in timing.fixations(seed, scan, t, glances):
    if f.start > t: break
    last = if first: f else: now
    now = f
    first = false
  let distance = hypot(now.side - last.side, now.up - last.up)
  let span = saccadeSeconds(distance)
  let w = smooth(0, span, t - now.start)
  Look(side: last.side + (now.side - last.side)*w, up: last.up + (now.up - last.up)*w,
    away: now.away, moving: distance > 0 and t - now.start < span)

iterator blinks*(perMinute: float32; seed: uint32; until: float32): float32 =
  ## Start times. The gaps are uneven, as real ones are, never a steady beat.
  if perMinute notin 0.1'f32..60'f32:
    raise newException(ValueError, "Expected 0.1 to 60 blinks a minute")
  let spare = max(0.1'f32, 60/perMinute - blinkGap)
  var item = 0'u32
  var t = -unit(seed, item, 20)*spare
  while t <= until:
    yield t
    inc item
    t += blinkGap - spare*ln(max(1e-4'f32, 1 - unit(seed, item, 21)))

func lidAt*(age: float32; seconds = 0.17'f32): float32 =
  ## How far the lids are closed, 0 to 1, `age` seconds into one blink.
  if age <= 0 or age >= seconds: return 0
  if age < closing*seconds: smooth(0, closing*seconds, age)
  else: 1 - smooth(closing*seconds, seconds, age)

func blinkClosure*(perMinute: float32; seed: uint32; t: float32; seconds = 0.17'f32): float32 =
  ## How far the lids are closed at time `t`.
  for start in blinks(perMinute, seed, t): result = max(result, lidAt(t - start, seconds))

func blinkShare*(degrees: float32): float32 =
  ## How likely a turn of the gaze this large brings a blink with it. Evinger and
  ## others (1994) found one in 97% of turns over 33 degrees. The rise is ours.
  0.97'f32*smooth(8, 33, abs(degrees))

func weightAt*(habit: StandingHabit; seed: uint32; t: float32): float32 =
  ## Weight on the left leg less weight on the right, as a share of the body.
  ## Zero is even, 0.8 is 90 to 10. It holds for long stretches, then changes.
  func rest(k: uint32): float32 =
    let sign = if (unit(seed, 0, 30) < 0.5) == (k mod 2 == 0): 1'f32 else: -1'f32
    if unit(seed, k, 31) < habit.oneLeg: sign*habit.load*(0.86 + 0.14*unit(seed, k, 32))
    else: sign*0.2'f32*unit(seed, k, 33)
  if habit.shiftsPerMinute <= 0: return rest(0)
  let spare = max(1'f32, 60/habit.shiftsPerMinute - 6)
  var k = 0'u32
  var start = -unit(seed, 0, 34)*spare
  while true:
    let stop = start + 6 - spare*ln(max(1e-4'f32, 1 - unit(seed, k, 35)))
    if t < stop or k > 100_000: break
    start = stop
    inc k
  result = rest(k)
  # The whole body moves over in a little more than a second.
  if k > 0: result = rest(k - 1) + (result - rest(k - 1))*smooth(0, 1.3, t - start)
  if habit.fidgetsPerMinute > 0:
    let every = 60/habit.fidgetsPerMinute
    let slot = floor(t/every)
    if slot >= 0:
      let item = uint32(slot)
      let at = t - slot*every - unit(seed, item, 36)*max(0'f32, every - 3)
      let amount = 0.28'f32*(0.5 + 0.5*unit(seed, item, 37))
      result -= amount*clamp(result*5, -1'f32, 1'f32)*(smooth(0, 0.7, at) - smooth(1.1, 2.2, at))

func swayAt*(seed: uint32; t: float32): tuple[side, ahead: float32] =
  ## Metres the upright body drifts over its feet. Slower than the 9.2 mm a second
  ## measured under the feet with open eyes, where fast corrections add to it.
  func drift(channel: uint32; size: float32): float32 =
    for i, wave in [(0.0034'f32, 0.11'f32), (0.0017'f32, 0.29'f32), (0.0007'f32, 0.61'f32)]:
      let phase = 2*PI.float32*unit(seed, uint32(i), channel)
      result += size*wave[0]*sin(2*PI.float32*wave[1]*(0.9 + 0.2*unit(seed, uint32(i), channel + 1))*t + phase)
  (drift(40, 0.7), drift(50, 1))
