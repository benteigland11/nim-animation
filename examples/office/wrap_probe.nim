## Feed the offline optimizer HM08 bone tips and skin vertices in millimetres.
## The private pipe is native-endian int32 count followed by packed float32 xyz.
import std/strutils
import sculpt/grasp

static:doAssert sizeof(Vec3)==12
let mount=pitch(radians(1.5708))*yaw(radians(-1.5708))*moveBy(0,0.022,0)
for line in stdin.lines:
  let values=line.splitWhitespace()
  var angles:BarrelAngles
  if values.len!=angles.len:quit "Expected 17 angles in degrees"
  for i,x in values:angles[i]=parseFloat(x).float32
  let h=castHand(barrelPose(angles),1)
  var points:seq[Vec3]
  for b in h.skeleton.bones:
    points.add (mount*b.tipPose).translationPart*1000
  doAssert points.len==21
  for v in h.flesh.vertices:
    points.add apply(mount,v).rawVec3*1000
  let n=points.len.int32
  discard stdout.writeBuffer(unsafeAddr n,4)
  discard stdout.writeBuffer(addr points[0],12*n)
  stdout.flushFile()
