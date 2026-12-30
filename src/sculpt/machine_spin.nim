## Free-flight attitude from a prescribed touchdown, in world kg m²/s.
## The shape sampler supplies carrier-local mass points in stable stock order.
import std/math
import ./[api,machine_landing]
import ../../cg/modeling_centroidal_momentum_nim/src/terrain_contact

type SpinFlight* = object
  momentum*:Spatial
  intervals:seq[SpinInterval]
  hz:int

func active*(flight:SpinFlight):bool=flight.intervals.len>0

func attitude(axes:Basis):Pose =
  result=moveBy(0,0,0)
  for j in 0..2:
    for k in 0..2:result.cols[j][k]=axes[j][k].float32

func incomingSpin*(before,after:LoadSample,momentum:Spatial,dt:float32):Pose =
  ## Short interval for the pressure iteration. Rebuild after each hip shift.
  let step=rewindSpin(before.masses,after.masses,rollBasis(0),momentum,dt)
  attitude(step.rewindAt(1))

proc spinFlight*(duration:float32,momentum:Spatial,
                 shape:proc(age:float32):LoadSample,hz=2*contactHz):SpinFlight =
  ## Age is negative before landing. Release attitude and angular velocity
  ## are outputs of the solve, so do not also prescribe launch rotation.
  if not (duration>0 and duration<Inf and hz in 24..9600 and duration*hz.float32<=1e6):
    raise newException(ValueError,"Invalid spin flight budget")
  result.hz=hz
  result.momentum=momentum
  var later=shape(0)
  var axes=rollBasis(0)
  for i in 1..int(ceil(duration*hz.float32)):
    let earlier=shape(-i.float32/hz.float32)
    let step=rewindSpin(earlier.masses,later.masses,axes,momentum,1.0/hz.float64)
    result.intervals.add step
    axes=step.rewindAt(1)
    later=earlier

func spinAt*(flight:SpinFlight,age:float32):Pose =
  if not flight.active:raise newException(ValueError,"Missing spin flight")
  let x=clamp(-age*flight.hz.float32,0'f32,flight.intervals.len.float32)
  let i=min(int(x),flight.intervals.high)
  attitude(flight.intervals[i].rewindAt(x-i.float32))
