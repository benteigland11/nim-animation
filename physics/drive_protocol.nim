## Private file contract between Sculpt and the car simulator. SI, Y up, xyzw rotations.
## A car faces +Z in Sculpt and +X in the solver. Only the simulator deals with that.
import ./[protocol, ragdoll_protocol]
export ragdoll_protocol.fingerprint
export protocol.XYZ, protocol.valid, protocol.requireRigid, protocol.revision

const driveVersion* = 1
type
  Aimed* = object
    ## Where the driver is looking at one instant. Straight lines between.
    t*: float32
    at*: XYZ
  Pedal* = object
    ## Held from `t` until the next one. Brake 0 to 1, throttle -1 to 1: under 0 is reverse.
    t*, throttle*, brake*, hand*: float32
    burn*: float32            ## Wheelspin the driver allows, metres a second.
    swing*: float32           ## Over 0: only the back wheels drive, and the fronts are held by this share of the brakes.
  DrivePlan* = object
    hz*, every*: int          ## Solver steps a second, and steps per saved row.
    seconds*: float32
    mass*, power*: float32    ## Kilograms, watts at the wheels.
    size*: XYZ                ## Body, metres: width, height, length.
    middle*: float32          ## Height of the centre of mass.
    wheelbase*, track*, radius*: float32
    grip*: float32            ## Peak tyre friction. Road 1, slicks near 2.
    spring*, damping*: float32 ## Suspension: cycles a second, and share of critical.
    lock*, hands*: float32    ## Most steering in degrees, and degrees a second of it.
    allWheels*: bool
    at*, velocity*: XYZ       ## The point on the road under its middle.
    heading*, whirl*: float32 ## Degrees, and degrees a second.
    aims*: seq[Aimed]
    pedals*: seq[Pedal]
  DriveTake* = object
    version*: int
    revision*, plan*: string
    rows*: seq[float32]       ## `rowWidth` numbers a row.

const
  wheelWidth* = 4             ## Turned, slip along, slip across, load. FL FR RL RR.
  rowWidth* = 3+4+3+1+1+4*wheelWidth ## Position, rotation, velocity, whirl, steer, wheels.

func check*(p: DrivePlan) =
  requireRigid(p.hz > 0 and p.every > 0 and p.hz mod p.every == 0 and p.seconds.valid and p.seconds > 0 and p.seconds < 120, "bad clock")
  for x in [p.mass, p.power, p.middle, p.wheelbase, p.track, p.radius, p.grip, p.spring, p.damping, p.lock, p.hands]:
    requireRigid(x.valid and x > 0, "a car needs positive sizes, grip and suspension")
  requireRigid(p.at.valid and p.velocity.valid and p.heading.valid and p.whirl.valid, "bad start")
  requireRigid(p.aims.len > 0 and p.pedals.len > 0, "nobody is driving")
  for i, a in p.aims: requireRigid(a.t.valid and a.at.valid and (i == 0 or a.t > p.aims[i-1].t), "aims out of order")
  for i, a in p.pedals: requireRigid(a.t.valid and a.throttle.valid and a.brake.valid and a.hand.valid and a.burn.valid and (i == 0 or a.t > p.pedals[i-1].t), "pedals out of order")
func rowsOf*(p: DrivePlan): int = int(p.seconds*p.hz.float32) div p.every+1
