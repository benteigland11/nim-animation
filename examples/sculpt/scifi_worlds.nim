## Sci-Fi Cinema Ground Terrain Atlas (`sculpt/terrain`):
## Four iconic planetary ground surfaces inspired by Dune, Interstellar, and Prometheus / BR2049,
## synthesized 100% programmatically in Nim with zero external scans, heightmaps, or textures:
## 1. `arrakisDunes`: Sweeping razorback barchan dune crest, 3D aeolian wind ripples, yardang rock & spice sparkle
## 2. `millersPlanet`: Ankle-deep windswept tidal mirror over rippled dark silt + colossal mist-veiled tidal wave wall
## 3. `mannsPlanet`: Translucent cyan-SSS fractured glacier shelf, crevasses, sastrugi drifts & backlit ice seracs
## 4. `lv426Basalt`: Storm-drenched hexagonal black basalt, sulfur-rimmed rain pools, brooding amber storm & volcanic crags
import std/math
import ../../src/sculpt
import ../../src/sculpt/[cinema, alpine]

# ===========================================================================
# Shared Procedural Distant Terrain Massifs (Arrakis Erg, Manns Glacier, LV-426 Crags)
# ===========================================================================
var
  arrakisRange: Massif
  arrakisRangeReady = false
  millersWaveRange: Massif
  millersWaveReady = false
  mannsRange: Massif
  mannsRangeReady = false
  lv426Range: Massif
  lv426RangeReady = false

let arrakisLand = addr arrakisRange
let millersWaveLand = addr millersWaveRange
let mannsLand = addr mannsRange
let lv426Land = addr lv426Range

func arrakisDuneSea(x, d: float32): float32 =
  ## Endless rolling wind-sculpted Sahara/Arrakis megadune erg receding kilometers into dusty amber haze.
  ## Smoothly tapers from 0 at d=380m so no ray can ever slip beneath the front edge!
  let frontFade = smoothstep(380.0'f32, 1050.0'f32, d)
  let p = vec3(x, 0.0'f32, d)
  let warp = fbm3(p * 0.00045'f32, 3, seed = 701'u32)
  let phase = (d * 0.00135'f32 + x * 0.00058'f32) + 2.1'f32 * warp
  # Knife-edge asymmetric barchan megadunes + far Wadi Rum shield-wall sandstone mesas
  let ridge1 = 1.0'f32 - abs(sin(phase + 0.42'f32 * sin(phase)))
  let ridge2 = 1.0'f32 - abs(sin((d * 0.0026'f32 - x * 0.00095'f32) + 1.5'f32 * warp))
  let swell = fbm3(p * 0.00085'f32, 3, seed = 733'u32)
  # Dramatic far sandstone shield-wall massif on the far-left & distant horizon (> 2.2 km)
  let mesaNoise = ridged3(vec3(x * 0.00075'f32, 0.0'f32, d * 0.00075'f32), 5, seed = 773'u32)
  let farMesa = smoothstep(2000.0'f32, 4200.0'f32, d) * smoothstep(0.38'f32, 0.78'f32, mesaNoise) * 320.0'f32
  let baseLift = smoothstep(420.0'f32, 5200.0'f32, d) * 110.0'f32
  frontFade * (baseLift + 105.0'f32 * pow(ridge1, 1.55'f32) + 42.0'f32 * pow(ridge2, 1.5'f32) + 30.0'f32 * swell + farMesa)

func mannsGlacierPeaks(x, d: float32): float32 =
  ## Stark serrated frozen mountain wall & glacier-carved valleys.
  let p = vec3(x, 0.0'f32, d)
  let fold = fbm3(p * 0.0008'f32, 4, seed = 811'u32)
  let xx = x + 160.0'f32 * fold
  func peak(px, pd, w, h, k: float32): float32 =
    h - sqrt(px * px + w * pd * pd) * k
  let far = max(max(peak(xx + 1950, d - 5100, 1.05, 1180, 0.62), peak(xx - 420, d - 4500, 0.85, 1260, 0.68)),
                peak(xx - 2100, d - 5300, 1.10, 1090, 0.60))
  let mid = max(peak(xx + 1150, d - 2800, 0.88, 490, 0.52), peak(xx - 1250, d - 3100, 0.92, 540, 0.50))
  let crags = ridged3(vec3(xx * 0.0020'f32, fold, d * 0.0018'f32), 6, seed = 829'u32, 2.12'f32, 0.56'f32)
  max(far, mid) + 110.0'f32 * fold + (crags - 0.50'f32) * 260.0'f32

func lv426Crags(x, d: float32): float32 =
  ## Jagged volcanic basalt massif split by a misty central valley pass!
  let p = vec3(x, 0.0'f32, d)
  let fold = fbm3(p * 0.0009'f32, 4, seed = 919'u32)
  let xx = x + 130.0'f32 * fold
  func peak(px, pd, w, h, k: float32): float32 =
    h - sqrt(px * px + w * pd * pd) * k
  let leftWall = peak(xx + 1550, d - 4200, 0.95, 1080, 0.64)
  let rightWall = peak(xx - 1480, d - 4000, 0.92, 1040, 0.62)
  let backRidge = peak(xx - 120, d - 6000, 1.35, 860, 0.48)
  let valleyCut = -260.0'f32 * exp(-pow((xx + 80.0'f32) / 920.0'f32, 2'f32))
  let jagged = ridged3(vec3(xx * 0.0024'f32, fold, d * 0.0021'f32), 6, seed = 947'u32, 2.15'f32, 0.58'f32)
  max(max(leftWall, rightWall), backRidge) + valleyCut + (jagged - 0.48'f32) * 280.0'f32

proc ensureArrakisRange() =
  if not arrakisRangeReady:
    arrakisRange = carveRange(-4600'f32, 380'f32, 32.0'f32, 260, 210, arrakisDuneSea, steps = 0, incision = 0.0'f32)
    arrakisRangeReady = true

func millersWaveWall(x, d: float32): float32 =
  ## REAL 3D 900-meter towering oceanic tidal wave mountain ("Those aren't mountains... they're waves.")
  ## Sweeps smoothly up from 0m at d=950m into a colossal concave ocean wall with real 3D churning
  ## ocean swells, slanted water-sheet ridges, and a dramatic asymmetric crest line!
  let p = vec3(x, 0.0'f32, d)
  let crestWarp = fbm3(vec3(x * 0.00038'f32, 0.0'f32, 0.4'f32), 3, seed = 641'u32) * 320.0'f32
  # Slightly curved approaching wave front peaking right-of-center & sweeping gracefully across the horizon
  let waveFrontD = 2650.0'f32 + 0.000045'f32 * (x - 280.0'f32) * (x - 280.0'f32) + crestWarp
  # Smooth concave climb from d=950m up to the towering crest at waveFrontD, then plunging behind!
  let u = clamp((d - 950.0'f32) / max(waveFrontD - 950.0'f32, 200.0'f32), 0.0'f32, 1.0'f32)
  let backDrop = 1.0'f32 - smoothstep(waveFrontD, waveFrontD + 950.0'f32, d)
  # Concave exponential wave ramp (steepening dramatically near the breaking crest!)
  let concave = pow(u, 1.85'f32)
  # Monumental height modulation across the horizon (peaks ~610m right-of-center so ~22% stark sky frames the curling crest!)
  let peakEnv = 220.0'f32 + 390.0'f32 * exp(-pow((x - 240.0'f32) / 1950.0'f32, 2'f32))
  let crestJitter = fbm3(vec3(x * 0.0016'f32, 0.0'f32, d * 0.0009'f32), 4, seed = 709'u32) * 46.0'f32
  let baseWall = (peakEnv + crestJitter) * concave * backDrop
  # REAL 3D CHOPPY OCEAN SWELLS & MULTI-SCALE SLANTED RUSHING WATER RIDGES climbing the 600-meter face!
  let swell1 = fbm3(vec3(x * 0.0052'f32, d * 0.0036'f32, 1.3'f32), 4, seed = 761'u32)
  let swell2 = ridged3(vec3(x * 0.014'f32 + swell1 * 0.65'f32, d * 0.0078'f32, 3.7'f32), 4, seed = 823'u32) - 0.5'f32
  let chop3 = fbm3(vec3(x * 0.032'f32, d * 0.022'f32, 6.1'f32), 3, seed = 907'u32)
  let swellAmp = smoothstep(0.08'f32, 0.62'f32, u) * backDrop
  max(0.0'f32, baseWall + (swell1 * 26.0'f32 + swell2 * 20.0'f32 + chop3 * 8.5'f32) * swellAmp)

proc ensureMillersWave() =
  if not millersWaveReady:
    millersWaveRange = carveRange(-4600'f32, 950'f32, 26.0'f32, 340, 190, millersWaveWall, steps = 0, incision = 0.0'f32)
    millersWaveReady = true
proc ensureMannsRange() =
  if not mannsRangeReady:
    mannsRange = carveRange(-3800'f32, 900'f32, 30.0'f32, 240, 200, mannsGlacierPeaks, steps = 3, incision = 0.042'f32)
    mannsRangeReady = true

proc ensureLv426Range() =
  if not lv426RangeReady:
    lv426Range = carveRange(-3600'f32, 850'f32, 28.0'f32, 240, 200, lv426Crags, steps = 3, incision = 0.050'f32)
    lv426RangeReady = true

# ===========================================================================
# WORLD 1: ARRAKIS — Monumental Liwa / Wadi Rum Star Dunes & Monolith Crag (Dune)
# ===========================================================================
biome pub arrakisBiome:
  grid = (420, 420)
  span = (140.0, 200.0)
  origin = (-70.0, -188.0)
  seed = 10191
  erosion:
    droplets = 0
    maxSteps = 1
    thermalIters = 2
    talusAngleDeg = 33.0
    puddleFill = 0.0
    capillaryPasses = 0
    seed = 10191
  outcrops:
    count = 0
  cobbles:
    count = 0
  pebbles:
    count = 0
  grass:
    clumps = 0
  litter:
    count = 0
  leaves:
    count = 0

func arrakisDuneRidge(x, z, cx, crestH, windS, slipS, sharp: float32): float32 =
  ## Exact asymmetric Sahara star-dune profile: gentle windward backslope (< 0), razor knife crest,
  ## steep 32-deg avalanche slip face (> 0)!
  let dx = x - cx
  let absDx = sqrt(dx * dx + sharp)
  let slope = if dx < 0.0'f32: windS else: slipS
  crestH - absDx * slope

func arrakisCrest1(z: float32): float32 =
  ## Hero foreground sweeping S-curve knife crest starting right in front of the camera and snaking gracefully to mid-right!
  1.2'f32 + 5.8'f32 * sin(z * 0.072'f32 + 0.25'f32) - 0.08'f32 * z

func arrakisCrest2(z: float32): float32 =
  ## Monumental second sweeping star-dune chain rising across center-right & behind the foreground slip face!
  20.0'f32 + 11.0'f32 * sin(z * 0.048'f32 - 0.75'f32) + 0.20'f32 * z

func arrakisCrest3(z: float32): float32 =
  ## Distant sweeping erg ridge across the back half (strictly z < -55 so it NEVER blocks sun onto foreground!)
  -16.0'f32 + 15.0'f32 * sin(z * 0.036'f32 + 1.2'f32) - 0.22'f32 * z

func arrakisMonolith(x, z: float32): float32 =
  ## Towering Wadi Rum stratified red-sandstone inselberg rising cleanly out of the mid-left erg sea!
  let mx = x + 36.0'f32
  let mz = z + 112.0'f32
  let p = vec3(mx * 0.042'f32, 0.0'f32, mz * 0.042'f32)
  let warp = fbm3(p, 3, seed = 613'u32) * 5.8'f32
  let d = sqrt(pow((mx + warp) / 18.5'f32, 2'f32) + pow((mz - warp * 0.7'f32) / 14.0'f32, 2'f32))
  let baseH = 29.0'f32 * smoothstep(1.20'f32, 0.20'f32, d)
  if baseH < 0.05'f32: return 0.0'f32
  let cleft = ridged3(vec3(mx * 0.09'f32, 0.0'f32, mz * 0.09'f32), 4, seed = 677'u32)
  let terrace = floor(baseH * 0.35'f32) * 0.55'f32 + (baseH * 0.35'f32 - floor(baseH * 0.35'f32)) * 2.3'f32
  max(0.0'f32, baseH * 0.72'f32 + terrace * 0.45'f32 + (cleft - 0.5'f32) * 5.5'f32 * smoothstep(1.1'f32, 0.35'f32, d))

func arrakisUplift(x, z: float32): float32 =
  let p = vec3(x, 0.0'f32, z)
  let h1 = arrakisDuneRidge(x, z, arrakisCrest1(z),
                            4.2'f32 + 1.6'f32 * sin(z * 0.068'f32 - 0.2'f32) + max(0.0'f32, -z - 8.0'f32) * 0.045'f32,
                            0.18'f32, 0.58'f32, 0.025'f32)
  let h2 = arrakisDuneRidge(x, z, arrakisCrest2(z),
                            11.8'f32 + 2.6'f32 * sin(z * 0.050'f32 - 0.4'f32) + max(0.0'f32, -z - 35.0'f32) * 0.042'f32,
                            0.17'f32, 0.59'f32, 0.055'f32)
  # Third megadune rises strictly in the mid-distance (z < -42) so foreground windward slope catches full blazing sun!
  let farMask = smoothstep(-32.0'f32, -68.0'f32, z)
  let h3 = -20.0'f32 + farMask * (20.0'f32 + arrakisDuneRidge(x, z, arrakisCrest3(z),
                            16.5'f32 + 3.2'f32 * sin(z * 0.035'f32 + 1.1'f32),
                            0.16'f32, 0.58'f32, 0.09'f32))
  let backErg = 12.5'f32 * smoothstep(-95.0'f32, -182.0'f32, z) * (0.76'f32 + 0.24'f32 * sin(x * 0.042'f32 + 0.8'f32))
  let ergFloor = max(max(h1, h2), max(h3, backErg - 4.0'f32))
  let swell = 0.22'f32 * fbm3(p * 0.045'f32, 3, seed = 97'u32)
  let mono = arrakisMonolith(x, z)
  max(ergFloor + swell, ergFloor * 0.22'f32 + mono)

func arrakisHardness(x, z: float32): float32 =
  ## Expose stratified red Wadi Rum sandstone strictly on the steep monolith faces!
  let mono = arrakisMonolith(x, z)
  clamp(smoothstep(3.0'f32, 9.0'f32, mono) * 0.96'f32, 0.0'f32, 0.98'f32)

const
  # Scorching low 14-deg Sahara/Arrakis sun raking cleanly from left-west: ignites EVERY windward ripple crest
  # in blazing copper-gold while plunging every 32-deg leeward slip face into rich deep burnt-umber shadow!
  ArrakisSunDir* = unit(vec3(-0.90'f32, 0.245'f32, -0.36'f32))
  ArrakisSunEnergy* = vec3(13.8'f32, 8.2'f32, 4.1'f32)
  ArrakisAlpine = AlpineLight(
    sun: ArrakisSunDir,
    irradiance: vec3(10.8, 6.2, 3.1),
    sky: vec3(0.56, 0.42, 0.30),
    haze: vec3(0.84, 0.54, 0.30),
    snowline: 9999.0'f32,
    extinction: 0.00038'f32,
  )

proc arrakisSky*(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.gcsafe, raises: [].} =
  discard t
  let d = ray.rawVec3
  let elev = d[1]
  let sunCos = max(0.0'f32, dot(d, ArrakisSunDir))
  let h = arrakisLand.probe(eye.rawVec3, d)
  if h.piece >= 0:
    let n = h.normal
    let ndl = max(0.0'f32, dot(n, ArrakisSunDir))
    let irr = ArrakisAlpine.irradiance * ndl * 0.15'f32 + vec3(0.18, 0.11, 0.075)
    let litSand = vec3(0.48'f32 * irr[0], 0.26'f32 * irr[1], 0.125'f32 * irr[2])
    let atten = exp(-h.dist * ArrakisAlpine.extinction)
    let hazeCol = lerp(vec3(0.76, 0.48, 0.27), vec3(1.28, 0.78, 0.38), pow(sunCos, 2.0'f32) * 0.72'f32)
    return lerp(hazeCol, litSand, clamp(atten, 0.0'f32, 1.0'f32))

  # Rich Greig Fraser / Dune burnt-amber & dusty slate-bronze desert sky (NO pasted fake moon!)
  let horizon = lerp(vec3(0.82, 0.52, 0.28), vec3(1.42, 0.84, 0.40), pow(sunCos, 1.8'f32) * 0.78'f32)
  let zenith = vec3(0.22, 0.26, 0.34)
  var sky = lerp(horizon, zenith, smoothstep(-0.01'f32, 0.52'f32, elev))
  # Scorching dust-veiled desert sun forward-scatter glow on left horizon
  sky = sky + vec3(1.55, 0.90, 0.42) * (pow(sunCos, 5.0'f32) * 0.52'f32 + pow(sunCos, 38.0'f32) * 1.8'f32)
  # High wind-sheared desert dust veils & subtle cirrus wisps
  if elev > 0.005'f32:
    let uv = vec3(d[0] / (elev + 0.14'f32) * 0.22'f32, 0.0'f32, d[2] / (elev + 0.14'f32) * 0.22'f32)
    let dustN = fbm3(uv, 4, seed = 757'u32) * 0.5'f32 + 0.5'f32
    let dustBand = smoothstep(0.28'f32, 0.78'f32, dustN) * exp(-elev * 5.8'f32)
    sky = lerp(sky, lerp(vec3(0.86, 0.56, 0.31), vec3(1.32, 0.82, 0.42), pow(sunCos, 2.0'f32)), dustBand * 0.48'f32)
  sky

var arrakisPatch*: GroundPatch
var arrakisForeMesh*: Mesh
var arrakisForeGrains*: Mesh
var arrakisForeAir*: Mesh
var arrakisReady = false

proc buildArrakisForeRippleMesh(): Mesh =
  ## Ultra-fine 3D physically displaced foreground ripple patch (360x360 over 10m x 11m = ~2.8cm vertices)
  ## seamlessly stitched into the monumental erg so near ripples cast REAL 3D ray-traced crest shadows!
  const cols = 320
  const rows = 340
  const minX = -5.8'f32
  const maxX = 1.6'f32
  const minZ = -4.5'f32
  const maxZ = 4.4'f32
  let n = cols * rows
  let dx = (maxX - minX) / float32(cols - 1)
  let dz = (maxZ - minZ) / float32(rows - 1)
  var hs = newSeq[float32](n)
  var slips = newSeq[float32](n)
  for z in 0..<rows:
    let wz = minZ + float32(z) * dz
    let vEdge = smoothstep(0.0'f32, 0.28'f32, float32(z) / float32(rows - 1)) *
                smoothstep(1.0'f32, 0.78'f32, float32(z) / float32(rows - 1))
    for x in 0..<cols:
      let wx = minX + float32(x) * dx
      let uEdge = smoothstep(0.0'f32, 0.28'f32, float32(x) / float32(cols - 1)) *
                  smoothstep(1.0'f32, 0.78'f32, float32(x) / float32(cols - 1))
      let gs = sampleGround(arrakisPatch, wx, wz)
      let slip = smoothstep(0.26'f32, 0.42'f32, gs.normal[0])
      let rip = aeolianRipple(wx, wz)
      let blend = uEdge * vEdge
      # Seamless zero-seam transition: tucks smoothly below macro erg at border, +1.5mm inside!
      let lift = lerp(-0.008'f32, 0.0018'f32, smoothstep(0.0'f32, 0.55'f32, blend))
      hs[z * cols + x] = gs.height + lift + rip.h * (1.0'f32 - slip) * blend
      slips[z * cols + x] = slip
  result = Mesh(
    vertices: newSeq[Point[Local]](n),
    normals: newSeq[Normal[Local]](n),
    uv: newSeq[array[2, float32]](n),
    varying: newSeq[Vec3](n),
    triangles: newSeqOfCap[array[3, int32]]((cols - 1) * (rows - 1) * 2),
  )
  for z in 0..<rows:
    let wz = minZ + float32(z) * dz
    let v = float32(z) / float32(rows - 1)
    for x in 0..<cols:
      let wx = minX + float32(x) * dx
      let u = float32(x) / float32(cols - 1)
      let idx = z * cols + x
      let xl = max(0, x - 1); let xr = min(cols - 1, x + 1)
      let zd = max(0, z - 1); let zu = min(rows - 1, z + 1)
      let gx = (hs[z * cols + xr] - hs[z * cols + xl]) / (float32(max(1, xr - xl)) * dx)
      let gz = (hs[zu * cols + x] - hs[zd * cols + x]) / (float32(max(1, zu - zd)) * dz)
      let nl = sqrt(gx * gx + 1.0'f32 + gz * gz)
      result.vertices[idx] = localPoint(wx, hs[idx], wz)
      result.normals[idx] = Normal[Local](vec3(-gx / nl, 1.0'f32 / nl, -gz / nl))
      result.uv[idx] = [u, v]
      result.varying[idx] = [0.0'f32, 0.0'f32, slips[idx]]
  for z in 0 ..< rows - 1:
    for x in 0 ..< cols - 1:
      let a = int32(z * cols + x)
      let b = a + 1
      let c = a + int32(cols)
      let d = c + 1
      result.triangles.add [a, c, d]
      result.triangles.add [a, d, b]
  result.validate()

proc ensureArrakisWorld*() =
  ensureArrakisRange()
  if not arrakisReady:
    arrakisPatch = buildGroundPatch(arrakisBiome(), arrakisUplift, arrakisHardness)
    for i in 0 ..< arrakisPatch.mesh.vertices.len:
      let n = arrakisPatch.mesh.normals[i].rawVec3
      arrakisPatch.mesh.varying[i][2] = smoothstep(0.28'f32, 0.44'f32, n[0])
    arrakisForeMesh = buildArrakisForeRippleMesh()
    # Exact foreground surface height callback matching arrakisForeMesh so every single 3D grain seats flush!
    let foreHeightFn: GroundUplift = proc(wx, wz: float32): float32 =
      let gs = sampleGround(arrakisPatch, wx, wz)
      let slip = smoothstep(0.26'f32, 0.42'f32, gs.normal[0])
      let rip = aeolianRipple(wx, wz)
      gs.height + 0.0018'f32 + rip.h * (1.0'f32 - slip)
    let foreMask: GroundUplift = proc(wx, wz: float32): float32 =
      # Pack grains densely in the 0.30m..2.8m near-lens wedge so foreground reads as fine granular sand (not sparse pebbles!)
      let gs = sampleGround(arrakisPatch, wx, wz)
      let windOk = 1.0'f32 - smoothstep(0.22'f32, 0.36'f32, gs.normal[0])
      let nearW = exp(-pow((wz - 2.45'f32) / 1.55'f32, 2'f32)) * exp(-pow((wx + 2.15'f32) / 1.55'f32, 2'f32))
      windOk * nearW
    # 90,000 fine 3D physical quartz/iron-oxide/magnetite grains (0.55mm..1.85mm) densely carpeting the near ripple crests!
    arrakisForeGrains = scatterSandGrains(
      arrakisPatch, count = 90000, minRad = 0.00055'f32, maxRad = 0.00185'f32,
      boxMinX = -4.2'f32, boxMaxX = -0.3'f32, boxMinZ = 0.2'f32, boxMaxZ = 3.5'f32,
      seed = 10211'u32, crestBias = 0.72'f32, airborneMaxH = 0.0'f32,
      surfaceHeightFn = foreHeightFn, maskFn = foreMask)
    # 9,000 subtle fine saltating sand particles skimming low (0.4cm..11cm) above the sunlit foreground crests!
    arrakisForeAir = scatterSandGrains(
      arrakisPatch, count = 9000, minRad = 0.00045'f32, maxRad = 0.00115'f32,
      boxMinX = -3.8'f32, boxMaxX = -0.5'f32, boxMinZ = 0.6'f32, boxMaxZ = 3.3'f32,
      seed = 10247'u32, crestBias = 0.74'f32, airborneMaxH = 0.11'f32,
      surfaceHeightFn = foreHeightFn, maskFn = foreMask)
    arrakisReady = true

proc arrakisDunes*(t: Tick, bounces = 2): Exposure =
  ensureArrakisWorld()
  # Low, tactile Greig Fraser ground-skimming 35mm lens (34cm above sunlit windward ripple crest!):
  # Foreground resolves thousands of real 3D quartz/magnetite grains & airborne saltating sand while
  # monumental star-dune chains, dark umber slip-faces, Wadi Rum spur & distant mesas tower behind!
  let ex = -2.2'f32
  let ez = 3.6'f32
  let eg = sampleGround(arrakisPatch, ex, ez)
  let ripE = aeolianRipple(ex, ez)
  let tx = 1.6'f32
  let tz = -34.0'f32
  let tg = sampleGround(arrakisPatch, tx, tz)
  let eye = worldPoint(ex, eg.height + ripE.h + 0.28'f32, ez)
  let target = worldPoint(tx, tg.height + 1.55'f32, tz)
  result = composeShot(t, eye, target, degrees(34))
  result.light.illuminate(sunlight(Direction[World](ArrakisSunDir), ArrakisSunEnergy, degrees(1.5)), arrakisSky, bounces)
  result.light.film = fmAgXPunchy
  result.light.exposure = 1.04'f32
  result.light.focus = 3.2'f32
  result.light.aperture = 0.0006'f32 # Tack-sharp hyperfocal 65mm IMAX depth from 40cm grains to 4km mesas!
  result.light.stratifyLens = true
  result.light.bloom = 0.026'f32
  result.light.halation = 0.020'f32
  result.light.grain = 0.007'f32
  result.light.vignette = 0.26'f32
  result.light.extinction = vec3(0.0, 0.0, 0.0)
  result.light.hazeStart = 0.0'f32

  let m = root().child("arrakis", identity[Local, Local]())
  result.art.put(m, "erg", arrakisPatch.mesh, arrakisSand())
  result.art.put(m, "foreRipples", arrakisForeMesh, arrakisSand())
  if arrakisForeGrains.triangles.len > 0:
    result.art.put(m, "crestGrains", arrakisForeGrains, sandGrain())
  if arrakisForeAir.triangles.len > 0:
    result.art.put(m, "saltation", arrakisForeAir, sandGrain())

var arrakisMacroMesh*: Mesh
var arrakisMacroGrains*: Mesh
var arrakisMacroFine*: Mesh
var arrakisMacroAir*: Mesh
var arrakisMacroReady = false

proc buildArrakisMacroPatch(): Mesh =
  ## Ultra-dense 320x320 micro-ripple patch (1.6m x 2.0m = 5mm vertex resolution!) feathered smoothly
  ## around its outer border so a crane camera can rise seamlessly from 9cm macro to 40cm wide!
  const cols = 320
  const rows = 320
  const minX = -3.0'f32
  const maxX = -1.4'f32
  const minZ = 1.4'f32
  const maxZ = 3.4'f32
  let n = cols * rows
  let dx = (maxX - minX) / float32(cols - 1)
  let dz = (maxZ - minZ) / float32(rows - 1)
  var hs = newSeq[float32](n)
  for z in 0..<rows:
    let wz = minZ + float32(z) * dz
    let vEdge = smoothstep(0.0'f32, 0.18'f32, float32(z) / float32(rows - 1)) *
                smoothstep(1.0'f32, 0.82'f32, float32(z) / float32(rows - 1))
    for x in 0..<cols:
      let wx = minX + float32(x) * dx
      let uEdge = smoothstep(0.0'f32, 0.18'f32, float32(x) / float32(cols - 1)) *
                  smoothstep(1.0'f32, 0.82'f32, float32(x) / float32(cols - 1))
      let blend = uEdge * vEdge
      let gs = sampleGround(arrakisPatch, wx, wz)
      let rip = aeolianRipple(wx, wz)
      let microBump = valueNoise3(vec3(wx * 220.0'f32, 0.0'f32, wz * 220.0'f32), seed = 739'u32) * 0.0014'f32
      let lift = lerp(-0.004'f32, 0.0030'f32, smoothstep(0.0'f32, 0.55'f32, blend))
      hs[z * cols + x] = gs.height + lift + rip.h + microBump * blend
  result = Mesh(
    vertices: newSeq[Point[Local]](n),
    normals: newSeq[Normal[Local]](n),
    uv: newSeq[array[2, float32]](n),
    varying: newSeq[Vec3](n),
    triangles: newSeqOfCap[array[3, int32]]((cols - 1) * (rows - 1) * 2),
  )
  for z in 0..<rows:
    let wz = minZ + float32(z) * dz
    let v = float32(z) / float32(rows - 1)
    for x in 0..<cols:
      let wx = minX + float32(x) * dx
      let u = float32(x) / float32(cols - 1)
      let idx = z * cols + x
      let xl = max(0, x - 1); let xr = min(cols - 1, x + 1)
      let zd = max(0, z - 1); let zu = min(rows - 1, z + 1)
      let gx = (hs[z * cols + xr] - hs[z * cols + xl]) / (float32(max(1, xr - xl)) * dx)
      let gz = (hs[zu * cols + x] - hs[zd * cols + x]) / (float32(max(1, zu - zd)) * dz)
      let nl = sqrt(gx * gx + 1.0'f32 + gz * gz)
      result.vertices[idx] = localPoint(wx, hs[idx], wz)
      result.normals[idx] = Normal[Local](vec3(-gx / nl, 1.0'f32 / nl, -gz / nl))
      result.uv[idx] = [u, v]
      result.varying[idx] = [0.0'f32, 0.0'f32, 0.0'f32]
  for z in 0 ..< rows - 1:
    for x in 0 ..< cols - 1:
      let a = int32(z * cols + x)
      let b = a + 1
      let c = a + int32(cols)
      let d = c + 1
      result.triangles.add [a, c, d]
      result.triangles.add [a, d, b]
  result.validate()

proc ensureArrakisMacro*() =
  ensureArrakisWorld()
  if not arrakisMacroReady:
    arrakisMacroMesh = buildArrakisMacroPatch()
    let macroHeightFn: GroundUplift = proc(wx, wz: float32): float32 =
      let gs = sampleGround(arrakisPatch, wx, wz)
      let rip = aeolianRipple(wx, wz)
      let microBump = valueNoise3(vec3(wx * 220.0'f32, 0.0'f32, wz * 220.0'f32), seed = 739'u32) * 0.0014'f32
      gs.height + 0.0030'f32 + rip.h + microBump
    # Soft Gaussian feather mask so macro grains blend 100% seamlessly into surrounding foreground ripples (ZERO box seam!)
    let macroFeather: GroundUplift = proc(wx, wz: float32): float32 =
      exp(-pow((wx + 2.15'f32) / 1.05'f32, 2'f32) - pow((wz - 2.35'f32) / 1.15'f32, 2'f32))
    # Layer 1: 38,000 coarser wind-sorted crest grains (0.9mm..2.5mm) riding the ripple crests!
    arrakisMacroGrains = scatterSandGrains(
      arrakisPatch, count = 38000, minRad = 0.0009'f32, maxRad = 0.0025'f32,
      boxMinX = -3.45'f32, boxMaxX = -0.85'f32, boxMinZ = 0.95'f32, boxMaxZ = 3.55'f32,
      seed = 10501'u32, crestBias = 0.78'f32, airborneMaxH = 0.0'f32,
      surfaceHeightFn = macroHeightFn, maskFn = macroFeather)
    # Layer 2: 36,000 dense fine individual sand grains (0.45mm..1.25mm) blanketing slopes & troughs!
    arrakisMacroFine = scatterSandGrains(
      arrakisPatch, count = 36000, minRad = 0.00045'f32, maxRad = 0.00125'f32,
      boxMinX = -3.25'f32, boxMaxX = -1.05'f32, boxMinZ = 1.25'f32, boxMaxZ = 3.45'f32,
      seed = 10537'u32, crestBias = 0.25'f32, airborneMaxH = 0.0'f32,
      surfaceHeightFn = macroHeightFn, maskFn = macroFeather)
    # Layer 3: 6,500 sunlit saltating airborne grains lifting off the ripple crests in the wind!
    arrakisMacroAir = scatterSandGrains(
      arrakisPatch, count = 6500, minRad = 0.00045'f32, maxRad = 0.0013'f32,
      boxMinX = -2.65'f32, boxMaxX = -1.70'f32, boxMinZ = 1.75'f32, boxMaxZ = 2.95'f32,
      seed = 10589'u32, crestBias = 0.80'f32, airborneMaxH = 0.075'f32,
      surfaceHeightFn = macroHeightFn)
    arrakisMacroReady = true

proc arrakisMacro*(t: Tick, bounces = 2): Exposure =
  ## Ultra-intimate Dune sand-particle macro (9cm above ripple crest!): 90,000+ real 3D physical quartz,
  ## amber iron-oxide, cream feldspar, black magnetite & spice grains casting razor micro-shadows +
  ## windblown saltating particles flying off the sunlit crest against softly defocused giant dunes!
  ensureArrakisMacro()

  let ex = -2.20'f32
  let ez = 3.02'f32
  let eg = sampleGround(arrakisPatch, ex, ez)
  let ripE = aeolianRipple(ex, ez)
  let tx = -2.14'f32
  let tz = 2.38'f32
  let tg = sampleGround(arrakisPatch, tx, tz)
  let ripT = aeolianRipple(tx, tz)
  let eye = worldPoint(ex, eg.height + ripE.h + 0.095'f32, ez)
  let target = worldPoint(tx, tg.height + ripT.h + 0.012'f32, tz)
  result = composeShot(t, eye, target, degrees(26)) # Classic 85mm tactile macro-cinema lens!
  # Ultra-low 10-deg raking golden-hour sun so EVERY single 1mm quartz grain casts a crisp dark micro-shadow!
  let macroSun = unit(vec3(-0.94'f32, 0.175'f32, -0.29'f32))
  result.light.illuminate(sunlight(Direction[World](macroSun), vec3(15.2, 8.8, 4.2), degrees(1.2)), arrakisSky, bounces)
  result.light.film = fmAgXPunchy
  result.light.exposure = 1.04'f32
  result.light.focus = length((target - eye).rawVec3)
  result.light.aperture = 0.0055'f32 # Creamy macro cinema bokeh softening the towering dune sea behind tack-sharp foreground grains!
  result.light.stratifyLens = true
  result.light.bloom = 0.030'f32
  result.light.halation = 0.022'f32
  result.light.grain = 0.005'f32
  result.light.vignette = 0.24'f32
  result.light.extinction = vec3(0.0, 0.0, 0.0)
  result.light.hazeStart = 0.0'f32

  let m = root().child("arrakisMacro", identity[Local, Local]())
  result.art.put(m, "erg", arrakisPatch.mesh, arrakisSand())
  result.art.put(m, "foreRipples", arrakisForeMesh, arrakisSand())
  result.art.put(m, "macroSand", arrakisMacroMesh, arrakisSand())
  result.art.put(m, "coarseGrains", arrakisMacroGrains, sandGrain())
  result.art.put(m, "fineGrains", arrakisMacroFine, sandGrain())
  result.art.put(m, "airGrains", arrakisMacroAir, sandGrain())

# ===========================================================================
# WORLD 2: MILLER'S PLANET — Endless Ankle-Deep Lagoon & 3D Ray-Traced Wave Wall (Interstellar)
# ===========================================================================
biome pub millersBiome:
  grid = (260, 260)
  span = (72.0, 90.0)
  origin = (-36.0, -84.0)
  seed = 2014
  erosion:
    droplets = 0
    maxSteps = 1
    thermalIters = 2
    talusAngleDeg = 28.0
    puddleFill = 0.0
    capillaryPasses = 0
    seed = 2014
  outcrops:
    count = 0
  cobbles:
    count = 850
    scale = 0.028..0.115
    roundness = 0.80
    preferFlow = 0.0
    preferSlope = 0.0
    embed = 0.62
    minSlope = 0.0
    maxSlope = 1.2
  pebbles:
    count = 4200
    scale = 0.008..0.026
    roundness = 0.76
    preferFlow = 0.0
    preferSlope = 0.0
    embed = 0.50
    minSlope = 0.0
    maxSlope = 1.2
  grass:
    clumps = 0
  litter:
    count = 0
  leaves:
    count = 0

func millersBedUplift(x, z: float32): float32 =
  ## Ultra-flat submerged dark Icelandic glacial-sand & shale lagoon shelf (~4.5 cm below water)
  ## with gentle submerged black-sand bars rising near the surface in the near foreground!
  let p = vec3(x, 0.0'f32, z)
  let warp = fbm3(p * 0.42'f32, 3, seed = 211'u32)
  let ripple = sin(z * 11.5'f32 + x * 3.8'f32 + 2.8'f32 * warp) * 0.0075'f32
  let shoal = 0.032'f32 * fbm3(p * 0.18'f32, 3, seed = 313'u32)
  -0.048'f32 + shoal + ripple

proc buildShallowOceanMesh(spec: BiomeSpec, waterY: float32): Mesh =
  ## Continuous ankle-deep windswept ocean sheet built from 10 non-commensurate directional
  ## trochoidal ocean wave components (`sampleOceanSpectrum`) — ZERO periodic horizontal stripes!
  let cols = 260
  let rows = 280
  let n = cols * rows
  let dx = spec.widthX / float32(cols - 1)
  let dz = spec.depthZ / float32(rows - 1)
  result = Mesh(
    vertices: newSeq[Point[Local]](n),
    normals: newSeq[Normal[Local]](n),
    uv: newSeq[array[2, float32]](n),
    varying: newSeq[Vec3](n),
    triangles: newSeqOfCap[array[3, int32]]((cols - 1) * (rows - 1) * 2),
  )
  for z in 0..<rows:
    let wz = spec.originZ + float32(z) * dz
    let v = float32(z) / float32(rows - 1)
    # Taper wave amplitude gently in the far distance (> 28m) to avoid sub-pixel aliasing at the horizon!
    let distAtten = 1.0'f32 - 0.65'f32 * smoothstep(-16.0'f32, -75.0'f32, wz)
    for x in 0..<cols:
      let wx = spec.originX + float32(x) * dx
      let u = float32(x) / float32(cols - 1)
      let idx = z * cols + x
      let w = sampleOceanSpectrum(wx, wz, swellScale = 0.92'f32 * distAtten)
      let nl = sqrt(w.gx * w.gx + 1.0'f32 + w.gz * w.gz)
      result.vertices[idx] = localPoint(wx, waterY + w.h, wz)
      result.normals[idx] = Normal[Local](vec3(-w.gx / nl, 1.0'f32 / nl, -w.gz / nl))
      result.uv[idx] = [u, v]
      result.varying[idx] = [0.05'f32, 0.0'f32, 0.0'f32]
  for z in 0 ..< rows - 1:
    for x in 0 ..< cols - 1:
      let a = int32(z * cols + x)
      let b = a + 1
      let c = a + int32(cols)
      let d = c + 1
      result.triangles.add [a, c, d]
      result.triangles.add [a, d, b]
  result.validate()

const
  # Stark cold-white Gargantua-lit high overcast illumination from left-behind the tidal wall!
  MillersSunDir = unit(vec3(-0.36'f32, 0.36'f32, -0.86'f32))
  MillersSunEnergy = vec3(7.4'f32, 7.8'f32, 8.4'f32)

proc millersSky(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.gcsafe, raises: [].} =
  discard t
  let d = ray.rawVec3
  let elev = d[1]
  let sunCos = max(0.0'f32, dot(d, MillersSunDir))
  # Stark Interstellar pale silver-slate sky dome (Hoyte van Hoytema cool desaturated palette!)
  let horizonCol = vec3(0.62, 0.67, 0.71)
  let zenithCol = vec3(0.24, 0.30, 0.37)
  var sky = lerp(horizonCol, zenithCol, smoothstep(-0.01'f32, 0.54'f32, elev))
  sky = sky + vec3(0.55, 0.58, 0.62) * pow(sunCos, 6.0'f32) * 0.55'f32
  if elev > 0.01'f32:
    let uv = vec3(d[0] / (elev + 0.14'f32) * 0.28'f32, 0.0'f32, d[2] / (elev + 0.14'f32) * 0.28'f32)
    let cN = fbm3(uv, 4, seed = 521'u32) * 0.5'f32 + 0.5'f32
    let cloud = smoothstep(0.32'f32, 0.74'f32, cN) * smoothstep(0.01'f32, 0.14'f32, elev)
    let cloudCol = lerp(vec3(0.30, 0.35, 0.41), vec3(0.88, 0.92, 0.95), pow(sunCos, 2.2'f32) * 0.60'f32 + 0.28'f32)
    sky = lerp(sky, cloudCol, cloud * 0.66'f32)

  # Seamless endless dark mirror ocean below the horizon line for rays beyond the 90m foreground mesh!
  if elev < 0.0'f32:
    let fres = pow(clamp(1.0'f32 + elev, 0.0'f32, 1.0'f32), 4.0'f32)
    let oceanDeep = vec3(0.036, 0.052, 0.062)
    return lerp(oceanDeep, horizonCol * 0.88'f32, fres * 0.84'f32)

  # REAL 3D RAY-TRACED 900-METER TIDAL WAVE MOUNTAIN (`millersWaveLand`)!
  let h = millersWaveLand.probe(eye.rawVec3, d)
  if h.piece >= 0:
    let n = h.normal
    let ndl = max(0.0'f32, dot(n, MillersSunDir))
    let viewDot = max(0.0'f32, dot(n, d * -1.0'f32))
    let fres = 0.02'f32 + 0.98'f32 * pow(1.0'f32 - viewDot, 5.0'f32)
    # Height fraction up the 900m oceanic mountain face (0 = churning base, 1 = sunlit breaking crest!)
    let hitY = eye.rawVec3[1] + d[1] * h.dist
    let hitX = eye.rawVec3[0] + d[0] * h.dist
    let hitZ = eye.rawVec3[2] + d[2] * h.dist
    let hFrac = clamp(hitY / 560.0'f32, 0.0'f32, 1.0'f32)
    # Multi-scale 3D oceanic turbulence & sea-foam churn on the real 3D hit position!
    let foamN = fbm3(vec3(hitX * 0.012'f32, hitY * 0.014'f32, hitZ * 0.012'f32), 4, seed = 829'u32) * 0.5'f32 + 0.5'f32
    let fineFoam = fbm3(vec3(hitX * 0.036'f32, hitY * 0.042'f32, hitZ * 0.036'f32), 3, seed = 887'u32) * 0.5'f32 + 0.5'f32
    # Deep North-Atlantic dark slate-navy lower wall -> storm-teal mid-face -> backlit translucent sea-glass crest!
    let deepWater = vec3(0.008, 0.018, 0.026)
    let midWater = vec3(0.020, 0.044, 0.056)
    let backlitCrest = vec3(0.10, 0.24, 0.28) * (0.65'f32 + 0.70'f32 * pow(sunCos, 1.5'f32))
    var body = lerp(deepWater, midWater, smoothstep(0.08'f32, 0.62'f32, hFrac))
    body = lerp(body, backlitCrest, smoothstep(0.68'f32, 0.96'f32, hFrac))
    # Direct Gargantua sunlight + crisp grazing Fresnel sky reflection off the real 3D choppy wave swells!
    let reflDir = d - n * (2.0'f32 * dot(d, n))
    let specGlint = pow(max(0.0'f32, dot(reflDir, MillersSunDir)), 44.0'f32)
    var wCol = body * (0.42'f32 + 0.92'f32 * ndl)
    wCol = lerp(wCol, sky * 0.78'f32, clamp(fres * 0.40'f32, 0.0'f32, 0.52'f32))
    wCol = wCol + vec3(0.75, 0.82, 0.88) * (specGlint * 0.55'f32)
    # Real 3D-slope-driven breaking whitecap foam on steep churning crests & roaring base surf!
    let steepChop = smoothstep(0.45'f32, 0.82'f32, 1.0'f32 - n[1]) * smoothstep(0.54'f32, 0.86'f32, foamN * 0.65'f32 + fineFoam * 0.35'f32)
    let crestBreak = smoothstep(0.82'f32, 0.98'f32, hFrac + (foamN - 0.5'f32) * 0.18'f32)
    let foamMask = clamp(steepChop * 0.45'f32 * smoothstep(0.14'f32, 0.65'f32, hFrac) + crestBreak * 0.84'f32, 0.0'f32, 0.88'f32)
    let foamLit = vec3(0.76, 0.82, 0.86) * (0.58'f32 + 0.50'f32 * ndl)
    wCol = lerp(wCol, foamLit, foamMask)
    # Roaring cold sea-mist & spray envelope hugging the base where the wall slams into the lagoon!
    let baseMist = exp(-hitY * 0.011'f32) * (0.48'f32 + 0.36'f32 * foamN)
    wCol = lerp(wCol, horizonCol * 0.92'f32, clamp(baseMist, 0.0'f32, 0.84'f32))
    # Subtle atmospheric perspective keeping the dark towering wave silhouette menacing & crisp!
    let atten = exp(-h.dist * 0.00010'f32)
    return lerp(horizonCol, wCol, clamp(atten, 0.0'f32, 1.0'f32))
  sky

var millersPatch: GroundPatch
var millersOcean: Mesh
var millersReady = false

proc millersPlanet*(t: Tick, bounces = 2): Exposure =
  ensureMillersWave()
  if not millersReady:
    millersPatch = buildGroundPatch(millersBiome(), millersBedUplift)
    for i in 0 ..< millersPatch.mesh.varying.len:
      millersPatch.mesh.varying[i][0] = 0.96'f32
    millersOcean = buildShallowOceanMesh(millersPatch.spec, waterY = 0.0'f32)
    millersReady = true

  let ex = 0.0'f32
  let ez = 2.8'f32
  let eye = worldPoint(ex, 0.42'f32, ez) # Low ankle-deep IMAX lagoon perspective!
  let target = worldPoint(0.15'f32, 0.48'f32, -8.5'f32)
  result = composeShot(t, eye, target, degrees(34))
  result.light.illuminate(sunlight(Direction[World](MillersSunDir), MillersSunEnergy, degrees(2.8)), millersSky, bounces)
  result.light.film = fmAgXPunchy
  result.light.exposure = 1.08'f32
  result.light.focus = 8.0'f32
  result.light.aperture = 0.0018'f32 # Crisp IMAX deep focus from foreground submerged ripples to the 900m wave!
  result.light.stratifyLens = true
  result.light.bloom = 0.022'f32
  result.light.halation = 0.016'f32
  result.light.grain = 0.006'f32
  result.light.vignette = 0.24'f32
  result.light.extinction = vec3(0.0, 0.0, 0.0) # Wave wall & horizon already carry analytical oceanic mist!
  result.light.hazeStart = 0.0'f32

  let m = root().child("millers", identity[Local, Local]())
  result.art.put(m, "siltBed", millersPatch.mesh, tidalSiltBed())
  result.art.put(m, "oceanSheet", millersOcean, shallowOceanWater())
  # Scatter dark wet volcanic shale cobbles along the near foreground shoal (pure dark basalt, zero green moss!)
  let cobbles = scatterRocks(millersPatch, millersPatch.spec.cobbles, millersPatch.spec.seed + 211'u32, detail = 2)
  if cobbles.triangles.len > 0:
    result.art.put(m, "cobbles", cobbles, alienBasaltRock())

# ===========================================================================
# WORLD 3: MANN'S PLANET — Fractured Translucent Blue Glacier & Frozen Clouds (Interstellar)
# ===========================================================================
biome pub mannsBiome:
  grid = (260, 260)
  span = (9.5, 12.0)
  origin = (-4.75, -9.6)
  seed = 4073
  erosion:
    droplets = 6000
    maxSteps = 32
    inertia = 0.35
    capacityFactor = 2.6
    erodeRate = 0.14
    depositRate = 0.24
    thermalIters = 8
    talusAngleDeg = 46.0
    puddleFill = 0.0
    capillaryPasses = 0
    seed = 4073
  outcrops:
    count = 0
  cobbles:
    count = 0
  pebbles:
    count = 1800
    scale = 0.008..0.024
    roundness = 0.06
    preferFlow = 0.35
    preferSlope = 0.65
    embed = 0.42
    minSlope = 0.0
    maxSlope = 2.0
  grass:
    clumps = 0
  litter:
    count = 0
  leaves:
    count = 0

func mannsUplift(x, z: float32): float32 =
  ## Fractured glacial pressure shelf split by a diagonal blue-ice crevasse trough & wind-carved sastrugi!
  let p = vec3(x, 0.0'f32, z)
  let grade = max(0.0'f32, -z + 1.5'f32) * 0.026'f32
  # Diagonal fractured glacial crevasse slicing cleanly through the midground
  let crevLine = x - (0.32'f32 * z + 0.55'f32 * sin(z * 0.55'f32))
  let crevasse = -0.52'f32 * exp(-pow(crevLine / 0.62'f32, 2'f32))
  # Upturned shattered pressure ridges flanking both lips of the crevasse
  let lipRidge = 0.28'f32 * exp(-pow((abs(crevLine) - 0.92'f32) / 0.58'f32, 2'f32))
  let outerWall = 0.38'f32 * smoothstep(1.6'f32, 4.2'f32, abs(crevLine))
  # Wind-carved sastrugi ice waves & sharp glacial steps
  let sastrugi = 0.085'f32 * ridged3(vec3(x * 0.72'f32, 0.0'f32, z * 1.45'f32), 3, seed = 431'u32)
  let microIce = 0.032'f32 * fbm3(p * 1.8'f32, 3, seed = 479'u32)
  grade + crevasse + lipRidge + outerWall + sastrugi + microIce

func mannsHardness(x, z: float32): float32 =
  ## Exposed slick blue glacier ice along the crevasse lips & steep fractures; wind-packed snow on outer flats!
  let crevLine = x - (0.32'f32 * z + 0.55'f32 * sin(z * 0.55'f32))
  let lipIce = exp(-pow((abs(crevLine) - 0.72'f32) / 0.85'f32, 2'f32))
  let troughIce = exp(-pow(crevLine / 0.55'f32, 2'f32))
  clamp(max(lipIce * 0.88'f32, troughIce * 0.95'f32), 0.0'f32, 0.96'f32)

const
  # Low 15-deg pale cold alien sun backlighting the jagged translucent blue-ice seracs!
  MannsSunDir = unit(vec3(-0.62'f32, 0.26'f32, -0.74'f32))
  MannsSunEnergy = vec3(9.4'f32, 9.8'f32, 10.6'f32)
  MannsAlpine = AlpineLight(
    sun: MannsSunDir,
    irradiance: vec3(8.2, 8.6, 9.4),
    sky: vec3(0.42, 0.62, 0.88),
    haze: vec3(0.62, 0.72, 0.82),
    snowline: -200.0'f32, # Entire mountain range encased in solid glacial ice & snow!
    extinction: 0.00024'f32,
  )

proc mannsSky(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.gcsafe, raises: [].} =
  discard t
  let d = ray.rawVec3
  let elev = d[1]
  let sunCos = max(0.0'f32, dot(d, MannsSunDir))
  let h = mannsLand.probe(eye.rawVec3, d)
  if h.piece >= 0:
    var mtn = mannsLand.slopeLight(h, MannsAlpine)
    let coldVeil = exp(-max(0.0'f32, elev) * 16.0'f32)
    return lerp(mtn, vec3(0.68, 0.78, 0.88), clamp(coldVeil * 0.26'f32, 0.0'f32, 0.55'f32))
  let horizon = lerp(vec3(0.64, 0.74, 0.84), vec3(0.96, 0.99, 1.05), pow(sunCos, 2.5'f32) * 0.60'f32)
  let zenith = vec3(0.14, 0.25, 0.44)
  var sky = lerp(horizon, zenith, smoothstep(-0.02'f32, 0.50'f32, elev))
  sky = sky + vec3(0.88, 0.94, 1.05) * (pow(sunCos, 10.0'f32) * 0.45'f32 + pow(sunCos, 64.0'f32) * 1.6'f32)
  # Eerie frozen-cloud strata hanging like solid ice shelves in the upper atmosphere!
  if elev > 0.04'f32:
    let uv = vec3(d[0] / (elev + 0.14'f32) * 0.34'f32, 0.0'f32, d[2] / (elev + 0.14'f32) * 0.34'f32)
    let cN = fbm3(uv, 4, seed = 659'u32) * 0.5'f32 + 0.5'f32
    let frozenCloud = smoothstep(0.42'f32, 0.66'f32, cN) * smoothstep(0.04'f32, 0.18'f32, elev) * (1.0'f32 - smoothstep(0.45'f32, 0.78'f32, elev))
    let shelfCol = lerp(vec3(0.32, 0.46, 0.62), vec3(0.92, 0.96, 1.02), pow(sunCos, 1.8'f32) * 0.55'f32 + 0.35'f32)
    sky = lerp(sky, shelfCol, frozenCloud * 0.72'f32)
  sky

var mannsPatch: GroundPatch
var mannsReady = false

proc mannsPlanet*(t: Tick, bounces = 2): Exposure =
  ensureMannsRange()
  if not mannsReady:
    mannsPatch = buildGroundPatch(mannsBiome(), mannsUplift, mannsHardness)
    mannsReady = true
  let ex = -0.32'f32
  let ez = 1.18'f32
  let eg = sampleGround(mannsPatch, ex, ez)
  let tx = -0.18'f32
  let tz = -2.65'f32
  let tg = sampleGround(mannsPatch, tx, tz)
  let eye = worldPoint(ex, eg.height + 0.82'f32, ez)
  let target = worldPoint(tx, tg.height + 0.20'f32, tz)
  result = composeShot(t, eye, target, degrees(36))
  result.light.illuminate(sunlight(Direction[World](MannsSunDir), MannsSunEnergy, degrees(1.2)), mannsSky, bounces)
  result.light.film = fmAgXPunchy
  result.light.exposure = 1.04'f32
  result.light.focus = length((target - eye).rawVec3)
  result.light.aperture = 0.0018'f32 # Crisp IMAX glacier focus!
  result.light.stratifyLens = true
  result.light.bloom = 0.024'f32
  result.light.halation = 0.014'f32
  result.light.grain = 0.006'f32
  result.light.vignette = 0.24'f32
  result.light.extinction = vec3(0.0, 0.0, 0.0)
  result.light.hazeStart = 0.0'f32
  addGroundTerrain(result.art, root(), "manns", mannsPatch,
                   groundFinish = glacialIceGround(),
                   stoneFinish = glacialIceShard())
  # Chipped, serrated glacial ice seracs & sheared ash-streaked ice plates flanking the crevasse!
  let seracMask: GroundUplift = proc(x, z: float32): float32 =
    let crevLine = x - (0.32'f32 * z + 0.55'f32 * sin(z * 0.55'f32))
    let nearLip = exp(-pow((abs(crevLine) - 0.85'f32) / 0.72'f32, 2'f32))
    let notLens = smoothstep(0.15'f32, -0.85'f32, z)
    nearLip * notLens
  let seracs = scatterSlabs(mannsPatch, count = 78, minScale = 0.12'f32, maxScale = 0.38'f32,
                            aspectY = 0.82'f32, tilt = 0.72'f32, sidesMin = 5, sidesMax = 7,
                            seed = 4099'u32, maskFn = seracMask, embed = 0.48'f32, chipAmp = 0.24'f32)
  if seracs.triangles.len > 0:
    result.art.put(root(), "iceSeracs", seracs, glacialIceShard())
  let iceShards = scatterSlabs(mannsPatch, count = 240, minScale = 0.022'f32, maxScale = 0.082'f32,
                               aspectY = 0.46'f32, tilt = 0.85'f32, sidesMin = 5, sidesMax = 6,
                               seed = 4127'u32, embed = 0.44'f32, chipAmp = 0.22'f32)
  if iceShards.triangles.len > 0:
    result.art.put(root(), "iceShards", iceShards, glacialIceShard())
  # 36,000 real 3D wind-blown crystalline snow/ice grains & dark volcanic moraine grit flecks in the near foreground!
  let gritHeight: GroundUplift = proc(wx, wz: float32): float32 = sampleGround(mannsPatch, wx, wz).height
  let iceGrit = scatterSandGrains(
    mannsPatch, count = 36000, minRad = 0.0012'f32, maxRad = 0.0042'f32,
    boxMinX = -2.4'f32, boxMaxX = 2.2'f32, boxMinZ = -3.2'f32, boxMaxZ = 0.9'f32,
    seed = 4159'u32, crestBias = 0.0'f32, airborneMaxH = 0.0'f32, surfaceHeightFn = gritHeight)
  if iceGrit.triangles.len > 0:
    result.art.put(root(), "glacialGrit", iceGrit, glacialGrit())

# ===========================================================================
# WORLD 4: LV-426 / EXOMOON — Storm-Drenched Hexagonal Basalt & Sulfur Pools (Prometheus / BR2049)
# ===========================================================================
biome pub lv426Biome:
  grid = (250, 250)
  span = (9.5, 12.0)
  origin = (-4.75, -9.6)
  seed = 4260
  erosion:
    droplets = 22000
    maxSteps = 44
    inertia = 0.28
    capacityFactor = 3.4
    erodeRate = 0.20
    depositRate = 0.34
    thermalIters = 12
    talusAngleDeg = 44.0
    puddleFill = 0.96
    capillaryPasses = 12
    seed = 4260
  outcrops:
    count = 0
  cobbles:
    count = 540
    scale = 0.022..0.075
    roundness = 0.24
    preferFlow = 0.82
    preferSlope = 0.28
    embed = 0.48
    minSlope = 0.0
    maxSlope = 1.6
  pebbles:
    count = 4200
    scale = 0.006..0.020
    roundness = 0.26
    preferFlow = 0.78
    preferSlope = 0.30
    embed = 0.42
    minSlope = 0.0
    maxSlope = 1.6
  grass:
    clumps = 0
  litter:
    count = 0
  leaves:
    count = 0

func lv426Uplift(x, z: float32): float32 =
  let p = vec3(x, 0.0'f32, z)
  let cx = 0.30'f32 * sin(z * 0.38'f32 - 0.3'f32)
  let dx = x - cx
  let grade = max(0.0'f32, -z + 1.4'f32) * 0.015'f32
  let bank = 0.46'f32 * (1.0'f32 - exp(-(dx * dx) / 1.75'f32)) + 0.28'f32 * smoothstep(1.25'f32, 3.8'f32, abs(dx))
  # Dramatic stepped hexagonal volcanic basalt columns framing both valley flanks!
  let hex = voronoi2(x * 1.9'f32, z * 1.9'f32, jitter = 0.20'f32, seed = 426'u32)
  let hexTerrace = (floor(hex.cellId * 5.0'f32) * 0.048'f32) * smoothstep(0.65'f32, 2.0'f32, abs(dx))
  let undul = 0.085'f32 * fbm3(p * 0.42'f32, 3, seed = 503'u32) + 0.025'f32 * fbm3(p * 1.5'f32, 3, seed = 577'u32)
  # Wide glossy storm-rain mirror basin in foreground + upper pool reflecting the fiery amber cloud rift!
  let px1 = x - (cx + 0.04'f32)
  let pz1 = z + 1.85'f32
  let pool1 = -0.19'f32 * exp(-(px1 * px1) / 0.68'f32 - (pz1 * pz1) / 1.25'f32)
  let sill1 = 0.075'f32 * exp(-pow((z + 0.15'f32) / 0.42'f32, 2'f32)) * exp(-(dx * dx) / 2.2'f32)
  let pz2 = z + 5.25'f32
  let pool2 = -0.18'f32 * exp(-(dx * dx) / 0.72'f32 - (pz2 * pz2) / 1.15'f32)
  let sill2 = 0.070'f32 * exp(-pow((z + 3.55'f32) / 0.40'f32, 2'f32)) * exp(-(dx * dx) / 2.2'f32)
  grade + bank + hexTerrace + undul + pool1 + sill1 + pool2 + sill2

func lv426Hardness(x, z: float32): float32 =
  let cx = 0.30'f32 * sin(z * 0.38'f32 - 0.3'f32)
  clamp(smoothstep(0.55'f32, 1.75'f32, abs(x - cx)) * 0.90'f32, 0.0'f32, 0.94'f32)

const
  # Fiery low 11-deg alien storm-rift light piercing through dark slate-teal storm clouds!
  Lv426SunDir = unit(vec3(0.42'f32, 0.20'f32, -0.885'f32))
  Lv426BeaconDir = unit(vec3(-0.02'f32, 0.036'f32, -0.999'f32))
  Lv426SunEnergy = vec3(11.2'f32, 5.4'f32, 2.0'f32)
  Lv426Alpine = AlpineLight(
    sun: Lv426SunDir,
    irradiance: vec3(8.5, 4.0, 1.6),
    sky: vec3(0.18, 0.28, 0.38),
    haze: vec3(0.30, 0.26, 0.22),
    snowline: 9999.0'f32, # Volcanic ash & dark obsidian crags — no snow!
    extinction: 0.00032'f32,
  )

proc lv426Sky(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.gcsafe, raises: [].} =
  discard t
  let d = ray.rawVec3
  let elev = d[1]
  let sunCos = max(0.0'f32, dot(d, Lv426SunDir))
  let h = lv426Land.probe(eye.rawVec3, d)
  if h.piece >= 0:
    var mtn = lv426Land.slopeLight(h, Lv426Alpine) * 0.58'f32 # Dark wet volcanic obsidian crags
    let lowMist = exp(-max(0.0'f32, elev) * 14.0'f32)
    let mistCol = lerp(vec3(0.16, 0.22, 0.26), vec3(0.95, 0.46, 0.18), pow(sunCos, 2.2'f32) * 0.80'f32)
    mtn = lerp(mtn, mistCol, clamp(lowMist * 0.56'f32, 0.0'f32, 0.78'f32))
    # Tiny distant warm amber outpost beacon tucked deep in the misty valley pass for monumental scale!
    let bCos = dot(d, Lv426BeaconDir)
    if bCos > 0.9996'f32:
      let bDist = sqrt(max(0.0'f32, 1.0'f32 - bCos * bCos))
      let core = exp(-pow(bDist / 0.0028'f32, 2'f32))
      let halo = exp(-pow(bDist / 0.014'f32, 2'f32))
      mtn = mtn + vec3(4.2, 1.6, 0.35) * core + vec3(0.85, 0.32, 0.08) * halo * 0.55'f32
    return mtn

  # Brooding Blade Runner 2049 / Prometheus dark teal-slate sky with a blazing amber storm rift on the horizon!
  let horizon = lerp(vec3(0.24, 0.28, 0.32), vec3(1.45, 0.64, 0.22), pow(sunCos, 2.2'f32) * 0.90'f32)
  let zenith = vec3(0.045, 0.078, 0.115)
  var sky = lerp(horizon, zenith, smoothstep(-0.02'f32, 0.42'f32, elev))
  sky = sky + vec3(1.6, 0.72, 0.24) * (pow(sunCos, 9.0'f32) * 0.75'f32 + pow(sunCos, 54.0'f32) * 2.0'f32)
  if elev > 0.02'f32:
    let uv = vec3(d[0] / (elev + 0.11'f32) * 0.36'f32, 0.0'f32, d[2] / (elev + 0.11'f32) * 0.36'f32)
    let cN = fbm3(uv, 4, seed = 967'u32) * 0.5'f32 + 0.5'f32
    let cloud = smoothstep(0.32'f32, 0.72'f32, cN) * smoothstep(0.02'f32, 0.16'f32, elev) * (1.0'f32 - smoothstep(0.55'f32, 0.90'f32, elev))
    let stormDark = vec3(0.06, 0.085, 0.11)
    let stormRim = vec3(1.35, 0.56, 0.18)
    let cloudCol = lerp(stormDark, stormRim, pow(sunCos, 3.0'f32) * 0.85'f32)
    sky = lerp(sky, cloudCol, cloud * 0.86'f32)
  sky

var lv426Patch: GroundPatch
var lv426Ready = false

proc lv426Basalt*(t: Tick, bounces = 2): Exposure =
  ensureLv426Range()
  if not lv426Ready:
    lv426Patch = buildGroundPatch(lv426Biome(), lv426Uplift, lv426Hardness)
    lv426Ready = true
  let ex = -0.16'f32
  let ez = 0.62'f32
  let eg = sampleGround(lv426Patch, ex, ez)
  let tx = 0.02'f32
  let tz = -1.95'f32
  let tg = sampleGround(lv426Patch, tx, tz)
  let eye = worldPoint(ex, eg.height + 0.58'f32, ez)
  let target = worldPoint(tx, tg.height + 0.10'f32, tz)
  result = composeShot(t, eye, target, degrees(36))
  result.light.illuminate(sunlight(Direction[World](Lv426SunDir), Lv426SunEnergy, degrees(1.5)), lv426Sky, bounces)
  result.light.film = fmAgXPunchy
  result.light.exposure = 1.24'f32
  result.light.focus = length((target - eye).rawVec3)
  result.light.aperture = 0.0022'f32
  result.light.stratifyLens = true
  result.light.bloom = 0.040'f32
  result.light.halation = 0.034'f32
  result.light.grain = 0.007'f32
  result.light.vignette = 0.30'f32
  result.light.extinction = vec3(0.0, 0.0, 0.0)
  result.light.hazeStart = 0.0'f32
  addGroundTerrain(result.art, root(), "lv426", lv426Patch,
                   groundFinish = alienBasaltGround(),
                   stoneFinish = alienBasaltRock(),
                   waterFinish = puddleWater())
  # Weathered, chipped-edge Svartifoss hexagonal basalt prism columns flanking both wet ravine banks!
  let colMask: GroundUplift = proc(x, z: float32): float32 =
    let cx = 0.30'f32 * sin(z * 0.38'f32 - 0.3'f32)
    let onBank = smoothstep(0.95'f32, 1.55'f32, abs(x - cx))
    let notLens = smoothstep(0.25'f32, -0.65'f32, z)
    onBank * notLens
  let hexCols = scatterSlabs(lv426Patch, count = 115, minScale = 0.14'f32, maxScale = 0.32'f32,
                             aspectY = 1.15'f32, tilt = 0.10'f32, sidesMin = 6, sidesMax = 6,
                             seed = 4271'u32, maskFn = colMask, embed = 0.54'f32, chipAmp = 0.16'f32)
  if hexCols.triangles.len > 0:
    result.art.put(root(), "hexBasaltCols", hexCols, alienBasaltRock())
  let talusShards = scatterSlabs(lv426Patch, count = 200, minScale = 0.030'f32, maxScale = 0.095'f32,
                                 aspectY = 0.42'f32, tilt = 0.65'f32, sidesMin = 5, sidesMax = 6,
                                 seed = 4289'u32, embed = 0.46'f32, chipAmp = 0.20'f32)
  if talusShards.triangles.len > 0:
    result.art.put(root(), "basaltTalus", talusShards, alienBasaltRock())
