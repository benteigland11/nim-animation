## An unseen room must darken and colour shadow without blocking the sun.
import std/math
import ../../src/sculpt/[compose, livedin]

func luma(c: Vec3): float32 = 0.2126'f32 * c[0] + 0.7152'f32 * c[1] + 0.0722'f32 * c[2]

proc evenSky(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  vec3(0.5, 0.5, 0.5)

proc grey(): Finish = enamel(vec3(0.5, 0.5, 0.5), metal = 0, roughness = 0.9)

proc view(room: bool; gap = 1.2'f32): tuple[sunny, shaded: Vec3] =
  ## A post on a table, lit from the open left side. Read both of its flanks.
  var ex = composeShot(Tick(0), worldPoint(0, 1.0, 2.2), worldPoint(0, 1.0, 0), degrees(16))
  ex.art.put(root(), "post", blockMesh(vec3(0.24, 0.5, 0.24)), grey(), moveBy(0, 1.0, 0) * yaw(radians(float32(PI) / 4)))
  if room:
    ex.art.unseenRoom(root(), "room", vec3(-2, 0, -2), vec3(2, 2.6, 3), open = {left}, sunGap = gap)
  var climate = defaultEnvClimate()
  climate.sunDir = sunFromAngles(-120, 32)
  climate.sunColor = vec3(4, 4, 4)
  climate.bounces = 4
  climate.film = fmAcesLegacy
  climate.grain = 0
  climate.vignette = 0
  climate.bloom = 0
  climate.halation = 0
  ex.light.applyClimate(climate, evenSky)
  let image = ex.art.render(48, 32, ex.light, spp = 96, workers = 8)
  proc mean(x0, x1: int): Vec3 =
    for y in 12 ..< 20:
      for x in x0 ..< x1:
        for k in 0..2: result[k] += image.rgba[y * 48 + x][k] / float32(8 * (x1 - x0))
  (mean(17, 21), mean(27, 31))

let bare = view(false)
let inside = view(true)
echo "open sky  sunny ", bare.sunny.luma, "  shaded ", bare.shaded.luma
echo "in a room sunny ", inside.sunny.luma, "  shaded ", inside.shaded.luma
doAssert inside.sunny.luma > 0.5'f32 * bare.sunny.luma, "The room blocked the sun"
doAssert inside.sunny.luma / inside.shaded.luma > 1.25'f32 * bare.sunny.luma / bare.shaded.luma, "Shadow should deepen"
# The terracotta wall faces the shaded side.
doAssert inside.shaded[0] / inside.shaded[2] > 1.15'f32 * bare.shaded[0] / bare.shaded[2], "Shadow should take the wall's colour"

template refused(body: untyped) =
  var failed = false
  try: body
  except ValueError: failed = true
  doAssert failed
var ex = composeShot(Tick(0), worldPoint(0, 1, 2), worldPoint(0, 1, 0))
refused: ex.art.unseenRoom(root(), "a", vec3(1, 0, 0), vec3(0, 1, 1))
refused: ex.art.unseenRoom(root(), "b", vec3(0, 0, 0), vec3(2, 2, 2), sunGap = 0.5)
refused: ex.art.skyPane("c", vec3(0, 1, 0), vec3(0, 1, 0), 1, vec3(1, 1, 1))
ex.art.skyPane("d", vec3(0, 1, 0), vec3(-1, 0.1, 1), 1.5, vec3(1, 1, 1))
ex.art.put(root(), "cup", blockMesh(vec3(0.08, 0.08, 0.08)), agedGlaze())
ex.art.put(root(), "cup2", blockMesh(vec3(0.08, 0.08, 0.08)), inkGlaze(), moveBy(0.2, 0, 0))
echo "lived-in room: shadow deepens, takes colour and keeps the sun"
