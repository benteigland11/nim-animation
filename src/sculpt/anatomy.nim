## Nim metaprogramming for articulated organic anatomy:
## - Compile-time checked `rig` macro with physiological joint limits (flex/spread/twist)
## - Forward kinematics with bone mounts (for fingernails, eyeballs, rings, accessories)
## - Smooth-blended tapered-capsule + anatomical-pad implicit flesh mesher (watertight
##   surface nets) that automatically populates per-vertex `mesh.varying` with
##   [jointFlexStrain, vascularZone, landmarkProximity] for strain-coupled shaders.
import std/[macros, math, sets]
import ./api
export api

type
  JointAngles* = object
    flex*, spread*, twist*: float32  ## Degrees around local X (flex), Z (spread), Y (twist)
  JointLimits* = object
    flexMin*, flexMax*: float32
    spreadMin*, spreadMax*: float32
    twistMin*, twistMax*: float32
  SolvedBone* = object
    limits*:JointLimits
    twistRad*:float32
    name*: string
    parent*: int
    group*: int  ## 0 = core trunk (smooth-blends with all); >0 = limb/digit branch (crisp contact vs other branches)
    startPos*, endPos*: Vec3
    pose*, tipPose*: Pose
    rStart*, rEnd*: float32
    flexDeg*, spreadDeg*, twistDeg*, strain*: float32
    zone*: float32
    blend*: float32
  SkeletonPose* = object
    bones*: seq[SolvedBone]
  FleshPad* = object
    center*, radii*: Vec3
    pose*: Pose
    blend*: float32
    zone*, landmark*: float32
    subtractive*: bool

func joint*(flex = 0'f32, spread = 0'f32, twist = 0'f32): JointAngles {.inline.} =
  JointAngles(flex: flex, spread: spread, twist: twist)

func pad*(center, radii: Vec3, blend = 0.012'f32, zone = 0.35'f32, landmark = 0'f32,
          pose = identity[Local, Local](), subtractive = false): FleshPad {.inline.} =
  FleshPad(center: center, radii: radii, pose: pose, blend: blend, zone: zone,
           landmark: landmark, subtractive: subtractive)

func findBone*(skel: SkeletonPose, name: string): int =
  for i, b in skel.bones:
    if b.name == name: return i
  raise newException(ValueError, "Unknown bone " & name)

func bonePose*(skel: SkeletonPose, name: string): Pose =
  skel.bones[skel.findBone(name)].pose

func tipPose*(skel: SkeletonPose, name: string): Pose =
  skel.bones[skel.findBone(name)].tipPose

func boneMount*(parent: Mount, skel: SkeletonPose, name: string, atTip = false): Mount =
  let b = skel.bones[skel.findBone(name)]
  parent.child(name, if atTip: b.tipPose else: b.pose)

# ---------------------------------------------------------------------------
# Natural non-linear human motion primitives
# ---------------------------------------------------------------------------
func breath*(time: float32, rateHz = 0.24'f32): float32 {.inline, raises: [].} =
  ## Asymmetric physiological breathing cycle in [0, 1] (40% inhale, 60% relaxed exhale).
  let cyc = time * rateHz
  let p = cyc - floor(cyc)
  if p < 0.42'f32:
    let u = p / 0.42'f32
    u * u * (3'f32 - 2'f32 * u)
  else:
    let u = (p - 0.42'f32) / 0.58'f32
    let e = u * u * (3'f32 - 2'f32 * u)
    1'f32 - e

func blink*(time: float32, period = 3.8'f32, offset = 0.45'f32): float32 {.inline, raises: [].} =
  ## Rapid eyelid closure (0 = open, 1 = closed): ~75ms snap shut, ~145ms smooth reopen.
  let p = max(period, 0.5'f32)
  let t = (time + offset) - floor((time + offset) / p) * p
  if t < 0.075'f32:
    let u = t / 0.075'f32
    u * u * (3'f32 - 2'f32 * u)
  elif t < 0.22'f32:
    let u = (t - 0.075'f32) / 0.145'f32
    1'f32 - u * u * (3'f32 - 2'f32 * u)
  else:
    0'f32

func cascadeCurl*(phase: float32, fingerIndex: int, lag = 0.13'f32): float32 {.inline, raises: [].} =
  ## Staggered anatomical finger curl in [0, 1] so fingers cascade naturally.
  let shift = float32(fingerIndex) * lag
  let span = max(0.25'f32, 1'f32 - 3'f32 * lag)
  let u = clamp((phase - shift) / span, 0'f32, 1'f32)
  u * u * (3'f32 - 2'f32 * u)

# ---------------------------------------------------------------------------
# Compile-time checked `rig` Macro
# ---------------------------------------------------------------------------
proc parseRigHeader(header: NimNode): tuple[name: NimNode, exported: bool] {.compileTime.} =
  if header.kind == nnkIdent: return (header, false)
  if header.kind in {nnkCommand, nnkCall} and header.len == 2 and
     eqIdent(header[0], "pub") and header[1].kind == nnkIdent:
    return (header[1], true)
  error("Expected `rig Name:` or `rig pub Name:`", header)

proc staticFloatOpt(node: NimNode): tuple[ok: bool, val: float64] {.compileTime.} =
  case node.kind
  of nnkFloatLit..nnkFloat64Lit: (true, node.floatVal)
  of nnkIntLit..nnkInt64Lit: (true, float64(node.intVal))
  of nnkPrefix:
    if node.len == 2 and eqIdent(node[0], "-"):
      let inner = staticFloatOpt(node[1])
      if inner.ok: (true, -inner.val) else: (false, 0.0)
    else: (false, 0.0)
  else: (false, 0.0)

proc parseRangePair(node: NimNode, prop: string): tuple[lo, hi: NimNode] {.compileTime.} =
  if node.kind != nnkInfix or not eqIdent(node[0], "..") or node.len != 3:
    error("Expected `min..max` range in degrees for `" & prop & "`", node)
  let a = staticFloatOpt(node[1])
  let b = staticFloatOpt(node[2])
  if a.ok and b.ok and a.val > b.val:
    error("Inverted joint range for `" & prop & "`: " & $a.val & ".." & $b.val, node)
  (node[1], node[2])

proc expNode(id: NimNode, exported: bool): NimNode {.compileTime.} =
  if exported: nnkPostfix.newTree(ident("*"), id) else: id

proc solveBoneRuntime*(
    name: string, parentIdx, group: int, parentPose: Pose,
    offset: Vec3, restFlex, restSpread, restTwist: float32,
    length, rStart, rEnd, blend, zone: float32,
    limits: JointLimits, angles: JointAngles, clampLimits: bool
): SolvedBone =
  if not isFinite(length) or length <= 0'f32 or rStart <= 0'f32 or rEnd <= 0'f32:
    raise newException(ValueError, "Invalid bone dimensions on " & name)
  var f = angles.flex
  var s = angles.spread
  var tw = angles.twist
  if clampLimits:
    f = clamp(f, limits.flexMin, limits.flexMax)
    s = clamp(s, limits.spreadMin, limits.spreadMax)
    tw = clamp(tw, limits.twistMin, limits.twistMax)
  else:
    if f < limits.flexMin or f > limits.flexMax or
       s < limits.spreadMin or s > limits.spreadMax or
       tw < limits.twistMin or tw > limits.twistMax:
      raise newException(ValueError, "Joint angle outside anatomical limits on " & name)
  let localRot = pitch(degrees(restFlex + f).toRadians) *
                 roll(degrees(restSpread + s).toRadians) *
                 yaw(degrees(restTwist + tw).toRadians)
  let basePose = parentPose * moveBy(offset[0], offset[1], offset[2]) * localRot
  let tip = basePose * moveBy(0'f32, length, 0'f32)
  let p0 = apply(basePose, localPoint(0, 0, 0)).rawVec3
  let p1 = apply(tip, localPoint(0, 0, 0)).rawVec3
  let maxSpan = max(15'f32, max(abs(limits.flexMax), abs(limits.flexMin)))
  let strain = clamp(max(0'f32, f) / maxSpan, 0'f32, 1'f32)
  SolvedBone(
    name: name, parent: parentIdx, group: group, limits:limits, twistRad:(restTwist+tw)*(PI.float32/180), startPos: p0, endPos: p1,
    pose: basePose, tipPose: tip, rStart: rStart, rEnd: rEnd,
    flexDeg: f, spreadDeg: s, twistDeg: tw, strain: strain,
    zone: zone, blend: blend,
  )

macro rig*(header: untyped, body: untyped): untyped =
  ## Compile a hierarchical anatomical skeleton with compile-time checked parent links
  ## and physiological joint ROM limits (`flex`, `spread`, `twist` in degrees).
  ## Generates `<Name>Pose`, `default<Name>Pose()`, and `solve(pose): SkeletonPose`.
  let (rigName, isExported) = parseRigHeader(header)
  let poseTypeName = ident(rigName.strVal & "Pose")
  let defaultProcName = ident("default" & rigName.strVal & "Pose")

  type BoneSpec = object
    name: NimNode
    parentIdx: int
    group: NimNode
    offset: NimNode
    restFlex, restSpread, restTwist: NimNode
    length, rStart, rEnd, blend, zone: NimNode
    flexLo, flexHi, spreadLo, spreadHi, twistLo, twistHi: NimNode

  var specs: seq[BoneSpec]
  var seen = initHashSet[string]()

  for stmt in body:
    if stmt.kind notin {nnkCall, nnkCommand} or stmt.len < 3 or
       stmt[0].kind != nnkIdent or stmt[0].strVal != "bone":
      error("Expected `bone name [, parent = parentName]:` inside rig", stmt)
    let bName = stmt[1]
    if bName.kind != nnkIdent: error("Bone name must be an identifier", bName)
    if seen.containsOrIncl(bName.strVal):
      error("Duplicate bone `" & bName.strVal & "` in rig", bName)
    let bBody = stmt[^1]
    if bBody.kind != nnkStmtList: error("Expected indented block for bone `" & bName.strVal & "`", stmt)

    var parentIdx = -1
    for i in 2 ..< stmt.len - 1:
      let arg = stmt[i]
      if arg.kind != nnkExprEqExpr or arg[0].kind != nnkIdent or arg[0].strVal != "parent":
        error("Expected optional `parent = <earlierBone>` on bone declaration", arg)
      if arg[1].kind != nnkIdent: error("Parent bone must be an identifier", arg[1])
      var found = -1
      for j, prev in specs:
        if prev.name.strVal == arg[1].strVal:
          found = j; break
      if found < 0:
        error("Unknown or forward-referenced parent bone `" & arg[1].strVal & "`", arg[1])
      parentIdx = found

    var spec = BoneSpec(
      name: bName, parentIdx: parentIdx,
      group: newLit(0),
      offset: (quote do: vec3(0'f32, 0'f32, 0'f32)),
      restFlex: newLit(0'f32), restSpread: newLit(0'f32), restTwist: newLit(0'f32),
      length: nil, rStart: newLit(0.01'f32), rEnd: newLit(0.008'f32),
      blend: newLit(0.009'f32), zone: newLit(0.4'f32),
      flexLo: newLit(-15'f32), flexHi: newLit(90'f32),
      spreadLo: newLit(-20'f32), spreadHi: newLit(20'f32),
      twistLo: newLit(-20'f32), twistHi: newLit(20'f32),
    )

    for assign in bBody:
      if assign.kind != nnkAsgn or assign[0].kind != nnkIdent:
        error("Expected `property = expr` inside bone block", assign)
      let k = assign[0].strVal
      let v = assign[1]
      case k
      of "offset": spec.offset = v
      of "length":
        let sf = staticFloatOpt(v)
        if sf.ok and sf.val <= 0.0: error("Bone `length` must be positive", v)
        spec.length = v
      of "radius":
        if v.kind == nnkTupleConstr and v.len == 2:
          let a = staticFloatOpt(v[0]); let b = staticFloatOpt(v[1])
          if (a.ok and a.val <= 0.0) or (b.ok and b.val <= 0.0):
            error("Bone `radius` values must be positive", v)
          spec.rStart = v[0]; spec.rEnd = v[1]
        else:
          let a = staticFloatOpt(v)
          if a.ok and a.val <= 0.0: error("Bone `radius` must be positive", v)
          spec.rStart = v; spec.rEnd = v
      of "rest":
        if v.kind != nnkTupleConstr or v.len != 3:
          error("Expected `rest = (flexDeg, spreadDeg, twistDeg)`", v)
        spec.restFlex = v[0]; spec.restSpread = v[1]; spec.restTwist = v[2]
      of "flex":
        let (lo, hi) = parseRangePair(v, "flex")
        spec.flexLo = lo; spec.flexHi = hi
      of "spread":
        let (lo, hi) = parseRangePair(v, "spread")
        spec.spreadLo = lo; spec.spreadHi = hi
      of "twist":
        let (lo, hi) = parseRangePair(v, "twist")
        spec.twistLo = lo; spec.twistHi = hi
      of "blend":
        let sf = staticFloatOpt(v)
        if sf.ok and sf.val <= 0.0: error("Bone `blend` must be positive", v)
        spec.blend = v
      of "zone": spec.zone = v
      of "group": spec.group = v
      else:
        error("Unknown bone property `" & k & "`", assign)

    if spec.length == nil:
      error("Bone `" & bName.strVal & "` requires `length = ...`", stmt)
    specs.add spec

  if specs.len == 0:
    error("Rig requires at least one bone", body)

  # Build `<Name>Pose` type with a JointAngles field per bone.
  var recList = newNimNode(nnkRecList)
  for spec in specs:
    recList.add newIdentDefs(expNode(spec.name, isExported), bindSym"JointAngles")

  let typeSec = nnkTypeSection.newTree(
    nnkTypeDef.newTree(
      expNode(poseTypeName, isExported),
      newEmptyNode(),
      nnkObjectTy.newTree(newEmptyNode(), newEmptyNode(), recList),
    )
  )

  # Build `solve(pose: <Name>Pose, clampLimits = true): SkeletonPose`.
  let poseParam = genSym(nskParam, "pose")
  let clampParam = genSym(nskParam, "clampLimits")
  let bonesSym = genSym(nskVar, "bones")
  let solveBody = newStmtList()
  let countLit = newLit(specs.len)
  solveBody.add quote do:
    var `bonesSym` = newSeq[SolvedBone](`countLit`)

  for idx, spec in specs:
    let bField = spec.name
    let bNameLit = newLit(spec.name.strVal)
    let pIdxLit = newLit(spec.parentIdx)
    let grp = spec.group
    let pPoseExpr =
      if spec.parentIdx < 0:
        quote do: identity[Local, Local]()
      else:
        let pIdx = newLit(spec.parentIdx)
        quote do: `bonesSym`[`pIdx`].tipPose
    let off = spec.offset
    let rf = spec.restFlex; let rs = spec.restSpread; let rt = spec.restTwist
    let ln = spec.length; let r0 = spec.rStart; let r1 = spec.rEnd
    let bl = spec.blend; let zn = spec.zone
    let fl0 = spec.flexLo; let fl1 = spec.flexHi
    let sp0 = spec.spreadLo; let sp1 = spec.spreadHi
    let tw0 = spec.twistLo; let tw1 = spec.twistHi
    let idxLit = newLit(idx)
    solveBody.add quote do:
      `bonesSym`[`idxLit`] = solveBoneRuntime(
        `bNameLit`, `pIdxLit`, int(`grp`), `pPoseExpr`,
        `off`, float32(`rf`), float32(`rs`), float32(`rt`),
        float32(`ln`), float32(`r0`), float32(`r1`), float32(`bl`), float32(`zn`),
        JointLimits(flexMin: float32(`fl0`), flexMax: float32(`fl1`),
                    spreadMin: float32(`sp0`), spreadMax: float32(`sp1`),
                    twistMin: float32(`tw0`), twistMax: float32(`tw1`)),
        `poseParam`.`bField`, `clampParam`,
      )
  solveBody.add quote do:
    SkeletonPose(bones: `bonesSym`)

  let expDefault = expNode(defaultProcName, isExported)
  let expSolve = expNode(ident("solve"), isExported)

  result = quote do:
    `typeSec`
    proc `expDefault`(): `poseTypeName` =
      default(`poseTypeName`)
    proc `expSolve`(`poseParam`: `poseTypeName`, `clampParam` = true): SkeletonPose =
      `solveBody`

# ---------------------------------------------------------------------------
# Fast Smooth-Blended Organic Flesh Mesher (Watertight Surface Nets + Varying)
# ---------------------------------------------------------------------------
func sdRoundCone(p, a, b: Vec3, r1, r2: float32): float32 {.inline, raises: [].} =
  ## Exact signed distance to a tapered round capsule from `a` (radius r1) to `b` (radius r2).
  let ba = b - a
  let l2 = dot(ba, ba)
  if l2 < 1e-12'f32: return length(p - a) - max(r1, r2)
  let rr = r1 - r2
  let a2 = l2 - rr * rr
  let il2 = 1'f32 / l2
  let pa = p - a
  let y = dot(pa, ba)
  let z = y - l2
  let xVec = pa * l2 - ba * y
  let x2 = dot(xVec, xVec)
  let y2 = y * y * l2
  let z2 = z * z * l2
  let k = (if rr >= 0'f32: 1'f32 else: -1'f32) * rr * rr * x2
  if (if z >= 0'f32: 1'f32 else: -1'f32) * a2 * z2 > k:
    return sqrt(x2 + z2) * il2 - r2
  if (if y >= 0'f32: 1'f32 else: -1'f32) * a2 * y2 < k:
    return sqrt(x2 + y2) * il2 - r1
  let denom = sqrt(max(a2, 1e-12'f32))
  (sqrt(max(x2 * a2 * il2, 0'f32)) + y * rr) * il2 / (denom * sqrt(il2)) - r1

func sdEllipsoid(p: Vec3, radii: Vec3): float32 {.inline, raises: [].} =
  let rx = max(radii[0], 1e-5'f32)
  let ry = max(radii[1], 1e-5'f32)
  let rz = max(radii[2], 1e-5'f32)
  let q0 = [p[0] / rx, p[1] / ry, p[2] / rz]
  let k0 = length(q0)
  if k0 < 1e-7'f32: return -min(rx, min(ry, rz))
  let q1 = [p[0] / (rx * rx), p[1] / (ry * ry), p[2] / (rz * rz)]
  let k1 = length(q1)
  k0 * (k0 - 1'f32) / max(k1, 1e-7'f32)

func sminPoly(a, b, k: float32): tuple[d, w: float32] {.inline, raises: [].} =
  ## Polynomial smooth minimum returning blended distance and blend weight `w` for `b`.
  let kw = max(k, 1e-5'f32)
  let h = clamp(0.5'f32 + 0.5'f32 * (a - b) / kw, 0'f32, 1'f32)
  (a + (b - a) * h - kw * h * (1'f32 - h), h)

func smaxPoly(a, b, k: float32): float32 {.inline, raises: [].} =
  -sminPoly(-a, -b, k).d

type
  PreparedPad = object
    inv: Affine[Local, Local]
    radii: Vec3
    blend, zone, landmark: float32
    subtractive: bool
    hasPose: bool
    center: Vec3

func evalAnatomy(p: Vec3, skel: SkeletonPose, pads: seq[PreparedPad]): tuple[d: float32, attr: Vec3] {.raises: [].} =
  ## Topology-aware implicit skinning:
  ## - Core trunk bones (group == 0) + pads smooth-blend (`smin`) together.
  ## - Each non-zero limb/digit group (1..15) smooth-blends internally AND smoothly
  ##   attaches to the trunk, while combining with OTHER branches via crisp `min` so
  ##   adjacent/touching fingers never melt together like wax.
  var dTrunk = 1e6'f32
  var hasTrunk = false
  var branchD: array[16, float32]
  var branchBlend: array[16, float32]
  var hasBranch: array[16, bool]
  var strainW, zoneW, landW, totalW = 0'f32

  for b in skel.bones:
    let bd = sdRoundCone(p, b.startPos, b.endPos, b.rStart, b.rEnd)
    let jointDist = length(p - b.startPos)
    let jointInf = exp(-jointDist * jointDist / max(2.2'f32 * b.rStart * b.rStart, 1e-6'f32))
    let localStrain = b.strain * jointInf
    let knuckleLand = jointInf * 0.65'f32
    let g = clamp(b.group, 0, 15)
    if g == 0:
      dTrunk = if not hasTrunk: bd else: sminPoly(dTrunk, bd, b.blend).d
      hasTrunk = true
    else:
      if not hasBranch[g]:
        branchD[g] = bd
        branchBlend[g] = b.blend
        hasBranch[g] = true
      else:
        branchD[g] = sminPoly(branchD[g], bd, b.blend).d
    let prox = exp(-max(bd, 0'f32) / 0.012'f32)
    strainW += localStrain * prox
    zoneW += b.zone * prox
    landW += knuckleLand * prox
    totalW += prox

  for pad in pads:
    let lp =
      if pad.hasPose: apply(pad.inv, localPoint(p[0], p[1], p[2])).rawVec3 - pad.center
      else: p - pad.center
    let pd = sdEllipsoid(lp, pad.radii)
    if pad.subtractive:
      dTrunk = smaxPoly(dTrunk, -pd, pad.blend)
    else:
      dTrunk = if not hasTrunk: pd else: sminPoly(dTrunk, pd, pad.blend).d
      hasTrunk = true
      let prox = exp(-max(pd, 0'f32) / 0.014'f32)
      zoneW += pad.zone * prox
      landW += pad.landmark * prox
      totalW += prox

  var d = if hasTrunk: dTrunk else: 1e6'f32
  for g in 1..15:
    if not hasBranch[g]: continue
    # Each digit/limb blends smoothly into the trunk, then competes crisply (`min`)
    # against all other non-adjacent branches!
    let attached = if hasTrunk: sminPoly(dTrunk, branchD[g], branchBlend[g]).d else: branchD[g]
    d = min(d, attached)

  let invW = if totalW > 1e-6'f32: 1'f32 / totalW else: 0'f32
  (d, [clamp(strainW * invW, 0'f32, 1'f32),
       clamp(zoneW * invW, 0'f32, 1'f32),
       clamp(landW * invW, 0'f32, 1'f32)])

proc buildAnatomyMesh*(skel: SkeletonPose, pads: openArray[FleshPad] = [],
                       cells = 72, margin = 0.028'f32): Mesh =
  ## Extract a watertight, outward-winding manifold mesh around a solved anatomical
  ## skeleton + flesh pads, with smooth gradients and per-vertex `varying` attributes:
  ## `[0]=jointFlexStrain, [1]=vascularZone, [2]=landmarkProximity`.
  if skel.bones.len == 0 or cells notin 8..128:
    raise newException(ValueError, "Expected nonempty skeleton and 8..128 cells per axis")
  var prepPads = newSeq[PreparedPad](pads.len)
  var lo = vec3(1e9'f32, 1e9'f32, 1e9'f32)
  var hi = vec3(-1e9'f32, -1e9'f32, -1e9'f32)
  template expandBox(pt: Vec3, r: float32) =
    for k in 0..2:
      lo[k] = min(lo[k], pt[k] - r)
      hi[k] = max(hi[k], pt[k] + r)
  for b in skel.bones:
    expandBox(b.startPos, b.rStart + b.blend)
    expandBox(b.endPos, b.rEnd + b.blend)
  for i, pd in pads:
    let inv = inverse(pd.pose)
    if inv.issues.len > 0: raise newException(ValueError, "Singular pad pose")
    let hasP = pd.pose != identity[Local, Local]()
    prepPads[i] = PreparedPad(inv: inv.value, radii: pd.radii, blend: pd.blend,
      zone: pd.zone, landmark: pd.landmark, subtractive: pd.subtractive,
      hasPose: hasP, center: pd.center)
    if not pd.subtractive:
      let maxR = max(pd.radii[0], max(pd.radii[1], pd.radii[2])) + pd.blend
      let worldC = if hasP: apply(pd.pose, localPoint(pd.center[0], pd.center[1], pd.center[2])).rawVec3 else: pd.center
      expandBox(worldC, maxR)
  for k in 0..2:
    lo[k] -= margin
    hi[k] += margin
  let size = hi - lo
  let step = size * (1'f32 / float32(cells))
  let n = cells + 1
  let count = n * n * n
  var vals = newSeq[float32](count)
  for z in 0..cells:
    let pz = lo[2] + step[2] * float32(z)
    for y in 0..cells:
      let py = lo[1] + step[1] * float32(y)
      for x in 0..cells:
        let px = lo[0] + step[0] * float32(x)
        let i = x + n * (y + n * z)
        vals[i] = evalAnatomy([px, py, pz], skel, prepPads).d

  let strides = [1, n, n * n]
  var owner = newSeq[int32](count)
  result = Mesh()
  let eps = min(step[0], min(step[1], step[2])) * 0.45'f32
  for z in 0..<cells:
    for y in 0..<cells:
      for x in 0..<cells:
        let i = x + n * (y + n * z)
        var inside = 0
        for k in [0, 1, n, n + 1, n * n, n * n + 1, n * n + n, n * n + n + 1]:
          if vals[i + k] < 0'f32: inc inside
        if inside == 0 or inside == 8: continue
        var center: Vec3
        var cuts = 0
        for axis in 0..2:
          let u = strides[(axis + 1) mod 3]
          let v = strides[(axis + 2) mod 3]
          for offset in [0, u, v, u + v]:
            let first = i + offset
            let last = first + strides[axis]
            let a = vals[first]
            let b = vals[last]
            if (a < 0'f32) == (b < 0'f32): continue
            let t = float32(a.float64 / (a.float64 - b.float64))
            let fx = first mod n; let fy = (first div n) mod n; let fz = first div (n * n)
            let lx = last mod n; let ly = (last div n) mod n; let lz = last div (n * n)
            center[0] += lo[0] + step[0] * (float32(fx) + float32(lx - fx) * t)
            center[1] += lo[1] + step[1] * (float32(fy) + float32(ly - fy) * t)
            center[2] += lo[2] + step[2] * (float32(fz) + float32(lz - fz) * t)
            inc cuts
        center = center * (1'f32 / float32(cuts))
        # Exact smooth normal + anatomical varying attributes at the extracted zero-crossing vertex.
        let sample = evalAnatomy(center, skel, prepPads)
        let gx = evalAnatomy(center + vec3(eps, 0, 0), skel, prepPads).d -
                 evalAnatomy(center - vec3(eps, 0, 0), skel, prepPads).d
        let gy = evalAnatomy(center + vec3(0, eps, 0), skel, prepPads).d -
                 evalAnatomy(center - vec3(0, eps, 0), skel, prepPads).d
        let gz = evalAnatomy(center + vec3(0, 0, eps), skel, prepPads).d -
                 evalAnatomy(center - vec3(0, 0, eps), skel, prepPads).d
        let g = [gx, gy, gz]
        let gLen = length(g)
        let nrm = if gLen > 1e-12'f32: g * (1'f32 / gLen) else: vec3(0, 1, 0)
        result.vertices.add Point[Local](center)
        result.normals.add Normal[Local](nrm)
        result.uv.add [(center[0] - lo[0]) / size[0], (center[1] - lo[1]) / size[1]]
        result.varying.add sample.attr
        owner[i] = int32(result.vertices.len)
        for axis in 0..2:
          let flip = vals[i] >= 0'f32
          if flip == (vals[i + strides[axis]] >= 0'f32): continue
          let u = strides[(axis + 1) mod 3]
          let v = strides[(axis + 2) mod 3]
          let a = owner[i] - 1
          let b = owner[i - u] - 1
          let c = owner[i - u - v] - 1
          let d = owner[i - v] - 1
          if min(b, min(c, d)) < 0: continue
          if flip:
            result.triangles.add [a, c, b]
            result.triangles.add [a, d, c]
          else:
            result.triangles.add [a, b, c]
            result.triangles.add [a, c, d]
  if result.vertices.len == 0:
    raise newException(ValueError, "No anatomical surface resolved")
  result.validate()
