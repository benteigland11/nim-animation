## A shape change can stop and go back, parts stay rigid, and legs never stretch.
import std/math
import sculpt/[forms, surface, shapes]

block dial:
  let t = shapeTrack([ask(0, 0), ask(1, 2), ask(1.8, 0)], perSecond = 1)
  doAssert t.at(0) == 0 and t.at(0.99) == 0
  doAssert t.at(1.8) > 0.4 and t.at(1.8) < 1.6
  doAssert abs(t.at(t.settledAt)) < 1e-4
  var was = t.sample(0)
  var at = 0'f32
  while at < t.settledAt + 0.5:
    at += 0.002
    let now = t.sample(at)
    doAssert abs(now.place - was.place) < 0.006, "the dial jumped at " & $at
    doAssert abs(now.speed - was.speed) < 0.06, "the speed jumped at " & $at
    was = now

block carried:
  let pivot = vec3(0, 1, 2)
  let carrier = moveBy(0, 3, 0) * yaw(radians(0.4))
  let seat = moveBy(0.2, 0, 0.5) * pitch(radians(1.2))
  let l = leg(0.2, 0.8)
  let p = localPoint(0.3, 1.2, 2.4)
  let q = localPoint(-0.1, 0.8, 1.5)
  doAssert carry(pivot, carrier, seat, 0.1, l).apply(p).rawVec3 == p.rawVec3
  for i in 0 .. 20:
    let m = carry(pivot, carrier, seat, i.float32 / 20, l, clear = vec3(0, 1, 0))
    doAssert abs(length(m.apply(p).rawVec3 - m.apply(q).rawVec3) - length(p.rawVec3 - q.rawVec3)) < 1e-4
  let there = carry(pivot, carrier, seat, 0.9, l).apply(localPoint(0, 1, 2)).rawVec3
  doAssert length(there - (carrier * seat).apply(localPoint(0, 0, 0)).rawVec3) < 1e-5

block legs:
  for i in 0 .. 12:
    let a = degToRad(2 + 88 * i.float32 / 12)
    let k = knee(vec3(0.5, 0.37, 1.5), vec3(0.5, 0.37 + 1.55 * sin(a), 1.5 - 1.55 * cos(a)), 0.80, 0.83)
    doAssert abs(length(k.mid - k.foot) - 0.80) < 1e-4
    doAssert abs(length(k.hip - k.mid) - 0.83) < 1e-4
    doAssert length(k.lower.apply(localPoint(0, 0, -0.80)).rawVec3 - k.mid) < 1e-4
    doAssert length(k.upper.apply(localPoint(0, 0, -0.83)).rawVec3 - k.hip) < 1e-4
  doAssertRaises(ValueError): discard knee(vec3(0, 0, 0), vec3(0, 3, 0), 1, 1)
echo "shapes ok"
