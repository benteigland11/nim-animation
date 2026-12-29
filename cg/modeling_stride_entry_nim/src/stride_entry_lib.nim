## Register an alternating, periodic stride on two stationary footprints.
## All distances in one local floor plane (lateral, forward).
import std/math
type
  Footprint* = array[2,float64]
  EntryFrame* = object
    origin*:Footprint
    rootOffset*,blend*:float64
    correction*:array[2,Footprint]

func strideEntry*(feet:array[2,Footprint],swing:int,step,width,lead,phase:float64,
                  sweeps:array[2,float64]):EntryFrame =
  ## phase counts steps since initial double support. Each sweep increases
  ## from 0 to 1 during that foot's first flight and stays at 1 thereafter.
  ## The nominal stride moves forward by step * phase. Offset the root
  ## separately from the feet so neither contact skates during acceleration.
  if swing notin 0..1 or not (step>0 and width>0 and step+width<Inf and
      lead in 0.4..0.6 and phase>=0 and phase<Inf and feet[0][0]<feet[1][0]):
    raise newException(ValueError,"Invalid stride or foot order")
  let anchor=feet[1-swing][1]
  result.origin=[(feet[0][0]+feet[1][0])*0.5,anchor-lead*step]
  let t=min(phase,1.0)
  result.blend=t*t*t*(10+t*(6*t-15))
  # Hermite correction cancels starting velocity and matches both
  # acceleration and velocity of the periodic path at the next strike.
  result.rootOffset=step*(lead*(1-result.blend)-t*(1-t)^3*(1+3*t))
  for i,p in feet:
    if not (abs(p[0])+abs(p[1])<Inf and sweeps[i] in 0.0..1.0):
      raise newException(ValueError,"Nonfinite footprint or invalid sweep")
    let home=[result.origin[0]+(i.float64-0.5)*width,anchor-(if i==swing:step else:0.0)]
    for j in 0..1:result.correction[i][j]=(p[j]-home[j])*(1-sweeps[i])
