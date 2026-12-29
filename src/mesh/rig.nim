## Articulation, Quaternions, Flat Rig Hierarchies & Two-Link Analytic IK (SPEC §13).
##
## Owns: src/mesh/rig.nim
## Features:
## - Unit quaternions (`Quat`), axis-angle construction, column-indexed affine conversion,
##   and SLERP with shortest-arc default plus explicit multi-turn `extraSpins` count.
## - Flat parent-index `Rig` + named `Socket` hierarchy (zero `ref` cycles), cycle &
##   reciprocal validation, and world-space binding capture `inverse(parentWorld) * childWorld`.
## - Analytic two-link IK (`solveTwoLinkIk`) with pole vector, joint limits, full extension,
##   unreachable clamping, singularity handling, and residual distance/angle reporting.

import std/[math, sets]
import ../../contracts/v1
import ../math/api as mathApi
import ./geometry

type
  Quat* = object
    x*, y*, z*, w*: float32

  Socket* = object
    name*: Id
    nodeIndex*: int32
    localOffset*: Affine[Local, Local]

  RigNode* = object
    id*: Id
    parent*: int32 ## -1 for root
    localTransform*: Affine[Local, Local]

  Rig* = object
    nodes*: seq[RigNode]
    sockets*: seq[Socket]

  IkStatus* = enum
    ikReached,
    ikClampedMaxReach,
    ikClampedMinReach,
    ikJointLimitClamped

  IkResult* = object
    status*: IkStatus
    rootPos*: Vec3
    elbowPos*: Vec3
    endPos*: Vec3
    shoulderTransform*: Affine[Local, World]
    elbowAngleRad*: float64    ## bend angle from straight extension: 0 = straight, PI = fully folded
    residualDistM*: float64    ## |endPos - target| in metres
    residualAngleRad*: float64 ## angle between (endPos - root) and (target - root) in radians
    poleFallbackUsed*: bool

# ---------------------------------------------------------------------------
# Quaternion Math & Multi-Turn SLERP
# ---------------------------------------------------------------------------

func quatIdentity*(): Quat {.inline.} =
  Quat(x: 0.0'f32, y: 0.0'f32, z: 0.0'f32, w: 1.0'f32)

func isFinite*(q: Quat): bool {.inline.} =
  mathApi.isFinite(q.x) and mathApi.isFinite(q.y) and mathApi.isFinite(q.z) and mathApi.isFinite(q.w)

func quatNormalize*(q: Quat): Report[Quat] =
  if not isFinite(q):
    return mathApi.failReport[Quat](mathApi.mathIssue(
      "quatNormalize failed: quaternion contains nonfinite components.",
      "Ensure quaternion x, y, z, w are finite.",
    ))
  let len = sqrt(
    float64(q.x) * float64(q.x) +
    float64(q.y) * float64(q.y) +
    float64(q.z) * float64(q.z) +
    float64(q.w) * float64(q.w)
  )
  if not mathApi.isFinite(len) or len <= 1e-12'f64:
    return mathApi.failReport[Quat](mathApi.mathIssue(
      "quatNormalize failed: zero-length quaternion.",
      "Provide a nonzero quaternion.",
    ))
  let inv = 1.0'f64 / len
  mathApi.okReport(Quat(
    x: float32(float64(q.x) * inv),
    y: float32(float64(q.y) * inv),
    z: float32(float64(q.z) * inv),
    w: float32(float64(q.w) * inv),
  ))

func quatConjugate*(q: Quat): Quat {.inline.} =
  Quat(x: -q.x, y: -q.y, z: -q.z, w: q.w)

func quatMul*(a, b: Quat): Quat {.inline.} =
  let ax = float64(a.x); let ay = float64(a.y); let az = float64(a.z); let aw = float64(a.w)
  let bx = float64(b.x); let by = float64(b.y); let bz = float64(b.z); let bw = float64(b.w)
  Quat(
    x: float32(aw * bx + ax * bw + ay * bz - az * by),
    y: float32(aw * by - ax * bz + ay * bw + az * bx),
    z: float32(aw * bz + ax * by - ay * bx + az * bw),
    w: float32(aw * bw - ax * bx - ay * by - az * bz),
  )

func quatFromAxisAngle*(axis: Vec3, angleRad: float64): Report[Quat] =
  if not mathApi.isFinite(axis) or not mathApi.isFinite(angleRad):
    return mathApi.failReport[Quat](mathApi.mathIssue(
      "quatFromAxisAngle failed: nonfinite axis or angle.",
      "Supply finite rotation axis and angle in radians.",
    ))
  let len = mathApi.length64(axis)
  if len <= 1e-12'f64:
    return mathApi.failReport[Quat](mathApi.mathIssue(
      "quatFromAxisAngle failed: degenerate zero-length axis.",
      "Provide a nonzero rotation axis.",
    ))
  let half = 0.5'f64 * angleRad
  let s = sin(half) / len
  let c = cos(half)
  mathApi.okReport(Quat(
    x: float32(float64(axis[0]) * s),
    y: float32(float64(axis[1]) * s),
    z: float32(float64(axis[2]) * s),
    w: float32(c),
  ))

func quatRotateVec3*(q: Quat, v: Vec3): Vec3 {.inline.} =
  ## Rotate vector `v` by unit quaternion `q` (v' = q * (v,0) * conj(q)).
  let qx = float64(q.x); let qy = float64(q.y); let qz = float64(q.z); let qw = float64(q.w)
  let vx = float64(v[0]); let vy = float64(v[1]); let vz = float64(v[2])
  # t = 2 * cross(q.xyz, v)
  let tx = 2.0'f64 * (qy * vz - qz * vy)
  let ty = 2.0'f64 * (qz * vx - qx * vz)
  let tz = 2.0'f64 * (qx * vy - qy * vx)
  # v' = v + qw * t + cross(q.xyz, t)
  [
    float32(vx + qw * tx + (qy * tz - qz * ty)),
    float32(vy + qw * ty + (qz * tx - qx * tz)),
    float32(vz + qw * tz + (qx * ty - qy * tx)),
  ]

func quatToAffine*[A, B](q: Quat): Affine[A, B] =
  ## Convert unit quaternion to column-indexed Affine[A, B] (`cols[col][row]`).
  let qx = float64(q.x); let qy = float64(q.y); let qz = float64(q.z); let qw = float64(q.w)
  let n = sqrt(qx * qx + qy * qy + qz * qz + qw * qw)
  let inv = if n > 1e-12'f64: 1.0'f64 / n else: 1.0'f64
  let x = qx * inv; let y = qy * inv; let z = qz * inv; let w = qw * inv
  let xx = x * x; let yy = y * y; let zz = z * z
  let xy = x * y; let xz = x * z; let yz = y * z
  let wx = w * x; let wy = w * y; let wz = w * z

  Affine[A, B](cols: [
    [float32(1.0 - 2.0 * (yy + zz)), float32(2.0 * (xy + wz)),       float32(2.0 * (xz - wy)),       0.0'f32],
    [float32(2.0 * (xy - wz)),       float32(1.0 - 2.0 * (xx + zz)), float32(2.0 * (yz + wx)),       0.0'f32],
    [float32(2.0 * (xz + wy)),       float32(2.0 * (yz - wx)),       float32(1.0 - 2.0 * (xx + yy)), 0.0'f32],
    [0.0'f32,                        0.0'f32,                        0.0'f32,                        1.0'f32],
  ])

func composeTrs*[A, B](t: Vec3, r: Quat, s: Vec3 = [1.0'f32, 1.0'f32, 1.0'f32]): Affine[A, B] =
  ## Build T * R * S in column-indexed layout (`cols[col][row]`).
  let rot = quatToAffine[A, B](r)
  Affine[A, B](cols: [
    [rot.cols[0][0] * s[0], rot.cols[0][1] * s[0], rot.cols[0][2] * s[0], 0.0'f32],
    [rot.cols[1][0] * s[1], rot.cols[1][1] * s[1], rot.cols[1][2] * s[1], 0.0'f32],
    [rot.cols[2][0] * s[2], rot.cols[2][1] * s[2], rot.cols[2][2] * s[2], 0.0'f32],
    [t[0],                  t[1],                  t[2],                  1.0'f32],
  ])

func slerp*(a, b: Quat, t: float64, extraSpins: int32 = 0): Quat =
  ## Shortest-arc spherical linear interpolation with explicit multi-turn `extraSpins`
  ## count (SPEC §13). Each extra spin adds one full 2*pi 3D revolution (= pi on S^3).
  var ax = float64(a.x); var ay = float64(a.y); var az = float64(a.z); var aw = float64(a.w)
  let aLen = sqrt(ax * ax + ay * ay + az * az + aw * aw)
  if aLen > 1e-12'f64:
    ax /= aLen; ay /= aLen; az /= aLen; aw /= aLen
  else:
    ax = 0.0; ay = 0.0; az = 0.0; aw = 1.0

  var bx = float64(b.x); var by = float64(b.y); var bz = float64(b.z); var bw = float64(b.w)
  let bLen = sqrt(bx * bx + by * by + bz * bz + bw * bw)
  if bLen > 1e-12'f64:
    bx /= bLen; by /= bLen; bz /= bLen; bw /= bLen
  else:
    bx = 0.0; by = 0.0; bz = 0.0; bw = 1.0

  var cosTheta = ax * bx + ay * by + az * bz + aw * bw
  if cosTheta < 0.0'f64:
    bx = -bx; by = -by; bz = -bz; bw = -bw
    cosTheta = -cosTheta

  cosTheta = clamp(cosTheta, -1.0'f64, 1.0'f64)
  let theta = arccos(cosTheta)

  if theta <= 1e-8'f64 and extraSpins == 0:
    let w0 = 1.0'f64 - t
    let w1 = t
    var rx = w0 * ax + w1 * bx
    var ry = w0 * ay + w1 * by
    var rz = w0 * az + w1 * bz
    var rw = w0 * aw + w1 * bw
    let rLen = sqrt(rx * rx + ry * ry + rz * rz + rw * rw)
    return Quat(
      x: float32(rx / rLen), y: float32(ry / rLen),
      z: float32(rz / rLen), w: float32(rw / rLen),
    )

  # Orthogonal unit quaternion `u` in the plane of `a` and `b`
  var ux = bx - cosTheta * ax
  var uy = by - cosTheta * ay
  var uz = bz - cosTheta * az
  var uw = bw - cosTheta * aw
  var uLen = sqrt(ux * ux + uy * uy + uz * uz + uw * uw)
  if uLen <= 1e-10'f64:
    # Identical endpoints with nonzero extraSpins -> spin cleanly about local +Y axis
    let spinY = quatMul(Quat(x: float32(ax), y: float32(ay), z: float32(az), w: float32(aw)),
                        Quat(x: 0.0'f32, y: 1.0'f32, z: 0.0'f32, w: 0.0'f32))
    ux = float64(spinY.x); uy = float64(spinY.y); uz = float64(spinY.z); uw = float64(spinY.w)
    uLen = sqrt(ux * ux + uy * uy + uz * uz + uw * uw)

  ux /= uLen; uy /= uLen; uz /= uLen; uw /= uLen
  let totalAngle = theta + float64(extraSpins) * PI
  let c = cos(t * totalAngle)
  let s = sin(t * totalAngle)
  let rx = c * ax + s * ux
  let ry = c * ay + s * uy
  let rz = c * az + s * uz
  let rw = c * aw + s * uw
  let rLen = sqrt(rx * rx + ry * ry + rz * rz + rw * rw)
  Quat(
    x: float32(rx / rLen),
    y: float32(ry / rLen),
    z: float32(rz / rLen),
    w: float32(rw / rLen),
  )

# ---------------------------------------------------------------------------
# Flat Parent-Index Rig Hierarchy, Sockets & World-Space Binding (SPEC §13)
# ---------------------------------------------------------------------------

proc validateRig*(rig: Rig): seq[Issue] =
  var seenNodes = initHashSet[string]()
  for i, n in rig.nodes:
    let nid = string(n.id)
    if nid.len == 0:
      result.add meshIssue("REF001", "Rig node " & $i & " has empty ID.", "Assign unique non-empty node IDs.")
      return
    if nid in seenNodes:
      result.add meshIssue("REF001", "Duplicate rig node ID '" & nid & "'.", "Rig node IDs must be unique.", subject = n.id)
      return
    seenNodes.incl nid
    if n.parent < -1 or n.parent >= int32(rig.nodes.len):
      result.add meshIssue(
        "BIND001",
        "Rig node '" & nid & "' has out-of-range parent index " & $n.parent & ".",
        "Set parent to -1 for root or a valid index in 0..<nodes.len.",
        subject = n.id,
      )
      return
    if n.parent == int32(i):
      result.add meshIssue(
        "BIND001",
        "Rig node '" & nid & "' cannot be its own parent.",
        "Break the self-parent cycle.",
        subject = n.id,
      )
      return
    let invRep = mathApi.inverse(n.localTransform)
    if mathApi.hasErrors(invRep):
      result.add meshIssue(
        "MATH001",
        "Rig node '" & nid & "' has invalid or singular localTransform.",
        "Use a finite invertible affine transform.",
        subject = n.id,
      )
      return

  # Cycle detection via parent walk (O(N) with 3-state color array)
  var state = newSeq[uint8](rig.nodes.len) # 0=unvisited, 1=visiting, 2=done
  for i in 0 ..< rig.nodes.len:
    if state[i] == 2'u8: continue
    var cur = int32(i)
    var trail: seq[int32] = @[]
    while cur >= 0 and state[cur] == 0'u8:
      state[cur] = 1'u8
      trail.add cur
      cur = rig.nodes[cur].parent
    if cur >= 0 and state[cur] == 1'u8:
      result.add meshIssue(
        "BIND001",
        "Cycle detected in rig hierarchy involving node '" & string(rig.nodes[cur].id) & "'.",
        "Ensure parent links form a forest (DAG without cycles).",
        subject = rig.nodes[cur].id,
      )
      return
    for idx in trail:
      state[idx] = 2'u8

  var seenSockets = initHashSet[string]()
  for si, sock in rig.sockets:
    let sname = string(sock.name)
    if sname.len == 0:
      result.add meshIssue("REF001", "Socket " & $si & " has empty name.", "Assign unique non-empty socket names.")
      return
    if sname in seenSockets:
      result.add meshIssue("REF001", "Duplicate socket name '" & sname & "'.", "Socket names must be unique.", subject = sock.name)
      return
    seenSockets.incl sname
    if sock.nodeIndex < 0 or sock.nodeIndex >= int32(rig.nodes.len):
      result.add meshIssue(
        "REF001",
        "Socket '" & sname & "' references invalid node index " & $sock.nodeIndex & ".",
        "Attach socket to an existing rig node index.",
        subject = sock.name,
      )
      return
    if mathApi.hasErrors(mathApi.inverse(sock.localOffset)):
      result.add meshIssue(
        "MATH001",
        "Socket '" & sname & "' has invalid or singular localOffset.",
        "Use a finite invertible affine offset.",
        subject = sock.name,
      )
      return

proc evalRigWorld*(rig: Rig): Report[seq[Affine[Local, World]]] =
  ## Evaluate world transforms for all nodes in a validated flat-index Rig.
  let issues = validateRig(rig)
  if issues.len > 0:
    return Report[seq[Affine[Local, World]]](issues: issues)

  let n = rig.nodes.len
  var worldXfs = newSeq[Affine[Local, World]](n)
  var computed = newSeq[bool](n)

  proc evalOne(idx: int32) =
    if computed[idx]: return
    let node = rig.nodes[idx]
    let locAsWorld = Affine[Local, World](cols: node.localTransform.cols)
    if node.parent < 0:
      worldXfs[idx] = locAsWorld
    else:
      evalOne(node.parent)
      worldXfs[idx] = mathApi.compose(worldXfs[node.parent], node.localTransform)
    computed[idx] = true

  for i in 0 ..< n:
    evalOne(int32(i))

  mathApi.okReport(worldXfs)

proc captureWorldBinding*(
    parentWorld, childWorld: Affine[Local, World]
): Report[Affine[Local, Local]] =
  ## Bind child in world space by computing `inverse(parentWorld) * childWorld` (SPEC §13).
  let invParent = mathApi.inverse(parentWorld)
  if mathApi.hasErrors(invParent):
    return Report[Affine[Local, Local]](issues: invParent.issues)
  let rel = mathApi.compose(invParent.value, childWorld)
  mathApi.okReport(rel)

proc evalSocketWorld*(
    rig: Rig,
    worldTransforms: seq[Affine[Local, World]],
    socketName: Id
): Report[Affine[Local, World]] =
  if worldTransforms.len != rig.nodes.len:
    return mathApi.failReport[Affine[Local, World]](meshIssue(
      "MATH001",
      "worldTransforms length mismatch vs rig.nodes.",
      "Pass the result of evalRigWorld(rig).",
      subject = socketName,
    ))
  for sock in rig.sockets:
    if string(sock.name) == string(socketName):
      let parentW = worldTransforms[sock.nodeIndex]
      return mathApi.okReport(mathApi.compose(parentW, sock.localOffset))
  mathApi.failReport[Affine[Local, World]](meshIssue(
    "REF001",
    "Unknown socket '" & string(socketName) & "'.",
    "Check socket name against rig.sockets.",
    subject = socketName,
  ))

# ---------------------------------------------------------------------------
# Analytic Two-Link Inverse Kinematics with Pole Vector & Joint Limits (SPEC §13)
# ---------------------------------------------------------------------------

proc solveTwoLinkIk*(
    root, target, pole: Vec3,
    len1, len2: float64,
    minElbowRad: float64 = 0.0'f64,
    maxElbowRad: float64 = PI
): Report[IkResult] =
  ## Analytic two-link IK solver:
  ## - `elbowAngleRad` is the bend angle away from straight extension:
  ##   0.0 = fully straight (`len1 + len2`), PI = fully folded (`|len1 - len2|`).
  ## - Handles reachable goals, full extension, unreachable targets (clamped with
  ##   exact residual distance & angle), collinear pole / coincident root singularities,
  ##   and elbow joint limits `[minElbowRad, maxElbowRad]`.
  if not mathApi.isFinite(root) or not mathApi.isFinite(target) or not mathApi.isFinite(pole):
    return mathApi.failReport[IkResult](mathApi.mathIssue(
      "solveTwoLinkIk failed: root, target, or pole contains nonfinite coordinates.",
      "Supply finite 3D coordinates for root, target, and pole.",
    ))
  if not mathApi.isFinite(len1) or not mathApi.isFinite(len2) or len1 <= 1e-9'f64 or len2 <= 1e-9'f64:
    return mathApi.failReport[IkResult](mathApi.mathIssue(
      "solveTwoLinkIk failed: link lengths must be finite and strictly positive.",
      "Provide len1 > 0 and len2 > 0 in metres.",
    ))
  if not mathApi.isFinite(minElbowRad) or not mathApi.isFinite(maxElbowRad) or
     minElbowRad < -1e-9'f64 or maxElbowRad > PI + 1e-9'f64 or minElbowRad > maxElbowRad + 1e-9'f64:
    return mathApi.failReport[IkResult](mathApi.mathIssue(
      "solveTwoLinkIk failed: invalid elbow joint limits [" & $minElbowRad & ", " & $maxElbowRad & "].",
      "Ensure 0 <= minElbowRad <= maxElbowRad <= PI.",
    ))

  let loLim = clamp(minElbowRad, 0.0'f64, PI)
  let hiLim = clamp(maxElbowRad, loLim, PI)

  let rx = float64(root[0]); let ry = float64(root[1]); let rz = float64(root[2])
  let tx = float64(target[0]) - rx
  let ty = float64(target[1]) - ry
  let tz = float64(target[2]) - rz
  let dist = sqrt(tx * tx + ty * ty + tz * tz)

  var poleFallback = false
  var dirX, dirY, dirZ: float64
  if dist > 1e-9'f64:
    dirX = tx / dist; dirY = ty / dist; dirZ = tz / dist
  else:
    # Singularity: target coincides with root
    poleFallback = true
    let px = float64(pole[0]) - rx
    let py = float64(pole[1]) - ry
    let pz = float64(pole[2]) - rz
    let pLen = sqrt(px * px + py * py + pz * pz)
    if pLen > 1e-9'f64:
      dirX = px / pLen; dirY = py / pLen; dirZ = pz / pLen
    else:
      dirX = 1.0'f64; dirY = 0.0'f64; dirZ = 0.0'f64

  # Plane normal / pole direction perpendicular to dir
  let pvX = float64(pole[0]) - rx
  let pvY = float64(pole[1]) - ry
  let pvZ = float64(pole[2]) - rz
  let pDot = pvX * dirX + pvY * dirY + pvZ * dirZ
  var upX = pvX - pDot * dirX
  var upY = pvY - pDot * dirY
  var upZ = pvZ - pDot * dirZ
  var upLen = sqrt(upX * upX + upY * upY + upZ * upZ)
  if upLen <= 1e-9'f64:
    # Singularity: pole is collinear with root->target
    poleFallback = true
    let refX = if abs(dirY) < 0.9'f64: 0.0'f64 else: 1.0'f64
    let refY = if abs(dirY) < 0.9'f64: 1.0'f64 else: 0.0'f64
    let refZ = 0.0'f64
    # side = cross(dir, ref)
    let sx = dirY * refZ - dirZ * refY
    let sy = dirZ * refX - dirX * refZ
    let sz = dirX * refY - dirY * refX
    # up = cross(side, dir)
    upX = sy * dirZ - sz * dirY
    upY = sz * dirX - sx * dirZ
    upZ = sx * dirY - sy * dirX
    upLen = sqrt(upX * upX + upY * upY + upZ * upZ)
  upX /= upLen; upY /= upLen; upZ /= upLen

  let physMax = len1 + len2
  let physMin = abs(len1 - len2)
  # Distance achievable at joint limits: d^2 = l1^2 + l2^2 + 2*l1*l2*cos(bendRad)
  let limMax = sqrt(max(0.0'f64, len1 * len1 + len2 * len2 + 2.0'f64 * len1 * len2 * cos(loLim)))
  let limMin = sqrt(max(0.0'f64, len1 * len1 + len2 * len2 + 2.0'f64 * len1 * len2 * cos(hiLim)))

  var status = ikReached
  var dEff = dist
  if dist > physMax + 1e-9'f64:
    status = if limMax < physMax - 1e-9'f64: ikJointLimitClamped else: ikClampedMaxReach
    dEff = limMax
  elif dist < physMin - 1e-9'f64:
    status = if limMin > physMin + 1e-9'f64: ikJointLimitClamped else: ikClampedMinReach
    dEff = limMin
  elif dist > limMax + 1e-9'f64:
    status = ikJointLimitClamped
    dEff = limMax
  elif dist < limMin - 1e-9'f64:
    status = ikJointLimitClamped
    dEff = limMin

  var cosAlpha = 1.0'f64
  if dEff > 1e-12'f64:
    cosAlpha = clamp((len1 * len1 + dEff * dEff - len2 * len2) / (2.0'f64 * len1 * dEff), -1.0'f64, 1.0'f64)
  let sinAlpha = sqrt(max(0.0'f64, 1.0'f64 - cosAlpha * cosAlpha))

  let ex = rx + len1 * (cosAlpha * dirX + sinAlpha * upX)
  let ey = ry + len1 * (cosAlpha * dirY + sinAlpha * upY)
  let ez = rz + len1 * (cosAlpha * dirZ + sinAlpha * upZ)

  let endX = rx + dEff * dirX
  let endY = ry + dEff * dirY
  let endZ = rz + dEff * dirZ

  # Compute exact elbow bend angle between upper link and forearm link
  let u1x = (ex - rx) / len1
  let u1y = (ey - ry) / len1
  let u1z = (ez - rz) / len1
  let u2x = (endX - ex) / len2
  let u2y = (endY - ey) / len2
  let u2z = (endZ - ez) / len2
  let bendAngle = arccos(clamp(u1x * u2x + u1y * u2y + u1z * u2z, -1.0'f64, 1.0'f64))

  # Residual distance and angle
  let resX = endX - float64(target[0])
  let resY = endY - float64(target[1])
  let resZ = endZ - float64(target[2])
  let resDist = sqrt(resX * resX + resY * resY + resZ * resZ)

  var resAngle = 0.0'f64
  if dist > 1e-9'f64 and dEff > 1e-9'f64:
    let eDirX = (endX - rx) / dEff
    let eDirY = (endY - ry) / dEff
    let eDirZ = (endZ - rz) / dEff
    resAngle = arccos(clamp(eDirX * dirX + eDirY * dirY + eDirZ * dirZ, -1.0'f64, 1.0'f64))

  # Orthonormal shoulder frame: +X along upper link (root -> elbow), +Y in bend plane, +Z = cross(X, Y)
  let bx = u1x; let by = u1y; let bz = u1z
  # Plane normal Z = cross(dir, up)
  let zx = dirY * upZ - dirZ * upY
  let zy = dirZ * upX - dirX * upZ
  let zz = dirX * upY - dirY * upX
  # Y = cross(Z, X)
  let yx = zy * bz - zz * by
  let yy = zz * bx - zx * bz
  let yz = zx * by - zy * bx

  let shoulderXf = Affine[Local, World](cols: [
    [float32(bx), float32(by), float32(bz), 0.0'f32],
    [float32(yx), float32(yy), float32(yz), 0.0'f32],
    [float32(zx), float32(zy), float32(zz), 0.0'f32],
    [root[0],     root[1],     root[2],     1.0'f32],
  ])

  mathApi.okReport(IkResult(
    status: status,
    rootPos: root,
    elbowPos: [float32(ex), float32(ey), float32(ez)],
    endPos: [float32(endX), float32(endY), float32(endZ)],
    shoulderTransform: shoulderXf,
    elbowAngleRad: bendAngle,
    residualDistM: resDist,
    residualAngleRad: resAngle,
    poleFallbackUsed: poleFallback,
  ))
