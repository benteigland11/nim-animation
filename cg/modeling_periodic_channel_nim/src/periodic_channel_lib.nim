## Scalar measurement on a periodic Cartesian coordinate. Origin is the
## first sample. Positive phase advances one full turn per unit.
import std/math

type PeriodicChannel*[N:static[int]] = object
  samples:array[N,float64]
  ready:bool

func periodicChannel*[N:static[int]](samples:array[N,float64],tolerance=1e-6):PeriodicChannel[N] =
  ## Uniformly spaced measurements in any common unit, including the final
  ## repeated sample. Nonnegative closure tolerance in that same unit.
  static:doAssert N>=5,"Need four distinct phases plus the repeated endpoint"
  if not (tolerance>=0 and tolerance<Inf and abs(samples[0]-samples[^1])<=tolerance):
    raise newException(ValueError,"Cycle endpoints disagree")
  for v in samples:
    if not (abs(v)<Inf):raise newException(ValueError,"Nonfinite cycle sample")
  result.samples=samples
  result.ready=true

func sampleCycle*[N:static[int]](lane:PeriodicChannel[N],phase:float64):float64 =
  ## Centered Catmull-Rom tangents. Phase in turns, signed, wraps at 1.
  if not (lane.ready and abs(phase)<Inf):raise newException(ValueError,"Invalid cycle")
  const count=N-1
  let x=(phase-floor(phase))*count.float64
  let i=int(x)
  let u=x-i.float64
  template at(j:int):float64=lane.samples[(j+count) mod count]
  let a=at(i)
  let b=at(i+1)
  let m=(b-at(i-1))*0.5
  let n=(at(i+2)-a)*0.5
  a+u*(m+u*(3*(b-a)-2*m-n+u*(m+n-2*(b-a))))
