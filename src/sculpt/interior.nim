## Hyper-Realistic Interior, Architectural & Cafe Material Primitives (`sculpt/interior`).
## Pure compile-time `material` DSL shaders — zero external image textures:
## - Lived-in oiled American black walnut with micro-bevel plank joinery, knots, cup patina & micro-scratches
## - Hand-fired crazed emerald zellige ceramic tiles with imperfect hand-cut edges & proud/recessed tilt
## - Full-grain pebbled cognac booth leather + hand-rubbed stitched welt piping leather
## - Aged brushed architectural brass, forged blackened steel brackets & brushed silver
## - Hand-thrown speckled stoneware ceramics with throwing grooves, iron melt flecks & wet inner rim
## - Fine tiger-striped espresso crema & barista 4-tier feathered rosetta/tulip latte art
## - Shattering laminated feuilletage croissant pastry, dry flaky crumbs & hem-stitched slub linen
## - Printed vintage apothecary cotton labels, packed roasted coffee-bean jars, honed Calacatta marble,
##   chilled bistro glassware, amber bottles, incandescent opal globes, aged terracotta & veined pothos leaves.
## Note: Color/roughness-only noise lives in `surface:` so 4-tap `relief:` finite differences stay fast!
import std/math
import ./[api, surface, forms]

func fract(x: float32): float32 {.inline.} = x - floor(x)

# ---------------------------------------------------------------------------
# Architectural Wood, Marble, Zellige Tile, Leather & Metals
# ---------------------------------------------------------------------------
## Lived-in oiled American black walnut tabletop with irregular butcher-block planks,
## micro-bevel joinery grooves, subtle wood knots, saucer micro-scratches, faded café patina,
## open wood pores, and hand-rubbed satin tung-oil clearcoat.
material pub oiledWalnutWood:
  stationary
  base:
    albedo = vec3(0.145, 0.068, 0.032)
    roughness = 0.28
    metal = 0.0
    coat = 0.36
    coatRoughness = 0.14
  field:
    let p = local
    # Slightly organic plank coordinate so planks feel hand-milled & book-matched
    let zWarped = (p[2] + 1.0'f32) * 7.8'f32 + 0.14'f32 * sin(p[2] * 9.0'f32)
    let plankIdx = floor(zWarped)
    let plankPhase = fract(zWarped)
    let plankSeam = 1.0'f32 - smoothstep(0.006'f32, 0.024'f32, min(plankPhase, 1.0'f32 - plankPhase))
    let plankShift = sin(plankIdx * 17.3'f32 + 2.1'f32) * 0.5'f32 + 0.5'f32
    # Subtle wood knot deflection on one plank for genuine timber authenticity
    let kx = p[0] - 0.14'f32
    let kz = p[2] + 0.06'f32
    let knotDist = sqrt(kx * kx * 0.55'f32 + kz * kz * 2.4'f32)
    let knotPull = exp(-knotDist * 18.0'f32) * 3.8'f32
    let warp = fbm3(vec3(p[0] * 2.4'f32 + plankShift * 3.1'f32, p[1] * 4.0'f32, p[2] * 6.8'f32), 2, seed = 41'u32)
    let ringCoord = (p[2] * 28.0'f32 + p[1] * 18.0'f32) + 4.8'f32 * warp + knotPull + plankShift * 7.0'f32
    let ring = sin(ringCoord + 0.38'f32 * sin(ringCoord * 2.0'f32)) * 0.5'f32 + 0.5'f32
    let latewood = ring * ring
    let pores = smoothstep(0.56'f32, 0.89'f32, valueNoise3(vec3(p[0] * 19.0'f32, p[1] * 42.0'f32, p[2] * 260.0'f32), seed = 97'u32) * 0.5'f32 + 0.5'f32)
    let fineFiber = valueNoise3(vec3(p[0] * 46.0'f32, p[1] * 60.0'f32, p[2] * 410.0'f32), seed = 157'u32)
  surface:
    let patina = fbm3(world * 3.6'f32, 2, seed = 223'u32) * 0.5'f32 + 0.5'f32
    # Subtle lived-in tabletop micro-scratches from sliding ceramic saucers & spoons!
    let sc1 = ridged3(vec3(p[0] * 38.0'f32 + p[2] * 24.0'f32, 0.5'f32, p[2] * 7.0'f32 - p[0] * 11.0'f32), 2, seed = 331'u32)
    let microScratch = smoothstep(0.88'f32, 0.97'f32, sc1) * smoothstep(0.45'f32, 0.78'f32, patina)
    # Faint historical coffee-cup water-ring ghost near right-center of tabletop (ultra-subtle lived-in realism!)
    let rx = p[0] - 0.06'f32
    let rz = p[2] + 0.04'f32
    let ringR = sqrt(rx * rx + rz * rz)
    let cupGhost = (1.0'f32 - smoothstep(0.002'f32, 0.0055'f32, abs(ringR - 0.044'f32))) * smoothstep(0.35'f32, 0.75'f32, patina) * 0.28'f32
    # Medullary ray fleck sheen across quarter-sawn walnut
    let rayFleck = smoothstep(0.76'f32, 0.94'f32, valueNoise3(vec3(p[0] * 95.0'f32, p[1] * 20.0'f32, p[2] * 22.0'f32), seed = 409'u32) * 0.5'f32 + 0.5'f32)
    let knotCore = exp(-knotDist * 42.0'f32)
    let sapWood = vec3(0.228, 0.114, 0.052)
    let heartWood = vec3(0.068, 0.029, 0.013)
    let deepGrain = vec3(0.022, 0.009, 0.004)
    var col = lerp(heartWood, sapWood, (0.34'f32 + 0.66'f32 * latewood) * (0.80'f32 + 0.36'f32 * plankShift))
    col = lerp(col, deepGrain, clamp(pores * 0.56'f32 + plankSeam * 0.72'f32 + knotCore * 0.75'f32, 0.0'f32, 0.95'f32))
    col = col * (0.90'f32 + 0.15'f32 * fineFiber + 0.08'f32 * rayFleck)
    # Pale micro-scratches & faint dried water-ring
    col = lerp(col, vec3(0.26, 0.15, 0.085), microScratch * 0.26'f32 + cupGhost * 0.18'f32)
    albedo = col
    roughness = clamp(0.18'f32 + 0.14'f32 * (1.0'f32 - latewood) + 0.18'f32 * pores + 0.09'f32 * (patina - 0.5'f32) + 0.24'f32 * microScratch + 0.18'f32 * cupGhost, 0.14'f32, 0.68'f32)
    coat = clamp(0.42'f32 * (1.0'f32 - pores * 0.65'f32 - plankSeam * 0.85'f32 - microScratch * 0.75'f32 - cupGhost * 0.55'f32), 0.03'f32, 0.48'f32)
    coatRoughness = clamp(0.10'f32 + 0.12'f32 * patina + 0.14'f32 * pores + 0.20'f32 * microScratch, 0.07'f32, 0.40'f32)
  relief(eps = 0.00055'f32):
    -0.00040'f32 * pores - 0.00062'f32 * plankSeam + 0.00015'f32 * latewood + 0.00008'f32 * (fineFiber - 0.5'f32)

## Deeper smoked architectural walnut for window sash mullions, shelf framing, and bullnose booth crown.
material pub darkWalnutTrim:
  stationary
  base:
    albedo = vec3(0.056, 0.024, 0.011)
    roughness = 0.40
    metal = 0.0
    coat = 0.24
    coatRoughness = 0.22
  field:
    let p = world
    let warp = valueNoise3(p * 3.8'f32, seed = 67'u32)
    let grain = sin((p[0] * 38.0'f32 + p[2] * 38.0'f32 + p[1] * 8.0'f32) + 3.4'f32 * warp) * 0.5'f32 + 0.5'f32
  surface:
    let pores = valueNoise3(vec3(world[0] * 145.0'f32, world[1] * 24.0'f32, world[2] * 145.0'f32), seed = 131'u32) * 0.5'f32 + 0.5'f32
    let edgeRub = fbm3(world * 5.2'f32, 2, seed = 173'u32) * 0.5'f32 + 0.5'f32
    albedo = lerp(vec3(0.026, 0.011, 0.005), vec3(0.092, 0.040, 0.018), grain * 0.70'f32 + 0.22'f32 * pores + 0.08'f32 * edgeRub)
    roughness = clamp(0.32'f32 + 0.20'f32 * (1.0'f32 - grain) + 0.08'f32 * (edgeRub - 0.5'f32), 0.24'f32, 0.62'f32)
  relief(eps = 0.0008'f32):
    0.00024'f32 * grain

## Honed warm Calacatta café espresso-bar marble countertop with organic grey-gold mineral veins.
material pub honedMarbleBar:
  stationary
  base:
    albedo = vec3(0.76, 0.74, 0.70)
    roughness = 0.24
    metal = 0.0
    coat = 0.34
    coatRoughness = 0.16
  field:
    let p = world
    let drift = fbm3(p * 3.2'f32, 2, seed = 503'u32)
    let vein = ridged3(vec3(p[0] * 2.4'f32 + drift * 1.4'f32, p[1] * 2.0'f32, p[2] * 2.8'f32 + drift * 1.2'f32), 2, seed = 547'u32)
  surface:
    let fineVein = smoothstep(0.74'f32, 0.94'f32, vein)
    let cloud = fbm3(world * 6.5'f32, 2, seed = 577'u32) * 0.5'f32 + 0.5'f32
    let creamStone = vec3(0.80, 0.78, 0.73)
    let warmGrey = vec3(0.46, 0.45, 0.42)
    let goldVein = vec3(0.54, 0.44, 0.29)
    var col = lerp(creamStone, warmGrey, cloud * 0.22'f32 + fineVein * 0.58'f32)
    col = lerp(col, goldVein, smoothstep(0.86'f32, 0.96'f32, vein) * 0.45'f32)
    albedo = col
    roughness = clamp(0.20'f32 + 0.14'f32 * fineVein + 0.06'f32 * cloud, 0.16'f32, 0.42'f32)
  relief(eps = 0.0007'f32):
    -0.00018'f32 * smoothstep(0.78'f32, 0.95'f32, vein)

## Handmade kiln-fired Moroccan emerald zellige glazed ceramic tile wall:
## staggered brick-bond tiles with imperfect hand-cut edges, proud/recessed per-tile thickness,
## hairline kiln crazing crackle, recessed gritty sanded mortar, and hand-set normal tilt!
material pub zelligeTileWall:
  base:
    albedo = vec3(0.016, 0.062, 0.054)
    roughness = 0.14
    metal = 0.0
    coat = 0.90
    coatRoughness = 0.075
  field:
    # Subtle organic hand-cut edge wobble so tile boundaries look chiseled, never laser-printed!
    let wobble = valueNoise3(world * 34.0'f32, seed = 251'u32) * 0.0014'f32
    let uCoord = (world[0] + world[2] + wobble) / 0.145'f32
    let vCoord = (world[1] + wobble * 0.8'f32) / 0.068'f32
    let rowIdx = floor(vCoord)
    let stagger = (rowIdx - 2.0'f32 * floor(rowIdx * 0.5'f32)) * 0.5'f32
    let colIdx = floor(uCoord + stagger)
    let fu = fract(uCoord + stagger)
    let fv = fract(vCoord)
    let edgeU = min(fu, 1.0'f32 - fu)
    let edgeV = min(fv, 1.0'f32 - fv)
    let grout = 1.0'f32 - smoothstep(0.018'f32, 0.044'f32, edgeU) * smoothstep(0.032'f32, 0.074'f32, edgeV)
    let h2 = fract(sin(colIdx * 269.5'f32 + rowIdx * 183.3'f32) * 28461.1234'f32)
    let h3 = fract(sin(colIdx * 419.2'f32 + rowIdx * 97.1'f32) * 19384.5123'f32)
  surface:
    let h1 = fract(sin(colIdx * 127.1'f32 + rowIdx * 311.7'f32) * 43758.5453'f32)
    let glazePool = smoothstep(0.07'f32, 0.34'f32, min(edgeU, edgeV * 0.6'f32))
    # Authentic kiln crazing micro-crackle + faint hand-chipped terracotta clay peek on rare tile corners!
    let craze = smoothstep(0.84'f32, 0.96'f32, ridged3(world * 52.0'f32, 2, seed = 373'u32))
    let cornerChip = smoothstep(0.78'f32, 0.96'f32, h3) * (1.0'f32 - smoothstep(0.02'f32, 0.09'f32, edgeU + edgeV * 0.65'f32))
    let deepBottle = vec3(0.007, 0.035, 0.034)
    let richEmerald = vec3(0.017, 0.076, 0.060)
    let warmJade = vec3(0.034, 0.098, 0.068)
    let clayChip = vec3(0.24, 0.14, 0.085)
    var tileCol = lerp(deepBottle, richEmerald, h1)
    tileCol = lerp(tileCol, warmJade, h2 * 0.44'f32)
    tileCol = tileCol * (1.18'f32 - 0.25'f32 * glazePool) * (1.0'f32 - 0.16'f32 * craze)
    tileCol = lerp(tileCol, clayChip, cornerChip * 0.65'f32)
    let mortarGrit = valueNoise3(world * 260.0'f32, seed = 389'u32) * 0.5'f32 + 0.5'f32
    let mortarCol = vec3(0.105, 0.102, 0.096) * (0.78'f32 + 0.36'f32 * mortarGrit)
    albedo = lerp(tileCol, mortarCol, grout)
    roughness = lerp(0.11'f32 + 0.08'f32 * h3 + 0.28'f32 * cornerChip, 0.90'f32, grout)
    coat = lerp(0.90'f32 * (1.0'f32 - cornerChip * 0.85'f32), 0.0'f32, grout)
    coatRoughness = clamp(0.065'f32 + 0.065'f32 * h2 + 0.05'f32 * craze, 0.055'f32, 0.16'f32)
  relief(eps = 0.0008'f32):
    let tileDepth = (h3 - 0.5'f32) * 0.0011'f32 # Some handmade tiles sit slightly proud of neighbors!
    let tiltPlane = (fu - 0.5'f32) * (h2 - 0.5'f32) * 0.0054'f32 + (fv - 0.5'f32) * (h3 - 0.5'f32) * 0.0036'f32
    let handRipple = valueNoise3(world * 24.0'f32, seed = 317'u32) * 0.00078'f32
    let pillow = sin(fu * float32(PI)) * sin(fv * float32(PI))
    lerp(tileDepth + tiltPlane + handRipple + 0.00105'f32 * pillow, -0.0030'f32, grout)

## Full-grain pebbled cognac-chestnut cafe booth leather with Voronoi hide grain,
## supple tension fold creases, burnished sit-wear patina, and deep shadow seams.
material pub cognacBoothLeather:
  base:
    albedo = vec3(0.135, 0.044, 0.020)
    roughness = 0.44
    metal = 0.0
    coat = 0.18
    coatRoughness = 0.28
    sheen = 0.14
  field:
    let grainBump = valueNoise3(world * 410.0'f32, seed = 89'u32) * 0.5'f32 + 0.5'f32
    let crease = ridged3(vec3(world[0] * 14.0'f32, world[1] * 8.5'f32, world[2] * 14.0'f32), 2, seed = 163'u32)
    let microFold = valueNoise3(vec3(world[0] * 48.0'f32, world[1] * 16.0'f32, world[2] * 48.0'f32), seed = 229'u32) * 0.5'f32 + 0.5'f32
  surface:
    let pebble = voronoi3(world * 440.0'f32, 0.86'f32, seed = 89'u32)
    let grainDome = saturate(1.0'f32 - pebble.dist * 1.25'f32)
    let wear = fbm3(world * 3.8'f32, 2, seed = 239'u32) * 0.5'f32 + 0.5'f32
    let scuff = smoothstep(0.84'f32, 0.96'f32, ridged3(world * 26.0'f32, 2, seed = 293'u32))
    let faceFwd = abs(normal[2]) + abs(normal[0]) * 0.25'f32
    let bolsterCrown = smoothstep(0.32'f32, 0.90'f32, faceFwd)
    let deepOxblood = vec3(0.046, 0.013, 0.007)
    let richCognac = vec3(0.155, 0.052, 0.021)
    let wornAmber = vec3(0.245, 0.098, 0.040)
    var hide = lerp(deepOxblood, richCognac, 0.32'f32 + 0.68'f32 * bolsterCrown)
    hide = lerp(hide, wornAmber, smoothstep(0.42'f32, 0.86'f32, wear) * bolsterCrown * 0.52'f32)
    hide = lerp(hide, vec3(0.28, 0.125, 0.055), scuff * bolsterCrown * 0.22'f32)
    albedo = hide * (0.78'f32 + 0.28'f32 * grainDome) * (0.88'f32 + 0.16'f32 * crease)
    roughness = clamp(lerp(0.58'f32, 0.32'f32, wear * bolsterCrown) + 0.13'f32 * (1.0'f32 - grainDome) + 0.14'f32 * scuff, 0.25'f32, 0.74'f32)
    coat = lerp(0.08'f32, 0.28'f32, bolsterCrown * wear * (1.0'f32 - scuff * 0.6'f32))
  relief(eps = 0.00052'f32):
    0.00038'f32 * grainBump - 0.00032'f32 * smoothstep(0.66'f32, 0.94'f32, crease) + 0.00016'f32 * (microFold - 0.5'f32)

## Dark hand-rubbed saddle-stitched leather welt piping cord tucked between booth bolster cushions!
material pub leatherPiping:
  stationary
  base:
    albedo = vec3(0.068, 0.022, 0.010)
    roughness = 0.34
    metal = 0.0
    coat = 0.32
    coatRoughness = 0.20
  field:
    let stitch = sin(world[1] * 420.0'f32) * 0.5'f32 + 0.5'f32
  surface:
    let grain = valueNoise3(world * 380.0'f32, seed = 113'u32) * 0.5'f32 + 0.5'f32
    albedo = lerp(vec3(0.048, 0.015, 0.007), vec3(0.115, 0.040, 0.018), grain * 0.75'f32 + 0.25'f32 * stitch)
    roughness = clamp(0.28'f32 + 0.16'f32 * (1.0'f32 - grain), 0.22'f32, 0.50'f32)
  relief(eps = 0.0004'f32):
    0.00018'f32 * stitch

## Aged brushed cafe brass (table bistro rim, rivets, pendant sockets, espresso fittings, shelf inlays).
material pub agedCafeBrass:
  stationary
  base:
    albedo = vec3(0.74, 0.49, 0.18)
    roughness = 0.24
    metal = 0.96
  field:
    let brush = valueNoise3(vec3(world[0] * 190.0'f32, world[1] * 26.0'f32, world[2] * 190.0'f32), seed = 101'u32) * 0.5'f32 + 0.5'f32
  surface:
    let patina = fbm3(world * 12.0'f32, 2, seed = 193'u32) * 0.5'f32 + 0.5'f32
    let tarnish = smoothstep(0.54'f32, 0.88'f32, patina)
    let brightBrass = vec3(0.84, 0.58, 0.22)
    let agedBronze = vec3(0.30, 0.18, 0.068)
    albedo = lerp(brightBrass, agedBronze, tarnish * 0.58'f32) * (0.91'f32 + 0.15'f32 * brush)
    roughness = clamp(0.17'f32 + 0.20'f32 * tarnish + 0.08'f32 * (1.0'f32 - brush), 0.13'f32, 0.50'f32)
  relief(eps = 0.0004'f32):
    0.00010'f32 * (brush - 0.5'f32)

## Forged blackened architectural steel for shelf brackets, hex mounting hardware & espresso chassis trim!
material pub forgedSteelBracket:
  stationary
  base:
    albedo = vec3(0.055, 0.054, 0.052)
    roughness = 0.46
    metal = 0.88
  field:
    let hammer = valueNoise3(world * 140.0'f32, seed = 311'u32) * 0.5'f32 + 0.5'f32
  surface:
    let scale = fbm3(world * 24.0'f32, 2, seed = 349'u32) * 0.5'f32 + 0.5'f32
    albedo = lerp(vec3(0.032, 0.032, 0.034), vec3(0.11, 0.105, 0.098), scale * 0.65'f32 + 0.35'f32 * hammer)
    roughness = clamp(0.36'f32 + 0.22'f32 * (1.0'f32 - scale), 0.28'f32, 0.66'f32)
  relief(eps = 0.0005'f32):
    0.00024'f32 * hammer

## Brushed cafe stainless steel / silver (demitasse spoons, gooseneck kettles, espresso machine groupheads).
material pub brushedSilver:
  stationary
  base:
    albedo = vec3(0.82, 0.83, 0.84)
    roughness = 0.15
    metal = 0.98
  surface:
    let brush = valueNoise3(vec3(world[0] * 260.0'f32, world[1] * 52.0'f32, world[2] * 260.0'f32), seed = 211'u32) * 0.5'f32 + 0.5'f32
    let smudge = fbm3(world * 16.0'f32, 2, seed = 281'u32) * 0.5'f32 + 0.5'f32
    albedo = vec3(0.81, 0.82, 0.84) * (0.94'f32 + 0.09'f32 * brush)
    roughness = clamp(0.10'f32 + 0.11'f32 * smudge + 0.06'f32 * (1.0'f32 - brush), 0.07'f32, 0.30'f32)

# ---------------------------------------------------------------------------
# Hand-Thrown Stoneware Ceramics, Espresso Crema & Barista Tulip Latte Art
# ---------------------------------------------------------------------------
## Hand-thrown speckled warm ivory stoneware (saucers, plates, cream mug, sugar bowl)
## with uneven potter's wheel grooves, kiln iron melt speckles, raw buff clay foot-ring, and glossy glaze.
material pub creamStoneware:
  stationary
  base:
    albedo = vec3(0.76, 0.71, 0.62)
    roughness = 0.22
    metal = 0.0
    coat = 0.84
    coatRoughness = 0.045
  field:
    let p = local
    let throwRing = sin(p[1] * 1420.0'f32 + valueNoise3(p * 30.0'f32, seed = 13'u32) * 2.1'f32) * 0.5'f32 + 0.5'f32
    let glazeVar = valueNoise3(p * 34.0'f32, seed = 59'u32) * 0.5'f32 + 0.5'f32
  surface:
    let speckCell = voronoi3(p * 370.0'f32, 0.88'f32, seed = 107'u32)
    let ironCore = smoothstep(0.84'f32, 0.94'f32, speckCell.cellId) * (1.0'f32 - smoothstep(0.16'f32, 0.36'f32, speckCell.dist))
    let ironHalo = smoothstep(0.84'f32, 0.94'f32, speckCell.cellId) * (1.0'f32 - smoothstep(0.32'f32, 0.58'f32, speckCell.dist))
    let rawFoot = 1.0'f32 - smoothstep(0.004'f32, 0.011'f32, p[1])
    let rimBreak = smoothstep(0.069'f32, 0.074'f32, p[1])
    let glaze = lerp(vec3(0.67, 0.61, 0.52), vec3(0.83, 0.78, 0.69), glazeVar * 0.65'f32 + 0.35'f32 * throwRing)
    let toastedClay = vec3(0.42, 0.28, 0.17)
    var col = lerp(glaze, toastedClay, max(rawFoot * 0.88'f32, rimBreak * 0.48'f32))
    col = lerp(col, vec3(0.46, 0.35, 0.24), ironHalo * 0.32'f32)
    col = lerp(col, vec3(0.088, 0.058, 0.036), ironCore * 0.82'f32)
    albedo = col
    roughness = lerp(0.17'f32 + 0.11'f32 * (1.0'f32 - glazeVar), 0.78'f32, rawFoot)
    coat = lerp(0.86'f32, 0.04'f32, rawFoot)
    coatRoughness = clamp(0.038'f32 + 0.03'f32 * (1.0'f32 - glazeVar), 0.03'f32, 0.12'f32)
  relief(eps = 0.00035'f32):
    0.00022'f32 * throwRing + 0.00010'f32 * (glazeVar - 0.5'f32)

## Hand-thrown deep sea-teal stoneware glaze (center hero mug) with reactive bronze kiln-rim break & iron flecks!
material pub tealStoneware:
  stationary
  base:
    albedo = vec3(0.048, 0.175, 0.168)
    roughness = 0.18
    metal = 0.0
    coat = 0.88
    coatRoughness = 0.042
  field:
    let p = local
    let throwRing = sin(p[1] * 1450.0'f32 + valueNoise3(p * 32.0'f32, seed = 29'u32) * 2.1'f32) * 0.5'f32 + 0.5'f32
    let drip = valueNoise3(vec3(p[0] * 38.0'f32, p[1] * 14.0'f32, p[2] * 38.0'f32), seed = 73'u32) * 0.5'f32 + 0.5'f32
  surface:
    let speckCell = voronoi3(p * 340.0'f32, 0.88'f32, seed = 149'u32)
    let ironSpeck = smoothstep(0.86'f32, 0.95'f32, speckCell.cellId) * (1.0'f32 - smoothstep(0.18'f32, 0.42'f32, speckCell.dist))
    let rawFoot = 1.0'f32 - smoothstep(0.004'f32, 0.011'f32, p[1])
    let rimBreak = smoothstep(0.068'f32, 0.074'f32, p[1])
    let deepTeal = vec3(0.020, 0.092, 0.096)
    let seaGlaze = vec3(0.074, 0.248, 0.230)
    let reactiveRim = vec3(0.34, 0.22, 0.12)
    var col = lerp(deepTeal, seaGlaze, drip * 0.68'f32 + 0.32'f32 * throwRing)
    col = lerp(col, reactiveRim, max(rimBreak * 0.74'f32, rawFoot * 0.90'f32))
    col = lerp(col, vec3(0.042, 0.030, 0.020), ironSpeck * 0.74'f32)
    albedo = col
    roughness = lerp(0.14'f32 + 0.10'f32 * (1.0'f32 - drip), 0.78'f32, rawFoot)
    coat = lerp(0.90'f32, 0.04'f32, rawFoot)
  relief(eps = 0.00035'f32):
    0.00024'f32 * throwRing + 0.00014'f32 * (drip - 0.5'f32)

## Hand-thrown warm terracotta / sienna ochre stoneware glaze (right mug) with speckled reactive glaze!
material pub terracottaStoneware:
  stationary
  base:
    albedo = vec3(0.46, 0.21, 0.098)
    roughness = 0.22
    metal = 0.0
    coat = 0.82
    coatRoughness = 0.052
  field:
    let p = local
    let throwRing = sin(p[1] * 1360.0'f32 + valueNoise3(p * 28.0'f32, seed = 43'u32) * 2.0'f32) * 0.5'f32 + 0.5'f32
    let drip = valueNoise3(vec3(p[0] * 34.0'f32, p[1] * 14.0'f32, p[2] * 34.0'f32), seed = 83'u32) * 0.5'f32 + 0.5'f32
  surface:
    let speckCell = voronoi3(p * 350.0'f32, 0.88'f32, seed = 179'u32)
    let ironSpeck = smoothstep(0.84'f32, 0.94'f32, speckCell.cellId) * (1.0'f32 - smoothstep(0.18'f32, 0.42'f32, speckCell.dist))
    let rawFoot = 1.0'f32 - smoothstep(0.004'f32, 0.011'f32, p[1])
    let rimBreak = smoothstep(0.068'f32, 0.074'f32, p[1])
    let burntSienna = vec3(0.28, 0.115, 0.052)
    let warmOchre = vec3(0.56, 0.285, 0.135)
    let toastedRim = vec3(0.24, 0.14, 0.078)
    var col = lerp(burntSienna, warmOchre, drip * 0.66'f32 + 0.34'f32 * throwRing)
    col = lerp(col, toastedRim, max(rimBreak * 0.60'f32, rawFoot * 0.88'f32))
    col = lerp(col, vec3(0.06, 0.035, 0.022), ironSpeck * 0.78'f32)
    albedo = col
    roughness = lerp(0.18'f32 + 0.12'f32 * (1.0'f32 - drip), 0.78'f32, rawFoot)
    coat = lerp(0.84'f32, 0.04'f32, rawFoot)
  relief(eps = 0.00035'f32):
    0.00024'f32 * throwRing + 0.00012'f32 * (drip - 0.5'f32)

## Fine tiger-striped Italian double-espresso crema with delicate hazelnut mottling,
## golden coffee-oil droplets, pinpoint microfoam bubbles & wet meniscus sheen!
material pub espressoCrema:
  stationary
  base:
    albedo = vec3(0.16, 0.068, 0.024)
    roughness = 0.14
    metal = 0.0
    coat = 0.84
    coatRoughness = 0.042
  field:
    let p = local
    let r = sqrt(p[0] * p[0] + p[2] * p[2]) / 0.042'f32
    let microPit = smoothstep(0.62'f32, 0.92'f32, valueNoise3(p * 780.0'f32, seed = 313'u32) * 0.5'f32 + 0.5'f32)
    let rimFoam = smoothstep(0.78'f32, 0.98'f32, r)
  surface:
    let ang = arctan2(p[2], p[0])
    # Finer, tighter organic barista tiger-flecking (NOT bold cow-spot blobs!)
    let swirl = fbm3(vec3(p[0] * 115.0'f32, 0.2'f32, p[2] * 115.0'f32), 3, seed = 211'u32)
    let fineFleck = fbm3(vec3(p[0] * 240.0'f32, 0.7'f32, p[2] * 240.0'f32), 2, seed = 257'u32) * 0.5'f32 + 0.5'f32
    let tiger = sin(r * 19.0'f32 + ang * 3.0'f32 + swirl * 6.8'f32) * 0.5'f32 + 0.5'f32
    let darkEspresso = vec3(0.042, 0.014, 0.005)
    let richMahogany = vec3(0.18, 0.068, 0.021)
    let hazelnutCrema = vec3(0.34, 0.165, 0.058)
    let paleGoldRim = vec3(0.50, 0.30, 0.13)
    var col = lerp(darkEspresso, richMahogany, smoothstep(0.18'f32, 0.62'f32, tiger * 0.65'f32 + fineFleck * 0.35'f32))
    col = lerp(col, hazelnutCrema, smoothstep(0.45'f32, 0.88'f32, fineFleck * 0.65'f32 + tiger * 0.35'f32))
    col = lerp(col, paleGoldRim, rimFoam * 0.68'f32)
    albedo = col * (0.88'f32 + 0.18'f32 * (1.0'f32 - microPit))
    roughness = clamp(0.10'f32 + 0.15'f32 * microPit + 0.12'f32 * rimFoam, 0.07'f32, 0.38'f32)
  relief(eps = 0.00028'f32):
    -0.00016'f32 * microPit + 0.00014'f32 * rimFoam

## Barista-poured feathered 4-tier winged rosetta & stacked tulip heart latte art
## with fine microfoam texture, crema edge bleed & rim bubble clusters!
material pub latteArt:
  stationary
  base:
    albedo = vec3(0.32, 0.16, 0.068)
    roughness = 0.18
    metal = 0.0
    coat = 0.78
    coatRoughness = 0.052
  field:
    let p = local
    let x = p[0] / 0.041'f32
    let z = p[2] / 0.041'f32
    let r = sqrt(x * x + z * z)
    let swirl = valueNoise3(vec3(x * 4.2'f32, 0.3'f32, z * 4.2'f32), seed = 263'u32)
    let wx = x + swirl * 0.038'f32
    let wz = z + swirl * 0.030'f32
    # Sweeping curved base wing with delicate feathered barista ripple
    let feather = 0.045'f32 * sin(abs(wx) * 24.0'f32)
    let c1z = (wz - 0.18'f32) + 0.62'f32 * wx * wx + feather
    let d1 = sqrt((wx * 0.64'f32) * (wx * 0.64'f32) + (c1z * 1.55'f32) * (c1z * 1.55'f32))
    let cup1 = (1.0'f32 - smoothstep(0.42'f32, 0.50'f32, d1)) * smoothstep(-0.06'f32, 0.05'f32, c1z + 0.22'f32)
    # Second nested winged tulip tier
    let c2z = (wz - 0.01'f32) + 0.55'f32 * wx * wx + feather * 0.6'f32
    let d2 = sqrt((wx * 0.80'f32) * (wx * 0.80'f32) + (c2z * 1.60'f32) * (c2z * 1.60'f32))
    let cup2 = (1.0'f32 - smoothstep(0.33'f32, 0.41'f32, d2)) * smoothstep(-0.05'f32, 0.04'f32, c2z + 0.17'f32)
    let sep1 = 1.0'f32 - smoothstep(0.025'f32, 0.085'f32, abs(c2z + 0.17'f32)) * (1.0'f32 - smoothstep(0.34'f32, 0.58'f32, abs(wx)))
    # Third upper nested tulip tier
    let c3z = (wz + 0.15'f32) + 0.48'f32 * wx * wx
    let d3 = sqrt((wx * 0.98'f32) * (wx * 0.98'f32) + (c3z * 1.65'f32) * (c3z * 1.65'f32))
    let cup3 = (1.0'f32 - smoothstep(0.25'f32, 0.32'f32, d3)) * smoothstep(-0.04'f32, 0.04'f32, c3z + 0.13'f32)
    let sep2 = 1.0'f32 - smoothstep(0.022'f32, 0.072'f32, abs(c3z + 0.13'f32)) * (1.0'f32 - smoothstep(0.24'f32, 0.42'f32, abs(wx)))
    # Top plump poured milk heart crown
    let hx = wx * 1.18'f32
    let hz = (wz + 0.36'f32) * 1.30'f32
    let heartDist = sqrt(hx * hx + pow(hz - 0.36'f32 * sqrt(abs(hx) + 0.001'f32), 2'f32))
    let topHeart = 1.0'f32 - smoothstep(0.19'f32, 0.26'f32, heartDist)
    # Crisp barista pull-through cut line tapering down the center
    let pullCut = (1.0'f32 - smoothstep(0.015'f32, 0.042'f32, abs(wx))) * smoothstep(-0.36'f32, 0.52'f32, wz)
    let rawTulip = max(max(max(cup1 * sep1, cup2 * sep2), cup3), topHeart)
    let milkMask = clamp(rawTulip * smoothstep(0.88'f32, 0.65'f32, r) * (1.0'f32 - 0.56'f32 * pullCut), 0.0'f32, 1.0'f32)
    let microFoam = valueNoise3(p * 740.0'f32, seed = 419'u32) * 0.5'f32 + 0.5'f32
  surface:
    let ang = arctan2(z, x)
    let rimCrema = smoothstep(0.76'f32, 0.98'f32, r)
    let tiger = sin(r * 14.0'f32 + ang * 2.0'f32 + swirl * 4.5'f32) * 0.5'f32 + 0.5'f32
    let cremaDark = vec3(0.095, 0.036, 0.011)
    let cremaGold = vec3(0.30, 0.145, 0.052)
    let crema = lerp(cremaDark, cremaGold, tiger * 0.62'f32 + 0.38'f32 * (1.0'f32 - rimCrema))
    let steamedMilk = vec3(0.92, 0.87, 0.77) * (0.94'f32 + 0.10'f32 * microFoam)
    # Warm golden espresso halo where steamed milk meets crema
    let edgeBlend = milkMask * (1.0'f32 - milkMask) * 4.0'f32
    var col = lerp(crema, steamedMilk, smoothstep(0.12'f32, 0.88'f32, milkMask) * 0.95'f32)
    col = lerp(col, vec3(0.48, 0.28, 0.12), edgeBlend * 0.22'f32)
    albedo = col
    roughness = clamp(lerp(0.13'f32, 0.25'f32, milkMask) + 0.08'f32 * (1.0'f32 - microFoam), 0.09'f32, 0.40'f32)
    coat = lerp(0.84'f32, 0.56'f32, milkMask)
  relief(eps = 0.00028'f32):
    0.00024'f32 * milkMask + 0.00010'f32 * microFoam

# ---------------------------------------------------------------------------
# Hero Props: Feuilletage Croissant, Hemmed Slub Linen, Apothecary Labels & Beans
# ---------------------------------------------------------------------------
## Shattering laminated French butter croissant (feuilletage): crisp paper-thin stacked pastry striations,
## deep chestnut-caramelized Maillard top ridges, blistered crust, and warm golden inner fold pockets!
material pub croissantPastry:
  stationary
  base:
    albedo = vec3(0.34, 0.15, 0.040)
    roughness = 0.70
    metal = 0.0
    coat = 0.06
    coatRoughness = 0.36
  field:
    let p = local
    # Fine razor-thin stacked feuilletage pastry laminations along crescent + torn blister ridges!
    let lamFine = sin(p[0] * 340.0'f32 + p[1] * 260.0'f32 + valueNoise3(p * 65.0'f32, seed = 521'u32) * 4.2'f32) * 0.5'f32 + 0.5'f32
    let flake = ridged3(p * 165.0'f32, 2, seed = 683'u32)
    let peel = valueNoise3(p * 390.0'f32, seed = 743'u32) * 0.5'f32 + 0.5'f32
  surface:
    let nUp = saturate(normal[1])
    let blister = voronoi3(p * 290.0'f32, 0.88'f32, seed = 607'u32)
    let heightBand = smoothstep(0.005'f32, 0.036'f32, p[1])
    let toast = smoothstep(0.14'f32, 0.86'f32, nUp * 0.40'f32 + heightBand * 0.40'f32 + flake * 0.24'f32 + (lamFine - 0.5'f32) * 0.18'f32)
    # Pale flaky inner crumb peeks out right inside shadowed fold seams!
    let innerButter = vec3(0.58, 0.38, 0.155)
    let bakedAmber = vec3(0.35, 0.145, 0.034)
    let deepMahogany = vec3(0.135, 0.042, 0.009)
    let flakyEdge = smoothstep(0.76'f32, 0.94'f32, flake) * (1.0'f32 - heightBand * 0.35'f32)
    var col = lerp(innerButter, bakedAmber, smoothstep(0.06'f32, 0.54'f32, toast))
    col = lerp(col, deepMahogany, smoothstep(0.52'f32, 0.92'f32, toast * (0.74'f32 + 0.44'f32 * flake)) * 0.82'f32)
    # Subtle pale-gold shattered flaky edge highlights!
    col = lerp(col, vec3(0.62, 0.42, 0.18), flakyEdge * 0.34'f32)
    albedo = col * (0.80'f32 + 0.30'f32 * (1.0'f32 - blister.dist) + 0.14'f32 * (peel - 0.5'f32))
    roughness = clamp(lerp(0.86'f32, 0.56'f32, toast) + 0.09'f32 * (1.0'f32 - peel), 0.52'f32, 0.92'f32)
    coat = lerp(0.0'f32, 0.11'f32, smoothstep(0.58'f32, 0.94'f32, toast))
    coatRoughness = 0.34'f32
  relief(eps = 0.00034'f32):
    0.0011'f32 * lamFine + 0.0013'f32 * flake + 0.00048'f32 * peel

## Dry matte shattered flaky croissant pastry crumbs scattered on stoneware plates & walnut table.
material pub pastryCrumb:
  stationary
  base:
    albedo = vec3(0.38, 0.18, 0.052)
    roughness = 0.88
    metal = 0.0
  surface:
    let n = valueNoise3(world * 420.0'f32, seed = 641'u32) * 0.5'f32 + 0.5'f32
    albedo = lerp(vec3(0.22, 0.088, 0.022), vec3(0.58, 0.36, 0.13), n)
    roughness = clamp(0.82'f32 + 0.14'f32 * n, 0.78'f32, 0.96'f32)

## Hand-loomed slubbed oatmeal linen café napkin with triple French bistro indigo pinstripe
## and subtle top-stitched hem border!
material pub wovenLinen:
  base:
    albedo = vec3(0.58, 0.52, 0.43)
    roughness = 0.88
    metal = 0.0
    sheen = 0.82
  field:
    let p = local
    let drift = valueNoise3(p * 36.0'f32, seed = 701'u32) * 1.6'f32
    let warp = sin(p[0] * 1650.0'f32 + drift) * 0.5'f32 + 0.5'f32
    let weft = sin(p[2] * 1650.0'f32 + drift) * 0.5'f32 + 0.5'f32
    let weave = warp * 0.5'f32 + weft * 0.5'f32
    # Subtle mitered hem stitch groove running 11mm inside outer napkin edges
    let nearEdgeX = abs(abs(p[0]) - 0.072'f32)
    let nearEdgeZ = abs(abs(p[2]) - 0.082'f32)
    let hemLine = (1.0'f32 - smoothstep(0.0008'f32, 0.0020'f32, min(nearEdgeX, nearEdgeZ))) *
                  (sin((p[0] + p[2]) * 1100.0'f32) * 0.5'f32 + 0.5'f32)
  surface:
    let slub = fbm3(vec3(p[0] * 95.0'f32, 0.3'f32, p[2] * 18.0'f32), 2, seed = 809'u32) * 0.5'f32 + 0.5'f32
    # Classic French bistro triple woven indigo stripe (1 main band + 2 fine pinstripes!)
    let sMain = 1.0'f32 - smoothstep(0.0045'f32, 0.0062'f32, abs(p[0] - 0.048'f32))
    let sThin1 = 1.0'f32 - smoothstep(0.0012'f32, 0.0022'f32, abs(p[0] - 0.038'f32))
    let sThin2 = 1.0'f32 - smoothstep(0.0012'f32, 0.0022'f32, abs(p[0] - 0.058'f32))
    let stripeMask = clamp(max(sMain, max(sThin1, sThin2)), 0.0'f32, 1.0'f32)
    var flax = lerp(vec3(0.46, 0.40, 0.32), vec3(0.66, 0.60, 0.51), weave * 0.62'f32 + 0.38'f32 * slub)
    flax = flax * (1.0'f32 - 0.18'f32 * hemLine)
    let bistroIndigo = vec3(0.075, 0.115, 0.145) * (0.85'f32 + 0.30'f32 * weave)
    albedo = lerp(flax, bistroIndigo, stripeMask * 0.86'f32)
    roughness = clamp(0.82'f32 + 0.14'f32 * (1.0'f32 - weave), 0.74'f32, 0.96'f32)
  relief(eps = 0.00028'f32):
    0.00034'f32 * weave - 0.00028'f32 * hemLine

## Vintage printed cotton-paper apothecary & coffee roastery label (double ink rule border,
## serif header typography bands, circular crest & aged cotton fiber deckle — zero blank beige stickers!).
material pub apothecaryLabel:
  stationary
  base:
    albedo = vec3(0.75, 0.69, 0.57)
    roughness = 0.86
    metal = 0.0
  field:
    let p = local
    let fiber = valueNoise3(p * 320.0'f32, seed = 617'u32) * 0.5'f32 + 0.5'f32
  surface:
    let ang = arctan2(p[0], p[2])
    let yNorm = p[1] / 0.162'f32 # 0..1 along label band height
    let frontMask = smoothstep(1.35'f32, 0.95'f32, abs(ang))
    # Ornamental double-line vintage espresso-ink frame around label perimeter
    let outerBorderY = 1.0'f32 - smoothstep(0.025'f32, 0.055'f32, min(yNorm, 1.0'f32 - yNorm))
    let innerBorderY = 1.0'f32 - smoothstep(0.015'f32, 0.032'f32, min(abs(yNorm - 0.11'f32), abs(yNorm - 0.89'f32)))
    let sideRule = (1.0'f32 - smoothstep(0.03'f32, 0.07'f32, abs(abs(ang) - 0.92'f32))) * smoothstep(0.06'f32, 0.12'f32, min(yNorm, 1.0'f32 - yNorm))
    # Bold vintage title glyph strokes + fine apothecary ingredient text rows
    let glyph1 = smoothstep(0.32'f32, 0.68'f32, sin(ang * 38.0'f32) * sin(ang * 13.0'f32 + 0.9'f32) * 0.5'f32 + 0.5'f32)
    let titleRow = (1.0'f32 - smoothstep(0.035'f32, 0.065'f32, abs(yNorm - 0.66'f32))) * frontMask * glyph1
    let glyph2 = smoothstep(0.36'f32, 0.72'f32, sin(ang * 58.0'f32 + 1.4'f32) * cos(ang * 21.0'f32) * 0.5'f32 + 0.5'f32)
    let subRow1 = (1.0'f32 - smoothstep(0.018'f32, 0.036'f32, abs(yNorm - 0.44'f32))) * frontMask * glyph2
    let subRow2 = (1.0'f32 - smoothstep(0.016'f32, 0.032'f32, abs(yNorm - 0.30'f32))) * frontMask * glyph1
    # Small circular vintage roastery crest seal at top center
    let crestR = sqrt((ang * 0.32'f32) * (ang * 0.32'f32) + (yNorm - 0.80'f32) * (yNorm - 0.80'f32))
    let crest = (1.0'f32 - smoothstep(0.028'f32, 0.048'f32, crestR)) * smoothstep(0.014'f32, 0.024'f32, crestR)
    let inkMask = clamp(max(max(outerBorderY * 0.65'f32, innerBorderY * 0.88'f32), max(sideRule * 0.88'f32, max(max(titleRow, subRow1 * 0.85'f32), max(subRow2 * 0.78'f32, crest)))), 0.0'f32, 1.0'f32)
    let agedPaper = lerp(vec3(0.68, 0.61, 0.48), vec3(0.80, 0.75, 0.64), fiber * 0.65'f32 + 0.35'f32 * smoothstep(0.0'f32, 0.25'f32, min(yNorm, 1.0'f32 - yNorm)))
    let sepiaInk = vec3(0.048, 0.032, 0.020)
    albedo = lerp(agedPaper, sepiaInk, inkMask * 0.92'f32)
    roughness = clamp(0.82'f32 + 0.12'f32 * (1.0'f32 - fiber), 0.76'f32, 0.94'f32)
  relief(eps = 0.0003'f32):
    0.00014'f32 * fiber

## Packed 3D roasted Arabica coffee-bean pile inside glass apothecary jars (oily French-roast beans
## with pale chaff center crease & deep inter-bean shadow crevices!).
material pub roastedCoffeeBeans:
  stationary
  base:
    albedo = vec3(0.036, 0.016, 0.008)
    roughness = 0.34
    metal = 0.0
    coat = 0.42
    coatRoughness = 0.18
  field:
    let p = local
    let bump = valueNoise3(p * 185.0'f32, seed = 733'u32) * 0.5'f32 + 0.5'f32
  surface:
    let beanCell = voronoi3(p * 115.0'f32, 0.85'f32, seed = 733'u32)
    let dome = saturate(1.0'f32 - beanCell.dist * 1.15'f32)
    let crease = 1.0'f32 - smoothstep(0.06'f32, 0.16'f32, abs(sin(beanCell.cellId * 19.0'f32 + p[0] * 140.0'f32)))
    let darkBean = vec3(0.018, 0.008, 0.004)
    let roastBean = vec3(0.068, 0.028, 0.012)
    let chaff = vec3(0.24, 0.15, 0.075)
    var col = lerp(darkBean, roastBean, dome * (0.65'f32 + 0.35'f32 * beanCell.cellId))
    col = lerp(col, chaff, crease * dome * 0.38'f32)
    albedo = col
    roughness = clamp(0.24'f32 + 0.32'f32 * (1.0'f32 - dome), 0.20'f32, 0.68'f32)
    coat = clamp(0.48'f32 * dome, 0.0'f32, 0.52'f32)
  relief(eps = 0.0004'f32):
    0.0014'f32 * bump

## Porous aged Mediterranean terracotta clay for the sunlit hanging window pothos planter!
material pub terracottaPlanter:
  stationary
  base:
    albedo = vec3(0.38, 0.155, 0.078)
    roughness = 0.84
    metal = 0.0
  field:
    let grit = valueNoise3(world * 190.0'f32, seed = 821'u32) * 0.5'f32 + 0.5'f32
  surface:
    let bloom = fbm3(world * 12.0'f32, 2, seed = 853'u32) * 0.5'f32 + 0.5'f32
    let saltEff = smoothstep(0.62'f32, 0.90'f32, bloom)
    var clay = lerp(vec3(0.28, 0.105, 0.050), vec3(0.46, 0.20, 0.105), grit * 0.55'f32 + 0.45'f32 * bloom)
    clay = lerp(clay, vec3(0.58, 0.50, 0.42), saltEff * 0.32'f32)
    albedo = clay
    roughness = clamp(0.78'f32 + 0.16'f32 * grit, 0.74'f32, 0.96'f32)
  relief(eps = 0.00045'f32):
    0.00032'f32 * grit

## Crystal-clear bistro water tumbler glass (IOR = 1.52) with pristine optical transmission!
material pub cafeGlass:
  stationary
  base:
    albedo = vec3(0.97, 0.99, 0.98)
    roughness = 0.012
    metal = 0.0
    refract = 1.0
    ior = 1.52
  surface:
    # Ultra-subtle chilled condensation sheen (kept below frosted-glass threshold so refraction stays crystal clear!)
    let chillBand = smoothstep(0.010'f32, 0.022'f32, local[1]) * (1.0'f32 - smoothstep(0.048'f32, 0.062'f32, local[1]))
    let mistMottle = valueNoise3(local * 180.0'f32, seed = 877'u32) * 0.5'f32 + 0.5'f32
    let fineCond = smoothstep(0.62'f32, 0.92'f32, mistMottle) * chillBand
    albedo = vec3(0.97, 0.99, 0.98)
    roughness = clamp(0.010'f32 + 0.024'f32 * fineCond, 0.008'f32, 0.042'f32)

## Warm backlit amber apothecary syrup / coffee-bean bottle glass (IOR = 1.52).
material pub amberBottleGlass:
  stationary
  base:
    albedo = vec3(0.76, 0.34, 0.08)
    roughness = 0.025
    metal = 0.0
    refract = 1.0
    ior = 1.52

## Crystal-clear drinking water inside bistro glassware (IOR = 1.333).
material pub cafeWater:
  stationary
  base:
    albedo = vec3(0.96, 0.99, 1.0)
    roughness = 0.008
    metal = 0.0
    refract = 1.0
    ior = 1.333

## Blown milk-glass cafe pendant globe with incandescent 2400K filament core gradient & Fresnel falloff!
material pub opalLampGlass:
  base:
    albedo = vec3(0.96, 0.84, 0.62)
    roughness = 0.22
    metal = 0.0
    coat = 0.65
    coatRoughness = 0.06
  surface:
    let belly = saturate(1.0'f32 - abs(local[1]) * 0.65'f32)
    let swirl = valueNoise3(local * 18.0'f32, seed = 863'u32) * 0.10'f32
    let coreGlow = vec3(8.6, 5.1, 2.0)
    let rimAmber = vec3(4.8, 2.1, 0.62)
    albedo = vec3(0.96, 0.86, 0.66)
    glow = lerp(rimAmber, coreGlow, pow(belly, 1.4'f32)) * (0.92'f32 + swirl)

## Recessed 2700K warm tungsten under-shelf LED strip (shader-emissive so NEE light count stays deterministic!).
material pub warmLedStrip:
  base:
    albedo = vec3(0.96, 0.72, 0.36)
    roughness = 0.55
    metal = 0.0
  surface:
    albedo = vec3(0.96, 0.72, 0.36)
    glow = vec3(5.6, 2.65, 0.82)

## Veined trailing cafe window pothos foliage with pale midrib, lateral veins, variegation & glossy wax cuticle!
material pub botanicalLeaf:
  stationary
  base:
    albedo = vec3(0.065, 0.145, 0.036)
    roughness = 0.30
    metal = 0.0
    coat = 0.48
    coatRoughness = 0.16
  field:
    let p = local
    let midrib = 1.0'f32 - smoothstep(0.0008'f32, 0.0024'f32, abs(p[0]))
    let lateralVein = pow(abs(sin(p[1] * 175.0'f32 + abs(p[0]) * 195.0'f32)), 3.0'f32)
    let vein = max(midrib * 0.85'f32, lateralVein * 0.55'f32)
  surface:
    let mottle = valueNoise3(world * 16.0'f32, seed = 911'u32) * 0.5'f32 + 0.5'f32
    let varieg = smoothstep(0.72'f32, 0.92'f32, valueNoise3(world * 34.0'f32, seed = 941'u32) * 0.5'f32 + 0.5'f32)
    let deepLeaf = vec3(0.028, 0.084, 0.020)
    let sunlitLeaf = vec3(0.145, 0.275, 0.052)
    let goldVarieg = vec3(0.32, 0.38, 0.11)
    var col = lerp(deepLeaf, sunlitLeaf, mottle * 0.68'f32 + 0.32'f32 * vein)
    col = lerp(col, goldVarieg, varieg * 0.38'f32)
    albedo = col
    roughness = clamp(0.26'f32 + 0.14'f32 * (1.0'f32 - vein), 0.18'f32, 0.46'f32)
  relief(eps = 0.0003'f32):
    0.00028'f32 * vein

## Per-hit finishes for wide, sparsely tessellated surfaces. Local coordinates
## are metres, so use a full-size mesh for the table instead of scaling a disc.
material pub wornWalnut:
  base:
    metal = 0
    coat = 0.32
  paired:
    let knot = exp(-88*abs(x-0.142)-150*abs(z+0.054))
    let bend = noise(6*x,3*y,16*z)*0.006 + 0.009*knot
    let across = z+bend
    let late = noise(9*x,31*y,135*across)
    let fibre = noise(33*x,55*y,540*across)*ease(0.003,0.0007,pixelSpan)
    let join = ease(0.999,1,cos(52*z+1.4))
    let tone = 0.86+0.30*late+0.22*fibre-0.37*join-0.38*knot
    let scuff = ease(0.48,0.90,noise(95*x,10*y,105*z))
    let radius = sqrt((x+0.122)*(x+0.122)+(z+0.056)*(z+0.056))
    let wear = ease(0.004,0.001,abs(radius-0.038))*(0.52+0.44*late)+0.32*scuff
    red = 0.149*tone+0.064*wear
    green = 0.065*tone+0.045*wear
    blue = 0.026*tone+0.025*wear
    roughness = 0.29+0.08*fibre+0.16*wear+0.19*join
    coat = 0.32-0.19*wear-0.11*join
    coatRoughness = 0.18+0.16*wear

material pub limewash:
  base:
    metal = 0
  paired:
    let spread = noise(4*worldX,5*worldY,4*worldZ)
    let stipple = noise(116*worldX,116*worldY,116*worldZ)
    let chalk = 0.86+0.11*spread+0.07*noise(25*worldX,24*worldY,25*worldZ)+0.05*stipple
    red = 0.58*chalk
    green = 0.428*chalk
    blue = 0.29*chalk
    roughness = 0.84+0.08*stipple

## A continuous wear pattern across a fixed bank of channel upholstery.
## UV controls the dark, protected folds at the edge of each cushion.
material pub rubbedHide:
  base:
    metal = 0
  paired:
    let crown = ease(0.025,0.29,min(u,1-u))
    let flakes = noise(470*worldX,470*worldY,470*worldZ)*ease(0.003,0.0008,pixelSpan)
    let grain = noise(110*worldX,70*worldY,110*worldZ)
    let crease = noise(36*worldX,17*worldY,36*worldZ)
    let patina = noise(6*worldX,7*worldY,6*worldZ)+0.34*crease
    let wear = ease(-0.32,0.76,patina)*crown
    let leather = (0.50+0.41*crown+0.26*wear)*(0.89+0.15*grain+0.13*flakes+0.14*crease)
    red = 0.136*leather+0.022*wear
    green = 0.041*leather+0.014*wear
    blue = 0.017*leather+0.006*wear
    roughness = 0.55-0.19*wear+0.08*grain+0.07*flakes
    coat = 0.09+0.13*wear
    coatRoughness = 0.32-0.09*wear+0.068*grain
