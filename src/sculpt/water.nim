## A water timeline has a single owner. Its snapshots are immutable and safe
## to reuse across cameras. Steering and pressure use the same absolute tick.
import std/math
import ./swell
import ../../cg/gamedev_surface_wave_nim/src/surface_wave_lib
export swell, WaterSample

type
  Course* = object
    x*, z*: float32
    heading*: Degrees
  Pilot* = proc(t: Tick): Course {.closure.}
  Hull* = object
    pilot: Pilot
    length*, beam*, draft*: Metres
    bubbles: float32
  Entry = object
    tick: int64
    point: Point[World]
    radius, head: float32
  SnapshotGrid = ref WaveGrid
  Basin* = ref object
    sea: Sea
    initial, current: SnapshotGrid
    delta, cursor, preroll: int64
    vessels: seq[Hull]
    entries: seq[Entry]
    checkpoints: seq[tuple[at:int64, grid:SnapshotGrid]]
    started: bool
  Water* = object
    sea: Sea
    a,b: SnapshotGrid
    fraction: float32
    tick*: Tick

func course*(x,z: float32, heading = degrees(0)): Course =
  if not (isFinite(x) and isFinite(z) and isFinite(heading.toFloat32)):
    raise newException(ValueError,"Expected a finite course")
  Course(x:x,z:z,heading:heading)

proc basin*(sea: Sea, origin: Point[World], columns, rows: int, cell, depth: Metres,
            stepTicks = 500, damping = 0.65'f32, persistence = seconds(2.6), preroll = seconds(0)): Basin =
  ## XZ rectangular simulation in metres. Zero datum is the mean waterline.
  if not isFinite(origin) or origin.y != 0 or stepTicks notin 1..48000:
    raise newException(ValueError,"Expected a finite origin at y=0 and valid timestep")
  if not (preroll.toFloat32 >= 0 and preroll.toFloat32 <= 60):
    raise newException(ValueError,"Expected 0 to 60 seconds of preroll")
  result = Basin(sea: sea,delta: stepTicks,preroll:int64(round(preroll.toFloat64*48000)))
  new(result.initial)
  result.initial[] = waveGrid(columns,rows,origin.x,origin.z,cell.toFloat32,depth.toFloat32,
    stepTicks.float32/48000,damping=damping,foamLife=persistence.toFloat32)
  result.current = result.initial

proc vessel*(pilot: Pilot, length, beam, draft: Metres, bubbles = 6'f32): Hull =
  ## The driver follows the underlying swell. Passive objects sample all wakes.
  if pilot == nil or not (isFinite(bubbles) and bubbles >= 0):
    raise newException(ValueError,"Configure hulls before sampling a valid basin")
  for d in [length,beam,draft]:
    if not (isFinite(d.toFloat32) and d.toFloat32 > 0): raise newException(ValueError,"Invalid hull")
  result = Hull(pilot:pilot,length:length,beam:beam,draft:draft,bubbles:bubbles)

proc launch*(b: Basin, v: Hull) =
  if b == nil or b.started or v.pilot == nil:
    raise newException(ValueError,"Configure hulls before sampling a valid basin")
  b.vessels.add v

proc displace*(b: Basin,pilot: Pilot,length,beam,draft: Metres,bubbles = 6'f32): Hull =
  result = vessel(pilot,length,beam,draft,bubbles)
  b.launch(result)

proc at*(v: Hull, t: Tick): Course =
  let c = v.pilot(t)
  course(c.x,c.z,c.heading)

proc impact*(b: Basin, at: Tick, point: Point[World], radius, head: Metres) =
  ## A single step of pressure. Events are consumed on [stepStart,stepEnd).
  if b == nil or b.started or int64(at) < 0 or not isFinite(point) or
     not (radius.toFloat32 > 0 and isFinite(radius.toFloat32) and isFinite(head.toFloat32)):
    raise newException(ValueError,"Invalid or late water impact")
  b.entries.add Entry(tick:int64(at),point:point,radius:radius.toFloat32,head:head.toFloat32)

proc advance(b: Basin, grid: var WaveGrid, at: int64) =
  for v in b.vessels:
    let a = v.at(Tick(at))
    let c = v.at(Tick(at+b.delta))
    let dx = c.x-a.x
    let dz = c.z-a.z
    let speed = sqrt(dx*dx+dz*dz)*48000/b.delta.float32
    if speed == 0: continue
    let angle = a.heading.toRadians.toFloat32
    let l = v.length.toFloat32*0.5'f32
    let r = v.beam.toFloat32*0.5'f32
    let head = v.draft.toFloat32*min(1'f32,speed*speed/16)
    let air = v.bubbles*min(2'f32,speed*0.2'f32)
    let x = a.x+dx*0.5'f32
    let z = a.z+dz*0.5'f32
    grid.press(x,z,l,r,angle,head,air)
    # Narrower bow loading and aeration along the two shoulders.
    let u = cos(angle)
    let w = sin(angle)
    grid.press(x+0.69'f32*l*u,z-0.69'f32*l*w,l*0.39'f32,r*0.83'f32,angle,head*0.8'f32,air)
    for side in [-1'f32,1'f32]:
      let offset = side*0.78'f32*r
      grid.press(x+0.34'f32*l*u+offset*w,z-0.34'f32*l*w+offset*u,l*0.65'f32,r*0.61'f32,
                 angle,0,air*1.9'f32)
  for event in b.entries:
    if event.tick >= at and event.tick < at+b.delta:
      grid.press(event.point.x,event.point.z,event.radius,event.radius,0,event.head,48000/b.delta.float32)
  grid.step(breakSpeed=0.46,aeration=1.7)

proc seek(b: Basin, target: int64): SnapshotGrid =
  if target < b.cursor:
    b.cursor = 0
    b.current = b.initial
  for cp in b.checkpoints:
    if cp.at <= target and cp.at > b.cursor:
      b.current = cp.grid
      b.cursor = cp.at
  if target > b.cursor:
    new(result)
    result[] = b.current[]
    var cursor = b.cursor
    while cursor < target:
      b.advance(result[],cursor-b.preroll)
      cursor += b.delta
      if cursor mod (b.delta*96) == 0:
        var saved: SnapshotGrid
        new(saved)
        saved[] = result[]
        if b.checkpoints.len >= 6: b.checkpoints.delete(0)
        b.checkpoints.add (cursor,saved)
    b.current = result
    b.cursor = target
  else: result = b.current

proc at*(b: Basin, t: Tick): Water =
  if b == nil or int64(t) > high(int64)-b.delta-b.preroll: raise newException(ValueError,"Invalid basin or tick")
  b.started = true
  let time = max(0'i64,int64(t)+b.preroll)
  let base = time div b.delta*b.delta
  result.sea = b.sea.at(t)
  result.tick = t
  result.a = b.seek(base)
  if time > base:
    result.b = b.seek(base+b.delta)
    result.fraction = float32(time-base)/float32(b.delta)

func disturbance*(water: Water, x,z: float32): WaterSample =
  result = water.a[].sample(x,z)
  if water.b != nil:
    let later = water.b[].sample(x,z)
    for value,next in fields(result,later):
      value += (next-value)*water.fraction

func heightAt*(water: Water,x,z: float32): float32 =
  water.sea.heightAt(x,z)+water.disturbance(x,z).height

func afloat*(water: Water,x,z: float32,length,width: Metres,heading = degrees(0),trim = metres(0)): Pose =
  fitSupport(water,x,z,length,width,heading,trim)

proc pose*(v: Hull, water: Water, trim = metres(0)): Pose =
  let p = v.at(water.tick)
  water.sea.afloat(p.x,p.z,v.length,v.beam,p.heading,trim)

proc waterMesh*(water: Water, nearZ,farZ,nearWidth,farWidth: Metres, across = 320,
                depth = 240,centerX = metres(0)): Mesh =
  ## Interpolate the tracer and both flow components independently of UVs.
  let w = nearWidth.toFloat32
  let dw = farWidth.toFloat32-w
  let z0 = nearZ.toFloat32
  let dz = farZ.toFloat32-z0
  if not (w > 0 and w+dw > 0 and dz < 0):
    raise newException(ValueError,"Expected positive widths and decreasing Z")
  var data: seq[Vec3]
  result = patch(across,depth,proc(u,v:float32): Point[Local] =
    let f = v*(0.25'f32+0.75'f32*v)
    let x = centerX.toFloat32+(u-0.5'f32)*(w+dw*f)
    let z = z0+dz*f
    let field = water.disturbance(x,z)
    data.add vec3(field.foam,field.vx,field.vz)
    localPoint(x,water.sea.heightAt(x,z)+field.height,z))
  result.varying = move(data)
