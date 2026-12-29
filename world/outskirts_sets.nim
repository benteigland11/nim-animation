## Sets 2-6 (Photorealistic Shoot-Ready): Complete Modular Outskirts Interiors.
##   Set 2: Outskirts Lecture Room       (Sc. 2, 9, 30)
##   Set 3: Vale's Office                (Sc. 3, 12, 13, 21, 35, 42)
##   Set 4: Outskirts Library / Records  (Sc. 4, 11, 14, 25, 26, 42b)
##   Set 5: Outskirts Canteen            (Sc. 7, 18, 35)
##   Set 6: Vale's Apartment             (Sc. 8, 29, 33)
## Features plank floorboards, baseboards, multi-pane timber windows, foil-stamped book spines,
## chamfered joinery, chalk sticks/erasers, and authentic exterior sightline apertures.

import std/math
import ./materials, ./props

type
  OfficeState* = enum
    osMorning
    osAfternoon
    osNight
    osCoda

# ---------------------------------------------------------------------------
# Shared Shoot-Ready Organic Millwork, Turned Furniture & Fabric Helpers
# ---------------------------------------------------------------------------

let
  # Turned tapered walnut chair & desk legs (eliminates boxy square posts!)
  chairLegMesh = revolve(@[
    (0.012'f32, 0.0'f32), (0.015'f32, 0.06'f32), (0.018'f32, 0.24'f32),
    (0.023'f32, 0.36'f32), (0.019'f32, 0.40'f32), (0.022'f32, 0.45'f32)
  ], 12)
  deskLegMesh = revolve(@[
    (0.018'f32, 0.0'f32), (0.024'f32, 0.08'f32), (0.028'f32, 0.48'f32),
    (0.036'f32, 0.56'f32), (0.031'f32, 0.62'f32), (0.035'f32, 0.72'f32)
  ], 14)
  # Curved steam-bent oak backrest rail for wooden chairs
  bentwoodSlatMesh = patch(16, 4, proc(u, v: float32): Point[Local] =
    let t = (u - 0.5'f32) * 2.0'f32
    let x = t * 0.205'f32
    let z = -0.052'f32 * (1.0'f32 - t * t)
    let y = (v - 0.5'f32) * 0.082'f32
    localPoint(x, y, z))
  # Curved brass bail drawer pull (swept U-handle)
  brassBailPull = sweep(proc(u: float32): Point[Local] =
    let a = u * PI.float32
    localPoint(-0.044'f32 * cos(a), -0.010'f32 * sin(a), 0.024'f32 * sin(a)),
    proc(u: float32): float32 = 0.0055'f32, 14, 6)
  # Softly arched open book page spread (for lecture lectern & desks)
  openBookPages = patch(18, 4, proc(u, v: float32): Point[Local] =
    let t = (u - 0.5'f32) * 2.0'f32
    let arch = sin(abs(t) * PI.float32) * 0.018'f32 + 0.005'f32
    localPoint(t * 0.165'f32, arch, (v - 0.5'f32) * 0.23'f32))
  # Soft pleated linen window curtains (draped sinusoidal folds + subtle tie-back gather!)
  curtainDrapeL = patch(18, 22, proc(u, v: float32): Point[Local] =
    let pinch = 1.0'f32 - 0.34'f32 * exp(-pow((v - 0.42'f32) * 3.8'f32, 2.0'f32))
    let w = (0.44'f32 * pinch) * u
    let fold = 0.042'f32 * sin(u * PI.float32 * 5.0'f32 + 0.3'f32 * v) * (0.45'f32 + 0.55'f32 * (1.0'f32 - v))
    let y = 0.18'f32 + v * 2.48'f32
    localPoint(w, y, fold + 0.03'f32 * (1.0'f32 - v)))
  curtainDrapeR = patch(18, 22, proc(u, v: float32): Point[Local] =
    let pinch = 1.0'f32 - 0.34'f32 * exp(-pow((v - 0.42'f32) * 3.8'f32, 2.0'f32))
    let w = -(0.44'f32 * pinch) * u
    let fold = 0.042'f32 * sin(u * PI.float32 * 5.0'f32 - 0.2'f32 * v) * (0.45'f32 + 0.55'f32 * (1.0'f32 - v))
    let y = 0.18'f32 + v * 2.48'f32
    localPoint(w, y, fold + 0.03'f32 * (1.0'f32 - v)))
  matLinenCurtain = enamel(vec3(0.56'f32, 0.49'f32, 0.38'f32), 0.0'f32, 0.90'f32, sheen = 0.42'f32)
  # Curved arched wooden window fanlight trim
  windowArchTrim = sweep(proc(u: float32): Point[Local] =
    let a = u * PI.float32
    localPoint(0.0'f32, sin(a) * 0.32'f32, cos(a) * 1.08'f32),
    proc(u: float32): float32 = 0.034'f32, 20, 8)

proc addBookRow*(art: var Sculpture, site: Mount, widthM, shelfY: float32, seed: int, archive=false) =
  var x = -widthM * 0.46'f32
  for r in scatter(28, uint32(seed * 41 + 19)):
    let w = r.draw(0, 0.025'f32, 0.056'f32)
    let h = r.draw(1, 0.195'f32, 0.285'f32)
    if x + w > widthM * 0.46'f32: break
    let col = BookLeatherPalette[(r.index + seed) mod BookLeatherPalette.len] * r.draw(2, 0.65'f32, 1.32'f32)
    let mat = enamel(clampColor(col), 0.02'f32, 0.58'f32)
    let bk = site.child("bk" & $r.index,
      moveBy(x + w * 0.5'f32, shelfY + h * 0.5'f32, r.draw(3, -0.018'f32, 0.018'f32)) *
      roll(radians(r.draw(4, -0.018'f32, 0.018'f32))))
    assembly art, bk:
      part "spine", chamferBox, mat, stretch(w, h, 0.19'f32)
      part "foil", unitBox, matAgedBrass, fit(0.0'f32, h * 0.26'f32, 0.096'f32, w * 0.78'f32, 0.006'f32, 0.003'f32)
    if archive and (r.index+seed) mod 4==0:
      let linen=enamel(vec3(0.48,0.37,0.22),0,0.74)
      art.put(bk,"shelfmark",unitBox,linen,fit(0,-h*0.325,0.0956,w*0.92,0.036,0.001))
      art.put(bk,"stamp",unitBox,matWalnut,fit(0,-h*0.307,0.0962,w*0.56,0.004,0.0004))
    x += w + 0.0035'f32
  if archive and widthM*0.46-x>0.223:
    let paper=enamel(vec3(0.42,0.34,0.225),0,0.82)
    for i in 0..(seed mod 4)+1:
      let m=site.child("flat" & $i,moveBy(x+0.116,shelfY+0.021+i.float32*0.042,0.012)*
        yaw(radians(0.09*sin((seed+i).float32))))
      assembly art,m:
        part "leaves",unitBox,paper,stretch(0.189,0.034,0.176)
        part "top",chamferBox,matWalnut,fit(0,0.019,0,0.196,0.004,0.182)
        part "bottom",chamferBox,matWalnut,fit(0,-0.019,0,0.196,0.004,0.182)

proc addBookshelfUnit*(art: var Sculpture, site: Mount, widthM = 1.45'f32, heightM = 2.65'f32, tiers = 6, seed = 1, archive=false) =
  assembly art, site:
    part "back", unitBox, matWalnut, fit(0.0'f32, heightM * 0.5'f32, -0.15'f32, widthM, heightM, 0.04'f32)
    part "crown", chamferBox, matWalnut, fit(0.0'f32, heightM + 0.025'f32, 0.02'f32, widthM + 0.08'f32, 0.055'f32, 0.39'f32)
    part "plinth", chamferBox, matWalnut, fit(0.0'f32, 0.055'f32, 0.01'f32, widthM + 0.04'f32, 0.11'f32, 0.36'f32)
    repeatAlong "side", 2, i, moveBy((i.float32 * 2.0'f32 - 1.0'f32) * (widthM * 0.5'f32 - 0.025'f32), heightM * 0.5'f32, 0.0'f32):
      part "upright", chamferBox, matOak, stretch(0.052'f32, heightM, 0.35'f32)
    repeatAlong "tier", tiers + 1, j, moveBy(0.0'f32, 0.12'f32 + j.float32 * ((heightM - 0.22'f32) / tiers.float32), 0.0'f32):
      part "plank", chamferBox, matOak, stretch(widthM - 0.04'f32, 0.036'f32, 0.33'f32)
  for j in 0..<tiers:
    let sy = 0.138'f32 + j.float32 * ((heightM - 0.22'f32) / tiers.float32)
    art.addBookRow(site.child("row" & $j, moveBy(0.0'f32, 0.0'f32, 0.02'f32)), widthM - 0.10'f32, sy, seed * 13 + j, archive)

proc addWoodenChair*(art: var Sculpture, site: Mount) =
  ## Craft-turned walnut & steam-bent oak academic chair (lathed legs, rounded seat, curved rails).
  assembly art, site:
    part "seat", blockMesh(vec3(0.45'f32, 0.038'f32, 0.44'f32), metres(0.014'f32), 2), matOak, moveBy(0.0'f32, 0.45'f32, 0.0'f32)
    repeatAlong "leg", 4, i, moveBy((if i mod 2 == 0: -0.185'f32 else: 0.185'f32), 0.0'f32, (if i < 2: -0.175'f32 else: 0.175'f32)):
      part "post", chairLegMesh, matWalnut
    part "stretcherL", unitCyl, matWalnut, pitch(radians(Turn * 0.25'f32)) * fit(-0.185'f32, 0.14'f32, 0.0'f32, 0.018'f32, 0.34'f32, 0.018'f32)
    part "stretcherR", unitCyl, matWalnut, pitch(radians(Turn * 0.25'f32)) * fit( 0.185'f32, 0.14'f32, 0.0'f32, 0.018'f32, 0.34'f32, 0.018'f32)
    repeatAlong "stile", 2, i, moveBy((i.float32 * 2.0'f32 - 1.0'f32) * 0.185'f32, 0.45'f32, 0.185'f32) * pitch(radians(0.07'f32)):
      part "upright", chairLegMesh, matWalnut, stretch(0.92'f32, 1.08'f32, 0.92'f32)
    repeatAlong "slat", 2, i, moveBy(0.0'f32, 0.69'f32 + i.float32 * 0.18'f32, 0.215'f32):
      part "rail", bentwoodSlatMesh, matOak

proc addCastIronRadiator*(art: var Sculpture, site: Mount, fins = 10) =
  let ironPaint = enamel(vec3(0.16'f32, 0.155'f32, 0.14'f32), 0.48'f32, 0.50'f32).coated(shader = brushedMetalShader)
  assembly art, site:
    repeatAlong "fin", fins, i, moveBy((i.float32 - (fins - 1).float32 * 0.5'f32) * 0.068'f32, 0.36'f32, 0.0'f32):
      part "rib", blockMesh(vec3(0.038'f32, 0.64'f32, 0.16'f32), metres(0.012'f32), 2), ironPaint
    part "pipeTop", unitCyl, ironPaint, roll(radians(Turn * 0.25'f32)) * fit(0.0'f32, 0.62'f32, 0.0'f32, 0.04'f32, fins.float32 * 0.072'f32, 0.04'f32)
    part "pipeBot", unitCyl, ironPaint, roll(radians(Turn * 0.25'f32)) * fit(0.0'f32, 0.10'f32, 0.0'f32, 0.04'f32, fins.float32 * 0.072'f32, 0.04'f32)
    part "valve", unitCyl, matAgedBrass, fit(fins.float32 * 0.038'f32 + 0.05'f32, 0.14'f32, 0.04'f32, 0.045'f32, 0.05'f32, 0.045'f32)
    part "wheel", torus(0.036'f32, 0.006'f32, 16, 6), matAgedBrass, moveBy(fins.float32 * 0.038'f32 + 0.05'f32, 0.18'f32, 0.04'f32)

# ---------------------------------------------------------------------------
# SET 2: Outskirts Lecture Room (Sc. 2, 9, 30)
# ---------------------------------------------------------------------------

proc addLectureRoom*(art: var Sculpture, site: Mount, scene9Board = false) =
  ## Photorealistic brick lecture room: scarred plank floorboards, wainscoting & baseboard,
  ## multi-pane tall timber windows casting crisp amber mullion shadows across 12 chamfered desks,
  ## student notebooks, chalk sticks & eraser on tray, corner radiator, frosted glass hall door.
  initWorldPlates()
  let boardMat = enamel(vec3(0.032'f32, 0.040'f32, 0.038'f32), 0.02'f32, 0.88'f32).coated(
    shader = (if scene9Board: chalk2Shader else: chalk1Shader))
  let chalkMat = enamel(vec3(0.88'f32, 0.85'f32, 0.78'f32), 0.0'f32, 0.94'f32)
  assembly art, site:
    # Enclosure with scarred wooden plank floorboards & warm plaster ceiling
    part "floor", unitBox, matFloorboards, fit(0.0'f32, -0.05'f32, 0.0'f32, 7.8'f32, 0.10'f32, 9.8'f32)
    part "ceiling", unitBox, matPlasterWarm, fit(0.0'f32, 3.95'f32, 0.0'f32, 7.8'f32, 0.12'f32, 9.8'f32)
    # Ceiling timber beams
    repeatAlong "beam", 4, i, moveBy(0.0'f32, 3.80'f32, -3.6'f32 + i.float32 * 2.4'f32):
      part "joist", chamferBox, matWalnut, stretch(7.6'f32, 0.22'f32, 0.18'f32)
    part "frontWall", unitBox, matBrick, fit(0.0'f32, 1.95'f32, -4.85'f32, 7.8'f32, 4.0'f32, 0.26'f32)
    part "backWall",  unitBox, matBrick, fit(0.0'f32, 1.95'f32,  4.85'f32, 7.8'f32, 4.0'f32, 0.26'f32)
    part "corridorWall", unitBox, matBrick, fit(-3.85'f32, 1.95'f32, 0.0'f32, 0.26'f32, 4.0'f32, 9.8'f32)
    # Timber wainscot chair-rail & baseboards
    part "baseboardF", chamferBox, matWalnut, fit(0.0'f32, 0.09'f32, -4.70'f32, 7.5'f32, 0.18'f32, 0.04'f32)
    part "baseboardW", chamferBox, matWalnut, fit(-3.70'f32, 0.09'f32, 0.0'f32, 0.04'f32, 0.18'f32, 9.5'f32)
    part "dadoRailF",  chamferBox, matOak, fit(0.0'f32, 0.96'f32, -4.70'f32, 7.5'f32, 0.055'f32, 0.045'f32)
    # Frosted glass hall door & brass knob on corridor wall (-X)
    group "hallDoor", moveBy(-3.70'f32, 0.0'f32, -3.15'f32):
      part "frame", chamferBox, matOak, fit(0.0'f32, 1.12'f32, 0.0'f32, 0.14'f32, 2.24'f32, 1.06'f32)
      part "lowerPanel", chamferBox, matWalnut, fit(0.03'f32, 0.56'f32, 0.0'f32, 0.06'f32, 1.12'f32, 0.88'f32)
      part "frostedPane", unitBox, matFrostedGlass, fit(0.03'f32, 1.62'f32, 0.0'f32, 0.03'f32, 0.92'f32, 0.72'f32)
      part "knob", unitOrb, matAgedBrass, fit(0.09'f32, 1.02'f32, 0.34'f32, 0.032'f32, 0.032'f32, 0.032'f32)
      part "coatHook", unitBox, matAgedBrass, fit(0.06'f32, 1.62'f32, -0.72'f32, 0.07'f32, 0.09'f32, 0.04'f32)
    # Deep brick window wall (+X) with multi-pane timber casements (cast crisp mullion shadows!)
    part "winDado", unitBox, matBrick, fit(3.88'f32, 0.45'f32, 0.0'f32, 0.34'f32, 0.90'f32, 9.8'f32)
    part "winHeader", unitBox, matBrick, fit(3.88'f32, 3.62'f32, 0.0'f32, 0.34'f32, 0.68'f32, 9.8'f32)
    repeatAlong "pier", 4, i, moveBy(3.88'f32, 2.10'f32, -4.4'f32 + i.float32 * 2.93'f32):
      part "pillar", unitBox, matBrick, stretch(0.36'f32, 2.50'f32, 0.74'f32)
    repeatAlong "windowBay", 3, i, moveBy(3.82'f32, 2.10'f32, -2.93'f32 + i.float32 * 2.93'f32):
      part "sill", chamferBox, matOak, fit(-0.12'f32, -1.20'f32, 0.0'f32, 0.40'f32, 0.075'f32, 2.28'f32)
      part "lintel", chamferBox, matLimestone, fit(0.0'f32, 1.24'f32, 0.0'f32, 0.38'f32, 0.14'f32, 2.30'f32)
      part "archFan", windowArchTrim, matOak, moveBy(-0.04'f32, 0.86'f32, 0.0'f32)
      repeatAlong "mullion", 3, m, moveBy(0.0'f32, 0.0'f32, (m.float32 - 1.0'f32) * 0.72'f32):
        part "stile", chamferBox, matOak, stretch(0.065'f32, 2.40'f32, 0.055'f32)
      repeatAlong "transom", 3, tr, moveBy(0.0'f32, -0.58'f32 + tr.float32 * 0.62'f32, 0.0'f32):
        part "bar", chamferBox, matOak, stretch(0.055'f32, 0.048'f32, 2.20'f32)
    # Framed slate chalkboard with chalk tray, chalk sticks, & felt eraser
    group "chalkboard", moveBy(-0.25'f32, 1.92'f32, -4.69'f32):
      part "frameT", chamferBox, matOak, fit(0.0'f32,  0.71'f32, 0.0'f32, 3.38'f32, 0.075'f32, 0.065'f32)
      part "frameB", chamferBox, matOak, fit(0.0'f32, -0.71'f32, 0.0'f32, 3.38'f32, 0.075'f32, 0.065'f32)
      part "frameL", chamferBox, matOak, fit(-1.66'f32, 0.0'f32, 0.0'f32, 0.075'f32, 1.48'f32, 0.065'f32)
      part "frameR", chamferBox, matOak, fit( 1.66'f32, 0.0'f32, 0.0'f32, 0.075'f32, 1.48'f32, 0.065'f32)
      part "slate", unitQuad, boardMat, moveBy(0.0'f32, 0.0'f32, 0.015'f32) * stretch(3.24'f32, 1.35'f32, 1.0'f32)
      part "tray", chamferBox, matOak, fit(0.0'f32, -0.75'f32, 0.065'f32, 3.32'f32, 0.04'f32, 0.12'f32)
      part "chalk1", unitCyl, chalkMat, roll(radians(Turn * 0.25'f32)) * fit(-0.35'f32, -0.72'f32, 0.085'f32, 0.012'f32, 0.085'f32, 0.012'f32)
      part "chalk2", unitCyl, chalkMat, roll(radians(Turn * 0.25'f32)) * fit(-0.22'f32, -0.72'f32, 0.095'f32, 0.011'f32, 0.062'f32, 0.011'f32)
      part "eraser", chamferBox, matWalnut, fit(0.45'f32, -0.71'f32, 0.085'f32, 0.13'f32, 0.042'f32, 0.055'f32)
    # Wooden lectern at front (two steps back from sunlit glass)
    group "lectern", moveBy(-0.55'f32, 0.0'f32, -3.15'f32):
      part "plinth", chamferBox, matWalnut, fit(0.0'f32, 0.05'f32, 0.0'f32, 0.72'f32, 0.10'f32, 0.56'f32)
      part "body", chamferBox, matWalnut, fit(0.0'f32, 0.58'f32, 0.0'f32, 0.62'f32, 1.06'f32, 0.46'f32)
      part "slope", chamferBox, matOak, moveBy(0.0'f32, 1.14'f32, 0.02'f32) * pitch(radians(0.22'f32)) * stretch(0.78'f32, 0.042'f32, 0.58'f32)
      part "openBook", openBookPages, matPaperWarm, moveBy(0.04'f32, 1.175'f32, 0.02'f32) * pitch(radians(0.22'f32))
      part "lip", chamferBox, matOak, moveBy(0.0'f32, 1.10'f32, 0.29'f32) * stretch(0.76'f32, 0.035'f32, 0.025'f32)
    # Three tiered risers holding 12 scarred chamfered wooden desks + open student notebooks
    repeatAlong "tier", 3, r, moveBy(0.0'f32, r.float32 * 0.18'f32, -0.55'f32 + r.float32 * 1.48'f32):
      part "riser", unitBox, matFloorboards, fit(0.0'f32, -0.09'f32, 0.18'f32, 7.2'f32, 0.18'f32, 1.46'f32)
      part "nosing", chamferBox, matWalnut, fit(0.0'f32, -0.01'f32, -0.55'f32, 7.2'f32, 0.04'f32, 0.05'f32)
      repeatAlong "deskCol", 4, c, moveBy((if c < 2: -2.45'f32 + c.float32 * 1.25'f32 else: 0.70'f32 + (c - 2).float32 * 1.25'f32), 0.0'f32, 0.0'f32):
        part "top", chamferBox, matOak, fit(0.0'f32, 0.74'f32, 0.0'f32, 1.08'f32, 0.045'f32, 0.56'f32)
        part "apron", unitBox, matWalnut, fit(0.0'f32, 0.62'f32, 0.0'f32, 0.96'f32, 0.16'f32, 0.46'f32)
        part "legL", chamferBox, matWroughtIron, fit(-0.46'f32, 0.36'f32, 0.0'f32, 0.045'f32, 0.72'f32, 0.46'f32)
        part "legR", chamferBox, matWroughtIron, fit( 0.46'f32, 0.36'f32, 0.0'f32, 0.045'f32, 0.72'f32, 0.46'f32)
        part "crossbar", unitBox, matWroughtIron, fit(0.0'f32, 0.18'f32, -0.14'f32, 0.90'f32, 0.032'f32, 0.032'f32)
        part "bench", chamferBox, matOak, fit(0.0'f32, 0.44'f32, 0.52'f32, 1.04'f32, 0.04'f32, 0.32'f32)
        part "benchLeg", chamferBox, matWroughtIron, fit(0.0'f32, 0.22'f32, 0.52'f32, 0.88'f32, 0.44'f32, 0.045'f32)
        part "notebook", openBookPages, matPaperWarm, moveBy(-0.14'f32 + (c mod 2).float32 * 0.26'f32, 0.766'f32, 0.04'f32) * yaw(radians(0.10'f32 * (c - 1).float32)) * stretch(0.88'f32, 1.0'f32, 0.92'f32)

  art.addCastIronRadiator(site.child("radiator", moveBy(3.05'f32, 0.0'f32, -4.52'f32)), 10)
  art.addRedPen(site.child("lecternPen", moveBy(-0.42'f32, 1.19'f32, -3.12'f32) * yaw(radians(0.4'f32))), capped = false)

# ---------------------------------------------------------------------------
# SET 3: Vale's Office (Sc. 3, 12, 13, 21, 35, 42)
# ---------------------------------------------------------------------------

proc addOfficeShell*(art:var Sculpture,site:Mount,doorX= -0.55'f32,brick=matBrick,boards=matFloorboards) =
  ## Keep the architecture when blocking needs a different furniture plan.
  assembly art, site:
    part "floor", unitBox, boards, fit(0.0'f32, -0.05'f32, 0.0'f32, 4.6'f32, 0.10'f32, 5.0'f32)
    part "ceiling", unitBox, matPlasterWarm, fit(0.0'f32, 3.25'f32, 0.0'f32, 4.6'f32, 0.12'f32, 5.0'f32)
    part "wallLeft", unitBox, brick, fit(-2.25'f32, 1.60'f32, 0.0'f32, 0.26'f32, 3.3'f32, 5.0'f32)
    part "wallRight", unitBox, brick, fit( 2.25'f32, 1.60'f32, 0.0'f32, 0.26'f32, 3.3'f32, 5.0'f32)
    part "winWallL", unitBox, brick, fit(-1.58'f32, 1.60'f32, -2.42'f32, 1.32'f32, 3.3'f32, 0.30'f32)
    part "winWallR", unitBox, brick, fit( 1.58'f32, 1.60'f32, -2.42'f32, 1.32'f32, 3.3'f32, 0.30'f32)
    part "winDado", unitBox, brick, fit(0.0'f32, 0.36'f32, -2.42'f32, 1.96'f32, 0.72'f32, 0.30'f32)
    part "winHead", unitBox, brick, fit(0.0'f32, 2.94'f32, -2.42'f32, 1.96'f32, 0.62'f32, 0.30'f32)
    part "winSill", chamferBox, matOak, fit(0.0'f32, 0.74'f32, -2.34'f32, 2.04'f32, 0.065'f32, 0.38'f32)
    part "winMullion", chamferBox, matWroughtIron, fit(0.0'f32, 1.68'f32, -2.40'f32, 0.05'f32, 1.90'f32, 0.06'f32)
    part "winTransom", chamferBox, matWroughtIron, fit(0.0'f32, 2.02'f32, -2.40'f32, 1.90'f32, 0.05'f32, 0.06'f32)
    part "doorWall", unitBox, brick, fit(0.0'f32, 1.60'f32, 2.45'f32, 4.6'f32, 3.3'f32, 0.24'f32)
    group "officeDoor", moveBy(doorX, 0.0'f32, 2.31'f32):
      part "slab", chamferBox, matWalnut, fit(0.0'f32, 1.08'f32, 0.0'f32, 0.92'f32, 2.16'f32, 0.06'f32)
      part "transom", unitBox, matFrostedGlass, fit(0.0'f32, 2.40'f32, 0.0'f32, 0.90'f32, 0.34'f32, 0.04'f32)
      part "latch", unitOrb, matAgedBrass, fit(0.36'f32, 1.00'f32, -0.06'f32, 0.032'f32, 0.032'f32, 0.032'f32)
      part "coatHook", unitBox, matAgedBrass, fit(0.68'f32, 1.62'f32, -0.05'f32, 0.04'f32, 0.09'f32, 0.07'f32)

proc addValesOffice*(art: var Sculpture, site: Mount, state = osMorning) =
  let monitorMat = enamel(Coal, 0.1'f32, 0.25'f32).coated(shader = fourBeatWaveformShader)
  art.addOfficeShell(site)
  assembly art, site:
    group "desk", moveBy(0.0'f32, 0.0'f32, -1.48'f32):
      part "top", chamferBox, matWalnut, fit(0.0'f32, 0.74'f32, 0.0'f32, 1.56'f32, 0.055'f32, 0.82'f32)
      part "blotter", chamferBox, matWornBlotter, fit(-0.04'f32, 0.772'f32, 0.04'f32, 0.68'f32, 0.008'f32, 0.44'f32)
      part "pedestalL", chamferBox, matWalnut, fit(-0.58'f32, 0.36'f32, 0.0'f32, 0.36'f32, 0.72'f32, 0.72'f32)
      part "pedestalR", chamferBox, matWalnut, fit( 0.58'f32, 0.36'f32, 0.0'f32, 0.36'f32, 0.72'f32, 0.72'f32)
      repeatAlong "pull", 3, k, moveBy(0.58'f32, 0.18'f32 + k.float32 * 0.20'f32, 0.37'f32):
        part "brassPull", brassBailPull, matAgedBrass

  art.addWoodenChair(site.child("deskChair", moveBy(0.08'f32, 0.0'f32, -0.78'f32) * yaw(radians(0.18'f32))))
  art.addBookshelfUnit(site.child("shelvesL1", moveBy(-1.94'f32, 0.0'f32, -0.65'f32) * yaw(radians(Turn * 0.25'f32))), 1.55'f32, 2.55'f32, 6, 3)
  art.addBookshelfUnit(site.child("shelvesL2", moveBy(-1.94'f32, 0.0'f32,  1.05'f32) * yaw(radians(Turn * 0.25'f32))), 1.55'f32, 2.55'f32, 6, 7)
  art.addBookshelfUnit(site.child("shelvesR1", moveBy( 1.94'f32, 0.0'f32,  0.45'f32) * yaw(radians(-Turn * 0.25'f32))), 1.65'f32, 2.55'f32, 6, 11)
  art.addCastIronRadiator(site.child("radiator", moveBy(1.55'f32, 0.0'f32, -2.18'f32)), 7)
  art.addBrassDeskLamp(site.child("deskLamp", moveBy(-0.56'f32, 0.768'f32, -1.72'f32)), lit = (state == osNight))

  for st in 0..2:
    var y = 0.0'f32
    let colBase = site.child("journalCol" & $st, moveBy(-1.24'f32 + st.float32 * 0.28'f32, 0.0'f32, -1.85'f32 + (st mod 2).float32 * 0.24'f32))
    for k in scatter(8, uint32(77 + st * 19)):
      let h = k.draw(0, 0.025'f32, 0.044'f32)
      let c = BookLeatherPalette[(k.index + st) mod BookLeatherPalette.len]
      art.put(colBase, "j" & $k.index, chamferBox, enamel(c, 0.02'f32, 0.64'f32),
        moveBy(k.draw(1, -0.015'f32, 0.015'f32), y + h * 0.5'f32, 0.0'f32) * yaw(radians(k.draw(2, -0.22'f32, 0.22'f32))) * stretch(0.24'f32, h, 0.18'f32))
      y += h

  case state
  of osMorning:
    let mon = site.child("monitor", moveBy(0.56'f32, 0.768'f32, -1.68'f32) * yaw(radians(-0.42'f32)))
    assembly art, mon:
      part "case", blockMesh(vec3(0.32'f32, 0.24'f32, 0.22'f32), metres(0.014'f32), 2), enamel(vec3(0.14'f32, 0.15'f32, 0.13'f32), 0.12'f32, 0.52'f32), moveBy(0.0'f32, 0.13'f32, 0.0'f32)
      part "screen", unitQuad, monitorMat, moveBy(0.0'f32, 0.13'f32, 0.112'f32) * stretch(0.26'f32, 0.17'f32, 1.0'f32)
    art.addCeramicCup(site.child("cup", moveBy(0.36'f32, 0.768'f32, -1.32'f32)), filled = true, inverted = false)
    art.addRedPen(site.child("pen", moveBy(0.08'f32, 0.778'f32, -1.38'f32) * yaw(radians(0.45'f32))), capped = true)
    art.addMonograph(site.child("offprint", moveBy(-0.18'f32, 0.774'f32, -1.42'f32) * yaw(radians(-0.08'f32))), offprint = true)
    art.addLeatherSatchel(site.child("satchel", moveBy(-0.92'f32, 0.0'f32, -1.38'f32) * yaw(radians(0.32'f32))))
  of osAfternoon:
    art.addCharterSheet(site.child("markedCharter", moveBy(-0.04'f32, 0.776'f32, -1.44'f32) * yaw(radians(0.04'f32))), slashedByCorin = true)
    art.addRedPen(site.child("sillPen", moveBy(0.34'f32, 0.776'f32, -2.30'f32) * yaw(radians(0.22'f32))), capped = false)
  of osNight:
    art.put(site, "foldedCloth", chamferBox, matPaperWarm, fit(0.32'f32, 0.772'f32, -1.36'f32, 0.24'f32, 0.008'f32, 0.22'f32))
    art.addCeramicCup(site.child("cupDesk", moveBy(0.32'f32, 0.776'f32, -1.36'f32)), filled = false, inverted = true)
    art.addCeramicCup(site.child("cupSill", moveBy(-0.22'f32, 0.772'f32, -2.32'f32)), filled = false, inverted = false)
  of osCoda:
    art.addCeramicCup(site.child("codaCup", moveBy(-0.04'f32, 0.776'f32, -1.44'f32)), filled = false, inverted = true)

# ---------------------------------------------------------------------------
# SET 4: Outskirts Library / Records Room (Sc. 4, 11, 14, 25, 26, 42b)
# ---------------------------------------------------------------------------

proc addLibraryRoom*(art: var Sculpture, site: Mount, nightLamps = false, confrontationTable = true) =
  let newsMat = enamel(Coal, 0.1'f32, 0.28'f32).coated(shader = fourBeatWaveformShader)
  let tinTray = enamel(vec3(0.46'f32, 0.48'f32, 0.50'f32), 0.78'f32, 0.32'f32).coated(shader = brushedMetalShader)
  assembly art, site:
    part "floor", unitBox, matFloorboards, fit(0.0'f32, -0.05'f32, 0.0'f32, 10.6'f32, 0.10'f32, 9.8'f32)
    part "ceiling", unitBox, matPlasterWarm, fit(0.0'f32, 4.65'f32, 0.0'f32, 10.6'f32, 0.14'f32, 9.8'f32)
    part "wallWest", unitBox, matBrick, fit(-5.25'f32, 2.30'f32, 0.0'f32, 0.26'f32, 4.7'f32, 9.8'f32)
    part "wallEast", unitBox, matBrick, fit( 5.25'f32, 2.30'f32, 0.0'f32, 0.26'f32, 4.7'f32, 9.8'f32)
    part "wallBack", unitBox, matBrick, fit(0.0'f32, 2.30'f32, 4.85'f32, 10.6'f32, 4.7'f32, 0.26'f32)
    part "winDado", unitBox, matBrick, fit(0.0'f32, 0.42'f32, -4.85'f32, 10.6'f32, 0.84'f32, 0.30'f32)
    part "winHead", unitBox, matBrick, fit(0.0'f32, 4.28'f32, -4.85'f32, 10.6'f32, 0.72'f32, 0.30'f32)
    repeatAlong "winPier", 4, i, moveBy((i.float32 - 1.5'f32) * 3.1'f32, 2.38'f32, -4.85'f32):
      part "brickPier", unitBox, matBrick, stretch(0.95'f32, 3.20'f32, 0.32'f32)
    repeatAlong "archWin", 3, i, moveBy((i.float32 - 1.0'f32) * 3.1'f32, 0.84'f32, -4.80'f32):
      part "sill", chamferBox, matOak, fit(0.0'f32, 0.02'f32, 0.06'f32, 2.25'f32, 0.08'f32, 0.40'f32)
      part "mullionL", unitBox, matWroughtIron, fit(-0.55'f32, 1.55'f32, 0.0'f32, 0.04'f32, 3.05'f32, 0.05'f32)
      part "mullionR", unitBox, matWroughtIron, fit( 0.55'f32, 1.55'f32, 0.0'f32, 0.04'f32, 3.05'f32, 0.05'f32)
      part "archTop", torus(1.02'f32, 0.065'f32, 32, 8), matOak, moveBy(0.0'f32, 2.45'f32, 0.0'f32) * pitch(radians(Turn * 0.25'f32))
    group "entryDoor", moveBy(3.2'f32, 0.0'f32, 4.70'f32):
      part "slab", chamferBox, matWalnut, fit(0.0'f32, 1.15'f32, 0.0'f32, 1.08'f32, 2.30'f32, 0.08'f32)
      part "deadbolt", chamferBox, matAgedBrass, fit(-0.42'f32, 1.18'f32, -0.05'f32, 0.09'f32, 0.06'f32, 0.04'f32)
      part "handle", chamferBox, matAgedBrass, fit(-0.42'f32, 1.00'f32, -0.06'f32, 0.04'f32, 0.14'f32, 0.05'f32)
    group "circulation", moveBy(-2.6'f32, 0.0'f32, 1.8'f32):
      part "base", chamferBox, matOak, fit(0.0'f32, 0.54'f32, 0.0'f32, 3.4'f32, 1.08'f32, 0.72'f32)
      part "top", chamferBox, matWalnut, fit(0.0'f32, 1.10'f32, 0.0'f32, 3.52'f32, 0.055'f32, 0.80'f32)
      part "newsCase", chamferBox, matAnodizedSteel, fit(-2.45'f32, 2.55'f32, -0.35'f32, 0.12'f32, 0.68'f32, 1.08'f32)
      part "newsScreen", unitQuad, newsMat, moveBy(-2.38'f32, 2.55'f32, -0.35'f32) * yaw(radians(Turn * 0.25'f32)) * stretch(0.98'f32, 0.56'f32, 1.0'f32)
    group "readingTable", moveBy(0.35'f32, 0.0'f32, -1.15'f32):
      part "top", chamferBox, matOak, fit(0.0'f32, 0.76'f32, 0.0'f32, 2.85'f32, 0.065'f32, 1.18'f32)
      repeatAlong "leg", 4, i, moveBy((if i mod 2 == 0: -1.24'f32 else: 1.24'f32), 0.37'f32, (if i < 2: -0.46'f32 else: 0.46'f32)):
        part "post", chamferBox, matWalnut, stretch(0.09'f32, 0.74'f32, 0.09'f32)
    repeatAlong "tray", 2, i, moveBy(4.82'f32, 0.025'f32, -1.65'f32 + i.float32 * 0.44'f32):
      part "pan", blockMesh(vec3(0.34'f32, 0.045'f32, 0.40'f32), metres(0.008'f32), 2), tinTray

  for i in 0..2:
    art.addBookshelfUnit(site.child("stackW" & $i, moveBy(-4.85'f32, 0.0'f32, -2.8'f32 + i.float32 * 1.85'f32) * yaw(radians(Turn * 0.25'f32))), 1.72'f32, 3.1'f32, 7, 20 + i)
    art.addBookshelfUnit(site.child("stackE" & $i, moveBy( 4.85'f32, 0.0'f32,  0.4'f32 + i.float32 * 1.85'f32) * yaw(radians(-Turn * 0.25'f32))), 1.72'f32, 3.1'f32, 7, 30 + i)
  art.addCastIronRadiator(site.child("eastRadiator", moveBy(4.92'f32, 0.0'f32, -1.45'f32) * yaw(radians(-Turn * 0.25'f32))), 10)
  art.addWoodenChair(site.child("chairCorin", moveBy(0.35'f32, 0.0'f32, -2.02'f32) * yaw(radians(Turn * 0.5'f32))))
  art.addWoodenChair(site.child("chairVale",  moveBy(0.35'f32, 0.0'f32, -0.28'f32)))
  art.addBrassDeskLamp(site.child("lamp1", moveBy(-0.55'f32, 0.793'f32, -1.15'f32)), lit = true)
  art.addBrassDeskLamp(site.child("lamp2", moveBy( 1.25'f32, 0.793'f32, -1.15'f32)), lit = nightLamps)
  art.addBrassDeskLamp(site.child("lamp3", moveBy(-2.60'f32, 1.128'f32,  1.80'f32)), lit = true)

  if confrontationTable:
    art.addMonograph(site.child("monographCenter", moveBy(0.35'f32, 0.794'f32, -1.15'f32) * yaw(radians(0.06'f32))), offprint = false)
    art.addCharterSheet(site.child("foldedCharter", moveBy(0.76'f32, 0.794'f32, -1.24'f32) * yaw(radians(-0.18'f32))), slashedByCorin = true)

# ---------------------------------------------------------------------------
# SET 5: Outskirts Canteen (Sc. 7, 18, 35)
# ---------------------------------------------------------------------------

proc addCanteenRoom*(art: var Sculpture, site: Mount, lateNightBankOff = false, withBadgePeek = false) =
  let newsMat = enamel(Coal, 0.1'f32, 0.28'f32).coated(shader = fourBeatWaveformShader)
  assembly art, site:
    part "floor", unitBox, matAshlar, fit(0.0'f32, -0.05'f32, 0.0'f32, 9.8'f32, 0.10'f32, 8.6'f32)
    part "ceiling", unitBox, matWalnut, fit(0.0'f32, 3.65'f32, 0.0'f32, 9.8'f32, 0.12'f32, 8.6'f32)
    part "wallNorth", unitBox, matBrick, fit(0.0'f32, 1.80'f32, -4.25'f32, 9.8'f32, 3.7'f32, 0.24'f32)
    part "wallSouth", unitBox, matBrick, fit(0.0'f32, 1.80'f32,  4.25'f32, 9.8'f32, 3.7'f32, 0.24'f32)
    part "wallWest",  unitBox, matBrick, fit(-4.85'f32, 1.80'f32, 0.0'f32, 0.24'f32, 3.7'f32, 8.6'f32)
    part "wallEast",  unitBox, matBrick, fit( 4.85'f32, 1.80'f32, 0.0'f32, 0.24'f32, 3.7'f32, 8.6'f32)
    group "kitchenPass", moveBy(1.2'f32, 0.0'f32, -3.55'f32):
      part "timberBase", chamferBox, matOak, fit(0.0'f32, 0.48'f32, 0.0'f32, 5.2'f32, 0.96'f32, 0.78'f32)
      part "steelTop", chamferBox, matBrushedAlum, fit(0.0'f32, 0.98'f32, 0.0'f32, 5.3'f32, 0.05'f32, 0.84'f32)
      part "passHood", chamferBox, matAnodizedSteel, fit(0.0'f32, 2.38'f32, -0.15'f32, 5.2'f32, 0.48'f32, 0.95'f32)
      part "passGlow", unitBox, matWarmBulb, fit(0.0'f32, 2.12'f32, -0.10'f32, 4.6'f32, 0.04'f32, 0.20'f32)
    part "screenCase", chamferBox, matAnodizedSteel, fit(4.68'f32, 2.48'f32, -1.2'f32, 0.10'f32, 0.74'f32, 1.24'f32)
    part "screenFace", unitQuad, newsMat, moveBy(4.62'f32, 2.48'f32, -1.2'f32) * yaw(radians(-Turn * 0.25'f32)) * stretch(1.14'f32, 0.64'f32, 1.0'f32)
    part "extDoor", chamferBox, matWalnut, fit(3.2'f32, 1.15'f32, 4.10'f32, 1.12'f32, 2.30'f32, 0.09'f32)

  let tablePos = [
    vec3(-2.65'f32, 0.0'f32,  1.85'f32),
    vec3(-2.65'f32, 0.0'f32, -1.05'f32),
    vec3( 1.25'f32, 0.0'f32,  1.85'f32),
    vec3( 1.25'f32, 0.0'f32, -0.85'f32)
  ]
  for idx, tp in tablePos:
    let tm = site.child("table" & $idx, moveBy(tp[0], 0.0'f32, tp[2]))
    assembly art, tm:
      part "top", chamferBox, matOak, fit(0.0'f32, 0.75'f32, 0.0'f32, 2.20'f32, 0.055'f32, 0.92'f32)
      repeatAlong "leg", 4, k, moveBy((if k mod 2 == 0: -0.96'f32 else: 0.96'f32), 0.36'f32, (if k < 2: -0.36'f32 else: 0.36'f32)):
        part "post", chamferBox, matWalnut, stretch(0.075'f32, 0.72'f32, 0.075'f32)
    let lampLit = (idx == 0) or (not lateNightBankOff and idx < 3)
    art.addPendantLamp(site.child("pendant" & $idx, moveBy(tp[0], 3.58'f32, tp[2])), 1.55'f32, lit = lampLit)
    art.addWoodenChair(site.child("chA" & $idx, moveBy(tp[0] - 0.55'f32, 0.0'f32, tp[2] - 0.74'f32) * yaw(radians(Turn * 0.5'f32))))
    art.addWoodenChair(site.child("chB" & $idx, moveBy(tp[0] - 0.55'f32, 0.0'f32, tp[2] + 0.74'f32)))

  art.addCanteenMeal(site.child("valeMeal",  moveBy(-3.15'f32, 0.78'f32, 2.02'f32)))
  art.addCanteenMeal(site.child("corinMeal", moveBy(-3.15'f32, 0.78'f32, 1.55'f32) * yaw(radians(Turn * 0.5'f32))))
  art.addCeramicCup(site.child("valeCup",  moveBy(-2.72'f32, 0.78'f32, 2.08'f32)), filled = true)
  art.addCeramicCup(site.child("corinCup", moveBy(-2.74'f32, 0.78'f32, 1.58'f32)), filled = true)
  if withBadgePeek:
    art.addVisitorBadge(site.child("badgePeek", moveBy(-2.22'f32, 0.782'f32, 2.08'f32) * yaw(radians(0.45'f32))))

# ---------------------------------------------------------------------------
# SET 6: Vale's Apartment (Sc. 8, 29, 33 — Shoot-Ready Architectural Millwork)
# ---------------------------------------------------------------------------

proc addValesApartment*(art: var Sculpture, site: Mount, drawerPull = 0.0'f32, packingAct2End = false) =
  ## Photorealistic apartment study + bedroom + kitchen alcove:
  ## scarred wooden floorboards, aged plaster walls, multi-pane basin window (-Z),
  ## chamfered walnut writing desk with rail joinery & animatable stuck pine drawer
  ## holding the 16-year-old archive folder & twine-tied notes, river-stone paperweight,
  ## sagging foil-stamped bookshelves, and 3 stacked ceramic cups.
  let pullM = clamp(drawerPull, 0.0'f32, 1.0'f32) * 0.36'f32
  assembly art, site:
    part "floor", unitBox, matFloorboards, fit(0.0'f32, -0.05'f32, 0.0'f32, 5.8'f32, 0.10'f32, 6.0'f32)
    part "ceiling", unitBox, matPlasterWarm, fit(0.0'f32, 3.15'f32, 0.0'f32, 5.8'f32, 0.12'f32, 6.0'f32)
    part "wallWest", unitBox, matPlasterWarm, fit(-2.85'f32, 1.55'f32, 0.0'f32, 0.22'f32, 3.2'f32, 6.0'f32)
    part "wallEast", unitBox, matPlasterWarm, fit( 2.85'f32, 1.55'f32, 0.0'f32, 0.22'f32, 3.2'f32, 6.0'f32)
    part "wallBack", unitBox, matPlasterWarm, fit(0.0'f32, 1.55'f32, 2.95'f32, 5.8'f32, 3.2'f32, 0.22'f32)
    # Tall multi-pane basin-facing window wall (-Z) with deep timber trim & mullions
    part "winWallL", unitBox, matPlasterWarm, fit(-1.95'f32, 1.55'f32, -2.92'f32, 1.80'f32, 3.2'f32, 0.26'f32)
    part "winWallR", unitBox, matPlasterWarm, fit( 1.95'f32, 1.55'f32, -2.92'f32, 1.80'f32, 3.2'f32, 0.26'f32)
    part "winDado",  unitBox, matPlasterWarm, fit(0.0'f32, 0.34'f32, -2.92'f32, 2.15'f32, 0.68'f32, 0.26'f32)
    part "winHead",  unitBox, matPlasterWarm, fit(0.0'f32, 2.86'f32, -2.92'f32, 2.15'f32, 0.56'f32, 0.26'f32)
    part "winSill",  chamferBox, matOak, fit(0.0'f32, 0.70'f32, -2.84'f32, 2.26'f32, 0.065'f32, 0.36'f32)
    part "winTrimL", chamferBox, matOak, fit(-1.08'f32, 1.66'f32, -2.79'f32, 0.08'f32, 1.98'f32, 0.04'f32)
    part "winTrimR", chamferBox, matOak, fit( 1.08'f32, 1.66'f32, -2.79'f32, 0.08'f32, 1.98'f32, 0.04'f32)
    part "winTrimT", chamferBox, matOak, fit( 0.00'f32, 2.61'f32, -2.79'f32, 2.24'f32, 0.08'f32, 0.04'f32)
    part "winMullion", chamferBox, matOak, fit(0.0'f32, 1.66'f32, -2.90'f32, 0.045'f32, 1.92'f32, 0.055'f32)
    part "winTransom", chamferBox, matOak, fit(0.0'f32, 1.72'f32, -2.90'f32, 2.12'f32, 0.042'f32, 0.055'f32)
    # Brass curtain rod with turned finials & softly pleated draped linen curtains cleanly clear of sill
    part "curtainRod", unitCyl, matAgedBrass, roll(radians(Turn * 0.25'f32)) * fit(0.0'f32, 2.68'f32, -2.59'f32, 0.022'f32, 2.52'f32, 0.022'f32)
    part "finialL", unitOrb, matAgedBrass, fit(-1.28'f32, 2.68'f32, -2.59'f32, 0.045'f32, 0.045'f32, 0.045'f32)
    part "finialR", unitOrb, matAgedBrass, fit( 1.28'f32, 2.68'f32, -2.59'f32, 0.045'f32, 0.045'f32, 0.045'f32)
    part "curtainL", curtainDrapeL, matLinenCurtain, moveBy(-1.18'f32, 0.0'f32, -2.58'f32)
    part "curtainR", curtainDrapeR, matLinenCurtain, moveBy( 1.18'f32, 0.0'f32, -2.58'f32)
    part "baseboard", chamferBox, matWalnut, fit(0.0'f32, 0.085'f32, -2.78'f32, 5.6'f32, 0.17'f32, 0.04'f32)
    part "baseboardW", chamferBox, matWalnut, fit(-2.72'f32, 0.085'f32, 0.0'f32, 0.04'f32, 0.17'f32, 5.8'f32)

    # Chamfered walnut writing desk with turned legs, brass bail pulls & animatable STUCK PINE DRAWER
    group "writingDesk", moveBy(-0.25'f32, 0.0'f32, -1.65'f32):
      part "top", blockMesh(vec3(1.48'f32, 0.052'f32, 0.76'f32), metres(0.012'f32), 2), matWalnut, moveBy(0.0'f32, 0.74'f32, 0.0'f32)
      part "blotter", chamferBox, matWornBlotter, fit(-0.08'f32, 0.770'f32, 0.03'f32, 0.64'f32, 0.008'f32, 0.42'f32)
      part "stoneWeight", unitOrb, matMidSlate, fit(-0.32'f32, 0.790'f32, -0.09'f32, 0.036'f32, 0.020'f32, 0.029'f32)
      part "legL1", deskLegMesh, matWalnut, moveBy(-0.66'f32, 0.0'f32, -0.30'f32)
      part "legL2", deskLegMesh, matWalnut, moveBy(-0.66'f32, 0.0'f32,  0.30'f32)
      part "apron", unitBox, matWalnut, fit(-0.18'f32, 0.66'f32, 0.0'f32, 0.92'f32, 0.11'f32, 0.66'f32)
      part "pedestalR", chamferBox, matWalnut, fit(0.50'f32, 0.47'f32, 0.0'f32, 0.40'f32, 0.48'f32, 0.70'f32)
      # Two upper closed drawer fronts with curved brass bail pulls
      repeatAlong "upperDr", 2, d, moveBy(0.50'f32, 0.36'f32 + d.float32 * 0.21'f32, 0.354'f32):
        part "face", chamferBox, matWalnut, stretch(0.36'f32, 0.18'f32, 0.022'f32)
        part "pull", brassBailPull, matAgedBrass, moveBy(0.0'f32, 0.0'f32, 0.012'f32)
      # Animatable stuck lower-right pine drawer with pale pine scrape along top seam
      group "stuckDrawer", moveBy(0.50'f32, 0.13'f32, pullM):
        part "front", chamferBox, matWalnut, fit(0.0'f32, 0.0'f32, 0.34'f32, 0.37'f32, 0.19'f32, 0.025'f32)
        part "pineScrape", unitBox, matPine, fit(0.0'f32, 0.092'f32, 0.354'f32, 0.34'f32, 0.008'f32, 0.003'f32)
        part "pull", brassBailPull, matAgedBrass, moveBy(0.0'f32, 0.0'f32, 0.354'f32)
        part "boxFloor", unitBox, matPine, fit(0.0'f32, -0.075'f32, 0.02'f32, 0.33'f32, 0.016'f32, 0.60'f32)
        part "boxSideL", chamferBox, matPine, fit(-0.165'f32, 0.0'f32, 0.02'f32, 0.016'f32, 0.15'f32, 0.60'f32)
        part "boxSideR", chamferBox, matPine, fit( 0.165'f32, 0.0'f32, 0.02'f32, 0.016'f32, 0.15'f32, 0.60'f32)
        part "twineBundle", chamferBox, matPaperWarm, fit(0.0'f32, -0.045'f32, -0.14'f32, 0.24'f32, 0.042'f32, 0.18'f32)

    group "kitchenAlcove", moveBy(2.15'f32, 0.0'f32, 2.05'f32):
      part "counter", chamferBox, matOak, fit(0.0'f32, 0.44'f32, 0.0'f32, 1.25'f32, 0.88'f32, 0.62'f32)
      part "sink", unitBox, matBrushedAlum, fit(-0.12'f32, 0.885'f32, 0.0'f32, 0.54'f32, 0.04'f32, 0.44'f32)
      part "tap", unitCyl, matAgedBrass, fit(-0.12'f32, 0.99'f32, 0.22'f32, 0.026'f32, 0.22'f32, 0.026'f32)
      part "cupShelf", chamferBox, matOak, fit(0.0'f32, 1.48'f32, 0.18'f32, 1.15'f32, 0.036'f32, 0.24'f32)

    group "bed", moveBy(-1.75'f32, 0.0'f32, 1.65'f32):
      part "frame", chamferBox, matWalnut, fit(0.0'f32, 0.24'f32, 0.0'f32, 1.04'f32, 0.36'f32, 2.05'f32)
      part "mattress", blockMesh(vec3(0.96'f32, 0.20'f32, 1.96'f32), metres(0.04'f32), 2), enamel(vec3(0.28'f32, 0.29'f32, 0.27'f32), 0.0'f32, 0.92'f32), moveBy(0.0'f32, 0.50'f32, 0.0'f32)
      part "headboard", chamferBox, matWalnut, fit(0.0'f32, 0.58'f32, 1.02'f32, 1.06'f32, 0.92'f32, 0.06'f32)

    group "woodenRadio", moveBy(2.48'f32, 1.12'f32, -0.65'f32) * yaw(radians(-Turn * 0.25'f32)):
      part "body", blockMesh(vec3(0.28'f32, 0.17'f32, 0.14'f32), metres(0.012'f32), 2), matWalnut
      part "dialGlow", unitBox, matAmberStatus, fit(-0.04'f32, 0.01'f32, 0.072'f32, 0.14'f32, 0.05'f32, 0.005'f32)

  art.addArchiveFolder(site.child("archiveInDrawer", moveBy(0.25'f32, 0.072'f32, -1.56'f32 + pullM)))
  art.addBookshelfUnit(site.child("aptShelfW1", moveBy(-2.55'f32, 0.0'f32, -1.45'f32) * yaw(radians(Turn * 0.25'f32))), 1.75'f32, 2.85'f32, 7, 41)
  art.addBookshelfUnit(site.child("aptShelfE1", moveBy( 2.55'f32, 0.0'f32, -1.45'f32) * yaw(radians(-Turn * 0.25'f32))), 1.75'f32, 2.85'f32, 7, 47)

  for k in 0..2:
    art.addCeramicCup(site.child("stackedCup" & $k, moveBy(1.92'f32, 1.50'f32 + k.float32 * 0.088'f32, 2.22'f32)), filled = false)

  art.addWoodenChair(site.child("deskChair", moveBy(-0.25'f32, 0.0'f32, -0.92'f32)))
  art.addBrassDeskLamp(site.child("deskLamp", moveBy(-0.78'f32, 0.768'f32, -1.85'f32)), lit = not packingAct2End)

  if packingAct2End:
    art.addMonograph(site.child("leftMonograph", moveBy(-0.33'f32, 0.774'f32, -1.62'f32)), offprint = false)
    art.addTransitCase(site.child("transitCase", moveBy(-1.75'f32, 0.60'f32, 1.55'f32) * yaw(radians(0.14'f32))))
  else:
    art.addCharterSheet(site.child("compromisePage", moveBy(-0.33'f32, 0.774'f32, -1.62'f32)), slashedByCorin = false)
    art.addBlackPen(site.child("compromisePen", moveBy(-0.14'f32, 0.778'f32, -1.60'f32) * yaw(radians(0.08'f32))))
    art.addCeramicCup(site.child("waterCup", moveBy(0.18'f32, 0.768'f32, -1.82'f32)), filled = true)

proc addReadingRoom*(art:var Sculpture,site:Mount,doorX=0.57'f32) =
  ## Same survey and clear opening as addOfficeShell. Keep the glazing
  ## aperture open to the analytic sun. All trim follows the room mount.
  art.addOfficeShell(site,doorX,firedBond(),walkedOak())
  let sash=site.child("sash",moveBy(0,0,-2.27))
  assembly art,sash:
    part "apron",chamferBox,matWalnut,fit(0,0.66,0.025,2.01,0.098,0.052)
    part "lip",chamferBox,matOak,fit(0,0.711,0.053,2.08,0.026,0.112)
    part "lintel",chamferBox,matWalnut,fit(0,2.683,0.038,2.12,0.12,0.085)
    part "drip",chamferBox,matOak,fit(0,2.75,0.05,2.21,0.039,0.11)
    part "meeting",chamferBox,matWalnut,fit(0,1.38,-0.092,1.85,0.036,0.069)
    part "mullion",chamferBox,matWalnut,fit(0,1.70,-0.077,0.067,1.86,0.06)
    part "lock",chamferBox,matAgedBrass,fit(0,1.38,-0.028,0.090,0.064,0.042)
    part "rod",unitCyl,matAgedBrass,moveBy(0,2.74,0.20)*roll(radians(1.570796))*stretch(0.024,2.93,0.024)
    repeatAlong "side",2,i,moveBy((2*i-1).float32*0.959,0,0):
      part "jamb",chamferBox,matWalnut,fit(0,1.68,0.014,0.105,1.89,0.069)
      part "bead",chamferBox,matOak,fit(0,1.685,0.056,0.046,1.88,0.019)
      part "groove",chamferBox,matAgedBrass,fit(0,1.68,0.068,0.006,1.81,0.005)
    repeatAlong "bar",2,i,moveBy((2*i-1).float32*0.460,0,0):
      part "muntin",unitBox,matWalnut,fit(0,1.70,-0.096,0.021,1.86,0.034)
    repeatAlong "light",6,i,moveBy((i.float32-2.5)*0.305,2.325,-0.104):
      part "diamond",unitBox,matWroughtIron,roll(radians(0.458))*stretch(0.012,0.646,0.019)
      part "cross",unitBox,matWroughtIron,roll(radians(-0.458))*stretch(0.012,0.646,0.019)
  for i in 0..1:
    let sign=2*i.float32-1
    let wing=sash.child("wing" & $i,moveBy(sign*1.32,0,0.19))
    art.put(wing,"folds",if i==0:curtainDrapeL else:curtainDrapeR,matLinenCurtain,stretch(1,1.03,1))
    for j in 0..4:
      art.put(wing,"ring" & $j,torus(0.021,0.003,14,5),matAgedBrass,
        moveBy(-sign*(0.014+0.099*j.float32),2.739,0.01)*roll(radians(1.57)))
    art.put(wing,"end",unitOrb,matAgedBrass,fit(sign*0.15,2.74,0.01,0.042,0.034,0.034))
    let wall=site.child("sideTrim" & $i,moveBy(sign*2.075,0,0))
    art.put(wall,"skirt",chamferBox,matWalnut,fit(0,0.087,0,0.092,0.174,4.56))
    art.put(wall,"crown",chamferBox,matWalnut,fit(0,3.079,0,0.102,0.22,4.56))
    art.put(wall,"bead",chamferBox,matOak,fit(0,2.969,0,0.144,0.025,4.56))
    art.put(site,"beam" & $i,chamferBox,matWalnut,fit(0,3.112,sign*1.26,4.12,0.156,0.14))
  let door=site.child("frame",moveBy(doorX,0,2.279))
  assembly art,door:
    part "head",chamferBox,matWalnut,fit(0,2.16,0,1.075,0.105,0.09)
    part "crest",chamferBox,matOak,fit(0,2.60,0,1.11,0.065,0.09)
    repeatAlong "stile",2,i,moveBy((2*i-1).float32*0.494,0,0):
      part "post",chamferBox,matWalnut,fit(0,1.30,0,0.072,2.60,0.096)
      part "trim",chamferBox,matOak,fit(0,1.30,-0.048,0.045,2.60,0.015)
    repeatAlong "pane",4,i,moveBy((i.float32-1.5)*0.225,2.39,0):
      part "bar",unitBox,matWalnut,stretch(0.016,0.36,0.045)
    repeatAlong "panel",2,i,moveBy(0,0.50+i.float32*1.04,0):
      part "raised",chamferBox,matOak,fit(0,0,-0.008,0.675,0.765,0.02)
      part "field",bevelBox,matWalnut,fit(0,0,-0.022,0.639,0.727,0.014)
    part "lockPlate",chamferBox,matAgedBrass,fit(0.36,0.98,-0.008,0.072,0.193,0.018)
    part "lever",chamferBox,matAgedBrass,fit(0.311,1.0,-0.057,0.134,0.026,0.028)

from sculpt/interior import wornWalnut

proc addWritingDesk*(art:var Sculpture,site:Mount,top=0.771'f32) =
  ## Double pedestal desk. The origin is on the floor at its centre.
  if top<0.65 or top>0.95:raise newException(ValueError,"Expected a seated desk height in metres")
  let face=site.child("surface",moveBy(0,top,0))
  art.put(face,"slab",blockMesh(vec3(1.56,0.060,0.84),metres(0.007),3),wornWalnut(),moveBy(0,-0.03,0))
  assembly art,face:
    part "edge",chamferBox,matOak,fit(0,-0.064,0,1.53,0.013,0.815)
    part "inlay",chamferBox,matAgedBrass,fit(0,-0.071,0,1.52,0.004,0.807)
    part "apron",chamferBox,matWalnut,fit(0,-0.126,0,0.82,0.11,0.701)
    part "hide",chamferBox,matWornBlotter,fit(-0.035,0.0025,-0.076,0.677,0.005,0.477)
  let step=(top-0.163)/3
  for side in [-1'f32,1]:
    let base=site.child("bank" & $side,moveBy(side*0.56,0,0))
    assembly art,base:
      part "feet",chamferBox,matWalnut,fit(0,0.039,0,0.402,0.078,0.756)
      part "footBead",chamferBox,matOak,fit(0,0.084,0,0.396,0.012,0.748)
      part "case",chamferBox,matWalnut,fit(0,0.09+1.5*step,0,0.36,step*3,0.72)
      repeatAlong "drawer",3,i,moveBy(0,0.09+(i.float32+0.5)*step,-0.36):
        part "front",chamferBox,matOak,fit(0,0,-0.011,0.327,step-0.009,0.022)
        part "panel",bevelBox,matWalnut,fit(0,0,-0.024,0.294,step-0.036,0.009)
        part "pull",brassBailPull,matAgedBrass,moveBy(0,0,-0.034)*yaw(radians(3.14159))
        repeatAlong "boss",2,j,moveBy((2*j-1).float32*0.044,0,-0.033):
          part "rose",unitCyl,matAgedBrass,pitch(radians(1.57))*stretch(0.027,0.009,0.027)
