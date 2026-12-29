## Cartesian frame. Origin at the tuft's root disk centre, +Y along the
## unbent fibres, +X toward the comb and +Z across the comb. Lengths in mm.
import std/math

type
  FibrePoint* = array[3,float64]
  Tuft* = object
    span, radius, turns, ripple, flare:float64
    steps:int

func bounded(x,lo,hi:float64):bool = x>=lo and x<=hi

func tuft*(length=90.0, rootRadius=12.0, crimpCycles=3.0, crimpSlope=0.31,
           flareDeg=14.0, segments=24):Tuft =
  ## Fibre arc length in (0, 1e6] mm and root radius in [0, 1e6] mm.
  ## Nonnegative turns, at least four segments per turn, 1..4096 segments.
  ## Ripple gradient 0..8. Outer fibre divergence -85..85 degrees.
  if not (length>0 and length<=1e6 and bounded(rootRadius,0,1e6) and
          segments in 1..4096 and bounded(crimpCycles,0,segments.float64/4) and
          bounded(crimpSlope,0,8) and bounded(flareDeg,-85,85)):
    raise newException(ValueError,"Invalid tuft dimensions or sampling")
  Tuft(span:length,radius:rootRadius,turns:crimpCycles*2*PI,
       ripple:crimpSlope,flare:tan(degToRad(flareDeg)),steps:segments)

func fibre*(t:Tuft, diskRadius=0.0, azimuthDeg=0.0, phaseDeg=0.0,
            lengthScale=1.0, bendXDeg=0.0, bendZDeg=0.0):seq[FibrePoint] =
  ## Normalized disk radius [0,1], azimuth and ripple phase +/-360 degrees.
  ## Scale (0,2] changes the rest length and number of cycles together.
  ## Bend components are tip rotations toward X and Z in [-360,360] degrees.
  ## Integrate the rotated tangent at segment midpoints to preserve length.
  if not (t.steps>0 and bounded(diskRadius,0,1) and bounded(azimuthDeg,-360,360) and
      bounded(phaseDeg,-360,360) and lengthScale>0 and lengthScale<=2 and
      bounded(bendXDeg,-360,360) and bounded(bendZDeg,-360,360) and
      t.turns*lengthScale<=t.steps.float64*PI/2):
    raise newException(ValueError,"Invalid fibre parameters or sampling")
  let rx=diskRadius*cos(degToRad(azimuthDeg))
  let rz=diskRadius*sin(degToRad(azimuthDeg))
  let bend=hypot(bendXDeg,bendZDeg)
  let bx=if bend>0:bendXDeg/bend else:1.0
  let bz=if bend>0:bendZDeg/bend else:0.0
  let step=t.span*lengthScale/t.steps.float64
  result=newSeq[FibrePoint](t.steps+1)
  result[0]=[rx*t.radius,0.0,rz*t.radius]
  for i in 0..<t.steps:
    let u=(i.float64+0.5)/t.steps.float64
    let a=degToRad(phaseDeg)+u*t.turns*lengthScale
    let x=t.flare*rx+t.ripple*cos(a)
    let z=t.flare*rz+t.ripple*sin(a)
    let theta=degToRad(bend)*u
    let along=x*bx+z*bz
    let delta=along*(cos(theta)-1)+sin(theta)
    let tangent=[x+bx*delta,cos(theta)-along*sin(theta),z+bz*delta]
    let scale=step/sqrt(1+x*x+z*z)
    for j in 0..2:
      result[i+1][j]=result[i][j]+scale*tangent[j]
