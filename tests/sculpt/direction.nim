import std/[os, json, tempfiles, math]
import ../../src/sculpt
import ../../src/output/api as writer

template rejects(body: untyped) =
  block:
    var rejected = false
    try: body
    except ValueError: rejected = true
    doAssert rejected

# The end of a quintic ease must not overshoot a unit-range rig control.
block:
  const lane=track(cue(seconds(0),0'f32,smoother),cue(seconds(1),1'f32))
  for tick in 47000..48000:
    doAssert lane.at(Tick(tick)) in 0'f32..1'f32

# Displacement integrates a smooth velocity ramp, then travels at full speed
# with no pause at the end of the ramp or on a shuffled seek.
func slide(t:int):Vec3 =
  carryThrough(Tick(t),seconds(1),seconds(2),vec3(2,0,-1))
static:
  doAssert slide(0)==vec3(0,0,0) and slide(48000)==vec3(0,0,0)
  doAssert slide(96000)==vec3(0.375,0,-0.1875)
  doAssert slide(144000)==vec3(2,0,-1)
doAssert slide(192000)-slide(144000)==vec3(2,0,-1)
doAssert length(slide(144000)-slide(143520)-vec3(0.02,0,-0.01))<1e-6
rejects: discard carryThrough(Tick(0),seconds(0),seconds(0),vec3(1,0,0))
rejects: discard carryThrough(Tick(0),seconds(0),seconds(1),vec3(Inf,0,0))

# Slow the middle to half speed. Both handles continue at real time.
const stretchTime = speedRamp(Tick(72000), Tick(120000), Tick(24000))
func paced(t: Tick): Tick = stretchTime.sourceTime(t)
static:
  doAssert int64(paced(Tick(-177))) == -177
  doAssert int64(paced(Tick(24000))) == 18000
  doAssert int64(paced(Tick(60000))) == 36000
  doAssert int64(paced(Tick(96000))) == 54000
  doAssert int64(paced(Tick(120177))) == 72177
for n in countup(0, 120000, 80):
  let advance = int64(paced(Tick(n+80)))-int64(paced(Tick(n)))
  doAssert advance in 40..80
let faster = speedRamp(Tick(8000), Tick(4000), Tick(2000))
doAssert int64(faster.sourceTime(Tick(2000))) == 4000
# A sound lands on the first frame sample at or past its source tick.
for ramp in [stretchTime, faster]:
  for n in countup(-17,125000,13):
    let hit=int64(ramp.screenCue(Tick(n)))
    doAssert int64(ramp.sourceTime(Tick(hit))) >= n
    doAssert int64(ramp.sourceTime(Tick(hit-1))) < n
const late = (1'i64 shl 53)
doAssert int64(stretchTime.screenCue(Tick(late))) == late + 48000
rejects: discard stretchTime.screenCue(Tick(high(int64)))
rejects: discard speedRamp(Tick(2000), Tick(4000), Tick(0))
rejects: discard speedRamp(Tick(2000), Tick(4000), Tick(2000))
rejects: discard speedRamp(Tick(4000), Tick(3000), Tick(1600))

const dolly = rail([worldPoint(0,0,0), worldPoint(1,0,0), worldPoint(3,0,0)])
const camera = track(cue(seconds(0), worldPoint(1,2,3), linear),
                     cue(seconds(2), worldPoint(5,4,1), hold),
                     cue(seconds(3), worldPoint(1,1,1)))
doAssert camera.at(Tick(48000)) == worldPoint(3,3,2)
doAssert camera.at(seconds(2.5)) == worldPoint(5,4,1)
doAssert camera.at(seconds(-1)) == worldPoint(1,2,3)
doAssert camera.at(seconds(3)) == worldPoint(1,1,1)
doAssert approxEq(dolly.travel(0.5), worldPoint(1.5,0,0))
doAssert cycle(Tick(-1), Tick(4)) == 0.75
rejects: discard track(cue(seconds(1), 2'f32), cue(seconds(1), 4'f32))
rejects: discard rail([worldPoint(1,2,3), worldPoint(1,2,3)])
static:
  doAssert not compiles(dolly.follow(0.1))
  doAssert not compiles(track(cue(seconds(0), metres(1)), cue(seconds(1), degrees(0))))
let route = rail([localPoint(0,0,0), localPoint(2,0,0), localPoint(2,1,2), localPoint(0,1,2)], true)
doAssert approxEq(route.travel(-0.25), route.travel(0.75))
doAssert approxEq(route.follow(1), route.follow(0))
let f = route.follow(0.3, radians(0.2))
doAssert approxEq(translationPart(f), route.travel(0.3).rawVec3)
doAssert approxEq(length(apply(f, localOffset(0,0,1))), 1'f32)
let history = trail(proc(t: Tick): Point[Local] = localPoint(int64(t).float32,0,0), Tick(50), seconds(0.25))
doAssert history(0).x == 50 and history(1).x == -11950
rejects: discard history(2)
for item in scatter(10, 57):
  let x = item.draw(3)
  discard item.draw(14)
  doAssert x == variation(57, item.index).draw(3) and x >= 0 and x < 1
doAssert tile(0, -1, 1).draw(7) != tile(0, 1, -1).draw(7)
echo "PASS typed cues, rails, oriented followers, history and stable variation"

let solid = blockMesh(vec3(1,2,3), metres(0.1), 3)
for face in solid.triangles:
  let a = solid.vertices[face[0]]
  let n = cross(solid.vertices[face[1]]-a, solid.vertices[face[2]]-a)
  doAssert dot(n.rawVec3, solid.normals[face[0]].rawVec3) > 0
rejects: discard blockMesh(bevel = metres(0.5))
let ribbon = skin(proc(u: float32): Point[Local] = localPoint(u, u*u, 0),
                  proc(u,v: float32): array[2,float32] = [u-0.5'f32, sin(v)*u],
                  12, 4, false, vec3(0,0,1))
ribbon.validate()
doAssert ribbon.triangles.len == 96
echo "PASS transported cross sections and rounded boxes"

proc blue(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.raises: [].} =
  vec3(0,0,1)

proc layer(t: Tick): Exposure =
  result = composeShot(t, worldPoint(0,0,2), worldPoint(0,0,0))
  result.light.environment = blue
  result.light.key = default(Vec3)
  result.light.rim = default(Vec3)
  result.light.fill = default(Vec3)
  result.light.vignette = 0
  result.light.aperture = 0
  let plane = patch(1,1,proc(u,v: float32): Point[Local] = localPoint(u*2-1,v*2-1,0))
  let dye = enamel(vec3(0,0,0), glow = vec3(1,0,0))
  assembly result.art, root():
    part "front", plane, dye.coated(0), moveBy(0,0,0.25)
    part "veil", plane, dye.coated(0.5)

let config = take(33, 1, 2, 3, 33)
var seen: seq[int64]
proc observed(t: Tick): Exposure =
  seen.add int64(t)
  layer(t)
let mapped = expose(observed, 30, config, timeMap=paced)
doAssert int64(mapped.tick) == 36000
doAssert seen == @[35867'i64, 36000, 36133]
let sample = expose(layer, 0, config, true)
let i = 16*33+16
doAssert int64(sample.tick) == 0 and sample.image.labels[i] == 2
doAssert sample.image.depthM[i] == 2
doAssert approxEq(sample.image.rgba[i], vec4(0.5,0,0.5,1))
proc haze(t: Tick): Exposure =
  result = layer(t)
  result.light.extinction = vec3(1,1,1)
let obscured = expose(haze, 0, config, true)
doAssert approxEq(obscured.image.rgba[i][0], 0.5'f32*exp(-2'f32))
rejects: discard take(shutter=degrees(-1))
rejects: discard expose(layer, -1, config)
let dir = createTempDir("sculpt-", "-passes")
let stem = dir / "0000"
try:
  sample.writeFrame(stem, passes = true)
  doAssert writer.readDepth(stem & ".depth",33,33).value == sample.image.depthM
  doAssert writer.readIds(stem & ".ids",33,33).value == sample.image.labels
  let manifest = parseFile(stem & ".json")
  doAssert manifest["pieces"][1]["path"].getStr == "/veil"
  doAssert manifest["pieces"][1]["line"].getInt > 0
  doAssert manifest["pieces"][0]["pixels"].getInt == 0
  let path = stem & ".lin"
  # A cache request must preserve both the display and any existing passes.
  let plain = expose(layer, 0, config)
  let cached = expose(layer, 0, config, linearPath=path)
  doAssert plain.image.rgba == cached.image.rgba
  doAssert plain.image.labels == cached.image.labels
  doAssert readLinear(path).rgba == sample.image.rgba
  let adjust: LinearFinish = proc(img:var Image,g:Guides) =
    img.rgba[i] = vec4(8,1,2,1)
  proc guided(t: Tick): Exposure =
    result = layer(t)
    result.light = meshLights(0)
  discard expose(guided, 0, config, finish=adjust, linearPath=path)
  doAssert readLinear(path).rgba[i] == vec4(8,1,2,1)
  var hdr = sample.image
  hdr.rgba[i] = vec4(9.5,-0.02,0.25,1)
  hdr.writeLinear(path)
  let raw = readLinear(path)
  doAssert raw.width == 33 and raw.height == 33 and raw.rgba == hdr.rgba
  doAssert raw.labels.len == 0 and raw.depthM.len == 0
  let data = readFile(path)
  for invalid in ["", "PNG1" & data[4..^1], data[0..^2], data & "x",
                  "LIN1\0\0\0\0" & data[8..^1], data[0..11] & "\0\0\x80\x7f" & data[16..^1]]:
    writeFile(path,invalid)
    rejects: discard readLinear(path)
  echo "PASS linear HDR round trip, malformed headers, length and nonfinite pixels"
finally:
  removeDir(dir)
echo "PASS layered color, haze, central shutter sample and inspectable output"

block:
  let plan = take(200, 8, 2, 3, height=100, shutter=degrees(180))
  proc tracking(t:Tick):tuple[camera:Camera, marks:seq[Point[World]]] =
    let x = int64(t).float32/500
    result.camera = composeShot(t,worldPoint(x,0,2),worldPoint(x,0,0),degrees(90)).art.camera
    result.marks = @[worldPoint(x,0,0)]
  proc reversal(t:Tick):tuple[camera:Camera, marks:seq[Point[World]]] =
    result = tracking(t)
    result.marks.add worldPoint(int64(t).float32/500,abs(int64(t)).float32/1000,0)
  proc changed(t:Tick):tuple[camera:Camera, marks:seq[Point[World]]] =
    if int64(t)<0: return tracking(t)
    reversal(t)
  doAssert plan.adaptShutter(0,tracking) == plan
  # Endpoints coincide in screen space. A 0.5 m excursion at 25 px/m
  # travels 25 px round-trip. At 3 px per slice that needs 9 slices.
  let adjusted = plan.adaptShutter(0,reversal,3)
  doAssert adjusted.slices == 9 and adjusted.samples == 3
  doAssert adjusted.shutter.toFloat32 == 180 and adjusted.height == 100
  # The same 25 px at 3.8 px per slice needs 7. Of a budget of 16, 8 slices trace 16
  # samples where 7 would trace 21.
  let shared = take(200, 8, 2, 2, height=100, shutter=degrees(180)).adaptShutter(0,reversal,3.8)
  doAssert shared.slices == 8 and shared.samples == 2
  doAssert plan.adaptShutter(0,reversal,1,maxSlices=8).slices == 8
  rejects: discard plan.adaptShutter(0,changed)
  rejects: discard plan.adaptShutter(0,reversal,0)
  rejects: discard plan.adaptShutter(0,reversal,NaN)
  rejects: discard plan.adaptShutter(0,reversal,1,2)
  echo "PASS adaptive shutter, tracking camera and reversal within a frame"
