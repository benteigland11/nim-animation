## A salt flat that runs to the horizon, dry or under a few millimetres of water,
## with mountains far off and, if you want it, a wall of dunes standing on its edge.
##
## Measurements this follows:
## - Salt crusts break into plates 1 to 2 metres wide with ridges a few centimetres
##   high (Lasser et al., Phys. Rev. X 13, 011025, 2023).
## - Water on the Salar de Uyuni was 1.8 cm deep and flat to within half a
##   millimetre in a light wind (De Biasio et al., Commun. Earth Environ., 2025).
##   So shallow water gets no ripples here. It is a mirror.
## - Light that enters water is partly turned back at the surface from below, so
##   salt under water is about 60 percent as bright as when it is only damp.
import std/math
import ./[api, dunes, forms, palette, studio, surface]
export dunes

const
  saltReach = 8800'f32     ## Metres from the middle to the end of the ground.

dualSurface saltSurface:
  # param0 water level in metres over the mean crust, param1 plate width,
  # param2 dust and dirt.
  let grazed = pixelSpan / max(facing, 0.015)
  let crisp = 1.0 - ease(0.006, 0.05, pixelSpan)
  let shaped = 1.0 - ease(0.10, 0.85, grazed)
  let bendX = 0.17 * noise(0.9 * worldX, 4.0, 0.9 * worldZ) + 0.05 * noise(4.3 * worldX, 4.0, 4.3 * worldZ)
  let bendZ = 0.17 * noise(0.9 * worldX, 9.0, 0.9 * worldZ) + 0.05 * noise(4.3 * worldX, 9.0, 4.3 * worldZ)
  let rim = plates((worldX + bendX) / param1, (worldZ + bendZ) / param1, 0.5) * param1
  let small = plates((worldX + bendX) / param1 * 3.7, (worldZ + bendZ) / param1 * 3.7, 5.5) * param1 / 3.7
  # Ridges are proud in places and worn away in others.
  let proud = ease(-0.45, 0.55, noise(0.23 * worldX, 2.0, 0.23 * worldZ) + 0.45 * noise(1.7 * worldX, 6.0, 1.7 * worldZ))
  let broken = 0.75 + 0.35 * noise(13.0 * worldX, 1.0, 13.0 * worldZ)
  let across = rim / (0.030 + 0.030 * proud)
  let ridge = (0.008 + 0.024 * proud) * broken * exp(-(across * across))
  let thin = small / 0.012
  let vein = 0.0035 * exp(-(thin * thin))
  let basin = 0.010 * noise(0.031 * worldX, 7.0, 0.031 * worldZ) + 0.005 * noise(0.17 * worldX, 7.0, 0.17 * worldZ)
  let lumps = 0.0022 * noise(9.0 * worldX, 3.0, 9.0 * worldZ)
  let grain = crisp * (0.0007 * noise(71.0 * worldX, 3.0, 71.0 * worldZ) + 0.0004 * noise(173.0 * worldX, 3.0, 173.0 * worldZ))
  let bed = basin + shaped * (ridge + vein + lumps + grain)
  # Water finds one level. Crust shows wherever it stands above that.
  relief = max(bed, param0)
  let deep = param0 - bed
  let under = ease(-0.0010, 0.0014 + 0.004 * (1.0 - shaped), deep)
  let damp = ease(-0.013, 0.0, deep)
  let far = 1.0 - shaped
  let stain = ease(0.05, 0.75, noise(0.09 * worldX, 11.0, 0.09 * worldZ) + 0.4 * noise(0.5 * worldX, 12.0, 0.5 * worldZ))
  let silt = param2 * (0.45 + 0.55 * stain) * (0.35 + 0.65 * exp(-(rim / 0.16)))
  let glint = 1.0 + crisp * (1.0 - under) * 0.10 * noise(97.0 * worldX, 5.0, 97.0 * worldZ)
  let plateTone = 1.0 + 0.05 * noise(0.8 * worldX, 21.0, 0.8 * worldZ) - 0.03 * far
  let white = glint * plateTone * (1.0 - 0.17 * damp) * (1.0 - 0.38 * under)
  red = clamp(red * white * (1.0 - 0.42 * silt) * (1.0 - 0.05 * under), 0.01, 0.86)
  green = clamp(green * white * (1.0 - 0.52 * silt), 0.01, 0.86)
  blue = clamp(blue * white * (1.0 - 0.68 * silt) * (1.0 - 0.01 * under), 0.01, 0.86)
  roughness = clamp(0.88 - 0.30 * damp * (1.0 - under), 0.3, 1.0)
  coat = under * (1.0 - 0.10 * far * proud)
  coatRoughness = 0.025

func saltCrust*(water = 0.004'f32; plate = 1.6'f32; dirt = 0.12'f32; tone = vec3(0.79, 0.785, 0.765)): Finish =
  ## Salt in ridged plates. `water` is its level in metres over the mean crust:
  ## -0.03 is bone dry, 0 leaves pools between dry patches, 0.012 drowns all but the
  ## ridges and 0.04 is an unbroken mirror. For flat ground in world metres.
  if not (water in -1'f32..1'f32 and plate in 0.2'f32..20'f32 and dirt in 0'f32..1'f32):
    raise newException(ValueError, "Salt needs water in -1..1 metres, plates 0.2 to 20 metres wide and dirt in 0..1")
  enamel(tone, 0, 0.88).withSurface(saltSurface, [water, plate, dirt, 0'f32])

type
  SaltFlat* = object
    ground*, range*, dunes*: Mesh
    wallAt*: float32

func rangeHeight(turn: float32; seed: uint32): float32 =
  ## Bare hills along the skyline, in metres, with gaps between them.
  let p = vec3(cos(turn), 0.3, sin(turn))
  let mass = smoothstep(-0.22'f32, 0.55'f32, fbm3(p * 2.3'f32, 3, seed))
  mass * (120 + 210 * (0.5'f32 + 0.5'f32 * fbm3(p * 13, 4, seed + 2)))

proc saltFlat*(seed = 1'u32; wallAt = 0'f32; wallHeight = 305'f32; mountains = true): SaltFlat =
  ## Flat ground to the horizon. With `wallAt` over zero a wall of dunes stands
  ## that many metres down -Z.
  if not (wallAt >= 0 and wallAt < 7000):
    raise newException(ValueError, "A dune wall stands between 0 and 7000 metres away")
  result.wallAt = wallAt
  result.ground = patch(96, 40, proc(u, v: float32): Point[Local] =
    let far = 0.5'f32 * pow(saltReach / 0.5'f32, v)
    localPoint(far * sin(Turn * u), 0, far * cos(Turn * u)), true)
  # Close the middle.
  let hub = result.ground.vertices.len.int32
  result.ground.vertices.add localPoint(0, 0, 0)
  result.ground.normals.add Normal[Local](vec3(0, 1, 0))
  result.ground.uv.add [0'f32, 0'f32]
  for i in 0'i32..<96'i32: result.ground.triangles.add [hub, i, (i + 1) mod 96]
  if mountains:
    result.range = patch(1400, 14, proc(u, v: float32): Point[Local] =
      let turn = Turn * u
      let top = rangeHeight(turn, seed)
      let gully = fbm3(vec3(cos(turn) * 60, v * 1.5'f32, sin(turn) * 60), 3, seed + 5)
      let far = 6900'f32 + 1500 * v + 150 * gully * sin(float32(PI) * v)
      localPoint(far * sin(turn), top * pow(v, 1.25'f32) * (1 + 0.16'f32 * gully * (1 - v)) - 1.5'f32, far * cos(turn)), true)
  if wallAt > 0: result.dunes = duneWall(wallHeight, seed = seed)

proc putSaltFlat*(art: var Sculpture; site: Mount; flat: SaltFlat; crust = saltCrust(); sand = duneSand()) =
  ## Pieces are named `salt/...`.
  let here = site.child("salt", moveBy(0, 0, 0))
  art.put(here, "ground", flat.ground, crust)
  if flat.range != nil: art.put(here, "range", flat.range, enamel(vec3(0.21, 0.165, 0.13), 0, 0.95))
  if flat.dunes != nil:
    art.put(here.child("wall", moveBy(0, 0, -flat.wallAt) * yaw(radians(float32(PI)))), "dunes", flat.dunes, sand)
