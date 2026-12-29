## Origin: inlet centre. +Z follows the tube to the outlet, +X and +Y
## span circular sections. Each cell takes one sample to traverse.
## State stores traveling pressure times sqrt(area), in relative units.
import std/math

type
  Tube*[N:static int] = object
    forward,reverse:array[N,float64]
  Boundaries* = object
    inlet*,outlet*:float64   ## Pressure reflection coefficients, -1..1.
    carry*:float64           ## Per-cell amplitude retention, 0..1.

func lengthMetres*(sections:int,sampleRate:float64,speed=350.0):float64 =
  if sections<1 or not (sampleRate>0 and sampleRate<Inf and speed>0 and speed<Inf):
    raise newException(ValueError,"Invalid propagation parameters")
  sections.float64*speed/sampleRate

func scatter*(left,right,a,b:float64):tuple[back,ahead:float64] =
  ## Incident amplitudes from left and right. a,b are cross sections in cm².
  if not (a in 1e-8..1e8 and b in 1e-8..1e8):
    raise newException(ValueError,"Invalid cross section")
  let r=(a-b)/(a+b)
  let t=2*sqrt(a*b)/(a+b)
  (r*left+t*right,t*left-r*right)

func energy*[N](tube:Tube[N]):float64 =
  for i in 0..<N:
    result+=tube.forward[i]*tube.forward[i]+tube.reverse[i]*tube.reverse[i]

func advance*[N](tube:var Tube[N],areas:array[N,float64],flow:float64,
                 walls:Boundaries):float64 =
  ## Positive volume flow at inlet. Return transmitted volume flow.
  static: doAssert N>=2
  if not (walls.inlet in -1.0..1.0 and walls.outlet in -1.0..1.0 and
          walls.carry in 0.0..1.0 and abs(flow)<Inf):
    raise newException(ValueError,"Invalid boundary or input")
  var next:Tube[N]
  for i in 0..<N-1:
    let pair=scatter(tube.forward[i],tube.reverse[i+1],areas[i],areas[i+1])
    next.reverse[i]=pair.back*walls.carry
    next.forward[i+1]=pair.ahead*walls.carry
  next.forward[0]=walls.carry*(flow/sqrt(areas[0])+walls.inlet*tube.reverse[0])
  next.reverse[N-1]=walls.carry*walls.outlet*tube.forward[N-1]
  result=(1-walls.outlet)*sqrt(areas[N-1])*tube.forward[N-1]
  tube=next

func branched*[N,M:static int](oral:var Tube[N],side:var Tube[M],
    areas:array[N,float64],branch:array[M,float64],junction:int,port,flow:float64,
    walls:Boundaries):tuple[mouth,nose:float64] =
  ## Side tract joins after cell junction. Port controls its effective area.
  ## At a three-way junction, scatter by reflection about the vector of
  ## square roots of the cross sections. At zero port the path is isolated.
  if junction<0 or junction>=N-1 or port notin 0.0..1.0:
    raise newException(ValueError,"Invalid branch")
  let l=oral.forward[junction]
  let r=oral.reverse[junction+1]
  let n=side.reverse[0]
  result.mouth=oral.advance(areas,flow,walls)
  var sideWalls=walls
  sideWalls.inlet= -1
  result.nose=side.advance(branch,0,sideWalls)
  if port==0: return
  let a=sqrt(areas[junction])
  let b=sqrt(areas[junction+1])
  let c=sqrt(branch[0]*port)
  let pressure=2*(a*l+b*r+c*n)/(a*a+b*b+c*c)
  oral.reverse[junction]=(pressure*a-l)*walls.carry
  oral.forward[junction+1]=(pressure*b-r)*walls.carry
  side.forward[0]=(pressure*c-n)*walls.carry
