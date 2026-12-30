## Candlelit Parisian Bistro Set & Hero Tabletop Props ("Table for Two").
##
## Exports:
## - `BistroLayout` & `defaultBistroLayout*()`: verified world coordinates for table,
##   seats, eyes, candle wick, wine glass bases & stem grip targets, sconces, and bokeh orbs.
## - `BistroRig` & `newBistroRig*(...)`: pre-baked `FlameTake`, `WaxTake`, raytraced-AO
##   static set, and cached hero meshes for fast multi-frame emission.
## - `emitBistroSet*(art, rig, t, ...)`: emits the 360° bistro, draped linen table,
##   live flickering candle, background votives, and dynamically poseable wine glasses.
## - `applyBistroLighting*(ex, rig, t, ...)`: calibrated `clCandlelitSalon` dusk +
##   candlelight look with 6 diffuse bounces, AgX Punchy film, 2x anamorphic oval bokeh,
##   and GPU volumetric `flameSamples` (`bistroFlameGlsl`).
import std/[algorithm, math, options, strutils]
import ../../src/sculpt/[
  api, forms, surface, studio, cinema, room_dsl, cafecraft, candle, palette, entropy
]
export candle.flameGlsl

const
  bistroFlameGlsl* = candle.flameGlsl

type
  BistroLayout* = object
    roomWidth*, roomDepth*, roomHeight*: float32
    tableCenter*: Vec3
    tableWidth*, tableDepth*: float32
    tableTopY*: float32          ## Top of walnut/marble table slab under the cloth.
    clothSurfaceY*: float32      ## Exact resting plane on top of the draped linen tablecloth.
    lucasChairPos*: Vec3
    lucasChairYaw*: float32
    lucasSeatTopY*: float32
    lucasEyePos*: Vec3
    claireChairPos*: Vec3
    claireChairYaw*: float32
    claireSeatTopY*: float32
    claireEyePos*: Vec3
    candleBasePos*: Vec3
    candleTopPos*: Vec3
    candleWickPos*: Vec3
    lucasGlassPos*: Vec3
    lucasGlassStemPos*: Vec3
    claireGlassPos*: Vec3
    claireGlassStemPos*: Vec3
    wineBottlePos*: Vec3
    budVasePos*: Vec3
    sconcePositions*: seq[Vec3]
    bokehOrbPositions*: seq[Vec3]

  BistroRig* = ref object
    layout*: BistroLayout
    durationSec*: float32
    fire*: FlameTake
    wax*: WaxTake
    builtRoom*: BuiltRoom
    staticArt*: Sculpture
    wineGlassMesh*: Mesh
    wineLiquidMesh*: Mesh
    wickMesh*: Mesh
    flameFallbackMesh*: Mesh
    votiveFlameMesh*: Mesh
    votiveGlowPositions*: seq[Vec3]

# ---------------------------------------------------------------------------
# 1. Architecture Macro (360° Enclosed Parisian Bistro Salon)
# ---------------------------------------------------------------------------
architecturalRoom pub bistroSalonRoom:
  style = baroqueMuseumStyle()
  size = (6.4.m, 7.6.m, 3.8.m)
  ceiling = ckCoffered
  chandelier = false
  floor = fkWarmWalnut
  seed = 1894'u32
  wall left:  frenchArchWindows(count = 2, drapes = true, streetBackdrop = true)
  wall back:  walnutBoiserie(mirror = true, sconces = true)
  wall right: walnutBoiserie(mirror = false, sconces = true)
  wall rear:  enclosedPlaster()

# ---------------------------------------------------------------------------
# 2. Calibrated Materials & Dual-Surface Micro-Linen Weave
# ---------------------------------------------------------------------------
# Ivory/ecru woven dining linen with micro-normal cross-weave relief, slub threads,
# and baked cavity/contact AO darkening under plates, glasses, and candlestick.
dualSurface bistroLinenWeave:
  let uW = worldX * 340.0
  let vW = worldZ * 340.0
  let yW = worldY * 340.0
  let warp = sin(uW + 0.45 * sin(vW * 0.25))
  let weft = sin(vW + yW + 0.45 * sin(uW * 0.25))
  let weave = 0.5 * (warp * weft)
  let slub = fbm(26.0 * worldX, 26.0 * worldY, 26.0 * worldZ)
  let macroFold = fbm(3.2 * worldX, 2.8 * worldY, 3.2 * worldZ)
  let cav = clamp(varyingY, 0.0, 1.0)
  let con = clamp(varyingZ, 0.0, 1.0)
  let ao = 1.0 - 0.34 * cav - 0.42 * con
  relief = 0.00028 * weave + 0.00035 * slub + 0.0006 * macroFold
  let tone = (0.94 + 0.055 * weave + 0.045 * slub + 0.03 * macroFold) * ao
  red = clamp(red * tone, 0.04, 0.88)
  green = clamp(green * tone * (0.99 + 0.015 * slub), 0.035, 0.84)
  blue = clamp(blue * tone * (0.97 + 0.02 * weave), 0.03, 0.78)
  roughness = clamp(0.88 + 0.07 * slub + 0.05 * con, 0.76, 0.98)

func ivoryTableLinen*(): Finish =
  ## Warm ivory/ecru French bistro tablecloth (linear RGB calibrated, no sheen on paired base).
  enamel(srgb(0.82, 0.76, 0.67), metal = 0.0'f32, roughness = 0.90'f32).withSurface(bistroLinenWeave)

func ecruNapkinLinen*(): Finish =
  ## Slightly warmer oatmeal-ecru folded napkin contrasting softly against the tablecloth.
  enamel(srgb(0.73, 0.66, 0.56), metal = 0.0'f32, roughness = 0.92'f32).withSurface(bistroLinenWeave)

func crystalWineGlass*(): Finish =
  ## Ultra-clear lead-crystal stemware (pure physical IOR 1.52 Fresnel, zero double-coat haze).
  enamel(vec3(0.99'f32, 0.995'f32, 1.0'f32), metal = 0.0'f32, roughness = 0.010'f32,
         coat = 0.0'f32, refract = 0.97'f32, ior = 1.52'f32, abbe = 54.0'f32)

func bordeauxWineFinish*(): Finish =
  ## Deep jewel-like ruby Bordeaux wine catching warm candlelight catchlights on the meniscus.
  enamel(srgb(0.32, 0.006, 0.014), metal = 0.0'f32, roughness = 0.045'f32,
         coat = 0.25'f32, coatRoughness = 0.015'f32, refract = 0.0'f32, ior = 1.34'f32)

func clearWaterFinish*(): Finish =
  enamel(vec3(0.94, 0.98, 0.99), metal = 0.0'f32, roughness = 0.015'f32,
         coat = 0.95'f32, coatRoughness = 0.01'f32, refract = 0.95'f32, ior = 1.333'f32)

func bordeauxBottleGlass*(): Finish =
  ## Dark emerald-olive Bordeaux bottle glass (high clearcoat reflection + subtle deep green tint).
  enamel(srgb(0.035, 0.085, 0.038), metal = 0.02'f32, roughness = 0.022'f32,
         coat = 1.0'f32, coatRoughness = 0.010'f32, refract = 0.34'f32, ior = 1.52'f32)

func wineLabelPaper*(): Finish =
  enamel(srgb(0.86, 0.80, 0.68), metal = 0.0'f32, roughness = 0.78'f32)

func wineLabelCrest*(): Finish =
  enamel(srgb(0.36, 0.06, 0.08), metal = 0.12'f32, roughness = 0.52'f32)

func wineFoilCapsule*(): Finish =
  enamel(srgb(0.28, 0.045, 0.065), metal = 0.78'f32, roughness = 0.28'f32, coat = 0.35'f32)

func agedBrassCandlestick*(): Finish =
  enamel(srgb(0.74, 0.55, 0.24), metal = 0.94'f32, roughness = 0.24'f32, coat = 0.20'f32)

func rosePetalVelvet*(): Finish =
  enamel(srgb(0.46, 0.032, 0.052), metal = 0.0'f32, roughness = 0.62'f32,
         sheen = 0.48'f32, sss = 0.26'f32, sssRadius = vec3(0.004, 0.0008, 0.0010))

func roseStemGreen*(): Finish =
  enamel(srgb(0.14, 0.24, 0.10), metal = 0.0'f32, roughness = 0.56'f32, coat = 0.18'f32)

dualSurface bistroVisibleGlow:
  emitRed = param0
  emitGreen = param1
  emitBlue = param2

func visibleOnlyGlow*(base: Finish, glowColor: Vec3): Finish =
  ## Visually emissive `dualSurface` finish with static `m.glow = vec3(0)` so decorative
  ## globes, bokeh orbs, and votives still glow directly to camera & specular reflections
  ## while contributing 0 W to `bvh.emitters` (leaving ~100% of NEE rays for the hero candle!).
  result = base
  result.glow = vec3(0'f32, 0'f32, 0'f32)
  result = result.withSurface(bistroVisibleGlow, [glowColor[0], glowColor[1], glowColor[2], 0'f32])

func frostedVotiveGlass*(): Finish =
  visibleOnlyGlow(
    enamel(srgb(0.92, 0.64, 0.34), metal = 0.0'f32, roughness = 0.32'f32,
           coat = 0.75'f32, coatRoughness = 0.08'f32, refract = 0.45'f32, ior = 1.50'f32),
    vec3(3.2, 1.55, 0.42)
  )

# ---------------------------------------------------------------------------
# 3. Hero Procedural Meshes (Tablecloth, Candlestick, Bordeaux Glass, Bottle, Cutlery, Roses)
# ---------------------------------------------------------------------------
proc drapedTableclothMesh*(tableW, tableD, clothY: float32, drop = 0.235'f32): Mesh =
  ## Draped ivory linen tablecloth over a rounded-corner `tableW x tableD` tabletop.
  ## Strictly flat at `y = clothY` across the prop zone (zero floating/sinking, zero Z-fighting
  ## against the underlying `tableTopY = clothY - 0.005` table slab) with C1-smooth edge rollover
  ## and organically gathered corner pleats hanging cleanly outside the apron!
  let hw = tableW * 0.5'f32 + 0.004'f32
  let hd = tableD * 0.5'f32 + 0.004'f32
  let fullW = (hw + drop) * 2.0'f32
  let fullD = (hd + drop) * 2.0'f32
  let rBevel = 0.020'f32
  let rBend = 0.016'f32
  let bendArc = rBend * float32(PI) * 0.5'f32

  result = patch(96, 96, proc(u, v: float32): Point[Local] =
    # +u -> +X, +v -> -Z so cross(dP/du, dP/dv) points +Y (upward) on top and outward on skirts!
    let cx = (u - 0.5'f32) * fullW
    let cz = (0.5'f32 - v) * fullD
    let ax = abs(cx)
    let az = abs(cz)
    let sx = if cx < 0'f32: -1.0'f32 else: 1.0'f32
    let sz = if cz < 0'f32: -1.0'f32 else: 1.0'f32

    let innerX = hw - rBevel
    let innerZ = hd - rBevel
    let ox = max(0'f32, ax - innerX)
    let oz = max(0'f32, az - innerZ)
    let cornerDist = hypot(ox, oz)
    let dOut =
      if ox > 0'f32 or oz > 0'f32: cornerDist - rBevel
      else: max(ax - hw, az - hd)

    if dOut <= 0'f32:
      # Dead-flat resting surface across the tabletop prop zone!
      return localPoint(cx, clothY, cz)

    # Outward normal & perimeter anchor on the rounded tabletop rim
    var dirX, dirZ, baseX, baseZ: float32
    if ox > 0'f32 and oz > 0'f32:
      let invL = 1.0'f32 / max(cornerDist, 1e-5'f32)
      dirX = sx * (ox * invL)
      dirZ = sz * (oz * invL)
      baseX = sx * innerX + dirX * rBevel
      baseZ = sz * innerZ + dirZ * rBevel
    elif ox > 0'f32:
      dirX = sx
      dirZ = 0'f32
      baseX = sx * hw
      baseZ = cz
    else:
      dirX = 0'f32
      dirZ = sz
      baseX = cx
      baseZ = sz * hd

    let sBend = min(dOut, bendArc)
    let ang = sBend / rBend
    let sHang = max(0'f32, dOut - bendArc)

    # Natural gravity-draped linen hang clearing the walnut apron & legs without flaring into seated laps
    let radOut = rBend * sin(ang) + sHang * 0.018'f32
    let yDrop = rBend * (1.0'f32 - cos(ang)) + sHang * 0.998'f32

    # Natural corner pleats peaking along the 4 diagonal drapes where excess square cloth gathers
    let cornerBias = smoothstep(0.08'f32, 0.82'f32, min(abs(dirX), abs(dirZ)) * 1.4142'f32)
    let hangRamp = smoothstep(0.0'f32, 0.14'f32, sHang)
    let phi = arctan2(cz, cx)
    let pleat = (0.0045'f32 + 0.0175'f32 * cornerBias) * sin(phi * 16.0'f32 + sHang * 3.5'f32) * hangRamp +
                (0.0022'f32 + 0.0055'f32 * cornerBias) * cos(phi * 28.0'f32 - 0.7'f32) * smoothstep(0.02'f32, 0.18'f32, sHang)
    # Soft scalloped corner hem drop
    let hemExtra = 0.018'f32 * cornerBias * hangRamp

    let x = baseX + dirX * (radOut + pleat)
    let z = baseZ + dirZ * (radOut + pleat)
    let y = clothY - yDrop - hemExtra
    localPoint(x, y, z)
  )
  result.validate()

proc brassCandlestickMesh*(): Mesh =
  ## Classical turned Parisian aged-brass taper candlestick (origin flush at `y = 0`,
  ## drip bobeche at `y = 0.148 m`, socket cup interior at `y = 0.158..0.174 m`).
  const prof = [
    (0.0010'f32, 0.0000'f32),
    (0.0560'f32, 0.0000'f32),
    (0.0570'f32, 0.0045'f32),
    (0.0535'f32, 0.0095'f32),
    (0.0470'f32, 0.0130'f32),
    (0.0450'f32, 0.0185'f32),
    (0.0310'f32, 0.0270'f32),
    (0.0210'f32, 0.0360'f32),
    (0.0150'f32, 0.0440'f32),
    (0.0215'f32, 0.0540'f32), # lower knop
    (0.0125'f32, 0.0650'f32),
    (0.0102'f32, 0.0880'f32), # slender stem waist
    (0.0165'f32, 0.1040'f32), # upper baluster swell
    (0.0110'f32, 0.1200'f32),
    (0.0185'f32, 0.1320'f32), # collar ring
    (0.0120'f32, 0.1400'f32),
    (0.0315'f32, 0.1480'f32), # flared drip bobeche
    (0.0330'f32, 0.1520'f32),
    (0.0295'f32, 0.1540'f32),
    (0.0175'f32, 0.1520'f32),
    (0.0155'f32, 0.1720'f32), # candle socket outer wall
    (0.0170'f32, 0.1755'f32), # socket rolled lip
    (0.0132'f32, 0.1755'f32),
    (0.0122'f32, 0.1560'f32), # socket inner wall (snug around 11.5 mm taper!)
    (0.0010'f32, 0.1550'f32),
  ]
  var section: seq[Profile]
  for p in prof: section.add (p[0], p[1])
  result = revolve(section, 56)
  result.validate()

proc bordeauxWineGlassMesh*(): Mesh =
  ## Crystal stemmed Bordeaux wine glass (origin flush at `y = 0`, total height `0.215 m`,
  ## slender stem `y = 0.010..0.104 m`, mid-stem grip at `y = 0.068 m`, bowl belly `r = 0.043 m`).
  const prof = [
    # Circular weighted foot
    (0.0008'f32, 0.0000'f32),
    (0.0365'f32, 0.0000'f32),
    (0.0372'f32, 0.0022'f32),
    (0.0350'f32, 0.0042'f32),
    (0.0190'f32, 0.0068'f32),
    (0.0068'f32, 0.0110'f32),
    # Slender pulled crystal stem
    (0.0044'f32, 0.0180'f32),
    (0.0040'f32, 0.0580'f32),
    (0.0043'f32, 0.0960'f32),
    (0.0068'f32, 0.1050'f32),
    # Outer Bordeaux tulip bowl
    (0.0185'f32, 0.1110'f32),
    (0.0315'f32, 0.1210'f32),
    (0.0402'f32, 0.1350'f32),
    (0.0432'f32, 0.1500'f32),
    (0.0422'f32, 0.1680'f32),
    (0.0385'f32, 0.1900'f32),
    (0.0338'f32, 0.2135'f32),
    (0.0332'f32, 0.2150'f32), # fine polished drinking rim
    (0.0322'f32, 0.2135'f32),
    # Inner bowl wall (~1.3 mm crystal wall)
    (0.0368'f32, 0.1900'f32),
    (0.0405'f32, 0.1680'f32),
    (0.0416'f32, 0.1500'f32),
    (0.0385'f32, 0.1355'f32),
    (0.0298'f32, 0.1225'f32),
    (0.0165'f32, 0.1138'f32),
    (0.0008'f32, 0.1120'f32),
  ]
  var section: seq[Profile]
  for p in prof: section.add (p[0], p[1])
  result = revolve(section, 56)
  result.validate()

proc bordeauxWineLiquidMesh*(): Mesh =
  ## Deep ruby wine volume inside `bordeauxWineGlassMesh` (inset 0.5 mm to avoid coplanar
  ## glass Z-fighting) topped with an authentic concave capillary meniscus!
  const prof = [
    (0.0008'f32, 0.1126'f32),
    (0.0160'f32, 0.1144'f32),
    (0.0292'f32, 0.1230'f32),
    (0.0379'f32, 0.1358'f32),
    (0.0410'f32, 0.1500'f32),
    (0.0408'f32, 0.1560'f32), # capillary meniscus rim rising gently along glass wall
    (0.0394'f32, 0.1544'f32),
    (0.0350'f32, 0.1536'f32),
    (0.0235'f32, 0.1534'f32),
    (0.0008'f32, 0.1534'f32),
  ]
  var section: seq[Profile]
  for p in prof: section.add (p[0], p[1])
  result = revolve(section, 48)
  result.validate()

proc picardieWaterMesh*(): Mesh =
  ## Clear water fill inside `picardieTumbler` with subtle concave meniscus.
  const prof = [
    (0.0008'f32, 0.0132'f32),
    (0.0244'f32, 0.0138'f32),
    (0.0273'f32, 0.0170'f32),
    (0.0295'f32, 0.0560'f32),
    (0.0303'f32, 0.0650'f32),
    (0.0285'f32, 0.0638'f32),
    (0.0200'f32, 0.0635'f32),
    (0.0008'f32, 0.0635'f32),
  ]
  var section: seq[Profile]
  for p in prof: section.add (p[0], p[1])
  result = revolve(section, 40)
  result.validate()

proc bordeauxBottleMesh*(): Mesh =
  ## Classic high-shoulder French Bordeaux 750 ml wine bottle (`r = 0.038 m`, height `0.304 m`).
  const prof = [
    (0.0010'f32, 0.0160'f32), # recessed punt inside base
    (0.0230'f32, 0.0020'f32),
    (0.0320'f32, 0.0000'f32),
    (0.0365'f32, 0.0030'f32),
    (0.0382'f32, 0.0120'f32),
    (0.0382'f32, 0.1780'f32), # cylindrical body
    (0.0368'f32, 0.1940'f32), # high Bordeaux shoulder
    (0.0315'f32, 0.2090'f32),
    (0.0220'f32, 0.2220'f32),
    (0.0155'f32, 0.2340'f32),
    (0.0144'f32, 0.2820'f32), # slender neck
    (0.0164'f32, 0.2860'f32), # collar lip ring
    (0.0164'f32, 0.2990'f32),
    (0.0145'f32, 0.3040'f32),
    (0.0010'f32, 0.3040'f32),
  ]
  var section: seq[Profile]
  for p in prof: section.add (p[0], p[1])
  result = revolve(section, 48)
  result.validate()

proc wineBottleLabelMesh*(y0, y1, radius: float32): Mesh =
  ## Crisp wrap-around printed wine label band (open cylinder slightly proud of bottle wall).
  patch(48, 4, proc(u, v: float32): Point[Local] =
    let a = u * Turn
    let y = y0 + (y1 - y0) * v
    localPoint(radius * cos(a), y, -radius * sin(a)), wrapU = true)

proc wineBottleCapsuleMesh*(): Mesh =
  ## Metallic burgundy foil capsule sheathing the bottle neck (`y = 0.254..0.3055 m`).
  const prof = [
    (0.0149'f32, 0.2540'f32),
    (0.0149'f32, 0.2825'f32),
    (0.0169'f32, 0.2860'f32),
    (0.0169'f32, 0.2995'f32),
    (0.0150'f32, 0.3052'f32),
    (0.0010'f32, 0.3052'f32),
  ]
  var section: seq[Profile]
  for p in prof: section.add (p[0], p[1])
  result = revolve(section, 40)
  result.validate()

proc crystalBudVaseMesh*(): Mesh =
  ## Low turned crystal bistro bud vase (height `0.112 m`, base `r = 0.027 m`, neck `r = 0.011 m`).
  const prof = [
    (0.0010'f32, 0.0000'f32),
    (0.0265'f32, 0.0000'f32),
    (0.0295'f32, 0.0100'f32),
    (0.0325'f32, 0.0320'f32),
    (0.0295'f32, 0.0580'f32),
    (0.0170'f32, 0.0800'f32),
    (0.0118'f32, 0.0980'f32),
    (0.0155'f32, 0.1110'f32),
    (0.0132'f32, 0.1125'f32),
    (0.0096'f32, 0.0980'f32),
    (0.0140'f32, 0.0750'f32),
    (0.0255'f32, 0.0320'f32),
    (0.0210'f32, 0.0120'f32),
    (0.0010'f32, 0.0110'f32),
  ]
  var section: seq[Profile]
  for p in prof: section.add (p[0], p[1])
  result = revolve(section, 44)
  result.validate()

proc rosePetalMesh*(width, height, cup, curl: float32): Mesh =
  ## Sculpted velvety rose petal with cupped belly and gently recurved upper lip.
  patch(12, 14, proc(u, v: float32): Point[Local] =
    let s = (u - 0.5'f32) * 2.0'f32
    let wEnv = sin(pow(clamp(v, 0.0'f32, 1.0'f32), 0.62'f32) * float32(PI))
    let x = s * width * (0.28'f32 + 0.72'f32 * wEnv)
    let y = v * height
    let z = cup * (1.0'f32 - s * s) * sin(v * float32(PI)) -
            curl * pow(max(0'f32, v - 0.58'f32) / 0.42'f32, 1.7'f32) * (0.65'f32 + 0.35'f32 * (1.0'f32 - s * s))
    localPoint(x, y, z))

proc addRoseBud*(art: var Sculpture, site: Mount, name: string,
                 stemH, leanX, leanZ, yawRad: float32) =
  ## Graceful curved olive rose stem with two serrated leaves and a multi-layered deep-red rose bud.
  let stemMat = roseStemGreen()
  let petalMat = rosePetalVelvet()
  let stemMesh = sweep(proc(u: float32): Point[Local] =
    let bend = u * u
    localPoint(leanX * bend, 0.014'f32 + u * (stemH - 0.014'f32), leanZ * bend),
    0.0020'f32, 18)
  art.put(site, name & "_stem", stemMesh, stemMat)

  # Two small opposing rose leaves midway along stem
  let leafMesh = patch(10, 12, proc(u, v: float32): Point[Local] =
    let s = (u - 0.5'f32) * 2.0'f32
    let w = 0.0006'f32 + 0.0092'f32 * sin(pow(v, 0.68'f32) * float32(PI))
    localPoint(s * w, 0.0022'f32 * sin(v * float32(PI)) - 0.0035'f32 * v * v, v * 0.026'f32))
  for lIdx, side in [-1'f32, 1'f32]:
    let lf = 0.62'f32 + 0.08'f32 * float32(lIdx)
    let lx = leanX * lf * lf
    let ly = 0.014'f32 + lf * (stemH - 0.014'f32)
    let lz = leanZ * lf * lf
    art.put(site, name & "_leaf_" & $lIdx, leafMesh, stemMat,
            moveBy(lx, ly, lz) * yaw(radians(yawRad + side * 1.15'f32)) * pitch(radians(0.32'f32)))

  # Rose calyx + spiral layered crimson velvet petals at top of stem
  let budSite = site.child(name & "_bud",
                           moveBy(leanX, stemH, leanZ) * yaw(radians(yawRad)) *
                           pitch(radians(leanZ * 3.8'f32)) * roll(radians(-leanX * 3.8'f32)))
  art.put(budSite, "calyx", revolve(@[
    (0.0018'f32, -0.006'f32), (0.0055'f32, -0.001'f32), (0.0068'f32, 0.005'f32),
    (0.0050'f32, 0.008'f32), (0.0010'f32, 0.005'f32)], 16), stemMat)
  art.put(budSite, "core", ball(0.0062'f32, 14, 10), petalMat, moveBy(0'f32, 0.010'f32, 0'f32) * stretch(0.85'f32, 1.35'f32, 0.85'f32))
  let innerPetal = rosePetalMesh(0.0085'f32, 0.018'f32, 0.0038'f32, 0.0022'f32)
  let outerPetal = rosePetalMesh(0.0125'f32, 0.023'f32, 0.0050'f32, 0.0055'f32)
  for k in 0..<5:
    let a = float32(k) * (Turn / 5.0'f32)
    art.put(budSite, "p_in_" & $k, innerPetal, petalMat,
            yaw(radians(a)) * moveBy(0'f32, 0.003'f32, 0.0058'f32) * pitch(radians(0.18'f32)))
  for k in 0..<7:
    let a = float32(k) * (Turn / 7.0'f32) + 0.45'f32
    art.put(budSite, "p_out_" & $k, outerPetal, petalMat,
            yaw(radians(a)) * moveBy(0'f32, 0.002'f32, 0.0082'f32) * pitch(radians(0.36'f32)))

proc bistroDinnerKnifeMesh*(): Mesh =
  ## Sculpted brushed-silver French bistro dinner knife (`~0.205 m` along +X, origin at center).
  patch(18, 36, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let ca = cos(ang); let sa = sin(ang)
    let x = (v - 0.5'f32) * 0.205'f32
    var ry, rz, yOff: float32
    if v < 0.48'f32:
      # Rounded teardrop handle
      let hv = v / 0.48'f32
      let swell = 0.65'f32 + 0.35'f32 * sin(hv * float32(PI))
      rz = 0.0068'f32 * swell * (1.0'f32 - 0.28'f32 * hv)
      ry = 0.0034'f32 * swell
      yOff = 0.0038'f32
    else:
      # Tapered bolster into thin elegant table blade
      let bv = (v - 0.48'f32) / 0.52'f32
      let tip = 1.0'f32 - smoothstep(0.76'f32, 1.0'f32, bv) * 0.82'f32
      rz = (0.0052'f32 + 0.0030'f32 * smoothstep(0.0'f32, 0.22'f32, bv)) * tip
      ry = 0.0012'f32 * (1.0'f32 - 0.45'f32 * bv)
      yOff = 0.0032'f32
    localPoint(x, yOff + ry * sa, rz * ca), wrapU = true)

proc addBistroDinnerFork*(art: var Sculpture, site: Mount, name: string, silver: Finish) =
  ## Sculpted brushed-silver French dinner fork (`~0.190 m` along +X, handle at `-X`, 4 tines at `+X`).
  let handleAndNeck = patch(16, 26, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let ca = cos(ang); let sa = sin(ang)
    let x = -0.095'f32 + v * 0.135'f32
    var rz, ry, yOff: float32
    if v < 0.72'f32:
      let hv = v / 0.72'f32
      let paddle = 1.0'f32 - 0.55'f32 * smoothstep(0.18'f32, 0.92'f32, hv)
      rz = 0.0028'f32 + 0.0046'f32 * paddle * sin(max(0.05'f32, hv) * float32(PI) * 0.85'f32)
      ry = 0.0014'f32
      yOff = 0.0024'f32 + 0.0018'f32 * sin(hv * float32(PI))
    else:
      # Flared shoulder before the 4 tines
      let sv = (v - 0.72'f32) / 0.28'f32
      rz = 0.0028'f32 + 0.0088'f32 * smoothstep(0.0'f32, 1.0'f32, sv)
      ry = 0.0012'f32
      yOff = 0.0022'f32 + 0.0014'f32 * sv
    localPoint(x, yOff + ry * sa, rz * ca), wrapU = true)
  art.put(site, name & "_body", handleAndNeck, silver)

  # 4 slender curved tines extending from x = +0.038 to +0.095
  let tineMesh = patch(10, 12, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let ca = cos(ang); let sa = sin(ang)
    let x = 0.038'f32 + v * 0.056'f32
    let r = 0.0011'f32 * (1.0'f32 - 0.65'f32 * v)
    let yOff = 0.0034'f32 + 0.0032'f32 * v * v
    localPoint(x, yOff + r * sa, r * ca), wrapU = true)
  for k in 0..<4:
    let tz = -0.0084'f32 + float32(k) * 0.0056'f32
    art.put(site, name & "_tine_" & $k, tineMesh, silver, moveBy(0'f32, 0'f32, tz))

proc votiveHolderMesh*(): Mesh =
  ## Frosted amber glass bistro votive cup for background corner tables.
  const prof = [
    (0.0010'f32, 0.000'f32), (0.0240'f32, 0.000'f32), (0.0285'f32, 0.068'f32),
    (0.0255'f32, 0.069'f32), (0.0215'f32, 0.010'f32), (0.0010'f32, 0.010'f32),
  ]
  var section: seq[Profile]
  for p in prof: section.add (p[0], p[1])
  result = revolve(section, 24)
  result.validate()

proc flameTeardropFallbackMesh*(): Mesh =
  ## Delicate teardrop flame mesh ONLY used if CPU fallback mode is explicitly enabled.
  patch(18, 22, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let r = 0.00025'f32 + 0.0053'f32 * pow(max(0'f32, sin(v * float32(PI))), 0.72'f32) * (1.0'f32 - 0.35'f32 * v)
    let y = v * 0.032'f32
    localPoint(r * cos(ang), y, -r * sin(ang)), wrapU = true)

# ---------------------------------------------------------------------------
# 4. Canonical Layout & Pre-Baked Bistro Rig
# ---------------------------------------------------------------------------
func defaultBistroLayout*(): BistroLayout =
  let topY = 0.76'f32
  let clothY = topY + 0.003'f32
  let candleX = 0.0'f32
  let candleZ = -0.05'f32
  # Candlestick socket interior at 0.158 m + 0.115 m taper length = 0.273 m above cloth
  let candleTopY = clothY + 0.273'f32
  let wickY = candleTopY + 0.0065'f32  # ~1.0425 m (flattering upward face angle, below chin/eyes!)
  let lucasG = vec3(-0.20'f32, clothY, 0.18'f32)
  let claireG = vec3(0.21'f32, clothY, 0.15'f32)
  result = BistroLayout(
    roomWidth: 6.4'f32,
    roomDepth: 7.6'f32,
    roomHeight: 3.8'f32,
    tableCenter: vec3(0.0'f32, 0.0'f32, 0.0'f32),
    tableWidth: 1.04'f32,
    tableDepth: 0.78'f32,
    tableTopY: topY,
    clothSurfaceY: clothY,
    lucasChairPos: vec3(-0.58'f32, 0.0'f32, 0.0'f32),
    lucasChairYaw: float32(PI) * 0.5'f32,   # faces +X toward Claire
    lucasSeatTopY: 0.46'f32,
    lucasEyePos: vec3(-0.55'f32, 1.18'f32, 0.0'f32),
    claireChairPos: vec3(0.58'f32, 0.0'f32, 0.0'f32),
    claireChairYaw: -float32(PI) * 0.5'f32, # faces -X toward Lucas
    claireSeatTopY: 0.46'f32,
    claireEyePos: vec3(0.55'f32, 1.18'f32, 0.0'f32),
    candleBasePos: vec3(candleX, clothY, candleZ),
    candleTopPos: vec3(candleX, candleTopY, candleZ),
    candleWickPos: vec3(candleX, wickY, candleZ),
    lucasGlassPos: lucasG,
    lucasGlassStemPos: lucasG + vec3(0.0'f32, 0.068'f32, 0.0'f32),
    claireGlassPos: claireG,
    claireGlassStemPos: claireG + vec3(0.0'f32, 0.068'f32, 0.0'f32),
    wineBottlePos: vec3(0.22'f32, clothY, -0.26'f32),
    budVasePos: vec3(-0.18'f32, clothY, -0.22'f32),
    sconcePositions: @[],
    bokehOrbPositions: @[
      # 10 distant warm Parisian streetlamp & café window bokeh orbs spaced naturally
      # along the dusk street line outside the left French arch windows (y in 1.15..2.02 m,
      # wide Z distribution so OTS on Lucas shows an authentic Parisian boulevard glow).
      vec3(-7.6'f32, 1.88'f32, -4.85'f32),  # far-north streetlamp
      vec3(-8.8'f32, 1.26'f32, -3.90'f32),  # distant café awning window
      vec3(-6.4'f32, 1.66'f32, -3.20'f32),  # mid-north streetlamp
      vec3(-8.2'f32, 1.18'f32, -2.55'f32),  # lower bistro storefront glow
      vec3(-9.1'f32, 1.92'f32, -0.55'f32),  # upper-boulevard lamp (clear of Lucas's silhouette!)
      vec3(-6.8'f32, 1.32'f32,  0.15'f32),  # café window near arch mullion
      vec3(-8.4'f32, 1.74'f32,  0.85'f32),  # mid-south streetlamp
      vec3(-6.3'f32, 1.20'f32,  1.65'f32),  # south café terrace glow
      vec3(-8.9'f32, 2.00'f32,  2.45'f32),  # far-south tall streetlamp
      vec3(-7.2'f32, 1.44'f32, -2.85'f32),  # midground café lantern in right window pane
    ],
  )

proc bakeBistroAo*(art: var Sculpture) =
  ## Bake calibrated multi-scale raytraced Contact & Cavity AO into `art`
  ## (preserves existing authored `varying` channels such as wax wetness or character skin).
  bakeSceneEntropy(art,
                   contactRadiusM = 0.45'f32,
                   preserveExisting = true,
                   aoSamples = 20,
                   cavityRadiusM = 0.18'f32,
                   useRaytracedAo = true)

proc newBistroRig*(durationSec = 13.0'f32, bakeAo = true, seed = 1894'u32): BistroRig =
  ## Build and pre-bake the entire candlelit Parisian bistro set, raytraced AO,
  ## flickering taper `FlameTake`, and slowly dripping `WaxTake`.
  var layout = defaultBistroLayout()
  var art: Sculpture
  let st = baroqueMuseumStyle()

  # 1. 360° Enclosed Bistro Architecture with dusk streetlamps outside the left windows
  var ov = RoomOverrides(streetLamps: 0.85'f32)
  let built = art.bistroSalonRoom(root().child("bistro_room", moveBy(0'f32, 0'f32, 0'f32)), ov)
  for pl in built.practicalLights:
    layout.sconcePositions.add pl.at

  # 1b. Two intimate lower-mounted Parisian brass bistro sconces on the right boiserie wall
  #     (placed at z = +0.52 and -2.25 so both glow cleanly off to the sides of Claire's crown
  #     in Cut 2 OTS, framing her honey hair against rich dark walnut paneling!)
  let lowerSconceGold = gildedAntiqueBoleGold()
  let lowerSconceGlobeRaw = opalLampGlobe(0.62'f32)
  let lowerSconceGlobe = visibleOnlyGlow(lowerSconceGlobeRaw, lowerSconceGlobeRaw.glow)
  for idx, sz in [0.52'f32, -2.25'f32]:
    let sSite = built.walls[wsRight].child("low_sconce_" & $idx, moveBy(sz, 1.38'f32, 0.02'f32))
    art.addWallSconce(sSite, lowerSconceGold, lowerSconceGlobe)
    let worldPos = sSite.worldPoint(localPoint(0'f32, 0.155'f32, 0.183'f32)).rawVec3
    layout.sconcePositions.add worldPos

  # 1c. Convert any decorative static glowing meshes emitted by `bistroSalonRoom` (such as
  #     the 4 upper `opalLampGlobe` sconce bulbs) to visual-only `dualSurface` (`m.glow = vec3(0)`)
  #     so their light is delivered deterministically via `ex.light.air.pointLight(...)` and
  #     they contribute 0 W to `bvh.emitters`!
  for i in 0 ..< art.pieces.len:
    let g = art.pieces[i].finish.glow
    let lum = 0.2126'f32 * g[0] + 0.7152'f32 * g[1] + 0.0722'f32 * g[2]
    if lum > 0'f32 and not art.pieces[i].finish.unseen:
      if art.pieces[i].finish.program.glsl == nil:
        art.pieces[i].finish = visibleOnlyGlow(art.pieces[i].finish, g)

  # 2. Warm golden/amber distant street bokeh orbs outside left French arch windows
  #    (visual-only `dualSurface` glow so they never steal NEE rays from the hero candle!)
  let bokehTints = [
    vec3(36.0, 20.0, 5.8),   # warm sodium-gold streetlamp
    vec3(28.0, 14.2, 3.8),   # deep amber bistro awning globe
    vec3(40.0, 25.5, 10.5),  # warm tungsten window lamp
    vec3(26.0, 11.5, 4.0),   # soft rose-amber café lantern
  ]
  let bokehRadii = [0.085'f32, 0.115'f32, 0.095'f32, 0.125'f32, 0.072'f32]
  for i, bp in layout.bokehOrbPositions:
    let tint = bokehTints[i mod bokehTints.len]
    let rad = bokehRadii[i mod bokehRadii.len]
    art.put(root(), "street_bokeh_" & $i, ball(rad, 14, 10),
            visibleOnlyGlow(enamel(vec3(0, 0, 0), 0'f32, 0.5'f32), tint),
            moveBy(bp[0], bp[1], bp[2]))

  # 3. Softly lit background bistro tables in the rear-left and rear-right corners
  var votivePositions: seq[Vec3]
  let votiveCup = votiveHolderMesh()
  let votiveGlass = frostedVotiveGlass()
  let bgTables = [
    (name: "bg_table_left",  pos: vec3(-1.82'f32, 0'f32, -2.35'f32), ang: 0.34'f32, s: seed + 19'u32),
    (name: "bg_table_right", pos: vec3( 1.92'f32, 0'f32, -1.78'f32), ang: -0.42'f32, s: seed + 47'u32),
  ]
  for bt in bgTables:
    let tSite = root().child(bt.name, moveBy(bt.pos[0], bt.pos[1], bt.pos[2]) * yaw(radians(bt.ang)))
    art.dressCafeTable(tSite, st, seed = bt.s, chairs = 2, hasFlowers = false, darkMarbleTop = true)
    # Frosted amber votive glass centered on the background table
    art.put(tSite, "votive_cup", votiveCup, votiveGlass, moveBy(0.02'f32, 0.761'f32, -0.02'f32))
    let vPos = tSite.worldPoint(localPoint(0.02'f32, 0.808'f32, -0.02'f32)).rawVec3
    votivePositions.add vPos

  # 4. Hero Dining Table (slab top at tableTopY - 0.002 = 0.758 m, zero Z-fight under cloth at 0.763 m!)
  let walnut = burledFrenchWalnut()
  let gold = gildedAntiqueBoleGold()
  let seatLeather = tuftedOxbloodLeather()
  let heroTableSite = root().child("hero_table", moveBy(layout.tableCenter[0], layout.tableCenter[1], layout.tableCenter[2]))
  art.addTurnedBistroTable(heroTableSite,
                           width = layout.tableWidth, depth = layout.tableDepth,
                           height = layout.tableTopY - 0.002'f32,
                           topFinish = walnut, woodFinish = walnut, brassFinish = gold)

  # Draped ivory/ecru linen tablecloth with micro-linen weave & organic corner pleats
  art.put(heroTableSite, "tablecloth",
          drapedTableclothMesh(layout.tableWidth, layout.tableDepth, layout.clothSurfaceY, drop = 0.235'f32),
          ivoryTableLinen())

  # 5. Lucas's & Claire's Parisian Bentwood Chairs facing across the table
  art.addParisianChair(
    root().child("lucas_chair",
                 moveBy(layout.lucasChairPos[0], layout.lucasChairPos[1], layout.lucasChairPos[2]) *
                 yaw(radians(layout.lucasChairYaw))),
    woodFinish = walnut, seatFinish = seatLeather, brassFinish = gold,
    seatH = layout.lucasSeatTopY, seatR = 0.215'f32)
  art.addParisianChair(
    root().child("claire_chair",
                 moveBy(layout.claireChairPos[0], layout.claireChairPos[1], layout.claireChairPos[2]) *
                 yaw(radians(layout.claireChairYaw))),
    woodFinish = walnut, seatFinish = seatLeather, brassFinish = gold,
    seatH = layout.claireSeatTopY, seatR = 0.215'f32)

  # 6. Static Hero Tabletop Props (all grounded strictly flush on clothSurfaceY)
  let cy = layout.clothSurfaceY
  let porcelain = parisianCreamPorcelain()
  let silver = cafeBrushedSilver()
  let napkinMat = ecruNapkinLinen()
  let crystal = clearGlass()
  let waterMat = clearWaterFinish()

  # Turned aged-brass candlestick (centered slightly upstage at (0, clothY, -0.05))
  art.put(root(), "hero_candlestick", brassCandlestickMesh(), agedBrassCandlestick(),
          moveBy(layout.candleBasePos[0], layout.candleBasePos[1], layout.candleBasePos[2]))

  # Two Parisian cream porcelain dinner plates
  let plateMesh = pastryPlateMesh()
  art.put(root(), "lucas_plate", plateMesh, porcelain,
          moveBy(-0.35'f32, cy, -0.01'f32) * stretch(1.06'f32, 1.0'f32, 1.06'f32))
  art.put(root(), "claire_plate", plateMesh, porcelain,
          moveBy( 0.35'f32, cy, -0.01'f32) * stretch(1.06'f32, 1.0'f32, 1.06'f32))

  # Two folded linen napkins + brushed-silver fork, knife, and spoon per diner
  let napMesh = foldedLinenNapkin()
  let knifeMesh = bistroDinnerKnifeMesh()
  let spoonMesh = bistroDemitasseSpoon()

  # Lucas place setting (facing +X: left is -Z, right is +Z)
  let lNapSite = root().child("lucas_napkin", moveBy(-0.35'f32, cy, -0.235'f32) * yaw(radians(0.06'f32)))
  art.put(lNapSite, "cloth", napMesh, napkinMat, stretch(0.82'f32, 1.0'f32, 0.80'f32))
  art.addBistroDinnerFork(lNapSite.child("fork", moveBy(0.0'f32, 0.0052'f32, 0.0'f32) * yaw(radians(-0.04'f32))), "lucas_fork", silver)
  art.put(root(), "lucas_knife", knifeMesh, silver,
          moveBy(-0.37'f32, cy, 0.148'f32) * yaw(radians(0.02'f32)))
  # Spoon oriented with handle toward -X, bowl toward +X (demitasse spoon runs along Z -> yaw +PI/2)
  art.put(root(), "lucas_spoon", spoonMesh, silver,
          moveBy(-0.37'f32, cy, 0.184'f32) * yaw(radians(-float32(PI) * 0.5'f32 + 0.03'f32)) *
          stretch(1.22'f32, 1.12'f32, 1.32'f32))

  # Claire place setting (facing -X: left is +Z, right is -Z)
  let cNapSite = root().child("claire_napkin", moveBy(0.35'f32, cy, 0.235'f32) * yaw(radians(float32(PI) - 0.05'f32)))
  art.put(cNapSite, "cloth", napMesh, napkinMat, stretch(0.82'f32, 1.0'f32, 0.80'f32))
  art.addBistroDinnerFork(cNapSite.child("fork", moveBy(0.0'f32, 0.0052'f32, 0.0'f32) * yaw(radians(0.04'f32))), "claire_fork", silver)
  art.put(root(), "claire_knife", knifeMesh, silver,
          moveBy(0.37'f32, cy, -0.148'f32) * yaw(radians(float32(PI) - 0.03'f32)))
  art.put(root(), "claire_spoon", spoonMesh, silver,
          moveBy(0.37'f32, cy, -0.184'f32) * yaw(radians(float32(PI) * 0.5'f32 - 0.02'f32)) *
          stretch(1.22'f32, 1.12'f32, 1.32'f32))

  # Two fluted Picardie bistro water tumblers + clear water inside
  let tumMesh = picardieTumbler()
  let watMesh = picardieWaterMesh()
  for (tag, gx, gz) in [("lucas_tumbler", -0.16'f32, 0.28'f32), ("claire_tumbler", 0.18'f32, -0.16'f32)]:
    let ts = root().child(tag, moveBy(gx, cy, gz))
    art.put(ts, "glass", tumMesh, crystal)
    art.put(ts, "water", watMesh, waterMat)

  # Dark-green Bordeaux wine bottle + cream paper label + burgundy crest band + foil capsule
  let bSite = root().child("wine_bottle",
                           moveBy(layout.wineBottlePos[0], layout.wineBottlePos[1], layout.wineBottlePos[2]) *
                           yaw(radians(-0.28'f32)))
  art.put(bSite, "glass", bordeauxBottleMesh(), bordeauxBottleGlass())
  art.put(bSite, "label_body", wineBottleLabelMesh(0.068'f32, 0.156'f32, 0.0386'f32), wineLabelPaper())
  art.put(bSite, "label_crest", wineBottleLabelMesh(0.118'f32, 0.134'f32, 0.0388'f32), wineLabelCrest())
  art.put(bSite, "capsule", wineBottleCapsuleMesh(), wineFoilCapsule())

  # Low crystal bud vase + clear water + two deep-red rose buds (stays low so sightlines stay open!)
  let vSite = root().child("bud_vase",
                           moveBy(layout.budVasePos[0], layout.budVasePos[1], layout.budVasePos[2]))
  art.put(vSite, "vase", crystalBudVaseMesh(), crystal)
  art.put(vSite, "water", revolve(@[
    (0.0008'f32, 0.0118'f32), (0.0205'f32, 0.0126'f32), (0.0248'f32, 0.0320'f32),
    (0.0200'f32, 0.0560'f32), (0.0175'f32, 0.0620'f32), (0.0008'f32, 0.0615'f32)], 32), waterMat)
  art.addRoseBud(vSite, "rose_tall", stemH = 0.178'f32, leanX = -0.016'f32, leanZ = 0.010'f32, yawRad = 0.45'f32)
  art.addRoseBud(vSite, "rose_low",  stemH = 0.152'f32, leanX =  0.018'f32, leanZ = -0.012'f32, yawRad = -1.85'f32)

  # 7. Bake Raytraced Multi-Scale Contact & Cavity AO onto the static bistro set!
  if bakeAo:
    bakeBistroAo(art)

  # 8. Pre-bake live flickering taper FlameTake & dripping WaxTake
  let fSpec = flameSpec(
    radius = 0.0058,
    burnTime = 0.052,
    release = 0.18,
    buoyancy = 16.0,
    calmHeight = 0.065,
    curl = 0.085,
  )
  let fire = flameTake(
    wick = layout.candleWickPos,
    seconds = durationSec,
    draught = 0.042'f32,
    spec = fSpec,
    rate = 48'f32,
    seed = uint64(seed),
    lit = true,
  )
  var wRun = newWaxRun(
    waxSpec(
      radius = 0.0112,
      length = 0.115,
      around = 72,
      along = 160,
      beadVolume = 1.4e-8,
      trail = 4.2e-7,
      width = 0.0009,
    ),
    seed = uint64(seed + 7'u32),
  )
  # Pre-formed romantic wax tears down the taper before t = 0
  for (ang, vol) in [(-0.75, 1.5e-8), (1.45, 1.3e-8), (-2.35, 1.6e-8)]:
    wRun.spill(ang, vol)
    wRun.advance(3.5)
  let wax = wRun.waxTake(
    seconds = durationSec,
    spills = [(3.4, -0.42, 1.4e-8), (8.8, 1.15, 1.3e-8)],
    melted = proc(t: float32): float32 =
      if fire.at(t).power > 0.1'f32: 1.0'f32 else: fire.at(t).heat,
    rate = 24'f32,
    stripes = 0,
  )

  result = BistroRig(
    layout: layout,
    durationSec: durationSec,
    fire: fire,
    wax: wax,
    builtRoom: built,
    staticArt: art,
    wineGlassMesh: bordeauxWineGlassMesh(),
    wineLiquidMesh: bordeauxWineLiquidMesh(),
    wickMesh: ball(1.0'f32, 12, 16),
    flameFallbackMesh: flameTeardropFallbackMesh(),
    votiveFlameMesh: ball(0.011'f32, 10, 8),
    votiveGlowPositions: votivePositions,
  )

# ---------------------------------------------------------------------------
# 5. Per-Frame Set Emission & Lighting (`emitBistroSet`, `applyBistroLighting`)
# ---------------------------------------------------------------------------
proc emitWineGlass(art: var Sculpture, name: string, pose: Pose,
                   glassMesh, wineMesh: Mesh) =
  let site = root().child(name, pose)
  art.put(site, "crystal", glassMesh, crystalWineGlass())
  art.put(site, "wine", wineMesh, bordeauxWineFinish())

proc emitBistroSet*(art: var Sculpture, rig: BistroRig, t: float32,
                    lucasGlassPose: Option[Pose] = none(Pose),
                    claireGlassPose: Option[Pose] = none(Pose),
                    flamePowerScale = 1.65'f32,
                    sconceFillScale = 0.85'f32,
                    visibleFlameFallback = false) =
  ## Emit the complete candlelit Parisian bistro set at time `t` seconds:
  ## - Pre-baked raytraced-AO static room, background tables, furniture, draped tablecloth, & fixed props
  ## - Live SSS-glowing taper candle wax + physical flickering flame light (+ optional CPU mesh fallback)
  ## - Warm flickering background votive lights & practical wall sconce fills
  ## - Lucas's & Claire's stemmed Bordeaux wine glasses (overrideable via `lucasGlassPose`/`claireGlassPose`)
  for piece in rig.staticArt.pieces:
    art.pieces.add piece

  let lay = rig.layout
  let now = rig.fire.at(t)

  # 1. Live glowing ivory taper candle wax & charred wick
  let ivoryWax = waxFinish(srgb(0.92, 0.85, 0.72), now.power, soak = 0.016'f32, glow = 0.95'f32)
  art.put(root(), "hero_candle_wax", rig.wax.at(t), ivoryWax,
          moveBy(lay.candleTopPos[0], lay.candleTopPos[1], lay.candleTopPos[2]))
  art.put(root(), "hero_candle_wick", rig.wickMesh,
          enamel(vec3(0.0010, 0.0007, 0.0005), 1'f32, 1'f32),
          moveBy(lay.candleWickPos[0], lay.candleWickPos[1] - 0.0030'f32, lay.candleWickPos[2]) *
          stretch(0.00075'f32, 0.0055'f32, 0.00075'f32))

  # 2. Live flickering taper flame light (unseen area emitter matching flame position & lean)
  art.addFlameLight("candle_flame_light", rig.fire, t,
                    colour = vec3(3200.0, 1740.0, 620.0) * flamePowerScale,
                    wickWidth = 0.0009'f32)

  # Optional visible flame teardrop mesh ONLY for CPU scouts (GPU uses volumetric `bistroFlameGlsl`!)
  if visibleFlameFallback and now.power > 0.05'f32:
    let swayX = 0.0022'f32 * sin(t * 6.3'f32) + 0.0011'f32 * sin(t * 13.7'f32)
    let swayZ = 0.0016'f32 * cos(t * 5.1'f32)
    art.put(root(), "candle_flame_vis", rig.flameFallbackMesh,
            enamel(vec3(1.0, 0.85, 0.45), 0'f32, 0.4'f32,
                   glow = vec3(42.0, 21.0, 6.5) * now.power),
            moveBy(lay.candleWickPos[0] + swayX, lay.candleWickPos[1] - 0.001'f32, lay.candleWickPos[2] + swayZ))

  # 3. Visual-only warm flickering cores inside the 2 background votive cups
  #    (actual room/wall illumination for all 6 sconces & 2 votives is evaluated deterministically
  #    via `ex.light.air.pointLight(...)` in `applyBistroLighting`, leaving ~100% of static mesh
  #    NEE rays on `candle_flame_light`!)
  if sconceFillScale > 0'f32:
    for i, vp in rig.votiveGlowPositions:
      let flk = 1.0'f32 + 0.09'f32 * sin(t * 7.4'f32 + float32(i) * 2.9'f32) +
                0.05'f32 * sin(t * 15.2'f32 + float32(i))
      art.put(root(), "bg_votive_flame_" & $i, rig.votiveFlameMesh,
              visibleOnlyGlow(enamel(vec3(0, 0, 0), 0'f32, 0.5'f32), vec3(22.0, 10.5, 2.8) * flk),
              moveBy(vp[0], vp[1], vp[2]))

  # 4. Stemmed Bordeaux Wine Glasses (default resting on tablecloth or driven by character hand!)
  let lPose = if lucasGlassPose.isSome: lucasGlassPose.get
              else: moveBy(lay.lucasGlassPos[0], lay.lucasGlassPos[1], lay.lucasGlassPos[2])
  let cPose = if claireGlassPose.isSome: claireGlassPose.get
              else: moveBy(lay.claireGlassPos[0], lay.claireGlassPos[1], lay.claireGlassPos[2])
  art.emitWineGlass("lucas_wine_glass", lPose, rig.wineGlassMesh, rig.wineLiquidMesh)
  art.emitWineGlass("claire_wine_glass", cPose, rig.wineGlassMesh, rig.wineLiquidMesh)

proc bistroDuskSky*(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  ## Deep European twilight blue-hour sky outside the left French arch windows:
  ## cool cobalt zenith fading to soft indigo-violet twilight horizon for warm/cool chiaroscuro!
  discard eye
  discard tick
  let d = safeUnit(ray.rawVec3, vec3(0'f32, 1'f32, 0'f32))
  let h = d[1]
  if h < 0'f32:
    return lerp(vec3(0.22, 0.28, 0.48), vec3(0.030, 0.042, 0.075), smoothstep(0'f32, 0.16'f32, -h))
  let horizon = vec3(0.56, 0.78, 1.56)
  let zenith  = vec3(0.08, 0.16, 0.42)
  let duskGlow = max(0'f32, dot(d, safeUnit(vec3(-0.92'f32, 0.14'f32, -0.36'f32), vec3(-1'f32, 0'f32, 0'f32))))
  lerp(zenith, horizon, exp(-h * 4.2'f32)) + vec3(0.42, 0.26, 0.24) * pow(duskGlow, 8.0'f32) * exp(-h * 5.0'f32)

proc auditBistroEmitters*(art: Sculpture, label = "bistro") =
  ## Print exact static `m.glow > 0` mesh emitter list, triangle counts, radiant power (W),
  ## and NEE ray selection shares matching `gpu_trace.prepareBvh` verbatim.
  type EmRow = object
    name: string
    tris: int
    powerW: float64
    unseen: bool
  var rows: seq[EmRow]
  var totalW = 0.0'f64
  var totalTris = 0
  for piece in art.pieces:
    if piece.mesh == nil: continue
    let g = piece.finish.glow
    let glowLum = 0.2126'f64 * float64(g[0]) + 0.7152'f64 * float64(g[1]) + 0.0722'f64 * float64(g[2])
    if glowLum <= 0.0'f64: continue
    var w = 0.0'f64
    var nTris = 0
    for tri in piece.mesh.triangles:
      let p0 = apply(piece.toWorld, piece.mesh.vertices[tri[0]]).rawVec3
      let p1 = apply(piece.toWorld, piece.mesh.vertices[tri[1]]).rawVec3
      let p2 = apply(piece.toWorld, piece.mesh.vertices[tri[2]]).rawVec3
      let a2 = length(cross(p1 - p0, p2 - p0))
      if a2 > 1e-9'f32:
        w += 0.5'f64 * float64(a2) * glowLum
        inc nTris
    if nTris > 0:
      rows.add EmRow(name: string(piece.id), tris: nTris, powerW: w, unseen: piece.finish.unseen)
      totalW += w
      totalTris += nTris
  rows.sort(proc(a, b: EmRow): int = cmp(b.powerW, a.powerW))
  echo "=== Static Mesh NEE Emitter Audit (", label, ") ==="
  echo "  emitters=", rows.len, "  emTris=", totalTris, "  totalW=", formatFloat(totalW, ffDecimal, 4), " W"
  for r in rows:
    let pct = if totalW > 0.0: 100.0 * r.powerW / totalW else: 0.0
    echo "    ", alignLeft(r.name, 36), " tris=", align($r.tris, 4),
         "  power=", formatFloat(r.powerW, ffDecimal, 4), " W  NEE=",
         formatFloat(pct, ffDecimal, 2), "%", (if r.unseen: " [unseenLight]" else: "")

proc applyBistroLighting*(ex: var Exposure, rig: BistroRig, t: float32,
                          exposureScale = 1.0'f32,
                          apertureAspect = 0.5'f32,
                          flameBrightness = 4.2'f32,
                          sconceFillScale = 0.85'f32) =
  ## Apply calibrated candlelit Parisian bistro optics & lighting onto `ex`:
  ## - Based on `cinemaLookClimate(clCandlelitSalon, wsLeft)` with `diffuseBounces = 4`
  ## - Cool dusk window moonlight/twilight contrast vs. warm 1900K taper candle key
  ## - Deterministic `ex.light.air.pointLight(...)` for all 6 wall sconces & 2 background votives
  ##   (evaluated on 100% of surface hits in `directLamps()` with zero stochastic NEE noise!)
  ## - `fmAgXPunchy` filmic highlight roll-off, subtle halation/bloom, and `apertureAspect = 0.5`
  ##   (2x anamorphic tall oval bokeh)
  ## - Feeds live `flameSamples` into `ex.light.airSamples` for GPU volumetric `bistroFlameGlsl`.
  let cl = cinemaLookClimate(clCandlelitSalon, wsLeft)
  let sun = sunlight(Direction[World](cl.sunDir), cl.sunColor * 1.15'f32, degrees(cl.sunDiameterDeg))
  ex.light.illuminate(sun, bistroDuskSky, 4)
  if sconceFillScale > 0'f32:
    # Two consolidated warm practical room-fill pools (replacing 8 separate pointLights -> 4x fewer
    # per-bounce directLamps() shadow rays!) while all 6 sconce globes & 2 votives remain visually
    # glowing via zero-NEE `visibleOnlyGlow` dualSurface shaders.
    let flkR = 1.0'f32 + 0.022'f32 * sin(t * 3.1'f32)
    let flkL = 1.0'f32 + 0.025'f32 * sin(t * 3.4'f32 + 1.9'f32)
    # Pool 1: warm right/back-right sconce bounce pool (warms right boiserie behind Claire + right back wall)
    ex.light.air.pointLight(
      Point[World](vec3(2.05'f32, 1.88'f32, -1.35'f32)),
      vec3(4.10'f32, 2.34'f32, 0.84'f32) * (sconceFillScale * flkR),
      radius = metres(0.55'f32)
    )
    # Pool 2: soft rear-left sconce & votive room fill (balances left back wall + rear-left café table)
    ex.light.air.pointLight(
      Point[World](vec3(-1.55'f32, 1.92'f32, -1.85'f32)),
      vec3(2.90'f32, 1.65'f32, 0.59'f32) * (sconceFillScale * flkL),
      radius = metres(0.55'f32)
    )
  ex.light.film = fmAgXPunchy
  ex.light.exposure = 1.18'f32 * exposureScale
  ex.light.apertureAspect = apertureAspect
  ex.light.stratifyLens = true
  ex.light.shadeReflections = true
  ex.light.spectral = cl.spectral
  ex.light.sunKelvin = cl.sunKelvin
  ex.light.horizon = cl.skyHorizon
  ex.light.zenith = cl.skyZenith
  ex.light.bloom = 0.048'f32
  ex.light.halation = 0.042'f32
  ex.light.grain = 0.006'f32
  ex.light.vignette = 0.28'f32
  ex.light.contactRange = 0.45'f32
  ex.light.extinction = cl.extinction
  ex.light.hazeStart = cl.hazeStart
  ex.light.airSamples = rig.fire.flameSamples(
    t,
    smokeLight = vec3(0.24, 0.28, 0.42),
    brightness = flameBrightness,
    density = 0.55'f32,
  )
