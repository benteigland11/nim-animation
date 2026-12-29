## Tests for sculpt/vehicle_frame: shared car-acceleration coupling to
## recovery, pendulums, floor slide, rolling cylinder, foot contacts & travel.
import std/math
import sculpt/[vehicle_frame, stagecast]

proc main() =
  let vm = VehicleMotion(
    initialSpeedMps: 14.0'f32,
    pulses: @[
      accelPulse(0.4'f32, 0.55'f32, 1.35'f32, -0.25'f32),
      accelPulse(2.8'f32, 0.65'f32, -1.55'f32, -0.25'f32),
      accelPulse(5.8'f32, 0.65'f32, 1.60'f32, -0.25'f32),
      accelPulse(8.8'f32, 0.72'f32, 0.15'f32, -1.60'f32),
    ]
  )
  let dur = Tick(48000 * 12)

  let fCurve = vm.inertialForceAt(secToTick(3.2'f32), 73.0'f32)
  doAssert fCurve[0] > 100.0'f32, "Leftward car accel must push passenger +X"

  let pTrack = vm.pendulumSwing(lengthM = 0.36'f32, damping = 0.10'f32, duration = dur, gain = 1.6'f32)
  var maxThetaX = 0'f32
  var maxThetaZ = 0'f32
  for s in pTrack.samples:
    maxThetaX = max(maxThetaX, abs(s.thetaX))
    maxThetaZ = max(maxThetaZ, abs(s.thetaZ))
  doAssert maxThetaX > 0.15'f32 and maxThetaZ > 0.15'f32, "Pendulum must swing on both curve and brake"

  let rTrack = vm.floorRoll(0.0'f32, 0.35'f32, radiusM = 0.033'f32,
                            minX = -0.58'f32, maxX = 0.58'f32, duration = dur)
  var maxRollAngle = 0'f32
  var maxDisp = 0'f32
  for s in rTrack.samples:
    maxRollAngle = max(maxRollAngle, abs(s.rollAngle))
    maxDisp = max(maxDisp, hypot(s.x, s.z - 0.35'f32))
  doAssert maxRollAngle > 15.0'f32 and maxDisp > 0.40'f32,
    "Rolling can must visibly roll across the aisle under car jolts"

  let t0 = vm.carTravelAt(secToTick(0.1'f32))
  let tEnd = vm.carTravelAt(secToTick(11.5'f32))
  doAssert tEnd.speedMps < t0.speedMps - 1.2'f32, "Train must slow down during braking"
  doAssert tEnd.distM > 100.0'f32, "Train must travel forward"

  let (build, style) = defaultActorStyle(abAverage)
  let bTake = recoverArticulated(vm.toPushTrack(73.0'f32), dur, style, build,
                                 balanceRules(maxSteps = 10), ticks = 100, close = regroup())
  doAssert bTake.lastBalanceTick >= dur - Tick(1000), "Passenger must survive test pulses"
  let contacts = bTake.extractFootContacts()
  doAssert contacts.len >= 2, "Solver must produce real footstep contacts"

  let tProbe = secToTick(3.35'f32)
  let rawBeat = bTake.recoveryBeat(style, tProbe)
  let natBeat = bTake.naturalBalanceBeat(style, tProbe, poleReach = 0.5'f32)
  doAssert natBeat.gait == rawBeat.gait, "naturalBalanceBeat must preserve solver WalkPose verbatim"
  doAssert abs(natBeat.stance.bank - rawBeat.stance.bank) > 0.01'f32, "naturalBalanceBeat must add torso lean"

  echo "PASS vehicle_frame: maxTheta=(", maxThetaX, ",", maxThetaZ,
       ") maxRollRad=", maxRollAngle, " bounces=", rTrack.bounces.len,
       " footContacts=", contacts.len, " dist=", tEnd.distM, "m"

main()
