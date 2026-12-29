## Ballistic Flight, Heavy-Body Skid/Catch & Grab-Pivot Choreography (`sculpt/momentum_choreo`).
##
## Import: `import sculpt/momentum_choreo` (zero `Vec3f` collision with `sculpt/compose` & `sculpt/preflight`).
##
## Solvers & Pose Bridge (never hand-key mid-air braking, instant stops, or wrong-way leans):
## - `ballisticFlight(startPos, startVel, durationSec, initialAngVel, inertiaFn, thrustFn, ...)` -> `BallisticFlightResult`
##   Exact parabolic CoM + conserved angular momentum `L = I(t)*omega(t)` with `tuckExtendCurve(...)`.
## - `skidArrest(entryPos, entryVel, mu = 0.65, massKg = 10000.0, strokeM = 0.55, ...)` -> `SkidArrestResult`
##   Finite Coulomb braking `d = v_h^2/(2*mu*g)`, gravito-inertial lean, spring-damper compression, `slipPower`.
## - `palmCatch(entryPos, entryVel, entryPitchRad, entryPitchRateRad, reachAheadM = 1.4, ...)` -> `PalmCatchResult`
##   Reach-ahead 3-point palm catch arresting forward tumble pitch into upright recovery + foot-plant phase.
## - `grabPivot(entryPos, entryVel, anchorPos, armLen, dragCoeff = 0.15, releaseAngleRad = 1.57, ...)` -> `GrabPivotResult`
##   Anchored circular/pendulum swing, radial tension `m*v_t^2/R`, centripetal lean, tangent release velocity.
## - `leanPoseFromUp(pos, upAxis, forwardHint)` / `leanPoseFromUp(sample)` / `sampleAt(samples, tick)` -> `Pose`
## - `auditTrajectoryPhysics(samples, maxGs = 6.0, gravity = 9.81)` -> `seq[PhysicsViolation]`
##   (Or call `auditMotionPhysics(samples, fps = 24, maxGs = 6.0)` in `sculpt/preflight` for `seq[PreflightIssue]`.)
##
## Quick example:
##   import sculpt/[compose, momentum_choreo, preflight]
##   let jump = ballisticFlight(vec(0, 2, 0), vec(0, 7.5, 11.0), 1.4'f32, initialAngVel = vec(2.8, 0, 0),
##     inertiaFn = proc(t: float32): float32 = tuckExtendCurve(t, 1.4'f32))
##   let skid = skidArrest(jump.landingPos, jump.landingVel, mu = 0.65'f32, massKg = 10000.0'f32)
##   let pose = leanPoseFromUp(sampleAt(skid, secs(0.35)))
##   doAssert auditMotionPhysics(jump.samples).len == 0
##   doAssert auditMotionPhysics(skid.samples).len == 0

import std/math
import ./forms
import ../../cg/modeling_momentum_choreo_nim/src/momentum_choreo_lib as mcl

export mcl.MotionSample,
       mcl.BallisticFlightResult,
       mcl.SkidArrestResult,
       mcl.PalmCatchResult,
       mcl.GrabPivotResult,
       mcl.PhysicsViolationKind,
       mcl.PhysicsViolation,
       mcl.ThrustAccelFn,
       mcl.InertiaScaleFn,
       mcl.MinInertiaScale,
       mcl.MaxInertiaScale,
       mcl.gravitoInertialUp,
       mcl.tuckExtendCurve,
       mcl.ballisticFlight,
       mcl.skidArrest,
       mcl.palmCatch,
       mcl.grabPivot,
       mcl.sampleMotionAt,
       mcl.auditTrajectoryPhysics

# ---------------------------------------------------------------------------
# Sculpt Time (`Tick`) & Rigid-Frame (`Pose`) Bridge
# ---------------------------------------------------------------------------

func tickToSec*(t: Tick): float32 {.inline.} =
  ## Convert 48 kHz Sculpt `Tick` into seconds (`float32`).
  float32(int64(t)) / 48000.0'f32

func sampleAt*(samples: openArray[MotionSample], tSec: float32): MotionSample {.inline.} =
  ## Sample an interpolated `MotionSample` at continuous time `tSec` (seconds).
  sampleMotionAt(samples, tSec)

func sampleAt*(samples: openArray[MotionSample], t: Tick, startTick = Tick(0)): MotionSample {.inline.} =
  ## Sample an interpolated `MotionSample` on Sculpt's 48 kHz clock relative to `startTick`.
  let relSec = tickToSec(t - startTick)
  sampleMotionAt(samples, relSec)

func sampleAt*(res: BallisticFlightResult, t: Tick, startTick = Tick(0)): MotionSample {.inline.} =
  sampleAt(res.samples, t, startTick)

func sampleAt*(res: SkidArrestResult, t: Tick, startTick = Tick(0)): MotionSample {.inline.} =
  sampleAt(res.samples, t, startTick)

func sampleAt*(res: PalmCatchResult, t: Tick, startTick = Tick(0)): MotionSample {.inline.} =
  sampleAt(res.samples, t, startTick)

func sampleAt*(res: GrabPivotResult, t: Tick, startTick = Tick(0)): MotionSample {.inline.} =
  sampleAt(res.samples, t, startTick)

func leanPoseFromUp*(
    pos: Vec3,
    upAxis: Vec3,
    forwardHint: Vec3 = vec3(0'f32, 0'f32, 1'f32)
): Pose =
  ## Construct a right-handed orthonormal Sculpt `Pose` placed at `pos` with
  ## local `+Y` aligned to `unit(upAxis)` and local `+Z` aligned along `forwardHint`
  ## projected orthogonal to `upAxis`.
  let y = safeUnit(upAxis, vec3(0'f32, 1'f32, 0'f32))
  var fHint = forwardHint
  if length(fHint) <= 1e-6'f32 or not isFinite(fHint):
    fHint = vec3(0'f32, 0'f32, 1'f32)
  var zProj = fHint - y * dot(fHint, y)
  if length(zProj) <= 1e-5'f32:
    let fallback =
      if abs(y[2]) < 0.90'f32: vec3(0'f32, 0'f32, 1'f32)
      else: vec3(1'f32, 0'f32, 0'f32)
    zProj = fallback - y * dot(fallback, y)
  let z0 = safeUnit(zProj, vec3(0'f32, 0'f32, 1'f32))
  let x = safeUnit(cross(y, z0), vec3(1'f32, 0'f32, 0'f32))
  let z = safeUnit(cross(x, y), z0)
  fromColumns[Local, Local](
    vec4(x[0], x[1], x[2], 0'f32),
    vec4(y[0], y[1], y[2], 0'f32),
    vec4(z[0], z[1], z[2], 0'f32),
    vec4(pos[0], pos[1], pos[2], 1'f32),
  )

func leanPoseFromUp*(
    sample: MotionSample,
    forwardHint: Vec3 = vec3(0'f32, 0'f32, 0'f32)
): Pose =
  ## Construct an orthonormal Sculpt `Pose` directly from a `MotionSample`.
  ## Uses `forwardHint` when non-zero, otherwise infers facing from horizontal velocity.
  let hint =
    if length(forwardHint) > 1e-5'f32:
      forwardHint
    else:
      let vh = vec3(sample.vel[0], 0'f32, sample.vel[2])
      if length(vh) > 1e-4'f32: vh else: vec3(0'f32, 0'f32, 1'f32)
  leanPoseFromUp(sample.pos, sample.upAxis, hint)

func poseAt*(
    samples: openArray[MotionSample],
    t: Tick,
    startTick = Tick(0),
    forwardHint: Vec3 = vec3(0'f32, 0'f32, 0'f32)
): Pose {.inline.} =
  ## Convenience helper: sample `samples` at Sculpt `Tick` `t` and build `leanPoseFromUp`.
  leanPoseFromUp(sampleAt(samples, t, startTick), forwardHint)
