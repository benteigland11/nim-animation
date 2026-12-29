## Example usage of Momentum & Catch Choreography (Nim).

import momentum_choreo_lib

let flightDur = 1.4'f32
let tuckCurve: InertiaScaleFn = proc(t: float32): float32 =
  tuckExtendCurve(t, flightDur, tuckScale = 0.42'f32, extendScale = 1.20'f32)

let flight = ballisticFlight(
  startPos = [0.0'f32, 2.0'f32, 0.0'f32],
  startVel = [0.0'f32, 7.5'f32, 11.0'f32],
  durationSec = flightDur,
  initialAngVel = [2.8'f32, 0.0'f32, 0.0'f32],
  inertiaFn = tuckCurve,
)

let skid = skidArrest(
  entryPos = [0.0'f32, 1.3'f32, 0.0'f32],
  entryVel = [0.0'f32, -3.5'f32, 13.0'f32],
  mu = 0.65'f32,
  massKg = 10000.0'f32,
)

let catchRes = palmCatch(
  entryPos = [0.0'f32, 1.3'f32, 0.0'f32],
  entryVel = [0.0'f32, -3.0'f32, 11.0'f32],
  entryPitchRad = 0.55'f32,
  entryPitchRateRad = 2.0'f32,
)

let swing = grabPivot(
  entryPos = [3.0'f32, 2.0'f32, 0.0'f32],
  entryVel = [0.0'f32, 0.0'f32, 10.0'f32],
  anchorPos = [0.0'f32, 2.0'f32, 0.0'f32],
  armLen = 3.0'f32,
)

doAssert auditTrajectoryPhysics(flight.samples).len == 0
doAssert auditTrajectoryPhysics(skid.samples).len == 0
doAssert auditTrajectoryPhysics(catchRes.samples).len == 0
doAssert auditTrajectoryPhysics(swing.samples).len == 0
echo "flight apexY=", flight.apexPos[1], " skidStopM=", skid.stopDistanceM,
     " catchArrestS=", catchRes.arrestTimeSec, " swingPeakTensionN=", swing.peakTensionN
