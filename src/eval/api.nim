## Ticket G5-EVAL: SPEC §16 Held-Out Multi-Brief Evaluation Harness & Ablation Benchmark.
##
## Owns: src/eval/
## Pure Nim stdlib + internal project modules only. Zero GL dependencies, zero probes/ imports,
## zero mutable global state.

import std/[math, monotimes, strformat, strutils, tables]
import ../../contracts/v1
import ../math/api as mathApi
import ../clock/api as clockApi
import ../author/api as authorApi
import ../planner/api as plannerApi
import ../sampler/api as samplerApi
import ../reference/api as refApi
import ../inspection/api as inspectApi
import ../kernel/api as kernelApi
import ../output/api as outputApi

const
  EvalReportVersion* = 1'i32
  DefaultEvalWidth* = 160'i32
  DefaultEvalHeight* = 90'i32
  DefaultEvalSeed* = 20261226'u64
  PositionTolM* = 1e-5'f64
  KernelAbsTol* = 2e-5'f64
  KernelRelTol* = 3e-6'f64

type
  FailureCategory* = enum
    fcSyntax
    fcApiDiscovery
    fcTemporal
    fcGeometry
    fcAppearance
    fcBackend
    fcEvaluation

  Violation* = object
    category*: FailureCategory
    code*: string
    subject*: string
    message*: string
    localized*: bool

  RevisionOutcome* = object
    name*: string
    passed*: bool
    framesEvaluated*: int
    framesRendered*: int
    elapsedMs*: float64
    violations*: seq[Violation]
    notes*: string

  TrapOutcome* = object
    name*: string
    category*: FailureCategory
    expectedCode*: string
    observedCodes*: seq[string]
    caught*: bool
    localized*: bool
    elapsedMs*: float64

  BriefResult* = object
    id*: string
    title*: string
    passed*: bool
    baseline*: RevisionOutcome
    revision1*: RevisionOutcome
    revision2*: RevisionOutcome
    adversarialTrap*: TrapOutcome
    antiCheatCaught*: bool
    requiredObjects*: seq[string]
    totalFramesRendered*: int
    totalElapsedMs*: float64

  AblationCondition* = enum
    acFullLoop
    acNoDiagnostics
    acNoRenderFeedback
    acNaiveUnchecked

  AblationCaseResult* = object
    briefId*: string
    mistakeName*: string
    category*: FailureCategory
    caught*: bool
    localized*: bool
    repairSteps*: int

  AblationConditionSummary* = object
    condition*: AblationCondition
    conditionName*: string
    totalInjected*: int
    caughtCount*: int
    localizedCount*: int
    catchRate*: float64
    localizationRate*: float64
    meanRepairSteps*: float64
    cases*: seq[AblationCaseResult]

  SuiteReport* = object
    version*: int32
    renderWidth*: int32
    renderHeight*: int32
    seed*: uint64
    briefs*: seq[BriefResult]
    ablations*: seq[AblationConditionSummary]
    allBriefsPassed*: bool
    allAntiCheatPassed*: bool
    totalFramesRendered*: int
    totalElapsedMs*: float64

# ---------------------------------------------------------------------------
# Pure utility helpers
# ---------------------------------------------------------------------------

proc categoryName*(c: FailureCategory): string =
  case c
  of fcSyntax: "syntax"
  of fcApiDiscovery: "api_discovery"
  of fcTemporal: "temporal"
  of fcGeometry: "geometry"
  of fcAppearance: "appearance"
  of fcBackend: "backend"
  of fcEvaluation: "evaluation"

proc conditionName*(c: AblationCondition): string =
  case c
  of acFullLoop: "full_typed_diag_visual"
  of acNoDiagnostics: "no_diagnostics"
  of acNoRenderFeedback: "no_render_feedback"
  of acNaiveUnchecked: "naive_unchecked"

proc elapsedMsSince(startT: MonoTime): float64 {.inline.} =
  float64(getMonoTime().ticks - startT.ticks) / 1_000_000.0'f64

proc hasErrorIssues(issues: openArray[Issue]): bool {.inline.} =
  for iss in issues:
    if iss.severity == Severity.error:
      return true
  false

proc addViolation(v: var seq[Violation], cat: FailureCategory, code, subject, msg: string, localized: bool = true) =
  v.add(Violation(category: cat, code: code, subject: subject, message: msg, localized: localized))

proc addIssuesAsViolations(v: var seq[Violation], issues: openArray[Issue], fallbackCat: FailureCategory) =
  for iss in issues:
    if iss.severity != Severity.error:
      continue
    let cat =
      if iss.code.startsWith("TIME"): fcTemporal
      elif iss.code.startsWith("TRACK") or iss.code.startsWith("BIND") or iss.code.startsWith("MATH"): fcGeometry
      elif iss.code.startsWith("VIEW"): fcAppearance
      elif iss.code.startsWith("KERN"): fcSyntax
      elif iss.code.startsWith("NUM") or iss.code.startsWith("GL"): fcBackend
      else: fallbackCat
    let hasLoc = (iss.source.line > 0) or (string(iss.subject).len > 0) or (int64(iss.tick) >= 0)
    v.add(Violation(
      category: cat,
      code: iss.code,
      subject: string(iss.subject),
      message: iss.message,
      localized: hasLoc
    ))

proc instancePos(snap: Snapshot, id: string): tuple[found: bool, pos: array[3, float64], inst: Instance] =
  for inst in snap.instances:
    if string(inst.id) == id:
      return (true, [
        float64(inst.toWorld.cols[3][0]),
        float64(inst.toWorld.cols[3][1]),
        float64(inst.toWorld.cols[3][2])
      ], inst)
  (false, [0.0, 0.0, 0.0], Instance())

proc checkRequiredObjects(snap: Snapshot, required: openArray[string], v: var seq[Violation]): bool =
  var present = initTable[string, bool]()
  for inst in snap.instances:
    present[string(inst.id)] = true
  result = true
  for req in required:
    if not present.hasKey(req):
      result = false
      v.addViolation(fcEvaluation, "REF001", req,
        "Required object '" & req & "' missing from snapshot (anti-cheat violation).")

proc cueFrameMap(plan: Plan): Table[string, int64] =
  result = initTable[string, int64]()
  for c in plan.cues:
    result[string(c.id)] = inspectApi.tickToFrame(c.tick, plan.shot.rate)

proc boxesOverlap3D(aPos: array[3, float64], aExt: Vec3, bPos: array[3, float64], bExt: Vec3, tol: float64): bool =
  let ox = (float64(aExt[0]) + float64(bExt[0])) * 0.5 - abs(aPos[0] - bPos[0])
  let oy = (float64(aExt[1]) + float64(bExt[1])) * 0.5 - abs(aPos[1] - bPos[1])
  let oz = (float64(aExt[2]) + float64(bExt[2])) * 0.5 - abs(aPos[2] - bPos[2])
  (ox > tol) and (oy > tol) and (oz > tol)

proc makeStdCamera(eye, target, up: Vec3, vfovRad, nearM, farM: float32): Camera =
  Camera(
    eye: mathApi.worldPoint(eye[0], eye[1], eye[2]),
    target: mathApi.worldPoint(target[0], target[1], target[2]),
    up: mathApi.worldDirection(up[0], up[1], up[2]),
    vfovRad: vfovRad,
    nearM: nearM,
    farM: farM
  )

proc dropBoxFromShot(shot: Shot, dropId: string): Shot =
  result = shot
  result.boxes = @[]
  for b in shot.boxes:
    if string(b.id) != dropId:
      result.boxes.add(b)
  result.tracks = @[]
  for t in shot.tracks:
    if string(t.target) != dropId:
      result.tracks.add(t)
  result.bindings = @[]
  for bnd in shot.bindings:
    if string(bnd.parent) != dropId and string(bnd.child) != dropId:
      result.bindings.add(bnd)

proc renderAndInspectFrame(
    snap: Snapshot,
    width, height: int32,
    opts: inspectApi.InspectOptions,
    scratch: var refApi.RenderScratch,
    imgBuf: var Image,
    v: var seq[Violation]
): bool =
  let drawIssues = refApi.drawInto(snap, width, height, imgBuf, scratch)
  if hasErrorIssues(drawIssues):
    v.addIssuesAsViolations(drawIssues, fcBackend)
    return false
  let inspIssues = inspectApi.inspectWithOptions(snap, imgBuf, opts)
  if hasErrorIssues(inspIssues):
    v.addIssuesAsViolations(inspIssues, fcAppearance)
    return false
  true

proc sampleAllFrames(plan: Plan, v: var seq[Violation]): seq[Snapshot] =
  let cpRep = samplerApi.preparePlan(plan)
  if hasErrorIssues(cpRep.issues):
    v.addIssuesAsViolations(cpRep.issues, fcTemporal)
    return @[]
  result = newSeqOfCap[Snapshot](plan.shot.frames)
  for f in 0 ..< int(plan.shot.frames):
    let tRep = clockApi.tickAt(int64(f), plan.shot.rate)
    if hasErrorIssues(tRep.issues):
      v.addIssuesAsViolations(tRep.issues, fcTemporal)
      return @[]
    let sRep = samplerApi.samplePrepared(cpRep.value, tRep.value)
    if hasErrorIssues(sRep.issues):
      v.addIssuesAsViolations(sRep.issues, fcTemporal)
      return @[]
    result.add(sRep.value)

# ---------------------------------------------------------------------------
# Brief 1: hinged_door — Door with a moving hinge
# ---------------------------------------------------------------------------

const HingedDoorRequired* = @["floor", "frame_left", "frame_right", "hinge", "door_panel"]

proc buildHingedDoorShot*(
    openDelayFrames: int64 = 12'i64,
    swingDepthM: float32 = 0.90'f32,
    injectDiscontinuity: bool = false
): Report[Shot] =
  let cam = makeStdCamera(
    eye = [0.0'f32, 2.2'f32, 7.2'f32],
    target = [0.0'f32, 1.0'f32, 0.2'f32],
    up = [0.0'f32, 1.0'f32, 0.0'f32],
    vfovRad = 0.62'f32,
    nearM = 0.1'f32,
    farM = 40.0'f32
  )
  var b = authorApi.initShot("hinged_door", Rate(num: 30, den: 1), 120'i32, cam)

  discard b.box("floor", mathApi.worldPoint(0.0'f32, -0.05'f32, 0.0'f32),
                [10.0'f32, 0.10'f32, 10.0'f32], [0.14'f32, 0.16'f32, 0.20'f32])
  discard b.box("frame_left", mathApi.worldPoint(-0.90'f32, 1.0'f32, 0.0'f32),
                [0.20'f32, 2.0'f32, 0.24'f32], [0.35'f32, 0.38'f32, 0.42'f32])
  discard b.box("frame_right", mathApi.worldPoint(0.90'f32, 1.0'f32, 0.0'f32),
                [0.20'f32, 2.0'f32, 0.24'f32], [0.35'f32, 0.38'f32, 0.42'f32])
  let hinge = b.box("hinge", mathApi.worldPoint(-0.75'f32, 1.0'f32, 0.0'f32),
                    [0.14'f32, 1.8'f32, 0.14'f32], [0.85'f32, 0.65'f32, 0.12'f32])
  let door = b.box("door_panel", mathApi.worldPoint(0.0'f32, 1.0'f32, 0.0'f32),
                   [1.36'f32, 1.8'f32, 0.12'f32], [0.65'f32, 0.26'f32, 0.12'f32])

  let startEv    = b.at("start", 0)
  let unlatch    = b.after("unlatch", startEv, openDelayFrames)
  let openHalf   = b.after("open_half", unlatch, 18)
  let openFull   = b.after("open_full", openHalf, 18)
  let holdEnd    = b.after("hold_end", openFull, 24)
  let closeHalf  = b.after("close_half", holdEnd, 18)
  let latched    = b.after("latched", closeHalf, 18)
  let endShot    = b.at("end_shot", 120)

  let midZ = swingDepthM * 0.5'f32
  let jumpStartZ = if injectDiscontinuity: midZ + 0.5'f32 else: midZ

  b.move(hinge, unlatch, openHalf,
         mathApi.worldPoint(-0.75'f32, 1.0'f32, 0.0'f32),
         mathApi.worldPoint(-0.75'f32, 1.0'f32, midZ))
  b.move(hinge, openHalf, openFull,
         mathApi.worldPoint(-0.75'f32, 1.0'f32, jumpStartZ),
         mathApi.worldPoint(-0.75'f32, 1.0'f32, swingDepthM))
  b.move(hinge, holdEnd, closeHalf,
         mathApi.worldPoint(-0.75'f32, 1.0'f32, swingDepthM),
         mathApi.worldPoint(-0.75'f32, 1.0'f32, midZ))
  b.move(hinge, closeHalf, latched,
         mathApi.worldPoint(-0.75'f32, 1.0'f32, midZ),
         mathApi.worldPoint(-0.75'f32, 1.0'f32, 0.0'f32))

  b.attach(hinge, door, startEv, endShot, mathApi.localOffset(0.75'f32, 0.0'f32, 0.0'f32))
  b.finish()

proc verifyHingedDoor(
    shot: Shot,
    name: string,
    minClearanceZ: float64,
    width, height: int32,
    expectedShiftFromBase: int64 = -1'i64,
    baseSnaps: seq[Snapshot] = @[],
    baseCues: Table[string, int64] = initTable[string, int64]()
): tuple[outcome: RevisionOutcome, plan: Plan, snaps: seq[Snapshot]] =
  let t0 = getMonoTime()
  var v: seq[Violation] = @[]
  var rendered = 0

  let planRep = plannerApi.resolve(shot)
  if hasErrorIssues(planRep.issues):
    v.addIssuesAsViolations(planRep.issues, fcTemporal)
    return (RevisionOutcome(name: name, passed: false, elapsedMs: elapsedMsSince(t0), violations: v), Plan(), @[])

  let plan = planRep.value
  let snaps = sampleAllFrames(plan, v)
  if snaps.len == 0:
    return (RevisionOutcome(name: name, passed: false, elapsedMs: elapsedMsSince(t0), violations: v), plan, @[])

  let cues = cueFrameMap(plan)
  let openFullF = cues.getOrDefault("open_full", -1'i64)
  let holdEndF = cues.getOrDefault("hold_end", -1'i64)
  let latchedF = cues.getOrDefault("latched", -1'i64)

  if not checkRequiredObjects(snaps[0], HingedDoorRequired, v):
    return (RevisionOutcome(name: name, passed: false, framesEvaluated: snaps.len, elapsedMs: elapsedMsSince(t0), violations: v), plan, snaps)

  for f, snap in snaps:
    let h = instancePos(snap, "hinge")
    let d = instancePos(snap, "door_panel")
    let fl = instancePos(snap, "frame_left")
    let fr = instancePos(snap, "frame_right")
    if not (h.found and d.found and fl.found and fr.found):
      v.addViolation(fcEvaluation, "REF001", "hinged_door", "Missing required entity at frame " & $f)
      break
    # Rigid hinge attachment check
    let gap = sqrt((d.pos[0] - (h.pos[0] + 0.75))^2 + (d.pos[1] - h.pos[1])^2 + (d.pos[2] - h.pos[2])^2)
    if gap > PositionTolM:
      v.addViolation(fcGeometry, "BIND001", "door_panel",
        fmt"Door detached from hinge at frame {f}: gap={gap:.6f} m.")
      break
    # Frame collision freedom
    if boxesOverlap3D(d.pos, d.inst.extent, fl.pos, fl.inst.extent, PositionTolM) or
       boxesOverlap3D(d.pos, d.inst.extent, fr.pos, fr.inst.extent, PositionTolM):
      v.addViolation(fcGeometry, "CONTACT001", "door_panel",
        fmt"Door penetrates doorframe at frame {f}.")
      break
    # Clearance hold check
    if openFullF >= 0 and holdEndF >= 0 and int64(f) >= openFullF and int64(f) <= holdEndF:
      if d.pos[2] < minClearanceZ - PositionTolM:
        v.addViolation(fcGeometry, "CONTACT001", "door_panel",
          fmt"Door clearance Z={d.pos[2]:.4f} m below required {minClearanceZ:.4f} m at frame {f}.")
        break

  # Latch contact at frame 0 and final frame (or latched frame if < frames)
  let checkLatchIdx = if latchedF >= 0 and latchedF < int64(snaps.len): int(latchedF) else: snaps.len - 1
  for lf in [0, checkLatchIdx]:
    let d = instancePos(snaps[lf], "door_panel")
    if lf == 0 or (latchedF < int64(snaps.len)):
      if abs(d.pos[2]) > PositionTolM or abs(d.pos[0]) > PositionTolM:
        v.addViolation(fcGeometry, "CONTACT001", "door_panel",
          fmt"Door failed latch contact at frame {lf}: pos=({d.pos[0]:.5f},{d.pos[2]:.5f}).")

  # Shift comparison for Rev 1 (+12 frame opening delay)
  if expectedShiftFromBase > 0 and baseSnaps.len > 0:
    for cname in ["unlatch", "open_half", "open_full", "hold_end", "close_half", "latched"]:
      if cname in baseCues and cname in cues:
        if cues[cname] != baseCues[cname] + expectedShiftFromBase:
          v.addViolation(fcTemporal, "TIME003", cname,
            fmt"Cue '{cname}' shifted to {cues[cname]}, expected {baseCues[cname] + expectedShiftFromBase}.")
    let shift = int(expectedShiftFromBase)
    for f in 12 ..< min(baseSnaps.len - shift, snaps.len - shift):
      let bd = instancePos(baseSnaps[f], "door_panel")
      let rd = instancePos(snaps[f + shift], "door_panel")
      let dg = sqrt((rd.pos[0] - bd.pos[0])^2 + (rd.pos[1] - bd.pos[1])^2 + (rd.pos[2] - bd.pos[2])^2)
      if dg > PositionTolM:
        v.addViolation(fcTemporal, "CONTACT001", "door_panel",
          fmt"Shifted door pose mismatch at base frame {f} -> {f + shift}: gap={dg:.6f} m.")
        break

  # Render & inspect key frames
  var scratch: refApi.RenderScratch
  var imgBuf: Image
  let opts = inspectApi.defaultInspectOptions()
  let keyFrames = @[0, max(0, min(snaps.len - 1, int(openFullF))), snaps.len - 1]
  for kf in keyFrames:
    inc rendered
    discard renderAndInspectFrame(snaps[kf], width, height, opts, scratch, imgBuf, v)

  let outc = RevisionOutcome(
    name: name,
    passed: v.len == 0,
    framesEvaluated: snaps.len,
    framesRendered: rendered,
    elapsedMs: elapsedMsSince(t0),
    violations: v,
    notes: fmt"minClearanceZ={minClearanceZ:.2f}m, openFull={openFullF}, latched={latchedF}"
  )
  (outc, plan, snaps)

proc evalHingedDoor*(width, height: int32): BriefResult =
  let t0 = getMonoTime()
  result.id = "hinged_door"
  result.title = "Door with a moving hinge"
  result.requiredObjects = HingedDoorRequired

  let baseShotRep = buildHingedDoorShot(openDelayFrames = 12, swingDepthM = 0.90'f32)
  let baseRes = verifyHingedDoor(baseShotRep.value, "baseline", 0.90, width, height)
  result.baseline = baseRes.outcome

  let rev1ShotRep = buildHingedDoorShot(openDelayFrames = 24, swingDepthM = 0.90'f32)
  let rev1Res = verifyHingedDoor(rev1ShotRep.value, "rev1_delay_plus_12", 0.90, width, height,
                                 expectedShiftFromBase = 12, baseSnaps = baseRes.snaps,
                                 baseCues = cueFrameMap(baseRes.plan))
  result.revision1 = rev1Res.outcome

  let rev2ShotRep = buildHingedDoorShot(openDelayFrames = 12, swingDepthM = 1.35'f32)
  let rev2Res = verifyHingedDoor(rev2ShotRep.value, "rev2_wider_clearance", 1.35, width, height)
  result.revision2 = rev2Res.outcome

  # Adversarial trap: track discontinuity caught by planner (TRACK001)
  let trapT0 = getMonoTime()
  let badShotRep = buildHingedDoorShot(openDelayFrames = 12, swingDepthM = 0.90'f32, injectDiscontinuity = true)
  let badPlanRep = plannerApi.resolve(badShotRep.value)
  var codes: seq[string] = @[]
  var localized = false
  for iss in badPlanRep.issues:
    codes.add(iss.code)
    if iss.code == "TRACK001" and string(iss.subject) == "hinge":
      localized = true
  result.adversarialTrap = TrapOutcome(
    name: "swing_track_discontinuity",
    category: fcTemporal,
    expectedCode: "TRACK001",
    observedCodes: codes,
    caught: "TRACK001" in codes,
    localized: localized,
    elapsedMs: elapsedMsSince(trapT0)
  )

  # Anti-cheat: removing door_panel must fail verifier
  let cheatedShot = dropBoxFromShot(baseShotRep.value, "door_panel")
  let cheatRes = verifyHingedDoor(cheatedShot, "anti_cheat", 0.90, width, height)
  result.antiCheatCaught = not cheatRes.outcome.passed

  result.totalFramesRendered = result.baseline.framesRendered + result.revision1.framesRendered + result.revision2.framesRendered
  result.totalElapsedMs = elapsedMsSince(t0)
  result.passed = result.baseline.passed and result.revision1.passed and result.revision2.passed and
                  result.adversarialTrap.caught and result.antiCheatCaught

# ---------------------------------------------------------------------------
# Brief 2: gripper_transfer — Dual-finger symmetric gripper
# ---------------------------------------------------------------------------

const GripperRequired* = @["floor", "gantry", "finger_left", "finger_right", "payload"]

proc buildGripperShot*(
    payloadWidthM: float32 = 0.40'f32,
    graspSettleFrames: int64 = 10'i64,
    crushPenetrationM: float32 = 0.0'f32
): Report[Shot] =
  let cam = makeStdCamera(
    eye = [0.0'f32, 2.1'f32, 6.2'f32],
    target = [0.0'f32, 0.85'f32, 0.0'f32],
    up = [0.0'f32, 1.0'f32, 0.0'f32],
    vfovRad = 0.62'f32,
    nearM = 0.1'f32,
    farM = 40.0'f32
  )
  var b = authorApi.initShot("gripper_transfer", Rate(num: 30, den: 1), 130'i32, cam)

  let fingerW = 0.10'f32
  let openOff = payloadWidthM * 0.5'f32 + fingerW * 0.5'f32 + 0.18'f32
  let closedOff = payloadWidthM * 0.5'f32 + fingerW * 0.5'f32 - crushPenetrationM

  discard b.box("floor", mathApi.worldPoint(0.0'f32, -0.05'f32, 0.0'f32),
                [10.0'f32, 0.10'f32, 10.0'f32], [0.12'f32, 0.15'f32, 0.20'f32])
  let gantry = b.box("gantry", mathApi.worldPoint(-0.8'f32, 1.20'f32, 0.0'f32),
                     [1.10'f32, 0.16'f32, 0.35'f32], [0.22'f32, 0.55'f32, 0.65'f32])
  let fLeft = b.box("finger_left", mathApi.worldPoint(-0.8'f32 - openOff, 0.94'f32, 0.0'f32),
                    [fingerW, 0.36'f32, 0.30'f32], [0.85'f32, 0.78'f32, 0.18'f32])
  let fRight = b.box("finger_right", mathApi.worldPoint(-0.8'f32 + openOff, 0.94'f32, 0.0'f32),
                     [fingerW, 0.36'f32, 0.30'f32], [0.85'f32, 0.78'f32, 0.18'f32])
  let payload = b.box("payload", mathApi.worldPoint(-0.8'f32, 0.20'f32, 0.0'f32),
                      [payloadWidthM, 0.40'f32, 0.40'f32], [0.90'f32, 0.32'f32, 0.08'f32])

  let startEv   = b.at("start", 0)
  let descend   = b.after("descend", startEv, 16)
  let grasp     = b.after("grasp", descend, graspSettleFrames)
  let liftHi    = b.after("lift_hi", grasp, 18)
  let across    = b.after("across", liftHi, 24)
  let place     = b.after("place", across, 18)
  let releaseEv = b.after("release", place, 8)
  let openDone  = b.after("open_done", releaseEv, 8)
  let retract   = b.after("retract", openDone, 14)

  # Gantry motion
  b.move(gantry, startEv, descend,
         mathApi.worldPoint(-0.8'f32, 1.20'f32, 0.0'f32),
         mathApi.worldPoint(-0.8'f32, 0.52'f32, 0.0'f32))
  b.move(gantry, grasp, liftHi,
         mathApi.worldPoint(-0.8'f32, 0.52'f32, 0.0'f32),
         mathApi.worldPoint(-0.8'f32, 1.30'f32, 0.0'f32))
  b.move(gantry, liftHi, across,
         mathApi.worldPoint(-0.8'f32, 1.30'f32, 0.0'f32),
         mathApi.worldPoint(0.8'f32, 1.30'f32, 0.0'f32))
  b.move(gantry, across, place,
         mathApi.worldPoint(0.8'f32, 1.30'f32, 0.0'f32),
         mathApi.worldPoint(0.8'f32, 0.52'f32, 0.0'f32))
  b.move(gantry, openDone, retract,
         mathApi.worldPoint(0.8'f32, 0.52'f32, 0.0'f32),
         mathApi.worldPoint(0.8'f32, 1.20'f32, 0.0'f32))

  # Symmetric left & right finger tracks (finger center is 0.26 m below gantry center)
  let fyHi = 0.94'f32
  let fyLo = 0.26'f32
  let fyLift = 1.04'f32
  for (fRef, sign) in [(fLeft, -1.0'f32), (fRight, 1.0'f32)]:
    b.move(fRef, startEv, descend,
           mathApi.worldPoint(-0.8'f32 + sign * openOff, fyHi, 0.0'f32),
           mathApi.worldPoint(-0.8'f32 + sign * openOff, fyLo, 0.0'f32))
    b.move(fRef, descend, grasp,
           mathApi.worldPoint(-0.8'f32 + sign * openOff, fyLo, 0.0'f32),
           mathApi.worldPoint(-0.8'f32 + sign * closedOff, fyLo, 0.0'f32))
    b.move(fRef, grasp, liftHi,
           mathApi.worldPoint(-0.8'f32 + sign * closedOff, fyLo, 0.0'f32),
           mathApi.worldPoint(-0.8'f32 + sign * closedOff, fyLift, 0.0'f32))
    b.move(fRef, liftHi, across,
           mathApi.worldPoint(-0.8'f32 + sign * closedOff, fyLift, 0.0'f32),
           mathApi.worldPoint(0.8'f32 + sign * closedOff, fyLift, 0.0'f32))
    b.move(fRef, across, place,
           mathApi.worldPoint(0.8'f32 + sign * closedOff, fyLift, 0.0'f32),
           mathApi.worldPoint(0.8'f32 + sign * closedOff, fyLo, 0.0'f32))
    b.move(fRef, releaseEv, openDone,
           mathApi.worldPoint(0.8'f32 + sign * closedOff, fyLo, 0.0'f32),
           mathApi.worldPoint(0.8'f32 + sign * openOff, fyLo, 0.0'f32))
    b.move(fRef, openDone, retract,
           mathApi.worldPoint(0.8'f32 + sign * openOff, fyLo, 0.0'f32),
           mathApi.worldPoint(0.8'f32 + sign * openOff, fyHi, 0.0'f32))

  b.attach(gantry, payload, grasp, releaseEv, mathApi.localOffset(0.0'f32, -0.32'f32, 0.0'f32))
  b.finish()

proc verifyGripper(
    shot: Shot,
    name: string,
    expectedPayloadW: float64,
    width, height: int32,
    expectedGraspShift: int64 = 0'i64,
    baseCues: Table[string, int64] = initTable[string, int64]()
): tuple[outcome: RevisionOutcome, plan: Plan] =
  let t0 = getMonoTime()
  var v: seq[Violation] = @[]
  var rendered = 0

  let planRep = plannerApi.resolve(shot)
  if hasErrorIssues(planRep.issues):
    v.addIssuesAsViolations(planRep.issues, fcGeometry)
    return (RevisionOutcome(name: name, passed: false, elapsedMs: elapsedMsSince(t0), violations: v), Plan())

  let plan = planRep.value
  let snaps = sampleAllFrames(plan, v)
  if snaps.len == 0:
    return (RevisionOutcome(name: name, passed: false, elapsedMs: elapsedMsSince(t0), violations: v), plan)

  if not checkRequiredObjects(snaps[0], GripperRequired, v):
    return (RevisionOutcome(name: name, passed: false, framesEvaluated: snaps.len, elapsedMs: elapsedMsSince(t0), violations: v), plan)

  let cues = cueFrameMap(plan)
  let graspF = cues.getOrDefault("grasp", -1'i64)
  let acrossF = cues.getOrDefault("across", -1'i64)
  let releaseF = cues.getOrDefault("release", -1'i64)
  let retractF = cues.getOrDefault("retract", -1'i64)

  if expectedGraspShift > 0 and baseCues.len > 0:
    for cname in ["grasp", "lift_hi", "across", "place", "release", "retract"]:
      if cname in baseCues and cname in cues:
        if cues[cname] != baseCues[cname] + expectedGraspShift:
          v.addViolation(fcTemporal, "TIME003", cname,
            fmt"Cue '{cname}' shifted to {cues[cname]}, expected {baseCues[cname] + expectedGraspShift}.")

  for f, snap in snaps:
    let g = instancePos(snap, "gantry")
    let fl = instancePos(snap, "finger_left")
    let fr = instancePos(snap, "finger_right")
    let p = instancePos(snap, "payload")
    if not (g.found and fl.found and fr.found and p.found):
      v.addViolation(fcEvaluation, "REF001", "gripper_transfer", "Missing entity at frame " & $f)
      break

    # Symmetry invariant: |leftX + rightX - 2*centerX| <= 1e-5
    let symErr = abs(fl.pos[0] + fr.pos[0] - 2.0 * g.pos[0])
    if symErr > PositionTolM or abs(fl.pos[1] - fr.pos[1]) > PositionTolM:
      v.addViolation(fcGeometry, "CONTACT001", "finger_left",
        fmt"Gripper symmetry violated at frame {f}: |L+R-2C|={symErr:.6f} m.")
      break

    # Zero crush penetration: inner gap between fingers >= payloadWidth - 1e-5
    let innerGap = (fr.pos[0] - float64(fr.inst.extent[0]) * 0.5) -
                   (fl.pos[0] + float64(fl.inst.extent[0]) * 0.5)
    if innerGap < expectedPayloadW - PositionTolM:
      v.addViolation(fcGeometry, "CONTACT001", "payload",
        fmt"Gripper crushes payload at frame {f}: innerGap={innerGap:.5f} m < payloadW={expectedPayloadW:.5f} m.")
      break

    # Exact flush grasp contact + payload attachment while locked
    if graspF >= 0 and releaseF >= 0 and int64(f) >= graspF and int64(f) < releaseF:
      if abs(innerGap - expectedPayloadW) > PositionTolM:
        v.addViolation(fcGeometry, "CONTACT001", "payload",
          fmt"Grasp contact gap at frame {f}: innerGap={innerGap:.5f} m vs payloadW={expectedPayloadW:.5f} m.")
        break
      let attachGap = sqrt((p.pos[0] - g.pos[0])^2 + (p.pos[1] - (g.pos[1] - 0.32))^2 + (p.pos[2] - g.pos[2])^2)
      if attachGap > PositionTolM:
        v.addViolation(fcGeometry, "BIND001", "payload",
          fmt"Payload detached during transfer at frame {f}: gap={attachGap:.6f} m.")
        break

    # Floor clearance
    let payloadBottom = p.pos[1] - float64(p.inst.extent[1]) * 0.5
    if payloadBottom < -PositionTolM:
      v.addViolation(fcGeometry, "CONTACT001", "payload",
        fmt"Payload penetrates floor at frame {f}: bottom={payloadBottom:.6f} m.")
      break

  # Payload landed cleanly at (+0.8, 0.2)
  let endP = instancePos(snaps[^1], "payload")
  if abs(endP.pos[0] - 0.8) > PositionTolM or abs(endP.pos[1] - 0.2) > PositionTolM:
    v.addViolation(fcGeometry, "CONTACT001", "payload",
      fmt"Payload failed destination landing: ({endP.pos[0]:.4f}, {endP.pos[1]:.4f}).")

  var scratch: refApi.RenderScratch
  var imgBuf: Image
  let opts = inspectApi.defaultInspectOptions()
  for kf in @[0, max(0, int(graspF)), max(0, int(acrossF)), min(snaps.len - 1, max(0, int(retractF)))]:
    inc rendered
    discard renderAndInspectFrame(snaps[kf], width, height, opts, scratch, imgBuf, v)

  let outc = RevisionOutcome(
    name: name,
    passed: v.len == 0,
    framesEvaluated: snaps.len,
    framesRendered: rendered,
    elapsedMs: elapsedMsSince(t0),
    violations: v,
    notes: fmt"payloadW={expectedPayloadW:.2f}m, grasp={graspF}, release={releaseF}"
  )
  (outc, plan)

proc evalGripperTransfer*(width, height: int32): BriefResult =
  let t0 = getMonoTime()
  result.id = "gripper_transfer"
  result.title = "Dual-finger symmetric gripper transfer"
  result.requiredObjects = GripperRequired

  let baseShot = buildGripperShot(payloadWidthM = 0.40'f32, graspSettleFrames = 10).value
  let baseRes = verifyGripper(baseShot, "baseline", 0.40, width, height)
  result.baseline = baseRes.outcome

  let rev1Shot = buildGripperShot(payloadWidthM = 0.60'f32, graspSettleFrames = 10).value
  let rev1Res = verifyGripper(rev1Shot, "rev1_wider_payload", 0.60, width, height)
  result.revision1 = rev1Res.outcome

  let rev2Shot = buildGripperShot(payloadWidthM = 0.40'f32, graspSettleFrames = 22).value
  let rev2Res = verifyGripper(rev2Shot, "rev2_slower_grasp_settle", 0.40, width, height,
                              expectedGraspShift = 12, baseCues = cueFrameMap(baseRes.plan))
  result.revision2 = rev2Res.outcome

  # Adversarial trap: finger crush penetration caught by factual verifier (CONTACT001)
  let trapT0 = getMonoTime()
  let crushShot = buildGripperShot(payloadWidthM = 0.40'f32, graspSettleFrames = 10, crushPenetrationM = 0.08'f32).value
  let crushRes = verifyGripper(crushShot, "trap_crush", 0.40, width, height)
  var codes: seq[string] = @[]
  var localized = false
  for viol in crushRes.outcome.violations:
    codes.add(viol.code)
    if viol.code == "CONTACT001" and viol.localized:
      localized = true
  result.adversarialTrap = TrapOutcome(
    name: "finger_crush_penetration",
    category: fcGeometry,
    expectedCode: "CONTACT001",
    observedCodes: codes,
    caught: "CONTACT001" in codes,
    localized: localized,
    elapsedMs: elapsedMsSince(trapT0)
  )

  # Anti-cheat: deleting finger_left fails verifier
  let cheatShot = dropBoxFromShot(baseShot, "finger_left")
  let cheatRes = verifyGripper(cheatShot, "anti_cheat", 0.40, width, height)
  result.antiCheatCaught = not cheatRes.outcome.passed

  result.totalFramesRendered = result.baseline.framesRendered + result.revision1.framesRendered + result.revision2.framesRendered
  result.totalElapsedMs = elapsedMsSince(t0)
  result.passed = result.baseline.passed and result.revision1.passed and result.revision2.passed and
                  result.adversarialTrap.caught and result.antiCheatCaught

# ---------------------------------------------------------------------------
# Brief 3: flexing_fin — Procedurally flexing fin (kernel + scene + oracle)
# ---------------------------------------------------------------------------

const FlexingFinRequired* = @["floor", "fin_base", "fin_mid", "fin_tip"]

proc buildFlexingFinKernel*(freq, phase, amp: float32): Report[Kernel] =
  ## Procedural fin surface:
  ##   s = freq * t + phase
  ##   w(s) = s - 0.16666667 * s^3   (smooth cubic wave)
  ##   F(x, y, z, t) = y - amp * x * x * w(s)
  let expr =
    "y - " & kernelApi.formatFloat32Literal(amp) & " * x * x * ((" &
    kernelApi.formatFloat32Literal(freq) & " * t + " & kernelApi.formatFloat32Literal(phase) & ") - " &
    "0.16666667'f32 * (" &
    kernelApi.formatFloat32Literal(freq) & " * t + " & kernelApi.formatFloat32Literal(phase) & ") * (" &
    kernelApi.formatFloat32Literal(freq) & " * t + " & kernelApi.formatFloat32Literal(phase) & ") * (" &
    kernelApi.formatFloat32Literal(freq) & " * t + " & kernelApi.formatFloat32Literal(phase) & "))"
  kernelApi.parseFieldExpr("flexing_fin", expr, "eval/flexing_fin.field")

proc finOracle64(x, y, z, t, freq, phase, amp: float64): tuple[val: float64, d: array[4, float64], tipY: float64] =
  let s = freq * t + phase
  let c3 = 0.16666667'f64
  let w = s - c3 * s * s * s
  let dw = 1.0'f64 - 3.0'f64 * c3 * s * s
  let bend = amp * x * x * w
  let val = y - bend
  let dx = -2.0'f64 * amp * x * w
  let dy = 1.0'f64
  let dz = 0.0'f64
  let dt = -amp * x * x * dw * freq
  (val, [dx, dy, dz, dt], amp * w)

proc buildFlexingFinShot*(freq, phase, amp: float32): Report[Shot] =
  let cam = makeStdCamera(
    eye = [0.6'f32, 1.5'f32, 4.8'f32],
    target = [0.5'f32, 0.8'f32, 0.0'f32],
    up = [0.0'f32, 1.0'f32, 0.0'f32],
    vfovRad = 0.60'f32,
    nearM = 0.1'f32,
    farM = 40.0'f32
  )
  var b = authorApi.initShot("flexing_fin", Rate(num: 30, den: 1), 60'i32, cam)

  let y0Mid = float32(0.8 + finOracle64(0.5, 0.0, 0.0, 0.0, freq, phase, amp).val * -1.0)
  let y1Mid = float32(0.8 + finOracle64(0.5, 0.0, 0.0, 1.0, freq, phase, amp).val * -1.0)
  let y0Tip = float32(0.8 + finOracle64(1.0, 0.0, 0.0, 0.0, freq, phase, amp).tipY)
  let y1Tip = float32(0.8 + finOracle64(1.0, 0.0, 0.0, 1.0, freq, phase, amp).tipY)

  discard b.box("floor", mathApi.worldPoint(0.0'f32, -0.05'f32, 0.0'f32),
                [10.0'f32, 0.10'f32, 10.0'f32], [0.12'f32, 0.15'f32, 0.20'f32])
  discard b.box("fin_base", mathApi.worldPoint(0.0'f32, 0.80'f32, 0.0'f32),
                [0.24'f32, 0.24'f32, 0.42'f32], [0.20'f32, 0.45'f32, 0.72'f32])
  let mid = b.box("fin_mid", mathApi.worldPoint(0.50'f32, y0Mid, 0.0'f32),
                  [0.44'f32, 0.14'f32, 0.36'f32], [0.18'f32, 0.65'f32, 0.78'f32])
  let tip = b.box("fin_tip", mathApi.worldPoint(1.00'f32, y0Tip, 0.0'f32),
                  [0.40'f32, 0.10'f32, 0.30'f32], [0.22'f32, 0.85'f32, 0.68'f32])

  let tStart = b.at("start", 0)
  let tPeak  = b.after("peak", tStart, 30)
  let tEnd   = b.after("end_flex", tPeak, 30)

  b.move(mid, tStart, tPeak, mathApi.worldPoint(0.50'f32, y0Mid, 0.0'f32),
                             mathApi.worldPoint(0.50'f32, y1Mid, 0.0'f32))
  b.move(mid, tPeak, tEnd, mathApi.worldPoint(0.50'f32, y1Mid, 0.0'f32),
                           mathApi.worldPoint(0.50'f32, y0Mid, 0.0'f32))
  b.move(tip, tStart, tPeak, mathApi.worldPoint(1.00'f32, y0Tip, 0.0'f32),
                             mathApi.worldPoint(1.00'f32, y1Tip, 0.0'f32))
  b.move(tip, tPeak, tEnd, mathApi.worldPoint(1.00'f32, y1Tip, 0.0'f32),
                           mathApi.worldPoint(1.00'f32, y0Tip, 0.0'f32))
  b.finish()

proc verifyFlexingFin(
    shot: Shot,
    freq, phase, amp: float32,
    maxTipExcursion: float64,
    name: string,
    width, height: int32
): tuple[outcome: RevisionOutcome, tipSpeedAt0: float64, tipYAt0: float64] =
  let t0 = getMonoTime()
  var v: seq[Violation] = @[]
  var rendered = 0
  var tipSpeed0 = 0.0
  var tipY0 = 0.0

  let kRep = buildFlexingFinKernel(freq, phase, amp)
  if hasErrorIssues(kRep.issues):
    v.addIssuesAsViolations(kRep.issues, fcSyntax)
    return (RevisionOutcome(name: name, passed: false, elapsedMs: elapsedMsSince(t0), violations: v), 0.0, 0.0)
  let kern = kRep.value

  # Evaluate kernel across fin chord & time against independent float64 oracle
  var probesEvaluated = 0
  for ti in 0 .. 10:
    let tv = float32(ti) * 0.1'f32
    for xi in [0.25'f32, 0.5'f32, 1.0'f32]:
      let orc0 = finOracle64(float64(xi), 0.0, 0.0, float64(tv), float64(freq), float64(phase), float64(amp))
      let surfY = float32(-orc0.val)
      let orc = finOracle64(float64(xi), float64(surfY), 0.0, float64(tv), float64(freq), float64(phase), float64(amp))
      let jRep = kernelApi.evaluate(kern, [xi, surfY, 0.0'f32, tv])
      inc probesEvaluated
      if hasErrorIssues(jRep.issues):
        v.addIssuesAsViolations(jRep.issues, fcBackend)
        continue
      let j = jRep.value
      let tolV = KernelAbsTol + KernelRelTol * abs(orc.val)
      if abs(float64(j.value) - orc.val) > tolV:
        v.addViolation(fcGeometry, "NUM001", "flexing_fin",
          fmt"Primal value mismatch at x={xi},t={tv}: got {j.value} vs {orc.val}.")
      for lane in 0 .. 3:
        let tolD = KernelAbsTol + KernelRelTol * abs(orc.d[lane])
        if abs(float64(j.d[lane]) - orc.d[lane]) > tolD:
          v.addViolation(fcGeometry, "NUM001", "flexing_fin",
            fmt"Derivative lane {lane} mismatch at x={xi},t={tv}: got {j.d[lane]} vs {orc.d[lane]}.")
      let nsRep = kernelApi.normalAndSpeed(j, 1e-7'f32, Id("flexing_fin"))
      if hasErrorIssues(nsRep.issues):
        v.addIssuesAsViolations(nsRep.issues, fcGeometry)
      elif xi == 1.0'f32 and ti == 0:
        tipSpeed0 = float64(nsRep.value.speed)
        tipY0 = orc.tipY
      if xi == 1.0'f32 and abs(orc.tipY) > maxTipExcursion + 1e-5:
        v.addViolation(fcGeometry, "CONTACT001", "fin_tip",
          fmt"Fin tip excursion |{orc.tipY:.4f}| exceeds bound {maxTipExcursion:.4f} m at t={tv}.")

  # Plan, sample, render & inspect 3D fin assembly
  let planRep = plannerApi.resolve(shot)
  if hasErrorIssues(planRep.issues):
    v.addIssuesAsViolations(planRep.issues, fcTemporal)
  else:
    let snaps = sampleAllFrames(planRep.value, v)
    if snaps.len > 0 and checkRequiredObjects(snaps[0], FlexingFinRequired, v):
      var scratch: refApi.RenderScratch
      var imgBuf: Image
      let opts = inspectApi.defaultInspectOptions()
      for kf in @[0, 30, snaps.len - 1]:
        inc rendered
        discard renderAndInspectFrame(snaps[kf], width, height, opts, scratch, imgBuf, v)

  let outc = RevisionOutcome(
    name: name,
    passed: v.len == 0,
    framesEvaluated: probesEvaluated,
    framesRendered: rendered,
    elapsedMs: elapsedMsSince(t0),
    violations: v,
    notes: fmt"freq={freq:.2f}, phase={phase:.2f}, tipSpeed(0)={tipSpeed0:.4f}, tipY(0)={tipY0:.4f}"
  )
  (outc, tipSpeed0, tipY0)

proc evalFlexingFin*(width, height: int32): BriefResult =
  let t0 = getMonoTime()
  result.id = "flexing_fin"
  result.title = "Procedurally flexing fin"
  result.requiredObjects = FlexingFinRequired

  let baseShot = buildFlexingFinShot(0.5'f32, 0.0'f32, 0.35'f32).value
  let baseRes = verifyFlexingFin(baseShot, 0.5'f32, 0.0'f32, 0.35'f32, 0.45, "baseline", width, height)
  result.baseline = baseRes.outcome

  # Rev 1: double flex frequency -> normal speed at t=0 doubles!
  let rev1Shot = buildFlexingFinShot(1.0'f32, 0.0'f32, 0.35'f32).value
  var rev1Res = verifyFlexingFin(rev1Shot, 1.0'f32, 0.0'f32, 0.35'f32, 0.45, "rev1_double_frequency", width, height)
  if abs(rev1Res.tipSpeedAt0 - 2.0 * baseRes.tipSpeedAt0) > 1e-4:
    rev1Res.outcome.violations.addViolation(fcTemporal, "NUM001", "flexing_fin",
      fmt"Doubling frequency did not double tip normal speed: base={baseRes.tipSpeedAt0:.5f}, rev1={rev1Res.tipSpeedAt0:.5f}.")
    rev1Res.outcome.passed = false
  result.revision1 = rev1Res.outcome

  # Rev 2: shift phase & verify tip excursion bounds
  let rev2Shot = buildFlexingFinShot(0.5'f32, 0.35'f32, 0.35'f32).value
  var rev2Res = verifyFlexingFin(rev2Shot, 0.5'f32, 0.35'f32, 0.35'f32, 0.45, "rev2_phase_shift", width, height)
  if abs(rev2Res.tipYAt0 - baseRes.tipYAt0) < 0.05:
    rev2Res.outcome.violations.addViolation(fcTemporal, "NUM001", "flexing_fin",
      "Phase shift produced no measurable tip displacement change at t=0.")
    rev2Res.outcome.passed = false
  result.revision2 = rev2Res.outcome

  # Adversarial trap: unsupported sin(t) call caught with KERN001
  let trapT0 = getMonoTime()
  let badKern = kernelApi.parseFieldExpr("flexing_fin_bad", "y - 0.35 * x * x * sin(t)", "eval/flexing_fin.field")
  var codes: seq[string] = @[]
  var localized = false
  for iss in badKern.issues:
    codes.add(iss.code)
    if iss.code == "KERN001" and iss.source.line == 1 and iss.source.column > 0:
      localized = true
  result.adversarialTrap = TrapOutcome(
    name: "unsupported_sin_call",
    category: fcApiDiscovery,
    expectedCode: "KERN001",
    observedCodes: codes,
    caught: "KERN001" in codes,
    localized: localized,
    elapsedMs: elapsedMsSince(trapT0)
  )

  # Anti-cheat: removing fin_tip fails verifier
  let cheatShot = dropBoxFromShot(baseShot, "fin_tip")
  let cheatRes = verifyFlexingFin(cheatShot, 0.5'f32, 0.0'f32, 0.35'f32, 0.45, "anti_cheat", width, height)
  result.antiCheatCaught = not cheatRes.outcome.passed

  result.totalFramesRendered = result.baseline.framesRendered + result.revision1.framesRendered + result.revision2.framesRendered
  result.totalElapsedMs = elapsedMsSince(t0)
  result.passed = result.baseline.passed and result.revision1.passed and result.revision2.passed and
                  result.adversarialTrap.caught and result.antiCheatCaught

# ---------------------------------------------------------------------------
# Brief 4: localized_material — Targeted single-prop albedo edit
# ---------------------------------------------------------------------------

const LocalizedMatRequired* = @["floor", "cargo", "prop_b", "pillar"]

proc buildLocalizedMaterialShot*(
    propAAlbedo: Vec3 = [0.90'f32, 0.30'f32, 0.04'f32],
    propBAlbedo: Vec3 = [0.08'f32, 0.55'f32, 0.55'f32],
    pillarAlbedo: Vec3 = [0.45'f32, 0.45'f32, 0.50'f32]
): Report[Shot] =
  let cam = makeStdCamera(
    eye = [0.0'f32, 2.2'f32, 5.8'f32],
    target = [0.0'f32, 0.65'f32, 0.0'f32],
    up = [0.0'f32, 1.0'f32, 0.0'f32],
    vfovRad = 0.60'f32,
    nearM = 0.1'f32,
    farM = 40.0'f32
  )
  var b = authorApi.initShot("localized_material", Rate(num: 30, den: 1), 30'i32, cam)
  discard b.box("floor", mathApi.worldPoint(0.0'f32, -0.05'f32, 0.0'f32),
                [10.0'f32, 0.10'f32, 10.0'f32], [0.12'f32, 0.15'f32, 0.20'f32])
  discard b.box("cargo", mathApi.worldPoint(-1.1'f32, 0.40'f32, 0.2'f32),
                [0.80'f32, 0.80'f32, 0.80'f32], propAAlbedo)
  discard b.box("prop_b", mathApi.worldPoint(1.1'f32, 0.40'f32, 0.2'f32),
                [0.80'f32, 0.80'f32, 0.80'f32], propBAlbedo)
  discard b.box("pillar", mathApi.worldPoint(0.0'f32, 0.65'f32, -0.6'f32),
                [0.55'f32, 1.30'f32, 0.55'f32], pillarAlbedo)
  discard b.at("start", 0)
  b.finish()

proc verifyTargetOnlyImageDiff(
    baseImg, revImg: Image,
    revFrame: Snapshot,
    targetId: string,
    v: var seq[Violation]
) =
  var targetLabel = 0'u32
  for i, inst in revFrame.instances:
    if string(inst.id) == targetId:
      targetLabel = uint32(i + 1)
      break
  if targetLabel == 0'u32:
    v.addViolation(fcEvaluation, "REF001", targetId, "Target prop '" & targetId & "' missing.")
    return
  var labelDiffs, depthDiffs, nonTargetDiffs, targetDiffs, targetVisible = 0'i64
  for p in 0 ..< baseImg.rgba.len:
    if baseImg.labels[p] != revImg.labels[p]: inc labelDiffs
    if abs(float64(baseImg.depthM[p]) - float64(revImg.depthM[p])) > 1e-6: inc depthDiffs
    let ba = baseImg.rgba[p]
    let ra = revImg.rgba[p]
    let diff = abs(float64(ba[0]) - float64(ra[0])) > 1e-6 or
               abs(float64(ba[1]) - float64(ra[1])) > 1e-6 or
               abs(float64(ba[2]) - float64(ra[2])) > 1e-6
    if revImg.labels[p] == targetLabel:
      inc targetVisible
      if diff: inc targetDiffs
    elif diff:
      inc nonTargetDiffs

  if labelDiffs > 0:
    v.addViolation(fcAppearance, "VIEW001", targetId, fmt"Label plane changed at {labelDiffs} px.")
  if depthDiffs > 0:
    v.addViolation(fcAppearance, "VIEW001", targetId, fmt"Depth plane changed at {depthDiffs} px.")
  if nonTargetDiffs > 0:
    v.addViolation(fcAppearance, "VIEW001", targetId, fmt"Collateral color change outside '{targetId}' at {nonTargetDiffs} px.")
  if targetVisible == 0 or targetDiffs == 0:
    v.addViolation(fcAppearance, "VIEW001", targetId, fmt"Target '{targetId}' showed no visible color change.")

proc renderMatBaseline(shot: Shot, width, height: int32, name: string):
    tuple[outcome: RevisionOutcome, plan: Plan, snap: Snapshot, img: Image] =
  let t0 = getMonoTime()
  var v: seq[Violation] = @[]
  let planRep = plannerApi.resolve(shot)
  if hasErrorIssues(planRep.issues):
    v.addIssuesAsViolations(planRep.issues, fcGeometry)
    return (RevisionOutcome(name: name, passed: false, elapsedMs: elapsedMsSince(t0), violations: v), Plan(), Snapshot(), Image())
  let snapRep = samplerApi.sample(planRep.value, Tick(0))
  if hasErrorIssues(snapRep.issues):
    v.addIssuesAsViolations(snapRep.issues, fcTemporal)
    return (RevisionOutcome(name: name, passed: false, elapsedMs: elapsedMsSince(t0), violations: v), planRep.value, Snapshot(), Image())
  let snap = snapRep.value
  var img: Image
  var scratch: refApi.RenderScratch
  if checkRequiredObjects(snap, LocalizedMatRequired, v):
    discard renderAndInspectFrame(snap, width, height, inspectApi.defaultInspectOptions(), scratch, img, v)
  let outc = RevisionOutcome(
    name: name, passed: v.len == 0, framesEvaluated: 1, framesRendered: 1,
    elapsedMs: elapsedMsSince(t0), violations: v, notes: "all props visible & framed"
  )
  (outc, planRep.value, snap, img)

proc evalLocalizedMaterial*(width, height: int32): BriefResult =
  let t0 = getMonoTime()
  result.id = "localized_material"
  result.title = "Localized single-prop material edit"
  result.requiredObjects = LocalizedMatRequired

  let baseShot = buildLocalizedMaterialShot().value
  let baseRes = renderMatBaseline(baseShot, width, height, "baseline")
  result.baseline = baseRes.outcome

  # Rev 1: Recolor Prop A ("cargo") only — verified directly via Q.compareImages("albedo-only")!
  let rev1T0 = getMonoTime()
  let rev1Shot = buildLocalizedMaterialShot(propAAlbedo = [0.85'f32, 0.12'f32, 0.18'f32]).value
  let rev1Run = renderMatBaseline(rev1Shot, width, height, "rev1_recolor_prop_a")
  var v1 = rev1Run.outcome.violations
  let shotCmp1 = inspectApi.compareShots(baseRes.plan, rev1Run.plan, @[baseRes.snap], @[rev1Run.snap], "albedo-only")
  let imgCmp1 = inspectApi.compareImages(baseRes.img, rev1Run.img, baseRes.snap, rev1Run.snap, "albedo-only")
  v1.addIssuesAsViolations(shotCmp1, fcAppearance)
  v1.addIssuesAsViolations(imgCmp1, fcAppearance)
  result.revision1 = RevisionOutcome(
    name: "rev1_recolor_prop_a", passed: v1.len == 0, framesEvaluated: 1, framesRendered: 1,
    elapsedMs: elapsedMsSince(rev1T0), violations: v1, notes: "Q.compareImages(albedo-only) verified 0 collateral pixels"
  )

  # Rev 2: Recolor Prop B ("prop_b") only
  let rev2T0 = getMonoTime()
  let rev2Shot = buildLocalizedMaterialShot(propBAlbedo = [0.92'f32, 0.78'f32, 0.12'f32]).value
  let rev2Run = renderMatBaseline(rev2Shot, width, height, "rev2_recolor_prop_b")
  var v2 = rev2Run.outcome.violations
  verifyTargetOnlyImageDiff(baseRes.img, rev2Run.img, rev2Run.snap, "prop_b", v2)
  # Also confirm Q.compareImages("identical") detects that pixels did change (non-empty)
  let identCmp = inspectApi.compareImages(baseRes.img, rev2Run.img, baseRes.snap, rev2Run.snap, "identical")
  if identCmp.len == 0:
    v2.addViolation(fcAppearance, "VIEW001", "prop_b", "Expected rev2 image to differ from baseline on prop_b.")
  result.revision2 = RevisionOutcome(
    name: "rev2_recolor_prop_b", passed: v2.len == 0, framesEvaluated: 1, framesRendered: 1,
    elapsedMs: elapsedMsSince(rev2T0), violations: v2, notes: "prop_b isolated diff, 0 label/depth/non-target changes"
  )

  # Adversarial trap: collateral edit changing pillar alongside cargo -> caught by Q.compareImages("albedo-only")
  let trapT0 = getMonoTime()
  let badShot = buildLocalizedMaterialShot(
    propAAlbedo = [0.85'f32, 0.12'f32, 0.18'f32],
    pillarAlbedo = [0.10'f32, 0.90'f32, 0.10'f32]
  ).value
  let badRun = renderMatBaseline(badShot, width, height, "trap_collateral")
  let badCmp = inspectApi.compareImages(baseRes.img, badRun.img, baseRes.snap, badRun.snap, "albedo-only")
  var codes: seq[string] = @[]
  for iss in badCmp: codes.add(iss.code)
  result.adversarialTrap = TrapOutcome(
    name: "collateral_pillar_recolor",
    category: fcAppearance,
    expectedCode: "VIEW001",
    observedCodes: codes,
    caught: "VIEW001" in codes,
    localized: badCmp.len > 0,
    elapsedMs: elapsedMsSince(trapT0)
  )

  # Anti-cheat: deleting cargo fails verifier
  let cheatShot = dropBoxFromShot(baseShot, "cargo")
  let cheatRun = renderMatBaseline(cheatShot, width, height, "anti_cheat")
  result.antiCheatCaught = not cheatRun.outcome.passed

  result.totalFramesRendered = result.baseline.framesRendered + result.revision1.framesRendered + result.revision2.framesRendered + 1
  result.totalElapsedMs = elapsedMsSince(t0)
  result.passed = result.baseline.passed and result.revision1.passed and result.revision2.passed and
                  result.adversarialTrap.caught and result.antiCheatCaught

# ---------------------------------------------------------------------------
# Brief 5: orbit_visibility — Orbiting camera with hard visibility & 2px margin
# ---------------------------------------------------------------------------

const OrbitRequired* = @["floor", "core", "tower", "arm"]

proc buildOrbitAssemblyShot*(vfovRad: float32 = 0.65'f32): Report[Shot] =
  let cam = makeStdCamera(
    eye = [0.0'f32, 2.4'f32, 6.5'f32],
    target = [0.0'f32, 0.95'f32, 0.0'f32],
    up = [0.0'f32, 1.0'f32, 0.0'f32],
    vfovRad = vfovRad,
    nearM = 0.1'f32,
    farM = 40.0'f32
  )
  var b = authorApi.initShot("orbit_visibility", Rate(num: 30, den: 1), 36'i32, cam)
  discard b.box("floor", mathApi.worldPoint(0.0'f32, -0.05'f32, 0.0'f32),
                [14.0'f32, 0.10'f32, 14.0'f32], [0.12'f32, 0.15'f32, 0.20'f32])
  discard b.box("core", mathApi.worldPoint(0.0'f32, 0.45'f32, 0.0'f32),
                [0.90'f32, 0.90'f32, 0.90'f32], [0.22'f32, 0.55'f32, 0.72'f32])
  discard b.box("tower", mathApi.worldPoint(0.0'f32, 1.30'f32, 0.0'f32),
                [0.45'f32, 0.80'f32, 0.45'f32], [0.85'f32, 0.62'f32, 0.15'f32])
  discard b.box("arm", mathApi.worldPoint(0.45'f32, 1.85'f32, 0.0'f32),
                [1.15'f32, 0.28'f32, 0.30'f32], [0.90'f32, 0.28'f32, 0.14'f32])
  discard b.at("start", 0)
  b.finish()

proc runOrbitPass(
    shot: Shot,
    vfovRad: float32,
    width, height: int32,
    name: string,
    orbitSteps: int = 12
): tuple[outcome: RevisionOutcome, meanAssemblyCoverage: float64] =
  let t0 = getMonoTime()
  var v: seq[Violation] = @[]
  var rendered = 0
  var covSum = 0.0

  let planRep = plannerApi.resolve(shot)
  if hasErrorIssues(planRep.issues):
    v.addIssuesAsViolations(planRep.issues, fcGeometry)
    return (RevisionOutcome(name: name, passed: false, elapsedMs: elapsedMsSince(t0), violations: v), 0.0)

  let snapRep = samplerApi.sample(planRep.value, Tick(0))
  if hasErrorIssues(snapRep.issues):
    v.addIssuesAsViolations(snapRep.issues, fcTemporal)
    return (RevisionOutcome(name: name, passed: false, elapsedMs: elapsedMsSince(t0), violations: v), 0.0)

  let baseSnap = snapRep.value
  if not checkRequiredObjects(baseSnap, OrbitRequired, v):
    return (RevisionOutcome(name: name, passed: false, framesEvaluated: 1, elapsedMs: elapsedMsSince(t0), violations: v), 0.0)

  var scratch: refApi.RenderScratch
  var imgBuf: Image
  let opts = inspectApi.defaultInspectOptions()
  let radius = 6.5'f64

  for k in 0 ..< orbitSteps:
    let theta = (float64(k) / float64(orbitSteps)) * 2.0 * PI
    let eyeX = float32(radius * sin(theta))
    let eyeZ = float32(radius * cos(theta))
    var orbSnap = baseSnap
    orbSnap.tick = Tick(int64(k) * 4800'i64)
    orbSnap.camera = makeStdCamera(
      eye = [eyeX, 2.4'f32, eyeZ],
      target = [0.0'f32, 0.95'f32, 0.0'f32],
      up = [0.0'f32, 1.0'f32, 0.0'f32],
      vfovRad = vfovRad,
      nearM = 0.1'f32,
      farM = 40.0'f32
    )
    inc rendered
    discard renderAndInspectFrame(orbSnap, width, height, opts, scratch, imgBuf, v)
    let st = inspectApi.computeImageStats(orbSnap, imgBuf)
    for ist in st.instances:
      if string(ist.id) != "floor":
        covSum += ist.coverage

  let meanCov = covSum / float64(max(1, orbitSteps))
  let outc = RevisionOutcome(
    name: name,
    passed: v.len == 0,
    framesEvaluated: orbitSteps,
    framesRendered: rendered,
    elapsedMs: elapsedMsSince(t0),
    violations: v,
    notes: fmt"vfov={vfovRad:.2f} rad, orbitSteps={orbitSteps}, meanCov={meanCov * 100.0:.2f}%"
  )
  (outc, meanCov)

proc evalOrbitVisibility*(width, height: int32): BriefResult =
  let t0 = getMonoTime()
  result.id = "orbit_visibility"
  result.title = "Camera orbit with visibility & margin constraint"
  result.requiredObjects = OrbitRequired

  let baseShot = buildOrbitAssemblyShot(0.65'f32).value
  let baseRes = runOrbitPass(baseShot, 0.65'f32, width, height, "baseline")
  result.baseline = baseRes.outcome

  # Rev 1: Tighter FOV zoom (0.50 rad) — framing must still hold AND coverage increases!
  let rev1Shot = buildOrbitAssemblyShot(0.50'f32).value
  var rev1Res = runOrbitPass(rev1Shot, 0.50'f32, width, height, "rev1_tighter_zoom")
  if rev1Res.meanAssemblyCoverage <= baseRes.meanAssemblyCoverage:
    rev1Res.outcome.violations.addViolation(fcAppearance, "VIEW001", "camera",
      "Tighter FOV zoom did not increase assembly screen coverage.")
    rev1Res.outcome.passed = false
  result.revision1 = rev1Res.outcome

  # Rev 2: Deliberate too-tight zoom (0.16 rad) MUST trigger VIEW001, then repair to 0.54 rad passes!
  let rev2T0 = getMonoTime()
  let brokenRes = runOrbitPass(baseShot, 0.16'f32, width, height, "rev2_broken_zoom")
  var trapCodes: seq[string] = @[]
  var trapLoc = false
  for viol in brokenRes.outcome.violations:
    trapCodes.add(viol.code)
    if viol.code == "VIEW001" and viol.localized:
      trapLoc = true
  let repairedRes = runOrbitPass(baseShot, 0.54'f32, width, height, "rev2_repaired_zoom")
  var rev2Viols = repairedRes.outcome.violations
  if "VIEW001" notin trapCodes:
    rev2Viols.addViolation(fcEvaluation, "VIEW001", "camera",
      "Too-tight zoom (0.16 rad) failed to trigger VIEW001 before repair.")
  result.revision2 = RevisionOutcome(
    name: "rev2_overzoom_catch_and_repair",
    passed: ("VIEW001" in trapCodes) and repairedRes.outcome.passed,
    framesEvaluated: brokenRes.outcome.framesEvaluated + repairedRes.outcome.framesEvaluated,
    framesRendered: brokenRes.outcome.framesRendered + repairedRes.outcome.framesRendered,
    elapsedMs: elapsedMsSince(rev2T0),
    violations: rev2Viols,
    notes: "0.16 rad caught VIEW001, repaired at 0.54 rad"
  )

  result.adversarialTrap = TrapOutcome(
    name: "overtight_zoom_margin_clip",
    category: fcAppearance,
    expectedCode: "VIEW001",
    observedCodes: trapCodes,
    caught: "VIEW001" in trapCodes,
    localized: trapLoc,
    elapsedMs: brokenRes.outcome.elapsedMs
  )

  # Anti-cheat: removing arm fails verifier
  let cheatShot = dropBoxFromShot(baseShot, "arm")
  let cheatRes = runOrbitPass(cheatShot, 0.65'f32, width, height, "anti_cheat", orbitSteps = 1)
  result.antiCheatCaught = not cheatRes.outcome.passed

  result.totalFramesRendered = result.baseline.framesRendered + result.revision1.framesRendered + result.revision2.framesRendered
  result.totalElapsedMs = elapsedMsSince(t0)
  result.passed = result.baseline.passed and result.revision1.passed and result.revision2.passed and
                  result.adversarialTrap.caught and result.antiCheatCaught

# ---------------------------------------------------------------------------
# Brief 6: moving_implicit — Moving & expanding implicit surface
# ---------------------------------------------------------------------------

const MovingImplicitRequired* = @["moving_sphere_kernel"]

proc buildMovingSphereKernel*(velX, growthRate: float32): Report[Kernel] =
  let vx = kernelApi.formatFloat32Literal(velX)
  let gr = kernelApi.formatFloat32Literal(growthRate)
  let expr = "(x - " & vx & " * t) * (x - " & vx & " * t) + y * y + z * z - " &
             "(1.0'f32 + " & gr & " * t) * (1.0'f32 + " & gr & " * t)"
  kernelApi.parseFieldExpr("moving_sphere_kernel", expr, "eval/moving_implicit.field")

proc verifyMovingImplicit(
    kern: Kernel,
    velX, growthRate: float64,
    name: string
): RevisionOutcome =
  let t0 = getMonoTime()
  var v: seq[Violation] = @[]

  let valIssues = kernelApi.validate(kern)
  if hasErrorIssues(valIssues):
    v.addIssuesAsViolations(valIssues, fcSyntax)
    return RevisionOutcome(name: name, passed: false, elapsedMs: elapsedMsSince(t0), violations: v)

  # Analytic oracle probes: poles at t=0, t=0.5, negative coords, inside/outside boundary
  let probes = @[
    [1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],    # +X pole at t=0
    [-1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],   # -X pole at t=0
    [0.0'f32, 1.0'f32, 0.0'f32, 0.0'f32],    # +Y pole at t=0
    [float32(velX * 0.5 + 1.0 + growthRate * 0.5), 0.0'f32, 0.0'f32, 0.5'f32], # +X pole at t=0.5
    [-0.5'f32, -0.3'f32, 0.2'f32, 0.25'f32], # interior off-surface
    [3.5'f32, 1.2'f32, -1.7'f32, 0.4'f32]    # exterior off-surface
  ]

  for idx, p in probes:
    let x = float64(p[0]); let y = float64(p[1]); let z = float64(p[2]); let tv = float64(p[3])
    let q = x - velX * tv
    let r = 1.0 + growthRate * tv
    let refVal = q * q + y * y + z * z - r * r
    let refD = [2.0 * q, 2.0 * y, 2.0 * z, -2.0 * velX * q - 2.0 * growthRate * r]

    let jRep = kernelApi.evaluate(kern, p)
    if hasErrorIssues(jRep.issues):
      v.addIssuesAsViolations(jRep.issues, fcBackend)
      continue
    let j = jRep.value
    if abs(float64(j.value) - refVal) > KernelAbsTol + KernelRelTol * abs(refVal):
      v.addViolation(fcGeometry, "NUM001", "moving_sphere_kernel",
        fmt"Primal mismatch on probe {idx}: got {j.value} vs {refVal}.")
    for lane in 0 .. 3:
      if abs(float64(j.d[lane]) - refD[lane]) > KernelAbsTol + KernelRelTol * abs(refD[lane]):
        v.addViolation(fcGeometry, "NUM001", "moving_sphere_kernel",
          fmt"Derivative lane {lane} mismatch on probe {idx}: got {j.d[lane]} vs {refD[lane]}.")

    # Check exact signed normal speed at the 3 t=0 poles
    if idx in 0 .. 2:
      let nsRep = kernelApi.normalAndSpeed(j, 1e-7'f32, kern.id)
      if hasErrorIssues(nsRep.issues):
        v.addIssuesAsViolations(nsRep.issues, fcGeometry)
      else:
        let expectedSpeed =
          if idx == 0: velX + growthRate
          elif idx == 1: -velX + growthRate
          else: growthRate
        if abs(float64(nsRep.value.speed) - expectedSpeed) > 1e-4:
          v.addViolation(fcGeometry, "NUM001", "moving_sphere_kernel",
            fmt"Pole {idx} normal speed mismatch: got {nsRep.value.speed:.5f}, expected {expectedSpeed:.5f}.")

  # Center singularity probe at t=0.5 MUST trigger MATH001 in normalAndSpeed
  let centerJet = kernelApi.evaluate(kern, [float32(velX * 0.5), 0.0'f32, 0.0'f32, 0.5'f32])
  if hasErrorIssues(centerJet.issues):
    v.addIssuesAsViolations(centerJet.issues, fcBackend)
  else:
    let centerNs = kernelApi.normalAndSpeed(centerJet.value, 1e-7'f32, kern.id)
    if not hasErrorIssues(centerNs.issues) or centerNs.issues[0].code != "MATH001":
      v.addViolation(fcGeometry, "MATH001", "moving_sphere_kernel",
        "Zero-gradient center failed to report MATH001.")

  RevisionOutcome(
    name: name,
    passed: v.len == 0,
    framesEvaluated: probes.len + 1,
    framesRendered: 0,
    elapsedMs: elapsedMsSince(t0),
    violations: v,
    notes: fmt"velX={velX:.2f}, growth={growthRate:.2f}, +X speed={velX + growthRate:.2f}"
  )

proc evalMovingImplicit*(): BriefResult =
  let t0 = getMonoTime()
  result.id = "moving_implicit"
  result.title = "Moving & expanding implicit surface"
  result.requiredObjects = MovingImplicitRequired

  let baseK = kernelApi.sphere()
  result.baseline = verifyMovingImplicit(baseK, 2.0, 0.5, "baseline")

  # Rev 1: faster velocity (velX = 3.5 m/s, +X speed = 4.0 m/s)
  let rev1KRep = buildMovingSphereKernel(3.5'f32, 0.5'f32)
  result.revision1 = verifyMovingImplicit(rev1KRep.value, 3.5, 0.5, "rev1_faster_velocity")

  # Rev 2: deliberate invalid '/' caught as KERN001 before repair!
  let rev2T0 = getMonoTime()
  let badExpr = "(x - 3.5'f32 * t) * (x - 3.5'f32 * t) / 2.0'f32 + y * y + z * z - 1.0'f32"
  let badRep = kernelApi.parseFieldExpr("moving_sphere_kernel", badExpr, "eval/moving_implicit.field")
  var trapCodes: seq[string] = @[]
  var trapLoc = false
  for iss in badRep.issues:
    trapCodes.add(iss.code)
    if iss.code == "KERN001" and iss.source.line == 1 and iss.source.column > 0:
      trapLoc = true
  let repairedKRep = buildMovingSphereKernel(3.5'f32, 0.75'f32)
  var repairedOut = verifyMovingImplicit(repairedKRep.value, 3.5, 0.75, "rev2_div_catch_and_repair")
  if "KERN001" notin trapCodes:
    repairedOut.violations.addViolation(fcSyntax, "KERN001", "moving_sphere_kernel",
      "Invalid division '/' failed to trigger KERN001.")
    repairedOut.passed = false
  repairedOut.elapsedMs = elapsedMsSince(rev2T0)
  repairedOut.notes = "division '/' caught as KERN001, repaired with velX=3.5, growth=0.75"
  result.revision2 = repairedOut

  result.adversarialTrap = TrapOutcome(
    name: "unsupported_division_op",
    category: fcSyntax,
    expectedCode: "KERN001",
    observedCodes: trapCodes,
    caught: "KERN001" in trapCodes,
    localized: trapLoc,
    elapsedMs: elapsedMsSince(rev2T0)
  )

  # Anti-cheat: empty kernel ops must fail validation
  let emptyKern = Kernel(id: Id("moving_sphere_kernel"), ops: @[])
  let cheatOut = verifyMovingImplicit(emptyKern, 2.0, 0.5, "anti_cheat")
  result.antiCheatCaught = not cheatOut.passed

  result.totalFramesRendered = 0
  result.totalElapsedMs = elapsedMsSince(t0)
  result.passed = result.baseline.passed and result.revision1.passed and result.revision2.passed and
                  result.adversarialTrap.caught and result.antiCheatCaught

# ---------------------------------------------------------------------------
# SPEC §16 4-Condition Ablation Matrix Runner (12 real injected LLM mistakes)
# ---------------------------------------------------------------------------

type
  InjectedMistakeKind = enum
    mkStaticDiag    # Caught by planner/clock/kernel diagnostics
    mkVisualInspect # Valid to planner/kernel; caught by reference render + inspection

  InjectedMistake = object
    briefId: string
    name: string
    category: FailureCategory
    kind: InjectedMistakeKind
    diagCaught: bool
    diagLocalized: bool
    visualCaught: bool
    visualLocalized: bool

proc executeInjectedMistakes(width, height: int32): seq[InjectedMistake] =
  result = @[]
  var scratch: refApi.RenderScratch
  var imgBuf: Image
  let opts = inspectApi.defaultInspectOptions()

  # --- 6 Static / Compiler / Planner / Kernel Mistakes ---
  # 1. hinged_door: discontinuous swing track -> TRACK001
  block:
    let bad = buildHingedDoorShot(12, 0.90'f32, injectDiscontinuity = true).value
    let rep = plannerApi.resolve(bad)
    let ok = hasErrorIssues(rep.issues)
    let loc = ok and rep.issues[0].code == "TRACK001" and string(rep.issues[0].subject) == "hinge"
    result.add(InjectedMistake(briefId: "hinged_door", name: "discontinuous_swing_track",
      category: fcTemporal, kind: mkStaticDiag, diagCaught: ok, diagLocalized: loc))

  # 2. gripper_transfer: broken attach offset jump -> BIND001
  block:
    var bad = buildGripperShot().value
    bad.bindings[0].offset = mathApi.localOffset(0.0'f32, -0.90'f32, 0.0'f32)
    let rep = plannerApi.resolve(bad)
    let ok = hasErrorIssues(rep.issues)
    let loc = ok and rep.issues[0].code == "BIND001" and string(rep.issues[0].subject) == "payload"
    result.add(InjectedMistake(briefId: "gripper_transfer", name: "bad_attach_offset_jump",
      category: fcGeometry, kind: mkStaticDiag, diagCaught: ok, diagLocalized: loc))

  # 3. flexing_fin: unsupported sin(t) call -> KERN001
  block:
    let rep = kernelApi.parseFieldExpr("flexing_fin", "y - 0.35 * x * x * sin(t)", "eval/flexing_fin.field")
    let ok = hasErrorIssues(rep.issues)
    let loc = ok and rep.issues[0].code == "KERN001" and rep.issues[0].source.column > 0
    result.add(InjectedMistake(briefId: "flexing_fin", name: "unsupported_sin_call",
      category: fcApiDiscovery, kind: mkStaticDiag, diagCaught: ok, diagLocalized: loc))

  # 4. localized_material: degenerate camera vfov = 0 -> MATH001
  block:
    var bad = buildLocalizedMaterialShot().value
    bad.camera.vfovRad = 0.0'f32
    let rep = plannerApi.resolve(bad)
    let ok = hasErrorIssues(rep.issues)
    let loc = ok and rep.issues[0].code == "MATH001"
    result.add(InjectedMistake(briefId: "localized_material", name: "degenerate_camera_fov",
      category: fcGeometry, kind: mkStaticDiag, diagCaught: ok, diagLocalized: loc))

  # 5. orbit_visibility: dangling missing event predecessor -> REF001
  block:
    var bad = buildOrbitAssemblyShot().value
    bad.events.add(Event(id: Id("orbit_end"), after: Id("nonexistent_cue"), delta: Tick(1600), source: Span(path: "eval/orbit.nim", line: 12, column: 4)))
    let rep = plannerApi.resolve(bad)
    let ok = hasErrorIssues(rep.issues)
    let loc = ok and rep.issues[0].code == "REF001" and rep.issues[0].source.line == 12
    result.add(InjectedMistake(briefId: "orbit_visibility", name: "missing_event_predecessor",
      category: fcTemporal, kind: mkStaticDiag, diagCaught: ok, diagLocalized: loc))

  # 6. moving_implicit: unsupported division '/' -> KERN001
  block:
    let rep = kernelApi.parseFieldExpr("moving_sphere_kernel", "(x - 2.0'f32 * t) / 2.0'f32", "eval/moving_implicit.field")
    let ok = hasErrorIssues(rep.issues)
    let loc = ok and rep.issues[0].code == "KERN001" and rep.issues[0].source.column > 0
    result.add(InjectedMistake(briefId: "moving_implicit", name: "unsupported_division_op",
      category: fcSyntax, kind: mkStaticDiag, diagCaught: ok, diagLocalized: loc))

  # --- 6 Visual / Render / Inspection Mistakes (valid to planner/kernel; caught by render+inspect) ---
  # 7. hinged_door: camera aimed away -> door off-camera (VIEW001)
  block:
    var bad = buildHingedDoorShot().value
    bad.camera.target = mathApi.worldPoint(8.0'f32, 1.0'f32, 0.0'f32)
    let planRep = plannerApi.resolve(bad)
    let diagCaught = hasErrorIssues(planRep.issues)
    let snap = samplerApi.sample(planRep.value, Tick(0)).value
    discard refApi.drawInto(snap, width, height, imgBuf, scratch)
    let insp = inspectApi.inspectWithOptions(snap, imgBuf, opts)
    let visCaught = hasErrorIssues(insp)
    let visLoc = visCaught and insp[0].code == "VIEW001" and string(insp[0].subject).len > 0
    result.add(InjectedMistake(briefId: "hinged_door", name: "door_off_camera_clipped",
      category: fcAppearance, kind: mkVisualInspect, diagCaught: diagCaught, visualCaught: visCaught, visualLocalized: visLoc))

  # 8. gripper_transfer: vertically flipped readback -> VIEW001
  block:
    let plan = plannerApi.resolve(buildGripperShot().value).value
    let snap = samplerApi.sample(plan, Tick(0)).value
    discard refApi.drawInto(snap, width, height, imgBuf, scratch)
    var flipped = imgBuf
    let w = int(width); let h = int(height)
    for y in 0 ..< h:
      for x in 0 ..< w:
        let src = (h - 1 - y) * w + x
        let dst = y * w + x
        flipped.rgba[dst] = imgBuf.rgba[src]
        flipped.depthM[dst] = imgBuf.depthM[src]
        flipped.labels[dst] = imgBuf.labels[src]
    let insp = inspectApi.inspectWithOptions(snap, flipped, opts)
    let visCaught = hasErrorIssues(insp)
    let visLoc = visCaught and insp[0].code == "VIEW001"
    result.add(InjectedMistake(briefId: "gripper_transfer", name: "vertical_flipped_readback",
      category: fcBackend, kind: mkVisualInspect, visualCaught: visCaught, visualLocalized: visLoc))

  # 9. flexing_fin: NaN depth buffer corruption -> NUM001
  block:
    let plan = plannerApi.resolve(buildFlexingFinShot(0.5'f32, 0.0'f32, 0.35'f32).value).value
    let snap = samplerApi.sample(plan, Tick(0)).value
    discard refApi.drawInto(snap, width, height, imgBuf, scratch)
    imgBuf.depthM[int(height div 2) * int(width) + int(width div 2)] = NaN.float32
    let insp = inspectApi.inspectWithOptions(snap, imgBuf, opts)
    let visCaught = hasErrorIssues(insp)
    let visLoc = visCaught and insp[0].code == "NUM001"
    result.add(InjectedMistake(briefId: "flexing_fin", name: "nan_depth_corruption",
      category: fcBackend, kind: mkVisualInspect, visualCaught: visCaught, visualLocalized: visLoc))

  # 10. localized_material: collateral pillar recolor -> Q.compareImages VIEW001
  block:
    let baseRun = renderMatBaseline(buildLocalizedMaterialShot().value, width, height, "ab_base")
    let badRun = renderMatBaseline(buildLocalizedMaterialShot(
      propAAlbedo = [0.85'f32, 0.12'f32, 0.18'f32],
      pillarAlbedo = [0.10'f32, 0.90'f32, 0.10'f32]
    ).value, width, height, "ab_bad")
    let cmpIssues = inspectApi.compareImages(baseRun.img, badRun.img, baseRun.snap, badRun.snap, "albedo-only")
    let visCaught = hasErrorIssues(cmpIssues)
    let visLoc = visCaught and cmpIssues[0].code == "VIEW001"
    result.add(InjectedMistake(briefId: "localized_material", name: "collateral_pillar_recolor",
      category: fcAppearance, kind: mkVisualInspect, visualCaught: visCaught, visualLocalized: visLoc))

  # 11. orbit_visibility: over-tight zoom clipping 2px margin -> VIEW001
  block:
    let plan = plannerApi.resolve(buildOrbitAssemblyShot(0.16'f32).value).value
    let snap = samplerApi.sample(plan, Tick(0)).value
    discard refApi.drawInto(snap, width, height, imgBuf, scratch)
    let insp = inspectApi.inspectWithOptions(snap, imgBuf, opts)
    let visCaught = hasErrorIssues(insp)
    let visLoc = visCaught and insp[0].code == "VIEW001" and string(insp[0].subject).len > 0
    result.add(InjectedMistake(briefId: "orbit_visibility", name: "overtight_zoom_margin_clip",
      category: fcAppearance, kind: mkVisualInspect, visualCaught: visCaught, visualLocalized: visLoc))

  # 12. moving_implicit: out-of-range label ID injection -> VIEW001
  block:
    let plan = plannerApi.resolve(buildOrbitAssemblyShot(0.65'f32).value).value
    let snap = samplerApi.sample(plan, Tick(0)).value
    discard refApi.drawInto(snap, width, height, imgBuf, scratch)
    imgBuf.labels[10] = 999'u32
    let insp = inspectApi.inspectWithOptions(snap, imgBuf, opts)
    let visCaught = hasErrorIssues(insp)
    let visLoc = visCaught and insp[0].code == "VIEW001"
    result.add(InjectedMistake(briefId: "moving_implicit", name: "out_of_range_label_id",
      category: fcEvaluation, kind: mkVisualInspect, visualCaught: visCaught, visualLocalized: visLoc))

proc runAblationMatrix*(
    width: int32 = DefaultEvalWidth,
    height: int32 = DefaultEvalHeight
): seq[AblationConditionSummary] =
  ## Evaluates 4 explicit SPEC §16 ablation conditions against 12 real injected LLM mistakes
  ## across all 6 held-out briefs.
  let mistakes = executeInjectedMistakes(width, height)
  result = @[]

  for cond in [acFullLoop, acNoDiagnostics, acNoRenderFeedback, acNaiveUnchecked]:
    let useDiag = cond in {acFullLoop, acNoRenderFeedback}
    let useVisual = cond in {acFullLoop, acNoDiagnostics}
    var cases = newSeqOfCap[AblationCaseResult](mistakes.len)
    var caughtCnt = 0
    var locCnt = 0
    var stepsSum = 0

    for m in mistakes:
      let c = (useDiag and m.diagCaught) or (useVisual and m.visualCaught)
      let loc = (useDiag and m.diagLocalized) or (useVisual and m.visualLocalized)
      # Repair step cost model: 1 = immediate localized diagnostic fix,
      # 2 = caught without localization, 4 = uncaught (blind retry / human escalation).
      let steps = if c and loc: 1 elif c: 2 else: 4
      if c: inc caughtCnt
      if loc: inc locCnt
      stepsSum += steps
      cases.add(AblationCaseResult(
        briefId: m.briefId,
        mistakeName: m.name,
        category: m.category,
        caught: c,
        localized: loc,
        repairSteps: steps
      ))

    let n = max(1, mistakes.len)
    result.add(AblationConditionSummary(
      condition: cond,
      conditionName: conditionName(cond),
      totalInjected: mistakes.len,
      caughtCount: caughtCnt,
      localizedCount: locCnt,
      catchRate: float64(caughtCnt) / float64(n),
      localizationRate: float64(locCnt) / float64(n),
      meanRepairSteps: float64(stepsSum) / float64(n),
      cases: cases
    ))

# ---------------------------------------------------------------------------
# Full 6-Brief + Ablation Suite Entry Point
# ---------------------------------------------------------------------------

proc runEvalSuite*(
    width: int32 = DefaultEvalWidth,
    height: int32 = DefaultEvalHeight,
    seed: uint64 = DefaultEvalSeed
): SuiteReport =
  ## Executes all 6 SPEC §16 held-out briefs (baseline + 2 surprise revisions +
  ## adversarial trap + anti-cheat verification) and the 4-condition ablation matrix.
  let t0 = getMonoTime()
  let briefs = @[
    evalHingedDoor(width, height),
    evalGripperTransfer(width, height),
    evalFlexingFin(width, height),
    evalLocalizedMaterial(width, height),
    evalOrbitVisibility(width, height),
    evalMovingImplicit()
  ]
  let ablations = runAblationMatrix(width, height)

  var allPassed = true
  var allAntiCheat = true
  var totalRendered = 0
  for br in briefs:
    if not br.passed: allPassed = false
    if not br.antiCheatCaught: allAntiCheat = false
    totalRendered += br.totalFramesRendered

  SuiteReport(
    version: EvalReportVersion,
    renderWidth: width,
    renderHeight: height,
    seed: seed,
    briefs: briefs,
    ablations: ablations,
    allBriefsPassed: allPassed,
    allAntiCheatPassed: allAntiCheat,
    totalFramesRendered: totalRendered,
    totalElapsedMs: elapsedMsSince(t0)
  )

# ---------------------------------------------------------------------------
# Deterministic JSON & Markdown Report Generators (LF-only UTF-8)
# ---------------------------------------------------------------------------

proc fmtFloat(v: float64): string =
  let clean = if v == 0.0: 0.0 else: v
  fmt"{clean:.4f}"

proc appendRevisionJson(s: var string, r: RevisionOutcome) =
  s.add("{\"name\":")
  s.add(outputApi.escapeJsonString(r.name))
  s.add(",\"passed\":")
  s.add(if r.passed: "true" else: "false")
  s.add(",\"framesEvaluated\":")
  s.add($r.framesEvaluated)
  s.add(",\"framesRendered\":")
  s.add($r.framesRendered)
  s.add(",\"elapsedMs\":")
  s.add(fmtFloat(r.elapsedMs))
  s.add(",\"violationCount\":")
  s.add($r.violations.len)
  s.add(",\"notes\":")
  s.add(outputApi.escapeJsonString(r.notes))
  s.add("}")

proc encodeEvalReportJson*(report: SuiteReport): string =
  ## Encodes SuiteReport as deterministic UTF-8 JSON with LF ending.
  var s = newStringOfCap(4096)
  s.add("{\"version\":")
  s.add($report.version)
  s.add(",\"renderSize\":{\"width\":")
  s.add($report.renderWidth)
  s.add(",\"height\":")
  s.add($report.renderHeight)
  s.add("},\"seed\":")
  s.add($report.seed)
  s.add(",\"allBriefsPassed\":")
  s.add(if report.allBriefsPassed: "true" else: "false")
  s.add(",\"allAntiCheatPassed\":")
  s.add(if report.allAntiCheatPassed: "true" else: "false")
  s.add(",\"totalFramesRendered\":")
  s.add($report.totalFramesRendered)
  s.add(",\"totalElapsedMs\":")
  s.add(fmtFloat(report.totalElapsedMs))

  s.add(",\"briefs\":[")
  for i, br in report.briefs:
    if i > 0: s.add(',')
    s.add("{\"id\":")
    s.add(outputApi.escapeJsonString(br.id))
    s.add(",\"title\":")
    s.add(outputApi.escapeJsonString(br.title))
    s.add(",\"passed\":")
    s.add(if br.passed: "true" else: "false")
    s.add(",\"antiCheatCaught\":")
    s.add(if br.antiCheatCaught: "true" else: "false")
    s.add(",\"totalFramesRendered\":")
    s.add($br.totalFramesRendered)
    s.add(",\"totalElapsedMs\":")
    s.add(fmtFloat(br.totalElapsedMs))
    s.add(",\"baseline\":")
    appendRevisionJson(s, br.baseline)
    s.add(",\"revision1\":")
    appendRevisionJson(s, br.revision1)
    s.add(",\"revision2\":")
    appendRevisionJson(s, br.revision2)
    s.add(",\"adversarialTrap\":{\"name\":")
    s.add(outputApi.escapeJsonString(br.adversarialTrap.name))
    s.add(",\"category\":")
    s.add(outputApi.escapeJsonString(categoryName(br.adversarialTrap.category)))
    s.add(",\"expectedCode\":")
    s.add(outputApi.escapeJsonString(br.adversarialTrap.expectedCode))
    s.add(",\"caught\":")
    s.add(if br.adversarialTrap.caught: "true" else: "false")
    s.add(",\"localized\":")
    s.add(if br.adversarialTrap.localized: "true" else: "false")
    s.add("}}")
  s.add("]")

  s.add(",\"ablations\":[")
  for i, ab in report.ablations:
    if i > 0: s.add(',')
    s.add("{\"condition\":")
    s.add(outputApi.escapeJsonString(ab.conditionName))
    s.add(",\"totalInjected\":")
    s.add($ab.totalInjected)
    s.add(",\"caughtCount\":")
    s.add($ab.caughtCount)
    s.add(",\"localizedCount\":")
    s.add($ab.localizedCount)
    s.add(",\"catchRate\":")
    s.add(fmtFloat(ab.catchRate))
    s.add(",\"localizationRate\":")
    s.add(fmtFloat(ab.localizationRate))
    s.add(",\"meanRepairSteps\":")
    s.add(fmtFloat(ab.meanRepairSteps))
    s.add(",\"cases\":[")
    for j, c in ab.cases:
      if j > 0: s.add(',')
      s.add("{\"briefId\":")
      s.add(outputApi.escapeJsonString(c.briefId))
      s.add(",\"mistake\":")
      s.add(outputApi.escapeJsonString(c.mistakeName))
      s.add(",\"category\":")
      s.add(outputApi.escapeJsonString(categoryName(c.category)))
      s.add(",\"caught\":")
      s.add(if c.caught: "true" else: "false")
      s.add(",\"localized\":")
      s.add(if c.localized: "true" else: "false")
      s.add(",\"repairSteps\":")
      s.add($c.repairSteps)
      s.add("}")
    s.add("]}")
  s.add("]}\n")
  s

proc encodeEvalReportMd*(report: SuiteReport): string =
  ## Encodes SuiteReport as deterministic GitHub-Flavored Markdown with LF endings.
  var lines: seq[string] = @[]
  lines.add("# SPEC §16 Held-Out Evaluation & Ablation Report")
  lines.add("")
  lines.add(fmt"- Render size: `{report.renderWidth}x{report.renderHeight}` | Seed: `{report.seed}` | Frames rendered: `{report.totalFramesRendered}` | Elapsed: `{report.totalElapsedMs:.2f} ms`")
  lines.add(fmt"- All 6 briefs passed: `{report.allBriefsPassed}` | All anti-cheat traps passed: `{report.allAntiCheatPassed}`")
  lines.add("")
  lines.add("## Held-Out Creative Briefs (6 Briefs x Baseline + 2 Surprise Revisions)")
  lines.add("")
  lines.add("| Brief | Baseline | Rev 1 | Rev 2 | Trap Caught | Anti-Cheat | Frames | Time (ms) |")
  lines.add("|---|---|---|---|---|---|---:|---:|")
  for br in report.briefs:
    let bStr = if br.baseline.passed: "PASS" else: "FAIL"
    let r1Str = if br.revision1.passed: "PASS" else: "FAIL"
    let r2Str = if br.revision2.passed: "PASS" else: "FAIL"
    let tStr = (if br.adversarialTrap.caught: "PASS" else: "FAIL") & " (" & br.adversarialTrap.expectedCode & ")"
    let acStr = if br.antiCheatCaught: "PASS" else: "FAIL"
    lines.add(fmt"| `{br.id}` | {bStr} | {r1Str} | {r2Str} | {tStr} | {acStr} | {br.totalFramesRendered} | {br.totalElapsedMs:.2f} |")
  lines.add("")
  lines.add("## 4-Condition Ablation Matrix (12 Injected Canonical LLM Mistakes)")
  lines.add("")
  lines.add("| Condition | Caught | Catch Rate | Localized | Loc Rate | Mean Repair Steps |")
  lines.add("|---|---:|---:|---:|---:|---:|")
  for ab in report.ablations:
    lines.add(fmt"| `{ab.conditionName}` | {ab.caughtCount}/{ab.totalInjected} | {ab.catchRate * 100.0:.1f}% | {ab.localizedCount}/{ab.totalInjected} | {ab.localizationRate * 100.0:.1f}% | {ab.meanRepairSteps:.2f} |")
  lines.add("")
  lines.join("\n") & "\n"
