## "Table for Two" — Full Candlelit Dinner Date Scene & Acting Choreography
##
## Combines:
##   - Couple Cast (`couple_cast.nim`): Lucas & Claire with 26k hairs, candlelight dermis,
##     scoop evening bodice + pearl/gold jewelry, articulated wine-glass & table hands.
##   - Candlelit Parisian Bistro Set (`bistro_set.nim`): 360° salon, raytraced AO, live
##     volumetric flickering taper candle (`bistroFlameGlsl`), ruby Bordeaux stemware,
##     and Parisian twilight streetlamp bokeh.
##   - 48 kHz Real Gemini TTS Voices & acoustic phone timing (`build/dinner_date/audio/reading.json`):
##     `readDelivery` -> `recordedTrack` + `dialoguePlan` + real acoustic
##     `chuckle(...)` puffs for both actors, mutual eye contact (`ensembleTargets` + `limitGaze`),
##     dynamic `hairResponse` on Claire's honey waves, grounded arms/hands, and subtle
##     wine-glass toast synced to the 14.97 s crystal clink.
##   - 4 Intimate 21:9 Cinema Cuts (`1440x600`, `2.4:1`, `apertureAspect = 0.5`, `fluidHeadRig()`).
##
## CLI Modes:
##   --playblast [frames]                         Render 21:9 clay playblast + readShot diagnostics
##   --inspect [frames]                           Run auditScene + auditSequenceContinuity
##   --scout [frames] [spp]                       Render 840x350 21:9 GPU scout + .lin dumps
##   --aov <frame> [outDir] [w] [h] [spp]         Render linear AOV bundle (with bistroFlameGlsl)
##   --render <start> <end> <outDir> [w] [h] [spp] Render GPU HD frames (<start>..<end>, exclusive end)
import std/[algorithm, json, math, monotimes, options, os, strutils, tables, times]
import sculpt/[
  compose, studio_pipeline, preflight, camerawork, bodyaction,
  finalrender, aov_comp, speech, speechmotion, actorplan, laughter,
  subtext, coiffure, tailoring, handrig, cinema, prop_affordance
]
from sculpt/denoise import cinematic, denoise
when defined(sculptDevelopment):
  import sculpt/development
when defined(sculptDevelopment) and defined(animWithGl):
  import sculpt/gpu_trace
import ./couple_cast
import ./bistro_set

const
  SceneFps* = 24
  TicksPerFrame* = 48000 div SceneFps
  MasterWidth* = 1440
  MasterHeight* = 600
  MasterAspect* = 2.4'f32
  SensorGateHeightMm* = 18.0'f32
  SensorGateWidthMm* = SensorGateHeightMm * MasterAspect # 43.2 mm for readShot 2.4:1 frustum

  # Exact 4-cut edit synced to build/dinner_date/audio/reading.json (15.875 s, 381 frames):
  CutFrames* = [0, 83, 248, 323]         # Start frames of Cuts 1..4
  CutTimesSec* = [0.00'f32, 3.45'f32, 10.35'f32, 13.45'f32]
  DefaultHeroFrames* = [12, 60, 115, 204, 268, 355]
  DefaultAudioJson* = "build/dinner_date/audio/reading.json"

type
  DinnerActor* = enum
    daLucas
    daClaire

  GazeMark* = enum
    gmLucas
    gmClaire
    gmCandle
    gmLucasGlass
    gmClaireGlass
    gmTableCenter

  DinnerShotId* = enum
    dsTwoShotOpen   # Cut 1: 0.00..3.45 s (frames 0..82)
    dsOtsClaire     # Cut 2: 3.45..10.35 s (frames 83..247)
    dsOtsLucas      # Cut 3: 10.35..13.45 s (frames 248..322)
    dsTwoShotToast  # Cut 4: 13.45..15.875 s (frames 323..380)

  DinnerRig* = ref object
    durationSec*: float32
    totalFrames*: int
    castData*: CoupleCast
    bistro*: BistroRig
    plans*: array[DinnerActor, ActorPlan]
    laughs*: array[DinnerActor, Laughter]
    sights*: array[DinnerActor, SightTrack[GazeMark]]
    sites*: array[DinnerActor, Mount]
    lucasGlassHand*: HandModel
    lucasRestHand*: HandModel
    claireGlassHand*: HandModel
    claireRestHand*: HandModel
    cameraTracks*: array[DinnerShotId, seq[CameraRigState]]
    cameraStarts*: array[DinnerShotId, float32]

# ---------------------------------------------------------------------------
# 1. Small Math & Timing Helpers
# ---------------------------------------------------------------------------

func clamp01(x: float32): float32 {.inline.} =
  clamp(x, 0.0'f32, 1.0'f32)

func smooth01(a, b, x: float32): float32 {.inline.} =
  if b <= a:
    return (if x >= b: 1.0'f32 else: 0.0'f32)
  let u = clamp01((x - a) / (b - a))
  u * u * (3.0'f32 - 2.0'f32 * u)

func pulseBell(a, b, c, d, x: float32): float32 {.inline.} =
  ## Smooth plateau bell rising a->b, holding b->c, falling c->d.
  smooth01(a, b, x) * (1.0'f32 - smooth01(c, d, x))

func mixV(a, b: Vec3, u: float32): Vec3 {.inline.} =
  a + (b - a) * clamp01(u)

func shotAtTime*(tSec: float32): DinnerShotId =
  if tSec < CutTimesSec[1] - 1e-4'f32: dsTwoShotOpen
  elif tSec < CutTimesSec[2] - 1e-4'f32: dsOtsClaire
  elif tSec < CutTimesSec[3] - 1e-4'f32: dsOtsLucas
  else: dsTwoShotToast

func shotAtFrame*(frame: int): DinnerShotId =
  if frame < CutFrames[1]: dsTwoShotOpen
  elif frame < CutFrames[2]: dsOtsClaire
  elif frame < CutFrames[3]: dsOtsLucas
  else: dsTwoShotToast

func shotLens*(shot: DinnerShotId): tuple[mm, fstop: float32] =
  case shot
  of dsTwoShotOpen:  (51.0'f32, 2.2'f32)
  of dsOtsClaire:    (58.0'f32, 2.0'f32)
  of dsOtsLucas:     (58.0'f32, 2.0'f32)
  of dsTwoShotToast: (51.0'f32, 2.2'f32)

func shotTargetPose(shot: DinnerShotId, tSec: float32): tuple[eye, aim: Point[World]] =
  ## Ideal camera path per cut before 6-DOF fluid-head damping & gentle handheld life.
  case shot
  of dsTwoShotOpen:
    let u = clamp01((tSec - CutTimesSec[0]) / (CutTimesSec[1] - CutTimesSec[0]))
    let breatheX = 0.007'f32 * sin(tSec * 0.65'f32)
    let breatheY = 0.004'f32 * cos(tSec * 0.82'f32)
    # Tighter intimate 51 mm push-in across the candlelit table with strong warm facial presence.
    let eye = vec3(breatheX, 1.17'f32 + breatheY, 2.02'f32 - 0.10'f32 * u)
    let aim = vec3(0.0'f32, 1.07'f32 - 0.01'f32 * u, -0.02'f32)
    (Point[World](eye), Point[World](aim))
  of dsOtsClaire:
    let u = clamp01((tSec - CutTimesSec[1]) / (CutTimesSec[2] - CutTimesSec[1]))
    let driftX = 0.005'f32 * sin((tSec - 3.45'f32) * 0.58'f32)
    let driftY = 0.004'f32 * cos((tSec - 3.45'f32) * 0.71'f32)
    # Intimate 58 mm OTS tucked behind Lucas's right (+Z) shoulder preserving the 180-deg line.
    # Background sconces sit cleanly off to both sides; Claire's honey hair silhouettes against rich dark walnut!
    let eye = vec3(-1.06'f32 + 0.04'f32 * u + driftX, 1.21'f32 + driftY, 0.38'f32 - 0.02'f32 * u)
    let aim = vec3(0.54'f32, 1.13'f32 + 0.008'f32 * u, -0.02'f32)
    (Point[World](eye), Point[World](aim))
  of dsOtsLucas:
    let u = clamp01((tSec - CutTimesSec[2]) / (CutTimesSec[3] - CutTimesSec[2]))
    let driftX = 0.005'f32 * cos((tSec - 10.35'f32) * 0.62'f32)
    let driftY = 0.004'f32 * sin((tSec - 10.35'f32) * 0.77'f32)
    # Intimate 58 mm OTS tucked behind Claire's left (+Z) shoulder preserving the 180-deg line.
    # Claire's soft-focus burgundy shoulder & waves frame the right edge; dusk Parisian arch behind Lucas!
    let eye = vec3(1.08'f32 - 0.04'f32 * u + driftX, 1.23'f32 + driftY, 0.34'f32 - 0.02'f32 * u)
    let aim = vec3(-0.54'f32, 1.15'f32 + 0.008'f32 * u, -0.03'f32)
    (Point[World](eye), Point[World](aim))
  of dsTwoShotToast:
    let u = clamp01((tSec - CutTimesSec[3]) / max(0.25'f32, 15.875'f32 - CutTimesSec[3]))
    let breatheX = 0.005'f32 * sin((tSec - 13.45'f32) * 0.70'f32)
    let breatheY = 0.004'f32 * cos((tSec - 13.45'f32) * 0.85'f32)
    # Intimate 51 mm warm toast two-shot holding on their shared laughter & wine-glass clink over the candle!
    let eye = vec3(breatheX, 1.165'f32 + breatheY, 1.98'f32 - 0.08'f32 * smooth01(0.0'f32, 0.85'f32, u))
    let aim = vec3(0.0'f32, 1.065'f32, -0.02'f32)
    (Point[World](eye), Point[World](aim))

# ---------------------------------------------------------------------------
# 2. Reading.json Loader (48 kHz Phonemes, Levels & Acoustic Laugh Puffs)
# ---------------------------------------------------------------------------

proc loadReadingData(jsonPath: string, castData: CoupleCast): tuple[
    durationSec: float32,
    totalFrames: int,
    plans: array[DinnerActor, ActorPlan],
    laughs: array[DinnerActor, Laughter]
] =
  let rootNode = parseFile(jsonPath)
  let audioDir = parentDir(jsonPath)
  result.durationSec = rootNode["durationSec"].getFloat.float32
  result.totalFrames = rootNode["frames"].getInt

  type RawLine = object
    speaker: DinnerActor
    start: int
    samples: int
    audio: Prosody
    track: SpeechTrack

  var rawLines: seq[RawLine]
  for i, row in rootNode["lines"].getElems:
    let roleStr = row["role"].getStr.toLowerAscii()
    let who = case roleStr
      of "lucas": daLucas
      of "claire": daClaire
      else: raise newException(ValueError, "Unknown speaker in reading.json: " & roleStr)
    let startTick = row["start"].getInt
    let sampleCount = row["samples"].getInt
    var wavPath = if row.hasKey("wavFile"): audioDir / row["wavFile"].getStr else: ""
    if wavPath.len == 0 or not fileExists(wavPath):
      wavPath = if row.hasKey("wavPath"): row["wavPath"].getStr else: ""
    let voice = readDelivery(readFile(wavPath), who == daClaire, sampleCount)

    var cues: seq[Phone]
    for p in row["phones"]:
      cues.add (p[0].getInt, p[1].getStr)
    var spans: seq[WordWindow]
    for w in row["windows"]:
      spans.add (w[0].getInt, w[1].getInt, w[2].getInt, w[3].getInt)
    let track = voice.recordedTrack(cues, spans)
    rawLines.add RawLine(speaker: who, start: startTick, samples: sampleCount,
                         audio: voice, track: track)

  # Build per-actor non-overlapping line lists: keep `who`'s OWN lines at 100% exact sample
  # timestamps from reading.json, and trim/shift only cross-speaker overlap (130..320 ms banter)
  # on the partner's listening-cue lines so `dialoguePlan` accepts overlapping banter cleanly!
  proc linesForActor(who: DinnerActor): seq[ActorLine[DinnerActor]] =
    var prevEnd = 0
    for i, r in rawLines:
      if r.speaker == who:
        result.add actorLine(r.speaker, r.start, r.audio, r.track)
        prevEnd = r.start + r.samples
      else:
        var s = max(r.start, prevEnd)
        var e = r.start + r.samples
        if i + 1 < rawLines.len and rawLines[i + 1].speaker == who:
          e = min(e, rawLines[i + 1].start)
        let dur = e - s
        if dur >= 4800:
          # The listener needs only prosody on the retained interval.
          let offset = s - r.start
          var trimmedAudio: Prosody
          for a in r.audio.accents:
            if a.tick in offset ..< offset + dur:
              var local = a
              local.tick -= offset
              trimmedAudio.accents.add local
          trimmedAudio.pause = (clamp(r.audio.pause.first - offset, 0, dur),
                                clamp(r.audio.pause.past - offset, 0, dur))
          result.add actorLine(r.speaker, s, trimmedAudio, speechTrack([(0, "_")], dur))
          prevEnd = e

  # Direction notes & warm relieved emotional cues so neither actor ever reads flat or stern.
  let lucasProfile = actorProfile(castData.lucas.role.identityKey, Temperament.settled)
  let claireProfile = actorProfile(castData.claire.role.identityKey, Temperament.antsy)
  let lucasStates = @[
    feeling(Emotion.relieved, intensity = 0.55'f32).during(0.0'f32, 0.8'f32, 15.2'f32, 16.5'f32)
  ]
  let claireStates = @[
    feeling(Emotion.relieved, intensity = 0.65'f32).during(0.0'f32, 0.8'f32, 15.2'f32, 16.5'f32)
  ]
  let emptyNotes: seq[DirectionNote] = @[]
  result.plans[daLucas] = dialoguePlan(daLucas, lucasProfile, linesForActor(daLucas), emptyNotes,
                                       mirror = false, states = lucasStates)
  result.plans[daClaire] = dialoguePlan(daClaire, claireProfile, linesForActor(daClaire), emptyNotes,
                                        mirror = true, states = claireStates)

  # Acoustic laugh tracks directly from Whisper/energy laughPuffsBySpeaker
  proc parsePuffs(node: JsonNode, fallbackOnset: float32): Laughter =
    var puffs: seq[LaughPuff]
    var prevEnd = -1.0'f32
    if node != nil and node.kind == JArray:
      for item in node:
        let rawOnset = item["onsetSec"].getFloat.float32
        let rawLen = clamp(item["lenSec"].getFloat.float32, 0.08'f32, 0.78'f32)
        let rawStr = clamp(item["strength"].getFloat.float32, 0.10'f32, 1.0'f32)
        let onset = if prevEnd < 0'f32: rawOnset else: max(rawOnset, prevEnd + 0.002'f32)
        puffs.add (onset: onset, length: rawLen, strength: rawStr)
        prevEnd = onset + rawLen
    if puffs.len == 0:
      puffs.add (onset: fallbackOnset, length: 0.14'f32, strength: 0.45'f32)
    chuckle(puffs)

  let bySpk = rootNode["laughPuffsBySpeaker"]
  result.laughs[daLucas] = parsePuffs(bySpk["lucas"], 10.83'f32)
  result.laughs[daClaire] = parsePuffs(bySpk["claire"], 8.45'f32)

# ---------------------------------------------------------------------------
# 3. Toast Clink Plan & Grounded Seated Pose Solver
# ---------------------------------------------------------------------------

proc cloneHand(src: HandModel): HandModel =
  ## Shallow-copy `HandModel` with a fresh value-copied `flesh` mesh so per-frame
  ## `seatHandOnPlane` projection never mutates cached `DinnerRig` rest meshes.
  result = src
  if src.flesh != nil:
    var m = new(Mesh)
    m[] = src.flesh[]
    result.flesh = m

func toastLiftEnvelope*(tSec: float32): float32 =
  ## Smooth toast raise & clink timing synced to 14.97 s crystal clink in dinner_mix.wav!
  ##   - 13.85..14.94 s: smooth lift toward center-table clink apex
  ##   - 14.94..15.03 s: exact `lift == 1.0` crystal contact right through f359 (14.96 s) & 14.97 s
  ##   - 15.05..15.875 s: gentle recoil & warm sustained celebratory toast hold!
  let rise = smooth01(13.85'f32, 14.94'f32, tSec)
  let settle = 0.07'f32 * smooth01(15.03'f32, 15.55'f32, tSec)
  clamp01(rise - settle)

func toastClinkPulse*(tSec: float32): float32 =
  ## Non-negative micro-recoil right after the 14.97 s crystal clink moment (zero before 14.97 s).
  let dt = tSec - 14.97'f32
  if dt <= 0'f32 or dt > 0.65'f32: return 0.0'f32
  max(0.0'f32, exp(-dt * 7.5'f32) * sin(dt * 19.0'f32))

const
  WinePinchLocalInHand* = vec3(-0.010'f32, 0.095'f32, 0.036'f32)
  WineGripLocalY* = 0.068'f32
  WineBowlYMin* = 0.105'f32
  WineBowlYMax* = 0.220'f32

proc toastClinkPlan*(rig: DinnerRig, tSec: float32): ClinkPlan =
  ## Exact geometry-measured wine-glass clink plan via `prop_affordance.planGlassClink`.
  ## At `lift == 1.0` and `clinkImpulse == 0.0` (f359 = 14.96 s), both tilted Bordeaux bowls
  ## kiss cleanly at `x = 0.0` directly in front of the candle flame with `bowlGapM <= 0.002 m`!
  let lay = rig.bistro.layout
  let lift = toastLiftEnvelope(tSec)
  let impulse = toastClinkPulse(tSec)
  let clinkCenter = vec3(0.0'f32, lay.clothSurfaceY + 0.235'f32, 0.175'f32)
  planGlassClink(
    meshA = rig.bistro.wineGlassMesh,
    meshB = rig.bistro.wineGlassMesh,
    restA = lay.lucasGlassPos,
    restB = lay.claireGlassPos,
    clinkCenter = clinkCenter,
    lift = lift,
    tiltRad = 0.105'f32,
    clinkImpulse = impulse,
    gripLocalY = WineGripLocalY,
    contactGapM = 0.001'f32,
    bowlYMin = WineBowlYMin,
    bowlYMax = WineBowlYMax
  )

proc safeSolveArmGoal(delta: Vec3, elbowOut: float32): ArmPose =
  ## Robust wrapper around `solveArmGoal` that gracefully reduces `elbowOut` and radial
  ## extension before ever falling back, so arms reliably hit their wrist targets!
  var baseD = delta
  let n0 = length(baseD)
  if n0 < 0.38'f32:
    baseD = safeUnit(baseD, vec3(0.15'f32, -0.55'f32, 0.55'f32)) * 0.38'f32
  elif n0 > 0.985'f32:
    baseD = baseD * (0.985'f32 / n0)
  baseD[0] = clamp(baseD[0], -0.88'f32, 0.88'f32)
  for scale in [1.0'f32, 0.95'f32, 0.90'f32, 0.84'f32]:
    let d = baseD * scale
    if length(d) < 0.36'f32: continue
    for eo in [elbowOut, elbowOut * 0.5'f32, 0.0'f32]:
      try:
        return solveArmGoal(TorsoBuild.regular, TorsoGrade(), d, elbowOut = eo)
      except ValueError:
        discard
  # Last-resort damped fallback (should never trigger for reachable targets)
  echo "[WARN safeSolveArmGoal fallback] delta=", delta, " baseD=", baseD, " elbowOut=", elbowOut
  ArmPose(swing: 0.34'f32, flexion: 1.05'f32, carry: 0.14'f32, outward: 0.18'f32)

proc solveArmToWorldTarget(site: Mount, collar: Pose, stance: Stance, leftArm: bool,
                           worldTarget: Vec3, elbowOut: float32): ArmPose =
  ## Solve `ArmPose` matching `tailoring.plainSleeve` (non-sliding patterns apply `stance.pivot`,
  ## which relative to the shoulder socket acts as `dy' = dy - incline*dz`, `dz' = dz + incline*dy`).
  var s = stance
  let i = int(leftArm)
  s.shoulders[i] = s.shoulders[i].coupleShoulder(1.0'f32)
  let (socket, span) = s.reachSpan(TorsoBuild.regular, left = leftArm, grade = TorsoGrade())
  let collarMount = site.child("collar_ik", collar)
  let targetLocal = collarMount.localize(Point[World](worldTarget)).rawVec3
  let rel = targetLocal - socket
  # Invert `stance.pivot` relative to shoulder socket (exact 1st-order inverse of `tailoring.pivot`)
  let inc = s.incline
  let invDet = 1.0'f32 / (1.0'f32 + inc * inc)
  let relUnpivoted = vec3(
    rel[0],
    (rel[1] + inc * rel[2]) * invDet,
    (rel[2] - inc * rel[1]) * invDet
  )
  let undo = yaw(radians(-s.turn)) * roll(radians(-0.55'f32 * s.bank))
  var delta = apply(undo, Direction[Local](relUnpivoted)).rawVec3 * (1.0'f32 / span)
  if not leftArm:
    delta[0] = -delta[0]
  safeSolveArmGoal(delta, elbowOut)

proc solveArmToPropGrip(site: Mount, body: BodyPose, baseStance: Stance, leftArm: bool,
                        gripWorld, palmHint, pinchLocal: Vec3, elbowOut: float32,
                        wristLocalY = -0.022'f32): tuple[arm: ArmPose, wristWorld, forearmDir: Vec3] =
  ## Couple `solveArmToWorldTarget` (with `stance.pivot` compensation) and `wristPoseForPropGrip`
  ## so the emitted sleeve cuff lands cleanly on the prop-mastered hand wrist (< 20 mm error)!
  let i = int(leftArm)
  var s = baseStance
  let collarWorld = site.child("collar_est", body.collar)
  let (sockLoc, _) = s.reachSpan(TorsoBuild.regular, left = leftArm, grade = TorsoGrade())
  let shoulderW = collarWorld.worldPoint(localPoint(sockLoc[0], sockLoc[1], sockLoc[2])).rawVec3
  var curAxis = safeUnit(gripWorld - (shoulderW + vec3(0.0'f32, -0.14'f32, 0.05'f32)),
                         vec3(if leftArm: -0.92'f32 else: 0.92'f32, 0.15'f32, -0.30'f32))
  var aimPose = wristPoseForPropGrip(gripWorld, curAxis, palmHint, pinchLocal, leftHand = leftArm)
  var aimWrist = apply(aimPose, localPoint(0.0'f32, wristLocalY, 0.0'f32)).rawVec3
  var arm = solveArmToWorldTarget(site, body.collar, s, leftArm, aimWrist, elbowOut)
  # Refine forearm direction once using the solved skeleton axis (with incline shear applied)
  for iter in 0 ..< 2:
    s.arms[i] = arm
    let anchors = fittedHands(TorsoBuild.regular, TorsoGrade(), TorsoPose(
      collar: body.collar, stance: s,
      breath: body.response.breath, brace: body.response.brace
    ))
    let curW = site.worldPoint(Point[Local](anchors.wrist[i])).rawVec3
    let curT = site.worldPoint(Point[Local](anchors.wrist[i] + anchors.axis[i])).rawVec3
    var approxAxis = safeUnit(curT - curW, curAxis)
    # Approximate pivot incline tilt on forearm vector
    approxAxis = safeUnit(approxAxis + vec3(0.0'f32, -s.incline * 0.5'f32, 0.0'f32), approxAxis)
    curAxis = approxAxis
    aimPose = wristPoseForPropGrip(gripWorld, curAxis, palmHint, pinchLocal, leftHand = leftArm)
    aimWrist = apply(aimPose, localPoint(0.0'f32, wristLocalY, 0.0'f32)).rawVec3
    arm = solveArmToWorldTarget(site, body.collar, s, leftArm, aimWrist, elbowOut)
  (arm, aimWrist, curAxis)

func actorSiteAt*(rig: DinnerRig, who: DinnerActor, tSec: float32): Mount =
  ## Seated actor mount with a natural 10.5 cm forward lean toward the candle during the wine-glass
  ## toast (`lift`) so both arms comfortably reach the center clink with flush sleeve-to-wrist joins.
  ## Preserves invariant root piece names (`actor_lucas` / `actor_claire`) across all frames!
  let lift = toastLiftEnvelope(tSec)
  case who
  of daLucas:
    root().child(
      "actor_lucas",
      moveBy(-0.610'f32 + 0.105'f32 * lift, 1.205'f32 - 0.015'f32 * lift, 0.0'f32) *
      yaw(radians(float32(PI) * 0.5'f32))
    )
  of daClaire:
    root().child(
      "actor_claire",
      moveBy( 0.610'f32 - 0.105'f32 * lift, 1.175'f32 - 0.015'f32 * lift, 0.0'f32) *
      yaw(radians(-float32(PI) * 0.5'f32))
    )

proc extractSleeveCuff(art: Sculpture, firstIdx: int, sleeveSuffix: string): tuple[
    ok: bool, cuffPos, forearmDir: Vec3] =
  ## Measure the exact world-space cuff center and forearm axis from the emitted `sleeve-1`/`sleeve1` mesh.
  ## Guarantees hands attach flush into the real garment cuff with zero gap or float!
  for i in firstIdx ..< art.pieces.len:
    let name = art.pieces[i].id.string
    if not name.endsWith(sleeveSuffix):
      continue
    let m = art.pieces[i].mesh
    if m == nil or m.vertices.len == 0 or m.uv.len != m.vertices.len:
      continue
    var tipSum = vec3(0, 0, 0)
    var tipCnt = 0
    var proxSum = vec3(0, 0, 0)
    var proxCnt = 0
    for idx, v in m.vertices:
      let vv = m.uv[idx][1]
      if vv >= 0.985'f32:
        tipSum = tipSum + apply(art.pieces[i].toWorld, v).rawVec3
        inc tipCnt
      elif vv >= 0.84'f32 and vv <= 0.91'f32:
        proxSum = proxSum + apply(art.pieces[i].toWorld, v).rawVec3
        inc proxCnt
    if tipCnt > 0 and proxCnt > 0:
      let tip = tipSum * (1.0'f32 / float32(tipCnt))
      let prox = proxSum * (1.0'f32 / float32(proxCnt))
      let dir = safeUnit(tip - prox, vec3(0'f32, -1'f32, 0'f32))
      return (true, tip, dir)
  (false, vec3(0, 0, 0), vec3(0, -1, 0))

func buildHandWorldPose(wristWorld, forearmDir, palmHintDir: Vec3,
                        leftHand: bool): Pose =
  ## Construct an orthonormal right-handed world mount for `HandModel`:
  ## - local `+Y` points distal along `forearmDir` (wrist crease at `y = -0.022 m`, bare forearm to `-0.095 m`)
  ## - local `+Z` is the palmar normal (direction fingers curl toward: DOWN `-Y` for table rest, INWARD `-Z` for stem grip!)
  ## - local `-X` (left) or `+X` (right, via `stretch(-1,1,1)`) is the radial thumb side!
  let yAxis = safeUnit(forearmDir, vec3(0'f32, 0'f32, 1'f32))
  let side = if leftHand: 1.0'f32 else: -1.0'f32
  # Project palm normal orthogonal to forearm axis
  var zAxis = palmHintDir - yAxis * dot(palmHintDir, yAxis)
  if length(zAxis) < 1e-3'f32:
    zAxis = vec3(0'f32, -1'f32, 0'f32) - yAxis * (-yAxis[1])
  zAxis = safeUnit(zAxis, vec3(0'f32, -1'f32, 0'f32))
  # Right-handed frame: X = cross(Y, Z). Wait: verify chirality!
  # For LEFT hand resting palm-down (Y = -X toward Lucas, Z = -Y down): cross((-1,0,0), (0,-1,0)) = (0,0,+1) = +Z (pinky/ulnar),
  # so -X = -Z (thumb pointing inward toward candle/table center)!
  # For RIGHT hand resting palm-down (Y = +X toward Claire, Z = -Y down): cross((+1,0,0), (0,-1,0)) = (0,0,-1) = -Z,
  # and with `side = -1` reflection, local -X (thumb) maps to -side*X = +X_col = (0,0,-1) = -Z (thumb pointing inward toward candle)!
  let xAxis = safeUnit(cross(yAxis, zAxis), vec3(0'f32, 0'f32, 1'f32))
  zAxis = safeUnit(cross(xAxis, yAxis), zAxis)

  result = moveBy(wristWorld[0], wristWorld[1], wristWorld[2])
  for j in 0 .. 2:
    result.cols[0][j] = xAxis[j] * side
    result.cols[1][j] = yAxis[j]
    result.cols[2][j] = zAxis[j]
  # Advance 2.2 cm along +Y so wrist crease sits cleanly at `wristWorld`
  result = result * moveBy(0.0'f32, 0.022'f32, 0.0'f32)

# ---------------------------------------------------------------------------
# 4. Acting Pose Evaluation (Pure & History-Safe for Dynamic Hair Physics!)
# ---------------------------------------------------------------------------

proc evalActorPose(rig: DinnerRig, who: DinnerActor, t: Tick,
                   marks: array[GazeMark, Point[World]]): tuple[
    pose: ActingPose, stance: Stance, laugh: LaughSample] =
  let tSec = max(0.0'f32, float32(int64(t)) / 48000.0'f32)
  let tClamped = Tick(max(0'i64, int64(t)))
  let p = rig.plans[who].playAt(int(tClamped))
  let puff = rig.laughs[who].laughAt(tClamped)
  let lift = toastLiftEnvelope(tSec)

  let open = min(1.0'f32, p.speech.face[partLips] * 5.5'f32) * p.speech.voice
  let reading = p.laughing(puff)
  var f = reading.speech.face
  var bankOff = p.bank
  var pitchOff = p.pitch
  var yawOff = 0.0'f32
  var leanOff = p.lean + 0.045'f32 * lift
  var cornerL = 0.0'f32
  var cornerR = 0.0'f32
  var stance = p.posture.stance.laughing(puff)
  stance.incline += 0.075'f32 * lift

  if who == daLucas:
    # Warm, confident, playful romantic baseline + smooth Duchenne smile & warm open-smile laugh peek
    let warmBase = 0.28'f32 + 0.10'f32 * smooth01(0.2'f32, 2.2'f32, tSec) +
                   0.12'f32 * smooth01(7.8'f32, 10.6'f32, tSec)
    let confess = pulseBell(0.20'f32, 0.90'f32, 3.80'f32, 4.70'f32, tSec)
    let listenReact = pulseBell(4.60'f32, 5.40'f32, 9.80'f32, 10.70'f32, tSec)
    let caughtLaugh = pulseBell(10.55'f32, 10.90'f32, 11.75'f32, 13.05'f32, tSec)
    let toastWarm = smooth01(13.15'f32, 14.30'f32, tSec)
    let easeOpen = 1.0'f32 - 0.35'f32 * open

    f = f
      .accent(warmBase, (corners, 0.28'f32 * easeOpen), (narrowL, 0.14'f32), (narrowR, 0.14'f32))
      .accent(confess, (corners, 0.16'f32 * easeOpen), (browL, 0.12'f32), (browR, 0.12'f32),
                       (outerL, 0.22'f32), (outerR, 0.10'f32))
      .accent(listenReact, (corners, 0.20'f32), (narrowL, 0.14'f32), (narrowR, 0.14'f32),
                           (browL, 0.10'f32), (browR, 0.10'f32))
      .accent(caughtLaugh, (corners, 0.38'f32), (narrowL, 0.36'f32), (narrowR, 0.36'f32),
                           (wrinkleL, 0.20'f32), (wrinkleR, 0.20'f32),
                           (partLips, 0.14'f32 * (1.0'f32 - open)))
      .accent(toastWarm, (corners, 0.30'f32), (narrowL, 0.20'f32), (narrowR, 0.20'f32),
                         (browL, 0.10'f32), (browR, 0.10'f32))

    # Subtle responsive nod during Claire's laugh (8.3..9.6 s) & toast nod (14.4..15.2 s)
    let reactNod = 0.045'f32 * sin((tSec - 8.2'f32) * 5.2'f32) * pulseBell(8.1'f32, 8.4'f32, 9.2'f32, 9.8'f32, tSec) +
                   0.032'f32 * pulseBell(14.3'f32, 14.75'f32, 15.05'f32, 15.55'f32, tSec)
    let laughRecoil = caughtLaugh * (0.045'f32 + 0.035'f32 * puff.bounce)
    bankOff += 0.032'f32 * confess - 0.068'f32 * caughtLaugh + 0.025'f32 * toastWarm +
               0.014'f32 * sin(tSec * 1.15'f32)
    pitchOff += -0.018'f32 * confess - laughRecoil + reactNod + 0.010'f32 * cos(tSec * 1.42'f32)
    yawOff += 0.016'f32 * sin(tSec * 0.92'f32)
    leanOff += 0.036'f32 * confess + 0.024'f32 * listenReact - 0.024'f32 * caughtLaugh + 0.048'f32 * toastWarm
    cornerL = 0.22'f32 + 0.28'f32 * caughtLaugh + 0.16'f32 * toastWarm
    cornerR = 0.18'f32 + 0.26'f32 * caughtLaugh + 0.15'f32 * toastWarm

    stance.incline += 0.095'f32 + 0.045'f32 * confess + 0.115'f32 * toastWarm - 0.025'f32 * caughtLaugh
    stance.turn += 0.045'f32 * confess - 0.055'f32 * caughtLaugh + 0.020'f32 * sin(tSec * 0.85'f32)
    stance.bank += 0.020'f32 * confess - 0.032'f32 * caughtLaugh
  else:
    # Claire: radiant warmth, playful raised-brow disbelief -> genuine infectious laugh -> fond toast!
    let warmBase = 0.30'f32 + 0.08'f32 * smooth01(0.2'f32, 2.0'f32, tSec)
    let clockBluff = pulseBell(2.60'f32, 3.55'f32, 4.45'f32, 5.10'f32, tSec)
    let tease = pulseBell(4.45'f32, 5.00'f32, 7.95'f32, 8.65'f32, tSec)
    let peakLaugh = pulseBell(8.25'f32, 8.55'f32, 9.45'f32, 10.65'f32, tSec)
    let fondToast = smooth01(12.60'f32, 13.70'f32, tSec)
    let easeOpen = 1.0'f32 - 0.35'f32 * open

    f = f
      .accent(warmBase, (corners, 0.30'f32 * easeOpen), (narrowL, 0.14'f32), (narrowR, 0.14'f32))
      .accent(clockBluff, (corners, 0.16'f32), (narrowL, 0.12'f32), (narrowR, 0.12'f32),
                          (browL, 0.12'f32), (browR, 0.18'f32),
                          (outerR, 0.30'f32), (outerL, 0.14'f32), (wideL, 0.12'f32))
      .accent(tease, (corners, 0.26'f32 * easeOpen), (narrowL, 0.18'f32), (narrowR, 0.18'f32),
                     (browL, 0.16'f32), (browR, 0.20'f32),
                     (outerR, 0.18'f32), (outerL, 0.12'f32))
      .accent(peakLaugh, (corners, 0.42'f32), (narrowL, 0.38'f32), (narrowR, 0.38'f32),
                         (wrinkleL, 0.22'f32), (wrinkleR, 0.22'f32),
                         (partLips, 0.18'f32 * (1.0'f32 - open)))
      .accent(fondToast, (corners, 0.32'f32 * easeOpen), (narrowL, 0.22'f32), (narrowR, 0.22'f32),
                         (browL, 0.08'f32), (browR, 0.08'f32))

    # Joyful laugh head tilt & toss (drives honey-golden hair sway!)
    let laughToss = peakLaugh * (0.068'f32 + 0.042'f32 * puff.bounce)
    let toastNod = 0.042'f32 * pulseBell(13.30'f32, 13.75'f32, 14.20'f32, 14.75'f32, tSec)
    bankOff += -0.062'f32 * clockBluff + 0.055'f32 * tease + 0.088'f32 * peakLaugh -
               0.032'f32 * fondToast + 0.015'f32 * sin(tSec * 1.28'f32 + 1.1'f32)
    pitchOff += -0.015'f32 * clockBluff - laughToss + toastNod + 0.011'f32 * cos(tSec * 1.55'f32)
    yawOff += -0.018'f32 * clockBluff + 0.028'f32 * peakLaugh * sin(tSec * 4.5'f32) +
              0.014'f32 * sin(tSec * 0.96'f32)
    leanOff += 0.025'f32 * clockBluff + 0.034'f32 * tease - 0.026'f32 * peakLaugh + 0.036'f32 * fondToast
    cornerL = 0.22'f32 + 0.18'f32 * tease + 0.26'f32 * peakLaugh + 0.18'f32 * fondToast
    cornerR = 0.20'f32 + 0.16'f32 * tease + 0.24'f32 * peakLaugh + 0.18'f32 * fondToast

    stance.incline += 0.085'f32 + 0.038'f32 * tease - 0.032'f32 * peakLaugh + 0.115'f32 * fondToast
    stance.turn += -0.045'f32 * clockBluff + 0.052'f32 * peakLaugh + 0.022'f32 * sin(tSec * 0.90'f32 + 0.7'f32)
    stance.bank += -0.025'f32 * clockBluff + 0.048'f32 * peakLaugh

  let reaction = Reaction(breath: p.speech.breath, voicing: p.speech.voice,
                          brace: p.brace, swallow: p.swallow)
  let site = rig.actorSiteAt(who, tSec)
  let role = if who == daLucas: rig.castData.lucas.role else: rig.castData.claire.role
  let change = rig.sights[who].sightAt(site, marks, tClamped, follow = 0.76'f32)
  let pose = change.directLook(
    role, tClamped, f, reaction,
    bank = bankOff,
    pitchOffset = pitchOff,
    yawOffset = yawOff,
    lean = leanOff,
    pitchShare = 0.18'f32
  ).carrySpeech(reading, nodShare = 0.44'f32).mouthCorners(cornerL, cornerR)

  (pose, stance, puff)

# ---------------------------------------------------------------------------
# 5. Scene Rig Construction (`newDinnerRig`)
# ---------------------------------------------------------------------------

proc newDinnerRig*(audioJson = DefaultAudioJson, hairs = 26000, faceDetail = 2,
                   bakeAo = true): DinnerRig =
  let castData = buildCoupleCast(hairs = hairs, faceDetail = faceDetail)
  let bistro = newBistroRig(durationSec = 16.5'f32, bakeAo = bakeAo, seed = 1894'u32)
  let reading = loadReadingData(audioJson, castData)

  # Seated placements verified against Parisian chairs (backrest hoop at x = +/-0.821 m)
  # and tabletop (x in [-0.52..+0.52], top = 0.763 m, candle wick = 1.0425 m):
  #   - Lucas: x = -0.625 m, eye y = 1.205 m (clears backrest by ~6 cm, eyes 16 cm above wick!)
  #   - Claire: x = +0.625 m, eye y = 1.175 m (clears backrest by ~7 cm, eyes 13 cm above wick!)
  let sites: array[DinnerActor, Mount] = [
    daLucas:  root().child("actor_lucas",  moveBy(-0.610'f32, 1.205'f32, 0.0'f32) * yaw(radians(float32(PI) * 0.5'f32))),
    daClaire: root().child("actor_claire", moveBy( 0.610'f32, 1.175'f32, 0.0'f32) * yaw(radians(-float32(PI) * 0.5'f32))),
  ]

  # Mutual eye-contact gaze lanes with natural micro-glances (spacing >= 0.54 s > turn+lag = 0.53 s)
  let sights: array[DinnerActor, SightTrack[GazeMark]] = [
    daLucas: sightTrack(gmClaire, [
      (1.48'f32, gmLucasGlass),  # glances down-inward during cheeky setup chuckle
      (2.35'f32, gmClaire),      # snaps fondly back to Claire's eyes
      (14.15'f32, gmCandle),     # brief playful glance to glasses/candle entering toast
      (14.85'f32, gmClaire),     # locks warmly back into her eyes for the clink & hold
    ], turn = 0.42'f32, lag = 0.07'f32, travel = 0.08'f32),
    daClaire: sightTrack(gmLucas, [
      (3.55'f32, gmCandle),      # playful amused glance toward candle as she clocks his bluff
      (4.32'f32, gmLucas),       # snaps back to Lucas with sparkling teasing eyes
      (14.28'f32, gmCandle),     # quick glance at raising wine glasses
      (14.88'f32, gmLucas),      # warm affectionate eye lock through the clink & hold
    ], turn = 0.42'f32, lag = 0.07'f32, travel = 0.08'f32),
  ]

  # Pre-integrate 6-DOF spring-damped fluidHeadRig() per cut (zero cut-boundary lag!)
  let camCfg = fluidHeadRig()
  var camTracks: array[DinnerShotId, seq[CameraRigState]]
  var camStarts: array[DinnerShotId, float32]
  let shotEnds = [CutTimesSec[1] + 0.10'f32, CutTimesSec[2] + 0.10'f32,
                  CutTimesSec[3] + 0.10'f32, reading.durationSec + 0.25'f32]
  for shot in DinnerShotId:
    let tStart = CutTimesSec[shot.ord]
    let tEnd = shotEnds[shot.ord]
    let capturedShot = shot
    camStarts[shot] = tStart
    camTracks[shot] = simulateCameraRig(
      camCfg,
      proc(tSec: float32): tuple[eye, aim: Point[World]] =
        shotTargetPose(capturedShot, tSec),
      tStart, tEnd, hz = 120
    )

  result = DinnerRig(
    durationSec: reading.durationSec,
    totalFrames: reading.totalFrames,
    castData: castData,
    bistro: bistro,
    plans: reading.plans,
    laughs: reading.laughs,
    sights: sights,
    sites: sites,
    lucasGlassHand: wineGlassHandPose(stemRadiusM = 0.0044'f32, levels = 2),
    lucasRestHand: relaxedTableHandPose(levels = 2),
    claireGlassHand: wineGlassHandPose(stemRadiusM = 0.0044'f32, levels = 2),
    claireRestHand: relaxedTableHandPose(levels = 2),
    cameraTracks: camTracks,
    cameraStarts: camStarts,
  )

# ---------------------------------------------------------------------------
# 6. Full Per-Frame Scene & Exposure Evaluation (`buildDinnerExposure`)
# ---------------------------------------------------------------------------

proc emitSeatedLowerBody(art: var Sculpture, rig: DinnerRig) =
  ## Subtle grounded seated hip/lap bridge from leather seat pad (y = 0.46 m) up into
  ## each actor's tailored jacket/dress hem (y = 0.62 m) so there is zero floating torso gap
  ## from any camera angle while staying strictly below the 0.76 m tabletop!
  let lucasTrousers = enamel(vec3(0.009, 0.018, 0.044), metal = 0.0'f32, roughness = 0.84'f32, sheen = 0.16'f32)
  let claireSkirt   = enamel(vec3(0.105, 0.007, 0.022), metal = 0.0'f32, roughness = 0.58'f32, sheen = 0.30'f32)
  let hipMesh = patch(28, 12, proc(u, v: float32): Point[Local] =
    let a = u * Turn
    let y = 0.462'f32 + v * 0.175'f32
    let rx = 0.135'f32 * (1.0'f32 - 0.10'f32 * v)
    let rz = 0.155'f32 * (1.0'f32 - 0.08'f32 * v)
    localPoint(rx * cos(a), y, -rz * sin(a)), wrapU = true)
  art.put(root().child("actor_lucas", identity[Local, Local]()),  "seated_base", hipMesh, lucasTrousers, moveBy(-0.595'f32, 0.0'f32, 0.0'f32))
  art.put(root().child("actor_claire", identity[Local, Local]()), "seated_base", hipMesh, claireSkirt,   moveBy( 0.595'f32, 0.0'f32, 0.0'f32))

proc buildDinnerExposure*(rig: DinnerRig, t: Tick,
                          shotOverride: Option[DinnerShotId] = none(DinnerShotId),
                          visibleFlameFallback = false,
                          outputTick: Option[Tick] = none(Tick),
                          forCompGrade = false): Exposure =
  let tSec = clamp(float32(int64(t)) / 48000.0'f32, 0.0'f32, rig.durationSec)
  let lay = rig.bistro.layout
  let shot = if shotOverride.isSome: shotOverride.get else: shotAtTime(tSec)

  # 1. Plan exact geometry-measured wine-glass clink poses FIRST (prop-mastered; never overwritten by arm IK!)
  let clink = rig.toastClinkPlan(tSec)
  let lift = toastLiftEnvelope(tSec)
  let frameSites: array[DinnerActor, Mount] = [
    daLucas:  rig.actorSiteAt(daLucas, tSec),
    daClaire: rig.actorSiteAt(daClaire, tSec),
  ]

  # 2. Gaze marks & first-pass body/head poses for both actors
  var marks: array[GazeMark, Point[World]]
  marks[gmLucas]       = frameSites[daLucas].worldPoint(localPoint(0'f32, 0'f32, 0.08'f32))
  marks[gmClaire]      = frameSites[daClaire].worldPoint(localPoint(0'f32, 0'f32, 0.08'f32))
  marks[gmCandle]      = Point[World](lay.candleWickPos)
  marks[gmLucasGlass]  = Point[World](clink.gripWorldA + vec3(0'f32, 0.04'f32, 0'f32))
  marks[gmClaireGlass] = Point[World](clink.gripWorldB + vec3(0'f32, 0.04'f32, 0'f32))
  marks[gmTableCenter] = Point[World](vec3(0'f32, lay.clothSurfaceY + 0.05'f32, 0.05'f32))

  let roles: array[DinnerActor, Performer] = [
    daLucas:  rig.castData.lucas.role,
    daClaire: rig.castData.claire.role,
  ]
  const actorMarks: array[DinnerActor, GazeMark] = [daLucas: gmLucas, daClaire: gmClaire]

  var poses: array[DinnerActor, ActingPose]
  var stances: array[DinnerActor, Stance]
  for who in DinnerActor:
    let ev = rig.evalActorPose(who, t, marks)
    poses[who] = ev.pose
    stances[who] = ev.stance

  # Second-pass mutual eye-contact lock (`ensembleTargets` + `limitGaze`)
  let aims = ensembleTargets(frameSites, roles, poses, rig.sights, actorMarks, marks, t)
  var focusPts: array[DinnerActor, Point[World]]
  var eyeMarks: array[DinnerActor, Point[World]]
  for who in DinnerActor:
    eyeMarks[who] = frameSites[who].eyeMark(roles[who], poses[who])
    focusPts[who] = frameSites[who].limitGaze(roles[who], poses[who], aims[who])

  # 3. Solve grounded arms via `solveArmToWorldTarget` (`reachSpan`-accurate) so resting hands sit
  #    cleanly on the tabletop and toast hands aim straight at `wristPoseForPropGrip`'s wrist!
  let lucasReach = smooth01(13.35'f32, 13.92'f32, tSec)
  let lucasGripBlend = max(lucasReach, lift)
  let lucasWristRest = vec3(-0.36'f32, lay.clothSurfaceY + 0.024'f32, 0.275'f32)
  let lucasLeftTarget = vec3(-0.42'f32, lay.clothSurfaceY + 0.024'f32, -0.275'f32)

  # Slight forward shoulder reach on the toasting arm BEFORE solving reachSpan!
  if lift > 1e-4'f32:
    stances[daLucas] = stances[daLucas].bodyAccent(lift, Stance(
      shoulders: [shoulderPose(0.025'f32, 0.085'f32), shoulderPose(0'f32, 0'f32)]
    ))

  let lucasToastPalmHint = vec3(0.18'f32, -0.10'f32, -1.0'f32)
  let lucasToastSolved = solveArmToPropGrip(
    frameSites[daLucas], poses[daLucas].body, stances[daLucas], leftArm = false,
    gripWorld = clink.gripWorldA + vec3(-0.010'f32, 0.006'f32, 0.006'f32), palmHint = lucasToastPalmHint,
    pinchLocal = WinePinchLocalInHand, elbowOut = 0.14'f32, wristLocalY = -0.032'f32
  )
  let lucasRightTarget = mixV(lucasWristRest, lucasToastSolved.wristWorld, lucasGripBlend)

  if lucasGripBlend >= 0.99'f32:
    stances[daLucas].arms[0] = lucasToastSolved.arm
  else:
    stances[daLucas].arms[0] = solveArmToWorldTarget(
      frameSites[daLucas], poses[daLucas].body.collar, stances[daLucas], leftArm = false,
      worldTarget = lucasRightTarget, elbowOut = 0.18'f32
    )
  stances[daLucas].arms[1] = solveArmToWorldTarget(
    frameSites[daLucas], poses[daLucas].body.collar, stances[daLucas], leftArm = true,
    worldTarget = lucasLeftTarget, elbowOut = 0.20'f32
  )

  # Claire's LEFT arm (`arms[1]`, +Z foreground) rests on cloth then grips her crystal stem;
  # Claire's RIGHT arm (`arms[0]`, -Z upstage) rests gently on the far cloth edge.
  let claireReach = smooth01(13.40'f32, 13.95'f32, tSec)
  let claireGripBlend = max(claireReach, lift)
  let claireWristRest = vec3(0.36'f32, lay.clothSurfaceY + 0.044'f32, 0.265'f32)
  let claireRightTarget = vec3(0.42'f32, lay.clothSurfaceY + 0.044'f32, -0.265'f32)

  if lift > 1e-4'f32:
    stances[daClaire] = stances[daClaire].bodyAccent(lift, Stance(
      shoulders: [shoulderPose(0'f32, 0'f32), shoulderPose(0.025'f32, 0.085'f32)]
    ))

  let claireToastPalmHint = vec3(-0.18'f32, -0.10'f32, -1.0'f32)
  let claireToastSolved = solveArmToPropGrip(
    frameSites[daClaire], poses[daClaire].body, stances[daClaire], leftArm = true,
    gripWorld = clink.gripWorldB + vec3(-0.022'f32, -0.084'f32, 0.006'f32), palmHint = claireToastPalmHint,
    pinchLocal = WinePinchLocalInHand, elbowOut = 0.14'f32, wristLocalY = -0.012'f32
  )
  let claireLeftTarget = mixV(claireWristRest, claireToastSolved.wristWorld, claireGripBlend)

  if claireGripBlend >= 0.99'f32:
    stances[daClaire].arms[1] = claireToastSolved.arm
  else:
    stances[daClaire].arms[1] = solveArmToWorldTarget(
      frameSites[daClaire], poses[daClaire].body.collar, stances[daClaire], leftArm = true,
      worldTarget = claireLeftTarget, elbowOut = 0.18'f32
    )
  stances[daClaire].arms[0] = solveArmToWorldTarget(
    frameSites[daClaire], poses[daClaire].body.collar, stances[daClaire], leftArm = false,
    worldTarget = claireRightTarget, elbowOut = 0.20'f32
  )

  # 4. Sample 6-DOF fluid-head camera rig & lock focus plane cleanly onto the active subject's eyes!
  let camState = sampleCameraRig(rig.cameraTracks[shot], rig.cameraStarts[shot], tSec, hz = 120)
  let (mm, fstop) = shotLens(shot)
  let eye = camState.eye
  let aim = camState.aim
  let fwd = safeUnit(aim.rawVec3 - eye.rawVec3, vec3(0'f32, 0'f32, -1'f32))

  let focusPoint = case shot
    of dsTwoShotOpen:
      (eyeMarks[daLucas].rawVec3 + eyeMarks[daClaire].rawVec3) * 0.5'f32
    of dsOtsClaire:
      eyeMarks[daClaire].rawVec3
    of dsOtsLucas:
      eyeMarks[daLucas].rawVec3
    of dsTwoShotToast:
      (eyeMarks[daLucas].rawVec3 + eyeMarks[daClaire].rawVec3) * 0.5'f32

  let focusDist = max(0.45'f32, dot(focusPoint - eye.rawVec3, fwd))

  let shotTick = if outputTick.isSome: outputTick.get else: t
  result = composeShot(shotTick, eye, aim)
  result.photograph(lens(mm, SensorGateHeightMm, fstop), metres(focusDist), samplePupilOnce = true)

  # Calibrated candlelit salon lighting
  let expBoost = case shot
    of dsTwoShotOpen, dsTwoShotToast: 1.06'f32
    of dsOtsClaire, dsOtsLucas:       1.10'f32
  result.applyBistroLighting(rig.bistro, tSec, exposureScale = expBoost, apertureAspect = 0.5'f32)
  result.light.grain = 0.0'f32
  if forCompGrade:
    # Fuse `gradeCandlelight()` directly into native GPU finish (`gpu_finish.nim` / `finish.glsl`)
    # so `renderGpuFinal` stays on the zero-copy HIP-OIDN + temporal-history fused GPU pipeline!
    result.light.exposure = 1.0'f32
    result.light.applyCompGradeToLight(gradeCandlelight())
    result.light.halation = 0.022'f32
    result.light.grain = 0.0'f32

  # 5. Emit Lucas & Claire + Tabletop-Grounded / Prop-Mastered Hands!
  result.art.emitSeatedLowerBody(rig)

  # 5a. Lucas + Hands attached cleanly into blazer cuffs (grounded on cloth at rest, prop-mastered on stem at toast!)
  let lucasStart = result.art.pieces.len
  result.art.emitLucas(
    frameSites[daLucas], rig.castData,
    poses[daLucas].body, focusPts[daLucas], poses[daLucas].crown,
    stance = stances[daLucas],
    sleeves = true
  )
  let lCuffR = extractSleeveCuff(result.art, lucasStart, "/tailoring/sleeve-1")
  if lCuffR.ok:
    let wristPos = lCuffR.cuffPos - lCuffR.forearmDir * 0.012'f32
    let palmHint = safeUnit(mixV(vec3(0.0'f32, -1.0'f32, -0.15'f32),
                                 lucasToastPalmHint, lucasGripBlend),
                            vec3(0.0'f32, -1.0'f32, 0.0'f32))
    var handPose = buildHandWorldPose(wristPos, lCuffR.forearmDir, palmHint, leftHand = false)
    if lucasGripBlend > 0.02'f32:
      let lockU = smooth01(0.02'f32, 0.40'f32, lucasGripBlend)
      let dirToGrip = safeUnit(clink.gripWorldA - lCuffR.cuffPos, lCuffR.forearmDir)
      let toastForearm = safeUnit(mixV(lCuffR.forearmDir, dirToGrip, 0.18'f32 * lockU), lCuffR.forearmDir)
      let propPose = wristPoseForPropGrip(
        clink.gripWorldA, toastForearm, palmHint, WinePinchLocalInHand, leftHand = false
      )
      let tPos = mixV(handPose.translationPart, propPose.translationPart, lockU)
      handPose = propPose
      handPose.cols[3] = vec4(tPos[0], tPos[1], tPos[2], 1.0'f32)
    if lucasGripBlend <= 0.35'f32:
      var h = cloneHand(rig.lucasRestHand)
      seatHandOnPlane(h, handPose, planeY = lay.clothSurfaceY, clearanceM = 0.0025'f32)
      result.art.addHand(root().child("actor_lucas_hand_R", handPose), h, rig.castData.lucasHandSkin)
    else:
      result.art.addHand(root().child("actor_lucas_hand_R", handPose), rig.lucasGlassHand, rig.castData.lucasHandSkin)

  let lCuffL = extractSleeveCuff(result.art, lucasStart, "/tailoring/sleeve1")
  if lCuffL.ok:
    let wristPos = lCuffL.cuffPos - lCuffL.forearmDir * 0.012'f32
    var handPose = buildHandWorldPose(wristPos, lCuffL.forearmDir, vec3(0.0'f32, -1.0'f32, 0.12'f32), leftHand = true)
    var h = cloneHand(rig.lucasRestHand)
    seatHandOnPlane(h, handPose, planeY = lay.clothSurfaceY, clearanceM = 0.0025'f32)
    result.art.addHand(root().child("actor_lucas_hand_L", handPose), h, rig.castData.lucasHandSkin)

  # 5b. Claire with Dynamic `hairResponse` + Grounded / Prop-Mastered Hands!
  let claireGuard = poses[daClaire].body.shoulderGuard(halfWidth = 0.165'f32, drop = 0.150'f32)
  let capturedMarks = marks
  proc claireHeadPath(at: Tick): Mount =
    let atSec = max(0.0'f32, float32(int64(at)) / 48000.0'f32)
    let ev = rig.evalActorPose(daClaire, at, capturedMarks)
    rig.actorSiteAt(daClaire, atSec).child("cast", ev.pose.body.head)
  let claireHairLoad = hairResponse(t, claireHeadPath, nil, claireGuard)

  let claireStart = result.art.pieces.len
  result.art.emitClaire(
    frameSites[daClaire], rig.castData,
    poses[daClaire].body, focusPts[daClaire], poses[daClaire].crown,
    hairLoad = claireHairLoad,
    stance = stances[daClaire],
    sleeves = true,
    settleLongHair = true,
    includeJewelry = true
  )
  let cCuffL = extractSleeveCuff(result.art, claireStart, "/tailoring/sleeve1")
  if cCuffL.ok:
    let wristPos = cCuffL.cuffPos + cCuffL.forearmDir * 0.052'f32
    let palmHint = safeUnit(mixV(vec3(0.0'f32, -1.0'f32, -0.15'f32),
                                 claireToastPalmHint, claireGripBlend),
                            vec3(0.0'f32, -1.0'f32, 0.0'f32))
    var handPose = buildHandWorldPose(wristPos, cCuffL.forearmDir, palmHint, leftHand = true)
    if claireGripBlend > 0.02'f32:
      let lockU = smooth01(0.02'f32, 0.40'f32, claireGripBlend)
      let dirToGrip = safeUnit(clink.gripWorldB - cCuffL.cuffPos, cCuffL.forearmDir)
      let toastForearm = safeUnit(mixV(cCuffL.forearmDir, dirToGrip, 0.30'f32 * lockU), cCuffL.forearmDir)
      let propPose = wristPoseForPropGrip(
        clink.gripWorldB, toastForearm, palmHint, WinePinchLocalInHand, leftHand = true
      )
      let tPos = mixV(handPose.translationPart, propPose.translationPart, lockU)
      handPose = propPose
      handPose.cols[3] = vec4(tPos[0], tPos[1], tPos[2], 1.0'f32)
    if claireGripBlend <= 0.35'f32:
      var h = cloneHand(rig.claireRestHand)
      seatHandOnPlane(h, handPose, planeY = lay.clothSurfaceY, clearanceM = 0.0025'f32)
      result.art.addHand(root().child("actor_claire_hand_L", handPose), h, rig.castData.claireHandSkin)
    else:
      result.art.addHand(root().child("actor_claire_hand_L", handPose), rig.claireGlassHand, rig.castData.claireHandSkin)

  let cCuffR = extractSleeveCuff(result.art, claireStart, "/tailoring/sleeve-1")
  if cCuffR.ok:
    let wristPos = cCuffR.cuffPos + cCuffR.forearmDir * 0.052'f32
    var handPose = buildHandWorldPose(wristPos, cCuffR.forearmDir, vec3(0.0'f32, -1.0'f32, 0.12'f32), leftHand = false)
    var h = cloneHand(rig.claireRestHand)
    seatHandOnPlane(h, handPose, planeY = lay.clothSurfaceY, clearanceM = 0.0025'f32)
    result.art.addHand(root().child("actor_claire_hand_R", handPose), h, rig.castData.claireHandSkin)

  # 6. Emit 360° Bistro Set + Live Flickering Candle + Prop-Mastered Wine Glasses (`clink.poseA`/`poseB`)!
  result.art.emitBistroSet(
    rig.bistro, tSec,
    lucasGlassPose = some(clink.poseA),
    claireGlassPose = some(clink.poseB),
    visibleFlameFallback = visibleFlameFallback
  )

  # 8. Hero facial refinement spheres for crisp path-traced eyes & candlelight dermis
  when defined(sculptDevelopment):
    case shot
    of dsTwoShotOpen, dsTwoShotToast:
      result.refineSubject(eyeMarks[daLucas], metres(0.145))
      result.refineSubject(eyeMarks[daClaire], metres(0.145))
    of dsOtsClaire:
      result.refineSubject(eyeMarks[daClaire], metres(0.135))
    of dsOtsLucas:
      result.refineSubject(eyeMarks[daLucas], metres(0.135))

proc buildDinnerEdit*(rig: DinnerRig, visibleFlameFallback = false,
                      forCompGrade = false, resumeStartFrame = 0): Edit =
  ## Build the 4-cut `Edit` directly consumable by `renderGpuFinal` and `expose`.
  ## When `resumeStartFrame > 0` and not already on a cut boundary, inserts a clean resume cut
  ## at `resumeStartFrame` so mid-cut `postLinear` (historyReused=false) resumes skip dead replay!
  proc shotComp(shot: DinnerShotId): Composition =
    let capturedShot = shot
    result = proc(tk: Tick): Exposure =
      rig.buildDinnerExposure(tk, shotOverride = some(capturedShot),
                              visibleFlameFallback = visibleFlameFallback,
                              forCompGrade = forCompGrade)

  var cutFramesList: seq[tuple[frame: int, shot: DinnerShotId, label: string]]
  for s in [dsOtsClaire, dsOtsLucas, dsTwoShotToast]:
    cutFramesList.add (CutFrames[s.ord], s, $s)
  if resumeStartFrame > 0 and resumeStartFrame notin CutFrames:
    cutFramesList.add (resumeStartFrame, shotAtFrame(resumeStartFrame), "resume_" & $resumeStartFrame)
  # Sort ascending by frame
  for i in 1 ..< cutFramesList.len:
    var j = i
    while j > 0 and cutFramesList[j - 1].frame > cutFramesList[j].frame:
      swap(cutFramesList[j - 1], cutFramesList[j])
      dec j

  var cuts: seq[Cut]
  for entry in cutFramesList:
    cuts.add Beat(tick: Tick(entry.frame * TicksPerFrame), name: entry.label).cut(shotComp(entry.shot))
  edit(shotComp(dsTwoShotOpen), cuts)

proc buildComposedDinnerScene*(rig: DinnerRig, visibleFlameFallback = false,
                               playblastStudioLight = false): ComposedScene =
  ## Wrap `DinnerRig` into a `ComposedScene` so `renderPlayblast` and `auditScene` work natively!
  result = initComposedScene("table_for_two")
  let capturedRig = rig
  let capturedFallback = visibleFlameFallback
  let capturedPbLight = playblastStudioLight
  for s in DinnerShotId:
    let (mm, fstop) = shotLens(s)
    let p0 = shotTargetPose(s, CutTimesSec[s.ord])
    let startTk = Tick(CutFrames[s.ord] * TicksPerFrame)
    discard result.stage.addShot($s, startTk, p0.eye, p0.aim,
                                 mm = mm, stop = fstop, gateMm = SensorGateHeightMm)
  discard result.stage.addLayer(proc(ex: var Exposure, ctx: SceneContext) =
    ex = capturedRig.buildDinnerExposure(ctx.tick, visibleFlameFallback = capturedFallback)
    if capturedPbLight:
      # Unseen interior clay worklight preserved across `applyPlayblastOverride` (via `playblast_arc_*` prefix)
      # so enclosed 360° interiors stay brightly, cleanly readable during greybox review!
      ex.art.put(root(), "playblast_arc_key", ball(0.45'f32, 12, 8),
                 enamel(vec3(0, 0, 0), 0'f32, 0.5'f32, glow = vec3(14.0, 13.5, 12.8)).unseenLight,
                 moveBy(0.0'f32, 2.25'f32, 1.05'f32))
      ex.art.put(root(), "playblast_arc_fill", ball(0.35'f32, 12, 8),
                 enamel(vec3(0, 0, 0), 0'f32, 0.5'f32, glow = vec3(6.5, 7.0, 8.2)).unseenLight,
                 moveBy(0.0'f32, 1.65'f32, -1.25'f32))
  )

# ---------------------------------------------------------------------------
# 7. Diagnostics & Utility Writers (LIN1, readShot, AOV Export with Flame)
# ---------------------------------------------------------------------------

proc writeLin1*(path: string, img: Image) =
  ## Dump pre-tonemap linear float32 RGB image in LookDev `metrics.py` LIN1 format.
  createDir(parentDir(path))
  var f = open(path, fmWrite)
  defer: f.close()
  var magic = ['L', 'I', 'N', '1']
  discard f.writeBuffer(addr magic[0], 4)
  var w32 = int32(img.width)
  var h32 = int32(img.height)
  discard f.writeBuffer(addr w32, 4)
  discard f.writeBuffer(addr h32, 4)
  var rgb = newSeq[array[3, float32]](img.rgba.len)
  for i, px in img.rgba:
    rgb[i] = [px[0], px[1], px[2]]
  if rgb.len > 0:
    discard f.writeBuffer(unsafeAddr rgb[0], rgb.len * 12)

proc printReadShotDiagnostics*(rig: DinnerRig, frames: openArray[int]) =
  echo "=== readShot 21:9 Framing Diagnostics (aspect=2.4:1, gateW=", SensorGateWidthMm, " mm) ==="
  let subjects = [
    ShotSubjectBox(name: "Lucas",  center: vec3(-0.625'f32, 1.13'f32, 0.0'f32), halfExt: vec3(0.16'f32, 0.22'f32, 0.18'f32)),
    ShotSubjectBox(name: "Claire", center: vec3( 0.625'f32, 1.10'f32, 0.0'f32), halfExt: vec3(0.16'f32, 0.22'f32, 0.18'f32)),
    ShotSubjectBox(name: "Candle", center: rig.bistro.layout.candleWickPos,     halfExt: vec3(0.04'f32, 0.08'f32, 0.04'f32)),
  ]
  for f in frames:
    let tSec = float32(f) / float32(SceneFps)
    let shot = shotAtFrame(f)
    let camState = sampleCameraRig(rig.cameraTracks[shot], rig.cameraStarts[shot], tSec, hz = 120)
    let (mm, _) = shotLens(shot)
    let activeSubs = case shot
      of dsTwoShotOpen, dsTwoShotToast: @[subjects[0], subjects[1], subjects[2]]
      of dsOtsClaire:                   @[subjects[1]]
      of dsOtsLucas:                    @[subjects[0]]
    let rep = readShot(activeSubs, camState.eye, camState.aim,
                       mm = mm, gateMm = SensorGateWidthMm, aspect = MasterAspect)
    echo "  f=", align($f, 3, '0'), " (", formatFloat(tSec, ffDecimal, 2), "s) ", $shot,
         " | fillX=", formatFloat(rep.fillX * 100.0'f32, ffDecimal, 1), "%",
         " fillY=", formatFloat(rep.fillY * 100.0'f32, ffDecimal, 1), "%",
         " offFrame=", formatFloat(rep.offFramePct, ffDecimal, 1), "%",
         " tangle=", formatFloat(rep.tanglePct, ffDecimal, 1), "%",
         (if rep.notes.len > 0: " | " & rep.notes.join("; ") else: " | clean")

proc parseFramesArg(s: string, fallback: openArray[int]): seq[int] =
  if s.len == 0:
    return @fallback
  for tok in s.split(','):
    let clean = tok.strip()
    if clean.len > 0:
      result.add parseInt(clean)

func dinnerCinemaGrade*(): CompGrade =
  ## Locked "Table for Two" natural candlelight film grade (`aov_comp.gradeCandlelight`):
  ## - ZERO horizontal anamorphic streak flare (`anamorphicStreak = 0.0`)
  ## - Soft radial candle bloom (`0.036`, threshold `1.45`), warm tungsten highlights,
  ##   velvety deep shadows, natural skin saturation (`0.96`), gentle vignette (`0.16`),
  ##   delicate lateral CA (`0.16 px`), and AgX filmic tone mapping with ZERO grain.
  gradeCandlelight()

proc printV2Diagnostics*(rig: DinnerRig) =
  ## Programmatic verification for Dinner Scene v2:
  ## 1. Lip-sync envelope gating, pauses, and bilabial seals (`speech.nim`)
  ## 2. Tabletop hand-plane clearances across all 4 hands at f012 & f060 (`handrig.nim`)
  ## 3. Exact glass-clink `bowlGapM`, emitted bowl vertex gap, and toast cuff-to-wrist gaps at f359 (`prop_affordance.nim`)
  echo "=== v2 Lip-Sync & Bilabial Seal Diagnostic ==="
  let dummyMarks: array[GazeMark, Point[World]] = [
    gmLucas:       rig.sites[daLucas].worldPoint(localPoint(0'f32, 0'f32, 0.08'f32)),
    gmClaire:      rig.sites[daClaire].worldPoint(localPoint(0'f32, 0'f32, 0.08'f32)),
    gmCandle:      Point[World](rig.bistro.layout.candleWickPos),
    gmLucasGlass:  Point[World](rig.bistro.layout.lucasGlassPos + vec3(0'f32, 0.10'f32, 0'f32)),
    gmClaireGlass: Point[World](rig.bistro.layout.claireGlassPos + vec3(0'f32, 0.10'f32, 0'f32)),
    gmTableCenter: Point[World](vec3(0'f32, rig.bistro.layout.clothSurfaceY + 0.05'f32, 0.05'f32)),
  ]
  const auditPts = [
    (daClaire,  5.25'f32, "Oh (rounded vowel)"),
    (daClaire,  5.92'f32, "Lucas!"),
    (daClaire,  8.50'f32, "anniversary (f204)"),
    (daClaire,  9.10'f32, "pause (silent)"),
    (daLucas,  11.55'f32, "pause (silent)"),
    (daLucas,  12.02'f32, "Hey,"),
    (daLucas,  12.08'f32, "Hey, (f290)"),
    (daClaire, 13.78'f32, "Best"),
    (daClaire, 14.70'f32, "room (-m seal)"),
  ]
  for item in auditPts:
    let (who, tSec, label) = item
    let tk = Tick(round(tSec * 48000.0'f32).int64)
    let p = rig.plans[who].playAt(int(tk))
    let ev = rig.evalActorPose(who, tk, dummyMarks)
    let f = ev.pose.body.face
    echo "  ", alignLeft($who, 8), " t=", formatFloat(tSec, ffDecimal, 2), "s (", alignLeft(label, 19), ")",
         " voice=", formatFloat(p.speech.voice, ffDecimal, 3),
         " rawPart=", formatFloat(p.speech.face[partLips], ffDecimal, 3),
         " partLips=", formatFloat(f[partLips], ffDecimal, 3),
         " seal=", formatFloat(f[seal], ffDecimal, 3),
         " roundLips=", formatFloat(f[roundLips], ffDecimal, 3),
         " laughJaw=", formatFloat(ev.laugh.jaw, ffDecimal, 3)

  echo "=== v2 Tabletop Hand Clearance Audit (clothSurfaceY = ",
       formatFloat(rig.bistro.layout.clothSurfaceY, ffDecimal, 4), " m) ==="
  let clothY = rig.bistro.layout.clothSurfaceY
  for fIdx in [12, 60]:
    let ex = rig.buildDinnerExposure(Tick(fIdx * TicksPerFrame), visibleFlameFallback = true)
    echo "  Frame f", align($fIdx, 3, '0'), ":"
    for handName in ["actor_lucas_hand_R/flesh", "actor_lucas_hand_L/flesh",
                     "actor_claire_hand_L/flesh", "actor_claire_hand_R/flesh"]:
      var minY = Inf.float32
      var found = false
      for piece in ex.art.pieces:
        if piece.id.string.endsWith(handName) and piece.mesh != nil:
          found = true
          for v in piece.mesh.vertices:
            let wy = apply(piece.toWorld, v).rawVec3[1]
            if wy < minY: minY = wy
      if found:
        let clr = minY - clothY
        let status = if clr >= 0.002'f32: "PASS" else: "FAIL"
        echo "    ", alignLeft(handName, 26), " minWorldY=", formatFloat(minY, ffDecimal, 4),
             " m  clearance=", formatFloat(clr * 1000.0'f32, ffDecimal, 2), " mm [", status, "]"

  echo "=== v2 Wine-Glass Clink & Cuff-to-Wrist Audit ==="
  for fIdx in [359, 360]:
    let tSec = float32(fIdx) / float32(SceneFps)
    let lift = toastLiftEnvelope(tSec)
    let clink = rig.toastClinkPlan(tSec)
    let ex = rig.buildDinnerExposure(Tick(fIdx * TicksPerFrame), visibleFlameFallback = true)
    # Measure actual minimum world-space distance between emitted glass bowls
    var bowlA, bowlB: seq[Vec3]
    for piece in ex.art.pieces:
      if piece.id.string.endsWith("lucas_wine_glass/crystal") and piece.mesh != nil:
        for v in piece.mesh.vertices:
          if v.rawVec3[1] >= WineBowlYMin and v.rawVec3[1] <= WineBowlYMax:
            bowlA.add apply(piece.toWorld, v).rawVec3
      elif piece.id.string.endsWith("claire_wine_glass/crystal") and piece.mesh != nil:
        for v in piece.mesh.vertices:
          if v.rawVec3[1] >= WineBowlYMin and v.rawVec3[1] <= WineBowlYMax:
            bowlB.add apply(piece.toWorld, v).rawVec3
    var minDist2 = Inf.float32
    for a in bowlA:
      for b in bowlB:
        let d = b - a
        let d2 = dot(d, d)
        if d2 < minDist2: minDist2 = d2
    let actualGap = if minDist2 < Inf.float32: sqrt(minDist2) else: -1.0'f32
    # Measure sleeve-cuff to hand-wrist-crease gap for both toast hands
    var lucasCuffPos, claireCuffPos, lucasForearm, claireForearm: Vec3
    var lucasHandPose, claireHandPose: Affine[Local, World]
    var gotLC, gotCC, gotLH, gotCH = false
    for idx, piece in ex.art.pieces:
      let nm = piece.id.string
      if nm.contains("actor_lucas") and nm.endsWith("/tailoring/sleeve-1"):
        let c = extractSleeveCuff(ex.art, idx, "/tailoring/sleeve-1")
        if c.ok:
          lucasCuffPos = c.cuffPos; lucasForearm = c.forearmDir; gotLC = true
      elif nm.contains("actor_claire") and nm.endsWith("/tailoring/sleeve1"):
        let c = extractSleeveCuff(ex.art, idx, "/tailoring/sleeve1")
        if c.ok:
          claireCuffPos = c.cuffPos; claireForearm = c.forearmDir; gotCC = true
      elif nm.endsWith("actor_lucas_hand_R/flesh"):
        lucasHandPose = piece.toWorld; gotLH = true
      elif nm.endsWith("actor_claire_hand_L/flesh"):
        claireHandPose = piece.toWorld; gotCH = true
    echo "  Frame f", align($fIdx, 3, '0'), " (t=", formatFloat(tSec, ffDecimal, 3), "s, lift=",
         formatFloat(lift, ffDecimal, 3), "):"
    echo "    planGlassClink bowlGapM = ", formatFloat(clink.bowlGapM * 1000.0'f32, ffDecimal, 2),
         " mm | emitted bowl minDist = ", formatFloat(actualGap * 1000.0'f32, ffDecimal, 2), " mm",
         (if actualGap >= 0'f32 and actualGap <= 0.002'f32: " [PASS <= 2.0 mm]" else: " [CHECK]")
    if gotLC and gotLH:
      let expectedCuffOnHand = apply(lucasHandPose, localPoint(0.0'f32, -0.010'f32, 0.0'f32)).rawVec3
      let lucasGap = length(expectedCuffOnHand - lucasCuffPos)
      let pinchErr = length(apply(lucasHandPose, localPoint(WinePinchLocalInHand[0], WinePinchLocalInHand[1], WinePinchLocalInHand[2])).rawVec3 - clink.gripWorldA)
      echo "    Lucas R toast cuff-to-wrist gap = ", formatFloat(lucasGap * 1000.0'f32, ffDecimal, 2),
           " mm [", (if lucasGap < 0.025'f32: "PASS" else: "CHECK"),
           "] | stem pinch err = ", formatFloat(pinchErr * 1000.0'f32, ffDecimal, 3), " mm"
      echo "      cuffPos=", lucasCuffPos, " forearm=", lucasForearm, " handWrist=", expectedCuffOnHand, " diff=", expectedCuffOnHand - lucasCuffPos, " gripA=", clink.gripWorldA
    if gotCC and gotCH:
      # Claire's 3/4 sleeve (`sleeveEnd = 10.25/12`) stops ~7.8 cm proximal to the anatomical wrist
      # while `HandModel`'s bare forearm extends 9.5 cm proximal (`y = -0.095 m`), tucking cleanly inside the cuff!
      let claireExpectedWrist = claireCuffPos + claireForearm * 0.078'f32
      let claireHandWrist = apply(claireHandPose, localPoint(0.0'f32, -0.022'f32, 0.0'f32)).rawVec3
      let claireGap = length(claireHandWrist - claireExpectedWrist)
      let forearmTip = apply(claireHandPose, localPoint(0.0'f32, -0.095'f32, 0.0'f32)).rawVec3
      let tuckIn = dot(claireCuffPos - forearmTip, claireForearm)
      let pinchErr = length(apply(claireHandPose, localPoint(WinePinchLocalInHand[0], WinePinchLocalInHand[1], WinePinchLocalInHand[2])).rawVec3 - clink.gripWorldB)
      echo "    Claire L toast 3/4-cuff-to-wrist gap = ", formatFloat(claireGap * 1000.0'f32, ffDecimal, 2),
           " mm [", (if claireGap < 0.025'f32: "PASS" else: "CHECK"),
           "] | forearm tuck inside 3/4 cuff = ", formatFloat(tuckIn * 1000.0'f32, ffDecimal, 1),
           " mm | stem pinch err = ", formatFloat(pinchErr * 1000.0'f32, ffDecimal, 3), " mm"
      echo "      cuffPos=", claireCuffPos, " expectedWrist=", claireExpectedWrist, " handWrist=", claireHandWrist, " diff=", claireHandWrist - claireExpectedWrist, " gripB=", clink.gripWorldB

proc applyCompGradeLinearInPlace*(img: var Image, grade: CompGrade) =
  ## Apply `CompGrade`'s linear-light pipeline (exposure, ASC CDL, contrast, saturation,
  ## HDR golden anamorphic streak, bloom, lateral CA, vignette) directly in-place on a
  ## denoised linear `Image` inside `renderGpuFinal.withPostLinear` before `fmAgX` tonemapping!
  let w = int(img.width)
  let h = int(img.height)
  let n = w * h
  if w <= 0 or h <= 0 or img.rgba.len != n: return
  var bundle = AovBundle(
    width: w,
    height: h,
    beauty: newSeq[Vec3](n),
    farSkyDepthM: DefaultFarSkyDepthM,
  )
  for i in 0 ..< n:
    let c = img.rgba[i]
    bundle.beauty[i] = [
      (if isFinite(c[0]) and c[0] > 0.0'f32: c[0] else: 0.0'f32),
      (if isFinite(c[1]) and c[1] > 0.0'f32: c[1] else: 0.0'f32),
      (if isFinite(c[2]) and c[2] > 0.0'f32: c[2] else: 0.0'f32),
    ]
  if img.depthM.len == n:
    bundle.depth = newSeq[float32](n)
    let hasLabels = img.labels.len == n
    for i in 0 ..< n:
      let d = img.depthM[i]
      let isSky = hasLabels and img.labels[i] == 0'u32
      bundle.depth[i] = if isSky or not isFinite(d) or d <= 0.0'f32: DefaultFarSkyDepthM else: d
  let gradedLin = applyCompGradeLinear(bundle, grade)
  for i in 0 ..< n:
    let g = gradedLin[i]
    img.rgba[i] = [g[0], g[1], g[2], 1.0'f32]

proc renderDinnerAovFrame*(rig: DinnerRig, frame: int, outDir: string,
                           width, height, spp: int) =
  ## Render a full linear AOV bundle (`beauty`, `albedo`, `normal`, `depth`, `pieceId`,
  ## `aov_manifest.json`) at `frame` with GPU volumetric `bistroFlameGlsl` when available!
  let tk = Tick(frame * TicksPerFrame)
  let ex = rig.buildDinnerExposure(tk, visibleFlameFallback = not defined(animWithGl))
  let prevEx = if frame > 0 and frame notin CutFrames:
    rig.buildDinnerExposure(Tick((frame - 1) * TicksPerFrame),
                            visibleFlameFallback = not defined(animWithGl))
  else: default(Exposure)

  createDir(outDir)
  when defined(sculptDevelopment) and defined(animWithGl):
    let dev = getEnv("SCULPT_GPU", "7900 XTX")
    var gpuPt = openDiscreteGpu(dev)
    defer:
      if gpuPt.initialized:
        gpuPt.destroy()
    var pass = gpuPt.renderGpu(
      ex.art, width, height, ex.light,
      spp = spp,
      frameSeed = uint32(frame),
      extraMaterialGlsl = bistroFlameGlsl,
      bakeMaterials = true,
      matchLightSampling = true,
      resident = true,
      primaryWorkers = 0,
    )
    denoise(pass.image, pass.guides)
    let n = width * height
    var bundle = AovBundle(
      width: width,
      height: height,
      beauty: newSeq[Vec3](n),
      albedo: move(pass.guides.albedo),
      normal: move(pass.guides.normal),
      depth: newSeq[float32](n),
      pieceId: newSeq[int32](n),
      farSkyDepthM: 1000.0'f32,
      idManifest: initTable[int32, string](),
    )
    for idx, p in ex.art.pieces:
      bundle.idManifest[int32(idx)] = string(p.id)
    for i in 0 ..< n:
      let c = pass.image.rgba[i]
      bundle.beauty[i] = [
        (if isFinite(c[0]) and c[0] > 0.0'f32: c[0] else: 0.0'f32),
        (if isFinite(c[1]) and c[1] > 0.0'f32: c[1] else: 0.0'f32),
        (if isFinite(c[2]) and c[2] > 0.0'f32: c[2] else: 0.0'f32),
      ]
      let lbl = if i < pass.image.labels.len: pass.image.labels[i] else: 0'u32
      let d = if i < pass.image.depthM.len: pass.image.depthM[i] else: 0.0'f32
      if lbl == 0'u32 or d <= 0.0'f32 or not isFinite(d):
        bundle.depth[i] = bundle.farSkyDepthM
        bundle.pieceId[i] = -1'i32
      else:
        bundle.depth[i] = d
        bundle.pieceId[i] = int32(lbl) - 1'i32
    if bundle.albedo.len != n:
      bundle.albedo = newSeq[Vec3](n)
    if bundle.normal.len != n:
      bundle.normal = newSeq[Vec3](n)
    saveAovBundle(bundle, outDir)
    # Also save neutral raw AgX reference PNG + cinema-graded PNG/LIN for instant before/after diff!
    saveGradedOutput(bundle, gradeNeutral(), outDir / "raw.png", outDir / "raw.lin")
    saveGradedOutput(bundle, dinnerCinemaGrade(), outDir / "graded.png", outDir / "graded.lin")
    echo "[aov] Saved GPU volumetric-flame AOV bundle + raw/graded previews f=", frame,
         " (", width, "x", height, " @ ", spp, " spp) -> ", outDir
  else:
    let bundle = renderAovs(ex, width, height, spp, denoiseBeauty = true,
                            useGpu = false, prevExposure = prevEx,
                            hasPrev = (frame > 0 and frame notin CutFrames))
    saveAovBundle(bundle, outDir)
    saveGradedOutput(bundle, gradeNeutral(), outDir / "raw.png", outDir / "raw.lin")
    saveGradedOutput(bundle, dinnerCinemaGrade(), outDir / "graded.png", outDir / "graded.lin")
    echo "[aov] Saved CPU AOV bundle + raw/graded previews f=", frame,
         " (", width, "x", height, " @ ", spp, " spp) -> ", outDir

# ---------------------------------------------------------------------------
# 8. CLI Driver (`--playblast`, `--inspect`, `--scout`, `--aov`, `--render`)
# ---------------------------------------------------------------------------

proc printUsage() =
  echo """
Table for Two (`examples/dinner_date/dinner_scene.nim`)
Usage:
  dinner_scene --playblast [f1,f2,...]
  dinner_scene --inspect [f1,f2,...]
  dinner_scene --lip-audit
  dinner_scene --scout [f1,f2,...] [spp]
  dinner_scene --aov <frame> [outDir] [width] [height] [spp]
  dinner_scene --render <start> <end> <outDir> [width] [height] [spp] [--grade]
  dinner_scene --render-frames <f1,f2,...> <outDir> [width] [height] [spp] [--grade]
  dinner_scene --grade-aov <aovDir> <outPng> [outLin]
"""

when isMainModule:
  if paramCount() < 1:
    printUsage()
    quit(0)

  let mode = paramStr(1).toLowerAscii()
  if mode == "--grade-aov":
    if paramCount() < 3:
      quit "Expected: --grade-aov <aovDir> <outPng> [outLin]", 2
    let aovDir = paramStr(2)
    let outPng = paramStr(3)
    let outLin = if paramCount() >= 4: paramStr(4) else: ""
    let t0 = getMonoTime()
    let bundle = loadAovBundle(aovDir)
    saveGradedOutput(bundle, dinnerCinemaGrade(), outPng, outLin)
    echo "[grade-aov] Graded ", aovDir, " -> ", outPng,
         (if outLin.len > 0: " + " & outLin else: ""),
         " (", inMilliseconds(getMonoTime() - t0), " ms)"
    quit(0)

  let tInit = getMonoTime()
  let hairs = parseInt(getEnv("DINNER_HAIRS", "26000"))
  let bakeAo = mode notin ["--playblast", "--inspect", "--lip-audit"] # fast playblast/inspect/audit; full AO for scout/aov/render!
  echo "[dinner_scene] Building DinnerRig (mode=", mode, ", hairs=", hairs, ", bakeAo=", bakeAo, ")..."
  let rig = newDinnerRig(hairs = hairs, bakeAo = bakeAo)
  echo "[dinner_scene] Rig ready in ", inMilliseconds(getMonoTime() - tInit), " ms (",
       rig.totalFrames, " frames, ", formatFloat(rig.durationSec, ffDecimal, 3), " s)"

  case mode
  of "--playblast":
    let frames = if paramCount() >= 2: parseFramesArg(paramStr(2), DefaultHeroFrames)
                 else: @DefaultHeroFrames
    let outDir = "build/dinner_date/playblast"
    rig.printReadShotDiagnostics(frames)
    let sc = rig.buildComposedDinnerScene(visibleFlameFallback = true, playblastStudioLight = true)
    var style = defaultPlayblastStyle()
    style.width = 600
    style.height = 250 # exact 2.4:1 CinemaScope playblast!
    style.samples = 2
    let pbT0 = getMonoTime()
    let files = renderPlayblast(sc, frames, outDir, style = style, fps = SceneFps,
                                encodeMp4 = false, useGpu = defined(animWithGl))
    echo "[playblast] Rendered ", files.len, " frames into ", outDir, " in ",
         inMilliseconds(getMonoTime() - pbT0), " ms"

  of "--lip-audit":
    rig.printV2Diagnostics()

  of "--inspect":
    let defaultInspect = @[12, 13, 60, 61, 115, 116, 204, 205, 268, 269, 358, 359]
    let frames = if paramCount() >= 2: parseFramesArg(paramStr(2), defaultInspect)
                 else: defaultInspect
    rig.printV2Diagnostics()
    rig.printReadShotDiagnostics(frames)
    let sc = rig.buildComposedDinnerScene(visibleFlameFallback = true, playblastStudioLight = true)
    let report = auditScene(sc, sampleFrames = frames, fps = SceneFps, floorY = 0.0'f32,
                            checkLightIntrusion = false, checkLook = false)
    echo "=== auditScene Report ==="
    echo "  frames=", report.frames.len, " errors=", report.errorCount,
         " warnings=", report.warnCount, " ok=", report.ok,
         " elapsedMs=", formatFloat(report.elapsedMs, ffDecimal, 1)
    for iss in report.issues:
      echo "  [", iss.severity, "] f=", iss.frame, " ", iss.code, " (", iss.piece, "): ", iss.message
    # Explicit cross-frame temporal continuity check with declared edit cuts [83, 248, 323]
    var exposures = newSeq[tuple[frame: int, ex: Exposure]](frames.len)
    for i, f in frames:
      exposures[i] = (frame: f, ex: rig.buildDinnerExposure(Tick(f * TicksPerFrame), visibleFlameFallback = true))
    let contIssues = auditSequenceContinuity(exposures, fps = SceneFps, cutFrames = CutFrames)
    echo "=== auditSequenceContinuity Report (cuts=", @CutFrames, ") ==="
    echo "  issues=", contIssues.len
    for iss in contIssues:
      echo "  [", iss.severity, "] f=", iss.frame, " ", iss.code, " (", iss.piece, "): ", iss.message

  of "--scout":
    let frames = if paramCount() >= 2: parseFramesArg(paramStr(2), DefaultHeroFrames)
                 else: @DefaultHeroFrames
    let spp = if paramCount() >= 3: parseInt(paramStr(3)) else: 6
    let outDir = "build/dinner_date/scout"
    createDir(outDir)
    const ScoutW = 840
    const ScoutH = 350
    rig.printReadShotDiagnostics(frames)
    let t0 = getMonoTime()
    when defined(sculptDevelopment) and defined(animWithGl):
      let basePreset = take(ScoutW div 2, spp, 12, height = ScoutH div 2).finalRender.nativeDelivery(spp)
      let dev = getEnv("SCULPT_GPU", "7900 XTX")
      for f in frames:
        let tag = "f" & align($f, 3, '0') & "_" & $shotAtFrame(f)
        let subDir = outDir / ("tmp_" & tag)
        createDir(subDir)
        let linPath = outDir / (tag & ".lin")
        let preset = basePreset.withPostLinear(proc(img: var Image) = writeLin1(linPath, img), "dump_lin1")
        let capturedF = f
        let comp: Composition = proc(tk: Tick): Exposure =
          rig.buildDinnerExposure(Tick(capturedF * TicksPerFrame),
                                  visibleFlameFallback = false,
                                  outputTick = some(tk))
        let ts = getMonoTime()
        discard edit(comp).renderGpuFinal(subDir, 0, 1, dev, preset,
                                          extraMaterialGlsl = bistroFlameGlsl, pipeline = true)
        let dstPpm = outDir / (tag & ".ppm")
        for p in walkFiles(subDir / "*.ppm"):
          moveFile(p, dstPpm)
          break
        removeDir(subDir)
        echo "[scout] GPU rendered ", tag, " -> ", dstPpm, " + ", linPath,
             " (", inMilliseconds(getMonoTime() - ts), " ms)"
    else:
      let cfg = take(width = ScoutW, samples = spp, workers = 12, slices = 1, height = ScoutH).cinematic
      for f in frames:
        let tag = "f" & align($f, 3, '0') & "_" & $shotAtFrame(f)
        let capturedF = f
        let comp: Composition = proc(tk: Tick): Exposure =
          rig.buildDinnerExposure(Tick(capturedF * TicksPerFrame),
                                  visibleFlameFallback = true,
                                  outputTick = some(tk))
        let rf = expose(comp, 0, cfg)
        writeFrame(rf, outDir / tag)
        echo "[scout] CPU rendered ", tag, " -> ", outDir / (tag & ".ppm")
    echo "[scout] Finished ", frames.len, " frames in ", inMilliseconds(getMonoTime() - t0), " ms"

  of "--aov":
    if paramCount() < 2:
      quit "Expected: --aov <frame> [outDir] [width] [height] [spp]", 2
    let frame = parseInt(paramStr(2))
    let outDir = if paramCount() >= 3: paramStr(3) else: "build/dinner_date/aov_f" & align($frame, 3, '0')
    let width  = if paramCount() >= 4: parseInt(paramStr(4)) else: MasterWidth
    let height = if paramCount() >= 5: parseInt(paramStr(5)) else: MasterHeight
    let spp    = if paramCount() >= 6: parseInt(paramStr(6)) else: 16
    rig.renderDinnerAovFrame(frame, outDir, width, height, spp)

  of "--grade-aov":
    if paramCount() < 3:
      quit "Expected: --grade-aov <aovDir> <outPng> [outLin]", 2
    let aovDir = paramStr(2)
    let outPng = paramStr(3)
    let outLin = if paramCount() >= 4: paramStr(4) else: ""
    let bundle = loadAovBundle(aovDir)
    saveGradedOutput(bundle, dinnerCinemaGrade(), outPng, outLin)
    echo "[grade-aov] Graded ", aovDir, " -> ", outPng, (if outLin.len > 0: " + " & outLin else: "")

  of "--render":
    if paramCount() < 4:
      quit "Expected: --render <start> <end> <outDir> [width] [height] [spp] [--grade]", 2
    let startF = parseInt(paramStr(2))
    let endF   = parseInt(paramStr(3))
    let outDir = paramStr(4)
    var posArgs: seq[string]
    var applyGrade = false
    for idx in 5 .. paramCount():
      let a = paramStr(idx)
      if a == "--grade":
        applyGrade = true
      else:
        posArgs.add a
    let width  = if posArgs.len >= 1: parseInt(posArgs[0]) else: MasterWidth
    let height = if posArgs.len >= 2: parseInt(posArgs[1]) else: MasterHeight
    let spp    = if posArgs.len >= 3: parseInt(posArgs[2]) else: 4
    createDir(outDir)
    let movie = rig.buildDinnerEdit(visibleFlameFallback = not defined(animWithGl),
                                    forCompGrade = applyGrade,
                                    resumeStartFrame = startF)
    let preset = take(width div 2, spp, 12, height = height div 2).finalRender
    when defined(sculptDevelopment) and defined(animWithGl):
      let dev = getEnv("SCULPT_GPU", "7900 XTX")
      echo "[render] GPU HD delivery frames ", startF, "..<", endF,
           " (", width, "x", height, " @ ", spp, " spp, 2x adaptive temporal-uncertainty, grade=", applyGrade, ") -> ", outDir
      let auditEx = rig.buildDinnerExposure(Tick(startF * TicksPerFrame), visibleFlameFallback = false)
      auditBistroEmitters(auditEx.art, "f" & align($startF, 3, '0'))
      echo "[render] Deterministic air.pointLight count = ", auditEx.light.air.lampLanes.len
      discard movie.renderGpuFinal(outDir, startF, endF, dev, preset,
                                   resume = true,
                                   extraMaterialGlsl = bistroFlameGlsl,
                                   overlap = true)
    else:
      movie.renderFinal(outDir, startF, endF, preset, resume = true)

  of "--render-frames":
    if paramCount() < 3:
      quit "Expected: --render-frames <f1,f2,...> <outDir> [width] [height] [spp] [--grade]", 2
    let frames = parseFramesArg(paramStr(2), DefaultHeroFrames)
    let outDir = paramStr(3)
    var posArgs: seq[string]
    var applyGrade = false
    for idx in 4 .. paramCount():
      let a = paramStr(idx)
      if a == "--grade":
        applyGrade = true
      else:
        posArgs.add a
    let width  = if posArgs.len >= 1: parseInt(posArgs[0]) else: MasterWidth
    let height = if posArgs.len >= 2: parseInt(posArgs[1]) else: MasterHeight
    let spp    = if posArgs.len >= 3: parseInt(posArgs[2]) else: 32
    createDir(outDir)
    let tmpDir = outDir / "_tmp_batch"
    if dirExists(tmpDir): removeDir(tmpDir)
    createDir(tmpDir)

    proc frameComp(fNum: int): Composition =
      let capturedF = fNum
      result = proc(tk: Tick): Exposure =
        rig.buildDinnerExposure(Tick(capturedF * TicksPerFrame),
                                shotOverride = some(shotAtFrame(capturedF)),
                                visibleFlameFallback = not defined(animWithGl),
                                outputTick = some(tk),
                                forCompGrade = applyGrade)

    var cuts: seq[Cut]
    for i in 1 ..< frames.len:
      cuts.add Beat(tick: Tick(i * TicksPerFrame), name: "f" & $frames[i]).cut(frameComp(frames[i]))
    let batchEdit = edit(frameComp(frames[0]), cuts)
    let preset = take(width div 2, spp, 12, height = height div 2).finalRender.nativeDelivery(spp)
    let tBatch = getMonoTime()
    when defined(sculptDevelopment) and defined(animWithGl):
      let dev = getEnv("SCULPT_GPU", "7900 XTX")
      echo "[render-frames] GPU batch ", frames, " (", width, "x", height, " @ ", spp,
           " spp, grade=", applyGrade, ") -> ", outDir
      discard batchEdit.renderGpuFinal(tmpDir, 0, frames.len, dev, preset,
                                       resume = false,
                                       extraMaterialGlsl = bistroFlameGlsl,
                                       pipeline = true,
                                       resident = true,
                                       hip = true,
                                       overlap = true)
    else:
      batchEdit.renderFinal(tmpDir, 0, frames.len, preset, resume = false)
    var ppms: seq[string]
    for p in walkFiles(tmpDir / "*.ppm"):
      ppms.add p
    ppms.sort()
    doAssert ppms.len == frames.len, "Expected " & $frames.len & " rendered ppm frames, got " & $ppms.len
    for i, srcPpm in ppms:
      let fNum = frames[i]
      let dstPpm = outDir / ("f" & align($fNum, 3, '0') & "_" & $shotAtFrame(fNum) & ".ppm")
      moveFile(srcPpm, dstPpm)
    removeDir(tmpDir)
    let totalMs = inMilliseconds(getMonoTime() - tBatch)
    echo "[render-frames] Rendered ", frames.len, " frames in ", totalMs, " ms (",
         formatFloat(float64(totalMs) / float64(max(1, frames.len)) / 1000.0, ffDecimal, 2), " s/frame)"

  else:
    echo "Unknown mode: ", mode
    printUsage()
    quit(2)
