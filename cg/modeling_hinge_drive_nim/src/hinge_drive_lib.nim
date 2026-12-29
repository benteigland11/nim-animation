## Bounded torsional actuator in SI units. Origin at the pivot. +X is the
## hinge axis, +Y is the zero direction, positive rotation moves +Y toward +Z.
import std/math

type
  HingeDrive* = object
    inertia*:float32             ## Effective moment of inertia, kg m² (>0).
    stiffness*,damping*:float32  ## N m/rad and N m s/rad, both nonnegative.
    lower*,upper*:float32        ## End stops, in radians, lower < upper.
  HingeState* = object
    angle*,speed*:float32        ## rad, rad/s

func finite(x:float32):bool = classify(x) notin {fcNan,fcInf,fcNegInf}

func hingeDrive*(inertia,stiffness,damping,lower,upper:float32):HingeDrive =
  for x in [inertia,stiffness,damping,lower,upper]:
    if not finite(x): raise newException(ValueError,"Nonfinite hinge parameter")
  if inertia<=0 or stiffness<0 or damping<0 or lower>=upper:
    raise newException(ValueError,"Invalid inertia, gains or stop interval")
  HingeDrive(inertia:inertia,stiffness:stiffness,damping:damping,lower:lower,upper:upper)

func motorTorque*(drive:HingeDrive,state:HingeState,target:float32):float32 =
  ## Signed restoring torque in N m, including viscous damping.
  drive.stiffness*(clamp(target,drive.lower,drive.upper)-state.angle)-drive.damping*state.speed

func advanceHinge*(drive:HingeDrive,state:HingeState,target,seconds:float32,
                   load=0'f32):HingeState =
  ## Backward Euler with constant external load in N m, followed by an
  ## inelastic stop. Target in radians and time in seconds (>0).
  if not (finite(seconds) and seconds>0 and finite(target) and finite(load) and
      finite(state.angle) and finite(state.speed) and drive.inertia>0):
    raise newException(ValueError,"Invalid hinge state or step")
  let dt=seconds
  let error=clamp(target,drive.lower,drive.upper)-state.angle
  result.speed=(drive.inertia*state.speed+dt*(drive.stiffness*error+load))/
    (drive.inertia+dt*(drive.damping+dt*drive.stiffness))
  let angle=state.angle+result.speed*dt
  result.angle=clamp(angle,drive.lower,drive.upper)
  if (angle>=drive.upper and result.speed>0) or (angle<=drive.lower and result.speed<0):
    result.speed=0
