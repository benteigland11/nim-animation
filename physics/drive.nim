## One car on four real tyres. Build with physics/build.sh. drive PLAN.json TAKE.json
## nim-physics has the tyres, springs, anti-roll bars and steering geometry. This adds
## a driver, who can only turn the wheel and press the pedals.
import std/[os, json, jsonutils, math]
import nim_physics
import ./drive_protocol

const sourceRevision {.strdefine.} = ""
static: doAssert sourceRevision.len == 40, "Use physics/build.sh to pin a git revision"
type F = float64

func v(p: XYZ): Vec3[F] = vec3(p[0].F, p[1].F, p[2].F)
func wrapped(a: F): F = arctan2(sin(a), cos(a))

proc simulate(p: DrivePlan): seq[float32] =
  const g = 9.81
  var cfg = defaultSolverConfig[F]()
  cfg.gravity = vec3(0.0, -g, 0.0)
  cfg.substeps = 2
  var w = initWorld[F](cfg)
  discard w.createBody(defaultBodyDef[F](boxShape(vec3(500.0, 1.0, 500.0)), btStatic, pos = vec3(0.0, -1.0, 0.0)))
  let m = p.mass.F
  let r = p.radius.F
  let corner = m*g/4
  # A corner carries a quarter of the car on a spring of the frequency asked for.
  let k = m/4*pow(2*PI*p.spring.F, 2)
  let damp = 2*p.damping.F*sqrt(k*m/4)
  let sag = corner/k
  let rest = sag+0.16 # The body clears the road by a third of a wheel, and must not ride on it.
  var tyre = sportTire[F]()
  tyre.fz0 = corner
  tyre.r0 = r
  tyre.pDx1 = p.grip.F
  tyre.pDy1 = p.grip.F*0.97
  # On dry asphalt a locked or spinning tyre keeps about four fifths of its best grip.
  tyre.pCx1 = 1.41
  # nim-physics settles a parked car with a damping force on top of friction, faded out by
  # `vDamp` metres a second. It has no limit, so wheels spinning at walking pace would grip
  # several times harder than rubber can. Keep it to a car that has really stopped.
  tyre.vDamp = 0.01
  let car = w.makeFourWheelVehicle(vec3(0.0, p.middle.F, 0.0), mass = m, kSusp = k, cSusp = damp, arbK = k*0.5,
    tireF = tyre, tireR = tyre, wheelInertia = 0.006*m*r*r, wheelbase = p.wheelbase.F, trackWidth = p.track.F,
    wheelRadius = r, restLength = rest, minLength = 0.05, hardpointY = rest-sag+r-p.middle.F,
    chassisHalfExtents = vec3(p.size[2].F/2, min(p.size[1].F/2, p.middle.F-0.3*r), p.size[0].F/2), awd = p.allWheels)
  template machine: untyped = w.vehicleSystem.vehicles[int(car)]
  for i in 0..3: machine.wheels[i].bumpStopK = k*6
  let body = machine.chassis
  let up = vec3(0.0, 1.0, 0.0)
  # Heading 0 is +Z here and +X there.
  discard w.setBodyRot(body, quatFromAxisAngle(up, degToRad(p.heading.F-90)))
  let id = int(w.arena.denseIndex(body))
  w.arena.sims[id].pos = v(p.at)+vec3(0.0, p.middle.F, 0.0)
  w.arena.states[id].linVel = v(p.velocity)
  w.arena.states[id].angVel = vec3(0.0, degToRad(p.whirl.F), 0.0)
  # It has been on the road all along: the tyres are turning with it.
  let quarter = quatFromAxisAngle(up, PI/2)
  let dt = 1/p.hz.F
  var steer = 0.0
  proc nose(): Vec3[F] = rotate(w.arena.sims[id].rot, vec3(1.0, 0.0, 0.0))
  for i in 0..3: machine.states[i].omega = dot(v(p.velocity), nose())/r
  for s in 0..int(p.seconds*p.hz.float32):
    let t = s.F*dt
    let at = w.arena.sims[id].pos
    let q = w.arena.sims[id].rot
    let vel = w.arena.states[id].linVel
    let spin = w.arena.states[id].angVel
    let ahead = nose()
    if s mod p.every == 0:
      let foot = at-rotate(q, vec3(0.0, p.middle.F, 0.0))
      let face = q*quarter
      for x in [foot.x, foot.y, foot.z, face.x, face.y, face.z, face.w, vel.x, vel.y, vel.z, radToDeg(spin.y), radToDeg(steer)]:
        result.add x.float32
      for i in 0..3:
        let wheel = machine.states[i]
        var along, across = 0.0
        if wheel.inContact:
          let turned = quatFromAxisAngle(up, wheel.steerAngle)
          let fwd = normalize(rotate(turned, vec3(ahead.x, 0.0, ahead.z)))
          let patch = vel+cross(spin, wheel.contactPoint-at)
          along = wheel.omega*r-dot(patch, fwd)
          across = dot(patch, cross(fwd, up))
        for x in [wheel.spinAngle, along, across, wheel.normalLoad]: result.add x.float32
    # Eyes: where he wants to be, on the line between two aims.
    var goal = v(p.aims[^1].at)
    if t < p.aims[0].t.F: goal = v(p.aims[0].at)
    else:
      for i in 1..p.aims.high:
        if t < p.aims[i].t.F:
          let u = (t-p.aims[i-1].t.F)/(p.aims[i].t.F-p.aims[i-1].t.F)
          goal = v(p.aims[i-1].at)*(1-u)+v(p.aims[i].at)*u
          break
    var pedal = p.pedals[0]
    for x in p.pedals:
      if x.t.F <= t: pedal = x
    # Hands: turn towards it, ease off as the nose comes round.
    let off = wrapped(arctan2(goal.x-at.x, goal.z-at.z)-arctan2(ahead.x, ahead.z))
    let lock = degToRad(p.lock.F)
    # In reverse the wheels steer the other end, so he turns them the other way.
    let gear = if pedal.throttle < 0: -1.0 else: 1.0
    let want = clamp((1.3*off-0.22*spin.y)*gear, -lock, lock)
    let turn = degToRad(p.hands.F)*dt
    steer += clamp(want-steer, -turn, turn)
    # Right foot: each axle gets what its own tyres will take under the weight they carry
    # now, and as much wheelspin as he likes. The engine cannot give more than it has.
    let pace = dot(vel, ahead)*gear
    let aim = max(pace, 0.0)+max(pedal.burn.F, 0.12*abs(pace)+0.5)
    var asks: array[2, F]
    var fastest = 0.0
    for a in 0..1:
      if a == 0 and (not p.allWheels or pedal.swing > 0): continue
      let rim = max(machine.states[a*2].omega*gear, machine.states[a*2+1].omega*gear)*r
      let load = machine.states[a*2].normalLoad+machine.states[a*2+1].normalLoad
      fastest = max(fastest, abs(rim))
      asks[a] = max(0.0, p.grip.F*max(load, corner*0.5)*r*(0.9+0.35*(aim-rim)))
    let asked = asks[0]+asks[1]
    let most = p.power.F/max(fastest/r, 4.0)
    for a in 0..1: machine.axles[a].driveRatio = if asked > 0: asks[a]/asked else: 0.5
    var c = machine.controls
    c.maxDriveTorque = most
    c.throttle = pedal.throttle.F*min(1.0, asked/most)
    c.maxBrakeTorque = 1.3*p.grip.F*m*g*r
    c.maxHandbrakeTorque = c.maxBrakeTorque
    # A donut: hold the nose, spin the back tyres, and the tail goes round it.
    let held = pedal.swing > 0
    machine.axles[0].brakeRatio = if held: 1.0 else: 0.6
    machine.axles[1].brakeRatio = if held: 0.0 else: 0.4
    c.brake = if held: pedal.swing.F else: pedal.brake.F
    c.handbrake = pedal.hand.F
    c.steerAngle = steer
    w.setVehicleControls(car, c)
    w.step(dt)

if paramCount() != 2: quit "drive PLAN.json TAKE.json"
let text = readFile(paramStr(1))
var plan: DrivePlan
plan.fromJson(parseJson(text))
plan.check
var take = DriveTake(version: driveVersion, revision: sourceRevision, plan: fingerprint(text), rows: plan.simulate)
for x in take.rows: doAssert x.valid, "The car left the world"
writeFile(paramStr(2), $toJson(take))
