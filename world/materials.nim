## Film-grade physical materials, procedural PBR shaders, and chamfered geometry helpers
## for the shared sets. Uses sculpt/surface (fbm3, ridged3, voronoi2) for multi-scale realism.
## Organizes the three civilizational palettes:
##   1. Outskirts (weathered brick, ashlar, walnut/oak floorboards, aged brass, stoneware, veined foliage)
##   2. Downtown Program Facility (architectural matte pale-slate, polished basalt/slate floors, brushed steel)
##   3. Interstellar Vessel & Space (thermal-ceramic tiles, matte pale-slate hull, machined titanium)
## Every shader is gcsafe, raises:[], and bounds-clamped for studio/transport validation.

import std/math
import sculpt/[effects, surface]
# Keep the local shader helper unambiguous when importing these materials.
export effects except safeUnit
export surface except safeUnit

const
  Coal*          = vec3(0.008'f32, 0.009'f32, 0.010'f32)
  AmberGold*     = vec3(1.000'f32, 0.560'f32, 0.210'f32)
  BronzeGlare*   = vec3(0.950'f32, 0.520'f32, 0.190'f32)
  ClinicalWhite* = vec3(0.800'f32, 0.890'f32, 1.000'f32)
  StarkSolar*    = vec3(1.000'f32, 0.990'f32, 0.970'f32)

  # Warm-weather foliage (deep olive, tarnished bronze, muted crimson)
  FoliagePalette* = [
    vec3(0.132'f32, 0.128'f32, 0.022'f32),  # deep olive
    vec3(0.198'f32, 0.088'f32, 0.020'f32),  # tarnished bronze
    vec3(0.165'f32, 0.028'f32, 0.015'f32),  # muted crimson
    vec3(0.062'f32, 0.070'f32, 0.014'f32),  # shadow olive
    vec3(0.186'f32, 0.114'f32, 0.024'f32),  # burnished bronze
    vec3(0.118'f32, 0.042'f32, 0.018'f32)   # russet crimson
  ]

  BookLeatherPalette* = [
    vec3(0.118'f32, 0.030'f32, 0.016'f32),
    vec3(0.062'f32, 0.028'f32, 0.018'f32),
    vec3(0.028'f32, 0.055'f32, 0.046'f32),
    vec3(0.175'f32, 0.088'f32, 0.036'f32),
    vec3(0.102'f32, 0.088'f32, 0.058'f32),
    vec3(0.032'f32, 0.042'f32, 0.054'f32)
  ]

let
  unitBox*    = blockMesh()
  bevelBox*   = blockMesh(vec3(1.0'f32, 1.0'f32, 1.0'f32), metres(0.025'f32), 2)
  chamferBox* = blockMesh(vec3(1.0'f32, 1.0'f32, 1.0'f32), metres(0.012'f32), 2)
  unitOrb*    = ball(1.0'f32, 24, 14)
  loOrb*      = ball(1.0'f32, 10, 6)
  unitCyl*    = revolve(@[
    (0.0'f32, -0.5'f32), (0.5'f32, -0.5'f32),
    (0.5'f32,  0.5'f32), (0.0'f32,  0.5'f32)
  ], 24)
  unitQuad*   = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint(u - 0.5'f32, v - 0.5'f32, 0.0'f32))

func fit*(x, y, z, w, h, d: float32): Pose {.inline.} =
  moveBy(x, y, z) * stretch(w, h, d)

func secs*(t: Tick): float32 {.inline.} =
  int64(t).float32 / 48000.0'f32

func clampColor*(c: Vec3): Vec3 {.inline.} =
  vec3(max(0.0'f32, c[0]), max(0.0'f32, c[1]), max(0.0'f32, c[2]))

func clamp01*(x: float32): float32 {.inline.} =
  clamp(x, 0.0'f32, 1.0'f32)

func safeUnit*(v: Vec3): Vec3 {.inline, raises: [].} =
  let n = sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
  if n > 1e-8'f32: v * (1.0'f32 / n) else: vec3(0.0'f32, 1.0'f32, 0.0'f32)

# ---------------------------------------------------------------------------
# Film-Grade Procedural PBR Shaders (all gcsafe, raises:[])
# ---------------------------------------------------------------------------

func brickShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  ## Weathered running-bond brickwork with recessed lime mortar, spalled edges, and damp streaks.
  let q = p.position.rawVec3
  let along = q[0] + q[2]
  let ry = q[1] * 11.8'f32
  let row = floor(ry)
  let rx = along * 4.25'f32 + (row mod 2.0'f32) * 0.5'f32
  let col = floor(rx)
  let u = rx - col
  let v = ry - row
  let edgeWarp = fbm3(q * 18.0'f32, 2, 19'u32) * 0.025'f32
  let mortarU = smoothstep(0.055'f32, 0.095'f32, u + edgeWarp) * smoothstep(0.055'f32, 0.095'f32, 1.0'f32 - u - edgeWarp)
  let mortarV = smoothstep(0.085'f32, 0.135'f32, v + edgeWarp) * smoothstep(0.085'f32, 0.135'f32, 1.0'f32 - v - edgeWarp)
  let brickMask = mortarU * mortarV
  let variation = tile(419, col.int32, row.int32)
  let clayShift = variation.draw(1, 0.66'f32, 1.28'f32)
  let warmth = variation.draw(2, -0.06'f32, 0.06'f32)
  let micro = fbm3(q * 22.0'f32, 3, 73'u32)
  let damp = smoothstep(0.15'f32, 0.72'f32, fbm3(vec3(q[0] * 0.65'f32, q[1] * 0.22'f32, q[2] * 0.65'f32), 3, 101'u32) * 0.5'f32 + 0.5'f32)
  let brickCol = clampColor((s.dye + vec3(warmth, warmth * 0.4'f32, -warmth * 0.2'f32)) *
                            clayShift * (0.86'f32 + 0.20'f32 * micro) * (1.0'f32 - 0.28'f32 * damp))
  let mortarCol = vec3(0.25'f32, 0.22'f32, 0.175'f32) * (0.76'f32 + 0.24'f32 * micro) * (1.0'f32 - 0.22'f32 * damp)
  s.dye = lerp(mortarCol, brickCol, brickMask)
  s.roughness = clamp01(lerp(0.95'f32, 0.78'f32 + 0.14'f32 * micro - 0.10'f32 * damp, brickMask))
  let bumpEdge = (1.0'f32 - brickMask) * 0.22'f32
  s.normal = Normal[World](p.normal.rawVec3 + vec3(micro * 0.16'f32 + (u - 0.5'f32) * bumpEdge,
                                                   (v - 0.5'f32) * bumpEdge * 1.4'f32,
                                                   micro * 0.12'f32))

func ashlarShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  ## Dressed ashlar limestone & weathered concrete with block-to-block tone shift & chiselled pores.
  let q = p.position.rawVec3
  let x = (q[0] + q[2] * 0.5'f32) * 1.25'f32
  let y = q[1] * 2.35'f32
  let row = floor(y)
  let col = floor(x + (row mod 2.0'f32) * 0.5'f32)
  let blk = tile(781, int32(col), int32(row))
  let u = (x + (row mod 2.0'f32) * 0.5'f32) - col
  let v = y - row
  let seam = min(min(u, 1.0'f32 - u), min(v, 1.0'f32 - v))
  let joint = smoothstep(0.015'f32, 0.055'f32, seam)
  let macroF = fbm3(q * 0.95'f32, 3, 17'u32) * 0.5'f32 + 0.5'f32
  let grain = fbm3(q * 16.0'f32, 3, 53'u32)
  let lichen = smoothstep(0.62'f32, 0.88'f32, fbm3(q * 2.4'f32, 3, 211'u32) * 0.5'f32 + 0.5'f32)
  let tone = (0.72'f32 + 0.28'f32 * blk.draw(2)) * (0.76'f32 + 0.34'f32 * macroF + 0.14'f32 * grain) * (0.64'f32 + 0.36'f32 * joint)
  let stoneCol = clampColor(s.dye * tone)
  s.dye = lerp(stoneCol, vec3(0.11'f32, 0.115'f32, 0.072'f32), lichen * 0.28'f32)
  s.roughness = clamp01(0.76'f32 + 0.16'f32 * (0.5'f32 - grain) + 0.10'f32 * (1.0'f32 - joint))
  s.normal = Normal[World](p.normal.rawVec3 + vec3(grain * 0.16'f32, (1.0'f32 - joint) * 0.18'f32, grain * 0.12'f32))

func woodGrainShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  ## Realistic furniture walnut/oak grain aligned cleanly in world space (eliminates UV stretch/striping).
  let q = p.position.rawVec3
  let n = p.normal.rawVec3
  # Choose primary grain axis cleanly based on surface orientation (horizontal top vs vertical panel)
  let isHoriz = abs(n[1]) > 0.65'f32
  let along = if isHoriz: q[0] else: q[1]
  let across = if isHoriz: q[2] else: (q[0] + q[2])
  let warp = fbm3(q * 2.6'f32, 3, 31'u32)
  let ringCoord = across * 24.0'f32 + 2.8'f32 * warp + 0.45'f32 * sin(along * 2.2'f32)
  let rings = 0.5'f32 + 0.5'f32 * sin(ringCoord)
  let fineFiber = fbm3(vec3(along * 4.5'f32, across * 95.0'f32, q[2] * 12.0'f32), 2, 79'u32)
  let scratch = smoothstep(0.68'f32, 0.94'f32, abs(fbm3(vec3(q[0] * 38.0'f32, q[1] * 14.0'f32, q[2] * 38.0'f32), 2, 131'u32)))
  let figure = 0.68'f32 + 0.26'f32 * rings + 0.12'f32 * fineFiber + 0.08'f32 * warp - 0.10'f32 * scratch
  s.dye = clampColor(s.dye * figure)
  s.roughness = clamp01(s.roughness + 0.14'f32 * (0.5'f32 - rings) + 0.12'f32 * scratch)
  s.coat = clamp01(s.coat + 0.08'f32 * rings * (1.0'f32 - scratch))
  s.normal = Normal[World](n + vec3(fineFiber * 0.045'f32, 0.0'f32, (rings - 0.5'f32) * 0.032'f32))

func floorboardShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  ## Scarred wooden floorboards with plank seams, staggered end-joints, and warm worn varnish.
  let q = p.position.rawVec3
  let plankW = 0.165'f32
  let boardIdx = floor(q[0] / plankW)
  let u = (q[0] / plankW) - boardIdx
  let bSeed = tile(521, boardIdx.int32, 0'i32)
  let endJointZ = q[2] * 0.48'f32 + bSeed.draw(0, 0.0'f32, 1.0'f32)
  let vEnd = endJointZ - floor(endJointZ)
  let seamX = smoothstep(0.022'f32, 0.065'f32, min(u, 1.0'f32 - u))
  let seamZ = smoothstep(0.008'f32, 0.022'f32, min(vEnd, 1.0'f32 - vEnd))
  let seam = seamX * seamZ
  let warp = fbm3(vec3(q[0] * 6.0'f32, 0.2'f32, q[2] * 1.4'f32), 3, 61'u32)
  let rings = 0.5'f32 + 0.5'f32 * sin(u * 14.0'f32 + warp * 4.2'f32 + bSeed.draw(1, 0.0'f32, 6.28'f32))
  let wear = fbm3(q * 1.8'f32, 3, 193'u32) * 0.5'f32 + 0.5'f32
  let boardTone = bSeed.draw(2, 0.72'f32, 1.22'f32) * (0.70'f32 + 0.28'f32 * rings + 0.14'f32 * wear)
  s.dye = clampColor(s.dye * boardTone * (0.28'f32 + 0.72'f32 * seam))
  s.roughness = clamp01(0.36'f32 + 0.28'f32 * wear + 0.25'f32 * (1.0'f32 - seam))
  s.coat = 0.14'f32 * seam * (1.0'f32 - 0.5'f32 * wear)
  s.normal = Normal[World](p.normal.rawVec3 + vec3((1.0'f32 - seamX) * (if u < 0.5'f32: -0.25'f32 else: 0.25'f32),
                                                   0.0'f32, warp * 0.04'f32))

func plasterWallShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  ## Hand-troweled aged interior plaster with gentle tonal mottling & subtle dust near floor/ceiling.
  let q = p.position.rawVec3
  let mottle = fbm3(q * 1.35'f32, 3, 83'u32)
  let fine = fbm3(q * 19.0'f32, 2, 149'u32)
  let dustGrad = 1.0'f32 - 0.14'f32 * smoothstep(0.65'f32, 0.0'f32, q[1])
  s.dye = clampColor(s.dye * (0.90'f32 + 0.11'f32 * mottle + 0.04'f32 * fine) * dustGrad)
  s.roughness = clamp01(0.86'f32 + 0.08'f32 * fine)
  s.normal = Normal[World](p.normal.rawVec3 + vec3(fine * 0.055'f32, mottle * 0.04'f32, fine * 0.045'f32))

func agedBrassShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  let q = p.local.rawVec3
  let pits = fbm3(q * 140.0'f32, 2, 29'u32) * 0.5'f32 + 0.5'f32
  let tarnish = fbm3(q * 28.0'f32, 3, 67'u32) * 0.5'f32 + 0.5'f32
  let haze = smoothstep(0.42'f32, 0.84'f32, tarnish + 0.18'f32 * pits)
  s.dye = clampColor(s.dye * (0.96'f32 - 0.50'f32 * haze + 0.10'f32 * pits))
  s.roughness = clamp01(0.18'f32 + 0.34'f32 * haze + 0.08'f32 * pits)
  s.normal = Normal[World](p.normal.rawVec3 + vec3(pits - 0.5'f32, tarnish - 0.5'f32, 0.0'f32) * 0.07'f32)

func brushedMetalShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  let q = p.position.rawVec3
  let brush = fbm3(vec3(q[0] * 120.0'f32, q[1] * 8.0'f32, q[2] * 120.0'f32), 2, 43'u32)
  let smudge = fbm3(q * 3.5'f32, 2, 97'u32) * 0.5'f32 + 0.5'f32
  s.dye = clampColor(s.dye * (0.90'f32 + 0.12'f32 * brush + 0.08'f32 * smudge))
  s.roughness = clamp01(s.roughness + 0.10'f32 * smudge + 0.05'f32 * brush)
  s.normal = Normal[World](p.normal.rawVec3 + vec3(brush * 0.04'f32, 0.0'f32, brush * 0.03'f32))

func paleSlateShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  ## Architectural honed pale-slate stone panels with chamfered shadow joints & mineral veining.
  let q = p.position.rawVec3
  let cloud = fbm3(q * 0.85'f32, 3, 13'u32) * 0.5'f32 + 0.5'f32
  let vein = ridged3(q * 1.45'f32, 3, 59'u32)
  let fine = fbm3(q * 24.0'f32, 2, 107'u32)
  let px = abs(sin(Turn * 0.5'f32 * (q[0] * 0.45'f32)))
  let py = abs(sin(Turn * 0.5'f32 * (q[1] * 0.45'f32)))
  let pz = abs(sin(Turn * 0.5'f32 * (q[2] * 0.45'f32)))
  let joint = min(min(px, py), pz)
  let bevel = 0.62'f32 + 0.38'f32 * smoothstep(0.008'f32, 0.042'f32, joint)
  let panelId = tile(307, int32(floor(q[0] * 0.45'f32 + q[2] * 0.45'f32)), int32(floor(q[1] * 0.45'f32))).draw(0, 0.93'f32, 1.07'f32)
  s.dye = clampColor(s.dye * panelId * (0.85'f32 + 0.14'f32 * cloud + 0.09'f32 * vein + 0.04'f32 * fine) * bevel)
  s.roughness = clamp01(s.roughness + 0.10'f32 * (0.5'f32 - cloud) + 0.18'f32 * (1.0'f32 - bevel))
  s.normal = Normal[World](p.normal.rawVec3 + vec3(fine * 0.032'f32, vein * 0.028'f32, fine * 0.025'f32))

func polishedSlateFloorShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  ## Honed/polished downtown architectural basalt-slate floor with crisp reflections & foot-wear breakup.
  let q = p.position.rawVec3
  let cloud = fbm3(q * 0.9'f32, 3, 211'u32) * 0.5'f32 + 0.5'f32
  let footWear = fbm3(q * 2.8'f32, 3, 331'u32) * 0.5'f32 + 0.5'f32
  let speck = fbm3(q * 48.0'f32, 2, 409'u32)
  let gx = abs(sin(Turn * 0.5'f32 * q[0] * 0.85'f32))
  let gz = abs(sin(Turn * 0.5'f32 * q[2] * 0.85'f32))
  let seam = smoothstep(0.008'f32, 0.028'f32, min(gx, gz))
  let tileTint = tile(617, int32(floor(q[0] * 0.85'f32)), int32(floor(q[2] * 0.85'f32))).draw(0, 0.92'f32, 1.08'f32)
  s.dye = clampColor(s.dye * tileTint * (0.84'f32 + 0.18'f32 * cloud + 0.05'f32 * speck) * (0.58'f32 + 0.42'f32 * seam))
  s.roughness = clamp01(0.11'f32 + 0.19'f32 * footWear + 0.28'f32 * (1.0'f32 - seam))
  s.coat = 0.48'f32 * seam * (1.0'f32 - 0.35'f32 * footWear)
  s.coatRoughness = clamp01(0.05'f32 + 0.14'f32 * footWear)
  s.normal = Normal[World](p.normal.rawVec3 + vec3(speck * 0.022'f32, 0.0'f32, (footWear - 0.5'f32) * 0.024'f32))

func thermalCeramicShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  ## Austere aerospace thermal-ceramic hull tiles (zero flags/insignia): individual sintered tiles,
  ## subtle heat-soak darkening, recessed gap filler, and micro-pitted ceramic finish.
  let q = p.local.rawVec3
  let scale = 1.45'f32
  let tx = floor(q[0] * scale)
  let ty = floor(q[1] * scale)
  let tz = floor(q[2] * scale)
  let cell = tile(613, int32(tx + tz * 7.0'f32), int32(ty))
  let sx = abs(sin(Turn * 0.5'f32 * q[0] * scale))
  let sy = abs(sin(Turn * 0.5'f32 * q[1] * scale))
  let sz = abs(sin(Turn * 0.5'f32 * q[2] * scale))
  let seam = min(sy, max(sx, sz) * 0.5'f32 + min(sx, sz))
  let groove = 0.48'f32 + 0.52'f32 * smoothstep(0.012'f32, 0.062'f32, seam)
  let micro = fbm3(q * 26.0'f32, 3, 173'u32)
  let heatSoak = fbm3(q * 0.42'f32, 3, 271'u32) * 0.5'f32 + 0.5'f32
  let tileTint = 0.80'f32 + 0.28'f32 * cell.draw(0)
  s.dye = clampColor(s.dye * tileTint * groove * (0.82'f32 + 0.22'f32 * heatSoak + 0.10'f32 * micro))
  s.roughness = clamp01(0.46'f32 + 0.26'f32 * cell.draw(1) + 0.12'f32 * (0.5'f32 - micro))
  s.normal = Normal[World](p.normal.rawVec3 + vec3(micro * 0.065'f32, (cell.draw(2) - 0.5'f32) * 0.055'f32, micro * 0.045'f32))

func leafVeinShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  ## Individual veined olive-bronze-crimson leaf blade with warm K-dwarf backlit translucency.
  let u = p.u
  let v = p.v
  let center = abs(u - 0.5'f32)
  let rib = smoothstep(0.065'f32, 0.0'f32, center)
  let vein = smoothstep(0.80'f32, 1.0'f32, sin((v - center * 0.30'f32) * 48.0'f32))
  let mottle = fbm3(p.position.rawVec3 * 9.0'f32, 2, 127'u32) * 0.5'f32 + 0.5'f32
  let tint = clampColor(s.dye * (0.72'f32 + 0.36'f32 * mottle + 0.26'f32 * vein + 0.42'f32 * rib))
  s.dye = tint
  s.emission = clampColor(tint * (0.14'f32 + 0.34'f32 * (1.0'f32 - p.facing) + 0.22'f32 * v))
  s.roughness = clamp01(0.54'f32 + 0.24'f32 * (1.0'f32 - rib))
  s.coat = 0.18'f32

func foliageShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  let q = p.position.rawVec3
  let a = fbm3(q * 2.2'f32, 3, 19'u32) * 0.5'f32 + 0.5'f32
  let b = fbm3(q * 11.0'f32, 2, 71'u32) * 0.5'f32 + 0.5'f32
  let sunLift = max(0.0'f32, p.normal.rawVec3[1] + b * 0.45'f32 - 0.30'f32)
  let dye = clampColor(s.dye * (0.32'f32 + 0.56'f32 * a + 0.42'f32 * b))
  s.dye = dye
  s.emission = clampColor(dye * (0.05'f32 + 0.28'f32 * sunLift * sunLift))
  s.normal = Normal[World](p.normal.rawVec3 + vec3(a - 0.5'f32, b - 0.5'f32, a - b) * 0.85'f32)

func stonewareShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  let q = p.local.rawVec3
  let a = fbm3(q * 48.0'f32, 2, 11'u32) * 0.5'f32 + 0.5'f32
  let b = fbm3(q * 420.0'f32, 2, 37'u32) * 0.5'f32 + 0.5'f32
  let speck = smoothstep(0.76'f32, 0.90'f32, b)
  let glaze = smoothstep(0.012'f32, 0.016'f32, q[1])
  let clay = vec3(0.41'f32, 0.25'f32, 0.13'f32)
  let cream = vec3(0.64'f32, 0.58'f32, 0.45'f32)
  let col = lerp(clay, cream, glaze)
  s.dye = clampColor(col * (0.76'f32 + 0.30'f32 * a - 0.46'f32 * speck))
  s.coat = 0.44'f32 * glaze
  s.roughness = clamp01(0.54'f32 - 0.32'f32 * glaze)

func leatherBlotterShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  let q = p.position.rawVec3
  let grain = fbm3(q * 110.0'f32, 2, 47'u32) * 0.5'f32 + 0.5'f32
  let scuff = fbm3(q * 8.5'f32, 3, 89'u32) * 0.5'f32 + 0.5'f32
  s.dye = clampColor(s.dye * (0.72'f32 + 0.34'f32 * scuff + 0.14'f32 * grain))
  s.roughness = clamp01(0.54'f32 + 0.26'f32 * scuff)
  s.normal = Normal[World](p.normal.rawVec3 + vec3(grain - 0.5'f32, 0.0'f32, scuff - 0.5'f32) * 0.04'f32)

# ---------------------------------------------------------------------------
# Named Shared Finishes
# ---------------------------------------------------------------------------

let
  # Outskirts architectural & interior materials
  matBrick*          = enamel(vec3(0.32'f32, 0.105'f32, 0.052'f32), 0.02'f32, 0.86'f32).coated(shader = brickShader)
  matBrickDark*      = enamel(vec3(0.20'f32, 0.068'f32, 0.038'f32), 0.02'f32, 0.88'f32).coated(shader = brickShader)
  matAshlar*         = enamel(vec3(0.34'f32, 0.285'f32, 0.215'f32), 0.02'f32, 0.88'f32).coated(shader = ashlarShader)
  matLimestone*      = enamel(vec3(0.47'f32, 0.415'f32, 0.320'f32), 0.03'f32, 0.80'f32).coated(shader = ashlarShader)
  matConcrete*       = enamel(vec3(0.18'f32, 0.182'f32, 0.178'f32), 0.04'f32, 0.84'f32).coated(shader = ashlarShader)
  matWalnut*         = enamel(vec3(0.115'f32, 0.052'f32, 0.024'f32), 0.02'f32, 0.44'f32, coat = 0.12'f32).coated(shader = woodGrainShader)
  matFloorboards*    = enamel(vec3(0.145'f32, 0.072'f32, 0.034'f32), 0.02'f32, 0.48'f32, coat = 0.12'f32).coated(shader = floorboardShader)
  matOak*            = enamel(vec3(0.22'f32, 0.118'f32, 0.052'f32), 0.02'f32, 0.48'f32, coat = 0.08'f32).coated(shader = woodGrainShader)
  matPine*           = enamel(vec3(0.36'f32, 0.230'f32, 0.112'f32), 0.02'f32, 0.58'f32).coated(shader = woodGrainShader)
  matPlasterWarm*    = enamel(vec3(0.48'f32, 0.415'f32, 0.320'f32), 0.00'f32, 0.88'f32).coated(shader = plasterWallShader)
  matWornBlotter*    = enamel(vec3(0.085'f32, 0.052'f32, 0.034'f32), 0.04'f32, 0.60'f32).coated(shader = leatherBlotterShader)
  matAgedBrass*      = enamel(vec3(0.74'f32, 0.450'f32, 0.140'f32), 0.90'f32, 0.26'f32).coated(shader = agedBrassShader)
  matWroughtIron*    = enamel(vec3(0.058'f32, 0.060'f32, 0.062'f32), 0.76'f32, 0.40'f32).coated(shader = brushedMetalShader)
  matChalkSlate*     = enamel(vec3(0.036'f32, 0.044'f32, 0.042'f32), 0.02'f32, 0.86'f32)
  matStoneware*      = enamel(vec3(0.62'f32, 0.57'f32, 0.45'f32), 0.00'f32, 0.28'f32).coated(shader = stonewareShader)
  matPaperWarm*      = enamel(vec3(0.72'f32, 0.64'f32, 0.49'f32), 0.00'f32, 0.92'f32)
  matPaperCrisp*     = enamel(vec3(0.84'f32, 0.86'f32, 0.88'f32), 0.00'f32, 0.84'f32)
  matLampGreen*      = enamel(vec3(0.022'f32, 0.098'f32, 0.052'f32), 0.08'f32, 0.24'f32, coat = 0.42'f32)
  matWarmBulb*       = enamel(vec3(0.95'f32, 0.72'f32, 0.35'f32), 0.00'f32, 0.40'f32, glow = vec3(5.6'f32, 3.1'f32, 0.98'f32))
  matWarmLantern*    = enamel(Coal, 0.00'f32, 0.30'f32, glow = vec3(9.2'f32, 4.1'f32, 1.18'f32))
  matCork*           = enamel(vec3(0.36'f32, 0.22'f32, 0.11'f32), 0.00'f32, 0.94'f32)
  matRoofSlate*      = enamel(vec3(0.095'f32, 0.118'f32, 0.132'f32), 0.12'f32, 0.56'f32)
  matCopperPatina*   = enamel(vec3(0.082'f32, 0.165'f32, 0.130'f32), 0.54'f32, 0.50'f32)
  matBasinTerrain*   = enamel(vec3(0.092'f32, 0.114'f32, 0.118'f32), 0.00'f32, 0.84'f32)
  matGravel*         = enamel(vec3(0.22'f32, 0.17'f32, 0.115'f32), 0.00'f32, 0.92'f32).coated(shader = ashlarShader)
  matBark*           = enamel(vec3(0.068'f32, 0.044'f32, 0.026'f32), 0.00'f32, 0.92'f32)

  # Downtown Program Facility & Solt's Office materials
  matPaleSlate*      = enamel(vec3(0.46'f32, 0.50'f32, 0.54'f32), 0.05'f32, 0.52'f32).coated(shader = paleSlateShader)
  matPaleSlateFloor* = enamel(vec3(0.31'f32, 0.35'f32, 0.39'f32), 0.10'f32, 0.20'f32, coat = 0.44'f32).coated(shader = polishedSlateFloorShader)
  matMidSlate*       = enamel(vec3(0.21'f32, 0.24'f32, 0.28'f32), 0.14'f32, 0.44'f32).coated(shader = paleSlateShader)
  matBrushedAlum*    = enamel(vec3(0.58'f32, 0.61'f32, 0.64'f32), 0.86'f32, 0.28'f32).coated(shader = brushedMetalShader)
  matAnodizedSteel*  = enamel(vec3(0.13'f32, 0.15'f32, 0.18'f32), 0.74'f32, 0.36'f32).coated(shader = brushedMetalShader)
  matTitanium*       = enamel(vec3(0.46'f32, 0.48'f32, 0.50'f32), 0.90'f32, 0.22'f32).coated(shader = brushedMetalShader)
  matCraneYellow*    = enamel(vec3(0.72'f32, 0.48'f32, 0.04'f32), 0.18'f32, 0.40'f32)
  matClearGlass*     = enamel(vec3(0.68'f32, 0.78'f32, 0.84'f32), 0.05'f32, 0.05'f32, coat = 0.88'f32).coated(opacity = 0.14'f32)
  matFrostedGlass*   = enamel(vec3(0.66'f32, 0.73'f32, 0.78'f32), 0.02'f32, 0.44'f32, coat = 0.25'f32).coated(opacity = 0.54'f32)
  matDarkGlass*      = enamel(vec3(0.024'f32, 0.040'f32, 0.054'f32), 0.58'f32, 0.14'f32, coat = 0.55'f32)
  matCoolStrip*      = enamel(vec3(0.86'f32, 0.92'f32, 1.00'f32), 0.00'f32, 0.20'f32, glow = vec3(6.2'f32, 7.1'f32, 8.3'f32))
  matCoolStripSoft*  = enamel(vec3(0.82'f32, 0.89'f32, 0.98'f32), 0.00'f32, 0.25'f32, glow = vec3(2.4'f32, 2.8'f32, 3.4'f32))

  # Ship, Launch Gantry, and Cabin materials
  matThermalCeramic* = enamel(vec3(0.068'f32, 0.074'f32, 0.084'f32), 0.14'f32, 0.58'f32).coated(shader = thermalCeramicShader)
  matHullPaleSlate*  = enamel(vec3(0.36'f32, 0.40'f32, 0.44'f32), 0.22'f32, 0.48'f32).coated(shader = thermalCeramicShader)
  matCabinSlate*     = enamel(vec3(0.105'f32, 0.120'f32, 0.138'f32), 0.18'f32, 0.50'f32).coated(shader = paleSlateShader)
  matBerthFabric*    = enamel(vec3(0.075'f32, 0.082'f32, 0.095'f32), 0.00'f32, 0.88'f32, sheen = 0.35'f32)
  matTransitSuit*    = enamel(vec3(0.46'f32, 0.50'f32, 0.54'f32), 0.04'f32, 0.68'f32, sheen = 0.25'f32)
  matAmberStatus*    = enamel(vec3(1.00'f32, 0.55'f32, 0.14'f32), 0.00'f32, 0.25'f32, glow = vec3(4.2'f32, 2.0'f32, 0.35'f32))
  matWhiteStatus*    = enamel(vec3(0.92'f32, 0.96'f32, 1.00'f32), 0.00'f32, 0.20'f32, glow = vec3(4.8'f32, 5.1'f32, 5.5'f32))
  matRedAlert*       = enamel(vec3(0.95'f32, 0.12'f32, 0.06'f32), 0.00'f32, 0.25'f32, glow = vec3(7.5'f32, 0.65'f32, 0.22'f32))
  matGuardClear*     = enamel(vec3(0.85'f32, 0.92'f32, 0.98'f32), 0.04'f32, 0.06'f32, coat = 0.92'f32).coated(opacity = 0.20'f32)

proc foliageFinish*(idx: int, brightness = 1.0'f32): Finish =
  let c = FoliagePalette[abs(idx) mod FoliagePalette.len] * brightness
  enamel(clampColor(c), 0.0'f32, 0.82'f32).coated(shader = leafVeinShader)

# World metres keep the bond continuous across separate jambs and lintels.
# Use on axis-aligned walls. The crossing wall inherits the same corner phase.
material pub firedBond:
  base:
    metal=0
  paired:
    let along=worldX+worldZ
    let tooth=noise(worldX*89,worldY*102,worldZ*89)
    let row=worldY/0.078+0.025*tooth
    let course=floor(row)
    let running=along/0.233+0.5*course+0.01*tooth
    let unit=floor(running)
    let edge=min(0.078*(0.5-abs(row-course-0.5)),0.233*(0.5-abs(running-unit-0.5)))
    let joint=ease(0.0055,0.0026,edge)
    let fire=noise(course*2.4,unit*3.7,4)
    let shade=0.91+0.31*fire+0.14*tooth+0.12*noise(15*along,worldY*23,6)-0.32*ease(0.008,0.004,edge)
    red=0.265*shade+joint*0.072
    green=0.099*shade+joint*0.114
    blue=0.060*shade+joint*0.093
    roughness=0.76+0.06*tooth+0.1*joint

material pub walkedOak:
  base:
    metal=0
  paired:
    let row=worldX/0.142
    let plank=floor(row)
    let shift=noise(plank*8,2,7)
    let lengthwise=worldZ/1.51+shift
    let cut=floor(lengthwise)
    let edge=min(0.142*(0.5-abs(row-plank-0.5)),1.51*(0.5-abs(lengthwise-cut-0.5)))
    let fibre=worldX+0.005*noise(worldX*16,worldZ*1.8,plank)
    let grain=noise(fibre*167,worldZ*5,shift)
    let seam=ease(0.0032,0.0008,edge)
    let wear=ease(0.2,0.94,noise(9*worldX,3*worldZ,2))
    let stain=(0.93+0.17*grain+0.17*shift+0.13*noise(plank*3,cut*5,9))*(1-0.77*seam)
    red=0.196*stain+0.036*wear
    green=0.096*stain+0.025*wear
    blue=0.047*stain+0.015*wear
    coat=0.16*(1-seam)
    roughness=0.41+0.12*grain+0.2*wear+0.22*seam
