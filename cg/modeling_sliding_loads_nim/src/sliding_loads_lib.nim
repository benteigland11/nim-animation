## Cartesian support frame. Origin at the deck centre, +X along travel,
## +Y up, +Z toward the near edge. SI units. No rotation or tipping.
import std/math

type
  Slider* = object
    x*, speed*: float64             ## Centre (m) and speed (m/s) relative to deck.
    radius*, mass*: float64         ## Positive half-width (m) and mass (kg).
    hold*, drag*: float64           ## Static and kinetic friction, hold >= drag >= 0.
  SlideHit* = object
    first*, second*: int           ## -1 on either side denotes a fixed end rail.
    x*, impulse*: float64          ## Deck contact (m), positive impulse (N s).
  SlideLane* = object
    items: seq[Slider]
    half, gravity, rebound, threshold: float64

func finite(x: float64): bool = abs(x) < Inf

func slideLane*(items: openArray[Slider], halfLength: float64,
                rebound = 0.25, gravity = 9.81, threshold = 0.01): SlideLane =
  ## Left-to-right non-overlapping loads, positive deck half-length (m),
  ## restitution in [0,1], positive gravity (m/s²). Below threshold (m/s)
  ## resolve contact without bouncing or reporting another impact.
  if items.len == 0 or not (finite(halfLength) and halfLength > 0 and
      finite(gravity) and gravity > 0 and rebound >= 0 and rebound <= 1 and
      finite(threshold) and threshold >= 0):
    raise newException(ValueError,"Invalid lane or response")
  var edge = -halfLength
  for b in items:
    if not (finite(b.speed) and b.mass > 0 and finite(b.mass) and
        b.radius > 0 and b.x-b.radius >= edge and b.x+b.radius <= halfLength and
        finite(b.hold) and b.hold >= b.drag and b.drag >= 0):
      raise newException(ValueError,"Invalid or overlapping slider")
    edge = b.x+b.radius
  result = SlideLane(items: @items, half: halfLength, gravity: gravity,
                     rebound: rebound, threshold: threshold)

func loadAt*(lane: SlideLane, i: int): Slider = lane.items[i]

func advanceSlide*(lane: var SlideLane, dt, deckDeltaV: float64,
                   passes = 12): seq[SlideHit] =
  ## Positive step (s), change in support velocity (m/s), positive contact
  ## iterations. Use small steps relative to load width and closing speed.
  if lane.items.len == 0 or not (finite(dt) and dt > 0 and finite(deckDeltaV)) or passes < 1:
    raise newException(ValueError,"Invalid slide step")
  let gdt = lane.gravity*dt
  for b in lane.items.mitems:
    let old = b.speed
    let free = old-deckDeltaV
    if old == 0 and abs(free) <= b.hold*gdt:
      b.speed = 0
    else:
      b.speed = free-clamp(free,-b.drag*gdt,b.drag*gdt)
    b.x += (old+b.speed)*dt*0.5

  let n = lane.items.len
  for iteration in 0..<passes:
    var changed = false
    for j in 0..n:
      let i = j-1
      let left = if i < 0: Slider(x: -lane.half) else: lane.items[i]
      let right = if j == n: Slider(x: lane.half) else: lane.items[j]
      let depth = (left.x+left.radius)-(right.x-right.radius)
      if depth < 0: continue
      let closing = left.speed-right.speed
      if depth == 0 and closing <= 0: continue
      changed = true
      let a = if i < 0: 0.0 else: 1/left.mass
      let b = if j == n: 0.0 else: 1/right.mass
      let strike = closing > lane.threshold
      let impulse = max(0.0,closing)*(if strike: 1+lane.rebound else: 1.0)/(a+b)
      if i >= 0:
        lane.items[i].x -= depth*a/(a+b)
        lane.items[i].speed -= impulse*a
      if j < n:
        lane.items[j].x += depth*b/(a+b)
        lane.items[j].speed += impulse*b
      if strike:
        result.add SlideHit(first:i, second:(if j == n: -1 else: j),
          x:left.x+left.radius-depth*a/(a+b), impulse:impulse)
    if not changed: break
