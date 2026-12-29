## Equal-area spiral sites on a disk or on the cap of a sphere.
## Origin: centre of the circular rim. +Y points towards the apex.
## Positive azimuth turns from +X towards -Z about +Y.
import std/math

type
  CapSite* = object
    point*:array[3,float64]  ## Millimetres from the rim centre.
    normal*:array[3,float64] ## Outward unit normal.
    azimuth*,tilt*:float64   ## Degrees around +Y and away from +Y.
    area*:float64            ## Represented surface area in square mm.

func capSite*(index,count:int,radius=10.0,rise=3.0,phase=0.0):CapSite =
  ## Zero-based index < count. Radius in mm, positive. Rise in mm from
  ## zero (flat) to radius (hemisphere). Phase is any finite angle in degrees.
  if index<0 or index>=count or not (radius>0 and radius<Inf and
      rise>=0 and rise<=radius and abs(phase)<Inf):
    raise newException(ValueError,"Invalid cap geometry or index")
  let f=(index.float64+0.5)/count.float64
  let k=rise/radius
  let angle=floorMod(degToRad(phase mod 360.0)+index.float64*PI*(3-sqrt(5.0)),2*PI)
  # Uniform height bands have equal spherical area. Eliminate sphere radius
  # to avoid cancellation and preserve the disk limit at zero rise.
  let radial=sqrt(f*(1+k*k*(1-f)))
  let slope=2*k*radial/(1+k*k)
  let y=1-2*k*k*f/(1+k*k)
  let x=cos(angle)
  let z= -sin(angle)
  result.point=[radius*radial*x,rise*(1-f),radius*radial*z]
  result.normal=[slope*x,y,slope*z]
  result.azimuth=radToDeg(angle)
  result.tilt=radToDeg(arctan2(slope,y))
  result.area=(PI/count.float64)*radius*radius*(1+k*k)
  if not (result.area>0 and result.area<Inf):
    raise newException(ValueError,"Cap area outside numerical range")
