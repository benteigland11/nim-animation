## High-density Nim metaprogramming DSL and procedural fields for programmatic realism.
## Compiles declarative material stacks, automatic tangent-frame micro-relief, and
## coupled physical phenomena (wetting, wear, dust, patina) into zero-allocation,
## gcsafe, raises:[] shaders with compile-time structural and physical checks.
import std/[macros, math, sets]
import ./api, ./hit_program
export api

type
  CellSample* = object
    dist*, edgeDist*, cellId*: float32
    toSite*: Vec3  ## Vector from the sample to its nearest site in cell units.
  WetState* = object
    wetness*, pool*, frontEdge*: float32

func saturate*(x: float32): float32 {.inline, raises: [].} =
  clamp(x, 0'f32, 1'f32)

func lerp*(a, b, t: float32): float32 {.inline, raises: [].} =
  a + (b - a) * t

func lerp*(a, b: Vec3, t: float32): Vec3 {.inline, raises: [].} =
  [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t]

func smoothstep*(edge0, edge1, x: float32): float32 {.inline, raises: [].} =
  if edge0 == edge1: return float32(x >= edge0)
  let t = clamp((x - edge0) / (edge1 - edge0), 0'f32, 1'f32)
  t * t * (3'f32 - 2'f32 * t)

func remap*(x, inLo, inHi, outLo, outHi: float32): float32 {.inline, raises: [].} =
  if inLo == inHi: return outLo
  lerp(outLo, outHi, saturate((x - inLo) / (inHi - inLo)))

func powColor*(c: Vec3, gamma: float32): Vec3 {.inline, raises: [].} =
  [pow(max(c[0], 0'f32), gamma), pow(max(c[1], 0'f32), gamma), pow(max(c[2], 0'f32), gamma)]

func hash3u(ix, iy, iz: int32, seed: uint32): uint32 {.inline, raises: [].} =
  var h = cast[uint32](ix) * 0x27d4eb2d'u32 xor
          cast[uint32](iy) * 0x165667b1'u32 xor
          cast[uint32](iz) * 0xd3a2646c'u32 xor
          (seed * 0x9e3779b9'u32)
  h = (h xor (h shr 16)) * 0x7feb352d'u32
  h = (h xor (h shr 15)) * 0x846ca68b'u32
  h xor (h shr 16)

func hashFloat(ix, iy, iz: int32, seed: uint32): float32 {.inline, raises: [].} =
  float32(hash3u(ix, iy, iz, seed) shr 8) * (1'f32 / 16777216'f32)

func quintic(t: float32): float32 {.inline, raises: [].} =
  t * t * t * (t * (t * 6'f32 - 15'f32) + 10'f32)

func valueNoise3*(p: Vec3, seed: uint32 = 0'u32): float32 {.inline, raises: [].} =
  ## Smooth C2 value noise in [-1, 1], deterministic across platforms and threads.
  let fx = floor(p[0]); let fy = floor(p[1]); let fz = floor(p[2])
  let ix = int32(fx); let iy = int32(fy); let iz = int32(fz)
  let ux = quintic(p[0] - fx)
  let uy = quintic(p[1] - fy)
  let uz = quintic(p[2] - fz)
  let s = seed * 0x9e3779b9'u32
  let x0 = cast[uint32](ix) * 0x27d4eb2d'u32 xor s
  let x1 = cast[uint32](ix + 1) * 0x27d4eb2d'u32 xor s
  let y0 = cast[uint32](iy) * 0x165667b1'u32
  let y1 = cast[uint32](iy + 1) * 0x165667b1'u32
  let z0 = cast[uint32](iz) * 0xd3a2646c'u32
  let z1 = cast[uint32](iz + 1) * 0xd3a2646c'u32
  template mixCorner(h0: uint32): float32 =
    block:
      var h = h0
      h = (h xor (h shr 16)) * 0x7feb352d'u32
      h = (h xor (h shr 15)) * 0x846ca68b'u32
      float32((h xor (h shr 16)) shr 8) * (1'f32 / 16777216'f32)
  let x0y0 = x0 xor y0; let x1y0 = x1 xor y0
  let x0y1 = x0 xor y1; let x1y1 = x1 xor y1
  let x00 = lerp(mixCorner(x0y0 xor z0), mixCorner(x1y0 xor z0), ux)
  let x10 = lerp(mixCorner(x0y1 xor z0), mixCorner(x1y1 xor z0), ux)
  let x01 = lerp(mixCorner(x0y0 xor z1), mixCorner(x1y0 xor z1), ux)
  let x11 = lerp(mixCorner(x0y1 xor z1), mixCorner(x1y1 xor z1), ux)
  lerp(lerp(x00, x10, uy), lerp(x01, x11, uy), uz) * 2'f32 - 1'f32

func fbm3*(p: Vec3, octaves: int = 4, seed: uint32 = 0'u32,
           lacunarity: float32 = 2.03'f32, gain: float32 = 0.5'f32): float32 {.raises: [].} =
  ## Multi-octave fractional Brownian motion normalized into [-1, 1].
  let count = clamp(octaves, 1, 8)
  var pos = p
  var amp = 1'f32
  var norm = 0'f32
  var sum = 0'f32
  for i in 0..<count:
    sum += valueNoise3(pos, seed + uint32(i) * 101'u32) * amp
    norm += amp
    pos = pos * lacunarity + vec3(13.7'f32, -9.2'f32, 5.3'f32)
    amp *= gain
  if norm > 0'f32: sum / norm else: 0'f32

func ridged3*(p: Vec3, octaves: int = 4, seed: uint32 = 0'u32,
              lacunarity: float32 = 2.1'f32, gain: float32 = 0.5'f32): float32 {.raises: [].} =
  ## Sharp ridged multifractal in [0, 1] for stone veins, erosion channels, and cracks.
  let count = clamp(octaves, 1, 8)
  var pos = p
  var amp = 1'f32
  var norm = 0'f32
  var sum = 0'f32
  for i in 0..<count:
    let r = 1'f32 - abs(valueNoise3(pos, seed + uint32(i) * 137'u32))
    sum += r * r * amp
    norm += amp
    pos = pos * lacunarity + vec3(-7.4'f32, 11.9'f32, -3.1'f32)
    amp *= gain
  if norm > 0'f32: sum / norm else: 0'f32

func voronoi2*(x, y: float32, jitter: float32 = 0.75'f32, seed: uint32 = 0'u32): CellSample {.raises: [].} =
  ## 2D Voronoi with exact perpendicular distance to the nearest cell border (`edgeDist`).
  let j = clamp(jitter, 0'f32, 1'f32)
  let fx = floor(x); let fy = floor(y)
  let ix = int32(fx); let iy = int32(fy)
  let px = x - fx; let py = y - fy
  var minD2 = 1e9'f32
  var bestDx, bestDy: float32
  var bestCx, bestCy: int32
  for oy in -1'i32..1'i32:
    for ox in -1'i32..1'i32:
      let cx = ix + ox; let cy = iy + oy
      let rx = 0.5'f32 + (hashFloat(cx, cy, 11, seed) - 0.5'f32) * j
      let ry = 0.5'f32 + (hashFloat(cx, cy, 29, seed) - 0.5'f32) * j
      let dx = float32(ox) + rx - px
      let dy = float32(oy) + ry - py
      let d2 = dx * dx + dy * dy
      if d2 < minD2:
        minD2 = d2
        bestDx = dx; bestDy = dy
        bestCx = cx; bestCy = cy
  var edgeD = 1e9'f32
  for oy in -1'i32..1'i32:
    for ox in -1'i32..1'i32:
      let cx = ix + ox; let cy = iy + oy
      if cx == bestCx and cy == bestCy: continue
      let rx = 0.5'f32 + (hashFloat(cx, cy, 11, seed) - 0.5'f32) * j
      let ry = 0.5'f32 + (hashFloat(cx, cy, 29, seed) - 0.5'f32) * j
      let dx = float32(ox) + rx - px
      let dy = float32(oy) + ry - py
      let vx = dx - bestDx; let vy = dy - bestDy
      let vLen = sqrt(vx * vx + vy * vy)
      if vLen > 1e-6'f32:
        let mx = 0.5'f32 * (bestDx + dx)
        let my = 0.5'f32 * (bestDy + dy)
        let d = (mx * vx + my * vy) / vLen
        if d < edgeD: edgeD = d
  CellSample(
    dist: sqrt(max(minD2, 0'f32)),
    edgeDist: max(edgeD, 0'f32),
    toSite: vec3(bestDx,bestDy,0),
    cellId: hashFloat(bestCx, bestCy, 53, seed),
  )

func voronoi3*(p: Vec3, jitter: float32 = 0.75'f32, seed: uint32 = 0'u32): CellSample {.raises: [].} =
  ## 3D Voronoi with exact distance to the nearest cell boundary for seamless 3D stone/fracture.
  let j = clamp(jitter, 0'f32, 1'f32)
  let fx = floor(p[0]); let fy = floor(p[1]); let fz = floor(p[2])
  let ix = int32(fx); let iy = int32(fy); let iz = int32(fz)
  let px = p[0] - fx; let py = p[1] - fy; let pz = p[2] - fz
  var minD2 = 1e9'f32
  var best: Vec3
  var bestC: array[3, int32]
  for oz in -1'i32..1'i32:
    for oy in -1'i32..1'i32:
      for ox in -1'i32..1'i32:
        let cx = ix + ox; let cy = iy + oy; let cz = iz + oz
        let rx = 0.5'f32 + (hashFloat(cx, cy, cz, seed xor 0x11'u32) - 0.5'f32) * j
        let ry = 0.5'f32 + (hashFloat(cx, cy, cz, seed xor 0x29'u32) - 0.5'f32) * j
        let rz = 0.5'f32 + (hashFloat(cx, cy, cz, seed xor 0x53'u32) - 0.5'f32) * j
        let d = [float32(ox) + rx - px, float32(oy) + ry - py, float32(oz) + rz - pz]
        let d2 = dot(d, d)
        if d2 < minD2:
          minD2 = d2
          best = d
          bestC = [cx, cy, cz]
  var edgeD = 1e9'f32
  for oz in -1'i32..1'i32:
    for oy in -1'i32..1'i32:
      for ox in -1'i32..1'i32:
        let cx = ix + ox; let cy = iy + oy; let cz = iz + oz
        if cx == bestC[0] and cy == bestC[1] and cz == bestC[2]: continue
        let rx = 0.5'f32 + (hashFloat(cx, cy, cz, seed xor 0x11'u32) - 0.5'f32) * j
        let ry = 0.5'f32 + (hashFloat(cx, cy, cz, seed xor 0x29'u32) - 0.5'f32) * j
        let rz = 0.5'f32 + (hashFloat(cx, cy, cz, seed xor 0x53'u32) - 0.5'f32) * j
        let d = [float32(ox) + rx - px, float32(oy) + ry - py, float32(oz) + rz - pz]
        let v = d - best
        let vLen = length(v)
        if vLen > 1e-6'f32:
          let m = (best + d) * 0.5'f32
          let distToPlane = dot(m, v) / vLen
          if distToPlane < edgeD: edgeD = distToPlane
  CellSample(
    dist: sqrt(max(minD2, 0'f32)),
    edgeDist: max(edgeD, 0'f32),
    toSite: best,
    cellId: hashFloat(bestC[0], bestC[1], bestC[2], seed xor 0x97'u32),
  )

func wetState*(amount: float32): WetState {.inline, raises: [].} =
  let w = saturate(amount)
  WetState(
    wetness: w,
    pool: smoothstep(0.28'f32, 0.96'f32, w),
    frontEdge: 4'f32 * w * (1'f32 - w),
  )

func wetState*(w: WetState): WetState {.inline, raises: [].} = w

func wettingFront*(pos, origin: Vec3, time, speed: float32,
                   edgeWidth: float32 = 0.16'f32, warpAmp: float32 = 0.18'f32,
                   warpFreq: float32 = 2.4'f32, seed: uint32 = 23'u32): WetState {.raises: [].} =
  ## Spatiotemporal radial capillary wetting front expanding organically from `origin`.
  ## `wetness` leads as capillary pore saturation; `pool` lags behind as a surface water film.
  let radius = time * speed
  if radius <= 0'f32: return WetState()
  let d = length(pos - origin)
  let warp = fbm3(pos * warpFreq, 3, seed) * warpAmp
  let signedDist = d + warp - radius
  let w = max(edgeWidth, 0.005'f32)
  let wetness = 1'f32 - smoothstep(-w, w * 0.35'f32, signedDist)
  let pool = 1'f32 - smoothstep(-w * 1.45'f32, -w * 0.28'f32, signedDist)
  let frontEdge = saturate(wetness - pool)
  WetState(wetness: wetness, pool: pool, frontEdge: frontEdge)

func wettingSweep*(pos, dir: Vec3, startOffset, time, speed: float32,
                   edgeWidth: float32 = 0.18'f32, warpAmp: float32 = 0.16'f32,
                   warpFreq: float32 = 2.2'f32, seed: uint32 = 31'u32): WetState {.raises: [].} =
  ## Directional wetting front advancing along `dir` (e.g. rain band, tide, runoff).
  let nLen = length(dir)
  if nLen < 1e-6'f32: return WetState()
  let axis = dir * (1'f32 / nLen)
  let frontCoord = startOffset + time * speed
  let warp = fbm3(pos * warpFreq, 3, seed) * warpAmp
  let signedDist = dot(pos, axis) + warp - frontCoord
  let w = max(edgeWidth, 0.005'f32)
  let wetness = 1'f32 - smoothstep(-w, w * 0.35'f32, signedDist)
  let pool = 1'f32 - smoothstep(-w * 1.45'f32, -w * 0.25'f32, signedDist)
  WetState(wetness: wetness, pool: pool, frontEdge: saturate(wetness - pool))

func applyWetting*(albedo: var Vec3, roughness, metal, coat, coatRoughness, reliefScale: var float32,
                   state: WetState, reliefHeight: float32,
                   porosity: float32 = 0.85'f32, targetCoatRough: float32 = 0.035'f32,
                   poolBias: float32 = 0.0025'f32) {.inline, raises: [].} =
  ## Porous-medium wetting optics: internal-reflection darkening preserves underlying
  ## grain/seams, pores smooth out, and surface water forms a dielectric clearcoat film
  ## that pools preferentially in micro-cavities and dampens relief roughness.
  let w = saturate(state.wetness)
  if w <= 0'f32 and state.pool <= 0'f32: return
  let p = saturate(porosity)
  let darkAlbedo = powColor(albedo, 1'f32 + 0.95'f32 * p) * (1'f32 - 0.30'f32 * p)
  albedo = lerp(albedo, darkAlbedo, w)
  let cavity = smoothstep(poolBias, -poolBias, reliefHeight)
  let localPool = saturate(state.pool * (0.72'f32 + 0.42'f32 * cavity))
  let wetRough = max(0.08'f32, roughness * lerp(1'f32, 0.26'f32, p))
  roughness = lerp(roughness, wetRough, smoothstep(0.05'f32, 0.95'f32, w))
  let film = smoothstep(0.06'f32, 0.85'f32, localPool)
  coat = max(coat, film)
  coatRoughness = lerp(coatRoughness, saturate(targetCoatRough), film)
  reliefScale *= (1'f32 - 0.72'f32 * film)

func safeUnit(v: Vec3): Vec3 {.inline, raises: [].} =
  let l2 = v[0] * v[0] + v[1] * v[1] + v[2] * v[2]
  if l2 > 1e-12'f32:
    let inv = 1'f32 / sqrt(l2)
    [v[0] * inv, v[1] * inv, v[2] * inv]
  else:
    [0'f32, 1'f32, 0'f32]

func tangentFrame*(n: Vec3): tuple[t, b: Vec3] {.inline, raises: [].} =
  let axis = if abs(n[0]) < 0.9'f32: vec3(1, 0, 0) else: vec3(0, 1, 0)
  let t = safeUnit(cross(n, axis))
  (t, cross(n, t))

func perturbNormal*(n, t, b: Vec3, dHdT, dHdB, scale: float32): Vec3 {.inline, raises: [].} =
  let s = clamp(scale, 0'f32, 4'f32)
  safeUnit(n - t * (dHdT * s) - b * (dHdB * s))

# ---------------------------------------------------------------------------
# Compile-Time Metaprogramming `material` Macro
# ---------------------------------------------------------------------------

proc parseMaterialName(header: NimNode): tuple[name: NimNode, exported: bool] {.compileTime.} =
  if header.kind == nnkIdent:
    return (header, false)
  if header.kind in {nnkCommand, nnkCall} and header.len == 2 and
     eqIdent(header[0], "pub") and header[1].kind == nnkIdent:
    return (header[1], true)
  if header.kind == nnkPostfix and header.len == 2 and
     eqIdent(header[0], "*") and header[1].kind == nnkIdent:
    return (header[1], true)
  error("Expected `material name:` or `material pub name:`", header)

proc checkStaticUnitRange(prop: string, val: NimNode) {.compileTime.} =
  var numeric = false
  var v = 0.0
  case val.kind
  of nnkFloatLit..nnkFloat64Lit:
    numeric = true; v = val.floatVal
  of nnkIntLit..nnkInt64Lit:
    numeric = true; v = float64(val.intVal)
  of nnkPrefix:
    if val.len == 2 and eqIdent(val[0], "-"):
      if val[1].kind in nnkFloatLit..nnkFloat64Lit:
        numeric = true; v = -val[1].floatVal
      elif val[1].kind in nnkIntLit..nnkInt64Lit:
        numeric = true; v = -float64(val[1].intVal)
  else: discard
  if numeric and (v < 0.0 or v > 1.0):
    error("Material property `" & prop & "` must be within 0..1 (got " & $v & ")", val)

proc checkStaticPositive(prop: string, val: NimNode) {.compileTime.} =
  var numeric = false
  var v = 0.0
  case val.kind
  of nnkFloatLit..nnkFloat64Lit:
    numeric = true; v = val.floatVal
  of nnkIntLit..nnkInt64Lit:
    numeric = true; v = float64(val.intVal)
  of nnkPrefix:
    if val.len == 2 and eqIdent(val[0], "-"):
      if val[1].kind in nnkFloatLit..nnkFloat64Lit:
        numeric = true; v = -val[1].floatVal
      elif val[1].kind in nnkIntLit..nnkInt64Lit:
        numeric = true; v = -float64(val[1].intVal)
  else: discard
  if numeric and v <= 0.0:
    error("Material property `" & prop & "` must be positive (got " & $v & ")", val)

proc checkStaticAtLeast(prop: string, minVal: float64, val: NimNode) {.compileTime.} =
  var numeric = false
  var v = 0.0
  case val.kind
  of nnkFloatLit..nnkFloat64Lit:
    numeric = true; v = val.floatVal
  of nnkIntLit..nnkInt64Lit:
    numeric = true; v = float64(val.intVal)
  of nnkPrefix:
    if val.len == 2 and eqIdent(val[0], "-"):
      if val[1].kind in nnkFloatLit..nnkFloat64Lit:
        numeric = true; v = -val[1].floatVal
      elif val[1].kind in nnkIntLit..nnkInt64Lit:
        numeric = true; v = -float64(val[1].intVal)
  else: discard
  if numeric and v < minVal:
    error("Material property `" & prop & "` must be >= " & $minVal & " (got " & $v & ")", val)

proc maybeExport(name: NimNode, exported: bool): NimNode {.compileTime.} =
  if exported: nnkPostfix.newTree(ident("*"), name) else: name

proc buildLayerCode(modeStr: string, maskExpr, body: NimNode): NimNode {.compileTime.} =
  let maskSym = genSym(nskLet, "layerMask")
  let effSym = genSym(nskLet, "layerEff")
  let iAlbedo = ident("albedo")
  let iRough = ident("roughness")
  let iMetal = ident("metal")
  let iCoat = ident("coat")
  let iCoatRough = ident("coatRoughness")
  let iSheen = ident("sheen")
  let iSss = ident("sss")
  let iSssRadius = ident("sssRadius")
  let iRefract = ident("refract")
  let iIor = ident("ior")
  let iAbbe = ident("abbe")
  let iFilmThick = ident("filmThicknessNm")
  let iFilmIor = ident("filmIor")
  let iMelanin = ident("melanin")
  let iHemoglobin = ident("hemoglobin")
  let iOxygenSat = ident("oxygenSat")
  let iEmitterKelvin = ident("emitterKelvin")
  let iGlow = ident("glow")
  let iOpacity = ident("opacity")
  let iPorosity = ident("porosity")
  let iReliefScale = ident("reliefScale")
  let iReliefHeight = ident("reliefHeight")
  let iNormal = ident("normal")

  var props = newSeq[tuple[key: string, val: NimNode]]()
  if body != nil:
    for stmt in body:
      if stmt.kind != nnkAsgn or stmt[0].kind != nnkIdent:
        error("Expected `property = expr` inside layer block", stmt)
      props.add (stmt[0].strVal, stmt[1])

  result = newStmtList()
  case modeStr
  of "blend":
    let inner = newStmtList()
    for (k, v) in props:
      case k
      of "albedo":
        inner.add quote do: `iAlbedo` = lerp(`iAlbedo`, `v`, `effSym`)
      of "roughness":
        checkStaticUnitRange(k, v)
        inner.add quote do: `iRough` = lerp(`iRough`, float32(`v`), `effSym`)
      of "metal":
        checkStaticUnitRange(k, v)
        inner.add quote do: `iMetal` = lerp(`iMetal`, float32(`v`), `effSym`)
      of "coat":
        checkStaticUnitRange(k, v)
        inner.add quote do: `iCoat` = lerp(`iCoat`, float32(`v`), `effSym`)
      of "coatRoughness":
        checkStaticUnitRange(k, v)
        inner.add quote do: `iCoatRough` = lerp(`iCoatRough`, float32(`v`), `effSym`)
      of "sheen":
        checkStaticUnitRange(k, v)
        inner.add quote do: `iSheen` = lerp(`iSheen`, float32(`v`), `effSym`)
      of "sss":
        checkStaticUnitRange(k, v)
        inner.add quote do: `iSss` = lerp(`iSss`, float32(`v`), `effSym`)
      of "sssRadius":
        inner.add quote do: `iSssRadius` = lerp(`iSssRadius`, `v`, `effSym`)
      of "refract":
        checkStaticUnitRange(k, v)
        inner.add quote do: `iRefract` = lerp(`iRefract`, float32(`v`), `effSym`)
      of "ior":
        checkStaticAtLeast(k, 1.0, v)
        inner.add quote do: `iIor` = lerp(`iIor`, float32(`v`), `effSym`)
      of "glow":
        inner.add quote do: `iGlow` = lerp(`iGlow`, `v`, `effSym`)
      of "opacity":
        checkStaticUnitRange(k, v)
        inner.add quote do: `iOpacity` = lerp(`iOpacity`, float32(`v`), `effSym`)
      of "reliefScale":
        inner.add quote do: `iReliefScale` = lerp(`iReliefScale`, float32(`v`), `effSym`)
      else:
        error("Unknown blend layer property `" & k & "`", v)
    result.add quote do:
      block:
        let `effSym` = saturate(float32(`maskExpr`))
        if `effSym` > 0'f32:
          `inner`
  of "wet":
    var poroExpr: NimNode = iPorosity
    var cRoughExpr: NimNode = newLit(0.035'f32)
    var biasExpr: NimNode = newLit(0.0025'f32)
    for (k, v) in props:
      case k
      of "porosity":
        checkStaticUnitRange(k, v); poroExpr = v
      of "coatRoughness":
        checkStaticUnitRange(k, v); cRoughExpr = v
      of "poolBias":
        checkStaticPositive(k, v); biasExpr = v
      else:
        error("Unknown wet layer property `" & k & "` (expected porosity, coatRoughness, poolBias)", v)
    result.add quote do:
      block:
        let `maskSym` = wetState(`maskExpr`)
        applyWetting(`iAlbedo`, `iRough`, `iMetal`, `iCoat`, `iCoatRough`, `iReliefScale`,
          `maskSym`, `iReliefHeight`, float32(`poroExpr`), float32(`cRoughExpr`), float32(`biasExpr`))
  of "wear":
    var albExpr: NimNode = quote do: lerp(`iAlbedo`, vec3(0.82'f32, 0.78'f32, 0.70'f32), 0.65'f32)
    var roughExpr: NimNode = newLit(0.22'f32)
    var metExpr: NimNode = newLit(0.92'f32)
    var coatExpr: NimNode = nil
    for (k, v) in props:
      case k
      of "albedo": albExpr = v
      of "roughness": checkStaticUnitRange(k, v); roughExpr = v
      of "metal": checkStaticUnitRange(k, v); metExpr = v
      of "coat": checkStaticUnitRange(k, v); coatExpr = v
      else:
        error("Unknown wear layer property `" & k & "` (expected albedo, roughness, metal, coat)", v)
    let coatStmt = if coatExpr != nil:
      quote do: `iCoat` = lerp(`iCoat`, float32(`coatExpr`), `effSym`)
    else:
      quote do: `iCoat` = `iCoat` * (1'f32 - `effSym`)
    result.add quote do:
      block:
        let `effSym` = saturate(float32(`maskExpr`))
        if `effSym` > 0'f32:
          `iAlbedo` = lerp(`iAlbedo`, `albExpr`, `effSym`)
          `iRough` = lerp(`iRough`, float32(`roughExpr`), `effSym`)
          `iMetal` = lerp(`iMetal`, float32(`metExpr`), `effSym`)
          `coatStmt`
  of "dust":
    var albExpr: NimNode = quote do: vec3(0.46'f32, 0.44'f32, 0.40'f32)
    var roughExpr: NimNode = newLit(0.95'f32)
    for (k, v) in props:
      case k
      of "albedo": albExpr = v
      of "roughness": checkStaticUnitRange(k, v); roughExpr = v
      else:
        error("Unknown dust layer property `" & k & "` (expected albedo, roughness)", v)
    result.add quote do:
      block:
        let `effSym` = saturate(float32(`maskExpr`)) * smoothstep(0.25'f32, 0.85'f32, `iNormal`[1])
        if `effSym` > 0'f32:
          `iAlbedo` = lerp(`iAlbedo`, `albExpr`, `effSym`)
          `iRough` = lerp(`iRough`, float32(`roughExpr`), `effSym`)
          `iMetal` = `iMetal` * (1'f32 - `effSym`)
          `iCoat` = `iCoat` * (1'f32 - `effSym`)
  of "patina":
    var albExpr: NimNode = quote do: vec3(0.14'f32, 0.34'f32, 0.28'f32)
    var roughExpr: NimNode = newLit(0.86'f32)
    for (k, v) in props:
      case k
      of "albedo": albExpr = v
      of "roughness": checkStaticUnitRange(k, v); roughExpr = v
      else:
        error("Unknown patina layer property `" & k & "` (expected albedo, roughness)", v)
    result.add quote do:
      block:
        let `effSym` = saturate(float32(`maskExpr`))
        if `effSym` > 0'f32:
          `iAlbedo` = lerp(`iAlbedo`, `albExpr`, `effSym`)
          `iRough` = lerp(`iRough`, float32(`roughExpr`), `effSym`)
          `iMetal` = `iMetal` * (1'f32 - `effSym`)
          `iCoat` = `iCoat` * (1'f32 - `effSym`)
  of "emission":
    var glowExpr: NimNode = quote do: vec3(1'f32, 1'f32, 1'f32)
    for (k, v) in props:
      case k
      of "glow": glowExpr = v
      else:
        error("Unknown emission layer property `" & k & "` (expected glow)", v)
    result.add quote do:
      block:
        let `effSym` = saturate(float32(`maskExpr`))
        if `effSym` > 0'f32:
          `iGlow` = `iGlow` + `glowExpr` * `effSym`
  of "blanch":
    var strengthExpr: NimNode = newLit(0.32'f32)
    for (k, v) in props:
      case k
      of "strength": checkStaticUnitRange(k, v); strengthExpr = v
      else:
        error("Unknown blanch layer property `" & k & "` (expected strength)", v)
    result.add quote do:
      block:
        let `effSym` = saturate(float32(`maskExpr`)) * float32(`strengthExpr`)
        if `effSym` > 0'f32:
          let pale = vec3(min(1'f32, `iAlbedo`[0] * 1.12'f32 + 0.04'f32),
                          min(1'f32, `iAlbedo`[1] * 1.24'f32 + 0.06'f32),
                          min(1'f32, `iAlbedo`[2] * 1.28'f32 + 0.05'f32))
          `iAlbedo` = lerp(`iAlbedo`, pale, `effSym`)
          `iRough` = lerp(`iRough`, max(0.22'f32, `iRough` * 0.78'f32), `effSym`)
          `iSssRadius` = `iSssRadius` * (1'f32 - 0.35'f32 * `effSym`)
  of "flush":
    var tintExpr: NimNode = quote do: vec3(0.82'f32, 0.34'f32, 0.28'f32)
    var strengthExpr: NimNode = newLit(0.45'f32)
    for (k, v) in props:
      case k
      of "albedo": tintExpr = v
      of "strength": checkStaticUnitRange(k, v); strengthExpr = v
      else:
        error("Unknown flush layer property `" & k & "` (expected albedo, strength)", v)
    result.add quote do:
      block:
        let `effSym` = saturate(float32(`maskExpr`)) * float32(`strengthExpr`)
        if `effSym` > 0'f32:
          `iAlbedo` = lerp(`iAlbedo`, `tintExpr`, `effSym`)
          `iSssRadius` = [`iSssRadius`[0] * (1'f32 + 0.35'f32 * `effSym`),
                          `iSssRadius`[1] * (1'f32 + 0.12'f32 * `effSym`),
                          `iSssRadius`[2]]
  else:
    error("Unknown layer mode `" & modeStr & "` (expected blend, wet, wear, dust, patina, emission, blanch, flush)", maskExpr)

type ReliefSample* = tuple[height:float32,slope:Vec3]

func reliefGain*(metric:StrainMetric,across:Vec3):float32 {.raises:[].} =
  ## Shallow ripples store excess arc length in proportion to slope squared.
  ## Approximate a 2% reserve at rest and cap amplification at threefold.
  const reserve=0.02'f32
  let change=metric.directionalStrain(across)
  if change>0:1/sqrt(1+change/reserve)
  else:sqrt(1+min(-change,8*reserve)/reserve)

func creaseResponse*(metric:StrainMetric,distance:float32,across:Vec3,
                     width:float32):ReliefSample {.raises:[].} =
  ## Signed distance in metres and its rest-space gradient. The balanced
  ## cross-section puts back at the shoulders what it takes from the valley.
  ## Shortening drives the depth, independent of the sign of the gradient.
  if width<=0 or abs(distance)>8*width:return
  let squeeze= -metric.directionalStrain(across)
  if squeeze<=0:return
  # Small slopes store excess length quadratically. Regularize the square
  # root at zero load and bound the amplitude under complete collapse.
  let depth=width*(sqrt(0.01'f32+min(squeeze,0.36'f32))-0.1'f32)
  let t=distance/width
  let rim=exp(-0.25'f32*t*t)
  let centre=exp(-t*t)
  result.height=depth*(rim-2*centre)
  result.slope=across*((depth/width)*t*(0.5*rim-4*centre))

macro restRelief*(at, footprint, body:untyped):untyped =
  ## Compile signed height fields on an undeformed mesh. Each band declares
  ## its smallest resolved width in metres and a dimensionless weight.
  ## The body returns height in metres at the injected rest coordinate.
  ## Weights are locally constant envelopes, outside the differentiation.
  ## An optional metric on a band gathers or eases its existing relief.
  ## A crease takes a fourth input, the metric. Its body gives signed
  ## distance to a fold. Only shortening across that fold loads it.
  let origin=genSym(nskLet,"origin")
  let pixel=genSym(nskLet,"pixel")
  let sum=genSym(nskVar,"bands")
  var fields=newStmtList()
  var names=initHashSet[string]()
  if body.len==0:error("Expected at least one relief band",body)
  for node in body:
    if node.kind notin {nnkCall,nnkCommand} or node.len<2 or
        node[1].kind!=nnkStrLit or node[^1].kind!=nnkStmtList:
      error("Expected a named band or crease with a body",node)
    let moving=node[0].eqIdent("crease")
    if moving and node.len!=6:error("Expected crease name, width, weight, metric",node)
    if not moving and (not node[0].eqIdent("band") or node.len notin {5,6}):
      error("Expected band name, width, weight [, metric] or crease name, width, weight, metric",node)
    if names.containsOrIncl(node[1].strVal):error("Duplicate relief band",node)
    let width=node[2]
    let weight=node[3]
    let expr=node[^1]
    let coord=ident("rest")
    # Expand the three sample sites directly. A nested proc capturing rig
    # landmarks would allocate a closure at every shading point.
    let step=genSym(nskVar,"step")
    proc sample(position:NimNode):NimNode =
      let field=expr.copyNimTree
      result=quote do:
        block:
          let `coord` {.used.}:Vec3=`position`
          float32(`field`)
    let centre=sample(origin)
    let plus=sample(infix(origin,"+",step))
    let minus=sample(infix(origin,"-",step))
    let w=genSym(nskConst,"width")
    let gain=genSym(nskLet,"gain")
    let value=genSym(nskLet,"value")
    let gradient=genSym(nskVar,"gradient")
    var emit:NimNode
    if moving:
      let metric=node[4]
      emit=quote do:
        let crease=creaseResponse(`metric`,`value`,`gradient`,`w`)
        `sum`.height+=`gain`*crease.height
        `sum`.slope=`sum`.slope+crease.slope*`gain`
    elif node.len==6:
      let metric=node[4]
      emit=quote do:
        let scale=`gain`*reliefGain(`metric`,`gradient`)
        `sum`.height+=scale*`value`
        `sum`.slope=`sum`.slope-`gradient`*scale
    else:
      emit=quote do:
        `sum`.height+=`gain`*`value`
        `sum`.slope=`sum`.slope-`gradient`*`gain`
    fields.add quote do:
      block:
        const `w`=float32(`width`)
        static: doAssert `w`>0 and `w`<Inf, "Expected positive finite band width in metres"
        let `gain`=float32(`weight`)*smoothstep(`w`*2,`w`*0.5,`pixel`)
        if `gain`!=0:
          const eps=`w`/16
          let `value`=`centre`
          var `gradient`:Vec3
          for axis in 0..2:
            var `step`:Vec3
            `step`[axis]=eps
            `gradient`[axis]=(`plus`-`minus`)/(2*eps)
          `emit`
  result=quote do:
    block:
      let `origin`:Vec3=`at`
      let `pixel`=float32(`footprint`)
      var `sum`:ReliefSample
      `fields`
      `sum`

include ./dual_surface

macro material*(header: untyped, body: untyped): untyped =
  ## Compile a declarative physical material stack into a zero-allocation `Shader`
  ## proc (`<name>Shader`) and a `Finish` constructor (`<name>`).
  ##
  ## Supported sections inside `body`:
  ## - `base:` default substrate values (`albedo`, `roughness`, `metal`, `coat`,
  ##   `coatRoughness`, `sheen`, `grazing`, `glow`, `opacity`, `porosity`)
  ## - `stationary` keep time- and view-independent vertex responses on the GPU.
  ## - `paired:` compile one scalar body for native and GLSL per-hit shading.
  ##   Combine only with base. Mixing arbitrary callbacks would drop operations.
  ## - `field:` procedural spatial/temporal bindings (reused by auto-relief gradient)
  ## - `surface:` substrate modulation statements
  ## - `relief <expr>` or `relief(eps = 0.002'f32): <expr>` automatic bump normal synthesis
  ## - `finish hook(args)` calls hook(point, response, args) after all layers.
  ## - `layer "name", mode = blend|wet|wear|dust|patina|emission, mask = <expr>:`
  let (matName, isExported) = parseMaterialName(header)
  let shaderName = ident(matName.strVal & "Shader")

  var hasBase = false
  var baseAlbedo = quote do: vec3(0.5'f32, 0.5'f32, 0.5'f32)
  var baseRough = newLit(0.5'f32)
  var baseMetal = newLit(0.0'f32)
  var baseCoat = newLit(0.0'f32)
  var baseCoatRough = newLit(0.06'f32)
  var baseSheen = newLit(0.0'f32)
  var baseSss = newLit(0.0'f32)
  var baseSssRadius = quote do: vec3(0'f32, 0'f32, 0'f32)
  var baseRefract = newLit(0.0'f32)
  var baseIor = newLit(1.5'f32)
  var baseAbbe = newLit(0.0'f32)
  var baseFilmThick = newLit(0.0'f32)
  var baseFilmIor = newLit(1.38'f32)
  var baseMelanin = newLit(0.0'f32)
  var baseHemoglobin = newLit(0.0'f32)
  var baseOxygenSat = newLit(0.75'f32)
  var baseEmitterKelvin = newLit(0.0'f32)
  var baseEmitterDischarge = newLit(false)
  var baseGrazing = quote do: vec3(0'f32, 0'f32, 0'f32)
  var baseGlow = quote do: vec3(0'f32, 0'f32, 0'f32)
  var baseOpacity = newLit(1.0'f32)
  var basePorosity = newLit(0.8'f32)

  var fieldStmts = newStmtList()
  var surfaceStmts = newStmtList()
  var hasRelief = false
  var reliefExpr: NimNode = nil
  var reliefEps: NimNode = newLit(0.002'f32)
  var layerStmts = newStmtList()
  var layerNames = initHashSet[string]()
  var finishHook,pairedBody,fibreHook:NimNode
  var stationary=false

  for stmt in body:
    if stmt.kind==nnkIdent and stmt.eqIdent("stationary"):
      if stationary:error("Duplicate stationary directive",stmt)
      stationary=true
      continue
    if stmt.kind notin {nnkCall, nnkCommand} or stmt.len < 2 or stmt[0].kind != nnkIdent:
      error("Expected base, field, surface, relief, or layer directive", stmt)
    let kind = stmt[0].strVal
    case kind
    of "base":
      if hasBase: error("Duplicate `base:` section in material", stmt)
      if stmt.len != 2 or stmt[1].kind != nnkStmtList:
        error("Expected `base:` followed by property assignments", stmt)
      hasBase = true
      for assign in stmt[1]:
        if assign.kind != nnkAsgn or assign[0].kind != nnkIdent:
          error("Expected `property = expr` inside `base:`", assign)
        let k = assign[0].strVal
        let v = assign[1]
        case k
        of "albedo": baseAlbedo = v
        of "roughness": checkStaticUnitRange(k, v); baseRough = v
        of "metal": checkStaticUnitRange(k, v); baseMetal = v
        of "coat": checkStaticUnitRange(k, v); baseCoat = v
        of "coatRoughness": checkStaticUnitRange(k, v); baseCoatRough = v
        of "sheen": checkStaticUnitRange(k, v); baseSheen = v
        of "sss": checkStaticUnitRange(k, v); baseSss = v
        of "sssRadius": baseSssRadius = v
        of "refract": checkStaticUnitRange(k, v); baseRefract = v
        of "ior": checkStaticAtLeast(k, 1.0, v); baseIor = v
        of "abbe": checkStaticAtLeast(k, 0.0, v); baseAbbe = v
        of "filmThicknessNm": checkStaticAtLeast(k, 0.0, v); baseFilmThick = v
        of "filmIor": checkStaticAtLeast(k, 1.0, v); baseFilmIor = v
        of "melanin": checkStaticUnitRange(k, v); baseMelanin = v
        of "hemoglobin": checkStaticUnitRange(k, v); baseHemoglobin = v
        of "oxygenSat": checkStaticUnitRange(k, v); baseOxygenSat = v
        of "emitterKelvin": checkStaticAtLeast(k, 0.0, v); baseEmitterKelvin = v
        of "emitterDischarge": baseEmitterDischarge = v
        of "grazing": baseGrazing = v
        of "glow": baseGlow = v
        of "opacity": checkStaticUnitRange(k, v); baseOpacity = v
        of "porosity": checkStaticUnitRange(k, v); basePorosity = v
        else:
          error("Unknown base material property `" & k & "`", assign)
    of "fibre":
      if stmt.len!=2 or stmt[1].kind!=nnkIdent or fibreHook!=nil:
        error("Expected one fibre shader name",stmt)
      fibreHook=stmt[1]
    of "paired":
      if pairedBody!=nil or stmt.len!=2 or stmt[1].kind!=nnkStmtList:
        error("Expected one paired: block",stmt)
      pairedBody=stmt[1]
    of "field":
      if stmt.len != 2 or stmt[1].kind != nnkStmtList:
        error("Expected `field:` followed by bindings", stmt)
      for s in stmt[1]: fieldStmts.add s
    of "surface":
      if stmt.len != 2 or stmt[1].kind != nnkStmtList:
        error("Expected `surface:` followed by statements", stmt)
      for s in stmt[1]: surfaceStmts.add s
    of "finish":
      if finishHook!=nil:error("Duplicate finish hook",stmt)
      if stmt.len!=2 or stmt[1].kind!=nnkCall:error("Expected finish hook(args)",stmt)
      finishHook=stmt[1].copyNimTree
    of "relief":
      if hasRelief: error("Duplicate `relief` directive in material", stmt)
      hasRelief = true
      if stmt.len == 2:
        reliefExpr = stmt[1]
      elif stmt.len == 3 and stmt[1].kind == nnkExprEqExpr and eqIdent(stmt[1][0], "eps"):
        checkStaticPositive("eps", stmt[1][1])
        reliefEps = stmt[1][1]
        reliefExpr = stmt[2]
      else:
        error("Expected `relief <heightExpr>` or `relief(eps = 0.002'f32): <heightExpr>`", stmt)
    of "layer":
      if stmt.len < 4:
        error("Expected `layer \"name\", mode = <mode>, mask = <expr>:`", stmt)
      let nameNode = stmt[1]
      if nameNode.kind == nnkStrLit:
        if layerNames.containsOrIncl(nameNode.strVal):
          error("Duplicate layer name `" & nameNode.strVal & "`", nameNode)
      var modeStr = ""
      var maskExpr: NimNode = nil
      var layerBody: NimNode = nil
      let lastIdx = if stmt[^1].kind == nnkStmtList: stmt.len - 2 else: stmt.len - 1
      if stmt[^1].kind == nnkStmtList: layerBody = stmt[^1]
      for i in 2..lastIdx:
        let arg = stmt[i]
        if arg.kind != nnkExprEqExpr or arg[0].kind != nnkIdent:
          error("Expected keyword argument `mode = ...` or `mask = ...` in `layer`", arg)
        case arg[0].strVal
        of "mode":
          if arg[1].kind != nnkIdent: error("Layer `mode` must be an identifier", arg[1])
          modeStr = arg[1].strVal
        of "mask":
          maskExpr = arg[1]
        else:
          error("Unknown layer argument `" & arg[0].strVal & "`", arg)
      if modeStr.len == 0 or maskExpr == nil:
        error("Layer requires both `mode = ...` and `mask = ...`", stmt)
      layerStmts.add buildLayerCode(modeStr, maskExpr, layerBody)
    else:
      error("Unknown material directive `" & kind & "` (expected base, field, surface, relief, layer, finish)", stmt)

  let iWorld = ident("world")
  let iLocal = ident("local")
  let iVarying = ident("varying")
  let iUv = ident("uv")
  let iNormal = ident("normal")
  let iFacing = ident("facing")
  let iTime = ident("time")
  let iTick = ident("tick")
  let iAlbedo = ident("albedo")
  let iRough = ident("roughness")
  let iMetal = ident("metal")
  let iCoat = ident("coat")
  let iCoatRough = ident("coatRoughness")
  let iSheen = ident("sheen")
  let iSss = ident("sss")
  let iSssRadius = ident("sssRadius")
  let iRefract = ident("refract")
  let iIor = ident("ior")
  let iAbbe = ident("abbe")
  let iFilmThick = ident("filmThicknessNm")
  let iFilmIor = ident("filmIor")
  let iMelanin = ident("melanin")
  let iHemoglobin = ident("hemoglobin")
  let iOxygenSat = ident("oxygenSat")
  let iEmitterKelvin = ident("emitterKelvin")
  let iGlow = ident("glow")
  let iOpacity = ident("opacity")
  let iPorosity = ident("porosity")
  let iReliefHeight = ident("reliefHeight")
  let iReliefScale = ident("reliefScale")

  let pSym = genSym(nskParam, "p")
  let sSym = genSym(nskParam, "s")

  let finishCall=newStmtList()
  let paired=genSym(nskConst,"surfaceProgram")
  let programSetup=newStmtList()
  let link=newStmtList()
  if stationary:
    proc checkFixed(node:NimNode) =
      if node.kind in {nnkIdent,nnkSym}:
        for name in ["time","tick","facing","glow"]:
          if node.eqIdent(name):error("Stationary material cannot use " & name,node)
      for child in node:checkFixed(child)
    for stmt in body:
      if stmt.kind==nnkIdent:continue
      if stmt[0].strVal notin ["base","field","surface","relief","paired"]:
        error("Stationary material accepts base, field, surface, relief and paired",stmt)
      checkFixed(stmt)
    link.add quote do:
      result.stationaryShader=result.shader
  if fibreHook!=nil:
    for stmt in body:
      if stmt[0].strVal notin ["base","fibre"]:
        error("A fibre material accepts only base and fibre sections",stmt)
    finishCall.add newCall(fibreHook,pSym,sSym)
    link.add quote do:
      when defined(animWithGl):
        result=result.withHitProgram(result.shader,hitBody(`fibreHook`))
  if pairedBody!=nil:
    for stmt in body:
      if stmt.kind==nnkIdent:continue
      if stmt[0].strVal notin ["base","paired"]:
        error("A paired material accepts only base, stationary and paired sections",stmt)
    programSetup.add newCall(bindSym"dualSurface",paired,pairedBody)
    finishCall.add quote do:
      `paired`.host(`pSym`,`sSym`)
    link.add quote do:
      if result.transmission!=0:
        raise newException(ValueError,"Paired materials require an opaque base")
      result.program=SurfaceProgram(
        host:result.shader,
        glsl:`paired`.glsl,
        independentOfUV:`paired`.independentOfUV,
        readsVarying:`paired`.readsVarying,
        writesOpacity:`paired`.writesOpacity,
        writesTissue:`paired`.writesTissue,
      )

  if finishHook!=nil:
    finishHook.insert(1,pSym)
    finishHook.insert(2,sSym)
    finishCall.add finishHook
  let reliefSetup = newStmtList()
  let reliefApply = newStmtList()
  if hasRelief:
    let evalSym = genSym(nskProc, "evalRelief")
    let frameSym = genSym(nskLet, "frame")
    let epsSym = genSym(nskLet, "eps")
    let h0Sym = genSym(nskLet, "h0")
    let hTSym = genSym(nskLet, "hT")
    let hBSym = genSym(nskLet, "hB")
    let wTSym = genSym(nskLet, "wT")
    let wBSym = genSym(nskLet, "wB")
    let lTSym = genSym(nskLet, "lT")
    let lBSym = genSym(nskLet, "lB")
    let fieldCopy = copyNimTree(fieldStmts)
    let reliefCopy = copyNimTree(reliefExpr)
    reliefSetup.add quote do:
      func `evalSym`(`iWorld`, `iLocal`, `iVarying`: Vec3, `iUv`: array[2, float32], `iNormal`: Vec3,
                     `iFacing`, `iTime`: float32, `iTick`: Tick): float32 {.inline, raises: [].} =
        `fieldCopy`
        float32(`reliefCopy`)
      let `epsSym` = float32(`reliefEps`)
      let `h0Sym` = `evalSym`(`iWorld`, `iLocal`, `iVarying`, `iUv`, `iNormal`, `iFacing`, `iTime`, `iTick`)
      let `iReliefHeight` {.used.} = `h0Sym`
    reliefApply.add quote do:
      if not `pSym`.skipRelief and `iReliefScale` > 0'f32 and `epsSym` > 0'f32:
        let `frameSym` = tangentFrame(`iNormal`)
        let `wTSym` = `iWorld` + `frameSym`.t * `epsSym`
        let `wBSym` = `iWorld` + `frameSym`.b * `epsSym`
        let `lTSym` = apply(`pSym`.worldToLocal, Point[World](`wTSym`)).rawVec3
        let `lBSym` = apply(`pSym`.worldToLocal, Point[World](`wBSym`)).rawVec3
        let `hTSym` = `evalSym`(`wTSym`, `lTSym`, `iVarying`, `iUv`, `iNormal`, `iFacing`, `iTime`, `iTick`)
        let `hBSym` = `evalSym`(`wBSym`, `lBSym`, `iVarying`, `iUv`, `iNormal`, `iFacing`, `iTime`, `iTick`)
        let dHdT = (`hTSym` - `h0Sym`) / `epsSym`
        let dHdB = (`hBSym` - `h0Sym`) / `epsSym`
        `sSym`.normal = Normal[World](perturbNormal(`iNormal`, `frameSym`.t, `frameSym`.b, dHdT, dHdB, `iReliefScale`))
  else:
    reliefSetup.add quote do:
      let `iReliefHeight` {.used.} = 0'f32

  let hasDynamicShader = fieldStmts.len > 0 or surfaceStmts.len > 0 or hasRelief or
    layerStmts.len > 0 or finishHook != nil or fibreHook != nil or pairedBody != nil
  let boundShaderExpr = if hasDynamicShader: shaderName else: newNilLit()

  let exportedShader = maybeExport(shaderName, isExported)
  let exportedCtor = maybeExport(matName, isExported)

  let shaderBody =
    if pairedBody != nil and finishHook == nil:
      if stationary:
        quote do:
          {.cast(noSideEffect).}:
            `paired`.host(`pSym`, `sSym`)
      else:
        quote do:
          `paired`.host(`pSym`, `sSym`)
    else:
      quote do:
        let `iWorld` {.used.} = `pSym`.position.rawVec3
        let `iLocal` {.used.} = `pSym`.local.rawVec3
        let `iVarying` {.used.} = `pSym`.varying
        let `iUv` {.used.} = [`pSym`.u, `pSym`.v]
        let `iNormal` {.used.} = `pSym`.normal.rawVec3
        let `iFacing` {.used.} = `pSym`.facing
        let `iTick` {.used.} = `pSym`.tick
        let `iTime` {.used.} = float32(int64(`pSym`.tick)) * (1'f32 / 48000'f32)
        var `iAlbedo` {.used.} = `sSym`.dye
        var `iRough` {.used.} = `sSym`.roughness
        var `iMetal` {.used.} = `sSym`.metal
        var `iCoat` {.used.} = `sSym`.coat
        var `iCoatRough` {.used.} = `sSym`.coatRoughness
        var `iSheen` {.used.} = `sSym`.sheen
        var `iSss` {.used.} = `sSym`.sss
        var `iSssRadius` {.used.} = `sSym`.sssRadius
        var `iRefract` {.used.} = `sSym`.refract
        var `iIor` {.used.} = `sSym`.ior
        var `iAbbe` {.used.} = `sSym`.abbe
        var `iFilmThick` {.used.} = `sSym`.filmThicknessNm
        var `iFilmIor` {.used.} = `sSym`.filmIor
        var `iMelanin` {.used.} = `sSym`.melanin
        var `iHemoglobin` {.used.} = `sSym`.hemoglobin
        var `iOxygenSat` {.used.} = `sSym`.oxygenSat
        var `iEmitterKelvin` {.used.} = `sSym`.emitterKelvin
        var `iGlow` {.used.} = `sSym`.emission
        var `iOpacity` {.used.} = `sSym`.opacity
        var `iPorosity` {.used.} = float32(`basePorosity`)
        var `iReliefScale` {.used.} = 1'f32
        `fieldStmts`
        `reliefSetup`
        `surfaceStmts`
        `layerStmts`
        `sSym`.dye = [max(`iAlbedo`[0], 0'f32), max(`iAlbedo`[1], 0'f32), max(`iAlbedo`[2], 0'f32)]
        `sSym`.roughness = saturate(`iRough`)
        `sSym`.metal = saturate(`iMetal`)
        `sSym`.coat = saturate(`iCoat`)
        `sSym`.coatRoughness = saturate(`iCoatRough`)
        `sSym`.sheen = saturate(`iSheen`)
        `sSym`.sss = saturate(`iSss`)
        `sSym`.sssRadius = [max(`iSssRadius`[0], 0'f32), max(`iSssRadius`[1], 0'f32), max(`iSssRadius`[2], 0'f32)]
        `sSym`.refract = saturate(`iRefract`)
        `sSym`.ior = max(`iIor`, 1'f32)
        `sSym`.abbe = max(`iAbbe`, 0'f32)
        `sSym`.filmThicknessNm = max(`iFilmThick`, 0'f32)
        `sSym`.filmIor = max(`iFilmIor`, 1'f32)
        `sSym`.melanin = saturate(`iMelanin`)
        `sSym`.hemoglobin = saturate(`iHemoglobin`)
        `sSym`.oxygenSat = saturate(`iOxygenSat`)
        `sSym`.emitterKelvin = max(`iEmitterKelvin`, 0'f32)
        `sSym`.emission = [max(`iGlow`[0], 0'f32), max(`iGlow`[1], 0'f32), max(`iGlow`[2], 0'f32)]
        `sSym`.opacity = saturate(`iOpacity`)
        `reliefApply`
        `finishCall`

  result = quote do:
    `programSetup`
    proc `exportedShader`(`pSym`: ShadingPoint, `sSym`: var SurfaceResponse) {.nimcall, gcsafe, raises: [].} =
      `shaderBody`

    proc `exportedCtor`(
        albedo: Vec3 = `baseAlbedo`,
        roughness: float32 = float32(`baseRough`),
        metal: float32 = float32(`baseMetal`),
        coat: float32 = float32(`baseCoat`),
        coatRoughness: float32 = float32(`baseCoatRough`),
        sheen: float32 = float32(`baseSheen`),
        sss: float32 = float32(`baseSss`),
        sssRadius: Vec3 = `baseSssRadius`,
        refract: float32 = float32(`baseRefract`),
        ior: float32 = float32(`baseIor`),
        abbe: float32 = float32(`baseAbbe`),
        filmThicknessNm: float32 = float32(`baseFilmThick`),
        filmIor: float32 = float32(`baseFilmIor`),
        melanin: float32 = float32(`baseMelanin`),
        hemoglobin: float32 = float32(`baseHemoglobin`),
        oxygenSat: float32 = float32(`baseOxygenSat`),
        emitterKelvin: float32 = float32(`baseEmitterKelvin`),
        emitterDischarge: bool = `baseEmitterDischarge`,
        grazing: Vec3 = `baseGrazing`,
        glow: Vec3 = `baseGlow`,
        opacity: float32 = float32(`baseOpacity`),
    ): Finish =
      result=enamel(albedo, metal = metal, roughness = roughness, grazing = grazing,
             sheen = sheen, glow = glow, coat = coat, coatRoughness = coatRoughness,
             sss = sss, sssRadius = sssRadius, refract = refract, ior = ior,
             abbe = abbe, filmThicknessNm = filmThicknessNm, filmIor = filmIor,
             melanin = melanin, hemoglobin = hemoglobin, oxygenSat = oxygenSat,
             emitterKelvin = emitterKelvin, emitterDischarge = emitterDischarge)
        .coated(opacity = opacity, shader = `boundShaderExpr`)
      `link`
  if stationary:
    for decl in result:
      if decl.kind==nnkProcDef:decl.addPragma(ident("noSideEffect"))

func emitProceduralMaterialGlsl*(shaderId: uint32, bodyGlsl: string): string =
  ## Wrap a single-source lowered procedural material body into the GPU wavefront shader hook.
  """void evalProceduralMaterial(uint shaderId, vec3 worldP, vec3 localP, inout vec3 albedo,
                            inout float roughness, inout float metal, inout float coat,
                            inout float coatRough, inout vec3 N) {
  if (shaderId == """ & $shaderId & """u) {
""" & bodyGlsl & """
  }
}
"""
