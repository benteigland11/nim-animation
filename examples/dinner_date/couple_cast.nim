## Brand-new hyper-realistic young adult couple ("Table for Two"):
##   - Lucas (~26yo handsome traditional white man, midnight-navy tailored evening blazer
##     with eased responsive shoulders + open crisp white dress shirt)
##   - Claire (~25yo beautiful traditional white woman, shoulder-length honey-golden waves,
##     fitted burgundy scoop-neck evening dress bodice via `bodices.finishBodice` + anatomical
##     `bodySurface(..., area = SkinArea.neckline)`, pearl drop earrings & collarbone pendant,
##     chin-rest face landmarks, and fixed-topology bare forearm bridge)
##
## Exports both the modern fitted-seated pipeline (`bakeSeatedCoupleTakes`, `bakeSeatedLucasTake`,
## `bakeSeatedClaireTake`, `emitLucasFitted`, `emitClaireFitted`, `seatedHandAnchors`,
## `emitBareForearmBridge`) and backward-compatible single-frame `emitLucas` / `emitClaire`.
import std/[math, options, strutils, tables]
import sculpt/[
  cinema, casting, skinfinish, coiffure, tailoring, subtext,
  cheeks, laughter, speech, speechmotion, handrig, bodices,
  wardroberack, garment_algebra, anatomyview, collars, dermis,
  fittedcast, human, procession
]
import ../outskirts/[adult, principals]

export casting, tailoring, subtext, cheeks, laughter, speech, speechmotion,
       handrig, bodices, fittedcast

# ---------------------------------------------------------------------------
# 1. Fresh Hair Grooms & Candlelight Dermis Programs
# ---------------------------------------------------------------------------

const
  lucasHair* = groom:
    taper(guardMm = 9.5, crownMm = 46, frontMm = 64, fade = 0.22, flow = parted, whorl = -0.35)
    texture looseWaves
    part left
    density 1.00
    layers 0.45
    clumping 0.90
    frizz 0.03
    flyaways 0.004
    recession 0.02
    seed 4121

  claireHair* = groom:
    cut shoulderLength
    lengthMm 355
    texture looseWaves
    part left
    density 0.90
    layers 0.56
    clumping 0.74
    frizz 0.13
    flyaways 0.024
    highlights honey
    motion natural
    seed 8317

  candleDermisLucas* = DermisProfile(
    pigment: 0.96'f32, vessels: 1.08'f32, relief: 0.92'f32, oil: 1.12'f32, depth: 1.06'f32
  )
  candleDermisClaire* = DermisProfile(
    pigment: 0.88'f32, vessels: 1.14'f32, relief: 0.84'f32, oil: 1.15'f32, depth: 1.10'f32
  )

skinProgram lucasCandleDermis, candleDermisLucas
skinProgram claireCandleDermis, candleDermisClaire
bodySkinProgram claireBodyDermis, candleDermisClaire

# ---------------------------------------------------------------------------
# 2. Brand-New Face Designs (Lucas ~26yo & Claire ~25yo)
# ---------------------------------------------------------------------------

const
  lucasDesign* = faceDesign(
    structure = FacialStructure(
      breadth: 0.14, temples: 0.08, fullness: -0.06, chinLength: 0.12,
      noseLength: 0.04, bridge: 0.22, mouthWidth: 0.08, cupid: 0.18,
      bowWidth: 0.04, corners: 0.12, upperHeight: 0.04, lowerHeight: 0.06,
      philtrum: -0.04, earFlare: -0.18, lobes: -0.10, aging: -0.22
    ),
    shape = FaceShape(
      jaw: 0.34, chin: 0.20, cleft: 0.05, angular: 0.22, cheekbones: 0.26,
      hollow: 0.10, noseWidth: -0.14, nostrils: -0.08, noseTip: -0.04,
      noseDepth: 0.04, crook: 0.0, brow: 0.16, asymmetry: 0.04,
      lip: 0.06, lowerLip: 0.12, smileLines: 0.06, underEye: -0.06
    ),
    brow = BrowStyle(
      tint: vec3(0.036, 0.022, 0.014),
      thickness: 0.96, archMm: 0.4, heightMm: -0.8, spreadMm: 0.4
    ),
    hair = vec3(0.048, 0.026, 0.014),
    haircut = lucasHair,
    iris = vec3(0.08, 0.14, 0.17),
    spacingMm = 0.8,
    tiltDeg = 0.6,
    maturity = 0.22,
    stubbleMm = 0.35,
    lidLift = [0.04'f32, 0.035'f32],
    orbit = OrbitFit(heightMm: 0.4, depthMm: 0.35, lidBias: 0.0),
    neck = neckShape(0.95, 0.88, 5.0),
    pattern = SkinPattern(seed: 4121, freckles: 0.08, flush: 0.15),
    tint = vec3(0.92, 0.86, 0.80)
  )

  claireDesign* = faceDesign(
    structure = FacialStructure(
      breadth: -0.14, temples: -0.06, fullness: 0.08, chinLength: -0.08,
      noseLength: -0.08, bridge: 0.14, mouthWidth: 0.04, cupid: 0.36,
      bowWidth: -0.08, corners: 0.22, upperHeight: 0.10, lowerHeight: 0.14,
      philtrum: -0.10, earFlare: -0.22, lobes: -0.12, aging: -0.28
    ),
    shape = FaceShape(
      jaw: -0.34, chin: 0.04, cleft: 0.0, angular: -0.18, cheekbones: 0.42,
      hollow: 0.06, noseWidth: -0.28, nostrils: -0.16, noseTip: -0.12,
      noseDepth: -0.16, crook: 0.0, brow: -0.06, asymmetry: 0.04,
      lip: 0.28, lowerLip: 0.26, smileLines: 0.04, underEye: -0.08
    ),
    brow = BrowStyle(
      tint: vec3(0.082, 0.048, 0.024),
      thickness: 0.72, archMm: 2.2, heightMm: 1.4, spreadMm: 0.8
    ),
    hair = vec3(0.170, 0.105, 0.048),
    haircut = claireHair,
    iris = vec3(0.09, 0.18, 0.14),
    spacingMm = 1.2,
    tiltDeg = 1.8,
    maturity = 0.18,
    stubbleMm = 0.0,
    lidLift = [0.065'f32, 0.070'f32],
    orbit = OrbitFit(heightMm: 0.8, depthMm: 0.25, lidBias: 0.04),
    neck = neckShape(0.81, 0.80, 4.0),
    pattern = SkinPattern(seed: 8317, freckles: 0.10, flush: 0.28),
    tint = vec3(0.95, 0.89, 0.84)
  )

# ---------------------------------------------------------------------------
# 3. Calibrated Anatomy & Modern Fitted Evening Wardrobe Specifications
# ---------------------------------------------------------------------------

const
  # Lucas (~26yo athletic lean build, compact zero-projection torso block)
  lucasTorsoBuild* = TorsoBuild.compact
  lucasTorsoGrade* = fittedTorso(
    TorsoBuild.compact, sockets = 362, eyeToSocket = 245, upperArm = 302, forearm = 248,
    chest = 306, waist = 304, eyeToHem = 734, hips = 342
  ).fitHips(232, 578).fitNeck(382)

  lucasWalkStyle* = walkStyle(
    0.562'f32, 0.21'f32, 0.24'f32, 0.057'f32, scale = 1.0'f32,
    grade = lucasTorsoGrade,
    balance = strideBalance(follow = 0.90'f32),
    carriage = armCarriage(lead = 0.062'f32, room = 29'f32)
  ).standingFit(1643, 908, 493)

  lucasFit* = fitProfile(
    chest = 17, waist = 7, hem = 11, front = 9, blade = 11, shortenFront = 8,
    sleeve = 4, crown = 2.92, underarm = 5.39, scye = 0.55, roll = 8
  )

  lucasBlazerSwatch* = suiting(
    vec3(0.008, 0.020, 0.052),
    SuitWeave.twill,
    weight = 1.08,
    flex = 0.86,
    roughness = 0.78,
    sheen = 0.24
  )

  lucasBlazerPattern* = easedCut(cutPattern(23, 24, 26, 3.03, 5.85, 0.61, 9.0), 6, 11, 5)
    .withCanvas(7, 3, 27)
    .withSuitFinish(quarterRise = 44, cuffShow = 10, collarRoll = 8)

  lucasOutfit* = makeOutfit(
    garment(CoatCut.tweed, lucasBlazerPattern, support = ShoulderSupport.responsive),
    lucasFit,
    lucasBlazerSwatch,
    trousers = vec3(0.009, 0.018, 0.044),
    shoes = vec3(0.018, 0.015, 0.014),
    detail = GarmentDetail.evening
  )

  # Claire (~25yo slender feminine proportions, calibrated `miraBlock` regular torso + scoop bodice)
  claireTorsoBuild* = TorsoBuild.regular
  claireTorsoGrade* = fittedTorso(
    TorsoBuild.regular, sockets = 318, eyeToSocket = 235, upperArm = 276, forearm = 226,
    chest = 272, waist = 232, eyeToHem = 693, hips = 364
  ).fitHips(224, 555).fitNeck(315).withFigure(figureShape(48, 151, 154, -23, 0.83))

  claireWalkStyle* = walkStyle(
    0.505'f32, 0.14'f32, 0.195'f32, 0.024'f32, scale = 1.0'f32,
    grade = claireTorsoGrade,
    carriage = armCarriage(room = 38'f32, hang = 0.58'f32)
  ).standingFit(1555, 853, 466)

  claireFit* = fitProfile(
    chest = 12, waist = 9, hem = 10, front = 10, blade = 10, shortenFront = 3,
    sleeve = 5, crown = 2.92, underarm = 5.36, scye = 0.59, roll = 4
  )

  claireDressSwatch* = suiting(
    vec3(0.115, 0.008, 0.024),
    SuitWeave.plain,
    weight = 0.80,
    flex = 1.42,
    roughness = 0.54,
    sheen = 0.34
  )

  claireDressPattern* = patterns[CoatCut.pullover]
    .withSleeveLength(SleeveLength.full)
    .withPrincess(princessCut(intake = 8, balance = 12, flare = 24, band = 26))

  claireEveningBodice* = bodice:
    neck BodiceNeck.scoop
    depth 0.12

  claireOutfit* = makeOutfit(
    garment(CoatCut.pullover, claireDressPattern, support = ShoulderSupport.responsive),
    claireFit,
    claireDressSwatch,
    trousers = vec3(0.105, 0.007, 0.022),
    shoes = vec3(0.060, 0.012, 0.018),
    detail = GarmentDetail.standard
  )

  # Canonical seated floor-seat geometry satisfying `humanFrame.requireLegLimits` for both builds.
  coupleChairSeat* = floorSeat(
    0.163'f32, vec3(-0.15'f32, 0'f32, 0.54'f32), vec3(0.15'f32, 0'f32, 0.54'f32),
    [0.55'f32, 0.55'f32]
  )

  lucasSkinBase* = vec3(0.49, 0.275, 0.195)
  claireSkinBase* = vec3(0.49, 0.272, 0.194)

type
  CoupleCast* = object
    lucas*: CastFace
    claire*: CastFace
    lucasHandSkin*: Finish
    claireHandSkin*: Finish
    claireBodySkin*: Finish
    lucasBlazer*: Swatch
    claireDress*: Swatch
    claireEarLobes*: array[2, Vec3]    ## [right (-X), left (+X)] in head-local coords
    claireJawContactR*: Vec3           ## Head-local right (-X) jaw contact for propped chin-rest
    claireJawNormalR*: Vec3            ## Outward unit surface normal at `claireJawContactR`
    claireCheekContactR*: Vec3         ## Head-local right (-X) lower cheek contact for chin-rest fingers
    claireCheekNormalR*: Vec3          ## Outward unit surface normal at `claireCheekContactR`
    claireDecolletageRest*: seq[Vec3]  ## Legacy rest-pose decolletage coords for fallback `emitClaire`

  SeatedActorSample* = tuple[note: ActingPose, stance: Stance]
  SeatedActorTrack* = proc(t: Tick): SeatedActorSample {.closure, noSideEffect.}

  SeatedSkinBinding = object
    rest: seq[Vec3]
    masks: seq[array[2, float32]]

  SeatedActorTake* = ref object
    isClaire*: bool
    build*: TorsoBuild
    style*: WalkStyle
    outfit*: Outfit
    bodice*: BodicePattern
    human*: HumanTake
    drape*: DrapeRig
    acting*: ActingTrack
    start*: Tick
    last*: Tick
    still*: bool
    skinBindings: Table[string, SeatedSkinBinding]
    neckDye: Vec3
    bodyProgram: typeof(Finish().dermis)

  SeatedCoupleTakes* = object
    lucas*: SeatedActorTake
    claire*: SeatedActorTake

# ---------------------------------------------------------------------------
# 4. Internal Helpers (Ear-Lobe & Chin-Rest Landmarks, Jewelry & Legacy Fallback)
# ---------------------------------------------------------------------------

proc findEarLobes(m: Mesh): array[2, Vec3] =
  ## Measure exact ear-lobe base points on the neutral head mesh so drop
  ## earrings mount flush with zero floating or lobe clipping.
  var best: array[2, Vec3] = [vec3(-0.074'f32, -0.145'f32, -0.010'f32),
                              vec3( 0.074'f32, -0.145'f32, -0.010'f32)]
  var minY: array[2, float32] = [1e9'f32, 1e9'f32]
  for v in m.vertices:
    let p = v.rawVec3
    if abs(p[0]) > 0.068'f32 and p[2] in -0.038'f32 .. 0.008'f32 and p[1] in -0.165'f32 .. -0.095'f32:
      let side = if p[0] < 0'f32: 0 else: 1
      if p[1] < minY[side]:
        minY[side] = p[1]
        best[side] = p
  # Nudge 1.5 mm outward and 1.2 mm below lobe tip for stud seat.
  for s in 0..1:
    let sign = if s == 0: -1'f32 else: 1'f32
    result[s] = best[s] + vec3(sign * 0.0018'f32, -0.0010'f32, 0.0015'f32)

proc nearestFaceSurface(m: Mesh, target: Vec3, outwardHint: Vec3,
                        smoothRadiusM = 0.012'f32): tuple[pos, nrm: Vec3] =
  ## Find exact nearest outward-facing skin vertex on the neutral head mesh (ignoring
  ## inward-facing oral cavity or inner neck triangles) and Gaussian-smooth its outward
  ## normal over a small neighborhood so hand-to-face contact normals stay crisp and stable.
  let hint = safeUnit(outwardHint, vec3(-0.5'f32, 0'f32, 0.85'f32))
  let headCenter = vec3(0'f32, -0.120'f32, 0.0'f32)
  var bestIdx = -1
  var bestD2 = Inf.float32
  for i, v in m.vertices:
    let p = v.rawVec3
    let n = m.normals[i].rawVec3
    if dot(n, hint) <= 0.10'f32 or dot(n, safeUnit(p - headCenter, hint)) <= 0.10'f32:
      continue
    let d = p - target
    let d2 = dot(d, d)
    if d2 < bestD2:
      bestD2 = d2
      bestIdx = i
  doAssert bestIdx >= 0, "Failed to find outward-facing head surface vertex near landmark"
  let center = m.vertices[bestIdx].rawVec3
  let r2Max = smoothRadiusM * smoothRadiusM
  let sigma2 = (smoothRadiusM * 0.55'f32) * (smoothRadiusM * 0.55'f32)
  var nSum = vec3(0'f32, 0'f32, 0'f32)
  for i, v in m.vertices:
    let n = m.normals[i].rawVec3
    if dot(n, hint) <= 0.05'f32: continue
    let d = v.rawVec3 - center
    let d2 = dot(d, d)
    if d2 <= r2Max:
      let w = exp(-d2 / max(1e-8'f32, 2.0'f32 * sigma2))
      nSum = nSum + n * w
  let nrm = safeUnit(nSum, m.normals[bestIdx].rawVec3)
  (center, nrm)

proc measureChinRestLandmarks(role: Performer, m: Mesh): tuple[
    jawContactR, jawNormalR, cheekContactR, cheekNormalR: Vec3] =
  ## Sample Claire's anatomical right (-X) mandibular jaw and lower cheek on her neutral head
  ## mesh so propped-elbow chin-rest hand placement mates cleanly with zero face penetration.
  let rightSide = role.anatomy.side[0]
  let jawSeed = lerp(rightSide.jaw, role.anatomy.chin, 0.42'f32)
  let cheekSeed = lerp(rightSide.lowCheek, rightSide.cheek, 0.25'f32)
  let jawHit = nearestFaceSurface(m, jawSeed, vec3(-0.65'f32, -0.35'f32, 0.65'f32))
  let cheekHit = nearestFaceSurface(m, cheekSeed, vec3(-0.55'f32, 0.0'f32, 0.85'f32))
  (jawHit.pos, jawHit.nrm, cheekHit.pos, cheekHit.nrm)

type CoatGrid = object
  mesh: Mesh
  cols, rows: int

func makeCoatGrid(m: Mesh): CoatGrid =
  let c = round(1.0'f32 / m.uv[1][0]).int
  CoatGrid(mesh: m, cols: c, rows: m.vertices.len div c - 1)

func sampleGrid(g: CoatGrid, u, v, normalOffset: float32): tuple[pos, nrm: Vec3] =
  let x = (u - floor(u)) * g.cols.float32
  let y = clamp(v, 0'f32, 1'f32) * g.rows.float32
  let j = min(g.rows - 1, y.int)
  let i = x.int mod g.cols
  let iNext = (i + 1) mod g.cols
  let a = j * g.cols + i
  let b = j * g.cols + iNext
  let c = (j + 1) * g.cols + i
  let d = (j + 1) * g.cols + iNext
  let s = x - x.int.float32
  let t = y - j.float32
  template lerpV(va, vb, vc, vd: Vec3): Vec3 =
    let top = va + (vb - va) * s
    let bot = vc + (vd - vc) * s
    top + (bot - top) * t
  let p = lerpV(g.mesh.vertices[a].rawVec3, g.mesh.vertices[b].rawVec3,
                g.mesh.vertices[c].rawVec3, g.mesh.vertices[d].rawVec3)
  let n = safeUnit(lerpV(g.mesh.normals[a].rawVec3, g.mesh.normals[b].rawVec3,
                         g.mesh.normals[c].rawVec3, g.mesh.normals[d].rawVec3),
                   vec3(0'f32, 0'f32, 1'f32))
  (p + n * normalOffset, n)

func sampleThroatCollar(throatCollar: seq[Vec3], u, rowFrac: float32): Vec3 =
  let x = (u - floor(u)) * neckCols.float32
  let i = x.int mod neckCols
  let iNext = (i + 1) mod neckCols
  let s = x - x.int.float32
  let rF = clamp(rowFrac, 0'f32, float32(neckRows))
  let r0 = min(neckRows - 1, rF.int)
  let r1 = r0 + 1
  let t = rF - r0.float32
  let a = throatCollar[r0 * neckCols + i]
  let b = throatCollar[r0 * neckCols + iNext]
  let c = throatCollar[r1 * neckCols + i]
  let d = throatCollar[r1 * neckCols + iNext]
  let top = a + (b - a) * s
  let bot = c + (d - c) * s
  top + (bot - top) * t

func eveningScoopEdge(u, v: float32): float32 =
  ## Signed distance for Claire's tailored burgundy evening dress neckline.
  ## u = 0/1 is center front, u = 0.25/0.75 are shoulders, u = 0.5 is center back.
  ## v >= necklineV(u) is kept cloth; v < necklineV(u) is exposed clavicle/neck.
  let frontD = min(u, 1.0'f32 - u)        # 0 at center front, 0.25 at shoulder, 0.5 at back
  let backD = abs(u - 0.5'f32)            # 0 at center back
  # Graceful sweetheart-scoop front dropping to v = 0.220 at center front,
  # rising cleanly over clavicles to v = 0.032 at outer shoulders (zero sleeve-seam poke),
  # subtle scoop at nape (v = 0.095).
  let frontDip = 0.188'f32 * pow(max(0'f32, 1.0'f32 - frontD / 0.185'f32), 1.55'f32)
  let backDip = 0.062'f32 * pow(max(0'f32, 1.0'f32 - backD / 0.155'f32), 1.7'f32)
  let cutV = 0.032'f32 + frontDip + backDip
  v - cutV

proc buildDecolletageSkin(throatCollar: seq[Vec3], grid: CoatGrid,
                          restCoords: seq[Vec3] = @[]): tuple[
    mesh: Mesh,
    sampleSurface: proc(u, v: float32): tuple[pos, nrm: Vec3]
] =
  ## Loft a continuous anatomical neck-to-clavicle-to-upper-chest skin surface
  ## from the exact measured `throatSections` down into the inside of the evening bodice
  ## (sitting 5.5 mm inside the garment cloth so zero cloth-skin clipping occurs).
  const nU = 96
  const nV = 44
  const throatSplit = 0.28'f32
  const maxCoatV = 0.34'f32

  proc evalPoint(u, v: float32): Vec3 =
    if v <= throatSplit:
      let rowF = (v / throatSplit) * float32(neckRows)
      return sampleThroatCollar(throatCollar, u, rowF)
    let w = (v - throatSplit) / (1.0'f32 - throatSplit)
    let baseNeck = sampleThroatCollar(throatCollar, u, float32(neckRows))
    let prevNeck = sampleThroatCollar(throatCollar, u, float32(neckRows - 1))
    let neckTangent = baseNeck - prevNeck
    # Inset 5.5 mm inside front/back cloth and 9.5 mm under the outer shoulder caps
    # so zero shoulder skin dots can ever poke through the sleeve/shoulder join.
    let sideDist = min(abs(u - 0.25'f32), abs(u - 0.75'f32))
    let shoulderInset = 0.0055'f32 + 0.0045'f32 * ease(0.14'f32, 0.04'f32, sideDist)
    let coatV = 0.025'f32 + (maxCoatV - 0.025'f32) * pow(w, 1.12'f32)
    let (innerCloth, _) = grid.sampleGrid(u, coatV, -shoulderInset)
    # Hermite-like smooth transition from vertical neck wall into clavicle/upper chest slope.
    let s = w * w * (3.0'f32 - 2.0'f32 * w)
    let shoulderArch = baseNeck + neckTangent * (1.8'f32 * w * (1.0'f32 - s))
    lerp(shoulderArch, innerCloth, s)

  var m = patch(nU, nV, proc(u, v: float32): Point[Local] = Point[Local](evalPoint(u, v)), wrapU = true)
  # Attach fixed collar-local rest coordinates & meetAtNeck/shoulder masks for photographicBody
  # so `m.varying` stays invariant across animation frames (enabling GPU skin-atlas warm-refit).
  m.varying = newSeq[Vec3](m.vertices.len)
  m.uv = newSeq[array[2, float32]](m.vertices.len)
  m.wrapU = false
  m.wrapV = false
  if restCoords.len > 0:
    doAssert restCoords.len == m.vertices.len,
      "Decolletage restCoords length mismatch: " & $restCoords.len & " != " & $m.vertices.len
  for idx, pt in m.vertices:
    m.varying[idx] = if restCoords.len > 0: restCoords[idx] else: pt.rawVec3
    let rowIdx = idx div (nU + 1)
    let vNorm = float32(rowIdx) / float32(nV)
    # Negative U near the throat rim invokes `meetAtNeck` so the head/neck seam vanishes.
    let neckJoin = ease(0.46'f32, 0.14'f32, vNorm)
    let shoulderMask = ease(0.24'f32, 0.65'f32, vNorm)
    m.uv[idx] = [-neckJoin, shoulderMask]

  proc sampleSurf(u, v: float32): tuple[pos, nrm: Vec3] =
    let du = 0.004'f32
    let dv = 0.006'f32
    let p = evalPoint(u, v)
    let pu = evalPoint(u + du, v) - evalPoint(u - du, v)
    let pv = evalPoint(u, clamp(v + dv, 0'f32, 1'f32)) - evalPoint(u, clamp(v - dv, 0'f32, 1'f32))
    # u goes clockwise (-Turn*u) and v goes downward -> cross(pv, pu) points outward!
    var n = safeUnit(cross(pv, pu), vec3(0'f32, 0'f32, 1'f32))
    if dot(n, vec3(p[0], 0.15'f32, p[2])) < 0'f32:
      n = n * -1.0'f32
    (p, n)

  (m, sampleSurf)

proc emitClaireJewelry(art: var Sculpture, site: Mount, castData: CoupleCast,
                       body: BodyPose,
                       surf: proc(u, v: float32): tuple[pos, nrm: Vec3]) =
  ## Delicate 18k gold + pearl drop earrings (mounted on head) and fine gold chain
  ## with luminous pearl & tiny ruby accent pendant resting ~1.8 mm clear of clavicle.
  let gold = enamel(vec3(0.86, 0.66, 0.24), metal = 0.96, roughness = 0.16)
  let pearl = enamel(vec3(0.90, 0.87, 0.82), metal = 0.0, roughness = 0.18,
                     coat = 0.65, coatRoughness = 0.09, sss = 0.28,
                     sssRadius = vec3(0.0018, 0.0015, 0.0012))
  let ruby = enamel(vec3(0.42, 0.014, 0.032), metal = 0.0, roughness = 0.07,
                    coat = 0.85, coatRoughness = 0.04)

  # 1. Pearl drop earrings on head mount (exact measured ear-lobe coordinates).
  let headMount = site.child("earrings", body.head)
  let studMesh = ball(0.0017'f32, 14, 10)
  let dropMesh = ball(1.0'f32, 18, 14).deform(proc(p: Point[Local], u, v: float32): Point[Local] =
    # Classic luminous teardrop pearl (~6.8 mm tall x 4.6 mm wide).
    let y = p.y
    let taper = 0.72'f32 + 0.34'f32 * ease(0.9'f32, -0.5'f32, y)
    localPoint(p.x * 0.0024'f32 * taper, y * 0.0036'f32, p.z * 0.0024'f32 * taper))
  let wireMesh = sweep(
    proc(t: float32): Point[Local] = localPoint(0'f32, -0.0075'f32 * t, 0'f32),
    0.00048'f32, 12, 8
  )
  for s in 0..1:
    let lobe = castData.claireEarLobes[s]
    let tag = if s == 0: "R" else: "L"
    let lobeMount = headMount.child("ear" & tag, moveBy(lobe[0], lobe[1], lobe[2]))
    art.put(lobeMount, "stud", studMesh, gold)
    art.put(lobeMount, "wire", wireMesh, gold)
    art.put(lobeMount, "pearl", dropMesh, pearl, moveBy(0'f32, -0.0102'f32, 0'f32))

  # 2. Fine gold chain + pearl/ruby pendant draped along Claire's collarbone.
  let neckMount = site.child("necklace", body.collar)
  proc chainPoint(t: float32): Point[Local] =
    # t in [0, 1] wraps smoothly around the neck from back (0.5) through sides to center front (0/1).
    let u = t
    let frontD = min(u, 1.0'f32 - u)
    # High at nape (v = 0.22), draping smoothly over collarbone to a gentle catenary dip at center front (v = 0.56).
    let dip = 0.34'f32 * pow(max(0'f32, 1.0'f32 - frontD / 0.34'f32), 1.75'f32)
    let v = 0.22'f32 + dip
    let (p, n) = surf(u, v)
    Point[Local](p + n * 0.0019'f32)

  let chainMesh = sweep(chainPoint, 0.00078'f32, 112, 10)
  art.put(neckMount, "chain", chainMesh, gold)

  # Pendant resting cleanly at center-front dip (u = 0).
  let (pFront, nFront) = surf(0.0'f32, 0.56'f32)
  let pendPos = pFront + nFront * 0.0032'f32
  let pendMount = neckMount.child("pendant", moveBy(pendPos[0], pendPos[1], pendPos[2]))
  art.put(pendMount, "bail", ball(0.0016'f32, 12, 8), gold, moveBy(0'f32, 0.0032'f32, 0'f32))
  art.put(pendMount, "bezel", ball(0.0024'f32, 14, 10), gold,
          moveBy(0'f32, 0.0004'f32, -0.0004'f32) * stretch(1.0, 1.15, 0.65))
  art.put(pendMount, "ruby", ball(0.0017'f32, 14, 10), ruby,
          moveBy(0'f32, 0.0005'f32, 0.0008'f32) * stretch(1.0, 1.15, 0.65))
  art.put(pendMount, "dropPearl", dropMesh, pearl, moveBy(0'f32, -0.0056'f32, 0.0006'f32))

proc emitClaireJewelryOnSurface(art: var Sculpture, site: Mount, castData: CoupleCast,
                                body: BodyPose, throat: seq[Point[Local]],
                                shouldersMesh: Mesh) =
  ## Mount Claire's pearl drop earrings on her head and drape her 18k gold chain +
  ## luminous pearl/ruby pendant cleanly over the live anatomical `bodySurface(..., neckline)`
  ## mesh via exact collar-space cylindrical raycasting (zero skin clipping, fixed topology!).
  let gold = enamel(vec3(0.86, 0.66, 0.24), metal = 0.96, roughness = 0.16)
  let pearl = enamel(vec3(0.90, 0.87, 0.82), metal = 0.0, roughness = 0.18,
                     coat = 0.65, coatRoughness = 0.09, sss = 0.28,
                     sssRadius = vec3(0.0018, 0.0015, 0.0012))
  let ruby = enamel(vec3(0.42, 0.014, 0.032), metal = 0.0, roughness = 0.07,
                    coat = 0.85, coatRoughness = 0.04)

  # 1. Pearl drop earrings on head mount (exact measured ear-lobe coordinates).
  let headMount = site.child("earrings", body.head)
  let studMesh = ball(0.0017'f32, 14, 10)
  let dropMesh = ball(1.0'f32, 18, 14).deform(proc(p: Point[Local], u, v: float32): Point[Local] =
    let y = p.y
    let taper = 0.72'f32 + 0.34'f32 * ease(0.9'f32, -0.5'f32, y)
    localPoint(p.x * 0.0024'f32 * taper, y * 0.0036'f32, p.z * 0.0024'f32 * taper))
  let wireMesh = sweep(
    proc(t: float32): Point[Local] = localPoint(0'f32, -0.0075'f32 * t, 0'f32),
    0.00048'f32, 12, 8
  )
  for s in 0..1:
    let lobe = castData.claireEarLobes[s]
    let tag = if s == 0: "R" else: "L"
    let lobeMount = headMount.child("ear" & tag, moveBy(lobe[0], lobe[1], lobe[2]))
    art.put(lobeMount, "stud", studMesh, gold)
    art.put(lobeMount, "wire", wireMesh, gold)
    art.put(lobeMount, "pearl", dropMesh, pearl, moveBy(0'f32, -0.0102'f32, 0'f32))

  if shouldersMesh == nil or shouldersMesh.vertices.len == 0 or throat.len < neckCols:
    return

  # 2. Convert `shoulders` vertices & normals + throat base ring into collar space.
  let invCollar = inverse(body.collar).value
  var pts = newSeq[Vec3](shouldersMesh.vertices.len)
  var nrms = newSeq[Vec3](shouldersMesh.vertices.len)
  for i in 0 ..< shouldersMesh.vertices.len:
    pts[i] = apply(invCollar, shouldersMesh.vertices[i]).rawVec3
    nrms[i] = safeUnit(apply(invCollar, Direction[Local](shouldersMesh.normals[i].rawVec3)).rawVec3,
                       vec3(0'f32, 0'f32, 1'f32))

  var throatCenter = vec3(0'f32, 0'f32, 0'f32)
  let baseStart = neckRows * neckCols
  for k in 0 ..< neckCols:
    throatCenter = throatCenter + apply(invCollar, throat[baseStart + k]).rawVec3
  throatCenter = throatCenter * (1.0'f32 / float32(neckCols))

  # Precompute per-triangle Y bounds for blazing-fast horizontal raycasts.
  type TriBox = tuple[a, b, c: int32, yLo, yHi: float32]
  var boxes = newSeqOfCap[TriBox](shouldersMesh.triangles.len)
  for tri in shouldersMesh.triangles:
    let ya = pts[tri[0]][1]
    let yb = pts[tri[1]][1]
    let yc = pts[tri[2]][1]
    boxes.add (tri[0], tri[1], tri[2], min(ya, min(yb, yc)) - 0.0015'f32,
               max(ya, max(yb, yc)) + 0.0015'f32)

  proc raycastSkin(orig, dir: Vec3): tuple[hit: bool, pos, nrm: Vec3] =
    var bestT = -1.0'f32
    var bestP = orig + dir * 0.065'f32
    var bestN = dir
    for tb in boxes:
      if orig[1] < tb.yLo or orig[1] > tb.yHi:
        continue
      let v0 = pts[tb.a]
      let e1 = pts[tb.b] - v0
      let e2 = pts[tb.c] - v0
      let pvec = cross(dir, e2)
      let det = dot(e1, pvec)
      if abs(det) < 1e-8'f32:
        continue
      let invDet = 1.0'f32 / det
      let tvec = orig - v0
      let u = dot(tvec, pvec) * invDet
      if u < -1e-4'f32 or u > 1.0001'f32:
        continue
      let qvec = cross(tvec, e1)
      let v = dot(dir, qvec) * invDet
      if v < -1e-4'f32 or u + v > 1.0001'f32:
        continue
      let tHit = dot(e2, qvec) * invDet
      if tHit > 0.024'f32 and tHit < 0.24'f32 and tHit > bestT:
        bestT = tHit
        let w0 = 1.0'f32 - u - v
        bestP = orig + dir * tHit
        var n = safeUnit(nrms[tb.a] * w0 + nrms[tb.b] * u + nrms[tb.c] * v, dir)
        if dot(n, dir) < 0'f32:
          n = n * -1.0'f32
        bestN = n
    if bestT > 0'f32:
      return (true, bestP, bestN)
    # Fallback: closest skin vertex along this azimuth/height
    var bestScore = Inf.float32
    for i, q in pts:
      let dy = q[1] - orig[1]
      let horiz = vec3(q[0] - orig[0], 0'f32, q[2] - orig[2])
      let r = length(horiz)
      if r < 0.020'f32: continue
      let align = dot(horiz * (1.0'f32 / r), dir)
      if align < 0.65'f32: continue
      let score = dy * dy + (1.0'f32 - align) * 0.02'f32
      if score < bestScore:
        bestScore = score
        bestP = q
        bestN = if dot(nrms[i], dir) >= 0'f32: nrms[i] else: nrms[i] * -1.0'f32
    (false, bestP, bestN)

  const nChain = 96
  var chainPts: array[nChain, Vec3]
  var chainNrms: array[nChain, Vec3]
  var skinPts: array[nChain, Vec3]
  for k in 0 ..< nChain:
    let u = float32(k) / float32(nChain)
    let az = -u * Turn
    let frontD = min(u, 1.0'f32 - u)
    # High at nape (+0.008 above throat base), sweeping cleanly over clavicles into a
    # romantic center-front dip (-0.056 m below throat base, sitting above the scoop binding).
    let dip = 0.064'f32 * pow(max(0'f32, 1.0'f32 - frontD / 0.34'f32), 1.75'f32)
    let yTarget = throatCenter[1] + 0.008'f32 - dip
    let orig = vec3(throatCenter[0], yTarget, throatCenter[2])
    let dir = vec3(sin(az), 0'f32, cos(az))
    let hit = raycastSkin(orig, dir)
    skinPts[k] = hit.pos
    chainNrms[k] = hit.nrm
    chainPts[k] = hit.pos + hit.nrm * 0.0022'f32

  # Two gentle cyclic smoothing passes keeping >= 1.8 mm outward clearance above skin.
  for pass in 0 ..< 2:
    var nextPts = chainPts
    for k in 0 ..< nChain:
      let km = (k + nChain - 1) mod nChain
      let kp = (k + 1) mod nChain
      var sm = chainPts[km] * 0.25'f32 + chainPts[k] * 0.50'f32 + chainPts[kp] * 0.25'f32
      let clear = dot(sm - skinPts[k], chainNrms[k])
      if clear < 0.0018'f32:
        sm = sm + chainNrms[k] * (0.0018'f32 - clear)
      nextPts[k] = sm
    chainPts = nextPts

  let neckMount = site.child("necklace", body.collar)
  let chainMesh = sweep(
    proc(t: float32): Point[Local] =
      let ft = (t - floor(t)) * float32(nChain)
      let i0 = int(ft) mod nChain
      let i1 = (i0 + 1) mod nChain
      let f = ft - floor(ft)
      Point[Local](lerp(chainPts[i0], chainPts[i1], f)),
    0.00078'f32, 112, 10
  )
  art.put(neckMount, "chain", chainMesh, gold)

  let pendPos = chainPts[0] + chainNrms[0] * 0.0014'f32
  let pendMount = neckMount.child("pendant", moveBy(pendPos[0], pendPos[1], pendPos[2]))
  art.put(pendMount, "bail", ball(0.0016'f32, 12, 8), gold, moveBy(0'f32, 0.0032'f32, 0'f32))
  art.put(pendMount, "bezel", ball(0.0024'f32, 14, 10), gold,
          moveBy(0'f32, 0.0004'f32, -0.0004'f32) * stretch(1.0, 1.15, 0.65))
  art.put(pendMount, "ruby", ball(0.0017'f32, 14, 10), ruby,
          moveBy(0'f32, 0.0005'f32, 0.0008'f32) * stretch(1.0, 1.15, 0.65))
  art.put(pendMount, "dropPearl", dropMesh, pearl, moveBy(0'f32, -0.0056'f32, 0.0006'f32))

# ---------------------------------------------------------------------------
# 5. Public Cast Builder, Bare-Forearm Bridge & Fitted-Seated Couple Pipeline
# ---------------------------------------------------------------------------

proc buildCoupleCast*(hairs = 26000, faceDetail = 2): CoupleCast =
  ## Initialize Lucas and Claire once per process (with 26k hairs, living candlelight
  ## dermis, subdivision level 2, measured ear-lobes, and right-jaw/cheek chin-rest landmarks).
  let lucas = castFromAtlas(pairedAdultBasis, corinPigment, baseSkin, lucasDesign)
    .withHair(lucasHair, hairs)
    .withDermis(lucasCandleDermis)
    .withFaceDetail(faceDetail)

  let claire = newFace(claireDesign, femaleAdult)
    .withHair(claireHair, hairs)
    .withDermis(claireCandleDermis)
    .withFaceDetail(faceDetail)

  var claireBody = enamel(
    claireSkinBase,
    metal = 0.0'f32,
    roughness = 0.50'f32,
    sss = 0.36'f32,
    sssRadius = vec3(0.0026'f32, 0.00095'f32, 0.00050'f32)
  )
  claireBody.dermis = claireBodyDermis
  claireBody.neckDye = claireSkinBase

  # Measure neutral head landmarks once (ear lobes + right jaw/cheek chin-rest contacts).
  let neutralClaireHead = claire.role.perform(expression(), 1)
  let earLobes = findEarLobes(neutralClaireHead)
  let chinMarks = measureChinRestLandmarks(claire.role, neutralClaireHead)

  # Precompute fixed rest-pose legacy decolletage bind coordinates for backward-compatible `emitClaire`.
  let neutralMark = worldPoint(0'f32, 0'f32, 1.0'f32)
  let neutralFocus = shiftFocus(neutralMark, neutralMark, 0'f32)
  let neutralNote = directLook(neutralFocus, claire.role, Tick(0), expression())
  let neutralStance = Stance()
  var restArt = Sculpture()
  restArt.dressTorso(
    root(), CoatCut.pullover,
    breath = neutralNote.body.response.breath,
    brace = neutralNote.body.response.brace,
    collar = neutralNote.body.collar,
    boundCollar = false,
    sleeves = false,
    build = claireTorsoBuild,
    stance = neutralStance,
    pattern = claireOutfit.outerGarment.pattern,
    swatch = claireDressSwatch
  )
  var restCoatMesh: Mesh = nil
  for p in restArt.pieces:
    if p.id.string.endsWith("/coat"):
      restCoatMesh = p.mesh
      break
  doAssert restCoatMesh != nil, "Failed to build Claire neutral rest bodice coat"
  let restThroat = claire.role.throatSections(neutralNote, neutralStance.neckSeat)
  let invRestCollar = inverse(neutralNote.body.collar).value
  var restThroatCollar = newSeq[Vec3](restThroat.len)
  for k, pt in restThroat:
    restThroatCollar[k] = apply(invRestCollar, pt).rawVec3
  let (restDecMesh, _) = buildDecolletageSkin(restThroatCollar, makeCoatGrid(restCoatMesh))

  CoupleCast(
    lucas: lucas,
    claire: claire,
    lucasHandSkin: castSkin(lucasSkinBase),
    claireHandSkin: castSkin(claireSkinBase),
    claireBodySkin: claireBody,
    lucasBlazer: lucasBlazerSwatch,
    claireDress: claireDressSwatch,
    claireEarLobes: earLobes,
    claireJawContactR: chinMarks.jawContactR,
    claireJawNormalR: chinMarks.jawNormalR,
    claireCheekContactR: chinMarks.cheekContactR,
    claireCheekNormalR: chinMarks.cheekNormalR,
    claireDecolletageRest: restDecMesh.varying
  )

proc emitBareForearmBridge*(art: var Sculpture, site: Mount,
                            cuffPos, wristPos, forearmDir: Vec3,
                            skin: Finish, name = "claire_forearm_bridge_R") =
  ## Lightweight fixed-topology (`16x10`) tapered skin tube (`r = 0.0285 -> 0.0225 m`,
  ## tucking gently inward to `0.0205 m` inside `castHand`'s `0.025 m` forearm stub at
  ## `wristPos - 0.028 * forearmDir`) tucked 20 mm inside Claire's 3/4 sleeve cuff with
  ## smooth outward radial normals and fixed rest-space `m.varying` so Vulkan GPU
  ## warm-refit (`pt.plan.compatible()`) stays intact with zero visible dark wrist seam ring.
  let dir = safeUnit(forearmDir, safeUnit(wristPos - cuffPos, vec3(0'f32, -1'f32, 0'f32)))
  let pStart = cuffPos - dir * 0.020'f32
  let rawEnd = wristPos - dir * 0.028'f32
  let pEnd = if dot(rawEnd - pStart, dir) >= 0.014'f32: rawEnd else: pStart + dir * 0.055'f32
  let axis = safeUnit(pEnd - pStart, dir)
  let refUp = if abs(axis[1]) < 0.90'f32: vec3(0'f32, 1'f32, 0'f32) else: vec3(0'f32, 0'f32, 1'f32)
  let tAxis = safeUnit(cross(refUp, axis), vec3(1'f32, 0'f32, 0'f32))
  let bAxis = safeUnit(cross(axis, tAxis), vec3(0'f32, 0'f32, 1'f32))

  func bridgeRadius(v: float32): float32 {.inline.} =
    # Smooth anatomical taper (`28.5 mm` inside 3/4 cuff -> `22.5 mm` entering hand stub),
    # then a gentle final tuck (`-2.0 mm` over `v in 0.85..1.0`) so the distal edge sits
    # cleanly inside `castHand`'s 25 mm forearm flesh with zero rim shadow.
    let baseR = lerp(0.0285'f32, 0.0225'f32, v)
    let tuck = 0.0020'f32 * ease(0.85'f32, 1.0'f32, v)
    baseR - tuck

  var m = patch(16, 10, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let r = bridgeRadius(v)
    let center = lerp(pStart, pEnd, v)
    let offset = tAxis * (r * 1.02'f32 * cos(ang)) + bAxis * (r * 0.96'f32 * sin(ang))
    Point[Local](center + offset),
    wrapU = true
  )
  # Smooth analytical radial normals + pose-invariant canonical rest coordinates so Vulkan
  # warm-refit (`pt.plan.compatible()`) and grazing wrist shading stay seamless every frame.
  m.normals = newSeq[Normal[Local]](m.vertices.len)
  m.varying = newSeq[Vec3](m.vertices.len)
  for idx in 0 ..< m.vertices.len:
    let u = m.uv[idx][0]
    let v = m.uv[idx][1]
    let ang = u * Turn
    let r = bridgeRadius(v)
    let nRad = safeUnit(tAxis * (cos(ang) / 1.02'f32) + bAxis * (sin(ang) / 0.96'f32), tAxis)
    m.normals[idx] = Normal[Local](nRad)
    m.varying[idx] = vec3(r * cos(ang), v * 0.14'f32, -r * sin(ang))
  m.validate()
  art.put(site, name, m, skin)

proc bindSeatedSkin(take: SeatedActorTake, role: Performer, handSkin: Finish) =
  ## Precompute fixed rest-space `varying` & `uv` masks on `Tick(0)` (matching `fittedcast.bindSkin`)
  ## so Claire's anatomical `bodySurface(..., area = SkinArea.neckline)` and 3/4-sleeve `bareArm*`
  ## preserve `meetAtNeck` blending AND Vulkan warm-refit invariance across every frame.
  if take.bodyProgram == nil:
    return
  let h = take.human
  let t = Tick(0)
  let beat = h.motion(t)
  let bones = h.body.bonesAt(t)
  let frame = take.drape.sampleDrape(t)
  var art: Sculpture
  var rim: seq[Point[Local]]
  if take.bodice != BodicePattern():
    let throat = role.throatSections(take.acting(t), beat.stance.neckSeat)
    rim = throat[0 ..< neckCols]
    let area = if take.bodice.bareShoulders: SkinArea.shoulders else: SkinArea.neckline
    art.put(root(), "shoulders", h.body.bodySurface(h.legs, t, beat, throat = throat, area = area), handSkin)
  if not take.bodice.bareShoulders:
    art.addExposedArms(root(), h.body, t, frame, handSkin)
  for part in art.pieces:
    if part.finish != handSkin: continue
    var binding: SeatedSkinBinding
    for v in part.mesh.vertices:
      let q = apply(part.toWorld, v).rawVec3
      var joint, shoulder: float32
      for i, arm in bones.arm:
        let leg = beat.gait.legs[i]
        let bend = min(length(q - arm[1]), length(q - leg.knee))
        let endDist = min(length(q - arm[2]), length(q - leg.ankle))
        joint = max(joint, max(ease(0.132'f32, 0.042'f32, bend), 0.64'f32 * ease(0.092'f32, 0.031'f32, endDist)))
        shoulder = max(shoulder, ease(0.236'f32, 0.063'f32, length(q - arm[0])))
      if part.id.string == "/shoulders" and rim.len > 0 and abs(q[1] - rim[0].y) < 0.17'f32:
        var near = 1'f32
        for pt in rim:
          let delta = pt.rawVec3 - q
          near = min(near, dot(delta, delta))
        let join = ease(0.071'f32, 0.029'f32, sqrt(near))
        if join > 0'f32:
          joint = -join
      binding.rest.add q
      binding.masks.add [joint, shoulder]
    take.skinBindings[part.id.string] = move(binding)

proc bakeSeatedActorTake(isClaire: bool, face: CastFace, build: TorsoBuild,
                         style: WalkStyle, outfit: Outfit, handSkin: Finish,
                         track: SeatedActorTrack, first, duration: Tick,
                         still: bool, bodice = BodicePattern(),
                         neckDye = vec3(0'f32, 0'f32, 0'f32),
                         bodyProgram: typeof(Finish().dermis) = nil): SeatedActorTake =
  ## Bake a real `fittedHuman.bakeHuman` + `prepareDrape` (`ShoulderSupport.responsive` +
  ## `tailoredSleeves`) + `fitCollars` take over `[first, first + duration]` for a seated actor,
  ## preserving exact caller-authored seated arm IK (`pinMotion = true`).
  if face == nil or track == nil or int64(duration) <= 0:
    raise newException(ValueError, "Expected a cast face, seated track, and positive duration")
  const interval = 2 * bodyStep
  let last = Tick(((int64(duration) - 1'i64) div interval + 1'i64) * interval)
  let opening = if still: track(first) else: default(SeatedActorSample)

  # Cache caller's `track(t)` once on the 60 Hz contact grid (`interval = 800` ticks) so
  # `bakeBody` (120 Hz), `prepareDrape` (480 Hz), and `fitCollars` (24 Hz) share one
  # fast lookup instead of recomputing `directLook` + arm IK hundreds of times per second.
  var cachedSamples: seq[SeatedActorSample]
  if not still:
    let nSteps = int(int64(last) div interval) + 1
    cachedSamples = newSeq[SeatedActorSample](nSteps)
    for k in 0 ..< nSteps:
      cachedSamples[k] = track(Tick(int64(first) + int64(k) * interval))

  func sample(t: Tick): SeatedActorSample =
    if still:
      return opening
    let idx = clamp(int((int64(t) + interval div 2) div interval), 0, cachedSamples.high)
    cachedSamples[idx]

  func motion(t: Tick): WalkBeat =
    style.seatedBeat(coupleChairSeat, sample(t).stance)

  func act(t: Tick): ActingPose =
    let sm = sample(t)
    let w = style.seatedBeat(coupleChairSeat, sm.stance)
    w.carryStep(sm.note, build)

  func response(t: Tick, w: WalkBeat): TorsoPose =
    let b = act(t).body
    TorsoPose(collar: b.collar, breath: b.response.breath, brace: b.response.brace)

  let h = fittedHuman.bakeHuman(style, build, motion, response, last, DriveSettings(), pinMotion = true)
  let garment = outfit.outerGarment

  var anchors: seq[TorsoPose]
  if still:
    anchors.add h.torso(Tick(0))
  else:
    let count = int(int64(last) div interval) + 1
    anchors = newSeqOfCap[TorsoPose](count)
    for i in 0 ..< count:
      anchors.add h.torso(Tick(int64(i) * interval))

  func torsoTrack(t: Tick): TorsoPose =
    if still:
      return anchors[0]
    let i = clamp(int((int64(t) + interval div 2) div interval), 0, anchors.high)
    anchors[i]

  var sleeves = tailoredSleeves
  sleeves.armSupport = true
  sleeves.stretchLimit = 0.064'f32
  let rig = prepareDrape(
    garment.cut, build, torsoTrack,
    sleevePhysics = not bodice.bareShoulders,
    sleeveCloth = sleeves,
    pattern = garment.pattern,
    support = garment.support,
    swatch = garment.cloth,
    grade = style.grade,
    actor = h.body
  )
  rig.fitCollars(face.role, act, last)

  result = SeatedActorTake(
    isClaire: isClaire,
    build: build,
    style: style,
    outfit: outfit,
    bodice: bodice,
    human: h,
    drape: rig,
    acting: act,
    start: first,
    last: last,
    still: still,
    skinBindings: initTable[string, SeatedSkinBinding](),
    neckDye: neckDye,
    bodyProgram: bodyProgram
  )
  if isClaire:
    result.bindSeatedSkin(face.role, handSkin)

proc bakeSeatedLucasTake*(castData: CoupleCast, track: SeatedActorTrack,
                          first = Tick(0), duration = Tick(4000),
                          still = false): SeatedActorTake =
  ## Bake Lucas's fitted seated `HumanTake` + `DrapeRig` (`TorsoBuild.compact`,
  ## `lucasTorsoGrade`, `lucasOutfit` with `ShoulderSupport.responsive` + `tailoredSleeves`).
  bakeSeatedActorTake(
    isClaire = false,
    face = castData.lucas,
    build = lucasTorsoBuild,
    style = lucasWalkStyle,
    outfit = lucasOutfit,
    handSkin = castData.lucasHandSkin,
    track = track,
    first = first,
    duration = duration,
    still = still
  )

proc bakeSeatedClaireTake*(castData: CoupleCast, track: SeatedActorTrack,
                           first = Tick(0), duration = Tick(4000),
                           still = false): SeatedActorTake =
  ## Bake Claire's fitted seated `HumanTake` + `DrapeRig` (`TorsoBuild.regular`,
  ## `claireTorsoGrade`, `claireOutfit` + `claireEveningBodice` + fixed-topology rest skin).
  bakeSeatedActorTake(
    isClaire = true,
    face = castData.claire,
    build = claireTorsoBuild,
    style = claireWalkStyle,
    outfit = claireOutfit,
    handSkin = castData.claireHandSkin,
    track = track,
    first = first,
    duration = duration,
    still = still,
    bodice = claireEveningBodice,
    neckDye = claireSkinBase,
    bodyProgram = claireBodyDermis
  )

proc bakeSeatedCoupleTakes*(castData: CoupleCast,
                            lucasTrack, claireTrack: SeatedActorTrack,
                            first = Tick(0), duration = Tick(4000),
                            still = false): SeatedCoupleTakes =
  ## Bake both Lucas & Claire's fitted seated takes over `[first, first + duration]`.
  SeatedCoupleTakes(
    lucas: bakeSeatedLucasTake(castData, lucasTrack, first = first, duration = duration, still = still),
    claire: bakeSeatedClaireTake(castData, claireTrack, first = first, duration = duration, still = still)
  )

func seatedLocalTick(take: SeatedActorTake, t: Tick): Tick {.inline.} =
  if take.still: Tick(0)
  else: Tick(clamp(int64(t) - int64(take.start), 0'i64, int64(take.last)))

func seatedHandAnchors*(take: SeatedActorTake, t: Tick): HandAnchors =
  ## Return exact wrist centers & forearm axes in the caller's eye-level `site` frame
  ## (compensating for the internal `seatedBeat` lift so wrists align 1:1 with `emit*Fitted`).
  let now = take.seatedLocalTick(t)
  let w = take.human.motion(now)
  result = take.human.body.handAnchors(now)
  for i in 0 .. 1:
    result.wrist[i] = result.wrist[i] - w.lift

proc emitLucasFitted*(art: var Sculpture, site: Mount, castData: CoupleCast,
                      take: SeatedActorTake, t: Tick, mark: Point[World],
                      hairLoad = HairLoad(), sleeves = true, boundCollar = false,
                      withTie = true) =
  ## Emit Lucas through his live fitted `HumanTake` + XPBD `DrapeRig` (`ShoulderSupport.responsive`,
  ## `tailoredSleeves`, `TorsoBuild.compact`, zero shoulder balloons) anchored cleanly at eye-level `site`.
  ## `withTie = true` retains his tailored midnight-burgundy silk evening tie inside the pressed shirt collar.
  doAssert take != nil and not take.isClaire, "Expected a baked Lucas SeatedActorTake"
  let now = take.seatedLocalTick(t)
  let h = take.human
  let w = h.motion(now)
  let frame = take.drape.sampleDrape(now)
  let note = take.acting(now)
  let body = note.body
  let shiftedSite = site.child("fitted", moveBy(-w.lift[0], -w.lift[1], -w.lift[2]))

  let first = art.pieces.len
  art.dressTorso(
    shiftedSite, frame.wornCut,
    breath = body.response.breath,
    brace = body.response.brace,
    collar = body.collar,
    boundCollar = boundCollar,
    sleeves = sleeves,
    build = h.build,
    stance = w.stance,
    drape = frame,
    detail = take.outfit.details
  )
  # Crisp warm-ivory woven cotton poplin dress shirt + deep evening wine-burgundy silk tie
  # (harmonizing with Claire's burgundy evening dress while distinct from Marcel's black waiter tie).
  let warmShirt = coatCloth(CoatCut.pullover, suiting(
    vec3(0.54'f32, 0.50'f32, 0.44'f32), SuitWeave.plain,
    weight = 0.84, flex = 1.35, roughness = 0.80, sheen = 0.16
  ))
  let eveningTie = enamel(vec3(0.052'f32, 0.010'f32, 0.020'f32), 0'f32, 0.40'f32, sheen = 0.34'f32)
  for i in countdown(art.pieces.high, first):
    let name = art.pieces[i].id.string
    if name.endsWith("/tailoring/tie") or name.endsWith("/tailoring/knot"):
      if withTie:
        art.pieces[i].finish = eveningTie
      else:
        art.pieces.delete(i)
    elif name.endsWith("/tailoring/bib") or name.endsWith("/tailoring/turnover") or
         name.endsWith("/tailoring/lining") or name.endsWith("/tailoring/shirtFold") or
         (name.contains("/tailoring/quarter") and name.contains("/shirt")) or
         ((name.contains("/tailoring/lapel-1/") or name.contains("/tailoring/lapel1/")) and
          (name.endsWith("/linen") or name.endsWith("/turned") or name.endsWith("/press"))):
      art.pieces[i].finish = warmShirt

  art.addReaction(shiftedSite, castData.lucas, body, mark, note.crown, hairLoad)

proc emitLucasUpperBody*(art: var Sculpture, site: Mount, castData: CoupleCast,
                         take: SeatedActorTake, t: Tick, mark: Point[World],
                         hairLoad = HairLoad(), sleeves = true, boundCollar = false,
                         withTie = true) =
  ## Alias for `emitLucasFitted`.
  art.emitLucasFitted(site, castData, take, t, mark, hairLoad, sleeves, boundCollar, withTie)

proc emitClaireFitted*(art: var Sculpture, site: Mount, castData: CoupleCast,
                       take: SeatedActorTake, t: Tick, mark: Point[World],
                       hairLoad: Option[HairLoad] = none(HairLoad),
                       sleeves = true, exposedArms = true,
                       settleLongHair = true, includeJewelry = true) =
  ## Emit Claire through her live fitted `HumanTake` + XPBD `DrapeRig` (`ShoulderSupport.responsive`,
  ## `tailoredSleeves`) + modern `bodices.finishBodice` + anatomical `bodySurface(..., neckline)`
  ## with fixed rest-space `m.varying` (Vulkan warm-refit safe!), settled honey-golden waves,
  ## and collarbone-draped pearl/gold jewelry.
  doAssert take != nil and take.isClaire, "Expected a baked Claire SeatedActorTake"
  let now = take.seatedLocalTick(t)
  let h = take.human
  let w = h.motion(now)
  let frame = take.drape.sampleDrape(now)
  let note = take.acting(now)
  let body = note.body
  let shiftedSite = site.child("fitted", moveBy(-w.lift[0], -w.lift[1], -w.lift[2]))

  let first = art.pieces.len
  if exposedArms and sleeves and not take.bodice.bareShoulders:
    art.addExposedArms(shiftedSite, h.body, now, frame, castData.claireHandSkin)

  art.dressTorso(
    shiftedSite, frame.wornCut,
    breath = body.response.breath,
    brace = body.response.brace,
    collar = body.collar,
    boundCollar = false,
    sleeves = sleeves and not take.bodice.bareShoulders,
    build = h.build,
    stance = w.stance,
    drape = frame,
    detail = take.outfit.details
  )

  let effLoad =
    if hairLoad.isSome: hairLoad.get
    else: hairLoad(contact = body.clothGuard(frame))

  art.addReaction(shiftedSite, castData.claire, body, mark, note.crown, effLoad)
  art.finishBodice(shiftedSite, first, take.bodice, h, now, note,
                   castData.claire.role, castData.claireHandSkin, nil)

  # Bind fixed rest-space coordinates & meetAtNeck masks onto anatomical skin pieces
  # so Vulkan warm-refit (`pt.plan.compatible()`) reuses Claire's skin atlas every frame.
  var shouldersMesh: Mesh = nil
  for i in first ..< art.pieces.len:
    template part: untyped = art.pieces[i]
    let name = part.id.string
    if name.endsWith("/cast/face"):
      part.finish.neckDye = take.neckDye
      continue
    if part.finish != castData.claireHandSkin:
      continue
    let suffix = name.rfind('/')
    if suffix < 0: continue
    let key = name[suffix .. ^1]
    if key == "/shoulders":
      shouldersMesh = part.mesh
    take.skinBindings.withValue(key, binding):
      if binding.rest.len == part.mesh.vertices.len:
        let surface = Mesh()
        surface[] = part.mesh[]
        surface.varying = binding.rest
        surface.uv = binding.masks
        surface.wrapU = false
        surface.wrapV = false
        part.mesh = surface
        part.anatomy = castData.claire.role.anatomy
        part.finish.shader = nil
        part.finish.dermis = take.bodyProgram
        if key == "/shoulders":
          part.finish.neckDye = take.neckDye
          shouldersMesh = surface

  if settleLongHair:
    art.settleHair(castData.claire, first, effLoad, rear = true)

  if includeJewelry and shouldersMesh != nil:
    let throat = castData.claire.role.throatSections(note, w.stance.neckSeat)
    art.emitClaireJewelryOnSurface(shiftedSite, castData, body, throat, shouldersMesh)

proc emitClaireUpperBody*(art: var Sculpture, site: Mount, castData: CoupleCast,
                          take: SeatedActorTake, t: Tick, mark: Point[World],
                          hairLoad: Option[HairLoad] = none(HairLoad),
                          sleeves = true, exposedArms = true,
                          settleLongHair = true, includeJewelry = true) =
  ## Alias for `emitClaireFitted`.
  art.emitClaireFitted(site, castData, take, t, mark, hairLoad,
                       sleeves, exposedArms, settleLongHair, includeJewelry)

# ---------------------------------------------------------------------------
# 6. Backward-Compatible Single-Frame Emitters (`dinner_scene.nim` / `turntable_couple.nim`)
# ---------------------------------------------------------------------------

proc emitLucas*(art: var Sculpture, site: Mount, castData: CoupleCast,
                body: BodyPose, mark: Point[World], crown: Pose,
                stance = Stance(), hairLoad = HairLoad(),
                sleeves = true, boundCollar = false) =
  ## Legacy single-frame emitter for Lucas (prefer `bakeSeatedLucasTake` + `emitLucasFitted`
  ## for modern `fittedHuman` + `prepareDrape` responsive shoulders & tailored sleeves).
  let first = art.pieces.len
  art.dressTorso(
    site, CoatCut.tweed,
    breath = body.response.breath,
    brace = body.response.brace,
    collar = body.collar,
    boundCollar = boundCollar,
    sleeves = sleeves,
    build = lucasTorsoBuild,
    stance = stance,
    pattern = lucasOutfit.outerGarment.pattern,
    swatch = castData.lucasBlazer,
    detail = GarmentDetail.evening
  )
  # Strip tie & knot and softly part the dress-shirt collar points outward so Lucas's
  # open-collar crisp warm-ivory dress shirt reads cleanly under his midnight-navy blazer.
  let warmShirt = coatCloth(CoatCut.pullover, suiting(
    vec3(0.61'f32, 0.58'f32, 0.52'f32), SuitWeave.plain,
    weight = 0.84, flex = 1.35, roughness = 0.80, sheen = 0.16
  ))
  for i in countdown(art.pieces.high, first):
    let name = art.pieces[i].id.string
    if name.endsWith("/tailoring/tie") or name.endsWith("/tailoring/knot"):
      art.pieces.delete(i)
    elif name.endsWith("/tailoring/bib") or name.endsWith("/tailoring/turnover") or
         name.endsWith("/tailoring/lining") or name.endsWith("/tailoring/shirtFold") or
         name.contains("/tailoring/quarter") and name.contains("/shirt"):
      art.pieces[i].finish = warmShirt
    elif name.contains("/tailoring/lapel-1/") or name.contains("/tailoring/lapel1/"):
      if name.endsWith("/linen") or name.endsWith("/turned") or name.endsWith("/press"):
        let sideSign = if name.contains("/lapel-1/"): -1.0'f32 else: 1.0'f32
        art.pieces[i].finish = warmShirt
        # Gently open the unbuttoned collar leaf outward toward the blazer lapel (fixed topology!)
        let src = art.pieces[i].mesh
        let opened = Mesh()
        opened[] = src[]
        opened.vertices = newSeq[Point[Local]](src.vertices.len)
        for k, v in src.vertices:
          let p = v.rawVec3
          let spreadW = ease(-0.110'f32, -0.175'f32, p[1])
          opened.vertices[k] = Point[Local](p + vec3(sideSign * 0.011'f32 * spreadW, 0'f32, 0.0025'f32 * spreadW))
        art.pieces[i].mesh = opened

  art.addReaction(site, castData.lucas, body, mark, crown, hairLoad)

proc emitClaireImpl(art: var Sculpture, site: Mount, castData: CoupleCast,
                    body: BodyPose, mark: Point[World], crown: Pose,
                    stance: Stance, effectiveLoad: HairLoad,
                    sleeves, settleLongHair, includeJewelry: bool) =
  ## Legacy single-frame emitter for Claire (prefer `bakeSeatedClaireTake` + `emitClaireFitted`).
  let first = art.pieces.len
  art.dressTorso(
    site, CoatCut.pullover,
    breath = body.response.breath,
    brace = body.response.brace,
    collar = body.collar,
    boundCollar = false,
    sleeves = sleeves,
    build = claireTorsoBuild,
    stance = stance,
    pattern = claireOutfit.outerGarment.pattern,
    swatch = castData.claireDress
  )

  # Strip high pullover neckband so evening scoop neckline opens cleanly.
  for i in countdown(art.pieces.high, first):
    let name = art.pieces[i].id.string
    if name.endsWith("/tailoring/neckband"):
      art.pieces.delete(i)

  var coatIdx = -1
  for i in first ..< art.pieces.len:
    if art.pieces[i].id.string.endsWith("/coat"):
      coatIdx = i
      break

  # Compute exact posed throat sections in actor space and convert to collar space.
  let note = ActingPose(body: body, mark: mark, crown: crown)
  let throat = castData.claire.role.throatSections(note, stance.neckSeat)
  let invCollar = inverse(body.collar).value
  var throatCollar = newSeq[Vec3](throat.len)
  for k, pt in throat:
    throatCollar[k] = apply(invCollar, pt).rawVec3

  var surfSampler: proc(u, v: float32): tuple[pos, nrm: Vec3]
  if coatIdx >= 0:
    let origCoat = art.pieces[coatIdx].mesh
    let coatFinish = art.pieces[coatIdx].finish
    let grid = makeCoatGrid(origCoat)

    # 1. Build continuous clavicle/decolletage skin surface sitting 5.5 mm inside cloth.
    let (skinMesh, sampler) = buildDecolletageSkin(throatCollar, grid, castData.claireDecolletageRest)
    surfSampler = sampler
    art.put(site, "shoulders", skinMesh, castData.claireBodySkin, body.collar)
    art.pieces[^1].anatomy = castData.claire.role.anatomy

    # 2. Clip bodice along graceful evening scoop neckline and sweep bound satin trim piping.
    let clipped = clipGarmentMesh(origCoat, eveningScoopEdge, pipingRadiusM = 0.0017'f32)
    if clipped.mesh != nil:
      art.pieces[coatIdx].mesh = clipped.mesh
    if clipped.piping != nil:
      let trim = enamel(coatFinish.base * 0.62'f32, metal = 0.0'f32, roughness = 0.42'f32, sheen = 0.40'f32)
      let bodiceMount = site.child("bodice", body.collar)
      art.put(bodiceMount, "binding", clipped.piping, trim)

  # 3. Emit Claire's face, eyes, and long honey-golden waves.
  art.addReaction(site, castData.claire, body, mark, crown, effectiveLoad)

  # 4. Tuck the hidden neck skirt of the head mesh cleanly into the throat seam and
  #    link `neckDye` so `meetAtNeck` blends head and collarbone with zero seam.
  for i in first ..< art.pieces.len:
    if art.pieces[i].id.string.endsWith("/cast/face"):
      art.pieces[i].mesh = art.pieces[i].mesh.studyHead(body.head, throat)
      art.pieces[i].finish.neckDye = claireSkinBase
      break

  # 5. Settle shoulder-length honey-golden waves smoothly over collarbone & burgundy bodice.
  if settleLongHair:
    art.settleHair(castData.claire, first, effectiveLoad, rear = true)

  # 6. Mount pearl drop earrings & collarbone gold/pearl necklace (after settleHair).
  if includeJewelry and surfSampler != nil:
    art.emitClaireJewelry(site, castData, body, surfSampler)

proc emitClaire*(art: var Sculpture, site: Mount, castData: CoupleCast,
                 body: BodyPose, mark: Point[World], crown: Pose,
                 stance = Stance(), sleeves = true,
                 settleLongHair = true, includeJewelry = true) =
  ## Emit Claire using an automatic shoulder-guard `HairLoad`.
  let load = hairLoad(contact = body.shoulderGuard(halfWidth = 0.165'f32, drop = 0.150'f32))
  art.emitClaireImpl(site, castData, body, mark, crown, stance, load,
                     sleeves, settleLongHair, includeJewelry)

proc emitClaire*(art: var Sculpture, site: Mount, castData: CoupleCast,
                 body: BodyPose, mark: Point[World], crown: Pose,
                 hairLoad: HairLoad, stance = Stance(), sleeves = true,
                 settleLongHair = true, includeJewelry = true) =
  ## Emit Claire with a caller-supplied dynamic `HairLoad` (e.g. from `hairResponse`).
  art.emitClaireImpl(site, castData, body, mark, crown, stance, hairLoad,
                     sleeves, settleLongHair, includeJewelry)

# ---------------------------------------------------------------------------
# 6. Articulated Hands for Wine-Glass Toast & Table Rest
# ---------------------------------------------------------------------------

proc wineGlassHandPose*(stemRadiusM = 0.0045'f32, levels = 2): HandModel =
  ## Refined wine-glass stem grip: thumb and index/middle fingers lightly hold
  ## the slender crystal stem while ring and pinky curl naturally below.
  ## Projects soft tissue outside the stem cylinder (`projectOutsideBar`) so
  ## fingers mathematically never clip the crystal stem.
  var p = defaultHumanHandPose()
  p.wrist = joint(-4'f32, 4'f32)
  p.thumbMeta = joint(28'f32, 10'f32, 46'f32)
  p.thumbProx = joint(18'f32)
  p.thumbDist = joint(14'f32)
  p.indexProx = joint(36'f32, -6'f32)
  p.indexMid = joint(44'f32)
  p.indexDist = joint(26'f32)
  p.middleProx = joint(44'f32, 0'f32)
  p.middleMid = joint(50'f32)
  p.middleDist = joint(28'f32)
  p.ringProx = joint(54'f32, 4'f32)
  p.ringMid = joint(58'f32)
  p.ringDist = joint(34'f32)
  p.pinkyProx = joint(52'f32, 7'f32)
  p.pinkyMid = joint(54'f32)
  p.pinkyDist = joint(30'f32)
  result = castHand(p, levels = levels)
  # Project outside vertical wine-glass stem sitting in the thumb-index pinch pocket.
  result.flesh.projectOutsideBar(
    barCenter = vec3(-0.012'f32, 0.095'f32, 0.036'f32),
    barAxis = vec3(1.0'f32, 0.0'f32, 0.0'f32),
    barRadiusM = stemRadiusM,
    clearanceMm = 1.6'f32
  )

proc relaxedTableHandPose*(levels = 2): HandModel =
  ## Natural relaxed hand resting gently on a linen tablecloth.
  var p = defaultHumanHandPose()
  p.wrist = joint(-6'f32, 2'f32)
  p.thumbMeta = joint(16'f32, 18'f32, 34'f32)
  p.thumbProx = joint(10'f32)
  p.thumbDist = joint(8'f32)
  p.indexProx = joint(18'f32, -4'f32)
  p.indexMid = joint(20'f32)
  p.indexDist = joint(12'f32)
  p.middleProx = joint(22'f32, 0'f32)
  p.middleMid = joint(24'f32)
  p.middleDist = joint(14'f32)
  p.ringProx = joint(26'f32, 3'f32)
  p.ringMid = joint(28'f32)
  p.ringDist = joint(16'f32)
  p.pinkyProx = joint(30'f32, 6'f32)
  p.pinkyMid = joint(32'f32)
  p.pinkyDist = joint(18'f32)
  castHand(p, levels = levels)

proc flatTableRestHandPose*(levels = 2): HandModel =
  ## Gentle natural flat-resting palm and fingertips lying naturally ON a linen
  ## tablecloth (anatomical wrist extension aligns palm heel, thumb & fingertips on
  ## one flat resting plane while keeping subtle organic finger curl).
  var p = defaultHumanHandPose()
  p.wrist = joint(-16'f32, 2'f32)
  p.thumbMeta = joint(8'f32, 16'f32, 24'f32)
  p.thumbProx = joint(4'f32)
  p.thumbDist = joint(3'f32)
  p.indexProx = joint(8'f32, -3'f32)
  p.indexMid = joint(10'f32)
  p.indexDist = joint(5'f32)
  p.middleProx = joint(10'f32, 0'f32)
  p.middleMid = joint(11'f32)
  p.middleDist = joint(6'f32)
  p.ringProx = joint(11'f32, 2'f32)
  p.ringMid = joint(11'f32)
  p.ringDist = joint(6'f32)
  p.pinkyProx = joint(12'f32, 4'f32)
  p.pinkyMid = joint(11'f32)
  p.pinkyDist = joint(6'f32)
  castHand(p, levels = levels)

proc addActorHand*(art: var Sculpture, mount: Mount, hand: HandModel,
                   skin: Finish, rightHand = true) =
  ## Mount an articulated `HandModel` with correct chirality (`rightHand = true` reflects local X).
  let handMount =
    if rightHand: mount.child("handR", stretch(-1'f32, 1'f32, 1'f32))
    else: mount.child("handL", identity[Local, Local]())
  art.addHand(handMount, hand, skin)
