## Plant and handle a load. Goals live in the turning shoulder frame.
import std/[macros,math]
import ./human
export human

type
  ActionPhase* = enum reaching,grasping,lifting,turning,holding,lowering,releasing,resting
  BodyAction* = object
    left*:bool
    soles:array[2,Vec3]
    targets:array[2,Vec3]
    weight,twist:float32
    spans:array[ActionPhase,Slice[int]]

func checkTarget(v:Vec3) =
  if not (isFinite(v) and length(v) in 0.35'f32..0.999'f32 and abs(v[0])<0.95):
    raise newException(ValueError,"Wrist target outside arm span")

func solveArmGoal*(build:TorsoBuild,grade:TorsoGrade,delta:Vec3,elbowOut=0'f32):ArmPose =
  ## X outward, Y up, Z forward in fractions of socket-to-wrist span.
  ## Bias the elbow out in radians, keeping the wrist on the original mark.
  checkTarget(delta)
  let links=build.armLengths(grade)
  let spread=arcsin(delta[0].float64)+elbowOut
  if abs(spread) notin 0.0..1.5:raise newException(ValueError,"Invalid elbow spread")
  let span=links[0]+links[1]
  let slope=(delta[0].float64*span-links[0]*sin(spread))/links[1]
  if abs(slope)>=1:raise newException(ValueError,"Outside fitted lateral reach")
  let lower=if elbowOut==0:spread else:arcsin(slope)
  let a=links[0]*(cos(spread)/span)
  let b=links[1]*(cos(lower)/span)
  let c=(delta[1].float64^2+delta[2].float64^2-a*a-b*b)/(2*a*b)
  if c notin -1.0..1.0:raise newException(ValueError,"Outside fitted elbow reach")
  let bend=arccos(c)
  let swing=arctan2(delta[2].float64,-delta[1].float64)-arctan2(b*sin(bend),a+b*cos(bend))
  if humanFrame.restricted(shoulderFlex,swing.float32)!=swing.float32 or
      humanFrame.restricted(elbowFlex,bend.float32)!=bend.float32:
    raise newException(ValueError,"Outside fitted joint limits, shoulder " & $swing & ", elbow " & $bend)
  ArmPose(swing:swing.float32,flexion:bend.float32-0.24,
          carry:lower.float32+0.054,outward:spread.float32-0.137)

func bodyAction*(left:bool,soles:array[2,Vec3],reach,lift:Vec3,weight,twist:float32,
                 spans:array[ActionPhase,Slice[int]]):BodyAction =
  ## Score in 24 fps frames. Weight in newtons and turn in radians.
  for foot in soles:
    if not isFinite(foot) or foot[1]!=0:raise newException(ValueError,"Expected floor marks")
  if soles[0][0]>=soles[1][0] or weight notin 0'f32..100'f32 or abs(twist) notin 0'f32..0.6'f32:
    raise newException(ValueError,"Invalid stance, load or twist")
  for phase,s in spans:
    if s.a<0 or s.b<=s.a or (phase!=reaching and s.a<spans[pred(phase)].b):
      raise newException(ValueError,"Invalid or overlapping phase " & $phase)
  checkTarget(reach)
  checkTarget(lift)
  BodyAction(left:left,soles:soles,targets:[reach,lift],weight:weight,twist:twist,spans:spans)

macro performBody*(left:typed,body:untyped):untyped =
  const names=["plant","reach","grasp","lift","turn","hold","lower","release","rest"]
  var rows:array[9,NimNode]
  for line in body:
    if line.kind notin {nnkCommand,nnkCall}:error("Expected a body action",line)
    let k=names.find(line[0].strVal)
    if k<0:error("Unknown body action",line)
    if rows[k]!=nil:error("Repeated body action",line)
    if line.len!=(if k<=4:3 else:2):error("Wrong number of body action arguments",line)
    rows[k]=line
  for k,row in rows:
    if row==nil:error("Missing " & names[k],body)
  var spans=newNimNode(nnkBracket)
  for k in 1..8:spans.add rows[k][1]
  result=newCall(bindSym"bodyAction",left,newTree(nnkBracket,rows[0][1],rows[0][2]),
    rows[1][2],rows[3][2],rows[2][2],rows[4][2],spans)
  result.copyLineInfo(body)
  when defined(showBodyAction):echo result.repr

func phaseProgress*(a:BodyAction,p:ActionPhase,t:Tick):float32 =
  let s=a.spans[p]
  ease(s.a.float32,s.b.float32,int64(t).float32/2000)

func closureAt*(a:BodyAction,t:Tick):float32 =
  a.phaseProgress(grasping,t)-a.phaseProgress(releasing,t)

func resistance*(a:BodyAction):Resistance =
  result=func(t:Tick):HandForces =
    result[int(a.left)]=vec3(0,-a.weight*a.closureAt(t),0)

func phaseEnd*(a:BodyAction,p:ActionPhase):Tick=Tick(a.spans[p].b*2000)

func actionBeat(a:BodyAction,style:WalkStyle,start,finish:ArmPose,t:Tick):WalkBeat =
  let active=a.phaseProgress(reaching,t)-a.phaseProgress(resting,t)
  let up=a.phaseProgress(lifting,t)-a.phaseProgress(lowering,t)
  let turn=a.twist*(a.phaseProgress(turning,t)-a.phaseProgress(lowering,t))
  let side=int(a.left)
  let weight=(2*side-1).float32*0.09*(active-up)
  var stance=Stance(turn:turn,pelvicTurn:turn*0.24,incline:0.095*active-0.082*up)
  template mix(field:untyped):float32=start.field*(active-up)+finish.field*up
  stance.arms[side]=ArmPose(swing:mix(swing),flexion:mix(flexion),carry:mix(carry),outward:mix(outward))
  stance.arms[1-side]=ArmPose(swing: -0.13*active,flexion:0.11*active,carry:0.09)
  stance.shoulders[side]=shoulderPose(0.15*up,0.18*active-0.12*up).coupleShoulder(1)
  stance.shoulders[1-side]=shoulderPose(0,-0.075*active).coupleShoulder(1)
  style.plantedBeat(a.soles,stance,leftLoad=0.5+weight,drop=0.012+0.026*(active-up),
                    back=0.012*active,hang=0)

func actionTrack*(a:BodyAction,style:WalkStyle,build:TorsoBuild):MotionIntent =
  ## Resolve both joint targets once per casting, before the first motor tick.
  let start=build.solveArmGoal(style.grade,a.targets[0])
  let finish=build.solveArmGoal(style.grade,a.targets[1])
  result=func(t:Tick):WalkBeat=a.actionBeat(style,start,finish,t)

# ---------------------------------------------------------------------------
# Seated Conversational Arm & Propped-Elbow Chin-Rest Solvers
# ---------------------------------------------------------------------------

func quinticStep(u: float32): float32 {.inline.} =
  let x = clamp(u, 0'f32, 1'f32).float64
  float32(x * x * x * (10.0 + x * (6.0 * x - 15.0)))

func quinticBell*(onset, apex, holdEnd, settle, t: float32): float32 =
  ## C2 quintic (`u^3*(10 + u*(6*u - 15))`) rise-hold-settle envelope in `[0, 1]`.
  ## Zero velocity and zero acceleration at `onset`, `apex`, `holdEnd`, and `settle`.
  if not (isFinite(onset) and isFinite(apex) and isFinite(holdEnd) and
          isFinite(settle) and isFinite(t) and
          onset < apex and apex <= holdEnd and holdEnd < settle):
    raise newException(ValueError, "quinticBell requires finite onset < apex <= holdEnd < settle")
  if t <= onset or t >= settle:
    return 0'f32
  if t < apex:
    return quinticStep((t - onset) / (apex - onset))
  if t <= holdEnd:
    return 1'f32
  1'f32 - quinticStep((t - holdEnd) / (settle - holdEnd))

func beatGestureArc*(restWorld, apexWorld: Vec3, u: float32, liftArcM = 0.032'f32): Vec3 =
  ## Smooth parabolic lift arc from tabletop rest to conversational apex and back.
  ## Peaks by `liftArcM` along world `+Y` at `u = 0.5` and lands cleanly on endpoints.
  if not (isFinite(restWorld) and isFinite(apexWorld) and isFinite(u) and isFinite(liftArcM)):
    raise newException(ValueError, "beatGestureArc requires finite endpoints, u, and liftArcM")
  let s = clamp(u, 0'f32, 1'f32)
  result = restWorld + (apexWorld - restWorld) * s
  result[1] += liftArcM * 4.0'f32 * s * (1.0'f32 - s)

func solveClampedDelta(build: TorsoBuild, grade: TorsoGrade, rawDelta: Vec3,
                       elbowOut: float32): ArmPose =
  # Clamp delta into [0.38, 0.96] and lateral reach into [-0.90, 0.90].
  var d = rawDelta
  let dist = length(d)
  if dist < 1e-6'f32:
    d = unit(vec3(0.15'f32, -0.55'f32, 0.55'f32)) * 0.38'f32
  elif dist < 0.38'f32:
    d = d * (0.38'f32 / dist)
  elif dist > 0.96'f32:
    d = d * (0.96'f32 / dist)

  if abs(d[0]) > 0.90'f32:
    let targetLen = length(d)
    d[0] = clamp(d[0], -0.90'f32, 0.90'f32)
    let wantYZ = sqrt(max(0'f32, targetLen * targetLen - d[0] * d[0]))
    let yzLen = hypot(d[1], d[2])
    if yzLen > 1e-6'f32:
      d[1] *= wantYZ / yzLen
      d[2] *= wantYZ / yzLen
    else:
      d[1] = -wantYZ * 0.7'f32
      d[2] = wantYZ * 0.714'f32

  for scale in [1.0'f32, 0.95'f32, 0.88'f32, 0.80'f32]:
    let ds = d * scale
    if length(ds) < 0.36'f32: continue
    for eo in [elbowOut, elbowOut * 0.6'f32, elbowOut * 0.25'f32, 0.0'f32]:
      try:
        return solveArmGoal(build, grade, ds, elbowOut = eo)
      except ValueError:
        discard

  # Guaranteed ROM-safe analytical fallback when target lies behind the shoulder ROM.
  let links = build.armLengths(grade)
  let span = links[0] + links[1]
  let lat = clamp(d[0].float64, -0.88, 0.88)
  let spread = clamp(arcsin(lat) + elbowOut.float64 * 0.25, -1.30, 1.30)
  let slope = clamp((lat * span - links[0] * sin(spread)) / links[1], -0.95, 0.95)
  let lower = arcsin(slope)
  let a = max(1e-4, links[0] * (cos(spread) / span))
  let b = max(1e-4, links[1] * (cos(lower) / span))
  let c = clamp((d[1].float64 * d[1].float64 + d[2].float64 * d[2].float64 - a * a - b * b) / (2.0 * a * b), -1.0, 1.0)
  let rawBend = arccos(c).float32
  let bend = humanFrame.restricted(elbowFlex, rawBend)
  let rawSwing = (arctan2(d[2].float64, -d[1].float64) -
                  arctan2(b * sin(bend.float64), a + b * cos(bend.float64))).float32
  let swing = humanFrame.restricted(shoulderFlex, rawSwing)
  ArmPose(
    swing: swing,
    flexion: bend - 0.24'f32,
    carry: lower.float32 + 0.054'f32,
    outward: spread.float32 - 0.137'f32
  )

func solveSeatedArmWorld*(collarToWorld: Pose, stance: Stance, build: TorsoBuild,
                          grade: TorsoGrade, leftArm: bool, worldTarget: Vec3,
                          elbowOut = 0.25'f32): ArmPose =
  ## Safe clamped wrapper around `solveArmGoal` for seated conversational & table poses.
  ## Maps `worldTarget` into unrotated collar space (undoing `collarToWorld`, `stance.turn`,
  ## and `0.55 * stance.bank`) and clamps reach into `[0.38 * span, 0.96 * span]` so it
  ## never throws `ValueError` on near, far, or awkward targets.
  if not (isFinite(collarToWorld) and isFinite(worldTarget) and isFinite(elbowOut)):
    raise newException(ValueError, "solveSeatedArmWorld requires finite collarToWorld, worldTarget, and elbowOut")
  if build == TorsoBuild.byCut:
    raise newException(ValueError, "solveSeatedArmWorld requires a fitted TorsoBuild")
  let invRep = inverse(collarToWorld)
  if invRep.issues.len > 0:
    raise newException(ValueError, "solveSeatedArmWorld requires an invertible collarToWorld pose")

  let i = int(leftArm)
  let localTarget = apply(invRep.value, localPoint(worldTarget[0], worldTarget[1], worldTarget[2])).rawVec3
  let undo = yaw(radians(-stance.turn)) * roll(radians(-0.55'f32 * stance.bank))
  var s = stance
  for iter in 0 ..< 5:
    let (socket, span) = s.reachSpan(build, left = leftArm, grade = grade)
    var d = apply(undo, Direction[Local](localTarget - socket)).rawVec3 * (1.0'f32 / span)
    if not leftArm:
      d[0] = -d[0]
    let nextArm = solveClampedDelta(build, grade, d, elbowOut)
    let diff = abs(nextArm.swing - s.arms[i].swing) + abs(nextArm.flexion - s.arms[i].flexion)
    result = nextArm
    s.arms[i] = nextArm
    if iter > 0 and diff < 1e-5'f32:
      break

func solveProppedElbowArm*(build: TorsoBuild, grade: TorsoGrade, stance: Stance,
                           collarToWorld: Pose, leftArm: bool,
                           elbowWorldHint: Vec3, supportPlaneY: float32,
                           aimWorldTarget: Vec3,
                           elbowClearanceM = 0.033'f32): tuple[arm: ArmPose, elbowWorld, forearmDir: Vec3] =
  ## Closed-form inverse of `tailoring.armCenter` for propped-elbow chin-rest and
  ## leaning table poses where wrist distance can be closer than `solveArmGoal`'s
  ## `0.35 * span` floor:
  ## 1. Evaluates the exact shoulder socket in collar space (`reachSpan` / `armCenter`)
  ##    and transforms it to world `socketW`.
  ## 2. Projects `elbowWorldHint` horizontally onto the exact humerus circle at
  ##    `ey = supportPlaneY + elbowClearanceM`.
  ## 3. Maps `elbowW` and `aimWorldTarget` into unrotated collar space and solves exact
  ##    `(outward, swing, carry, flexion)` clamped to `humanFrame` ROM
  ##    (`swing` in `[-65 deg, +162 deg]`, `elbowFlex` in `[0 deg, +152 deg]`).
  if not (isFinite(collarToWorld) and isFinite(elbowWorldHint) and
          isFinite(supportPlaneY) and isFinite(aimWorldTarget) and
          isFinite(elbowClearanceM)):
    raise newException(ValueError, "solveProppedElbowArm requires finite pose, hints, planeY, and clearance")
  if build == TorsoBuild.byCut:
    raise newException(ValueError, "solveProppedElbowArm requires a fitted TorsoBuild")
  let invRep = inverse(collarToWorld)
  if invRep.issues.len > 0:
    raise newException(ValueError, "solveProppedElbowArm requires an invertible collarToWorld pose")

  let invCollar = invRep.value
  let i = int(leftArm)
  let side = if leftArm: 1.0'f32 else: -1.0'f32
  let links = build.armLengths(grade)
  let lUpper = links[0].float32
  let worldScale = length(apply(collarToWorld, Direction[Local](vec3(0'f32, 1'f32, 0'f32))).rawVec3)
  let lUpperW = lUpper * worldScale

  let undo = yaw(radians(-stance.turn)) * roll(radians(-0.55'f32 * stance.bank))
  let redo = roll(radians(0.55'f32 * stance.bank)) * yaw(radians(stance.turn))
  let aimCollar = apply(invCollar, localPoint(aimWorldTarget[0], aimWorldTarget[1], aimWorldTarget[2])).rawVec3
  let minFlex = humanFrame.limits[elbowFlex].low
  let maxFlex = min(humanFrame.limits[elbowFlex].high, degToRad(152.0'f32))
  let midFlex = 0.5'f32 * (minFlex + maxFlex)

  var s = stance
  var prevElbow = vec3(Inf.float32, Inf.float32, Inf.float32)

  for iter in 0 ..< 5:
    let (socketCollar, _) = s.reachSpan(build, left = leftArm, grade = grade)
    let socketW = apply(collarToWorld, localPoint(socketCollar[0], socketCollar[1], socketCollar[2])).rawVec3

    # Project elbowWorldHint horizontally onto exact humerus circle at ey = supportPlaneY + elbowClearanceM.
    let targetEy = supportPlaneY + elbowClearanceM
    let rawDy = targetEy - socketW[1]
    let dy = clamp(rawDy, -lUpperW * 0.999'f32, lUpperW * 0.999'f32)
    let eyActual = socketW[1] + dy
    let horizR = sqrt(max(0'f32, lUpperW * lUpperW - dy * dy))

    var hx = elbowWorldHint[0] - socketW[0]
    var hz = elbowWorldHint[2] - socketW[2]
    var hLen = hypot(hx, hz)
    if hLen < 1e-6'f32:
      let fb = apply(collarToWorld, Direction[Local](vec3(side * 0.35'f32, 0'f32, 0.94'f32))).rawVec3
      hx = fb[0]
      hz = fb[2]
      hLen = max(1e-6'f32, hypot(hx, hz))
    let elbowW = vec3(
      socketW[0] + hx * (horizR / hLen),
      eyActual,
      socketW[2] + hz * (horizR / hLen)
    )

    let elbowCollar = apply(invCollar, localPoint(elbowW[0], elbowW[1], elbowW[2])).rawVec3
    let upperUnrot = apply(undo, Direction[Local](elbowCollar - socketCollar)).rawVec3
    let uUpper = if length(upperUnrot) > 1e-6'f32: unit(upperUnrot) else: vec3(side * 0.14'f32, -0.98'f32, 0.14'f32)

    let spread = arcsin(clamp(side * uUpper[0], -0.995'f32, 0.995'f32))
    let outward = spread - 0.137'f32
    let swing = humanFrame.restricted(shoulderFlex, arctan2(uUpper[2], -uUpper[1]))

    # Reconstruct exact ROM-clamped elbow position in collar & world space.
    let uUpperAct = vec3(
      side * sin(spread),
      -cos(spread) * cos(swing),
      cos(spread) * sin(swing)
    )
    let elbowCollarAct = socketCollar + apply(redo, Direction[Local](uUpperAct * lUpper)).rawVec3
    let elbowWAct = apply(collarToWorld, localPoint(elbowCollarAct[0], elbowCollarAct[1], elbowCollarAct[2])).rawVec3

    # Solve forearm (carry, flexion) aiming from exact elbow toward aimWorldTarget.
    let lowerCollarRaw = aimCollar - elbowCollarAct
    let lowerUnrot = apply(undo, Direction[Local](lowerCollarRaw)).rawVec3
    let uLower = if length(lowerUnrot) > 1e-6'f32: unit(lowerUnrot) else: vec3(-side * 0.15'f32, 0.95'f32, 0.25'f32)

    let inward = arcsin(clamp(-side * uLower[0], -0.995'f32, 0.995'f32))
    let carry = 0.054'f32 - inward
    let pitchAng = arctan2(uLower[2], -uLower[1])
    let wrappedDiff = midFlex + arctan2(sin(pitchAng - swing - midFlex), cos(pitchAng - swing - midFlex))
    let totalFlex = clamp(wrappedDiff, minFlex, maxFlex)
    let flexion = totalFlex - 0.24'f32

    let pitchAct = swing + totalFlex
    let uLowerAct = vec3(
      -side * sin(inward),
      -cos(inward) * cos(pitchAct),
      cos(inward) * sin(pitchAct)
    )
    let lowerCollarAct = apply(redo, Direction[Local](uLowerAct)).rawVec3
    let forearmDirW = unit(apply(collarToWorld, Direction[Local](lowerCollarAct)).rawVec3)

    let solvedArm = ArmPose(
      swing: swing,
      bend: 0'f32,
      outward: outward,
      carry: carry,
      flexion: flexion
    )
    result = (arm: solvedArm, elbowWorld: elbowWAct, forearmDir: forearmDirW)
    s.arms[i] = solvedArm
    if iter > 0 and length(elbowWAct - prevElbow) < 1e-6'f32:
      break
    prevElbow = elbowWAct
