## A common rest surface for a split coupe. +Z forward, +X right, Y up.
## Station coordinates and offsets are local metres. Keep the same loft for
## skins, lamp rings and shut lines when they travel on different carriers.
import std/math
import ./[forms,surface_network,surface]

type
  BodyStation* = object
    z*,half*,crown*,haunch*:float32
  CoachLine*[N:static[int]] = object
    stations:array[N,BodyStation]
    slopes:array[N,Vec3]
    nose,tail:float32

func station*(z,half,crown,haunch:float32):BodyStation =
  BodyStation(z:z,half:half,crown:crown,haunch:haunch)
func values(k:BodyStation):Vec3 = vec3(k.half,k.crown,k.haunch)

func coachLine*[N:static[int]](keys:array[N,BodyStation],noseSweep,tailSweep:float32):CoachLine[N] =
  ## Monotone Hermite interpolation keeps the low hood and proud wheel
  ## shoulders independent. Sweep rounds the end caps in plan view.
  static:doAssert N>=3
  result.stations=keys
  result.nose=noseSweep
  result.tail=tailSweep
  let span=keys[^1].z-keys[0].z
  if not (noseSweep>=0 and tailSweep>=0 and max(noseSweep,tailSweep)<span/4):
    raise newException(ValueError,"End sweep too deep for wheelbase")
  for i,k in keys:
    if not (k.half>0 and k.crown>0 and k.haunch>0 and isFinite(k.values) and
        isFinite(k.z) and (i==0 or k.z>keys[i-1].z)):
      raise newException(ValueError,"Need increasing stations with positive dimensions")
  for i,k in keys:
    let lo=keys[max(0,i-1)]
    let hi=keys[min(N-1,i+1)]
    let a=(k.values-lo.values)*(1/max(1e-8'f32,k.z-lo.z))
    let b=(hi.values-k.values)*(1/max(1e-8'f32,hi.z-k.z))
    for j in 0..2:
      result.slopes[i][j]=if i==0:b[j] elif i==N-1:a[j]
                          elif a[j]*b[j]>0:2*a[j]*b[j]/(a[j]+b[j]) else:0'f32

func section*[N](c:CoachLine[N],z:float32):Vec3 =
  let keys=c.stations
  if not isFinite(z):raise newException(ValueError,"Invalid body station")
  for i in 1..<N:
    let p=keys[i-1]
    let q=keys[i]
    if z<=q.z:
      let span=q.z-p.z
      let u=clamp((z-p.z)/span,0'f32,1'f32)
      return lerp(p.values,q.values,u*u*(3-2*u))+
        (c.slopes[i-1]*(1-u)-c.slopes[i]*u)*(span*u*(1-u))
  keys[^1].values

func deckPoint*[N](c:CoachLine[N],x,z:float32):Vec3 =
  ## x is the signed fraction of local half-width. Round over into the
  ## flank over the last few centimetres without changing its boundary.
  let p=c.section(z)
  let u=abs(x)
  let y=lerp(p[1],p[2],smoothstep(0.39,0.81,u))-0.023*u*u-
    0.096*(1-sqrt(max(0'f32,1-pow(max(0'f32,(u-0.81)/0.19),2))))
  let front=smoothstep(c.stations[^1].z-0.61,c.stations[^1].z,z)
  let rear=1-smoothstep(c.stations[0].z,c.stations[0].z+0.56,z)
  vec3(x*p[0],y,z+(1-u*u)*(front*c.nose-rear*c.tail))

proc deckSkin*[N](c:CoachLine[N],side,x0,x1,z0,z1:float32,nx=22,nz=32):Mesh =
  if abs(side)!=1 or x0<0 or x1>1 or x0>=x1 or z0>=z1:
    raise newException(ValueError,"Invalid coach panel")
  bodySkin(nx,nz,proc(u,v:float32):Vec3 =
    c.deckPoint(side*lerp(x0,x1,u),lerp(z1,z0,v)),side<0)

func panelTravel*(pivot,target:Vec3,angles:Vec3,travel,turn:float32,
                  clearance=vec3(0,0,0)):Pose =
  ## Angles in degrees. Carry rigid trim from car coordinates via a
  ## quadratic clearance offset, on a separate rotation clock.
  let p=lerp(pivot,target,travel)+clearance*(4*travel*(1-travel))
  let r=angles*(turn*PI.float32/180)
  moveBy(p[0],p[1],p[2])*roll(radians(r[2]))*yaw(radians(r[1]))*
    pitch(radians(r[0]))*moveBy(-pivot[0],-pivot[1],-pivot[2])
