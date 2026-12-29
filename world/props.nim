## Hero prop library for the shared sets.
## Includes Cairo-typeset readable screens/documents/chronometers, domestic props,
## archival props, ship switches, and world vehicles (Downtown Transit Pod & Cargo Drone).

import std/math
import sculpt/letterpress
import ./materials

# ---------------------------------------------------------------------------
# Pre-baked Cairo Letterpress Plates (zero-allocation thread-safe sampling)
# ---------------------------------------------------------------------------

var
  plateChalk1*:     Plate[1024, 512]   # Sc. 2: LEVY / STANDING / NOTICE
  plateChalk2*:     Plate[1024, 512]   # Sc. 9: APPOINTMENT / CONSENT
  plateCharter*:    Plate[1024, 1536]  # Sc. 20: APPROVED MISSION CHARTER
  plateChrono96*:   Plate[512, 256]    # Sc. 16: 96:14:08
  plateChrono71*:   Plate[512, 256]    # Sc. 20: 71:59:00
  plateScale218*:   Plate[512, 256]    # Sc. 32: 2.18 KG
  plateMonograph*:  Plate[512, 768]    # Sc. 13/25/26/33: ON SPEAKING FOR THE UNASKED
  plateArchive*:    Plate[512, 768]    # Sc. 29: 16-year-old review / NOTED / FILED
  platesReady = false

proc initWorldPlates*() =
  if platesReady: return
  platesReady = true

  plateChalk1.typeset([
    Line(text: "LEVY  /  STANDING  /  NOTICE", family: "Liberation Serif",
         centre: 512, baseline: 265, size: 64, bold: true)
  ])
  plateChalk2.typeset([
    Line(text: "APPOINTMENT", family: "Liberation Serif", centre: 512, baseline: 200, size: 68, bold: true),
    Line(text: "CONSENT",     family: "Liberation Serif", centre: 512, baseline: 340, size: 68, bold: true)
  ])
  plateCharter.typeset([
    Line(text: "APPROVED MISSION CHARTER", family: "Liberation Sans", centre: 512, baseline: 170, size: 52, bold: true),
    Line(text: "PUBLIC DISTRIBUTION", family: "Liberation Mono", centre: 512, baseline: 238, size: 32),
    Line(text: "...speaking with the unified purpose of our world,", family: "Liberation Serif", centre: 512, baseline: 440, size: 34),
    Line(text: "the crossing extends an assured greeting across", family: "Liberation Serif", centre: 512, baseline: 500, size: 34),
    Line(text: "the dark, carrying the settled consensus of our", family: "Liberation Serif", centre: 512, baseline: 560, size: 34),
    Line(text: "peoples toward a shared future...", family: "Liberation Serif", centre: 512, baseline: 620, size: 34),
    Line(text: "ADVISING SCHOLAR: PROF. EDRIN VALE", family: "Liberation Sans", centre: 512, baseline: 910, size: 38, bold: true),
    Line(text: "VERSION 4.1  --  FINAL RELEASE", family: "Liberation Mono", centre: 512, baseline: 1320, size: 28),
    Line(text: "ISSUED FOR PRESS DISTRIBUTION", family: "Liberation Mono", centre: 512, baseline: 1370, size: 26)
  ])
  plateChrono96.typeset([
    Line(text: "96:14:08", family: "Liberation Mono", centre: 256, baseline: 162, size: 96, bold: true)
  ])
  plateChrono71.typeset([
    Line(text: "71:59:00", family: "Liberation Mono", centre: 256, baseline: 162, size: 96, bold: true)
  ])
  plateScale218.typeset([
    Line(text: "2.18 KG", family: "Liberation Mono", centre: 256, baseline: 158, size: 88, bold: true),
    Line(text: "LIMIT 2.40 KG", family: "Liberation Mono", centre: 256, baseline: 222, size: 28)
  ])
  plateMonograph.typeset([
    Line(text: "ON SPEAKING", family: "Liberation Serif", centre: 256, baseline: 220, size: 46, bold: true),
    Line(text: "FOR THE", family: "Liberation Serif", centre: 256, baseline: 280, size: 42),
    Line(text: "UNASKED", family: "Liberation Serif", centre: 256, baseline: 345, size: 52, bold: true),
    Line(text: "E. VALE", family: "Liberation Serif", centre: 256, baseline: 520, size: 36)
  ])
  plateArchive.typeset([
    Line(text: "BASIN REVIEW BOARD", family: "Liberation Mono", centre: 256, baseline: 140, size: 28, bold: true),
    Line(text: "adequately represented.", family: "Liberation Serif", centre: 256, baseline: 330, size: 36, italic: true),
    Line(text: "CORIN DACE -- DISSENT", family: "Liberation Mono", centre: 256, baseline: 490, size: 26),
    Line(text: "NOTED / FILED", family: "Liberation Sans", centre: 256, baseline: 610, size: 44, bold: true)
  ])

# ---------------------------------------------------------------------------
# Letterpress Surface Shaders
# ---------------------------------------------------------------------------

proc chalk1Shader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  let ink = plateChalk1.coverage(p.u * 1024.0'f32, (1.0'f32 - p.v) * 512.0'f32)
  let dust = fbm3(p.local.rawVec3 * 38.0'f32, 3, 17'u32) * 0.5'f32 + 0.5'f32
  let wipe = fbm3(vec3(p.u * 5.5'f32, p.v * 18.0'f32, 1.3'f32), 3, 41'u32) * 0.5'f32 + 0.5'f32
  let board = vec3(0.026'f32, 0.036'f32, 0.033'f32) * (0.76'f32 + 0.42'f32 * dust) +
              vec3(0.032'f32, 0.031'f32, 0.027'f32) * smoothstep(0.45'f32, 0.85'f32, wipe)
  let chalk = vec3(0.88'f32, 0.85'f32, 0.77'f32) * (0.76'f32 + 0.28'f32 * dust)
  s.dye = clampColor(board + (chalk - board) * ink)

proc chalk2Shader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  let ink = plateChalk2.coverage(p.u * 1024.0'f32, (1.0'f32 - p.v) * 512.0'f32)
  let dust = noise3(p.local.rawVec3 * 45.0'f32)
  let board = vec3(0.032'f32, 0.042'f32, 0.038'f32) * (0.82'f32 + 0.34'f32 * dust)
  let chalk = vec3(0.84'f32, 0.81'f32, 0.74'f32) * (0.78'f32 + 0.25'f32 * dust)
  let underline = if (abs(p.v - 0.56'f32) < 0.012'f32 or abs(p.v - 0.29'f32) < 0.012'f32) and
                     p.u > 0.26'f32 and p.u < 0.74'f32: 0.85'f32 else: 0.0'f32
  s.dye = clampColor(board + (chalk - board) * max(ink, underline))

proc charterTerminalShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  let text = plateCharter.coverage(p.u * 1024.0'f32, (1.0'f32 - p.v) * 1536.0'f32)
  let headerBar = if p.v > 0.80'f32: 1.0'f32 else: 0.0'f32
  let ruleLine = if abs(p.v - 0.80'f32) < 0.004'f32 or abs(p.v - 0.18'f32) < 0.003'f32: 1.0'f32 else: 0.0'f32
  let bg = vec3(0.58'f32, 0.70'f32, 0.84'f32) * (0.92'f32 - 0.16'f32 * headerBar)
  let fg = vec3(0.015'f32, 0.025'f32, 0.045'f32)
  let mask = max(text, ruleLine * 0.55'f32)
  s.dye = vec3(0.04'f32, 0.05'f32, 0.07'f32)
  s.emission = clampColor(bg + (fg - bg) * mask)
  s.roughness = 0.10'f32

proc charterSlashedShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  ## Corin's graphite-slashed printed charter (Sc. 21, 22, 25).
  let text = plateCharter.coverage(p.u * 1024.0'f32, (1.0'f32 - p.v) * 1536.0'f32)
  let u = p.u
  let v = 1.0'f32 - p.v
  let dx = u - 0.50'f32
  let dy = v - 0.59'f32
  let circle = abs(sqrt(dx * dx * 3.8'f32 + dy * dy * 48.0'f32) - 0.62'f32) < 0.032'f32
  let slash1 = abs((u - 0.22'f32) * 1.4'f32 - (v - 0.30'f32)) < 0.015'f32 and u > 0.18'f32 and u < 0.82'f32 and v > 0.25'f32 and v < 0.44'f32
  let slash2 = abs((0.78'f32 - u) * 1.4'f32 - (v - 0.30'f32)) < 0.015'f32 and u > 0.18'f32 and u < 0.82'f32 and v > 0.25'f32 and v < 0.44'f32
  let bracket = u > 0.09'f32 and u < 0.115'f32 and v > 0.26'f32 and v < 0.44'f32
  let graphite = if circle or slash1 or slash2 or bracket: 0.90'f32 else: 0.0'f32
  let paper = vec3(0.84'f32, 0.84'f32, 0.83'f32)
  let ink = vec3(0.06'f32, 0.06'f32, 0.07'f32)
  s.dye = clampColor(paper + (ink - paper) * max(text * 0.88'f32, graphite))

proc chrono96Shader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  let d = plateChrono96.coverage(p.u * 512.0'f32, (1.0'f32 - p.v) * 256.0'f32)
  s.dye = vec3(0.02'f32, 0.03'f32, 0.04'f32)
  s.emission = vec3(0.01'f32, 0.015'f32, 0.02'f32) + vec3(3.4'f32, 3.8'f32, 4.3'f32) * d

proc chrono71Shader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  let d = plateChrono71.coverage(p.u * 512.0'f32, (1.0'f32 - p.v) * 256.0'f32)
  s.dye = vec3(0.02'f32, 0.03'f32, 0.04'f32)
  s.emission = vec3(0.01'f32, 0.015'f32, 0.02'f32) + vec3(3.4'f32, 3.8'f32, 4.3'f32) * d

proc scale218Shader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  let d = plateScale218.coverage(p.u * 512.0'f32, (1.0'f32 - p.v) * 256.0'f32)
  s.dye = vec3(0.02'f32, 0.03'f32, 0.03'f32)
  s.emission = vec3(0.02'f32, 0.04'f32, 0.05'f32) + vec3(1.8'f32, 3.2'f32, 3.6'f32) * d

proc monographCoverShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  let ink = plateMonograph.coverage(p.u * 512.0'f32, (1.0'f32 - p.v) * 768.0'f32)
  let tooth = noise3(p.local.rawVec3 * 80.0'f32)
  let base = s.dye * (0.82'f32 + 0.25'f32 * tooth)
  let textCol = vec3(0.06'f32, 0.04'f32, 0.03'f32)
  s.dye = clampColor(base + (textCol - base) * ink * 0.85'f32)

proc archivePageShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  let ink = plateArchive.coverage(p.u * 512.0'f32, (1.0'f32 - p.v) * 768.0'f32)
  let v = 1.0'f32 - p.v
  let isStamp = v > 0.72'f32
  let aged = vec3(0.68'f32, 0.58'f32, 0.40'f32) * (0.86'f32 + 0.18'f32 * noise3(p.local.rawVec3 * 60.0'f32))
  let col = if isStamp: vec3(0.46'f32, 0.09'f32, 0.06'f32) else: vec3(0.08'f32, 0.07'f32, 0.06'f32)
  s.dye = clampColor(aged + (col - aged) * ink * 0.88'f32)

proc fourBeatWaveformShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  ## Intercepted signal: eerie 4-beat symmetrical pulse spikes on dark grid (Sc. 3 & 16).
  let u = p.u
  let v = 1.0'f32 - p.v
  let t = secs(p.tick)
  let gridX = abs(sin(u * Turn * 8.0'f32))
  let gridY = abs(sin(v * Turn * 4.0'f32))
  let grid = ease(0.08'f32, 0.008'f32, min(gridX, gridY)) * 0.22'f32
  let shift = u - 0.18'f32 + t * 0.18'f32
  let localX = shift - floor((shift + 0.25'f32) / 1.15'f32) * 1.15'f32
  let nearest = clamp(round(localX / 0.18'f32), 0.0'f32, 3.0'f32) * 0.18'f32
  let spike = 1.0'f32 / (1.0'f32 + pow(abs(localX - nearest) * 115.0'f32, 2.0'f32))
  let traceY = 0.78'f32 - 0.56'f32 * spike
  let trace = 1.0'f32 / (1.0'f32 + pow(abs(v - traceY) / (0.012'f32 + 0.035'f32 * spike), 2.0'f32))
  let topBar = if v < 0.10'f32: 1.0'f32 else: 0.0'f32
  s.dye = vec3(0.015'f32, 0.022'f32, 0.030'f32)
  s.emission = clampColor(
    vec3(0.24'f32, 0.64'f32, 0.82'f32) * (grid + 0.04'f32) +
    vec3(0.78'f32, 0.96'f32, 0.88'f32) * (trace * 2.4'f32) +
    vec3(0.95'f32, 0.46'f32, 0.09'f32) * (topBar * 0.85'f32)
  )

# ---------------------------------------------------------------------------
# Reusable Hero Prop Geometry
# ---------------------------------------------------------------------------

let
  cupBodyMesh = revolve(@[
    (0.0'f32, 0.004'f32), (0.030'f32, 0.004'f32), (0.032'f32, 0.0'f32),
    (0.036'f32, 0.0'f32), (0.043'f32, 0.014'f32), (0.044'f32, 0.052'f32),
    (0.042'f32, 0.095'f32), (0.039'f32, 0.096'f32), (0.037'f32, 0.088'f32),
    (0.038'f32, 0.018'f32), (0.031'f32, 0.012'f32), (0.0'f32, 0.012'f32)
  ], 44)
  cupHandleMesh = sweep(proc(v: float32): Point[Local] =
    localPoint(-0.040'f32 - 0.028'f32 * sin(Turn * 0.5'f32 * v),
               0.052'f32 + 0.028'f32 * cos(Turn * 0.5'f32 * v), 0.0'f32),
    0.0052'f32, 24, 10)
  brothDiscMesh = revolve(@[(0.037'f32, 0.078'f32), (0.0'f32, 0.078'f32)], 32)
  bowlMesh = revolve(@[
    (0.0'f32, 0.0'f32), (0.048'f32, 0.0'f32), (0.082'f32, 0.032'f32),
    (0.092'f32, 0.068'f32), (0.086'f32, 0.070'f32), (0.074'f32, 0.032'f32),
    (0.042'f32, 0.010'f32), (0.0'f32, 0.010'f32)
  ], 36)
  penBarrelMesh = revolve(@[
    (0.0'f32, -0.075'f32), (0.0042'f32, -0.075'f32), (0.0048'f32, 0.035'f32),
    (0.0040'f32, 0.064'f32), (0.0'f32, 0.064'f32)
  ], 20)
  penNibMesh = revolve(@[(0.0038'f32, -0.075'f32), (0.0005'f32, -0.093'f32)], 16)
  lampShadeMesh = revolve(@[
    (0.0'f32, 0.112'f32), (0.052'f32, 0.112'f32), (0.095'f32, 0.088'f32),
    (0.158'f32, 0.008'f32), (0.162'f32, 0.0'f32), (0.150'f32, 0.0'f32),
    (0.088'f32, 0.082'f32), (0.048'f32, 0.104'f32), (0.0'f32, 0.104'f32)
  ], 36)
  lampStemMesh = revolve(@[
    (0.0'f32, 0.0'f32), (0.088'f32, 0.0'f32), (0.084'f32, 0.016'f32),
    (0.038'f32, 0.032'f32), (0.014'f32, 0.075'f32), (0.011'f32, 0.285'f32),
    (0.018'f32, 0.305'f32), (0.0'f32, 0.305'f32)
  ], 24)
  podBodyMesh = blockMesh(vec3(2.15'f32, 1.48'f32, 4.65'f32), metres(0.42'f32), 5)

# ---------------------------------------------------------------------------
# Hero Prop Builders
# ---------------------------------------------------------------------------

proc addCeramicCup*(art: var Sculpture, site: Mount, filled = true, inverted = false) =
  let pose = if inverted: moveBy(0.0'f32, 0.0965'f32, 0.0'f32) * pitch(radians(Turn * 0.5'f32))
             else: identity[Local, Local]()
  let m = site.child("ceramicCup", pose)
  assembly art, m:
    part "body", cupBodyMesh, matStoneware
    part "handle", cupHandleMesh, matStoneware
  if filled and not inverted:
    art.put(m, "broth", brothDiscMesh, enamel(vec3(0.055'f32, 0.024'f32, 0.008'f32), 0.04'f32, 0.12'f32, coat = 0.65'f32))

proc addRedPen*(art: var Sculpture, site: Mount, capped = true) =
  let redResin = enamel(vec3(0.42'f32, 0.018'f32, 0.009'f32), 0.12'f32, 0.30'f32, coat = 0.55'f32)
  let m = site.child("redPen", roll(radians(-Turn * 0.25'f32)))
  assembly art, m:
    part "barrel", penBarrelMesh, redResin
    part "clip", unitBox, matAgedBrass, fit(0.0052'f32, 0.042'f32, 0.0'f32, 0.0014'f32, 0.034'f32, 0.0020'f32)
    part "band", unitBox, matAgedBrass, fit(0.0'f32, 0.056'f32, 0.0'f32, 0.0096'f32, 0.004'f32, 0.0096'f32)
  if not capped:
    art.put(m, "nib", penNibMesh, matAgedBrass)

proc addBlackPen*(art: var Sculpture, site: Mount) =
  let blackResin = enamel(vec3(0.025'f32, 0.027'f32, 0.030'f32), 0.12'f32, 0.28'f32, coat = 0.45'f32)
  let m = site.child("blackPen", roll(radians(-Turn * 0.25'f32)))
  assembly art, m:
    part "barrel", penBarrelMesh, blackResin
    part "clip", unitBox, matBrushedAlum, fit(0.0052'f32, 0.042'f32, 0.0'f32, 0.0014'f32, 0.032'f32, 0.0020'f32)

proc addLeatherSatchel*(art: var Sculpture, site: Mount) =
  let leather = enamel(vec3(0.145'f32, 0.064'f32, 0.028'f32), 0.04'f32, 0.62'f32).coated(shader = leatherBlotterShader)
  assembly art, site:
    part "body", blockMesh(vec3(0.39'f32, 0.29'f32, 0.115'f32), metres(0.018'f32), 3), leather, moveBy(0.0'f32, 0.145'f32, 0.0'f32)
    part "flap", blockMesh(vec3(0.395'f32, 0.15'f32, 0.022'f32), metres(0.008'f32), 2), leather, moveBy(0.0'f32, 0.215'f32, 0.058'f32)
    part "clasp", unitBox, matAgedBrass, fit(0.0'f32, 0.155'f32, 0.072'f32, 0.028'f32, 0.034'f32, 0.008'f32)
    repeatAlong "strap", 2, i, moveBy((i.float32 * 2.0'f32 - 1.0'f32) * 0.13'f32, 0.205'f32, 0.068'f32):
      part "belt", unitBox, leather, stretch(0.024'f32, 0.17'f32, 0.006'f32)
      part "buckle", unitBox, matAgedBrass, fit(0.0'f32, -0.05'f32, 0.004'f32, 0.028'f32, 0.018'f32, 0.006'f32)

proc addMonograph*(art: var Sculpture, site: Mount, offprint = false) =
  ## "On Speaking for the Unasked -- E. Vale" (either 14-year-old stapled offprint or cloth-bound edition).
  initWorldPlates()
  let coverMat = if offprint:
    enamel(vec3(0.72'f32, 0.62'f32, 0.42'f32), 0.0'f32, 0.90'f32).coated(shader = monographCoverShader)
  else:
    enamel(vec3(0.14'f32, 0.16'f32, 0.15'f32), 0.02'f32, 0.78'f32).coated(shader = monographCoverShader)
  let thickness = if offprint: 0.006'f32 else: 0.024'f32
  assembly art, site:
    part "pages", unitBox, matPaperWarm, fit(0.0'f32, thickness * 0.5'f32, 0.0'f32, 0.162'f32, thickness, 0.236'f32)
    part "coverTop", unitQuad, coverMat, moveBy(0.0'f32, thickness + 0.0005'f32, 0.0'f32) * pitch(radians(-Turn * 0.25'f32)) * stretch(0.166'f32, 0.240'f32, 1.0'f32)
    part "spine", unitBox, (if offprint: matPaperWarm else: enamel(vec3(0.09'f32, 0.10'f32, 0.095'f32), 0.02'f32, 0.80'f32)),
      fit(-0.083'f32, thickness * 0.5'f32, 0.0'f32, 0.004'f32, thickness + 0.002'f32, 0.240'f32)

proc addCharterSheet*(art: var Sculpture, site: Mount, slashedByCorin = false) =
  initWorldPlates()
  let mat = if slashedByCorin:
    enamel(vec3(0.84'f32, 0.84'f32, 0.82'f32), 0.0'f32, 0.88'f32).coated(shader = charterSlashedShader)
  else:
    matPaperCrisp
  assembly art, site:
    part "sheet", unitQuad, mat, moveBy(0.0'f32, 0.001'f32, 0.0'f32) * pitch(radians(-Turn * 0.25'f32)) * stretch(0.214'f32, 0.296'f32, 1.0'f32)

proc addArchiveFolder*(art: var Sculpture, site: Mount) =
  ## 16-year-old brittle pale-brown review folder with "adequately represented." & Corin's NOTED/FILED dissent.
  initWorldPlates()
  let folderMat = enamel(vec3(0.46'f32, 0.35'f32, 0.21'f32), 0.0'f32, 0.92'f32)
  let pageMat = enamel(vec3(0.72'f32, 0.62'f32, 0.43'f32), 0.0'f32, 0.90'f32).coated(shader = archivePageShader)
  assembly art, site:
    part "folder", unitBox, folderMat, fit(0.0'f32, 0.003'f32, 0.0'f32, 0.24'f32, 0.006'f32, 0.32'f32)
    part "tab", unitBox, folderMat, fit(-0.07'f32, 0.003'f32, -0.168'f32, 0.08'f32, 0.005'f32, 0.018'f32)
    part "draftPage", unitQuad, pageMat, moveBy(0.005'f32, 0.007'f32, 0.004'f32) * pitch(radians(-Turn * 0.25'f32)) * stretch(0.21'f32, 0.29'f32, 1.0'f32)
    part "rustedClip", unitBox, enamel(vec3(0.26'f32, 0.09'f32, 0.04'f32), 0.55'f32, 0.62'f32), fit(-0.082'f32, 0.0085'f32, -0.12'f32, 0.014'f32, 0.002'f32, 0.032'f32)

proc addVisitorBadge*(art: var Sculpture, site: Mount) =
  assembly art, site:
    part "card", blockMesh(vec3(0.056'f32, 0.003'f32, 0.086'f32), metres(0.001'f32), 1), matPaleSlate
    part "stripe", unitBox, matAnodizedSteel, fit(0.0'f32, 0.0018'f32, -0.028'f32, 0.052'f32, 0.0008'f32, 0.012'f32)
    part "clip", unitBox, matBrushedAlum, fit(0.0'f32, 0.003'f32, -0.046'f32, 0.016'f32, 0.004'f32, 0.012'f32)

proc addWallChronometer*(art: var Sculpture, site: Mount, hours71 = false) =
  initWorldPlates()
  let face = enamel(Coal, 0.05'f32, 0.20'f32).coated(shader = (if hours71: chrono71Shader else: chrono96Shader))
  assembly art, site:
    part "frame", blockMesh(vec3(0.56'f32, 0.24'f32, 0.04'f32), metres(0.006'f32), 2), matAnodizedSteel
    part "display", unitQuad, face, moveBy(0.0'f32, 0.0'f32, 0.021'f32) * stretch(0.50'f32, 0.19'f32, 1.0'f32)

proc addDigitalMassScale*(art: var Sculpture, site: Mount, withPouch = true) =
  ## Bay 4 precision scale reading 2.18 KG (limit 2.40 KG, Sc. 32).
  initWorldPlates()
  let readout = enamel(Coal, 0.05'f32, 0.20'f32).coated(shader = scale218Shader)
  assembly art, site:
    part "base", blockMesh(vec3(0.42'f32, 0.065'f32, 0.38'f32), metres(0.008'f32), 2), matAnodizedSteel, moveBy(0.0'f32, 0.0325'f32, 0.0'f32)
    part "plate", blockMesh(vec3(0.36'f32, 0.012'f32, 0.30'f32), metres(0.004'f32), 2), matBrushedAlum, moveBy(0.0'f32, 0.072'f32, -0.02'f32)
    part "bezel", unitBox, matMidSlate, fit(0.0'f32, 0.045'f32, 0.185'f32, 0.22'f32, 0.055'f32, 0.024'f32)
    part "readout", unitQuad, readout, moveBy(0.0'f32, 0.045'f32, 0.198'f32) * stretch(0.18'f32, 0.044'f32, 1.0'f32)
  if withPouch:
    assembly art, site:
      part "pouch", blockMesh(vec3(0.22'f32, 0.085'f32, 0.17'f32), metres(0.032'f32), 3), matBerthFabric, moveBy(0.0'f32, 0.12'f32, -0.02'f32)

proc addTransitCase*(art: var Sculpture, site: Mount) =
  ## Compact dark-slate 2-latch transit case (Sc. 33).
  assembly art, site:
    part "shell", blockMesh(vec3(0.48'f32, 0.16'f32, 0.33'f32), metres(0.018'f32), 3), matCabinSlate, moveBy(0.0'f32, 0.08'f32, 0.0'f32)
    part "handle", unitBox, matAnodizedSteel, fit(0.0'f32, 0.08'f32, 0.178'f32, 0.14'f32, 0.022'f32, 0.024'f32)
    repeatAlong "latch", 2, i, moveBy((i.float32 * 2.0'f32 - 1.0'f32) * 0.14'f32, 0.08'f32, 0.168'f32):
      part "clasp", unitBox, matTitanium, stretch(0.032'f32, 0.028'f32, 0.012'f32)

proc addBrassDeskLamp*(art: var Sculpture, site: Mount, lit = true) =
  let bulbMat = if lit: matWarmBulb else: enamel(vec3(0.55'f32, 0.52'f32, 0.44'f32), 0.0'f32, 0.35'f32)
  assembly art, site:
    part "stem", lampStemMesh, matAgedBrass
    part "shade", lampShadeMesh, matLampGreen, moveBy(0.0'f32, 0.295'f32, 0.0'f32)
    part "rim", torus(0.160'f32, 0.0038'f32, 36, 6), matAgedBrass, moveBy(0.0'f32, 0.296'f32, 0.0'f32)
    part "finial", unitOrb, matAgedBrass, fit(0.0'f32, 0.414'f32, 0.0'f32, 0.014'f32, 0.018'f32, 0.014'f32)
    part "bulb", unitOrb, bulbMat, fit(0.0'f32, 0.305'f32, 0.0'f32, 0.042'f32, 0.036'f32, 0.042'f32)

proc addPendantLamp*(art: var Sculpture, site: Mount, dropM = 1.15'f32, lit = true) =
  let bulbMat = if lit: matWarmBulb else: enamel(vec3(0.35'f32, 0.33'f32, 0.29'f32), 0.0'f32, 0.40'f32)
  assembly art, site:
    part "cord", unitCyl, matWroughtIron, fit(0.0'f32, -dropM * 0.5'f32, 0.0'f32, 0.012'f32, dropM, 0.012'f32)
    part "shade", lampShadeMesh, enamel(vec3(0.14'f32, 0.12'f32, 0.095'f32), 0.35'f32, 0.46'f32), moveBy(0.0'f32, -dropM, 0.0'f32) * stretch(1.45'f32, 1.25'f32, 1.45'f32)
    part "bulb", unitOrb, bulbMat, fit(0.0'f32, -dropM + 0.025'f32, 0.0'f32, 0.052'f32, 0.042'f32, 0.052'f32)

proc addCanteenMeal*(art: var Sculpture, site: Mount) =
  let grain = enamel(vec3(0.24'f32, 0.16'f32, 0.08'f32), 0.0'f32, 0.78'f32)
  let bread = enamel(vec3(0.16'f32, 0.088'f32, 0.038'f32), 0.0'f32, 0.88'f32)
  assembly art, site:
    part "bowl", bowlMesh, matStoneware
    part "grain", unitOrb, grain, fit(0.0'f32, 0.042'f32, 0.0'f32, 0.072'f32, 0.016'f32, 0.072'f32)
    part "bread", blockMesh(vec3(0.12'f32, 0.055'f32, 0.085'f32), metres(0.018'f32), 2), bread, moveBy(0.16'f32, 0.028'f32, 0.02'f32) * yaw(radians(0.28'f32))
    part "saltDish", bowlMesh, matStoneware, moveBy(-0.15'f32, 0.0'f32, -0.05'f32) * stretch(0.45'f32, 0.42'f32, 0.45'f32)

proc addTransmitGuardSwitch*(art: var Sculpture, site: Mount, guardOpen = 0.0'f32, armed = true) =
  ## Sc. 39 climax prop: illuminated primary comms toggle under clear hinged protective guard.
  let glowMat = if armed: matAmberStatus else: matWhiteStatus
  let openAngle = clamp(guardOpen, 0.0'f32, 1.0'f32) * 1.48'f32
  assembly art, site:
    part "bezel", blockMesh(vec3(0.068'f32, 0.014'f32, 0.084'f32), metres(0.003'f32), 2), matAnodizedSteel
    part "well", unitBox, matCabinSlate, fit(0.0'f32, 0.008'f32, 0.0'f32, 0.044'f32, 0.006'f32, 0.056'f32)
    part "toggle", blockMesh(vec3(0.020'f32, 0.028'f32, 0.024'f32), metres(0.003'f32), 2), glowMat, moveBy(0.0'f32, 0.020'f32, 0.0'f32)
    group "hinge", moveBy(0.0'f32, 0.012'f32, -0.036'f32) * pitch(radians(-openAngle)):
      part "pin", unitCyl, matTitanium, roll(radians(Turn * 0.25'f32)) * stretch(0.006'f32, 0.056'f32, 0.006'f32)
      part "coverTop", unitBox, matGuardClear, fit(0.0'f32, 0.032'f32, 0.036'f32, 0.050'f32, 0.0035'f32, 0.072'f32)
      part "coverSideL", unitBox, matGuardClear, fit(-0.025'f32, 0.016'f32, 0.036'f32, 0.0035'f32, 0.032'f32, 0.072'f32)
      part "coverSideR", unitBox, matGuardClear, fit( 0.025'f32, 0.016'f32, 0.036'f32, 0.0035'f32, 0.032'f32, 0.072'f32)
      part "coverFront", unitBox, matGuardClear, fit(0.0'f32, 0.016'f32, 0.072'f32, 0.050'f32, 0.032'f32, 0.0035'f32)

proc addDowntownTransitPod*(art: var Sculpture, site: Mount) =
  ## Sleek unmarked pale-slate rounded pod with seamless dark glass (Sc. 12, 13).
  assembly art, site:
    part "hull", podBodyMesh, matPaleSlate, moveBy(0.0'f32, 0.94'f32, 0.0'f32)
    part "canopy", blockMesh(vec3(1.94'f32, 0.62'f32, 2.85'f32), metres(0.24'f32), 4), matDarkGlass, moveBy(0.0'f32, 1.32'f32, -0.10'f32)
    part "skirt", unitBox, matAnodizedSteel, fit(0.0'f32, 0.26'f32, 0.0'f32, 2.04'f32, 0.18'f32, 4.15'f32)
    repeatAlong "wheel", 4, i, moveBy((if i mod 2 == 0: -0.96'f32 else: 0.96'f32), 0.36'f32, (if i < 2: 1.42'f32 else: -1.42'f32)):
      part "tire", unitCyl, matAnodizedSteel, roll(radians(Turn * 0.25'f32)) * stretch(0.72'f32, 0.24'f32, 0.72'f32)
    part "headBar", unitBox, matWhiteStatus, fit(0.0'f32, 0.74'f32, -2.33'f32, 1.38'f32, 0.045'f32, 0.02'f32)
    part "tailBar", unitBox, matAmberStatus, fit(0.0'f32, 0.78'f32,  2.33'f32, 1.38'f32, 0.038'f32, 0.02'f32)

proc addHeavyCargoDrone*(art: var Sculpture, site: Mount) =
  ## Heavy industrial basin drone carrying slung matte-slate thermal shroud toward gantry (Sc. 22).
  assembly art, site:
    part "chassis", unitBox, matAnodizedSteel, fit(0.0'f32, 0.0'f32, 0.0'f32, 5.4'f32, 0.75'f32, 3.2'f32)
    repeatAlong "boom", 4, i, moveBy((if i mod 2 == 0: -3.2'f32 else: 3.2'f32), 0.15'f32, (if i < 2: 2.1'f32 else: -2.1'f32)):
      part "duct", torus(1.15'f32, 0.16'f32, 24, 8), matMidSlate
      part "hub", unitCyl, matAnodizedSteel, stretch(0.45'f32, 0.35'f32, 0.45'f32)
      part "nav", unitOrb, matAmberStatus, fit(0.0'f32, -0.25'f32, 0.0'f32, 0.14'f32, 0.14'f32, 0.14'f32)
    repeatAlong "cable", 4, i, moveBy((if i mod 2 == 0: -1.6'f32 else: 1.6'f32), -2.2'f32, (if i < 2: 0.9'f32 else: -0.9'f32)):
      part "line", unitCyl, matAnodizedSteel, stretch(0.05'f32, 4.2'f32, 0.05'f32)
    part "shroud", blockMesh(vec3(4.2'f32, 2.2'f32, 3.4'f32), metres(0.28'f32), 2), matThermalCeramic, moveBy(0.0'f32, -5.1'f32, 0.0'f32)
