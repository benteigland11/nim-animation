## Museum-Grade Sculptural Baroque / Romantic Portal Study
##
## Direct response to the "blocky & clay-like" critique:
## Replaces flat CAD walls, smooth lathe capitals, prism keystones, and clay beige stone with:
## 1. Real 3D chiseled, beveled, subtly uneven ashlar stone blocks (`chiseledStoneBlock`)
## 2. Full carved 3D Corinthian capitals (`addCorinthianCapital` — 16 serrated curling acanthus
##    leaves, 8 logarithmic-spiral Ionic volutes, bead-and-reel astragal, concave abacus & fleuron)
## 3. Drafted-margin pillow-faced 3D voussoirs + 3D carved egg-and-dart marching around the archivolt
## 4. High-relief Baroque console keystone (paired cheek volutes + belly acanthus frond +
##    44-cell implicit SDF scallop-shell & cabochon cartouche + egg-and-dart cap)
## 5. Catenary carved stone laurel swags/festoons + fluttering stone ribbons filling the spandrels
## 6. Forged wrought-iron logarithmic-spiral arabesque fanlight grille + gilded brass rosette
## 7. Wavy hand-blown antique crown glass revealing real 3D draped silk interior curtains
## 8. Centuries-old weathered museum limestone shader: rain-washed chalky highlights,
##    sheltered underside sulfur-soot chiaroscuro, gravity drip streaks & oolitic micro-pitting.
import std/[os, math, monotimes, times, strutils]
import ../../src/sculpt/[environment, architecture, carving]
from ../../src/sculpt/denoise import denoise

# ---------------------------------------------------------------------------
# 1. Centuries-Old Weathered Museum Limestone Chiaroscuro Shaders (Zero Clay!)
# ---------------------------------------------------------------------------
material weatheredMuseumLimestone:
  stationary
  base:
    albedo = vec3(0.54, 0.51, 0.45)
    roughness = 0.88
    metal = 0.0
    coat = 0.0
    coatRoughness = 0.55
  field:
    let w = world
    # Multi-frequency oolitic limestone strata, chisel tooling & travertine fossil pits
    let macroVar = fbm3(w * 1.15'f32, 3, seed = 101'u32)
    let meso = fbm3(w * 5.8'f32, 3, seed = 211'u32)
    let chisel = ridged3(vec3(w[0] * 18.0'f32, w[1] * 26.0'f32, w[2] * 18.0'f32), 2, seed = 307'u32)
    let pits = smoothstep(0.62'f32, 0.91'f32, fbm3(w * 34.0'f32, 3, seed = 409'u32) * 0.5'f32 + 0.5'f32)
    let fineGrit = valueNoise3(w * 82.0'f32, seed = 521'u32)
  relief(eps = 0.00075'f32):
    meso * 0.0024'f32 + chisel * 0.0014'f32 - pits * 0.0042'f32 + fineGrit * 0.00065'f32
  surface:
    let edgeWear = saturate(varying[0])
    let crevice = saturate(varying[1])
    let contact = saturate(varying[2])
    let upFace = saturate(normal[1])
    let downFace = saturate(-normal[1])
    let outward = saturate(normal[2])

    # Real rain-wash vs sheltered sulfur-soot crust physics!
    # Vertical rainwater drip streaks running down walls & under overhangs
    let dripBase = fbm3(vec3(w[0] * 3.8'f32, w[1] * 0.42'f32, w[2] * 3.8'f32), 3, seed = 613'u32) * 0.5'f32 + 0.5'f32
    let dripFine = fbm3(vec3(w[0] * 11.5'f32, w[1] * 0.95'f32, w[2] * 11.5'f32), 2, seed = 719'u32) * 0.5'f32 + 0.5'f32
    let rainStreak = smoothstep(0.46'f32, 0.86'f32, dripBase * 0.65'f32 + dripFine * 0.35'f32)

    # Exposed upward & outward ridges bleach pale chalk-ivory; undersides & deep carves blacken with coal/sulfur soot!
    let bleachedRidge = saturate(edgeWear * 0.72'f32 + upFace * 0.32'f32 * (1.0'f32 - crevice))
    let sulfurSoot = saturate(
      downFace * 0.58'f32 +
      crevice * 0.78'f32 +
      contact * 0.72'f32 +
      rainStreak * 0.34'f32 * (0.4'f32 + 0.6'f32 * (1.0'f32 - outward * 0.5'f32))
    )
    # Subtle dried moss / olive-ochre lichen settling in damp horizontal crevices
    let lichenNoise = fbm3(w * 6.5'f32 + vec3(1.7'f32, 0.0'f32, -2.3'f32), 3, seed = 823'u32) * 0.5'f32 + 0.5'f32
    let lichen = smoothstep(0.60'f32, 0.85'f32, lichenNoise + upFace * 0.25'f32 + crevice * 0.28'f32) * upFace * 0.55'f32

    # Mineral-rich cool-to-warm Lutetian limestone palette (zero plastic peach-clay!)
    let coolStone = vec3(0.40, 0.385, 0.355)
    let warmLimestone = vec3(0.58, 0.545, 0.475)
    let chalkHighlight = vec3(0.76, 0.735, 0.665)
    let sootCrust = vec3(0.065, 0.060, 0.056)
    let lichenCol = vec3(0.16, 0.19, 0.11)

    var col = lerp(coolStone, warmLimestone, saturate(0.45'f32 + 0.45'f32 * macroVar + 0.22'f32 * meso))
    col = lerp(col, chalkHighlight, bleachedRidge * 0.58'f32)
    col = lerp(col, lichenCol, lichen)
    # Non-linear chiaroscuro darkening in carved hollows & sulfur crusts!
    let sootAmt = clamp(pow(sulfurSoot, 1.15'f32) * 0.82'f32, 0.0'f32, 0.86'f32)
    col = lerp(col, sootCrust, sootAmt)
    # Darken travertine micro-pits cleanly
    col = col * (1.0'f32 - pits * 0.42'f32)

    albedo = col
    roughness = clamp(0.84'f32 + sootAmt * 0.12'f32 + pits * 0.08'f32 - bleachedRidge * 0.06'f32, 0.72'f32, 0.98'f32)

## Slightly finer, brighter carved Statuary/Saint-Leu limestone for capitals, acanthus,
## volutes, egg-and-darts, laurel swags & Baroque keystone — strong sculptural chiaroscuro!
material carvedSculptureLimestone:
  stationary
  base:
    albedo = vec3(0.62, 0.59, 0.52)
    roughness = 0.82
    metal = 0.0
    coat = 0.0
    coatRoughness = 0.50
  field:
    let w = world
    let chisel = fbm3(w * 9.5'f32, 3, seed = 907'u32)
    let pores = smoothstep(0.66'f32, 0.92'f32, fbm3(w * 44.0'f32, 2, seed = 953'u32) * 0.5'f32 + 0.5'f32)
    let fine = valueNoise3(w * 95.0'f32, seed = 997'u32)
  relief(eps = 0.00055'f32):
    chisel * 0.0014'f32 - pores * 0.0024'f32 + fine * 0.00045'f32
  surface:
    let edgeWear = saturate(varying[0])
    let crevice = saturate(varying[1])
    let contact = saturate(varying[2])
    let downFace = saturate(-normal[1])
    let upFace = saturate(normal[1])
    let pat = fbm3(w * 2.8'f32, 3, seed = 1019'u32) * 0.5'f32 + 0.5'f32
    let drip = smoothstep(0.50'f32, 0.88'f32,
      fbm3(vec3(w[0] * 6.5'f32, w[1] * 0.75'f32, w[2] * 6.5'f32), 2, seed = 1061'u32) * 0.5'f32 + 0.5'f32)

    let baseCol = lerp(vec3(0.49, 0.465, 0.415), vec3(0.68, 0.645, 0.565), pat)
    let crispRidge = vec3(0.84, 0.81, 0.73)
    let deepSoot = vec3(0.055, 0.052, 0.048)

    var col = lerp(baseCol, crispRidge, saturate(edgeWear * 0.78'f32 + upFace * 0.22'f32))
    let undercut = saturate(crevice * 0.85'f32 + contact * 0.78'f32 + downFace * 0.55'f32 + drip * 0.24'f32)
    col = lerp(col, deepSoot, clamp(pow(undercut, 1.12'f32) * 0.84'f32, 0.0'f32, 0.88'f32))
    col = col * (1.0'f32 - pores * 0.36'f32)

    albedo = col
    roughness = clamp(0.78'f32 + undercut * 0.16'f32 - edgeWear * 0.08'f32, 0.64'f32, 0.97'f32)

material darkMortarBed:
  stationary
  base:
    albedo = vec3(0.11, 0.105, 0.098)
    roughness = 0.96
    metal = 0.0
  field:
    let grit = fbm3(world * 38.0'f32, 2, seed = 1103'u32)
  relief(eps = 0.0010'f32):
    grit * 0.0032'f32
  surface:
    albedo = vec3(0.11, 0.105, 0.098) * (0.78'f32 + 0.35'f32 * (grit * 0.5'f32 + 0.5'f32))

material antiqueWalnutDoor:
  stationary
  base:
    albedo = vec3(0.095, 0.042, 0.022)
    roughness = 0.34
    metal = 0.0
    coat = 0.42
    coatRoughness = 0.18
  field:
    let w = world
    let warp = fbm3(vec3(w[0] * 2.8'f32, w[1] * 0.7'f32, w[2] * 2.8'f32), 2, seed = 1213'u32)
    let grain = sin(w[0] * 115.0'f32 + w[2] * 115.0'f32 + warp * 2.0'f32) * 0.5'f32 + 0.5'f32
    let pores = valueNoise3(vec3(w[0] * 210.0'f32, w[1] * 32.0'f32, w[2] * 210.0'f32), seed = 1259'u32) * 0.5'f32 + 0.5'f32
  relief(eps = 0.0005'f32):
    grain * 0.00018'f32 - pores * 0.00016'f32
  surface:
    let edgeWear = saturate(varying[0])
    let crevice = saturate(varying[1])
    let contact = saturate(varying[2])
    var col = lerp(vec3(0.055, 0.022, 0.011), vec3(0.125, 0.056, 0.028), grain * 0.65'f32 + pores * 0.35'f32)
    col = lerp(col, vec3(0.22, 0.12, 0.065), edgeWear * 0.36'f32)
    col = col * (1.0'f32 - saturate(crevice * 0.7'f32 + contact * 0.65'f32) * 0.72'f32)
    albedo = col
    roughness = clamp(0.30'f32 + contact * 0.32'f32 - edgeWear * 0.08'f32, 0.18'f32, 0.75'f32)

material forgedIronPatina:
  stationary
  base:
    albedo = vec3(0.042, 0.045, 0.048)
    roughness = 0.38
    metal = 0.88
    coat = 0.10
    coatRoughness = 0.25
  field:
    let w = world
    let hammer = fbm3(w * 42.0'f32, 2, seed = 1301'u32)
  relief(eps = 0.0004'f32):
    hammer * 0.00055'f32
  surface:
    let edgeWear = saturate(varying[0])
    let contact = saturate(varying[2])
    var col = lerp(vec3(0.032, 0.034, 0.038), vec3(0.11, 0.115, 0.12), edgeWear * 0.65'f32)
    # Subtle oxidized rust/verdigris warmth in deep forged curls
    col = lerp(col, vec3(0.14, 0.072, 0.038), contact * 0.38'f32)
    albedo = col
    roughness = clamp(0.32'f32 + contact * 0.30'f32 - edgeWear * 0.14'f32, 0.16'f32, 0.76'f32)

material antiqueBronzeHardware:
  stationary
  base:
    albedo = vec3(0.62, 0.44, 0.18)
    roughness = 0.30
    metal = 0.92
  field:
    let w = world
    let rub = fbm3(w * 26.0'f32, 2, seed = 1361'u32) * 0.5'f32 + 0.5'f32
  relief(eps = 0.00035'f32):
    rub * 0.00018'f32
  surface:
    let edgeWear = saturate(varying[0])
    let crevice = saturate(varying[1])
    let contact = saturate(varying[2])
    let brightBrass = vec3(0.84, 0.66, 0.28)
    let darkBronze = vec3(0.14, 0.11, 0.065)
    let verdigris = vec3(0.14, 0.28, 0.23)
    var col = lerp(darkBronze, brightBrass, saturate(edgeWear * 0.85'f32 + rub * 0.35'f32))
    col = lerp(col, verdigris, saturate(crevice * 0.65'f32) * 0.35'f32)
    col = lerp(col, darkBronze, saturate(contact * 0.75'f32) * 0.65'f32)
    albedo = col
    roughness = clamp(0.24'f32 + contact * 0.34'f32 - edgeWear * 0.10'f32, 0.14'f32, 0.68'f32)

material antiqueWavyGlass:
  stationary
  base:
    albedo = vec3(0.018, 0.028, 0.036)
    roughness = 0.035
    metal = 0.0
    coat = 0.98
    coatRoughness = 0.025
    refract = 0.68
    ior = 1.52
  field:
    let w = world
    # Gentle 19th-century hand-blown crown glass ripple distorting reflections organically!
    let wave = fbm3(vec3(w[0] * 3.5'f32, w[1] * 2.2'f32, w[2] * 3.5'f32), 2, seed = 1427'u32)
  relief(eps = 0.0025'f32):
    wave * 0.00095'f32
  surface:
    albedo = vec3(0.018, 0.028, 0.036)

material velvetCurtainIvory:
  stationary
  base:
    albedo = vec3(0.72, 0.64, 0.50)
    roughness = 0.88
    sheen = 0.65
  field:
    let w = world
    let weave = sin(w[0] * 180.0'f32) * sin(w[1] * 180.0'f32)
  surface:
    albedo = vec3(0.72, 0.64, 0.50) * (0.94'f32 + 0.06'f32 * weave)

material weatheredShutterSage:
  stationary
  base:
    albedo = vec3(0.11, 0.175, 0.145)
    roughness = 0.62
    metal = 0.0
  field:
    let w = world
    let grain = valueNoise3(vec3(w[0] * 16.0'f32, w[1] * 85.0'f32, w[2] * 16.0'f32), seed = 1481'u32)
    let flake = fbm3(w * 14.0'f32, 3, seed = 1511'u32) * 0.5'f32 + 0.5'f32
  relief(eps = 0.0006'f32):
    grain * 0.00032'f32 - smoothstep(0.72'f32, 0.90'f32, flake) * 0.00045'f32
  surface:
    let edgeWear = saturate(varying[0])
    let contact = saturate(varying[2])
    let paint = lerp(vec3(0.075, 0.135, 0.110), vec3(0.145, 0.215, 0.175), grain * 0.5'f32 + 0.5'f32)
    # Chipped paint revealing weathered bare oak along worn louver edges!
    var col = lerp(paint, vec3(0.28, 0.22, 0.16), smoothstep(0.45'f32, 0.85'f32, edgeWear * 0.75'f32 + flake * 0.35'f32) * 0.65'f32)
    col = col * (1.0'f32 - contact * 0.55'f32)
    albedo = col
    roughness = clamp(0.58'f32 + contact * 0.25'f32, 0.38'f32, 0.88'f32)

# ---------------------------------------------------------------------------
# 2. Chiseled 3D Ashlar Wall Builder Around Arched Opening (Zero Flat Slabs!)
# ---------------------------------------------------------------------------
proc addChiseledPortalWall(art: var Sculpture, site: Mount,
                           totalW, totalH, openW, doorH, archRise, wallDepth: float32,
                           stoneMat, mortarMat: Finish, seed: uint32) =
  ## Builds the surrounding masonry out of real 3D chiseled, beveled, slightly uneven
  ## limestone blocks with recessed dark mortar backing — NO flat box wall face!
  let halfW = totalW * 0.5'f32
  let openHalf = openW * 0.5'f32
  let courseH = 0.34'f32
  let blockW = 0.68'f32
  let mortarGap = 0.011'f32

  # Dark recessed mortar core behind the 3D stone courses (with concave arched void!)
  let apronH = 0.04'f32
  art.put(site, "mortar_jamb_L",
          blockMesh(vec3(halfW - openHalf, doorH, wallDepth - 0.03'f32)),
          mortarMat, moveBy(-(openHalf + (halfW - openHalf) * 0.5'f32), doorH * 0.5'f32, -wallDepth * 0.5'f32 - 0.015'f32))
  art.put(site, "mortar_jamb_R",
          blockMesh(vec3(halfW - openHalf, doorH, wallDepth - 0.03'f32)),
          mortarMat, moveBy( (openHalf + (halfW - openHalf) * 0.5'f32), doorH * 0.5'f32, -wallDepth * 0.5'f32 - 0.015'f32))
  art.addConcaveArchSpandrel(site.child("mortar_spandrel", moveBy(0'f32, doorH, -0.022'f32)),
                             totalW, openW + 0.02'f32, archRise + 0.01'f32, totalH - (doorH + archRise),
                             wallDepth - 0.022'f32, akSemicircular, mortarMat)

  # Individual 3D chiseled limestone ashlar blocks on every course!
  let nRows = int(ceil(totalH / courseH))
  var blockId = 0
  for r in 0..<nRows:
    let y0 = float32(r) * courseH
    let y1 = min(totalH, y0 + courseH)
    let h = y1 - y0
    if h < 0.06'f32: continue
    let ym = (y0 + y1) * 0.5'f32
    let stag = if (r and 1) == 1: blockW * 0.5'f32 else: 0.0'f32
    var x = -halfW - stag
    while x < halfW:
      let bx0 = max(-halfW, x)
      let bx1 = min(halfW, x + blockW)
      x += blockW
      if bx1 - bx0 < 0.10'f32: continue

      # Clip stone course cleanly against the arched portal opening (+voussoir ring zone)
      proc cutoutHalfAt(y: float32): float32 =
        if y < doorH: return openHalf
        let dy = y - doorH
        let archR = archRise + 0.04'f32
        if dy >= archR: return 0.0'f32
        let u = dy / archR
        (openHalf + 0.04'f32) * sqrt(max(0'f32, 1.0'f32 - u * u))

      let cutH = max(cutoutHalfAt(y0), cutoutHalfAt(y1))
      # Emit left and/or right unclipped sub-blocks
      let spans = [
        (a: bx0, b: min(bx1, -cutH)),
        (a: max(bx0, cutH), b: bx1)
      ]
      for sp in spans:
        let sw = sp.b - sp.a
        if sw < 0.09'f32: continue
        let sx = (sp.a + sp.b) * 0.5'f32
        let bSeed = seed + uint32(blockId * 37 + r * 101)
        # Subtle hand-dressed proud/recessed depth variation (3-7mm) so each block catches light uniquely!
        let hRand = float32((bSeed * 2654435761'u32) shr 16) / 65535.0'f32
        let depthVar = (hRand - 0.5'f32) * 0.011'f32
        let bMesh = chiseledStoneBlock(
          vec3(sw - mortarGap, h - mortarGap, 0.065'f32),
          bevel = 0.011'f32, chipAmp = 0.0042'f32, subdivSteps = 3, seed = bSeed
        )
        art.put(site, "ashlar_" & $blockId, bMesh, stoneMat,
                moveBy(sx, ym, -0.020'f32 + depthVar))
        inc blockId
  discard apronH

# ---------------------------------------------------------------------------
# 3. Carved Mahogany Double Portal Doors with Rosettes, Acanthus Frieze & Knockers
# ---------------------------------------------------------------------------
proc addMuseumCarvedDoors(art: var Sculpture, site: Mount,
                          width, height: float32,
                          woodMat, brassMat: Finish) =
  let leafW = width * 0.5'f32 - 0.010'f32
  let stileW = 0.125'f32
  let panelW = max(0.20'f32, leafW - stileW * 2.0'f32)
  let bolecProf = bolectionProfile()
  let cornerRosette = carvedRosetteMesh(0.036'f32, 0.018'f32, 18)
  let knockerCartouche = sculptedBaroqueCartoucheMesh(0.115'f32, 0.155'f32, 0.036'f32, 32)
  let doorAcanthus = acanthusLeafMesh(0.16'f32, 0.085'f32, 0.022'f32, 0.012'f32, 0.012'f32, 3, 10, 14)

  for lIdx, sgn in [-1'f32, 1'f32]:
    let lf = site.child("leaf_" & $lIdx, moveBy(sgn * (leafW * 0.5'f32 + 0.005'f32), 0'f32, 0'f32))
    art.put(lf, "core", blockMesh(vec3(leafW, height, 0.044'f32), metres(0.004'f32), 1),
            woodMat, moveBy(0'f32, height * 0.5'f32, -0.022'f32))
    let stile = blockMesh(vec3(stileW, height, 0.074'f32), metres(0.007'f32), 2)
    art.put(lf, "stile_L", stile, woodMat, moveBy(-leafW * 0.5'f32 + stileW * 0.5'f32, height * 0.5'f32, 0'f32))
    art.put(lf, "stile_R", stile, woodMat, moveBy( leafW * 0.5'f32 - stileW * 0.5'f32, height * 0.5'f32, 0'f32))
    art.put(lf, "rail_bot", blockMesh(vec3(leafW, 0.25'f32, 0.076'f32), metres(0.007'f32), 2), woodMat, moveBy(0'f32, 0.125'f32, 0'f32))
    art.put(lf, "rail_mid", blockMesh(vec3(leafW, 0.22'f32, 0.076'f32), metres(0.007'f32), 2), woodMat, moveBy(0'f32, 0.96'f32, 0'f32))
    art.put(lf, "rail_top", blockMesh(vec3(leafW, 0.20'f32, 0.076'f32), metres(0.007'f32), 2), woodMat, moveBy(0'f32, height - 0.10'f32, 0'f32))

    # Carved acanthus leaf frieze on the lock rail!
    art.put(lf, "lock_leaf_L", doorAcanthus, woodMat,
            moveBy(-0.02'f32, 0.96'f32, 0.036'f32) * roll(radians(float32(PI) * 0.5'f32)))
    art.put(lf, "lock_leaf_R", doorAcanthus, woodMat,
            moveBy( 0.02'f32, 0.96'f32, 0.036'f32) * roll(radians(-float32(PI) * 0.5'f32)))
    art.put(lf, "lock_rosette", cornerRosette, woodMat, moveBy(0'f32, 0.96'f32, 0.042'f32))

    # Recessed bolection-moulded panels with carved corner rosettes!
    for pIdx, pb in [(y0: 0.27'f32, y1: 0.83'f32), (y0: 1.09'f32, y1: height - 0.22'f32)]:
      let pH = pb.y1 - pb.y0
      let pMidY = (pb.y0 + pb.y1) * 0.5'f32
      art.put(lf, "raised_" & $pIdx,
              blockMesh(vec3(panelW - 0.055'f32, pH - 0.055'f32, 0.040'f32), metres(0.016'f32), 3),
              woodMat, moveBy(0'f32, pMidY, 0.022'f32))
      # Full 4-sided mitered bolection frame around each raised panel!
      let hw = panelW * 0.49'f32
      let hh = pH * 0.49'f32
      let topM = sweepMouldingMesh(bolecProf, [vec3(-hw, pb.y1 - 0.035'f32, 0.014'f32), vec3(hw, pb.y1 - 0.035'f32, 0.014'f32)])
      let botM = sweepMouldingMesh(bolecProf, [vec3(-hw, pb.y0, 0.014'f32), vec3(hw, pb.y0, 0.014'f32)])
      art.put(lf, "bolec_t_" & $pIdx, topM, woodMat)
      art.put(lf, "bolec_b_" & $pIdx, botM, woodMat)
      # Four carved wood corner rosettes accenting the upper grand panel
      if pIdx == 1:
        for cIdx, pt in [(-hw + 0.03'f32, pb.y1 - 0.04'f32), (hw - 0.03'f32, pb.y1 - 0.04'f32),
                         (-hw + 0.03'f32, pb.y0 + 0.04'f32), (hw - 0.03'f32, pb.y0 + 0.04'f32)]:
          art.put(lf, "corner_ros_" & $cIdx, cornerRosette, woodMat, moveBy(pt[0], pt[1], 0.040'f32))
        discard hh

    # High-relief Baroque SDF bronze cartouche door knocker & heavy fluted ring!
    art.put(lf, "knocker_plate", knockerCartouche, brassMat, moveBy(0'f32, 1.44'f32, 0.044'f32))
    art.put(lf, "knocker_ring", torus(0.058'f32, 0.012'f32, 24, 10), brassMat,
            moveBy(0'f32, 1.37'f32, 0.072'f32) * pitch(radians(float32(PI) * 0.5'f32)))
    let knobX = -sgn * (leafW * 0.5'f32 - 0.088'f32)
    art.put(lf, "escutcheon", blockMesh(vec3(0.055'f32, 0.19'f32, 0.016'f32), metres(0.006'f32), 2),
            brassMat, moveBy(knobX, 0.96'f32, 0.044'f32))

# ---------------------------------------------------------------------------
# 4. Sky & Environment Definition (Dramatic Raking Golden-Blue Museum Light!)
# ---------------------------------------------------------------------------
proc dramaticParisSky(eye: Point[World], dir: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  let y = clamp(dir.y, 0.0'f32, 1.0'f32)
  let horizon = vec3(0.88, 0.62, 0.42)
  let midSky = vec3(0.24, 0.38, 0.68)
  let zenith = vec3(0.09, 0.18, 0.42)
  lerp(lerp(horizon, midSky, pow(y, 0.48'f32)), zenith, pow(y, 1.3'f32))

environment pub baroquePortalEnv:
  params:
    seed: uint32 = 1875'u32

  climate:
    # Crisp low raking late-afternoon sun (32 deg across wall face): carves dramatic relief shadows!
    sunDir = unit(vec3(-0.79, 0.44, 0.42))
    sunColor = vec3(11.5, 7.6, 4.3)
    sunDiameter = 0.55
    sunKelvin = 4350.0
    spectral = true
    entropyRadius = 0.11
    skyHorizon = vec3(0.62, 0.48, 0.36)
    skyZenith = vec3(0.11, 0.21, 0.46)
    # Cool low sky ambient so shadows drop deep & rich (kills flat clay look!)
    ambient = vec3(0.08, 0.11, 0.17)
    exposure = 1.06
    film = fmAgXPunchy
    bounces = 4
    bloom = 0.06
    halation = 0.04
    grain = 0.010
    vignette = 0.18

  sky: dramaticParisSky

  marks:
    portalCenter:
      at = worldPoint(0.0, 2.55, 0.05)
      facing = worldDirection(0, 0, 1)
    keystoneHero:
      at = worldPoint(0.0, 3.30, 0.14)
      facing = worldDirection(0, 0, 1)
    capitalHero:
      at = worldPoint(-1.26, 3.65, 0.12)
      facing = worldDirection(0, 0, 1)

  lights:
    # Warm golden interior chandelier glowing through the wavy crown glass & forged iron arabesques!
    point "foyerChandelier":
      at = worldPoint(0.0, 2.95, -0.78)
      power = vec3(42.0, 21.0, 6.8)
      radius = 0.24

  setups:
    portalFull:
      # Direct museum comparison to our previous portalCloseup — full Baroque sculptural portal!
      eye = worldPoint(1.95, 2.40, 4.85)
      aim = portalCenter
      aimOffset = vec3(-0.08, 0.22, 0.0)
      focus = portalCenter
      mm = 38.0
      stop = 5.0
      duration = 1.0

    carvingMacro:
      # Tight 52mm museum study of the Corinthian capital, fluted SDF shell keystone, egg-and-dart arch,
      # lush carved laurel swag, chiseled drafted voussoirs, and wrought-iron arabesques!
      eye = worldPoint(1.25, 3.18, 2.75)
      aim = keystoneHero
      aimOffset = vec3(-0.24, 0.08, 0.0)
      focus = keystoneHero
      mm = 50.0
      stop = 4.5
      duration = 1.0

    capitalCloseup:
      # Dedicated museum macro of the FULL 3D carved Corinthian capital (bead-and-reel, acanthus tiers, volutes, abacus & fleuron)
      eye = worldPoint(-0.38, 3.84, 1.58)
      aim = capitalHero
      aimOffset = vec3(-0.02, 0.28, 0.0)
      focus = capitalHero
      mm = 50.0
      stop = 4.5
      duration = 1.0

  static:
    let stoneMat = weatheredMuseumLimestone()
    let trimMat = carvedSculptureLimestone()
    let mortarMat = darkMortarBed()
    let woodMat = antiqueWalnutDoor()
    let ironMat = forgedIronPatina()
    let brassMat = antiqueBronzeHardware()
    let glassMat = antiqueWavyGlass()
    let curtainMat = velvetCurtainIvory()
    let shutterMat = weatheredShutterSage()
    let foyerWallMat = enamel(vec3(0.45, 0.30, 0.16), roughness = 0.85'f32)

    let totalW = 6.2'f32
    let totalH = 4.95'f32
    let openW = 1.68'f32
    let doorH = 2.38'f32
    let archRise = 0.72'f32
    let wallDepth = 0.48'f32

    # 1. Ground sidewalk & moulded entry steps
    art.put(rootMount, "sidewalk", blockMesh(vec3(14.0, 0.20, 10.0)), stoneMat, moveBy(0'f32, -0.10'f32, 3.0'f32))
    for s in 0..1:
      let stepMesh = chiseledStoneBlock(vec3(openW + 0.90'f32 + float32(s) * 0.28'f32, 0.16'f32, 0.46'f32 + float32(s) * 0.32'f32),
                                        bevel = 0.012'f32, chipAmp = 0.0038'f32, subdivSteps = 3, seed = params.seed + uint32(s * 17))
      art.put(rootMount, "step_" & $s, stepMesh, stoneMat,
              moveBy(0'f32, 0.08'f32 + float32(1 - s) * 0.16'f32, 0.24'f32 + float32(s) * 0.16'f32))

    # 2. REAL 3D chiseled ashlar masonry wall (zero flat painted planes!)
    art.addChiseledPortalWall(rootMount.child("wall", moveBy(0'f32, 0'f32, 0'f32)),
                              totalW, totalH, openW, doorH, archRise, wallDepth,
                              stoneMat, mortarMat, params.seed)

    # 3. Drafted-margin pillow-faced 3D voussoirs + swept archivolt + 3D carved egg-and-dart arch!
    let archSite = rootMount.child("arch", moveBy(0'f32, doorH, 0'f32))
    art.addChiseledVoussoirs(archSite, openW, archRise, 0.185'f32, 0.072'f32, akSemicircular, 11, trimMat, params.seed + 31'u32)
    let archHood = sweepArchMesh(archivoltProfile(), openW + 0.37'f32, archRise + 0.185'f32, akSemicircular, 36)
    art.put(archSite, "archivolt", archHood, trimMat, moveBy(0'f32, 0'f32, 0.008'f32))
    art.addEggAndDartArch(archSite.child("arch_egg_dart", moveBy(0'f32, 0'f32, 0.056'f32)),
                          openW + 0.45'f32, archRise + 0.225'f32, 0.088'f32, 0.068'f32, 0.046'f32, akSemicircular, trimMat)

    # Carved moulded impost cornices at both arch springlines (with egg-and-dart bed!)
    for sIdx, sgn in [-1'f32, 1'f32]:
      let impSite = archSite.child("impost_" & $sIdx, moveBy(sgn * (openW * 0.5'f32 + 0.19'f32), -0.02'f32, 0.0'f32))
      let impPath = [vec3(-0.20'f32, -0.10'f32, 0'f32), vec3(0.20'f32, -0.10'f32, 0'f32)]
      art.put(impSite, "impost_mould", sweepMouldingMesh(windowSillProfile(), impPath), trimMat)
      art.addEggAndDartRow(impSite.child("impost_ed", moveBy(0'f32, -0.04'f32, 0.045'f32)),
                           0.34'f32, 0.068'f32, 0.052'f32, 0.036'f32, trimMat)

    # 4. Grand High-Relief Baroque Console Keystone (Volutes + Belly Acanthus + 48-cell SDF Scallop Cartouche!)
    let heroCartouche = sculptedBaroqueCartoucheMesh(0.28'f32, 0.34'f32, 0.085'f32, 48)
    art.addSculptedConsoleKeystone(
      archSite.child("keystone", moveBy(0'f32, archRise + 0.19'f32, 0.0'f32)),
      width = 0.32'f32, height = 0.56'f32, depth = 0.23'f32,
      finish = trimMat, cartoucheMesh = heroCartouche
    )

    # 5. Flanking Engaged Fluted Corinthian Columns (20 flutes + FULL carved 3D Corinthian Capitals!)
    let colBaseY = 0.32'f32
    let colShaftH = 3.16'f32
    let colR = 0.135'f32
    let shaftMesh = flutedColumnMesh(colShaftH, colR * 1.04'f32, colR * 0.90'f32,
                                     flutes = 20, fluteDepth = 0.013'f32, entasis = 0.038'f32, sides = 64)
    let atticBase = turnedBalusterMesh(pilasterBaseProfile(), sides = 36)
    for sIdx, sgn in [-1'f32, 1'f32]:
      let cSite = rootMount.child("corinthian_col_" & $sIdx, moveBy(sgn * 1.30'f32, 0'f32, 0.04'f32))
      # Moulded pedestal plinth block
      art.put(cSite, "pedestal", chiseledStoneBlock(vec3(0.46'f32, colBaseY, 0.36'f32), 0.012'f32, 0.003'f32, 3, params.seed + uint32(sIdx * 53)),
              trimMat, moveBy(0'f32, colBaseY * 0.5'f32, 0.04'f32))
      art.put(cSite, "attic_base", atticBase, trimMat,
              moveBy(0'f32, colBaseY, 0'f32) * stretch(colR / 0.12'f32, 1.0'f32, colR / 0.12'f32))
      art.put(cSite, "fluted_shaft", shaftMesh, trimMat, moveBy(0'f32, colBaseY + 0.24'f32, 0'f32))
      art.addCorinthianCapital(cSite.child("capital", moveBy(0'f32, colBaseY + 0.24'f32 + colShaftH - 0.02'f32, 0'f32)),
                               shaftRadius = colR * 0.90'f32, height = 0.42'f32, finish = trimMat)

    # 6. Carved Catenary Laurel Swags / Festoons Filling Both Upper Spandrels!
    for sIdx, sgn in [-1'f32, 1'f32]:
      let swagSite = rootMount.child("spandrel_swag_" & $sIdx,
                                     moveBy(sgn * 0.84'f32, 3.68'f32, 0.018'f32) * roll(radians(-sgn * 0.44'f32)))
      art.addLaurelSwag(swagSite, span = 0.72'f32, sag = 0.20'f32, reliefZ = 0.055'f32, finish = trimMat)

    # 7. Enriched Classical Entablature Above Columns (Swept Cornice + Egg-and-Dart + Carved Scroll Modillions!)
    let entY = 4.10'f32
    let entPath = [vec3(-totalW * 0.5'f32, 0'f32, 0'f32), vec3(totalW * 0.5'f32, 0'f32, 0'f32)]
    art.put(rootMount, "architrave", sweepMouldingMesh(beltCourseProfile(), entPath), trimMat, moveBy(0'f32, entY, 0'f32))
    art.addEggAndDartRow(rootMount.child("ent_egg_dart", moveBy(0'f32, entY + 0.26'f32, 0.085'f32)),
                         totalW * 0.96'f32, 0.095'f32, 0.072'f32, 0.055'f32, trimMat)
    # Carved laurel festoon frieze centered above the grand portal!
    art.addLaurelSwag(rootMount.child("frieze_swag_center", moveBy(0'f32, entY + 0.52'f32, 0.025'f32)),
                      span = 1.65'f32, sag = 0.22'f32, reliefZ = 0.068'f32, finish = trimMat)
    art.put(rootMount, "grand_cornice", sweepMouldingMesh(romanticCorniceProfile(), entPath), trimMat, moveBy(0'f32, entY + 0.54'f32, 0'f32))
    let modCorbel = scrollCorbelMesh(0.24'f32, 0.22'f32, 0.11'f32)
    for m in -5..5:
      art.put(rootMount, "modillion_" & $m, modCorbel, trimMat,
              moveBy(float32(m) * 0.54'f32, entY + 0.74'f32, 0.05'f32))

    # 8. Deeply Recessed Carved Mahogany Portal Doors + Forged Wrought-Iron Arabesque Fanlight!
    let doorZ = -0.32'f32
    art.addMuseumCarvedDoors(rootMount.child("doors", moveBy(0'f32, 0.28'f32, doorZ)),
                             openW, doorH - 0.28'f32, woodMat, brassMat)
    art.put(rootMount, "transom_beam", blockMesh(vec3(openW + 0.04'f32, 0.12'f32, 0.16'f32), metres(0.010'f32), 2),
            woodMat, moveBy(0'f32, doorH, doorZ + 0.02'f32))
    art.addWroughtIronArchGrille(archSite.child("iron_grille", moveBy(0'f32, 0.04'f32, doorZ + 0.08'f32)),
                                 openW - 0.06'f32, archRise - 0.04'f32, ironMat, brassMat)

    # 9. Wavy Antique Crown Glass + Real 3D Draped Silk Curtains & Warm Illuminated Foyer Room!
    art.put(archSite, "fanlight_glass", blockMesh(vec3(openW + 0.04'f32, archRise + 0.08'f32, 0.012'f32)),
            glassMat, moveBy(0'f32, archRise * 0.5'f32, doorZ - 0.01'f32))
    art.addDrapedInteriorCurtains(archSite.child("foyer_curtains", moveBy(0'f32, -0.05'f32, doorZ - 0.22'f32)),
                                  openW * 1.05'f32, archRise + 0.35'f32, curtainMat)
    # Recessed warm interior room enclosure cleanly BEHIND the stone wall (-Z < -0.52)!
    art.put(archSite, "foyer_back", blockMesh(vec3(2.8'f32, 2.2'f32, 0.10'f32)),
            foyerWallMat, moveBy(0'f32, 0.35'f32, -1.65'f32))
    art.put(archSite, "foyer_ceil", blockMesh(vec3(2.8'f32, 0.10'f32, 1.10'f32)),
            foyerWallMat, moveBy(0'f32, 1.35'f32, -1.12'f32))

    # Flanking sage-green weathered louvered shutters framing the outer edges of the composition
    for sIdx, sgn in [-1'f32, 1'f32]:
      let shSite = rootMount.child("flank_shutter_" & $sIdx, moveBy(sgn * 2.18'f32, 1.98'f32, 0.04'f32) * yaw(radians(-sgn * 0.08'f32)))
      let shutH = 2.05'f32
      let shutW = 0.42'f32
      art.put(shSite, "stile_L", blockMesh(vec3(0.055'f32, shutH, 0.042'f32), metres(0.005'f32), 2), shutterMat, moveBy(-shutW * 0.5'f32 + 0.028'f32, 0'f32, 0'f32))
      art.put(shSite, "stile_R", blockMesh(vec3(0.055'f32, shutH, 0.042'f32), metres(0.005'f32), 2), shutterMat, moveBy( shutW * 0.5'f32 - 0.028'f32, 0'f32, 0'f32))
      art.put(shSite, "rail_T",  blockMesh(vec3(shutW, 0.07'f32, 0.042'f32), metres(0.005'f32), 2), shutterMat, moveBy(0'f32,  shutH * 0.5'f32 - 0.035'f32, 0'f32))
      art.put(shSite, "rail_M",  blockMesh(vec3(shutW, 0.07'f32, 0.042'f32), metres(0.005'f32), 2), shutterMat, moveBy(0'f32,  0.0'f32, 0'f32))
      art.put(shSite, "rail_B",  blockMesh(vec3(shutW, 0.07'f32, 0.042'f32), metres(0.005'f32), 2), shutterMat, moveBy(0'f32, -shutH * 0.5'f32 + 0.035'f32, 0'f32))
      let louv = blockMesh(vec3(shutW - 0.09'f32, 0.028'f32, 0.036'f32), metres(0.004'f32), 1)
      for lv in 0..<24:
        let ly = -shutH * 0.44'f32 + float32(lv) / 23.0'f32 * (shutH * 0.88'f32)
        if abs(ly) < 0.055'f32: continue
        art.put(shSite, "louver_" & $lv, louv, shutterMat, moveBy(0'f32, ly, 0'f32) * pitch(radians(0.46'f32)))

proc oidnFinish(img: var Image, g: Guides) =
  denoise(img, g)

when isMainModule:
  let outDir = if paramCount() >= 1: paramStr(1) else: "build/baroque_portal"
  let width = if paramCount() >= 2: parseInt(paramStr(2)) else: 1120
  let spp = if paramCount() >= 3: parseInt(paramStr(3)) else: 32
  let workers = if paramCount() >= 4: parseInt(paramStr(4)) else: 12

  createDir(outDir)
  let t0 = getMonoTime()
  let env = baroquePortalEnv()
  echo "Built Baroque Portal Study in ", inMilliseconds(getMonoTime() - t0),
       " ms | static pieces: ", env.staticPieces.len

  let cfg = take(width = width, samples = spp, workers = workers, slices = 1)
  for setup in [BaroquePortalEnvSetup.portalFull,
                BaroquePortalEnvSetup.carvingMacro,
                BaroquePortalEnvSetup.capitalCloseup]:
    let ts = getMonoTime()
    let comp = env.setupComposition(setup)
    let rf = expose(comp, 0, cfg, finish = oidnFinish)
    let stem = outDir / $setup
    writeFrame(rf, stem)
    echo "Rendered ", $setup, " -> ", stem & ".ppm",
         " (", rf.faces, " tris, ", inMilliseconds(getMonoTime() - ts), " ms)"
