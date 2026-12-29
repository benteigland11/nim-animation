## Alpine Helipad & Mountain Backdrop (`examples/alpine_helipad/pad_world.nim`).
##
## Reusable, high-craft alpine mountain rescue helipad set built under the
## 6-Principle Craft Philosophy + Photorealistic Lighting Checklist:
## - Exact `PadFloorY = 0.0` touchdown datum (`PadRadius = 7.5 m`) so actors and
##   grounded rigs seat at `y = 0.0` with 0 mm hover.
## - Segmented octagonal concrete landing deck with real 12 mm recessed beveled
##   expansion joints over bituminous mastic, radial thruster scorch patina,
##   beveled structural steel curb rim, and cantilevered under-deck trusses
##   anchored into a sculpted granite cliff promontory.
## - Crisp 1.5 mm proud ICAO markings (calibrated muted safety yellow `#C49A28`,
##   warm off-white `"H"` `#B8B4A8`, perimeter hazard chevrons via `clippedDecalMesh`).
## - Functional helipad hardware: 8 flush tie-down padeyes (`layeredStack` +
##   `emitBoltRing`), 8 low-profile perimeter touchdown beacons (`opticalLensGlass`
##   + warm amber/red pulsing emitters), rear cliff-edge folding safety cable
##   stanchions, wind-animated 5-band ripstop windsock mast, and a detailed steel
##   comms/fire-control cabinet (`mech_kit`).
## - Multi-layer drainage-eroded alpine mountain massif (near cliff promontory,
##   mid-range glacial gorge ridges, far towering peaks, and side flanking ridges)
##   shaded with CPU/GPU-paired `dualSurface` slope/elevation rock-to-snow relief.
import std/[math, os, strutils, json]
import sculpt/[compose, mech_kit, preflight]
import ../../cg/modeling_drainage_incision_nim/src/drainage_incision_lib

const
  PadRadius* = 7.5'f32
  PadFloorY* = 0.0'f32
  ## Bolted alpine helipad crew safety grab-rail anchors (shared contract with pit-crew marshall):
  ## - `CrewRailPos`: stanchion centerline base on right-front deck apron (`r = 6.17 m > 5.4 m` rotor disc)
  ## - `CrewRailGrabPt`: exact center of the horizontal steel tubular grab rail bar (`y = 0.96 m`)
  ## - `CrewRailDir`: unit tangent along the 1.10 m horizontal grab bar parallel to the front-right edge
  CrewRailPos* = vec3(5.05'f32, 0.0'f32, 3.55'f32)
  CrewRailGrabPt* = vec3(5.05'f32, 0.96'f32, 3.55'f32)
  CrewRailDir* = vec3(-0.56'f32, 0.0'f32, 0.83'f32)

const
  PadConcreteApothem = 7.22'f32
  PadCurbOuterApothem = 7.56'f32
  PadDeckThickness = 0.58'f32
  JointHalfWidth = 0.006'f32      # 12 mm real recessed expansion joints
  JointCoord = 2.35'f32           # 3x3 concrete pour grid seams at +/-2.35 m
  SlabTopThickness = 0.024'f32
  MarkingBaseY = 0.0002'f32
  MarkingThick = 0.0015'f32       # 1.5 mm proud painted markings

# ---------------------------------------------------------------------------
# 1. Physically-Calibrated Dual-Surface Shaders (CPU + GPU Parity)
# ---------------------------------------------------------------------------

dualSurface helipadConcreteDual:
  let broad = noise(0.28 * worldX, 0.28 * worldY, 0.28 * worldZ) +
              0.45 * noise(0.95 * worldX, 0.95 * worldY, 0.95 * worldZ)
  let med = noise(4.2 * worldX, 4.2 * worldY, 4.2 * worldZ)
  let broom = noise(14.5 * worldX, 1.2, 52.0 * worldZ)
  let grit = noise(26.0 * worldX, 26.0 * worldY, 26.0 * worldZ) +
             0.55 * noise(78.0 * worldX, 78.0 * worldY, 78.0 * worldZ)
  let sparkle = ease(0.74, 0.96, noise(170.0 * worldX, 170.0 * worldY, 170.0 * worldZ))
  # Subtle pour-to-pour tonal shift across the 3x3 concrete expansion grid
  let cellX = floor((worldX + 2.35) / 4.70)
  let cellZ = floor((worldZ + 2.35) / 4.70)
  let slabTone = 0.95 + 0.085 * noise(cellX * 7.3 + 1.1, 0.5, cellZ * 9.1 - 2.3)
  # Radial thruster exhaust / oil scorch patina near touchdown center (0, 0)
  let rad = sqrt(worldX * worldX + worldZ * worldZ)
  let scorchNoise = noise(1.15 * worldX, 0.4, 1.15 * worldZ)
  let centerRing = (1.0 - ease(1.2, 4.3, rad + 0.45 * scorchNoise)) *
                   (0.55 + 0.45 * ease(-0.2, 0.65, scorchNoise))
  # Weathered turbine/hydraulic oil drips and dark damp stains near touchdown pad center
  let oilPatch = ease(0.20, 0.78, noise(1.9 * worldX + 2.1, 0.2, 1.9 * worldZ - 1.4)) *
                 (1.0 - ease(0.5, 3.6, rad))
  let oilDrip = ease(0.42, 0.88, noise(4.6 * worldX - 1.3, 0.5, 4.6 * worldZ + 2.7)) *
                (1.0 - ease(0.2, 2.4, rad))
  let oilSpot = clamp(oilPatch + 0.65 * oilDrip, 0.0, 1.0)
  # Worn dark helicopter skid-scuff streaks near the center "H" along primary & secondary landing axes
  let sx1 = worldX * 0.97 + worldZ * 0.24
  let sz1 = -worldX * 0.24 + worldZ * 0.97
  let track1 = (1.0 - ease(0.06, 0.24, abs(abs(sz1) - 1.18))) *
               (1.0 - ease(1.25, 2.35, abs(sx1))) *
               ease(-0.08, 0.68, noise(2.4 * sx1 + 1.1, 0.3, 19.0 * sz1) + 0.35 * grit)
  let sx2 = worldX * 0.88 - worldZ * 0.47
  let sz2 = worldX * 0.47 + worldZ * 0.88
  let track2 = (1.0 - ease(0.05, 0.18, abs(abs(sz2) - 1.12))) *
               (1.0 - ease(0.95, 1.85, abs(sx2))) *
               ease(0.05, 0.74, noise(3.2 * sx2 - 2.3, 0.7, 22.0 * sz2))
  let skidScuff = clamp(track1 * 0.78 + track2 * 0.42, 0.0, 1.0)
  # Crisp alpine frost/rime near outer cliff edge (strongest rear -Z and windward -X)
  let frostBias = ease(-0.5, -5.6, worldZ + 0.55 * worldX + 1.3 * broad)
  let edgeFrost = ease(5.2, 7.15, rad + 0.65 * broad) *
                  (0.28 + 0.72 * frostBias) *
                  ease(-0.18, 0.52, med + 0.35 * grit)
  let wear = ease(-0.35, 0.70, broad)
  let shade = slabTone * (0.83 + 0.17 * wear + 0.075 * med + 0.045 * broom + 0.095 * grit) *
              (1.0 - 0.22 * centerRing - 0.18 * oilSpot - 0.24 * skidScuff)
  let rBase = clamp(red * shade + 0.026 * sparkle, 0.025, 0.46)
  let gBase = clamp(green * shade + 0.026 * sparkle, 0.025, 0.46)
  let bBase = clamp(blue * shade + 0.030 * sparkle, 0.028, 0.48)
  red = clamp(rBase * (1.0 - 0.62 * edgeFrost) + 0.52 * edgeFrost, 0.025, 0.58)
  green = clamp(gBase * (1.0 - 0.62 * edgeFrost) + 0.56 * edgeFrost, 0.025, 0.60)
  blue = clamp(bBase * (1.0 - 0.62 * edgeFrost) + 0.62 * edgeFrost, 0.028, 0.64)
  roughness = clamp(0.86 - 0.14 * wear + 0.08 * grit + 0.04 * broom - 0.28 * oilSpot - 0.14 * skidScuff - 0.14 * edgeFrost, 0.26, 0.95)
  coat = clamp(0.03 + 0.34 * oilSpot + 0.10 * skidScuff + 0.14 * edgeFrost, 0.0, 0.42)
  coatRoughness = clamp(0.26 - 0.12 * oilSpot - 0.04 * edgeFrost, 0.09, 0.34)

dualSurface padCurbFrostDual:
  let broad = noise(0.85 * worldX, 1.4 * worldY, 0.85 * worldZ)
  let fine = noise(14.0 * worldX, 22.0 * worldY, 14.0 * worldZ)
  let rime = ease(-0.18, -0.005, worldY + 0.055 * broad) *
             ease(-0.10, 0.58, noise(3.8 * worldX, 5.5 * worldY, 3.8 * worldZ) + 0.35 * fine) *
             (0.45 + 0.55 * ease(1.5, -5.8, worldZ + 0.4 * worldX))
  let grime = ease(-0.55, -0.22, -worldY + 0.12 * broad) * 0.24
  let pat = (0.88 + 0.14 * broad + 0.07 * fine) * (1.0 - grime)
  red = clamp(red * pat * (1.0 - 0.68 * rime) + 0.54 * rime, 0.03, 0.64)
  green = clamp(green * pat * (1.0 - 0.68 * rime) + 0.58 * rime, 0.03, 0.66)
  blue = clamp(blue * pat * (1.0 - 0.68 * rime) + 0.64 * rime, 0.03, 0.68)
  roughness = clamp(roughness * (1.0 - 0.35 * rime) + 0.54 * rime + 0.12 * grime, 0.22, 0.88)
  coat = clamp(0.18 * rime, 0.0, 0.24)
  coatRoughness = 0.22

dualSurface alpineSnowDriftDual:
  # Wind-carved alpine sastrugi ripples & icy micro-sparkle for deck-edge snow drifts
  let sastrugi = noise(1.9 * worldX + 0.85 * worldZ, 3.4 * worldY, 0.95 * worldZ - 0.45 * worldX)
  let ripple = noise(5.4 * worldX + 2.4 * worldZ, 4.2 * worldY, 2.8 * worldZ)
  let grain = noise(38.0 * worldX, 38.0 * worldY, 38.0 * worldZ)
  let sparkle = ease(0.74, 0.96, noise(145.0 * worldX, 145.0 * worldY, 145.0 * worldZ))
  let crest = ease(-0.32, 0.62, sastrugi * 0.68 + ripple * 0.32)
  # Subtle cool shadow-tint in drift troughs vs crisp sunlit wind-packed crust (<= 0.67 linear!)
  let rSnow = (0.44 + 0.19 * crest) * (0.94 + 0.07 * grain) + 0.04 * sparkle
  let gSnow = (0.49 + 0.16 * crest) * (0.94 + 0.07 * grain) + 0.04 * sparkle
  let bSnow = (0.57 + 0.10 * crest) * (0.94 + 0.07 * grain) + 0.045 * sparkle
  red = clamp(rSnow, 0.34, 0.66)
  green = clamp(gSnow, 0.38, 0.67)
  blue = clamp(bSnow, 0.45, 0.68)
  roughness = clamp(0.66 - 0.14 * crest + 0.08 * grain - 0.10 * sparkle, 0.42, 0.78)
  coat = clamp(0.06 + 0.14 * sparkle + 0.06 * crest, 0.0, 0.24)
  coatRoughness = 0.20

dualSurface padPaintWearDual:
  let broadWear = noise(0.65 * worldX, 0.4, 0.65 * worldZ)
  let grit = noise(26.0 * worldX, 26.0 * worldY, 26.0 * worldZ)
  let scuff = ease(0.25, 0.85, noise(1.7 * worldX, 0.2, 4.8 * worldZ) + 0.35 * broadWear)
  let rad = sqrt(worldX * worldX + worldZ * worldZ)
  let exhaust = (1.0 - ease(1.5, 4.6, rad)) * 0.16
  let keep = clamp(1.0 - 0.22 * scuff - exhaust, 0.56, 1.0)
  let concreteR = 0.21
  let concreteG = 0.205
  let concreteB = 0.195
  let tex = 0.92 + 0.10 * grit + 0.06 * broadWear
  red = clamp(red * keep * tex + concreteR * (1.0 - keep), 0.015, 0.62)
  green = clamp(green * keep * tex + concreteG * (1.0 - keep), 0.015, 0.60)
  blue = clamp(blue * keep * tex + concreteB * (1.0 - keep), 0.015, 0.58)
  roughness = clamp(roughness + 0.14 * scuff + 0.06 * grit, 0.46, 0.88)

dualSurface alpineRockSnowDual:
  # varyingX = smooth world normal Y (flatness 0..1)
  # varyingY = world elevation Y (metres)
  # varyingZ = ridge/crag prominence (0..1)
  # Multi-scale tilted metamorphic Swiss granite strata, vertical couloir fissures & scree streaks!
  let strata = noise(0.022 * worldX, 0.15 * worldY + 0.038 * worldX + 0.020 * worldZ, 0.026 * worldZ)
  let strataFine = noise(0.088 * worldX, 0.56 * worldY + 0.115 * worldX + 0.062 * worldZ, 0.088 * worldZ)
  let strataRib = sin(worldY * 0.42 + worldX * 0.095 + worldZ * 0.055 + 3.6 * strata)
  let broad = noise(0.032 * worldX, 0.032 * worldY, 0.032 * worldZ)
  let crag = noise(0.16 * worldX, 0.22 * worldY, 0.16 * worldZ)
  let fineCrag = noise(0.58 * worldX, 0.72 * worldY, 0.58 * worldZ)
  let couloir = noise(0.24 * worldX, 0.052 * worldY, 0.24 * worldZ)
  let scree = noise(0.64 * worldX + 0.16 * worldY, 0.085 * worldY, 0.64 * worldZ)
  let grit = noise(2.10 * worldX, 2.10 * worldY, 2.10 * worldZ)
  let detail = 0.36 * broad + 0.28 * crag + 0.18 * fineCrag + 0.10 * strataFine + 0.08 * grit

  # Dramatic alpine dark slate-granite cliff strata vs pale weathered gneiss ledges & scree talus
  let strataSharp = ease(-0.35, 0.55, strataRib * 0.55 + strataFine * 0.45)
  let rockBand = ease(-0.55, 0.60, strata * 0.40 + strataFine * 0.34 + 0.26 * strataSharp + 0.22 * crag)
  let crevice = ease(0.14, 0.82, -crag - 0.58 * fineCrag - 0.42 * couloir)
  let screeMask = ease(0.38, 0.72, varyingX) * (1.0 - ease(18.0, 95.0, varyingY)) * ease(0.05, 0.70, scree)
  let rockR = (0.016 + 0.125 * rockBand + 0.048 * screeMask) * (0.74 + 0.38 * detail) * (1.0 - 0.52 * crevice)
  let rockG = (0.019 + 0.120 * rockBand + 0.046 * screeMask) * (0.74 + 0.38 * detail) * (1.0 - 0.52 * crevice)
  let rockB = (0.028 + 0.114 * rockBand + 0.044 * screeMask) * (0.74 + 0.38 * detail) * (1.0 - 0.46 * crevice)

  # High-frequency strata-shelf & couloir-modulated alpine snow cover:
  # kills low-poly snow blobs — snow clings crisply to thin horizontal bedding shelves & gullies
  # while steep fractured dark granite ribs slice sharply through sunlit snowfields!
  let elevMask = ease(-16.0, 72.0, varyingY + 18.0 * broad + 8.0 * crag)
  let gullyCollect = (1.0 - ease(0.24, 0.76, varyingZ)) * 0.22
  let ledgeShelf = 0.095 * strataSharp * ease(0.32, 0.68, varyingX)
  let ledgeNoise = 0.075 * broad + 0.125 * crag + 0.075 * fineCrag + 0.110 * strataFine + ledgeShelf + 0.068 * couloir
  let slopeScore = varyingX + ledgeNoise + gullyCollect + 0.065 * elevMask
  let snowMask = ease(0.64, 0.79, slopeScore) * (0.46 + 0.54 * elevMask)

  # Calibrated alpine wind-packed snow crust (cool glacier shadow tint to crisp sunlit crest, <= 0.68 linear)
  let snowTone = ease(-0.35, 0.55, broad * 0.50 + strata * 0.25 + couloir * 0.25)
  let snowSparkle = ease(0.74, 0.95, grit)
  let snowR = (0.49 + 0.16 * snowTone) * (0.93 + 0.09 * grit) + 0.028 * snowSparkle
  let snowG = (0.54 + 0.13 * snowTone) * (0.93 + 0.09 * grit) + 0.028 * snowSparkle
  let snowB = (0.61 + 0.07 * snowTone) * (0.93 + 0.09 * grit) + 0.030 * snowSparkle

  red = clamp(rockR * (1.0 - snowMask) + snowR * snowMask, 0.010, 0.66)
  green = clamp(rockG * (1.0 - snowMask) + snowG * snowMask, 0.012, 0.67)
  blue = clamp(rockB * (1.0 - snowMask) + snowB * snowMask, 0.016, 0.69)
  roughness = clamp((0.93 - 0.08 * strataFine) * (1.0 - snowMask) + (0.58 + 0.10 * crag - 0.08 * snowSparkle) * snowMask, 0.44, 0.96)
  coat = clamp(0.11 * snowMask * ease(0.20, 0.90, grit), 0.0, 0.16)
  coatRoughness = 0.24

# ---------------------------------------------------------------------------
# 2. Calibrated Material Palette Helpers
# ---------------------------------------------------------------------------

func padConcreteFinish(): Finish =
  enamel(vec3(0.24'f32, 0.235'f32, 0.222'f32), metal = 0.0'f32, roughness = 0.85'f32)
    .withSurface(helipadConcreteDual)

func padMasticFinish(): Finish =
  enamelHex("#1C1E22", roughness = 0.78'f32, metallic = 0.02'f32)

func padYellowPaint(): Finish =
  enamelHex("#C49A28", roughness = 0.62'f32).withSurface(padPaintWearDual)

func padWhitePaint(): Finish =
  enamelHex("#B8B4A8", roughness = 0.58'f32).withSurface(padPaintWearDual)

func padHazardBlack(): Finish =
  enamelHex("#24262A", roughness = 0.72'f32)

func alpineMountainFinish(): Finish =
  enamel(vec3(0.14'f32, 0.14'f32, 0.15'f32), metal = 0.0'f32, roughness = 0.88'f32)
    .withSurface(alpineRockSnowDual)

func cabinetBodyFinish(): Finish =
  enamelHex("#3B4750", roughness = 0.34'f32, metallic = 0.28'f32, coat = 0.65'f32,
            coatRoughness = 0.14'f32).coachPaint

func cabinetAccentFinish(): Finish =
  enamelHex("#B83A1E", roughness = 0.32'f32, metallic = 0.12'f32, coat = 0.72'f32,
            coatRoughness = 0.12'f32).coachPaint

func windsockOrangeFinish(): Finish =
  enamelHex("#C84A18", roughness = 0.74'f32)

func windsockWhiteFinish(): Finish =
  enamelHex("#B8B4A8", roughness = 0.72'f32)

func safetyGalvSteel(): Finish =
  enamelHex("#6E7780", roughness = 0.30'f32, metallic = 0.90'f32).brushedStock

func curbFrostSteel(): Finish =
  enamelHex("#4D565F", roughness = 0.38'f32, metallic = 0.84'f32).withSurface(padCurbFrostDual)

func snowDriftFinish(): Finish =
  enamel(vec3(0.55'f32, 0.58'f32, 0.63'f32), metal = 0.0'f32, roughness = 0.62'f32)
    .withSurface(alpineSnowDriftDual)

func crewRailYellowFinish(): Finish =
  enamelHex("#C89B22", roughness = 0.34'f32, metallic = 0.12'f32, coat = 0.62'f32,
            coatRoughness = 0.16'f32).coachPaint

func crewRailGripSteel(): Finish =
  enamelHex("#8B959E", roughness = 0.26'f32, metallic = 0.92'f32).brushedStock

# ---------------------------------------------------------------------------
# 3. Exact 2D Octagon Polygon Clipping & Beveled Slab Builders
# ---------------------------------------------------------------------------

func regularOctagonOutline(apothem: float32): seq[array[2, float32]] =
  ## CCW regular octagon in 2D XY whose 8 flat edges sit at exact distance `apothem`.
  let r = apothem / cos(float32(PI) / 8.0'f32)
  result = newSeqOfCap[array[2, float32]](8)
  for i in 0 ..< 8:
    let ang = float32(PI) / 8.0'f32 + float32(i) * (float32(PI) / 4.0'f32)
    result.add [cos(ang) * r, sin(ang) * r]

func clipPolyHalfPlane2D(poly: seq[array[2, float32]], nx, ny, d: float32): seq[array[2, float32]] =
  ## Keep points satisfying `nx * x + ny * y <= d`.
  if poly.len < 3: return @[]
  let n = poly.len
  result = newSeqOfCap[array[2, float32]](n + 2)
  for j in 0 ..< n:
    let a = poly[(j + n - 1) mod n]
    let b = poly[j]
    let da = d - (nx * a[0] + ny * a[1])
    let db = d - (nx * b[0] + ny * b[1])
    let inA = da >= 0'f32
    let inB = db >= 0'f32
    if inA != inB:
      let denom = da - db
      if abs(denom) > 1e-10'f32:
        let t = clamp(da / denom, 0'f32, 1'f32)
        result.add [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t]
    if inB:
      result.add b

func clipRectToOctagon(x0, y0, x1, y1, apothem: float32): seq[array[2, float32]] =
  ## Exact CCW convex intersection of `[x0, x1] x [y0, y1]` with regular octagon of `apothem`.
  var poly = @[
    [x0, y0], [x1, y0], [x1, y1], [x0, y1]
  ]
  const invSqrt2 = 0.70710678'f32
  const normals = [
    (1'f32, 0'f32), (-1'f32, 0'f32), (0'f32, 1'f32), (0'f32, -1'f32),
    (invSqrt2, invSqrt2), (-invSqrt2, invSqrt2),
    (-invSqrt2, -invSqrt2), (invSqrt2, -invSqrt2),
  ]
  for (nx, ny) in normals:
    poly = clipPolyHalfPlane2D(poly, nx, ny, apothem)
    if poly.len < 3: return @[]
  # Deduplicate tiny edges so `facetedPlate`/`extrude` strict convexity check succeeds cleanly.
  var dedup: seq[array[2, float32]]
  for p in poly:
    if dedup.len == 0 or hypot(p[0] - dedup[^1][0], p[1] - dedup[^1][1]) > 1e-3'f32:
      dedup.add p
  while dedup.len >= 2 and hypot(dedup[0][0] - dedup[^1][0], dedup[0][1] - dedup[^1][1]) <= 1e-3'f32:
    discard dedup.pop()
  if dedup.len < 3: return @[]
  var clean: seq[array[2, float32]]
  let m = dedup.len
  for i in 0 ..< m:
    let prev = dedup[(i + m - 1) mod m]
    let curr = dedup[i]
    let next = dedup[(i + 1) mod m]
    let crossZ = (curr[0] - prev[0]) * (next[1] - curr[1]) - (curr[1] - prev[1]) * (next[0] - curr[0])
    if crossZ > 1e-5'f32:
      clean.add curr
  if clean.len < 3: return @[]
  clean

# ---------------------------------------------------------------------------
# 4. Sculpted Alpine Mountain & Cliff Promontory Heightfields (Drainage-Eroded)
# ---------------------------------------------------------------------------

proc buildErodedTerrainMesh(
    xMin, xMax, zMin, zMax: float32,
    nx, nz: int,
    erodeSteps: int,
    incisionStrength: float32,
    heightFn: proc(x, z: float32): float32,
    outHeights: ptr seq[float32] = nil
): Mesh =
  ## Build a drainage-eroded terrain patch spanning `[xMin..xMax] x [zMin..zMax]`
  ## with per-vertex `varying = (normalY, elevationY, ridgeFactor)` for `alpineRockSnowDual`.
  let w = nx + 1
  let hCount = nz + 1
  var heights = newSeq[float32](w * hCount)
  for j in 0 .. nz:
    let v = float32(j) / float32(nz)
    # Note: z goes from zMax (v=0) toward zMin (v=1) so patch winding gives +Y upward normals!
    let z = zMax + (zMin - zMax) * v
    for i in 0 .. nx:
      let u = float32(i) / float32(nx)
      let x = xMin + (xMax - xMin) * u
      heights[j * w + i] = heightFn(x, z)

  for step in 0 ..< erodeSteps:
    var c = incise(heights, w, incisionStrength)
    heights = move(c.elevation)

  if outHeights != nil:
    outHeights[] = heights

  let heightsRef = heights
  result = patch(nx, nz, proc(u, v: float32): Point[Local] =
    let i = clamp(int(round(u * float32(nx))), 0, nx)
    let j = clamp(int(round(v * float32(nz))), 0, nz)
    let x = xMin + (xMax - xMin) * (float32(i) / float32(nx))
    let z = zMax + (zMin - zMax) * (float32(j) / float32(nz))
    localPoint(x, heightsRef[j * w + i], z)
  )

  # Populate `mesh.varying` with `(smoothNormalY, elevationY, ridgeProminence)`
  result.varying = newSeq[Vec3](result.vertices.len)
  let dx = (xMax - xMin) / float32(nx)
  let dz = abs(zMax - zMin) / float32(nz)
  let cellScale = max(0.5'f32, 0.5'f32 * (dx + dz))
  for j in 0 .. nz:
    for i in 0 .. nx:
      let idx = j * w + i
      let yC = heightsRef[idx]
      let yL = heightsRef[j * w + max(0, i - 1)]
      let yR = heightsRef[j * w + min(nx, i + 1)]
      let yD = heightsRef[max(0, j - 1) * w + i]
      let yU = heightsRef[min(nz, j + 1) * w + i]
      let avgNbr = 0.25'f32 * (yL + yR + yD + yU)
      let ridge = clamp((yC - avgNbr) / (0.18'f32 * cellScale) + 0.35'f32, 0.0'f32, 1.0'f32)
      let nY = clamp(result.normals[idx].rawVec3[1], 0.0'f32, 1.0'f32)
      result.varying[idx] = vec3(nY, yC, ridge)
  result.validate()

func nearCliffHeight(x, z: float32): float32 =
  ## Rocky granite promontory supporting the cantilevered pad from the rear (-Z)
  ## while dropping steeply into the gorge beneath the front/side approach (+Z, +/-X).
  let r = hypot(x, z)
  let p = vec3(x, 0'f32, z)
  let crag = (ridged3(p * 0.062'f32, 4, 19'u32) - 0.5'f32) * 5.6'f32
  let rockShelf = (ridged3(p * 0.145'f32, 3, 47'u32) - 0.5'f32) * 2.1'f32
  let rough = fbm3(p * 0.22'f32, 3, 73'u32) * 1.15'f32

  # Rear rocky abutment rises behind the pad (-Z) on both left & right flanks, with a
  # dramatic saddle right behind center so the towering distant peaks read clearly!
  let behindMask = smoothstep(-3.0'f32, -16.0'f32, z)
  let flankMass = smoothstep(6.5'f32, 26.0'f32, abs(x))
  let rearBase = -4.2'f32 + behindMask * (4.2'f32 + 11.5'f32 * flankMass) -
                 smoothstep(2.0'f32, 26.0'f32, z) * 28.0'f32
  # Side gorge drop-off on front flanks
  let frontDrop = smoothstep(-2.0'f32, 14.0'f32, z) * 16.0'f32
  var y = rearBase - frontDrop + (crag + rockShelf) * (0.45'f32 + 0.55'f32 * smoothstep(8.0'f32, 18.0'f32, r)) + rough

  # Smoothly carve rock bed under the pad footprint so concrete deck & trusses anchor cleanly
  # into rock beneath y = -1.8..-5.0 m and NEVER poke through y = 0.0!
  let underPad = 1.0'f32 - smoothstep(6.2'f32, 10.6'f32, r)
  let anchorTarget = -2.2'f32 - 3.6'f32 * smoothstep(-6.0'f32, 6.0'f32, z)
  y = lerp(y, anchorTarget + 0.45'f32 * rough, underPad)
  # Extra safety clamp inside r < 8.4 m so rock never rises above -0.68 m
  let strictPadClear = 1.0'f32 - smoothstep(7.7'f32, 9.2'f32, r)
  if strictPadClear > 0.0'f32:
    y = min(y, lerp(y, -0.78'f32, strictPadClear))
  y

func alpineHorn(x, z, cx, cz, sx, sz, height, slope, angDeg: float32): float32 =
  ## Angular multi-arm pyramidal alpine peak (Matterhorn / Eiger style arêtes) instead of soft CG cones!
  let dx0 = (x - cx) * sx
  let dz0 = (z - cz) * sz
  let rad = degToRad(angDeg)
  let c = cos(rad)
  let s = sin(rad)
  let u = dx0 * c - dz0 * s
  let v = dx0 * s + dz0 * c
  # Three radiating ridge arms at 0 deg, 120 deg, 240 deg create crisp concave glacial cirque faces!
  let arm1 = abs(v) + 0.36'f32 * abs(u)
  let u2 = -0.5'f32 * u + 0.8660254'f32 * v
  let v2 = -0.8660254'f32 * u - 0.5'f32 * v
  let arm2 = abs(v2) + 0.36'f32 * abs(u2)
  let u3 = -0.5'f32 * u - 0.8660254'f32 * v
  let v3 = 0.8660254'f32 * u - 0.5'f32 * v
  let arm3 = abs(v3) + 0.36'f32 * abs(u3)
  let arêteDist = min(arm1, min(arm2, arm3))
  let radialDist = sqrt(u * u + v * v + 3.5'f32)
  let d = lerp(radialDist, arêteDist * 1.18'f32, 0.44'f32)
  height - d * slope

func midRidgeHeight(x, z: float32): float32 =
  ## High-craft mid-range glacial gorge & serrated granite buttresses (36 m .. 205 m away).
  let p = vec3(x, 0'f32, z)
  let fold = fbm3(p * 0.0068'f32, 4, 211'u32)
  let wx = x + 19.0'f32 * fold
  let wz = z + 16.0'f32 * fbm3(p * 0.0074'f32, 3, 307'u32)

  # Steep jagged pyramidal granite buttresses + stepped mid-valley glacier saddle
  let leftSpur = alpineHorn(wx, wz, -78.0'f32, -104.0'f32, 0.94'f32, 1.12'f32, 62.0'f32, 0.84'f32, 18.0'f32)
  let rightSpur = alpineHorn(wx, wz, 96.0'f32, -124.0'f32, 0.78'f32, 0.92'f32, 58.0'f32, 0.68'f32, -42.0'f32)
  let rightSub = alpineHorn(wx, wz, 64.0'f32, -112.0'f32, 0.86'f32, 1.04'f32, 36.0'f32, 0.72'f32, 16.0'f32)
  let farLeft = alpineHorn(wx, wz, -158.0'f32, -148.0'f32, 0.76'f32, 0.95'f32, 86.0'f32, 0.74'f32, 44.0'f32)
  let farRight = alpineHorn(wx, wz, 164.0'f32, -142.0'f32, 0.78'f32, 0.92'f32, 82.0'f32, 0.72'f32, -18.0'f32)
  let centerCol = alpineHorn(wx, wz, 16.0'f32, -162.0'f32, 0.38'f32, 0.88'f32, 46.0'f32, 0.44'f32, 12.0'f32)

  var uplift = max(max(leftSpur, max(rightSpur, rightSub)), max(max(farLeft, farRight), centerCol))
  # Glacial valley chute in front of the col (stays well above abyss so far glacial floor connects cleanly)
  let valleyTrough = exp(-((wx - 2.0'f32) * (wx - 2.0'f32)) / 2400.0'f32) * smoothstep(-138.0'f32, -58.0'f32, wz)
  uplift -= valleyTrough * 18.0'f32

  # Multi-octave sharp alpine arêtes, granite buttress ribs, and stepped metamorphic strata ledges
  let crags = (ridged3(vec3(wx * 0.020'f32, fold * 1.4'f32, wz * 0.020'f32), 6, 419'u32) - 0.45'f32) * 44.0'f32
  let buttress = (ridged3(vec3(wx * 0.042'f32, 0.6'f32, wz * 0.052'f32), 5, 577'u32) - 0.47'f32) * 20.5'f32
  let microRib = (ridged3(vec3(wx * 0.096'f32, 0.2'f32, wz * 0.105'f32), 4, 661'u32) - 0.48'f32) * 8.2'f32
  let rough = fbm3(p * 0.072'f32, 3, 521'u32) * 4.5'f32
  let rawH = uplift + crags + buttress + microRib + rough
  let bench = sin(rawH * 0.34'f32 + fold * 2.4'f32) * 2.15'f32
  let nearFade = smoothstep(-36.0'f32, -56.0'f32, z)
  lerp(-34.0'f32, rawH + bench, nearFade)

func farPeaksHeight(x, z: float32): float32 =
  ## Towering serrated Swiss Alps summit range + layered glacial valley floor (`142 m .. 620 m`).
  ## Completely closes the far valley sightline with receding snow-clad ridges (ZERO horizon gap!).
  let p = vec3(x, 0'f32, z)
  let fold = fbm3(p * 0.0030'f32, 5, 613'u32)
  let wx = x + 36.0'f32 * fold
  let wz = z + 30.0'f32 * fbm3(p * 0.0035'f32, 4, 709'u32)

  # Primary serrated alpine horns & needles
  let centerHorn = alpineHorn(wx, wz, -50.0'f32, -285.0'f32, 0.96'f32, 1.10'f32, 128.0'f32, 0.84'f32, 26.0'f32)
  let centerEastNeedle = alpineHorn(wx, wz, 62.0'f32, -312.0'f32, 0.92'f32, 1.04'f32, 138.0'f32, 0.80'f32, -22.0'f32)
  let grandBackPeak = alpineHorn(wx, wz, 16.0'f32, -415.0'f32, 0.72'f32, 0.88'f32, 176.0'f32, 0.74'f32, 14.0'f32)
  let ultraFarWest = alpineHorn(wx, wz, -210.0'f32, -495.0'f32, 0.62'f32, 0.80'f32, 198.0'f32, 0.66'f32, -38.0'f32)
  let ultraFarEast = alpineHorn(wx, wz, 225.0'f32, -510.0'f32, 0.60'f32, 0.78'f32, 196.0'f32, 0.64'f32, 34.0'f32)
  let westMassif = alpineHorn(wx, wz, -190.0'f32, -298.0'f32, 0.74'f32, 0.88'f32, 142.0'f32, 0.70'f32, -16.0'f32)
  let eastMassif = alpineHorn(wx, wz, 215.0'f32, -292.0'f32, 0.72'f32, 0.86'f32, 140.0'f32, 0.68'f32, 28.0'f32)
  let farWestWing = alpineHorn(wx, wz, -385.0'f32, -275.0'f32, 0.58'f32, 0.80'f32, 134.0'f32, 0.58'f32, 19.0'f32)
  let farEastWing = alpineHorn(wx, wz, 395.0'f32, -270.0'f32, 0.58'f32, 0.80'f32, 132.0'f32, 0.58'f32, -29.0'f32)

  # Continuous undulating glacial valley floor & ultra-far alpine wall spanning full -580..+580 m!
  let saddleWave = 18.0'f32 * sin(wx * 0.012'f32 + 0.6'f32) + 11.0'f32 * cos(wx * 0.027'f32)
  let baseCurtain = 72.0'f32 + saddleWave - abs(wz + 380.0'f32) * 0.22'f32
  let distantRangeWall = 112.0'f32 + 24.0'f32 * sin(wx * 0.016'f32 - 0.8'f32) - abs(wz + 545.0'f32) * 0.42'f32

  let uplift = max(
    max(max(centerHorn, centerEastNeedle), max(grandBackPeak, max(baseCurtain, distantRangeWall))),
    max(max(westMassif, eastMassif), max(max(farWestWing, farEastWing), max(ultraFarWest, ultraFarEast)))
  )
  let crags = (ridged3(vec3(wx * 0.0088'f32, fold * 1.5'f32, wz * 0.0085'f32), 6, 823'u32) - 0.46'f32) * 68.0'f32
  let spireRibs = (ridged3(vec3(wx * 0.025'f32, 0.4'f32, wz * 0.024'f32), 5, 887'u32) - 0.47'f32) * 32.0'f32
  let microCrags = (ridged3(vec3(wx * 0.066'f32, 0.2'f32, wz * 0.066'f32), 4, 953'u32) - 0.48'f32) * 11.5'f32
  let rough = fbm3(p * 0.038'f32, 3, 919'u32) * 8.2'f32
  let rawH = uplift + crags + spireRibs + microCrags + rough
  let bench = sin(rawH * 0.24'f32 + fold * 2.5'f32) * 2.8'f32
  let frontBlend = smoothstep(-142.0'f32, -198.0'f32, z)
  lerp(-34.0'f32, rawH + bench, frontBlend)

func sideFlankHeight(x, z: float32, sideSign: float32): float32 =
  ## Distant side-valley ridge walls along -X and +X overlapping seamlessly into `farPeaks`!
  let p = vec3(x, 0'f32, z)
  let distSide = abs(x)
  let fold = fbm3(p * 0.0045'f32, 4, if sideSign < 0'f32: 1013'u32 else: 1129'u32)
  let wz = z + 26.0'f32 * fold
  let baseWall = -48.0'f32 + smoothstep(92.0'f32, 240.0'f32, distSide) * 138.0'f32
  let ridgePeak = alpineHorn(x, wz, sideSign * 260.0'f32, -75.0'f32, 0.82'f32, 0.54'f32, 128.0'f32, 0.58'f32, sideSign * 24.0'f32)
  let backShoulder = alpineHorn(x, wz, sideSign * 295.0'f32, -265.0'f32, 0.72'f32, 0.62'f32, 142.0'f32, 0.56'f32, sideSign * -18.0'f32)
  let southShoulder = alpineHorn(x, wz, sideSign * 290.0'f32, 95.0'f32, 0.78'f32, 0.64'f32, 84.0'f32, 0.52'f32, sideSign * 15.0'f32)
  let uplift = max(max(baseWall, ridgePeak), max(backShoulder, southShoulder))
  let crags = (ridged3(p * 0.012'f32, 5, 1237'u32) - 0.50'f32) * 40.0'f32
  let ribs = (ridged3(p * 0.032'f32, 4, 1427'u32) - 0.50'f32) * 12.0'f32
  let rough = fbm3(p * 0.036'f32, 3, 1361'u32) * 6.0'f32
  let innerFade = smoothstep(82.0'f32, 130.0'f32, distSide)
  lerp(-58.0'f32, uplift + crags + ribs + rough, innerFade)

proc buildSnowDriftPatch(lengthX, widthZ, peakH: float32, seed: uint32): Mesh =
  ## Sculpted wind-blown alpine snow drift (`x in [-lengthX/2..+lengthX/2]`, `z in [-widthZ/2..+widthZ/2]`).
  ## Asymmetric aerodynamic sastrugi profile peaking toward the sheltered rear curb (`+widthZ*0.26`)
  ## and feathering watertightly to `-0.002 m` along its full perimeter (ZERO floating gap or box edge!).
  let halfX = lengthX * 0.5'f32
  let halfZ = widthZ * 0.5'f32
  result = patch(22, 12, proc(u, v: float32): Point[Local] =
    # Note: z goes from +halfZ (v=0) to -halfZ (v=1) so patch normals point strictly +Y!
    let lx = (u - 0.5'f32) * lengthX
    let lz = (0.5'f32 - v) * widthZ
    # Smooth elliptical perimeter envelope with gentle organic wind-blown edge undulation
    let nx = lx / max(0.05'f32, halfX)
    let nz = lz / max(0.05'f32, halfZ)
    let edgeWarp = 0.14'f32 * fbm3(vec3(nx * 2.1'f32, 0.3'f32, nz * 2.1'f32), 3, seed)
    let r2 = nx * nx + nz * nz + edgeWarp * (0.4'f32 + 0.6'f32 * (nx * nx + nz * nz))
    let mask = clamp(1.0'f32 - smoothstep(0.08'f32, 0.96'f32, r2), 0.0'f32, 1.0'f32)
    # Asymmetric wind-sculpted cornice crest hugging the outer curb (`lz < 0`) and feathering thin inward!
    let crestBias = 0.45'f32 + 0.78'f32 * smoothstep(0.55'f32, -0.68'f32, nz)
    let sastrugi = 1.0'f32 + 0.30'f32 * (ridged3(vec3(lx * 1.35'f32 + lz * 0.55'f32, 0.2'f32, lz * 2.4'f32), 3, seed + 41'u32) - 0.46'f32)
    let y =
      if mask <= 0.001'f32: -0.002'f32
      else: -0.002'f32 + (peakH * pow(mask, 1.55'f32) * crestBias * sastrugi)
    localPoint(lx, y, lz)
  )
  result.validate()

proc buildGraniteBoulder(seed: uint32, rx, ry, rz: float32): Mesh =
  ## Sculpted angular stratified snow-dusted granite outcrop embedded into rear rocky scree.
  result = patch(14, 10, proc(u, v: float32): Point[Local] =
    let theta = Turn * u
    let phi = float32(PI) * (v - 0.5'f32)
    let cp = cos(phi)
    let dir = vec3(cos(theta) * cp, sin(phi), sin(theta) * cp)
    let facet = 0.68'f32 + 0.34'f32 * ridged3(dir * 2.1'f32, 3, seed) +
                0.12'f32 * fbm3(dir * 3.8'f32, 2, seed + 59'u32)
    let yFlattened = if dir[1] < 0'f32: dir[1] * 0.85'f32 else: dir[1] * 0.72'f32
    localPoint(dir[0] * rx * facet, yFlattened * ry * facet, dir[2] * rz * facet),
    wrapU = true, wrapV = false
  )
  result.varying = newSeq[Vec3](result.vertices.len)
  for i in 0 ..< result.vertices.len:
    let nY = clamp(result.normals[i].rawVec3[1], 0.0'f32, 1.0'f32)
    # Match alpine snow-capped rock ledge shading seamlessly with the surrounding cliff face
    let elev = result.vertices[i].rawVec3[1] * 14.0'f32 + 24.0'f32
    result.varying[i] = vec3(nY, elev, 0.28'f32)
  result.validate()

# ---------------------------------------------------------------------------
# 5. Cached Static Geometry Assembly (`PadMeshCache`)
# ---------------------------------------------------------------------------

type
  PadMeshCache = object
    ready: bool
    deckCore: Mesh
    deckMastic: Mesh
    topSlabs: seq[Mesh]
    plateStock: Mesh
    cowlStock: Mesh
    aimRingSegs: seq[Mesh]
    hBarVert: Mesh
    hBarCross: Mesh
    beaconHousing: Mesh
    beaconDome: Mesh
    beaconBulb: Mesh
    beaconGuard: Mesh
    tieDownRing: Mesh
    tieDownBar: Mesh
    nearCliff: Mesh
    nearCliffHeights: seq[float32]
    nearCliffNx, nearCliffNz: int
    midRidges: Mesh
    farPeaks: Mesh
    westRidge: Mesh
    eastRidge: Mesh
    boulders: seq[Mesh]
    snowDrifts: seq[Mesh]
    chockWedge: Mesh
    chainLink: Mesh

var padCache: PadMeshCache

proc buildArcRingSegment(rIn, rOut, a0, a1, thickness: float32): Mesh =
  ## Convex trapezoidal quad extruded along `+Z` for one smooth curved arc slice.
  let c0 = cos(a0); let s0 = sin(a0)
  let c1 = cos(a1); let s1 = sin(a1)
  let outline = @[
    [c0 * rIn, s0 * rIn],
    [c0 * rOut, s0 * rOut],
    [c1 * rOut, s1 * rOut],
    [c1 * rIn, s1 * rIn],
  ]
  extrude(outline, metres(thickness))

proc ensurePadCache() =
  if padCache.ready: return
  padCache.plateStock = assemblyPlate(bevel = 0.042'f32, segments = 1)
  padCache.cowlStock = caseworkMesh(ckCowl)

  # 1. Monolithic reinforced concrete core & dark mastic joint bed under the 12 mm seams
  let coreOutline = regularOctagonOutline(PadConcreteApothem + 0.06'f32)
  padCache.deckCore = extrude(coreOutline, metres(PadDeckThickness - 0.012'f32))
  let masticOutline = regularOctagonOutline(PadConcreteApothem + 0.01'f32)
  padCache.deckMastic = extrude(masticOutline, metres(0.016'f32))

  # 2. 3x3 Concrete Pour Slabs separated by real 12 mm recessed beveled expansion joints!
  let bands = [
    (-8.2'f32, -JointCoord - JointHalfWidth),
    (-JointCoord + JointHalfWidth, JointCoord - JointHalfWidth),
    (JointCoord + JointHalfWidth, 8.2'f32),
  ]
  for (x0, x1) in bands:
    for (y0, y1) in bands:
      let poly = clipRectToOctagon(x0, y0, x1, y1, PadConcreteApothem)
      if poly.len >= 3:
        # `crown = 0.0` gives a strictly flat top surface with a real ~5 mm perimeter chamfer
        padCache.topSlabs.add facetedPlate(
          poly, metres(SlabTopThickness),
          inset = 0.0028'f32, land = 0.24'f32, crown = 0.0'f32
        )

  # 3. Aiming Ring Segments (r = 4.25..4.68 m), interrupted cleanly across +/-2.35 m joints!
  const ringSteps = 48
  const rIn = 4.25'f32
  const rOut = 4.68'f32
  for i in 0 ..< ringSteps:
    let a0 = Turn * float32(i) / float32(ringSteps)
    let a1 = Turn * float32(i + 1) / float32(ringSteps)
    let aMid = 0.5'f32 * (a0 + a1)
    let mx = cos(aMid) * 0.5'f32 * (rIn + rOut)
    let my = sin(aMid) * 0.5'f32 * (rIn + rOut)
    # Leave crisp physical paint break wherever the circle crosses an expansion joint seam
    if abs(abs(mx) - JointCoord) < 0.055'f32 or abs(abs(my) - JointCoord) < 0.055'f32:
      continue
    padCache.aimRingSegs.add buildArcRingSegment(rIn, rOut, a0 + 0.002'f32, a1 - 0.002'f32, MarkingThick)

  # 4. Central ICAO "H" bars (completely inside the central concrete slab [-2.34..+2.34]^2!)
  padCache.hBarVert = blockMesh(vec3(0.48'f32, MarkingThick, 3.44'f32), metres(0.0004'f32), segments = 1)
  padCache.hBarCross = blockMesh(vec3(1.78'f32, MarkingThick, 0.48'f32), metres(0.0004'f32), segments = 1)

  # 5. Low-profile machined touchdown perimeter beacon components (height ~ 0.115 m)
  padCache.beaconHousing = revolve(@[
    (0.00'f32, 0.000'f32), (0.145'f32, 0.000'f32), (0.145'f32, 0.018'f32),
    (0.125'f32, 0.024'f32), (0.118'f32, 0.050'f32), (0.095'f32, 0.062'f32),
    (0.072'f32, 0.062'f32), (0.068'f32, 0.044'f32), (0.00'f32, 0.044'f32),
  ], 24)
  padCache.beaconDome = revolve(@[
    (0.070'f32, 0.054'f32), (0.068'f32, 0.078'f32), (0.056'f32, 0.098'f32),
    (0.036'f32, 0.110'f32), (0.014'f32, 0.115'f32), (0.000'f32, 0.116'f32),
  ], 20)
  padCache.beaconBulb = ball(0.034'f32, sides = 14, slices = 10)
  padCache.beaconGuard = torus(0.076'f32, 0.0065'f32, sides = 18, slices = 8)

  # 6. Tie-down padeye forged D-ring & anchor crossbar
  padCache.tieDownRing = torus(0.052'f32, 0.011'f32, sides = 20, slices = 8)
  padCache.tieDownBar = cylinderMesh(0.011'f32, 0.14'f32, sides = 12)

  # 7. Sculpted High-Craft Multi-Layer Alpine Terrain & Mountain Range Backdrop (Drainage-Eroded)
  padCache.nearCliffNx = 88
  padCache.nearCliffNz = 80
  padCache.nearCliff = buildErodedTerrainMesh(
    -46.0'f32, 46.0'f32, -52.0'f32, 26.0'f32, padCache.nearCliffNx, padCache.nearCliffNz,
    erodeSteps = 3, incisionStrength = 0.075'f32, heightFn = nearCliffHeight,
    outHeights = addr padCache.nearCliffHeights
  )
  padCache.midRidges = buildErodedTerrainMesh(
    -240.0'f32, 240.0'f32, -200.0'f32, -36.0'f32, 160, 88,
    erodeSteps = 6, incisionStrength = 0.082'f32, heightFn = midRidgeHeight
  )
  padCache.farPeaks = buildErodedTerrainMesh(
    -580.0'f32, 580.0'f32, -620.0'f32, -142.0'f32, 192, 100,
    erodeSteps = 5, incisionStrength = 0.062'f32, heightFn = farPeaksHeight
  )
  padCache.westRidge = buildErodedTerrainMesh(
    -440.0'f32, -82.0'f32, -380.0'f32, 150.0'f32, 64, 52,
    erodeSteps = 4, incisionStrength = 0.06'f32,
    heightFn = proc(x, z: float32): float32 = sideFlankHeight(x, z, -1.0'f32)
  )
  padCache.eastRidge = buildErodedTerrainMesh(
    82.0'f32, 440.0'f32, -380.0'f32, 150.0'f32, 64, 52,
    erodeSteps = 4, incisionStrength = 0.06'f32,
    heightFn = proc(x, z: float32): float32 = sideFlankHeight(x, z, 1.0'f32)
  )

  # 8. Rear cliff-edge angular granite scree outcrops
  padCache.boulders = @[
    buildGraniteBoulder(301'u32, 1.65'f32, 0.72'f32, 1.25'f32),
    buildGraniteBoulder(409'u32, 1.15'f32, 0.55'f32, 0.95'f32),
    buildGraniteBoulder(523'u32, 2.05'f32, 0.88'f32, 1.48'f32),
    buildGraniteBoulder(641'u32, 0.82'f32, 0.42'f32, 0.70'f32),
  ]

  # 9. Wind-blown alpine snow drifts tucked sleekly along rear/side curb lips & behind comms cabinet
  padCache.snowDrifts = @[
    buildSnowDriftPatch(4.40'f32, 1.05'f32, 0.21'f32, 811'u32), # 0: rear center curb drift
    buildSnowDriftPatch(2.25'f32, 0.84'f32, 0.17'f32, 863'u32), # 1: rear-left diagonal curb drift
    buildSnowDriftPatch(1.90'f32, 0.78'f32, 0.15'f32, 911'u32), # 2: west-rear curb drift
    buildSnowDriftPatch(3.95'f32, 0.88'f32, 0.15'f32, 977'u32), # 3: west windward curb drift
    buildSnowDriftPatch(2.30'f32, 0.74'f32, 0.22'f32, 1031'u32), # 4: comms cabinet rear snowbank
    buildSnowDriftPatch(2.40'f32, 0.54'f32, 0.082'f32, 1093'u32), # 5: sleek feathered east-rear curb drift
  ]

  # 10. Molded aviation rubber skid/wheel chock wedge & forged tie-down chain link
  padCache.chockWedge = extrude(@[
    [-0.14'f32, 0.0'f32], [0.14'f32, 0.0'f32],
    [0.095'f32, 0.145'f32], [-0.025'f32, 0.145'f32],
  ], metres(0.24'f32))
  padCache.chainLink = torus(0.030'f32, 0.0085'f32, sides = 14, slices = 6)

  padCache.ready = true

# ---------------------------------------------------------------------------
# 6. Sub-Assembly Emitters (Deck, Trusses, Markings, Hardware, Windsock, Comms)
# ---------------------------------------------------------------------------

proc emitDeckAndSubstructure(art: var Sculpture) =
  let groundMount = root().child("ground_helipad", identity[Local, Local]())
  let concrete = padConcreteFinish()
  let mastic = padMasticFinish()
  let steel = machinedSteel()
  let curbSteel = curbFrostSteel()
  let iron = castIron()
  let chrome = chromeTrim()

  # Core monolithic deck slab (y = -0.58 .. -0.012) + dark mastic bed at y = -0.012
  art.put(groundMount, "slab_core", padCache.deckCore, concrete,
          moveBy(0'f32, -PadDeckThickness, 0'f32) * pitchDeg(-90'f32))
  art.put(groundMount, "grout_mastic_bed", padCache.deckMastic, mastic,
          moveBy(0'f32, -0.028'f32, 0'f32) * pitchDeg(-90'f32))

  # 9 chamfered top concrete slabs seated strictly flush at top y = 0.000!
  for idx, slabMesh in padCache.topSlabs:
    art.put(groundMount, "slab_top_" & $idx, slabMesh, concrete,
            moveBy(0'f32, -SlabTopThickness * 0.5'f32, 0'f32) * pitchDeg(-90'f32))

  # 8 Octagonal Beveled Steel Perimeter Curb Beams + Fascia Gusset Stiffeners + Bolt Rows
  let curbMount = groundMount.child("perimeter_curb", identity[Local, Local]())
  let edgeHalfLen = PadCurbOuterApothem * tan(float32(PI) / 8.0'f32)
  let curbSpan = edgeHalfLen * 2.0'f32 + 0.08'f32
  let curbThick = PadCurbOuterApothem - PadConcreteApothem # 0.34 m wide steel curb collar
  let curbCenterR = 0.5'f32 * (PadConcreteApothem + PadCurbOuterApothem)
  let curbH = 0.62'f32

  for edgeIdx in 0 ..< 8:
    let angDeg = float32(edgeIdx) * 45.0'f32
    let edgeSite = curbMount.child("edge_" & $edgeIdx, yawDeg(angDeg))
    # Main beveled perimeter steel fascia coping with alpine frost rim (top flush at -0.001 m!)
    art.put(edgeSite, "coping", padCache.plateStock, curbSteel,
            moveBy(0'f32, -curbH * 0.5'f32 - 0.001'f32, curbCenterR) *
            stretch(curbSpan, curbH, curbThick))
    # Lower structural steel flange lip projecting out along bottom of fascia
    art.put(edgeSite, "bottom_flange", padCache.plateStock, iron,
            moveBy(0'f32, -curbH - 0.035'f32, curbCenterR + 0.04'f32) *
            stretch(curbSpan * 0.99'f32, 0.09'f32, curbThick + 0.14'f32))
    # Vertical structural fascia stiffener ribs along outer rim
    emitRibArray(
      art, edgeSite, "fascia_ribs",
      moveBy(0'f32, -curbH * 0.52'f32, PadCurbOuterApothem - 0.005'f32),
      span = curbSpan * 0.86'f32, height = curbH * 0.82'f32,
      ribCount = 5, thickness = 0.045'f32, depth = 0.085'f32, finish = iron
    )
    # Stainless anchor bolts along outer fascia top flange
    emitBoltRow(
      art, edgeSite, "fascia_bolts",
      vec3(-curbSpan * 0.40'f32, -0.08'f32, PadCurbOuterApothem + 0.002'f32),
      vec3(curbSpan * 0.40'f32, -0.08'f32, PadCurbOuterApothem + 0.002'f32),
      vec3(0'f32, 0'f32, 1'f32), count = 6, radius = 0.018'f32, height = 0.014'f32,
      finish = chrome
    )

  # Cantilevered Under-Deck Structural Steel Trusses, Ring Girder & Cliff Pier Columns
  let trussMount = groundMount.child("foundation_trusses", identity[Local, Local]())
  let ringR = 3.45'f32
  let ringY = -1.78'f32
  let outerCornerR = PadConcreteApothem / cos(float32(PI) / 8.0'f32) - 0.22'f32

  for i in 0 ..< 8:
    let a0 = float32(PI) / 8.0'f32 + float32(i) * (float32(PI) / 4.0'f32)
    let a1 = float32(PI) / 8.0'f32 + float32((i + 1) mod 8) * (float32(PI) / 4.0'f32)
    let pRing0 = vec3(cos(a0) * ringR, ringY, sin(a0) * ringR)
    let pRing1 = vec3(cos(a1) * ringR, ringY, sin(a1) * ringR)
    let pOuterTop = vec3(cos(a0) * outerCornerR, -0.58'f32, sin(a0) * outerCornerR)
    let pInnerTop = vec3(cos(a0) * 1.4'f32, -0.62'f32, sin(a0) * 1.4'f32)
    let pOuterMid = vec3(cos(a0) * (outerCornerR * 0.72'f32), -0.62'f32, sin(a0) * (outerCornerR * 0.72'f32))

    # Central octagonal transfer ring girder
    emitBeam(art, trussMount, "ring_chord_" & $i, pRing0, pRing1, 0.26'f32, 0.34'f32, iron)
    # Radial upper main girder directly beneath deck
    emitBeam(art, trussMount, "radial_top_" & $i, pInnerTop, pOuterTop, 0.24'f32, 0.32'f32, steel)
    # Cantilevered diagonal knee-brace from ring girder out to perimeter lip
    emitBeam(art, trussMount, "cantilever_brace_" & $i, pRing0, pOuterTop, 0.22'f32, 0.26'f32, iron)
    # Vertical web post connecting ring node to deck soffit
    emitBeam(art, trussMount, "web_post_" & $i, pRing0, vec3(pRing0[0], -0.58'f32, pRing0[2]), 0.20'f32, 0.20'f32, iron)
    # Secondary sway diagonal to mid-span
    emitBeam(art, trussMount, "sway_diag_" & $i, pRing0, pOuterMid, 0.14'f32, 0.14'f32, steel)

    # Heavy inclined steel cliff-anchor struts plunging deep into the granite promontory
    if i mod 2 == 0:
      let footBase = vec3(cos(a0) * 2.5'f32, -8.8'f32, sin(a0) * 2.5'f32 - 1.2'f32)
      emitBeam(art, trussMount, "pier_col_" & $i, footBase, pRing0, 0.36'f32, 0.36'f32, iron)
      let outerAnchor = vec3(cos(a0) * 3.8'f32, -6.2'f32, sin(a0) * 3.8'f32 - 1.6'f32)
      emitBeam(art, trussMount, "cliff_strut_" & $i, outerAnchor, pOuterMid, 0.24'f32, 0.24'f32, iron)

proc emitHelipadMarkings(art: var Sculpture) =
  let markMount = root().child("world_helipad", identity[Local, Local]())
                      .child("pad_markings", identity[Local, Local]())
  let yellow = padYellowPaint()
  let offWhite = padWhitePaint()
  let hazardBlk = padHazardBlack()

  # 1. Segmented Safety-Yellow Aiming Circle (1.5 mm proud, cleanly gapped at expansion joints)
  for idx, seg in padCache.aimRingSegs:
    art.put(markMount, "aim_ring_" & $idx, seg, yellow,
            moveBy(0'f32, MarkingBaseY, 0'f32) * pitchDeg(-90'f32))

  # 2. Central ICAO Bold "H" (1.5 mm proud, inside central pour slab)
  let hCenterY = MarkingBaseY + MarkingThick * 0.5'f32
  art.put(markMount, "h_left", padCache.hBarVert, offWhite, moveBy(-1.12'f32, hCenterY, 0'f32))
  art.put(markMount, "h_right", padCache.hBarVert, offWhite, moveBy(1.12'f32, hCenterY, 0'f32))
  art.put(markMount, "h_cross", padCache.hBarCross, offWhite, moveBy(0'f32, hCenterY, 0'f32))

  # 3. 4 Compass Approach Tick Bars outside the aiming ring (N/S/E/W)
  let tickMesh = blockMesh(vec3(0.22'f32, MarkingThick, 0.62'f32), metres(0.0004'f32), segments = 1)
  for k in 0 ..< 4:
    let a = float32(k) * 90.0'f32
    art.put(markMount, "compass_tick_" & $k, tickMesh, offWhite,
            yawDeg(a) * moveBy(0'f32, hCenterY, 5.06'f32))

  # 4. Perimeter Diagonal Hazard Chevrons along all 8 Octagon Edges via `clippedDecalMesh`!
  let chevMount = markMount.child("hazard_chevrons", identity[Local, Local]())
  let stripHalfLen = 2.48'f32
  let stripHalfW = 0.19'f32
  let stripR = PadConcreteApothem - 0.34'f32 # centered at r = 6.88 m
  let rectMin = [-stripHalfLen, -stripHalfW]
  let rectMax = [stripHalfLen, stripHalfW]
  let backMesh = blockMesh(vec3(stripHalfLen * 2.0'f32, 0.0010'f32, stripHalfW * 2.0'f32),
                           metres(0.0002'f32), segments = 1)

  for edgeIdx in 0 ..< 8:
    let angDeg = float32(edgeIdx) * 45.0'f32
    let edgePose = yawDeg(angDeg) * moveBy(0'f32, 0'f32, stripR)
    # Dark charcoal hazard backing band (1.0 mm proud)
    art.put(chevMount, "band_bg_" & $edgeIdx, backMesh, hazardBlk,
            edgePose * moveBy(0'f32, 0.0006'f32, 0'f32))
    # Clipped diagonal yellow hazard chevrons (1.6 mm proud, +0.6 mm over dark band)
    let decalPose = edgePose * moveBy(0'f32, 0'f32, 0'f32) * pitchDeg(-90'f32)
    for sIdx in -4 .. 4:
      let cu = float32(sIdx) * 0.56'f32
      let stripe = angledStripePoly(cu, 0'f32, halfLength = 0.55'f32, halfWidth = 0.14'f32, angleDeg = 45.0'f32)
      discard emitClippedDecal(
        art, chevMount, "chev_" & $edgeIdx & "_" & $(sIdx + 4),
        decalPose, rectMin, rectMax, stripe, yellow,
        thickness = 0.0012'f32, normalOffset = 0.0011'f32
      )

proc emitPadHardware(art: var Sculpture, timeSec: float32) =
  let hwMount = root().child("world_helipad", identity[Local, Local]())
                    .child("hardware", identity[Local, Local]())
  let steel = machinedSteel()
  let iron = castIron()
  let brass = agedBrass()
  let chrome = chromeTrim()
  let glass = opticalLensGlass(opacity = 0.34'f32)
  let galv = safetyGalvSteel()

  # 1. Eight Flush Recessed Steel Tie-Down Padeyes (`r = 5.48 m`, every 45 deg at 22.5 deg offset)
  let tdMount = hwMount.child("tiedowns", identity[Local, Local]())
  for i in 0 ..< 8:
    let ang = float32(PI) / 8.0'f32 + float32(i) * (float32(PI) / 4.0'f32)
    let tx = cos(ang) * 5.48'f32
    let tz = sin(ang) * 5.48'f32
    let site = tdMount.child("padeye_" & $i, moveBy(tx, 0'f32, tz) * yaw(radians(-ang)))
    # Concentric recessed steel collar (`layeredStack` projects along +Z, so pitchDeg(-90) -> +Y!)
    layeredStack(
      art, site, "collar", pitchDeg(-90'f32),
      radius = 0.145'f32, height = 0.016'f32, boltCount = 6,
      primaryFinish = iron, metalFinish = steel, boltFinish = chrome
    )
    # Forged steel anchor crossbar & resting D-ring
    art.put(site, "pin_bar", padCache.tieDownBar, steel,
            moveBy(0'f32, 0.015'f32, 0'f32) * rollDeg(90'f32))
    art.put(site, "d_ring", padCache.tieDownRing, iron,
            moveBy(0.022'f32, 0.018'f32, 0'f32) * pitchDeg(14'f32))

  # 2. Eight Low-Profile Perimeter Touchdown Beacons (`r = 7.06 m`, at the 8 octagon corner vertices)
  let beaconMount = hwMount.child("beacons", identity[Local, Local]())
  let cornerR = PadConcreteApothem / cos(float32(PI) / 8.0'f32) - 0.42'f32 # ~7.39 m inside concrete edge
  for i in 0 ..< 8:
    let ang = float32(PI) / 8.0'f32 + float32(i) * (float32(PI) / 4.0'f32)
    let bx = cos(ang) * cornerR
    let bz = sin(ang) * cornerR
    let bSite = beaconMount.child("b_" & $i, moveBy(bx, 0'f32, bz) * yaw(radians(-ang)))
    # Machined steel turret housing + stainless flange bolts
    art.put(bSite, "housing", padCache.beaconHousing, iron)
    emitBoltRing(
      art, bSite, "flange_bolts",
      center = vec3(0'f32, 0.018'f32, 0'f32), normal = vec3(0'f32, 1'f32, 0'f32),
      ringRadius = 0.128'f32, count = 6, boltRadius = 0.008'f32, boltHeight = 0.007'f32,
      finish = chrome
    )
    # Protective steel guard cage (2 crossed arch ribs)
    art.put(bSite, "guard_a", padCache.beaconGuard, steel,
            moveBy(0'f32, 0.056'f32, 0'f32) * pitchDeg(90'f32))
    art.put(bSite, "guard_b", padCache.beaconGuard, steel,
            moveBy(0'f32, 0.056'f32, 0'f32) * yawDeg(90'f32) * pitchDeg(90'f32))
    # Clear optical polycarbonate cover dome (`opticalLensGlass`)
    art.put(bSite, "lens_dome", padCache.beaconDome, glass)
    # Gentle realistic synchronized perimeter pulse (named "bulb" so recognized as practical emitter!)
    let phase = 0.78'f32 + 0.22'f32 * sin(timeSec * 3.8'f32 + float32(i) * 0.785'f32)
    let isAmber = (i mod 2 == 0)
    let glowColor =
      if isAmber: vec3(3.1'f32, 1.35'f32, 0.14'f32) * phase
      else: vec3(2.9'f32, 0.25'f32, 0.08'f32) * phase
    let bulbFinish = enamel(vec3(0.45'f32, 0.22'f32, 0.06'f32), roughness = 0.25'f32, glow = glowColor)
    art.put(bSite, "bulb", padCache.beaconBulb, bulbFinish, moveBy(0'f32, 0.072'f32, 0'f32))

  # 3. Rear Cliff-Drop Folding ICAO Safety Cable Stanchions & Tensioned Cables
  # Mounted strictly on the 3 rear octagon faces (edgeIdx 3, 4, 5 -> back-left, back -Z, back-right)
  # so the entire front/side camera approach (+Z, +X/+Z, -X/+Z) stays 100% open!
  let railMount = hwMount.child("safety_rail", identity[Local, Local]())
  let edgeHalfLen = PadCurbOuterApothem * tan(float32(PI) / 8.0'f32)
  let railSpan = edgeHalfLen * 1.88'f32
  let stanchionR = PadCurbOuterApothem - 0.14'f32
  let postCount = 5
  let postLen = 1.18'f32
  let cantRad = degToRad(22.0'f32) # Authentic outward-canting ICAO helipad perimeter net angle

  for edgeIdx in [3, 4, 5]:
    # edgeIdx=4 -> yaw 180 deg -> local +Z points to world -Z (rear cliff edge!)
    # edgeIdx=3 -> yaw 135 deg -> back-right (-Z, +X)
    # edgeIdx=5 -> yaw 225 deg -> back-left (-Z, -X)
    let angDeg = float32(edgeIdx) * 45.0'f32
    let eSite = railMount.child("rear_edge_" & $edgeIdx, yawDeg(angDeg))
    var topPts: seq[Vec3]
    var midPts: seq[Vec3]
    var lowPts: seq[Vec3]

    for p in 0 ..< postCount:
      let frac = float32(p) / float32(postCount - 1) - 0.5'f32
      let px = frac * railSpan
      let pBase = vec3(px, 0.0'f32, stanchionR)
      let pTop = vec3(px, cos(cantRad) * postLen, stanchionR + sin(cantRad) * postLen)
      let pMid = lerp(pBase, pTop, 0.62'f32)
      let pLow = lerp(pBase, pTop, 0.30'f32)
      topPts.add pTop
      midPts.add pMid
      lowPts.add pLow

      # Bolted hinge base bracket sitting flush on top of steel curb (y = 0.0)
      art.put(eSite, "hinge_base_" & $p, padCache.plateStock, iron,
              moveBy(px, 0.035'f32, stanchionR) * stretch(0.14'f32, 0.07'f32, 0.18'f32))
      art.put(eSite, "hinge_pin_" & $p, cylinderMesh(0.014'f32, 0.16'f32, sides = 10), brass,
              moveBy(px, 0.055'f32, stanchionR) * rollDeg(90'f32))
      # Outward-canting tubular steel stanchion strut
      emitBeam(art, eSite, "stanchion_" & $p, pBase + vec3(0'f32, 0.04'f32, 0'f32), pTop,
               0.048'f32, 0.056'f32, galv)
      # Back-stay folding diagonal knee strut anchored to curb inner lip
      let kneeBase = vec3(px, 0.01'f32, stanchionR - 0.24'f32)
      emitBeam(art, eSite, "stay_" & $p, kneeBase, pLow, 0.026'f32, 0.026'f32, iron)

    # Top safety rail & 2 tensioned braided stainless-steel safety cables spanning stanchions
    emitBeam(art, eSite, "top_rail", topPts[0], topPts[^1], 0.042'f32, 0.042'f32, galv)
    emitPipingRun(art, eSite, "cable_mid", midPts, radius = 0.012'f32, finish = chrome)
    emitPipingRun(art, eSite, "cable_low", lowPts, radius = 0.012'f32, finish = chrome)

proc emitWindsockMast(art: var Sculpture, timeSec: float32, downwashPower: float32 = 0.0'f32) =
  ## Rear-left aviation windsock mast with 5-band animated ripstop fabric cone + obstruction beacon.
  ## When `downwashPower > 0.1`, rotor blast whips the cone aggressively horizontal (~85-90 deg)
  ## with high-frequency turbulent flutter ripples and weathervane buffeting!
  let wsMount = root().child("world_helipad", identity[Local, Local]())
                    .child("windsock", moveBy(-5.45'f32, 0'f32, -4.85'f32))
  let steel = machinedSteel()
  let iron = castIron()
  let chrome = chromeTrim()
  let galv = safetyGalvSteel()
  let orange = windsockOrangeFinish()
  let offWhite = windsockWhiteFinish()
  let glass = opticalLensGlass(opacity = 0.34'f32)
  let dw = clamp(downwashPower, 0.0'f32, 1.0'f32)

  # 1. Bolted octagonal steel baseplate flush at y = 0.0
  layeredStack(
    art, wsMount, "base_flange", pitchDeg(-90'f32),
    radius = 0.34'f32, height = 0.065'f32, boltCount = 8,
    primaryFinish = iron, metalFinish = steel, boltFinish = chrome
  )

  # 2. Stepped galvanized steel mast (height = 3.90 m) + diagonal gusset braces
  art.put(wsMount, "mast_lower", cylinderMesh(0.062'f32, 1.90'f32, sides = 18), galv,
          moveBy(0'f32, 0.98'f32, 0'f32))
  art.put(wsMount, "mast_collar", cylinderMesh(0.082'f32, 0.12'f32, sides = 18), iron,
          moveBy(0'f32, 1.92'f32, 0'f32))
  art.put(wsMount, "mast_upper", cylinderMesh(0.042'f32, 2.02'f32, sides = 16), galv,
          moveBy(0'f32, 2.90'f32, 0'f32))
  for k in 0 ..< 3:
    let a = float32(k) * (Turn / 3.0'f32) + 0.4'f32
    let pFoot = vec3(cos(a) * 0.27'f32, 0.04'f32, sin(a) * 0.27'f32)
    let pMast = vec3(cos(a) * 0.05'f32, 0.58'f32, sin(a) * 0.05'f32)
    emitBeam(art, wsMount, "gusset_" & $k, pFoot, pMast, 0.026'f32, 0.042'f32, iron)

  # 3. Aviation red obstruction beacon at very top of mast (y = 3.92..4.05 m)
  art.put(wsMount, "top_cap", cylinderMesh(0.064'f32, 0.045'f32, sides = 16), iron,
          moveBy(0'f32, 3.93'f32, 0'f32))
  art.put(wsMount, "top_dome", padCache.beaconDome, glass,
          moveBy(0'f32, 3.90'f32, 0'f32))
  let beaconPulse = 0.80'f32 + 0.20'f32 * sin(timeSec * 4.5'f32)
  let topBulbFinish = enamel(vec3(0.42'f32, 0.05'f32, 0.03'f32), roughness = 0.24'f32,
                             glow = vec3(3.1'f32, 0.24'f32, 0.08'f32) * beaconPulse)
  art.put(wsMount, "bulb", padCache.beaconBulb, topBulbFinish,
          moveBy(0'f32, 3.98'f32, 0'f32))

  # 4. Weathervane Swivel Arm + Throat Hoop + 5-Band Animated Ripstop Fabric Cone
  # Alpine crosswind + high-frequency rotor downwash vortex buffeting
  let calmYawDeg = 22.0'f32 + 7.5'f32 * sin(timeSec * 1.15'f32) + 3.2'f32 * sin(timeSec * 2.7'f32)
  let blastBuffetDeg = dw * (10.5'f32 * sin(timeSec * 8.8'f32 + 0.6'f32) +
                             5.2'f32 * sin(timeSec * 15.7'f32 - 1.1'f32))
  let gustYawDeg = calmYawDeg + blastBuffetDeg
  let vaneMount = wsMount.child("vane", moveBy(0'f32, 3.68'f32, 0'f32) * yawDeg(gustYawDeg))
  art.put(vaneMount, "swivel", cylinderMesh(0.068'f32, 0.14'f32, sides = 16), steel)
  # Stand-off bracket & circular throat hoop along local +X
  emitBeam(art, vaneMount, "standoff", vec3(0.04'f32, 0'f32, 0'f32), vec3(0.28'f32, 0'f32, 0'f32),
           0.024'f32, 0.024'f32, iron)
  let throatR = 0.28'f32
  let throatX = 0.34'f32
  art.put(vaneMount, "throat_hoop", torus(throatR, 0.012'f32, sides = 24, slices = 8), chrome,
          moveBy(throatX, 0'f32, 0'f32) * rollDeg(90'f32))
  for w in 0 ..< 4:
    let wa = float32(w) * float32(PI) * 0.5'f32 + 0.4'f32
    emitBeam(art, vaneMount, "shroud_" & $w, vec3(0.18'f32, 0'f32, 0'f32),
             vec3(throatX, cos(wa) * throatR, sin(wa) * throatR), 0.008'f32, 0.008'f32, chrome)

  # 5 alternating stitched fabric bands (`patch` surface, taut & violently whipping under rotor blast!)
  const sockLen = 1.95'f32
  const bands = 5
  let tNow = timeSec
  let droopMag = lerp(0.36'f32, 0.025'f32, dw) # 0.36 m calm droop -> dead horizontal (~89 deg) under downwash!
  let liftGust = dw * 0.055'f32 * sin(tNow * 14.5'f32 + 0.4'f32)
  let waveSpeed = lerp(7.6'f32, 27.5'f32, dw)
  let waveFreq = lerp(6.8'f32, 13.5'f32, dw)
  let vertAmp = lerp(0.052'f32, 0.125'f32, dw)
  let swayAmp = lerp(0.082'f32, 0.195'f32, dw)
  let rippleAmp = lerp(0.062'f32, 0.145'f32, dw)
  for b in 0 ..< bands:
    let s0 = float32(b) / float32(bands)
    let s1 = float32(b + 1) / float32(bands)
    let bandMesh = patch(18, 7, proc(u, v: float32): Point[Local] =
      let s = s0 + (s1 - s0) * v
      let ang = Turn * u
      # Under strong rotor blast the ripstop cone inflates tauter along its full length
      let inflate = 1.0'f32 + dw * 0.10'f32 * sin(float32(PI) * s)
      let rad = lerp(throatR, 0.112'f32, s) * inflate
      let mainWave = sin(s * waveFreq - tNow * waveSpeed)
      let fastFlutter = dw * sin(s * 22.0'f32 - tNow * 39.0'f32 + 1.3'f32)
      let droop = -droopMag * s * s + liftGust * s +
                  vertAmp * pow(s, 1.15'f32) * mainWave +
                  0.042'f32 * s * fastFlutter
      let swayZ = swayAmp * pow(s, 1.35'f32) * sin(s * (5.4'f32 + 6.5'f32 * dw) - tNow * (6.4'f32 + 19.0'f32 * dw) + 0.9'f32) +
                  0.048'f32 * s * s * dw * cos(s * 18.0'f32 - tNow * 34.0'f32)
      let ripple = 1.0'f32 + rippleAmp * s * sin(ang * 3.0'f32 + s * (9.0'f32 + 10.0'f32 * dw) - tNow * (11.0'f32 + 28.0'f32 * dw))
      localPoint(
        throatX + s * sockLen,
        droop + cos(ang) * rad * ripple,
        swayZ + sin(ang) * rad * ripple
      ), wrapU = true, wrapV = false
    )
    let bandFin = if b mod 2 == 0: orange else: offWhite
    art.put(vaneMount, "sock_band_" & $b, bandMesh, bandFin)

proc emitCommsCabinet(art: var Sculpture, timeSec: float32) =
  ## Rear-right alpine helipad comms, lighting-control & fire-suppression cabinet (zero toy boxes!).
  let cabMount = root().child("world_helipad", identity[Local, Local]())
                     .child("comms_cabinet", moveBy(5.10'f32, 0'f32, -4.95'f32) * yawDeg(-42.0'f32))
  let bodyFin = cabinetBodyFinish()
  let accentFin = cabinetAccentFinish()
  let steel = machinedSteel()
  let iron = castIron()
  let brass = agedBrass()
  let chrome = chromeTrim()
  let galv = safetyGalvSteel()
  let rubber = rubberTire()

  # 1. Heavy steel plinth baseplate bolted flush to concrete at y = 0.0
  art.put(cabMount, "plinth", padCache.plateStock, iron,
          moveBy(0'f32, 0.055'f32, 0'f32) * stretch(1.48'f32, 0.11'f32, 0.84'f32))
  emitBoltRow(
    art, cabMount, "plinth_bolts_front",
    vec3(-0.66'f32, 0.11'f32, 0.36'f32), vec3(0.66'f32, 0.11'f32, 0.36'f32),
    vec3(0'f32, 1'f32, 0'f32), count = 4, radius = 0.014'f32, height = 0.012'f32, finish = chrome
  )

  # 2. Chamfered NEMA weatherproof enclosure body (y = 0.11 .. 1.66 m)
  let cabW = 1.34'f32
  let cabH = 1.55'f32
  let cabD = 0.68'f32
  let cabCY = 0.11'f32 + cabH * 0.5'f32
  art.put(cabMount, "enclosure", padCache.plateStock, bodyFin,
          moveBy(0'f32, cabCY, 0'f32) * stretch(cabW, cabH, cabD))

  # Sloped overhanging snow-shedding rain hood (`ckCowl` pressed shell!)
  art.put(cabMount, "snow_hood", padCache.cowlStock, iron,
          moveBy(0'f32, 1.71'f32, 0.04'f32) * pitchDeg(7.0'f32) * stretch(cabW + 0.16'f32, 0.14'f32, cabD + 0.22'f32))

  # 3. Recessed double front access doors + dark weather gasket + red rescue safety band
  let doorW = 0.58'f32
  let doorH = 1.34'f32
  let frontZ = cabD * 0.5'f32
  art.put(cabMount, "door_gasket", padCache.plateStock, rubber,
          moveBy(0'f32, cabCY, frontZ + 0.004'f32) * stretch(1.22'f32, 1.40'f32, 0.016'f32))
  for side in [-1, 1]:
    let sx = float32(side) * 0.305'f32
    let tag = if side < 0: "L" else: "R"
    art.put(cabMount, "door_" & tag, padCache.plateStock, bodyFin,
            moveBy(sx, cabCY, frontZ + 0.018'f32) * stretch(doorW, doorH, 0.028'f32))
    # Rescue orange-red high-vis identification band across upper door panel
    art.put(cabMount, "door_stripe_" & tag, padCache.plateStock, accentFin,
            moveBy(sx, cabCY + 0.44'f32, frontZ + 0.032'f32) * stretch(doorW * 0.90'f32, 0.12'f32, 0.010'f32))
    # Chrome T-handle latch near center meeting stile
    art.put(cabMount, "latch_plate_" & tag, padCache.plateStock, steel,
            moveBy(float32(side) * 0.075'f32, cabCY + 0.02'f32, frontZ + 0.035'f32) *
            stretch(0.055'f32, 0.14'f32, 0.014'f32))
    art.put(cabMount, "handle_" & tag, padCache.plateStock, chrome,
            moveBy(float32(side) * 0.075'f32, cabCY + 0.02'f32, frontZ + 0.056'f32) *
            stretch(0.024'f32, 0.095'f32, 0.032'f32))
    # 3 Stainless hinge barrels on outer edge
    for h in 0 ..< 3:
      let hy = cabCY - 0.48'f32 + float32(h) * 0.48'f32
      art.put(cabMount, "hinge_" & tag & "_" & $h, cylinderMesh(0.014'f32, 0.075'f32, sides = 12), chrome,
              moveBy(float32(side) * 0.605'f32, hy, frontZ + 0.022'f32))

  # 4. Angled cooling louvre banks on lower front doors & left cabinet side
  emitLouvreBank(
    art, cabMount, "louvres_L",
    moveBy(-0.305'f32, cabCY - 0.36'f32, frontZ + 0.030'f32),
    width = 0.40'f32, height = 0.34'f32, slatCount = 7, slatAngleDeg = 28.0'f32,
    depth = 0.024'f32, finish = steel
  )
  emitLouvreBank(
    art, cabMount, "louvres_R",
    moveBy(0.305'f32, cabCY - 0.36'f32, frontZ + 0.030'f32),
    width = 0.40'f32, height = 0.34'f32, slatCount = 7, slatAngleDeg = 28.0'f32,
    depth = 0.024'f32, finish = steel
  )

  # 5. Pressure gauge dial + green/amber status indicator bulbs on right door
  emitDial(art, cabMount, "pressure_gauge",
           moveBy(0.32'f32, cabCY + 0.22'f32, frontZ + 0.036'f32),
           radius = 0.068'f32, height = 0.032'f32, finish = brass)
  let statusPulse = 0.85'f32 + 0.15'f32 * sin(timeSec * 2.4'f32)
  let statusGreen = enamel(vec3(0.08'f32, 0.38'f32, 0.12'f32), roughness = 0.22'f32,
                           glow = vec3(0.18'f32, 1.9'f32, 0.35'f32) * statusPulse)
  art.put(cabMount, "bulb_status", ball(0.016'f32, sides = 10, slices = 8), statusGreen,
          moveBy(0.18'f32, cabCY + 0.22'f32, frontZ + 0.040'f32))

  # 6. Side Conduit Piping Runs dropping cleanly into a deck-mounted steel junction box
  art.put(cabMount, "junction_box", padCache.plateStock, iron,
          moveBy(-0.88'f32, 0.11'f32, 0.02'f32) * stretch(0.24'f32, 0.22'f32, 0.24'f32))
  emitPipingRun(
    art, cabMount, "conduit_power",
    @[
      vec3(-0.67'f32, 1.18'f32, 0.08'f32),
      vec3(-0.86'f32, 1.18'f32, 0.08'f32),
      vec3(-0.86'f32, 0.20'f32, 0.08'f32),
    ],
    radius = 0.022'f32, finish = galv
  )
  emitPipingRun(
    art, cabMount, "conduit_data",
    @[
      vec3(-0.67'f32, 0.96'f32, -0.06'f32),
      vec3(-0.90'f32, 0.96'f32, -0.06'f32),
      vec3(-0.90'f32, 0.20'f32, -0.06'f32),
    ],
    radius = 0.018'f32, finish = steel
  )

  # 7. Side-mounted emergency fire-suppression CO2 cylinder rack (+X side)
  art.put(cabMount, "fire_cyl_base", padCache.plateStock, iron,
          moveBy(0.84'f32, 0.04'f32, 0.0'f32) * stretch(0.26'f32, 0.08'f32, 0.28'f32))
  art.put(cabMount, "fire_cyl", cylinderMesh(0.105'f32, 0.92'f32, sides = 18), accentFin,
          moveBy(0.84'f32, 0.54'f32, 0.0'f32))
  art.put(cabMount, "fire_cyl_dome", ball(0.105'f32, sides = 14, slices = 10), accentFin,
          moveBy(0.84'f32, 1.00'f32, 0.0'f32))
  art.put(cabMount, "fire_valve", cylinderMesh(0.028'f32, 0.14'f32, sides = 12), brass,
          moveBy(0.84'f32, 1.13'f32, 0.0'f32))
  art.put(cabMount, "fire_strap_lo", torus(0.112'f32, 0.012'f32, sides = 18, slices = 8), steel,
          moveBy(0.84'f32, 0.36'f32, 0.0'f32))
  art.put(cabMount, "fire_strap_hi", torus(0.112'f32, 0.012'f32, sides = 18, slices = 8), steel,
          moveBy(0.84'f32, 0.80'f32, 0.0'f32))

  # 8. Roof Telemetry VHF Mast & Weather Sensor Crossarm
  art.put(cabMount, "antenna_base", cylinderMesh(0.055'f32, 0.08'f32, sides = 14), iron,
          moveBy(0.36'f32, 1.78'f32, -0.10'f32))
  art.put(cabMount, "antenna_mast", cylinderMesh(0.020'f32, 1.65'f32, sides = 12), chrome,
          moveBy(0.36'f32, 2.60'f32, -0.10'f32))
  emitBeam(art, cabMount, "sensor_crossarm",
           vec3(0.08'f32, 2.95'f32, -0.10'f32), vec3(0.64'f32, 2.95'f32, -0.10'f32),
           0.018'f32, 0.018'f32, steel)
  art.put(cabMount, "anemometer_hub", cylinderMesh(0.032'f32, 0.06'f32, sides = 12), iron,
          moveBy(0.08'f32, 3.00'f32, -0.10'f32))
  art.put(cabMount, "vhf_whip", cylinderMesh(0.008'f32, 0.88'f32, sides = 8), chrome,
          moveBy(0.64'f32, 3.38'f32, -0.10'f32))

proc emitCrewGrabRail(art: var Sculpture) =
  ## Heavy bolted alpine helipad crew safety grab-rail station at `CrewRailPos` (`(5.05, 0.0, 3.55)`).
  ## Two gusseted yellow/charcoal stanchion posts span `1.10 m` along `CrewRailDir`, carrying an
  ## unmistakable horizontal knurled steel grab bar centered at EXACT `CrewRailGrabPt` (`y = 0.96 m`)
  ## plus a yellow hazard knee-rail (`y = 0.50 m`) so the crouched pit-crew marshall can lock his
  ## left hand cleanly onto the bar with 0.0 mm float/clip!
  let tDir = unit(CrewRailDir)
  let railYawRad = arctan2(-tDir[2], tDir[0])
  let railMount = root().child("world_helipad", identity[Local, Local]())
                        .child("crew_grab_rail", moveBy(CrewRailPos[0], CrewRailPos[1], CrewRailPos[2]) * yaw(radians(railYawRad)))
  let iron = castIron()
  let steel = machinedSteel()
  let gripSteel = crewRailGripSteel()
  let yellow = crewRailYellowFinish()
  let chrome = chromeTrim()
  let hazardBlk = padHazardBlack()

  const halfSpan = 0.55'f32
  const grabY = CrewRailGrabPt[1] # exact 0.96 m
  const kneeY = 0.50'f32

  for idx, sSign in [-1.0'f32, 1.0'f32]:
    let px = sSign * halfSpan
    let tag = if idx == 0: "A" else: "B"
    let pSite = railMount.child("post_" & tag, moveBy(px, 0.0'f32, 0.0'f32))

    # 1. Heavy chamfered steel baseplate bolted flush at y = 0.0 (`0.22 x 0.022 x 0.22 m`)
    art.put(pSite, "baseplate", padCache.plateStock, iron,
            moveBy(0'f32, 0.011'f32, 0'f32) * stretch(0.22'f32, 0.022'f32, 0.22'f32))
    emitBoltRing(
      art, pSite, "anchor_bolts",
      center = vec3(0'f32, 0.022'f32, 0'f32), normal = vec3(0'f32, 1'f32, 0'f32),
      ringRadius = 0.088'f32, count = 4, boltRadius = 0.011'f32, boltHeight = 0.012'f32,
      finish = chrome
    )
    # Gusseted vertical base socket collar + 2 diagonal steel stiffening webs
    art.put(pSite, "socket_collar", cylinderMesh(0.044'f32, 0.17'f32, sides = 16), iron,
            moveBy(0'f32, 0.105'f32, 0'f32))
    emitBeam(art, pSite, "gusset_in", vec3(0'f32, 0.022'f32, 0.085'f32), vec3(0'f32, 0.18'f32, 0.032'f32),
             0.018'f32, 0.032'f32, iron)
    emitBeam(art, pSite, "gusset_out", vec3(0'f32, 0.022'f32, -0.085'f32), vec3(0'f32, 0.18'f32, -0.032'f32),
             0.018'f32, 0.032'f32, iron)

    # 2. High-vis safety-yellow heavy-wall steel stanchion post (`y = 0.18 .. 0.94 m`)
    art.put(pSite, "column", cylinderMesh(0.030'f32, 0.76'f32, sides = 16), yellow,
            moveBy(0'f32, 0.56'f32, 0'f32))
    # Mid-rail clamped T-collar & charcoal accent ring
    art.put(pSite, "knee_collar", cylinderMesh(0.037'f32, 0.075'f32, sides = 16), iron,
            moveBy(0'f32, kneeY, 0'f32))
    # Top machined steel T-elbow fitting (`y = 0.96 m` centerline)
    art.put(pSite, "top_elbow", cylinderMesh(0.036'f32, 0.088'f32, sides = 16), steel,
            moveBy(0'f32, grabY, 0'f32))
    art.put(pSite, "top_cap", ball(0.035'f32, sides = 14, slices = 8), iron,
            moveBy(0'f32, grabY + 0.040'f32, 0'f32))

  # 3. Main Horizontal Knurled Steel Grab Rail Bar passing EXACTLY through `CrewRailGrabPt` (`y = 0.96 m`)!
  # Radius 0.022 m (44 mm OD ergonomic gloved hand grip); center grab zone `[-0.24..+0.24]` kept completely clean!
  art.put(railMount, "grab_bar_main", cylinderMesh(0.022'f32, halfSpan * 2.0'f32 + 0.10'f32, sides = 20),
          gripSteel, moveBy(0'f32, grabY, 0'f32) * rollDeg(90'f32))
  for sx in [-halfSpan - 0.055'f32, halfSpan + 0.055'f32]:
    art.put(railMount, "grab_endcap_" & (if sx < 0'f32: "A" else: "B"),
            ball(0.022'f32, sides = 12, slices = 8), chrome, moveBy(sx, grabY, 0'f32))
  # Tactile dark knurled grip-zone marker rings flanking the center hand-lock zone (`s = +/-0.27 m`)
  for gx in [-0.27'f32, 0.27'f32]:
    art.put(railMount, "grip_ring_" & (if gx < 0'f32: "A" else: "B"),
            cylinderMesh(0.0255'f32, 0.034'f32, sides = 18), hazardBlk,
            moveBy(gx, grabY, 0'f32) * rollDeg(90'f32))

  # 4. Secondary Safety-Yellow Hazard Knee-Rail (`y = 0.50 m`) + dark warning collars
  art.put(railMount, "knee_rail", cylinderMesh(0.018'f32, halfSpan * 2.0'f32, sides = 16),
          yellow, moveBy(0'f32, kneeY, 0'f32) * rollDeg(90'f32))
  for kx in [-0.30'f32, 0.0'f32, 0.30'f32]:
    art.put(railMount, "knee_band_" & $(int(round(kx * 10.0'f32))),
            cylinderMesh(0.0195'f32, 0.068'f32, sides = 16), hazardBlk,
            moveBy(kx, kneeY, 0'f32) * rollDeg(90'f32))

  # 5. Small reflective aviation safety tag mounted on outer (`-Z`) face of Post B (clear of crew side!)
  art.put(railMount, "safety_tag", padCache.plateStock, yellow,
          moveBy(halfSpan, 0.72'f32, -0.042'f32) * stretch(0.11'f32, 0.16'f32, 0.014'f32))
  art.put(railMount, "safety_tag_stripe", padCache.plateStock, hazardBlk,
          moveBy(halfSpan, 0.72'f32, -0.050'f32) * stretch(0.095'f32, 0.036'f32, 0.008'f32))

proc emitSnowDrifts(art: var Sculpture) =
  ## Natural wind-blown alpine snow drifts nestled along rear/side steel curb lips, under the
  ## rear safety cable stanchions, and piled against the back of the comms cabinet.
  ## Strictly outside `r = 6.0 m` so the "H", aiming circle, beacons, tie-downs, and crew apron stay 100% clear!
  let driftMount = root().child("world_helipad", identity[Local, Local]())
                         .child("snow_drifts", identity[Local, Local]())
  let snow = snowDriftFinish()

  # 0: Rear -Z curb lip drift (hugging rear curb between rear beacons at +/-2.83, -6.83)
  art.put(driftMount, "drift_rear_center", padCache.snowDrifts[0], snow,
          moveBy(-0.05'f32, 0.0'f32, -6.74'f32))
  # 1: Rear-left diagonal curb drift tucked behind windsock mast & rear stanchions
  art.put(driftMount, "drift_rear_left", padCache.snowDrifts[1], snow,
          moveBy(-4.48'f32, 0.0'f32, -5.84'f32) * yawDeg(45.0'f32))
  # 2: West-rear diagonal curb drift (west of windsock, clear of west-rear beacon)
  art.put(driftMount, "drift_west_rear", padCache.snowDrifts[2], snow,
          moveBy(-6.24'f32, 0.0'f32, -4.08'f32) * yawDeg(45.0'f32))
  # 3: West windward curb lip drift along -X deck edge (prominent in low-hero & 3/4 views)
  art.put(driftMount, "drift_west_curb", padCache.snowDrifts[3], snow,
          moveBy(-6.80'f32, 0.0'f32, -0.15'f32) * yawDeg(90.0'f32))
  # 4: Comms cabinet rear snowbank piled against the snow-shedding rear wall & rear-right curb
  art.put(driftMount, "drift_cabinet_back", padCache.snowDrifts[4], snow,
          moveBy(5.62'f32, 0.0'f32, -5.46'f32) * yawDeg(-45.0'f32))
  # 5: Sleek feathered east-rear curb lip drift hugging outer steel curb (well north of `CrewRailPos`!)
  art.put(driftMount, "drift_east_rear", padCache.snowDrifts[5], snow,
          moveBy(6.96'f32, 0.0'f32, -1.28'f32) * yawDeg(-90.0'f32))

proc emitDeckStoryProps(art: var Sculpture) =
  ## Alpine helipad environmental storytelling props seated flush at `y = 0.0` beside the comms cabinet:
  ## coiled galvanized tie-down chain on a rubberized deck mat, pair of aviation rubber skid/wheel chocks,
  ## and a weatherproof rescue deck equipment case (`r > 6.1 m`, safely outside the 5.4 m rotor disc!).
  let propMount = root().child("world_helipad", identity[Local, Local]())
                        .child("deck_props", identity[Local, Local]())
  let rubber = rubberTire()
  let yellow = crewRailYellowFinish()
  let redCase = cabinetAccentFinish()
  let galv = safetyGalvSteel()
  let iron = castIron()
  let chrome = chromeTrim()

  # 1. Coiled Heavy Galvanized Tie-Down Chain resting on a low deck rubber mat at `(3.55, 0.0, -5.25)`
  let chainSite = propMount.child("tiedown_chain", moveBy(3.55'f32, 0.0'f32, -5.25'f32) * yawDeg(-28.0'f32))
  art.put(chainSite, "chain_mat", padCache.plateStock, rubber,
          moveBy(0'f32, 0.006'f32, 0'f32) * stretch(0.56'f32, 0.012'f32, 0.50'f32))
  const linkCount = 18
  for k in 0 ..< linkCount:
    let frac = float32(k) / float32(linkCount)
    let ang = frac * Turn * 2.15'f32
    let rad = 0.065'f32 + frac * 0.145'f32
    let lx = cos(ang) * rad
    let lz = sin(ang) * rad
    let ly = 0.020'f32 + (if k mod 2 == 0: 0.0'f32 else: 0.007'f32)
    let tilt = if k mod 2 == 0: 12.0'f32 else: 28.0'f32
    art.put(chainSite, "link_" & $k, padCache.chainLink, galv,
            moveBy(lx, ly, lz) * yaw(radians(-ang)) * pitchDeg(tilt))
  # Forged red safety tie-down clevis hook resting on top of outer coil
  art.put(chainSite, "shackle_body", padCache.plateStock, redCase,
          moveBy(0.21'f32, 0.026'f32, 0.04'f32) * yawDeg(22.0'f32) * stretch(0.11'f32, 0.024'f32, 0.048'f32))
  art.put(chainSite, "shackle_pin", cylinderMesh(0.009'f32, 0.056'f32, sides = 10), chrome,
          moveBy(0.17'f32, 0.026'f32, 0.04'f32) * pitchDeg(90'f32))

  # 2. Pair of Molded Aviation Rubber Chocks with High-Vis Yellow Side Strips + Pull Cord at `(3.12, 0.0, -5.82)`
  let chockSite = propMount.child("skid_chocks", moveBy(3.12'f32, 0.0'f32, -5.82'f32) * yawDeg(-16.0'f32))
  for idx, offsetX in [-0.15'f32, 0.16'f32]:
    let yawOff = if idx == 0: -8.0'f32 else: 12.0'f32
    let cSite = chockSite.child("chock_" & $idx, moveBy(offsetX, 0.0'f32, 0.0'f32) * yawDeg(yawOff))
    art.put(cSite, "body", padCache.chockWedge, rubber, moveBy(0'f32, 0'f32, -0.12'f32))
    art.put(cSite, "stripe", padCache.plateStock, yellow,
            moveBy(0.032'f32, 0.072'f32, 0.0'f32) * rollDeg(-18.0'f32) * stretch(0.095'f32, 0.026'f32, 0.244'f32))
  emitPipingRun(
    art, chockSite, "lanyard",
    @[
      vec3(-0.15'f32, 0.055'f32, 0.12'f32),
      vec3(0.0'f32, 0.014'f32, 0.20'f32),
      vec3(0.16'f32, 0.055'f32, 0.12'f32),
    ],
    radius = 0.007'f32, finish = yellow
  )

  # 3. Weatherproof Rescue Equipment Hardcase seated flush at `(4.08, 0.0, -5.86)` beside comms cabinet
  let caseSite = propMount.child("rescue_case", moveBy(4.08'f32, 0.0'f32, -5.86'f32) * yawDeg(-38.0'f32))
  art.put(caseSite, "body", padCache.plateStock, redCase,
          moveBy(0'f32, 0.105'f32, 0'f32) * stretch(0.50'f32, 0.21'f32, 0.34'f32))
  art.put(caseSite, "lid", padCache.plateStock, redCase,
          moveBy(0'f32, 0.232'f32, 0'f32) * stretch(0.52'f32, 0.052'f32, 0.36'f32))
  for lx in [-0.14'f32, 0.14'f32]:
    art.put(caseSite, "latch_" & (if lx < 0'f32: "L" else: "R"), padCache.plateStock, iron,
            moveBy(lx, 0.195'f32, 0.178'f32) * stretch(0.048'f32, 0.072'f32, 0.022'f32))
  art.put(caseSite, "handle", padCache.plateStock, iron,
          moveBy(0'f32, 0.135'f32, 0.184'f32) * stretch(0.14'f32, 0.024'f32, 0.032'f32))

proc sampleNearCliffY(x, z: float32): float32 =
  ## Exact bilinear sample of the post-erosion `nearCliff` mesh height at `(x, z)`
  ## so rear granite scree boulders embed flush with zero floating gap!
  let nx = padCache.nearCliffNx
  let nz = padCache.nearCliffNz
  let w = nx + 1
  let u = clamp((x - (-46.0'f32)) / (46.0'f32 - (-46.0'f32)), 0.0'f32, 1.0'f32) * float32(nx)
  let v = clamp((26.0'f32 - z) / (26.0'f32 - (-52.0'f32)), 0.0'f32, 1.0'f32) * float32(nz)
  let i0 = clamp(int(floor(u)), 0, nx - 1)
  let j0 = clamp(int(floor(v)), 0, nz - 1)
  let fu = u - float32(i0)
  let fv = v - float32(j0)
  let h00 = padCache.nearCliffHeights[j0 * w + i0]
  let h10 = padCache.nearCliffHeights[j0 * w + i0 + 1]
  let h01 = padCache.nearCliffHeights[(j0 + 1) * w + i0]
  let h11 = padCache.nearCliffHeights[(j0 + 1) * w + i0 + 1]
  lerp(lerp(h00, h10, fu), lerp(h01, h11, fu), fv)

proc emitAlpineBackdrop(art: var Sculpture) =
  let terrainMount = root().child("terrain_alpine", identity[Local, Local]())
  let mtnFinish = alpineMountainFinish()

  art.put(terrainMount, "terrain_near_cliff", padCache.nearCliff, mtnFinish)
  art.put(terrainMount, "mountain_mid_ridges", padCache.midRidges, mtnFinish)
  art.put(terrainMount, "mountain_far_peaks", padCache.farPeaks, mtnFinish)
  art.put(terrainMount, "mountain_west_flank", padCache.westRidge, mtnFinish)
  art.put(terrainMount, "mountain_east_flank", padCache.eastRidge, mtnFinish)

  # Snow-dusted angular granite outcrops embedded deeply into the exact eroded rear cliff slope
  const screeSpots = [
    (-9.6'f32, -7.4'f32, 18.0'f32, 0, 0.72'f32),
    (-7.8'f32, -9.4'f32, 64.0'f32, 1, 0.55'f32),
    (-4.2'f32, -10.4'f32, 122.0'f32, 2, 0.88'f32),
    (-1.0'f32, -11.2'f32, 210.0'f32, 1, 0.55'f32),
    (2.8'f32, -10.8'f32, 42.0'f32, 0, 0.72'f32),
    (6.4'f32, -9.6'f32, 155.0'f32, 2, 0.88'f32),
    (9.4'f32, -7.8'f32, 285.0'f32, 0, 0.72'f32),
    (11.8'f32, -11.6'f32, 240.0'f32, 2, 0.88'f32),
    (-6.0'f32, -12.2'f32, 310.0'f32, 3, 0.42'f32),
    (4.6'f32, -12.0'f32, 78.0'f32, 3, 0.42'f32),
    (8.8'f32, -10.8'f32, 134.0'f32, 3, 0.42'f32),
  ]
  for idx, (bx, bz, yawD, kind, ry) in screeSpots:
    # Query the exact post-erosion cliff height and sink each rock outcrop ~56% into the slope!
    let by = sampleNearCliffY(bx, bz) - ry * 0.52'f32
    art.put(terrainMount, "terrain_scree_" & $idx, padCache.boulders[kind], mtnFinish,
            moveBy(bx, by, bz) * yawDeg(yawD))

# ---------------------------------------------------------------------------
# 7. Seamless Horizon Alpine Valley Skies & Public Exported API
# ---------------------------------------------------------------------------

proc alpineValleySky*(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  ## C-infinity seamless late-afternoon alpine valley sky with ZERO horizontal discontinuity at `ray.y == 0`!
  ## Smoothly blends sunlit cumulus sky above the horizon through misty blue-grey alpine glacier haze
  ## across `ray.y in [-0.16 .. +0.06]` so distance aerial perspective (`light.extinction`) never draws
  ## a dark horizontal seam across distant valley walls or elevated camera angles.
  discard tick
  let d = safeUnit(ray.rawVec3, vec3(0'f32, 1'f32, 0'f32))
  let h = d[1]
  const sun = sunDirFromAngles(-114'f32, 20'f32)
  const horizon = vec3(0.86'f32, 0.94'f32, 1.08'f32)
  const zenith = vec3(0.13'f32, 0.215'f32, 0.355'f32)
  const valleyMist = vec3(0.56'f32, 0.65'f32, 0.78'f32)
  const valleyNadir = vec3(0.085'f32, 0.102'f32, 0.132'f32)

  # Softplus elevation prevents even a first-derivative kink at h == 0
  let hSmooth = 0.5'f32 * (h + sqrt(h * h + 0.0064'f32))
  let a = max(0'f32, dot(d, sun))
  let viewUp = lerp(zenith, horizon, exp(-hSmooth * 5.2'f32))

  # High-contrast sunlit alpine cumulus/altocumulus cloud deck strictly above h > 0.03
  let p = (d + eye.rawVec3 * (1'f32 / 2400'f32)) * (1.42'f32 / (hSmooth + 0.16'f32))
  let layer = fbm3(vec3(p[0], p[1] * 2.5'f32, p[2] * 1.9'f32), 5, 38'u32)
  let bank = smoothstep(-0.15'f32, 0.17'f32, layer) * smoothstep(0.03'f32, 0.24'f32, h)
  let sunWarm = vec3(1.0'f32, 0.785'f32, 0.565'f32)
  let sunBelowAtten = 1.0'f32 - 0.82'f32 * smoothstep(0.0'f32, 0.28'f32, -h)
  let sunHaze = sunWarm * (0.42'f32 * a * a + 0.98'f32 * pow(a, 13'f32) + 4.2'f32 * pow(a, 135'f32)) * sunBelowAtten
  let silver = sunWarm * (pow(a, 6'f32) * 1.65'f32)
  let cloud = (vec3(0.96'f32, 1.01'f32, 1.11'f32) + silver) * clamp(1'f32 - 1.38'f32 * layer, 0.28'f32, 1.28'f32)
  let upperSky = lerp(viewUp, cloud, bank) + sunHaze * (1'f32 - 0.58'f32 * bank)

  # Seamless misty valley-haze transition below horizon (zero sharp step at ray.y == 0!)
  let valleyBlend = 1.0'f32 - smoothstep(-0.18'f32, 0.06'f32, h)
  let nadirBlend = smoothstep(0.16'f32, 0.58'f32, -h)
  let lowerValley = lerp(valleyMist, valleyNadir, nadirBlend)
  lerp(upperSky, lowerValley, valleyBlend)

proc alpineSunsetValleySky*(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  ## C-infinity seamless golden-sunset alpine valley sky (zero horizon seam at `ray.y == 0`).
  discard tick
  let d = safeUnit(ray.rawVec3, vec3(0'f32, 1'f32, 0'f32))
  let h = d[1]
  const sun = sunDirFromAngles(-114'f32, 11'f32)
  const horizon = vec3(1.22'f32, 0.68'f32, 0.40'f32)
  const zenith = vec3(0.068'f32, 0.102'f32, 0.22'f32)
  const valleyMist = vec3(0.56'f32, 0.42'f32, 0.36'f32)
  const valleyNadir = vec3(0.055'f32, 0.050'f32, 0.068'f32)

  let hSmooth = 0.5'f32 * (h + sqrt(h * h + 0.0064'f32))
  let a = max(0'f32, dot(d, sun))
  let viewUp = lerp(zenith, horizon, exp(-hSmooth * 5.8'f32))
  let p = (d + eye.rawVec3 * (1'f32 / 2200'f32)) * (1.35'f32 / (hSmooth + 0.15'f32))
  let layer = fbm3(vec3(p[0] * 1.4'f32, p[1] * 2.8'f32, p[2] * 1.7'f32), 5, 149'u32)
  let bank = smoothstep(-0.18'f32, 0.20'f32, layer) * smoothstep(0.03'f32, 0.22'f32, h)
  let sunWarm = vec3(1.15'f32, 0.56'f32, 0.22'f32)
  let sunBelowAtten = 1.0'f32 - 0.85'f32 * smoothstep(0.0'f32, 0.28'f32, -h)
  let sunHaze = sunWarm * (0.50'f32 * a * a + 1.25'f32 * pow(a, 10'f32) + 4.8'f32 * pow(a, 110'f32)) * sunBelowAtten
  let belly = vec3(0.24'f32, 0.21'f32, 0.32'f32)
  let rim = vec3(1.78'f32, 0.90'f32, 0.38'f32) * (0.35'f32 + 1.30'f32 * pow(a, 4'f32))
  let litFactor = clamp(0.85'f32 - 1.35'f32 * layer, 0.08'f32, 1.0'f32)
  let cloud = lerp(belly, rim, litFactor)
  let upperSky = lerp(viewUp, cloud, bank) + sunHaze * (1'f32 - 0.55'f32 * bank)

  let valleyBlend = 1.0'f32 - smoothstep(-0.18'f32, 0.06'f32, h)
  let nadirBlend = smoothstep(0.16'f32, 0.58'f32, -h)
  let lowerValley = lerp(valleyMist, valleyNadir, nadirBlend)
  lerp(upperSky, lowerValley, valleyBlend)

proc emitAlpineHelipad*(art: var Sculpture, tick: Tick, timeSec: float32 = 0.0'f32, downwashPower: float32 = 0.0'f32) =
  ## Emit the complete Alpine Helipad set (concrete pad at exact `y = 0.0`,
  ## 12 mm expansion seams, frost-rimmed steel curb & cantilevered trusses, 1.5 mm ICAO markings,
  ## tie-downs, pulsing perimeter beacons, rear safety stanchions, bolted crew safety grab-rail
  ## at `CrewRailPos`, wind-sculpted deck snow drifts, chocks/chain props, downwash-reactive
  ## windsock, comms cabinet, cliff promontory, and multi-layer drainage-eroded Swiss Alps massif).
  discard tick
  ensurePadCache()
  # Ensure the camera far plane reaches the full 620 m+ alpine massif & side valley walls
  if art.camera.farM < 1600.0'f32:
    art.camera.farM = 1600.0'f32
  emitDeckAndSubstructure(art)
  emitHelipadMarkings(art)
  emitPadHardware(art, timeSec)
  emitCrewGrabRail(art)
  emitSnowDrifts(art)
  emitDeckStoryProps(art)
  emitWindsockMast(art, timeSec, downwashPower)
  emitCommsCabinet(art, timeSec)
  emitAlpineBackdrop(art)

proc configureAlpineLight*(light: var Studio, azimuthDeg = -118'f32, altitudeDeg = 20'f32) =
  ## Configure physically grounded late-afternoon / golden-hour alpine sunlight,
  ## horizon-seamless alpine valley sky reflections (`alpineValleySky`), `fmAgX` filmic tone mapping,
  ## multi-bounce GI (`bounces = 3`), and layered distance haze (`hazeStart = 18.0 m`).
  ## Zero fake overhead studio light cards and zero `ray.y == 0` horizon seam.
  let chosenSky =
    if altitudeDeg <= 13.5'f32: alpineSunsetValleySky
    else: alpineValleySky
  applyPhysicalAtmosphere(
    light,
    sunAzimuthDeg = azimuthDeg,
    sunAltitudeDeg = altitudeDeg,
    hazeStartM = 18.0'f32,
    sky = chosenSky,
    bounces = 3,
  )
  # Crisp alpine aerial perspective across 40 m .. 620 m peaks:
  # preserves sunlit gold-vs-cobalt granite relief while layering genuine atmospheric depth!
  light.hazeStart = 18.0'f32
  light.extinction = vec3(0.00118'f32, 0.00145'f32, 0.00202'f32)
  light.exposure = 1.04'f32
  light.bloom = 0.044'f32
  light.halation = 0.014'f32
  light.grain = 0.008'f32
  light.vignette = 0.22'f32
  if altitudeDeg <= 13.5'f32:
    light.horizon = vec3(1.18'f32, 0.64'f32, 0.36'f32)
    light.zenith = vec3(0.08'f32, 0.11'f32, 0.24'f32)
  else:
    light.horizon = vec3(0.76'f32, 0.88'f32, 1.08'f32)
    light.zenith = vec3(0.12'f32, 0.21'f32, 0.38'f32)

# ---------------------------------------------------------------------------
# 8. Pass-1 Standalone Scout & Preflight Verification (`when isMainModule:`)
# ---------------------------------------------------------------------------

when isMainModule:
  proc buildStandaloneScoutScene(): ComposedScene =
    result = composeScene("alpine_helipad_scout"):
      cameras:
        # Frame 0 (t = 0.0 s): Wide establishing shot — cantilevered pad + full alpine range & golden sky
        cut "wide_establish", at = secs(0.0),
            eye = (10.2'f32, 4.4'f32, 16.8'f32),
            aim = (-0.5'f32, 2.2'f32, -6.0'f32),
            mm = 28.0'f32, fstop = 5.6'f32
        # Frame 24 (t = 1.0 s): Low hero touchdown angle across "H" + beacons + soaring jagged skyline
        cut "low_hero", at = secs(1.0),
            eye = (4.2'f32, 1.28'f32, 10.6'f32),
            aim = (-0.4'f32, 1.75'f32, -3.5'f32),
            mm = 32.0'f32, fstop = 4.0'f32
        # Frame 48 (t = 2.0 s): Elevated 3/4 craft overview — raking cross-key (~85 deg off sun!)
        cut "elevated_3q", at = secs(2.0),
            eye = (11.2'f32, 8.2'f32, 12.4'f32),
            aim = (-0.3'f32, 0.3'f32, -1.2'f32),
            mm = 32.0'f32, fstop = 5.6'f32
      layer:
        let tSec = float32(int64(ctx.tick)) / 48000.0'f32
        # Verify aggressive downwash windsock whipping on Frame 24 (t = 1.0 s) while keeping Frame 0/48 calm!
        let dw = if abs(tSec - 1.0'f32) < 0.15'f32: 0.9'f32 else: 0.0'f32
        emitAlpineHelipad(ex.art, ctx.tick, tSec, downwashPower = dw)
        configureAlpineLight(ex.light, azimuthDeg = -118.0'f32, altitudeDeg = 20.0'f32)

  proc parseFrameList(csv: string): seq[int] =
    for part in csv.split(','):
      let s = part.strip()
      if s.len > 0:
        result.add parseInt(s)
    if result.len == 0:
      result = @[0, 24, 48]

  let args = commandLineParams()
  var modeInspect = false
  var modeScout = false
  var modeLightSweep = false
  var framesCsv = "0,24,48"
  var outDir = "build/alpine_helipad/scout_pad_v2"
  var width = 608
  var spp = 2
  var writeLin = true

  for a in args:
    if a == "--inspect": modeInspect = true
    elif a == "--scout": modeScout = true
    elif a == "--light-sweep": modeLightSweep = true
    elif a == "--linear": writeLin = true
    elif a == "--no-linear": writeLin = false
    elif a.startsWith("--frames="): framesCsv = a[9 .. ^1]
    elif a.startsWith("--out="): outDir = a[6 .. ^1]
    elif a.startsWith("--width="): width = parseInt(a[8 .. ^1])
    elif a.startsWith("--spp="): spp = parseInt(a[6 .. ^1])

  if not modeInspect and not modeScout and not modeLightSweep:
    modeScout = true

  let frames = parseFrameList(framesCsv)
  let sc = buildStandaloneScoutScene()

  if modeInspect:
    let rep = auditScene(sc, sampleFrames = frames, fps = 24, floorY = PadFloorY)
    echo rep.toJson().pretty()
    if not rep.ok:
      quit(1)
  elif modeLightSweep:
    let height = max(180, (width * 9) div 16)
    let res = scoutLightSweep(
      sc, frame = frames[0], outDir = outDir,
      azimuths = [-118'f32, -52'f32, 48'f32, 128'f32],
      altitudeDeg = 20'f32, width = width, height = height,
      samples = spp, fps = 24, writeLinear = writeLin
    )
    let payload = %*{
      "mode": "light-sweep",
      "outDir": outDir,
      "frames": res.frames,
      "linearFiles": res.linearFiles,
      "auditJsonPath": res.auditJsonPath,
      "elapsedMs": res.elapsedMs,
      "msPerFrame": res.msPerFrame,
    }
    echo payload.pretty()
  else:
    let height = max(180, (width * 9) div 16)
    let audit = auditScene(sc, sampleFrames = frames, fps = 24, floorY = PadFloorY)
    let res = scoutScene(
      sc, frames = frames, outDir = outDir,
      width = width, height = height, samples = spp,
      fps = 24, writeLinear = writeLin
    )
    var totalTris = 0
    if audit.frames.len > 0:
      totalTris = audit.frames[0].totalTris
    let payload = %*{
      "mode": "scout",
      "outDir": outDir,
      "ok": audit.ok,
      "errors": audit.errorCount,
      "warnings": audit.warnCount,
      "totalTris": totalTris,
      "frames": res.frames,
      "linearFiles": res.linearFiles,
      "auditJsonPath": res.auditJsonPath,
      "elapsedMs": res.elapsedMs,
      "msPerFrame": res.msPerFrame,
    }
    echo payload.pretty()
    if not audit.ok:
      stderr.writeLine(formatReport(audit))
      quit(1)
