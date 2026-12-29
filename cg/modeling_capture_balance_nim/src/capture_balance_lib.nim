## Cartesian floor through the initial vertical projection of the mass.
## +X to subject left, +Y up, +Z forward. Planar vectors store X,Z.
import std/math

type
  Plane* = array[2,float64]
  PendulumState* = object
    position*,velocity*:Plane ## m and m/s
  LinearPendulum* = object
    rate:float64
  PressurePoint* = object
    point*:Plane ## m
    fraction*:float64 ## share of load on the second patch

func pendulum*(height:float64,gravity=9.81):LinearPendulum =
  ## Positive fixed height in metres and gravity magnitude in m/s².
  if not (height>0 and gravity>0 and gravity+height<Inf):
    raise newException(ValueError,"Expected finite positive height and gravity")
  result.rate=sqrt(gravity/height)

func capture*(model:LinearPendulum,s:PendulumState):Plane =
  ## Constant pivot that arrests the unstable mode, metres.
  for i in 0..1:result[i]=s.position[i]+s.velocity[i]/model.rate

func evolve*(model:LinearPendulum,s:PendulumState,pivot:Plane,seconds:float64,
             acceleration:Plane=[0.0,0.0]):PendulumState =
  ## Exact propagation for a fixed pivot (m) and applied acceleration (m/s²).
  let w=model.rate
  if not (w>0 and seconds>=0 and seconds*w<700):
    raise newException(ValueError,"Invalid pendulum interval")
  let c=cosh(w*seconds)
  let h=sinh(w*seconds)
  for i in 0..1:
    let centre=pivot[i]-acceleration[i]/(w*w)
    let offset=s.position[i]-centre
    result.position[i]=centre+offset*c+s.velocity[i]*h/w
    result.velocity[i]=offset*w*h+s.velocity[i]*c
    if not (abs(result.position[i])+abs(result.velocity[i])<Inf):
      raise newException(ValueError,"Nonfinite pendulum state")

func pressure*(desired,a,b,halfExtent:Plane,minimum=0.0,maximum=1.0):PressurePoint =
  ## Project onto two axis-aligned patches' convex hull. Centres and
  ## nonnegative half extents in metres. Load fraction range within [0,1].
  if not (minimum>=0 and maximum<=1 and minimum<=maximum):
    raise newException(ValueError,"Invalid load interval")
  var ab:Plane
  var mean,den:float64
  for i in 0..1:
    if not (halfExtent[i]>=0 and abs(desired[i])+abs(a[i])+abs(b[i])+halfExtent[i]<Inf):
      raise newException(ValueError,"Invalid contact geometry")
    ab[i]=b[i]-a[i]
    mean+=ab[i]*(desired[i]-a[i])
    den+=ab[i]*ab[i]
  var lo=minimum
  var hi=maximum
  # At a fixed fraction the resultant can occupy a translated box.
  # The derivative of squared distance to that box is monotone.
  var share=clamp(if den==0:0.5 else:mean/den,lo,hi)
  for pass in 0..52:
    var slope=0.0
    for i in 0..1:
      let centre=a[i]+share*ab[i]
      let q=clamp(desired[i],centre-halfExtent[i],centre+halfExtent[i])
      result.point[i]=q
      slope+=(q-desired[i])*ab[i]
    result.fraction=share
    if abs(slope)<1e-14 or hi-lo<1e-14:break
    if slope<0:lo=share
    else:hi=share
    share=0.5*(lo+hi)
