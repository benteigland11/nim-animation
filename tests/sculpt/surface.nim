## Tests for the Nim material metaprogramming DSL, procedural fields,
## multi-lobe MIS glossy/clearcoat light transport, and programmatic naturalism
## causal invariants for porous surface wetting.
import std/math
import ../../src/sculpt
import ../../examples/sculpt/wetstone

# ---------------------------------------------------------------------------
# 1. Compile-time metaprogramming validation tests
# ---------------------------------------------------------------------------
material fixedStone:
  stationary
  surface:
    roughness = abs(local[0])
doAssert fixedStone().stationaryShader==fixedStone().shader
static:
  doAssert not compiles(block:
    material timedStone:
      stationary
      surface:
        roughness = sin(time))
  doAssert not compiles(block:
    material fresnelStone:
      stationary
      field:
        let factor = facing
      surface:
        roughness = factor)
  doAssert not compiles(block:
    material dupBase:
      base:
        roughness = 0.5
      base:
        roughness = 0.6)
  doAssert not compiles(block:
    material badRough:
      base:
        roughness = 1.5)
  doAssert not compiles(block:
    material badMetal:
      base:
        metal = -0.1)
  doAssert not compiles(block:
    material badPorosity:
      base:
        porosity = 2.0)
  doAssert not compiles(block:
    material badEps:
      relief(eps = 0.0):
        0.01'f32 * local[0])
  doAssert not compiles(block:
    material dupLayer:
      layer "same", mode = blend, mask = 0.5'f32:
        roughness = 0.3
      layer "same", mode = dust, mask = 0.5'f32:
        roughness = 0.9)
  doAssert not compiles(block:
    material badMode:
      layer "x", mode = sparkles, mask = 0.5'f32:
        roughness = 0.3)
  doAssert not compiles(block:
    material badDirective:
      unknownSection:
        roughness = 0.3)

# ---------------------------------------------------------------------------
# 2. Procedural field bounds and auto-synthesized relief normal accuracy
# ---------------------------------------------------------------------------
for i in 0..<256:
  let p = vec3(float32(i) * 0.37'f32 - 40'f32, float32(i mod 17) * 0.23'f32, float32(i) * -0.19'f32)
  let vn = valueNoise3(p, 7'u32)
  let fb = fbm3(p, 4, 11'u32)
  let rg = ridged3(p, 3, 19'u32)
  let v2 = voronoi2(p[0], p[2], 0.5'f32, 29'u32)
  let v3 = voronoi3(p, 0.5'f32, 31'u32)
  doAssert vn >= -1.0001'f32 and vn <= 1.0001'f32
  doAssert fb >= -1.0001'f32 and fb <= 1.0001'f32
  doAssert rg >= -0.0001'f32 and rg <= 1.0001'f32
  doAssert v2.dist >= 0'f32 and v2.edgeDist >= 0'f32 and v2.cellId >= 0'f32 and v2.cellId <= 1'f32
  doAssert v3.dist >= 0'f32 and v3.edgeDist >= 0'f32 and v3.cellId >= 0'f32 and v3.cellId <= 1'f32

# Verify auto-synthesized relief normal matches analytical slope even under rotated pose.
material slopedTest:
  base:
    albedo = vec3(0.5, 0.5, 0.5)
    roughness = 0.5
  field:
    let slope = 0.25'f32 * local[0]
  relief(eps = 0.001'f32):
    slope

block:
  let xf = compose(identity[Local, World](), moveBy(1.5, -0.3, 0.8) * yaw(radians(Turn * 0.25)))
  let inv = inverse(xf).value
  let worldPt = worldPoint(1.5, -0.3, 0.8)
  let sp = ShadingPoint(
    position: worldPt,
    local: apply(inv, worldPt),
    normal: Normal[World](vec3(0, 1, 0)),
    view: Direction[World](vec3(0, 1, 0)),
    worldToLocal: inv,
    u: 0.5, v: 0.5, facing: 1, tick: Tick(0),
  )
  var resp = SurfaceResponse(
    dye: vec3(0.5, 0.5, 0.5), roughness: 0.5, metal: 0, coat: 0, coatRoughness: 0.06,
    opacity: 1, normal: Normal[World](vec3(0, 1, 0)),
  )
  slopedTestShader(sp, resp)
  # Under +90 deg yaw, local +X maps to world -Z, so dh/dz = -0.25 -> normal tilts toward +Z.
  let expected = unit(vec3(0, 1, 0.25))
  doAssert approxEq(resp.normal.rawVec3, expected, 2e-3'f32)
echo "PASS compile-time material checks, procedural fields and transformed auto-relief normals"

# ---------------------------------------------------------------------------
# 3. Multi-lobe MIS path transport: glossy metal, clearcoat film, energy bounds
# ---------------------------------------------------------------------------
proc card(scale: float32): Mesh =
  patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * scale, 0, (v - 0.5'f32) * scale))

proc measureGrazing(finish: Finish, lightOnReflection: bool, bounces = 1): float32 =
  var shot = composeShot(Tick(0), worldPoint(0, 0.6, 2.0), worldPoint(0, 0, 0), degrees(10))
  let lamp = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(12, 12, 12))
  let lx = if lightOnReflection: 0'f32 else: 3.5'f32
  let lz = if lightOnReflection: -2.0'f32 else: -2.0'f32
  let panel = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * 0.9'f32, (v - 0.5'f32) * 0.9'f32, 0))
  assembly shot.art, root():
    part "floor", card(4), finish
    part "window", panel, lamp, moveBy(lx, 0.6, lz)
  let img = render(shot.art, 9, 9, meshLights(bounces), 192, 4, linear = true)
  let c = img.rgba[4 * 9 + 4]
  doAssert isFinite(c) and c[0] >= 0 and c[1] >= 0 and c[2] >= 0
  0.2126'f32 * c[0] + 0.7152'f32 * c[1] + 0.0722'f32 * c[2]

block:
  let mirror = enamel(vec3(0.92, 0.92, 0.92), metal = 1.0, roughness = 0.06)
  let onAxis = measureGrazing(mirror, lightOnReflection = true, bounces = 1)
  let offAxis = measureGrazing(mirror, lightOnReflection = false, bounces = 1)
  doAssert onAxis > 0.5'f32 and onAxis > 20'f32 * max(offAxis, 1e-4'f32)

  let dryDark = enamel(vec3(0.12, 0.12, 0.12), metal = 0.0, roughness = 0.92, coat = 0.0)
  let wetDark = enamel(vec3(0.06, 0.06, 0.06), metal = 0.0, roughness = 0.25, coat = 1.0, coatRoughness = 0.035)
  let dryRefl = measureGrazing(dryDark, lightOnReflection = true, bounces = 1)
  let wetRefl = measureGrazing(wetDark, lightOnReflection = true, bounces = 1)
  doAssert wetRefl > 4.0'f32 * dryRefl

  # Energy conservation furnace sanity check (white box emitter glow=1 -> radiance <= 1.05).
  var furnace = composeShot(Tick(0), worldPoint(0, 0.8, 0.01), worldPoint(0, 0, 0), degrees(15))
  let skyGlow = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(1, 1, 1))
  let testMat = enamel(vec3(0.85, 0.85, 0.85), metal = 0.2, roughness = 0.2, coat = 1.0, coatRoughness = 0.05)
  assembly furnace.art, root():
    part "sample", card(2), testMat
    part "dome", ball(6, 24, 12), skyGlow
  let fImg = render(furnace.art, 7, 7, meshLights(2), 256, 4, linear = true)
  let fc = fImg.rgba[3 * 7 + 3]
  doAssert fc[0] > 0.2'f32 and fc[0] <= 1.05'f32 and fc[1] <= 1.05'f32 and fc[2] <= 1.05'f32
  echo "PASS MIS glossy mirror=", onAxis, " vs off=", offAxis,
       " clearcoat wet=", wetRefl, " vs dry=", dryRefl, " furnace=", fc[0]

# ---------------------------------------------------------------------------
# 4. Programmatic naturalism Row 4 causal test: wet a porous surface
# ---------------------------------------------------------------------------
block:
  # Direct material-space invariance test across a 1D scanline on wetFlagstone.
  var dryLuma, wetLuma: seq[float32]
  var dryRoughSum, wetRoughSum, dryCoatSum, wetCoatSum: float32
  let identityInv = identity[World, Local]()
  for i in 0..<64:
    let x = -0.8'f32 + float32(i) * (1.6'f32 / 63'f32)
    let z = 0.2'f32
    let wp = worldPoint(x, 0, z)
    let lp = localPoint(x, 0.07, z + 0.3)
    var sDry = SurfaceResponse(dye: vec3(0.36, 0.34, 0.31), roughness: 0.86, metal: 0,
      coat: 0, coatRoughness: 0.06, opacity: 1, normal: Normal[World](vec3(0, 1, 0)))
    var sWet = sDry
    wetFlagstoneShader(ShadingPoint(position: wp, local: lp, normal: Normal[World](vec3(0, 1, 0)),
      view: Direction[World](unit(vec3(0, 0.4, 0.9))), worldToLocal: identityInv,
      u: 0.5, v: 0.5, facing: 0.4, tick: Tick(0)), sDry)
    wetFlagstoneShader(ShadingPoint(position: wp, local: lp, normal: Normal[World](vec3(0, 1, 0)),
      view: Direction[World](unit(vec3(0, 0.4, 0.9))), worldToLocal: identityInv,
      u: 0.5, v: 0.5, facing: 0.4, tick: Tick(48000 * 4)), sWet)
    let dl = 0.2126'f32 * sDry.dye[0] + 0.7152'f32 * sDry.dye[1] + 0.0722'f32 * sDry.dye[2]
    let wl = 0.2126'f32 * sWet.dye[0] + 0.7152'f32 * sWet.dye[1] + 0.0722'f32 * sWet.dye[2]
    doAssert wl < dl * 0.78'f32
    dryLuma.add dl
    wetLuma.add wl
    dryRoughSum += sDry.roughness
    wetRoughSum += sWet.roughness
    dryCoatSum += sDry.coat
    wetCoatSum += sWet.coat

  # Pearson correlation verifies underlying grain and mortar seams stay pinned in place.
  var meanD, meanW: float32
  for i in 0..<dryLuma.len:
    meanD += dryLuma[i]; meanW += wetLuma[i]
  meanD /= float32(dryLuma.len); meanW /= float32(wetLuma.len)
  var cov, varD, varW: float32
  for i in 0..<dryLuma.len:
    let ad = dryLuma[i] - meanD
    let aw = wetLuma[i] - meanW
    cov += ad * aw; varD += ad * ad; varW += aw * aw
  let corr = cov / sqrt(varD * varW)
  doAssert corr > 0.92'f32
  doAssert wetRoughSum < dryRoughSum * 0.45'f32
  doAssert dryCoatSum == 0'f32 and wetCoatSum / float32(dryLuma.len) > 0.75'f32

  # Full rendered causal check: dry (t=0) vs mid-front (t=2s) vs wet (t=4s).
  let cfg = take(width = 160, samples = 48, workers = 8, slices = 1)
  let fDry = expose(proc(t: Tick): Exposure = wetstone(t, 2), 0, cfg, linearOutput = true)
  let fMid = expose(proc(t: Tick): Exposure = wetstone(t, 2), 48, cfg, linearOutput = true)
  let fWet = expose(proc(t: Tick): Exposure = wetstone(t, 2), 96, cfg, linearOutput = true)
  doAssert fDry.image.labels == fMid.image.labels and fDry.image.labels == fWet.image.labels
  doAssert fDry.image.depthM == fMid.image.depthM and fDry.image.depthM == fWet.image.depthM

  proc patchLuma(img: Image, x0, x1, y0, y1: int): float32 =
    var sum = 0'f32
    var n = 0
    for y in y0..<y1:
      for x in x0..<x1:
        let c = img.rgba[y * img.width.int + x]
        sum += 0.2126'f32 * c[0] + 0.7152'f32 * c[1] + 0.0722'f32 * c[2]
        inc n
    sum / float32(n)

  # Off-reflection foreground stone (bottom-right): dry -> wet strictly darkens diffuse stone.
  let offDry = patchLuma(fDry.image, 122, 152, 68, 86)
  let offMid = patchLuma(fMid.image, 122, 152, 68, 86)
  let offWet = patchLuma(fWet.image, 122, 152, 68, 86)
  doAssert abs(offMid - offDry) / max(offDry, 1e-4'f32) < 0.06'f32 # Still dry at mid-front!
  doAssert offWet < offDry * 0.75'f32                              # Darkens once front arrives!

  # Grazing window-reflection corridor on center-foreground slab: dry -> wet catches crisp reflection.
  let reflDry = patchLuma(fDry.image, 62, 92, 62, 82)
  let reflWet = patchLuma(fWet.image, 62, 92, 62, 82)
  doAssert reflWet > reflDry * 2.0'f32

  echo "PASS wetting naturalism grain corr=", corr,
       " off-refl dry/mid/wet=", offDry, "/", offMid, "/", offWet,
       " refl dry/wet=", reflDry, "/", reflWet
