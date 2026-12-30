## Seekable camera blocking. World Y is up. Slide right, rise and advance in
## metres. Positive arc moves the camera to the right around the actor.
import std/[math, strformat]
import ./cinema

type
  Support* {.pure.} = enum tripod, shoulder, handheld
  Framing*[A:enum] = object
    active*:bool
    subject*:A
    x*,y*,mm*,stop*,follow*,arc*,rise*,advance*:float32
    support*:Support
  Travel* = object
    slide*,rise*,advance*,arc*,pan*,tilt*:float32
  CameraTrack*[A:enum] = object
    frame*:Framing[A]
    moves:seq[tuple[first,last:float32,by:Travel]]
    racks:seq[tuple[first,last:float32,src,dst:A]]
  ScreenMark* = tuple[x,y,depth:float32]
  FramingIssue* = enum offScreen, lowHeadroom, obstructed, axisCrossed, reversedOrder
  Blocker* = tuple[centre:Point[World],radius:float32]
  CameraSample* = object
    eye*,aim*:Point[World]
    focus*,mm*,stop*,gate*:float32

func framing*[A:enum](subject:A,x=0.5'f32,y=0.38'f32,mm=60'f32,stop=5.6'f32,
    follow=0'f32,arc=0'f32,rise=0'f32,advance=0'f32,support=Support.tripod):Framing[A] =
  ## x,y are the desired eye position in the image, measured from top left.
  ## follow=0 holds the opening mark, 1 follows every change of pose.
  if not (x in 0'f32..1'f32 and y in 0'f32..1'f32 and follow in 0'f32..1'f32 and
      isFinite(arc) and isFinite(rise) and isFinite(advance)):
    raise newException(ValueError,"Check eye position, follow and camera offsets")
  discard lens(mm,18,stop)
  Framing[A](active:true,subject:subject,x:x,y:y,mm:mm,stop:stop,follow:follow,
    arc:arc,rise:rise,advance:advance,support:support)

func travelBy*(slide=0'f32,rise=0'f32,advance=0'f32,arc=0'f32,pan=0'f32,tilt=0'f32):Travel =
  for v in [slide,rise,advance,arc,pan,tilt]:
    if not isFinite(v):raise newException(ValueError,"Nonfinite camera move")
  Travel(slide:slide,rise:rise,advance:advance,arc:arc,pan:pan,tilt:tilt)

func checkRange(first,last:float32) =
  if not (first>=0 and last>first and isFinite(last)):
    raise newException(ValueError,"Expected a forward camera interval in seconds")

func addTravel*(track:var CameraTrack,first,last:float32,by:Travel) =
  checkRange(first,last)
  track.moves.add (first,last,by)

func addRack*[A](track:var CameraTrack[A],first,last:float32,src,dst:A) =
  checkRange(first,last)
  if src==dst or (track.racks.len>0 and
      (first<track.racks[^1].last or src!=track.racks[^1].dst)):
    raise newException(ValueError,"Focus pulls must connect in time and change subject")
  track.racks.add (first,last,src,dst)

func subjects*[A](track:CameraTrack[A]):set[A] =
  if track.frame.active:result.incl track.frame.subject
  for r in track.racks:
    result.incl r.src
    result.incl r.dst

func focusSubjectAt*[A](track:CameraTrack[A],seconds:float32):A =
  ## Use the nearest end of the focus pull for editorial continuity.
  if not track.frame.active:raise newException(ValueError,"No subject for continuity")
  result=track.frame.subject
  for r in track.racks:
    if seconds < (r.first+r.last)*0.5'f32:return r.src
    result=r.dst

func motionAt*(track:CameraTrack,s:float32):Travel =
  for m in track.moves:
    let u=ease(m.first,m.last,s)
    result.slide+=u*m.by.slide
    result.rise+=u*m.by.rise
    result.advance+=u*m.by.advance
    result.arc+=u*m.by.arc
    result.pan+=u*m.by.pan
    result.tilt+=u*m.by.tilt
  # Band-limited shoulder sway, evaluated on the scene clock even on a seek.
  let gain=[0'f32,1,2.5][ord(track.frame.support)]
  result.pan+=gain*(0.072*sin(2.1*s)+0.019*sin(7.4*s))
  result.tilt+=gain*(0.055*sin(2.7*s)+0.014*sin(8.3*s))
  result.rise+=gain*0.002*sin(3.1*s)

func rightOf(axis:Vec3):Vec3 = unit(cross(axis,vec3(0,1,0)))

func cameraAtMark*[A](track:CameraTrack[A],base:Point[World],opening,current:array[A,Point[World]],
    seconds:float32,aspect:float32,push=0'f32,gate=18'f32):CameraSample =
  ## Anchor on the opening pose to avoid recentering on every blink or nod.
  let f=track.frame
  if not f.active or not (aspect>0 and isFinite(aspect) and gate>0 and isFinite(gate) and
      isFinite(seconds) and isFinite(push)):
    raise newException(ValueError,"Expected framing and a valid camera clock and gate")
  let m=track.motionAt(seconds)
  let pivot=opening[f.subject].rawVec3
  let target=pivot+(current[f.subject].rawVec3-pivot)*f.follow
  let offset=base.rawVec3-pivot
  let theta=degToRad(f.arc+m.arc)
  let around=vec3(offset[0]*cos(theta)+offset[2]*sin(theta),offset[1],
                  offset[2]*cos(theta)-offset[0]*sin(theta))
  let toward=unit(around)*(-1'f32)
  let eye=pivot+around+rightOf(toward)*m.slide+vec3(0,f.rise+m.rise,0)+
          toward*(f.advance+m.advance+push)
  let delta=target-eye
  if dot(delta,toward)<=f.mm*0.001'f32:raise newException(ValueError,"Camera crosses subject")
  # Invert the thin-lens projection. Rebuild a level basis at each iteration,
  # using subject depth for composition so a rack retains natural breathing.
  var axis=unit(delta)
  for i in 0..5:
    let side=rightOf(axis)
    let up=cross(side,axis)
    let scale=(dot(delta,axis)-f.mm*0.001'f32)*gate/f.mm
    axis=unit(delta-side*((f.x-0.5)*aspect*scale)-up*((0.5-f.y)*scale))
  let side=rightOf(axis)
  axis=unit(axis+side*tan(degToRad(m.pan))+cross(side,axis)*tan(degToRad(m.tilt)))
  template depth(a:A):float32 = dot(current[a].rawVec3-eye,axis)
  var focus=depth(f.subject)
  for r in track.racks:
    focus=pullFocus(metres(depth(r.src)),metres(depth(r.dst)),ease(r.first,r.last,seconds)).toFloat32
    if seconds<r.last:break
  if not (focus>f.mm*0.001'f32 and isFinite(focus)):
    raise newException(ValueError,"Focus mark behind lens")
  CameraSample(eye:Point[World](eye),aim:Point[World](eye+axis),mm:f.mm,stop:f.stop,gate:gate,focus:focus)

proc applyCamera*(s:var Exposure,c:CameraSample) =
  s.art.camera.eye=c.eye
  s.art.camera.target=c.aim
  s.art.camera.up=worldDirection(0,1,0)
  s.photograph(lens(c.mm,c.gate,c.stop),metres(c.focus),samplePupilOnce=true)

func screenMark*(c:CameraSample,p:Point[World],aspect:float32):ScreenMark =
  let axis=unit(c.aim.rawVec3-c.eye.rawVec3)
  let side=rightOf(axis)
  let delta=p.rawVec3-c.eye.rawVec3
  let d=dot(delta,axis)
  if not (aspect>0 and isFinite(aspect)):raise newException(ValueError,"Invalid aspect")
  if d<=0:return (-1'f32,-1'f32,d)
  let h=d*c.gate/c.mm*(1-c.mm*0.001'f32/c.focus)
  (0.5'f32+dot(side,delta)/(h*aspect),0.5'f32-dot(cross(side,axis),delta)/h,d)

func inspectFrame*(c:CameraSample,eyes,crown:Point[World],aspect:float32,
                   obstacles:openArray[Blocker]=[],margin=0.02'f32):set[FramingIssue] =
  let mark=c.screenMark(eyes,aspect)
  if mark.x<0 or mark.x>1 or mark.y<0 or mark.y>1:result.incl offScreen
  if c.screenMark(crown,aspect).y<margin:result.incl lowHeadroom
  let ray=eyes.rawVec3-c.eye.rawVec3
  if length(ray)>0:
    for b in obstacles:
      if not (b.radius>0 and isFinite(b.radius)):raise newException(ValueError,"Invalid blocker radius")
      let v=b.centre.rawVec3-c.eye.rawVec3
      let t=clamp(dot(v,ray)/dot(ray,ray),0'f32,1'f32)
      if length(v-ray*t)<b.radius:result.incl obstructed

func checkAxis*(before,after:CameraSample,a,b:Point[World]):set[FramingIssue] =
  ## Check the same directed line of action on both sides of a cut.
  func side(c:CameraSample):float32 = cross(b.rawVec3-a.rawVec3,c.eye.rawVec3-a.rawVec3)[1]
  if side(before)*side(after)<0:result.incl axisCrossed
  func order(c:CameraSample):float32 =
    let x=c.screenMark(a,1)
    let y=c.screenMark(b,1)
    if min(x.depth,y.depth)>0:result=x.x-y.x
  if order(before)*order(after)<0:result.incl reversedOrder

func scoutGrid*[A](base:Framing[A],focals,arcs:openArray[float32]):seq[Framing[A]] =
  ## Each cell is a real framing ready for the shot. Sweep orbit by row, lens by column.
  if not base.active or focals.len==0 or arcs.len==0:raise newException(ValueError,"Empty camera survey")
  for arc in arcs:
    for mm in focals:
      result.add framing(base.subject,base.x,base.y,mm,base.stop,base.follow,
                         arc,base.rise,base.advance,base.support)

# ---------------------------------------------------------------------------
# Generalized Cinema Camera Dynamics (zero brawl dependency)
# ---------------------------------------------------------------------------

func smoothRamp(edge0, edge1, x: float32): float32 {.inline.} =
  let t = clamp((x - edge0) / max(1e-6'f32, edge1 - edge0), 0.0'f32, 1.0'f32)
  t * t * (3.0'f32 - 2.0'f32 * t)

func handheldOffset*(tSec: float32, amp = 0.015'f32, freq = 1.0'f32): Vec3 =
  ## Organic multi-harmonic operator breathing and footstep weave (metres).
  if not (isFinite(tSec) and isFinite(amp) and isFinite(freq)) or amp == 0.0'f32 or freq <= 0.0'f32:
    return vec3(0.0'f32, 0.0'f32, 0.0'f32)
  let s = tSec * freq
  vec3(
    (sin(2.3'f32 * s) + 0.5'f32 * sin(5.9'f32 * s + 1.0'f32) + 0.22'f32 * sin(13.1'f32 * s)) * amp,
    (0.8'f32 * sin(3.1'f32 * s + 2.0'f32) + 0.5'f32 * sin(7.7'f32 * s) + 0.25'f32 * sin(17.3'f32 * s + 1.0'f32)) * amp,
    (0.4'f32 * sin(1.9'f32 * s + 0.5'f32) + 0.18'f32 * sin(6.3'f32 * s + 2.1'f32)) * amp,
  )

func impactJolt*(tSec, impactSec: float32, strength = 0.08'f32, decay = 6.5'f32): Vec3 =
  ## Damped ground-shock or recoil impulse starting at `impactSec`.
  ## Ramps smoothly over 1/30 s so single shutter exposures do not double-expose.
  if not (isFinite(tSec) and isFinite(impactSec) and isFinite(strength) and isFinite(decay)) or
      strength <= 0.0'f32 or decay <= 0.0'f32:
    return vec3(0.0'f32, 0.0'f32, 0.0'f32)
  let s = tSec - impactSec
  if s <= 0.0'f32:
    return vec3(0.0'f32, 0.0'f32, 0.0'f32)
  let env = strength * exp(-decay * s) * smoothRamp(0.0'f32, 0.033'f32, s)
  if env < 1e-7'f32:
    return vec3(0.0'f32, 0.0'f32, 0.0'f32)
  vec3(
    sin(71.0'f32 * s) * 0.6'f32 * env,
    sin(97.0'f32 * s + 0.5'f32) * env,
    sin(53.0'f32 * s) * 0.3'f32 * env,
  )

func rumbleOffset*(tSec, intensity: float32): Vec3 =
  ## Continuous high-frequency mechanical / seismic vibration tremor (metres).
  if not (isFinite(tSec) and isFinite(intensity)) or intensity <= 0.0'f32:
    return vec3(0.0'f32, 0.0'f32, 0.0'f32)
  vec3(
    (0.55'f32 * sin(41.0'f32 * tSec) + 0.35'f32 * sin(89.0'f32 * tSec + 1.3'f32) +
     0.10'f32 * sin(149.0'f32 * tSec + 2.7'f32)) * intensity,
    (0.60'f32 * sin(53.0'f32 * tSec + 0.7'f32) + 0.30'f32 * sin(107.0'f32 * tSec + 2.1'f32) +
     0.10'f32 * sin(173.0'f32 * tSec + 0.4'f32)) * intensity,
    (0.35'f32 * sin(37.0'f32 * tSec + 1.9'f32) + 0.25'f32 * sin(79.0'f32 * tSec + 0.2'f32)) * intensity,
  )

func crashZoomMm*(tSec, startSec, durationSec, fromMm, toMm: float32): float32 =
  ## Manual rapid crash-zoom in focal-length space with realistic 5% operator
  ## overshoot and damped settle. Works for both zoom-in and zoom-out.
  for v in [tSec, startSec, durationSec, fromMm, toMm]:
    if not isFinite(v):
      raise newException(ValueError, "Nonfinite crashZoomMm parameter")
  if durationSec <= 0.0'f32 or fromMm <= 0.0'f32 or toMm <= 0.0'f32:
    raise newException(ValueError, "crashZoomMm requires positive duration and focal lengths")
  if tSec <= startSec:
    return fromMm
  let u = (tSec - startSec) / durationSec
  let e =
    if u >= 1.0'f32:
      1.0'f32 + 0.05'f32 * exp(-(u - 1.0'f32) * 5.0'f32) * cos((u - 1.0'f32) * 9.0'f32)
    else:
      u * u * (3.0'f32 - 2.0'f32 * u) * (1.0'f32 + 0.05'f32 * u * u * u)
  fromMm * pow(toMm / fromMm, e)

# ---------------------------------------------------------------------------
# 6-DOF Physical Spring-Damper CameraRig
# ---------------------------------------------------------------------------

type
  CameraRigConfig* = object
    posFreqHz*, aimFreqHz*, damping*, maxLagM*: float32

  CameraRigState* = object
    eye*, aim*: Point[World]
    eyeVel*, aimVel*: Vec3
    rollRad*: float32

func fluidHeadRig*(): CameraRigConfig =
  ## Heavy tripod/dolly fluid head: damped smooth pan/tilt inertia with near-critical settle.
  CameraRigConfig(posFreqHz: 2.4'f32, aimFreqHz: 1.5'f32, damping: 0.95'f32, maxLagM: 4.0'f32)

func steadicamRig*(): CameraRigConfig =
  ## Floating Steadicam arm & vest: silky low-frequency isolation and organic follow lag.
  CameraRigConfig(posFreqHz: 1.2'f32, aimFreqHz: 1.8'f32, damping: 0.88'f32, maxLagM: 3.0'f32)

func chaseGimbalRig*(): CameraRigConfig =
  ## Snappy 3-axis motorized chase gimbal for high-speed tracking with subtle shock absorption.
  CameraRigConfig(posFreqHz: 3.2'f32, aimFreqHz: 4.2'f32, damping: 0.85'f32, maxLagM: 2.0'f32)

proc simulateCameraRig*(
    cfg: CameraRigConfig,
    targetAt: proc(tSec: float32): tuple[eye, aim: Point[World]],
    tStart, tEnd: float32,
    hz = 120,
    joltAt: proc(tSec: float32): Vec3 = nil
): seq[CameraRigState] =
  ## Integrate a 6-DOF physical spring-damper camera rig over `[tStart, tEnd]`
  ## using semi-implicit Euler integration with automatic substep stability clamping.
  if targetAt == nil:
    raise newException(ValueError, "simulateCameraRig requires a targetAt callback")
  for v in [cfg.posFreqHz, cfg.aimFreqHz, cfg.damping, cfg.maxLagM, tStart, tEnd]:
    if not isFinite(v):
      raise newException(ValueError, "Nonfinite CameraRig parameter")
  if cfg.posFreqHz <= 0.0'f32 or cfg.aimFreqHz <= 0.0'f32 or cfg.damping < 0.0'f32 or cfg.maxLagM < 0.0'f32:
    raise newException(ValueError, "Invalid CameraRigConfig frequencies, damping, or maxLagM")
  if tEnd < tStart or hz < 10 or hz > 2400:
    raise newException(ValueError, "Invalid CameraRig time range or simulation frequency")

  let dt = 1.0'f32 / float32(hz)
  let steps = max(1, int(ceil((tEnd - tStart) * float32(hz))))
  let omegaPos = 2.0'f32 * float32(PI) * cfg.posFreqHz
  let omegaAim = 2.0'f32 * float32(PI) * cfg.aimFreqHz
  let maxOmega = max(omegaPos, omegaAim)
  let substeps = max(1, int(ceil(maxOmega * dt / 0.35'f32)))

  let kPos = omegaPos * omegaPos
  let cPos = 2.0'f32 * cfg.damping * omegaPos
  let kAim = omegaAim * omegaAim
  let cAim = 2.0'f32 * cfg.damping * omegaAim

  let initTgt = targetAt(tStart)
  var eye = initTgt.eye.rawVec3
  var aim = initTgt.aim.rawVec3
  if not (isFinite(eye) and isFinite(aim)):
    raise newException(ValueError, "Nonfinite initial CameraRig target")
  var eyeVel = vec3(0.0'f32, 0.0'f32, 0.0'f32)
  var aimVel = vec3(0.0'f32, 0.0'f32, 0.0'f32)
  var rollRad = 0.0'f32
  var rollVel = 0.0'f32

  result = newSeqOfCap[CameraRigState](steps + 1)
  result.add CameraRigState(
    eye: Point[World](eye),
    aim: Point[World](aim),
    eyeVel: eyeVel,
    aimVel: aimVel,
    rollRad: rollRad,
  )

  for step in 1 .. steps:
    let tStepEnd = min(tEnd, tStart + float32(step) * dt)
    let tStepStart = tStart + float32(step - 1) * dt
    let actualDt = max(1e-6'f32, tStepEnd - tStepStart)
    let h = actualDt / float32(substeps)
    for sub in 1 .. substeps:
      let t = min(tEnd, tStepStart + float32(sub) * h)
      let tgt = targetAt(t)
      let jolt = if joltAt != nil: joltAt(t) else: vec3(0.0'f32, 0.0'f32, 0.0'f32)
      let eyeTarget = tgt.eye.rawVec3 + jolt
      let aimTarget = tgt.aim.rawVec3 + jolt * 0.5'f32

      let eyeAcc = (eyeTarget - eye) * kPos - eyeVel * cPos
      eyeVel = eyeVel + eyeAcc * h
      eye = eye + eyeVel * h
      if cfg.maxLagM > 0.0'f32:
        let lag = eye - eyeTarget
        let lagLen = length(lag)
        if lagLen > cfg.maxLagM:
          let dirOut = lag * (1.0'f32 / lagLen)
          eye = eyeTarget + dirOut * cfg.maxLagM
          let vOut = dot(eyeVel, dirOut)
          if vOut > 0.0'f32:
            eyeVel = eyeVel - dirOut * vOut

      let aimAcc = (aimTarget - aim) * kAim - aimVel * cAim
      aimVel = aimVel + aimAcc * h
      aim = aim + aimVel * h
      if cfg.maxLagM > 0.0'f32:
        let aLag = aim - aimTarget
        let aLagLen = length(aLag)
        if aLagLen > cfg.maxLagM:
          let dirOut = aLag * (1.0'f32 / aLagLen)
          aim = aimTarget + dirOut * cfg.maxLagM
          let vOut = dot(aimVel, dirOut)
          if vOut > 0.0'f32:
            aimVel = aimVel - dirOut * vOut

      # 6th DOF: physical lateral-acceleration bank/roll spring-damper
      var targetRoll = 0.0'f32
      let lookDir = aim - eye
      let lookLen = length(lookDir)
      if lookLen > 1e-4'f32:
        let fwd = lookDir * (1.0'f32 / lookLen)
        let sideRaw = cross(fwd, vec3(0.0'f32, 1.0'f32, 0.0'f32))
        let sideLen = length(sideRaw)
        if sideLen > 1e-4'f32:
          let right = sideRaw * (1.0'f32 / sideLen)
          targetRoll = clamp(-dot(eyeAcc, right) * 0.012'f32, -0.15'f32, 0.15'f32)
      let rollAcc = (targetRoll - rollRad) * kAim - rollVel * cAim
      rollVel += rollAcc * h
      rollRad += rollVel * h

    result.add CameraRigState(
      eye: Point[World](eye),
      aim: Point[World](aim),
      eyeVel: eyeVel,
      aimVel: aimVel,
      rollRad: rollRad,
    )

func sampleCameraRig*(track: openArray[CameraRigState], tStart, tSec: float32, hz = 120): CameraRigState =
  ## Linearly sample a simulated `CameraRigState` track at arbitrary time `tSec`.
  if track.len == 0 or hz <= 0 or not (isFinite(tStart) and isFinite(tSec)):
    raise newException(ValueError, "Invalid CameraRig track or sample time")
  if track.len == 1 or tSec <= tStart:
    return track[0]
  let fIdx = (tSec - tStart) * float32(hz)
  if fIdx >= float32(track.high):
    return track[^1]
  let i0 = int(floor(fIdx))
  let i1 = min(track.high, i0 + 1)
  let a = fIdx - float32(i0)
  let s0 = track[i0]
  let s1 = track[i1]
  CameraRigState(
    eye: Point[World](s0.eye.rawVec3 + (s1.eye.rawVec3 - s0.eye.rawVec3) * a),
    aim: Point[World](s0.aim.rawVec3 + (s1.aim.rawVec3 - s0.aim.rawVec3) * a),
    eyeVel: s0.eyeVel + (s1.eyeVel - s0.eyeVel) * a,
    aimVel: s0.aimVel + (s1.aimVel - s0.aimVel) * a,
    rollRad: s0.rollRad + (s1.rollRad - s0.rollRad) * a,
  )

# ---------------------------------------------------------------------------
# Generalized Zero-Raytrace Shot Framing Analyzer (`readShot`)
# ---------------------------------------------------------------------------

type
  ShotSubjectBox* = object
    name*: string
    center*, halfExt*: Vec3

  ShotReadReport* = object
    fillX*, fillY*, offFramePct*, tanglePct*: float32
    notes*: seq[string]

proc readShot*(
    subjects: openArray[ShotSubjectBox],
    eye, aim: Point[World],
    mm = 35.0'f32,
    gateMm = 36.0'f32,
    aspect = 16.0'f32 / 9.0'f32
): ShotReadReport =
  ## Zero-raytrace shot composition analyzer (< 0.1 ms).
  ## Projects subject bounding boxes through the thin-lens frustum (`gateMm` sensor
  ## width at `aspect`) and reports horizontal/vertical fill fractions `[0..1]`,
  ## off-frame clipping percentage `[0..100]`, silhouette overlap/tangle percentage
  ## `[0..100]`, and plain-English director notes.
  for v in [mm, gateMm, aspect]:
    if not (isFinite(v) and v > 0.0'f32):
      raise newException(ValueError, "readShot requires positive finite lens, gate, and aspect")
  let eyeV = eye.rawVec3
  let aimV = aim.rawVec3
  let viewVec = aimV - eyeV
  if not (isFinite(eyeV) and isFinite(aimV)) or length(viewVec) < 1e-6'f32:
    raise newException(ValueError, "readShot requires distinct finite eye and aim points")
  if subjects.len == 0:
    result.notes.add "no subjects provided"
    return

  let fwd = unit(viewVec)
  let worldUp = if abs(dot(fwd, vec3(0.0'f32, 1.0'f32, 0.0'f32))) > 0.999'f32:
                  vec3(0.0'f32, 0.0'f32, 1.0'f32)
                else:
                  vec3(0.0'f32, 1.0'f32, 0.0'f32)
  let right = unit(cross(fwd, worldUp))
  let up = cross(right, fwd)
  let tanHalfX = (gateMm * 0.5'f32) / mm
  let tanHalfY = tanHalfX / aspect

  const nearZ = 0.05'f32
  const boxEdges = [
    (0, 1), (2, 3), (4, 5), (6, 7),
    (0, 2), (1, 3), (4, 6), (5, 7),
    (0, 4), (1, 5), (2, 6), (3, 7),
  ]

  type ProjBox = object
    name: string
    visible: bool
    visMinX, visMaxX, visMinY, visMaxY: float32
    visArea: float32
    offFrac: float32

  var projected = newSeqOfCap[ProjBox](subjects.len)
  var unionMinX = 1.0'f32
  var unionMaxX = -1.0'f32
  var unionMinY = 1.0'f32
  var unionMaxY = -1.0'f32
  var anyVisible = false
  var offSum = 0.0'f32

  for sub in subjects:
    var corners: array[8, Vec3]
    var zVals: array[8, float32]
    let hx = abs(sub.halfExt[0])
    let hy = abs(sub.halfExt[1])
    let hz = abs(sub.halfExt[2])
    for k in 0..7:
      let sx = if (k and 1) != 0: hx else: -hx
      let sy = if (k and 2) != 0: hy else: -hy
      let sz = if (k and 4) != 0: hz else: -hz
      let rel = (sub.center + vec3(sx, sy, sz)) - eyeV
      corners[k] = rel
      zVals[k] = dot(rel, fwd)

    var minX = 1e9'f32
    var maxX = -1e9'f32
    var minY = 1e9'f32
    var maxY = -1e9'f32
    var frontCount = 0

    template projectPoint(rel: Vec3, z: float32) =
      let nx = (dot(rel, right) / z) / tanHalfX
      let ny = (dot(rel, up) / z) / tanHalfY
      minX = min(minX, nx)
      maxX = max(maxX, nx)
      minY = min(minY, ny)
      maxY = max(maxY, ny)

    for k in 0..7:
      if zVals[k] >= nearZ:
        inc frontCount
        projectPoint(corners[k], zVals[k])

    for (a, b) in boxEdges:
      if (zVals[a] < nearZ) != (zVals[b] < nearZ):
        let t = (nearZ - zVals[a]) / (zVals[b] - zVals[a])
        let clipped = corners[a] + (corners[b] - corners[a]) * t
        projectPoint(clipped, nearZ)

    if frontCount == 0:
      projected.add ProjBox(name: sub.name, visible: false, offFrac: 1.0'f32)
      offSum += 1.0'f32
      let label = if sub.name.len > 0: sub.name else: "subject"
      result.notes.add &"{label} is behind the camera (100% off-frame)"
      continue

    let rawW = max(1e-6'f32, maxX - minX)
    let rawH = max(1e-6'f32, maxY - minY)
    let rawArea = rawW * rawH

    let visMinX = clamp(minX, -1.0'f32, 1.0'f32)
    let visMaxX = clamp(maxX, -1.0'f32, 1.0'f32)
    let visMinY = clamp(minY, -1.0'f32, 1.0'f32)
    let visMaxY = clamp(maxY, -1.0'f32, 1.0'f32)
    let visW = max(0.0'f32, visMaxX - visMinX)
    let visH = max(0.0'f32, visMaxY - visMinY)
    let visArea = visW * visH
    let isVis = visW > 0.0'f32 and visH > 0.0'f32

    var offFrac = clamp((rawArea - visArea) / rawArea, 0.0'f32, 1.0'f32)
    if frontCount < 8:
      # Partially behind near plane guarantees non-zero off-frame loss
      offFrac = max(offFrac, float32(8 - frontCount) / 8.0'f32)
    offSum += offFrac

    if isVis:
      anyVisible = true
      unionMinX = min(unionMinX, visMinX)
      unionMaxX = max(unionMaxX, visMaxX)
      unionMinY = min(unionMinY, visMinY)
      unionMaxY = max(unionMaxY, visMaxY)

    projected.add ProjBox(
      name: sub.name,
      visible: isVis,
      visMinX: visMinX,
      visMaxX: visMaxX,
      visMinY: visMinY,
      visMaxY: visMaxY,
      visArea: visArea,
      offFrac: offFrac,
    )

    if offFrac > 0.0'f32:
      let label = if sub.name.len > 0: sub.name else: "subject"
      let pct = int(round(offFrac * 100.0'f32))
      result.notes.add &"{label} is clipped ({pct}% off-frame): widen lens or pull camera back"

  if anyVisible:
    result.fillX = clamp((unionMaxX - unionMinX) * 0.5'f32, 0.0'f32, 1.0'f32)
    result.fillY = clamp((unionMaxY - unionMinY) * 0.5'f32, 0.0'f32, 1.0'f32)
  else:
    result.fillX = 0.0'f32
    result.fillY = 0.0'f32
    result.notes.add "no subject visible in frame"

  result.offFramePct = clamp((offSum / float32(subjects.len)) * 100.0'f32, 0.0'f32, 100.0'f32)

  # Pairwise subject silhouette overlap / tangle
  var maxTangle = 0.0'f32
  var tanglePairA = ""
  var tanglePairB = ""
  for i in 0 ..< projected.len:
    if not projected[i].visible: continue
    for j in (i + 1) ..< projected.len:
      if not projected[j].visible: continue
      let ox = max(0.0'f32, min(projected[i].visMaxX, projected[j].visMaxX) -
                            max(projected[i].visMinX, projected[j].visMinX))
      let oy = max(0.0'f32, min(projected[i].visMaxY, projected[j].visMaxY) -
                            max(projected[i].visMinY, projected[j].visMinY))
      let overlapArea = ox * oy
      if overlapArea > 0.0'f32:
        let smallerArea = min(projected[i].visArea, projected[j].visArea)
        if smallerArea > 1e-9'f32:
          let ratio = clamp(overlapArea / smallerArea, 0.0'f32, 1.0'f32)
          if ratio > maxTangle:
            maxTangle = ratio
            tanglePairA = if projected[i].name.len > 0: projected[i].name else: "subject " & $i
            tanglePairB = if projected[j].name.len > 0: projected[j].name else: "subject " & $j

  result.tanglePct = maxTangle * 100.0'f32

  if anyVisible and max(result.fillX, result.fillY) < 0.15'f32:
    result.notes.add "subjects are small in frame: move closer or use a longer lens"
  if anyVisible and (result.fillX > 0.92'f32 or result.fillY > 0.92'f32):
    result.notes.add "framing is very tight: widen lens or step back for breathing room"
  if result.tanglePct > 35.0'f32:
    let tPct = int(round(result.tanglePct))
    result.notes.add &"{tanglePairA} and {tanglePairB} overlap ({tPct}% silhouette tangle): orbit camera to separate silhouettes"
