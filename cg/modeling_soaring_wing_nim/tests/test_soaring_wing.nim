import std/[math, unittest]
import soaring_wing_lib
const zero = default(Triple)
const lengths = [0.27'f32,0.32,0.18]
func distance(a,b:Triple):float32 =
  for k in 0..2: result += (a[k]-b[k])^2
  sqrt(result)
suite "wing pose":
  test "mirrored attachments and rigid segment lengths":
    for frame in 0..32:
      let a = frame.float32*0.12'f32
      let elevations = [sin(a),sin(a-0.4),sin(a-0.7)]
      let sweep = [0.42'f32,-0.27,0.38]
      let twist = [0.1'f32,0.27,0.32]
      let l = wingPose(-1,zero,lengths,elevations,sweep,twist)
      let r = wingPose(1,zero,lengths,elevations,sweep,twist)
      for i in 0..2:
        check abs(distance(l.joint(i),l.joint(i+1))-lengths[i]) < 1e-6
        check r.attach(i,1,zero)==r.joint(i+1)
        let off = [0.3'f32,0.2,0.1]
        let p = l.attach(i,0.42,off)
        let q = r.attach(i,0.42,off)
        check p == [-q[0],q[1],q[2]]
        check abs(distance(p,l.attach(i,0.42,zero))-distance(off,zero))<1e-6
  test "known forward sweep":
    let w = wingPose(1,zero,lengths,zero,[-PI.float32/2,0,0],zero)
    check abs(w.joint(1)[2]+lengths[0])<1e-6
    expect ValueError: discard w.attach(1,1.1,zero)
  test "invalid input":
    expect ValueError: discard wingPose(0,zero,lengths,zero,zero,zero)
    expect ValueError: discard wingPose(1,zero,zero,zero,zero,zero)
    expect ValueError: discard wingPose(1,zero,lengths,zero,[NaN.float32,0,0],zero)
