## A small wick flame that leans, stretches, blows out, smokes and relights.
##
## Coordinate frame: cartesian, right-handed.
## Origin: chosen by the caller, who places the wick tip in world space.
## +X: right (metres). +Y: up, against gravity (metres). +Z: toward the viewer (metres).
##
## The wick releases parcels of hot vapour. Each rises on its own buoyancy, is
## carried by the surrounding air and glows until its fuel is spent, so a gust
## bends the flame from the base and a dying flame lifts off the wick. A wick
## that is out but still hot releases the same parcels as smoke. SI units.
## Deterministic for a given seed.
import std/math

type
  Vec* = array[3, float64]
  AirField* = proc(p: Vec, t: float64): Vec ## Air velocity in m/s at a point and time.
  FlameSpec* = object
    radius*: float64       ## Widest half width of the flame, metres, > 0.
    burnTime*: float64     ## Seconds a parcel glows, > 0. Height grows with its square.
    release*: float64      ## Upward speed at the wick, m/s, > 0.
    buoyancy*: float64     ## Upward acceleration of burning gas, m/s^2, > 0.
    follow*: float64       ## How quickly gas takes up sideways air motion, 1/s, > 0.
    blowSpeed*: float64    ## Air speed at the wick the flame can just survive, m/s, > 0.
    blowTime*: float64     ## Seconds at twice blowSpeed that put it out, > 0.
    growTime*: float64     ## Seconds to grow after lighting, > 0.
    coolTime*: float64     ## Seconds for a dead wick to lose most of its heat, > 0.
    smokeLife*: float64    ## Seconds smoke is followed, > 0.
    smokeRise*: float64    ## Steady climb of the smoke in still air, m/s, > 0.
    spread*: float64       ## Diffusion of smoke, m^2/s, >= 0.
    churn*: float64        ## Extra diffusion per unit of air speed, metres, >= 0. Tears smoke in a gust above 0.2 m/s.
    calmHeight*: float64   ## Height over which smoke climbs smoothly before it curls, metres, > 0.
    curl*: float64         ## Speed of the curling motion above that, m/s, >= 0.
  Parcel = object
    p, v: Vec
    age, fuel, smoke, blur: float64
  Flame* = object
    spec*: FlameSpec
    wick*: Vec             ## Wick tip, metres. Move it freely between steps.
    lit*: bool
    heat*: float64         ## Wick heat, 0 cold to 1 burning. Drives the ember.
    size*: float64         ## Growth after lighting, 0 to 1.
    strain*: float64       ## Progress toward being blown out, 0 to 1.
    seconds*: float64
    parcels: seq[Parcel]   ## Newest last.
    owed: float64
    phase: array[12, float64]
  FlameSection* = object
    p*: Vec                ## Centre of this slice, metres.
    radius*: float64       ## Half width, metres.
    age*: float64          ## 0 at the wick to 1 at the tip.
    strength*: float64     ## Fuel, 0 to 1.
  SmokeKnot* = object
    p*: Vec                ## Metres.
    radius*: float64       ## Gaussian half width, metres.
    amount*: float64       ## Relative density, 0 to about 1. Zero marks a gap.

const every = 1.0/600.0    # Seconds between parcels.

func flameSpec*(radius = 0.0043, burnTime = 0.046, release = 0.16, buoyancy = 16.0,
                follow = 55.0, blowSpeed = 0.6, blowTime = 0.11, growTime = 0.16,
                coolTime = 4.5, smokeLife = 2.4, smokeRise = 0.22, spread = 1.4e-6, churn = 7e-4,
                calmHeight = 0.075, curl = 0.075): FlameSpec =
  for v in [radius, burnTime, release, buoyancy, follow, blowSpeed, blowTime, growTime,
            coolTime, smokeLife, smokeRise, calmHeight]:
    if not (v > 0 and v < Inf): raise newException(ValueError, "Flame measures must be positive")
  for v in [spread, churn, curl]:
    if not (v >= 0 and v < Inf): raise newException(ValueError, "Spread, churn and curl cannot be negative")
  FlameSpec(radius: radius, burnTime: burnTime, release: release, buoyancy: buoyancy,
            follow: follow, blowSpeed: blowSpeed, blowTime: blowTime, growTime: growTime,
            coolTime: coolTime, smokeLife: smokeLife, smokeRise: smokeRise, spread: spread, churn: churn,
            calmHeight: calmHeight, curl: curl)

func height*(spec: FlameSpec): float64 =
  ## Still-air height of a full flame, metres.
  spec.release*spec.burnTime+0.5*spec.buoyancy*spec.burnTime*spec.burnTime

func newFlame*(spec: FlameSpec, wick: Vec, seed: uint64 = 1, lit = true): Flame =
  result = Flame(spec: spec, wick: wick, lit: lit, size: (if lit: 1.0 else: 0.0),
                 heat: (if lit: 1.0 else: 0.0))
  var s = seed*0x9E3779B97F4A7C15'u64+0x7F4A7C15'u64
  for a in result.phase.mitems:
    s = s xor (s shl 13)
    s = s xor (s shr 7)
    s = s xor (s shl 17)
    a = float64(s shr 11)/9007199254740992.0*2*PI

func ignite*(flame: var Flame) =
  ## Light the wick. It grows over growTime. Smoke already in the air stays.
  if flame.lit: return
  flame.lit = true
  flame.size = 0
  flame.strain = 0
  flame.heat = 1

func snuff*(flame: var Flame) =
  ## Put the flame out now. The wick stays hot and smokes.
  flame.lit = false
  flame.strain = 0

func swirl(flame: Flame, p: Vec, t: float64): Vec =
  ## Smooth motion without sources, as the curl of a sum of drifting waves.
  let y = p[1]-0.6*flame.spec.smokeRise*t
  for k in 0..2:
    let w = [34.0, 71.0, 139.0][k]
    let a = [0.62, 0.30, 0.13][k]
    let q = 4*k
    result[0] += a*(cos(w*y+flame.phase[q])+0.5*sin(w*0.8*p[2]+flame.phase[q+1]))
    result[1] += a*0.45*sin(w*0.9*p[0]+flame.phase[q+2])*cos(w*0.7*p[2]+flame.phase[q])
    result[2] += a*(sin(w*1.07*y+flame.phase[q+3])+0.5*cos(w*0.85*p[0]+flame.phase[q+2]))

proc step(flame: var Flame, dt: float64, air: AirField) =
  let spec = flame.spec
  let t = flame.seconds
  let gust = if air == nil: [0.0, 0.0, 0.0] else: air(flame.wick, t)
  let speed = sqrt(gust[0]*gust[0]+gust[1]*gust[1]+gust[2]*gust[2])
  if flame.lit:
    flame.size = min(1.0, flame.size+dt/spec.growTime)
    flame.heat = 1
    # Below the limit the flame recovers, above it the base is swept away.
    let over = speed/spec.blowSpeed-1
    flame.strain = clamp(flame.strain+dt*(if over > 0: over/spec.blowTime else: over*4), 0.0, 1.0)
    if flame.strain >= 1: flame.snuff()
  else:
    flame.heat *= exp(-dt*(3/spec.coolTime)*(1+0.4*min(speed/spec.blowSpeed, 4.0)))
  flame.owed += dt
  while flame.owed >= every:
    flame.owed -= every
    let vapour = clamp((flame.heat-0.12)/0.5, 0.0, 1.0)
    if flame.lit or vapour > 0:
      var parcel = Parcel(p: flame.wick)
      parcel.v = [0.25*gust[0], (if flame.lit: spec.release else: 0.35*spec.smokeRise), 0.25*gust[2]]
      if flame.lit: parcel.fuel = sqrt(flame.size)*(1-0.55*flame.strain)
      else: parcel.smoke = vapour
      flame.parcels.add parcel
  var keep = 0
  for i in 0..<flame.parcels.len:
    var q = flame.parcels[i]
    q.age += dt
    let burning = q.fuel > 0 and q.age < spec.burnTime*q.fuel*1.02
    if q.fuel > 0 and not burning: continue
    if q.smoke > 0 and q.age > spec.smokeLife: continue
    let wind = if air == nil: [0.0, 0.0, 0.0] else: air(q.p, t)
    if burning:
      let k = 1-exp(-spec.follow*dt)
      q.v[0] += (wind[0]-q.v[0])*k
      q.v[2] += (wind[2]-q.v[2])*k
      q.v[1] += spec.buoyancy*dt+(wind[1]-0.0)*k*0.5
    else:
      # Smoke is light enough to go with the air. It climbs, then curls.
      q.blur += dt*(spec.spread+spec.churn*max(0.0, sqrt(wind[0]*wind[0]+wind[1]*wind[1]+wind[2]*wind[2])-0.2))
      let climb = q.p[1]-flame.wick[1]
      let loose = clamp((climb-0.35*spec.calmHeight)/spec.calmHeight, 0.0, 1.0)
      let turn = flame.swirl(q.p, t)
      let k = 1-exp(-18*dt)
      for j in 0..2:
        let goal = wind[j]+(if j == 1: spec.smokeRise*(1-0.25*loose) else: 0.0)+spec.curl*loose*loose*turn[j]
        q.v[j] += (goal-q.v[j])*k
    for j in 0..2: q.p[j] += q.v[j]*dt
    flame.parcels[keep] = q
    inc keep
  flame.parcels.setLen keep
  flame.seconds += dt

proc advance*(flame: var Flame, seconds: float64, air: AirField = nil) =
  ## Move the flame and its smoke forward. Air may be nil for a still room.
  if not (seconds > 0 and seconds < Inf): raise newException(ValueError, "Advance needs a positive duration")
  let n = max(1, int(ceil(seconds*1200)))
  for _ in 0..<n: flame.step(seconds/float64(n), air)

func profile*(share: float64): float64 =
  ## Half width of a still flame at a share of its height, against its widest point.
  let u = clamp(share, 0.0, 1.0)
  # A teardrop: full by a quarter of the way up, long shoulders, a soft point.
  let foot = sqrt(clamp((u+0.035)/0.27, 0.0, 1.0)*(2-clamp((u+0.035)/0.27, 0.0, 1.0)))
  let head = clamp((u-0.235)/0.765, 0.0, 1.0)
  foot*pow(1-pow(head, 1.55), 1.12)

func sections*(flame: Flame, count: int): seq[FlameSection] =
  ## Exactly count slices from the wick outward. Slices of a dead flame have zero strength.
  if count < 2: raise newException(ValueError, "A flame needs two or more slices")
  result = newSeq[FlameSection](count)
  var burning: seq[int]
  for i in countdown(flame.parcels.high, 0):
    if flame.parcels[i].fuel > 0: burning.add i
  if burning.len < 2:
    for s in result.mitems: s.p = flame.wick
    return
  for k in 0..<count:
    let at = float64(k)/float64(count-1)*float64(burning.high)
    let i = min(int(at), burning.high-1)
    let f = at-float64(i)
    let a = flame.parcels[burning[i]]
    let b = flame.parcels[burning[i+1]]
    let fuel = a.fuel+(b.fuel-a.fuel)*f
    let age = min(1.0, (a.age+(b.age-a.age)*f)/(flame.spec.burnTime*max(fuel, 1e-6)))
    for j in 0..2: result[k].p[j] = a.p[j]+(b.p[j]-a.p[j])*f
    # A flame that runs fast sideways is drawn out and gets thinner.
    let v = sqrt(a.v[0]*a.v[0]+a.v[1]*a.v[1]+a.v[2]*a.v[2])
    let still = flame.spec.release+flame.spec.buoyancy*a.age
    let thin = sqrt(clamp(still/max(v, 1e-6), 0.25, 1.0))
    let burn = flame.spec.burnTime*max(fuel, 1e-6)*age
    let whole = flame.spec.burnTime*max(fuel, 1e-6)
    let up = (flame.spec.release*burn+0.5*flame.spec.buoyancy*burn*burn)/
             (flame.spec.release*whole+0.5*flame.spec.buoyancy*whole*whole)
    result[k].radius = flame.spec.radius*sqrt(clamp(fuel, 0.0, 1.0))*profile(up)*thin
    result[k].age = age
    result[k].strength = fuel

func smoke*(flame: Flame, count: int): seq[SmokeKnot] =
  ## Exactly count knots along the smoke, newest first. Join neighbours unless either amount is zero.
  if count < 2: raise newException(ValueError, "Smoke needs two or more knots")
  result = newSeq[SmokeKnot](count)
  var trail: seq[int]
  for i in countdown(flame.parcels.high, 0):
    if flame.parcels[i].smoke > 0: trail.add i
  if trail.len < 2: return
  # Fixed parcel numbers, not fixed fractions, so knots ride with the smoke.
  let jump = max(1, int(ceil(flame.spec.smokeLife/every/float64(count-1))))
  let shift = (trail[0]) mod jump
  var k = 0
  var i = 0
  while i < trail.len and k < count:
    let q = flame.parcels[trail[i]]
    let near = flame.parcels[trail[min(i+1, trail.high)]]
    var gap = 0.0
    for j in 0..2: gap += (q.p[j]-near.p[j])*(q.p[j]-near.p[j])
    let r0 = 0.35*flame.spec.radius
    let r = sqrt(r0*r0+4*q.blur)
    # Mass is shared along the thread, so stretched or widened smoke gets thinner.
    let drawn = max(sqrt(gap)/(flame.spec.smokeRise*every), 0.35)
    # The oldest end thins out instead of stopping short.
    let fade = (1-q.age/flame.spec.smokeLife)*min(1.0, float64(trail.high-i)/float64(4*jump))
    result[k] = SmokeKnot(p: q.p, radius: r,
      amount: q.smoke*(r0*r0)/(r*r)/drawn*fade*min(1.0, q.age/0.03+0.2))
    inc k
    i += (if i == 0 and shift > 0: shift else: jump)

func power*(flame: Flame): float64 =
  ## Light given off, 1 for a full still flame.
  var glow = 0.0
  for q in flame.parcels:
    if q.fuel > 0:
      let u = q.age/(flame.spec.burnTime*q.fuel)
      if u in 0.0..1.0: glow += q.fuel*sin(PI*pow(u, 0.8))
  glow*every/(flame.spec.burnTime*0.635)

func centre*(flame: Flame): Vec =
  ## Brightest point of the flame, or the wick when it is out.
  var weight = 0.0
  for q in flame.parcels:
    if q.fuel > 0:
      let u = q.age/(flame.spec.burnTime*q.fuel)
      let w = q.fuel*max(0.0, sin(PI*pow(clamp(u, 0.0, 1.0), 0.8)))
      weight += w
      for j in 0..2: result[j] += w*q.p[j]
  if weight <= 1e-9: return flame.wick
  for j in 0..2: result[j] /= weight
