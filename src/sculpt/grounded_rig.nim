## Heavy-Weight Grounding Engine (`sculpt/grounded_rig`).
##
## Import: `import sculpt/grounded_rig` (or via `import sculpt/compose`).
## Solves exact `GroundStop` seating (< 0.5 mm hover), horizontal `SupportPin` foot locking,
## `LoadTransfer` sway, damped gravity-sag, and `groundedContactEvents` for `cladPoseTable`.
##
## Grammar (`groundedRig:` -> returns `GroundedRigPlan`):
## - `floorY = 0.0` (or `floorY 0.0`), `approach proc(t: Tick): Vec3 = ...` or `approach(t): vec3(...)`
## - `wheel "name", radius = ..., width = ..., activeFrom = Tick(0), activeUntil = ...`
## - `tread "name", size = vec3(...), activeFrom = ..., activeUntil = ...`
## - `sole "name", size = vec3(...), activeFrom = ..., activeUntil = ...`
## - `pin "name", localAnchor = vec3(0,0,0), pinStart = ..., pinEnd = ..., blendTicks = 4800`
## - `sway <LoadTransfer>, blendInStart = ..., blendInEnd = ..., blendOutStart = ..., blendOutEnd = ..., gain = 1.0`
## - `weightHit "name", <tick>, sagMeters = 0.06, pitchNodDeg = 2.5, freqHz = 2.6, damping = 0.55, impulse = 1.0, supportPart = "..."`
## - `raw:` (`gp: var GroundedRigPlan` in scope)
##
## Quick example:
##   import sculpt/grounded_rig
##   let gp = groundedRig:
##     floorY = 0.0'f32
##     sole "foot.R", activeFrom = Tick(0), activeUntil = Tick(96000)
##     pin "foot.R", pinStart = Tick(24000), pinEnd = Tick(72000)
##     weightHit "plant_r", Tick(24000), sagMeters = 0.05'f32, impulse = 1.2'f32, supportPart = "foot.R"
##   # Sample: let g = solveGroundedPose(gp, recipe, take, tick)
import std/[macros, math]
import ./[forms, rigid, landinggear]
from ./surface import smoothstep

export forms, rigid, landinggear

type
  SupportKind* = enum
    skWheel
    skTread
    skSole

  SupportContact* = object
    partName*: string
    kind*: SupportKind
    size*: Vec3
    radius*, width*: float32
    activeFrom*, activeUntil*: Tick

  SupportPin* = object
    partName*: string
    localAnchor*: Vec3
    pinStart*, pinEnd*: Tick
    blendTicks*: int64

  WeightEvent* = object
    name*: string
    tick*: Tick
    sagMeters*: float32
    pitchNodDeg*: float32
    freqHz*, damping*: float32
    impulse*: float32
    supportPart*: string

  SwaySpec* = object
    enabled*: bool
    transfer*: LoadTransfer
    blendInStart*, blendInEnd*, blendOutStart*, blendOutEnd*: Tick
    gain*: float32

  GroundedRigPlan* = object
    floorY*: float32
    approachPath*: proc(t: Tick): Vec3 {.closure.}
    supports*: seq[SupportContact]
    pins*: seq[SupportPin]
    sways*: seq[SwaySpec]
    weightEvents*: seq[WeightEvent]

  ContactEventSample* = object
    name*: string
    tick*: Tick
    worldPos*: Vec3
    impulse*: float32

  GroundedSample* = object
    poses*: seq[Pose]
    rootOffset*: Vec3
    groundStop*: GroundStop
    lowestSupportY*: float32
    comWorld*: Vec3
    chassisSagM*: float32
    chassisPitchNodRad*: float32
    activeSupport*: string

# ---------------------------------------------------------------------------
# Plain Typed Builders
# ---------------------------------------------------------------------------
func initGroundedRig*(floorY = 0'f32): GroundedRigPlan =
  if not isFinite(floorY):
    raise newException(ValueError, "initGroundedRig: non-finite floorY")
  GroundedRigPlan(floorY: floorY)

func addWheelSupport*(gp: var GroundedRigPlan, partName: string,
                      radius, width: float32,
                      activeFrom = Tick(0), activeUntil = Tick(high(int64))) =
  if partName.len == 0 or not isFinite(radius) or not isFinite(width) or radius <= 0'f32 or width <= 0'f32:
    raise newException(ValueError, "addWheelSupport: invalid part or wheel dimensions")
  if int64(activeUntil) < int64(activeFrom):
    raise newException(ValueError, "addWheelSupport: activeUntil < activeFrom")
  gp.supports.add SupportContact(
    partName: partName, kind: skWheel, size: vec3(0, 0, 0),
    radius: radius, width: width,
    activeFrom: activeFrom, activeUntil: activeUntil)

func addTreadSupport*(gp: var GroundedRigPlan, partName: string,
                      size = vec3(0, 0, 0),
                      activeFrom = Tick(0), activeUntil = Tick(high(int64))) =
  if partName.len == 0 or not isFinite(size):
    raise newException(ValueError, "addTreadSupport: invalid part or size")
  if int64(activeUntil) < int64(activeFrom):
    raise newException(ValueError, "addTreadSupport: activeUntil < activeFrom")
  gp.supports.add SupportContact(
    partName: partName, kind: skTread, size: size,
    radius: 0'f32, width: 0'f32,
    activeFrom: activeFrom, activeUntil: activeUntil)

func addSoleSupport*(gp: var GroundedRigPlan, partName: string,
                     size = vec3(0, 0, 0),
                     activeFrom = Tick(0), activeUntil = Tick(high(int64))) =
  if partName.len == 0 or not isFinite(size):
    raise newException(ValueError, "addSoleSupport: invalid part or size")
  if int64(activeUntil) < int64(activeFrom):
    raise newException(ValueError, "addSoleSupport: activeUntil < activeFrom")
  gp.supports.add SupportContact(
    partName: partName, kind: skSole, size: size,
    radius: 0'f32, width: 0'f32,
    activeFrom: activeFrom, activeUntil: activeUntil)

func addSupportPin*(gp: var GroundedRigPlan, partName: string,
                    localAnchor = vec3(0, 0, 0),
                    pinStart = Tick(0), pinEnd = Tick(high(int64)),
                    blendTicks = 4800'i64) =
  if partName.len == 0 or not isFinite(localAnchor):
    raise newException(ValueError, "addSupportPin: invalid part or anchor")
  if int64(pinEnd) < int64(pinStart):
    raise newException(ValueError, "addSupportPin: pinEnd < pinStart")
  if blendTicks < 0'i64:
    raise newException(ValueError, "addSupportPin: negative blendTicks")
  gp.pins.add SupportPin(
    partName: partName, localAnchor: localAnchor,
    pinStart: pinStart, pinEnd: pinEnd, blendTicks: blendTicks)

func addSway*(gp: var GroundedRigPlan, spec: SwaySpec) =
  if not isFinite(spec.gain):
    raise newException(ValueError, "addSway: non-finite gain")
  gp.sways.add spec

func addSway*(gp: var GroundedRigPlan, transfer: LoadTransfer,
              blendInStart = Tick(0), blendInEnd = Tick(0),
              blendOutStart = Tick(high(int64)), blendOutEnd = Tick(high(int64)),
              gain = 1.0'f32, enabled = true) =
  if not isFinite(gain):
    raise newException(ValueError, "addSway: non-finite gain")
  gp.sways.add SwaySpec(
    enabled: enabled, transfer: transfer,
    blendInStart: blendInStart, blendInEnd: blendInEnd,
    blendOutStart: blendOutStart, blendOutEnd: blendOutEnd,
    gain: gain)

func addWeightEvent*(gp: var GroundedRigPlan, name: string, tick: Tick,
                     sagMeters = 0.06'f32, pitchNodDeg = 2.5'f32,
                     freqHz = 2.6'f32, damping = 0.55'f32,
                     impulse = 1.0'f32, supportPart = "") =
  if name.len == 0:
    raise newException(ValueError, "addWeightEvent: name cannot be empty")
  if not isFinite(sagMeters) or not isFinite(pitchNodDeg) or
     not isFinite(freqHz) or freqHz <= 0'f32 or
     not isFinite(damping) or damping <= 0'f32 or
     not isFinite(impulse) or impulse < 0'f32:
    raise newException(ValueError, "addWeightEvent: invalid dynamic parameters for " & name)
  gp.weightEvents.add WeightEvent(
    name: name, tick: tick, sagMeters: sagMeters, pitchNodDeg: pitchNodDeg,
    freqHz: freqHz, damping: damping, impulse: impulse, supportPart: supportPart)

func setApproach*(gp: var GroundedRigPlan, path: proc(t: Tick): Vec3 {.closure.}) =
  gp.approachPath = path

# ---------------------------------------------------------------------------
# Internal Helpers
# ---------------------------------------------------------------------------
func worldAnchor(p: Pose, localPt: Vec3): Vec3 {.inline.} =
  apply(p, localPoint(localPt[0], localPt[1], localPt[2])).rawVec3

func swayWeightAt(s: SwaySpec, t: Tick): float32 =
  if not s.enabled or s.gain == 0'f32:
    return 0'f32
  let ti = int64(t)
  let wIn =
    if int64(s.blendInEnd) > int64(s.blendInStart):
      let u = clamp((ti - int64(s.blendInStart)).float64 /
                    (int64(s.blendInEnd) - int64(s.blendInStart)).float64, 0.0, 1.0)
      smoothstep(0'f32, 1'f32, u.float32)
    else:
      if ti >= int64(s.blendInStart): 1'f32 else: 0'f32
  let wOut =
    if int64(s.blendOutEnd) > int64(s.blendOutStart):
      let u = clamp((ti - int64(s.blendOutStart)).float64 /
                    (int64(s.blendOutEnd) - int64(s.blendOutStart)).float64, 0.0, 1.0)
      1'f32 - smoothstep(0'f32, 1'f32, u.float32)
    elif int64(s.blendOutStart) == high(int64) or int64(s.blendOutEnd) == high(int64):
      1'f32
    else:
      if ti <= int64(s.blendOutEnd): 1'f32 else: 0'f32
  wIn * wOut * s.gain

func swayOffsetAt(gp: GroundedRigPlan, t: Tick): Vec3 =
  result = vec3(0, 0, 0)
  for sw in gp.sways:
    let w = swayWeightAt(sw, t)
    if w != 0'f32:
      let tr = transferAt(sw.transfer, t)
      result = result + vec3(tr.centre[0] * w, 0'f32, tr.centre[2] * w)

proc approachOffsetAt(gp: GroundedRigPlan, t: Tick): Vec3 =
  if gp.approachPath != nil:
    let v = gp.approachPath(t)
    if not isFinite(v):
      raise newException(ValueError, "solveGroundedPose: approachPath returned non-finite Vec3")
    return v
  vec3(0, 0, 0)

func evalGroundStop(gp: GroundedRigPlan, recipe: Recipe, poses: openArray[Pose], t: Tick): GroundStop =
  let ti = int64(t)
  for sc in gp.supports:
    if ti < int64(sc.activeFrom) or ti > int64(sc.activeUntil):
      continue
    let idx = recipe.partIndex(sc.partName)
    let p = poses[idx]
    case sc.kind
    of skWheel:
      result.treadStop(sc.partName, p, sc.radius, sc.width)
    of skTread, skSole:
      let sz = if min(sc.size) > 0'f32: sc.size else: recipe.parts[idx].size
      result.soleStop(sc.partName, p, sz)

func fallbackLowestY(recipe: Recipe, poses: openArray[Pose]): float32 =
  var stop: GroundStop
  for i, part in recipe.parts:
    stop.soleStop(part.name, poses[i], part.size)
  if stop.active: stop.lowest else: 0'f32

func computeAvgDensity(recipe: Recipe): float64 =
  var sumM = 0.0
  var sumV = 0.0
  for p in recipe.parts:
    if p.mass > 0'f32:
      sumM += p.mass.float64
      sumV += max(p.size[0].float64 * p.size[1].float64 * p.size[2].float64, 1e-6)
  if sumM > 0.0 and sumV > 1e-9:
    sumM / sumV
  else:
    500.0

func partEffectiveMass(recipe: Recipe, idx: int, avgDensity: float64): float64 =
  let p = recipe.parts[idx]
  if p.mass > 0'f32:
    return p.mass.float64
  let vol = max(p.size[0].float64 * p.size[1].float64 * p.size[2].float64, 1e-6)
  max(vol * avgDensity, 1.0)

func partExists(recipe: Recipe, name: string): bool =
  for p in recipe.parts:
    if p.name == name: return true
  false

# ---------------------------------------------------------------------------
# Gravity-Sag & Damped Impulse Response
# ---------------------------------------------------------------------------
func weightSagAt*(events: openArray[WeightEvent], t: Tick): tuple[sagM, pitchRad: float32] =
  ## Physically grounded damped impulse response:
  ## `A * (dt/tau) * exp(1 - dt/tau)` primary compression plus decaying spring recoil.
  var totalSag = 0.0
  var totalPitch = 0.0
  let ti = int64(t)
  for ev in events:
    let dt = (ti - int64(ev.tick)).float64 / 48000.0
    if dt <= 0.0: continue
    let freq = max(ev.freqHz.float64, 0.5)
    let zeta = clamp(ev.damping.float64, 0.05, 2.0)
    let omega = 2.0 * PI * freq
    let tau = 0.25 / freq
    let u = dt / tau
    let primary = if u > 40.0: 0.0 else: u * exp(1.0 - u)
    var recoil = 0.0
    if zeta < 1.0 and zeta * omega * dt < 40.0:
      let omegaD = omega * sqrt(1.0 - zeta * zeta)
      let recoilAmp = 0.22 * (1.0 - zeta)
      recoil = recoilAmp * exp(-zeta * omega * dt) * (u / (1.0 + u)) * sin(omegaD * dt)
    let env = primary + recoil
    totalSag += ev.sagMeters.float64 * env
    totalPitch += degToRad(ev.pitchNodDeg.float64) * env
  (totalSag.float32, totalPitch.float32)

# ---------------------------------------------------------------------------
# Core Grounded Pose Solver & Contact Event Extractor
# ---------------------------------------------------------------------------
proc solveGroundedPose*(gp: GroundedRigPlan, recipe: Recipe, take: RigidTake,
                        t: Tick, upperBodyParts: openArray[string] = []): GroundedSample =
  ## Solve exact grounded world poses for every part in `recipe.parts` at tick `t`:
  ## approach + LoadTransfer sway + horizontal SupportPin lock (< 0.5 mm drift) +
  ## exact GroundStop vertical seating (0 mm hover) + damped gravity-sag on upper body
  ## + live mass-weighted 3D Center of Mass (`comWorld`).
  let nParts = recipe.parts.len
  var poses = newSeq[Pose](nParts)
  for i in 0 ..< nParts:
    poses[i] = take.rigidPose(i, t)

  let ti = int64(t)
  let approach = approachOffsetAt(gp, t)
  let sway = swayOffsetAt(gp, t)

  # Identify strictly active pins (`pinStart <= t <= pinEnd`) and releasing pins (`pinEnd < t < pinEnd + blendTicks`).
  var isPinned = newSeq[bool](nParts)
  var activePinIndices: seq[int]
  var releasingPinIndices: seq[int]
  for k, pin in gp.pins:
    if ti >= int64(pin.pinStart) and ti <= int64(pin.pinEnd):
      activePinIndices.add k
      isPinned[recipe.partIndex(pin.partName)] = true
    elif pin.blendTicks > 0'i64 and ti > int64(pin.pinEnd) and ti < int64(pin.pinEnd) + pin.blendTicks:
      releasingPinIndices.add k

  # Compute root horizontal pin counter-translation (cancels approach + rig-space anchor travel
  # while keeping LoadTransfer sway alive on the chassis).
  var rootPinDelta = vec3(0, 0, 0)
  if activePinIndices.len > 0:
    var sumDelta = vec3(0, 0, 0)
    for k in activePinIndices:
      let pin = gp.pins[k]
      let idx = recipe.partIndex(pin.partName)
      let refApp = approachOffsetAt(gp, pin.pinStart)
      let refRig = worldAnchor(take.rigidPose(idx, pin.pinStart), pin.localAnchor)
      let curRig = worldAnchor(poses[idx], pin.localAnchor)
      sumDelta = sumDelta + vec3(
        (refApp[0] + refRig[0]) - (approach[0] + curRig[0]),
        0'f32,
        (refApp[2] + refRig[2]) - (approach[2] + curRig[2]))
    rootPinDelta = sumDelta * (1'f32 / activePinIndices.len.float32)
  elif releasingPinIndices.len > 0:
    var sumDelta = vec3(0, 0, 0)
    for k in releasingPinIndices:
      let pin = gp.pins[k]
      let idx = recipe.partIndex(pin.partName)
      let refApp = approachOffsetAt(gp, pin.pinStart)
      let refRig = worldAnchor(take.rigidPose(idx, pin.pinStart), pin.localAnchor)
      let endApp = approachOffsetAt(gp, pin.pinEnd)
      let endRig = worldAnchor(take.rigidPose(idx, pin.pinEnd), pin.localAnchor)
      let endDelta = vec3(
        (refApp[0] + refRig[0]) - (endApp[0] + endRig[0]),
        0'f32,
        (refApp[2] + refRig[2]) - (endApp[2] + endRig[2]))
      let u = clamp((ti - int64(pin.pinEnd)).float64 / pin.blendTicks.float64, 0.0, 1.0)
      let w = 1'f32 - smoothstep(0'f32, 1'f32, u.float32)
      sumDelta = sumDelta + endDelta * w
    rootPinDelta = sumDelta * (1'f32 / releasingPinIndices.len.float32)

  # Apply horizontal root shift (approach + sway + rootPinDelta) to all parts.
  var rootOffset = vec3(
    approach[0] + sway[0] + rootPinDelta[0],
    approach[1],
    approach[2] + sway[2] + rootPinDelta[2])
  let rootShiftPose = moveBy(rootOffset[0], rootOffset[1], rootOffset[2])
  for i in 0 ..< nParts:
    poses[i] = rootShiftPose * poses[i]

  # Lock each pinned part horizontally to its exact `pinStart` world (x, z) mark
  # (counter-translating any chassis LoadTransfer sway or dual-foot spread so planted
  # boots/treads have < 0.5 mm drift while the heavy upper body sways over them).
  if activePinIndices.len > 0:
    for k in activePinIndices:
      let pin = gp.pins[k]
      let idx = recipe.partIndex(pin.partName)
      let refApp = approachOffsetAt(gp, pin.pinStart)
      let refSway = swayOffsetAt(gp, pin.pinStart)
      let refRig = worldAnchor(take.rigidPose(idx, pin.pinStart), pin.localAnchor)
      let refWorld = refApp + refSway + refRig
      let curWorld = worldAnchor(poses[idx], pin.localAnchor)
      let corr = vec3(refWorld[0] - curWorld[0], 0'f32, refWorld[2] - curWorld[2])
      poses[idx] = moveBy(corr[0], 0'f32, corr[2]) * poses[idx]
  elif releasingPinIndices.len > 0:
    for k in releasingPinIndices:
      let pin = gp.pins[k]
      let idx = recipe.partIndex(pin.partName)
      let refSway = swayOffsetAt(gp, pin.pinStart)
      let endSway = swayOffsetAt(gp, pin.pinEnd)
      let u = clamp((ti - int64(pin.pinEnd)).float64 / pin.blendTicks.float64, 0.0, 1.0)
      let w = 1'f32 - smoothstep(0'f32, 1'f32, u.float32)
      let corr = vec3((refSway[0] - endSway[0]) * w, 0'f32, (refSway[2] - endSway[2]) * w)
      poses[idx] = moveBy(corr[0], 0'f32, corr[2]) * poses[idx]

  # Exact GroundStop vertical seating across all active supports.
  var stop = evalGroundStop(gp, recipe, poses, t)
  var seatY = if stop.active: seatOnGround(stop, gp.floorY) else: 0'f32
  if seatY != 0'f32:
    let liftPose = moveBy(0'f32, seatY, 0'f32)
    for i in 0 ..< nParts:
      poses[i] = liftPose * poses[i]
    rootOffset[1] += seatY

  # Apply gravity-sag (-sagM along Y) and chassis pitch-nod (pitchNodRad around X)
  # to upper-body parts (or non-planted parts when `upperBodyParts` is empty).
  let (sagM, pitchRad) = weightSagAt(gp.weightEvents, t)
  let avgDensity = computeAvgDensity(recipe)

  var isActiveSupport = newSeq[bool](nParts)
  for sc in gp.supports:
    if ti >= int64(sc.activeFrom) and ti <= int64(sc.activeUntil):
      isActiveSupport[recipe.partIndex(sc.partName)] = true

  var sagTarget = newSeq[bool](nParts)
  var anySagTarget = false
  if upperBodyParts.len > 0:
    for name in upperBodyParts:
      if recipe.partExists(name):
        let idx = recipe.partIndex(name)
        if not isPinned[idx]:
          sagTarget[idx] = true
          anySagTarget = true
  else:
    for i in 0 ..< nParts:
      if not isActiveSupport[i] and not isPinned[i]:
        sagTarget[i] = true
        anySagTarget = true

  if anySagTarget and (abs(sagM) > 1e-7'f32 or abs(pitchRad) > 1e-7'f32):
    var sumMass = 0.0
    var sumPos = [0.0, 0.0, 0.0]
    for i in 0 ..< nParts:
      if sagTarget[i]:
        let m = partEffectiveMass(recipe, i, avgDensity)
        let pos = poses[i].translationPart
        sumMass += m
        sumPos[0] += pos[0].float64 * m
        sumPos[1] += pos[1].float64 * m
        sumPos[2] += pos[2].float64 * m
    let pivot =
      if sumMass > 0.0:
        vec3((sumPos[0] / sumMass).float32,
             (sumPos[1] / sumMass).float32,
             (sumPos[2] / sumMass).float32)
      else:
        vec3(0, 0, 0)
    let sagXform =
      moveBy(pivot[0], pivot[1] - sagM, pivot[2]) *
      pitch(radians(pitchRad)) *
      moveBy(-pivot[0], -pivot[1], -pivot[2])
    for i in 0 ..< nParts:
      if sagTarget[i]:
        poses[i] = sagXform * poses[i]

  # Re-seat GroundStop so active supports NEVER sink below or lift off `floorY`.
  stop = evalGroundStop(gp, recipe, poses, t)
  if stop.active:
    let reSeatY = seatOnGround(stop, gp.floorY)
    if abs(reSeatY) > 1e-7'f32:
      let fixPose = moveBy(0'f32, reSeatY, 0'f32)
      for i in 0 ..< nParts:
        poses[i] = fixPose * poses[i]
      rootOffset[1] += reSeatY
      stop = evalGroundStop(gp, recipe, poses, t)

  let lowestY = if stop.active: stop.lowest else: fallbackLowestY(recipe, poses)

  # Compute live mass-weighted 3D Center of Mass across all parts in `recipe.parts`.
  var totalMass = 0.0
  var comSum = [0.0, 0.0, 0.0]
  for i in 0 ..< nParts:
    let m = partEffectiveMass(recipe, i, avgDensity)
    let pos = poses[i].translationPart
    totalMass += m
    comSum[0] += pos[0].float64 * m
    comSum[1] += pos[1].float64 * m
    comSum[2] += pos[2].float64 * m
  let comWorld =
    if totalMass > 0.0:
      vec3((comSum[0] / totalMass).float32,
           (comSum[1] / totalMass).float32,
           (comSum[2] / totalMass).float32)
    else:
      vec3(0, 0, 0)

  GroundedSample(
    poses: poses,
    rootOffset: rootOffset,
    groundStop: stop,
    lowestSupportY: lowestY,
    comWorld: comWorld,
    chassisSagM: sagM,
    chassisPitchNodRad: pitchRad,
    activeSupport: if stop.active: stop.part else: "")

proc groundedContactEvents*(gp: GroundedRigPlan, recipe: Recipe,
                            take: RigidTake): seq[ContactEventSample] =
  ## Extract exact world-space contact coordinates and impulses for every `WeightEvent`,
  ## ready to drive `SoundStage` hits and volumetric dust bursts.
  result = newSeqOfCap[ContactEventSample](gp.weightEvents.len)
  for ev in gp.weightEvents:
    let sample = solveGroundedPose(gp, recipe, take, ev.tick)
    let targetName =
      if ev.supportPart.len > 0 and recipe.partExists(ev.supportPart):
        ev.supportPart
      elif sample.activeSupport.len > 0:
        sample.activeSupport
      else:
        ""
    var worldPos = vec3(sample.comWorld[0], gp.floorY, sample.comWorld[2])
    if targetName.len > 0:
      let idx = recipe.partIndex(targetName)
      let p = sample.poses[idx]
      let sz = recipe.parts[idx].size
      var pt = p.translationPart
      for j in 0 .. 2:
        let ax = vec3(p.cols[j][0], p.cols[j][1], p.cols[j][2])
        if abs(ax[1]) > 1e-4'f32:
          let sgn = if ax[1] > 0'f32: -0.5'f32 else: 0.5'f32
          pt = pt + ax * (sgn * sz[j])
      worldPos = vec3(pt[0], gp.floorY, pt[2])
    result.add ContactEventSample(
      name: ev.name,
      tick: ev.tick,
      worldPos: worldPos,
      impulse: ev.impulse)

# ---------------------------------------------------------------------------
# Compile-Time Declarative Macro: `groundedRig`
# ---------------------------------------------------------------------------
macro groundedRig*(body: untyped): untyped =
  ## Declarative grounding plan DSL producing a `GroundedRigPlan`.
  ##
  ## Directives:
  ## - `floorY = 0.0'f32` (or `floorY 0.0'f32`)
  ## - `wheel "name", radius = ..., width = ..., activeFrom = ..., activeUntil = ...`
  ## - `tread "name", size = vec3(...), activeFrom = ..., activeUntil = ...`
  ## - `sole "name", size = vec3(...), activeFrom = ..., activeUntil = ...`
  ## - `pin "name", localAnchor = vec3(...), pinStart = ..., pinEnd = ..., blendTicks = 4800`
  ## - `sway transfer, blendInStart = ..., blendInEnd = ..., blendOutStart = ..., blendOutEnd = ..., gain = 1.0`
  ## - `weightHit "name", tick, sagMeters = ..., pitchNodDeg = ..., freqHz = ..., damping = ..., impulse = ..., supportPart = ...`
  ## - `approach proc(t: Tick): Vec3 = ...` or `approach(t): vec3(...)`
  ## - `raw:` direct Nim block with `gp` (`var GroundedRigPlan`) in scope
  if body.kind != nnkStmtList or body.len == 0:
    error("groundedRig body cannot be empty", body)
  let gpSym = genSym(nskVar, "groundedPlan")
  var bodyStmts = newStmtList()

  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind == nnkAsgn and st[0].kind == nnkIdent:
      let k = st[0].strVal
      case k
      of "floorY":
        let val = st[1]
        let asgn = quote do:
          `gpSym`.floorY = float32(`val`)
        asgn.copyLineInfo(st)
        bodyStmts.add asgn
      of "approach":
        var call = newCall(bindSym"setApproach", gpSym, st[1])
        call.copyLineInfo(st)
        bodyStmts.add call
      else:
        error("Unknown groundedRig assignment `" & k & "` (expected `floorY` or `approach`)", st)
      continue

    if st.kind notin {nnkCall, nnkCommand} or st[0].kind != nnkIdent:
      error("Expected groundedRig directive (`floorY`, `wheel`, `tread`, `sole`, `pin`, `sway`, `weightHit`, `approach`, `raw`)", st)
    let verb = st[0].strVal
    case verb
    of "floorY":
      if st.len != 2:
        error("`floorY` expects a single height value", st)
      let val = st[1]
      let asgn = quote do:
        `gpSym`.floorY = float32(`val`)
      asgn.copyLineInfo(st)
      bodyStmts.add asgn
    of "wheel":
      var call = newCall(bindSym"addWheelSupport", gpSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "tread":
      var call = newCall(bindSym"addTreadSupport", gpSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "sole":
      var call = newCall(bindSym"addSoleSupport", gpSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "pin":
      var call = newCall(bindSym"addSupportPin", gpSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "sway":
      var call = newCall(bindSym"addSway", gpSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "weightHit":
      var call = newCall(bindSym"addWeightEvent", gpSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "approach":
      if st.len == 2 and st[1].kind != nnkStmtList:
        var call = newCall(bindSym"setApproach", gpSym, st[1])
        call.copyLineInfo(st)
        bodyStmts.add call
      elif st.len == 3 and st[1].kind == nnkIdent and st[2].kind == nnkStmtList:
        let tParam = st[1]
        let exprBody = st[2]
        let call = quote do:
          setApproach(`gpSym`, proc(`tParam`: Tick): Vec3 =
            `exprBody`)
        call.copyLineInfo(st)
        bodyStmts.add call
      else:
        error("Use `approach proc(t: Tick): Vec3 = ...` or `approach(t): vec3(...)`", st)
    of "raw":
      if st.len != 2 or st[1].kind != nnkStmtList:
        error("Use `raw:` followed by a block of Nim statements", st)
      let gpIdent = ident"gp"
      let rawBody = st[1]
      let rawBlock = quote do:
        block:
          template `gpIdent`(): var GroundedRigPlan {.used.} = `gpSym`
          `rawBody`
      rawBlock.copyLineInfo(st)
      bodyStmts.add rawBlock
    else:
      error("Unknown groundedRig directive `" & verb & "`", st)

  var stmts = newStmtList()
  stmts.add quote do:
    var `gpSym` = initGroundedRig()
  stmts.add bodyStmts
  stmts.add gpSym
  result = newTree(nnkBlockStmt, newEmptyNode(), stmts)
