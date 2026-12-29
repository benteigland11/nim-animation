## Cartesian ground coordinates relative to the initial stance centre.
## +X left, +Y up, +Z forward. Horizontal components are X and Z in metres.
import std/math

type
  GroundPair* = array[2,float64]
  SupportOrbit* = object
    rate:float64
    offset:GroundPair

func supportOrbit*(height,period,width,speed:float64,left:bool,gravity=9.81):SupportOrbit =
  ## Positive height (m), step period (s), width (m), gravity (m/s²).
  ## Signed target speed (m/s). Left selects the current support.
  if not (height>0 and gravity>0 and period>0 and width>0 and
          abs(speed)+height+gravity+period+width<Inf):
    raise newException(ValueError,"Invalid orbit")
  result.rate=sqrt(gravity/height)
  let arc=result.rate*period
  if not (arc>1e-9 and arc<700):raise newException(ValueError,"Invalid step duration")
  let e=exp(arc)
  # Periodic forward advance, mirrored lateral offset on each exchange.
  result.offset=[(if left: -width else:width)/(e+1),speed*period/(e-1)]

func divergence*(orbit:SupportOrbit,elapsed:float64):GroundPair =
  ## Capture point relative to support after elapsed seconds, >= 0.
  if not (orbit.rate>0 and elapsed>=0 and elapsed*orbit.rate<700):
    raise newException(ValueError,"Invalid projection interval")
  let growth=exp(orbit.rate*elapsed)
  for i in 0..1:
    result[i]=orbit.offset[i]*growth
    if not (abs(result[i])<Inf):raise newException(ValueError,"Nonfinite projection")

func nextSupport*(orbit:SupportOrbit,capture,pivot:GroundPair,remaining:float64):GroundPair =
  ## Current capture point, constant pressure pivot (m) and time to exchange (s).
  ## Return the next pivot that restores the desired divergent component.
  discard orbit.divergence(remaining)
  let growth=exp(remaining*orbit.rate)
  for i in 0..1:
    let offset=if i==0: -orbit.offset[i] else:orbit.offset[i]
    result[i]=pivot[i]+(capture[i]-pivot[i])*growth-offset
    if not (abs(result[i])<Inf):raise newException(ValueError,"Nonfinite placement")
