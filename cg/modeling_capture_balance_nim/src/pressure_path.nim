## Invert the planar pressure relation p = x - h*x''/a for a sequence of
## pressure errors. h in metres, a the normal force per kg. Return corrections
## with zero incoming and final velocity. Re-evaluate on the articulated body.
import ./capture_balance_lib
type PressureError* = object
  height*,normal*:float64
  delta*:Plane

func pressureShift*(path:openArray[PressureError],dt:float64):seq[Plane] =
  if path.len<2 or not (dt>0 and dt<Inf):
    raise newException(ValueError,"Expected a pressure path and positive timestep")
  result=newSeq[Plane](path.len)
  var upper=newSeq[float64](path.len)
  for i,p in path:
    if not (p.normal>0 and p.height>0 and
            p.normal+p.height+abs(p.delta[0])+abs(p.delta[1])<Inf):
      raise newException(ValueError,"A pressure correction needs loaded, finite samples")
    let w=p.height/(p.normal*dt*dt)
    if not (w<Inf):raise newException(ValueError,"Invalid pressure timestep")
    let left=if i>0:w else:0.0
    let right=if i<path.high:w else:0.0
    let prev=max(i-1,0)
    let divisor=1+right+left*(1-upper[prev])
    upper[i]=right/divisor
    for k in 0..1:
      result[i][k]=(p.delta[k]+left*result[prev][k])/divisor
  for i in countdown(path.high-1,0):
    for k in 0..1:result[i][k]+=upper[i]*result[i+1][k]
