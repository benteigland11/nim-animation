## 1894 Paris Brass Marine Chronometer & Watchmaker's Loupe — Photorealistic Object Macro Study
##
## Showcases the full `sculpt/precision_craft` + `sculpt/craft_materials` + `sculpt/letterpress` +
## `sculpt/gearwork` pipeline on a tabletop horologist's burled French walnut workbench:
## - True 3D diamond cross-hatch knurling (`diamondKnurlMesh`) on crown, bezel & loupe barrel
## - True 3D 60-degree helical V-profile screw threads (`threadedShaftMesh`)
## - Precision slotted watchmaker screws (`slottedScrewMesh`) rotated naturally per screw
## - True double-sided optical glass (`domedCrystalMesh` + `biConvexLensMesh`, `ior=1.52..1.54`, dispersion)
## - Cairo A8 vector-typeset ivory enamel dial (`sculpt/letterpress`) with true geometric open-heart window
## - Intermeshing 20-degree involute `spurRim` brass gears, crimson ruby chaton bearings & hairspring
## - Faceted heat-blued steel Breguet hands + 5-knuckle machined brass hinge + stitched saddle-leather strap
import std/[os, math, strutils, monotimes, times]
import ../../src/sculpt/[environment, precision_craft, craft_materials]
import ../../cg/modeling_moulding_profile_nim/src/moulding_profile_lib as mp
from ../../src/sculpt/denoise import denoise

# ---------------------------------------------------------------------------
# 1. Static Cairo Vector-Typeset Horological Dial & Engraved Lid Medallion Plates
# ---------------------------------------------------------------------------
var
  dialPlate: Plate[1024, 1024]
  lidPlate: Plate[1024, 1024]
  platesReady = false

let
  dialPlatePtr = addr dialPlate
  lidPlatePtr = addr lidPlate

func sampleDialPlate(x, y: float32): float32 {.inline.} =
  {.cast(noSideEffect).}:
    dialPlatePtr[].coverage(x, y)

func sampleLidPlate(x, y: float32): float32 {.inline.} =
  {.cast(noSideEffect).}:
    lidPlatePtr[].coverage(x, y)

proc ensureHorologyPlates() =
  if platesReady: return
  platesReady = true

  # Bake razor-sharp Roman numerals around a circular dial + signature serif text!
  var dialLines: seq[Line]
  let romans = ["XII", "I", "II", "III", "IV", "V", "", "VII", "VIII", "IX", "X", "XI"]
  for i in 0..<12:
    if romans[i].len == 0: continue # 6 o'clock reserved for the open-heart gear cutaway!
    let ang = float32(i) * float32(2.0 * PI) / 12.0'f32
    let rPx = 374.0'f32
    let cx = 512.0'f32 + sin(ang) * rPx
    let cy = 512.0'f32 - cos(ang) * rPx + 24.0'f32
    dialLines.add Line(text: romans[i], family: "Liberation Serif",
                       centre: cx, baseline: cy, size: 70.0'f32, bold: true)

  dialLines.add Line(text: "CHRONOMÈTRE", family: "Liberation Serif",
                     centre: 512.0'f32, baseline: 342.0'f32, size: 42.0'f32, bold: true)
  dialLines.add Line(text: "DE MARINE", family: "Liberation Serif",
                     centre: 512.0'f32, baseline: 386.0'f32, size: 26.0'f32, italic: true)
  dialLines.add Line(text: "PARIS  •  1894", family: "Liberation Serif",
                     centre: 512.0'f32, baseline: 430.0'f32, size: 24.0'f32)
  dialPlate.typeset(dialLines)

  lidPlate.typeset([
    Line(text: "OBSERVATOIRE DE PARIS", family: "Liberation Serif",
         centre: 512.0'f32, baseline: 348.0'f32, size: 38.0'f32, bold: true),
    Line(text: "CHRONOMÈTRE", family: "Liberation Serif",
         centre: 512.0'f32, baseline: 468.0'f32, size: 64.0'f32, bold: true),
    Line(text: "ÉCHAPPEMENT LIBRE", family: "Liberation Serif",
         centre: 512.0'f32, baseline: 546.0'f32, size: 34.0'f32, italic: true),
    Line(text: "N° 047  —  1894", family: "Liberation Mono",
         centre: 512.0'f32, baseline: 660.0'f32, size: 42.0'f32, bold: true)
  ])

# ---------------------------------------------------------------------------
# 2. Orthogonal Physical Materials (`craftMaterial` + Custom Horological Shaders)
# ---------------------------------------------------------------------------
craftMaterial antiqueHorologyBrass:
  ## Hand-turned aged marine chronometer brass: burnished chamfers + micro-patina in grooves
  substrate castMetal(base = vec3(0.62, 0.44, 0.16), highlight = vec3(0.95, 0.78, 0.36), roughness = 0.20, metal = 0.96)
  tooling sandblast(scale = 260.0, depth = 0.00010, strength = 0.28)
  patina cupriteTarnish(color = vec3(0.26, 0.14, 0.06), strength = 0.42)
  patina sulfurSoot(strength = 0.44)
  seed = 1894'u32

craftMaterial satinMovementBrass:
  ## Finely brushed horological gear-train brass inside the movement
  substrate castMetal(base = vec3(0.76, 0.56, 0.20), highlight = vec3(0.98, 0.84, 0.42), roughness = 0.16, metal = 0.97)
  patina sulfurSoot(strength = 0.24)
  seed = 1895'u32

craftMaterial heatBluedSteel:
  ## Flame-blued watchmaker's steel (295 °C oxide thin-film on polished steel!)
  substrate castMetal(base = vec3(0.055, 0.115, 0.34), highlight = vec3(0.24, 0.44, 0.88), roughness = 0.14, metal = 0.96, filmNm = 290.0, filmIor = 2.15)
  patina sulfurSoot(strength = 0.22)
  seed = 1896'u32

craftMaterial polishedWatchSteel:
  ## Mirror-finished hardened steel pivots, pins & springs
  substrate castMetal(base = vec3(0.58, 0.60, 0.63), highlight = vec3(0.90, 0.92, 0.95), roughness = 0.13, metal = 0.97)
  patina sulfurSoot(strength = 0.20)
  seed = 1897'u32

craftMaterial agedLoupeBrass:
  ## Darker patinated watchmaker's loupe brass showing heavy thumb-rub burnishing on knurls
  substrate castMetal(base = vec3(0.32, 0.22, 0.09), highlight = vec3(0.88, 0.68, 0.28), roughness = 0.26, metal = 0.94)
  tooling hammerPeen(scale = 180.0, depth = 0.00014, strength = 0.36)
  patina verdigris(color = vec3(0.09, 0.26, 0.20), strength = 0.32, age = 0.65)
  patina sulfurSoot(strength = 0.55)
  seed = 1898'u32

## Silky satin hand-rubbed French walnut horologist's workbench (macro-scaled!)
material workbenchWalnut:
  stationary
  base:
    albedo = vec3(0.085, 0.038, 0.016)
    roughness = 0.34
    metal = 0.0
    coat = 0.42
    coatRoughness = 0.18
  field:
    let w = world
    let drift = fbm3(vec3(w[0] * 12.0'f32, w[1] * 8.0'f32, w[2] * 38.0'f32), 3, seed = 1901'u32)
    let grain = sin(w[2] * 190.0'f32 + drift * 6.5'f32 + fbm3(w * 24.0'f32, 2, seed = 1907'u32) * 3.0'f32) * 0.5'f32 + 0.5'f32
    let pore = smoothstep(0.74'f32, 0.94'f32, valueNoise3(vec3(w[0] * 90.0'f32, 0.5'f32, w[2] * 420.0'f32), seed = 1913'u32) * 0.5'f32 + 0.5'f32)
  relief(eps = 0.00025'f32):
    grain * 0.000035'f32 - pore * 0.000045'f32
  surface:
    let tone = fbm3(w * 6.5'f32, 2, seed = 1931'u32) * 0.5'f32 + 0.5'f32
    var col = lerp(vec3(0.045, 0.018, 0.008), vec3(0.165, 0.075, 0.030), pow(grain, 1.3'f32) * (0.65'f32 + 0.35'f32 * tone))
    col = col * (1.0'f32 - pore * 0.35'f32)
    albedo = col
    roughness = clamp(0.28'f32 + (1.0'f32 - grain) * 0.12'f32 + pore * 0.18'f32, 0.22'f32, 0.62'f32)
    coat = clamp(0.45'f32 * (1.0'f32 - pore * 0.55'f32), 0.15'f32, 0.50'f32)

craftMaterial waxedLinenThread:
  ## Natural beeswaxed cream linen saddle stitch thread
  substrate terracotta(clay = vec3(0.76, 0.66, 0.46), roughness = 0.72)
  seed = 1904'u32

## Kiln-fired grand-feu ivory enamel dial with Cairo serif numerals & 60-minute railroad chapter track!
material grandFeuEnamelDial:
  stationary
  base:
    albedo = vec3(0.88, 0.84, 0.75)
    roughness = 0.12
    metal = 0.0
    coat = 0.92
    coatRoughness = 0.04
    sss = 0.18
    sssRadius = vec3(0.003, 0.0025, 0.0018)
  field:
    # Local dial disc lives in X/Z plane with radius R = 0.0365m
    let p = local
    let rN = hypot(p[0], p[2]) / 0.0365'f32
    let ang = arctan2(p[0], -p[2]) # 0 at 12 o'clock (-Z), clockwise around +Y
    let uPx = clamp((0.5'f32 + p[0] / (2.0'f32 * 0.0365'f32)) * 1024.0'f32, 0.0'f32, 1023.0'f32)
    let vPx = clamp((0.5'f32 + p[2] / (2.0'f32 * 0.0365'f32)) * 1024.0'f32, 0.0'f32, 1023.0'f32)
    let inkText = sampleDialPlate(uPx, vPx)
    # Crisp railroad minute track rings (`rN = 0.87..0.95`) + 60 tick marks + 12 bold hour ticks
    let outerRing = 1.0'f32 - smoothstep(0.005'f32, 0.011'f32, abs(rN - 0.950'f32))
    let innerRing = 1.0'f32 - smoothstep(0.005'f32, 0.011'f32, abs(rN - 0.875'f32))
    let subRing = 1.0'f32 - smoothstep(0.004'f32, 0.009'f32, abs(rN - 0.615'f32))
    let inTrack = smoothstep(0.872'f32, 0.878'f32, rN) * (1.0'f32 - smoothstep(0.946'f32, 0.954'f32, rN))
    let tick60 = smoothstep(0.86'f32, 0.97'f32, abs(cos(ang * 30.0'f32))) * inTrack
    let tick12 = smoothstep(0.96'f32, 0.995'f32, abs(cos(ang * 6.0'f32))) *
                 smoothstep(0.845'f32, 0.855'f32, rN) * (1.0'f32 - smoothstep(0.948'f32, 0.956'f32, rN))
    let inkMask = clamp(max(inkText, max(max(outerRing, innerRing), max(subRing * 0.65'f32, max(tick60 * 0.90'f32, tick12)))), 0.0'f32, 1.0'f32)
    let craze = smoothstep(0.86'f32, 0.97'f32, ridged3(p * 180.0'f32, 2, seed = 4111'u32))
  relief(eps = 0.00018'f32):
    -inkMask * 0.00012'f32 - craze * 0.00008'f32
  surface:
    let warmGlow = fbm3(local * 45.0'f32, 2, seed = 4127'u32) * 0.5'f32 + 0.5'f32
    let ivory = lerp(vec3(0.85, 0.80, 0.69), vec3(0.92, 0.88, 0.79), warmGlow)
    let enamelInk = vec3(0.032, 0.034, 0.044)
    var col = lerp(ivory, enamelInk, inkMask * 0.94'f32)
    col = lerp(col, vec3(0.36, 0.30, 0.22), craze * 0.22'f32)
    albedo = col
    roughness = clamp(lerp(0.10'f32, 0.28'f32, inkMask), 0.08'f32, 0.35'f32)
    coat = clamp(0.92'f32 - inkMask * 0.25'f32, 0.55'f32, 0.95'f32)

## Engine-turned guilloche & Cairo-engraved inner hunter lid medallion!
material engravedBrassLidInner:
  stationary
  base:
    albedo = vec3(0.74, 0.56, 0.22)
    roughness = 0.22
    metal = 0.96
  field:
    let p = local
    let rN = hypot(p[0], p[2]) / 0.036'f32
    let uPx = clamp((0.5'f32 + p[0] / (2.0'f32 * 0.036'f32)) * 1024.0'f32, 0.0'f32, 1023.0'f32)
    let vPx = clamp((0.5'f32 - p[2] / (2.0'f32 * 0.036'f32)) * 1024.0'f32, 0.0'f32, 1023.0'f32)
    let engText = sampleLidPlate(uPx, vPx)
    let guilloche = sin(rN * 140.0'f32 + 2.2'f32 * sin(arctan2(p[0], p[2]) * 18.0'f32)) * 0.5'f32 + 0.5'f32
    let borderRing = 1.0'f32 - smoothstep(0.008'f32, 0.016'f32, abs(rN - 0.88'f32))
    let cutMask = clamp(max(engText, borderRing), 0.0'f32, 1.0'f32)
  relief(eps = 0.00018'f32):
    -cutMask * 0.00024'f32 + guilloche * 0.00006'f32
  surface:
    let baseB = lerp(vec3(0.68, 0.50, 0.18), vec3(0.86, 0.68, 0.28), guilloche * 0.65'f32)
    albedo = lerp(baseB, vec3(0.14, 0.10, 0.05), cutMask * 0.82'f32)
    roughness = clamp(lerp(0.19'f32, 0.58'f32, cutMask), 0.14'f32, 0.68'f32)

## Crystal-clear Schlick-Fresnel domed optical mineral crystal with subtle AR thin-film sheen!
## Passes direct studio window light cleanly onto the enamel dial & gears while casting
## authentic curved specular reflections across the glass dome.
material opticalMineralCrystal:
  base:
    albedo = vec3(0.95, 0.98, 1.00)
    roughness = 0.012
    metal = 0.0
    coat = 1.0
    coatRoughness = 0.010
    filmThicknessNm = 415.0
    filmIor = 1.38
  surface:
    let g = 1.0'f32 - clamp(facing, 0.0'f32, 1.0'f32)
    let g2 = g * g
    opacity = 0.028'f32 + 0.92'f32 * g2 * g2 * g
    coat = 1.0'f32
    roughness = 0.012'f32

material magnifyingCrownGlass:
  stationary
  base:
    albedo = vec3(0.96, 0.99, 0.98)
    roughness = 0.012
    metal = 0.0
    coat = 0.20
    coatRoughness = 0.010
    refract = 0.96
    ior = 1.54
    abbe = 44.0
    filmThicknessNm = 460.0
    filmIor = 1.38

material horologyRubyJewel:
  stationary
  base:
    albedo = vec3(0.76, 0.035, 0.11)
    roughness = 0.04
    metal = 0.0
    coat = 0.95
    coatRoughness = 0.02
    refract = 0.84
    ior = 1.77
    abbe = 72.0

# ---------------------------------------------------------------------------
# 3. Hero Object Builders (Composed Purely From `sculpt/precision_craft`!)
# ---------------------------------------------------------------------------
proc addMarineChronometer*(art: var Sculpture, site: Mount, sec: float32,
                           brassMat, satinBrass, bluedSteel, polSteel,
                           dialMat, lidInnerMat, crystalMat, rubyMat: Finish) =
  ## Complete 1894 Paris Open-Heart Marine Pocket Chronometer (radius 4.3 cm).
  let rCase = 0.043'f32

  # A. Heavy stepped turned lower brass case body (`y = 0.0 .. 0.016m`, TRUE deep cavity down to y=0.0077m!)
  var caseSpec = mp.initMouldingSpec(0.001'f32, 0.0'f32)
  mp.addSegment(caseSpec, mp.stepSeg(rCase - 0.008'f32))
  mp.addSegment(caseSpec, mp.ovoloSeg(0.0065'f32, 0.0042'f32, 8))
  mp.addSegment(caseSpec, mp.filletSeg(0.0022'f32))
  mp.addSegment(caseSpec, mp.stepSeg(0.0015'f32))
  mp.addSegment(caseSpec, mp.filletSeg(0.0078'f32))
  mp.addSegment(caseSpec, mp.chamferSeg(-0.0022'f32, 0.0020'f32))
  mp.addSegment(caseSpec, mp.stepSeg(-0.0040'f32))
  mp.addSegment(caseSpec, mp.chamferSeg(0.0'f32, -0.0085'f32))
  mp.addSegment(caseSpec, mp.stepSeg(-(rCase - 0.0062'f32)))
  art.put(site, "case_lower", machinedTurnedMesh(buildProfile(caseSpec), sides = 64), brassMat)

  # B. True 3D diamond-knurled coin-edge case band wrapping the waist (`y = 0.0055 .. 0.0135m`)!
  let caseBand = diamondKnurlMesh(radius = rCase + 0.0010'f32, height = 0.0082'f32,
                                  knurlDepth = 0.00085'f32, pitchCount = 44, rows = 4,
                                  bevel = 0.0009'f32, bore = rCase - 0.0012'f32)
  art.put(site, "case_knurl_band", caseBand, brassMat, moveBy(0'f32, 0.0054'f32, 0'f32))

  # C. Stepped upper crystal bezel ring (`y = 0.0150 .. 0.0205m`)
  var bezSpec = mp.initMouldingSpec(0.0362'f32, 0.0148'f32)
  mp.addSegment(bezSpec, mp.stepSeg(0.0066'f32))
  mp.addSegment(bezSpec, mp.ovoloSeg(-0.0020'f32, 0.0036'f32, 8))
  mp.addSegment(bezSpec, mp.chamferSeg(-0.0036'f32, 0.0018'f32))
  mp.addSegment(bezSpec, mp.stepSeg(-0.0010'f32))
  mp.addSegment(bezSpec, mp.chamferSeg(0.0'f32, -0.0054'f32))
  art.put(site, "upper_bezel", machinedTurnedMesh(buildProfile(bezSpec), sides = 64), brassMat)

  # D. Recessed Movement Mainplate + Intermeshing Involute `spurRim` Gears + Ruby Jewels + Slotted Screws!
  let plateY = 0.0082'f32
  art.put(site, "mainplate", cylinderMesh(0.0360'f32, 0.0012'f32, sides = 48), satinBrass,
          moveBy(0'f32, plateY, 0'f32))

  # Three intermeshing 20-degree involute gears centered around the 6 o'clock open-heart window `(0, 0.012)`!
  let g1Angle = sec * 0.85'f32
  let g2Angle = -g1Angle * (28.0'f32 / 18.0'f32) + 0.14'f32
  let g3Angle = g1Angle * (28.0'f32 / 20.0'f32)
  let modM = 0.00048'f32
  let gearMain = spurRim(teeth = 28, pitchModule = modM, bore = 0.0022'f32, thickness = 0.0016'f32)
  let gearPinion = spurRim(teeth = 18, pitchModule = modM, bore = 0.0016'f32, thickness = 0.0018'f32)
  let gearEscape = spurRim(teeth = 20, pitchModule = modM, bore = 0.0018'f32, thickness = 0.0015'f32)

  # Pitch radii: r1 = 14*m = 0.00672, r2 = 9*m = 0.00432 -> center dist = 0.01104; r1+r3 = 24*m = 0.01152
  let gx1 = -0.0046'f32; let gz1 = 0.0122'f32
  let gx2 = gx1 + 0.01104'f32 * cos(-0.22'f32); let gz2 = gz1 + 0.01104'f32 * sin(-0.22'f32)
  let gx3 = gx1 - 0.01152'f32 * cos(0.75'f32); let gz3 = gz1 + 0.01152'f32 * sin(0.75'f32)
  art.put(site, "gear_main", gearMain, satinBrass,
          moveBy(gx1, plateY + 0.0017'f32, gz1) * pitch(radians(float32(PI) * 0.5'f32)) * roll(radians(g1Angle)))
  art.put(site, "gear_pinion", gearPinion, polSteel,
          moveBy(gx2, plateY + 0.0018'f32, gz2) * pitch(radians(float32(PI) * 0.5'f32)) * roll(radians(g2Angle)))
  art.put(site, "gear_escape", gearEscape, satinBrass,
          moveBy(gx3, plateY + 0.0016'f32, gz3) * pitch(radians(float32(PI) * 0.5'f32)) * roll(radians(g3Angle)))

  # Sculpted arched brass balance cock bridge spanning across the open-heart aperture!
  let bridgeM = blockMesh(vec3(0.0195'f32, 0.0011'f32, 0.0036'f32), metres(0.00035'f32), 2)
  art.put(site, "balance_bridge", bridgeM, brassMat,
          moveBy(0.0012'f32, plateY + 0.0034'f32, 0.0114'f32) * yaw(radians(-0.22'f32)))

  # Translucent crimson ruby chaton bearings on both visible gear hubs + balance bridge!
  art.addJewelBearing(site.child("ruby_hub1", moveBy(gx1, plateY + 0.0026'f32, gz1)),
                      radius = 0.0022'f32, goldMat = brassMat, rubyMat = rubyMat, steelMat = polSteel)
  art.addJewelBearing(site.child("ruby_hub2", moveBy(gx2, plateY + 0.0027'f32, gz2)),
                      radius = 0.0018'f32, goldMat = brassMat, rubyMat = rubyMat, steelMat = polSteel)

  # Miniature coiled steel hairspring tucked visibly around the balance jewel!
  let hairSpring = helicalSpringMesh(coilRadius = 0.0044'f32, wireRadius = 0.00032'f32,
                                     height = 0.0015'f32, turns = 3.5'f32, stepsPerTurn = 16, wireSides = 6)
  art.put(site, "hairspring", hairSpring, bluedSteel, moveBy(gx1, plateY + 0.0022'f32, gz1))

  # Precision heat-blued slotted watchmaker screws securing the bridge & mainplate!
  let watchScrew = slottedScrewMesh(headRadius = 0.00165'f32, headHeight = 0.00095'f32,
                                    slotWidth = 0.00042'f32, slotDepth = 0.00048'f32, dome = 0.40'f32)
  for sIdx, sp in [(-0.0072'f32, 0.0132'f32, 0.65'f32), (0.0092'f32, 0.0094'f32, 2.15'f32),
                   (0.0042'f32, 0.0185'f32, 1.32'f32), (-0.0025'f32, 0.0052'f32, 2.78'f32)]:
    art.put(site, "mv_screw_" & $sIdx, watchScrew, bluedSteel,
            moveBy(sp[0], plateY + 0.0038'f32, sp[1]) * yaw(radians(sp[2])))

  # E. Kiln-Fired Ivory Enamel Dial with True Geometric Open-Heart Cutaway & Cairo Numerals!
  let dialY = 0.0138'f32
  let dialM = dialDiscWithWindowMesh(radius = 0.0365'f32, thickness = 0.0012'f32,
                                     cutX = 0.0'f32, cutZ = 0.0120'f32, cutRadius = 0.0114'f32, sides = 64)
  art.put(site, "enamel_dial", dialM, dialMat, moveBy(0'f32, dialY, 0'f32))
  # Chamfered brass bezel frame encircling the open-heart cutaway window!
  art.put(site, "open_heart_ring", torus(0.0115'f32, 0.00075'f32, sides = 40, slices = 10), brassMat,
          moveBy(0'f32, dialY + 0.0012'f32, 0.0120'f32))

  # F. Faceted Heat-Blued Steel Breguet Hands set to classic horological 10:09!
  let hourHand = watchHandMesh(length = 0.0195'f32, tailLength = 0.0055'f32, width = 0.0024'f32, thickness = 0.00055'f32, breguetMoon = true)
  let minHand = watchHandMesh(length = 0.0295'f32, tailLength = 0.0072'f32, width = 0.0018'f32, thickness = 0.00050'f32, breguetMoon = true)
  let secHand = watchHandMesh(length = 0.0320'f32, tailLength = 0.0090'f32, width = 0.00072'f32, thickness = 0.00035'f32, breguetMoon = false)
  art.put(site, "hour_hand", hourHand, bluedSteel, moveBy(0'f32, dialY + 0.0020'f32, 0'f32) * yaw(radians(0.96'f32)))   # ~10 o'clock
  art.put(site, "min_hand", minHand, bluedSteel, moveBy(0'f32, dialY + 0.0029'f32, 0'f32) * yaw(radians(-0.98'f32)))   # ~10 min
  art.put(site, "sec_hand", secHand, brassMat, moveBy(0'f32, dialY + 0.0036'f32, 0'f32) * yaw(radians(-2.45'f32 - sec * 0.5'f32)))
  art.put(site, "center_pinion", cylinderMesh(0.0024'f32, 0.0026'f32, sides = 24), brassMat, moveBy(0'f32, dialY + 0.0028'f32, 0'f32))
  art.put(site, "center_cap", ball(0.0014'f32, 16, 10), bluedSteel, moveBy(0'f32, dialY + 0.0040'f32, 0'f32) * stretch(1'f32, 0.55'f32, 1'f32))

  # G. True Double-Sided Domed Optical Mineral Crystal (`refract = 0.96`, `ior = 1.52`)!
  let crystal = domedCrystalMesh(radius = 0.0372'f32, edgeHeight = 0.0182'f32,
                                 domeRise = 0.0052'f32, thickness = 0.0014'f32, sides = 64, rings = 16)
  art.put(site, "domed_crystal", crystal, crystalMat)

  # H. 12 o'clock Winding Stem: Brazed Collar + True 3D V-Threaded Neck + Diamond-Knurled Crown + Bow Ring!
  let stemSite = site.child("winding_stem", moveBy(0'f32, 0.0102'f32, -(rCase - 0.001'f32)) * pitch(radians(-float32(PI) * 0.5'f32)))
  art.put(stemSite, "brazed_collar", brazedCollarMesh(0.0044'f32, 0.0048'f32, 0.0038'f32, 32), brassMat)
  art.put(stemSite, "threaded_neck", threadedShaftMesh(0.0045'f32, 0.0037'f32, 0.0078'f32, turns = 6.5'f32, sides = 36, leadBevel = 0.0008'f32),
          brassMat, moveBy(0'f32, 0.0036'f32, 0'f32))
  let crownKnurl = diamondKnurlMesh(radius = 0.0076'f32, height = 0.0062'f32, knurlDepth = 0.00095'f32,
                                    pitchCount = 26, rows = 4, bevel = 0.0009'f32)
  art.put(stemSite, "crown_knurl", crownKnurl, brassMat, moveBy(0'f32, 0.0108'f32, 0'f32))
  art.put(stemSite, "crown_dome", ball(0.0058'f32, 24, 12), brassMat,
          moveBy(0'f32, 0.0168'f32, 0'f32) * stretch(1'f32, 0.34'f32, 1'f32))
  # Swinging oval brass bow ring looping around the winding neck (anchor for leather strap!)
  art.put(stemSite, "bow_ring", torus(0.0112'f32, 0.00145'f32, sides = 36, slices = 10), brassMat,
          moveBy(0'f32, 0.0150'f32, -0.002'f32) * pitch(radians(float32(PI) * 0.5'f32 + 0.16'f32)) * stretch(1.12'f32, 1.0'f32, 0.92'f32))

  # I. 5-Knuckle Machined Brass Hinge (9 o'clock / -X) + Swung-Open Heavy Engraved Hunter Lid!
  let hingeSite = site.child("case_hinge", moveBy(-(rCase + 0.0018'f32), 0.0155'f32, 0'f32) * yaw(radians(float32(PI) * 0.5'f32)))
  art.addKnuckleHinge(hingeSite, length = 0.022'f32, knuckleRadius = 0.0026'f32, knuckles = 5,
                      pinRadius = 0.0012'f32, brassMat = brassMat, steelMat = bluedSteel)

  # Swung-open domed brass hunter lid (opened 108 deg around the 9 o'clock hinge pin!)
  let lidPivot = site.child("hunter_lid_pivot",
                            moveBy(-(rCase + 0.0018'f32), 0.0155'f32, 0'f32) * roll(radians(1.88'f32)))
  let lidCenter = lidPivot.child("lid_body", moveBy(rCase + 0.0018'f32, 0'f32, 0'f32))
  var lidSpec = mp.initMouldingSpec(0.001'f32, 0.0042'f32)
  mp.addSegment(lidSpec, mp.stepSeg(0.0365'f32))
  mp.addSegment(lidSpec, mp.ovoloSeg(0.0062'f32, -0.0042'f32, 10))
  mp.addSegment(lidSpec, mp.stepSeg(-0.0038'f32))
  mp.addSegment(lidSpec, mp.filletSeg(0.0026'f32))
  mp.addSegment(lidSpec, mp.stepSeg(-0.0379'f32))
  art.put(lidCenter, "lid_shell", machinedTurnedMesh(buildProfile(lidSpec), sides = 64), brassMat)
  # Cairo-engraved guilloche brass inner lid medallion facing the viewer!
  let innerDisc = dialDiscWithWindowMesh(radius = 0.0360'f32, thickness = 0.0008'f32, cutRadius = 0.0'f32, sides = 56)
  art.put(lidCenter, "lid_engraved_medallion", innerDisc, lidInnerMat,
          moveBy(0'f32, 0.0024'f32, 0'f32) * pitch(radians(float32(PI))))

proc addWatchmakerLoupe*(art: var Sculpture, site: Mount,
                         brassMat, steelMat, lensMat: Finish) =
  ## Watchmaker's antique brass & optical-glass magnifying loupe (base radius 2.2cm, height 3.1cm):
  ## - Stepped flared brass eyecup body (`machinedTurnedMesh`)
  ## - Dense 3D diamond-knurled optical focus barrel (`diamondKnurlMesh`)
  ## - Exposed 3D helical V-threaded brass retaining ring (`threadedShaftMesh`)
  ## - Thick double-sided bi-convex crown glass lens (`biConvexLensMesh`) magnifying the walnut desk!
  var cupSpec = mp.initMouldingSpec(0.0152'f32, 0.0'f32)
  mp.addSegment(cupSpec, mp.stepSeg(0.0076'f32))
  mp.addSegment(cupSpec, mp.ovoloSeg(-0.0015'f32, 0.0035'f32, 8))
  mp.addSegment(cupSpec, mp.cavettoSeg(-0.0038'f32, 0.0125'f32, 10))
  mp.addSegment(cupSpec, mp.stepSeg(0.0012'f32))
  mp.addSegment(cupSpec, mp.filletSeg(0.0025'f32))
  mp.addSegment(cupSpec, mp.stepSeg(-0.0035'f32))
  mp.addSegment(cupSpec, mp.chamferSeg(0.0'f32, -0.0185'f32))
  art.put(site, "loupe_eyecup", machinedTurnedMesh(buildProfile(cupSpec), sides = 56), brassMat)

  # Dense 3D diamond-knurled optical lens barrel (`y = 0.0175 .. 0.0275m`)
  let barrel = diamondKnurlMesh(radius = 0.0192'f32, height = 0.0102'f32, knurlDepth = 0.00095'f32,
                                pitchCount = 36, rows = 5, bevel = 0.0010'f32, bore = 0.0156'f32)
  art.put(site, "loupe_knurl_barrel", barrel, brassMat, moveBy(0'f32, 0.0175'f32, 0'f32))

  # Exposed 3D helical V-threaded optical retaining ring (`y = 0.0274 .. 0.0320m`)
  let threadRing = threadedShaftMesh(0.0178'f32, 0.0169'f32, 0.0046'f32, turns = 4.5'f32, sides = 48, leadBevel = 0.0005'f32)
  # Wait: hollow bore retaining collar + exterior ring using machinedSleeve + thin threaded flange lip!
  art.put(site, "loupe_top_bezel", machinedSleeveMesh(AssetCraftSpec(flutes: 0), 0.0148'f32, 0.0184'f32, 0.0044'f32, 0.0008'f32, 0.0'f32),
          brassMat, moveBy(0'f32, 0.0274'f32, 0'f32))
  # Precision slotted locking screws around the upper flange
  art.addScrewRing(site.child("loupe_screws", moveBy(0, 0, 0)), ringRadius = 0.0168'f32, yPos = 0.0316'f32,
                   count = 4, headRadius = 0.0012'f32, headHeight = 0.0007'f32, finish = steelMat, seed = 77'u32)

  # Thick double-sided bi-convex optical magnifying lens seated cleanly at `y = 0.0268m`!
  let lensM = biConvexLensMesh(radius = 0.0152'f32, centerThickness = 0.0068'f32,
                               edgeThickness = 0.0020'f32, sides = 56, rings = 14)
  art.put(site, "loupe_glass_lens", lensM, lensMat, moveBy(0'f32, 0.0268'f32, 0'f32))

  # Extra loose brass threaded lens cap ring resting beside the loupe so its 3D V-threads glint!
  art.put(site, "spare_threaded_plug", threadRing, brassMat,
          moveBy(0.032'f32, 0.0046'f32, 0.022'f32) * pitch(radians(0.18'f32)))

# ---------------------------------------------------------------------------
# 4. Studio Environment Declaration (`chronometerStudio`)
# ---------------------------------------------------------------------------
proc studioDarkBackdrop(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  let y = clamp(ray.rawVec3[1], 0'f32, 1'f32)
  let warm = lerp(vec3(0.032, 0.024, 0.018), vec3(0.018, 0.022, 0.032), y)
  warm

environment pub chronometerStudio:
  params:
    seed: uint32 = 1894'u32

  climate:
    sunDir = sunFromAngles(azimuthDeg = -52.0, elevationDeg = 32.0)
    sunColor = vec3(0.95, 0.80, 0.62)
    sunDiameter = 6.0
    skyHorizon = vec3(0.045, 0.040, 0.036)
    skyZenith = vec3(0.025, 0.032, 0.045)
    humidity = 0.35
    dust = 0.0
    exposure = 1.08
    film = fmAgXPunchy
    bounces = 4
    bloom = 0.025
    halation = 0.018
    grain = 0.004
    vignette = 0.24
    contactRange = 0.08
    spectral = true
    sunKelvin = 5200.0
    entropyRadius = 0.0065

  ground(x, z):
    0.0'f32

  sky: studioDarkBackdrop

  marks:
    chronometer:
      at = worldPoint(0.0, 0.014, 0.0)
      facing = worldDirection(0, 0, 1)
    openHeart:
      at = worldPoint(0.0, 0.014, 0.010)
      facing = worldDirection(0, 1, 0)
    crownHinge:
      at = worldPoint(-0.016, 0.012, -0.048)
      facing = worldDirection(0, 0, 1)
    loupe:
      at = worldPoint(0.072, 0.014, 0.032)
      facing = worldDirection(0, 0, 1)

  lights:
    # Warm morning horologist's north-west studio window key (soft broad catchlight!)
    spot "studioWindowKey":
      at = worldPoint(-0.42, 0.34, 0.26)
      aim = worldPoint(0.02, 0.01, 0.0)
      power = vec3(6.8, 5.9, 4.7)
      angle = 44.0
      softness = 0.62
      radius = 0.16
    # Cool sky fill from opposite right-back so brass chamfers & blued steel get dual-tone reflections!
    spot "coolSkyFill":
      at = worldPoint(0.46, 0.30, -0.28)
      aim = worldPoint(0.01, 0.015, 0.0)
      power = vec3(2.2, 2.9, 4.2)
      angle = 52.0
      softness = 0.78
      radius = 0.20
    # Subtle warm overhead tungsten bench lamp catchlight for the domed glass meniscus & ruby jewels
    point "benchLampAccent":
      at = worldPoint(0.06, 0.28, 0.22)
      power = vec3(0.42, 0.33, 0.21)
      radius = 0.08

  setups:
    # Setup 1: Hero 3/4 Leica studio tabletop portrait of the full horologist's still life!
    heroThreeQuarter:
      eye = worldPoint(0.046, 0.148, 0.242)
      aim = chronometer
      aimOffset = vec3(0.012, 0.008, 0.006)
      focus = chronometer
      mm = 50.0
      stop = 11.0
      duration = 2.0

    # Setup 2: Extreme Open-Heart Macro through the domed glass crystal (true 15cm macro focus!)
    openHeartMacro:
      eye = worldPoint(0.014, 0.128, 0.088)
      aim = openHeart
      aimOffset = vec3(-0.002, 0.0, -0.006)
      focus = openHeart
      mm = 62.0
      stop = 16.0
      duration = 2.0

    # Setup 3: Extreme Macro on the 3D Diamond-Knurled Crown, V-Threaded Stem, Brazed Collar & Stitched Strap!
    knurlAndThreadMacro:
      eye = worldPoint(0.048, 0.068, -0.118)
      aim = crownHinge
      aimOffset = vec3(0.004, 0.000, 0.004)
      focus = crownHinge
      mm = 58.0
      stop = 14.0
      duration = 2.0

    # Setup 4: Extreme Macro on the Full Brass Magnifying Loupe, Refractive Bi-Convex Lens, Knurling & Loose Gears/Screws!
    loupeOpticsMacro:
      eye = worldPoint(0.016, 0.118, 0.188)
      aim = loupe
      aimOffset = vec3(-0.012, 0.002, 0.016)
      focus = loupe
      mm = 48.0
      stop = 14.0
      duration = 2.0

  static:
    ensureHorologyPlates()
    let walnutMat = workbenchWalnut()
    let brassMat = antiqueHorologyBrass()
    let satinBrass = satinMovementBrass()
    let bluedSteel = heatBluedSteel()
    let polSteel = polishedWatchSteel()
    let loupeBrass = agedLoupeBrass()
    let dialMat = grandFeuEnamelDial()
    let lidInnerMat = engravedBrassLidInner()
    let crystalMat = opticalMineralCrystal()
    let lensMat = magnifyingCrownGlass()
    let rubyMat = horologyRubyJewel()
    let leatherMat = tuftedOxbloodLeather()
    let threadMat = waxedLinenThread()

    # 1. Oiled Burled French Walnut Horologist's Workbench Slab
    let bench = blockMesh(vec3(0.75'f32, 0.032'f32, 0.56'f32), metres(0.004'f32), 2)
    art.put(rootMount, "walnutWorkbench", bench, walnutMat, moveBy(0'f32, -0.016'f32, 0'f32))

    # 2. Hero Object 1: 1894 Paris Open-Heart Brass Marine Chronometer (rotated 16 deg toward key light!)
    let watchSite = rootMount.child("marineChronometer", moveBy(0'f32, 0'f32, 0'f32) * yaw(radians(0.28'f32)))
    art.addMarineChronometer(watchSite, sec = 0.0'f32,
                             brassMat = brassMat, satinBrass = satinBrass,
                             bluedSteel = bluedSteel, polSteel = polSteel,
                             dialMat = dialMat, lidInnerMat = lidInnerMat,
                             crystalMat = crystalMat, rubyMat = rubyMat)

    # 3. Hero Object 2: Watchmaker's Brass & Bi-Convex Optical Glass Loupe!
    let loupeSite = rootMount.child("watchmakerLoupe", moveBy(0.078'f32, 0'f32, 0.024'f32) * yaw(radians(-0.42'f32)))
    art.addWatchmakerLoupe(loupeSite, brassMat = loupeBrass, steelMat = bluedSteel, lensMat = lensMat)

    # 4. Hero Object 3: Stitched Oxblood Saddle-Leather Lanyard Strap curving gracefully from the bow ring!
    let strapCurve: Curve = proc(t: float32): Point[Local] =
      # Starts right at the chronometer's 12 o'clock bow ring and drapes smoothly across the left walnut desk
      let x = -0.016'f32 - t * 0.115'f32 - 0.018'f32 * sin(t * float32(PI) * 1.4'f32)
      let y = 0.012'f32 * exp(-t * 5.2'f32) + 0.0018'f32
      let z = -0.064'f32 + t * 0.135'f32 + 0.015'f32 * sin(t * float32(PI))
      localPoint(x, y, z)
    art.addStitchedLeatherStrap(rootMount.child("leatherLanyard", moveBy(0, 0, 0)),
                                strapCurve, width = 0.018'f32, thickness = 0.0032'f32,
                                steps = 42, stitchCount = 24,
                                leatherMat = leatherMat, threadMat = threadMat)
    # Brass keeper loop & riveted clasp near the bow end of the strap
    let keeper = blockMesh(vec3(0.021'f32, 0.0062'f32, 0.0065'f32), metres(0.0012'f32), 2)
    art.put(rootMount, "strapKeeper", keeper, brassMat,
            moveBy(-0.028'f32, 0.0065'f32, -0.050'f32) * yaw(radians(-0.68'f32)))

    # 5. Loose Horological Bench Parts: Precision Slotted Screws & Involute Spur Gears resting on walnut!
    let looseGearA = spurRim(teeth = 24, pitchModule = 0.00066'f32, bore = 0.0028'f32, thickness = 0.0020'f32)
    let looseGearB = spurRim(teeth = 18, pitchModule = 0.00066'f32, bore = 0.0022'f32, thickness = 0.0020'f32)
    art.put(rootMount, "looseGearA", looseGearA, satinBrass,
            moveBy(0.042'f32, 0.0010'f32, 0.058'f32) * pitch(radians(float32(PI) * 0.5'f32)) * roll(radians(0.35'f32)))
    art.put(rootMount, "looseGearB", looseGearB, polSteel,
            moveBy(0.055'f32, 0.0010'f32, 0.068'f32) * pitch(radians(float32(PI) * 0.5'f32)) * roll(radians(0.95'f32)))

    let looseScrew = slottedScrewMesh(headRadius = 0.0030'f32, headHeight = 0.0017'f32,
                                      slotWidth = 0.00080'f32, slotDepth = 0.00085'f32,
                                      dome = 0.36'f32, shankLen = 0.0042'f32)
    # Two screws resting upright on their heads / tilted on their shanks right in the foreground!
    art.put(rootMount, "looseScrew_0", looseScrew, brassMat,
            moveBy(0.020'f32, 0.0028'f32, 0.068'f32) * pitch(radians(1.18'f32)) * yaw(radians(0.85'f32)))
    art.put(rootMount, "looseScrew_1", looseScrew, bluedSteel,
            moveBy(0.032'f32, 0.0028'f32, 0.074'f32) * pitch(radians(1.18'f32)) * yaw(radians(-1.12'f32)))
    art.put(rootMount, "looseScrew_2", looseScrew, brassMat,
            moveBy(0.074'f32, 0.0028'f32, 0.056'f32) * pitch(radians(1.18'f32)) * yaw(radians(2.25'f32)))

proc oidnFinish(img: var Image, g: Guides) =
  denoise(img, g)

when isMainModule:
  let args = commandLineParams()
  let outDir = if args.len >= 1: args[0] else: "build/chronometer_study"
  let width = if args.len >= 2: parseInt(args[1]) else: 960
  let spp = if args.len >= 3: parseInt(args[2]) else: 28
  let workers = if args.len >= 4: parseInt(args[3]) else: 12
  createDir(outDir)

  let t0 = getMonoTime()
  let studio = chronometerStudio()
  echo "Compiled chronometerStudio (", studio.staticPieces.len, " pieces, ",
       inMilliseconds(getMonoTime() - t0), " ms)"
  doAssert validateEnvironment(studio).len == 0

  let cfg = take(width = width, samples = spp, workers = workers, slices = 1)
  for s in [ChronometerStudioSetup.heroThreeQuarter,
            ChronometerStudioSetup.openHeartMacro,
            ChronometerStudioSetup.knurlAndThreadMacro,
            ChronometerStudioSetup.loupeOpticsMacro]:
    let t1 = getMonoTime()
    let comp = studio.setupComposition(s)
    let rf = expose(comp, 0, cfg, finish = oidnFinish)
    writeFrame(rf, outDir / ("setup_" & $s))
    echo "  rendered setup_", s, ".ppm (", rf.faces, " tris, ",
         inMilliseconds(getMonoTime() - t1), " ms)"
  echo "Done -> ", outDir
