import std/[math, unittest]
import ../src/torque_servo_lib

const still: V3 = [0.0, 0, 0]
const one: Q4 = [0.0, 0, 0, 1]
func diag(x: float64): M3 = [[x, 0.0, 0], [0.0, x, 0], [0.0, 0, x]]
func about(axis: V3, a: float64): Q4 =
  let s = sin(a/2)
  [axis[0]*s, axis[1]*s, axis[2]*s, cos(a/2)]
func size(a: V3): float64 = sqrt(a[0]*a[0]+a[1]*a[1]+a[2]*a[2])

suite "torque servo":
  test "rotation vector takes the short way":
    check abs(rotationVector(about([0.0, 1, 0], 1.2))[1]-1.2) < 1e-9
    check abs(rotationVector(about([0.0, 1, 0], 2*PI-0.3))[1]+0.3) < 1e-9
    check rotationVector(one).size < 1e-12

  test "torque never passes the cap":
    let s = Servo(torque: 1000, speed: 20, rate: 30)
    let j = s.ballImpulse(one, one, about([1.0, 0, 0], 2.0), still, still, still, diag(1/500.0), 1, 0.001)
    check abs(j.size-1.0) < 1e-9
    check s.ballImpulse(one, one, about([1.0, 0, 0], 2.0), still, still, still, diag(1/500.0), 0.5, 0.001).size < 0.501
    check abs(s.hingeImpulse(9, 0, 0, 1/500.0, 1, 0.001)-1.0) < 1e-9

  test "a free limb arrives without passing its target":
    # 800 kg m2 arm, inverse inertia only on the load side.
    let s = Servo(torque: 60_000, speed: 6, rate: 12)
    var q = one
    var w = still
    let aim = about([0.0, 0, 1], 1.4)
    var most, peak = 0.0
    for i in 0..<960*2:
      let j = s.ballImpulse(one, q, aim, still, still, w, diag(1/800.0), 1, 1/960.0)
      for k in 0..2: w[k] += j[k]/800
      let a = w.size/960
      if a > 0: q = mul(about([w[0]/w.size, w[1]/w.size, w[2]/w.size], a), q)
      most = max(most, rotationVector(q)[2])
      peak = max(peak, w.size)
    check abs(rotationVector(q)[2]-1.4) < 1e-3
    check most < 1.41         # No ringing.
    check peak <= 6.0+1e-9

  test "a skewed inertia is inverted correctly":
    let give: M3 = [[0.010, 0.002, 0.001], [0.002, 0.020, -0.003], [0.001, -0.003, 0.015]]
    let s = Servo(torque: 1e12, speed: 1e6, rate: 1)
    let want: V3 = [0.3, -0.2, 0.5]
    let j = s.ballImpulse(one, one, one, want, still, still, give, 1, 1)
    for r in 0..2:
      check abs(give[r][0]*j[0]+give[r][1]*j[1]+give[r][2]*j[2]-want[r]) < 1e-9

  test "a hit loosens the joints, then they tighten":
    let r = Reflex(slack: 0.1, floor: 0.2, recover: 0.5)
    check abs(r.shaken(0, 4)-0.4) < 1e-9
    check abs(r.shaken(0.5, 50)-0.8) < 1e-9
    var loss = r.shaken(0, 4)
    for i in 0..<100: loss = r.recovered(loss, 0.01)
    check loss < 0.06 and loss > 0
