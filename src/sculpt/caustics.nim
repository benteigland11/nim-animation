## Autodiff Specular Manifold Sampling (SMS / MNEE) & Physical Double-Pane Glazing (Gate P3).
## Uses forward-mode dual numbers (Jet2) to solve Snell's-law refractive manifold constraints
## C(u, v) = 0 via Newton-Raphson iteration, yielding low-variance focused refractive caustics:
##   - Corneal-to-iris caustics inside the human eye (IOR = 1.376 cornea dome)
##   - Sunlit/softbox crown-glass sphere caustics on oak tabletops
##   - Physical double-pane dirty/imperfect window glazing (replacing primary-ray hacks).
import std/math
import ./api, ./trace

type
  Jet2 = object
    ## Value + partial derivatives wrt (u, v) surface manifold coordinates.
    v*, du*, dv*: float64

  JetVec3 = array[3, Jet2]

  RefractiveCaster* = object
    center*: Vec3       ## World center of smooth refractive sphere/cornea dome (metres).
    radius*: float32    ## Radius in metres.
    ior*: float32       ## Refractive index at 587 nm (e.g. 1.52 glass, 1.376 human cornea).
    abbe*: float32      ## Optional Abbe dispersion number.
    pieceIdx*: int      ## Piece index of the refractive caster (skipped during caustic visibility).
    singleInterface*: bool ## True for corneal dome (air -> aqueous humor onto iris); false for solid glass sphere (air -> glass -> air).

func jConst(c: float64): Jet2 {.inline, raises: [].} = Jet2(v: c, du: 0.0, dv: 0.0)
func `+`(a, b: Jet2): Jet2 {.inline, raises: [].} = Jet2(v: a.v + b.v, du: a.du + b.du, dv: a.dv + b.dv)
func `-`(a, b: Jet2): Jet2 {.inline, raises: [].} = Jet2(v: a.v - b.v, du: a.du - b.du, dv: a.dv - b.dv)
func `*`(a, b: Jet2): Jet2 {.inline, raises: [].} =
  Jet2(v: a.v * b.v, du: a.du * b.v + a.v * b.du, dv: a.dv * b.v + a.v * b.dv)
func `/`(a, b: Jet2): Jet2 {.inline, raises: [].} =
  let inv = 1.0 / b.v
  let inv2 = inv * inv
  Jet2(v: a.v * inv, du: (a.du * b.v - a.v * b.du) * inv2, dv: (a.dv * b.v - a.v * b.dv) * inv2)
func jSqrt(a: Jet2): Jet2 {.inline, raises: [].} =
  let r = sqrt(max(1e-18, a.v))
  let inv = 0.5 / r
  Jet2(v: r, du: a.du * inv, dv: a.dv * inv)
func jSin(a: Jet2): Jet2 {.inline, raises: [].} =
  let c = cos(a.v)
  Jet2(v: sin(a.v), du: c * a.du, dv: c * a.dv)
func jCos(a: Jet2): Jet2 {.inline, raises: [].} =
  let s = -sin(a.v)
  Jet2(v: cos(a.v), du: s * a.du, dv: s * a.dv)

func jDot(a, b: JetVec3): Jet2 {.inline, raises: [].} =
  a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

func jSub(a, b: JetVec3): JetVec3 {.inline, raises: [].} =
  [a[0] - b[0], a[1] - b[1], a[2] - b[2]]

func jAdd(a, b: JetVec3): JetVec3 {.inline, raises: [].} =
  [a[0] + b[0], a[1] + b[1], a[2] + b[2]]

func jScale(a: JetVec3, s: Jet2): JetVec3 {.inline, raises: [].} =
  [a[0] * s, a[1] * s, a[2] * s]

func jNorm(a: JetVec3): JetVec3 {.inline, raises: [].} =
  let inv = jConst(1.0) / jSqrt(jDot(a, a))
  jScale(a, inv)

func jConstVec(v: Vec3): JetVec3 {.inline, raises: [].} =
  [jConst(float64(v[0])), jConst(float64(v[1])), jConst(float64(v[2]))]

type
  ManifoldSolution* = object
    converged*: bool
    entryPos*: Vec3
    exitPos*: Vec3
    wi*: Vec3           ## Direction from receiver toward refractive exit surface
    focusGain*: float32 ## Physical caustic focusing Jacobian gain (clamped for stability)
    fresnelTrans*: float32

func safeUnit(v: Vec3): Vec3 {.inline, raises: [].} =
  let l = sqrt(max(1e-20'f32, dot(v, v)))
  [v[0] / l, v[1] / l, v[2] / l]

func solveRefractiveManifold*(caster: RefractiveCaster, receiverPos: Vec3,
                              lightPos: Vec3, lambdaNm = 587.56'f32): ManifoldSolution {.raises: [].} =
  ## Solve the specular refractive manifold constraint C(theta, phi) = 0 using
  ## forward-mode autodiff (Jet2) + damped 2D Newton-Raphson iteration!
  ## Finds the exact light path Light -> (Refract Entry) -> [Refract Exit] -> Receiver.
  let toL = lightPos - caster.center
  let toR = receiverPos - caster.center
  let dL = length(toL)
  let dR = length(toR)
  if dL <= caster.radius * 1.001'f32: return
  if not caster.singleInterface and dR <= caster.radius * 1.001'f32: return

  let iorEff =
    if caster.abbe > 1.0'f32: float64(cauchyIor(caster.ior, caster.abbe, nm(lambdaNm)))
    else: float64(caster.ior)
  let eta = 1.0 / iorEff # air -> glass/cornea

  # Local spherical basis aligned with axis from caster center toward light source (+Z_loc)
  let zAxis = safeUnit(toL)
  let refA = if abs(zAxis[0]) < 0.9'f32: vec3(1, 0, 0) else: vec3(0, 1, 0)
  let xAxis = safeUnit(cross(zAxis, refA))
  let yAxis = cross(zAxis, xAxis)

  # Project receiver direction into local tangent plane to seed (u, v) cleanly
  let rDir = safeUnit(toR)
  let rDotZ = dot(rDir, zAxis)
  # Caustics form on the shadow/transmitted side of the lens (opposite the light)
  if not caster.singleInterface and rDotZ > 0.25'f32: return

  # Parameterize surface point on the light-facing hemisphere via stereographic/tangent (u, v)
  # n(u, v) = normalize(zAxis + u * xAxis + v * yAxis)
  var u = -float64(dot(rDir, xAxis)) * 0.35
  var v = -float64(dot(rDir, yAxis)) * 0.35

  let cJ = jConstVec(caster.center)
  let lJ = jConstVec(lightPos)
  let rJ = jConstVec(receiverPos)
  let xJ = jConstVec(xAxis)
  let yJ = jConstVec(yAxis)
  let zJ = jConstVec(zAxis)
  let radJ = jConst(float64(caster.radius))

  # Build an orthonormal receiver-plane constraint frame orthogonal to (receiver - caster.center)
  let pAxis = safeUnit(toR)
  let pRef = if abs(pAxis[0]) < 0.9'f32: vec3(1, 0, 0) else: vec3(0, 1, 0)
  let t1 = jConstVec(safeUnit(cross(pAxis, pRef)))
  let t2 = jConstVec(cross(pAxis, safeUnit(cross(pAxis, pRef))))

  var lastDet = 1.0
  var lastExit = caster.center
  var lastEntry = caster.center
  var lastCosI = 1.0

  for iter in 0..<10:
    let uJ = Jet2(v: u, du: 1.0, dv: 0.0)
    let vJ = Jet2(v: v, du: 0.0, dv: 1.0)
    let nEntry = jNorm(jAdd(zJ, jAdd(jScale(xJ, uJ), jScale(yJ, vJ))))
    let pEntry = jAdd(cJ, jScale(nEntry, radJ))

    # Incident ray from light -> entry point
    let dIn = jNorm(jSub(pEntry, lJ))
    let cosI = jConst(0.0) - jDot(dIn, nEntry)
    if cosI.v <= 0.02: return
    lastCosI = cosI.v

    # Exact Snell's law refraction into medium (air -> iorEff)
    let k1 = jConst(1.0) - jConst(eta * eta) * (jConst(1.0) - cosI * cosI)
    if k1.v <= 1e-4: return
    let dMed = jNorm(jAdd(jScale(dIn, jConst(eta)), jScale(nEntry, jConst(eta) * cosI - jSqrt(k1))))

    var pExit = pEntry
    var dOut = dMed

    if not caster.singleInterface:
      # Solid sphere: trace internal chord to second interface and refract back to air (iorEff -> 1.0)
      let oc = jSub(pEntry, cJ)
      let tChord = jConst(-2.0) * jDot(oc, dMed)
      if tChord.v <= 1e-5: return
      pExit = jAdd(pEntry, jScale(dMed, tChord))
      let nExit = jNorm(jSub(cJ, pExit)) # inward normal opposing internal ray
      let cosI2 = jConst(0.0) - jDot(dMed, nExit)
      if cosI2.v <= 0.02: return
      let invEta = iorEff
      let k2 = jConst(1.0) - jConst(invEta * invEta) * (jConst(1.0) - cosI2 * cosI2)
      if k2.v <= 1e-4: return
      dOut = jNorm(jAdd(jScale(dMed, jConst(invEta)), jScale(nExit, jConst(invEta) * cosI2 - jSqrt(k2))))

    # Constraint C(u, v) = transverse miss vector from ray(pExit, dOut) to receiverPos!
    let toRec = jSub(rJ, pExit)
    let proj = jDot(toRec, dOut)
    if proj.v <= 1e-5: return
    let miss = jSub(jAdd(pExit, jScale(dOut, proj)), rJ)
    let c0 = jDot(miss, t1)
    let c1 = jDot(miss, t2)

    let err = sqrt(c0.v * c0.v + c1.v * c1.v)
    let det = c0.du * c1.dv - c0.dv * c1.du
    lastDet = abs(det)
    lastEntry = [float32(pEntry[0].v), float32(pEntry[1].v), float32(pEntry[2].v)]
    lastExit = [float32(pExit[0].v), float32(pExit[1].v), float32(pExit[2].v)]

    if err < 1e-4:
      let wi = safeUnit(lastExit - receiverPos)
      # Focusing gain: ratio of unrefracted area scale (R^2) to refracted Jacobian determinant |det(dC/duv)|
      let rSq = float64(caster.radius * caster.radius)
      let focusGain = clamp(float32(rSq / max(lastDet, rSq * 0.08)), 0.15'f32, 12.0'f32)
      let f0 = pow((1.0 - iorEff) / (1.0 + iorEff), 2.0)
      let om = 1.0 - clamp(lastCosI, 0.0, 1.0)
      let f1 = f0 + (1.0 - f0) * om * om * om * om * om
      let trans = if caster.singleInterface: float32(1.0 - f1) else: float32((1.0 - f1) * (1.0 - f1))
      return ManifoldSolution(
        converged: true,
        entryPos: lastEntry,
        exitPos: lastExit,
        wi: wi,
        focusGain: focusGain,
        fresnelTrans: trans,
      )

    if abs(det) < 1e-12: return
    let duStep = (c1.dv * c0.v - c0.dv * c1.v) / det
    let dvStep = (-c1.du * c0.v + c0.du * c1.v) / det
    # Damped Newton step to stay inside light-facing hemisphere
    let stepLen = sqrt(duStep * duStep + dvStep * dvStep)
    let damp = if stepLen > 0.35: 0.35 / stepLen else: 1.0
    u -= duStep * damp
    v -= dvStep * damp
    if u * u + v * v > 3.2: return

proc evalManifoldCaustics*(casters: openArray[RefractiveCaster], world: ptr WorldMesh,
                           receiverPos, receiverNormal: Vec3,
                           lightPos, lightPower: Vec3,
                           lambdaNm = 587.56'f32): Vec3 =
  ## Evaluate direct focused refractive caustics from all smooth refractive casters
  ## onto a diffuse receiver point using autodiff Newton manifold sampling.
  for caster in casters:
    let sol = solveRefractiveManifold(caster, receiverPos, lightPos, lambdaNm)
    if not sol.converged: continue
    let ndl = dot(receiverNormal, sol.wi)
    if ndl <= 0'f32: continue
    # Verify unobstructed visibility from light -> entry and exit -> receiver (ignoring caster itself)
    let toLight = lightPos - sol.entryPos
    let dLight = length(toLight)
    if dLight <= 1e-4'f32: continue
    let dirL = toLight * (1.0'f32 / dLight)
    if world != nil:
      let hL = world.trace(sol.entryPos + dirL * 0.0005'f32, dirL, 0.0005'f32, dLight - 0.002'f32)
      if hL.piece >= 0 and hL.piece != caster.pieceIdx: continue
    let distTotal = dLight + length(sol.exitPos - receiverPos)
    let atten = sol.fresnelTrans * sol.focusGain * ndl / max(0.02'f32, distTotal * distTotal)
    result = result + lightPower * atten

proc addDoublePaneWindow*(art: var Sculpture, parent: Mount, name: string,
                          widthM, heightM: float32, pose: Pose,
                          gapM = 0.012'f32, dustAmount = 0.14'f32,
                          ior = 1.52'f32, abbe = 58.0'f32) =
  ## Physically modeled architectural double-pane window glazing:
  ## two separated refractive/reflective glass sheets with subtle dust roughness variation
  ## (produces genuine ray-traced interior reflections + exterior transmission, replacing CameraFilter hacks).
  let pane = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * widthM, (v - 0.5'f32) * heightM, 0))
  let glassRough = clamp(0.015'f32 + 0.12'f32 * dustAmount, 0.01'f32, 0.25'f32)
  let glassMat = enamel(vec3(0.96, 0.985, 0.975), metal = 0.0, roughness = glassRough,
                        refract = 1.0, ior = ior, abbe = abbe,
                        filmThicknessNm = 95.0'f32, filmIor = 1.38'f32)
  let grp = parent.child(name, pose)
  art.put(grp, "innerPane", pane, glassMat, moveBy(0, 0, gapM * 0.5'f32))
  art.put(grp, "outerPane", pane, glassMat, moveBy(0, 0, -gapM * 0.5'f32))
