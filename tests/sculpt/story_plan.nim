## A plan, its clock and its light must agree with the scene that uses them.
import std/[json, math, strutils]
import ../../src/sculpt/[compose, story]

const plan = story("Switch", want = "find the switch", obstacle = "the dark", beats = [
  beat("dark", 2.0, "A hand pats along a wall.", tension = 0.5, size = wide, mood = -0.2,
       place = "hall", light = light("street lamp", side = 120, height = 20, ratio = 4, warmth = 0.5, level = 0.2)),
  beat("trip", 1.0, "A foot hits a box.", but, tension = 0.9, mood = -0.6, size = insert),
  beat("on", 2.5, "The switch clicks down.", so, tension = 0.2, mood = 0.5, size = close,
       turn = true, cut = false, action = 1.0, hold = 1.2,
       light = light("ceiling lamp", side = 60, ratio = 2, warmth = 0.2, level = 0.7))]).approved

template near(a, b: float32; eps = 1e-4'f32) = doAssert abs(a - b) < eps, $a & " != " & $b

# Time
static: doAssert plan.at("trip") == Tick(96000)
doAssert plan.at("on", 0.5) == secs(3.5) and plan.ending("on", 0.5) == secs(5.0)
doAssert plan.frameAt("trip") == 48 and plan.frameCount == 132
near plan.amount("on", secs(3.0)), 0
near plan.amount("on", secs(3.5)), 0.5
near plan.amount("on", secs(4.0)), 1
let review = plan.reviewFrames
doAssert review[0] == 0 and review[^1] == 131 and review.len == 5

# Light: `side` is an angle from the lens in every camera direction.
for (eye, aim) in [(vec3(0, 1, 3), vec3(0, 1, 0)), (vec3(-2, 1.5, 1), vec3(1, 0.5, 2))]:
  let lens = unit(vec3(eye[0] - aim[0], 0, eye[2] - aim[2]))
  for side in [0.0, 45.0, 90.0, 180.0]:
    let d = light("lamp", side = side, height = 0).keyDirection(eye, aim)
    near dot(d, lens), float32(cos(degToRad(side))), 1e-3
near light("lamp", side = 90, height = 0).keyDirection(vec3(0, 1, 3), vec3(0, 1, 0))[0], 1
near light("lamp", side = 90, height = 0).keyDirection(vec3(0, 1, 3), vec3(0, 1, 0), fromLeft = true)[0], -1

func luma(c: Vec3): float32 = 0.2126'f32 * c[0] + 0.7152'f32 * c[1] + 0.0722'f32 * c[2]
for w in [-1.0, -0.3, 0.0, 0.6, 1.0]: near light("x", warmth = w).keyTint.luma, 1
doAssert light("x", warmth = 0.8).keyTint[0] > light("x", warmth = 0.8).keyTint[2]

let base = lookIndustrialYard().climate
let lit = base.relight(plan.lightAt(secs(5.0)), vec3(0, 1, 3), vec3(0, 1, 0))
near lit.sunColor.luma / base.sunColor.luma, float32(pow(2.0, 0.8)), 1e-3
near lit.ambient.luma / base.ambient.luma, float32(pow(2.0, 0.8)), 1e-3
doAssert plan.lightAt(secs(3.0)).source == "street lamp"      # no jump inside the shot
near float32(plan.lightAt(secs(3.4)).level), 0.45
near float32(plan.lightAt(secs(2.0)).level), 0.2

# Review
let data = plan.toJson
doAssert data["beats"].len == 3 and data["beats"][1]["link"].getStr == "but"
var stopped = false
try: discard story("Nothing", beats = [beat("a", 1, "A chair.")]).approved
except ValueError as e: stopped = "NO_WANT" in e.msg
doAssert stopped
doAssert not compiles((const bad = story("Nothing", beats = [beat("a", 1, "A chair.")]).approved))
echo "story plan: clock, light and review agree"
