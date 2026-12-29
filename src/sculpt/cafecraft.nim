## Reusable High-Detail Sculptural Café & Tabletop Prop Geometry (`sculpt/cafecraft`).
## Pure parametric Nim geometry builders (zero external meshes):
## - Pulled-strap hand-thrown stoneware mug handle with clay attachment fillets
## - 12-flute French Picardie/Duralex bistro water tumbler + curved meniscus
## - Multi-band stepped feuilletage French butter croissant + curled flaky pastry shards
## - Double-layered folded hemmed café linen napkin & ergonomic demitasse spoon
## - Organic multi-variant slumped leather banquette bolsters, welt piping & bullnose walnut rail
## - Forged steel architectural shelf brackets, fluted brass pendant gallery, V60 ceramic dripper,
##   E61 commercial espresso machine grouphead/portafilter, hanging terracotta pot & cordate pothos leaves.
import std/math
import ./[api, forms, surface]

func fract(x: float32): float32 {.inline.} = x - floor(x)

proc clampSinPow(x, p: float32): float32 {.inline.} =
  pow(max(0.0'f32, sin(x)), p)

# ---------------------------------------------------------------------------
# Tabletop Hero Props
# ---------------------------------------------------------------------------
proc pulledMugHandle*(): Mesh =
  ## Hand-pulled stoneware ear-shaped strap handle with flattened oval cross-section
  ## and flared potter's clay attachment fillets where it joins the mug wall!
  patch(20, 32, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let ca = cos(ang); let sa = sin(ang)
    # Ear-shaped centerline curve in XY plane (attached to mug left wall at x = -0.043)
    # v = 0 -> top attachment (y = 0.060); v = 1 -> lower attachment (y = 0.017)
    let t = v
    let loopSin = max(0.0'f32, sin(t * float32(PI)))
    # Asymmetric graceful ear arch (slightly fuller near top thumb rest, tucking cleanly below!)
    let archBias = 1.0'f32 + 0.28'f32 * (1.0'f32 - t)
    let cx = -0.040'f32 - 0.029'f32 * pow(loopSin, 0.82'f32) * archBias
    let cy = 0.060'f32 - 0.043'f32 * t + 0.0085'f32 * sin(t * float32(PI) * 2.0'f32)
    # Approximate curve tangent for local normal in XY plane
    let dt = 0.01'f32
    let t2 = min(1.0'f32, t + dt)
    let ls2 = max(0.0'f32, sin(t2 * float32(PI)))
    let ab2 = 1.0'f32 + 0.28'f32 * (1.0'f32 - t2)
    let cx2 = -0.040'f32 - 0.029'f32 * pow(ls2, 0.82'f32) * ab2
    let cy2 = 0.060'f32 - 0.043'f32 * t2 + 0.0085'f32 * sin(t2 * float32(PI) * 2.0'f32)
    var tx = cx2 - cx; var ty = cy2 - cy
    let tLen = max(1e-5'f32, sqrt(tx * tx + ty * ty))
    tx /= tLen; ty /= tLen
    let nx = -ty; let ny = tx
    # Flared thumb-pinched clay fillet at both ends (t near 0 or 1)!
    let endFlare = 1.0'f32 + 0.52'f32 * (exp(-t * 9.0'f32) + exp(-(1.0'f32 - t) * 9.0'f32))
    let rThick = 0.0036'f32 * endFlare # radial strap thickness (flattened!)
    let rWide = 0.0066'f32 * (1.0'f32 + 0.35'f32 * (exp(-t * 9.0'f32) + exp(-(1.0'f32 - t) * 9.0'f32)))
    localPoint(cx + nx * rThick * ca, cy + ny * rThick * ca, rWide * sa), wrapU = true)

proc picardieTumbler*(): Mesh =
  ## Authentic 12-flute French Picardie / Duralex café water tumbler:
  ## faceted lower flutes transitioning smoothly into a crisp smooth drinking rim & weighted base!
  const
    # Profile stations (radius, y) from outer bottom center -> rim -> inner cavity -> inner base
    profile = [
      (0.0008'f32, 0.0'f32), (0.0255'f32, 0.0'f32), (0.0278'f32, 0.0035'f32),
      (0.0292'f32, 0.014'f32), (0.0315'f32, 0.036'f32), (0.0332'f32, 0.056'f32),
      (0.0342'f32, 0.064'f32), (0.0352'f32, 0.085'f32), (0.0348'f32, 0.088'f32),
      (0.0326'f32, 0.088'f32), (0.0318'f32, 0.084'f32), (0.0302'f32, 0.056'f32),
      (0.0280'f32, 0.016'f32), (0.0250'f32, 0.013'f32), (0.0008'f32, 0.0125'f32),
    ]
  patch(72, profile.len * 3 - 2, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let fIdx = v * float32(profile.len - 1)
    let i0 = min(profile.len - 2, int(floor(fIdx)))
    let frac = fIdx - float32(i0)
    var r = profile[i0][0] + (profile[i0 + 1][0] - profile[i0][0]) * frac
    let y = profile[i0][1] + (profile[i0 + 1][1] - profile[i0][1]) * frac
    # 12 crisp Picardie vertical facets on the outer lower wall (stations 2..6, y in 0.004..0.060)!
    if fIdx >= 1.5'f32 and fIdx <= 6.8'f32:
      let fluteBand = smoothstep(0.004'f32, 0.011'f32, y) * (1.0'f32 - smoothstep(0.052'f32, 0.062'f32, y))
      # Flat-chord faceted modulation (12 flat faces with crisp subtle corner ridges)
      let sector = ang * 12.0'f32 / Turn
      let sFrac = (sector - floor(sector)) - 0.5'f32
      let chordDrop = 1.0'f32 - 0.042'f32 * fluteBand * (0.25'f32 - sFrac * sFrac) * 4.0'f32
      r *= chordDrop
    localPoint(r * cos(ang), y, -r * sin(ang)), wrapU = true)

proc feuilletageCroissant*(): Mesh =
  ## Hyper-detailed curved French butter croissant with 5 deeply stepped overlapping
  ## lifted pastry wrap layers, curled tapering horns & micro-blistered flaky geometry!
  patch(44, 88, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let ca = cos(ang); let sa = sin(ang)
    let s = (v - 0.5'f32) * 2.0'f32 # -1..1 from left horn to right horn
    # Authentic ~158 deg crescent curl with slight natural organic bakery asymmetry
    let arcAng = s * 1.38'f32 + 0.04'f32 * sin(s * 3.1'f32)
    let arcR = 0.050'f32
    let cx = sin(arcAng) * arcR
    let cz = (cos(arcAng) - 0.65'f32) * arcR
    # Plump center tapering sharply to crisp curled croissant horns
    let env = pow(max(0.0'f32, 1.0'f32 - s * s), 0.64'f32)
    # Overlapping rolled triangular dough wraps: smooth-ramped stepped sawtooth with lifted flaky lip!
    let segCoord = abs(s) * 3.9'f32 + 0.14'f32 * ca
    let sf = fract(segCoord)
    let lapLip = smoothstep(0.0'f32, 0.16'f32, sf) * (1.0'f32 - 0.85'f32 * pow(sf, 0.78'f32))
    let lapScale = 1.0'f32 + 0.30'f32 * lapLip * (0.55'f32 + 0.45'f32 * max(0.0'f32, sa))
    # Prominent center overlapping triangular dough point draping over the crown!
    let topPoint = exp(-s * s * 16.0'f32) * smoothstep(-0.2'f32, 0.85'f32, sa)
    let crownScale = 1.0'f32 + 0.22'f32 * topPoint
    # Fine multi-harmonic blistered crust crinkle baked right into the silhouette!
    let crinkle = 1.0'f32 + 0.036'f32 * sin(ang * 7.0'f32 + s * 17.0'f32) +
                  0.022'f32 * cos(ang * 13.0'f32 - s * 29.0'f32)
    let radW = (0.0038'f32 + 0.0245'f32 * env) * lapScale * crownScale * crinkle
    let radH = (0.0034'f32 + 0.0205'f32 * env) * lapScale * crownScale * crinkle
    let nx = sin(arcAng); let nz = cos(arcAng)
    let localR = radW * ca
    let yShape = if sa < -0.50'f32: -0.50'f32 + (sa + 0.50'f32) * 0.22'f32 else: sa
    let flatY = max(0.0005'f32, radH * (yShape + 0.70'f32))
    localPoint(cx + nx * localR, flatY, cz + nz * localR), wrapU = true)

proc flakyPastryShard*(): Mesh =
  ## Crisp, convex shattered croissant crust flake (non-clipping dome) for plate & walnut crumbs!
  patch(8, 8, proc(u, v: float32): Point[Local] =
    let su = (u - 0.5'f32) * 2.0'f32
    let sv = (v - 0.5'f32) * 2.0'f32
    let taper = 0.35'f32 + 0.65'f32 * max(0.0'f32, sin(u * float32(PI)))
    let x = su * 0.0028'f32
    let z = sv * 0.0019'f32 * taper
    let dome = 0.0012'f32 * max(0.0'f32, 1.0'f32 - 0.65'f32 * (su * su + sv * sv))
    localPoint(x, 0.0004'f32 + dome, z))

proc foldedLinenNapkin*(): Mesh =
  ## Double-folded thick hemmed oatmeal café linen napkin with rounded folded spine,
  ## subtle stepped lower-fold peek, natural fabric drape & upturned corner!
  patch(28, 28, proc(u, v: float32): Point[Local] =
    let x = (u - 0.5'f32) * 0.168'f32
    let z = (v - 0.5'f32) * 0.188'f32
    # Soft pillowed 4mm folded fabric thickness tapering smoothly at edges into rolled hem
    let edgeX = smoothstep(0.0'f32, 0.07'f32, min(u, 1.0'f32 - u))
    let edgeZ = smoothstep(0.0'f32, 0.07'f32, min(v, 1.0'f32 - v))
    let loftThick = 0.0036'f32 * edgeX * edgeZ
    # Subtle natural ironed crease + organic soft drape wave + slight lifted front-left corner!
    let foldWave = 0.0016'f32 * sin(u * 5.8'f32 + v * 3.1'f32) + 0.0008'f32 * cos(u * 11.0'f32 - v * 7.5'f32)
    let cornerLift = 0.0024'f32 * exp(-((u - 0.08'f32) * (u - 0.08'f32) + (v - 0.90'f32) * (v - 0.90'f32)) * 18.0'f32)
    localPoint(x, 0.0012'f32 + loftThick + foldWave + cornerLift, z))

proc bistroDemitasseSpoon*(): Mesh =
  ## Ergonomic sculpted brushed-silver café demitasse spoon (concave oval bowl,
  ## slender arched neck, bevelled teardrop handle tail).
  patch(18, 32, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let ca = cos(ang); let sa = sin(ang)
    var rx, ry, yOff, zPos: float32
    if v < 0.36'f32:
      let bv = v / 0.36'f32
      rx = 0.0014'f32 + 0.0094'f32 * max(0.0'f32, sin(pow(max(0.0'f32, bv), 0.72'f32) * float32(PI)))
      ry = 0.0010'f32
      # Real dished concave bowl cavity dipping in the center (sa > 0 dips inside!)
      let dish = -0.0032'f32 * max(0.0'f32, sin(bv * float32(PI))) * (1.0'f32 - 0.45'f32 * abs(ca))
      yOff = 0.0034'f32 + dish
      zPos = (v - 0.5'f32) * 0.114'f32
    else:
      let hv = (v - 0.36'f32) / 0.64'f32
      # Constricted graceful neck flaring into classic French bistro paddle tail
      let flare = pow(max(0.0'f32, hv), 1.55'f32) * (1.0'f32 - 0.25'f32 * smoothstep(0.88'f32, 1.0'f32, hv))
      rx = 0.0017'f32 + 0.0034'f32 * flare
      ry = 0.00085'f32
      yOff = 0.0036'f32 + 0.0056'f32 * smoothstep(0.0'f32, 0.68'f32, hv) - 0.0014'f32 * smoothstep(0.72'f32, 1.0'f32, hv)
      zPos = (v - 0.5'f32) * 0.114'f32
    localPoint(rx * ca, yOff + ry * sa, zPos), wrapU = true)

# ---------------------------------------------------------------------------
# Architectural Banquette, Barware, Brackets, Pendants & Espresso Equipment
# ---------------------------------------------------------------------------
proc slumpedBoothBolster*(w, h, d: float32; variant: int): Mesh =
  ## Hand-upholstered cognac leather banquette channel cushion with per-bolster
  ## organic sit-slump, subtle lumbar crease ripples, and deeply tucked welt seams!
  let ph = float32(variant) * 1.93'f32 + 0.4'f32
  let slumpBias = 0.07'f32 * sin(ph * 2.1'f32)
  patch(22, 28, proc(u, v: float32): Point[Local] =
    let x = (u - 0.5'f32) * w
    let y = (v - 0.5'f32) * h
    let crownU = clampSinPow(u * float32(PI), 0.54'f32)
    let crownV = clampSinPow(v * float32(PI), 0.34'f32)
    let lumbar = 1.0'f32 + (0.15'f32 + slumpBias) * sin(v * float32(PI) * 2.0'f32 - 0.42'f32)
    # Subtle diagonal upholstery tension ripples unique to each bolster cushion!
    let wrinkle = 1.0'f32 + 0.028'f32 * sin(v * 18.0'f32 + u * 5.2'f32 + ph) * crownU * crownV
    let z = d * (0.24'f32 + 0.76'f32 * crownU * crownV * lumbar * wrinkle)
    localPoint(x, y, z))

proc weltPipingCord*(h: float32): Mesh =
  ## Vertical rounded stitched leather piping welt tucked between adjacent booth bolsters!
  sweep(proc(u: float32): Point[Local] =
    localPoint(0.0'f32, (u - 0.5'f32) * h, 0.002'f32 * sin(u * float32(PI))),
    0.0044'f32, 16)

proc bullnoseCrownRail*(length: float32): Mesh =
  ## Architectural bullnose-rounded oiled-walnut booth cap rail (replaces flat sharp planks!).
  patch(20, 12, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let ca = cos(ang); let sa = sin(ang)
    # Rounded bullnose front (+Z), flat rear wall mount (-Z), softly eased top & bottom!
    let z = if ca > 0.0'f32: 0.056'f32 * pow(ca, 0.72'f32) else: -0.052'f32 * pow(-ca, 0.45'f32)
    let y = 0.0175'f32 * (if sa >= 0.0'f32: pow(sa, 0.62'f32) else: -pow(-sa, 0.62'f32))
    let x = (v - 0.5'f32) * length
    localPoint(x, y, z), wrapU = true)

proc forgedShelfBracket*(): Mesh =
  ## Architectural L-shaped forged blackened-steel bar shelf bracket with sleek diagonal gusset!
  sweep(proc(u: float32): Point[Local] =
    var y, z: float32
    if u < 0.42'f32:
      let t = u / 0.42'f32
      y = -0.115'f32 + 0.105'f32 * t
      z = -0.088'f32 + 0.175'f32 * t
    elif u < 0.72'f32:
      let t = (u - 0.42'f32) / 0.30'f32
      y = -0.010'f32
      z = 0.087'f32 - 0.185'f32 * t
    else:
      let t = (u - 0.72'f32) / 0.28'f32
      y = -0.010'f32 - 0.105'f32 * t
      z = -0.098'f32
    localPoint(0.0'f32, y, z), 0.0068'f32, 22)

proc flutedPendantGallery*(): Mesh =
  ## Detailed spun-brass café pendant lamp socket gallery with stepped decorative rings & collar!
  revolve(@[
    (0.001'f32, 0.052'f32), (0.046'f32, 0.052'f32), (0.049'f32, 0.055'f32),
    (0.044'f32, 0.060'f32), (0.036'f32, 0.064'f32), (0.038'f32, 0.067'f32),
    (0.024'f32, 0.072'f32), (0.022'f32, 0.086'f32), (0.024'f32, 0.090'f32),
    (0.015'f32, 0.094'f32), (0.012'f32, 0.106'f32), (0.001'f32, 0.106'f32),
  ], 40)

proc ceramicPourOverDripper*(): Mesh =
  ## Classic ribbed V60 ceramic pour-over coffee dripper cone with flared base collar!
  patch(48, 22, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    var r, y: float32
    if v < 0.16'f32:
      # Base collar ring resting on shelf
      let bv = v / 0.16'f32
      r = 0.054'f32 - 0.028'f32 * bv
      y = 0.004'f32 + 0.006'f32 * bv
    else:
      let cv = (v - 0.16'f32) / 0.84'f32
      let spiralRib = 0.0022'f32 * sin(ang * 12.0'f32 + cv * 5.0'f32)
      r = 0.024'f32 + 0.036'f32 * cv + spiralRib
      y = 0.010'f32 + 0.076'f32 * cv
    localPoint(r * cos(ang), y, -r * sin(ang)), wrapU = true)

proc syrupPourerSpout*(): Mesh =
  ## Tapered brass bar-pourer nozzle inserted into apothecary café syrup bottles!
  sweep(proc(u: float32): Point[Local] =
    let y = 0.218'f32 + 0.038'f32 * u
    let x = 0.012'f32 * u * u
    localPoint(x, y, 0.0'f32), 0.0032'f32, 10)

proc espressoGrouphead*(): Mesh =
  ## Classic Italian E61 chrome commercial espresso machine grouphead bell!
  revolve(@[
    (0.001'f32, 0.0'f32), (0.042'f32, 0.0'f32), (0.045'f32, 0.014'f32),
    (0.038'f32, 0.022'f32), (0.036'f32, 0.072'f32), (0.042'f32, 0.082'f32),
    (0.034'f32, 0.092'f32), (0.014'f32, 0.098'f32), (0.001'f32, 0.098'f32),
  ], 32)

proc portafilterHandle*(): Mesh =
  ## Turned walnut espresso portafilter handle extending forward from the E61 grouphead!
  revolve(@[
    (0.001'f32, 0.0'f32), (0.009'f32, 0.0'f32), (0.011'f32, 0.032'f32),
    (0.0155'f32, 0.095'f32), (0.0145'f32, 0.128'f32), (0.008'f32, 0.136'f32),
    (0.001'f32, 0.136'f32),
  ], 24)

proc hangingTerracottaPot*(): Mesh =
  ## Turned Mediterranean terracotta hanging planter pot with rolled top collar!
  revolve(@[
    (0.001'f32, 0.0'f32), (0.068'f32, 0.0'f32), (0.095'f32, 0.142'f32),
    (0.104'f32, 0.146'f32), (0.104'f32, 0.168'f32), (0.092'f32, 0.168'f32),
    (0.086'f32, 0.138'f32), (0.001'f32, 0.132'f32),
  ], 36)

proc pothosLeafBlade*(curl: float32 = 0.0'f32): Mesh =
  ## Authentic cordate (heart-shaped) trailing pothos leaf blade with distinct basal lobes,
  ## central midrib V-trough, graceful drip-tip arch & subtle natural leaf curl!
  patch(16, 20, proc(u, v: float32): Point[Local] =
    let s = (u - 0.5'f32) * 2.0'f32 # -1..1 across leaf width
    # Cordate heart-leaf outline: full rounded basal lobes tapering to a pointed drip tip!
    let baseWidth = 0.035'f32 + 0.965'f32 * max(0.0'f32, sin(pow(max(0.0'f32, v), 0.48'f32) * float32(PI))) * (1.0'f32 - 0.28'f32 * v)
    let x = s * 0.028'f32 * baseWidth
    # Slight basal lobe lift near v = 0, s != 0 for real heart-shaped notch
    let heartNotch = 0.0055'f32 * abs(s) * exp(-v * 6.0'f32)
    let y = -v * 0.074'f32 + heartNotch
    let z = 0.0052'f32 * abs(s) * baseWidth + (0.012'f32 + curl * 0.006'f32) * sin(v * float32(PI)) - (0.009'f32 + curl * 0.004'f32) * v * v
    localPoint(x, y, z))
