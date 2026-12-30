## Kinetic friction in the XZ plane. Positive yaw turns +Z toward +X.
## SI, radians. The caller supplies unilateral normal loads and moving shape.
import std/math

type
  SlideState* = object
    x*,z*,vx*,vz*,yaw*,momentum*:float64  ## COM and total angular momentum about it
  SlideShape* = object
    kg*,inertia*,internal*:float64  ## Iyy and local angular momentum of articulation
  SlipPatch* = object
    x*,z*,vx*,vz*:float64  ## local lever from COM and surface velocity relative to COM
    normal*,grip*:float64
  Drag* = object
    fx*,fz*,torque*,watts*:float64  ## positive watts = heat

func spin*(s:SlideState,b:SlideShape):float64 =
  if not (b.kg>0 and b.inertia>0 and b.kg+b.inertia<Inf and abs(b.internal)<Inf):
    raise newException(ValueError,"Invalid sliding mass or inertia")
  (s.momentum-b.internal)/b.inertia

func friction*(s:SlideState,b:SlideShape,p:SlipPatch):Drag =
  ## Evaluate every loaded patch against the same pre-step state.
  if not (p.normal>=0 and p.grip>=0 and p.normal+p.grip<Inf):
    raise newException(ValueError,"Invalid contact pressure or friction coefficient")
  let rate=s.spin(b)
  let c=cos(s.yaw)
  let h=sin(s.yaw)
  let x=c*p.x+h*p.z
  let z=c*p.z-h*p.x
  let u=s.vx+rate*z+c*p.vx+h*p.vz
  let v=s.vz-rate*x+c*p.vz-h*p.vx
  let slip=hypot(u,v)
  if not (slip<Inf):raise newException(ValueError,"Nonfinite contact speed")
  if slip<=1e-9:return
  let force=p.grip*p.normal
  result.fx= -force*u/slip
  result.fz= -force*v/slip
  result.torque=z*result.fx-x*result.fz
  result.watts=force*slip

func add*(a:var Drag,b:Drag) =
  a.fx+=b.fx
  a.fz+=b.fz
  a.torque+=b.torque
  a.watts+=b.watts

func advance*(s:var SlideState,b:SlideShape,f:Drag,dt:float64) =
  ## Mid-interval inertia and shape momentum. Zero force preserves both momenta.
  if not (dt>0 and dt<Inf):raise newException(ValueError,"Invalid skid interval")
  let rate=s.spin(b)
  let dx=f.fx*dt/b.kg
  let dz=f.fz*dt/b.kg
  s.x+=(s.vx+0.5*dx)*dt
  s.z+=(s.vz+0.5*dz)*dt
  s.yaw+=(rate+0.5*f.torque*dt/b.inertia)*dt
  s.vx+=dx
  s.vz+=dz
  s.momentum+=f.torque*dt
