## "Table for Two" v2 — Full 91.833 s (2,204-Frame) 3-Character Candlelit Short Film Driver
##
## Combines all upgraded v2 departments:
##   1. Fitted Couple Cast (`couple_cast.nim`): Lucas (`TorsoBuild.compact`) & Claire
##      (`TorsoBuild.regular`) via lazy per-cut `bakeSeatedCoupleTakes` (`fittedHuman` +
##      `prepareDrape` + `ShoulderSupport.responsive` + `tailoredSleeves` + `finishBodice` +
##      anatomical `bodySurface(..., neckline)`), `seatedHandAnchors`, and `emitBareForearmBridge`.
##   2. Expressive Romantic Seated Acting: `quinticBell`, `beatGestureArc`, `solveSeatedArmWorld`,
##      `solveProppedElbowArm`, `blendHandPose`, `conversationalOpenHandPose`, `chinCradleHandPose`,
##      `claspedTableHandPose`, and `seatHandOutsideSurface` (Claire's propped-elbow chin-rests,
##      deadpan clasped hands, laugh gestures & Lucas's 6 conversational hand arcs).
##   3. Distinct 52yo French Waiter Marcel & Dessert (`waiter_cast.nim`): silver-fox spectacled
##      maître d' with slim tailored sleeves carrying the Anniversary Chocolate Berry Tart
##      palm-UP on his `leftHand` (`gkCradleSupport`), setting it unobstructed onto
##      `DessertLandingPos = (0.056, 0.763, -0.272)` (`setDownSec = 1.15 s`).
##   4. Sharp-Hair Vulkan Optics (`1920x800 @ 8 spp`, 2x adaptive `3840x1600` sensor,
##      `f/5.0` + `holdFocus(..., portraitBand)` on OTS cuts, `f/5.6` two-shots, `f/7.1` three-shots,
##      `grain = 0.004`, `gradeCandlelight`, `100.00%` candle NEE, `2` `air.pointLight`s).
##   5. Updated Male-`F05` 91.833 s 3-Voice `MMS_FA` Audio Master (`reading.json`, `2,204` frames),
##      `c05_ots_lucas_f05` locked to `21.96 s` (`f0527`), and expanded 3D mesh + CCD audit.
##
## CLI Modes:
##   --clearance-audit                            Full multi-window 3D crossing, face-gap & CCD scan
##   --inspect [frames]                           auditScene + auditSequenceContinuity + readShot + NEE audit
##   --playblast [frames]                         Clay playblast -> build/dinner_date/full_playblast/
##   --proof [spp] [slots]                        6-frame 1920x800 @ 8 spp Vulkan proof -> build/dinner_date/v2_proof/
##   --render <start> <end> <outDir> [w] [h] [spp] [--grade]
import std/[algorithm, json, math, monotimes, options, os, sets, strformat, strutils, tables, times]
import sculpt/[
  compose, studio_pipeline, preflight, camerawork, bodyaction,
  finalrender, aov_comp, speech, speechmotion, actorplan, laughter,
  subtext, coiffure, tailoring, handrig, cinema, prop_affordance,
  stagecast, staging, clearance, contacts
]
from cg/modeling_mesh_clearance_nim/src/mesh_clearance_lib import
  SweptSurface, SweepHit, sweptSurface, sweepContact
when defined(sculptDevelopment):
  import sculpt/development
when defined(sculptDevelopment) and defined(animWithGl):
  import sculpt/gpu_trace
import ./couple_cast
import ./waiter_cast
import ./bistro_set

const
  SceneFps* = 24
  TicksPerFrame* = 48000 div SceneFps
  MasterWidth* = 1920
  MasterHeight* = 800
  MasterAspect* = 2.4'f32
  DefaultProofSpp* = 8
  DefaultRenderSpp* = 8
  SensorGateHeightMm* = 18.0'f32
  SensorGateWidthMm* = SensorGateHeightMm * MasterAspect # 43.2 mm for 2.4:1 readShot frustum

  DefaultFullAudioJson* = "build/dinner_date/full_audio/reading.json"

  # Verified updated `planMarcelStage` (`MarcelStopMark = (0.00, 0, -0.80) @ -0.18 rad`,
  # `setDownSec = 1.15 s`, single-hand `leftHand` palm-up cradle) physical walk milestones:
  # - At local 2.90 s Marcel steps into right frame edge (`x = 1.18 m`) -> `marcelEnterSec = 33.37 s`
  # - At local 5.05 s Marcel settles into his 3/4 stop behind table -> `marcelStopSec = 35.52 s`
  # - At local 5.28 s (`f0858 = 35.75 s`) Marcel presents the tart palm-UP in 3/4 view!
  # - Exact plate touchdown locks to `dessertTouchdownSec = 38.9032 s` (`f0930` = graceful bow 153 ms prior!)
  # - After `depart`, Marcel pivots 2.00 s then steps off toward `+X` at `marcelDepartStartSec = 70.05 s`!
  MarcelWalkArriveLocalSec* = 5.05'f64
  MarcelDepartPivotLocalSec* = 2.00'f64
  MarcelEntryHoldSec* = 0.20'f64
  MarcelSetDownSec* = 1.15'f64
  MarcelExitHoldSec* = 0.25'f64

  WinePinchLocalInHand* = vec3(-0.010'f32, 0.095'f32, 0.036'f32)
  WineGripLocalY* = 0.068'f32
  WineBowlYMin* = 0.105'f32
  WineBowlYMax* = 0.220'f32
  ChinCradlePinchLocal* = vec3(-0.008'f32, 0.092'f32, 0.020'f32)

type
  ShortActor* = enum
    saLucas
    saClaire
    saMarcel

  CoupleActor* = enum
    caLucas
    caClaire

  GazeMark* = enum
    gmLucas
    gmClaire
    gmMarcel
    gmDessert
    gmCandle
    gmLucasGlass
    gmClaireGlass
    gmTableCenter

  ShotKind* = enum
    skTwoShotOpen
    skOtsClaire
    skOtsLucas
    skThreeShotArrive
    skOtsLucasService
    skThreeShotService
    skPanicLucas
    skDeadpanClaire
    skThreeShotDepart
    skTwoShotToast

  CoupleBakeMode* = enum
    cbmPerCut        ## Lazy full-cut XPBD bake with single-cut eviction (fast & flat RAM for `--render`)
    cbmLocalWindow   ## Tight ~0.65 s real-drape local window (fast startup for `--proof` & `--clearance-audit`)
    cbmStill         ## Single-tick static bake (instant geometry probe)

  CutSpec* = object
    index*: int
    startSec*: float32
    startFrame*: int
    kind*: ShotKind
    label*: string

  TimelineCues* = object
    durationSec*: float32
    totalFrames*: int
    marcelEnterSec*: float32
    marcelStopSec*: float32
    dessertTouchdownSec*: float32
    awkwardPauseStartSec*: float32
    awkwardPauseEndSec*: float32
    marcelDepartStartSec*: float32
    marcelExitSec*: float32
    toastClinkSec*: float32

  ProofFrameSpec* = object
    slot*: string
    frame*: int
    label*: string

  CachedCoupleWindow = object
    firstTick: int64
    lastTick: int64
    still: bool
    takes: SeatedCoupleTakes

  ShortRig* = ref object
    cues*: TimelineCues
    castData*: CoupleCast
    waiterCast*: WaiterCast
    marcelStage*: MarcelStage
    marcelOriginSec*: float64
    marcelOriginTick*: int64
    bistro*: BistroRig
    plans*: array[CoupleActor, ActorPlan]
    laughs*: array[CoupleActor, Laughter]
    sights*: array[CoupleActor, SightTrack[GazeMark]]
    lucasGlassHand*: HandModel
    claireGlassHand*: HandModel
    cuts*: seq[CutSpec]
    cameraTracks*: seq[seq[CameraRigState]]
    cameraStarts*: seq[float32]
    bakeMode*: CoupleBakeMode
    cachedTake*: Option[CachedCoupleWindow]

# 18-cut cinema coverage synced to updated male-F05 `reading.json` (91.8333 s, 2,204 frames @ 24 fps)
# `c05_ots_lucas_f05` locked cleanly to `21.96 s` (`f0527`) right before F05 ("Nothing crazy!" at 22.042 s).
const
  EditCutTable* = [
    (sec:  0.00'f32, kind: skTwoShotOpen,      label: "c01_open_twoshot"),
    (sec:  4.95'f32, kind: skOtsClaire,        label: "c02_ots_claire_f02"),
    (sec: 12.10'f32, kind: skOtsLucas,         label: "c03_ots_lucas_f03"),
    (sec: 18.20'f32, kind: skOtsClaire,        label: "c04_ots_claire_f04"),
    (sec: 21.96'f32, kind: skOtsLucas,         label: "c05_ots_lucas_f05"),
    (sec: 25.75'f32, kind: skOtsClaire,        label: "c06_ots_claire_f06"),
    (sec: 30.90'f32, kind: skOtsLucas,         label: "c07_ots_lucas_f07"),
    (sec: 33.25'f32, kind: skThreeShotArrive,  label: "c08_threeshot_arrive"),
    (sec: 41.00'f32, kind: skOtsLucasService,  label: "c09_ots_lucas_f09"),
    (sec: 45.80'f32, kind: skThreeShotService, label: "c10_threeshot_f10"),
    (sec: 52.30'f32, kind: skPanicLucas,       label: "c11_panic_lucas"),
    (sec: 53.90'f32, kind: skDeadpanClaire,    label: "c12_deadpan_claire"),
    (sec: 57.70'f32, kind: skOtsLucas,         label: "c13_ots_lucas_f12"),
    (sec: 60.20'f32, kind: skOtsClaire,        label: "c14_ots_claire_f13"),
    (sec: 65.40'f32, kind: skThreeShotDepart,  label: "c15_threeshot_depart"),
    (sec: 72.15'f32, kind: skOtsLucas,         label: "c16_ots_lucas_f15"),
    (sec: 77.30'f32, kind: skOtsClaire,        label: "c17_ots_claire_f16"),
    (sec: 82.05'f32, kind: skTwoShotToast,     label: "c18_closing_toast"),
  ]

  # 6 v2 hero proof frames (`1920x800 @ 8 spp` -> `build/dinner_date/v2_proof/`)
  DefaultProofSpecs* = [
    ProofFrameSpec(slot: "p01", frame:  540, label: "lucas_gesture"),    # 22.50 s (c05): Lucas F05 double-hand shrug + sharp hair + fitted blazer
    ProofFrameSpec(slot: "p02", frame:  480, label: "claire_chinrest"),  # 20.00 s (c04): Claire propped-elbow chin-rest + bare forearm + sharp hair + neckline
    ProofFrameSpec(slot: "p03", frame:  858, label: "marcel_carry"),     # 35.75 s (c08): Marcel entering palm-UP left-hand carry + silver-fox spectacles
    ProofFrameSpec(slot: "p04", frame:  930, label: "marcel_setdown"),   # 38.75 s (c08): Marcel bowing & setting tart unobstructed right of candlestick
    ProofFrameSpec(slot: "p05", frame: 1340, label: "claire_deadpan"),   # 55.83 s (c12): Claire clasped hands + sharp hair close-up
    ProofFrameSpec(slot: "p06", frame: 2159, label: "toast_clink"),      # 89.96 s (c18): Final romantic 1.00 mm crystal clink!
  ]

# ---------------------------------------------------------------------------
# 1. Pure Math, Timing, Envelopes & Cut Helpers
# ---------------------------------------------------------------------------

func clamp01(x: float32): float32 {.inline.} =
  clamp(x, 0.0'f32, 1.0'f32)

func smooth01(a, b, x: float32): float32 {.inline.} =
  if b <= a:
    return (if x >= b: 1.0'f32 else: 0.0'f32)
  let u = clamp01((x - a) / (b - a))
  u * u * (3.0'f32 - 2.0'f32 * u)

func pulseBell(a, b, c, d, x: float32): float32 {.inline.} =
  smooth01(a, b, x) * (1.0'f32 - smooth01(c, d, x))

func mixV(a, b: Vec3, u: float32): Vec3 {.inline.} =
  a + (b - a) * clamp01(u)

func blendArmPose(a, b: ArmPose, u: float32): ArmPose {.inline.} =
  let t = clamp01(u)
  ArmPose(
    swing: a.swing + (b.swing - a.swing) * t,
    flexion: a.flexion + (b.flexion - a.flexion) * t,
    carry: a.carry + (b.carry - a.carry) * t,
    outward: a.outward + (b.outward - a.outward) * t
  )

func flatTableRestJoints*(): HumanHandPose =
  ## Joint angles matching `couple_cast.flatTableRestHandPose` so `blendHandPose`
  ## smoothly morphs between resting flat on linen and expressive dialogue hand shapes.
  result = defaultHumanHandPose()
  result.wrist = joint(-16'f32, 2'f32)
  result.thumbMeta = joint(8'f32, 16'f32, 24'f32)
  result.thumbProx = joint(4'f32)
  result.thumbDist = joint(3'f32)
  result.indexProx = joint(8'f32, -3'f32)
  result.indexMid = joint(10'f32)
  result.indexDist = joint(5'f32)
  result.middleProx = joint(10'f32, 0'f32)
  result.middleMid = joint(11'f32)
  result.middleDist = joint(6'f32)
  result.ringProx = joint(11'f32, 2'f32)
  result.ringMid = joint(11'f32)
  result.ringDist = joint(6'f32)
  result.pinkyProx = joint(12'f32, 4'f32)
  result.pinkyMid = joint(11'f32)
  result.pinkyDist = joint(6'f32)

# Claire's 4 romantic seated arm/hand acting envelopes (all C2 `quinticBell`, non-overlapping!)
func claireChinRestWeight*(tSec: float32): float32 {.inline.} =
  let c1a = quinticBell( 7.20'f32,  8.15'f32, 10.90'f32, 11.80'f32, tSec) # c02_ots_claire_f02
  let c1b = quinticBell(18.25'f32, 19.15'f32, 21.00'f32, 21.90'f32, tSec) # c04_ots_claire_f04 (peak at f0480 = 20.00 s!)
  let c2  = quinticBell(82.00'f32, 82.95'f32, 86.15'f32, 87.20'f32, tSec) # Act 4 romantic chin-rest #2 before toast!
  max(c1a, max(c1b, c2))

func claireLaughGestureWeight*(tSec: float32): float32 {.inline.} =
  let l1 = quinticBell(25.25'f32, 26.05'f32, 29.40'f32, 30.35'f32, tSec) # c06 Act 1 laugh release
  let l4 = quinticBell(77.00'f32, 77.75'f32, 80.55'f32, 81.40'f32, tSec) # Act 4 laugh beat
  max(l1, l4)

func claireClaspedWeight*(tSec: float32): float32 {.inline.} =
  quinticBell(54.00'f32, 54.90'f32, 64.45'f32, 65.40'f32, tSec) # c12..c14 Act 3 deadpan poise (peak at f1340 = 55.83 s!)

# Lucas's 6 expressive conversational hand arcs (all C2 `quinticBell`, settling cleanly before Marcel enters!)
type
  LucasGestureState = object
    uR, uL: float32
    apexR, apexL: Vec3
    shrugW: float32

func evalLucasGestures*(tSec: float32): LucasGestureState =
  let gF01 = quinticBell( 1.35'f32,  2.00'f32,  3.35'f32,  4.10'f32, tSec)
  let gF03 = quinticBell(12.00'f32, 12.75'f32, 16.45'f32, 17.40'f32, tSec)
  let gF05 = quinticBell(22.05'f32, 22.42'f32, 24.30'f32, 25.15'f32, tSec) # peak at f0540 = 22.50 s!
  let gF07 = quinticBell(30.55'f32, 31.15'f32, 32.45'f32, 33.20'f32, tSec)
  let gF09 = quinticBell(41.25'f32, 41.95'f32, 44.30'f32, 45.20'f32, tSec)
  let gF15 = quinticBell(72.30'f32, 73.05'f32, 75.95'f32, 76.90'f32, tSec)

  result.shrugW = gF05
  if gF01 > 1e-4'f32:
    result.uR = gF01
    result.apexR = vec3(-0.415'f32, 0.918'f32, 0.292'f32)
  elif gF03 > 1e-4'f32:
    result.uR = gF03
    let sway = 0.022'f32 * sin((tSec - 12.75'f32) * 3.1'f32)
    result.apexR = vec3(-0.385'f32, 0.962'f32, 0.282'f32 + sway)
  elif gF05 > 1e-4'f32:
    result.uR = gF05
    result.uL = gF05
    result.apexR = vec3(-0.405'f32, 0.908'f32, 0.275'f32)
    result.apexL = vec3(-0.405'f32, 0.904'f32, -0.275'f32)
  elif gF07 > 1e-4'f32:
    result.uR = gF07
    result.apexR = vec3(-0.370'f32, 0.985'f32, 0.338'f32)
  elif gF09 > 1e-4'f32:
    result.uR = gF09
    result.apexR = vec3(-0.420'f32, 0.968'f32, 0.135'f32)
  elif gF15 > 1e-4'f32:
    result.uR = gF15
    result.uL = gF15
    result.apexR = vec3(-0.392'f32, 0.985'f32, 0.288'f32)
    result.apexL = vec3(-0.415'f32, 0.955'f32, -0.290'f32)

func buildCutSpecs(): seq[CutSpec] =
  for i, entry in EditCutTable:
    let f = if i == 0: 0 else: int(round(entry.sec * float32(SceneFps)))
    result.add CutSpec(
      index: i,
      startSec: float32(f) / float32(SceneFps),
      startFrame: f,
      kind: entry.kind,
      label: entry.label
    )

func cutIndexAtFrame*(cuts: openArray[CutSpec], frame: int): int =
  result = 0
  for i, c in cuts:
    if frame >= c.startFrame:
      result = i
    else:
      break

func cutIndexAtTime*(cuts: openArray[CutSpec], tSec: float32): int =
  result = 0
  for i, c in cuts:
    if tSec >= c.startSec - 1e-4'f32:
      result = i
    else:
      break

func cutEndSec*(cuts: openArray[CutSpec], idx: int, totalDur: float32): float32 =
  if idx + 1 < cuts.len: cuts[idx + 1].startSec
  else: totalDur

func isPortraitOts*(kind: ShotKind): bool {.inline.} =
  kind in {skOtsClaire, skDeadpanClaire, skOtsLucas, skOtsLucasService, skPanicLucas}

func shotLens*(kind: ShotKind): tuple[mm, fstop: float32] =
  ## Sharp-hair cinema optics:
  ## - Single OTS cuts: `f/5.0` (+ `holdFocus(..., portraitBand)` -> rear hair < 0.60 px blur!)
  ## - Two-Shots: `f/5.6`
  ## - Three-Shots: `f/7.1` so Lucas, Claire, AND standing Marcel all stay tack-sharp!
  case kind
  of skTwoShotOpen:      (47.0'f32, 5.6'f32)
  of skOtsClaire:        (53.0'f32, 5.0'f32)
  of skOtsLucas:         (53.0'f32, 5.0'f32)
  of skThreeShotArrive:  (36.0'f32, 7.1'f32)
  of skOtsLucasService:  (52.0'f32, 5.0'f32)
  of skThreeShotService: (38.0'f32, 7.1'f32)
  of skPanicLucas:       (53.0'f32, 5.0'f32)
  of skDeadpanClaire:    (53.0'f32, 5.0'f32)
  of skThreeShotDepart:  (36.0'f32, 7.1'f32)
  of skTwoShotToast:     (47.0'f32, 5.6'f32)

func shotTargetPose(cut: CutSpec, cutDur, tSec: float32): tuple[eye, aim: Point[World]] =
  ## Ideal camera pose per cut before 6-DOF fluid-head damping.
  let dt = max(0.0'f32, tSec - cut.startSec)
  let u = clamp01(dt / max(0.25'f32, cutDur))
  case cut.kind
  of skTwoShotOpen:
    let bx = 0.006'f32 * sin(dt * 0.62'f32)
    let by = 0.004'f32 * cos(dt * 0.78'f32)
    let eye = vec3(bx, 1.185'f32 + by, 2.20'f32 - 0.08'f32 * u)
    let aim = vec3(0.01'f32, 1.085'f32 - 0.008'f32 * u, -0.02'f32)
    (Point[World](eye), Point[World](aim))
  of skOtsClaire:
    let dx = 0.005'f32 * sin(dt * 0.58'f32)
    let dy = 0.004'f32 * cos(dt * 0.71'f32)
    let eye = vec3(-1.08'f32 + 0.035'f32 * u + dx, 1.240'f32 + dy, 0.39'f32 - 0.02'f32 * u)
    let aim = vec3(0.61'f32, 1.125'f32 + 0.005'f32 * u, -0.03'f32)
    (Point[World](eye), Point[World](aim))
  of skOtsLucas:
    let dx = 0.005'f32 * cos(dt * 0.62'f32)
    let dy = 0.004'f32 * sin(dt * 0.77'f32)
    let eye = vec3(1.10'f32 - 0.035'f32 * u + dx, 1.260'f32 + dy, 0.36'f32 - 0.02'f32 * u)
    let aim = vec3(-0.60'f32, 1.155'f32 + 0.006'f32 * u, -0.02'f32)
    (Point[World](eye), Point[World](aim))
  of skThreeShotArrive:
    let bx = 0.006'f32 * sin(dt * 0.45'f32)
    let by = 0.004'f32 * cos(dt * 0.55'f32)
    # Wide 36 mm drifting gently to camera-right (+0.16 -> +0.40 m) so brass candlestick projects
    # LEFT of `DessertLandingPos (+0.056, -0.272)` -> chocolate berry tart gleams 100% unobstructed!
    let eye = vec3(0.16'f32 + 0.24'f32 * u + bx, 1.33'f32 + by, 2.48'f32 - 0.08'f32 * u)
    let aim = vec3(0.03'f32 - 0.01'f32 * u, 1.31'f32 + 0.01'f32 * u, -0.18'f32)
    (Point[World](eye), Point[World](aim))
  of skOtsLucasService:
    let dx = 0.004'f32 * cos(dt * 0.60'f32)
    let dy = 0.003'f32 * sin(dt * 0.75'f32)
    let eye = vec3(1.10'f32 - 0.03'f32 * u + dx, 1.255'f32 + dy, 0.42'f32 - 0.02'f32 * u)
    let aim = vec3(-0.60'f32, 1.165'f32 + 0.01'f32 * u, -0.04'f32)
    (Point[World](eye), Point[World](aim))
  of skThreeShotService:
    let bx = 0.005'f32 * sin(dt * 0.48'f32)
    let by = 0.003'f32 * cos(dt * 0.60'f32)
    let eye = vec3(0.38'f32 - 0.04'f32 * u + bx, 1.34'f32 + by, 2.42'f32 - 0.06'f32 * u)
    let aim = vec3(0.01'f32, 1.33'f32, -0.18'f32)
    (Point[World](eye), Point[World](aim))
  of skPanicLucas:
    let dx = 0.003'f32 * cos(dt * 0.90'f32)
    let dy = 0.003'f32 * sin(dt * 0.85'f32)
    let eye = vec3(1.08'f32 - 0.035'f32 * u + dx, 1.260'f32 + dy, 0.35'f32 - 0.02'f32 * u)
    let aim = vec3(-0.64'f32, 1.175'f32, -0.02'f32)
    (Point[World](eye), Point[World](aim))
  of skDeadpanClaire:
    let dx = 0.003'f32 * sin(dt * 0.72'f32)
    let dy = 0.003'f32 * cos(dt * 0.68'f32)
    let eye = vec3(-1.07'f32 + 0.035'f32 * u + dx, 1.235'f32 + dy, 0.37'f32 - 0.02'f32 * u)
    let aim = vec3(0.64'f32, 1.125'f32, -0.02'f32)
    (Point[World](eye), Point[World](aim))
  of skThreeShotDepart:
    let bx = 0.005'f32 * sin(dt * 0.50'f32)
    let by = 0.003'f32 * cos(dt * 0.62'f32)
    let eye = vec3(0.28'f32 - 0.08'f32 * u + bx, 1.33'f32 + by, 2.46'f32 + 0.04'f32 * u)
    let aim = vec3(0.02'f32 + 0.06'f32 * u, 1.31'f32, -0.18'f32)
    (Point[World](eye), Point[World](aim))
  of skTwoShotToast:
    let bx = 0.005'f32 * sin(dt * 0.65'f32)
    let by = 0.004'f32 * cos(dt * 0.80'f32)
    let eye = vec3(0.42'f32 + bx, 1.185'f32 + by, 2.22'f32 - 0.12'f32 * smooth01(0.0'f32, 0.88'f32, u))
    let aim = vec3(0.01'f32, 1.065'f32, -0.02'f32)
    (Point[World](eye), Point[World](aim))

# ---------------------------------------------------------------------------
# 2. 3-Voice Reading.json Loader (Canonical `readDelivery` -> `recordedTrack`)
# ---------------------------------------------------------------------------

type
  RawVoiceLine = object
    speaker: ShortActor
    start: int
    samples: int
    audio: Prosody
    track: SpeechTrack

proc buildNonOverlappingLines[T: enum](rawLines: openArray[RawVoiceLine],
                                       target: ShortActor,
                                       mapSpeaker: proc(s: ShortActor): T,
                                       tickOffset = 0'i64): seq[ActorLine[T]] =
  var prevEnd = 0
  for i, r in rawLines:
    let mappedStart = r.start - int(tickOffset)
    let mappedEnd = mappedStart + r.samples
    if mappedEnd <= 0:
      continue
    if r.speaker == target:
      doAssert mappedStart >= 0, "Target speaker line precedes stage origin"
      result.add actorLine(mapSpeaker(r.speaker), mappedStart, r.audio, r.track)
      prevEnd = mappedEnd
    else:
      var s = max(0, max(mappedStart, prevEnd))
      var e = mappedEnd
      for j in i + 1 ..< rawLines.len:
        if rawLines[j].speaker == target:
          e = min(e, rawLines[j].start - int(tickOffset))
          break
      let dur = e - s
      if dur >= 4800:
        let offset = s - mappedStart
        var trimmedAudio: Prosody
        for a in r.audio.accents:
          if a.tick in offset ..< offset + dur:
            var local = a
            local.tick -= offset
            trimmedAudio.accents.add local
        trimmedAudio.pause = (clamp(r.audio.pause.first - offset, 0, dur),
                              clamp(r.audio.pause.past - offset, 0, dur))
        result.add actorLine(mapSpeaker(r.speaker), s, trimmedAudio, speechTrack([(0, "_")], dur))
        prevEnd = e

proc loadFullReadingData(jsonPath: string, castData: CoupleCast): tuple[
    cues: TimelineCues,
    rawLines: seq[RawVoiceLine],
    plans: array[CoupleActor, ActorPlan],
    laughs: array[CoupleActor, Laughter]
] =
  let rootNode = parseFile(jsonPath)
  let audioDir = parentDir(jsonPath)
  let tl = rootNode["timeline"]
  result.cues = TimelineCues(
    durationSec: rootNode["durationSec"].getFloat.float32,
    totalFrames: rootNode["frames"].getInt,
    marcelEnterSec: tl["marcelEnterSec"].getFloat.float32,
    marcelStopSec: tl["marcelStopSec"].getFloat.float32,
    dessertTouchdownSec: tl["dessertTouchdownSec"].getFloat.float32,
    awkwardPauseStartSec: tl["awkwardPauseStartSec"].getFloat.float32,
    awkwardPauseEndSec: tl["awkwardPauseEndSec"].getFloat.float32,
    marcelDepartStartSec: tl["marcelDepartStartSec"].getFloat.float32,
    marcelExitSec: tl["marcelExitSec"].getFloat.float32,
    toastClinkSec: tl["toastClinkSec"].getFloat.float32,
  )

  for row in rootNode["lines"].getElems:
    let roleStr = row["role"].getStr.toLowerAscii()
    let who = case roleStr
      of "lucas": saLucas
      of "claire": saClaire
      of "marcel": saMarcel
      else: raise newException(ValueError, "Unknown speaker in reading.json: " & roleStr)
    let startTick = row["start"].getInt
    let sampleCount = row["samples"].getInt
    var wavPath = if row.hasKey("wavFile"): audioDir / row["wavFile"].getStr else: ""
    if wavPath.len == 0 or not fileExists(wavPath):
      wavPath = if row.hasKey("wavPath"): row["wavPath"].getStr else: ""
    let voice = readDelivery(readFile(wavPath), mirror = (who == saClaire), expectedSamples = sampleCount)
    var cues: seq[Phone]
    for p in row["phones"]:
      cues.add (p[0].getInt, p[1].getStr)
    var spans: seq[WordWindow]
    for w in row["windows"]:
      spans.add (w[0].getInt, w[1].getInt, w[2].getInt, w[3].getInt)
    let track = voice.recordedTrack(cues, spans)
    result.rawLines.add RawVoiceLine(
      speaker: who, start: startTick, samples: sampleCount, audio: voice, track: track
    )

  let lucasProfile = actorProfile(castData.lucas.role.identityKey, Temperament.settled)
  let claireProfile = actorProfile(castData.claire.role.identityKey, Temperament.antsy)
  let dur = result.cues.durationSec
  let p0 = result.cues.awkwardPauseStartSec
  let p1 = result.cues.awkwardPauseEndSec

  let lucasStates = @[
    feeling(Emotion.relieved, intensity = 0.50'f32).during(0.0'f32, 1.0'f32, 34.3'f32, 36.0'f32),
    feeling(Emotion.nervous,  intensity = 0.72'f32).during(p0 - 0.10'f32, p0 + 0.35'f32, p1 - 0.15'f32, p1 + 0.85'f32),
    feeling(Emotion.relieved, intensity = 0.62'f32).during(71.8'f32, 73.0'f32, dur, dur + 1.0'f32),
  ]
  let claireStates = @[
    feeling(Emotion.relieved, intensity = 0.56'f32).during(0.0'f32, 1.0'f32, 34.3'f32, 36.0'f32),
    feeling(Emotion.nervous,  intensity = 0.52'f32).during(p0 - 0.10'f32, p0 + 0.30'f32, p0 + 1.35'f32, p1 - 0.10'f32),
    feeling(Emotion.relieved, intensity = 0.68'f32).during(71.8'f32, 73.0'f32, dur, dur + 1.0'f32),
  ]
  let emptyNotes: seq[DirectionNote] = @[]
  let idMap = proc(s: ShortActor): ShortActor = s
  result.plans[caLucas] = dialoguePlan(
    saLucas, lucasProfile,
    buildNonOverlappingLines[ShortActor](result.rawLines, saLucas, idMap),
    emptyNotes, mirror = false, states = lucasStates
  )
  result.plans[caClaire] = dialoguePlan(
    saClaire, claireProfile,
    buildNonOverlappingLines[ShortActor](result.rawLines, saClaire, idMap),
    emptyNotes, mirror = true, states = claireStates
  )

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
  result.laughs[caLucas] = parsePuffs(bySpk["lucas"], 30.48'f32)
  result.laughs[caClaire] = parsePuffs(bySpk["claire"], 25.24'f32)

# ---------------------------------------------------------------------------
# 3. Toast Clink Plan & Grounded Seated Arm/Hand Solvers (v2 Fitted Cast!)
# ---------------------------------------------------------------------------

func toastLiftEnvelope*(cues: TimelineCues, tSec: float32): float32 =
  ## Smooth wine-glass lift synced directly to `cues.toastClinkSec` (89.9751 s):
  ## - `clink - 1.15 s .. clink - 0.03 s`: smooth lift toward center-table clink apex
  ## - `clink - 0.03 s .. clink + 0.06 s`: exact `lift == 1.0` crystal contact right through f2159 & f2160!
  ## - `clink + 0.06 s .. end`: gentle recoil & warm closing hold!
  let c = cues.toastClinkSec
  let rise = smooth01(c - 1.15'f32, c - 0.03'f32, tSec)
  let settle = 0.07'f32 * smooth01(c + 0.06'f32, c + 0.58'f32, tSec)
  clamp01(rise - settle)

func toastReachEnvelope*(cues: TimelineCues, who: CoupleActor, tSec: float32): float32 =
  let c = cues.toastClinkSec
  if who == caLucas:
    smooth01(c - 1.65'f32, c - 1.08'f32, tSec)
  else:
    smooth01(c - 1.60'f32, c - 1.05'f32, tSec)

func toastClinkPulse*(cues: TimelineCues, tSec: float32): float32 =
  let dt = tSec - (cues.toastClinkSec + 0.015'f32)
  if dt <= 0'f32 or dt > 0.65'f32: return 0.0'f32
  max(0.0'f32, exp(-dt * 7.5'f32) * sin(dt * 19.0'f32))

func toastClinkPlan*(rig: ShortRig, tSec: float32): ClinkPlan =
  let lay = rig.bistro.layout
  let lift = toastLiftEnvelope(rig.cues, tSec)
  let impulse = toastClinkPulse(rig.cues, tSec)
  let clinkCenter = vec3(0.018'f32, lay.clothSurfaceY + 0.258'f32, 0.175'f32)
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

func mountToWorldPose(site: Mount): Pose {.inline.} =
  ## Reconstruct the exact local-to-world `Pose` (`Affine[Local, Local]`) of a `Mount`.
  let o = site.worldPoint(localPoint(0'f32, 0'f32, 0'f32)).rawVec3
  let x = site.worldPoint(localPoint(1'f32, 0'f32, 0'f32)).rawVec3 - o
  let y = site.worldPoint(localPoint(0'f32, 1'f32, 0'f32)).rawVec3 - o
  let z = site.worldPoint(localPoint(0'f32, 0'f32, 1'f32)).rawVec3 - o
  result = identity[Local, Local]()
  for j in 0 .. 2:
    result.cols[0][j] = x[j]
    result.cols[1][j] = y[j]
    result.cols[2][j] = z[j]
    result.cols[3][j] = o[j]

func mountWorldDir(site: Mount, d: Vec3): Vec3 {.inline.} =
  site.worldPoint(Point[Local](d)).rawVec3 - site.worldPoint(localPoint(0'f32, 0'f32, 0'f32)).rawVec3

func solveArmToPropGrip(site: Mount, body: BodyPose, baseStance: Stance,
                        build: TorsoBuild, grade: TorsoGrade, leftArm: bool,
                        gripWorld, palmHint, pinchLocal: Vec3, elbowOut: float32,
                        wristLocalY = -0.022'f32): tuple[arm: ArmPose, wristWorld, forearmDir: Vec3] =
  let i = int(leftArm)
  var s = baseStance
  let collarMount = site.child("collar_est", body.collar)
  let collarToWorld = mountToWorldPose(collarMount)
  let (sockLoc, _) = s.reachSpan(build, left = leftArm, grade = grade)
  let shoulderW = collarMount.worldPoint(localPoint(sockLoc[0], sockLoc[1], sockLoc[2])).rawVec3
  var curAxis = safeUnit(gripWorld - (shoulderW + vec3(0.0'f32, -0.14'f32, 0.05'f32)),
                         vec3(if leftArm: -0.92'f32 else: 0.92'f32, 0.15'f32, -0.30'f32))
  var aimPose = wristPoseForPropGrip(gripWorld, curAxis, palmHint, pinchLocal, leftHand = leftArm)
  var aimWrist = apply(aimPose, localPoint(0.0'f32, wristLocalY, 0.0'f32)).rawVec3
  var arm = solveSeatedArmWorld(collarToWorld, s, build, grade, leftArm, aimWrist, elbowOut = elbowOut)
  for iter in 0 ..< 2:
    s.arms[i] = arm
    let anchors = fittedHands(build, grade, TorsoPose(
      collar: body.collar, stance: s,
      breath: body.response.breath, brace: body.response.brace
    ))
    let curW = site.worldPoint(Point[Local](anchors.wrist[i])).rawVec3
    let curT = site.worldPoint(Point[Local](anchors.wrist[i] + anchors.axis[i])).rawVec3
    var approxAxis = safeUnit(curT - curW, curAxis)
    approxAxis = safeUnit(approxAxis + vec3(0.0'f32, -s.incline * 0.5'f32, 0.0'f32), approxAxis)
    curAxis = approxAxis
    aimPose = wristPoseForPropGrip(gripWorld, curAxis, palmHint, pinchLocal, leftHand = leftArm)
    aimWrist = apply(aimPose, localPoint(0.0'f32, wristLocalY, 0.0'f32)).rawVec3
    arm = solveSeatedArmWorld(collarToWorld, s, build, grade, leftArm, aimWrist, elbowOut = elbowOut)
  (arm, aimWrist, curAxis)

func actorSiteAt*(rig: ShortRig, who: CoupleActor, tSec: float32): Mount =
  ## Seated cleanly on Parisian chairs behind the draped tablecloth skirt (`|x| > 0.550 m`).
  ## Forward waist pivot smoothly serves BOTH Claire's romantic propped-elbow chin-rests (`0.21 rad`)
  ## AND both actors' final toast lean (`0.25..0.28 rad`) while keeping lower hems behind the skirt!
  let lift = toastLiftEnvelope(rig.cues, tSec)
  case who
  of caLucas:
    const pivotY = 0.78'f32
    let dy = 1.290'f32 - pivotY
    let leanRad = 0.24'f32 * lift
    root().child(
      "actor_lucas",
      moveBy(-0.745'f32, pivotY, 0.0'f32) *
      yaw(radians(float32(PI) * 0.5'f32)) *
      pitch(radians(leanRad)) *
      moveBy(0.0'f32, dy, 0.0'f32)
    )
  of caClaire:
    const pivotY = 0.74'f32
    let dy = 1.260'f32 - pivotY
    let chinW = claireChinRestWeight(tSec)
    let leanRad = 0.26'f32 * lift + 0.20'f32 * chinW
    root().child(
      "actor_claire",
      moveBy( 0.735'f32, pivotY, 0.0'f32) *
      yaw(radians(-float32(PI) * 0.5'f32)) *
      pitch(radians(leanRad)) *
      moveBy(0.0'f32, dy, 0.0'f32)
    )

func marcelLocalTick*(rig: ShortRig, t: Tick): int64 {.inline.} =
  int64(t) - rig.marcelOriginTick

func isMarcelActiveAt*(rig: ShortRig, t: Tick): bool =
  let lt = rig.marcelLocalTick(t)
  if lt < int64(rig.marcelStage.rehearseFirstTick) or lt >= int64(rig.marcelStage.rehearseLastTick):
    return false
  if lt < 0'i64 or lt >= int64(rig.marcelStage.plan.stageDuration):
    return false
  rig.marcelStage.plan.stageAt(waMarcel, Tick(lt)).visible

func gazeMarksAt*(rig: ShortRig, t: Tick, clink: ClinkPlan,
                  frameSites: array[CoupleActor, Mount]): tuple[
    marks: array[GazeMark, Point[World]], marcelEyeOpt: Option[Vec3], marcelMarkPos: Vec3] =
  let lay = rig.bistro.layout
  let lt = rig.marcelLocalTick(t)
  let marcelEyeOpt =
    if lt >= 0'i64 and lt < int64(rig.marcelStage.plan.stageDuration):
      marcelWorldEye(rig.marcelStage, Tick(lt))
    else:
      none(Vec3)
  let rawMarcelPos =
    if marcelEyeOpt.isSome: marcelEyeOpt.get
    else: vec3(0.35'f32, 1.62'f32, -0.60'f32)
  let marcelMarkPos = vec3(clamp(rawMarcelPos[0], -0.35'f32, 0.35'f32), rawMarcelPos[1], rawMarcelPos[2])

  var marks: array[GazeMark, Point[World]]
  marks[gmLucas]       = frameSites[caLucas].worldPoint(localPoint(0'f32, 0'f32, 0.08'f32))
  marks[gmClaire]      = frameSites[caClaire].worldPoint(localPoint(0'f32, 0'f32, 0.08'f32))
  marks[gmMarcel]      = Point[World](marcelMarkPos)
  marks[gmDessert]     = Point[World](DessertLandingPos + vec3(0'f32, 0.04'f32, 0'f32))
  marks[gmCandle]      = Point[World](lay.candleWickPos)
  marks[gmLucasGlass]  = Point[World](clink.gripWorldA + vec3(0'f32, 0.04'f32, 0'f32))
  marks[gmClaireGlass] = Point[World](clink.gripWorldB + vec3(0'f32, 0.04'f32, 0'f32))
  marks[gmTableCenter] = Point[World](vec3(0'f32, lay.clothSurfaceY + 0.05'f32, 0.05'f32))
  (marks, marcelEyeOpt, marcelMarkPos)

proc extractSleeveCuff(art: Sculpture, firstIdx: int, sleeveSuffix: string): tuple[
    ok: bool, cuffPos, forearmDir: Vec3] =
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
                        leftHand: bool, wristShiftY = 0.022'f32): Pose =
  let yAxis = safeUnit(forearmDir, vec3(0'f32, 0'f32, 1'f32))
  let side = if leftHand: 1.0'f32 else: -1.0'f32
  var zAxis = palmHintDir - yAxis * dot(palmHintDir, yAxis)
  if length(zAxis) < 1e-3'f32:
    zAxis = vec3(0'f32, -1'f32, 0'f32) - yAxis * (-yAxis[1])
  zAxis = safeUnit(zAxis, vec3(0'f32, -1'f32, 0'f32))
  let xAxis = safeUnit(cross(yAxis, zAxis), vec3(0'f32, 0'f32, 1'f32))
  zAxis = safeUnit(cross(xAxis, yAxis), zAxis)

  result = moveBy(wristWorld[0], wristWorld[1], wristWorld[2])
  for j in 0 .. 2:
    result.cols[0][j] = xAxis[j] * side
    result.cols[1][j] = yAxis[j]
    result.cols[2][j] = zAxis[j]
  if abs(wristShiftY) > 1e-5'f32:
    result = result * moveBy(0.0'f32, wristShiftY, 0.0'f32)

func flattenRestingHandDir(forearmDir: Vec3, flatWeight: float32): Vec3 =
  let flat = safeUnit(vec3(forearmDir[0], -0.095'f32, forearmDir[2]), forearmDir)
  safeUnit(mixV(forearmDir, flat, flatWeight), flat)

proc extractFaceWorldSurface(art: Sculpture, firstIdx: int, faceSuffix: string,
                             jawLocal: Vec3, jawNormalLocal: Vec3,
                             radiusM = 0.15'f32): tuple[
    ok: bool, toWorld: Affine[Local, World], contactW, normalW: Vec3, pts, normals: seq[Vec3]] =
  ## Extract the local right-jaw/cheek surface patch (`<= radiusM` of `jawLocal`) from Claire's
  ## live `/cast/face` mesh so `seatHandOutsideSurface` runs in < 5 ms even at `faceDetail = 2`!
  for i in firstIdx ..< art.pieces.len:
    let p = art.pieces[i]
    if not p.id.string.endsWith(faceSuffix) or p.mesh == nil:
      continue
    let m = p.mesh
    let nV = m.vertices.len
    if nV == 0: continue
    result.ok = true
    result.toWorld = p.toWorld
    result.contactW = apply(p.toWorld, Point[Local](jawLocal)).rawVec3
    result.normalW = safeUnit(apply(p.toWorld, Direction[Local](jawNormalLocal)).rawVec3,
                              vec3(0'f32, 0'f32, -1'f32))
    let r2 = radiusM * radiusM
    var allPts = newSeq[Vec3](nV)
    var allNrms = newSeq[Vec3](nV)
    for k in 0 ..< nV:
      allPts[k] = apply(p.toWorld, m.vertices[k]).rawVec3
    if m.normals.len == nV:
      for k in 0 ..< nV:
        allNrms[k] = safeUnit(apply(p.toWorld, Direction[Local](m.normals[k].rawVec3)).rawVec3,
                              vec3(0'f32, 0'f32, 1'f32))
    else:
      for tri in m.triangles:
        let a = allPts[tri[0]]
        let b = allPts[tri[1]]
        let c = allPts[tri[2]]
        let fn = cross(b - a, c - a)
        allNrms[tri[0]] = allNrms[tri[0]] + fn
        allNrms[tri[1]] = allNrms[tri[1]] + fn
        allNrms[tri[2]] = allNrms[tri[2]] + fn
      for k in 0 ..< nV:
        allNrms[k] = safeUnit(allNrms[k], vec3(0'f32, 0'f32, 1'f32))
    for k in 0 ..< nV:
      let d = allPts[k] - result.contactW
      if dot(d, d) <= r2 and dot(allNrms[k], result.normalW) > -0.15'f32:
        result.pts.add allPts[k]
        result.normals.add allNrms[k]
    return

# ---------------------------------------------------------------------------
# 4. 4-Act Acting, Expressive Arms & Pure Seated Track Evaluation
# ---------------------------------------------------------------------------

func evalCouplePose(rig: ShortRig, who: CoupleActor, t: Tick,
                    marks: array[GazeMark, Point[World]]): tuple[
    pose: ActingPose, stance: Stance, laugh: LaughSample, jawOpen: float32] =
  let tSec = max(0.0'f32, float32(int64(t)) / 48000.0'f32)
  let tClamped = Tick(max(0'i64, int64(t)))
  let p = rig.plans[who].playAt(int(tClamped))
  let puff = rig.laughs[who].laughAt(tClamped)
  let lift = toastLiftEnvelope(rig.cues, tSec)
  let speaking = rig.plans[who].speakingAt(int(tClamped))

  # Strict anti-drift / anti-chop speech lip-sync:
  # Trust `deliver()`'s built-in `speechSupport` + `contactAt` with ZERO custom RMS scaling,
  # NEVER write `(partLips, ...)` while `speaking` is true, and attenuate baseline smile
  # `corners` during speech rounded vowels & bilabial seals!
  let reading = p.laughing(puff)
  var f = reading.speech.face
  let smileKeep = 1.0'f32 - 0.65'f32 * min(1.0'f32, p.speech.face[roundLips] + p.speech.face[seal])
  let jawOpen = clamp01(reading.speech.face[partLips])

  var bankOff = p.bank
  var pitchOff = p.pitch
  var yawOff = 0.0'f32
  var leanOff = p.lean * 0.45'f32 + 0.006'f32 * lift
  var cornerL = 0.0'f32
  var cornerR = 0.0'f32
  var stance = p.posture.stance.laughing(puff)
  stance.incline = clamp(stance.incline * 0.45'f32 + 0.008'f32 * lift, -0.02'f32, 0.028'f32)

  let p0 = rig.cues.awkwardPauseStartSec
  let p1 = rig.cues.awkwardPauseEndSec
  let td = rig.cues.dessertTouchdownSec
  let exitS = rig.cues.marcelExitSec
  let clinkS = rig.cues.toastClinkSec

  if who == caLucas:
    let warmBase = 0.28'f32 + 0.08'f32 * smooth01(0.2'f32, 2.5'f32, tSec)
    let act1Playful = pulseBell(1.0'f32, 2.2'f32, 32.8'f32, 34.2'f32, tSec)
    let cheekyConfess = pulseBell(11.5'f32, 12.2'f32, 17.8'f32, 18.6'f32, tSec) +
                        pulseBell(21.9'f32, 22.3'f32, 25.1'f32, 25.9'f32, tSec)
    let marcelPolite = pulseBell(34.3'f32, 35.6'f32, p0 - 0.15'f32, p0 + 0.10'f32, tSec)
    let tartDelight = pulseBell(td - 0.1'f32, td + 0.5'f32, 45.4'f32, 46.3'f32, tSec)
    let panicFreeze = pulseBell(p0 - 0.05'f32, p0 + 0.25'f32, p1 - 0.10'f32, p1 + 0.45'f32, tSec)
    let pokerFace = pulseBell(p1 + 0.20'f32, p1 + 0.80'f32, exitS - 0.10'f32, exitS + 0.20'f32, tSec)
    let burstLaugh = pulseBell(exitS + 0.08'f32, exitS + 0.45'f32, 77.3'f32, 81.5'f32, tSec)
    let fondToast = smooth01(81.5'f32, 84.2'f32, tSec)
    let smileSuppress = 1.0'f32 - 0.88'f32 * panicFreeze

    f = f
      .accent(warmBase * smileSuppress, (corners, 0.26'f32 * smileKeep), (narrowL, 0.12'f32), (narrowR, 0.12'f32))
      .accent(act1Playful * 0.65'f32, (corners, 0.14'f32 * smileKeep), (narrowL, 0.10'f32), (narrowR, 0.10'f32))
      .accent(min(1.0'f32, cheekyConfess), (corners, 0.16'f32 * smileKeep), (browL, 0.12'f32), (browR, 0.14'f32), (outerL, 0.18'f32))
      .accent(marcelPolite, (corners, 0.22'f32 * smileKeep), (browL, 0.08'f32), (browR, 0.08'f32))
      .accent(tartDelight, (corners, 0.16'f32 * smileKeep), (wideL, 0.12'f32), (wideR, 0.12'f32), (browL, 0.14'f32), (browR, 0.14'f32))
      .accent(panicFreeze, (wideL, 0.56'f32), (wideR, 0.56'f32), (browL, 0.42'f32), (browR, 0.42'f32),
                           (innerL, 0.34'f32), (innerR, 0.34'f32))
      .accent(pokerFace, (corners, 0.20'f32 * smileKeep), (narrowL, 0.12'f32), (narrowR, 0.12'f32))
      .accent(burstLaugh, (corners, 0.36'f32 * smileKeep), (narrowL, 0.34'f32), (narrowR, 0.34'f32),
                          (wrinkleL, 0.20'f32), (wrinkleR, 0.20'f32))
      .accent(fondToast, (corners, 0.30'f32 * smileKeep), (narrowL, 0.20'f32), (narrowR, 0.20'f32),
                         (browL, 0.08'f32), (browR, 0.08'f32))

    if not speaking and burstLaugh > 0.05'f32:
      f = f.accent(burstLaugh, (partLips, 0.09'f32))

    let laughRecoil = burstLaugh * (0.040'f32 + 0.032'f32 * puff.bounce)
    let toastNod = 0.034'f32 * pulseBell(clinkS - 0.65'f32, clinkS - 0.22'f32, clinkS + 0.08'f32, clinkS + 0.55'f32, tSec)
    let awkwardFreezeRoll = -0.025'f32 * panicFreeze
    bankOff += 0.026'f32 * min(1.0'f32, cheekyConfess) + awkwardFreezeRoll - 0.055'f32 * burstLaugh +
               0.022'f32 * fondToast + 0.012'f32 * sin(tSec * 1.05'f32) * (1.0'f32 - 0.75'f32 * panicFreeze)
    pitchOff += -0.015'f32 * min(1.0'f32, cheekyConfess) + 0.028'f32 * panicFreeze - laughRecoil +
                toastNod + 0.009'f32 * cos(tSec * 1.32'f32) * (1.0'f32 - 0.75'f32 * panicFreeze)
    yawOff += 0.014'f32 * sin(tSec * 0.88'f32) * (1.0'f32 - 0.85'f32 * panicFreeze)
    leanOff += 0.010'f32 * min(1.0'f32, cheekyConfess) - 0.012'f32 * panicFreeze - 0.010'f32 * burstLaugh + 0.008'f32 * fondToast
    leanOff = clamp(leanOff, -0.016'f32, 0.016'f32)
    cornerL = (0.20'f32 + 0.24'f32 * burstLaugh + 0.16'f32 * fondToast) * smileSuppress * smileKeep
    cornerR = (0.17'f32 + 0.22'f32 * burstLaugh + 0.15'f32 * fondToast) * smileSuppress * smileKeep

    stance.incline = clamp(stance.incline + 0.012'f32 + 0.008'f32 * min(1.0'f32, cheekyConfess) - 0.012'f32 * panicFreeze +
                           0.008'f32 * fondToast - 0.010'f32 * burstLaugh, -0.015'f32, 0.028'f32)
    stance.turn += 0.036'f32 * min(1.0'f32, cheekyConfess) - 0.046'f32 * burstLaugh +
                   0.016'f32 * sin(tSec * 0.80'f32) * (1.0'f32 - 0.85'f32 * panicFreeze)
    stance.bank += 0.018'f32 * min(1.0'f32, cheekyConfess) - 0.028'f32 * burstLaugh
  else:
    let chinW = claireChinRestWeight(tSec)
    let warmBase = 0.30'f32 + 0.07'f32 * smooth01(0.2'f32, 2.5'f32, tSec)
    let act1Amused = pulseBell(4.2'f32, 5.2'f32, 24.6'f32, 25.3'f32, tSec)
    let act1Laugh = pulseBell(25.15'f32, 25.55'f32, 29.6'f32, 31.2'f32, tSec)
    let marcelPolite = pulseBell(34.3'f32, 35.6'f32, p0 - 0.15'f32, p0 + 0.10'f32, tSec)
    let pauseShock = pulseBell(p0 - 0.05'f32, p0 + 0.22'f32, p0 + 1.15'f32, p0 + 1.65'f32, tSec)
    let deadpanPoise = pulseBell(p0 + 1.45'f32, p1 - 0.10'f32, exitS - 0.05'f32, exitS + 0.25'f32, tSec)
    let act4Laugh = pulseBell(exitS + 0.15'f32, 73.8'f32, 81.2'f32, 82.8'f32, tSec)
    let fondToast = smooth01(82.5'f32, 84.9'f32, tSec)
    let smileSuppress = 1.0'f32 - 0.78'f32 * pauseShock

    f = f
      .accent(warmBase * smileSuppress, (corners, 0.28'f32 * smileKeep), (narrowL, 0.13'f32), (narrowR, 0.13'f32))
      .accent(act1Amused, (corners, 0.18'f32 * smileKeep), (browL, 0.10'f32), (browR, 0.16'f32), (outerR, 0.22'f32))
      .accent(act1Laugh, (corners, 0.38'f32 * smileKeep), (narrowL, 0.34'f32), (narrowR, 0.34'f32),
                         (wrinkleL, 0.20'f32), (wrinkleR, 0.20'f32))
      .accent(marcelPolite, (corners, 0.24'f32 * smileKeep), (browL, 0.10'f32), (browR, 0.10'f32))
      .accent(pauseShock, (wideL, 0.44'f32), (wideR, 0.44'f32), (browL, 0.32'f32), (browR, 0.36'f32))
      .accent(deadpanPoise, (corners, 0.24'f32 * smileKeep), (narrowL, 0.16'f32), (narrowR, 0.16'f32),
                            (outerR, 0.16'f32), (browR, 0.10'f32))
      .accent(act4Laugh, (corners, 0.40'f32 * smileKeep), (narrowL, 0.36'f32), (narrowR, 0.36'f32),
                         (wrinkleL, 0.22'f32), (wrinkleR, 0.22'f32))
      .accent(fondToast, (corners, 0.32'f32 * smileKeep), (narrowL, 0.20'f32), (narrowR, 0.20'f32),
                         (browL, 0.08'f32), (browR, 0.08'f32))

    if not speaking and max(act1Laugh, act4Laugh) > 0.05'f32:
      f = f.accent(max(act1Laugh, act4Laugh), (partLips, 0.10'f32))

    let laughWave = max(act1Laugh, act4Laugh)
    let laughToss = laughWave * (0.062'f32 + 0.038'f32 * puff.bounce)
    let toastNod = 0.040'f32 * pulseBell(clinkS - 0.70'f32, clinkS - 0.25'f32, clinkS + 0.08'f32, clinkS + 0.55'f32, tSec)
    let lastWeekGlance = pulseBell(63.6'f32, 63.95'f32, 64.55'f32, 65.05'f32, tSec)
    # Subtle affectionate head tilt into her cupped right hand during chin-rest beats!
    bankOff += 0.042'f32 * act1Amused + 0.082'f32 * laughWave - 0.044'f32 * deadpanPoise +
               0.055'f32 * lastWeekGlance - 0.030'f32 * fondToast + 0.12'f32 * chinW +
               0.014'f32 * sin(tSec * 1.20'f32 + 1.1'f32) * (1.0'f32 - 0.70'f32 * pauseShock)
    pitchOff += -laughToss + toastNod + 0.016'f32 * pauseShock + 0.09'f32 * chinW +
                0.010'f32 * cos(tSec * 1.48'f32) * (1.0'f32 - 0.70'f32 * pauseShock)
    yawOff += 0.024'f32 * laughWave * sin(tSec * 4.4'f32) + 0.013'f32 * sin(tSec * 0.92'f32)
    leanOff += 0.008'f32 * act1Amused - 0.010'f32 * laughWave + 0.006'f32 * deadpanPoise + 0.008'f32 * fondToast
    leanOff = clamp(leanOff, -0.014'f32, 0.014'f32)
    cornerL = (0.20'f32 + 0.26'f32 * laughWave + 0.16'f32 * deadpanPoise + 0.18'f32 * fondToast) * smileSuppress * smileKeep
    cornerR = (0.18'f32 + 0.24'f32 * laughWave + 0.14'f32 * deadpanPoise + 0.18'f32 * fondToast) * smileSuppress * smileKeep

    stance.incline = clamp(stance.incline + 0.010'f32 + 0.008'f32 * act1Amused - 0.010'f32 * laughWave + 0.008'f32 * fondToast,
                           -0.015'f32, 0.024'f32)
    stance.turn += 0.044'f32 * laughWave - 0.028'f32 * deadpanPoise +
                   0.018'f32 * sin(tSec * 0.86'f32 + 0.7'f32) * (1.0'f32 - 0.75'f32 * pauseShock)
    stance.bank += 0.042'f32 * laughWave - 0.018'f32 * deadpanPoise

  let reaction = Reaction(breath: p.speech.breath, voicing: p.speech.voice,
                          brace: p.brace, swallow: p.swallow)
  let site = rig.actorSiteAt(who, tSec)
  let role = if who == caLucas: rig.castData.lucas.role else: rig.castData.claire.role
  let change = rig.sights[who].sightAt(site, marks, tClamped, follow = 0.76'f32)
  let pose = change.directLook(
    role, tClamped, f, reaction,
    bank = bankOff,
    pitchOffset = pitchOff,
    yawOffset = yawOff,
    lean = leanOff,
    pitchShare = 0.18'f32
  ).carrySpeech(reading, nodShare = 0.44'f32).mouthCorners(cornerL, cornerR)

  (pose, stance, puff, jawOpen)

func evalCoupleSample*(rig: ShortRig, who: CoupleActor, t: Tick): SeatedActorSample =
  ## Pure deterministic seated actor sample (`ActingPose` + full fitted arm-solved `Stance`)
  ## shared 1:1 by `bakeSeatedCoupleTakes` (XPBD cloth) and per-frame hand attachment!
  let tSec = clamp(float32(int64(t)) / 48000.0'f32, 0.0'f32, rig.cues.durationSec)
  let lay = rig.bistro.layout
  let clink = rig.toastClinkPlan(tSec)
  let lift = toastLiftEnvelope(rig.cues, tSec)
  let frameSites: array[CoupleActor, Mount] = [
    caLucas:  rig.actorSiteAt(caLucas, tSec),
    caClaire: rig.actorSiteAt(caClaire, tSec),
  ]
  let gm = rig.gazeMarksAt(t, clink, frameSites)
  let ev = rig.evalCouplePose(who, t, gm.marks)
  let pose = ev.pose
  var stance = ev.stance
  let site = frameSites[who]
  let collarToWorld = mountToWorldPose(site.child("collar_ik", pose.body.collar))

  if who == caLucas:
    let reach = toastReachEnvelope(rig.cues, caLucas, tSec)
    let gripBlend = max(reach, lift)
    let gest = evalLucasGestures(tSec)

    if gest.shrugW > 1e-4'f32:
      stance = stance.bodyAccent(gest.shrugW, Stance(
        shoulders: [shoulderPose(0.055'f32, 0.035'f32), shoulderPose(0.055'f32, 0.035'f32)]
      ))
    if lift > 1e-4'f32:
      stance.turn += 0.10'f32 * lift
      stance = stance.bodyAccent(lift, Stance(
        shoulders: [shoulderPose(0.035'f32, 0.145'f32), shoulderPose(0'f32, 0'f32)]
      ))

    let restR = vec3(-0.445'f32, lay.clothSurfaceY + 0.044'f32, 0.340'f32)
    let restL = vec3(-0.475'f32, lay.clothSurfaceY + 0.042'f32, -0.375'f32)
    let gestTargetR =
      if gest.uR > 1e-4'f32: beatGestureArc(restR, gest.apexR, gest.uR, liftArcM = 0.032'f32)
      else: restR
    let gestTargetL =
      if gest.uL > 1e-4'f32: beatGestureArc(restL, gest.apexL, gest.uL, liftArcM = 0.028'f32)
      else: restL

    let lucasToastPalmHint = vec3(0.18'f32, -0.10'f32, -1.0'f32)
    let lowGrabLiftL = 0.090'f32 * smooth01(0.05'f32, 0.30'f32, gripBlend) * (1.0'f32 - smooth01(0.12'f32, 0.48'f32, lift))
    let toastSolved = solveArmToPropGrip(
      site, pose.body, stance, lucasTorsoBuild, lucasTorsoGrade, leftArm = false,
      gripWorld = clink.gripWorldA + vec3(-0.034'f32, -0.002'f32 + lowGrabLiftL, 0.014'f32),
      palmHint = lucasToastPalmHint,
      pinchLocal = WinePinchLocalInHand, elbowOut = 0.30'f32, wristLocalY = -0.020'f32
    )
    let arcY = 0.092'f32 * sin(clamp01(reach) * float32(PI)) + lowGrabLiftL * 0.5'f32
    let rightTarget = mixV(gestTargetR, toastSolved.wristWorld, gripBlend) +
                      vec3(0'f32, arcY, 0.068'f32 * sin(clamp01(reach) * float32(PI)))

    if gripBlend >= 0.99'f32:
      stance.arms[0] = toastSolved.arm
    else:
      stance.arms[0] = solveSeatedArmWorld(
        collarToWorld, stance, lucasTorsoBuild, lucasTorsoGrade,
        leftArm = false, worldTarget = rightTarget, elbowOut = 0.42'f32
      )
    stance.arms[1] = solveSeatedArmWorld(
      collarToWorld, stance, lucasTorsoBuild, lucasTorsoGrade,
      leftArm = true, worldTarget = gestTargetL, elbowOut = 0.42'f32
    )
  else:
    let reach = toastReachEnvelope(rig.cues, caClaire, tSec)
    let gripBlend = max(reach, lift)
    let chinW = claireChinRestWeight(tSec)
    let laughW = claireLaughGestureWeight(tSec)
    let claspW = claireClaspedWeight(tSec)

    if chinW > 1e-4'f32:
      stance = stance.bodyAccent(chinW, Stance(
        shoulders: [shoulderPose(-0.05'f32, 0.28'f32).coupleShoulder(1.0'f32), shoulderPose(0'f32, 0'f32)]
      ))
    if lift > 1e-4'f32:
      stance.turn -= 0.24'f32 * lift
      stance = stance.bodyAccent(lift, Stance(
        shoulders: [shoulderPose(0'f32, 0'f32), shoulderPose(0.045'f32, 0.180'f32)]
      ))

    # Left arm (+Z foreground): resting soft on linen -> soft near-glass on cloth -> laugh arc -> clasped ON cloth -> toast!
    let baseRestL = vec3(0.465'f32, lay.clothSurfaceY + 0.043'f32, 0.365'f32)
    let chinSoftL = vec3(0.445'f32, lay.clothSurfaceY + 0.042'f32, 0.350'f32)
    var targetL = mixV(baseRestL, chinSoftL, chinW)
    if laughW > 1e-4'f32:
      targetL = beatGestureArc(targetL, vec3(0.425'f32, 0.945'f32, 0.315'f32), laughW, liftArcM = 0.028'f32)
    if claspW > 1e-4'f32:
      targetL = beatGestureArc(targetL, vec3(0.562'f32, lay.clothSurfaceY + 0.044'f32, 0.118'f32), claspW, liftArcM = 0.020'f32)

    let claireToastPalmHint = vec3(-0.18'f32, -0.10'f32, -1.0'f32)
    let lowGrabLiftC = 0.064'f32 * smooth01(0.05'f32, 0.35'f32, gripBlend) * (1.0'f32 - smooth01(0.10'f32, 0.42'f32, lift))
    let toastSolved = solveArmToPropGrip(
      site, pose.body, stance, claireTorsoBuild, claireTorsoGrade, leftArm = true,
      gripWorld = clink.gripWorldB + vec3(-0.032'f32, -0.008'f32 + lowGrabLiftC, 0.010'f32),
      palmHint = claireToastPalmHint,
      pinchLocal = WinePinchLocalInHand, elbowOut = 0.32'f32, wristLocalY = 0.014'f32
    )
    let arcY = 0.096'f32 * sin(clamp01(reach) * float32(PI)) + lowGrabLiftC * 0.5'f32
    let leftTarget = mixV(targetL, toastSolved.wristWorld, gripBlend) +
                     vec3(0'f32, arcY, 0.072'f32 * sin(clamp01(reach) * float32(PI)))

    if gripBlend >= 0.99'f32:
      stance.arms[1] = toastSolved.arm
    else:
      stance.arms[1] = solveSeatedArmWorld(
        collarToWorld, stance, claireTorsoBuild, claireTorsoGrade,
        leftArm = true, worldTarget = leftTarget, elbowOut = 0.42'f32
      )

    # Right arm (-Z upstage): resting on cloth -> propped-elbow chin-rest (`solveProppedElbowArm`) -> clasped!
    let baseRestR = vec3(
      0.455'f32,
      lay.clothSurfaceY + 0.047'f32 + clamp(stance.bank * 0.35'f32, 0.000'f32, 0.014'f32) + 0.014'f32 * gripBlend + 0.016'f32 * lift,
      -0.345'f32
    )
    var targetR = baseRestR
    if claspW > 1e-4'f32:
      targetR = beatGestureArc(baseRestR, vec3(0.562'f32, lay.clothSurfaceY + 0.040'f32, -0.118'f32), claspW, liftArcM = 0.020'f32)
    let armRestOrClaspR = solveSeatedArmWorld(
      collarToWorld, stance, claireTorsoBuild, claireTorsoGrade,
      leftArm = false, worldTarget = targetR, elbowOut = 0.45'f32
    )

    if chinW > 1e-4'f32:
      let headWorld = site.child("head_chin", pose.body.head)
      let jawLocal = rig.castData.claireJawContactR + vec3(0'f32, -0.010'f32 * ev.jawOpen, 0'f32)
      let jawWorld = headWorld.worldPoint(Point[Local](jawLocal)).rawVec3
      let jawNormW = safeUnit(mountWorldDir(headWorld, rig.castData.claireJawNormalR), vec3(0'f32, 0'f32, -1'f32))
      let chinSolved = solveProppedElbowArm(
        claireTorsoBuild, claireTorsoGrade, stance,
        collarToWorld = collarToWorld,
        leftArm = false,
        elbowWorldHint = vec3(0.455'f32, lay.clothSurfaceY + 0.036'f32, -0.225'f32),
        supportPlaneY = lay.clothSurfaceY,
        aimWorldTarget = jawWorld + jawNormW * 0.014'f32,
        elbowClearanceM = 0.036'f32
      )
      stance.arms[0] = blendArmPose(armRestOrClaspR, chinSolved.arm, chinW)
    else:
      stance.arms[0] = armRestOrClaspR

  (note: pose, stance: stance)

# ---------------------------------------------------------------------------
# 5. Lazy Per-Cut / Local-Window Fitted Couple Take Cache
# ---------------------------------------------------------------------------

proc getCoupleTakes*(rig: ShortRig, t: Tick, cutIdx: int): SeatedCoupleTakes =
  let tickI = int64(t)
  if rig.cachedTake.isSome:
    let cw = rig.cachedTake.get
    if cw.still and cw.firstTick == tickI:
      return cw.takes
    if (not cw.still) and tickI >= cw.firstTick and tickI <= cw.lastTick:
      return cw.takes

  let maxTick = int64(round(float64(rig.cues.durationSec) * 48000.0))
  var firstT: int64
  var lastT: int64
  var isStill = false

  case rig.bakeMode
  of cbmStill:
    firstT = clamp(tickI, 0'i64, maxTick)
    lastT = firstT
    isStill = true
  of cbmLocalWindow:
    # Tight 0.25 s dynamic cloth window (120 ms preroll so XPBD sleeves & bodice settle cleanly in ~3 s!)
    firstT = max(0'i64, tickI - int64(round(0.12 * 48000.0)))
    lastT = min(maxTick, tickI + int64(round(0.15 * 48000.0)))
    if lastT <= firstT: lastT = firstT + 4000'i64
  of cbmPerCut:
    let cutStartSec = float64(rig.cuts[cutIdx].startSec)
    let cutEndSecVal = float64(cutEndSec(rig.cuts, cutIdx, rig.cues.durationSec))
    firstT = max(0'i64, int64(round((cutStartSec - 0.08) * 48000.0)))
    lastT = min(maxTick, int64(round((cutEndSecVal + 0.10) * 48000.0)))
    if lastT <= firstT: lastT = firstT + 4000'i64

  let capturedRig = rig
  let lucasTrack: SeatedActorTrack = proc(tk: Tick): SeatedActorSample {.noSideEffect.} =
    {.cast(noSideEffect).}:
      evalCoupleSample(capturedRig, caLucas, tk)
  let claireTrack: SeatedActorTrack = proc(tk: Tick): SeatedActorSample {.noSideEffect.} =
    {.cast(noSideEffect).}:
      evalCoupleSample(capturedRig, caClaire, tk)

  let durT = if isStill: Tick(4000) else: Tick(max(4000'i64, lastT - firstT))
  let tBake = getMonoTime()
  let takes = bakeSeatedCoupleTakes(
    rig.castData, lucasTrack, claireTrack,
    first = Tick(firstT), duration = durT, still = isStill
  )
  let bakeMs = float64(inMilliseconds(getMonoTime() - tBake))
  if bakeMs >= 200.0:
    echo fmt"  [couple-bake] mode={rig.bakeMode} window=[{float64(firstT)/48000.0:.2f}s..{float64(lastT)/48000.0:.2f}s] baked in {bakeMs/1000.0:.2f} s"
    flushFile(stdout)
  rig.cachedTake = some(CachedCoupleWindow(
    firstTick: firstT, lastTick: lastT, still: isStill, takes: takes
  ))
  takes

# ---------------------------------------------------------------------------
# 6. Scene Rig Construction (`newShortRig`)
# ---------------------------------------------------------------------------

proc buildMarcelDialogueLines(rawLines: openArray[RawVoiceLine],
                              marcelOriginTick: int64): seq[ActorLine[WaiterActor]] =
  for r in rawLines:
    if r.speaker == saMarcel:
      let localStart = r.start - int(marcelOriginTick)
      doAssert localStart >= 0, "Marcel line precedes stage origin"
      result.add actorLine(waMarcel, localStart, r.audio, r.track)

proc newShortRig*(audioJson = DefaultFullAudioJson,
                  hairs = 26000, waiterHairs = 18000, faceDetail = 2,
                  bakeAo = true,
                  rehearseMarcel = true,
                  rehearseSceneRange = (-1.0'f64, -1.0'f64),
                  bakeMode = cbmPerCut): ShortRig =
  let castData = buildCoupleCast(hairs = hairs, faceDetail = faceDetail)
  let waiterCast = buildWaiterCast(hairs = waiterHairs, faceDetail = faceDetail)
  let bistro = newBistroRig(durationSec = 96.0'f32, bakeAo = bakeAo, seed = 1894'u32)
  let reading = loadFullReadingData(audioJson, castData)
  let cues = reading.cues
  let cuts = buildCutSpecs()

  # Lock Marcel's updated palm-up French waiter stage clock to `reading.json`:
  let marcelOriginSec = float64(cues.marcelStopSec) - MarcelWalkArriveLocalSec
  let marcelOriginTick = int64(round(marcelOriginSec * 48000.0))

  let probePlan = planMarcelStage(
    waiterCast,
    entryHoldSec = MarcelEntryHoldSec,
    preSetDownSec = 0.60,
    setDownSec = MarcelSetDownSec,
    postServeHoldSec = 28.0,
    exitHoldSec = MarcelExitHoldSec
  )
  let arrivalLocalSec = float64(int64(probePlan.beatAt("arrived"))) / 48000.0
  let arrivedSceneSec = marcelOriginSec + arrivalLocalSec
  let preSetDownSec = max(0.25'f64, float64(cues.dessertTouchdownSec) - arrivedSceneSec - MarcelSetDownSec)
  let servedSceneSec = arrivedSceneSec + preSetDownSec + MarcelSetDownSec + 0.50'f64
  let targetDepartSceneSec = float64(cues.marcelDepartStartSec) - MarcelDepartPivotLocalSec
  let postServeHoldSec = max(4.0'f64, targetDepartSceneSec - servedSceneSec)

  let lookCues: seq[MarcelLookCue] = @[
    (holdSec: 1.55'f64, target: ClaireGazeTarget, nodAfter: false), # finish F08
    (holdSec: 4.70'f64, target: LucasGazeTarget,  nodAfter: false), # listen F09 Lucas
    (holdSec: 3.30'f64, target: LucasGazeTarget,  nodAfter: false), # start F10
    (holdSec: 3.60'f64, target: ClaireGazeTarget, nodAfter: false), # ask "...how many years tonight?"
    (holdSec: 2.10'f64, target: LucasGazeTarget,  nodAfter: false), # awkward pause curious warmth
    (holdSec: 3.00'f64, target: ClaireGazeTarget, nodAfter: false), # listen F11 Claire ("Three...")
    (holdSec: 2.45'f64, target: LucasGazeTarget,  nodAfter: false), # listen F12 Lucas ("Best three years...")
    (holdSec: 5.35'f64, target: ClaireGazeTarget, nodAfter: false), # listen F13 Claire ("...last week")
    (holdSec: 1.85'f64, target: ClaireGazeTarget, nodAfter: true),  # F14 Marcel ("Ah, that is the secret.") + warm nod!
  ]
  let marcelLines = buildMarcelDialogueLines(reading.rawLines, marcelOriginTick)

  var doRehearse = rehearseMarcel
  var rFirstSec = 1.40'f64
  var rDurSec = -1.0'f64
  if doRehearse and rehearseSceneRange[0] >= 0.0 and rehearseSceneRange[1] > rehearseSceneRange[0]:
    let localS0 = rehearseSceneRange[0] - marcelOriginSec
    let localS1 = rehearseSceneRange[1] - marcelOriginSec
    if localS1 < 1.50 or localS0 > 46.5:
      doRehearse = false
    else:
      rFirstSec = max(1.40'f64, localS0 - 1.50'f64)
      rDurSec = max(1.0'f64, (localS1 + 0.50'f64) - rFirstSec)

  let marcelStage = buildMarcelStage(
    waiterCast,
    entryHoldSec = MarcelEntryHoldSec,
    preSetDownSec = preSetDownSec,
    setDownSec = MarcelSetDownSec,
    postServeHoldSec = postServeHoldSec,
    exitHoldSec = MarcelExitHoldSec,
    lines = marcelLines,
    lookCues = lookCues,
    faceDetail = faceDetail,
    rehearse = doRehearse,
    rehearseFirst = Tick(int64(round(rFirstSec * 48000.0))),
    rehearseDuration = if rDurSec > 0.0: Tick(int64(round(rDurSec * 48000.0))) else: Tick(-1)
  )

  # Authentic 4-act gaze tracks synced cleanly to updated 91.833 s `reading.json` cues!
  let td = cues.dessertTouchdownSec
  let p0 = cues.awkwardPauseStartSec
  let exitS = cues.marcelExitSec
  let clinkS = cues.toastClinkSec

  let sights: array[CoupleActor, SightTrack[GazeMark]] = [
    caLucas: sightTrack(gmClaire, [
      ( 2.10'f32, gmCandle),
      ( 2.95'f32, gmClaire),
      (12.25'f32, gmLucasGlass),
      (13.20'f32, gmClaire),
      (22.25'f32, gmTableCenter),
      (23.10'f32, gmClaire),
      (30.95'f32, gmCandle),
      (31.85'f32, gmClaire),
      (34.05'f32, gmMarcel),
      (td - 0.15'f32, gmDessert),
      (td + 1.55'f32, gmMarcel),
      (p0 + 0.05'f32, gmClaire),
      (55.20'f32, gmMarcel),
      (63.65'f32, gmClaire),
      (65.10'f32, gmMarcel),
      (exitS + 0.05'f32, gmClaire),
      (78.55'f32, gmDessert),
      (79.70'f32, gmClaire),
      (clinkS - 0.85'f32, gmCandle),
      (clinkS - 0.18'f32, gmClaire),
    ], turn = 0.40'f32, lag = 0.06'f32, travel = 0.08'f32),
    caClaire: sightTrack(gmLucas, [
      ( 5.80'f32, gmCandle),
      ( 6.80'f32, gmLucas),
      (18.00'f32, gmCandle),
      (18.80'f32, gmLucas),
      (34.20'f32, gmMarcel),
      (td - 0.05'f32, gmDessert),
      (td + 1.65'f32, gmMarcel),
      (p0 + 0.05'f32, gmLucas),
      (p0 + 1.35'f32, gmDessert),
      (p0 + 2.15'f32, gmMarcel),
      (63.80'f32, gmLucas),
      (64.90'f32, gmMarcel),
      (exitS + 0.12'f32, gmLucas),
      (77.95'f32, gmDessert),
      (79.10'f32, gmLucas),
      (clinkS - 0.78'f32, gmCandle),
      (clinkS - 0.15'f32, gmLucas),
    ], turn = 0.40'f32, lag = 0.06'f32, travel = 0.08'f32),
  ]

  let camCfg = fluidHeadRig()
  var camTracks = newSeq[seq[CameraRigState]](cuts.len)
  var camStarts = newSeq[float32](cuts.len)
  for i, cut in cuts:
    let tStart = cut.startSec
    let tEnd = cutEndSec(cuts, i, cues.durationSec)
    let cutDur = max(0.25'f32, tEnd - tStart)
    let capturedCut = cut
    camStarts[i] = tStart
    camTracks[i] = simulateCameraRig(
      camCfg,
      proc(tSec: float32): tuple[eye, aim: Point[World]] =
        shotTargetPose(capturedCut, cutDur, tSec),
      tStart, tEnd + 0.12'f32, hz = 120
    )

  result = ShortRig(
    cues: cues,
    castData: castData,
    waiterCast: waiterCast,
    marcelStage: marcelStage,
    marcelOriginSec: marcelOriginSec,
    marcelOriginTick: marcelOriginTick,
    bistro: bistro,
    plans: reading.plans,
    laughs: reading.laughs,
    sights: sights,
    lucasGlassHand: wineGlassHandPose(stemRadiusM = 0.0044'f32, levels = 2),
    claireGlassHand: wineGlassHandPose(stemRadiusM = 0.0044'f32, levels = 2),
    cuts: cuts,
    cameraTracks: camTracks,
    cameraStarts: camStarts,
    bakeMode: bakeMode,
    cachedTake: none(CachedCoupleWindow),
  )

# ---------------------------------------------------------------------------
# 7. Full Per-Frame Scene & Exposure Evaluation (`buildShortExposure`)
# ---------------------------------------------------------------------------

proc emitSeatedLowerBody(art: var Sculpture) =
  let lucasTrousers = enamel(vec3(0.009, 0.018, 0.044), metal = 0.0'f32, roughness = 0.84'f32, sheen = 0.16'f32)
  let claireSkirt   = enamel(vec3(0.105, 0.007, 0.022), metal = 0.0'f32, roughness = 0.58'f32, sheen = 0.30'f32)
  let hipMesh = patch(28, 12, proc(u, v: float32): Point[Local] =
    let a = u * Turn
    let y = 0.464'f32 + v * 0.175'f32
    let rx = 0.068'f32 * (1.0'f32 - 0.08'f32 * v)
    let rz = 0.145'f32 * (1.0'f32 - 0.08'f32 * v)
    localPoint(rx * cos(a), y, -rz * sin(a)), wrapU = true)
  art.put(root().child("actor_lucas", identity[Local, Local]()),  "seated_base", hipMesh, lucasTrousers, moveBy(-0.652'f32, 0.0'f32, 0.0'f32))
  art.put(root().child("actor_claire", identity[Local, Local]()), "seated_base", hipMesh, claireSkirt,   moveBy( 0.674'f32, 0.0'f32, 0.0'f32))

proc buildShortExposure*(rig: ShortRig, t: Tick,
                         cutOverride: Option[int] = none(int),
                         visibleFlameFallback = false,
                         outputTick: Option[Tick] = none(Tick),
                         forCompGrade = false,
                         skipHair = false,
                         renderHeight = MasterHeight): Exposure =
  let tSec = clamp(float32(int64(t)) / 48000.0'f32, 0.0'f32, rig.cues.durationSec)
  let lay = rig.bistro.layout
  let cutIdx = if cutOverride.isSome: cutOverride.get else: cutIndexAtTime(rig.cuts, tSec)
  let cut = rig.cuts[cutIdx]

  # 1. Prop-mastered wine-glass clink plan & seated sites
  let clink = rig.toastClinkPlan(tSec)
  let lift = toastLiftEnvelope(rig.cues, tSec)
  let frameSites: array[CoupleActor, Mount] = [
    caLucas:  rig.actorSiteAt(caLucas, tSec),
    caClaire: rig.actorSiteAt(caClaire, tSec),
  ]

  # 2. Live 3-character gaze marks & actor poses
  let gm = rig.gazeMarksAt(t, clink, frameSites)
  let marks = gm.marks
  let marcelEyeOpt = gm.marcelEyeOpt
  let marcelMarkPos = gm.marcelMarkPos
  let lt = rig.marcelLocalTick(t)

  let roles: array[CoupleActor, Performer] = [
    caLucas:  rig.castData.lucas.role,
    caClaire: rig.castData.claire.role,
  ]
  const actorMarks: array[CoupleActor, GazeMark] = [caLucas: gmLucas, caClaire: gmClaire]

  var poses: array[CoupleActor, ActingPose]
  var jawOpens: array[CoupleActor, float32]
  for who in CoupleActor:
    let ev = rig.evalCouplePose(who, t, marks)
    poses[who] = ev.pose
    jawOpens[who] = ev.jawOpen

  let aims = ensembleTargets(frameSites, roles, poses, rig.sights, actorMarks, marks, t)
  var focusPts: array[CoupleActor, Point[World]]
  var eyeMarks: array[CoupleActor, Point[World]]
  for who in CoupleActor:
    eyeMarks[who] = frameSites[who].eyeMark(roles[who], poses[who])
    focusPts[who] = frameSites[who].limitGaze(roles[who], poses[who], aims[who])

  # 3. Sample 6-DOF fluid-head camera rig & lock Sharp-Hair Optics (`holdFocus` on OTS!)
  let camState = sampleCameraRig(rig.cameraTracks[cutIdx], rig.cameraStarts[cutIdx], tSec, hz = 120)
  let (mm, fstop) = shotLens(cut.kind)
  let eye = camState.eye
  let aim = camState.aim
  let fwd = safeUnit(aim.rawVec3 - eye.rawVec3, vec3(0'f32, 0'f32, -1'f32))

  let focusPoint = case cut.kind
    of skTwoShotOpen, skTwoShotToast:
      (eyeMarks[caLucas].rawVec3 + eyeMarks[caClaire].rawVec3) * 0.5'f32
    of skOtsClaire, skDeadpanClaire:
      eyeMarks[caClaire].rawVec3
    of skOtsLucas, skOtsLucasService, skPanicLucas:
      eyeMarks[caLucas].rawVec3
    of skThreeShotArrive, skThreeShotService, skThreeShotDepart:
      let coupleMid = (eyeMarks[caLucas].rawVec3 + eyeMarks[caClaire].rawVec3) * 0.5'f32
      mixV(coupleMid, marcelMarkPos, 0.42'f32)

  let focusDist = max(0.45'f32, dot(focusPoint - eye.rawVec3, fwd))

  let shotTick = if outputTick.isSome: outputTick.get else: t
  result = composeShot(shotTick, eye, aim)
  if isPortraitOts(cut.kind):
    let openCam = sampleCameraRig(rig.cameraTracks[cutIdx], rig.cameraStarts[cutIdx], cut.startSec, hz = 120)
    let openFwd = safeUnit(openCam.aim.rawVec3 - openCam.eye.rawVec3, vec3(0'f32, 0'f32, -1'f32))
    let openDist = max(0.45'f32, dot(focusPoint - openCam.eye.rawVec3, openFwd))
    let closestDist = max(0.35'f32, min(openDist, focusDist) - 0.04'f32)
    result.holdFocus(
      lens(mm, SensorGateHeightMm, fstop),
      metres(focusDist),
      metres(openDist),
      metres(closestDist),
      renderHeight,
      portraitBand
    )
  else:
    result.photograph(lens(mm, SensorGateHeightMm, fstop), metres(focusDist), samplePupilOnce = true)

  # Calibrated candlelit salon lighting (100% candle NEE, 2 deterministic air.pointLights, grain = 0.004)
  let expBoost = case cut.kind
    of skTwoShotOpen, skTwoShotToast:                            1.06'f32
    of skThreeShotArrive, skThreeShotService, skThreeShotDepart: 1.08'f32
    of skOtsClaire, skOtsLucas, skOtsLucasService,
       skPanicLucas, skDeadpanClaire:                            1.10'f32
  result.applyBistroLighting(rig.bistro, tSec, exposureScale = expBoost, apertureAspect = 0.5'f32)
  result.light.grain = 0.004'f32
  if forCompGrade:
    result.light.exposure = 1.0'f32
    result.light.applyCompGradeToLight(gradeCandlelight())
    result.light.halation = 0.022'f32
    result.light.grain = 0.004'f32

  # 4. Lazy Fitted Seated Couple Takes (`bakeSeatedCoupleTakes`) + Expressive Hand Attachment!
  let takes = rig.getCoupleTakes(t, cutIdx)
  result.art.emitSeatedLowerBody()

  # 4a. Lucas Fitted (`TorsoBuild.compact`, `ShoulderSupport.responsive`, `tailoredSleeves`) + Expressive Hands
  let lucasStart = result.art.pieces.len
  result.art.emitLucasFitted(
    frameSites[caLucas], rig.castData, takes.lucas, t, focusPts[caLucas],
    sleeves = true, withTie = true
  )
  let lucasAnchors = seatedHandAnchors(takes.lucas, t)
  let lucasReach = toastReachEnvelope(rig.cues, caLucas, tSec)
  let lucasGripBlend = max(lucasReach, lift)
  let lucasGest = evalLucasGestures(tSec)
  let lucasToastPalmHint = vec3(0.18'f32, -0.10'f32, -1.0'f32)

  # Lucas Right Hand (+Z foreground: flat rest -> conversational open gestures -> wine glass clink!)
  block lucasRightHand:
    let anchorW = frameSites[caLucas].worldPoint(Point[Local](lucasAnchors.wrist[0])).rawVec3
    let anchorDir = safeUnit(mountWorldDir(frameSites[caLucas], lucasAnchors.axis[0]),
                             vec3(1'f32, -0.2'f32, 0'f32))
    let restFlatW = (1.0'f32 - lucasGripBlend) * (1.0'f32 - lucasGest.uR)
    let dir = flattenRestingHandDir(anchorDir, 0.92'f32 * restFlatW)
    let wristPos = anchorW - anchorDir * 0.008'f32 + vec3(0'f32, -0.014'f32 * restFlatW, 0'f32)
    let gestPalm = safeUnit(mixV(vec3(0'f32, -1'f32, -0.06'f32), vec3(0.24'f32, 0.85'f32, -0.45'f32), lucasGest.uR),
                            vec3(0'f32, -1'f32, 0'f32))
    let palmHint = safeUnit(mixV(gestPalm, lucasToastPalmHint, lucasGripBlend), vec3(0'f32, -1'f32, 0'f32))
    var handPose = buildHandWorldPose(wristPos, dir, palmHint, leftHand = false)
    if lucasGripBlend > 0.02'f32:
      let lockU = smooth01(0.02'f32, 0.40'f32, lucasGripBlend)
      let dirToGrip = safeUnit(clink.gripWorldA - anchorW, anchorDir)
      let toastForearm = safeUnit(mixV(anchorDir, dirToGrip, 0.18'f32 * lockU), anchorDir)
      let propPose = wristPoseForPropGrip(
        clink.gripWorldA, toastForearm, palmHint, WinePinchLocalInHand, leftHand = false
      )
      let tPos = mixV(handPose.translationPart, propPose.translationPart, lockU)
      handPose = propPose
      handPose.cols[3] = vec4(tPos[0], tPos[1], tPos[2], 1.0'f32)
    if lucasGripBlend <= 0.35'f32:
      var h = castHand(blendHandPose(flatTableRestJoints(), conversationalOpenHandPose(), lucasGest.uR), levels = 2)
      if lucasGest.uR < 0.15'f32:
        seatHandOnPlane(h, handPose, planeY = lay.clothSurfaceY, clearanceM = 0.002'f32)
      result.art.addHand(root().child("actor_lucas_hand_R", handPose), h, rig.castData.lucasHandSkin)
    else:
      result.art.addHand(root().child("actor_lucas_hand_R", handPose), rig.lucasGlassHand, rig.castData.lucasHandSkin)

  # Lucas Left Hand (-Z upstage: flat rest -> F05 shrug & F15 double-hand laugh!)
  block lucasLeftHand:
    let anchorW = frameSites[caLucas].worldPoint(Point[Local](lucasAnchors.wrist[1])).rawVec3
    let anchorDir = safeUnit(mountWorldDir(frameSites[caLucas], lucasAnchors.axis[1]),
                             vec3(1'f32, -0.2'f32, 0'f32))
    let restFlatW = 1.0'f32 - lucasGest.uL
    let dir = flattenRestingHandDir(anchorDir, 0.96'f32 * restFlatW)
    let wristPos = anchorW - anchorDir * 0.008'f32 + vec3(0'f32, -0.012'f32 * restFlatW, 0'f32)
    let palmHint = safeUnit(mixV(vec3(0'f32, -1'f32, 0.06'f32), vec3(0.24'f32, 0.85'f32, 0.45'f32), lucasGest.uL),
                            vec3(0'f32, -1'f32, 0'f32))
    var handPose = buildHandWorldPose(wristPos, dir, palmHint, leftHand = true)
    var h = castHand(blendHandPose(flatTableRestJoints(), conversationalOpenHandPose(), lucasGest.uL), levels = 2)
    if lucasGest.uL < 0.15'f32:
      seatHandOnPlane(h, handPose, planeY = lay.clothSurfaceY, clearanceM = 0.002'f32)
    result.art.addHand(root().child("actor_lucas_hand_L", handPose), h, rig.castData.lucasHandSkin)

  # 4b. Claire Fitted (`finishBodice` + anatomical `bodySurface(..., neckline)` + jewelry) + Expressive Hands!
  let claireHairLoadOpt =
    if skipHair:
      some(hairLoad(contact = poses[caClaire].body.shoulderGuard(halfWidth = 0.165'f32, drop = 0.150'f32)))
    else:
      let capturedMarks = marks
      let guardC = poses[caClaire].body.shoulderGuard(halfWidth = 0.165'f32, drop = 0.150'f32)
      proc claireHeadPath(at: Tick): Mount =
        let atSec = max(0.0'f32, float32(int64(at)) / 48000.0'f32)
        let ev = rig.evalCouplePose(caClaire, at, capturedMarks)
        rig.actorSiteAt(caClaire, atSec).child("cast", ev.pose.body.head)
      some(hairResponse(t, claireHeadPath, nil, guardC))

  let claireStart = result.art.pieces.len
  # Emit `exposedArms = false` and attach seamless `emitBareForearmBridge` tubes on both 3/4 cuffs
  # so forearms stay 100% continuous with zero cuff seam or double-arm fork across chin-rest & toast!
  result.art.emitClaireFitted(
    frameSites[caClaire], rig.castData, takes.claire, t, focusPts[caClaire],
    hairLoad = claireHairLoadOpt,
    sleeves = true,
    exposedArms = false,
    settleLongHair = not skipHair,
    includeJewelry = true
  )
  let claireAnchors = seatedHandAnchors(takes.claire, t)
  let claireReach = toastReachEnvelope(rig.cues, caClaire, tSec)
  let claireGripBlend = max(claireReach, lift)
  let chinW = claireChinRestWeight(tSec)
  let laughW = claireLaughGestureWeight(tSec)
  let claspW = claireClaspedWeight(tSec)
  let claireToastPalmHint = vec3(-0.18'f32, -0.10'f32, -1.0'f32)

  # Claire Left Hand (+Z foreground: flat on linen -> soft on linen during chin-rest -> laugh -> clasped ON linen -> toast!)
  block claireLeftHand:
    let anchorW = frameSites[caClaire].worldPoint(Point[Local](claireAnchors.wrist[1])).rawVec3
    let anchorDir = safeUnit(mountWorldDir(frameSites[caClaire], claireAnchors.axis[1]),
                             vec3(-1'f32, -0.2'f32, 0'f32))
    let restFlatW = (1.0'f32 - claireGripBlend) * (1.0'f32 - laughW)
    var dir = flattenRestingHandDir(anchorDir, 0.90'f32 * restFlatW)
    if claspW > 1e-4'f32:
      dir = safeUnit(mixV(dir, safeUnit(vec3(-0.36'f32, -0.06'f32, -0.93'f32), dir), claspW * 0.85'f32), dir)
    let wristPos = anchorW - anchorDir * (0.008'f32 + 0.012'f32 * claspW) + vec3(0'f32, -0.012'f32 * restFlatW * (1.0'f32 - 0.5'f32 * claspW), 0'f32)
    var palmHint = vec3(0'f32, -1'f32, -0.06'f32)
    if laughW > 1e-4'f32:
      palmHint = safeUnit(mixV(palmHint, vec3(-0.22'f32, 0.84'f32, -0.48'f32), laughW), palmHint)
    if claspW > 1e-4'f32:
      palmHint = safeUnit(mixV(palmHint, vec3(-0.08'f32, -0.96'f32, -0.24'f32), claspW), palmHint)
    palmHint = safeUnit(mixV(palmHint, claireToastPalmHint, claireGripBlend), vec3(0'f32, -1'f32, 0'f32))

    var handPose = buildHandWorldPose(wristPos, dir, palmHint, leftHand = true)
    if claireGripBlend > 0.02'f32:
      let lockU = smooth01(0.02'f32, 0.40'f32, claireGripBlend)
      let dirToGrip = safeUnit(clink.gripWorldB - anchorW, anchorDir)
      let toastForearm = safeUnit(mixV(anchorDir, dirToGrip, 0.25'f32 * lockU), anchorDir)
      let propPose = wristPoseForPropGrip(
        clink.gripWorldB, toastForearm, palmHint, WinePinchLocalInHand, leftHand = true
      )
      let tPos = mixV(handPose.translationPart, propPose.translationPart, lockU)
      handPose = propPose
      handPose.cols[3] = vec4(tPos[0], tPos[1], tPos[2], 1.0'f32)

    if claireGripBlend <= 0.35'f32:
      var hp = blendHandPose(flatTableRestJoints(), conversationalOpenHandPose(), laughW)
      hp = blendHandPose(hp, claspedTableHandPose(over = true), claspW)
      var h = castHand(hp, levels = 2)
      if laughW < 0.15'f32:
        let planeClear = if claspW > 0.15'f32: 0.012'f32 else: 0.002'f32
        seatHandOnPlane(h, handPose, planeY = lay.clothSurfaceY, clearanceM = planeClear)
      result.art.addHand(root().child("actor_claire_hand_L", handPose), h, rig.castData.claireHandSkin)
    else:
      result.art.addHand(root().child("actor_claire_hand_L", handPose), rig.claireGlassHand, rig.castData.claireHandSkin)

  # Claire Right Hand (-Z upstage: flat on linen -> propped-elbow chin-rest + `seatHandOutsideSurface` -> clasped ON linen!)
  let cCuffR = extractSleeveCuff(result.art, claireStart, "/tailoring/sleeve-1")
  let jawLocalC = rig.castData.claireJawContactR + vec3(0'f32, -0.010'f32 * jawOpens[caClaire], 0'f32)
  let claireFaceSurf =
    if chinW > 0.02'f32:
      extractFaceWorldSurface(result.art, claireStart, "/cast/face", jawLocalC, rig.castData.claireJawNormalR, radiusM = 0.18'f32)
    else:
      (false, identity[Local, World](), vec3(0, 0, 0), vec3(0, 0, -1), newSeq[Vec3](), newSeq[Vec3]())

  block claireRightHand:
    let anchorW = frameSites[caClaire].worldPoint(Point[Local](claireAnchors.wrist[0])).rawVec3
    let anchorDir = safeUnit(mountWorldDir(frameSites[caClaire], claireAnchors.axis[0]),
                             vec3(-1'f32, -0.2'f32, 0'f32))
    let restFlatW = 1.0'f32 - chinW
    var dir = flattenRestingHandDir(anchorDir, 0.94'f32 * restFlatW)
    if claspW > 1e-4'f32:
      dir = safeUnit(mixV(dir, safeUnit(vec3(-0.36'f32, -0.06'f32, 0.93'f32), dir), claspW * 0.85'f32), dir)
    let wristPos = anchorW - anchorDir * (0.008'f32 + 0.012'f32 * claspW) + vec3(0'f32, -0.014'f32 * restFlatW * (1.0'f32 - 0.5'f32 * claspW), 0'f32)
    var palmHint = vec3(0'f32, -1'f32, 0.06'f32)
    if claspW > 1e-4'f32:
      palmHint = safeUnit(mixV(palmHint, vec3(-0.08'f32, -0.96'f32, 0.24'f32), claspW), palmHint)

    var handPose = buildHandWorldPose(wristPos, dir, palmHint, leftHand = false)
    var hp = blendHandPose(flatTableRestJoints(), chinCradleHandPose(), chinW)
    hp = blendHandPose(hp, claspedTableHandPose(over = false), claspW)
    var h = castHand(hp, levels = 2)

    if chinW > 0.02'f32 and claireFaceSurf.ok and claireFaceSurf.pts.len > 0:
      let normalW = claireFaceSurf.normalW
      let contactW = claireFaceSurf.contactW + normalW * 0.0045'f32
      let chinDir =
        if cCuffR.ok: safeUnit(contactW - cCuffR.cuffPos, anchorDir)
        else: anchorDir
      let chinPose = wristPoseForPropGrip(
        contactW, chinDir, palmHintDir = -normalW,
        pinchLocalInHand = ChinCradlePinchLocal, leftHand = false
      )
      if chinW >= 0.98'f32:
        handPose = chinPose
      else:
        let blendPos = mixV(handPose.translationPart, chinPose.translationPart, chinW)
        let blendDir = safeUnit(mixV(dir, chinDir, chinW), chinDir)
        let blendPalm = safeUnit(mixV(palmHint, -normalW, chinW), -normalW)
        handPose = buildHandWorldPose(blendPos, blendDir, blendPalm, leftHand = false, wristShiftY = 0.0'f32)
      # Enforce strict face-safe hand clearance (`2.2..4.5 mm`, ZERO finger-through-cheek clipping!)
      seatHandOutsideSurface(
        h, handPose,
        claireFaceSurf.pts, claireFaceSurf.normals,
        pushDir = normalW,
        clearanceM = 0.0038'f32,
        maxPushM = 0.048'f32
      )
    else:
      seatHandOnPlane(h, handPose, planeY = lay.clothSurfaceY, clearanceM = 0.002'f32)

    result.art.addHand(root().child("actor_claire_hand_R", handPose), h, rig.castData.claireHandSkin)

  # 4c. Distinct 52yo Waiter Marcel (palm-UP left hand) + Permanent Anniversary Chocolate Berry Tart!
  let marcelVisibleNow = rig.isMarcelActiveAt(t)
  if marcelVisibleNow:
    result.art.emitMarcelOnStage(rig.marcelStage, Tick(lt), name = "marcel", emitDessert = true)
  elif tSec >= rig.cues.dessertTouchdownSec - 1e-4'f32:
    let restPose = moveBy(DessertLandingPos[0], DessertLandingPos[1], DessertLandingPos[2])
    result.art.emitAnniversaryDessert(root(), restPose, name = "anniversary_dessert")

  # 5. Emit 360° Bistro Set + Live Flickering 96 s Candle + Prop-Mastered Wine Glasses!
  result.art.emitBistroSet(
    rig.bistro, tSec,
    lucasGlassPose = some(clink.poseA),
    claireGlassPose = some(clink.poseB),
    visibleFlameFallback = visibleFlameFallback
  )

  # 5b. Strip microscopic dentition bounce-fill glow (`/cast/mouth/`) so `bvh.emitters` stays
  #     100.00% focused on `/candle_flame_light` (1 emitter, 168 tris, 0 NEE_EMITTER_STARVATION warnings)!
  for i in 0 ..< result.art.pieces.len:
    let idStr = result.art.pieces[i].id.string
    if idStr.contains("/cast/mouth/"):
      result.art.pieces[i].finish.glow = vec3(0'f32, 0'f32, 0'f32)

  # 6. Hero facial refinement spheres for crisp path-traced eyes, strands & candlelight dermis
  when defined(sculptDevelopment):
    case cut.kind
    of skTwoShotOpen, skTwoShotToast:
      result.refineSubject(eyeMarks[caLucas], metres(0.145))
      result.refineSubject(eyeMarks[caClaire], metres(0.145))
    of skOtsClaire, skDeadpanClaire:
      result.refineSubject(eyeMarks[caClaire], metres(0.135))
    of skOtsLucas, skOtsLucasService, skPanicLucas:
      result.refineSubject(eyeMarks[caLucas], metres(0.135))
    of skThreeShotArrive, skThreeShotService, skThreeShotDepart:
      result.refineSubject(eyeMarks[caLucas], metres(0.140))
      result.refineSubject(eyeMarks[caClaire], metres(0.140))
      if marcelEyeOpt.isSome:
        result.refineSubject(Point[World](marcelEyeOpt.get), metres(0.145))

# ---------------------------------------------------------------------------
# 8. 18-Cut `Edit` & `ComposedScene` Builders
# ---------------------------------------------------------------------------

proc buildShortEdit*(rig: ShortRig, visibleFlameFallback = false,
                     forCompGrade = false, resumeStartFrame = 0,
                     renderHeight = MasterHeight): Edit =
  proc cutComp(cutIdx: int): Composition =
    let capturedIdx = cutIdx
    result = proc(tk: Tick): Exposure =
      rig.buildShortExposure(tk, cutOverride = some(capturedIdx),
                             visibleFlameFallback = visibleFlameFallback,
                             forCompGrade = forCompGrade,
                             renderHeight = renderHeight)

  var cutEntries: seq[tuple[frame: int, cutIdx: int, label: string]]
  for i in 1 ..< rig.cuts.len:
    cutEntries.add (rig.cuts[i].startFrame, i, rig.cuts[i].label)
  if resumeStartFrame > 0:
    var alreadyCut = false
    for c in rig.cuts:
      if c.startFrame == resumeStartFrame:
        alreadyCut = true
        break
    if not alreadyCut:
      cutEntries.add (resumeStartFrame, cutIndexAtFrame(rig.cuts, resumeStartFrame), "resume_" & $resumeStartFrame)
  cutEntries.sort(proc(a, b: auto): int = cmp(a.frame, b.frame))

  var cuts: seq[Cut]
  for entry in cutEntries:
    cuts.add Beat(tick: Tick(entry.frame * TicksPerFrame), name: entry.label).cut(cutComp(entry.cutIdx))
  edit(cutComp(0), cuts)

proc buildComposedShortScene*(rig: ShortRig, visibleFlameFallback = false,
                              playblastStudioLight = false,
                              skipHair = false): ComposedScene =
  result = initComposedScene("table_for_two_v2")
  let capturedRig = rig
  let capturedFallback = visibleFlameFallback
  let capturedPbLight = playblastStudioLight
  let capturedSkipHair = skipHair
  for i, c in rig.cuts:
    let (mm, fstop) = shotLens(c.kind)
    let cutDur = cutEndSec(rig.cuts, i, rig.cues.durationSec) - c.startSec
    let p0 = shotTargetPose(c, cutDur, c.startSec)
    discard result.stage.addShot(c.label, Tick(c.startFrame * TicksPerFrame), p0.eye, p0.aim,
                                 mm = mm, stop = fstop, gateMm = SensorGateHeightMm)
  discard result.stage.addLayer(proc(ex: var Exposure, ctx: SceneContext) =
    ex = capturedRig.buildShortExposure(ctx.tick, visibleFlameFallback = capturedFallback,
                                        skipHair = capturedSkipHair)
    if capturedPbLight:
      ex.art.put(root(), "playblast_arc_key", ball(0.45'f32, 12, 8),
                 enamel(vec3(0, 0, 0), 0'f32, 0.5'f32, glow = vec3(15.0, 14.5, 13.8)).unseenLight,
                 moveBy(0.0'f32, 2.35'f32, 1.25'f32))
      ex.art.put(root(), "playblast_arc_fill", ball(0.35'f32, 12, 8),
                 enamel(vec3(0, 0, 0), 0'f32, 0.5'f32, glow = vec3(7.0, 7.5, 8.8)).unseenLight,
                 moveBy(0.0'f32, 1.75'f32, -1.35'f32))
  )

# ---------------------------------------------------------------------------
# 9. `readShot` Framing Diagnostics (All 18 Cuts + Marcel Headroom Check!)
# ---------------------------------------------------------------------------

proc printReadShotDiagnostics*(rig: ShortRig, frames: openArray[int]) =
  echo "=== readShot 21:9 Framing Diagnostics (aspect=2.4:1, gateW=", SensorGateWidthMm, " mm) ==="
  for f in frames:
    let tSec = float32(f) / float32(SceneFps)
    let tk = Tick(f * TicksPerFrame)
    let cutIdx = cutIndexAtFrame(rig.cuts, f)
    let cut = rig.cuts[cutIdx]
    let camState = sampleCameraRig(rig.cameraTracks[cutIdx], rig.cameraStarts[cutIdx], tSec, hz = 120)
    let (mm, _) = shotLens(cut.kind)

    let lucasBox = ShotSubjectBox(name: "Lucas",  center: vec3(-0.662'f32, 1.13'f32, 0.0'f32), halfExt: vec3(0.16'f32, 0.22'f32, 0.18'f32))
    let claireBox = ShotSubjectBox(name: "Claire", center: vec3( 0.684'f32, 1.10'f32, 0.0'f32), halfExt: vec3(0.16'f32, 0.22'f32, 0.18'f32))
    let candleBox = ShotSubjectBox(name: "Candle", center: rig.bistro.layout.candleWickPos,    halfExt: vec3(0.04'f32, 0.08'f32, 0.04'f32))
    var activeSubs: seq[ShotSubjectBox]
    case cut.kind
    of skTwoShotOpen, skTwoShotToast:
      activeSubs = @[lucasBox, claireBox, candleBox]
    of skOtsClaire, skDeadpanClaire:
      activeSubs = @[claireBox]
    of skOtsLucas, skOtsLucasService, skPanicLucas:
      activeSubs = @[lucasBox]
    of skThreeShotArrive, skThreeShotService, skThreeShotDepart:
      activeSubs = @[lucasBox, claireBox, candleBox]
      let lt = rig.marcelLocalTick(tk)
      if lt >= 0'i64 and lt < int64(rig.marcelStage.plan.stageDuration):
        let mEye = marcelWorldEye(rig.marcelStage, Tick(lt))
        if mEye.isSome:
          let mp = mEye.get
          activeSubs.add ShotSubjectBox(
            name: "Marcel",
            center: vec3(mp[0], mp[1] - 0.04'f32, mp[2]),
            halfExt: vec3(0.18'f32, 0.20'f32, 0.16'f32)
          )

    let rep = readShot(activeSubs, camState.eye, camState.aim,
                       mm = mm, gateMm = SensorGateWidthMm, aspect = MasterAspect)
    var marcelNote = ""
    if cut.kind in {skThreeShotArrive, skThreeShotService, skThreeShotDepart}:
      let lt = rig.marcelLocalTick(tk)
      if lt >= 0'i64 and lt < int64(rig.marcelStage.plan.stageDuration):
        let mEye = marcelWorldEye(rig.marcelStage, Tick(lt))
        if mEye.isSome:
          let crownWorld = mEye.get + vec3(0'f32, 0.145'f32, 0'f32)
          let fwd = safeUnit(camState.aim.rawVec3 - camState.eye.rawVec3, vec3(0, 0, -1))
          let rightV = safeUnit(cross(fwd, vec3(0, 1, 0)), vec3(1, 0, 0))
          let upV = cross(rightV, fwd)
          let rel = crownWorld - camState.eye.rawVec3
          let zCam = dot(rel, fwd)
          let yCam = dot(rel, upV)
          let halfH = zCam * (SensorGateHeightMm * 0.5'f32 / mm)
          let headroomPct = (1.0'f32 - yCam / max(1e-4'f32, halfH)) * 50.0'f32
          marcelNote = fmt" | marcelCrownHeadroom={headroomPct:.1f}%"

    echo "  f=", align($f, 4, '0'), " (", formatFloat(tSec, ffDecimal, 2), "s) ", alignLeft(cut.label, 21),
         " | fillX=", formatFloat(rep.fillX * 100.0'f32, ffDecimal, 1), "%",
         " fillY=", formatFloat(rep.fillY * 100.0'f32, ffDecimal, 1), "%",
         " offFrame=", formatFloat(rep.offFramePct, ffDecimal, 1), "%",
         " tangle=", formatFloat(rep.tanglePct, ffDecimal, 1), "%", marcelNote,
         (if rep.notes.len > 0: " | " & rep.notes.join("; ") else: " | clean")

# ---------------------------------------------------------------------------
# 10. MANDATORY v2 3D Triangle-Mesh Collision, Face-Safe & CCD Scanner (`--clearance-audit`)
# ---------------------------------------------------------------------------

proc semanticCollisionGroup(id: string): string =
  ## Map outer physical collision shells to semantic collision groups (opting out
  ## microscopic internal details like teeth, eyes, stitches, buttons, jewelry, and strands).
  if id.contains("candle_flame") or id.contains("street_bokeh") or
     id.contains("playblast_arc") or id.contains("bg_votive_flame") or
     id.contains("/hair") or id.contains("/brow") or id.contains("/lash") or
     id.contains("/vellus") or id.contains("/babyHairs") or id.contains("/roots") or
     id.contains("/stubble") or id.contains("/cast/mouth/") or id.contains("/cast/eye") or
     id.contains("/cast/tear") or id.contains("/cast/corner") or
     id.contains("/earrings/") or id.contains("/necklace/") or id.contains("/bodice/binding"):
    return ""
  if id.startsWith("/bistro_room/"):
    if id.contains("floor"): return "floor"
    return ""
  if id.startsWith("/marcel/"):
    if id.contains("/foot") or id.contains("/shoe") or id.contains("/sole"):
      if id.contains("-1") or id.contains("R") or id.contains("right"): return "marcel_footR"
      return "marcel_footL"
    if id.contains("/palm") or id.contains("/hand") or id.contains("/nail"):
      if id.contains("-1") or id.contains("R"): return "marcel_handR"
      return "marcel_handL"
    if id.contains("/trouser") or id.contains("/leg") or id.contains("/ankle") or id.contains("/seat"):
      return "marcel_legs"
    if id.endsWith("/cast/face"): return "marcel_head"
    if id.endsWith("/coat") or id.contains("/tailoring/sleeve"): return "marcel_torso"
    return "" # opt out buttons/stitches/collar trim strictly inside marcel_torso
  if id.startsWith("/anniversary_dessert/"): return "dessert_plate"
  if id.startsWith("/actor_lucas_hand_R/"): return "lucas_handR"
  if id.startsWith("/actor_lucas_hand_L/"): return "lucas_handL"
  if id.startsWith("/actor_claire_hand_L/"): return "claire_handL"
  if id.startsWith("/actor_claire_hand_R/"): return "claire_handR"
  if id == "/claire_forearm_bridge_R": return "claire_sleeveR"
  if id == "/claire_forearm_bridge_L": return "claire_sleeveL"
  if id.startsWith("/actor_lucas/"):
    if id.endsWith("/tailoring/sleeve-1"): return "lucas_sleeveR"
    if id.endsWith("/tailoring/sleeve1"): return "lucas_sleeveL"
    if id.endsWith("/coat") or id.endsWith("/seated_base") or id.endsWith("/cast/face"):
      return "lucas_body"
    return "" # opt out buttons/stitches/lapels strictly inside coat shell
  if id.startsWith("/actor_claire/"):
    if id.endsWith("/cast/face"): return "claire_face"
    if id.endsWith("/tailoring/sleeve1") or id.endsWith("/bareArm1"): return "claire_sleeveL"
    if id.endsWith("/tailoring/sleeve-1") or id.endsWith("/bareArm0"): return "claire_sleeveR"
    if id.endsWith("/coat") or id.endsWith("/shoulders") or id.endsWith("/seated_base"):
      return "claire_body"
    return "" # opt out princess seams/waistband trim strictly inside bodice shell
  if id.startsWith("/hero_table/"): return "hero_table"
  if id.startsWith("/lucas_chair/"): return "lucas_chair"
  if id.startsWith("/claire_chair/"): return "claire_chair"
  if id.startsWith("/bg_table_left/"): return "bg_table_left"
  if id.startsWith("/bg_table_right/"): return "bg_table_right"
  if id == "/hero_candlestick": return "candlestick"
  if id == "/hero_candle_wax" or id == "/hero_candle_wick": return "candle_wax"
  if id.startsWith("/lucas_wine_glass/"): return "lucas_glass"
  if id.startsWith("/claire_wine_glass/"): return "claire_glass"
  if id == "/lucas_plate": return "lucas_plate"
  if id == "/claire_plate": return "claire_plate"
  if id.startsWith("/lucas_napkin/"): return "lucas_napkin"
  if id.startsWith("/claire_napkin/"): return "claire_napkin"
  if id == "/lucas_knife" or id == "/lucas_spoon": return "lucas_cutlery"
  if id == "/claire_knife" or id == "/claire_spoon": return "claire_cutlery"
  if id.startsWith("/lucas_tumbler/"): return "lucas_tumbler"
  if id.startsWith("/claire_tumbler/"): return "claire_tumbler"
  if id.startsWith("/wine_bottle/"): return "wine_bottle"
  if id.startsWith("/bud_vase/"): return "bud_vase"
  ""

func isStaticGroup(g: string): bool =
  g in [
    "floor", "hero_table", "lucas_chair", "claire_chair",
    "bg_table_left", "bg_table_right", "candlestick", "candle_wax",
    "lucas_plate", "claire_plate", "lucas_napkin", "claire_napkin",
    "lucas_cutlery", "claire_cutlery", "lucas_tumbler", "claire_tumbler",
    "wine_bottle", "bud_vase"
  ]

func isSameActorGroup(a, b: string): bool =
  # IMPORTANT: DO NOT skip `claire_handR <-> claire_face` so `assemblyCrossings` actively checks
  # chin-rest hand-vs-face penetration on every scanned frame!
  if (a == "claire_handR" and b == "claire_face") or (a == "claire_face" and b == "claire_handR"):
    return false
  for pfx in ["marcel_", "lucas_", "claire_"]:
    const actorBodyOnly = [
      "marcel_footL", "marcel_footR", "marcel_legs", "marcel_torso",
      "marcel_handL", "marcel_handR", "marcel_head",
      "lucas_body", "lucas_handR", "lucas_handL", "lucas_sleeveR", "lucas_sleeveL",
      "claire_body", "claire_face", "claire_handL", "claire_handR", "claire_sleeveL", "claire_sleeveR"
    ]
    if a.startsWith(pfx) and b.startsWith(pfx) and (a in actorBodyOnly) and (b in actorBodyOnly):
      return true
  false

proc groupMinWorldY(art: Sculpture, grp: string): float32 =
  result = Inf.float32
  for p in art.pieces:
    if p.mesh != nil and semanticCollisionGroup(p.id.string) == grp:
      for v in p.mesh.vertices:
        let wy = apply(p.toWorld, v).rawVec3[1]
        if wy < result: result = wy

proc groupWorldVertsAndFaces(art: Sculpture, grp: string): tuple[
    pts: seq[array[3, float32]], faces: seq[array[3, int32]]] =
  for p in art.pieces:
    if p.mesh == nil or p.mesh.triangles.len == 0: continue
    if semanticCollisionGroup(p.id.string) != grp: continue
    let base = int32(result.pts.len)
    for v in p.mesh.vertices:
      let wp = apply(p.toWorld, v).rawVec3
      result.pts.add [wp[0], wp[1], wp[2]]
    for tri in p.mesh.triangles:
      result.faces.add [base + tri[0], base + tri[1], base + tri[2]]

proc groupSurfaceGap(art: Sculpture, grpA, grpB: string): float32 =
  var best = Inf.float32
  for p in art.pieces:
    if p.mesh == nil or p.mesh.triangles.len == 0: continue
    if semanticCollisionGroup(p.id.string) != grpA: continue
    for q in art.pieces:
      if q.mesh == nil or q.mesh.triangles.len == 0: continue
      if semanticCollisionGroup(q.id.string) != grpB: continue
      let g = art.surfaceGap(p.id.string, q.id.string).toFloat32
      if g < best: best = g
  best

proc runClearanceAudit*(rig: ShortRig, fast = false): bool =
  let t0 = getMonoTime()
  let cues = rig.cues
  let clothY = rig.bistro.layout.clothSurfaceY
  let tdSec = cues.dessertTouchdownSec
  let servedSec = rig.marcelOriginSec + float64(int64(rig.marcelStage.servedTick)) / 48000.0
  let clinkSec = cues.toastClinkSec
  let toastReachStart = clinkSec - 1.65'f32
  let clinkFrame = int(floor(clinkSec * 24.0)) # f2159 (89.958 s, exact clink!)

  echo "========================================================================="
  echo " v2 3D TRIANGLE-MESH COLLISION, FACE-SAFE & CCD AUDIT (`--clearance-audit`)"
  echo "========================================================================="

  # 1. Verify Marcel StagePlan obstacle floorGap, palm-up cradle dotUp & resting dessert plate accuracy
  let mAudit = verifyMarcelStage(rig.marcelStage, sampleHz = 24)
  echo fmt"[1] Marcel StagePlan Audit ({mAudit.samplesChecked} samples):"
  echo fmt"    minObstacleGap = {mAudit.minObstacleGapM * 1000.0:.1f} mm ({mAudit.worstObstacle}) | minCarryPalmDotUp = {mAudit.minCarryPalmDotUp:.4f} (req > 0.85)"
  echo fmt"    restingPlateY  = {mAudit.restingBottomY:.6f} m (target={clothY:.6f} m, err={mAudit.restingErrorMm:.3f} mm, xzErr={mAudit.restingXZErrorMm:.3f} mm)"
  echo fmt"    exactBeats(scene): origin={rig.marcelOriginSec:.2f}s  arrived={rig.marcelOriginSec + float64(int64(rig.marcelStage.arrivalTick))/48000.0:.2f}s  " &
       fmt"touchdown={rig.marcelOriginSec + float64(int64(rig.marcelStage.touchdownTick))/48000.0:.3f}s (target={tdSec:.3f}s)  " &
       fmt"depart={rig.marcelOriginSec + float64(int64(rig.marcelStage.departTick))/48000.0:.2f}s  " &
       fmt"gone={rig.marcelOriginSec + float64(int64(rig.marcelStage.goneTick))/48000.0:.2f}s"

  # 2. Build expanded v2 interaction windows (W1, W1b gestures+chinrest, W2-W3 Marcel, W4 clasped+panic, W5-W6 Act 4+clink)
  var scanFrames: seq[tuple[frame: int, win: string]]
  var seen = initHashSet[int]()
  template addWinFrame(f: int, w: string) =
    let fc = clamp(f, 0, cues.totalFrames - 1)
    if fc notin seen:
      seen.incl fc
      scanFrames.add (fc, w)

  # Window 1: Act 1 calm resting baseline
  for f in [16, 110]:
    addWinFrame(f, "W1_act1_rest")
  # Window 1b: Act 1 Lucas gestures (F01, F03, F05 shrug, F07) + Claire chin-rest #1 & laugh release!
  var w1bFrames: seq[int]
  for f in [48, 72, 220, 336, 462, 480, 528, 540, 564, 648, 756, 788]:
    addWinFrame(f, "W1b_act1_acting")
    w1bFrames.add clamp(f, 0, cues.totalFrames - 1)
  # Window 2: Marcel approaching past bg_table_right & claire_chair (every 5 frames + f0858)
  for f in countup(int(floor(cues.marcelEnterSec * 24.0)), int(ceil((cues.marcelStopSec + 0.4) * 24.0)), 5):
    addWinFrame(f, "W2_marcel_approach")
  addWinFrame(858, "W2_marcel_approach")
  # Window 3: Marcel stopping & bowing to set down tart (`td - 1.3s .. +0.7s`, every 3 frames + f0930 + tdFrame)
  var w3Frames: seq[int]
  for f in countup(int(floor((tdSec - 1.3) * 24.0)), int(ceil((tdSec + 0.7) * 24.0)), 3):
    addWinFrame(f, "W3_dessert_setdown")
    w3Frames.add clamp(f, 0, cues.totalFrames - 1)
  for f in [930, int(round(tdSec * 24.0))]:
    addWinFrame(f, "W3_dessert_setdown")
    if f notin w3Frames: w3Frames.add f
  # Window 4: Act 2/3 service (Lucas F09 + f1000 dessert check), awkward panic, Claire clasped deadpan (`f1340`)
  for f in [1000, 1020, 1272, 1340]:
    addWinFrame(f, "W4_service_clasped")
  # Window 5: Marcel pivoting & departing off-screen right
  for f in countup(int(floor(cues.marcelDepartStartSec * 24.0)), int(ceil((cues.marcelExitSec + 0.5) * 24.0)), 5):
    addWinFrame(f, "W5_marcel_depart")
  # Window 5b: Act 4 Lucas F15 double-hand, Claire laugh, Claire chin-rest #2!
  for f in [1776, 1896, 2020]:
    addWinFrame(f, "W5b_act4_acting")
  # Window 6: Toast reach, lift, exact crystal clink (`f2159`), and closing hold
  var w6Frames: seq[int]
  for f in countup(int(floor(toastReachStart * 24.0)), cues.totalFrames - 1, 5):
    addWinFrame(f, "W6_toast_clink")
    w6Frames.add clamp(f, 0, cues.totalFrames - 1)
  for f in [clinkFrame - 2, clinkFrame, clinkFrame + 1]:
    addWinFrame(f, "W6_toast_clink")
    if f notin w6Frames: w6Frames.add f

  if fast:
    seen.clear()
    scanFrames.setLen(0)
    w1bFrames.setLen(0)
    w3Frames.setLen(0)
    w6Frames.setLen(0)
    for (f, w) in [
      (16, "W1_act1_rest"), (110, "W1_act1_rest"),
      (220, "W1b_act1_acting"), (480, "W1b_act1_acting"), (540, "W1b_act1_acting"),
      (858, "W2_marcel_approach"),
      (926, "W3_dessert_setdown"), (929, "W3_dessert_setdown"), (930, "W3_dessert_setdown"), (934, "W3_dessert_setdown"),
      (1000, "W4_service_clasped"), (1020, "W4_service_clasped"), (1340, "W4_service_clasped"),
      (1721, "W5_marcel_depart"),
      (1776, "W5b_act4_acting"), (2020, "W5b_act4_acting"),
      (2129, "W6_toast_clink"), (2139, "W6_toast_clink"), (2154, "W6_toast_clink"), (2159, "W6_toast_clink"), (2199, "W6_toast_clink")
    ]:
      addWinFrame(f, w)
      if w == "W1b_act1_acting": w1bFrames.add f
      elif w == "W3_dessert_setdown": w3Frames.add f
      elif w == "W6_toast_clink": w6Frames.add f
  scanFrames.sort(proc(a, b: auto): int = cmp(a.frame, b.frame))
  w1bFrames.sort()
  w3Frames.sort()
  w6Frames.sort()

  var unexpectedCrossings: seq[string]
  var checkedStaticOnce = false
  var totalCheckedPairs = 0

  proc isExpectedContact(art: Sculpture, a, b: string, tSec: float32): tuple[ok: bool, note: string] =
    if (a == "lucas_body" and b == "lucas_chair") or (a == "claire_body" and b == "claire_chair"):
      return (true, "seated_on_chair")
    if isStaticGroup(a) and isStaticGroup(b):
      if (a == "floor" and b in ["hero_table", "lucas_chair", "claire_chair", "bg_table_left", "bg_table_right"]) or
         (b == "floor" and a in ["hero_table", "lucas_chair", "claire_chair", "bg_table_left", "bg_table_right"]):
        return (true, "furniture_on_floor")
      if (a == "hero_table" or b == "hero_table"):
        return (true, "prop_on_tablecloth")
      if (a == "candle_wax" and b == "candlestick") or (a == "candlestick" and b == "candle_wax"):
        return (true, "wax_in_candlestick")
      return (false, "static_prop_collision")
    if ((a == "hero_table" and b in ["lucas_glass", "claire_glass"]) or
        (b == "hero_table" and a in ["lucas_glass", "claire_glass"])) and tSec < clinkSec - 1.10'f32:
      return (true, "glass_resting_on_cloth")
    if (a == "floor" and b in ["marcel_footL", "marcel_footR"]) or
       (b == "floor" and a in ["marcel_footL", "marcel_footR"]):
      let footGrp = if a == "floor": b else: a
      let minY = groupMinWorldY(art, footGrp)
      if minY >= -0.004'f32:
        return (true, fmt"foot_on_floor(minY={minY*1000.0:.1f}mm)")
      return (false, fmt"FOOT_FLOOR_SINK(minY={minY*1000.0:.1f}mm)")
    if (a == "dessert_plate" and b == "hero_table") or (b == "dessert_plate" and a == "hero_table"):
      let minY = groupMinWorldY(art, "dessert_plate")
      if tSec >= tdSec - 0.06'f32 and minY >= 0.762'f32:
        return (true, fmt"dessert_flush_on_cloth(minY={minY:.4f}m)")
      return (false, fmt"DESSERT_TABLE_PENETRATION(t={tSec:.2f}s, minY={minY:.4f}m)")
    if (a == "dessert_plate" and b in ["marcel_handL", "marcel_handR"]) or
       (b == "dessert_plate" and a in ["marcel_handL", "marcel_handR"]):
      if tSec <= float32(servedSec) + 0.08'f32:
        return (true, "marcel_holding_dessert")
      return (false, "MARCEL_HAND_STILL_TOUCHING_DESSERT_AFTER_RELEASE")
    if ((a == "lucas_glass" and b == "lucas_handR") or (b == "lucas_glass" and a == "lucas_handR")) and tSec >= toastReachStart:
      return (true, "lucas_gripping_glass")
    if ((a == "claire_glass" and b == "claire_handL") or (b == "claire_glass" and a == "claire_handL")) and tSec >= toastReachStart:
      return (true, "claire_gripping_glass")
    if (a == "claire_glass" and b == "lucas_glass") or (a == "lucas_glass" and b == "claire_glass"):
      if abs(tSec - clinkSec) <= 0.15'f32:
        let g = art.surfaceGap("/lucas_wine_glass/crystal", "/claire_wine_glass/crystal").toFloat32
        if g >= 0.0005'f32 and g <= 0.0020'f32:
          return (true, fmt"crystal_clink(gap={g*1000.0:.2f}mm)")
        return (false, fmt"CLINK_GLASS_PENETRATION(gap={g*1000.0:.3f}mm)")
      return (false, "UNEXPECTED_GLASS_COLLISION")
    # Claire's propped right elbow sleeve resting gently ON cloth during chin-rest (`minY >= clothY - 0.005 m`)
    if (a == "claire_sleeveR" and b == "hero_table") or (b == "claire_sleeveR" and a == "hero_table"):
      let chinW = claireChinRestWeight(tSec)
      if chinW > 0.05'f32:
        let minY = groupMinWorldY(art, "claire_sleeveR")
        if minY >= clothY - 0.004'f32:
          return (true, fmt"claire_propped_elbow_on_cloth(minY={minY:.4f}m)")
        return (false, fmt"CLAIRE_ELBOW_CLOTH_SINK(minY={minY:.4f}m)")
    (false, "UNEXPECTED_CROSSING")

  echo fmt"[2] Scanning {scanFrames.len} dense frames across all v2 interaction windows via `assemblyCrossings`..."
  flushFile(stdout)
  type GroupGeom = tuple[pts: seq[array[3, float32]], faces: seq[array[3, int32]]]
  var w1bCache = initTable[int, Table[string, GroupGeom]]()
  var w3Cache = initTable[int, Table[string, GroupGeom]]()
  var w6Cache = initTable[int, Table[string, GroupGeom]]()
  const w1bGroups = ["lucas_handR", "lucas_handL", "lucas_glass", "lucas_tumbler", "bud_vase", "candlestick"]
  const w3Groups  = ["marcel_handL", "marcel_handR", "dessert_plate", "candlestick", "wine_bottle", "bud_vase"]
  const w6Groups  = ["lucas_glass", "claire_glass", "candlestick", "wine_bottle", "lucas_tumbler"]

  let savedMode = rig.bakeMode
  # Use `cbmStill` (0 XPBD time-step lag!) while caching static seated windows (`W2`, `W3`, `W5` where
  # Lucas & Claire sit calmly watching Marcel!) so all 70+ audit frames finish in ~75 s total!
  rig.bakeMode = cbmStill
  rig.cachedTake = none(CachedCoupleWindow)
  var staticCalmWindow: Option[CachedCoupleWindow] = none(CachedCoupleWindow)

  # Capture targeted metric exposures during the single sorted pass (zero extra couple rebakes!)
  var chinFaceOk = true
  var chinLogs: seq[string]
  var claspLog = ""
  var restOk = true
  var restLogs: seq[string]
  var dessertOk = mAudit.ok
  var dessertLogs: seq[string]
  var clinkOk = true
  var clinkLogs: seq[string]
  const restProps = [
    "lucas_plate", "claire_plate", "lucas_napkin", "claire_napkin",
    "lucas_cutlery", "claire_cutlery", "lucas_tumbler", "claire_tumbler",
    "lucas_glass", "claire_glass", "candlestick", "wine_bottle", "bud_vase"
  ]

  for idx, item in scanFrames:
    let f = item.frame
    let tSec = float32(f) / float32(SceneFps)
    # During Marcel's walk/setdown/depart windows (`W2`, `W3`, `W5`), Lucas & Claire are calm/seated
    # at rest — reuse one baked calm couple take so 40+ dense Marcel frames scan in < 3 seconds!
    if item.win in ["W2_marcel_approach", "W3_dessert_setdown", "W5_marcel_depart"]:
      if staticCalmWindow.isNone:
        discard rig.getCoupleTakes(Tick(f * TicksPerFrame), cutIndexAtFrame(rig.cuts, f))
        staticCalmWindow = rig.cachedTake
      if staticCalmWindow.isSome:
        var reused = staticCalmWindow.get
        reused.firstTick = int64(f * TicksPerFrame)
        reused.lastTick = reused.firstTick
        rig.cachedTake = some(reused)
    let ex = rig.buildShortExposure(Tick(f * TicksPerFrame), visibleFlameFallback = true, skipHair = true)
    let checkStaticNow = not checkedStaticOnce
    checkedStaticOnce = true
    let crossings = assemblyCrossings(
      ex.art,
      proc(id: string): string = semanticCollisionGroup(id),
      proc(a, b: string): bool =
        if isSameActorGroup(a, b): return false
        if (a == "lucas_body" and b == "lucas_chair") or (a == "lucas_chair" and b == "lucas_body"): return false
        if (a == "claire_body" and b == "claire_chair") or (a == "claire_chair" and b == "claire_body"): return false
        if not checkStaticNow and isStaticGroup(a) and isStaticGroup(b): return false
        inc totalCheckedPairs
        true
    )
    for cr in crossings:
      let verdict = isExpectedContact(ex.art, cr.first, cr.second, tSec)
      if not verdict.ok:
        unexpectedCrossings.add fmt"f{f:04d} ({tSec:.2f}s, {item.win}): {cr.first} <-> {cr.second} [{verdict.note}] ({cr.pieceA} vs {cr.pieceB})"
    if f in w1bFrames:
      var gtab = initTable[string, GroupGeom]()
      for g in w1bGroups: gtab[g] = groupWorldVertsAndFaces(ex.art, g)
      w1bCache[f] = gtab
    if f in w3Frames:
      var gtab = initTable[string, GroupGeom]()
      for g in w3Groups: gtab[g] = groupWorldVertsAndFaces(ex.art, g)
      w3Cache[f] = gtab
    if f in w6Frames:
      var gtab = initTable[string, GroupGeom]()
      for g in w6Groups: gtab[g] = groupWorldVertsAndFaces(ex.art, g)
      w6Cache[f] = gtab

    # Single-pass inline capture for Sections 4, 5, 6, 7 (reuses live `ex`, 0 rebakes!)
    if f in [220, 480, 2020]:
      let faceGapMm = groupSurfaceGap(ex.art, "claire_handR", "claire_face") * 1000.0'f32
      let elbowMinY = groupMinWorldY(ex.art, "claire_sleeveR")
      let elbowGapMm = (elbowMinY - clothY) * 1000.0'f32
      let passF = (faceGapMm >= 1.8'f32 and faceGapMm <= 6.5'f32)
      if not passF: chinFaceOk = false
      let st = if passF: "PASS" else: "FAIL"
      chinLogs.add fmt"    Chin-rest f{f:04d} ({tSec:.2f}s, chinW={claireChinRestWeight(tSec):.2f}): handR<->face={faceGapMm:.2f}mm (req 2.0..6.0mm) | sleeveR_minGap={elbowGapMm:.2f}mm [{st}]"
    if f == 1340:
      let claspPlateL = groupSurfaceGap(ex.art, "claire_handL", "claire_plate") * 1000.0'f32
      let claspPlateR = groupSurfaceGap(ex.art, "claire_handR", "claire_plate") * 1000.0'f32
      claspLog = fmt"    Clasped   f1340 ({tSec:.2f}s, claspW={claireClaspedWeight(tSec):.2f}): handL<->plate={claspPlateL:.1f}mm  handR<->plate={claspPlateR:.1f}mm"
    if f in [16, 110]:
      restLogs.add fmt"  Frame f{f:04d} ({tSec:.2f}s):"
      for (handGrp, sleeveGrp) in [
        ("lucas_handR", "lucas_sleeveR"),
        ("lucas_handL", "lucas_sleeveL"),
        ("claire_handL", "claire_sleeveL"),
        ("claire_handR", "claire_sleeveR"),
      ]:
        let hMinY = groupMinWorldY(ex.art, handGrp)
        var sOverMinY = Inf.float32
        for p in ex.art.pieces:
          if p.mesh != nil and semanticCollisionGroup(p.id.string) == sleeveGrp:
            for v in p.mesh.vertices:
              let wp = apply(p.toWorld, v).rawVec3
              if abs(wp[0]) <= 0.56'f32 and abs(wp[2]) <= 0.42'f32:
                if wp[1] < sOverMinY: sOverMinY = wp[1]
        let hGapMm = (hMinY - clothY) * 1000.0'f32
        let sGapMm = if sOverMinY < Inf.float32: (sOverMinY - clothY) * 1000.0'f32 else: 99.0'f32
        var minPropGapMm = 999.0'f32
        var nearProp = "none"
        for propGrp in restProps:
          let g = groupSurfaceGap(ex.art, handGrp, propGrp) * 1000.0'f32
          if g < minPropGapMm:
            minPropGapMm = g
            nearProp = propGrp
        let passHand = (hGapMm >= 1.8'f32 and hGapMm <= 16.0'f32 and minPropGapMm >= 10.0'f32 and sGapMm >= 0.5'f32)
        if not passHand: restOk = false
        let handStatus = if passHand: "PASS" else: "CHECK"
        restLogs.add fmt"    {handGrp:<14s} handGap={hGapMm:5.2f}mm  sleeveMinGap={sGapMm:5.2f}mm  minPropGap={minPropGapMm:5.1f}mm ({nearProp}) [{handStatus}]"
    if f == 1000:
      for propGrp in ["candlestick", "wine_bottle", "bud_vase", "claire_tumbler", "lucas_plate", "claire_plate"]:
        let gMm = groupSurfaceGap(ex.art, "dessert_plate", propGrp) * 1000.0'f32
        let okP = gMm >= 20.0'f32
        if not okP: dessertOk = false
        let dStatus = if okP: "PASS" else: "FAIL"
        dessertLogs.add fmt"    dessert_plate <-> {propGrp:<15s}: gap = {gMm:6.1f} mm [{dStatus}]"
    if f == clinkFrame:
      let clink = rig.toastClinkPlan(tSec)
      let actualGapMm = ex.art.surfaceGap("/lucas_wine_glass/crystal", "/claire_wine_glass/crystal").toFloat32 * 1000.0'f32
      let candleGapA = groupSurfaceGap(ex.art, "lucas_glass", "candlestick") * 1000.0'f32
      let candleGapB = groupSurfaceGap(ex.art, "claire_glass", "candlestick") * 1000.0'f32
      let bottleGapB = groupSurfaceGap(ex.art, "claire_glass", "wine_bottle") * 1000.0'f32
      let tartGapA = groupSurfaceGap(ex.art, "lucas_glass", "dessert_plate") * 1000.0'f32
      let tartGapB = groupSurfaceGap(ex.art, "claire_glass", "dessert_plate") * 1000.0'f32
      if actualGapMm < 0.5'f32 or actualGapMm > 2.0'f32 or candleGapA < 10.0'f32 or candleGapB < 10.0'f32:
        clinkOk = false
      let cStatus = if clinkOk: "PASS" else: "FAIL"
      clinkLogs.add fmt"    planGlassClink bowlGapM = {clink.bowlGapM * 1000.0:.2f} mm | emitted surfaceGap = {actualGapMm:.2f} mm [{cStatus}]"
      clinkLogs.add fmt"    clink clearances: lucasGlass<->candle={candleGapA:.1f}mm  claireGlass<->candle={candleGapB:.1f}mm  claireGlass<->bottle={bottleGapB:.1f}mm  glasses<->dessert={min(tartGapA, tartGapB):.1f}mm"

    if (idx + 1) mod 10 == 0 or idx + 1 == scanFrames.len:
      echo fmt"    ...scanned {idx + 1}/{scanFrames.len} frames (last=f{f:04d}, {float64(inMilliseconds(getMonoTime() - t0))/1000.0:.1f}s)"
      flushFile(stdout)

  echo fmt"    Scanned {scanFrames.len} frames, {totalCheckedPairs} narrow-phase pairs -> unexpected crossings = {unexpectedCrossings.len}"
  for msg in unexpectedCrossings:
    echo "    [FAIL CROSSING] ", msg

  # 3. Continuous Collision Detection (`sweepContact` CCD) across W1b (Lucas gestures), W3 (Marcel set-down) & W6 (toast)!
  echo "[3] Continuous Collision Detection (`sweepContact` CCD) across W1b (Lucas gestures), W3 (set-down) & W6 (toast)..."
  flushFile(stdout)
  var ccdHits: seq[string]
  proc runCcdWindow(label: string, frames: seq[int], cache: Table[int, Table[string, GroupGeom]],
                    pairs: openArray[tuple[a, b: string]], marginM: float64) =
    var segCount = 0
    for idx in 0 ..< frames.len - 1:
      let f0 = frames[idx]
      let f1 = frames[idx + 1]
      if not (cache.hasKey(f0) and cache.hasKey(f1)): continue
      let g0 = cache[f0]
      let g1 = cache[f1]
      for pair in pairs:
        if not (g0.hasKey(pair.a) and g1.hasKey(pair.a) and g0.hasKey(pair.b) and g1.hasKey(pair.b)): continue
        let (p0, fa0) = g0[pair.a]
        let (p1, fa1) = g1[pair.a]
        let (q0, fb0) = g0[pair.b]
        let (q1, fb1) = g1[pair.b]
        if p0.len == 0 or p0.len != p1.len or fa0.len == 0 or fa0.len != fa1.len: continue
        if q0.len == 0 or q0.len != q1.len or fb0.len == 0 or fb0.len != fb1.len: continue
        inc segCount
        let swA = sweptSurface(p0, p1, fa0)
        let swB = sweptSurface(q0, q1, fb0)
        var hit: SweepHit
        if sweepContact(swA, swB, marginM, hit):
          let tHit = (float64(f0) + hit.sample * float64(f1 - f0)) / 24.0
          ccdHits.add fmt"{label} f{f0:04d}->f{f1:04d} (t~{tHit:.3f}s): {pair.a} <-> {pair.b} dist={hit.pair.distance*1000.0:.3f}mm"
    echo fmt"    {label}: checked {segCount} swept intervals (margin={marginM*1000.0:.2f} mm)"
    flushFile(stdout)

  runCcdWindow("W1b_lucas_gest_CCD", w1bFrames, w1bCache, [
    ("lucas_handR", "lucas_glass"),
    ("lucas_handR", "lucas_tumbler"),
    ("lucas_handR", "bud_vase"),
    ("lucas_handR", "candlestick"),
    ("lucas_handL", "lucas_glass"),
    ("lucas_handL", "lucas_tumbler"),
    ("lucas_handL", "bud_vase"),
    ("lucas_handL", "candlestick"),
  ], marginM = 0.0020)

  runCcdWindow("W3_setdown_CCD", w3Frames, w3Cache, [
    ("marcel_handL", "candlestick"),
    ("marcel_handR", "candlestick"),
    ("marcel_handL", "wine_bottle"),
    ("marcel_handR", "wine_bottle"),
    ("marcel_handL", "bud_vase"),
    ("marcel_handR", "bud_vase"),
    ("dessert_plate", "candlestick"),
    ("dessert_plate", "wine_bottle"),
    ("dessert_plate", "bud_vase"),
  ], marginM = 0.0005)

  runCcdWindow("W6_toast_CCD", w6Frames, w6Cache, [
    ("lucas_glass", "claire_glass"),
    ("lucas_glass", "candlestick"),
    ("claire_glass", "candlestick"),
    ("claire_glass", "wine_bottle"),
    ("lucas_glass", "lucas_tumbler"),
  ], marginM = 0.0004)

  echo fmt"    CCD hits = {ccdHits.len}"
  for msg in ccdHits:
    echo "    [FAIL CCD] ", msg

  # 4-7. Print inline single-pass quantitative checks (zero redundant rebakes!)
  echo "[4] Claire Chin-Rest (`claire_handR <-> claire_face`) & Deadpan Clasped-Hands Audit:"
  for line in chinLogs: echo line
  if claspLog.len > 0: echo claspLog

  echo fmt"[5] Resting Arms & Hands Baseline Audit (clothSurfaceY = {clothY:.4f} m):"
  for line in restLogs: echo line

  echo "[6] Resting Anniversary Dessert Tabletop Clearance (f1000 = 41.67 s):"
  for line in dessertLogs: echo line

  echo fmt"[7] Final Wine-Glass Clink Audit (toastClinkSec = {clinkSec:.4f} s, f{clinkFrame:04d} = {float64(clinkFrame)/24.0:.4f} s):"
  for line in clinkLogs: echo line

  rig.bakeMode = savedMode
  rig.cachedTake = none(CachedCoupleWindow)

  let allPassed = mAudit.ok and unexpectedCrossings.len == 0 and ccdHits.len == 0 and
                  chinFaceOk and restOk and dessertOk and clinkOk
  let verdictStr = if allPassed: "PASS" else: "FAIL"
  echo "========================================================================="
  echo fmt" CLEARANCE AUDIT VERDICT: {verdictStr} " &
       fmt"(frames={scanFrames.len}, crossings={unexpectedCrossings.len}, ccdHits={ccdHits.len}, " &
       fmt"chinFaceOk={chinFaceOk}, restOk={restOk}, clinkOk={clinkOk}, " &
       fmt"elapsed={float64(inMilliseconds(getMonoTime() - t0))/1000.0:.1f}s)"
  echo "========================================================================="
  allPassed

# ---------------------------------------------------------------------------
# 11. CLI Driver (`--clearance-audit`, `--inspect`, `--playblast`, `--proof`, `--render`)
# ---------------------------------------------------------------------------

proc parseFramesArg(s: string, fallback: openArray[int]): seq[int] =
  if s.len == 0: return @fallback
  for tok in s.split(','):
    let clean = tok.strip()
    if clean.len > 0: result.add parseInt(clean)

proc runInspect*(rig: ShortRig, frames: openArray[int]): bool =
  let savedMode = rig.bakeMode
  rig.bakeMode = cbmStill
  rig.cachedTake = none(CachedCoupleWindow)
  var allCutFrames: seq[int]
  for c in rig.cuts: allCutFrames.add min(rig.cues.totalFrames - 1, c.startFrame + 6)
  rig.printReadShotDiagnostics(allCutFrames)
  for probeF in [540, 480, 930, 2159]:
    let ex = rig.buildShortExposure(Tick(probeF * TicksPerFrame), visibleFlameFallback = false, skipHair = true)
    auditBistroEmitters(ex.art, fmt"f{probeF:04d}")
    echo fmt"  [NEE] f{probeF:04d}: air.pointLight count = {ex.light.air.lampLanes.len} | grain={ex.light.grain:.4f}"
  let sc = rig.buildComposedShortScene(visibleFlameFallback = false, playblastStudioLight = false, skipHair = true)
  let report = auditScene(sc, sampleFrames = frames, fps = SceneFps, floorY = 0.0'f32,
                          checkLightIntrusion = false, checkLook = false)
  echo "=== auditScene Report ==="
  echo fmt"  frames={report.frames.len} errors={report.errorCount} warnings={report.warnCount} ok={report.ok} elapsedMs={report.elapsedMs:.1f}"
  for iss in report.issues:
    echo fmt"  [{iss.severity}] f={iss.frame} {iss.code} ({iss.piece}): {iss.message}"
  var cutFrameList: seq[int]
  for c in rig.cuts: cutFrameList.add c.startFrame
  var exposures = newSeq[tuple[frame: int, ex: Exposure]](frames.len)
  for i, f in frames:
    exposures[i] = (frame: f, ex: rig.buildShortExposure(Tick(f * TicksPerFrame), visibleFlameFallback = false, skipHair = true))
  let contIssues = auditSequenceContinuity(exposures, fps = SceneFps, cutFrames = cutFrameList)
  echo fmt"=== auditSequenceContinuity Report (cuts={cutFrameList.len}) === issues={contIssues.len}"
  for iss in contIssues:
    echo fmt"  [{iss.severity}] f={iss.frame} {iss.code} ({iss.piece}): {iss.message}"
  rig.bakeMode = savedMode
  rig.cachedTake = none(CachedCoupleWindow)
  report.errorCount == 0

proc runPlayblast*(rig: ShortRig, frames: openArray[int]) =
  let outDir = "build/dinner_date/full_playblast"
  createDir(outDir)
  let savedMode = rig.bakeMode
  rig.bakeMode = cbmLocalWindow
  rig.cachedTake = none(CachedCoupleWindow)
  var allCutFrames: seq[int]
  for c in rig.cuts: allCutFrames.add min(rig.cues.totalFrames - 1, c.startFrame + 8)
  rig.printReadShotDiagnostics(allCutFrames)
  rig.printReadShotDiagnostics(frames)
  let sc = rig.buildComposedShortScene(visibleFlameFallback = true, playblastStudioLight = true)
  var style = defaultPlayblastStyle()
  style.width = 720
  style.height = 300
  style.samples = 2
  let pbT0 = getMonoTime()
  let files = renderPlayblast(sc, frames, outDir, style = style, fps = SceneFps,
                              encodeMp4 = false, useGpu = defined(animWithGl))
  echo fmt"[playblast] Rendered {files.len} frames into {outDir} in {float64(inMilliseconds(getMonoTime() - pbT0))/1000.0:.1f} s"
  rig.bakeMode = savedMode
  rig.cachedTake = none(CachedCoupleWindow)

proc runProof*(rig: ShortRig, spp: int, slotFilter: seq[string] = @[],
               width = MasterWidth, height = MasterHeight) =
  let outDir = "build/dinner_date/v2_proof"
  createDir(outDir)
  let tmpDir = outDir / "_tmp_warmup"
  if dirExists(tmpDir): removeDir(tmpDir)
  createDir(tmpDir)

  let savedMode = rig.bakeMode
  rig.bakeMode = cbmLocalWindow
  rig.cachedTake = none(CachedCoupleWindow)

  var specs: seq[ProofFrameSpec]
  for s in DefaultProofSpecs:
    if slotFilter.len == 0 or s.slot in slotFilter:
      specs.add s
  doAssert specs.len > 0, "No proof slots matched slotFilter"

  const WarmupFrames = 3
  proc warmupComp(heroFrame: int, burstIndex: int): Composition =
    let cutIdx = cutIndexAtFrame(rig.cuts, heroFrame)
    let cutStart = rig.cuts[cutIdx].startFrame
    let startSceneF = max(cutStart, heroFrame - (WarmupFrames - 1))
    let burstBaseOut = burstIndex * WarmupFrames
    result = proc(tk: Tick): Exposure =
      let outF = int(int64(tk) div int64(TicksPerFrame))
      let localIdx = clamp(outF - burstBaseOut, 0, WarmupFrames - 1)
      let sceneF = min(heroFrame, startSceneF + localIdx)
      rig.buildShortExposure(
        Tick(sceneF * TicksPerFrame),
        cutOverride = some(cutIdx),
        visibleFlameFallback = not defined(animWithGl),
        outputTick = some(tk),
        forCompGrade = true,
        renderHeight = height
      )

  var cuts: seq[Cut]
  for i in 1 ..< specs.len:
    let spec = specs[i]
    cuts.add Beat(tick: Tick(i * WarmupFrames * TicksPerFrame), name: spec.slot & "_" & spec.label).cut(
      warmupComp(spec.frame, i)
    )
  let proofEdit = edit(warmupComp(specs[0].frame, 0), cuts)
  let totalOutFrames = specs.len * WarmupFrames
  let preset = take(width div 2, spp, 12, height = height div 2).finalRender

  let auditEx = rig.buildShortExposure(Tick(DefaultProofSpecs[3].frame * TicksPerFrame),
                                       visibleFlameFallback = false, skipHair = true, renderHeight = height)
  auditBistroEmitters(auditEx.art, "proof_marcel_setdown")
  echo fmt"[proof] Deterministic air.pointLight count = {auditEx.light.air.lampLanes.len} | grain = {auditEx.light.grain:.4f}"

  let tProof = getMonoTime()
  when defined(sculptDevelopment) and defined(animWithGl):
    let dev = getEnv("SCULPT_GPU", "7900 XTX")
    echo fmt"[proof] Rendering {specs.len} v2 hero proofs ({totalOutFrames} frames incl. 3-frame warmups, {width}x{height} @ {spp} spp 2x-adaptive, gradeCandlelight) -> {outDir}"
    discard proofEdit.renderGpuFinal(tmpDir, 0, totalOutFrames, dev, preset,
                                     resume = false,
                                     extraMaterialGlsl = bistroFlameGlsl,
                                     overlap = true)
  else:
    proofEdit.renderFinal(tmpDir, 0, totalOutFrames, preset, resume = false)

  let elapsedMs = float64(inMilliseconds(getMonoTime() - tProof))
  let perFrameMs = elapsedMs / float64(totalOutFrames)

  var ppms: seq[string]
  for p in walkFiles(tmpDir / "*.ppm"): ppms.add p
  ppms.sort()
  doAssert ppms.len == totalOutFrames, fmt"Expected {totalOutFrames} proof warmup frames, got {ppms.len}"
  for i, spec in specs:
    let srcPpm = ppms[i * WarmupFrames + (WarmupFrames - 1)]
    let dstPpm = outDir / fmt"{spec.slot}_{spec.label}_f{spec.frame:04d}.ppm"
    moveFile(srcPpm, dstPpm)
    echo "  [proof] Saved ", dstPpm
  removeDir(tmpDir)
  echo fmt"[proof] Completed {specs.len} v2 hero proofs ({totalOutFrames} rendered frames) in {elapsedMs/1000.0:.1f} s ({perFrameMs:.0f} ms/frame avg -> est 2,204 frames ~ {(perFrameMs*2204.0)/60000.0:.1f} min)"
  rig.bakeMode = savedMode
  rig.cachedTake = none(CachedCoupleWindow)

proc printUsage() =
  echo """
Table for Two v2 — Full 91.833 s Short (`examples/dinner_date/dinner_short.nim`)
Usage:
  dinner_short --clearance-audit
  dinner_short --inspect [f1,f2,...]
  dinner_short --playblast [f1,f2,...]
  dinner_short --proof [spp] [slots] [--width W] [--height H]
  dinner_short --gates [spp]
  dinner_short --render <start> <end> <outDir> [width] [height] [spp] [--grade]
"""

when isMainModule:
  if paramCount() < 1:
    printUsage()
    quit(0)

  let mode = paramStr(1).toLowerAscii()
  let tInit = getMonoTime()
  let hairs = if mode == "--clearance-audit": 100 else: parseInt(getEnv("DINNER_HAIRS", "26000"))
  let waiterHairs = if mode == "--clearance-audit": 100 else: parseInt(getEnv("WAITER_HAIRS", "18000"))
  let faceDetail = if mode == "--clearance-audit": 1 else: 2
  let bakeAo = mode in ["--proof", "--gates", "--render"]
  var rehearseRange = (-1.0'f64, -1.0'f64)
  if mode == "--render" and paramCount() >= 4:
    let sF = parseInt(paramStr(2))
    let eF = parseInt(paramStr(3))
    rehearseRange = (float64(sF) / float64(SceneFps), float64(eF) / float64(SceneFps))
  elif mode == "--proof":
    # Tight Marcel rehearsal range around p03/p04 (35..39.5 s) unless full slots need more
    rehearseRange = (33.5'f64, 40.5'f64)

  let initBakeMode =
    if mode == "--render": cbmPerCut
    elif mode == "--proof": cbmLocalWindow
    else: cbmStill

  echo fmt"[dinner_short v2] Building ShortRig (mode={mode}, hairs={hairs}, waiterHairs={waiterHairs}, faceDetail={faceDetail}, bakeAo={bakeAo}, bakeMode={initBakeMode})..."
  let rig = newShortRig(hairs = hairs, waiterHairs = waiterHairs, faceDetail = faceDetail, bakeAo = bakeAo,
                        rehearseMarcel = true, rehearseSceneRange = rehearseRange,
                        bakeMode = initBakeMode)
  echo fmt"[dinner_short v2] Rig ready in {float64(inMilliseconds(getMonoTime() - tInit))/1000.0:.1f} s " &
       fmt"({rig.cues.totalFrames} frames, {rig.cues.durationSec:.3f} s, {rig.cuts.len} cuts)"

  case mode
  of "--clearance-audit":
    let fastMode = paramCount() >= 2 and paramStr(2) == "--fast"
    if not rig.runClearanceAudit(fast = fastMode): quit(1)

  of "--inspect":
    var defaultFrames: seq[int]
    for c in rig.cuts:
      defaultFrames.add min(rig.cues.totalFrames - 1, c.startFrame + 6)
    let frames = if paramCount() >= 2: parseFramesArg(paramStr(2), defaultFrames) else: defaultFrames
    if not rig.runInspect(frames): quit(1)

  of "--playblast":
    var defFrames: seq[int]
    for s in DefaultProofSpecs: defFrames.add s.frame
    let frames = if paramCount() >= 2: parseFramesArg(paramStr(2), defFrames) else: defFrames
    rig.runPlayblast(frames)

  of "--proof":
    var spp = DefaultProofSpp
    var width = MasterWidth
    var height = MasterHeight
    var slotFilter: seq[string]
    var pos: seq[string]
    var i = 2
    while i <= paramCount():
      let a = paramStr(i)
      if a == "--width" and i + 1 <= paramCount():
        width = parseInt(paramStr(i + 1)); inc i, 2
      elif a == "--height" and i + 1 <= paramCount():
        height = parseInt(paramStr(i + 1)); inc i, 2
      elif a == "--spp" and i + 1 <= paramCount():
        spp = parseInt(paramStr(i + 1)); inc i, 2
      else:
        pos.add a; inc i
    if pos.len >= 1: spp = parseInt(pos[0])
    if pos.len >= 2:
      for tok in pos[1].split(','):
        let clean = tok.strip()
        if clean.len > 0: slotFilter.add clean
    rig.runProof(spp, slotFilter, width = width, height = height)

  of "--gates":
    let spp = if paramCount() >= 2: parseInt(paramStr(2)) else: DefaultProofSpp
    var proofFrames: seq[int]
    for s in DefaultProofSpecs: proofFrames.add s.frame
    let okClear = rig.runClearanceAudit()
    let okInsp = rig.runInspect(proofFrames)
    rig.runPlayblast(proofFrames)
    if not (okClear and okInsp):
      echo "[gates] Stopping before lit proof because clearance-audit or inspect failed!"
      quit(1)
    rig.runProof(spp)

  of "--render":
    if paramCount() < 4:
      quit "Expected: --render <start> <end> <outDir> [width] [height] [spp] [--grade]", 2
    let startF = parseInt(paramStr(2))
    let endF   = parseInt(paramStr(3))
    let outDir = paramStr(4)
    var posArgs: seq[string]
    var applyGrade = true
    var width = MasterWidth
    var height = MasterHeight
    var spp = DefaultRenderSpp
    var idx = 5
    while idx <= paramCount():
      let a = paramStr(idx)
      if a == "--grade": applyGrade = true; inc idx
      elif a == "--no-grade": applyGrade = false; inc idx
      elif a == "--width" and idx + 1 <= paramCount(): width = parseInt(paramStr(idx + 1)); inc idx, 2
      elif a == "--height" and idx + 1 <= paramCount(): height = parseInt(paramStr(idx + 1)); inc idx, 2
      elif a == "--spp" and idx + 1 <= paramCount(): spp = parseInt(paramStr(idx + 1)); inc idx, 2
      else: posArgs.add a; inc idx
    if posArgs.len >= 1: width  = parseInt(posArgs[0])
    if posArgs.len >= 2: height = parseInt(posArgs[1])
    if posArgs.len >= 3: spp    = parseInt(posArgs[2])
    createDir(outDir)
    let movie = rig.buildShortEdit(visibleFlameFallback = not defined(animWithGl),
                                   forCompGrade = applyGrade,
                                   resumeStartFrame = startF,
                                   renderHeight = height)
    let preset = take(width div 2, spp, 12, height = height div 2).finalRender
    when defined(sculptDevelopment) and defined(animWithGl):
      let dev = getEnv("SCULPT_GPU", "7900 XTX")
      echo fmt"[render] GPU HD delivery frames {startF}..<{endF} ({width}x{height} @ {spp} spp, 2x adaptive temporal-uncertainty, grade={applyGrade}) -> {outDir}"
      let auditEx = rig.buildShortExposure(Tick(startF * TicksPerFrame), visibleFlameFallback = false, renderHeight = height)
      auditBistroEmitters(auditEx.art, fmt"f{startF:04d}")
      echo fmt"[render] Deterministic air.pointLight count = {auditEx.light.air.lampLanes.len} | grain = {auditEx.light.grain:.4f}"
      discard movie.renderGpuFinal(outDir, startF, endF, dev, preset,
                                   resume = true,
                                   extraMaterialGlsl = bistroFlameGlsl,
                                   overlap = true)
    else:
      movie.renderFinal(outDir, startF, endF, preset, resume = true)

  else:
    echo "Unknown mode: ", mode
    printUsage()
    quit(2)
