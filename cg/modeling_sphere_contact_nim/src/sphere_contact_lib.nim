## Radial exclusion of soft sample points against a rigid sphere.
## Cartesian, right handed. Origin: assembly datum. +X right, +Y up, +Z toward viewer.
## All finite coordinates and clearances share one length unit (millimetres by default).
import std/math

type
  Sample3 = array[3,float32]
  SphereContact* = object
    point*:Sample3     ## Corrected surface sample in assembly coordinates.
    gap*:float32       ## Signed clearance before correction, negative inside.
    compression*:float32  ## Displacement applied, limited by the caller.

func sphereContact*(sample,centre:Sample3,radius:float32,
                    allowance=0'f32,maxCompression=3.4028234663852886e38'f32):SphereContact =
  ## Positive radius, nonnegative fit allowance and compression limit.
  ## A sample at the centre has no unique outward direction and is rejected.
  if not (radius>0 and allowance>=0 and radius+allowance<Inf and
          maxCompression>=0 and maxCompression<Inf):
    raise newException(ValueError,"Invalid sphere fit")
  var d:array[3,float64]
  var d2=0.0
  for j in 0..2:
    d[j]=sample[j].float64-centre[j].float64
    d2+=d[j]*d[j]
  let length=sqrt(d2)
  if not (length>0 and length<=3.4028234663852886e38'f32.float64):
    raise newException(ValueError,"Expected a finite noncentral sample")
  result.gap=(length-radius.float64-allowance.float64).float32
  result.compression=min(maxCompression,max(0'f32,-result.gap))
  result.point=sample
  if result.compression>0:
    for j in 0..2:
      let v=sample[j].float64+d[j]/length*result.compression.float64
      if abs(v)>3.4028234663852886e38'f32.float64:raise newException(ValueError,"Projection overflow")
      result.point[j]=v.float32
