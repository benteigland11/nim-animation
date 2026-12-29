## Breakwater-Calibrated Linear-RGB Material & Volumetric Media Palette (`sculpt/palette`).
##
## Import directly (`import sculpt/palette`) or via `import sculpt/compose` (auto re-exported).
## Sculpt shades in scene-referred **linear RGB**—raw sRGB numbers like `vec3(0.8, 0.15, 0.1)`
## render washed-out and pastel! Use `srgb`/`hexColor`/`enamelSrgb`/`enamelHex` or these
## Breakwater-calibrated presets instead:
## - Color helpers: `srgbToLinear(c)`, `srgb(r, g, b)`, `hexColor("#C41E1A")`,
##   `enamelSrgb(r, g, b, roughness = 0.45, metallic = 0.0, coat = 0.0, ...)`, `enamelHex("#...")`
## - Paints: `paintMarkIVRed`, `paintCrimson`, `paintNavy`, `paintRacingGreen`,
##   `paintSlateBlue`, `paintWarmWhite`, `paintMatteBlack`
## - Metals: `brushedAluminum`, `machinedSteel`, `chromeTrim`, `agedBrass`, `castIron`
## - Arch/Ground: `rawConcrete`, `weatheredAsphalt`, `wetAsphalt`, `warmOak`, `plasterWall`, `ceramicWhite`
## - Optic/Rubber: `rubberTire`, `smokedGlass`, `clearGlass`, `tintedGlass`, `opticalLensGlass`
## - Physical Sky & Atmosphere: `sunDirFromAngles`, `lateAfternoonCloudSky`, `overcastCloudSky`,
##   `goldenSunsetCloudSky`, `applyPhysicalAtmosphere`
## - Media: `opticalDepth(density, thicknessM)`, `calibratedDustDensity(targetTau = 0.45, cloudThicknessM = 1.8)`
##
## Quick example:
##   import sculpt/palette
##   let hood = paintMarkIVRed()
##   let trim = brushedAluminum()
##   let customBlue = enamelHex("#1E3A5F", roughness = 0.22, metallic = 0.18, coat = 0.90)
##   let dustSigma = calibratedDustDensity(targetTau = 0.45, cloudThicknessM = 1.8)
import std/[math, strutils]
import ./[api, surface, industrial, studio]

type
  Lighting* = Studio ## Alias for `Studio` lighting state used by `applyPhysicalAtmosphere`.

# ---------------------------------------------------------------------------
# 1. Exact IEC 61966-2-1 sRGB -> Linear RGB Conversion & Enamel Helpers
# ---------------------------------------------------------------------------

func srgbToLinear*(c: float32): float32 {.inline.} =
  ## Convert one display-referred sRGB channel (`>= 0`, typically `0..1`) to
  ## scene-referred linear RGB using the IEC 61966-2-1 EOTF.
  if not isFinite(c) or c < 0'f32:
    raise newException(ValueError, "srgbToLinear requires a finite nonnegative value")
  if c <= 0.04045'f32:
    c / 12.92'f32
  else:
    pow((c + 0.055'f32) / 1.055'f32, 2.4'f32)

func srgb*(r, g, b: float32): Vec3 {.inline.} =
  ## Convert intuitive display-space sRGB `[0..1]` components into linear RGB `Vec3`.
  vec3(srgbToLinear(r), srgbToLinear(g), srgbToLinear(b))

func hexNibble(ch: char): int {.inline.} =
  case ch
  of '0'..'9': ord(ch) - ord('0')
  of 'a'..'f': ord(ch) - ord('a') + 10
  of 'A'..'F': ord(ch) - ord('A') + 10
  else: -1

func hexColor*(hex: string): Vec3 =
  ## Parse a CSS/sRGB hex color (`"#RRGGBB"`, `"RRGGBB"`, `"#RGB"`, or `"0xRRGGBB"`)
  ## and return its calibrated linear RGB `Vec3`.
  var s = hex.strip()
  if s.startsWith("#"):
    s = s[1 .. ^1]
  elif s.startsWith("0x") or s.startsWith("0X"):
    s = s[2 .. ^1]
  var r8, g8, b8: int
  if s.len == 3:
    let n0 = hexNibble(s[0])
    let n1 = hexNibble(s[1])
    let n2 = hexNibble(s[2])
    if n0 < 0 or n1 < 0 or n2 < 0:
      raise newException(ValueError, "Invalid hex color: " & hex)
    r8 = n0 * 17
    g8 = n1 * 17
    b8 = n2 * 17
  elif s.len == 6:
    let rHi = hexNibble(s[0]); let rLo = hexNibble(s[1])
    let gHi = hexNibble(s[2]); let gLo = hexNibble(s[3])
    let bHi = hexNibble(s[4]); let bLo = hexNibble(s[5])
    if rHi < 0 or rLo < 0 or gHi < 0 or gLo < 0 or bHi < 0 or bLo < 0:
      raise newException(ValueError, "Invalid hex color: " & hex)
    r8 = (rHi shl 4) or rLo
    g8 = (gHi shl 4) or gLo
    b8 = (bHi shl 4) or bLo
  else:
    raise newException(ValueError, "hexColor expects 3 or 6 hex digits (got `" & hex & "`)")
  srgb(float32(r8) / 255.0'f32, float32(g8) / 255.0'f32, float32(b8) / 255.0'f32)

func enamelSrgb*(r, g, b: float32,
                 roughness = 0.45'f32,
                 metallic = 0.0'f32,
                 coat = 0.0'f32,
                 coatRoughness = 0.06'f32,
                 sheen = 0.0'f32,
                 refract = 0.0'f32,
                 ior = 1.5'f32,
                 glow = vec3(0, 0, 0)): Finish =
  ## Build a physically calibrated `Finish` from intuitive sRGB `[0..1]` components.
  enamel(
    srgb(r, g, b),
    metal = metallic,
    roughness = roughness,
    sheen = sheen,
    glow = glow,
    coat = coat,
    coatRoughness = coatRoughness,
    refract = refract,
    ior = ior,
  )

func enamelHex*(hex: string,
                roughness = 0.45'f32,
                metallic = 0.0'f32,
                coat = 0.0'f32,
                coatRoughness = 0.06'f32,
                sheen = 0.0'f32,
                refract = 0.0'f32,
                ior = 1.5'f32,
                glow = vec3(0, 0, 0)): Finish =
  ## Build a physically calibrated `Finish` from a CSS/sRGB hex color (`"#C41E1A"`).
  enamel(
    hexColor(hex),
    metal = metallic,
    roughness = roughness,
    sheen = sheen,
    glow = glow,
    coat = coat,
    coatRoughness = coatRoughness,
    refract = refract,
    ior = ior,
  )

# ---------------------------------------------------------------------------
# 2. Procedural Dual-Surface Shaders (CPU + GPU Parity) for Ground & Pavement
# ---------------------------------------------------------------------------

when defined(sculptPristine):
  dualSurface paletteAsphaltDry:
    let broad = noise(0.32 * x, 0.32 * y, 0.32 * z) + 0.45 * noise(1.1 * x, 1.1 * y, 1.1 * z)
    let grit = noise(28 * x, 28 * y, 28 * z) + 0.5 * noise(84 * x, 84 * y, 84 * z)
    let sparkle = ease(0.72, 0.96, noise(190 * x, 190 * y, 190 * z))
    let wear = ease(-0.2, 0.75, broad)
    let shade = 0.72 + 0.28 * wear + 0.14 * grit
    red = clamp(red * shade + 0.045 * sparkle, 0.02, 0.45)
    green = clamp(green * shade + 0.045 * sparkle, 0.02, 0.45)
    blue = clamp(blue * shade + 0.048 * sparkle, 0.02, 0.48)
    roughness = clamp(0.72 - 0.18 * wear + 0.12 * grit - 0.20 * sparkle, 0.36, 0.92)
    coat = 0.14 * sparkle
    coatRoughness = 0.28
else:
  # Years of traffic: repairs with tarred edges, wandering cracks, oil and tyres.
  dualSurface paletteAsphaltDry:
    let wide = noise(0.13 * x, 0.13 * y, 0.13 * z) + 0.5 * noise(0.47 * x, 0.47 * y, 0.47 * z)
    let bend = noise(0.8 * x, 0.8 * y, 0.8 * z) + 0.35 * noise(3.7 * x, 3.7 * y, 3.7 * z)
    let near = 1.0 - ease(0.004, 0.02, pixelSpan)
    let grit = near * (noise(61.0 * x, 61.0 * y, 61.0 * z) + 0.7 * noise(151.0 * x, 151.0 * y, 151.0 * z))
    let chip = near * ease(0.52, 0.80, noise(88.0 * x + 7.0, 88.0 * y, 88.0 * z))
    let cellX = floor((x + 0.4 * bend * 0.12) / 5.3)
    let cellZ = floor((z + 0.4 * bend * 0.12) / 3.9)
    let inX = (x + 0.048 * bend) / 5.3 - cellX
    let inZ = (z + 0.048 * bend) / 3.9 - cellZ
    let rim = min(min(inX - 0.12, 0.83 - inX) * 5.3, min(inZ - 0.16, 0.80 - inZ) * 3.9)
    let chosen = ease(0.22, 0.24, noise(7.31 * cellX + 0.5, 1.7, 5.17 * cellZ + 0.5))
    let repair = chosen * ease(-0.006, 0.006, rim)
    let tar = chosen * (1.0 - ease(0.018, 0.034 + pixelSpan, abs(rim)))
    let jag = 0.42 * noise(0.7 * x, 3.0, 0.7 * z) + 0.10 * noise(4.1 * x, 9.0, 4.1 * z) + 0.025 * noise(19.0 * x, 2.0, 19.0 * z)
    let acrossA = x / 6.1 + 0.16 * z / 6.1 + 0.5 * jag
    let acrossB = z / 4.7 - 0.11 * x / 4.7 + 0.6 * jag + 0.37
    let offA = abs(acrossA - floor(acrossA) - 0.5) * 6.1
    let offB = abs(acrossB - floor(acrossB) - 0.5) * 4.7
    let crackA = (1.0 - ease(0.007, 0.018 + 0.7 * pixelSpan, offA)) * ease(-0.35, -0.15, noise(0.24 * x + 3.0, 6.0, 0.24 * z))
    let crackB = (1.0 - ease(0.005, 0.014 + 0.7 * pixelSpan, offB)) * ease(-0.25, -0.05, noise(0.29 * x + 9.0, 1.0, 0.29 * z))
    let crack = max(crackA, crackB)
    let lane = z + 0.8 * noise(0.09 * x, 5.0, 0.4)
    let track = (1.0 - ease(0.07, 0.17, abs(abs(lane - 1.6) - 0.78))) * ease(-0.35, 0.5, noise(0.33 * x, 8.0, 0.6 * z))
    let oil = ease(0.50, 0.78, noise(0.9 * x + 4.0, 4.0, 0.9 * z) + 0.16 * noise(7.0 * x, 1.0, 7.0 * z))
    let dust = ease(0.0, 0.8, 0.0 - wide + 0.35 * bend)
    let open = clamp(crack * (1.0 - repair), 0.0, 1.0)
    let shade = (0.92 + 0.13 * wide + 0.07 * bend + 0.20 * grit) * (1.0 - 0.30 * repair) * (1.0 - 0.22 * track) * (1.0 - 0.45 * oil) * (1.0 - 0.72 * open) * (1.0 - 0.66 * tar)
    red = clamp(red * shade + 0.030 * chip + 0.034 * dust, 0.004, 0.45)
    green = clamp(green * shade + 0.029 * chip + 0.029 * dust, 0.004, 0.45)
    blue = clamp(blue * shade + 0.028 * chip + 0.021 * dust, 0.004, 0.48)
    roughness = clamp(0.86 + 0.06 * grit - 0.10 * track - 0.16 * oil - 0.16 * tar + 0.06 * dust, 0.30, 1.0)
    coat = 0.0

# Cast slabs. param0 is the joint spacing in metres.
dualSurface paletteSlabs:
  let wide = noise(0.13 * x, 0.13 * y, 0.13 * z) + 0.5 * noise(0.47 * x, 0.47 * y, 0.47 * z)
  let bend = noise(0.8 * x, 0.8 * y, 0.8 * z) + 0.35 * noise(3.7 * x, 3.7 * y, 3.7 * z)
  let near = 1.0 - ease(0.004, 0.02, pixelSpan)
  let grit = near * (noise(61.0 * x, 61.0 * y, 61.0 * z) + 0.7 * noise(151.0 * x, 151.0 * y, 151.0 * z))
  let chip = near * ease(0.52, 0.80, noise(88.0 * x + 7.0, 88.0 * y, 88.0 * z))
  let cellX = floor(x / param0)
  let cellZ = floor(z / param0)
  let inX = x / param0 - cellX
  let inZ = z / param0 - cellZ
  let rim = min(min(inX, 1.0 - inX), min(inZ, 1.0 - inZ)) * param0 + 0.003 * bend
  let joint = 1.0 - ease(0.006, 0.014 + 0.6 * pixelSpan, rim)
  let edge = 1.0 - ease(0.02, 0.35, rim + 0.05 * bend)
  let own = noise(7.31 * cellX + 0.5, 1.7, 5.17 * cellZ + 0.5)
  let jag = 0.42 * noise(0.7 * x, 3.0, 0.7 * z) + 0.10 * noise(4.1 * x, 9.0, 4.1 * z) + 0.025 * noise(19.0 * x, 2.0, 19.0 * z)
  let across = x / 5.3 + 0.7 * z / 5.3 + 0.5 * jag
  let crack = (1.0 - ease(0.002, 0.008 + 0.5 * pixelSpan, abs(across - floor(across) - 0.5) * 5.3)) * ease(0.05, 0.12, own)
  let lane = z + 0.8 * noise(0.09 * x, 5.0, 0.4)
  let track = (1.0 - ease(0.07, 0.17, abs(abs(lane - 1.6) - 0.78))) * ease(-0.35, 0.5, noise(0.33 * x, 8.0, 0.6 * z))
  let oil = ease(0.42, 0.74, noise(0.9 * x + 4.0, 4.0, 0.9 * z) + 0.16 * noise(7.0 * x, 1.0, 7.0 * z))
  let water = ease(0.05, 0.7, 0.7 * bend - 0.4 * wide)
  let shade = (0.94 + 0.12 * own + 0.10 * wide + 0.06 * bend + 0.11 * grit) * (1.0 - 0.16 * water) * (1.0 - 0.17 * edge) * (1.0 - 0.26 * track) * (1.0 - 0.48 * oil) * (1.0 - 0.7 * crack) * (1.0 - 0.75 * joint)
  red = clamp(red * shade + 0.03 * chip, 0.004, 0.8)
  green = clamp(green * shade * (1.0 - 0.02 * edge) + 0.03 * chip, 0.004, 0.8)
  blue = clamp(blue * shade * (1.0 - 0.07 * edge) + 0.028 * chip, 0.004, 0.8)
  roughness = clamp(roughness + 0.05 * grit - 0.10 * track - 0.14 * oil, 0.45, 1.0)

dualSurface paletteAsphaltWet:
  let macroVar = noise(0.45 * x, 0.45 * y, 0.45 * z) + 0.45 * noise(1.6 * x, 1.6 * y, 1.6 * z)
  let grit = noise(36 * x, 36 * y, 36 * z)
  let puddle = ease(0.10, 0.55, macroVar)
  let darken = 1.0 - 0.42 * puddle
  red = clamp(red * darken * (0.90 + 0.12 * grit), 0.008, 0.22)
  green = clamp(green * darken * (0.90 + 0.12 * grit), 0.009, 0.22)
  blue = clamp(blue * darken * (0.90 + 0.12 * grit), 0.011, 0.24)
  roughness = clamp(0.48 * (1.0 - 0.82 * puddle) + 0.08 * grit * (1.0 - puddle), 0.04, 0.65)
  coat = clamp(0.52 + 0.46 * puddle, 0.40, 0.98)
  coatRoughness = clamp(0.14 * (1.0 - 0.85 * puddle) + 0.015, 0.015, 0.18)

dualSurface paletteOak:
  # param0..2 pick the axis the grain runs along.
  let along = x * param0 + y * param1 + z * param2
  let a = x * (1.0 - param0) + y * param0
  let b = z * (1.0 - param2) + y * param2
  let plank = floor(a / 0.14)
  let edge = a / 0.14 - plank
  let seam = 1.0 - ease(0.004, 0.014, min(edge, 1.0 - edge))
  let own = noise(17.3 * plank, 3.1, 7.7)
  let bend = noise(1.6 * along + 9.0 * own, 6.0 * a, 6.0 * b) + 0.35 * noise(6.0 * along, 19.0 * a, 19.0 * b)
  let rings = 0.5 + 0.5 * sin((70.0 + 60.0 * own) * (a + 0.6 * b) + 5.5 * bend + 20.0 * own)
  let fibre = noise(9.0 * along, 420.0 * a, 420.0 * b)
  let pore = ease(0.35, 0.80, noise(24.0 * along, 700.0 * a, 700.0 * b)) * (1.0 - ease(0.001, 0.004, pixelSpan))
  let board = 0.8 * own + 0.4 * noise(0.7 * along, 3.0 * a, 3.0 * b)
  let shade = (0.84 + 0.20 * rings + 0.12 * fibre + 0.20 * board - 0.38 * pore) * (1.0 - 0.72 * seam)
  red = red * shade
  green = green * shade * (0.96 + 0.05 * rings)
  blue = blue * shade * (0.90 + 0.10 * rings)
  roughness = clamp(roughness + 0.10 * (1.0 - rings) + 0.18 * pore + 0.09 * board, 0.12, 1.0)
  coat = coat * (1.0 - 0.55 * pore)
  coatRoughness = clamp(coatRoughness + 0.12 * ease(0.0, 0.6, noise(8.0 * x, 8.0 * y, 8.0 * z)), 0.02, 1.0)

# ---------------------------------------------------------------------------
# 3. Breakwater-Calibrated Automotive & Industrial Paints
# ---------------------------------------------------------------------------

func paintMarkIVRed*(): Finish =
  ## Le Mans Mark IV crimson clearcoat (`vec3(0.26, 0.014, 0.008)`, mirror `coat = 1.0`).
  enamel(
    vec3(0.26'f32, 0.014'f32, 0.008'f32),
    metal = 0.24'f32,
    roughness = 0.14'f32,
    coat = 1.0'f32,
    coatRoughness = 0.018'f32,
  )

func paintCrimson*(): Finish =
  ## Breakwater rescue crimson coach paint (`vec3(0.201, 0.024, 0.012)` with `coachPaint`).
  enamel(
    vec3(0.201'f32, 0.024'f32, 0.012'f32),
    metal = 0.24'f32,
    roughness = 0.219'f32,
    coat = 0.96'f32,
    coatRoughness = 0.097'f32,
  ).coachPaint

func paintNavy*(): Finish =
  ## Deep marine/industrial navy clearcoat lacquer in calibrated linear RGB.
  enamel(
    vec3(0.012'f32, 0.028'f32, 0.085'f32),
    metal = 0.22'f32,
    roughness = 0.20'f32,
    coat = 0.94'f32,
    coatRoughness = 0.075'f32,
  ).coachPaint

func paintRacingGreen*(): Finish =
  ## Classic deep British Racing Green clearcoat lacquer.
  enamel(
    vec3(0.011'f32, 0.068'f32, 0.028'f32),
    metal = 0.20'f32,
    roughness = 0.18'f32,
    coat = 0.96'f32,
    coatRoughness = 0.045'f32,
  ).coachPaint

func paintSlateBlue*(): Finish =
  ## Desaturated steel-slate industrial equipment enamel.
  enamel(
    vec3(0.055'f32, 0.092'f32, 0.135'f32),
    metal = 0.26'f32,
    roughness = 0.24'f32,
    coat = 0.85'f32,
    coatRoughness = 0.10'f32,
  ).coachPaint

func paintWarmWhite*(): Finish =
  ## Calibrated warm ivory-white coach lacquer (never blows out highlights under sunlight).
  enamel(
    vec3(0.62'f32, 0.59'f32, 0.53'f32),
    metal = 0.08'f32,
    roughness = 0.24'f32,
    coat = 0.82'f32,
    coatRoughness = 0.08'f32,
  ).coachPaint

func paintMatteBlack*(): Finish =
  ## Satin-matte charcoal black hardware coating (preserves specular & shadow detail).
  enamel(
    vec3(0.018'f32, 0.019'f32, 0.021'f32),
    metal = 0.12'f32,
    roughness = 0.52'f32,
    coat = 0.08'f32,
    coatRoughness = 0.28'f32,
  )

# ---------------------------------------------------------------------------
# 4. Breakwater-Calibrated Metals
# ---------------------------------------------------------------------------

func brushedAluminum*(): Finish =
  ## Breakwater directional brushed aluminum alloy (`brushedStock`).
  enamel(
    vec3(0.48'f32, 0.503'f32, 0.51'f32),
    metal = 0.965'f32,
    roughness = 0.173'f32,
  ).brushedStock

func machinedSteel*(): Finish =
  ## Breakwater turned structural steel with subtle lathe rings & handling oil (`turnedSteel`).
  enamel(
    vec3(0.154'f32, 0.181'f32, 0.197'f32),
    metal = 0.94'f32,
    roughness = 0.204'f32,
  ).turnedSteel

func chromeTrim*(): Finish =
  ## Mirror-polished bright chrome trim and hydraulic piston rod plating.
  enamel(
    vec3(0.76'f32, 0.78'f32, 0.80'f32),
    metal = 0.99'f32,
    roughness = 0.045'f32,
  )

func agedBrass*(): Finish =
  ## Breakwater warm brushed brass fittings and architectural hardware (`brushedStock`).
  enamel(
    vec3(0.562'f32, 0.304'f32, 0.109'f32),
    metal = 0.955'f32,
    roughness = 0.192'f32,
  ).brushedStock

func castIron*(): Finish =
  ## Dark sand-cast oxidized iron for heavy housings, blocks, and counterweights (`sandCast`).
  enamel(
    vec3(0.051'f32, 0.060'f32, 0.068'f32),
    metal = 0.84'f32,
    roughness = 0.42'f32,
  ).sandCast

# ---------------------------------------------------------------------------
# 5. Architectural & Ground Finishes
# ---------------------------------------------------------------------------

func rawConcrete*(): Finish =
  ## Poured architectural/industrial concrete slab with coarse mineral grain (`sandCast`).
  enamel(
    vec3(0.24'f32, 0.235'f32, 0.222'f32),
    metal = 0.0'f32,
    roughness = 0.86'f32,
  ).sandCast

func slabPaving*(joints = 3.6'f32; tone = vec3(0.24, 0.235, 0.222)): Finish =
  ## Old cast concrete in square slabs, with joints every `joints` metres,
  ## cracks, stains and tyre marks. For floors whose local units are metres.
  if not (joints > 0.2'f32 and isFinite(joints)):
    raise newException(ValueError, "Slab joints need a spacing over 0.2 metres")
  enamel(tone, metal = 0.0'f32, roughness = 0.88'f32).withSurface(paletteSlabs, [joints, 0'f32, 0'f32, 0'f32])

func weatheredAsphalt*(): Finish =
  ## Sunlit weathered paddock/road asphalt tarmac with mineral aggregate sparkle.
  enamel(
    vec3(0.082'f32, 0.086'f32, 0.092'f32),
    metal = 0.02'f32,
    roughness = 0.76'f32,
  ).withSurface(paletteAsphaltDry)

func wetAsphalt*(): Finish =
  ## Rain-slicked dark asphalt with reflective standing-water sheen.
  enamel(
    vec3(0.032'f32, 0.035'f32, 0.040'f32),
    metal = 0.02'f32,
    roughness = 0.28'f32,
    coat = 0.82'f32,
    coatRoughness = 0.045'f32,
  ).withSurface(paletteAsphaltWet)

func warmOak*(grain = 0): Finish =
  ## Warm satin-oiled oak with growth rings and pores. `grain` is the local axis
  ## the boards run along: 0 for X, 1 for Y (legs, posts), 2 for Z.
  if grain notin 0..2: raise newException(ValueError, "Oak grain runs along axis 0, 1 or 2")
  result = enamel(
    vec3(0.185'f32, 0.105'f32, 0.048'f32),
    metal = 0.0'f32,
    roughness = 0.44'f32,
    coat = 0.28'f32,
    coatRoughness = 0.18'f32,
  )
  when not defined(sculptPristine):
    var axis = [0'f32, 0'f32, 0'f32, 0'f32]
    axis[grain] = 1
    result = result.withSurface(paletteOak, axis)

func plasterWall*(): Finish =
  ## Warm matte lime plaster interior wall calibrated to avoid white highlight clipping.
  enamel(
    vec3(0.56'f32, 0.515'f32, 0.445'f32),
    metal = 0.0'f32,
    roughness = 0.88'f32,
  )

func ceramicWhite*(): Finish =
  ## Glazed warm-white stoneware/porcelain ceramic with crisp clear glaze.
  enamel(
    vec3(0.74'f32, 0.72'f32, 0.68'f32),
    metal = 0.0'f32,
    roughness = 0.18'f32,
    coat = 0.92'f32,
    coatRoughness = 0.045'f32,
  )

# ---------------------------------------------------------------------------
# 6. Automotive Optics & Rubber
# ---------------------------------------------------------------------------

func rubberTire*(): Finish =
  ## Calibrated vulcanized tire rubber (`vec3(0.016, 0.018, 0.020)`, matte-satin grip).
  enamel(
    vec3(0.016'f32, 0.018'f32, 0.020'f32),
    metal = 0.02'f32,
    roughness = 0.64'f32,
  )

func smokedGlass*(): Finish =
  ## Tinted automotive/architectural smoked glass (`ior = 1.52`, high clear reflection).
  enamel(
    vec3(0.045'f32, 0.068'f32, 0.082'f32),
    metal = 0.0'f32,
    roughness = 0.04'f32,
    coat = 0.96'f32,
    coatRoughness = 0.02'f32,
    refract = 0.78'f32,
    ior = 1.52'f32,
  )

func clearGlass*(): Finish =
  ## Optical clear soda-lime/crown glass (`ior = 1.52`, `abbe = 54.0` dispersion).
  enamel(
    vec3(0.95'f32, 0.98'f32, 0.99'f32),
    metal = 0.0'f32,
    roughness = 0.02'f32,
    coat = 0.98'f32,
    coatRoughness = 0.015'f32,
    refract = 0.94'f32,
    ior = 1.52'f32,
    abbe = 54.0'f32,
  )

func tintedGlass*(opacity = 0.60'f32): Finish =
  ## Calibrated reflective tinted architectural/automotive glazing (`opacity = 0.60` default,
  ## `coat = 1.0`, `ior = 1.52`). Reads as real reflective dark glass instead of hollow `0.18`.
  if not isFinite(opacity) or opacity < 0'f32 or opacity > 1'f32:
    raise newException(ValueError, "tintedGlass requires opacity in [0, 1]")
  enamel(
    vec3(0.008'f32, 0.020'f32, 0.030'f32),
    metal = 0.08'f32,
    roughness = 0.014'f32,
    coat = 1.0'f32,
    coatRoughness = 0.008'f32,
    ior = 1.52'f32,
  ).coated(opacity = opacity)

func opticalLensGlass*(opacity = 0.34'f32): Finish =
  ## Calibrated clear optical polycarbonate/crown cover glass (`opacity = 0.34` default,
  ## `coat = 1.0`, `ior = 1.54`, `abbe = 54.0`) with crisp specular highlights over recessed optics.
  if not isFinite(opacity) or opacity < 0'f32 or opacity > 1'f32:
    raise newException(ValueError, "opticalLensGlass requires opacity in [0, 1]")
  enamel(
    vec3(0.020'f32, 0.030'f32, 0.050'f32),
    metal = 0.04'f32,
    roughness = 0.008'f32,
    coat = 1.0'f32,
    coatRoughness = 0.004'f32,
    ior = 1.54'f32,
    abbe = 54.0'f32,
  ).coated(opacity = opacity)

# ---------------------------------------------------------------------------
# 7. Calibrated Volumetric Media & Optical-Depth Helpers
# ---------------------------------------------------------------------------

func opticalDepth*(density, thicknessM: float32): float32 {.inline.} =
  ## Dimensionless optical depth `tau = sigma_t * L` (transmittance `T = exp(-tau)`).
  ## Aim for `tau` in `0.2..0.7` for readable sunlit dust/mist; `tau > 2.5` becomes an opaque wall.
  if not isFinite(density) or density < 0'f32:
    raise newException(ValueError, "opticalDepth requires finite nonnegative density (1/m)")
  if not isFinite(thicknessM) or thicknessM < 0'f32:
    raise newException(ValueError, "opticalDepth requires finite nonnegative thicknessM")
  density * thicknessM

func calibratedDustDensity*(targetTau = 0.45'f32,
                            cloudThicknessM = 1.8'f32,
                            overlappingLayers = 1): float32 {.inline.} =
  ## Compute a safe extinction coefficient `sigma_t` (1/m) for volumetric dust clouds so
  ## `opticalDepth(sigma_t, cloudThicknessM * overlappingLayers) == min(targetTau, 2.2)`.
  ## Prevents accidentally stacking high densities across overlapping volumes into a grey wall.
  if not isFinite(targetTau) or targetTau < 0'f32:
    raise newException(ValueError, "calibratedDustDensity requires finite nonnegative targetTau")
  if not isFinite(cloudThicknessM) or cloudThicknessM <= 0'f32:
    raise newException(ValueError, "calibratedDustDensity requires positive finite cloudThicknessM")
  if overlappingLayers < 1:
    raise newException(ValueError, "calibratedDustDensity requires overlappingLayers >= 1")
  let safeTau = min(targetTau, 2.2'f32)
  safeTau / (cloudThicknessM * float32(overlappingLayers))

# ---------------------------------------------------------------------------
# 8. Physically Grounded Procedural Cloud Skies & Atmosphere
# ---------------------------------------------------------------------------

func sunDirFromAngles*(azimuthDeg, altitudeDeg: float32): Vec3 {.inline, noSideEffect, raises: [].} =
  ## Unit direction pointing toward the sun in world coordinates (`azimuth 0 = -Z`, `+90 = +X`).
  let az = degToRad(azimuthDeg)
  let el = degToRad(altitudeDeg)
  let c = cos(el)
  safeUnit(vec3(sin(az) * c, sin(el), -cos(az) * c), vec3(0'f32, 1'f32, 0'f32))

proc lateAfternoonCloudSky*(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  ## Low golden-afternoon procedural cloud sky (azimuth -119 deg, altitude 24 deg).
  ## Paints natural bright/dark cloud ribbons into glossy clearcoat, metal, water, and glass
  ## without needing synthetic studio light cards.
  discard tick
  let d = safeUnit(ray.rawVec3, vec3(0'f32, 1'f32, 0'f32))
  let h = d[1]
  if h < 0'f32:
    return lerp(vec3(0.41'f32, 0.42'f32, 0.45'f32), vec3(0.035'f32, 0.039'f32, 0.043'f32), smoothstep(0'f32, 0.11'f32, -h))
  const sun = sunDirFromAngles(-119'f32, 24'f32)
  const horizon = vec3(1.05'f32, 1.14'f32, 1.24'f32)
  const zenith = vec3(0.16'f32, 0.237'f32, 0.357'f32)
  let a = max(0'f32, dot(d, sun))
  let view = lerp(zenith, horizon, exp(-h * 5.8'f32))
  let p = (d + eye.rawVec3 * (1'f32 / 2400'f32)) * (1.42'f32 / (h + 0.16'f32))
  let layer = fbm3(vec3(p[0], p[1] * 2.5'f32, p[2] * 1.9'f32), 5, 38'u32)
  let bank = smoothstep(-0.15'f32, 0.16'f32, layer) * smoothstep(0.025'f32, 0.22'f32, h)
  let light = vec3(1.0'f32, 0.783'f32, 0.566'f32)
  let haze = light * (0.46'f32 * a * a + 1.05'f32 * pow(a, 13'f32) + 4.4'f32 * pow(a, 135'f32))
  let silver = light * (pow(a, 6'f32) * 1.7'f32)
  let cloud = (vec3(0.98'f32, 1.026'f32, 1.12'f32) + silver) * clamp(1'f32 - 1.4'f32 * layer, 0.28'f32, 1.3'f32)
  lerp(view, cloud, bank) + haze * (1'f32 - 0.6'f32 * bank)

proc overcastCloudSky*(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  ## Soft cool high-contrast procedural overcast cloud deck for studio-free daylight.
  ## Preserves crisp light/dark sky-break reflections across curved paint, metal, and glass.
  discard tick
  let d = safeUnit(ray.rawVec3, vec3(0'f32, 1'f32, 0'f32))
  let h = d[1]
  if h < 0'f32:
    return lerp(vec3(0.34'f32, 0.36'f32, 0.39'f32), vec3(0.040'f32, 0.044'f32, 0.050'f32), smoothstep(0'f32, 0.14'f32, -h))
  const softSun = sunDirFromAngles(-35'f32, 48'f32)
  const horizon = vec3(0.86'f32, 0.90'f32, 0.95'f32)
  const zenith = vec3(0.32'f32, 0.37'f32, 0.44'f32)
  let a = max(0'f32, dot(d, softSun))
  let view = lerp(zenith, horizon, exp(-h * 4.2'f32))
  let p = (d + eye.rawVec3 * (1'f32 / 2600'f32)) * (1.65'f32 / (h + 0.22'f32))
  let deck = fbm3(vec3(p[0] * 1.1'f32, p[1] * 2.0'f32, p[2] * 1.35'f32), 5, 71'u32)
  let wisps = fbm3(vec3(p[0] * 2.6'f32, p[1] * 3.1'f32, p[2] * 2.8'f32), 3, 113'u32)
  let cover = smoothstep(-0.35'f32, 0.28'f32, deck + 0.22'f32 * wisps) * smoothstep(0.015'f32, 0.18'f32, h)
  let shade = clamp(0.92'f32 - 1.15'f32 * deck + 0.28'f32 * wisps, 0.26'f32, 1.32'f32)
  let breakGlow = vec3(0.96'f32, 0.98'f32, 1.02'f32) * (0.18'f32 * a * a + 0.28'f32 * pow(a, 5'f32))
  let cloud = vec3(0.88'f32, 0.92'f32, 0.97'f32) * shade + breakGlow * (1'f32 - 0.45'f32 * cover)
  lerp(view, cloud, cover)

proc goldenSunsetCloudSky*(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  ## Low golden-sunset procedural cloud sky (azimuth 112 deg, altitude 11 deg) with deep
  ## twilight indigo zenith, warm horizon glow, and copper-lit altocumulus cloud undersides.
  discard tick
  let d = safeUnit(ray.rawVec3, vec3(0'f32, 1'f32, 0'f32))
  let h = d[1]
  if h < 0'f32:
    return lerp(vec3(0.36'f32, 0.22'f32, 0.15'f32), vec3(0.025'f32, 0.022'f32, 0.028'f32), smoothstep(0'f32, 0.12'f32, -h))
  const sun = sunDirFromAngles(112'f32, 11'f32)
  const horizon = vec3(1.38'f32, 0.68'f32, 0.34'f32)
  const zenith = vec3(0.065'f32, 0.095'f32, 0.21'f32)
  let a = max(0'f32, dot(d, sun))
  let view = lerp(zenith, horizon, exp(-h * 6.4'f32))
  let p = (d + eye.rawVec3 * (1'f32 / 2200'f32)) * (1.35'f32 / (h + 0.14'f32))
  let layer = fbm3(vec3(p[0] * 1.4'f32, p[1] * 2.8'f32, p[2] * 1.7'f32), 5, 149'u32)
  let bank = smoothstep(-0.18'f32, 0.20'f32, layer) * smoothstep(0.02'f32, 0.20'f32, h)
  let sunWarm = vec3(1.15'f32, 0.56'f32, 0.22'f32)
  let haze = sunWarm * (0.55'f32 * a * a + 1.35'f32 * pow(a, 10'f32) + 5.2'f32 * pow(a, 110'f32))
  let belly = vec3(0.24'f32, 0.21'f32, 0.32'f32)
  let rim = vec3(1.85'f32, 0.92'f32, 0.38'f32) * (0.35'f32 + 1.35'f32 * pow(a, 4'f32))
  let litFactor = clamp(0.85'f32 - 1.35'f32 * layer, 0.08'f32, 1.0'f32)
  let cloud = lerp(belly, rim, litFactor)
  lerp(view, cloud, bank) + haze * (1'f32 - 0.55'f32 * bank)

proc applyPhysicalAtmosphere*(
    light: var Lighting,
    sunAzimuthDeg = -119'f32,
    sunAltitudeDeg = 24'f32,
    hazeStartM = 10.0'f32,
    sky: Environment = lateAfternoonCloudSky,
    bounces = 3
) =
  ## Configure physically grounded exterior sunlight, procedural cloud sky reflections,
  ## `fmAgX` filmic highlight roll-off, calibrated bloom/halation/grain, distance haze,
  ## and multi-bounce GI (`bounces >= 3`) directly on `light` (`Studio` / `Lighting`).
  if not isFinite(sunAzimuthDeg) or not isFinite(sunAltitudeDeg):
    raise newException(ValueError, "applyPhysicalAtmosphere requires finite sun angles")
  if not isFinite(hazeStartM) or hazeStartM < 0'f32:
    raise newException(ValueError, "applyPhysicalAtmosphere requires finite nonnegative hazeStartM")
  let safeBounces = clamp(bounces, 3, 8)
  let resolvedSky = if sky != nil: sky else: lateAfternoonCloudSky
  let sunDir = sunDirFromAngles(sunAzimuthDeg, sunAltitudeDeg)

  # Adapt solar irradiance and Planckian Kelvin smoothly to solar elevation.
  let (sunEnergy, sunKelvin) =
    if sunAltitudeDeg <= 24'f32:
      let t = smoothstep(6'f32, 24'f32, sunAltitudeDeg)
      (
        lerp(vec3(6.4'f32, 3.1'f32, 1.4'f32), vec3(7.2'f32, 5.26'f32, 3.52'f32), t),
        lerp(3200'f32, 4480'f32, t),
      )
    else:
      let t = smoothstep(24'f32, 55'f32, sunAltitudeDeg)
      (
        lerp(vec3(7.2'f32, 5.26'f32, 3.52'f32), vec3(9.6'f32, 8.8'f32, 7.9'f32), t),
        lerp(4480'f32, 5600'f32, t),
      )

  let sun = sunlight(Direction[World](sunDir), sunEnergy, degrees(1.7'f32))
  light.useMeshLights = true
  light.diffuseBounces = safeBounces
  light.sun = sun
  light.keyDir = sunDir
  light.environment = resolvedSky
  light.bounceSky = true
  light.sunKelvin = sunKelvin
  light.film = fmAgX
  light.exposure = 1.04'f32
  light.bloom = 0.045'f32
  light.halation = 0.014'f32
  light.grain = 0.008'f32
  light.vignette = 0.22'f32
  light.contactRange = 0.72'f32
  light.extinction = vec3(0.006'f32, 0.0068'f32, 0.0078'f32)
  light.hazeStart = hazeStartM
  light.horizon = vec3(1.05'f32, 1.14'f32, 1.24'f32)
  light.zenith = vec3(0.16'f32, 0.237'f32, 0.357'f32)
  light.shadeReflections = true
  light.stratifyLens = true
