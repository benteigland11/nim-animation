import std/[math, os, tempfiles]
import ../../src/sculpt
import ../../src/sculpt/trace

template rejects(body: untyped) =
  block:
    var rejected = false
    try: body
    except ValueError: rejected = true
    doAssert rejected

score early:
  signal = seconds(0.25)
  extinguish = signal + seconds(0.75)
  reply = extinguish + seconds(1)
score late:
  signal = seconds(1.25)
  extinguish = signal + seconds(0.75)
  reply = extinguish + seconds(1)
static:
  doAssert int64(early.reply.tick) == 96000
  doAssert int64(late.reply.tick) == int64(early.reply.tick)+48000
  doAssert not compiles(block:
    score invalid:
      answer = future + seconds(1)
      future = seconds(0))
  doAssert not compiles(block:
    score invalid:
      answer = seconds(0)
      answer = seconds(1))
  doAssert not compiles(block:
    score invalid:
      launch = metres(1))
  doAssert not compiles(block:
    var a: Atmosphere
    a.pointLight(localPoint(0,0,0),vec3(1,1,1)))
doAssert early.signal.fade(Tick(6000),seconds(1)) == 0
doAssert early.signal.fade(Tick(36000),seconds(1)) == 0.5
doAssert early.signal.fade(Tick(66000),seconds(1)) == 1
rejects: discard early.reply.until(early.signal)
echo "PASS score dependencies, timing and compile-time rejection"

let lo = worldPoint(-1,-1,-1)
let hi = worldPoint(1,1,1)
let black = vec3(0,0,0)
let white = vec3(1,1,1)
var empty: WorldMesh
var air = mist(lo,hi,0.5,white,[3,3,3],metres(0.31),albedo=0.8)
let grid = air.bake(addr empty,Tick(0))
let eye = vec3(0,0,2)
let ray = vec3(0,0,-1)
let full = grid.integrate(eye,ray,0,6)
let a = grid.integrate(eye,ray,0,2)
let b = grid.integrate(eye,ray,2,6)
doAssert approxEq(full.transmission,exp(-1'f32))
doAssert approxEq(full.radiance,white*(0.8'f32*(1-exp(-1'f32))))
doAssert approxEq(full.radiance,a.radiance+b.radiance*a.transmission)
doAssert approxEq(full.transmission,a.transmission*b.transmission)
doAssert grid.integrate(vec3(2,0,2),ray,0,6).transmission == 1
doAssert grid.integrate(eye,ray,0,0.9).radiance == black
rejects: discard mist(lo,lo,1,black)
rejects: discard mist(lo,hi,1,black,[1024,1024,1024])
rejects: air.puff(lo,metres(0),1)
rejects: air.spotlight(lo,lo,white,degrees(20))
rejects: air.spotlight(lo,hi,white,degrees(94))
echo "PASS bounded extinction, in-scattering, ordered segments and invalid volumes"

let plane = patch(1,1,proc(u,v: float32): Point[Local] = localPoint(u*2-1,v*2-1,0))
proc pane(opacity: float32): Image =
  var scene = composeShot(Tick(0),Point[World](eye),worldPoint(0,0,0))
  scene.light = meshLights(0)
  scene.light.horizon = vec3(0,0,1)
  scene.light.zenith = scene.light.horizon
  scene.light.air = mist(lo,hi,0.5,black,[3,3,3])
  if opacity > 0:
    assembly scene.art,root():
      part "veil",plane,enamel(black,glow=vec3(1,0,0)).coated(opacity)
  render(scene.art,1,1,scene.light,1,1,true)
for opacity in [0'f32,0.5'f32,1'f32]:
  let image = pane(opacity)
  doAssert approxEq(image.rgba[0],vec4(opacity*exp(-0.5'f32),0,(1-opacity)*exp(-1'f32),1))
  doAssert image.labels[0] == uint32(opacity != 0)
  doAssert image.depthM[0] == (if opacity > 0: 2'f32 else: 0'f32)
echo "PASS volume-only sky and front-to-back integration through a translucent sheet"

proc beam(occluded, away, mesh, volume: bool): float32 =
  var s = composeShot(Tick(0),Point[World](eye),worldPoint(0,0,0))
  s.light = if mesh: meshLights(0) else: Studio(exposure: 1)
  if volume:
    s.light.air = mist(worldPoint(-0.1,-0.1,-0.1),worldPoint(0.1,0.1,0.1),0.3,black,[5,5,5],metres(0.04))
  else:
    assembly s.art,root():
      part "wall",plane,enamel(white,metal=0,roughness=0.88)
  if occluded:
    assembly s.art,root():
      part "flag",blockMesh(vec3(0.39,0.6,0.11)),enamel(black),moveBy(0.5,0,0.5)
  let target = if away: worldPoint(2,0,1) else: worldPoint(0,0,0)
  s.light.air.spotlight(worldPoint(1,0,1),target,white*14,degrees(20))
  render(s.art,1,1,s.light,1,1,true).rgba[0][0]
for mesh in [false,true]:
  for volume in [false,true]:
    doAssert beam(false,false,mesh,volume) > 0.001
    doAssert beam(true,false,mesh,volume) == 0
    doAssert beam(false,true,mesh,volume) == 0
echo "PASS shadowed spot in air and on surfaces in both lighting modes"

proc rig(start, stop: Beat, tick: Tick, workers: int): Image =
  var s = composeShot(tick,worldPoint(0,0,4),worldPoint(0,0,0))
  s.light.air = mist(lo,hi,0.08,black,[21,21,21],metres(0.1))
  s.flare("signal",start,stop,proc(age: Seconds): Point[World] =
    worldPoint(0,age.toFloat32,0),vec3(1,0.2,0.05))
  render(s.art,48,27,s.light,2,workers,true)
let first = rig(early.signal,early.extinguish,Tick(26000),1)
let before = rig(late.signal,late.extinguish,Tick(26000),2)
let shifted = rig(late.signal,late.extinguish,Tick(74000),4)
doAssert first.labels != before.labels and first.rgba != before.rgba
doAssert first.labels == shifted.labels and first.rgba == shifted.rgba
doAssert first.depthM == shifted.depthM
echo "PASS exact retiming of flare, smoke, fragments and lights across 1 and 4 workers"

var sea: Sea
sea.swell(metres(4),metres(0.5),degrees(0),radians(Turn/4))
let snapshot = sea.at(Tick(0))
doAssert approxEq(snapshot.heightAt(0,0),0.5'f32)
let water = snapshot.waterMesh(metres(1),metres(-1),metres(3),metres(5),8,8)
for v in water.vertices:
  doAssert approxEq(v.y,snapshot.heightAt(v.x,v.z))
let boat = snapshot.afloat(0,0,metres(2),metres(2))
doAssert approxEq(translationPart(boat),vec3(0,0.3,0))
rejects: discard snapshot.afloat(0,0,metres(1),metres(0))
echo "PASS shared wave field for floating supports and water geometry"

proc solid(t: Tick, color: Vec3): Exposure =
  result = composeShot(t,Point[World](eye),worldPoint(0,0,0))
  result.light = meshLights(0)
  assembly result.art,root():
    part "screen",plane,enamel(black,glow=color)

proc red(t: Tick): Exposure = solid(t,vec3(1,0,0))
proc blue(t: Tick): Exposure = solid(t,vec3(0,0,1))
let movie = edit(red,early.signal.cut(blue),early.reply.cut(red))
let config = take(3,1,1,5,3,shutter=degrees(360))
doAssert movie.expose(5,config,true).image.rgba[4] == vec4(1,0,0,1)
let onCut = movie.expose(6,config,true)
doAssert onCut.image.rgba[4] == vec4(0,0,1,1) and onCut.cameraCue == "signal"
doAssert int64(onCut.tick) == 12000
block:
  let dir = createTempDir("sculpt-", "-edit")
  try:
    movie.film(@[dir,"6","7","16","1","1","3","--linear","--passes"])
    let saved = readLinear(dir / "0006.lin")
    doAssert saved.rgba[4*16+8] == vec4(0,0,1,1)
    for ext in [".ppm",".json",".depth",".ids"]:
      doAssert fileExists(dir / ("0006" & ext))
  finally:
    removeDir(dir)
doAssert movie.expose(48,config,true).image.rgba[4] == vec4(1,0,0,1)
rejects: discard edit(red,early.signal.cut(blue),early.signal.cut(red))
echo "PASS hard cuts preserve the global clock and isolate all shutter slices"
