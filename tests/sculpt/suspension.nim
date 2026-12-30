import std/math
import sculpt/suspension
const sports=suspension(2.5,0.4,3,6,0.1,0.45)
static:
  doAssert not compiles(block:
    const bad=suspension(1,1,3,6,0.1)
    discard bad)
func brake(t:float32):DriveState =
  if t>=0 and t<1:DriveState(accel: -9.81,sideAccel:4.905)
  else:DriveState()
let peak=sports.rideAt(0.21,brake,0.25)
doAssert peak.heave == -0.1'f32
doAssert peak.pitchRad>0.052 and peak.rollRad>0.052
doAssert sports.rideAt(0,brake).pitchRad==0
doAssert sports.rideAt(3,brake).pitchRad==0
doAssert sports.rideAt(1.24,brake).pitchRad<0
doAssert sports.rideAt(0.21,brake,0.25)==peak
let air=sports.rideAt(0.21,brake,0.25,0)
doAssert air.heave==0 and air.pitchRad==0 and air.rollRad==0
# Steered hub anywhere in the rig. Pitch and roll must undo in reverse order.
for k in 0..360:
  let r=sports.rideAt(k.float32/120,brake,sin(k.float32)*0.25)
  for x in [-1'f32,1]:
    for z in [-1.3'f32,1.3]:
      let hub=moveBy(x,0.36,z)*yaw(radians(x*0.13))
      let tire=localPoint(0,-0.36,0.06)
      let error=(r.body*r.axle*hub).apply(tire)-hub.apply(tire)
      doAssert length(error.rawVec3)<1e-6
