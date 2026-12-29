## Programmatic naturalism study: porous flagstone under an advancing wetting front.
## Camera, window, geometry, seams, and grain stay locked while moisture spreads
## in space and time, coupling capillary darkening, roughness drop, clearcoat
## reflection, and micro-relief flattening.
import std/math
import ../../src/sculpt

# Porous slate pavers with mortared seams, mineral flecks, auto-synthesized bump
# relief, upward dust, and a spatiotemporal wetting sweep across the slab.
material pub wetFlagstone:
  base:
    albedo = vec3(0.36, 0.34, 0.31)
    roughness = 0.86
    metal = 0.0
    porosity = 0.86
  field:
    let paver = voronoi2(local[0] * 1.45'f32 + 0.35'f32, local[2] * 1.45'f32 + 0.15'f32, jitter = 0.14'f32, seed = 17'u32)
    let seam = 1'f32 - smoothstep(0.016'f32, 0.044'f32, paver.edgeDist)
    let slabTint = 0.84'f32 + 0.30'f32 * paver.cellId
    let macroGrain = fbm3(local * 5.5'f32, 4, seed = 41'u32)
    let fineGrain = fbm3(local * 26'f32, 3, seed = 97'u32)
    let veins = ridged3(local * 4.2'f32 + vec3(0.4'f32, 0'f32, -0.3'f32), 3, seed = 61'u32)
    let mica = smoothstep(0.72'f32, 0.90'f32, valueNoise3(local * 64'f32, seed = 131'u32))
  surface:
    let warmShift = vec3(1.03'f32, 1.0'f32, 0.96'f32) * (0.94'f32 + 0.14'f32 * macroGrain)
    albedo = [albedo[0] * warmShift[0], albedo[1] * warmShift[1], albedo[2] * warmShift[2]] * slabTint
    albedo = lerp(albedo, albedo * 0.72'f32, smoothstep(0.65'f32, 0.92'f32, veins) * 0.45'f32)
    albedo = albedo + vec3(0.05'f32, 0.048'f32, 0.044'f32) * mica
    roughness = clamp(roughness + 0.08'f32 * fineGrain - 0.20'f32 * mica, 0.22'f32, 0.98'f32)
  relief(eps = 0.0025'f32):
    0.0032'f32 * macroGrain + 0.0011'f32 * fineGrain - 0.0075'f32 * seam
  layer "mortar", mode = blend, mask = seam:
    albedo = vec3(0.43, 0.40, 0.36) * (0.90'f32 + 0.14'f32 * fineGrain)
    roughness = 0.96
  layer "dust", mode = dust, mask = smoothstep(0.35'f32, 0.85'f32, seam) * 0.35'f32:
    albedo = vec3(0.50, 0.48, 0.43)
    roughness = 0.97
  layer "rainFront", mode = wet,
      mask = wettingSweep(world, vec3(0.92'f32, 0'f32, 0.39'f32),
                          startOffset = -1.65'f32, time = time, speed = 0.95'f32,
                          edgeWidth = 0.22'f32, warpAmp = 0.26'f32, warpFreq = 1.9'f32, seed = 23'u32):
    porosity = 0.88
    coatRoughness = 0.032
    poolBias = 0.0032

# Spun weathered bronze bowl: lathe micro-grooves, verdigris patina in lower band,
# polished rim wear, and capillary dampness near the wet stone contact.
material pub weatheredBronze:
  base:
    albedo = vec3(0.74, 0.46, 0.20)
    roughness = 0.28
    metal = 0.94
    porosity = 0.25
  field:
    let lathe = sin(local[1] * 260'f32) * 0.5'f32 + 0.5'f32
    let patinaNoise = fbm3(local * 9.5'f32, 4, seed = 71'u32) * 0.5'f32 + 0.5'f32
    let rimWear = smoothstep(0.24'f32, 0.34'f32, local[1])
    let lowerOxide = (1'f32 - smoothstep(0.05'f32, 0.25'f32, local[1])) * smoothstep(0.38'f32, 0.72'f32, patinaNoise)
  surface:
    roughness = clamp(roughness + 0.07'f32 * (lathe - 0.5'f32) + 0.10'f32 * patinaNoise, 0.12'f32, 0.65'f32)
  relief(eps = 0.0018'f32):
    0.0005'f32 * lathe + 0.0008'f32 * patinaNoise
  layer "patina", mode = patina, mask = lowerOxide * 0.72'f32:
    albedo = vec3(0.14, 0.34, 0.26)
    roughness = 0.84
  layer "rimPolish", mode = wear, mask = rimWear * 0.8'f32:
    albedo = vec3(0.88, 0.63, 0.31)
    roughness = 0.14
    metal = 0.98
  layer "baseSplash", mode = wet,
      mask = wettingSweep(world, vec3(0.92'f32, 0'f32, 0.39'f32),
                          startOffset = -1.65'f32, time = time, speed = 0.95'f32,
                          edgeWidth = 0.22'f32, warpAmp = 0.26'f32, warpFreq = 1.9'f32, seed = 23'u32).wetness *
             (1'f32 - smoothstep(0.02'f32, 0.14'f32, local[1])):
    porosity = 0.40
    coatRoughness = 0.04

# Porous terracotta vessel that wicks capillary moisture upward once the front reaches it.
material pub porousClay:
  base:
    albedo = vec3(0.56, 0.23, 0.13)
    roughness = 0.82
    metal = 0.0
    porosity = 0.85
  field:
    let wheel = sin(local[1] * 145'f32 + 0.6'f32 * valueNoise3(local * 12'f32, seed = 83'u32))
    let speckle = fbm3(local * 34'f32, 3, seed = 89'u32)
    let front = wettingSweep(world, vec3(0.92'f32, 0'f32, 0.39'f32),
                             startOffset = -1.65'f32, time = time, speed = 0.95'f32,
                             edgeWidth = 0.22'f32, warpAmp = 0.26'f32, warpFreq = 1.9'f32, seed = 23'u32)
    let wickHeight = 0.16'f32 * front.wetness + 0.03'f32 * speckle
    let wick = front.wetness * (1'f32 - smoothstep(wickHeight - 0.05'f32, wickHeight + 0.02'f32, local[1]))
  surface:
    albedo = albedo * (0.93'f32 + 0.12'f32 * speckle)
    roughness = clamp(roughness + 0.06'f32 * speckle, 0.55'f32, 0.96'f32)
  relief(eps = 0.002'f32):
    0.0009'f32 * wheel + 0.0007'f32 * speckle
  layer "capillaryWick", mode = wet, mask = wick:
    porosity = 0.88
    coatRoughness = 0.08

proc latheSmooth(outline: openArray[Profile]): Mesh =
  var pts = @outline
  for _ in 0..2:
    var next = @[pts[0]]
    for i in 1..<pts.len:
      for t in [0.25'f32, 0.75'f32]:
        next.add ((1'f32 - t) * pts[i - 1].radius + t * pts[i].radius,
                  (1'f32 - t) * pts[i - 1].height + t * pts[i].height)
    next.add pts[^1]
    pts = move(next)
  revolve(pts, 96)

proc wetstone*(t: Tick, bounces = 2): Exposure =
  ## At t=0s the slab is fully dry; by t=2.2s the wetting front crosses center;
  ## by t=4.0s the courtyard slab is mostly wetted with crisp reflections.
  result = composeShot(t, worldPoint(0.25, 0.92, 3.05), worldPoint(-0.05, 0.18, -0.25), degrees(30))
  result.light = meshLights(bounces)
  result.light.bloom = 0.05'f32

  let bowl = latheSmooth([
    (0'f32, 0.015'f32), (0.19, 0.015), (0.21, 0), (0.25, 0), (0.27, 0.055),
    (0.41, 0.16), (0.45, 0.30), (0.44, 0.35), (0.41, 0.355), (0.39, 0.28),
    (0.33, 0.15), (0.18, 0.065), (0, 0.065)
  ])
  let pitcher = latheSmooth([
    (0'f32, 0.014'f32), (0.16, 0.014), (0.18, 0), (0.21, 0), (0.22, 0.06),
    (0.33, 0.24), (0.31, 0.46), (0.18, 0.64), (0.16, 0.77), (0.19, 0.83),
    (0.185, 0.855), (0.155, 0.855), (0.135, 0.74), (0.15, 0.61), (0.26, 0.43),
    (0.27, 0.23), (0.18, 0.075), (0, 0.075)
  ])
  let windowPane = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * 1.15'f32, (v - 0.5'f32) * 1.55'f32, 0))
  let fillCard = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint(0, (u - 0.5'f32) * 2.4'f32, (v - 0.5'f32) * 2.6'f32))

  let plaster = enamel(vec3(0.42, 0.39, 0.35), metal = 0, roughness = 0.94)
  let darkFrame = enamel(vec3(0.08, 0.075, 0.07), metal = 0.15, roughness = 0.72)
  let daylight = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(13.5, 12.8, 11.6))
  let skyFill = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(1.5, 1.85, 2.35))

  assembly result.art, root():
    # Flagstone tabletop / courtyard floor
    part "slab", blockMesh(vec3(5.6, 0.14, 4.8)), wetFlagstone(), moveBy(0, -0.07, -0.3)
    # Architectural plaster backdrop wall framing the window opening (no 7cm air gap behind emitter)
    part "wallLeft", blockMesh(vec3(2.4, 3.6, 0.16)), plaster, moveBy(-2.55, 1.75, -2.44)
    part "wallRight", blockMesh(vec3(2.8, 3.6, 0.16)), plaster, moveBy(2.45, 1.75, -2.44)
    part "wallSill", blockMesh(vec3(2.6, 0.72, 0.16)), plaster, moveBy(-0.15, 0.34, -2.44)
    part "wallHeader", blockMesh(vec3(2.6, 1.35, 0.16)), plaster, moveBy(-0.15, 2.95, -2.44)
    part "leftWall", blockMesh(vec3(0.12, 3.6, 5.4)), plaster, moveBy(-2.6, 1.75, 0.0)
    # Props on the stone
    part "bronzeBowl", bowl, weatheredBronze(), moveBy(0.56, 0, -0.18)
    part "terracotta", pitcher, porousClay(), moveBy(-0.62, 0, -0.52)
    # Twin-pane tall studio window recessed cleanly into the wall opening
    group "window", moveBy(-0.15, 1.48, -2.50):
      part "paneLeft", windowPane, daylight, moveBy(-0.64, 0, 0)
      part "paneRight", windowPane, daylight, moveBy(0.64, 0, 0)
      part "mullionV", blockMesh(vec3(0.12, 1.65, 0.12)), darkFrame, moveBy(0, 0, 0.05)
      part "mullionH", blockMesh(vec3(2.55, 0.10, 0.12)), darkFrame, moveBy(0, 0.12, 0.05)
      part "sillLedge", blockMesh(vec3(2.58, 0.06, 0.22)), darkFrame, moveBy(0, -0.78, 0.06)
    # Cool sky side fill so shadow side reads cleanly
    part "skyFill", fillCard, skyFill, moveBy(2.75, 1.55, 0.65)

when isMainModule:
  film(proc(t: Tick): Exposure = wetstone(t))
