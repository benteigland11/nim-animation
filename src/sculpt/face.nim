## Parametric human head, coupled eye-orbit, and expression engine.
## Provides:
## - Anatomically proportioned watertight head/neck/ear/bust SDF (`HeadState`, `buildHeadMesh`)
##   with automatic per-vertex 3-channel facial zone maps in `mesh.varying`:
##   `[0]=vascularFlush, [1]=sebumOiliness, [2]=vermilionLipMask`
## - Zero-tweak mathematically coupled eyeball assembly (`addEyeUnit`: open-aperture
##   sclera + recessed fibrous iris + pupil + converging IOR=1.376 cornea + eyelashes)
## - Coordinated director (`directHead`) coupling gaze lead, head turn, eyelid pitch
##   follow-through, physiological blink, breath, and facial expression.
import std/math
import ./facialfit, ./reflex, ./api, ./surface, ./subdiv, ./anatomy, ./groom
export api, subdiv, groom, reflex

facs pub HeadFacs:
  unit au1_innerBrow = 0.0..1.0
  unit au2_outerBrow = 0.0..1.0
  unit au4_browLower = 0.0..1.0
  unit au6_cheekRaiser = 0.0..1.0
  unit au12_lipCornerPull = 0.0..1.0
  unit au25_lipsPart = 0.0..1.0
  unit au45_blink = 0.0..1.0
  unit gazeLidTrack = -1.0..1.0

type
  HeadState* = object
    headYawDeg*, headPitchDeg*, headRollDeg*: float32
    gazeYawDeg*, gazePitchDeg*: float32
    blink*: float32        ## 0 = open, 1 = closed
    smile*: float32        ## 0 = neutral, 1 = warm closed smile
    browLift*: float32     ## -1 = furrow, 0 = neutral, +1 = raised
    breathPhase*: float32  ## 0..1 subtle chest/head rise
    asymmetry*: float32    ## Subtle biological left-right variation (default 1.0)
  HeadMetrics* = object
    headCenter*: Vec3
    leftEye*, rightEye*: Vec3
    globeR*: float32

const DefaultHeadMetrics* = HeadMetrics(
  headCenter: [0'f32, 0.006'f32, -0.008'f32],
  leftEye: [-0.0295'f32, 0.005'f32, 0.0608'f32],
  rightEye: [0.0295'f32, 0.005'f32, 0.0608'f32],
  globeR: 0.0124'f32,
)

func directHead*(gazeYawDeg = 0'f32, gazePitchDeg = 0'f32, time = 0'f32,
                 smile = 0.22'f32, browLift = 0.08'f32,
                 headFollow = 0.45'f32, blinkPeriod = 3.8'f32): HeadState =
  ## Coordinate head turn, eye lead, physiological blink, breath, and expression.
  let b = breath(time, 0.22'f32)
  let bl = blink(time, blinkPeriod, 0.65'f32)
  let hy = clamp(gazeYawDeg * headFollow, -42'f32, 42'f32)
  let hp = clamp(gazePitchDeg * headFollow + (b - 0.5'f32) * 1.4'f32, -25'f32, 25'f32)
  let hr = clamp(-gazeYawDeg * 0.12'f32 + sin(time * 0.55'f32) * 1.2'f32, -15'f32, 15'f32)
  # Eyes carry the residual gaze relative to the turned head.
  HeadState(
    headYawDeg: hy,
    headPitchDeg: hp,
    headRollDeg: hr,
    gazeYawDeg: clamp(gazeYawDeg - hy, -32'f32, 32'f32),
    gazePitchDeg: clamp(gazePitchDeg - hp, -22'f32, 22'f32),
    blink: bl,
    smile: clamp(smile, 0'f32, 1'f32),
    browLift: clamp(browLift, -1'f32, 1'f32),
    breathPhase: b,
    asymmetry: 1.0'f32,
  )

# ---------------------------------------------------------------------------
# Fast SDF building blocks for cranial & facial landmarks
# ---------------------------------------------------------------------------
func sdSphere(p, c: Vec3, r: float32): float32 {.inline, raises: [].} =
  length(p - c) - r

func sdEllip(p, c, r: Vec3): float32 {.inline, raises: [].} =
  let q = p - c
  let rx = max(r[0], 1e-5'f32); let ry = max(r[1], 1e-5'f32); let rz = max(r[2], 1e-5'f32)
  let q0 = [q[0] / rx, q[1] / ry, q[2] / rz]
  let k0 = length(q0)
  if k0 < 1e-7'f32: return -min(rx, min(ry, rz))
  let q1 = [q[0] / (rx * rx), q[1] / (ry * ry), q[2] / (rz * rz)]
  k0 * (k0 - 1'f32) / max(length(q1), 1e-7'f32)

func sdCap(p, a, b: Vec3, r1, r2: float32): float32 {.inline, raises: [].} =
  let ba = b - a
  let l2 = dot(ba, ba)
  if l2 < 1e-12'f32: return length(p - a) - max(r1, r2)
  let t = clamp(dot(p - a, ba) / l2, 0'f32, 1'f32)
  length(p - (a + ba * t)) - lerp(r1, r2, t)

func sminF(a, b, k: float32): float32 {.inline, raises: [].} =
  let h = clamp(0.5'f32 + 0.5'f32 * (a - b) / max(k, 1e-5'f32), 0'f32, 1'f32)
  a + (b - a) * h - k * h * (1'f32 - h)

func smaxF(a, b, k: float32): float32 {.inline, raises: [].} =
  -sminF(-a, -b, k)

func evalHeadAnatomy*(p: Vec3, state: HeadState, m = DefaultHeadMetrics): tuple[d: float32, zone: Vec3] {.raises: [].} =
  ## Watertight, anatomically proportioned human head, ears, neck, and upper bust SDF.
  ## Returns signed distance `d` (metres, negative inside) and facial zone `varying`:
  ## `[0]=vascularFlush, [1]=sebumOiliness, [2]=vermilionLipMask`.
  let asym = state.asymmetry
  let q = [p[0], p[1] + asym * 0.0004'f32 * sin(p[0] * 14'f32), p[2]]
  let sx = abs(q[0])
  let sp = [sx, q[1], q[2]]

  # 1. Classical human cranial proportions matching the anthropometric subdiv skull (crown y=+0.119)
  let cranium = sdEllip(q, vec3(0, 0.028, -0.014), vec3(0.075, 0.094, 0.099))
  let forehead = sdEllip(q, vec3(0, 0.044, 0.018), vec3(0.071, 0.058, 0.068))
  let midFace = sdEllip(q, vec3(0, -0.016, 0.018), vec3(0.065, 0.064, 0.064))
  let lowerFace = sdEllip(q, vec3(0, -0.062, 0.022), vec3(0.049, 0.046, 0.056))
  let jawLine = sdCap(sp, vec3(0.052, -0.044, -0.002), vec3(0.016, -0.098, 0.056), 0.020, 0.015)
  let chin = sdEllip(q, vec3(0, -0.096, 0.064), vec3(0.019, 0.015, 0.015))
  var d = sminF(cranium, forehead, 0.028)
  d = sminF(d, midFace, 0.028)
  d = sminF(d, lowerFace, 0.026)
  d = sminF(d, jawLine, 0.024)
  d = sminF(d, chin, 0.020)

  # 2. Gentle malar cheek fullness (soft natural transition, never bulbous)
  let cheekLift = state.smile * 0.003'f32
  let malar = sdEllip(sp, vec3(0.038, -0.020 + cheekLift, 0.060), vec3(0.026, 0.020, 0.020))
  d = sminF(d, malar, 0.026)

  # 3. Subtle anatomical brow arch (smooth forehead transition)
  let browY = 0.024'f32 + state.browLift * 0.0028'f32
  let browArch = sdCap(sp, vec3(0.010, browY - 0.001, 0.075), vec3(0.044, browY + 0.002, 0.068), 0.008, 0.007)
  d = sminF(d, browArch, 0.016)

  # 4. Recessed orbital sockets + wide almond upper/lower eyelids hugging the eyeball!
  let eyeC = vec3(abs(m.rightEye[0]), m.rightEye[1], m.rightEye[2])
  let orbitCarve = sdEllip(sp, eyeC + vec3(0.001, 0.001, 0.008), vec3(0.0172, 0.0108, 0.015))
  d = smaxF(d, -orbitCarve, 0.0060)

  # Upper eyelid naturally rests over the top ~22% of the iris; lower lid touches bottom edge.
  let gazeLidShift = clamp(state.gazePitchDeg * 0.00010'f32, -0.0018'f32, 0.0018'f32)
  let openUpper = lerp(0.0044'f32, -0.0004'f32, state.blink)
  let openLower = lerp(-0.0048'f32, -0.0008'f32, state.blink)
  # Wide almond eyelid hoods wrapping around the 12mm globe (+Z)
  let uLidA = eyeC + vec3(-0.0152, openUpper - 0.0038 + gazeLidShift, 0.0045)
  let uLidM = eyeC + vec3(0.0005,  openUpper + 0.0034 + gazeLidShift, 0.0114)
  let uLidB = eyeC + vec3(0.0155,  openUpper - 0.0028 + gazeLidShift, 0.0038)
  let upperLid = sminF(sdCap(sp, uLidA, uLidM, 0.0032, 0.0040),
                       sdCap(sp, uLidM, uLidB, 0.0040, 0.0030), 0.0035)

  let lLidA = eyeC + vec3(-0.0148, openLower + 0.0030 + gazeLidShift * 0.4, 0.0042)
  let lLidM = eyeC + vec3(0.0000,  openLower - 0.0024 + gazeLidShift * 0.4, 0.0108)
  let lLidB = eyeC + vec3(0.0150,  openLower + 0.0028 + gazeLidShift * 0.4, 0.0036)
  let lowerLid = sminF(sdCap(sp, lLidA, lLidM, 0.0028, 0.0034),
                       sdCap(sp, lLidM, lLidB, 0.0034, 0.0026), 0.0035)

  # Smoothly cut eyeball clearance so lids hug the cornea/sclera cleanly.
  let eyeClearance = sdSphere(sp, eyeC, m.globeR + 0.0005'f32)
  let lids = smaxF(min(upperLid, lowerLid), -eyeClearance, 0.0012)
  d = sminF(d, lids, 0.0048)

  # 5. Refined anatomical nose: slender bridge, soft tip lobule, alae, subtle nostrils
  let noseBridge = sdCap(q, vec3(0, 0.008, 0.075), vec3(0, -0.027, 0.095), 0.0072, 0.0068)
  let noseTip = sdEllip(q, vec3(0, -0.030, 0.096), vec3(0.0095, 0.0082, 0.0098))
  let noseWing = sdEllip(sp, vec3(0.0108, -0.032, 0.086), vec3(0.0062, 0.0052, 0.0072))
  let nose = sminF(sminF(noseBridge, noseTip, 0.0065), noseWing, 0.0050)
  d = sminF(d, nose, 0.0085)
  let nostrilCarve = sdEllip(sp, vec3(0.0065, -0.0365, 0.088), vec3(0.0030, 0.0025, 0.0042))
  d = smaxF(d, -nostrilCarve, 0.0020)

  # 6. Soft philtrum, natural lips, and gentle closed mouth contour
  let philtrum = sdCap(q, vec3(0, -0.039, 0.085), vec3(0, -0.052, 0.085), 0.0028, 0.0028)
  d = smaxF(d, -philtrum, 0.0040)
  let cornerLift = state.smile * 0.0038'f32
  let cornerW = 0.0225'f32 + state.smile * 0.0028'f32
  let upperLip = sdCap(sp, vec3(0.0042, -0.0555, 0.0845),
                           vec3(cornerW, -0.0592 + cornerLift, 0.0755), 0.0045, 0.0026)
  let lowerLip = sdCap(sp, vec3(0.0028, -0.0638, 0.0835),
                           vec3(cornerW * 0.95'f32, -0.0602 + cornerLift, 0.0750), 0.0052, 0.0026)
  let mouthSeam = sdCap(sp, vec3(0, -0.0596, 0.088),
                            vec3(cornerW + 0.0015, -0.0596 + cornerLift, 0.076), 0.0010, 0.0008)
  let lipVol = sminF(upperLip, lowerLip, 0.0030)
  d = sminF(d, lipVol, 0.0060)
  d = smaxF(d, -mouthSeam, 0.0026)
  let chinCrease = sdCap(sp, vec3(0, -0.076, 0.085), vec3(0.014, -0.077, 0.079), 0.0020, 0.0018)
  d = smaxF(d, -chinCrease, 0.0110)

  # 7. Thin sculpted ears (helix + lobe + carved concha) for warm crimson backlit SSS
  let earBase = sdEllip(sp, vec3(0.077, -0.006, -0.012), vec3(0.0065, 0.027, 0.0155))
  let earLobe = sdEllip(sp, vec3(0.075, -0.028, -0.010), vec3(0.0058, 0.009, 0.0085))
  let concha = sdEllip(sp, vec3(0.081, -0.008, -0.008), vec3(0.0052, 0.0125, 0.009))
  let ear = smaxF(sminF(earBase, earLobe, 0.0065), -concha, 0.0035)
  d = sminF(d, ear, 0.0080)

  # 8. Graceful neck, subtle SCM contour, and upper shoulders/clavicles
  let neck = sdCap(q, vec3(0, -0.080, -0.015), vec3(0, -0.195, -0.005), 0.046, 0.052)
  let scm = sdCap(sp, vec3(0.048, -0.068, -0.018), vec3(0.015, -0.185, 0.040), 0.011, 0.013)
  let chest = sdEllip(q, vec3(0, -0.242, -0.006), vec3(0.168, 0.078, 0.088))
  let clavicle = sdCap(sp, vec3(0.018, -0.190, 0.046), vec3(0.122, -0.184, 0.014), 0.009, 0.011)
  let bust = sminF(sminF(neck, scm, 0.018), sminF(chest, clavicle, 0.020), 0.026)
  d = sminF(d, bust, 0.022)
  let baseCrop = -(q[1] + 0.228'f32)
  d = smaxF(d, baseCrop, 0.012)

  # 9. Automatic 3-channel anatomical facial zone map (`varying`)
  let lipMask = 1'f32 - smoothstep(0.0008'f32, 0.0042'f32, lipVol)
  let cheekProx = exp(-dot(sp - vec3(0.040, -0.020, 0.064), sp - vec3(0.040, -0.020, 0.064)) / 0.0012'f32)
  let noseProx = exp(-dot(q - vec3(0, -0.028, 0.092), q - vec3(0, -0.028, 0.092)) / 0.00055'f32)
  let earProx = exp(-dot(sp - vec3(0.077, -0.008, -0.012), sp - vec3(0.077, -0.008, -0.012)) / 0.00085'f32)
  let tZone = saturate(noseProx * 0.75'f32 +
                       exp(-dot(q - vec3(0, 0.046, 0.074), q - vec3(0, 0.046, 0.074)) / 0.0018'f32) * 0.55'f32 +
                       lipMask * 0.75'f32)
  let flush = saturate(0.18'f32 + 0.36'f32 * cheekProx + 0.30'f32 * noseProx + 0.42'f32 * earProx + 0.55'f32 * lipMask)
  (d, [flush, tZone, lipMask])

proc headCollider*(state: HeadState, m = DefaultHeadMetrics): ColliderSdf =
  ## Return a ColliderSdf closure so the hair/brow groom engine collides cleanly against the head.
  result = proc(p: Vec3): float32 =
    evalHeadAnatomy(p, state, m).d

proc buildHeadMesh*(state: HeadState, m = DefaultHeadMetrics, cells = 84): Mesh =
  ## Extract a watertight, smooth-normal portrait head & bust mesh with per-vertex
  ## facial zone maps in `mesh.varying`.
  if cells notin 16..128:
    raise newException(ValueError, "Expected 16..128 cells per axis for head mesh")
  # Tight anatomical bounds around head, neck, and upper clavicles for high facial resolution.
  let lo = vec3(-0.158'f32, -0.238'f32, -0.115'f32)
  let hi = vec3(0.158'f32, 0.132'f32, 0.116'f32)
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
        vals[x + n * (y + n * z)] = evalHeadAnatomy([px, py, pz], state, m).d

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
        # Broad samples for the first two steps. Refine only the residuals
        # near thin features where that stencil can span both eyelids.
        for stepIndex in 0..<5:
          let delta = if stepIndex < 2: eps else: eps * 0.125'f32
          let d0 = evalHeadAnatomy(center, state, m).d
          if stepIndex >= 2 and abs(d0) < 1e-5'f32: break
          let gx0 = evalHeadAnatomy(center + vec3(delta, 0, 0), state, m).d -
                    evalHeadAnatomy(center - vec3(delta, 0, 0), state, m).d
          let gy0 = evalHeadAnatomy(center + vec3(0, delta, 0), state, m).d -
                    evalHeadAnatomy(center - vec3(0, delta, 0), state, m).d
          let gz0 = evalHeadAnatomy(center + vec3(0, 0, delta), state, m).d -
                    evalHeadAnatomy(center - vec3(0, 0, delta), state, m).d
          let g0 = [gx0, gy0, gz0]
          let g0Len = length(g0)
          if g0Len > 1e-12'f32:
            let stepClamp = clamp(d0, -eps * 1.5'f32, eps * 1.5'f32)
            center = center - g0 * (stepClamp / g0Len)
        let sample = evalHeadAnatomy(center, state, m)
        let gx = evalHeadAnatomy(center + vec3(eps, 0, 0), state, m).d -
                 evalHeadAnatomy(center - vec3(eps, 0, 0), state, m).d
        let gy = evalHeadAnatomy(center + vec3(0, eps, 0), state, m).d -
                 evalHeadAnatomy(center - vec3(0, eps, 0), state, m).d
        let gz = evalHeadAnatomy(center + vec3(0, 0, eps), state, m).d -
                 evalHeadAnatomy(center - vec3(0, 0, eps), state, m).d
        let g = [gx, gy, gz]
        let gLen = length(g)
        let nrm = if gLen > 1e-12'f32: g * (1'f32 / gLen) else: vec3(0, 1, 0)
        result.vertices.add Point[Local](center)
        result.normals.add Normal[Local](nrm)
        result.uv.add [(center[0] - lo[0]) / size[0], (center[1] - lo[1]) / size[1]]
        result.varying.add sample.zone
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
    raise newException(ValueError, "No head mesh resolved")
  result.validate()

# ---------------------------------------------------------------------------
# Engine-level Coupled Eye-Unit Materials & Parametric Geometry
# ---------------------------------------------------------------------------
func skinFreckles*(local:Vec3):float32 {.raises:[].} =
  let fCell1 = voronoi3(local * 125'f32, 0.92'f32, seed = 83'u32)
  let fSpot1 = (1'f32 - smoothstep(0.05'f32, 0.25'f32, fCell1.dist)) * smoothstep(0.40'f32, 0.90'f32, fCell1.cellId)
  let fCell2 = voronoi3(local * 205'f32, 0.92'f32, seed = 89'u32)
  let fSpot2 = (1'f32 - smoothstep(0.04'f32, 0.24'f32, fCell2.dist)) * smoothstep(0.46'f32, 0.92'f32, fCell2.cellId)
  result = saturate(fSpot1 * 0.78'f32 + fSpot2 * 0.68'f32)

func skinPits*(local:Vec3):float32 {.raises:[].} =
  let poreCell = voronoi3(local * 340'f32, 0.88'f32, seed = 67'u32).dist
  let poreFine = voronoi3(local * 540'f32, 0.88'f32, seed = 131'u32).dist
  result = -(1'f32 - smoothstep(0.0'f32, 0.40'f32, poreCell)) * 0.65'f32 -
           (1'f32 - smoothstep(0.0'f32, 0.38'f32, poreFine)) * 0.35'f32

material pub portraitSkin:
  base:
    albedo = vec3(0.56, 0.360, 0.270)
    roughness = 0.66
    metal = 0.0
    coat = 0.0
    coatRoughness = 0.44
    sheen = 0.26
    sss = 0.48
    sssRadius = vec3(0.0030'f32, 0.00130'f32, 0.00072'f32)
  field:
    let sx = abs(local[0])
    let y = local[1]
    let z = local[2]
    # Un-retouched living skin pigment fields: multi-scale melanin, capillary hemoglobin,
    # discrete Voronoi freckle spots, & 3 tiny asymmetric natural beauty marks!
    let broadTone = fbm3(local * 18'f32, 3, seed = 29'u32)
    let melaninVar = fbm3(local * 36'f32, 3, seed = 41'u32)
    let hemoVar = fbm3(local * 56'f32, 3, seed = 73'u32)
    let capMottle = valueNoise3(local * 88'f32, seed = 97'u32)
    let fineMottle = valueNoise3(local * 165'f32, seed = 113'u32)
    # Discrete circular freckles (2-4 px scale at HD so OIDN preserves crisp natural freckles!)
    let freckles = skinFreckles(local)
    # Asymmetric natural beauty marks / tiny moles (instant real-person realism!)
    let mole1 = exp(-dot(local - vec3(-0.036'f32, -0.024'f32, 0.071'f32), local - vec3(-0.036'f32, -0.024'f32, 0.071'f32)) / 0.0000018'f32)
    let mole2 = exp(-dot(local - vec3(0.043'f32, -0.011'f32, 0.066'f32), local - vec3(0.043'f32, -0.011'f32, 0.066'f32)) / 0.0000013'f32)
    let mole3 = exp(-dot(local - vec3(-0.020'f32, -0.140'f32, 0.036'f32), local - vec3(-0.020'f32, -0.140'f32, 0.036'f32)) / 0.0000020'f32)
    let moles = saturate(mole1 + mole2 * 0.78'f32 + mole3 * 0.85'f32)
    let microGrain = valueNoise3(local * 155'f32, seed = 103'u32)

    # Photographic two-scale skin micro-geometry tuned to 1.5-3 px at 1280x720 (survives OIDN cleanly
    # on nose/cheeks/chin while staying fine and smooth-grained on forehead!):
    let d1 = local[0] * 0.78'f32 + local[1] * 0.62'f32
    let d2 = local[0] * 0.78'f32 - local[1] * 0.62'f32
    let skinMesh = (abs(sin(d1 * 320'f32 + 2.2'f32 * broadTone)) +
                    abs(sin(d2 * 320'f32 + 2.2'f32 * melaninVar))) * 0.5'f32 - 0.5'f32
    let porePit = skinPits(local)
    let poreZone = saturate(
      0.16'f32 +
      0.86'f32 * exp(-pow(sx / 0.017'f32, 2'f32) - pow((y + 0.022'f32) / 0.021'f32, 2'f32)) +
      0.76'f32 * exp(-pow((sx - 0.026'f32) / 0.020'f32, 2'f32) - pow((y + 0.018'f32) / 0.020'f32, 2'f32)) +
      0.52'f32 * exp(-pow(sx / 0.024'f32, 2'f32) - pow((y + 0.086'f32) / 0.016'f32, 2'f32)) +
      0.18'f32 * exp(-pow(sx / 0.036'f32, 2'f32) - pow((y - 0.044'f32) / 0.022'f32, 2'f32))
    ) * smoothstep(0.034'f32, 0.070'f32, z)

    # Soft sub-brow skin shadow/pigment under the eyebrow arch
    let browU = clamp((sx - 0.013'f32) / 0.038'f32, 0'f32, 1'f32)
    let browArchY = 0.005'f32 + lerp(0.0194'f32, 0.0174'f32, browU) + 0.0030'f32 * exp(-pow((browU - 0.64'f32) / 0.36'f32, 2'f32))
    let browSkinTint = exp(-pow((y - browArchY) / 0.0038'f32, 2'f32)) *
                       smoothstep(0.010'f32, 0.017'f32, sx) * (1'f32 - smoothstep(0.046'f32, 0.054'f32, sx)) *
                       smoothstep(0.056'f32, 0.074'f32, z)

    # Directional facial skin micro-tension lines (forehead + outer eye crow's-feet + neck rings)
    let foreheadLines = sin(y * 560'f32 + 2.4'f32 * broadTone) *
                        smoothstep(0.030'f32, 0.056'f32, y) * (1'f32 - smoothstep(0.068'f32, 0.085'f32, y)) *
                        (1'f32 - smoothstep(0.035'f32, 0.058'f32, sx)) * smoothstep(0.055'f32, 0.076'f32, z)
    let eyeOutDx = sx - 0.0470'f32
    let eyeOutDy = y - 0.0040'f32
    let crowAng = arctan2(eyeOutDy, max(0.001'f32, eyeOutDx))
    let crowLines = sin(crowAng * 14'f32 + 1.5'f32 * hemoVar) *
                    exp(-pow((sx - 0.049'f32) / 0.008'f32, 2'f32) - pow((y - 0.003'f32) / 0.007'f32, 2'f32)) *
                    smoothstep(0.050'f32, 0.066'f32, z)

    # Classical 3-color facial zones + natural under-eye thin-skin vascularity + alar-base redness
    let foreheadZone = smoothstep(0.020'f32, 0.062'f32, y) * smoothstep(0.025'f32, 0.068'f32, z)
    let cheekZone = exp(-pow((sx - 0.036'f32) / 0.022'f32, 2'f32) - pow((y + 0.018'f32) / 0.022'f32, 2'f32)) *
                    smoothstep(0.030'f32, 0.070'f32, z)
    let lowerJawZone = smoothstep(-0.055'f32, -0.095'f32, y) * smoothstep(0.015'f32, 0.065'f32, z)
    let hairlineAO = smoothstep(0.062'f32, 0.088'f32, y) * smoothstep(0.02'f32, 0.08'f32, z)
    let scalpShadow = smoothstep(0.082'f32, 0.106'f32, y)
    let alarRedness = exp(-pow((sx - 0.0155'f32) / 0.0055'f32, 2'f32) - pow((y + 0.0320'f32) / 0.0045'f32, 2'f32)) *
                      smoothstep(0.074'f32, 0.086'f32, z)

    # Spatially-mapped tissue thickness for physical SSS radius
    let nasalBone = exp(-pow(sx / 0.0115'f32, 2'f32) - pow((y + 0.008'f32) / 0.018'f32, 2'f32)) *
                    smoothstep(0.070'f32, 0.086'f32, z)
    let chinBone = exp(-pow(sx / 0.020'f32, 2'f32) - pow((y + 0.086'f32) / 0.014'f32, 2'f32)) *
                   smoothstep(0.062'f32, 0.076'f32, z)
    let earThin = smoothstep(0.068'f32, 0.077'f32, sx) * (1'f32 - smoothstep(0.010'f32, 0.035'f32, z)) *
                  smoothstep(-0.042'f32, -0.020'f32, y) * (1'f32 - smoothstep(0.022'f32, 0.042'f32, y))
    let sssScale = clamp(1.0'f32 - 0.48'f32 * nasalBone - 0.28'f32 * foreheadZone - 0.25'f32 * chinBone + 0.44'f32 * earThin,
                         0.46'f32, 1.48'f32)

    # Sculpted warm orbital depth, crisp supratarsal fold shadow, thin dark lash-root rim, & under-eye tint
    let eyeDx = sx - 0.0295'f32
    let eyeDy = y - 0.0050'f32
    let eyeDist = sqrt((eyeDx * 0.72'f32) * (eyeDx * 0.72'f32) + (eyeDy * 1.40'f32) * (eyeDy * 1.40'f32))
    let orbitShade = (1'f32 - smoothstep(0.0085'f32, 0.0205'f32, eyeDist)) * smoothstep(0.052'f32, 0.070'f32, z)
    let upperArchCurve = 0.0053'f32 * max(0'f32, 1'f32 - (eyeDx / 0.0155'f32) * (eyeDx / 0.0155'f32))
    let lashRootLine = exp(-pow((eyeDy - upperArchCurve) / 0.00085'f32, 2'f32)) *
                       (1'f32 - smoothstep(0.010'f32, 0.0155'f32, abs(eyeDx))) * smoothstep(0.068'f32, 0.075'f32, z)
    let upperCreaseBand = exp(-pow((eyeDy - (0.0074'f32 - 0.0024'f32 * (eyeDx / 0.015'f32) * (eyeDx / 0.015'f32))) / 0.0018'f32, 2'f32)) *
                          (1'f32 - smoothstep(0.0085'f32, 0.0155'f32, abs(eyeDx))) * smoothstep(0.058'f32, 0.072'f32, z)
    let underEyeTint = exp(-pow((eyeDy + 0.0080'f32) / 0.0040'f32, 2'f32)) *
                       (1'f32 - smoothstep(0.008'f32, 0.0160'f32, abs(eyeDx))) * smoothstep(0.058'f32, 0.074'f32, z)
    let socketRecess = (1'f32 - smoothstep(0.0075'f32, 0.0145'f32, eyeDist)) * (1'f32 - smoothstep(0.0642'f32, 0.0695'f32, z))

    # Warm recessed nostril shadow
    let nostrilD = sqrt(pow((sx - 0.0068'f32) / 0.0036'f32, 2'f32) +
                        pow((y + 0.0325'f32) / 0.0026'f32, 2'f32) +
                        pow((z - 0.0852'f32) / 0.0060'f32, 2'f32))
    let nostrilDark = 1'f32 - smoothstep(0.45'f32, 1.10'f32, nostrilD)

    # FACS-locked vermilion lip mask + upper/lower lip tone split + recessed mouth seam
    let rawLip = varying[2]
    let lipMask = smoothstep(0.10'f32, 0.76'f32, rawLip)
    let seamDark = smoothstep(0.80'f32, 0.98'f32, rawLip)
    let upperLipTone = smoothstep(-0.058'f32, -0.052'f32, y)
    let lipLines = sin(local[0] * 540'f32 + 1.8'f32 * broadTone) * 0.5'f32 + 0.5'f32
    let oilZone = varying[1]
    let freckleMask = smoothstep(-0.048'f32, -0.004'f32, y) * (1'f32 - smoothstep(0.038'f32, 0.072'f32, y)) *
                      smoothstep(0.036'f32, 0.076'f32, z) * (1'f32 - lipMask)
  surface:
    # Un-retouched living skin: chromatic melanin + capillary mottling + real pores + freckles + moles!
    let mel = 0.148'f32 * melaninVar + 0.065'f32 * broadTone + 0.048'f32 * fineMottle
    let hem = 0.132'f32 * hemoVar + 0.068'f32 * capMottle
    albedo = [albedo[0] * (1'f32 - 0.45'f32 * mel + 0.38'f32 * hem),
              albedo[1] * (1'f32 - 0.95'f32 * mel - 0.58'f32 * hem),
              albedo[2] * (1'f32 - 1.35'f32 * mel - 0.48'f32 * hem)]
    albedo = albedo * (1'f32 + 0.048'f32 * microGrain + 0.132'f32 * porePit * poreZone + 0.032'f32 * skinMesh)
    # Discrete sun-kissed freckles & subtle natural moles (preserved cleanly by OIDN albedo guide!)
    albedo = lerp(albedo, vec3(0.25, 0.125, 0.074), freckles * freckleMask * 0.42'f32)
    albedo = lerp(albedo, vec3(0.14, 0.075, 0.052), moles * 0.65'f32)
    albedo = [albedo[0] * (1'f32 + 0.020'f32 * foreheadZone + 0.052'f32 * cheekZone - 0.020'f32 * lowerJawZone),
              albedo[1] * (1'f32 + 0.015'f32 * foreheadZone - 0.025'f32 * cheekZone + 0.008'f32 * lowerJawZone),
              albedo[2] * (1'f32 - 0.025'f32 * foreheadZone - 0.035'f32 * cheekZone + 0.018'f32 * lowerJawZone)]
    albedo = lerp(albedo, vec3(0.56, 0.28, 0.24), alarRedness * 0.24'f32)
    albedo = albedo * (1'f32 - 0.22'f32 * hairlineAO)
    albedo = lerp(albedo, vec3(0.24, 0.16, 0.12), scalpShadow * 0.45'f32)
    albedo = lerp(albedo, vec3(0.32, 0.21, 0.16), browSkinTint * 0.20'f32)
    # Warm orbital depth, sculpted supratarsal crease shadow, thin warm-dark lash-root margin, & under-eye tint
    albedo = lerp(albedo, vec3(0.35, 0.21, 0.16), orbitShade * 0.22'f32 + upperCreaseBand * 0.26'f32)
    albedo = lerp(albedo, vec3(0.18, 0.10, 0.08), lashRootLine * 0.42'f32)
    albedo = lerp(albedo, vec3(0.42, 0.29, 0.28), underEyeTint * 0.18'f32)
    albedo = lerp(albedo, vec3(0.09, 0.055, 0.048), socketRecess * 0.85'f32)
    # Warm recessed nostril cavity shadow
    albedo = lerp(albedo, vec3(0.12, 0.052, 0.042), nostrilDark * 0.78'f32)
    # Spatially-modulated dermal SSS radius
    sssRadius = sssRadius * sssScale
    # Micro-faceted matte-velvety skin: high roughness inside pore pits, subtle micro-ridge sheen!
    let noseTipOil = exp(-pow(sx / 0.012'f32, 2'f32) - pow((y + 0.027'f32) / 0.010'f32, 2'f32)) * smoothstep(0.088'f32, 0.100'f32, z)
    roughness = clamp(lerp(0.75'f32, 0.58'f32, oilZone * 0.72'f32) - 0.13'f32 * porePit * poreZone + 0.045'f32 * microGrain, 0.50'f32, 0.88'f32)
    coat = 0.015'f32 * noseTipOil * (1'f32 - nostrilDark)
    coatRoughness = 0.42'f32
  relief(eps = 0.00020'f32):
    0.00025'f32 * porePit * poreZone + 0.00009'f32 * skinMesh + 0.000058'f32 * microGrain +
    0.000048'f32 * foreheadLines + 0.000058'f32 * crowLines - 0.00016'f32 * lipLines * lipMask
  layer "dermalFlush", mode = flush, mask = varying[0]:
    albedo = vec3(0.64, 0.35, 0.28)
    strength = 0.15
  layer "vermilionLips", mode = blend, mask = lipMask:
    albedo = lerp(lerp(vec3(0.49, 0.255, 0.220), vec3(0.41, 0.205, 0.182), upperLipTone * 0.72'f32),
                  vec3(0.18, 0.072, 0.068), seamDark * 0.78'f32)
    roughness = 0.52
    coat = lerp(0.045'f32, 0.095'f32, seamDark)
    coatRoughness = 0.34

material pub eyeSclera:
  base:
    albedo = vec3(0.66, 0.63, 0.60)
    roughness = 0.14
    metal = 0.0
    coat = 0.85
    coatRoughness = 0.035
    sss = 0.52
    sssRadius = vec3(0.0030'f32, 0.0014'f32, 0.0009'f32)
  field:
    let r = sqrt(local[0] * local[0] + local[1] * local[1])
    let edge = smoothstep(0.0056'f32, 0.0114'f32, r)
    let veins = smoothstep(0.76'f32, 0.93'f32, ridged3(local * 200'f32, 4, seed = 43'u32))
    let topShade = smoothstep(0.0004'f32, 0.0048'f32, local[1])
    let botShade = smoothstep(-0.0024'f32, -0.0056'f32, local[1])
    let cornerShade = smoothstep(0.0080'f32, 0.0120'f32, abs(local[0]))
  surface:
    albedo = lerp(albedo, vec3(0.66, 0.44, 0.40), edge * 0.44'f32)
    albedo = lerp(albedo, vec3(0.56, 0.13, 0.11), veins * edge * 0.48'f32)
    albedo = albedo * (1'f32 - 0.58'f32 * topShade) * (1'f32 - 0.22'f32 * botShade) * (1'f32 - 0.32'f32 * cornerShade)

material pub eyeIris:
  base:
    albedo = vec3(0.06, 0.042, 0.022)
    roughness = 0.40
    metal = 0.0
    sss = 0.28
    sssRadius = vec3(0.0012'f32, 0.0008'f32, 0.0005'f32)
  field:
    let r = sqrt(local[0] * local[0] + local[1] * local[1])
    let rNorm = clamp((r - 0.0030'f32) / 0.0033'f32, 0'f32, 1'f32)
    let ang = arctan2(local[1], local[0])
    let spokes = fbm3(vec3(cos(ang) * 9.5'f32, sin(ang) * 9.5'f32, rNorm * 2.5'f32), 4, seed = 67'u32) * 0.5'f32 + 0.5'f32
    let crypts = smoothstep(0.15'f32, 0.65'f32, voronoi3(vec3(cos(ang) * 5.8'f32, sin(ang) * 5.8'f32, rNorm * 3.4'f32), 0.85'f32, seed = 71'u32).dist)
    let furrows = pow(abs(sin(rNorm * 12.0'f32 + 0.7'f32 * spokes)), 6'f32)
    let fine = sin(ang * 84'f32 + 4.8'f32 * spokes) * 0.5'f32 + 0.5'f32
    let collarette = exp(-pow((rNorm - 0.26'f32) / 0.22'f32, 2'f32))
    let limbus = smoothstep(0.62'f32, 0.94'f32, rNorm)
    # Realistic upper-eyelid cast shadow + directional lower-right corneal caustic crescent!
    let topLidAO = smoothstep(0.0002'f32, 0.0042'f32, local[1])
    let causticGlow = smoothstep(-0.0018'f32, 0.0042'f32, local[0] * 0.75'f32 - local[1] * 0.65'f32) * (1'f32 - limbus * 0.75'f32)
  surface:
    # Soulful warm chestnut-hazel iris: deep olive-umber outer stroma, rich honey-amber collarette,
    # soft feathered dark limbal ring, directional caustic glow, and deep upper-eyelid shadow!
    let tint = albedo
    let outerTone = lerp(vec3(0.020, 0.024, 0.016), vec3(0.082, 0.058, 0.028), (spokes * 0.55'f32 + fine * 0.25'f32 + crypts * 0.20'f32))
    let amberHeart = vec3(0.175, 0.084, 0.026)
    albedo = lerp(outerTone, amberHeart, collarette * (0.48'f32 + 0.52'f32 * spokes))
    albedo = albedo * (1'f32 + 0.65'f32 * causticGlow) * (1'f32 - 0.28'f32 * furrows * (1'f32 - collarette))
    albedo = lerp(albedo, vec3(0.008, 0.010, 0.012), limbus * 0.92'f32)
    albedo = albedo * (1'f32 - 0.56'f32 * topLidAO)
    albedo = vec3(albedo[0]*tint[0]/0.06, albedo[1]*tint[1]/0.042, albedo[2]*tint[2]/0.022)
  relief(eps = 0.00010'f32):
    0.00030'f32 * (fine * 0.55'f32 + crypts * 0.45'f32 - 0.25'f32 * furrows) * (1'f32 - limbus * 0.4'f32)

material pub eyeCornea:
  base:
    albedo = vec3(0.992, 0.996, 1.0)
    roughness = 0.008
    metal = 0.0
    refract = 1.0
    ior = 1.376

material pub eyeTearFilm:
  base:
    albedo = vec3(0.995, 0.998, 1.0)
    roughness = 0.012
    metal = 0.0
    refract = 1.0
    ior = 1.333

material pub eyeCaruncle:
  base:
    albedo = vec3(0.38, 0.13, 0.12)
    roughness = 0.22
    metal = 0.0
    coat = 0.85
    coatRoughness = 0.04
    sss = 0.65
    sssRadius = vec3(0.0026'f32, 0.0011'f32, 0.0006'f32)

proc addEyeSocket(art:var Sculpture,parent:Mount,name:string,center:Vec3,
                  globeR,blink:float32,seed:uint32,side:float32) =
  # Eyelashes + glistening lower-lid tear meniscus + tucked medial caruncle stay anchored
  # in the orbital socket frame (tracking blink without rotating with the eyeball).
  let openHeight = lerp(0.0052'f32, 0.0004'f32, blink)
  let lashes = groomEyelashes(center, globeR, openHeight, seed = seed, side = side)
  let lashMat = enamel(vec3(0.003, 0.002, 0.002), metal = 0, roughness = 0.42)
  art.put(parent, name & "_lashes", lashes, lashMat)

  # Wet refractive tear meniscus ribbon along the lower eyelid-globe junction (IOR = 1.333)
  let meniscusW = globeR * 0.84'f32
  let tearMesh = patch(24, 6, proc(u, v: float32): Point[Local] =
    let ang = lerp(0.24'f32, float32(PI) - 0.24'f32, u)
    let x = -cos(ang) * meniscusW
    let yBase = -pow(sin(ang), 0.78'f32) * openHeight * 0.96'f32
    let r2 = x * x + yBase * yBase
    let zBase = sqrt(max(0.00001'f32, (globeR + 0.00022'f32) * (globeR + 0.00022'f32) - min(r2, globeR * globeR * 0.94'f32)))
    let taper = sin(u * float32(PI))
    let rFillet = 0.00048'f32 * (0.35'f32 + 0.65'f32 * taper)
    let phi = lerp(-0.15'f32, float32(PI) * 0.85'f32, v)
    let dy = sin(phi) * rFillet * 0.85'f32
    let dz = (1'f32 - cos(phi)) * rFillet * 0.72'f32
    localPoint(center[0] + x, center[1] + yBase + dy, center[2] + zBase + dz))
  art.put(parent, name & "_tearMeniscus", tearMesh, eyeTearFilm())

  if side != 0'f32:
    # Tucked wet pink lacrimal caruncle nestled deep inside the medial canthus (never protruding!)
    let carX = center[0] - side * (globeR * 0.85'f32)
    let carY = center[1] - 0.0007'f32
    let carZ = center[2] + globeR * 0.45'f32
    art.put(parent, name & "_caruncle", ball(0.0015'f32, 14, 10), eyeCaruncle(),
            moveBy(carX, carY, carZ) * stretch(1.20'f32, 0.66'f32, 0.55'f32))

proc addEyeUnit*(art: var Sculpture, parent: Mount, name: string, center: Vec3,
                 globeR: float32, gazeYawDeg, gazePitchDeg, blink: float32,
                 irisFinish: Finish = eyeIris(), lashFinish: Finish = humanHair(),
                 seed = 307'u32, side = 0'f32, socket = true) =
  ## Mathematically coupled anatomical eye primitive (zero hand-tweaked clearances):
  ## derives open-aperture sclera, recessed cryptic iris, pupil, converging IOR=1.376 cornea,
  ## lower-lid refractive tear meniscus (IOR=1.333), medial pink caruncle, and conforming eyelashes.
  let limbusR = globeR * 0.51'f32
  let limbusZ = sqrt(max(1e-6'f32, globeR * globeR - limbusR * limbusR))
  let pupilR = globeR * 0.245'f32 # Warm inviting studio pupil revealing deep hazel stroma!
  let irisR = limbusR * 1.12'f32
  let irisZ = limbusZ - globeR * 0.105'f32 # Deeper anterior chamber for crisp corneal parallax!
  let corneaApexZ = limbusZ + globeR * 0.185'f32 # Anatomically accurate ~2.3mm corneal dome (never clips upper lid!)

  # Sclera shell with exact circular aperture matching `limbusR`.
  var sPts: seq[Profile]
  let startAng = arcsin(clamp(limbusR / globeR, 0.1'f32, 0.9'f32))
  let steps = 32
  for i in 0..steps:
    let a = startAng + (float32(PI) - startAng) * (float32(i) / float32(steps))
    let r = if i == steps: 0'f32 else: max(0'f32, sin(a) * globeR)
    sPts.add (r, cos(a) * globeR)
  let innerR = globeR * 0.86'f32
  for i in countdown(steps, 0):
    let a = startAng + (float32(PI) - startAng) * (float32(i) / float32(steps))
    let r = if i == steps: 0'f32 else: max(0'f32, sin(a) * innerR)
    sPts.add (r, cos(a) * innerR)
  sPts.add (sin(startAng) * globeR, cos(startAng) * globeR)
  let scleraMesh = revolve(sPts, 48)

  # Recessed concave iris overlapping sclera limbus cleanly.
  let irisMesh = patch(48, 16, proc(u, v: float32): Point[Local] =
    let a = u * Turn
    let r = pupilR * 0.92'f32 + (irisR - pupilR * 0.92'f32) * v
    let z = irisZ - globeR * 0.035'f32 * (1'f32 - v)
    localPoint(cos(a) * r, sin(a) * r, z))

  # Bottom-to-top outward-normal converging corneal dome.
  let corneaMesh = revolve(@[
    (limbusR * 1.01'f32, limbusZ - globeR * 0.01'f32),
    (limbusR * 0.90'f32, lerp(limbusZ, corneaApexZ, 0.20'f32)),
    (limbusR * 0.72'f32, lerp(limbusZ, corneaApexZ, 0.52'f32)),
    (limbusR * 0.48'f32, lerp(limbusZ, corneaApexZ, 0.80'f32)),
    (limbusR * 0.22'f32, lerp(limbusZ, corneaApexZ, 0.95'f32)),
    (0'f32, corneaApexZ),
  ], 48)

  let eyePose = moveBy(center[0], center[1], center[2]) *
                yaw(degrees(gazeYawDeg).toRadians) *
                pitch(degrees(-gazePitchDeg).toRadians)
  let faceZ = pitch(degrees(90).toRadians)
  let pupilMat = enamel(vec3(0.003, 0.003, 0.004), metal = 0, roughness = 0.96)
  let eyeMount = parent.child(name, eyePose)

  art.put(eyeMount, "sclera", scleraMesh, eyeSclera(), faceZ)
  art.put(eyeMount, "pupil", ball(pupilR, 18, 10), pupilMat,
          moveBy(0, 0, irisZ - globeR * 0.05'f32) * stretch(1, 1, 0.25))
  art.put(eyeMount, "iris", irisMesh, irisFinish)
  art.put(eyeMount, "cornea", corneaMesh, eyeCornea(), faceZ)

  if socket:art.addEyeSocket(parent,name,center,globeR,blink,seed,side)

# ---------------------------------------------------------------------------
# Catmull-Clark Anatomical Edge-Loop Facial Cage + FACS Action Unit Rig
# ---------------------------------------------------------------------------
func stateToFacs*(state: HeadState): HeadFacs =
  ## Map high-level director `HeadState` into typed anatomical FACS Action Units.
  clampUnits(HeadFacs(
    au1_innerBrow: max(0'f32, state.browLift),
    au2_outerBrow: max(0'f32, state.browLift) * 0.85'f32,
    au4_browLower: max(0'f32, -state.browLift),
    au6_cheekRaiser: state.smile * 0.75'f32,
    au12_lipCornerPull: state.smile,
    au25_lipsPart: 0'f32, # Keep closed warm editorial smile (no featureless dark mouth gap)
    au45_blink: state.blink,
    gazeLidTrack: clamp(state.gazePitchDeg / 20'f32, -1'f32, 1'f32),
  ))

proc buildEarMesh*(side = 1'f32, levels = 2): Mesh =
  ## Sculpted watertight Catmull-Clark anatomical ear (wider upper helix, tapered soft lobe,
  ## raised antihelix Y-ridge, tragus flap, deep concha bowl, tilted naturally backward).
  ## `side = 1` builds right ear (+X); `side = -1` builds left ear (-X) with outward winding.
  var cage: ControlCage
  const nRing = 12
  var outerF, innerF, outerB, innerB: array[nRing, int32]
  for i in 0..<nRing:
    let a = Turn * float32(i) / float32(nRing)
    let ca = cos(a) # +1 anterior (toward face), -1 posterior (helix rim)
    let sa = sin(a) # +1 superior (top helix), -1 inferior (earlobe)
    # Realistic C-shaped ear silhouette: fuller upper helix, tapered narrow lower lobe
    let topFull = 0.72'f32 + 0.28'f32 * smoothstep(-0.6'f32, 0.7'f32, sa)
    let zScale = (if ca < 0'f32: 0.0155'f32 else: 0.0095'f32) * topFull
    let yScale = 0.0265'f32
    # Hug skull closely at anterior edge (ca > 0), flare gently out at rear helix rim (ca < 0)
    let xFlare = 0.0068'f32 * pow(max(0'f32, (1'f32 - ca) * 0.5'f32), 0.75'f32) * (0.65'f32 + 0.35'f32 * topFull)
    let antiHelix = 0.0024'f32 * max(0'f32, -ca * 0.65'f32 + sa * 0.55'f32)
    let tragusBump = if ca > 0.60'f32 and sa > -0.45'f32 and sa < 0.20'f32: 0.0034'f32 else: 0'f32
    let oz = ca * zScale
    let oy = sa * yScale
    let iz = ca * zScale * 0.54'f32
    let iy = sa * yScale * 0.54'f32
    let flush = [0.68'f32, 0.25'f32, 0'f32]
    outerF[i] = cage.addVertex([side * (xFlare + 0.0024'f32), oy, oz], [0.5'f32, 0.5'f32], flush)
    innerF[i] = cage.addVertex([side * (xFlare - 0.0018'f32 + antiHelix + tragusBump), iy, iz], [0.5'f32, 0.5'f32], flush)
    outerB[i] = cage.addVertex([side * (xFlare * 0.45'f32 - 0.0022'f32), oy * 0.92'f32, oz * 0.92'f32], [0.5'f32, 0.5'f32], flush)
    innerB[i] = cage.addVertex([side * -0.0034'f32, iy * 0.85'f32, iz * 0.85'f32], [0.5'f32, 0.5'f32], flush)
  let conchaCenterF = cage.addVertex([side * -0.0024'f32, -0.002'f32, 0.001'f32], [0.5'f32, 0.5'f32], [0.55'f32, 0.25'f32, 0'f32])
  let conchaCenterB = cage.addVertex([side * -0.0044'f32, -0.002'f32, 0.001'f32], [0.5'f32, 0.5'f32], [0.55'f32, 0.25'f32, 0'f32])
  template addQ(a, b, c, d: int32) =
    if side >= 0'f32: cage.addQuad(a, b, c, d) else: cage.addQuad(d, c, b, a)
  template addT(a, b, c: int32) =
    if side >= 0'f32: cage.addFace([a, b, c]) else: cage.addFace([c, b, a])
  for i in 0..<nRing:
    let j = (i + 1) mod nRing
    addQ(outerF[i], outerF[j], innerF[j], innerF[i])
    addT(innerF[i], innerF[j], conchaCenterF)
    addQ(outerB[i], outerB[j], outerF[j], outerF[i])
    addQ(innerB[i], innerB[j], outerB[j], outerB[i])
    addT(conchaCenterB, innerB[j], innerB[i])
    cage.setCrease(outerF[i], outerF[j], 0.55'f32)
  toMesh(cage, levels = levels)

proc buildSubdivHeadMesh*(state: HeadState, m = DefaultHeadMetrics, levels = 3,
                          anchors:ptr FaceAnchors=nil): Mesh =
  ## Build a watertight Catmull-Clark human head & bust mesh from an anatomical quad
  ## control cage with dedicated concentric eyelid and lip edge loops, semi-sharp
  ## creases, and typed FACS Action Unit deformations applied pre-subdivision.
  let f = stateToFacs(state)
  validateUnits(f)

  const nRows = 23 # r = 0 (crown) .. 22 (bust base) — includes crisp horizontal submental shelf!
  const nCols = 19 # c = 0 (front midline +Z) .. 18 (back midline -Z)
  var half: ControlCage
  var grid: array[nRows, array[nCols, int32]]

  let eyeC = vec3(abs(m.rightEye[0]), m.rightEye[1], m.rightEye[2])
  let gR = m.globeR

  # Anthropometric cranial/facial rings (frontY, halfWidthX, frontZ, backZ):
  # Exact Loomis 50/50 eye midpoint (+109mm crown, -107mm chin), Rule-of-Thirds face,
  # deep 12mm orbital brow overhang, diagonal mandible jawline, horizontal submental shelf,
  # and natural 68mm forward-tilted neck!
  const ringProfile: array[nRows, array[4, float32]] = [
    [ 0.119'f32, 0.000'f32, -0.010'f32, -0.010'f32], # 0  crown pole (graceful rounded dome)
    [ 0.109'f32, 0.046'f32,  0.046'f32, -0.070'f32], # 1  upper crown
    [ 0.084'f32, 0.072'f32,  0.074'f32, -0.102'f32], # 2  parietal boss (widest cranium!)
    [ 0.054'f32, 0.074'f32,  0.083'f32, -0.108'f32], # 3  mid forehead / occiput max
    [ 0.026'f32, 0.070'f32,  0.086'f32, -0.105'f32], # 4  supraorbital brow ridge / temple inset
    [ 0.016'f32, 0.069'f32,  0.078'f32, -0.100'f32], # 5  upper eyelid crease / recessed orbit
    [ 0.010'f32, 0.070'f32,  0.079'f32, -0.095'f32], # 6  upper eyelid margin / nasal radix
    [-0.001'f32, 0.070'f32,  0.080'f32, -0.089'f32], # 7  lower eyelid margin / upper nasal bridge
    [-0.014'f32, 0.070'f32,  0.080'f32, -0.081'f32], # 8  infraorbital rim / cheekbone
    [-0.022'f32, 0.068'f32,  0.080'f32, -0.074'f32], # 9  malar cheek / lower nasal bridge
    [-0.028'f32, 0.066'f32,  0.080'f32, -0.068'f32], # 10 nasal tip / alae / mid cheek
    [-0.036'f32, 0.064'f32,  0.080'f32, -0.064'f32], # 11 subnasale / philtrum
    [-0.049'f32, 0.061'f32,  0.079'f32, -0.062'f32], # 12 upper lip vermilion border
    [-0.056'f32, 0.059'f32,  0.078'f32, -0.061'f32], # 13 mouth seam / oral commissure
    [-0.065'f32, 0.056'f32,  0.078'f32, -0.060'f32], # 14 lower lip fullness
    [-0.076'f32, 0.053'f32,  0.073'f32, -0.060'f32], # 15 labiomental sulcus / jaw body
    [-0.090'f32, 0.046'f32,  0.077'f32, -0.060'f32], # 16 chin pogonion / lower jaw curve
    [-0.102'f32, 0.041'f32,  0.068'f32, -0.061'f32], # 17 chin underside (menton) & mandible rim
    [-0.103'f32, 0.045'f32,  0.025'f32, -0.064'f32], # 18 crisp horizontal submental shelf -> throat!
    [-0.122'f32, 0.047'f32,  0.026'f32, -0.066'f32], # 19 upper neck (behind jaw)
    [-0.146'f32, 0.050'f32,  0.034'f32, -0.064'f32], # 20 mid neck (natural forward tilt)
    [-0.170'f32, 0.098'f32,  0.048'f32, -0.068'f32], # 21 lower neck / jugular notch & clavicles
    [-0.214'f32, 0.168'f32,  0.065'f32, -0.082'f32], # 22 shoulders & bust base rim
  ]

  # Non-uniform azimuth angles (radians from +Z front midline around to -Z back midline)
  # concentrate clean edge loops across the nose (c=0..2), eye (c=2..6), and mouth (c=0..4).
  const colAng: array[nCols, float32] = [
    0.00'f32, 0.11'f32, 0.23'f32, 0.36'f32, 0.49'f32, 0.62'f32, 0.76'f32,
    0.94'f32, 1.15'f32, 1.38'f32, 1.62'f32, 1.85'f32, 2.08'f32, 2.30'f32,
    2.50'f32, 2.68'f32, 2.85'f32, 3.00'f32, 3.1415927'f32
  ]

  # 1. Populate right half-head grid vertices with smooth, monotonic, fold-free human form:
  #    fuller parietal dome, gentle temple inset, soft feminine oval chin, diagonal mandible
  #    sweep (strictly monotonic in r -> zero horizontal pinch/crease!), and clean submental tuck!
  for r in 0..<nRows:
    let baseY = ringProfile[r][0]
    let rx = ringProfile[r][1]
    let fz = ringProfile[r][2]
    let bz = ringProfile[r][3]
    for c in 0..<nCols:
      let ang = colAng[c]
      let sa = sin(ang)
      let ca = cos(ang)
      var xScale = 1.0'f32
      var zFrontPow = 1.0'f32
      if r in 3..10 and ca > 0'f32:
        zFrontPow = 0.88'f32 # Soft natural front-plane vs side-plane turn
      elif r in 13..17 and ca > 0'f32:
        # Smooth, gradual oval taper toward the rounded chin (blended across r=13..17 -> ZERO step notch!)
        let chinRow = float32(r - 12) / 5'f32 # 0.2 .. 1.0
        let frontT = smoothstep(0.0'f32, 1.25'f32, ang)
        xScale = lerp(1.0'f32 - 0.22'f32 * chinRow, 1.0'f32, frontT)
        zFrontPow = 1.0'f32 + 0.08'f32 * chinRow
      var x = rx * sa * xScale
      var y = baseY
      var z = if ca >= 0'f32: fz * pow(max(0'f32, ca), zFrontPow) else: -bz * ca

      # Smooth, strictly-monotonic diagonal mandible sweep (zero ring crossing anywhere!):
      # Sweeps gently upward along the jaw side (ang ~ 1.38) while keeping clear vertical spacing
      # between every consecutive row from front chin all the way around to the nape of the neck!
      let jawSide = smoothstep(0.25'f32, 1.45'f32, ang) * (1'f32 - 0.45'f32 * smoothstep(1.55'f32, 2.85'f32, ang))
      let backNape = smoothstep(1.65'f32, 2.85'f32, ang)
      if r == 14:
        y += 0.004'f32 * jawSide
      elif r == 15:
        y += 0.008'f32 * jawSide
      elif r == 16:
        y += 0.013'f32 * jawSide # Chin -0.090 -> jaw angle -0.077 (smooth 9mm below r=15!)
      elif r == 17:
        y += 0.015'f32 * jawSide # Chin underside -0.102 -> under-jaw -0.087 (smooth 10mm below r=16!)
      elif r == 18:
        # Horizontal submental plane ONLY under the front/side jaw; smooth transition into nape at back!
        y += 0.006'f32 * jawSide - 0.008'f32 * backNape
      elif r == 19:
        y -= 0.004'f32 * backNape

      # Gentle midline oval smoothing on chin/forehead.
      if c == 0 or c == nCols - 1 or r == 0: x = 0'f32

      var flush = 0.22'f32
      var oil = 0.24'f32
      var lip = 0.0'f32

      # Anatomical landmark sculpting on exact quad loops:
      # Forehead & supraorbital brow ridge (r=3..4) overhanging the recessed eyes cleanly!
      if r == 3 and c <= 5:
        oil = 0.62'f32
      if r == 4:
        if c in 1..6:
          let arch = sin(float32(c - 1) / 5'f32 * float32(PI))
          y += 0.0022'f32 * arch
          z += 0.0038'f32 * (0.45'f32 + 0.55'f32 * arch)
          oil = 0.50'f32

      # Sculpted 3D supratarsal upper eyelid fold & warm expressive 30.6mm almond orbital socket
      if r == 5 and c in 2..6:
        let u = float32(c - 2) / 4'f32
        x = lerp(eyeC[0] - 0.0160'f32, eyeC[0] + 0.0168'f32, u)
        y = eyeC[1] + 0.0082'f32 + 0.0036'f32 * sin(u * float32(PI))
        z = eyeC[2] + 0.0098'f32 + 0.0036'f32 * sin(u * float32(PI))
        flush = 0.26'f32; oil = 0.34'f32

      # Upper eyelid outer margin (r=6, c=2..6): warm natural almond resting over top ~17% of iris!
      if r == 6 and c in 2..6:
        let u = float32(c - 2) / 4'f32
        let uSkew = pow(u, 0.80'f32) # Natural medial peak (u ~ 0.42)
        let arch = sin(uSkew * float32(PI))
        let tilt = lerp(-0.0008'f32, 0.0009'f32, u) # Gentle +2.5 deg natural canthal tilt
        x = lerp(eyeC[0] - 0.0150'f32, eyeC[0] + 0.0156'f32, u)
        y = eyeC[1] + tilt + lerp(0.0000'f32, 0.0054'f32, arch)
        let dx = x - eyeC[0]; let dy = y - eyeC[1]
        let shellR = gR + 0.0028'f32 # Clear Catmull-Clark inward shrinkage + corneal dome!
        z = eyeC[2] + sqrt(max(0.00001'f32, shellR * shellR - min(dx * dx + dy * dy, shellR * shellR * 0.90'f32)))
        flush = 0.26'f32; oil = 0.34'f32

      # Lower eyelid outer margin (r=7, c=2..6) kissing lower iris cleanly
      if r == 7 and c in 2..6:
        let u = float32(c - 2) / 4'f32
        let uSkew = pow(u, 1.15'f32) # Natural lateral fullness (u ~ 0.56)
        let arch = sin(uSkew * float32(PI))
        let tilt = lerp(-0.0008'f32, 0.0009'f32, u)
        x = lerp(eyeC[0] - 0.0150'f32, eyeC[0] + 0.0156'f32, u)
        y = eyeC[1] + tilt - lerp(0.0000'f32, 0.0053'f32, arch)
        let dx = x - eyeC[0]; let dy = y - eyeC[1]
        let shellR = gR + 0.0022'f32
        z = eyeC[2] + sqrt(max(0.00001'f32, shellR * shellR - min(dx * dx + dy * dy, shellR * shellR * 0.90'f32)))
        flush = 0.26'f32; oil = 0.42'f32

      # Soft organic infraorbital transition & gentle malar cheekbone fullness (never lumpy!)
      if r == 8 and c in 2..6:
        let u = float32(c - 2) / 4'f32
        x = lerp(eyeC[0] - 0.0155'f32, eyeC[0] + 0.0185'f32, u)
        y = eyeC[1] - 0.0132'f32 - 0.0018'f32 * sin(u * float32(PI))
        z = eyeC[2] + 0.0082'f32 + 0.0024'f32 * sin(u * float32(PI))
      if r == 9 and c in 4..7:
        let ch = sin(float32(c - 4) / 3'f32 * float32(PI))
        z += 0.0022'f32 * ch
        x += 0.0012'f32 * ch
        flush = 0.44'f32

      # Sculpted nose: crisp radix dip (r=6), graceful dorsum (r=7..9), tip lobule (r=10), alar wings
      if r == 6 and c == 0: z = 0.0800'f32; oil = 0.52'f32
      elif r == 7 and c == 0: z = 0.0870'f32; oil = 0.60'f32
      elif r == 8 and c == 0: z = 0.0935'f32; oil = 0.68'f32
      elif r == 9 and c == 0: z = 0.0990'f32; oil = 0.76'f32; flush = 0.36'f32
      elif r == 10 and c == 0: y = -0.0275'f32; z = 0.1038'f32; oil = 0.80'f32; flush = 0.40'f32
      elif r == 11 and c == 0: y = -0.0365'f32; z = 0.0875'f32; flush = 0.34'f32

      if r in 7..9 and c == 1:
        x = 0.0062'f32 + float32(r - 7) * 0.0010'f32
        z = 0.0805'f32 + float32(r - 7) * 0.0046'f32
        oil = 0.54'f32
      if r == 10 and c == 1:
        x = 0.0090'f32; y = -0.0285'f32; z = 0.0965'f32; oil = 0.70'f32; flush = 0.42'f32
      if r == 10 and c == 2:
        x = 0.0158'f32; y = -0.0305'f32; z = 0.0875'f32; oil = 0.62'f32; flush = 0.44'f32
      if r == 11 and c == 1:
        x = 0.0074'f32; y = -0.0345'f32; z = 0.0825'f32; flush = 0.40'f32
      if r == 11 and c == 2:
        x = 0.0155'f32; y = -0.0365'f32; z = 0.0800'f32

      # True cylindrical dental-arch muzzle with natural 3D gull-wing mouth contour:
      # upper lip (r=12), gull-wing parting seam (r=13), full lower lip pillows (r=14), sulcus (r=15).
      if r == 12 and c <= 4:
        let u = float32(c) / 4'f32
        x = lerp(0'f32, 0.0250'f32, u)
        let bow = if c == 1: 0.0020'f32 elif c == 0: 0.0002'f32 elif c == 2: 0.0006'f32 elif c == 3: -0.0022'f32 else: -0.0056'f32
        y = -0.0485'f32 + bow
        z = lerp(0.0895'f32, 0.0695'f32, pow(u, 1.65'f32))
        lip = if c < 4: 0.90'f32 else: 0.30'f32
        flush = 0.65'f32; oil = 0.38'f32
      if r == 13 and c <= 4:
        let u = float32(c) / 4'f32
        x = lerp(0'f32, 0.0255'f32, u)
        # Authentic gull-wing parting line: slight central tubercle dip, gentle mid lift, soft corner tuck
        let gull = if c == 0: -0.0010'f32 elif c == 1: 0.0004'f32 elif c == 2: 0.0006'f32 elif c == 3: -0.0002'f32 else: 0.0004'f32
        y = -0.0556'f32 + gull
        z = lerp(0.0825'f32, 0.0672'f32, pow(u, 1.65'f32))
        lip = if c < 4: 1.0'f32 else: 0.35'f32
        flush = 0.72'f32; oil = 0.35'f32
      if r == 14 and c <= 4:
        let u = float32(c) / 4'f32
        x = lerp(0'f32, 0.0242'f32, u)
        y = -0.0648'f32 + 0.0068'f32 * (u * u)
        z = lerp(0.0872'f32, 0.0688'f32, pow(u, 1.60'f32)) # Plump central lower lip tapering softly to corners
        lip = if c < 3: 0.90'f32 elif c == 3: 0.55'f32 else: 0.20'f32
        flush = 0.65'f32; oil = 0.42'f32
      if r == 15 and c <= 4:
        let u = float32(c) / 4'f32
        x = lerp(0'f32, 0.0258'f32, u)
        y = -0.0755'f32 + 0.0030'f32 * (u * u)
        z = lerp(0.0750'f32, 0.0658'f32, pow(u, 1.65'f32))
        oil = 0.22'f32

      # Smooth softly rounded chin prominence (r=16..17) — zero midline vertical point!
      if r == 16 and c <= 4:
        let u = float32(c) / 4'f32
        z = lerp(0.0795'f32, 0.0655'f32, u * u)
      if r == 17 and c <= 4:
        let u = float32(c) / 4'f32
        z = lerp(0.0695'f32, 0.0565'f32, u * u)
      if r == 20 and c in 2..4:
        # Subtle sternocleidomastoid (SCM) neck tendon line
        z += 0.0032'f32 * sin(float32(c - 1) / 3'f32 * float32(PI))
      if r == 21 and c in 3..7:
        # Subtle clavicle collarbone ridge
        z += 0.0045'f32 * sin(float32(c - 2) / 5'f32 * float32(PI))

      let uCoord = float32(c) / float32(nCols - 1)
      let vCoord = float32(r) / float32(nRows - 1)
      grid[r][c] = half.addVertex([x, y, z], [uCoord, vCoord], [flush, oil, lip])

  # 2. Build facial quad grid, omitting the 4 interior eye-opening quads (r=6, c=2..5).
  for r in 0 ..< nRows - 1:
    for c in 0 ..< nCols - 1:
      if r == 6 and c in 2..5: continue
      let v00 = grid[r][c]
      let v01 = grid[r][c + 1]
      let v11 = grid[r + 1][c + 1]
      let v10 = grid[r + 1][c]
      if r == 0:
        # Crown pole fan triangles
        half.addFace([v00, v10, v11])
      else:
        half.addQuad(v00, v10, v11, v01)

  # Close the bottom bust base cleanly so the whole head+bust is 100% watertight for random-walk SSS!
  let baseCenter = half.addVertex([0'f32, ringProfile[nRows - 1][0], -0.008'f32], [0.5'f32, 1'f32], [0.18'f32, 0.2'f32, 0'f32])
  for c in 0 ..< nCols - 1:
    half.addFace([grid[nRows - 1][c], baseCenter, grid[nRows - 1][c + 1]])

  # 3. Extrude the 10-vertex almond eye boundary loop inward (2 rings: lid margin thickness + dark orbital back)
  #    so eyelids have real 1.8mm thickness wrapping tightly around the eyeball with zero gaps!
  let eyeLoop = [
    grid[7][2], grid[7][3], grid[7][4], grid[7][5], grid[7][6],
    grid[6][6], grid[6][5], grid[6][4], grid[6][3], grid[6][2]
  ]
  var rimInner, socketBack: array[10, int32]
  for k in 0..<10:
    let pOut = half.vertices[eyeLoop[k]]
    # Inner eyelid rim pulls cleanly onto the eyeball surface (`globeR + 0.0002`)
    let dirFromEye = pOut - eyeC
    let dLen = max(length(dirFromEye), 1e-5'f32)
    let onGlobe = eyeC + dirFromEye * ((gR + 0.0010'f32) / dLen)
    let rimPullZ = if k >= 5: 0.0002'f32 else: -0.0006'f32 # Prevent Catmull-Clark from pulling upper lid into cornea!
    let pRim = [onGlobe[0], onGlobe[1], onGlobe[2] + rimPullZ]
    let pBack = [eyeC[0] + (onGlobe[0] - eyeC[0]) * 0.82'f32,
                 eyeC[1] + (onGlobe[1] - eyeC[1]) * 0.82'f32,
                 eyeC[2] - 0.0035'f32]
    rimInner[k] = half.addVertex(pRim, [0.3'f32, 0.3'f32], [0.12'f32, 0.50'f32, 0'f32])
    socketBack[k] = half.addVertex(pBack, [0.3'f32, 0.3'f32], [0.08'f32, 0.25'f32, 0'f32])
  let socketCenter = half.addVertex([eyeC[0], eyeC[1], eyeC[2] - 0.0055'f32], [0.3'f32, 0.3'f32], [0.06'f32, 0.2'f32, 0'f32])
  for k in 0..<10:
    let kn = (k + 1) mod 10
    # Outward-normal bridging quads into the orbital socket (watertight!).
    half.addQuad(eyeLoop[k], eyeLoop[kn], rimInner[kn], rimInner[k])
    half.addQuad(rimInner[k], rimInner[kn], socketBack[kn], socketBack[k])
    half.addFace([socketBack[k], socketBack[kn], socketCenter])
    # Crisp natural eyelid margin crease (smooth almond arch!)
    half.setCrease(eyeLoop[k], eyeLoop[kn], 0.95'f32)

  # Semi-sharp anatomical creases along upper eyelid fold, nasal alae, and lip border/seam.
  for c in 2..5:
    half.setCrease(grid[5][c], grid[5][c + 1], 0.55'f32) # Sculpted curved supratarsal eyelid crease
  half.setCrease(grid[10][2], grid[11][2], 0.70'f32)     # Nasal alar crease
  # Soft natural lip creases ONLY on the central vermilion (zero crease at corners -> no cheek line!)
  for c in 0..2:
    let lipCreaseScale = if c == 2: 0.45'f32 else: 1.0'f32
    half.setCrease(grid[12][c], grid[12][c + 1], 0.45'f32 * lipCreaseScale) # Soft vermilion border
    half.setCrease(grid[13][c], grid[13][c + 1], 0.85'f32 * lipCreaseScale) # Central parting seam
    half.setCrease(grid[14][c], grid[14][c + 1], 0.25'f32 * lipCreaseScale) # Soft lower lip contour

  # 4. Build & apply typed FACS Action Units on the COARSE cage before subdivision!
  var auInnerBrow, auOuterBrow, auBrowLower, auCheek, auSmile, auLipsPart, auBlink, auLidTrack: ActionUnit
  # AU1 + AU2 + AU4: Brow elevation / furrow
  for c in 1..3:
    auInnerBrow.addDelta(grid[4][c], [0'f32, 0.0045'f32, 0.0005'f32])
    auBrowLower.addDelta(grid[4][c], [-0.0012'f32, -0.0035'f32, 0.0012'f32])
  for c in 4..6:
    auOuterBrow.addDelta(grid[4][c], [0'f32, 0.0048'f32, 0'f32])
    auBrowLower.addDelta(grid[4][c], [0'f32, -0.0025'f32, 0.0008'f32])
  # AU6: Cheek raiser (Duchenne smile lifts infraorbital cheek + gentle lower-lid squint!)
  for c in 3..6:
    let w = sin(float32(c - 2) / 5'f32 * float32(PI))
    auCheek.addDelta(grid[8][c], [0'f32, 0.0024'f32 * w, 0.0018'f32 * w], [0.12'f32 * w, 0'f32, 0'f32])
    auCheek.addDelta(grid[9][c], [0.0012'f32 * w, 0.0034'f32 * w, 0.0026'f32 * w], [0.15'f32 * w, 0'f32, 0'f32])
  for idx in [1, 2, 3]: # lower eyelid arch indices in eyeLoop (c=3, 4, 5)
    let arch = if idx == 2: 1.0'f32 else: 0.72'f32
    auCheek.addDelta(eyeLoop[idx], [0'f32, 0.0009'f32 * arch, 0.0003'f32 * arch])
    auCheek.addDelta(rimInner[idx], [0'f32, 0.0009'f32 * arch, 0.0003'f32 * arch])
  # AU12: Lip corner puller (smooth curved wrap along cheek — zero horizontal step pinch at corners!)
  auSmile.addDelta(grid[12][2], [0.0008'f32, 0.0006'f32, -0.0002'f32])
  auSmile.addDelta(grid[12][3], [0.0018'f32, 0.0020'f32, -0.0008'f32])
  auSmile.addDelta(grid[12][4], [0.0032'f32, 0.0042'f32, -0.0014'f32])
  auSmile.addDelta(grid[12][5], [0.0016'f32, 0.0024'f32, -0.0002'f32])
  auSmile.addDelta(grid[13][2], [0.0008'f32, 0.0008'f32, -0.0003'f32])
  auSmile.addDelta(grid[13][3], [0.0019'f32, 0.0022'f32, -0.0009'f32])
  auSmile.addDelta(grid[13][4], [0.0034'f32, 0.0045'f32, -0.0016'f32])
  auSmile.addDelta(grid[13][5], [0.0018'f32, 0.0026'f32, -0.0002'f32])
  auSmile.addDelta(grid[14][2], [0.0006'f32, 0.0006'f32, -0.0002'f32])
  auSmile.addDelta(grid[14][3], [0.0015'f32, 0.0018'f32, -0.0007'f32])
  auSmile.addDelta(grid[14][4], [0.0030'f32, 0.0038'f32, -0.0014'f32])
  auSmile.addDelta(grid[14][5], [0.0015'f32, 0.0022'f32, -0.0002'f32])
  # AU25: Gentle lip parting
  for c in 0..3:
    let w = cos(float32(c) / 3.5'f32 * float32(PI) * 0.5'f32)
    auLipsPart.addDelta(grid[14][c], [0'f32, -0.0035'f32 * w, -0.0008'f32 * w])
  # AU45: Eyelid blink glides upper lid smoothly down over the spherical eyeball!
  for idx in [6, 7, 8]: # upper lid arch indices in eyeLoop (c=5, 4, 3)
    let arch = if idx == 7: 1.0'f32 else: 0.78'f32
    auBlink.addDelta(eyeLoop[idx], [0'f32, -0.0092'f32 * arch, 0.0018'f32 * arch])
    auBlink.addDelta(rimInner[idx], [0'f32, -0.0092'f32 * arch, 0.0018'f32 * arch])
    auLidTrack.addDelta(eyeLoop[idx], [0'f32, 0.0022'f32 * arch, -0.0004'f32 * arch])
    auLidTrack.addDelta(rimInner[idx], [0'f32, 0.0022'f32 * arch, -0.0004'f32 * arch])
  for c in 3..5:
    let arch = if c == 4: 1.0'f32 else: 0.75'f32
    auBlink.addDelta(grid[5][c], [0'f32, -0.0045'f32 * arch, 0.0010'f32 * arch])

  half.applyActionUnit(auInnerBrow, f.au1_innerBrow)
  half.applyActionUnit(auOuterBrow, f.au2_outerBrow)
  half.applyActionUnit(auBrowLower, f.au4_browLower)
  half.applyActionUnit(auCheek, f.au6_cheekRaiser)
  half.applyActionUnit(auSmile, f.au12_lipCornerPull)
  half.applyActionUnit(auLipsPart, f.au25_lipsPart)
  half.applyActionUnit(auBlink, f.au45_blink)
  half.applyActionUnit(auLidTrack, f.gazeLidTrack)

  # Mirror right half to complete watertight bilateral cage with subtle biological asymmetry,
  # then Catmull-Clark subdivide and run our multi-resolution anatomical sculptor pass!
  var mirrored:seq[int32]
  let fullCage = mirrorCageX(half, weldEps = 1e-4'f32, asymmetry = state.asymmetry,
    mirrored=if anchors==nil:nil else:addr mirrored)
  if anchors!=nil:
    # Catmull-Clark retains original control indices. The portrait uses
    # five lip and lid columns and a single, joined seam. Repeat the last
    # sample to fill the common format without guessing HM08 indices.
    anchors[].maturity=0.32
    for side in 0..1:
      template id(r,c:int):int =
        int(if side==1:grid[r][c] else:mirrored[grid[r][c]])
      for j in 0..8:
        anchors[].upper[side][j]=id(6,min(6,j+2))
        anchors[].lower[side][j]=id(7,min(6,j+2))
      for j in 0..5:
        let c=min(4,j)
        anchors[].landmarks[side][j]=id(13,c)
        anchors[].landmarks[side][6+j]=id(13,c)
        anchors[].landmarks[side][12+j]=id(12,c)
        anchors[].landmarks[side][18+j]=id(14,c)
      for j,v in [id(10,5),id(8,5),id(11,5),id(9,7),id(14,7),id(11,2),id(12,4),id(10,0),id(16,0)]:
        anchors[].landmarks[side][24+j]=v
  result = toMesh(fullCage, levels = levels)

  # Multi-resolution anatomical sculpting (~1.5mm vertex resolution): carves fine landmarks
  # (nasion dip, crisp nasal dorsum & alar crease, recessed nostrils, philtrum columns,
  # Cupid's bow lip roll, recessed mouth seam, oral commissure dimples, FACS nasolabial fold).
  let smileAmt = f.au12_lipCornerPull
  let cheekAmt = f.au6_cheekRaiser
  let browAmt = f.au1_innerBrow
  result.displaceMesh(proc(p, n: Vec3, uv: array[2, float32], v: var Vec3): Vec3 =
    let sx = abs(p[0])
    let y = p[1]
    var dz = 0'f32
    var dy = 0'f32
    var dx = 0'f32
    let sgnX = if p[0] >= 0'f32: 1'f32 else: -1'f32

    # 0. Neck sternocleidomastoid (SCM) tendons, suprasternal jugular notch & clavicles
    #    Aligned to the realistic 68mm neck (chin -0.102 -> jugular notch -0.168)
    if y < -0.104'f32 and p[2] > -0.015'f32:
      let neckT = clamp((-0.106'f32 - y) / 0.068'f32, 0'f32, 1'f32)
      let scmX = lerp(0.044'f32, 0.013'f32, neckT)
      let scmRidge = exp(-pow((sx - scmX) / 0.0080'f32, 2'f32)) * sin(neckT * float32(PI))
      let jugNotch = exp(-(sx * sx) / 0.00018'f32 - pow((y + 0.166'f32) / 0.010'f32, 2'f32))
      let clavMask = smoothstep(0.014'f32, 0.028'f32, sx) * (1'f32 - smoothstep(0.095'f32, 0.125'f32, sx))
      let clavY = -0.172'f32 + 0.005'f32 * clamp((sx - 0.02'f32) / 0.09'f32, 0'f32, 1'f32)
      let clavRidge = exp(-pow((y - clavY) / 0.0072'f32, 2'f32)) * clavMask
      let clavHollow = exp(-pow((y - (clavY + 0.012'f32)) / 0.0085'f32, 2'f32)) * clavMask
      dz += 0.0036'f32 * scmRidge - 0.0044'f32 * jugNotch + 0.0042'f32 * clavRidge - 0.0024'f32 * clavHollow
      return [0'f32, 0'f32, dz]

    if p[2] < 0.012'f32: return default(Vec3)

    # 1. Soft youthful subcutaneous bone planes: subtle temporal inset, brow ridge, broad gentle
    #    cheekbone fullness, and healthy smooth cheek-to-jaw flow (never gaunt or triangular!)
    let tempHollow = exp(-pow((sx - 0.062'f32) / 0.012'f32, 2'f32) - pow((y - 0.036'f32) / 0.018'f32, 2'f32))
    let browBone = exp(-pow((sx - 0.028'f32) / 0.019'f32, 2'f32) - pow((y - 0.025'f32) / 0.0068'f32, 2'f32)) *
                   smoothstep(0.055'f32, 0.078'f32, p[2])
    let subBrowHollow = exp(-pow((sx - 0.019'f32) / 0.007'f32, 2'f32) - pow((y - 0.014'f32) / 0.0045'f32, 2'f32)) *
                        smoothstep(0.056'f32, 0.074'f32, p[2])
    let zygoPlane = exp(-pow((sx - 0.047'f32) / 0.018'f32, 2'f32) - pow((y + 0.016'f32) / 0.014'f32, 2'f32))
    let buccalHollow = exp(-pow((sx - 0.043'f32) / 0.015'f32, 2'f32) - pow((y + 0.046'f32) / 0.016'f32, 2'f32)) *
                       smoothstep(0.028'f32, 0.062'f32, p[2])
    dx += sgnX * (-0.0014'f32 * tempHollow + 0.0010'f32 * zygoPlane - 0.0005'f32 * buccalHollow)
    dz += 0.0018'f32 * browBone - 0.0016'f32 * subBrowHollow + 0.0009'f32 * zygoPlane - 0.0004'f32 * buccalHollow

    if p[2] < 0.036'f32: return [dx, dy, dz]

    # 2. Refined nasal radix dip, soft organic nasal dorsum, softly rounded tip lobule & curved alae
    let nasion = exp(-(sx * sx) / 0.000075'f32 - pow((y - 0.0075'f32) / 0.0068'f32, 2'f32))
    dz -= 0.0024'f32 * nasion
    let bridgeY = smoothstep(0.003'f32, -0.005'f32, y) * smoothstep(-0.029'f32, -0.018'f32, y)
    let bridgeRidge = exp(-(sx * sx) / 0.000048'f32) * bridgeY
    dz += 0.0012'f32 * bridgeRidge
    let tipBump = exp(-(sx * sx) / 0.000072'f32 - pow((y + 0.0272'f32) / 0.0058'f32, 2'f32))
    dz += 0.0022'f32 * tipBump
    let columella = exp(-(sx * sx) / 0.000010'f32 - pow((y + 0.0322'f32) / 0.0035'f32, 2'f32))
    dz += 0.0014'f32 * columella
    let ala = exp(-pow((sx - 0.0128'f32) / 0.0038'f32, 2'f32) - pow((y + 0.0295'f32) / 0.0038'f32, 2'f32))
    dz += 0.0026'f32 * ala
    let alaCrease = exp(-pow((sx - 0.0166'f32) / 0.0022'f32, 2'f32) - pow((y + 0.0290'f32) / 0.0050'f32, 2'f32))
    dz -= 0.0022'f32 * alaCrease
    let nostril = exp(-pow((sx - 0.0068'f32) / 0.0031'f32, 2'f32) - pow((y + 0.0325'f32) / 0.0025'f32, 2'f32))
    dz -= 0.0052'f32 * nostril
    dy += 0.0026'f32 * nostril

    # 3. Delicate natural philtrum (soft subtle ridges, never sharp shiny chrome bars!)
    let philY = smoothstep(-0.049'f32, -0.044'f32, y) * smoothstep(-0.035'f32, -0.040'f32, y)
    let philHollow = exp(-(sx * sx) / 0.000018'f32) * philY
    let philCol = exp(-pow((sx - 0.0048'f32) / 0.0026'f32, 2'f32)) * philY
    dz += (0.00052'f32 * philCol - 0.00075'f32 * philHollow)

    # 4. Sculpted 3D gull-wing mouth: central upper tubercle dip, soft Cupid's bow,
    #    plump central lower-lip pillows tapering smoothly to soft modiolus corners!
    let lipW = 0.0248'f32 + smileAmt * 0.0026'f32
    let uLip = clamp(sx / lipW, 0'f32, 1'f32)
    let inLipX = 1'f32 - smoothstep(0.76'f32, 1.02'f32, uLip)
    let inLowerX = 1'f32 - smoothstep(0.64'f32, 0.96'f32, uLip) # Lower lip fullness tapers before corners!
    let liftY = smileAmt * 0.0042'f32 * (uLip * uLip)
    # Gull-wing mouth parting line: dips slightly under central tubercle, arches gently mid-lip, tucks softly at corners
    let tubercleDip = -0.0012'f32 * exp(-(sx * sx) / 0.000020'f32)
    let midArch = 0.0008'f32 * sin(uLip * float32(PI))
    let bowY = -0.0484'f32 + 0.0019'f32 * sin(uLip * float32(PI)) * (1'f32 - 0.42'f32 * exp(-(sx * sx) / 0.000012'f32)) - 0.0068'f32 * (uLip * uLip) + liftY
    let seamY = -0.0555'f32 + tubercleDip + midArch + liftY
    let botY = -0.0650'f32 + 0.0092'f32 * (uLip * uLip) + liftY
    let lowerY = -0.0608'f32 + 0.0052'f32 * (uLip * uLip) + liftY
    let upperBody = exp(-pow((y - (bowY + seamY) * 0.5'f32) / 0.0032'f32, 2'f32)) * inLipX
    let upperRoll = exp(-pow((y - bowY - 0.0004'f32) / 0.0020'f32, 2'f32)) * inLipX
    let upperTubercle = exp(-(sx * sx) / 0.000028'f32 - pow((y - (seamY + 0.0022'f32)) / 0.0024'f32, 2'f32))
    let mouthSeam = exp(-pow((y - seamY) / 0.0014'f32, 2'f32)) * (1'f32 - smoothstep(0.84'f32, 1.02'f32, uLip))
    let lowerFull = exp(-pow((y - lowerY) / 0.0038'f32, 2'f32)) * inLowerX
    let lowerPillows = exp(-pow((sx - 0.0068'f32) / 0.0058'f32, 2'f32) - pow((y - lowerY) / 0.0032'f32, 2'f32))
    let lowerCleft = exp(-(sx * sx) / 0.000012'f32 - pow((y - lowerY) / 0.0032'f32, 2'f32))
    let cornerDimple = exp(-pow((sx - (lipW + 0.0012'f32)) / 0.0046'f32, 2'f32) - pow((y - (seamY + 0.0004'f32)) / 0.0046'f32, 2'f32))
    let mentoFold = exp(-(sx * sx) / 0.00034'f32 - pow((y + 0.0755'f32) / 0.0050'f32, 2'f32))
    let chinPad = exp(-(sx * sx) / 0.00048'f32 - pow((y + 0.0905'f32) / 0.0095'f32, 2'f32))
    dz += 0.0014'f32 * upperBody + 0.0014'f32 * upperRoll + 0.0016'f32 * upperTubercle - 0.0032'f32 * mouthSeam +
          0.0028'f32 * lowerFull + 0.0012'f32 * lowerPillows - 0.0007'f32 * lowerCleft -
          0.0016'f32 * cornerDimple - 0.0022'f32 * mentoFold + 0.0014'f32 * chinPad

    # Softly feathered FACS-deformed vermilion lip mask (`0..0.78`) + recessed parting line (`0.78..1.0`):
    # Fades gently near the corners & lower border so unpainted lips blend organically into skin!
    let inLipY = smoothstep(botY - 0.0026'f32, botY + 0.0018'f32, y) *
                 (1'f32 - smoothstep(bowY - 0.0016'f32, bowY + 0.0022'f32, y))
    let cornerFeather = 1'f32 - smoothstep(0.68'f32, 1.00'f32, uLip)
    let lipArea = saturate(cornerFeather * inLipY * smoothstep(0.060'f32, 0.072'f32, p[2]))
    let seamArea = saturate(mouthSeam * smoothstep(0.060'f32, 0.072'f32, p[2]))
    v[2] = clamp(lipArea * 0.78'f32 + seamArea * 0.22'f32, 0'f32, 1'f32)

    # 5. Crisp 3D curved supratarsal upper eyelid fold (sculpted double-eyelid tuck!)
    let eyeDx = sx - 0.0295'f32
    let upperFoldY = 0.0124'f32 - 0.0026'f32 * (eyeDx / 0.0150'f32) * (eyeDx / 0.0150'f32)
    let upperFold = exp(-pow((y - upperFoldY) / 0.0017'f32, 2'f32)) *
                    (1'f32 - smoothstep(0.0085'f32, 0.0155'f32, abs(eyeDx)))
    dz -= 0.0026'f32 * upperFold

    # 6. Soft organic FACS-driven nasolabial fold (warm cheek swell without sharp vertical pinch!)
    let foldT = clamp((y + 0.030'f32) / -0.028'f32, 0'f32, 1'f32)
    let foldX = lerp(0.0185'f32, 0.0340'f32, foldT)
    let nlDist = abs(sx - foldX)
    let nlMask = smoothstep(0'f32, 0.20'f32, foldT) * (1'f32 - smoothstep(0.75'f32, 1'f32, foldT))
    let nlCrease = exp(-(nlDist * nlDist) / 0.000038'f32) * nlMask * (0.18'f32 + 0.65'f32 * smileAmt)
    let nlPad = exp(-pow((sx - (foldX + 0.0065'f32)) / 0.0075'f32, 2'f32)) * nlMask * (0.20'f32 + 0.75'f32 * cheekAmt)
    dz += 0.0020'f32 * nlPad - 0.0011'f32 * nlCrease

    # Subtle dynamic forehead expression ripples when brows lift
    if browAmt > 0.05'f32 and y > 0.034'f32 and y < 0.068'f32 and sx < 0.048'f32:
      let fMask = sin(clamp((y - 0.034'f32) / 0.034'f32, 0'f32, 1'f32) * float32(PI)) *
                  (1'f32 - smoothstep(0.032'f32, 0.048'f32, sx))
      dz += 0.00045'f32 * browAmt * fMask * sin(y * 560'f32)

    [dx, dy, dz])

type PortraitEye* = tuple[yaw,pitch,blink:float32]

proc addPortraitParts*(art:var Sculpture,headRoot:Mount,headMesh:var Mesh,
                       state:HeadState,m:HeadMetrics,sight:array[2,PortraitEye],
                       skinFinish,hairFinish,irisFinish:Finish,hairStrands:int,
                       bindMesh:Mesh=nil,withGlobe=true,anatomy:ref FaceAnatomy=nil) =
  ## The same eye, ear and groom assembly accepts native and retargeted surfaces.
  let rightEar = buildEarMesh(side = 1'f32, levels = 2)
  let leftEar = buildEarMesh(side = -1'f32, levels = 2)
  let collider = headCollider(state, m)

  let brows = groomEyebrows(collider, m.leftEye, m.rightEye, state.browLift,
                            strandsPerBrow = 420, targetMesh = addr headMesh)
  art.put(headRoot, "skin", headMesh, skinFinish)
  art.pieces[^1].anatomy=anatomy
  # The swept cast groom exposes more of the ear than the draped portrait.
  let swept = bindMesh!=nil and hairStrands==0
  let earX = if swept:0.067'f32 else:0.0685'f32
  let earZ = if swept: -0.009'f32 else: -0.016'f32
  let flare = if swept:31'f32 else:18'f32
  art.put(headRoot, "rightEar", rightEar, skinFinish,
          moveBy(earX,-0.008,earZ)*yaw(degrees(-flare).toRadians)*pitch(degrees(-16).toRadians))
  art.put(headRoot, "leftEar", leftEar, skinFinish,
          moveBy(-earX,-0.008,earZ)*yaw(degrees(flare).toRadians)*pitch(degrees(-16).toRadians))
  for i,eye in sight:
    let side = 2*i.float32-1
    let name = if i==0:"leftEye" else:"rightEye"
    let center = if i==0:m.leftEye else:m.rightEye
    let seed = 307'u32+52*i.uint32
    if withGlobe:
      art.addEyeUnit(headRoot,name,center,m.globeR,eye.yaw,eye.pitch,eye.blink,
        irisFinish,hairFinish,seed=seed,side=side)
    else:
      art.addEyeSocket(headRoot,name,center,m.globeR,eye.blink,seed,side)
  art.put(headRoot, "eyebrows", brows, hairFinish)
  let vellus = groomVellusHair(headMesh, m.leftEye, m.rightEye, strandCount = 2200,bindMesh=bindMesh)
  if vellus.curveSegments.len > 0:
    art.put(headRoot, "vellus", vellus, vellusHair())
  if hairStrands > 0:
    let hair = groomScalpHair(collider, m.headCenter, strandCount = hairStrands)
    art.put(headRoot, "hair", hair, hairFinish)
    let baby = groomBabyHairs(collider, m.headCenter, strandCount = min(380, max(60, hairStrands div 24)))
    art.put(headRoot, "babyHairs", baby, hairFinish)

func portraitAnatomy*(mesh:Mesh,m:HeadMetrics,anchors:FaceAnchors):ref FaceAnatomy =
  fitAnatomy(mesh.vertices,[m.leftEye,m.rightEye],anchors)

proc addHumanHead*(art: var Sculpture, parent: Mount, name: string, state: HeadState,
                   m = DefaultHeadMetrics, cells = 84, hairStrands = 9000,
                   skinFinish: Finish = portraitSkin(), hairFinish: Finish = humanHair(),
                   irisFinish: Finish = eyeIris(), subdivLevels = 3, rhythm = faceRhythm()) =
  ## Assemble a complete, coordinated, watertight human head & bust:
  ## Catmull-Clark edge-loop subdivided SSS head + FACS Action Units + sculpted ears +
  ## twin coupled refractive IOR=1.376 eyes + native Embree curve eyelashes, eyebrows,
  ## and collision-draped scalp hair — all driven by one `HeadState`.
  discard cells
  var active=state
  var reflex:Reflex
  if not art.stillFaces:
    var key=faceKey([m.headCenter,m.leftEye,m.rightEye,irisFinish.base])
    for ch in name:key=(key xor uint32(ord(ch)))*16777619'u32
    reflex=rhythm.reflexAt(art.tick,key)
    let available=1-ease(0,0.65,state.blink)
    active.blink+=(reflex.lid[0]+reflex.lid[1]+0.45*(reflex.squeeze[0]+reflex.squeeze[1]))*0.5*available
    active.gazeYawDeg+=reflex.yawDeg*available
    active.gazePitchDeg+=reflex.pitchDeg*available
  let headPose = moveBy(0, (state.breathPhase - 0.5'f32) * 0.004'f32, 0) *
                 yaw(degrees(state.headYawDeg).toRadians) *
                 pitch(degrees(-state.headPitchDeg).toRadians) *
                 roll(degrees(state.headRollDeg).toRadians)
  let headRoot = parent.child(name, headPose)
  var anchors:FaceAnchors
  var headMesh = buildSubdivHeadMesh(active,m,levels=subdivLevels,anchors=addr anchors)
  if reflex.press!=0 or reflex.pull!=[0'f32,0'f32]:
    let fit=portraitAnatomy(headMesh,m,anchors)
    for v in headMesh.vertices.mitems:
      let d=reflex.lipMotion(fit[].lipSpace(v.rawVec3))
      v=Point[Local](v.rawVec3+d*(1-ease(0,0.3,state.smile)))
    headMesh.recomputeNormals()
  let sight:PortraitEye = (active.gazeYawDeg,active.gazePitchDeg,active.blink)
  art.addPortraitParts(headRoot,headMesh,active,m,[sight,sight],skinFinish,
    hairFinish,irisFinish,hairStrands)
