## Spherical frame centred on the winding core. +Y is the polar axis.
## Longitude starts on +X and advances toward -Z. Lengths in mm by default.
import std/math

type
  Winding* = object
    radius, advance, count, phase:float64
  Axis* = array[3,float64]
  WindingFrame* = object
    center*, radial*, transverse*, tangent*:Axis

func winding*(radius=50.0, pitch=3.0, turns=8, phaseDeg=0.0):Winding =
  ## Positive radius. Signed pitch is meridional travel per revolution.
  ## The band is centred on the equator and must stay between the poles.
  ## turns is a positive count. phaseDeg is the starting longitude in degrees.
  let step=pitch/radius
  if not (radius>0 and radius<Inf and turns>0 and abs(phaseDeg)<Inf and
          abs(step)*float64(turns)<PI):
    raise newException(ValueError,"Invalid dimensions or winding reaches a pole")
  Winding(radius:radius,advance:step,count:float64(turns),phase:degToRad(phaseDeg mod 360.0))

func sample*(band:Winding,u:float64):WindingFrame =
  ## u in [0,1] covers every turn. tangent follows increasing u.
  if not (u>=0 and u<=1 and band.radius>0):
    raise newException(ValueError,"Expected a winding and a fraction in [0,1]")
  let a=band.phase+2*PI*((band.count*u) mod 1.0)
  let b=band.advance*band.count*(u-0.5)
  let ca=cos(a)
  let sa=sin(a)
  let cb=cos(b)
  let sb=sin(b)
  let east=[-sa,0.0,-ca]
  let north=[-ca*sb,cb,sa*sb]
  let along=2*PI*cb
  let scale=hypot(along,band.advance)
  result.radial=[ca*cb,sb,-sa*cb]
  for i in 0..2:
    result.center[i]=result.radial[i]*band.radius
    result.tangent[i]=(east[i]*along+north[i]*band.advance)/scale
    result.transverse[i]=(north[i]*along-east[i]*band.advance)/scale

func ply*(band:Winding,u:float64,offset=0.65,angleDeg=0.0):Axis =
  ## Offset in [0,radius), angleDeg around the centreline from the radial
  ## direction toward increasing latitude. Vary the angle to twist a strand.
  if not (offset>=0 and offset<band.radius and abs(angleDeg)<Inf and band.radius+offset<Inf):
    raise newException(ValueError,"Invalid ply placement")
  let f=band.sample(u)
  let a=degToRad(angleDeg mod 360.0)
  for i in 0..2:
    result[i]=f.center[i]+offset*(cos(a)*f.radial[i]+sin(a)*f.transverse[i])
