## Writer-facing timing and time-addressable effects.
import std/[macros, math, os]
import ../clock/api as clock
import ./director
export director

type
  Beat* = object
    tick*: Tick
    name*: string
  EmitterPath* = proc(age: Seconds): Point[World] {.closure.}

func mark(name: string, delay: Seconds, parent = Beat()): Beat =
  let d = delay.toFloat64
  if not (d >= 0 and d < 1e10): raise newException(ValueError,"Invalid beat time")
  let delta = int64(round(d*48000.0))
  if high(int64)-delta < int64(parent.tick): raise newException(ValueError,"Beat overflow")
  Beat(name: name, tick: Tick(int64(parent.tick)+delta))

macro score*(name: untyped, body: untyped): untyped =
  ## Compile a closed set of absolute and dependent times to a named tuple.
  ## Resolve only earlier declarations in this score, never surrounding locals.
  name.expectKind nnkIdent
  var fields = newNimNode(nnkTupleConstr)
  var declarations = newStmtList()
  var keys, values: seq[NimNode]
  for stmt in body:
    stmt.expectKind nnkAsgn
    let key = stmt[0]
    key.expectKind nnkIdent
    for old in keys:
      if eqIdent(old,key): error("Duplicate beat", key)
    let rhs = stmt[1]
    var call = newCall(bindSym"mark", newLit(key.strVal))
    if rhs.kind == nnkInfix:
      if not eqIdent(rhs[0],"+") or rhs[1].kind != nnkIdent:
        error("Expected an earlier beat + seconds(delay)",rhs)
      var parent: NimNode
      for i,k in keys:
        if eqIdent(k,rhs[1]): parent = values[i]
      if parent == nil: error("Unknown or forward beat reference",rhs[1])
      call.add rhs[2], parent
    else: call.add rhs
    let value = genSym(nskConst,"beat")
    declarations.add quote do:
      const `value` = `call`
    fields.add newTree(nnkExprColonExpr,key,value)
    keys.add key
    values.add value
  if keys.len == 0: error("Expected beats",body)
  result = quote do:
    const `name` = block:
      `declarations`
      `fields`

func age*(beat: Beat, now: Tick): Seconds =
  seconds(float32((float64(int64(now))-float64(int64(beat.tick)))/48000.0))

func progress*(beat: Beat, now: Tick, duration: Seconds): float32 =
  if not (duration.toFloat32 > 0 and isFinite(duration.toFloat32)):
    raise newException(ValueError,"Expected positive duration")
  clamp(beat.age(now).toFloat32/duration.toFloat32,0'f32,1'f32)

func fade*(beat: Beat, now: Tick, duration: Seconds): float32 =
  ease(0,1,beat.progress(now,duration))

func lattice(x,y,z: int): float32 {.inline.} =
  var h = cast[uint32](int32(x))*73856093'u32 xor cast[uint32](int32(y))*19349663'u32 xor
          cast[uint32](int32(z))*83492791'u32
  h = (h xor (h shr 16))*0x7feb352d'u32
  h = (h xor (h shr 15))*0x846ca68b'u32
  float32((h xor (h shr 16)) shr 8)/16777216

func noise3*(p: Vec3): float32 {.raises: [].} =
  ## Smooth scalar value noise in [0,1]. Advect the input for continuous motion.
  var f: Vec3
  var i: array[3,int]
  for k in 0..2:
    let v = floor(p[k])
    i[k] = int(v)
    f[k] = ease(0,1,p[k]-v)
  var rows: array[2,float32]
  for k in 0..1:
    let z = k+i[2]
    let a = lattice(i[0],i[1],z)
    let b = lattice(i[0],i[1]+1,z)
    let c = a+(lattice(i[0]+1,i[1],z)-a)*f[0]
    let d = b+(lattice(i[0]+1,i[1]+1,z)-b)*f[0]
    rows[k] = c+(d-c)*f[1]
  rows[0]+(rows[1]-rows[0])*f[2]

iterator births(start: Beat, now: Tick, duration, life: Seconds, count: int, seed: uint32):
    tuple[item: Variation, at: Seconds, age, fraction: float32] =
  let span = duration.toFloat32
  let maxAge = life.toFloat32
  if not (isFinite(maxAge) and maxAge > 0 and span >= 0 and isFinite(span) and count in 1..65536):
    raise newException(ValueError, "Invalid emission settings")
  let time = start.age(now).toFloat32
  if time >= 0 and time < span+maxAge:
    for item in scatter(count,seed):
      let born = span*(float32(item.index)+item.draw(0))/float32(count)
      let age = time-born
      let fraction = age/(maxAge*item.draw(1,0.72,1))
      if fraction >= 0 and fraction < 1:
        yield (item,seconds(born),age,fraction)

proc smokeTrail*(s: var Exposure, start: Beat, path: EmitterPath, duration: Seconds,
                 wind = vec3(0,0.6,0), life = seconds(3), radius = metres(0.5),
                 density = 0.35'f32, glow = vec3(0,0,0), count = 64, seed = 73'u32) =
  ## Deposit expanding kernels at historical world positions. No frame cache.
  for item,at,age,f in births(start,s.art.tick,duration,life,count,seed):
    let drift = vec3(item.draw(2,-1,1),item.draw(3,-1,1),item.draw(4,-1,1))
    let r = radius.toFloat32*item.draw(5,0.85,1.2)
    let size = 1+3*f
    let p = path(at).rawVec3+wind*age+drift*(r*(0.14'f32+1.4'f32*f))
    s.light.air.puff(Point[World](p),metres(r*size),density*(1-ease(0.4,1,f))/(size*size),
                     glow*(1-ease(0,0.28,f)))

proc sparks*(s: var Exposure, name: string, start: Beat, path: EmitterPath, duration: Seconds,
             color: Vec3, velocity = vec3(0,0,0), spread = 3'f32, life = seconds(0.65),
             radius = metres(0.012), streak = seconds(0.018), count = 128, seed = 19'u32,
             acceleration = vec3(0,-9.81,0)) =
  ## Ballistic, tapered incandescent fragments. Stable identities across frames.
  if not (isFinite(streak.toFloat32) and streak.toFloat32 > 0 and
          radius.toFloat32 > 0 and isFinite(radius.toFloat32) and spread >= 0 and isFinite(spread)):
    raise newException(ValueError,"Invalid spark dimensions or speed")
  let group = root().child(name,moveBy(0,0,0))
  for item,at,age,f in births(start,s.art.tick,duration,life,count,seed):
    let u = item.draw(2,-1,1)
    let a = item.draw(3)*Turn
    let h = sqrt(1-u*u)
    let v = velocity + vec3(h*cos(a),u,h*sin(a))*item.draw(4,0.2,1)*spread
    let p = path(at).rawVec3
    func pos(t: float32): Vec3 = p+v*t+acceleration*(0.5'f32*t*t)
    let x = pos(max(0'f32,age-streak.toFloat32))
    let y = pos(age)
    if length(y-x) < 0.0005: continue
    let r = radius.toFloat32*item.draw(5,0.6,1.3)
    let wire = sweep(proc(t: float32): Point[Local] = Point[Local](x+(y-x)*t),
                     proc(t: float32): float32 = r*(0.25'f32+0.75'f32*t), 2, 5)
    let finish = enamel(vec3(0,0,0),glow = color*(1-f)).coated(opacity=1-f)
    assembly s.art, group:
      part $item.index, wire, finish

func until*(a,b: Beat): Seconds =
  if int64(a.tick) >= int64(b.tick): raise newException(ValueError,"Expected a later beat")
  a.age(b.tick)

func constTime*(t: Tick): TimeMap =
  ## Freeze-frame `TimeMap` mapping every shutter sample to `t` with the exact
  ## `{.closure, noSideEffect.}` pragma required by `expose`.
  let frozen = t
  proc(_: Tick): Tick {.closure, noSideEffect.} = frozen

proc savePng*(frame: RenderedFrame, path: string) =
  ## Write a `RenderedFrame` directly as a lossless 8-bit sRGB PNG.
  let issues = savePng(frame.image, path)
  if issues.len != 0:
    raise newException(IOError, issues[0].message)

proc savePng*(path: string, frame: RenderedFrame) {.inline.} =
  ## Argument-order convenience overload for `savePng(frame, path)`.
  savePng(frame, path)

proc flare*(s: var Exposure, name: string, start, burnout: Beat, path: EmitterPath,
            color: Vec3, power = 185'f32, wind = vec3(1,0.65,0), tail = seconds(0.4),
            seed = 19'u32) =
  ## A single timed source binds geometry, direct light and both particle systems.
  ## Supply any world-space path. Use smokeTrail and sparks separately for custom rigs.
  let burn = start.until(burnout)
  let duration = burn+tail
  if not (isFinite(power) and power >= 0 and isFinite(tail.toFloat32) and tail.toFloat32 > 0):
    raise newException(ValueError, "Expected nonnegative power and positive fade time")
  let age = start.age(s.art.tick)
  s.smokeTrail(start,path,burn+tail*0.65,wind=wind,radius=metres(0.57),density=0.42,
               glow=color*0.86,count=95,seed=seed xor 90'u32)
  s.sparks(name & ".embers",start,path,burn+tail*0.5,color*38,spread=2.3,count=430,seed=seed)
  if age.toFloat32 >= 0 and age < duration:
    let p = path(age)
    let heat = (1-burnout.fade(s.art.tick,tail))*(1+0.099'f32*sin(age.toFloat32*47))
    s.light.air.pointLight(p,color*(power*heat),metres(0.44))
    let v = p.rawVec3
    let core = enamel(vec3(0,0,0),metal=0,glow=color*(180*heat))
    assembly s.art,root():
      part name,ball(0.098,18,12),core,moveBy(v[0],v[1],v[2])

type
  Cut* = object
    omitted: bool
    beat: Beat
    shot: Composition
  Edit* = object
    shots: seq[Cut]

func cut*(beat: Beat, shot: Composition): Cut =
  if shot == nil: raise newException(ValueError,"Missing composition")
  Cut(beat: beat, shot: shot)

func edit*(opening: Composition, changes: varargs[Cut]): Edit =
  ## Each camera receives absolute story time. Select once per output frame
  ## so even a 360-degree shutter cannot blend cameras across an edit.
  result.shots.add cut(Beat(name: "opening"),opening)
  for c in changes:
    if c.omitted: continue
    if c.shot == nil or int64(c.beat.tick) <= int64(result.shots[^1].beat.tick):
      raise newException(ValueError,"Camera cuts must advance story time")
    result.shots.add c

proc mapShots*(sequence: Edit, change: proc(shot: Composition, start, past: Tick): Composition): Edit =
  ## Wrap every shot. `past` is the next cut, or zero for the last shot.
  for i, c in sequence.shots:
    let past = if i < sequence.shots.high: sequence.shots[i+1].beat.tick else: Tick(0)
    result.shots.add cut(c.beat, change(c.shot, c.beat.tick, past))

func activeCut(sequence: Edit, t: Tick): Cut =
  if sequence.shots.len == 0: raise newException(ValueError,"Empty edit")
  var index = 0
  while index+1 < sequence.shots.len and int64(sequence.shots[index+1].beat.tick) <= int64(t):
    inc index
  sequence.shots[index]

func cameraAt*(sequence: Edit, t: Tick): Beat =
  ## Inspect the active camera cue without tessellating or rendering a shot.
  sequence.activeCut(t).beat

func compositionAt*(sequence: Edit, nominal: Tick): Composition =
  ## Reuse this composition across all shutter samples of the frame.
  sequence.activeCut(nominal).shot

proc expose*(sequence: Edit, frame: int, settings: Take, linearOutput = false,
             linearPath = "", history: Stabilizer = nil, displayOnly=false): RenderedFrame =
  let nominal = clock.tickAt(frame,settings.fps)
  if nominal.issues.len > 0: raise newException(ValueError,nominal.issues[0].message)
  let active = sequence.activeCut(nominal.value)
  result = active.shot.expose(frame,settings,linearOutput,linearPath=linearPath,
                              history=history,cutTick=active.beat.tick,displayOnly=displayOnly)
  result.cameraCue = active.beat.name

proc film*(sequence: Edit, args = commandLineParams()) =
  runFilm(sequence,args)

type
  Trigger* = object
    ## Absence is distinct from an event at tick zero.
    marker: Beat
    fired, pending: bool
    since, minimum: int64

func detected*(event: Trigger): bool = event.fired
func beat*(event: Trigger): Beat =
  if not event.fired: raise newException(ValueError,"Event never occurred: " & event.marker.name)
  event.marker

func after*(event: Trigger, delay: Seconds): Trigger =
  result = event
  result.marker = mark(event.marker.name,delay,event.marker)

func fade*(event: Trigger,t: Tick,duration: Seconds): float32 =
  if event.fired: event.marker.fade(t,duration) else: 0'f32

func cut*(event: Trigger,shot: Composition): Cut =
  if event.fired: cut(event.marker,shot) else: Cut(omitted:true)

func initTrigger(name:string, window:Seconds): Trigger =
  Trigger(marker:Beat(name:name),minimum:int64(mark(name,window).tick))

proc record(event: var Trigger, t: Tick, active: bool) =
  if event.fired: return
  if not active:
    event.pending = false
    return
  if not event.pending:
    event.since = int64(t)
    event.pending = true
  if int64(t)-event.since >= event.minimum:
    event.marker.tick = t
    event.fired = true

macro observe*(name,history,sample,body: untyped): untyped =
  ## Compile multiple typed boolean conditions into a single pass over any
  ## ordered history whose samples expose a Tick. A sustained condition fires
  ## at confirmation time. A false sample restarts the interval.
  name.expectKind nnkIdent
  sample.expectKind nnkIdent
  let events = genSym(nskVar,"events")
  let time = genSym(nskLet,"time")
  var fields = newNimNode(nnkTupleConstr)
  var updates = newStmtList()
  var keys: seq[NimNode]
  for rule in body:
    rule.expectKind nnkAsgn
    let key = rule[0]
    key.expectKind nnkIdent
    for old in keys:
      if eqIdent(key,old): error("Duplicate trigger",key)
    keys.add key
    var condition = rule[1]
    var window = newCall(bindSym"seconds",newLit(0'f32))
    if condition.kind in {nnkCall,nnkCommand} and condition[0].eqIdent("sustained"):
      if condition.len != 3: error("Expected sustained(duration, predicate)",condition)
      window = condition[1]
      condition = condition[2]
    fields.add newTree(nnkExprColonExpr,key,newCall(bindSym"initTrigger",newLit(key.strVal),window))
    let field = newDotExpr(events,key)
    updates.add quote do:
      if not detected(`field`): record(`field`,`time`,`condition`)
  if keys.len == 0: error("Expected event rules",body)
  result = quote do:
    let `name` = block:
      var `events` = `fields`
      var previous = -1'i64
      for `sample` in `history`:
        let `time`: Tick = `sample`.tick
        if int64(`time`) <= previous:
          raise newException(ValueError,"Observation ticks must be nonnegative and increasing")
        previous = int64(`time`)
        `updates`
      `events`

type
  Vent* = object
    source*: Point[World]
    velocity*: Vec3   ## Launch velocity in metres per second.
    rate*: float32    ## Relative emission rate at birth.
  VentPath* = proc(t: Tick): Vent {.closure.}

proc plume*(air: var Atmosphere, now: Tick, sample: VentPath, radius: Metres,
            life: Seconds, wind = vec3(0,0,0), spread = 0.65'f32, drag = 1.2'f32,
            turbulence = 0.47'f32, density = 0.54'f32, intervalTicks = 800,
            seed = 57'u32) =
  ## Absolute birth times and historical emitter states make this seekable.
  ## Exponentially relax the launch velocity toward wind and diffuse each puff.
  let secondsAlive = life.toFloat32
  let r = radius.toFloat32
  if sample == nil or intervalTicks notin 1..48000 or not isFinite(wind) or
      not (secondsAlive > 0 and secondsAlive.float64*48000 <= 4096*intervalTicks.float64 and r > 0 and drag > 0):
    raise newException(ValueError,"Invalid plume source, timestep or lifetime")
  for value in [r,density,spread,drag,turbulence]:
    if not isFinite(value) or value < 0: raise newException(ValueError,"Invalid plume parameters")
  let stride = intervalTicks.int64
  let time = int64(now)
  if time < low(int64)+4098*stride: raise newException(ValueError,"Plume clock underflow")
  let latest = time-((time mod stride+stride) mod stride)
  let n = int(ceil(secondsAlive.float64*48000/stride.float64))
  for i in 0..<n:
    let stamp = latest-i.int64*stride
    let age = float32(time-stamp)/48000
    if age >= secondsAlive: break
    let v = sample(Tick(stamp))
    if not (v.rate >= 0 and isFinite(v.rate) and isFinite(v.source) and isFinite(v.velocity)):
      raise newException(ValueError,"Invalid plume sample")
    if v.rate == 0: continue
    let variation = variation(seed,int((stamp div stride) and 0x7fffffff'i64))
    let jitter = vec3(variation.draw(1,-1,1),variation.draw(2,-1,1),variation.draw(3,-1,1))
    let size = r+age*spread*variation.draw(4,0.74,1.26)
    let flight = (1-exp(-age*drag))/drag
    let location = v.source.rawVec3 + wind*age + (v.velocity-wind)*flight + jitter*(turbulence*age)
    let scale = r/size
    let weight = v.rate*density*scale*scale*(1-ease(0.55*secondsAlive,secondsAlive,age))
    air.puff(Point[World](location),metres(size),weight*float32(intervalTicks)/800)
