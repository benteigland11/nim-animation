## A night sky full of stars, as points on a far dome. Counts follow the real sky:
## each step down in magnitude has about three times as many stars at 1/2.5 the light,
## some 2500 over one horizon by eye, thickest and faintest along the Milky Way.
import std/math
import ./[api, forms, studio, surface]

type StarDome* = object
  classes*: seq[tuple[mesh: Mesh, light: Vec3]]
  radius*: float32

const magnitudes = 7
const tints = [vec3(0.70, 0.80, 1.0), vec3(0.96, 0.97, 1.0), vec3(1.0, 0.82, 0.60)]  ## Hot, sunlike and cool.

func pick(i, k: int; seed: uint32): float32 =
  var h = seed * 0x9E3779B9'u32 + uint32(i) * 0x85EBCA6B'u32 + uint32(k) * 0xC2B2AE35'u32
  h = (h xor (h shr 15)) * 0x2C1B3C6D'u32
  h = (h xor (h shr 12)) * 0x297A2D39'u32
  float32((h xor (h shr 15)) shr 8) / 16777216'f32

func starDome*(count = 2600; seed = 1'u32; size = 0.07'f32; radius = 4000'f32;
               milkyWay = unit(vec3(0.55, 0.45, -0.70))): StarDome =
  ## `size` is the width of a star in degrees. Keep it near one pixel: the lens angle
  ## over the image width. `milkyWay` is the pole of the band, so the band crosses
  ## overhead when it lies near level. Make it once.
  if not (count in 1..40000 and size in 0.002'f32..1'f32 and radius in 100'f32..8900'f32 and length(milkyWay) > 0):
    raise newException(ValueError, "Stars need a count of 1 to 40000, a size of 0.002 to 1 degree and a radius of 100 to 8900 metres")
  let pole = unit(milkyWay)
  result.radius = radius
  var meshes: array[magnitudes * 3, Mesh]
  for m in meshes.mitems: m = Mesh()
  let wide = radius * degToRad(size)
  var total = 0'f32
  for m in 0..<magnitudes: total += pow(3'f32, m.float32)
  var made, tries = 0
  while made < count:
    inc tries
    let up = -0.03'f32 + 1.03'f32 * pick(tries, 1, seed)
    let turn = Turn * pick(tries, 2, seed)
    let flat = sqrt(max(0'f32, 1 - up * up))
    let d = vec3(flat * sin(turn), up, flat * cos(turn))
    # Which magnitude, from the counts.
    var level = 0
    var left = pick(tries, 3, seed) * total
    while level < magnitudes - 1 and left > pow(3'f32, level.float32):
      left -= pow(3'f32, level.float32)
      inc level
    # Faint stars crowd the band, with dark lanes in it.
    let off = dot(d, pole)
    let band = exp(-off * off / 0.022'f32) * (0.55'f32 + 0.9'f32 * fbm3(d * 5'f32, 3, seed + 5))
    let keep = 0.24'f32 + 1.1'f32 * band * smoothstep(1'f32, 5'f32, level.float32) + 0.5'f32 * (1 - smoothstep(0'f32, 3'f32, level.float32))
    if pick(tries, 4, seed) > keep: continue
    inc made
    let warm = pick(tries, 5, seed)
    let mesh = meshes[level * 3 + (if warm < 0.42'f32: 0 elif warm < 0.76'f32: 1 else: 2)]
    let x = unit(cross(vec3(0, 1, 0), d))
    let y = cross(d, x)
    # Bright stars look larger as well as brighter.
    let r = wide * (0.62'f32 + 0.75'f32 * (1 - level.float32 / (magnitudes - 1).float32))
    let first = mesh.vertices.len.int32
    for k in 0..2:
      let a = Turn * (k.float32 / 3 + pick(tries, 6, seed))
      mesh.vertices.add Point[Local](d * radius + (x * cos(a) + y * sin(a)) * r)
      mesh.normals.add Normal[Local](d * -1'f32)
      mesh.uv.add [0'f32, 0'f32]
    mesh.triangles.add [first, first + 2, first + 1]
  for level in 0..<magnitudes:
    for c in 0..2:
      if meshes[level * 3 + c].triangles.len > 0:
        result.classes.add (meshes[level * 3 + c], tints[c] * 4 * pow(2.512'f32, 3'f32 - level.float32))

proc putStars*(art: var Sculpture; stars: StarDome; eye: Point[World]; bright = 1'f32) =
  ## Hangs the stars round the lens. `bright` 0 puts them out, as dawn does.
  if bright <= 0: return
  for i, c in stars.classes:
    art.put(root(), "stars" & $i, c.mesh, enamel(vec3(0, 0, 0), 0, 1, glow = c.light * bright), moveBy(eye.rawVec3[0], eye.rawVec3[1], eye.rawVec3[2]))
