## Matched mass quadrature points at the ends of a time interval, in SI.
## Tensor at the second pose. Velocities are interval averages.
import std/[math,algorithm]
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

type
  GroundPoint* = array[2,float64] ## Floor X,Z in metres, Y up, origin on floor.
  LoadState* = enum noSupport, unloaded, tipping, sliding, supported
  GroundLoad* = object
    state*:LoadState
    twist*:float64         ## Required yaw couple about the pressure point, N m.
    pressure*:GroundPoint ## Required resultant force location on the floor.
    force*:Spatial         ## Required reaction in newtons.
    margin*:float64        ## Smallest inward distance to a hull edge, metres.
    friction*:float64      ## Minimum ratio of shear to normal force.
    motion*:Momentum       ## Body motion into the middle sample.

func cross(a,b,c:GroundPoint):float64 =
  (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])

func footprint(contacts:openArray[GroundPoint]):seq[GroundPoint] =
  var points= @contacts
  for p in points:
    if not (abs(p[0])+abs(p[1])<Inf):raise newException(ValueError,"Nonfinite contact")
  points.sort(proc(a,b:GroundPoint):int=cmp((a[0],a[1]),(b[0],b[1])))
  for direction in 0..1:
    var chain:seq[GroundPoint]
    for p in points:
      while chain.len>=2 and cross(chain[^2],chain[^1],p)<=0:
        chain.setLen(chain.len-1)
      chain.add p
    if chain.len>1:result.add chain[0..^2]
    points.reverse()

func groundLoad*(before,now,after:openArray[MassPoint],contacts:openArray[GroundPoint],
                 dt,grip:float64,gravity=9.81,reserve=0.0,nextDt=0.0):GroundLoad =
  ## Matched point masses in kg at dt seconds inbound, nextDt seconds outbound
  ## (zero selects equal intervals). Contacts are
  ## active vertices on Y=0. Grip is the nonnegative static friction ratio.
  ## Positive gravity in m/s², nonnegative inward safety reserve in metres.
  ## Necessary planar support test. Does not allocate torsion to individual feet.
  if not (grip>=0 and reserve>=0 and gravity>0 and grip+reserve+gravity<Inf):
    raise newException(ValueError,"Invalid support limits")
  result.motion=centroidal(before,now,dt)
  let right=if nextDt==0:dt else:nextDt
  discard centroidal(now,after,right)
  let hull=footprint(contacts)
  var moment:Spatial
  for i,p in now:
    var f:Spatial
    for j in 0..2:
      let acc=2*((after[i].at[j]-p.at[j])/right-(p.at[j]-before[i].at[j])/dt)/(dt+right)
      f[j]=p.kg*(acc+(if j==1:gravity else:0.0))
      result.force[j]+=f[j]
    for j in 0..2:
      let k=(j+1) mod 3
      let l=(j+2) mod 3
      moment[j]+=p.at[k]*f[l]-p.at[l]*f[k]
  for i in 0..2:
    if not (abs(moment[i])+abs(result.force[i])<Inf):
      raise newException(ValueError,"Nonfinite ground reaction")
  result.margin= -Inf
  if hull.len<3:return
  let n=result.force[1]
  if n<=0:
    result.state=unloaded
    return
  result.pressure=[moment[2]/n,-moment[0]/n]
  result.twist=moment[1]-result.pressure[1]*result.force[0]+result.pressure[0]*result.force[2]
  result.friction=hypot(result.force[0],result.force[2])/n
  result.margin=Inf
  for i,p in hull:
    let q=hull[(i+1) mod hull.len]
    let edge=cross(p,q,result.pressure)/hypot(q[0]-p[0],q[1]-p[1])
    if not (abs(edge)<Inf):raise newException(ValueError,"Invalid support polygon")
    result.margin=min(result.margin,edge)
  result.state=if result.margin<reserve:tipping
               elif result.friction>grip:sliding
               else:supported
