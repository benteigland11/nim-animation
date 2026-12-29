## Cartesian frame in metres. Origin at the proximal attachment, +Y up,
## +Z anterior, +X to the left of the moving subject. Translation invariant.
import std/math

type
  CablePoint* = array[3,float32]
  FibreState* = object
    length*,radius*,tension*:float32 ## metres, metres, newtons
    pullStart*,pullEnd*:CablePoint

func pathLength*(path:openArray[CablePoint]):float32 =
  ## Consecutive nodes must be distinct and finite.
  if path.len<2:raise newException(ValueError,"Missing endpoints")
  for i in 1..<path.len:
    var square:float32
    for j in 0..2:square+=(path[i][j]-path[i-1][j])^2
    if not (square>0 and square<Inf):raise newException(ValueError,"Invalid segment")
    result+=sqrt(square)
  if not (result<Inf):raise newException(ValueError,"Nonfinite length")

func contract*(path:openArray[CablePoint],rest,radius,activation:float32,
               shortening=0.25'f32,tendonShare=0.18'f32,
               fibreSpring=1200'f32,tendonSpring=3600'f32):FibreState =
  ## Positive rest path and fibre radius (m), unit activation, fractional
  ## shortening [0,1), tendon share (0,1), positive stiffnesses in N/m.
  ## A slack series element carries no compression. Routing guides carry
  ## the remaining transverse reaction when the end pulls are not opposed.
  if not (min(rest,radius)>0 and min(fibreSpring,tendonSpring)>0 and
      rest+radius+fibreSpring+tendonSpring<Inf and activation in 0'f32..1'f32 and
      shortening>=0 and shortening<1 and tendonShare>0 and tendonShare<1):
    raise newException(ValueError,"Invalid contractile material")
  let span=pathLength(path)
  let neutral=rest*(1-tendonShare)
  let free=neutral*(1-activation*shortening)
  let stretch=max(0'f32,span-rest*tendonShare-free)
  result.tension=stretch/(1/fibreSpring+1/tendonSpring)
  result.length=free+result.tension/fibreSpring
  result.radius=radius*sqrt(neutral/result.length)
  if not (result.length>0 and result.radius>0 and result.tension+result.length+result.radius<Inf):
    raise newException(ValueError,"Invalid equilibrium")
  for i in 0..1:
    let a=if i==0:0 else:path.high
    let b=if i==0:1 else:path.high-1
    let segment=pathLength([path[a],path[b]])
    for j in 0..2:
      let pull=(path[b][j]-path[a][j])/segment*result.tension
      if i==0:result.pullStart[j]=pull
      else:result.pullEnd[j]=pull
