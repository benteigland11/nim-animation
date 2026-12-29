## Unified Beat-Anchored Choreography, Auto-Telemetry & Clearance Compiler (`sculpt/morph_plan`).
##
## Import: `import sculpt/morph_plan` (or via `import sculpt/compose`).
## Author tracks once; compile `sampleMorph`, `compileMorphSound`, `compileMorphVfx`, and `auditMorphClearance`.
##
## Grammar (`morphPlan("name", durationTick):` -> returns `MorphPlan`; works in `const` or runtime):
## - `rail "name", "parentPart", <SocketRail> [, actuatorTag, detentTag, seatTag, vfxTag, vfxRadius, seatImpulse]`
## - `peel "name", "parentPart", <PanelPeel> [, actuatorTag, detentTag, seatTag, vfxTag, vfxRadius, seatImpulse]`
## - `slide "name", "parentPart", <PinnedSlide>, axis = vec3(0,1,0) [, actuatorTag, detentTag, seatTag, vfxTag, vfxRadius, seatImpulse]`
## - `fold "name", "parentPart", <FoldBank>, foldStart, foldEnd [, actuatorTag, detentTag, seatTag, vfxTag, vfxRadius, seatImpulse]`
## - `raw:` (`mp: var MorphPlan` in scope)
##
## Quick example:
##   import sculpt/morph_plan
##   let sl = pinnedSlide(stroke = 0.12'f32, engagement = 0.01'f32, clearance = 0.005'f32,
##     unlock = seconds(0.2'f32), clear = seconds(0.3'f32), depart = seconds(0.35'f32),
##     arrive = seconds(0.8'f32), insert = seconds(0.9'f32), locked = seconds(1.0'f32))
##   let mp = morphPlan("cab_lift", Tick(96000)):
##     slide("cab_slide", "torso", sl, axis = vec3(0, 1, 0),
##           actuatorTag = "hyd", seatTag = "lock", vfxTag = "dust")
import std/[macros, math, sets, tables]
import ./[spatial_grammar, vehicle_shell, rigid, socketrail, folding, foley, actionscore]

export spatial_grammar, vehicle_shell, rigid, folding, foley, actionscore
export socketrail except Vec3f

type
  MorphTrackKind* = enum
    mtRail
    mtPeel
    mtSlide
    mtFold

  MorphTrack* = object
    name*, parentPart*: string
    kind*: MorphTrackKind
    rail*: SocketRail
    peel*: PanelPeel
    slide*: PinnedSlide
    fold*: FoldBank
    foldStart*, foldEnd*: Tick
    slideAxis*: Vec3
    actuatorTag*: string
    detentTag*, seatTag*: string
    vfxTag*: string
    vfxRadius*: float32
    seatImpulse*: float32

  MorphTrackPose* = object
    name*, parentPart*: string
    localPose*: Pose
    progress*, speed*: float32
    atDetent*, seated*: bool

  MorphVfxCue* = object
    tick*: Tick
    tag*: string
    worldPos*: Vec3
    radius*, intensity*: float32

  ClearanceViolation* = object
    partA*, partB*, carrierA*, carrierB*: string
    penetrationM*: float32

  ClearanceReport* = object
    ok*: bool
    checkedPairs*: int
    violations*: seq[ClearanceViolation]

  MorphPlan* = object
    name*: string
    duration*: Tick
    tracks*: seq[MorphTrack]

# ---------------------------------------------------------------------------
# Internal Kinematics Helpers
# ---------------------------------------------------------------------------
func tickToSec(t: Tick): Seconds {.inline.} =
  seconds(float32(int64(t)) / 48000'f32)

func rotFrobeniusDiff(a, b: Pose): float32 {.inline.} =
  var acc = 0'f32
  for col in 0 .. 2:
    for row in 0 .. 2:
      let d = a.cols[col][row] - b.cols[col][row]
      acc += d * d
  sqrt(acc)

func foldPhaseAt(tr: MorphTrack, t: Tick): float32 {.inline.} =
  let s = int64(tr.foldStart)
  let e = int64(tr.foldEnd)
  if e <= s:
    return if int64(t) >= e: 1'f32 else: 0'f32
  clamp(float32(int64(t) - s) / float32(e - s), 0'f32, 1'f32)

func foldMeanProgress(leaves: seq[FoldLeaf]): float32 {.inline.} =
  if leaves.len == 0: return 0'f32
  var sum = 0'f32
  for lf in leaves:
    sum += lf.progress
  sum / float32(leaves.len)

# ---------------------------------------------------------------------------
# Plain Typed Builders & Validation
# ---------------------------------------------------------------------------
func initMorphPlan*(name: string, duration: Tick): MorphPlan =
  if name.len == 0:
    raise newException(ValueError, "MorphPlan requires a non-empty name")
  if int64(duration) <= 0:
    raise newException(ValueError, "MorphPlan requires positive duration")
  MorphPlan(name: name, duration: duration, tracks: @[])

func checkTrackCommon(mp: MorphPlan, name, parentPart: string,
                      vfxRadius, seatImpulse: float32) =
  if name.len == 0:
    raise newException(ValueError, "MorphTrack name cannot be empty")
  if parentPart.len == 0:
    raise newException(ValueError, "MorphTrack `" & name & "` requires a parentPart")
  for existing in mp.tracks:
    if existing.name == name:
      raise newException(ValueError, "Duplicate MorphTrack name `" & name & "`")
  if not isFinite(vfxRadius) or vfxRadius < 0'f32:
    raise newException(ValueError, "MorphTrack `" & name & "` requires finite vfxRadius >= 0")
  if not isFinite(seatImpulse) or seatImpulse < 0'f32:
    raise newException(ValueError, "MorphTrack `" & name & "` requires finite seatImpulse >= 0")

func addRail*(mp: var MorphPlan, name, parentPart: string, rail: SocketRail,
              actuatorTag = "", detentTag = "", seatTag = "",
              vfxTag = "", vfxRadius = 0.18'f32, seatImpulse = 1.0'f32) =
  mp.checkTrackCommon(name, parentPart, vfxRadius, seatImpulse)
  mp.tracks.add MorphTrack(
    name: name, parentPart: parentPart, kind: mtRail, rail: rail,
    slideAxis: vec3(0, 1, 0),
    actuatorTag: actuatorTag, detentTag: detentTag, seatTag: seatTag,
    vfxTag: vfxTag, vfxRadius: vfxRadius, seatImpulse: seatImpulse)

func addPeel*(mp: var MorphPlan, name, parentPart: string, peel: PanelPeel,
              actuatorTag = "", detentTag = "", seatTag = "",
              vfxTag = "", vfxRadius = 0.18'f32, seatImpulse = 1.0'f32) =
  mp.checkTrackCommon(name, parentPart, vfxRadius, seatImpulse)
  mp.tracks.add MorphTrack(
    name: name, parentPart: parentPart, kind: mtPeel, peel: peel,
    slideAxis: vec3(0, 1, 0),
    actuatorTag: actuatorTag, detentTag: detentTag, seatTag: seatTag,
    vfxTag: vfxTag, vfxRadius: vfxRadius, seatImpulse: seatImpulse)

func addSlide*(mp: var MorphPlan, name, parentPart: string, slide: PinnedSlide,
               axis = vec3(0, 1, 0),
               actuatorTag = "", detentTag = "", seatTag = "",
               vfxTag = "", vfxRadius = 0.18'f32, seatImpulse = 1.0'f32) =
  mp.checkTrackCommon(name, parentPart, vfxRadius, seatImpulse)
  if not isFinite(axis) or length(axis) <= 1e-6'f32:
    raise newException(ValueError, "MorphTrack `" & name & "` slide axis must be finite and non-zero")
  mp.tracks.add MorphTrack(
    name: name, parentPart: parentPart, kind: mtSlide, slide: slide,
    slideAxis: unit(axis),
    actuatorTag: actuatorTag, detentTag: detentTag, seatTag: seatTag,
    vfxTag: vfxTag, vfxRadius: vfxRadius, seatImpulse: seatImpulse)

func addFold*(mp: var MorphPlan, name, parentPart: string, fold: FoldBank,
              foldStart, foldEnd: Tick,
              actuatorTag = "", detentTag = "", seatTag = "",
              vfxTag = "", vfxRadius = 0.18'f32, seatImpulse = 1.0'f32) =
  mp.checkTrackCommon(name, parentPart, vfxRadius, seatImpulse)
  if int64(foldEnd) <= int64(foldStart):
    raise newException(ValueError, "MorphTrack `" & name & "` requires foldEnd > foldStart")
  mp.tracks.add MorphTrack(
    name: name, parentPart: parentPart, kind: mtFold, fold: fold,
    foldStart: foldStart, foldEnd: foldEnd,
    slideAxis: vec3(0, 1, 0),
    actuatorTag: actuatorTag, detentTag: detentTag, seatTag: seatTag,
    vfxTag: vfxTag, vfxRadius: vfxRadius, seatImpulse: seatImpulse)

func validateMorphPlan*(mp: MorphPlan) =
  if mp.name.len == 0 or int64(mp.duration) <= 0:
    raise newException(ValueError, "MorphPlan requires non-empty name and positive duration")
  var seen = initHashSet[string]()
  for tr in mp.tracks:
    if tr.name.len == 0 or seen.containsOrIncl(tr.name):
      raise newException(ValueError, "Invalid or duplicate MorphTrack `" & tr.name & "`")
    if tr.parentPart.len == 0:
      raise newException(ValueError, "MorphTrack `" & tr.name & "` missing parentPart")
    if tr.kind == mtFold and int64(tr.foldEnd) <= int64(tr.foldStart):
      raise newException(ValueError, "MorphTrack `" & tr.name & "` has foldEnd <= foldStart")

# ---------------------------------------------------------------------------
# Output 1: Track & Plan Sampling
# ---------------------------------------------------------------------------
func sampleFoldLeaves*(tr: MorphTrack, t: Tick): seq[FoldLeaf] =
  ## Convenience helper to retrieve all individual `FoldLeaf` poses of an `mtFold` track.
  if tr.kind != mtFold:
    raise newException(ValueError, "sampleFoldLeaves requires an mtFold track")
  foldAt(tr.fold, foldPhaseAt(tr, t))

func sampleTrack*(tr: MorphTrack, t: Tick, dtSec = 1.0'f32 / 240.0'f32): MorphTrackPose =
  ## Evaluate one `MorphTrack` cleanly at tick `t`.
  let sec = tickToSec(t)
  let tVal = sec.toFloat32
  let tPrev = seconds(max(0'f32, tVal - dtSec))
  let tNext = seconds(tVal + dtSec)
  let span = max(tNext.toFloat32 - tPrev.toFloat32, 1e-6'f32)

  case tr.kind
  of mtRail:
    let c = tr.rail.carriageAt(sec)
    let cPrev = tr.rail.carriageAt(tPrev)
    let cNext = tr.rail.carriageAt(tNext)
    let linSpeed = length(cNext.pose.translationPart - cPrev.pose.translationPart) / span
    let progSpeed = abs(cNext.progress - cPrev.progress) / span
    let rotSpeed = rotFrobeniusDiff(cNext.pose, cPrev.pose) / span
    MorphTrackPose(
      name: tr.name,
      parentPart: tr.parentPart,
      localPose: c.pose,
      progress: c.progress,
      speed: max(linSpeed, max(progSpeed, rotSpeed)),
      atDetent: c.atDetent,
      seated: c.progress >= 1'f32 - 1e-5'f32)
  of mtPeel:
    let pose = tr.peel.peelAt(sec)
    let posePrev = tr.peel.peelAt(tPrev)
    let poseNext = tr.peel.peelAt(tNext)
    let piv = tr.peel.pivotAt(sec)
    let pivPrev = tr.peel.pivotAt(tPrev)
    let pivNext = tr.peel.pivotAt(tNext)
    let isSeated = seatedBetween(tr.peel, seconds(-1e9'f32), sec)
    let prog =
      if isSeated: 1'f32
      else:
        let poseStart = tr.peel.peelAt(seconds(-1e6'f32))
        let poseEnd = tr.peel.peelAt(seconds(1e6'f32))
        let pivStart = tr.peel.pivotAt(seconds(-1e6'f32))
        let pivEnd = tr.peel.pivotAt(seconds(1e6'f32))
        let dNow = length(piv - pivStart) + rotFrobeniusDiff(pose, poseStart)
        let dRem = length(pivEnd - piv) + rotFrobeniusDiff(poseEnd, pose)
        if dNow + dRem <= 1e-6'f32: 0'f32
        else: clamp(dNow / (dNow + dRem), 0'f32, 1'f32)
    let linSpeed = length(pivNext - pivPrev) / span
    let rotSpeed = rotFrobeniusDiff(poseNext, posePrev) / span
    MorphTrackPose(
      name: tr.name,
      parentPart: tr.parentPart,
      localPose: pose,
      progress: prog,
      speed: max(linSpeed, rotSpeed),
      atDetent: false,
      seated: isSeated)
  of mtSlide:
    let s = tr.slide.slideAt(sec)
    let sPrev = tr.slide.slideAt(tPrev)
    let sNext = tr.slide.slideAt(tNext)
    let maxStroke = tr.slide.slideAt(seconds(1e6'f32)).travel
    let axis = if length(tr.slideAxis) > 1e-6'f32: unit(tr.slideAxis) else: vec3(0, 1, 0)
    let shift = axis * s.travel
    let prog = if maxStroke > 1e-6'f32: clamp(s.travel / maxStroke, 0'f32, 1'f32) else: 0'f32
    let arrived = maxStroke > 1e-6'f32 and s.travel >= maxStroke - 1e-5'f32
    let isSeated = arrived and s.withdrawal <= 1e-5'f32
    let isDetent = arrived and s.withdrawal > 1e-5'f32
    let spd = (abs(sNext.travel - sPrev.travel) + abs(sNext.withdrawal - sPrev.withdrawal)) / span
    MorphTrackPose(
      name: tr.name,
      parentPart: tr.parentPart,
      localPose: moveBy(shift[0], shift[1], shift[2]),
      progress: prog,
      speed: spd,
      atDetent: isDetent,
      seated: isSeated)
  of mtFold:
    let phase = foldPhaseAt(tr, t)
    let leaves = foldAt(tr.fold, phase)
    let dtTicks = max(1'i64, int64(round(dtSec * 48000'f32)))
    let prevT = Tick(max(0'i64, int64(t) - dtTicks))
    let nextT = Tick(int64(t) + dtTicks)
    let spanT = max(float32(int64(nextT) - int64(prevT)) / 48000'f32, 1e-6'f32)
    let leavesPrev = foldAt(tr.fold, foldPhaseAt(tr, prevT))
    let leavesNext = foldAt(tr.fold, foldPhaseAt(tr, nextT))
    let pNow = foldMeanProgress(leaves)
    let pPrev = foldMeanProgress(leavesPrev)
    let pNext = foldMeanProgress(leavesNext)
    let localP = if leaves.len > 0: leaves[0].pose else: identity[Local, Local]()
    let linSpeed =
      if leavesPrev.len > 0 and leavesNext.len > 0:
        length(leavesNext[0].pose.translationPart - leavesPrev[0].pose.translationPart) / spanT
      else: 0'f32
    let progSpeed = abs(pNext - pPrev) / spanT
    MorphTrackPose(
      name: tr.name,
      parentPart: tr.parentPart,
      localPose: localP,
      progress: pNow,
      speed: max(linSpeed, progSpeed),
      atDetent: false,
      seated: phase >= 1'f32 - 1e-5'f32)

func sampleMorph*(mp: MorphPlan, t: Tick): seq[MorphTrackPose] =
  ## Evaluate every track in `mp` at tick `t`.
  result = newSeqOfCap[MorphTrackPose](mp.tracks.len)
  for tr in mp.tracks:
    result.add sampleTrack(tr, t)

func findTrackPose*(poses: openArray[MorphTrackPose], name: string): MorphTrackPose =
  for p in poses:
    if p.name == name: return p
  raise newException(ValueError, "Unknown MorphTrackPose `" & name & "`")

# ---------------------------------------------------------------------------
# Output 2: Automatic 240 Hz SoundStage Compilation
# ---------------------------------------------------------------------------
proc compileMorphSound*(mp: MorphPlan, recipe: Recipe,
                        poseAt: proc(i: int, t: Tick): Pose {.closure.},
                        listenerAt: proc(t: Tick): Listener {.closure.},
                        stepTicks = 200): SoundStage =
  ## Compile a 240 Hz (`stepTicks = 200` @ 48 kHz) `SoundStage` directly from `mp`:
  ## - Auto-differentiates actuator speeds into `SoundStage.control` (aggregated per
  ##   `actuatorTag` so shared tags stay strictly monotonic in time).
  ## - Detects every detent and seat crossing into `SoundStage.impact`, spatialized at
  ##   each track's live world position against `listenerAt(t)`.
  mp.validateMorphPlan()
  if stepTicks <= 0:
    raise newException(ValueError, "compileMorphSound requires stepTicks > 0")
  result = soundStage(mp.duration)
  if mp.tracks.len == 0:
    return

  let nTracks = mp.tracks.len
  var parentIndices = newSeq[int](nTracks)
  for i, tr in mp.tracks:
    parentIndices[i] = recipe.partIndex(tr.parentPart)

  var prevDetent = newSeq[bool](nTracks)
  var prevSeated = newSeq[bool](nTracks)
  let dtSec = float32(stepTicks) / 48000'f32
  let dur = int64(mp.duration)

  var ticks: seq[int64]
  var curTick = 0'i64
  while curTick < dur:
    ticks.add curTick
    curTick += int64(stepTicks)
  if ticks.len == 0 or ticks[^1] < dur - 1:
    ticks.add dur - 1

  type ActAccum = object
    level: float32
    bestSpeed: float32
    worldPos: Vec3

  for stepIdx, rawT in ticks:
    let t = Tick(rawT)
    let isLast = stepIdx == ticks.high
    let mic = listenerAt(t)
    var actOrder: seq[string]
    var actTable = initTable[string, ActAccum]()

    for i, tr in mp.tracks:
      var tp = sampleTrack(tr, t, dtSec = dtSec)
      # If a track seats right on the exact `mp.duration` boundary, catch it on the last valid sample.
      if isLast and not tp.seated:
        let endTp = sampleTrack(tr, mp.duration, dtSec = dtSec)
        if endTp.seated:
          tp.seated = true
          tp.progress = 1'f32
      let pPose = poseAt(parentIndices[i], t)
      let wVec = posePoint(pPose, tp.localPose.translationPart)
      let wPt = worldPoint(wVec[0], wVec[1], wVec[2])

      if tr.actuatorTag.len > 0:
        let spd = max(0'f32, tp.speed)
        if tr.actuatorTag notin actTable:
          actOrder.add tr.actuatorTag
          actTable[tr.actuatorTag] = ActAccum(level: spd, bestSpeed: spd, worldPos: wVec)
        else:
          var acc = actTable[tr.actuatorTag]
          acc.level += spd
          if spd > acc.bestSpeed:
            acc.bestSpeed = spd
            acc.worldPos = wVec
          actTable[tr.actuatorTag] = acc

      if stepIdx == 0:
        prevDetent[i] = tp.atDetent
        prevSeated[i] = tp.seated
      else:
        if tp.atDetent and not prevDetent[i] and tr.detentTag.len > 0:
          let imp = if tr.seatImpulse > 0'f32: tr.seatImpulse * 0.6'f32 else: 0.5'f32
          result.impact(tr.detentTag, t, imp, mic, wPt)
        if tp.seated and not prevSeated[i] and tr.seatTag.len > 0:
          let imp = if tr.seatImpulse > 0'f32: tr.seatImpulse else: 1.0'f32
          result.impact(tr.seatTag, t, imp, mic, wPt)
        prevDetent[i] = tp.atDetent
        prevSeated[i] = tp.seated

    for tag in actOrder:
      let acc = actTable[tag]
      result.control(tag, t, acc.level, mic,
                     worldPoint(acc.worldPos[0], acc.worldPos[1], acc.worldPos[2]))

# ---------------------------------------------------------------------------
# Output 3: World-Space VFX Cue Extraction
# ---------------------------------------------------------------------------
proc compileMorphVfx*(mp: MorphPlan, recipe: Recipe,
                      poseAt: proc(i: int, t: Tick): Pose {.closure.},
                      stepTicks = 200): seq[MorphVfxCue] =
  ## Extract exact world-space VFX dust/spark burst cues on every track seat/lock
  ## where `vfxTag.len > 0`.
  mp.validateMorphPlan()
  if stepTicks <= 0:
    raise newException(ValueError, "compileMorphVfx requires stepTicks > 0")
  if mp.tracks.len == 0:
    return @[]

  let nTracks = mp.tracks.len
  var parentIndices = newSeq[int](nTracks)
  for i, tr in mp.tracks:
    parentIndices[i] = recipe.partIndex(tr.parentPart)

  var prevSeated = newSeq[bool](nTracks)
  let dtSec = float32(stepTicks) / 48000'f32
  let dur = int64(mp.duration)

  var ticks: seq[int64]
  var curTick = 0'i64
  while curTick < dur:
    ticks.add curTick
    curTick += int64(stepTicks)
  if ticks.len == 0 or ticks[^1] < dur - 1:
    ticks.add dur - 1

  for stepIdx, rawT in ticks:
    let t = Tick(rawT)
    let isLast = stepIdx == ticks.high
    for i, tr in mp.tracks:
      if tr.vfxTag.len == 0: continue
      var tp = sampleTrack(tr, t, dtSec = dtSec)
      if isLast and not tp.seated:
        let endTp = sampleTrack(tr, mp.duration, dtSec = dtSec)
        if endTp.seated:
          tp.seated = true
      if stepIdx == 0:
        prevSeated[i] = tp.seated
      else:
        if tp.seated and not prevSeated[i]:
          let pPose = poseAt(parentIndices[i], t)
          let wVec = posePoint(pPose, tp.localPose.translationPart)
          let rad = if tr.vfxRadius > 0'f32: tr.vfxRadius else: 0.18'f32
          let intensity = if tr.seatImpulse > 0'f32: tr.seatImpulse else: 1.0'f32
          result.add MorphVfxCue(
            tick: t,
            tag: tr.vfxTag,
            worldPos: wVec,
            radius: rad,
            intensity: intensity)
        prevSeated[i] = tp.seated

# ---------------------------------------------------------------------------
# Output 4: Topology-Aware Clearance Auditor
# ---------------------------------------------------------------------------
func auditMorphClearance*(pieces: openArray[TaggedPiece], recipe: Recipe,
                          minGap = 0'f32): ClearanceReport =
  ## Check all `crStructural` pairs for world-AABB overlap, automatically skipping:
  ## - `crBonded`, `crTrim`, and `crTread` pieces
  ## - pieces sharing the same `carrierPart`
  ## - directly hinged parent-child carrier pairs declared in `recipe.hinges`
  if not isFinite(minGap) or minGap < 0'f32:
    raise newException(ValueError, "auditMorphClearance requires finite minGap >= 0")
  var hingedPairs = initHashSet[(string, string)]()
  for h in recipe.hinges:
    hingedPairs.incl (h.support, h.load)
    hingedPairs.incl (h.load, h.support)

  var checked = 0
  var violations: seq[ClearanceViolation]
  for i in 0 ..< pieces.len:
    let a = pieces[i]
    if a.role != crStructural: continue
    for j in i + 1 ..< pieces.len:
      let b = pieces[j]
      if b.role != crStructural: continue
      if a.carrierPart == b.carrierPart: continue
      if (a.carrierPart, b.carrierPart) in hingedPairs: continue
      inc checked
      let ovX = (a.worldHalfExtents[0] + b.worldHalfExtents[0] + minGap) -
                abs(a.worldCenter[0] - b.worldCenter[0])
      if ovX <= 1e-6'f32: continue
      let ovY = (a.worldHalfExtents[1] + b.worldHalfExtents[1] + minGap) -
                abs(a.worldCenter[1] - b.worldCenter[1])
      if ovY <= 1e-6'f32: continue
      let ovZ = (a.worldHalfExtents[2] + b.worldHalfExtents[2] + minGap) -
                abs(a.worldCenter[2] - b.worldCenter[2])
      if ovZ <= 1e-6'f32: continue
      let pen = min(ovX, min(ovY, ovZ))
      violations.add ClearanceViolation(
        partA: a.name,
        partB: b.name,
        carrierA: a.carrierPart,
        carrierB: b.carrierPart,
        penetrationM: pen)
  ClearanceReport(
    ok: violations.len == 0,
    checkedPairs: checked,
    violations: violations)

# ---------------------------------------------------------------------------
# Declarative Compile-Time Macro: `morphPlan`
# ---------------------------------------------------------------------------
proc morphNameExpr(name: NimNode): NimNode {.compileTime.} =
  case name.kind
  of nnkStrLit, nnkRStrLit, nnkTripleStrLit:
    name
  of nnkIdent:
    let lit = newLit(name.strVal)
    quote do:
      when declared(`name`):
        when typeof(`name`) is string: `name`
        else: `lit`
      else: `lit`
  else:
    name

macro morphPlan*(name: untyped, duration: Tick, body: untyped): untyped =
  ## Declarative beat-anchored choreography DSL.
  ## Works in both `const` (compile-time) and runtime bindings.
  ##
  ## Supported directives:
  ## - `rail(name, parentPart, socketRailExpr, actuatorTag = ..., detentTag = ..., seatTag = ..., vfxTag = ...)`
  ## - `peel(name, parentPart, panelPeelExpr, actuatorTag = ..., seatTag = ..., vfxTag = ...)`
  ## - `slide(name, parentPart, pinnedSlideExpr, axis = vec3(...), actuatorTag = ..., detentTag = ..., seatTag = ..., vfxTag = ...)`
  ## - `fold(name, parentPart, foldBankExpr, foldStart, foldEnd, actuatorTag = ..., seatTag = ..., vfxTag = ...)`
  ## - `raw:` direct Nim block with `mp` (`var MorphPlan`) in scope
  if body.kind != nnkStmtList or body.len == 0:
    error("morphPlan body cannot be empty", body)
  let mpSym = genSym(nskVar, "mPlan")
  let nameExpr = morphNameExpr(name)
  var bodyStmts = newStmtList()

  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind notin {nnkCall, nnkCommand} or st[0].kind != nnkIdent:
      error("Expected morphPlan directive (`rail`, `peel`, `slide`, `fold`, `raw`)", st)
    let verb = st[0].strVal
    case verb
    of "rail":
      var call = newCall(bindSym"addRail", mpSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "peel":
      var call = newCall(bindSym"addPeel", mpSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "slide":
      var call = newCall(bindSym"addSlide", mpSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "fold":
      var call = newCall(bindSym"addFold", mpSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "raw":
      if st.len != 2 or st[1].kind != nnkStmtList:
        error("Use `raw:` followed by a block of Nim statements", st)
      let mpIdent = ident"mp"
      let rawBody = st[1]
      let rawBlock = quote do:
        block:
          template `mpIdent`(): var MorphPlan {.used.} = `mpSym`
          `rawBody`
      rawBlock.copyLineInfo(st)
      bodyStmts.add rawBlock
    else:
      error("Unknown morphPlan directive `" & verb & "` (expected `rail`, `peel`, `slide`, `fold`, or `raw`)", st)

  var stmts = newStmtList()
  stmts.add quote do:
    var `mpSym` = initMorphPlan(`nameExpr`, `duration`)
  stmts.add bodyStmts
  stmts.add quote do:
    validateMorphPlan(`mpSym`)
    `mpSym`
  result = newTree(nnkBlockStmt, newEmptyNode(), stmts)
