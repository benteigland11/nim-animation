## Cartesian frame at the proximal pivot. +X forward, +Y upward, +Z out
## of the plane. Rotations from hanging toward +X, second angle relative.
import std/math

type
  PairVector* = array[2,float64]
  RodPair* = object
    length,mass:PairVector
    gravity:float64
  PairSystem* = object
    aa*,ab*,bb*:float64  ## symmetric inertia (kg m²)
    bias*:PairVector     ## velocity and gravitational moments (N m)

func rods*(length,mass:PairVector,gravity=9.81):RodPair =
  ## Positive rod lengths (m), uniform masses (kg), gravity (m/s², >= 0).
  for i in 0..1:
    if not (length[i]>0 and mass[i]>0 and length[i]+mass[i]<Inf):
      raise newException(ValueError,"Invalid rod")
  if not (gravity>=0 and gravity<Inf):raise newException(ValueError,"Invalid gravity")
  RodPair(length:length,mass:mass,gravity:gravity)

func equations*(p:RodPair,q,v:PairVector):PairSystem =
  ## M(q) q'' + bias(q,v) = tau. Angles in radians, rates in rad/s.
  let a=p.length[0]
  let b=p.length[1]
  let m=p.mass[0]
  let n=p.mass[1]
  let c=0.5*n*a*b
  let h=c*sin(q[1])
  result.bb=n*b*b/3
  result.ab=result.bb+c*cos(q[1])
  result.aa=(m/3+n)*a*a+result.bb+2*c*cos(q[1])
  let distal=0.5*n*b*p.gravity*sin(q[0]+q[1])
  result.bias=[(0.5*m+n)*a*p.gravity*sin(q[0])+distal-h*v[1]*(2*v[0]+v[1]),
               distal+h*v[0]*v[0]]

func efforts*(s:PairSystem,accel:PairVector):PairVector =
  ## Required moments (N m) for given angular accelerations (rad/s²).
  [s.aa*accel[0]+s.ab*accel[1]+s.bias[0],s.ab*accel[0]+s.bb*accel[1]+s.bias[1]]

func acceleration*(s:PairSystem,torque:PairVector):PairVector =
  ## Solve for angular acceleration (rad/s²) under finite moments (N m).
  let det=s.aa*s.bb-s.ab*s.ab
  let a=torque[0]-s.bias[0]
  let b=torque[1]-s.bias[1]
  if not (det>0 and det+abs(a)+abs(b)<Inf):raise newException(ValueError,"Invalid joint system")
  [(s.bb*a-s.ab*b)/det,(s.aa*b-s.ab*a)/det]

func tip*(p:RodPair,q:PairVector):PairVector =
  ## Endpoint in metres for angles in radians.
  [p.length[0]*sin(q[0])+p.length[1]*sin(q[0]+q[1]),
   -p.length[0]*cos(q[0])-p.length[1]*cos(q[0]+q[1])]

func tipMoment*(p:RodPair,q,force:PairVector):PairVector =
  ## Jacobian transpose times Cartesian force (N), yielding N m.
  let distal=p.length[1]*(cos(q[0]+q[1])*force[0]+sin(q[0]+q[1])*force[1])
  [distal+p.length[0]*(cos(q[0])*force[0]+sin(q[0])*force[1]),distal]

func energy*(p:RodPair,q,v:PairVector):float64 =
  ## Joules relative to the hanging equilibrium, for rad and rad/s.
  let s=p.equations(q,v)
  0.5*(s.aa*v[0]*v[0]+2*s.ab*v[0]*v[1]+s.bb*v[1]*v[1])+
    p.gravity*((p.mass[0]/2+p.mass[1])*p.length[0]*(1-cos(q[0]))+
      p.mass[1]*p.length[1]/2*(1-cos(q[0]+q[1])))
