## Unified Spatial-Temporal Airflow Force Bus (`sculpt/airflow`).
##
## Import: `import sculpt/airflow` (or via `import sculpt/compose`).
##
## Grammar (composable velocity fields in m/s shared by cloth, plumes, sparks, & props):
## - Sources: `ambientWind(vel, gustAmp, gustHz)`, `rotorDownwash(hubPos, radiusM, thrustMps, floorY, swirl)`,
##   `jetBlast(nozzlePos, dir, exitMps, coneDeg, rangeM)`, `vehicleWake(pos, vel, radiusM, strength)`,
##   `shockwavePulse(center, tStart, speedMps, peakMps, thicknessM)`
## - Bus: `newAirflowField(sources)`, `add(f, src)`, `sampleAirflow(f, pos, tSec) -> Vec3`
## - Adapters: `toWindFn(f) -> proc(pos: Vec3, tSec: float32): Vec3`,
##   `toDynamicsWind(f) -> proc(p: Point[Local], time: Tick): Direction[Local]` (direct `dynamics.WindFn`)
##
## Quick example:
##   import sculpt/airflow
##   var wind = newAirflowField([
##     ambientWind(vec3(2.0, 0.0, 0.5), gustAmp = 1.2, gustHz = 0.45),
##     rotorDownwash(vec3(0.0, 4.2, 0.0), radiusM = 5.4, thrustMps = 22.0, floorY = 0.0),
##   ])
##   let velAtCrew = wind.sampleAirflow(vec3(5.8, 1.2, 0.0), tSec = 2.0)
##   let fn = wind.toWindFn()              # generic (Vec3, float32) -> Vec3 wind callback
##   let clothWind = wind.toDynamicsWind() # pass directly to `dynamics.airflow(sys, clothWind)`
import std/math
import ./forms

type
  AirflowKind* = enum
    akAmbientWind
    akRotorDownwash
    akJetBlast
    akVehicleWake
    akShockwavePulse

  AirflowSource* = object
    kind*: AirflowKind
    pos*: Vec3       ## Source origin (hubPos, nozzlePos, vehicle pos, shock center)
    dir*: Vec3       ## Vector parameter (ambient vel, unit jet dir, vehicle vel)
    paramA*: float32 ## gustAmp | radiusM | exitMps | radiusM | tStart
    paramB*: float32 ## gustHz  | thrustMps | coneDeg | strength | speedMps
    paramC*: float32 ## 0       | floorY | rangeM | 0 | peakMps
    paramD*: float32 ## 0       | swirl  | 0 | 0 | thicknessM

  AirflowField* = object
    sources*: seq[AirflowSource]

func ambientWind*(vel: Vec3, gustAmp = 0.0'f32, gustHz = 0.4'f32): AirflowSource =
  ## Steady regional wind plus optional multi-harmonic spatial-temporal gusts (m/s).
  if not (isFinite(vel) and isFinite(gustAmp) and gustAmp >= 0'f32 and isFinite(gustHz) and gustHz >= 0'f32):
    raise newException(ValueError, "ambientWind requires finite vel and nonnegative gustAmp/gustHz")
  AirflowSource(
    kind: akAmbientWind,
    pos: vec3(0'f32, 0'f32, 0'f32),
    dir: vel,
    paramA: gustAmp,
    paramB: gustHz,
  )

func rotorDownwash*(hubPos: Vec3, radiusM: float32, thrustMps: float32,
                    floorY = 0.0'f32, swirl = 0.35'f32): AirflowSource =
  ## Helicopter/VTOL rotor slipstream: downward column under `hubPos` transitioning
  ## into an incompressible radial ground-effect outwash sheet along `y = floorY`,
  ## with rotational tangential swirl.
  if not (isFinite(hubPos) and isFinite(radiusM) and radiusM > 0'f32 and
          isFinite(thrustMps) and thrustMps >= 0'f32 and isFinite(floorY) and isFinite(swirl)):
    raise newException(ValueError, "rotorDownwash requires finite hubPos/floorY/swirl, radiusM > 0, thrustMps >= 0")
  AirflowSource(
    kind: akRotorDownwash,
    pos: hubPos,
    dir: vec3(0'f32, -1'f32, 0'f32),
    paramA: radiusM,
    paramB: thrustMps,
    paramC: floorY,
    paramD: swirl,
  )

func jetBlast*(nozzlePos, dir: Vec3, exitMps, coneDeg, rangeM: float32): AirflowSource =
  ## Conical high-speed exhaust plume expanding from `nozzlePos` along `dir`.
  if not (isFinite(nozzlePos) and isFinite(dir) and length(dir) > 1e-6'f32 and
          isFinite(exitMps) and exitMps >= 0'f32 and
          isFinite(coneDeg) and coneDeg > 0'f32 and coneDeg < 175'f32 and
          isFinite(rangeM) and rangeM > 0'f32):
    raise newException(ValueError, "jetBlast requires valid nozzlePos, non-zero dir, exitMps >= 0, 0 < coneDeg < 175, rangeM > 0")
  AirflowSource(
    kind: akJetBlast,
    pos: nozzlePos,
    dir: safeUnit(dir, vec3(0'f32, 0'f32, 1'f32)),
    paramA: exitMps,
    paramB: coneDeg,
    paramC: rangeM,
  )

func vehicleWake*(pos, vel: Vec3, radiusM, strength: float32): AirflowSource =
  ## Trailing aerodynamic slipstream & bow wave around a moving vehicle at `pos` with velocity `vel`.
  if not (isFinite(pos) and isFinite(vel) and isFinite(radiusM) and radiusM > 0'f32 and
          isFinite(strength) and strength >= 0'f32):
    raise newException(ValueError, "vehicleWake requires finite pos/vel, radiusM > 0, strength >= 0")
  AirflowSource(
    kind: akVehicleWake,
    pos: pos,
    dir: vel,
    paramA: radiusM,
    paramB: strength,
  )

func shockwavePulse*(center: Vec3, tStart, speedMps, peakMps, thicknessM: float32): AirflowSource =
  ## Spherical expanding pressure-wave pulse starting at `tStart` from `center`.
  if not (isFinite(center) and isFinite(tStart) and
          isFinite(speedMps) and speedMps > 0'f32 and
          isFinite(peakMps) and isFinite(thicknessM) and thicknessM > 0'f32):
    raise newException(ValueError, "shockwavePulse requires finite center/tStart/peakMps and positive speedMps/thicknessM")
  AirflowSource(
    kind: akShockwavePulse,
    pos: center,
    dir: vec3(0'f32, 0'f32, 0'f32),
    paramA: tStart,
    paramB: speedMps,
    paramC: peakMps,
    paramD: thicknessM,
  )

func newAirflowField*(sources: openArray[AirflowSource] = @[]): AirflowField =
  ## Construct a composable `AirflowField` from zero or more `AirflowSource`s.
  result.sources = @sources

proc add*(f: var AirflowField, s: AirflowSource) =
  ## Append an `AirflowSource` to `f`.
  f.sources.add s

func smooth01(a, b, x: float32): float32 {.inline, noSideEffect, raises: [].} =
  if b <= a:
    return (if x >= a: 1.0'f32 else: 0.0'f32)
  let t = clamp((x - a) / (b - a), 0.0'f32, 1.0'f32)
  t * t * (3.0'f32 - 2.0'f32 * t)

func sampleSource(s: AirflowSource, pos: Vec3, tSec: float32): Vec3 {.noSideEffect, raises: [].} =
  case s.kind
  of akAmbientWind:
    result = s.dir
    if s.paramA > 0'f32:
      let w = Turn * s.paramB * tSec
      let ph = dot(pos, vec3(0.19'f32, 0.07'f32, 0.23'f32))
      let wave = 0.60'f32 * sin(w + ph) +
                 0.28'f32 * sin(w * 2.13'f32 - ph * 1.4'f32 + 1.1'f32) +
                 0.12'f32 * cos(w * 3.67'f32 + ph * 0.7'f32)
      let mainDir = safeUnit(s.dir, vec3(1'f32, 0'f32, 0'f32))
      let sideDir = safeUnit(vec3(-mainDir[2], 0'f32, mainDir[0]), vec3(0'f32, 0'f32, 1'f32))
      let eddy = 0.22'f32 * sin(w * 1.47'f32 + ph * 1.8'f32)
      result = result + mainDir * (s.paramA * wave) + sideDir * (s.paramA * eddy)

  of akRotorDownwash:
    let R = max(0.25'f32, s.paramA)
    let thrust = s.paramB
    let floorY = s.paramC
    let swirl = s.paramD
    if thrust <= 0'f32: return vec3(0'f32, 0'f32, 0'f32)
    let h = pos[1] - floorY
    if h < -0.5'f32 or pos[1] > s.pos[1] + 0.8'f32 * R:
      return vec3(0'f32, 0'f32, 0'f32)
    let dx = pos[0] - s.pos[0]
    let dz = pos[2] - s.pos[2]
    let r = hypot(dx, dz)
    let radDir = if r > 1e-4'f32: vec3(dx / r, 0'f32, dz / r) else: vec3(0'f32, 0'f32, 0'f32)
    let tanDir = vec3(-radDir[2], 0'f32, radDir[0])
    let topFade = 1.0'f32 - smooth01(0.0'f32, 0.50'f32 * R, pos[1] - s.pos[1])
    let floorMask = smooth01(-0.20'f32, 0.02'f32, h)
    # 1. Downward slipstream column under rotor disk, turning smoothly near floorY
    let colEnv = exp(-pow(r / (0.95'f32 * R), 2.4'f32))
    let turnH = max(0.25'f32, min(0.55'f32 * R, max(0.30'f32, 0.35'f32 * max(0.3'f32, s.pos[1] - floorY))))
    let vy = -thrust * colEnv * topFade * smooth01(-0.02'f32, turnH, h)
    # 2. Radial ground-effect wall-jet outwash sheet along y = floorY
    let groundBand = exp(-pow(max(0'f32, h) / max(0.45'f32, 0.42'f32 * R), 1.6'f32)) * floorMask
    let rNorm = r / R
    let radProfile = (rNorm / (0.42'f32 + rNorm)) /
                     (1.0'f32 + pow(max(0'f32, rNorm - 0.65'f32) / 1.65'f32, 1.45'f32))
    let bladeRipple = 1.0'f32 + 0.06'f32 * sin(tSec * 28.0'f32 - r * 1.4'f32)
    let vRad = thrust * 0.92'f32 * groundBand * radProfile * topFade * bladeRipple
    # 3. Rotational tangential swirl
    let vSwirl = thrust * swirl * (colEnv * 0.60'f32 + groundBand * radProfile * 0.40'f32) *
                 topFade * smooth01(0.0'f32, 0.25'f32 * R, r)
    result = vec3(0'f32, vy, 0'f32) + radDir * vRad + tanDir * vSwirl

  of akJetBlast:
    let exitMps = s.paramA
    let coneDeg = s.paramB
    let rangeM = s.paramC
    if exitMps <= 0'f32 or rangeM <= 0'f32: return vec3(0'f32, 0'f32, 0'f32)
    let axis = safeUnit(s.dir, vec3(0'f32, 0'f32, 1'f32))
    let rel = pos - s.pos
    let axial = dot(rel, axis)
    if axial < -0.15'f32 or axial > rangeM * 1.25'f32:
      return vec3(0'f32, 0'f32, 0'f32)
    let perp = rel - axis * axial
    let rPerp = length(perp)
    let halfRad = degToRad(clamp(coneDeg, 1.0'f32, 85.0'f32)) * 0.5'f32
    let coneR = max(0.12'f32, 0.15'f32 + max(0'f32, axial) * tan(halfRad))
    let radW = exp(-pow(rPerp / coneR, 2.0'f32))
    let axialDecay = smooth01(-0.10'f32, 0.08'f32, axial) *
                     (1.0'f32 - smooth01(rangeM * 0.65'f32, rangeM * 1.20'f32, axial)) /
                     (1.0'f32 + max(0'f32, axial) / max(0.5'f32, rangeM * 0.35'f32))
    let perpDir = if rPerp > 1e-5'f32: perp * (1.0'f32 / rPerp) else: vec3(0'f32, 0'f32, 0'f32)
    let outDir = safeUnit(axis + perpDir * (tan(halfRad) * min(1.0'f32, rPerp / coneR) * 0.45'f32), axis)
    result = outDir * (exitMps * radW * axialDecay)

  of akVehicleWake:
    let speed = length(s.dir)
    let radiusM = s.paramA
    let strength = s.paramB
    if speed < 1e-4'f32 or radiusM <= 0'f32 or strength <= 0'f32:
      return vec3(0'f32, 0'f32, 0'f32)
    let fwd = s.dir * (1.0'f32 / speed)
    let rel = pos - s.pos
    let behind = -dot(rel, fwd)
    let perp = rel + fwd * behind
    let rPerp = length(perp)
    let wakeR = radiusM * (1.0'f32 + 0.18'f32 * max(0'f32, behind) / max(0.25'f32, radiusM))
    let axialW = smooth01(-radiusM, 0.25'f32 * radiusM, behind) *
                 exp(-max(0'f32, behind) / max(0.5'f32, radiusM * 3.5'f32))
    let radW = exp(-pow(rPerp / max(0.1'f32, wakeR), 2.0'f32))
    let draft = s.dir * (strength * axialW * radW)
    let bowWave =
      if behind < radiusM and rPerp > 1e-4'f32:
        (perp * (1.0'f32 / rPerp)) * (speed * strength * 0.25'f32 * exp(-pow(behind / radiusM, 2.0'f32)) * radW)
      else:
        vec3(0'f32, 0'f32, 0'f32)
    result = draft + bowWave

  of akShockwavePulse:
    let dt = tSec - s.paramA
    if dt < 0'f32: return vec3(0'f32, 0'f32, 0'f32)
    let rFront = s.paramB * dt
    let peakMps = s.paramC
    let thick = max(0.05'f32, s.paramD)
    let rel = pos - s.pos
    let dist = length(rel)
    if dist < 1e-4'f32: return vec3(0'f32, 0'f32, 0'f32)
    let delta = dist - rFront
    let env = exp(-pow(delta / (0.5'f32 * thick), 2.0'f32))
    let atten = 1.0'f32 / (1.0'f32 + rFront / max(1.0'f32, thick * 4.0'f32))
    result = (rel * (1.0'f32 / dist)) * (peakMps * env * atten)

func sampleAirflow*(f: AirflowField, pos: Vec3, tSec: float32): Vec3 {.noSideEffect, raises: [].} =
  ## Evaluate total airflow velocity (m/s) at world position `pos` and time `tSec`.
  if not (isFinite(pos) and isFinite(tSec)):
    return vec3(0'f32, 0'f32, 0'f32)
  result = vec3(0'f32, 0'f32, 0'f32)
  for s in f.sources:
    let v = sampleSource(s, pos, tSec)
    if isFinite(v):
      result = result + v

proc toWindFn*(f: AirflowField): proc(pos: Vec3, tSec: float32): Vec3 {.closure, noSideEffect.} =
  ## Adapter returning a `(pos: Vec3, tSec: float32) -> Vec3` closure for plumes, sparks, and custom sims.
  let captured = f
  result = proc(pos: Vec3, tSec: float32): Vec3 {.closure, noSideEffect.} =
    sampleAirflow(captured, pos, tSec)

proc toDynamicsWind*(f: AirflowField): proc(p: Point[Local], time: Tick): Direction[Local] {.closure, noSideEffect.} =
  ## Direct adapter matching `dynamics.WindFn` (`proc(p: Point[Local], time: Tick): Direction[Local]`)
  ## so cloth simulations (`dynamics.airflow(sys, wind.toDynamicsWind())`) share the exact world wind bus.
  let captured = f
  result = proc(p: Point[Local], time: Tick): Direction[Local] {.closure, noSideEffect.} =
    let tSec = float32(int64(time)) / 48000.0'f32
    Direction[Local](sampleAirflow(captured, p.rawVec3, tSec))
