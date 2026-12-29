## Independent fixture oracle. Only handles this dependency order and one attachment.
import std/[json, tables]
import ../contracts/v1

func tickAt(frame: int64, rate: Rate): Tick =
  Tick((frame * 48000 * rate.den.int64 + rate.num.int64 div 2) div rate.num.int64)

let fixture = parseFile("contracts/transfer.json")
let fps = Rate(num: fixture["rate"][0].getInt.int32, den: fixture["rate"][1].getInt.int32)
doAssert int64(tickAt(44, fps)) == 70400
doAssert int64(tickAt(30000, Rate(num: 30000, den: 1001))) == 48048000
let events = fixture["events"]
var times = {"": 0}.toTable
for e in events:
  times[e[0].getStr] = times[e[1].getStr] + e[2].getInt
doAssert [times["contact"], times["locked"], times["lift"], times["release"], times["park"]] ==
  [36, 42, 44, 190, 226]

proc vec(a: JsonNode): Vec3 =
  for i in 0..2: result[i] = a[i].getFloat.float32

proc head(f: int): Vec3 =
  result = vec(fixture["boxes"][2]["home"])
  for seg in fixture["tracks"]:
    let a = times[seg[1].getStr]
    let b = times[seg[2].getStr]
    if f < a: break
    let u = clamp((f-a).float / (b-a).float, 0.0, 1.0)
    let s = u*u*(3-2*u)
    for i in 0..2:
      result[i] = float32((1-s)*vec(seg[3])[i] + s*vec(seg[4])[i])

proc cargo(f: int): Vec3 =
  let bindInfo = fixture["bindings"][0]
  if f < times[bindInfo[2].getStr]: return vec(fixture["boxes"][0]["home"])
  result = head(min(f, times[bindInfo[3].getStr]))
  for i in 0..2: result[i] += vec(bindInfo[4])[i]

let checks = [(0, -1.0, 0.3), (42, -1.0, 0.3), (59, -1.0, 0.8),
              (114, 0.0, 1.3), (169, 1.0, 0.8), (190, 1.0, 0.3), (239, 1.0, 0.3)]
for (f, x, y) in checks:
  let c = cargo(f)
  doAssert abs(c[0]-x) < 1e-6 and abs(c[1]-y) < 1e-6 and c[2] == 0
var baseline: array[240, Vec3]
for i in 0..<baseline.len:
  baseline[i] = cargo(i)
  doAssert baseline[i][1] >= 0.3 - 1e-6
  if i in 42..<190: doAssert abs(head(i)[1]-baseline[i][1]-0.4) < 1e-6
for i in 0..<baseline.len:
  let f = (i*137) mod baseline.len
  doAssert cargo(f) == baseline[f]
for e in events:
  let id = e[0].getStr
  if id != "start": times[id] = times[e[1].getStr] + e[2].getInt + ord(id == "contact")*6
doAssert times["locked"] == 48 and times["lift"] == 50 and times["park"] == 232
for f in 0..233: doAssert cargo(f+6) == baseline[f]
echo "transfer: 7 anchors, 240 permuted seeks, 234 retimed cargo samples, 30000/1001 clock OK"

# Geometry preflight only. Project a conservative envelope for both moving boxes.
import std/math
func minus(a, b: Vec3): Vec3 =
  for i in 0..2: result[i] = a[i] - b[i]
func dot(a, b: Vec3): float32 =
  for i in 0..2: result += a[i]*b[i]
func unit(a: Vec3): Vec3 =
  for i in 0..2: result[i] = a[i] / sqrt(dot(a,a))
func cross(a, b: Vec3): Vec3 =
  for i in 0..2: result[i] = a[(i+1) mod 3]*b[(i+2) mod 3] - a[(i+2) mod 3]*b[(i+1) mod 3]
let camera = fixture["camera"]
let eye = vec(camera["eye"])
let forward = unit(minus(vec(camera["target"]), eye))
let right = unit(cross(forward, vec(camera["up"])))
let up = cross(right, forward)
let scale = 180.0 / tan(camera["vfovRad"].getFloat/2)
var margin = 180.0
for x in [-1.4'f32, 1.4'f32]:
  for y in [0'f32, 1.8'f32]:
    for z in [-0.3'f32, 0.3'f32]:
      let delta = minus([x,y,z], eye)
      let depth = dot(delta, forward)
      doAssert depth > camera["nearM"].getFloat and depth < camera["farM"].getFloat
      margin = min(margin, 320 - abs(dot(delta, right)*scale/depth))
      margin = min(margin, 180 - abs(dot(delta, up)*scale/depth))
doAssert margin > 2
echo "moving boxes: minimum projected envelope margin at 640x360 ", margin, " px (no occlusion test)"
