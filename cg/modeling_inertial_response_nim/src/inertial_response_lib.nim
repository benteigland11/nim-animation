## One axis of a spring in a translating Cartesian frame. The origin is
## the moving mount. Sample the same fixed axis for all three positions.
type InertialSpring* = object
  elastic,viscous:float32

func inertialSpring*(mass,stiffness,damping:float32):InertialSpring =
  ## Positive kg and N/m, nonnegative N s/m.
  if not (mass>0 and mass<Inf and stiffness>0 and stiffness<Inf and
          damping>=0 and damping<Inf and stiffness/mass<Inf and damping/mass<Inf):
    raise newException(ValueError,"Invalid spring parameters")
  InertialSpring(elastic:stiffness/mass,viscous:damping/mass)

func relativeSpeed*(spring:InertialSpring,offset,speed,before,centre,after,
                    interval,step:float32):float32 =
  ## Relative metres and m/s, three mount positions in metres separated
  ## by interval seconds, and a positive integration step in seconds.
  if not (spring.elastic>0 and interval>0 and interval<Inf and step>0 and step<Inf):
    raise newException(ValueError,"Invalid spring or interval")
  let acceleration=((after-centre)-(centre-before))/(interval*interval)
  result=(speed-step*(spring.elastic*offset+acceleration))/
    (1+step*(spring.viscous+step*spring.elastic))
  if not (abs(result)<Inf):raise newException(ValueError,"Nonfinite spring state")
