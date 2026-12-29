## Matched mass quadrature points at the ends of a time interval, in SI.
## Tensor at the second pose. Velocities are interval averages.
import std/math
type
  Spatial* = array[3,float64]
  MassPoint* = object
    kg*:float64
    at*:Spatial
  Momentum* = object
    kg*,relativeEnergy*:float64
    centre*,velocity*,angular*:Spatial
    inertia*:array[3,Spatial]

func centroidal*(a,b:openArray[MassPoint],dt:float64):Momentum =
  ## Match by index. Uniform translation cancels from spin and internal energy.
  if a.len==0 or a.len!=b.len or not (dt>0 and dt<Inf):
    raise newException(ValueError,"Invalid sampling interval or topology")
  for i,q in b:
    let m=q.kg
    if m!=a[i].kg or not (m>0 and m<Inf):
      raise newException(ValueError,"Expected constant positive masses")
    result.kg+=m
    for k in 0..2:
      result.centre[k]+=m*q.at[k]
      result.velocity[k]+=m*(q.at[k]-a[i].at[k])
  for k in 0..2:
    result.centre[k]/=result.kg
    result.velocity[k]=result.velocity[k]/result.kg/dt
  for i,q in b:
    var r,v:Spatial
    for k in 0..2:
      r[k]=q.at[k]-result.centre[k]
      v[k]=(q.at[k]-a[i].at[k])/dt-result.velocity[k]
    for k in 0..2:
      let j=(k+1) mod 3
      let l=(k+2) mod 3
      result.relativeEnergy+=0.5*q.kg*v[k]*v[k]
      result.angular[k]+=q.kg*(r[j]*v[l]-r[l]*v[j])
      result.inertia[k][k]+=q.kg*(r[j]*r[j]+r[l]*r[l])
      result.inertia[k][j]-=q.kg*r[k]*r[j]
      result.inertia[j][k]=result.inertia[k][j]
  for k in 0..2:
    if not (abs(result.centre[k])+abs(result.velocity[k])+abs(result.angular[k])+
        result.inertia[k][k]+result.relativeEnergy+result.kg<Inf):
      raise newException(ValueError,"Nonfinite mass properties")
