## Hero Asset Craft & High-Detail Modeling Engine (`sculpt/asset_craft`).
##
## Extends the museum-grade sculptural modeling pipeline (`sculpt/architecture`,
## `sculpt/carving`, `sculpt/craft`, `cg/modeling_moulding_profile_nim`) beyond
## classical architecture into three general hero-asset domains:
##
## 1. **Hard-Surface Mechanical & Forged Metal Craft**
##    - `machinedTurnedMesh`: sharp-crease lathe profiles with chamfered bevels,
##      O-ring grooves, and optional axial knurling/fluting via `revolveFluted`
##    - `helicalSpringMesh`: true 3D round-wire compression/tension coil springs
##      whose pitch responds live to runtime stroke/compression
##    - `hexBoltMesh` / `addBoltRing`: chamfered hexagonal bolt heads + washers + stems
##    - `addLouvreShroud`: riveted cylindrical sand-guard / cooling shroud with louvre slots
##    - `braidedCableMesh`: multi-strand helical braided wire along any 3D curve
##    - `addForgedIronBrazier`: scrolled forged wall-bracket, riveted iron hoops,
##      curved cage ribs, glowing ember bed & charred resin-soaked timber brands
##
## 2. **Ancient Stone & Lost-Wax Relic Craft**
##    - `addSteppedFretFrieze`: true 3D carved Pre-Columbian `xicalcoliuhqui`
##      stepped-fret stone relief bands catching crisp raking shadows
##    - `addCarvedSunMedallion`: multi-tiered Mesoamerican carved solar calendar disc
##      with beveled tapered feather-rays, recessed bead ring, and sculpted sun boss
##    - `addSteppedAltarMoulding`: mitered pre-Columbian stepped cornice & plinth bands
##      with chiseled edge weathering (`chiselSculptMesh`)
##    - `addIdolFiligreeCrown`: lost-wax cast-gold ceremonial headdress diadem,
##      coiled ear-spools, beaded collar, and hammered pectoral ornament
##
## 3. **Vernacular Organic & Botanical Hero Craft**
##    - `veinedBroadLeafMesh` / `addTropicalPlantCluster`: true solid 3D ribbed
##      tropical taro/elephant-ear/fern blades with central petiole, lateral vein
##      corrugations, undulated edges, and natural gravitational droop
##    - `lilyPadMesh` / `addWaterLilyPatch`: notched floating lily pads with upturned
##      wet rims, radial veins, and lotus buds resting at `waterLevel`
##    - `shelfFungusMesh` / `addBarkShelfFungi`: terraced polypore bracket mushrooms
##      clinging directly to wet tree trunks
##    - `addWovenTimberDoorframe`: crooked hand-hewn timber posts, lashed driftwood
##      lintel, crossed vine bindings, and recessed threshold
##    - `addMullionedRoundWindow`: thick gnarled wood hoop frame + radial curved
##      lattice mullions + backlit parchment/amber pane
##    - `addSwampLanternOnHook`: gnarled curved root hook + forged chain links +
##      ribbed brass/iron storm lantern with glowing warm core
##    - `addCeramicAmphora`: hand-thrown ribbed clay jar with flared rim & twin handles
##
## 4. **Compile-Time `assetCraft` Spec Macro**
##    Validates dimensional units (`mm`, `cm`, `m`), wear/chisel amplitudes, and
##    fastener/coil counts at `nim c` compile time.
import std/[macros, math, sets]
import ./[api, forms, architecture, carving, prop_assembly]
import ../../cg/modeling_moulding_profile_nim/src/moulding_profile_lib as mp
export api, forms, architecture, carving, prop_assembly

type
  AssetCraftSpec* = object
    name*: string
    wearAmpM*: float32      ## 0..12 mm hand-chisel / hammered wear amplitude
    fastenerCount*: int     ## 0..48 bolts / rivets per flange ring
    springCoils*: int       ## 1..24 helical turns for coil springs
    flutes*: int            ## 0..64 knurling or architectural flutes
    detailScale*: float32   ## 0.25..4.0 global detail multiplier
    seed*: uint32

# ---------------------------------------------------------------------------
# Internal Deterministic Helpers
# ---------------------------------------------------------------------------
func acHashU32(x, y, z, seed: uint32): uint32 {.inline.} =
  var h = x * 0x27d4eb2d'u32 xor y * 0x165667b1'u32 xor z * 0xd3a2646c'u32 xor (seed * 0x9e3779b9'u32)
  h = (h xor (h shr 16)) * 0x7feb352d'u32
  h = (h xor (h shr 15)) * 0x846ca68b'u32
  h xor (h shr 16)

func acHashF(i: int, salt: int, seed: uint32): float32 {.inline.} =
  float32(acHashU32(uint32(i + 17), uint32(salt + 31), 7'u32, seed) shr 8) * (1'f32 / 16777216'f32)

func acSmoothstep(e0, e1, x: float32): float32 {.inline.} =
  let t = clamp((x - e0) / max(e1 - e0, 1e-6'f32), 0'f32, 1'f32)
  t * t * (3'f32 - 2'f32 * t)

# ---------------------------------------------------------------------------
# 0. Compile-Time `assetCraft` Spec Macro
# ---------------------------------------------------------------------------
proc parseAssetHead(head: NimNode): tuple[isPub: bool, name: NimNode] {.compileTime.} =
  if head.kind == nnkIdent: return (false, head)
  if head.kind == nnkCommand and head.len == 2 and head[0].kind == nnkIdent and head[0].strVal == "pub":
    return (true, head[1])
  if head.kind == nnkPostfix and head.len == 2 and head[0].strVal == "*":
    return (true, head[1])
  error("Expected `assetCraft <name>:` or `assetCraft pub <name>:`", head)

proc tryAssetFloat(n: NimNode): tuple[ok: bool, val: float64] {.compileTime.} =
  case n.kind
  of nnkFloatLit..nnkFloat64Lit: (true, n.floatVal)
  of nnkIntLit..nnkUInt64Lit: (true, float64(n.intVal))
  of nnkPrefix:
    if n.len == 2 and n[0].kind == nnkIdent:
      let inner = tryAssetFloat(n[1])
      if inner.ok:
        if n[0].strVal == "-": return (true, -inner.val)
        if n[0].strVal == "+": return (true, inner.val)
    (false, 0.0)
  of nnkDotExpr:
    if n.len == 2 and n[1].kind == nnkIdent:
      let inner = tryAssetFloat(n[0])
      if inner.ok:
        case n[1].strVal
        of "mm": return (true, inner.val * 0.001)
        of "cm": return (true, inner.val * 0.01)
        of "m": return (true, inner.val)
        else: discard
    (false, 0.0)
  else: (false, 0.0)

proc checkAssetBound(label: string, n: NimNode, lo, hi: float64) {.compileTime.} =
  let c = tryAssetFloat(n)
  if c.ok and (c.val < lo or c.val > hi):
    error("Compile-time assetCraft error: `" & label & "` = " & $c.val &
          " outside physical range [" & $lo & " .. " & $hi & "]", n)

macro assetCraft*(head: untyped, body: untyped): untyped =
  ## Compile-time validated hero-asset craft specification DSL.
  ## Enforces physical bounds on `wear`, `fasteners`, `springCoils`, `flutes`, and `detailScale`
  ## at `nim c` compile time and emits a zero-overhead `func <name>(): AssetCraftSpec`.
  let (isPub, nameNode) = parseAssetHead(head)
  if body.kind != nnkStmtList or body.len == 0:
    error("assetCraft body cannot be empty", body)

  var wearNode = newLit(0.0025'f32)
  var fastNode = newLit(8)
  var coilNode = newLit(7)
  var fluteNode = newLit(24)
  var scaleNode = newLit(1.0'f32)
  var seedNode = newLit(1981'u32)
  var seen = initHashSet[string]()

  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind != nnkAsgn or st[0].kind != nnkIdent:
      error("Expected `field = value` inside assetCraft", st)
    let k = st[0].strVal
    if seen.containsOrIncl(k):
      error("Duplicate assetCraft field `" & k & "`", st)
    let v = st[1]
    case k
    of "wear":
      checkAssetBound("wear", v, 0.0, 0.012)
      wearNode = newCall(ident("float32"), v)
    of "fasteners":
      checkAssetBound("fasteners", v, 0.0, 48.0)
      fastNode = newCall(ident("int"), v)
    of "springCoils":
      checkAssetBound("springCoils", v, 1.0, 24.0)
      coilNode = newCall(ident("int"), v)
    of "flutes":
      checkAssetBound("flutes", v, 0.0, 64.0)
      fluteNode = newCall(ident("int"), v)
    of "detailScale":
      checkAssetBound("detailScale", v, 0.25, 4.0)
      scaleNode = newCall(ident("float32"), v)
    of "seed":
      seedNode = newCall(ident("uint32"), v)
    else:
      error("Unknown assetCraft field `" & k &
            "` (expected wear, fasteners, springCoils, flutes, detailScale, seed)", st[0])

  let fnHead = if isPub: nnkPostfix.newTree(ident("*"), nameNode) else: nameNode
  let nameLit = newLit(nameNode.strVal)
  quote do:
    func `fnHead`(): AssetCraftSpec =
      AssetCraftSpec(
        name: `nameLit`,
        wearAmpM: `wearNode`,
        fastenerCount: `fastNode`,
        springCoils: `coilNode`,
        flutes: `fluteNode`,
        detailScale: `scaleNode`,
        seed: `seedNode`
      )

# ---------------------------------------------------------------------------
# 1. Hard-Surface Mechanical & Forged Metal Craft
# ---------------------------------------------------------------------------
proc cylinderMesh*(radius, height: float32, sides = 24): Mesh =
  ## Crisp capped cylinder centered vertically at `y = 0` (`[-height/2 .. +height/2]`).
  let hh = height * 0.5'f32
  var spec = mp.initMouldingSpec(0.0005'f32, -hh)
  mp.addSegment(spec, mp.stepSeg(max(0.0005'f32, radius - 0.0005'f32)))
  mp.addSegment(spec, mp.filletSeg(height))
  mp.addSegment(spec, mp.stepSeg(-max(0.0005'f32, radius - 0.0005'f32)))
  toSculptMesh(mp.revolveFluted(mp.sampleProfile(spec), sides = max(8, sides)))

proc machinedTurnedMesh*(profile: MouldingProfile, sides = 40,
                         flutes = 0, fluteDepth = 0.0'f32,
                         fluteStartY = 0.0'f32, fluteEndY = 1e6'f32,
                         twistRadPerUnit = 0.0'f32): Mesh =
  ## Sharp-crease machined lathe mesh via `moulding_profile_lib.revolveFluted`.
  ## Keeps chamfered shoulders and O-ring grooves razor-crisp with optional axial knurling!
  toSculptMesh(mp.revolveFluted(
    profile.samples,
    sides = max(12, sides),
    flutes = flutes,
    fluteDepth = fluteDepth,
    fluteStartY = fluteStartY,
    fluteEndY = fluteEndY,
    twistRadPerUnit = twistRadPerUnit,
    entasisAmp = 0.0'f32
  ))

proc machinedSleeveMesh*(spec: AssetCraftSpec, bore, radius, height, bevel,
                         fluteDepth: float32): Mesh =
  ## Hollow fluted collar from Y=0 to height. All dimensions including the
  ## two radii are in metres. Leave a plain seat on either end for seals.
  if not (0 < bore and 0 < bevel and 4*bevel < height and
          fluteDepth >= 0 and bore + max(bevel, fluteDepth) < radius and
          radius + height < Inf and spec.flutes in 0..64):
    raise newException(ValueError, "Invalid sleeve wall, bevel or length")
  var p = mp.initMouldingSpec(bore, 0)
  p.addSegment(mp.stepSeg(radius - bevel - bore))
  p.addSegment(mp.chamferSeg(bevel, bevel))
  p.addSegment(mp.filletSeg(bevel))
  p.addSegment(mp.filletSeg(height - 4*bevel))
  p.addSegment(mp.filletSeg(bevel))
  p.addSegment(mp.chamferSeg(-bevel, bevel))
  p.addSegment(mp.stepSeg(bore - radius + bevel))
  p.addSegment(mp.filletSeg(-height))
  machinedTurnedMesh(buildProfile(p), sides=max(40, spec.flutes*4),
    flutes=spec.flutes, fluteDepth=fluteDepth,
    fluteStartY=bevel, fluteEndY=height-bevel)

proc helicalSpringMesh*(coilRadius, wireRadius, height: float32,
                        turns = 7.0'f32, stepsPerTurn = 18,
                        wireSides = 8): Mesh =
  ## True 3D round-wire helical spring with squared flat end-coils that seat cleanly
  ## against machined flanges and compress/extend dynamically with `height`!
  let h = max(wireRadius * 2.4'f32 * max(1.0'f32, turns), height)
  let totalSteps = max(24, int(round(turns * float32(stepsPerTurn))))
  let maxTheta = turns * float32(2.0 * PI)
  let path: Curve = proc(t: float32): Point[Local] =
    let th = t * maxTheta
    # Flatten first and last 0.4 turns into squared spring seats
    let yNorm = acSmoothstep(0.0'f32, 0.07'f32, t) * 0.05'f32 +
                clamp((t - 0.05'f32) / 0.90'f32, 0'f32, 1'f32) * 0.90'f32 +
                acSmoothstep(0.93'f32, 1.0'f32, t) * 0.05'f32
    localPoint(cos(th) * coilRadius, yNorm * h, sin(th) * coilRadius)
  sweep(path, proc(t: float32): float32 = wireRadius, steps = totalSteps, sides = max(6, wireSides))

proc hexBoltMesh*(acrossFlats = 0.012'f32, headHeight = 0.007'f32,
                  washerRadius = 0.009'f32, washerHeight = 0.0022'f32,
                  shankDepth = 0.006'f32): Mesh =
  ## Chamfered 6-sided mechanical hex bolt head sitting on a circular washer collar.
  ## Origin sits on the flange mounting plane (`y = 0`), projecting along `+Y`.
  let rHex = acrossFlats / sqrt(3.0'f32)
  var spec = mp.initMouldingSpec(0.0002'f32, -shankDepth)
  mp.addSegment(spec, mp.stepSeg(rHex * 0.42'f32))
  mp.addSegment(spec, mp.filletSeg(shankDepth))
  mp.addSegment(spec, mp.stepSeg(max(0.0005'f32, washerRadius - rHex * 0.42'f32)))
  mp.addSegment(spec, mp.filletSeg(washerHeight))
  mp.addSegment(spec, mp.stepSeg(rHex - washerRadius))
  mp.addSegment(spec, mp.filletSeg(headHeight * 0.74'f32))
  mp.addSegment(spec, mp.chamferSeg(-rHex * 0.22'f32, headHeight * 0.26'f32))
  mp.addSegment(spec, mp.stepSeg(-(rHex * 0.78'f32 - 0.0002'f32)))
  toSculptMesh(mp.revolveFluted(mp.sampleProfile(spec), sides = 6))

proc addBoltRing*(art: var Sculpture, site: Mount,
                  ringRadius, yPos: float32, count = 8,
                  acrossFlats = 0.011'f32, headHeight = 0.0065'f32,
                  finish: Finish, facingDown = false, seed: uint32 = 11'u32) =
  ## Places a circular ring of chamfered hex bolts around a machined flange face.
  let bolt = hexBoltMesh(acrossFlats, headHeight, acrossFlats * 0.76'f32, headHeight * 0.30'f32)
  let n = max(3, count)
  for i in 0..<n:
    let a = float32(i) * float32(2.0 * PI) / float32(n)
    let spin = acHashF(i, 3, seed) * float32(PI / 3.0)
    var xf = moveBy(cos(a) * ringRadius, yPos, sin(a) * ringRadius) * yaw(radians(a + spin))
    if facingDown:
      xf = xf * pitch(radians(float32(PI)))
    art.put(site, "bolt_" & $i, bolt, finish, xf)

proc addLouvreShroud*(art: var Sculpture, site: Mount,
                      radius, height: float32, louvers = 10,
                      wallThick = 0.0045'f32, finish: Finish) =
  ## Cylindrical ventilated sand-guard / armored shroud with top/bottom stiffening rims
  ## and angled radial louvre ribs catching crisp specular highlights!
  let n = max(6, louvers)
  # Top and bottom chamfered retaining hoops
  for k, yH in [0.0'f32, height]:
    var rimSpec = mp.initMouldingSpec(radius - wallThick, -0.007'f32)
    mp.addSegment(rimSpec, mp.stepSeg(wallThick * 1.35'f32))
    mp.addSegment(rimSpec, mp.chamferSeg(wallThick * 0.35'f32, 0.003'f32))
    mp.addSegment(rimSpec, mp.filletSeg(0.010'f32))
    mp.addSegment(rimSpec, mp.chamferSeg(-wallThick * 0.35'f32, 0.003'f32))
    mp.addSegment(rimSpec, mp.stepSeg(-wallThick * 1.35'f32))
    mp.addSegment(rimSpec, mp.filletSeg(-0.016'f32))
    let rimM = toSculptMesh(mp.revolveFluted(mp.sampleProfile(rimSpec), sides = 32))
    art.put(site, "shroud_rim_" & $k, rimM, finish, moveBy(0'f32, yH, 0'f32))

  # Angled protective louvre slats bridging the two hoops
  let slatW = (float32(2.0 * PI) * radius / float32(n)) * 0.62'f32
  let slatM = blockMesh(vec3(slatW, height - 0.006'f32, wallThick * 1.15'f32), metres(0.0012'f32), 1)
  for i in 0..<n:
    let a = float32(i) * float32(2.0 * PI) / float32(n)
    art.put(site, "shroud_slat_" & $i, slatM, finish,
            moveBy(cos(a) * radius, height * 0.5'f32, sin(a) * radius) *
            yaw(radians(-a + float32(PI) * 0.5'f32 + 0.32'f32)))

proc braidedCableMesh*(centerline: Curve, cableRadius = 0.0065'f32,
                       twists = 14.0'f32, steps = 48, sides = 8): Mesh =
  ## Twisted multi-strand metallic tension cable / rope sweeping along any 3D `Curve`
  ## with a 3-lobed braided cross-section rotating smoothly along the path.
  let sec: Section = proc(across, along: float32): array[2, float32] =
    let a = across * float32(2.0 * PI)
    let twistA = a + along * twists * float32(2.0 * PI)
    let r = cableRadius * (0.82'f32 + 0.22'f32 * cos(twistA * 3.0'f32))
    [cos(a) * r, sin(a) * r]
  skin(centerline, sec, steps = max(16, steps), sides = max(6, sides), closed = true)

proc addForgedIronBrazier*(art: var Sculpture, site: Mount,
                           ironMat, brassMat, emberMat, woodMat: Finish,
                           scale = 1.0'f32, seed: uint32 = 41'u32) =
  ## Museum-grade hand-forged wrought-iron temple wall brazier:
  ## - Hammered backplate with 4 square-head forged iron spikes
  ## - Twin S-scrolled forged support brackets bracing the heavy fire basket
  ## - Double riveted iron hoops & 8 curved forged basket bars
  ## - Recessed ash pan, glowing cracked ember coals & charred criss-crossed timber brands
  let m = site.child("forgedBrazier", stretch(scale, scale, scale))

  # 1. Hammered wall-mount iron backplate + 4 square-head forged spikes
  let plate = chiseledStoneBlock(vec3(0.11'f32, 0.38'f32, 0.022'f32), bevel = 0.004'f32,
                                 chipAmp = 0.0018'f32, subdivSteps = 2, seed = seed)
  art.put(m, "backplate", plate, ironMat, moveBy(0'f32, -0.10'f32, -0.22'f32))
  let rivet = blockMesh(vec3(0.016'f32, 0.016'f32, 0.014'f32), metres(0.003'f32), 1)
  for idx, pt in [(-0.032'f32, 0.05'f32), (0.032'f32, 0.05'f32),
                  (-0.032'f32, -0.24'f32), (0.032'f32, -0.24'f32)]:
    art.put(m, "plate_rivet_" & $idx, rivet, brassMat, moveBy(pt[0], pt[1], -0.205'f32))

  # 2. Twin S-scroll forged iron support arm + decorative lower volute curl
  let armCurve: Curve = proc(t: float32): Point[Local] =
    let z = -0.21'f32 + t * 0.21'f32
    let y = -0.24'f32 + 0.14'f32 * t + 0.045'f32 * sin(t * float32(PI) * 1.4'f32)
    localPoint(0'f32, y, z)
  let armSec: Section = proc(across, along: float32): array[2, float32] =
    let a = across * float32(2.0 * PI)
    [cos(a) * 0.014'f32, sin(a) * 0.010'f32]
  art.put(m, "bracket_arm", skin(armCurve, armSec, 20, 8), ironMat)

  let braceCurve: Curve = proc(t: float32): Point[Local] =
    let z = -0.21'f32 + t * 0.15'f32
    let y = -0.02'f32 - 0.04'f32 * sin(t * float32(PI))
    localPoint(0'f32, y, z)
  art.put(m, "upper_tie", skin(braceCurve, armSec, 14, 8), ironMat)

  # Scrolled iron volute tucked beneath the bracket arm
  let vol = ionicVoluteMesh(outerRadius = 0.055'f32, thickness = 0.018'f32, turns = 1.65'f32, steps = 28)
  art.put(m, "bracket_volute", vol, ironMat,
          moveBy(0'f32, -0.135'f32, -0.145'f32) * yaw(radians(float32(PI) * 0.5'f32)))

  # 3. Heavy hammered fire-pan base + double riveted iron basket hoops
  var panSpec = mp.initMouldingSpec(0.002'f32, -0.14'f32)
  mp.addSegment(panSpec, mp.stepSeg(0.042'f32))
  mp.addSegment(panSpec, mp.ovoloSeg(0.075'f32, 0.068'f32, 8))
  mp.addSegment(panSpec, mp.chamferSeg(0.016'f32, 0.018'f32))
  mp.addSegment(panSpec, mp.stepSeg(-0.022'f32))
  mp.addSegment(panSpec, mp.cavettoSeg(-0.088'f32, -0.044'f32, 6))
  mp.addSegment(panSpec, mp.stepSeg(-0.021'f32))
  let panM = toSculptMesh(mp.revolveFluted(mp.sampleProfile(panSpec), sides = 24))
  art.put(m, "fire_pan", panM, ironMat)

  for hIdx, hoop in [(0.145'f32, -0.02'f32), (0.198'f32, 0.095'f32)]:
    let rH = hoop[0]; let yH = hoop[1]
    let band = torus(rH, 0.0105'f32, sides = 28, slices = 8)
    art.put(m, "hoop_" & $hIdx, band, ironMat, moveBy(0'f32, yH, 0'f32) * stretch(1'f32, 1.45'f32, 1'f32))

  # 8 curved forged basket cage ribs with curled top finials & brass rivets
  let ribCurve: Curve = proc(t: float32): Point[Local] =
    let r = 0.085'f32 + 0.125'f32 * pow(t, 0.82'f32) + 0.018'f32 * sin(t * float32(PI) * 1.8'f32)
    let y = -0.11'f32 + 0.255'f32 * t
    localPoint(r, y, 0'f32)
  let ribM = sweep(ribCurve, proc(t: float32): float32 = 0.0075'f32 * (1.15'f32 - 0.30'f32 * t), steps = 16, sides = 6)
  let stud = ball(0.008'f32, 8, 6)
  for k in 0..<8:
    let a = float32(k) * float32(2.0 * PI) / 8.0'f32
    art.put(m, "cage_rib_" & $k, ribM, ironMat, yaw(radians(a)))
    art.put(m, "hoop_stud_" & $k, stud, brassMat, moveBy(cos(a) * 0.205'f32, 0.095'f32, -sin(a) * 0.205'f32))

  # 4. Glowing bed of jagged coals + organically tapered charred timber brands
  let coalCore = deform(ball(0.112'f32, sides = 18, slices = 12), proc(p: Point[Local], u, v: float32): Point[Local] =
    let q = p.rawVec3
    let bump = 1.0'f32 + 0.24'f32 * sin(q[0] * 52.0'f32) * cos(q[2] * 48.0'f32) + 0.16'f32 * sin(q[1] * 64.0'f32)
    localPoint(q[0] * 1.12'f32 * bump, q[1] * 0.48'f32 * bump, q[2] * 1.12'f32 * bump))
  art.put(m, "ember_bed", coalCore, emberMat, moveBy(0'f32, -0.005'f32, 0'f32))

  let brandCurve: Curve = proc(t: float32): Point[Local] =
    localPoint(0.012'f32 * sin(t * float32(PI) * 1.3'f32), -0.10'f32 + t * 0.23'f32, 0.008'f32 * cos(t * float32(PI)))
  let brandM = sweep(brandCurve, proc(t: float32): float32 =
    0.017'f32 * (1.05'f32 - 0.58'f32 * pow(t, 1.5'f32)), steps = 12, sides = 7)
  for bIdx, ang in [0.2'f32, 1.45'f32, 2.75'f32, 4.15'f32, 5.25'f32]:
    let tilt = 0.44'f32 + 0.16'f32 * acHashF(bIdx, 9, seed)
    art.put(m, "charred_log_" & $bIdx, brandM, woodMat,
            moveBy(cos(ang) * 0.044'f32, 0.055'f32, sin(ang) * 0.044'f32) *
            yaw(radians(ang)) * pitch(radians(tilt)))

# ---------------------------------------------------------------------------
# 2. Ancient Stone & Lost-Wax Relic Craft (Mesoamerican / Temple Reliefs)
# ---------------------------------------------------------------------------
proc addSteppedFretFrieze*(art: var Sculpture, site: Mount,
                           width, height, reliefDepth: float32,
                           cells = 5, finish: Finish, seed: uint32 = 81'u32) =
  ## True 3D carved Pre-Columbian `xicalcoliuhqui` stepped-fret stone frieze band!
  ## Builds real projecting chiseled stone step-terraces + coiled spiral key blocks
  ## framed by upper and lower beveled stone fillets so raking shafts cast crisp geometric shadows.
  let n = max(1, cells)
  let cellW = width / float32(n)
  let barT = height * 0.13'f32
  let chip = min(0.0028'f32, reliefDepth * 0.12'f32)

  # Top & bottom continuous chiseled framing ledges
  for k, yB in [-height * 0.5'f32 + barT * 0.5'f32, height * 0.5'f32 - barT * 0.5'f32]:
    let ledge = chiseledStoneBlock(vec3(width, barT, reliefDepth * 1.15'f32),
                                   bevel = barT * 0.18'f32, chipAmp = chip, subdivSteps = 2, seed = seed + uint32(k))
    art.put(site, "fret_rail_" & $k, ledge, finish, moveBy(0'f32, yB, reliefDepth * 0.55'f32))

  let innerH = height - barT * 2.4'f32
  let stepW = cellW * 0.14'f32
  for i in 0..<n:
    let cx = -width * 0.5'f32 + (float32(i) + 0.5'f32) * cellW
    let sgn = if (i mod 2 == 0): 1.0'f32 else: -1.0'f32
    # 3-tier stepped pyramid half of the fret cell
    for st in 0..<3:
      let frac = float32(st + 1) / 3.0'f32
      let hTier = innerH * frac
      let xOff = cx - sgn * cellW * (0.34'f32 - float32(st) * 0.135'f32)
      let yOff = -innerH * 0.5'f32 + hTier * 0.5'f32
      let b = chiseledStoneBlock(vec3(stepW * 0.96'f32, hTier, reliefDepth),
                                 bevel = 0.003'f32, chipAmp = chip, subdivSteps = 2, seed = seed + uint32(i * 11 + st))
      art.put(site, "fret_step_" & $i & "_" & $st, b, finish, moveBy(xOff, yOff, reliefDepth * 0.48'f32))

    # Interlocking square-spiral Greek/Mesoamerican key hook in the opposite half
    let keyX = cx + sgn * cellW * 0.21'f32
    let keyBar = chiseledStoneBlock(vec3(cellW * 0.34'f32, innerH * 0.24'f32, reliefDepth),
                                    bevel = 0.003'f32, chipAmp = chip, subdivSteps = 2, seed = seed + uint32(i * 13 + 7))
    let keyLeg = chiseledStoneBlock(vec3(stepW * 0.90'f32, innerH * 0.72'f32, reliefDepth),
                                    bevel = 0.003'f32, chipAmp = chip, subdivSteps = 2, seed = seed + uint32(i * 13 + 8))
    let keyCore = chiseledStoneBlock(vec3(cellW * 0.17'f32, innerH * 0.30'f32, reliefDepth * 0.92'f32),
                                     bevel = 0.003'f32, chipAmp = chip, subdivSteps = 2, seed = seed + uint32(i * 13 + 9))
    art.put(site, "fret_keyT_" & $i, keyBar, finish, moveBy(keyX, innerH * 0.36'f32, reliefDepth * 0.48'f32))
    art.put(site, "fret_keyL_" & $i, keyLeg, finish, moveBy(keyX + sgn * cellW * 0.13'f32, 0'f32, reliefDepth * 0.48'f32))
    art.put(site, "fret_keyC_" & $i, keyCore, finish, moveBy(keyX - sgn * cellW * 0.04'f32, -innerH * 0.04'f32, reliefDepth * 0.44'f32))

proc addCarvedSunMedallion*(art: var Sculpture, site: Mount,
                             outerRadius = 1.12'f32, reliefDepth = 0.16'f32,
                             stoneMat, trimMat: Finish, seed: uint32 = 137'u32) =
  ## Monumental multi-tiered Mesoamerican carved stone solar calendar disc:
  ## - Stepped circular plinth & notched calendar ring
  ## - 16 carved tapered feather-ray wedges with beveled ridge spines
  ## - 24 recessed bead-and-glyph bosses around the inner dial
  ## - High-relief sculpted central sun-mask boss with brow ridge & radiating cheeks
  let chip = 0.0045'f32
  # 1. Stepped circular outer calendar drum (revolved with crisp sharp bevels)
  var ringSpec = mp.initMouldingSpec(outerRadius * 0.36'f32, 0.0'f32)
  mp.addSegment(ringSpec, mp.stepSeg(outerRadius * 0.64'f32))
  mp.addSegment(ringSpec, mp.filletSeg(reliefDepth * 0.38'f32))
  mp.addSegment(ringSpec, mp.chamferSeg(-outerRadius * 0.06'f32, reliefDepth * 0.14'f32))
  mp.addSegment(ringSpec, mp.stepSeg(-outerRadius * 0.12'f32))
  mp.addSegment(ringSpec, mp.filletSeg(reliefDepth * 0.24'f32))
  mp.addSegment(ringSpec, mp.chamferSeg(-outerRadius * 0.05'f32, reliefDepth * 0.12'f32))
  mp.addSegment(ringSpec, mp.stepSeg(-outerRadius * 0.32'f32))
  mp.addSegment(ringSpec, mp.filletSeg(-reliefDepth * 0.34'f32))
  mp.addSegment(ringSpec, mp.stepSeg(-outerRadius * 0.09'f32))
  let drum = chiselSculptMesh(toSculptMesh(mp.revolveFluted(mp.sampleProfile(ringSpec), sides = 44)),
                              chipAmp = chip, freq = 14.0'f32, seed = seed)
  art.put(site, "solar_drum", drum, stoneMat, pitch(radians(float32(PI) * 0.5'f32)))

  # 2. 16 radiating carved stone solar feather-rays (alternating major/minor beveled arrowheads!)
  let majorPoly = [
    [-0.085'f32, 0.00'f32],
    [ 0.085'f32, 0.00'f32],
    [ 0.058'f32, 0.24'f32],
    [ 0.000'f32, 0.40'f32],
    [-0.058'f32, 0.24'f32]
  ]
  let minorPoly = [
    [-0.055'f32, 0.00'f32],
    [ 0.055'f32, 0.00'f32],
    [ 0.036'f32, 0.16'f32],
    [ 0.000'f32, 0.26'f32],
    [-0.036'f32, 0.16'f32]
  ]
  let rayScale = outerRadius / 1.12'f32
  let majorRay = chiselSculptMesh(extrudeConcaveMesh(majorPoly, reliefDepth * 0.64'f32, 0.0'f32),
                                  chipAmp = chip * 0.8'f32, freq = 18.0'f32, seed = seed + 7'u32)
  let minorRay = chiselSculptMesh(extrudeConcaveMesh(minorPoly, reliefDepth * 0.46'f32, 0.0'f32),
                                  chipAmp = chip * 0.7'f32, freq = 18.0'f32, seed = seed + 11'u32)
  for k in 0..<16:
    let a = float32(k) * float32(2.0 * PI) / 16.0'f32
    let rStart = outerRadius * 0.82'f32
    let mesh = if (k mod 2 == 0): majorRay else: minorRay
    let mat = if (k mod 2 == 0): trimMat else: stoneMat
    art.put(site, "solar_ray_" & $k, mesh, mat,
            moveBy(cos(a) * rStart, sin(a) * rStart, reliefDepth * 0.16'f32) *
            roll(radians(a - float32(PI) * 0.5'f32)) * stretch(rayScale, rayScale, 1'f32))

  # 3. 20 carved stone calendar glyph blocks ringing the inner dial
  let glyphB = chiseledStoneBlock(vec3(outerRadius * 0.11'f32, outerRadius * 0.13'f32, reliefDepth * 0.42'f32),
                                  bevel = 0.007'f32, chipAmp = chip * 0.7'f32, subdivSteps = 2, seed = seed + 23'u32)
  for g in 0..<20:
    let a = float32(g) * float32(2.0 * PI) / 20.0'f32
    let rg = outerRadius * 0.62'f32
    art.put(site, "glyph_" & $g, glyphB, trimMat,
            moveBy(cos(a) * rg, sin(a) * rg, reliefDepth * 0.54'f32) * roll(radians(a)))

  # 4. Sculpted high-relief central sun boss (fluted medallion + carved brow & cheek volutes)
  let boss = chiselSculptMesh(carvedRosetteMesh(outerRadius * 0.34'f32, reliefDepth * 0.62'f32, 24),
                              chipAmp = chip * 0.6'f32, freq = 16.0'f32, seed = seed + 31'u32)
  art.put(site, "solar_center_boss", boss, trimMat, moveBy(0'f32, 0'f32, reliefDepth * 0.52'f32))

  let cheekVol = ionicVoluteMesh(outerRadius * 0.13'f32, reliefDepth * 0.28'f32, 1.75'f32, 28)
  for sIdx, sgn in [-1.0'f32, 1.0'f32]:
    art.put(site, "solar_volute_" & $sIdx, cheekVol, stoneMat,
            moveBy(sgn * outerRadius * 0.24'f32, -outerRadius * 0.08'f32, reliefDepth * 0.72'f32) *
            stretch(sgn, 1'f32, 1'f32))

proc addSteppedAltarMoulding*(art: var Sculpture, site: Mount,
                              width, depth, yPos: float32,
                              finish: Finish, scale = 1.0'f32, seed: uint32 = 53'u32) =
  ## Mitered 4-sided carved Pre-Columbian stepped stone moulding band wrapping an altar
  ## pedestal or dais with crisp hand-chiseled arrises.
  var spec = mp.initMouldingSpec(0.0'f32, 0.0'f32)
  mp.addSegment(spec, mp.filletSeg(0.022'f32 * scale))
  mp.addSegment(spec, mp.stepSeg(0.028'f32 * scale))
  mp.addSegment(spec, mp.chamferSeg(0.024'f32 * scale, 0.028'f32 * scale))
  mp.addSegment(spec, mp.filletSeg(0.032'f32 * scale))
  mp.addSegment(spec, mp.stepSeg(-0.020'f32 * scale))
  mp.addSegment(spec, mp.chamferSeg(-0.032'f32 * scale, 0.022'f32 * scale))
  let prof = buildProfile(spec)
  let hw = width * 0.5'f32
  let hd = depth * 0.5'f32
  let path = [
    vec3(-hw, yPos,  hd),
    vec3( hw, yPos,  hd),
    vec3( hw, yPos, -hd),
    vec3(-hw, yPos, -hd),
    vec3(-hw, yPos,  hd)
  ]
  let m = chiselSculptMesh(sweepMouldingMesh(prof, path, closed = true),
                           chipAmp = 0.0024'f32 * scale, freq = 22.0'f32, seed = seed)
  art.put(site, "stepped_moulding", m, finish)

proc addIdolFiligreeCrown*(art: var Sculpture, site: Mount,
                           goldMat, accentMat: Finish) =
  ## Lost-wax cast-gold Mesoamerican ceremonial jewelry & repoussé filigree fitted to
  ## the Chachapoyan Fertility Idol:
  ## - Beaded filigree crown diadem with radiating stepped gold crest plumes
  ## - Coiled spiral filigree ear-spools flanking the head
  ## - Twin hammered gold bead collar strands + ceremonial pectoral medallion
  # 1. Crown diadem band + 9 embossed gold beads + 5 stepped ceremonial plumes
  let band = torus(0.068'f32, 0.0065'f32, sides = 32, slices = 10)
  art.put(site, "crown_band", band, goldMat, moveBy(0'f32, 0.296'f32, 0.005'f32) * pitch(radians(-0.10'f32)))

  let bead = ball(0.0072'f32, 10, 8)
  for k in 0..<11:
    let a = -float32(PI) * 0.62'f32 + float32(k) * float32(PI) * 1.24'f32 / 10.0'f32
    art.put(site, "crown_bead_" & $k, bead, goldMat,
            moveBy(sin(a) * 0.072'f32, 0.300'f32 + 0.006'f32 * cos(a), cos(a) * 0.070'f32 + 0.006'f32))

  for pIdx in -2..2:
    let a = float32(pIdx) * 0.34'f32
    let hPlume = 0.046'f32 - float32(abs(pIdx)) * 0.007'f32
    let plume = acanthusLeafMesh(length = hPlume, width = 0.022'f32, curlForward = 0.008'f32,
                                 droopTip = 0.003'f32, thickness = 0.006'f32, lobes = 3, nu = 8, nv = 10)
    art.put(site, "crown_plume_" & $(pIdx + 2), plume, goldMat,
            moveBy(sin(a) * 0.062'f32, 0.305'f32, cos(a) * 0.062'f32 + 0.004'f32) *
            yaw(radians(a)) * pitch(radians(-0.18'f32)))

  # 2. Coiled spiral gold ear-spools + hammered drop pendants
  let earSpool = ionicVoluteMesh(outerRadius = 0.022'f32, thickness = 0.011'f32, turns = 1.85'f32, steps = 28)
  for sIdx, sgn in [-1.0'f32, 1.0'f32]:
    art.put(site, "ear_spool_" & $sIdx, earSpool, goldMat,
            moveBy(sgn * 0.074'f32, 0.242'f32, 0.004'f32) * yaw(radians(sgn * 0.24'f32)) * stretch(sgn, 1'f32, 1'f32))
    art.put(site, "ear_stud_" & $sIdx, ball(0.0085'f32, 10, 8), accentMat,
            moveBy(sgn * 0.076'f32, 0.242'f32, 0.012'f32))

  # 3. Beaded ceremonial collar necklace + central carved solar pectoral medallion on the chest
  let neckBead = ball(0.0068'f32, 10, 8)
  for k in 0..<13:
    let u = (float32(k) / 12.0'f32) * 2.0'f32 - 1.0'f32
    let a = u * 1.28'f32
    let drop = 0.020'f32 * (1.0'f32 - u * u)
    art.put(site, "collar_bead_" & $k, neckBead, goldMat,
            moveBy(sin(a) * 0.058'f32, 0.152'f32 - drop, cos(a) * 0.056'f32 + 0.006'f32))

  let pectoral = carvedRosetteMesh(radius = 0.020'f32, reliefDepth = 0.009'f32, cells = 16)
  art.put(site, "pectoral_medallion", pectoral, accentMat,
          moveBy(0'f32, 0.120'f32, 0.064'f32) * pitch(radians(0.14'f32)))

# ---------------------------------------------------------------------------
# 3. Vernacular Organic & Botanical Hero Craft
# ---------------------------------------------------------------------------
proc veinedBroadLeafMesh*(length = 0.42'f32, width = 0.24'f32,
                          droop = 0.12'f32, cupDepth = 0.026'f32,
                          thickness = 0.0075'f32, veinPairs = 7,
                          nu = 12, nv = 18): Mesh =
  ## Solid 3D botanical tropical broad-leaf blade (taro / elephant-ear / jungle fern):
  ## raised central petiole/midrib, lateral herringbone vein corrugations, organic heart-lobed
  ## base, gently ruffled margin, and graceful gravity droop.
  let ringN = max(12, nu * 2)
  let rows = max(12, nv)
  let piF = float32(PI)
  patch(ringN, rows, proc(u, v: float32): Point[Local] =
    let theta = u * float32(2.0 * PI)
    let s = -cos(theta)          # -1..+1 across leaf width
    let sideSin = sin(theta)     # +1 upper blade, -1 underside
    let absS = abs(s)
    # Cordate / heart-shaped broad tropical leaf silhouette tapering to an acuminate drip-tip
    let basalLobe = 0.35'f32 * exp(-pow((v - 0.16'f32) / 0.14'f32, 2.0'f32))
    let mainEnv = sin(pow(clamp(v, 0.001'f32, 0.999'f32), 0.65'f32) * piF)
    let ruffle = 1.0'f32 + 0.055'f32 * sin(v * float32(veinPairs) * piF * 2.0'f32) * acSmoothstep(0.12'f32, 0.85'f32, v)
    let halfW = max(0.002'f32, width * 0.5'f32 * (mainEnv + basalLobe) * ruffle * (1.0'f32 - 0.90'f32 * pow(v, 3.8'f32)))

    let x = s * halfW
    let archZ = length * v
    let droopY = 0.09'f32 * length * sin(v * piF * 0.72'f32) - droop * pow(v, 2.15'f32)

    # Raised central midrib & oblique herringbone lateral veins
    let midRib = exp(-absS * absS * 28.0'f32) * (1.0'f32 - 0.72'f32 * v)
    let veinPhase = (v * float32(veinPairs) - absS * 1.45'f32) * float32(2.0 * PI)
    let veinWave = sin(veinPhase) * acSmoothstep(0.08'f32, 0.88'f32, absS) * (1.0'f32 - 0.65'f32 * v)
    let cupY = cupDepth * (absS * absS * 0.85'f32 - 0.25'f32 * absS) * mainEnv
    let edgeWave = 0.010'f32 * absS * absS * sin(v * float32(veinPairs) * piF * 1.5'f32)

    let halfT = thickness * 0.5'f32 * (1.0'f32 - 0.65'f32 * v) * (1.0'f32 + 1.4'f32 * midRib)
    let yDisp = sideSin * halfT + cupY + edgeWave + veinWave * thickness * 0.75'f32 - max(0'f32, -sideSin) * midRib * thickness * 0.9'f32
    localPoint(x, droopY + yDisp, archZ),
    wrapU = true, wrapV = false)

proc addTropicalPlantCluster*(art: var Sculpture, site: Mount,
                              leafMat, stemMat: Finish,
                              leaves = 7, scale = 1.0'f32, seed: uint32 = 211'u32) =
  ## Grounded rosette of solid 3D veined broad-leaf tropical swamp plants with arched petioles!
  let leafM = veinedBroadLeafMesh(length = 0.44'f32 * scale, width = 0.25'f32 * scale,
                                  droop = 0.14'f32 * scale, cupDepth = 0.028'f32 * scale,
                                  thickness = 0.008'f32 * scale, veinPairs = 7, nu = 10, nv = 14)
  let n = max(3, leaves)
  for i in 0..<n:
    let a = float32(i) * float32(2.0 * PI) / float32(n) + (acHashF(i, 1, seed) - 0.5'f32) * 0.35'f32
    let stemH = (0.16'f32 + 0.16'f32 * acHashF(i, 2, seed)) * scale
    let reach = (0.14'f32 + 0.12'f32 * acHashF(i, 3, seed)) * scale
    let sc = 0.72'f32 + 0.46'f32 * acHashF(i, 4, seed)
    let pitchA = -0.34'f32 + 0.26'f32 * acHashF(i, 5, seed)
    let stemCurve: Curve = proc(t: float32): Point[Local] =
      localPoint(0'f32, stemH * sin(t * float32(PI) * 0.52'f32), reach * t * t)
    let stemM = sweep(stemCurve, proc(t: float32): float32 = (0.011'f32 - 0.005'f32 * t) * scale, steps = 10, sides = 6)
    let leafMount = yaw(radians(a))
    art.put(site, "petiole_" & $i, stemM, stemMat, leafMount)
    art.put(site, "blade_" & $i, leafM, leafMat,
            leafMount * moveBy(0'f32, stemH * sin(float32(PI) * 0.52'f32), reach) *
            pitch(radians(pitchA)) * stretch(sc, sc, sc))

proc lilyPadMesh*(radius = 0.18'f32, thickness = 0.0065'f32,
                  rimLift = 0.014'f32, sides = 24): Mesh =
  ## Floating V-notched water-lily pad with subtle radial leaf veins and a gently upturned wet rim!
  let cols = max(16, sides)
  let rings = 6
  let notchHalf = 0.24'f32 # radians half-angle of the signature V-notch
  let spanAngle = float32(2.0 * PI) - 2.0'f32 * notchHalf
  patch(cols, rings, proc(u, v: float32): Point[Local] =
    let a = notchHalf + u * spanAngle
    let rFrac = 0.06'f32 + 0.94'f32 * v
    let marginWave = 1.0'f32 + 0.035'f32 * sin(a * 9.0'f32) * v
    let r = radius * rFrac * marginWave
    let veins = 0.0022'f32 * sin(a * 14.0'f32) * v * (1.0'f32 - 0.35'f32 * v)
    let rim = rimLift * pow(max(0'f32, (v - 0.72'f32) / 0.28'f32), 2.0'f32)
    let y = thickness * (1.0'f32 - 0.35'f32 * v) + rim + veins
    localPoint(cos(a) * r, y, sin(a) * r),
    wrapU = false, wrapV = false)

proc addWaterLilyPatch*(art: var Sculpture, site: Mount,
                        centerX, centerZ, waterY, spreadRadius: float32,
                        count = 9, padMat, budMat: Finish, seed: uint32 = 307'u32) =
  ## Scatters an organic eddy cluster of floating notched water-lily pads and an occasional
  ## creamy pale lotus bud right on the calm water surface (`y = waterY`).
  let basePad = lilyPadMesh(radius = 0.17'f32, thickness = 0.006'f32, rimLift = 0.013'f32, sides = 22)
  let bud = taper(ball(0.030'f32, 12, 8), metres(-0.025'f32), metres(0.032'f32), 1.05'f32, 0.35'f32)
  for i in 0..<max(2, count):
    let r = spreadRadius * sqrt(acHashF(i, 1, seed))
    let th = acHashF(i, 2, seed) * float32(2.0 * PI)
    let rotY = acHashF(i, 3, seed) * float32(2.0 * PI)
    let sc = 0.65'f32 + 0.75'f32 * acHashF(i, 4, seed)
    let px = centerX + cos(th) * r
    let pz = centerZ + sin(th) * r
    art.put(site, "lily_pad_" & $i, basePad, padMat,
            moveBy(px, waterY + 0.002'f32, pz) * yaw(radians(rotY)) * stretch(sc, 1'f32, sc))
    if (i mod 4) == 1:
      art.put(site, "lily_bud_" & $i, bud, budMat,
              moveBy(px + 0.04'f32 * sc, waterY + 0.028'f32, pz - 0.03'f32 * sc) * stretch(0.85'f32, 1.35'f32, 0.85'f32))

proc shelfFungusMesh*(radius = 0.12'f32, thickness = 0.024'f32): Mesh =
  ## Semicircular terraced polypore bracket mushroom with concentric growth rings
  ## and wavy pale edge rim, designed to project horizontally from wet tree bark.
  patch(20, 12, proc(u, v: float32): Point[Local] =
    let a = (u - 0.5'f32) * float32(PI) * 1.08'f32 # -97 deg .. +97 deg projecting along +Z
    let th = (v - 0.5'f32) * float32(PI)          # underside -> rim -> top cap
    let radial = cos(th)
    let topMask = max(0'f32, sin(th))
    let lobe = 1.0'f32 + 0.14'f32 * sin(a * 5.0'f32) + 0.06'f32 * cos(a * 11.0'f32)
    let r = radius * (0.12'f32 + 0.88'f32 * radial) * lobe
    let rings = 0.0045'f32 * sin(radial * 22.0'f32) * topMask
    let y = sin(th) * thickness * (0.95'f32 - 0.55'f32 * radial) + rings
    localPoint(sin(a) * r, y, cos(a) * r * 0.82'f32),
    wrapU = false, wrapV = false)

proc addBarkShelfFungi*(art: var Sculpture, site: Mount,
                        trunkX, trunkZ, trunkRadius, baseY: float32,
                        facingYawRad: float32, count = 5,
                        fungusMat: Finish, seed: uint32 = 409'u32) =
  ## Terraced cluster of wet polypore bracket fungi sprouting along a mangrove trunk.
  let shelf = shelfFungusMesh(0.11'f32, 0.022'f32)
  for i in 0..<max(2, count):
    let a = facingYawRad + (acHashF(i, 1, seed) - 0.5'f32) * 1.15'f32
    let y = baseY + float32(i) * 0.075'f32 + (acHashF(i, 2, seed) - 0.5'f32) * 0.03'f32
    let sc = 0.65'f32 + 0.72'f32 * acHashF(i, 3, seed)
    let px = trunkX + sin(a) * (trunkRadius * 0.90'f32)
    let pz = trunkZ + cos(a) * (trunkRadius * 0.90'f32)
    art.put(site, "shelf_fungi_" & $i, shelf, fungusMat,
            moveBy(px, y, pz) * yaw(radians(a)) * stretch(sc, sc, sc))

proc addWovenTimberDoorframe*(art: var Sculpture, site: Mount,
                              openWidth = 0.88'f32, openHeight = 1.24'f32,
                              timberMat, vineMat: Finish, seed: uint32 = 521'u32) =
  ## Hand-hewn crooked driftwood doorway frame for an organic vernacular clay hut:
  ## - Twin gnarled timber jamb posts leaning gently inward
  ## - Thick arched driftwood lintel beam spanning the top opening
  ## - Crossed vine lashing bands binding lintel to posts + worn timber threshold step
  let hw = openWidth * 0.5'f32
  for sIdx, sgn in [-1.0'f32, 1.0'f32]:
    let jambCurve: Curve = proc(t: float32): Point[Local] =
      let bend = sgn * (0.045'f32 * sin(t * float32(PI)) - 0.035'f32 * t)
      let zWiggle = 0.032'f32 * sin(t * float32(PI) * 1.4'f32 + sgn)
      localPoint(sgn * (hw + 0.055'f32) + bend, -0.08'f32 + t * (openHeight + 0.16'f32), zWiggle)
    let jambM = sweep(jambCurve, proc(t: float32): float32 =
      0.068'f32 * (1.12'f32 - 0.24'f32 * t + 0.08'f32 * sin(t * 14.0'f32)), steps = 18, sides = 8)
    art.put(site, "door_jamb_" & $sIdx, jambM, timberMat)

    # Vine lashing coil tying the lintel corner to each jamb post
    let lashCurve: Curve = proc(t: float32): Point[Local] =
      let th = t * float32(2.0 * PI) * 3.5'f32
      let r = 0.078'f32
      localPoint(sgn * (hw + 0.03'f32) + cos(th) * r * 0.65'f32,
                 openHeight + 0.02'f32 + (t - 0.5'f32) * 0.11'f32,
                 sin(th) * r)
    art.put(site, "door_lash_" & $sIdx, sweep(lashCurve, proc(t: float32): float32 = 0.011'f32, 26, 6), vineMat)

  # Crooked arched driftwood lintel beam
  let lintelCurve: Curve = proc(t: float32): Point[Local] =
    let u = (t - 0.5'f32) * 2.0'f32
    let x = u * (hw + 0.28'f32)
    let y = openHeight + 0.05'f32 + 0.11'f32 * (1.0'f32 - u * u) + 0.020'f32 * sin(u * 5.0'f32)
    let z = 0.04'f32 + 0.025'f32 * cos(u * 3.0'f32)
    localPoint(x, y, z)
  let lintelM = sweep(lintelCurve, proc(t: float32): float32 =
    let u = (t - 0.5'f32) * 2.0'f32
    0.072'f32 * (1.06'f32 - 0.22'f32 * u * u), steps = 20, sides = 8)
  art.put(site, "door_lintel", lintelM, timberMat)

  # Worn hand-adzed threshold timber slab
  let stepM = chiseledStoneBlock(vec3(openWidth + 0.34'f32, 0.095'f32, 0.28'f32),
                                 bevel = 0.018'f32, chipAmp = 0.008'f32, subdivSteps = 2, seed = seed)
  art.put(site, "door_threshold", stepM, timberMat, moveBy(0'f32, 0.02'f32, 0.06'f32))

proc addMullionedRoundWindow*(art: var Sculpture, site: Mount,
                              radius = 0.36'f32, timberMat, glowPaneMat: Finish) =
  ## Organic round mud-hut window dressed with a thick gnarled timber ring frame,
  ## bent branch cross-mullions, and a recessed warm glowing parchment/amber pane!
  let ringCurve: Curve = proc(t: float32): Point[Local] =
    let a = t * float32(2.0 * PI)
    let r = radius * (1.0'f32 + 0.04'f32 * sin(a * 3.0'f32))
    localPoint(cos(a) * r, sin(a) * r, 0.015'f32 * cos(a * 2.0'f32))
  let hoop = sweep(ringCurve, proc(t: float32): float32 = 0.044'f32 * (1.0'f32 + 0.14'f32 * sin(t * 25.0'f32)),
                   steps = 28, sides = 8)
  art.put(site, "win_hoop", hoop, timberMat)

  # Curved horizontal & vertical branch mullions + diagonal lattice struts
  for mIdx, ang in [0.0'f32, float32(PI) * 0.5'f32, float32(PI) * 0.25'f32, -float32(PI) * 0.25'f32]:
    let isDiag = mIdx >= 2
    let rBar = if isDiag: 0.014'f32 else: 0.022'f32
    let mCurve: Curve = proc(t: float32): Point[Local] =
      let u = (t - 0.5'f32) * 2.0'f32
      let along = u * radius * 0.96'f32
      let bow = 0.018'f32 * (1.0'f32 - u * u) * (if isDiag: -1.0'f32 else: 1.0'f32)
      localPoint(along * cos(ang) - bow * sin(ang), along * sin(ang) + bow * cos(ang), -0.015'f32)
    art.put(site, "win_mullion_" & $mIdx, sweep(mCurve, proc(t: float32): float32 = rBar, 12, 6), timberMat)

  # Warm translucent backlit interior pane slightly recessed behind mullions
  let pane = cylinderMesh(radius * 0.92'f32, 0.016'f32, sides = 24)
  art.put(site, "win_pane", pane, glowPaneMat, moveBy(0'f32, 0'f32, -0.042'f32) * pitch(radians(float32(PI) * 0.5'f32)))

proc addSwampLanternOnHook*(art: var Sculpture, site: Mount,
                            woodMat, ironMat, brassMat, glowMat: Finish,
                            scale = 1.0'f32) =
  ## Gnarled driftwood hook jutting out from a hut or tree + forged chain + brass-capped
  ## caged swamp storm lantern casting warm localized firelight!
  let m = site.child("swampLantern", stretch(scale, scale, scale))

  # 1. Curved gnarled root hook projecting along +Z
  let hookCurve: Curve = proc(t: float32): Point[Local] =
    let z = t * 0.42'f32
    let y = 0.05'f32 * sin(t * float32(PI) * 1.15'f32) - 0.04'f32 * t * t
    let x = 0.028'f32 * sin(t * float32(PI) * 1.6'f32)
    localPoint(x, y, z)
  let hookM = sweep(hookCurve, proc(t: float32): float32 = 0.026'f32 * (1.15'f32 - 0.55'f32 * t), 16, 7)
  art.put(m, "root_hook", hookM, woodMat)

  # 2. 3 interlocking forged chain links hanging from hook tip (0, -0.02, 0.38)
  let linkM = torus(0.016'f32, 0.0042'f32, sides = 16, slices = 6)
  for i in 0..<3:
    let rotY = if (i mod 2 == 0): 0.0'f32 else: float32(PI) * 0.5'f32
    art.put(m, "chain_" & $i, linkM, ironMat,
            moveBy(0'f32, -0.035'f32 - float32(i) * 0.026'f32, 0.38'f32) *
            yaw(radians(rotY)) * pitch(radians(float32(PI) * 0.5'f32)) * stretch(0.75'f32, 1.25'f32, 1'f32))

  # 3. Brass-capped ribbed storm lantern body at (0, -0.24, 0.38)
  let lSite = m.child("lanternBody", moveBy(0'f32, -0.24'f32, 0.38'f32))
  var capSpec = mp.initMouldingSpec(0.002'f32, 0.095'f32)
  mp.addSegment(capSpec, mp.stepSeg(0.028'f32))
  mp.addSegment(capSpec, mp.filletSeg(0.022'f32))
  mp.addSegment(capSpec, mp.chamferSeg(0.056'f32, -0.032'f32))
  mp.addSegment(capSpec, mp.filletSeg(-0.014'f32))
  mp.addSegment(capSpec, mp.stepSeg(-0.084'f32))
  let capM = toSculptMesh(mp.revolveFluted(mp.sampleProfile(capSpec), sides = 20))
  art.put(lSite, "cap", capM, brassMat)

  var baseSpec = mp.initMouldingSpec(0.002'f32, -0.105'f32)
  mp.addSegment(baseSpec, mp.stepSeg(0.068'f32))
  mp.addSegment(baseSpec, mp.chamferSeg(0.012'f32, 0.022'f32))
  mp.addSegment(baseSpec, mp.filletSeg(0.018'f32))
  mp.addSegment(baseSpec, mp.stepSeg(-0.078'f32))
  let baseM = toSculptMesh(mp.revolveFluted(mp.sampleProfile(baseSpec), sides = 20))
  art.put(lSite, "base", baseM, brassMat)

  # 4 vertical brass guard struts + glowing lantern globe
  let strutM = cylinderMesh(0.0045'f32, 0.145'f32, sides = 8)
  for k in 0..<4:
    let a = float32(k) * float32(PI) * 0.5'f32 + 0.39'f32
    art.put(lSite, "strut_" & $k, strutM, ironMat, moveBy(cos(a) * 0.068'f32, -0.002'f32, sin(a) * 0.068'f32))

  let globe = taper(ball(0.052'f32, 16, 12), metres(-0.05'f32), metres(0.05'f32), 0.92'f32, 1.05'f32)
  art.put(lSite, "flame_globe", globe, glowMat, moveBy(0'f32, 0.002'f32, 0'f32) * stretch(0.95'f32, 1.28'f32, 0.95'f32))

proc addCeramicAmphora*(art: var Sculpture, site: Mount,
                        clayMat: Finish, height = 0.42'f32,
                        seed: uint32 = 601'u32) =
  ## Hand-thrown rustic clay water amphora with flared potter's rim, belly fluting/ribbing,
  ## and twin curved clay loop handles resting organically on the ground (`y = 0`).
  let s = height / 0.42'f32
  var spec = mp.initMouldingSpec(0.002'f32, 0.0'f32)
  mp.addSegment(spec, mp.stepSeg(0.068'f32 * s))
  mp.addSegment(spec, mp.ovoloSeg(0.088'f32 * s, 0.18'f32 * s, 10))
  mp.addSegment(spec, mp.cavettoSeg(-0.095'f32 * s, 0.14'f32 * s, 8))
  mp.addSegment(spec, mp.filletSeg(0.055'f32 * s))
  mp.addSegment(spec, mp.torusSeg(0.014'f32 * s, 0.028'f32 * s, 8))
  mp.addSegment(spec, mp.stepSeg(-0.018'f32 * s))
  mp.addSegment(spec, mp.filletSeg(-0.085'f32 * s))
  mp.addSegment(spec, mp.stepSeg(-0.042'f32 * s))
  let body = chiselSculptMesh(toSculptMesh(mp.revolveFluted(mp.sampleProfile(spec), sides = 28)),
                              chipAmp = 0.0022'f32 * s, freq = 22.0'f32, seed = seed)
  art.put(site, "amphora_body", body, clayMat)

  for sIdx, sgn in [-1.0'f32, 1.0'f32]:
    let hCurve: Curve = proc(t: float32): Point[Local] =
      let a = t * float32(PI)
      let x = sgn * (0.068'f32 + 0.088'f32 * sin(a)) * s
      let y = (0.21'f32 + 0.15'f32 * t + 0.025'f32 * sin(a)) * s
      localPoint(x, y, 0'f32)
    art.put(site, "amphora_handle_" & $sIdx,
            sweep(hCurve, proc(t: float32): float32 = 0.013'f32 * s, 14, 7), clayMat)
