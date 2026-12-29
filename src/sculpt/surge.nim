## A fixed-step longitudinal drive on a world-space guide. The guide takes
## distance, never time. All samples use the same ticks as the ice solve.

import ./water
export water

type
  Guide* = proc(distance: Metres): Course {.closure, noSideEffect.}
  RunningState* = object
    tick*: Tick
    distance*: Metres
    stoppedFor*: Seconds
    speedMps*, throttle*, thrustN*, waterDragN*, iceLoadN*: float32
    workJ*: float64  ## Cumulative work against ice, excluding water drag.
    contacts*: int   ## Unique direct contacts through this step.
  Throttle* = proc(t: Tick, state: RunningState): float32 {.closure,noSideEffect.}
  Motor* = object
    mass, thrust, drag, startSpeed: float32
    control: Throttle
  Journey* = ref object
    history: seq[RunningState]
    route: Guide
    delta: int64
  Drive* = object
    motor: Motor
    journey: Journey
    strength, crush: float32
    state: RunningState

func motor*(massKg, maxThrustN, dragAtOneMpsN, initialMps: float32, control: Throttle): Motor =
  if control == nil or massKg <= 0 or maxThrustN < 0 or dragAtOneMpsN < 0 or initialMps < 0:
    raise newException(ValueError,"Expected positive mass, nonnegative drive settings and a throttle")
  for v in [massKg,maxThrustN,dragAtOneMpsN,initialMps]:
    if not isFinite(v): raise newException(ValueError,"Nonfinite motor")
  Motor(mass:massKg,thrust:maxThrustN,drag:dragAtOneMpsN,startSpeed:initialMps,control:control)

func at*(journey: Journey,t: Tick): RunningState =
  ## Interpolate continuous motion between solver ticks. Loads and event counts
  ## are held until the next tick. Preroll uses the entry speed.
  if journey == nil or journey.history.len == 0:
    raise newException(ValueError,"Missing journey")
  let time = int64(t)
  if time < 0:
    result = journey.history[0]
    result.distance = metres(float32(float64(time)/48000*result.speedMps))
    result.contacts = 0
    result.iceLoadN = 0
    result.tick = t
    return
  let i = min(time div journey.delta,journey.history.high.int64).int
  result = journey.history[i]
  if i < journey.history.high:
    let f = (time mod journey.delta).float32/journey.delta.float32
    let next = journey.history[i+1]
    result.distance = result.distance+(next.distance-result.distance)*f
    result.speedMps += (next.speedMps-result.speedMps)*f
    result.workJ += (next.workJ-result.workJ)*f.float64
    result.tick = t

func states*(journey: Journey): lent seq[RunningState] =
  if journey == nil: raise newException(ValueError,"Missing journey")
  journey.history

func onRoute(j: Journey,d: Metres): Course =
  if j == nil: raise newException(ValueError,"Missing journey")
  let c = j.route(d)
  course(c.x,c.z,c.heading)

func position*(journey: Journey,t: Tick): Course =
  journey.onRoute(journey.at(t).distance)

func initDrive*(route: Guide, engine: Motor, strength: float32, compression: Metres, stepTicks:int): Drive =
  if route == nil or engine.control == nil or not (isFinite(strength) and strength >= 0 and
     compression.toFloat32 > 0 and isFinite(compression.toFloat32) and stepTicks in 1..48000):
    raise newException(ValueError,"Invalid guide, motor, resistance or interval")
  Drive(motor:engine,journey:Journey(route:route,delta:stepTicks),
        strength:strength,crush:compression.toFloat32,state:RunningState(speedMps:engine.startSpeed))

func path*(drive: Drive): Journey = drive.journey
func current*(drive: Drive): Course = drive.journey.onRoute(drive.state.distance)
func resistance*(drive: Drive, gap,area,thickness:float32): float32 =
  ## Linear ramp with integral strength (J/m³) times cell volume. Only
  ## material inside the forward compression band contributes.
  if drive.journey == nil or not (isFinite(gap) and isFinite(area) and isFinite(thickness) and area >= 0 and thickness >= 0):
    raise newException(ValueError,"Invalid drive or contact")
  if gap < 0 or gap > drive.crush: return 0
  2*drive.strength*area*thickness*(1-gap/drive.crush)/drive.crush

proc integrate*(drive: var Drive, tick: Tick, loadN:float32, contacts:int) =
  let engine = drive.motor
  let j = drive.journey
  if j == nil or int64(tick) != j.delta*j.history.len.int64 or contacts < drive.state.contacts or
      not (isFinite(loadN) and loadN >= 0):
    raise newException(ValueError,"Unexpected drive timestep or load")
  var p = drive.state
  p.tick = tick
  p.iceLoadN = loadN
  p.contacts = contacts
  p.waterDragN = engine.drag*p.speedMps*p.speedMps
  # The controller sees this tick's speed and load and the last commanded thrust.
  p.throttle = engine.control(tick,p)
  if not (p.throttle >= 0 and p.throttle <= 1):
    raise newException(ValueError,"Throttle must be in 0..1")
  p.thrustN = engine.thrust*p.throttle
  let dt = j.delta.float64/48000
  let v = p.speedMps.float64
  let dv = (p.thrustN.float64-loadN.float64-p.waterDragN.float64)*dt/engine.mass.float64
  # Forward only. If contact stops the hull within a step, integrate just
  # the moving fraction. A stopped hull can restart under sufficient thrust.
  let moving = if dv < -v: v / -dv else: 1.0
  let next = max(0.0,v+dv)
  let advance = 0.5*(v+next)*moving*dt
  let distance = p.distance.toFloat64+advance
  if not (isFinite(p.waterDragN) and isFinite(distance.float32) and isFinite(next.float32)):
    raise newException(ValueError,"Nonfinite drive state")
  j.history.add p
  drive.state = p
  drive.state.stoppedFor = if next == 0 and v == 0: p.stoppedFor + seconds(dt.float32) else: seconds(0)
  drive.state.workJ += advance*loadN.float64
  drive.state.speedMps = next.float32
  drive.state.distance = metres(distance.float32)
