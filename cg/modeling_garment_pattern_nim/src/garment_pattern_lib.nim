## Parametric Garment Pattern Algebra & Flared Pleated Skirt Geometry.
##
## Coordinate Frame Convention:
##   - 3D Cartesian Space: Right-handed Y-up metres (+X = wearer's left, +Y = up, +Z = forward).
##   - Torso Cylindrical UV Space:
##       * `u in [0, 1]` wraps counter-clockwise around the torso (`angle = -2*pi*u`):
##           u = 0.0 / 1.0 -> center front chest (+Z)
##           u = 0.25      -> right side / right shoulder (-X)
##           u = 0.50      -> center back (-Z)
##           u = 0.75      -> left side / left shoulder (+X)
##       * `v in [0, 1]` descends top-to-bottom:
##           v = 0.00      -> collar neck base
##           v ~ 0.14..0.24 -> shoulder ridge / upper yoke
##           v ~ 0.42..0.48 -> underarm / axilla line
##           v ~ 0.72..0.76 -> natural waist
##           v = 1.00      -> full hip hem
##   - Sleeve Tube UV Space: `v = 0` at shoulder armscye, `v = 1` at wrist cuff.
##   - Lower Limb Tube UV Space: `v = 0` at ankle cuff, `v = 1` at upper thigh / crotch join.
import std/math

type
  Vec2f* = array[2, float32]
  Vec3f* = array[3, float32]

  NecklineKind* = enum
    nkCrew        ## Classic rounded athletic/tee crew neck.
    nkVNeck       ## Tailored or evening deep front V-neck.
    nkScoop       ## Wide athletic scoop neckline.
    nkBoat        ## Wide horizontal bateau neckline across collarbones.
    nkHalter      ## High front halter neck with diagonally cut bare shoulders & open upper back.
    nkRacerback   ## Athletic front scoop paired with deep Y-shaped racerback shoulder-blade cutouts.

  SleeveCutKind* = enum
    slNone        ## Sleeveless tailored armhole (dresses, swimwear, vests).
    slRacerTank   ## Deep athletic muscle-tank armhole exposing deltoids and lateral torso.
    slCap         ## Short shoulder cap sleeve.
    slShortTee    ## Classic mid-bicep short tee / dri-fit athletic sleeve.
    slThreeQuarter ## Forearm 3/4 sleeve.
    slFull        ## Full-length wrist sleeve.

  HemStyleKind* = enum
    hmCrop        ## Cropped torso hem above natural waist.
    hmWaist       ## Waist-length athletic / fitted hem.
    hmHip         ## Standard hip-length tee / tank / tunic hem.
    hmMiniSkirt   ## Waist-anchored bodice joined to a mini skirt (~0.40 m).
    hmMidiSkirt   ## Waist-anchored bodice joined to a mid-calf pleated skirt (~0.68 m).
    hmFloorGown   ## Waist-anchored bodice joined to a floor-length pleated gown (~0.98 m).

  LowerCutKind* = enum
    lcNone               ## No lower trouser/short shell (e.g. open dress/gown over bare legs).
    lcSwimBrief          ## Brief / high-cut swim bottom (`v >= 0.86`).
    lcSwimTrunk          ## Fitted mid-upper-thigh swim trunks (`v >= 0.74`).
    lcAthleticShort      ## Mid-thigh running / gym shorts (`v >= 0.58`).
    lcCompressionLegging ## Full-length fitted compression leggings (`v >= 0.04`).
    lcTrouser            ## Full tailored trouser leg (`v >= 0.0`).

  GarmentCutSpec* = object
    neckline*: NecklineKind
    sleeves*: SleeveCutKind
    hem*: HemStyleKind
    lower*: LowerCutKind
    neckDepth*: float32      ## Extra front neckline drop in UV v-units (0.0 = default).
    armholeDepth*: float32   ## Extra armhole drop in UV v-units (0.0 = default).
    skirtLengthM*: float32   ## Override skirt drop length in metres (<= 0 uses hem default).
    skirtFlareM*: float32    ## Radial flare added at skirt bottom hem in metres.
    pleatCount*: int         ## Number of vertical accordion/box pleats around skirt circumference.
    pleatDepthM*: float32    ## Radial amplitude of each skirt pleat in metres.

  CutBoundaryKind* = enum
    cbInterior
    cbNeckline
    cbArmhole
    cbHem

  CutoutSample* = object
    keep*: bool
    edgeDist*: float32       ## Signed distance into kept cloth (positive inside, negative cut out).
    boundary*: CutBoundaryKind

  SleeveCutRange* = object
    active*: bool
    vMax*: float32           ## Keep sleeve vertices with `v <= vMax`.

  LowerCutRange* = object
    active*: bool
    vMin*: float32           ## Keep trouser leg vertices with `v >= vMin`.
    easeScale*: float32      ## Multiplicative ease factor (tighter for compression/swim).

  RawSkirtMesh* = object
    vertices*: seq[Vec3f]
    normals*: seq[Vec3f]
    uvs*: seq[Vec2f]
    triangles*: seq[array[3, int32]]

const
  TwoPi* = 2.0'f32 * PI.float32

func clampf(x, lo, hi: float32): float32 {.inline.} =
  if x < lo: lo elif x > hi: hi else: x

func smooth01(e0, e1, x: float32): float32 {.inline.} =
  let t = clampf((x - e0) / (e1 - e0), 0.0'f32, 1.0'f32)
  t * t * (3.0'f32 - 2.0'f32 * t)

func vAdd(a, b: Vec3f): Vec3f {.inline.} =
  [a[0] + b[0], a[1] + b[1], a[2] + b[2]]

func vSub(a, b: Vec3f): Vec3f {.inline.} =
  [a[0] - b[0], a[1] - b[1], a[2] - b[2]]

func vScale(a: Vec3f, s: float32): Vec3f {.inline.} =
  [a[0] * s, a[1] * s, a[2] * s]

func vCross(a, b: Vec3f): Vec3f {.inline.} =
  [a[1] * b[2] - a[2] * b[1],
   a[2] * b[0] - a[0] * b[2],
   a[0] * b[1] - a[1] * b[0]]

func vLen(a: Vec3f): float32 {.inline.} =
  sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])

func vNorm(a: Vec3f): Vec3f {.inline.} =
  let l = vLen(a)
  if l > 1e-7'f32: vScale(a, 1.0'f32 / l) else: [0.0'f32, 1.0'f32, 0.0'f32]

func wrapU01(u: float32): float32 {.inline.} =
  result = u - floor(u)
  if result < 0.0'f32: result += 1.0'f32

func angularDistU(u, target: float32): float32 {.inline.} =
  ## Shortest circular distance on [0, 1) between u and target (in [0, 0.5]).
  let d = abs(wrapU01(u) - wrapU01(target))
  min(d, 1.0'f32 - d)

func defaultSkirtLength*(hem: HemStyleKind): float32 =
  ## Standard skirt drop length in metres from the waist ring.
  case hem
  of hmMiniSkirt: 0.40'f32
  of hmMidiSkirt: 0.70'f32
  of hmFloorGown: 0.98'f32
  else: 0.0'f32

func hasSkirt*(hem: HemStyleKind): bool {.inline.} =
  hem in {hmMiniSkirt, hmMidiSkirt, hmFloorGown}

func torsoHemV*(hem: HemStyleKind): float32 =
  ## Maximum torso UV `v` kept on the bodice shell.
  case hem
  of hmCrop: 0.66'f32
  of hmWaist: 0.80'f32
  of hmHip: 0.97'f32
  of hmMiniSkirt, hmMidiSkirt, hmFloorGown: 0.76'f32

func evaluateSleeveCut*(spec: GarmentCutSpec): SleeveCutRange =
  ## Returns whether sleeves are rendered and the UV `vMax` cutoff (0 = shoulder, 1 = wrist).
  case spec.sleeves
  of slNone, slRacerTank: SleeveCutRange(active: false, vMax: 0.0'f32)
  of slCap: SleeveCutRange(active: true, vMax: 0.19'f32)
  of slShortTee: SleeveCutRange(active: true, vMax: 0.41'f32)
  of slThreeQuarter: SleeveCutRange(active: true, vMax: 0.72'f32)
  of slFull: SleeveCutRange(active: true, vMax: 1.0'f32)

func evaluateLowerCut*(spec: GarmentCutSpec): LowerCutRange =
  ## Returns whether lower trouser/short shells are rendered and the UV `vMin` cutoff
  ## (`v = 0` at ankle, `v = 1` at upper thigh / crotch join).
  case spec.lower
  of lcNone: LowerCutRange(active: false, vMin: 1.0'f32, easeScale: 1.0'f32)
  of lcSwimBrief: LowerCutRange(active: true, vMin: 0.86'f32, easeScale: 0.35'f32)
  of lcSwimTrunk: LowerCutRange(active: true, vMin: 0.74'f32, easeScale: 0.55'f32)
  of lcAthleticShort: LowerCutRange(active: true, vMin: 0.58'f32, easeScale: 0.85'f32)
  of lcCompressionLegging: LowerCutRange(active: true, vMin: 0.04'f32, easeScale: 0.35'f32)
  of lcTrouser: LowerCutRange(active: true, vMin: 0.0'f32, easeScale: 1.0'f32)

func necklineThresholdV(spec: GarmentCutSpec, uWrap: float32): float32 =
  let dFront = angularDistU(uWrap, 0.0'f32)  # 0 at center front
  let dBack = angularDistU(uWrap, 0.50'f32)  # 0 at center back
  let extra = clampf(spec.neckDepth, -0.05'f32, 0.22'f32)
  # At the shoulder crest (u = 0.25 / 0.75), v ~ 0.085 sits cleanly at the inner shoulder
  # so a continuous ~5 cm strap (v in [0.085..0.175]) wraps all the way over the top of
  # the shoulder from front chest to upper back!
  let strapInnerV = if spec.sleeves in {slNone, slRacerTank}: 0.085'f32 else: 0.055'f32
  case spec.neckline
  of nkCrew:
    let frontDrop = 0.065'f32 * (1.0'f32 - smooth01(0.0'f32, 0.15'f32, dFront))
    let backDrop = 0.025'f32 * (1.0'f32 - smooth01(0.0'f32, 0.13'f32, dBack))
    strapInnerV + frontDrop + backDrop + extra * (1.0'f32 - smooth01(0.0'f32, 0.17'f32, dFront))
  of nkVNeck:
    # Couture V-neck descending gracefully from real over-the-shoulder straps
    let vFrac = clampf(1.0'f32 - dFront / 0.165'f32, 0.0'f32, 1.0'f32)
    let frontV = pow(vFrac, 1.12'f32)
    let backDip = 0.145'f32 * (1.0'f32 - smooth01(0.0'f32, 0.17'f32, dBack))
    strapInnerV + (0.265'f32 + extra) * frontV + backDip
  of nkScoop:
    let frontScoop = (0.195'f32 + extra) * (1.0'f32 - smooth01(0.0'f32, 0.185'f32, dFront))
    let backScoop = 0.145'f32 * (1.0'f32 - smooth01(0.0'f32, 0.18'f32, dBack))
    strapInnerV + frontScoop + backScoop
  of nkBoat:
    let frontBoat = (0.095'f32 + extra) * (1.0'f32 - smooth01(0.0'f32, 0.21'f32, dFront))
    let backBoat = 0.085'f32 * (1.0'f32 - smooth01(0.0'f32, 0.21'f32, dBack))
    (strapInnerV + 0.025'f32) + frontBoat + backBoat
  of nkHalter:
    let sideOpen = smooth01(0.060'f32, 0.22'f32, dFront)
    0.090'f32 + (0.285'f32 + extra * 0.5'f32) * sideOpen
  of nkRacerback:
    # Athletic front scoop + Y-shaped cutouts over shoulder blades, keeping continuous
    # over-the-shoulder straps at u = 0.25 / 0.75 intact!
    let frontScoop = (0.185'f32 + extra) * (1.0'f32 - smooth01(0.0'f32, 0.180'f32, dFront))
    let dBlade = min(angularDistU(uWrap, 0.39'f32), angularDistU(uWrap, 0.61'f32))
    let bladeCut = 0.290'f32 * (1.0'f32 - smooth01(0.015'f32, 0.080'f32, dBlade))
    let backNeck = 0.085'f32 * (1.0'f32 - smooth01(0.0'f32, 0.10'f32, dBack))
    strapInnerV + frontScoop + bladeCut + backNeck

func armholeSignedDist(spec: GarmentCutSpec, uWrap, v: float32): float32 =
  ## Closed anatomical oval armhole centered on the arm exit (`u = 0.25 / 0.75`, `v ~ 0.34`).
  ## Crucially preserves `v < vTop` (`v in [0.085..0.175]`) at `u = 0.25 / 0.75` so every
  ## sleeveless tank, swimsuit, and dress has real, continuous over-the-shoulder straps!
  if spec.sleeves notin {slNone, slRacerTank}:
    return 1.0'f32
  let dShoulder = min(angularDistU(uWrap, 0.25'f32), angularDistU(uWrap, 0.75'f32))
  let extra = clampf(spec.armholeDepth, -0.04'f32, 0.16'f32)
  let (halfU, vTop, vBot) =
    if spec.sleeves == slRacerTank:
      (0.115'f32, 0.165'f32, 0.525'f32 + extra)
    else:
      (0.092'f32, 0.175'f32, 0.475'f32 + extra)
  let vMid = 0.5'f32 * (vTop + vBot)
  let halfV = max(0.06'f32, 0.5'f32 * (vBot - vTop))
  let nu = dShoulder / halfU
  let nv = (v - vMid) / halfV
  let rNorm = sqrt(nu * nu + nv * nv)
  (rNorm - 1.0'f32) * min(halfU, halfV)

func evaluateTorsoCutout*(spec: GarmentCutSpec, u, v: float32): CutoutSample =
  ## Evaluates whether torso cloth point `(u, v)` is kept or carved away, plus signed edge distance.
  let uWrap = wrapU01(u)
  let vClamped = clampf(v, 0.0'f32, 1.0'f32)
  let dNeck = vClamped - necklineThresholdV(spec, uWrap)
  let dArm = armholeSignedDist(spec, uWrap, vClamped)
  let dHem = torsoHemV(spec.hem) - vClamped

  var minD = dNeck
  var bKind = cbNeckline
  if dArm < minD:
    minD = dArm
    bKind = cbArmhole
  if dHem < minD:
    minD = dHem
    bKind = cbHem

  CutoutSample(
    keep: minD >= 0.0'f32,
    edgeDist: minD,
    boundary: if minD < 0.035'f32: bKind else: cbInterior
  )

func validateCutSpec*(spec: GarmentCutSpec): bool =
  ## Validates parametric garment pattern bounds before geometry generation.
  if spec.skirtFlareM < 0.0'f32 or spec.skirtFlareM > 1.2'f32: return false
  if spec.pleatCount < 0 or spec.pleatCount > 72: return false
  if spec.pleatDepthM < 0.0'f32 or spec.pleatDepthM > 0.12'f32: return false
  if spec.neckDepth < -0.05'f32 or spec.neckDepth > 0.25'f32: return false
  if spec.armholeDepth < -0.05'f32 or spec.armholeDepth > 0.22'f32: return false
  true

func generateSkirtGrid*(waistPts: openArray[Vec3f], waistNormals: openArray[Vec3f],
                        lengthM, flareM: float32, pleatCount: int, pleatDepthM: float32,
                        legSwingL, legSwingR: float32, rows = 28): RawSkirtMesh =
  ## Generates a flowing pleated skirt or evening gown mesh descending from a closed
  ## live-simulated waist ring (`waistPts`, ordered around the waist).
  ##
  ## Dynamic leg-stride clearance (`legSwingL`, `legSwingR` in metres of knee/shin Z-advance
  ## relative to pelvis) kicks the front/back skirt pleats smoothly outward so walking knees
  ## and shins billow the fabric realistically without ever poking through!
  let cols = waistPts.len
  if cols < 8 or rows < 2 or lengthM <= 0.01'f32:
    return RawSkirtMesh()

  var waistCenter: Vec3f = [0.0'f32, 0.0'f32, 0.0'f32]
  for i in 0 ..< cols:
    waistCenter = vAdd(waistCenter, waistPts[i])
  waistCenter = vScale(waistCenter, 1.0'f32 / cols.float32)

  # Ensure consistent ring winding so triangle normals face strictly outward!
  var signedArea = 0.0'f32
  for i in 0 ..< cols:
    let p0 = vSub(waistPts[i], waistCenter)
    let p1 = vSub(waistPts[(i + 1) mod cols], waistCenter)
    signedArea += p0[0] * p1[2] - p0[2] * p1[0]
  let flipWinding = signedArea < 0.0'f32

  let strideCols = cols + 1 # duplicate seam column for clean UV wrap 0 -> 1
  let totalVerts = strideCols * (rows + 1)
  result.vertices = newSeq[Vec3f](totalVerts)
  result.normals = newSeq[Vec3f](totalVerts)
  result.uvs = newSeq[Vec2f](totalVerts)

  for r in 0 .. rows:
    let vf = r.float32 / rows.float32
    # Sleek tailored A-line curve: slim through upper hip so swinging arms clear cleanly,
    # opening into graceful pleated fullness below mid-thigh!
    let bell = pow(vf, 1.52'f32)
    let pleatEnv = smooth01(0.08'f32, 0.44'f32, vf)
    let hemSway = vf * vf
    for c in 0 .. cols:
      let ci = c mod cols
      let uf = c.float32 / cols.float32
      let basePt = waistPts[ci]
      var radial = [basePt[0] - waistCenter[0], 0.0'f32, basePt[2] - waistCenter[2]]
      let radLen = vLen(radial)
      let outDir =
        if radLen > 1e-4'f32: vScale(radial, 1.0'f32 / radLen)
        elif ci < waistNormals.len: vNorm([waistNormals[ci][0], 0.0'f32, waistNormals[ci][2]])
        else: [0.0'f32, 0.0'f32, 1.0'f32]

      # Crisp knife/accordion pleat wave around circumference
      let pleatWave =
        if pleatCount > 0 and pleatDepthM > 0.0'f32:
          let ph = TwoPi * uf * pleatCount.float32
          (cos(ph) + 0.24'f32 * cos(2.0'f32 * ph)) * pleatDepthM * pleatEnv
        else:
          0.0'f32

      # Subtle natural hem undulation & fabric hang
      let hangRipple = 0.006'f32 * sin(TwoPi * uf * 5.0'f32 + 0.7'f32) * hemSway

      # Dynamic leg-stride push: left leg sits at +X (outDir[0] > 0), right leg at -X (outDir[0] < 0).
      # Forward knee/shin advance pushes the front cloth (+Z) outward; trailing leg pulls rear (-Z).
      let leftW = smooth01(-0.18'f32, 0.35'f32, outDir[0])
      let rightW = smooth01(-0.18'f32, 0.35'f32, -outDir[0])
      let localSwing = legSwingL * leftW + legSwingR * rightW
      let frontW = max(0.0'f32, outDir[2])
      let backW = max(0.0'f32, -outDir[2])
      let kneeZone = sin(clampf(vf * 1.15'f32, 0.0'f32, 1.0'f32) * PI.float32)
      let strideZ =
        (if localSwing > 0.0'f32: localSwing * 0.92'f32 * frontW * (0.35'f32 + 0.65'f32 * vf)
         else: localSwing * 0.75'f32 * backW * (0.35'f32 + 0.65'f32 * vf)) +
        abs(localSwing) * 0.16'f32 * kneeZone * frontW
      let strideOut = abs(localSwing) * 0.22'f32 * (0.30'f32 + 0.70'f32 * vf) * (frontW + 0.5'f32 * backW)

      # Slight anisotropic flare: slimmer at sides (±X) so swinging hands hang completely clear,
      # fuller front/back (±Z) for elegant walking-stride knee room!
      let sideMask = outDir[0] * outDir[0]
      let anisoFlare = flareM * (1.08'f32 - 0.34'f32 * sideMask)
      let rExtra = anisoFlare * bell + pleatWave + hangRipple + strideOut
      let dropY = lengthM * vf - 0.012'f32 * abs(localSwing) * frontW * vf

      let pt: Vec3f = [
        basePt[0] + outDir[0] * rExtra,
        basePt[1] - dropY,
        basePt[2] + outDir[2] * rExtra + strideZ
      ]
      let idx = r * strideCols + c
      result.vertices[idx] = pt
      result.uvs[idx] = [uf, vf]

  # Build indexed triangles with consistent outward winding
  result.triangles = newSeqOfCap[array[3, int32]](cols * rows * 2)
  for r in 0 ..< rows:
    for c in 0 ..< cols:
      let i00 = int32(r * strideCols + c)
      let i10 = int32(r * strideCols + c + 1)
      let i01 = int32((r + 1) * strideCols + c)
      let i11 = int32((r + 1) * strideCols + c + 1)
      if flipWinding:
        result.triangles.add [i00, i01, i11]
        result.triangles.add [i00, i11, i10]
      else:
        result.triangles.add [i00, i11, i01]
        result.triangles.add [i00, i10, i11]

  # Accumulate smooth vertex normals (and verify outward orientation!)
  var accum = newSeq[Vec3f](totalVerts)
  for tri in result.triangles:
    let p0 = result.vertices[tri[0]]
    let p1 = result.vertices[tri[1]]
    let p2 = result.vertices[tri[2]]
    let fn = vCross(vSub(p1, p0), vSub(p2, p0))
    accum[tri[0]] = vAdd(accum[tri[0]], fn)
    accum[tri[1]] = vAdd(accum[tri[1]], fn)
    accum[tri[2]] = vAdd(accum[tri[2]], fn)

  # Stitch seam column normals (c = 0 and c = cols) for zero lighting seam
  for r in 0 .. rows:
    let i0 = r * strideCols
    let iEnd = r * strideCols + cols
    let merged = vAdd(accum[i0], accum[iEnd])
    accum[i0] = merged
    accum[iEnd] = merged

  # Check average radial alignment of normals; flip triangles + normals if inverted
  var radialDot = 0.0'f32
  for r in 1 .. rows:
    for c in 0 ..< cols:
      let idx = r * strideCols + c
      let p = result.vertices[idx]
      let outV = [p[0] - waistCenter[0], 0.0'f32, p[2] - waistCenter[2]]
      radialDot += accum[idx][0] * outV[0] + accum[idx][2] * outV[2]

  if radialDot < 0.0'f32:
    for i in 0 ..< result.triangles.len:
      swap(result.triangles[i][1], result.triangles[i][2])
    for i in 0 ..< totalVerts:
      result.normals[i] = vNorm(vScale(accum[i], -1.0'f32))
  else:
    for i in 0 ..< totalVerts:
      result.normals[i] = vNorm(accum[i])
