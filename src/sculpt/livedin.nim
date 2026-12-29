## Put a studio object in a real, used place.
##
## A path-traced object still looks like a video game when light reaches it
## evenly from every side and every surface is new. Two things fix most of that:
##
## - `unseenRoom` surrounds the set with walls the camera never sees. They darken
##   the fill, colour it and leave real shadow in the corners. `skyPane` is a
##   window with no sun in it. Glossy surfaces reflect its bars.
## - Outdoors, `neighbours` puts buildings, poles and ground around a yard.
## - Worn materials change roughness where hands go, collect stains at rims and
##   break up regular patterns.
##
## Use at least four bounces with a room. Light has further to travel.
import std/math
import ./[api, forms, surface, cinema]

type
  RoomSide* = enum
    ceiling, floor, left, right, front, rear
  RoomPaint* = array[RoomSide, Vec3]  ## Linear diffuse colour for each side.

const kitchenPaint*: RoomPaint = [
  vec3(0.52, 0.49, 0.43), vec3(0.16, 0.085, 0.045), vec3(0.52, 0.49, 0.43),
  vec3(0.30, 0.17, 0.11), vec3(0.34, 0.33, 0.30), vec3(0.20, 0.19, 0.17)]
  ## Cream walls, a dark wood floor and one terracotta side.

proc unseenRoom*(art: var Sculpture; site: Mount; name: string; low, high: Vec3;
                 paint = kitchenPaint; open: set[RoomSide] = {}; sunGap = 0'f32) =
  ## Six bouncing sides around `low`..`high`, in the mount's space. Leave out the
  ## sides your set already has and the one the sun enters through. `sunGap`
  ## stops the ceiling short of an open left or right side, so high sun gets in.
  for k in 0..2:
    if not (isFinite(low[k]) and isFinite(high[k]) and high[k] - low[k] > 0.05'f32):
      raise newException(ValueError, "A room needs finite corners with low below high")
  if not (sunGap >= 0 and sunGap < high[0] - low[0]):
    raise newException(ValueError, "sunGap must be smaller than the room's width")
  if sunGap > 0 and ({left, right} * open).card != 1:
    raise newException(ValueError, "sunGap needs exactly one of left or right to be open")
  const thick = 0.04'f32
  let room = site.child(name, moveBy(0, 0, 0))
  let size = high - low
  let mid = (low + high) * 0.5'f32
  for side in RoomSide:
    if side in open: continue
    var at = mid
    var box = size + vec3(thick, thick, thick)
    case side
    of ceiling:
      at[1] = high[1]
      box[1] = thick
      box[0] -= sunGap
      at[0] += (if left in open: 0.5'f32 else: -0.5'f32) * sunGap
    of floor: at[1] = low[1]; box[1] = thick
    of left: at[0] = low[0]; box[0] = thick
    of right: at[0] = high[0]; box[0] = thick
    of front: at[2] = low[2]; box[2] = thick
    of rear: at[2] = high[2]; box[2] = thick
    art.put(room, $side, blockMesh(box), enamel(paint[side], metal = 0, roughness = 0.93),
      moveBy(at[0], at[1], at[2]))

proc skyPane*(art: var Sculpture; name: string; subject, toward: Vec3; distance: float32;
              radiance: Vec3; width = 0.70'f32; height = 0.92'f32;
              frame = vec3(0.52, 0.49, 0.43)) =
  ## A barred window full of sky, facing `subject` from the direction `toward`.
  ## Keep it out of shot and clear of the sun's path.
  let d = unit(toward)
  if not (distance > 0 and isFinite(distance)) or abs(d[1]) > 0.98'f32:
    raise newException(ValueError, "A sky pane needs a positive distance and a sideways direction")
  let at = subject + d * distance
  let site = root().child(name, moveBy(at[0], at[1], at[2]) * yaw(radians(arctan2(d[0], d[2]))))
  let wood = enamel(frame, metal = 0, roughness = 0.95)
  art.lightPanel(site, "pane", metres(width), metres(height), radiance)
  art.put(site, "cross_v", blockMesh(vec3(0.035, height + 0.04'f32, 0.02)), wood, moveBy(0, 0, -0.03))
  art.put(site, "cross_h", blockMesh(vec3(width + 0.04'f32, 0.030, 0.02)), wood, moveBy(0, height * 0.13'f32, -0.03))

proc fieldStone*(seed = 0'u32): Mesh =
  ## A lumpy, flattened stone about one metre across, resting near y = 0.
  patch(28, 16, proc(u, v: float32): Point[Local] =
    let a = Turn * u
    let b = float32(PI) * (v - 0.5'f32)
    let d = vec3(cos(b) * cos(a), sin(b), cos(b) * sin(a))
    let r = 0.44'f32 + 0.13'f32 * valueNoise3(d * 1.6'f32, seed) + 0.05'f32 * valueNoise3(d * 4.3'f32, seed)
    localPoint(d[0] * r, d[1] * r * 0.72'f32, d[2] * r * 0.85'f32), true)

proc neighbours*(art: var Sculpture; site: Mount; clear: float32; sunDir = vec3(0, 1, 0);
                 floorY = 0'f32; seed = 1'u32) =
  ## Low works buildings, poles and open ground around a yard, beyond `clear`
  ## metres from the mount. Buildings toward a low sun stay short enough to keep
  ## their shadows off the set. Pieces are named `backdrop/...`.
  if not (clear > 1 and isFinite(clear) and isFinite(floorY) and isFinite(sunDir)):
    raise newException(ValueError, "Neighbours need a clear radius over a metre and finite placement")
  let ring = site.child("backdrop", moveBy(0, floorY, 0))
  func pick(i, k: int): float32 =
    let x = sin(i.float32 * 12.9898'f32 + k.float32 * 78.233'f32 + float32(seed mod 997) * 3.7'f32) * 437.5'f32
    x - floor(x)
  let walls = [enamel(vec3(0.105, 0.058, 0.043), 0, 0.92), enamel(vec3(0.20, 0.19, 0.17), 0, 0.88),
               enamel(vec3(0.085, 0.10, 0.102), 0, 0.66), enamel(vec3(0.17, 0.142, 0.105), 0, 0.88)]
  let trim = enamel(vec3(0.12, 0.115, 0.107), 0, 0.85)
  let pane = enamel(vec3(0.014, 0.018, 0.022), 0, 0.09, coat = 1, coatRoughness = 0.04)
  let shutter = enamel(vec3(0.075, 0.082, 0.084), 0.4, 0.55)
  let timber = enamel(vec3(0.075, 0.056, 0.042), 0, 0.9)
  art.put(ring, "ground", blockMesh(vec3(clear * 14, 0.08, clear * 14)),
    enamel(vec3(0.125, 0.115, 0.10), 0, 0.95), moveBy(0, -0.145, 0))
  let flat = vec3(sunDir[0], 0, sunDir[2])
  let level = length(flat)
  const count = 13
  for i in 0..<count:
    let turn = Turn * (i.float32 + 0.55'f32 * pick(i, 0)) / count
    let away = vec3(sin(turn), 0, cos(turn))
    let deep = 7 + 5 * pick(i, 1)
    let gap = clear * (1.15'f32 + 0.75'f32 * pick(i, 2))
    let wide = min(8 + 9 * pick(i, 3), gap * 0.62'f32)
    var tall = 4.2'f32 + 7.5'f32 * pick(i, 4) * pick(i, 5) + 0.10'f32 * (gap - clear)
    if level > 1e-3'f32 and sunDir[1] > 0 and dot(away, flat) / level > 0.55'f32:
      tall = min(tall, max(1.6'f32, 0.8'f32 * (gap - 3) * sunDir[1] / level))
    let block1 = ring.child("block" & $i, yaw(radians(turn)) * moveBy(0, 0, gap + deep * 0.5'f32))
    let front = -deep * 0.5'f32
    art.put(block1, "body", blockMesh(vec3(wide, tall, deep)), walls[int(pick(i, 6) * 3.99'f32)], moveBy(0, tall * 0.5'f32, 0))
    art.put(block1, "plinth", blockMesh(vec3(wide + 0.12'f32, 0.5, deep + 0.12'f32)), trim, moveBy(0, 0.25, 0))
    art.put(block1, "coping", blockMesh(vec3(wide + 0.24'f32, 0.18, deep + 0.24'f32)), trim, moveBy(0, tall + 0.09'f32, 0))
    if tall < 3: continue
    let bays = max(2, int(wide / 2.6'f32))
    let gate = int(pick(i, 7) * bays.float32) mod bays
    for storey in 0..<max(1, int((tall - 0.8'f32) / 3.1'f32)):
      for bay in 0..<bays:
        let x = (bay.float32 + 0.5'f32) * wide / bays.float32 - wide * 0.5'f32
        let y = 1.95'f32 + 3.1'f32 * storey.float32
        let tag = $storey & "_" & $bay
        if storey == 0 and bay == gate:
          art.put(block1, "shutter", blockMesh(vec3(2.0, 2.6, 0.06)), shutter, moveBy(x, 1.3, front - 0.05'f32))
          for r in 0..11:
            art.put(block1, "slat" & $r, blockMesh(vec3(2.0, 0.035, 0.04)), shutter, moveBy(x, 0.12'f32 + 0.21'f32 * r.float32, front - 0.09'f32))
          continue
        art.put(block1, "pane" & tag, blockMesh(vec3(1.15, 1.35, 0.03)), pane, moveBy(x, y, front - 0.01'f32))
        art.put(block1, "sill" & tag, blockMesh(vec3(1.4, 0.09, 0.2)), trim, moveBy(x, y - 0.73'f32, front - 0.08'f32))
        art.put(block1, "head" & tag, blockMesh(vec3(1.4, 0.16, 0.1)), trim, moveBy(x, y + 0.76'f32, front - 0.04'f32))
        art.put(block1, "mullion" & tag, blockMesh(vec3(0.05, 1.35, 0.06)), trim, moveBy(x, y, front - 0.03'f32))
        art.put(block1, "transom" & tag, blockMesh(vec3(1.15, 0.05, 0.06)), trim, moveBy(x, y + 0.2'f32, front - 0.03'f32))
  for i in 0..4:
    let turn = Turn * (i.float32 + 0.2'f32 + 0.4'f32 * pick(i, 20)) / 5
    let far = clear * 1.08'f32
    let pole = ring.child("pole" & $i, moveBy(far * sin(turn), 0, far * cos(turn)) * yaw(radians(turn)))
    art.put(pole, "mast", blockMesh(vec3(0.17, 7.4, 0.17)), timber, moveBy(0, 3.7, 0))
    art.put(pole, "arm", blockMesh(vec3(1.7, 0.10, 0.10)), timber, moveBy(0, 6.9, 0))

func fract01(x: float32): float32 {.inline, raises: [].} = x - floor(x)

# Both glazes expect a cup with its foot at local y = 0 and its rim near 0.076 m,
# like the stoneware in `interior`.

material pub agedGlaze:
  # Cream glaze after years of washing: crazed, tea-stained at the rim, handled.
  stationary
  base:
    albedo = vec3(0.72, 0.67, 0.58)
    roughness = 0.26
    metal = 0.0
    coat = 0.82
    coatRoughness = 0.05
  field:
    let p = local
    let warp = fbm3(p * 46'f32, 3, seed = 13'u32)
    let throwing = sin(p[1] * 1150'f32 + warp * 5.5'f32 + arctan2(p[0], p[2]) * 1.0'f32) * (0.55'f32 + 0.45'f32 * valueNoise3(p * 60'f32, seed = 15'u32))
    let pool = fbm3(p * 30'f32, 3, seed = 59'u32) * 0.5'f32 + 0.5'f32
  surface:
    let speck = voronoi3(p * 300'f32, 0.95'f32, seed = 107'u32)
    let size = 0.10'f32 + 0.34'f32 * fract01(speck.cellId * 37.3'f32)
    let iron = smoothstep(0.83'f32, 0.90'f32, speck.cellId) * (1'f32 - smoothstep(size * 0.45'f32, size, speck.dist))
    let craze = voronoi3(p * 250'f32 + vec3(warp, warp, warp) * 0.8'f32, 0.9'f32, seed = 113'u32)
    let crack = (1'f32 - smoothstep(0.008'f32, 0.028'f32, craze.edgeDist)) * smoothstep(0.35'f32, 0.75'f32, fbm3(p * 55'f32, 2, seed = 117'u32) * 0.5'f32 + 0.5'f32)
    let foot = 1'f32 - smoothstep(0.003'f32, 0.010'f32, p[1] + 0.0022'f32 * warp)
    let rim = smoothstep(0.0705'f32, 0.0760'f32, p[1] + 0.0016'f32 * warp)
    let hands = fbm3(p * 85'f32, 3, seed = 131'u32) * 0.5'f32 + 0.5'f32
    var c = lerp(vec3(0.62, 0.555, 0.455), vec3(0.80, 0.755, 0.665), pool)
    c = lerp(c, vec3(0.50, 0.375, 0.245), max(rim * 0.55'f32, 0.13'f32 * smoothstep(0.55'f32, 0.85'f32, hands)))
    c = lerp(c, vec3(0.38, 0.265, 0.17), foot * 0.85'f32)
    c = lerp(c, vec3(0.34, 0.25, 0.17), crack * 0.36'f32)
    c = lerp(c, vec3(0.085, 0.052, 0.030), iron * 0.85'f32)
    albedo = c
    roughness = lerp(0.24'f32 + 0.12'f32 * hands, 0.86'f32, foot)
    coat = lerp(0.84'f32, 0.03'f32, foot)
    coatRoughness = 0.030'f32 + 0.19'f32 * smoothstep(0.42'f32, 0.80'f32, hands)
  relief(eps = 0.00035'f32):
    0.00008'f32 * throwing + 0.00028'f32 * (pool - 0.5'f32)

material pub inkGlaze:
  # Deep blue that breaks brown where the glaze runs thin.
  stationary
  base:
    albedo = vec3(0.035, 0.055, 0.115)
    roughness = 0.22
    metal = 0.0
    coat = 0.88
    coatRoughness = 0.05
  field:
    let p = local
    let warp = fbm3(p * 44'f32, 3, seed = 171'u32)
    let throwing = sin(p[1] * 1080'f32 + warp * 5'f32 + arctan2(p[0], p[2]))
    let run = fbm3(vec3(p[0] * 52'f32, p[1] * 15'f32, p[2] * 52'f32), 4, seed = 173'u32) * 0.5'f32 + 0.5'f32
  surface:
    let hands = fbm3(p * 80'f32, 3, seed = 175'u32) * 0.5'f32 + 0.5'f32
    let fleck = voronoi3(p * 410'f32, 0.95'f32, seed = 177'u32)
    let bright = smoothstep(0.80'f32, 0.90'f32, fleck.cellId) * (1'f32 - smoothstep(0.10'f32, 0.38'f32, fleck.dist))
    let thin = max(smoothstep(0.0695'f32, 0.0755'f32, p[1] + 0.0035'f32 * warp), 1'f32 - smoothstep(0.004'f32, 0.013'f32, p[1] + 0.004'f32 * warp))
    var c = lerp(vec3(0.016, 0.028, 0.068), vec3(0.060, 0.098, 0.185), run * 0.8'f32 + 0.12'f32 * throwing)
    c = lerp(c, vec3(0.20, 0.27, 0.36), bright * 0.45'f32)
    c = lerp(c, vec3(0.20, 0.115, 0.06), thin * 0.80'f32)
    albedo = c
    roughness = 0.18'f32 + 0.14'f32 * hands + 0.2'f32 * thin
    coatRoughness = 0.03'f32 + 0.17'f32 * smoothstep(0.45'f32, 0.80'f32, hands)
  relief(eps = 0.00035'f32):
    0.00011'f32 * throwing + 0.00022'f32 * (run - 0.5'f32)
