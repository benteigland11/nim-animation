import std/strutils
import ../../src/sculpt/[api, room_dsl]

# 1. Compile-time validated `architecturalRoom` macro across all 3 ceiling topologies
architecturalRoom testVaultHall:
  style = baroqueMuseumStyle()
  size = (7.8.m, 9.6.m, 4.9.m)
  ceiling = ckGroinVault
  vaultBays = 2
  chandelier = true
  floor = fkInlaidMarble
  tileSize = 0.62.m
  wall left: frenchArchWindows(count = 2, drapes = true, streetBackdrop = true)
  wall back: walnutBoiserie(mirror = true, mezzanine = true, sconces = true)
  wall right: fireplaceMantel(sconces = true)
  wall rear: enclosedPlaster()

architecturalRoom testCofferedSalon:
  size = (6.8.m, 7.6.m, 4.2.m)
  ceiling = ckCoffered
  chandelier = false
  floor = fkWarmWalnut
  wall left: frenchArchWindows(count = 1, drapes = true, streetBackdrop = false)
  wall back: walnutBoiserie(mirror = true, sconces = false)
  wall right: enclosedPlaster()
  wall rear: enclosedPlaster()

architecturalRoom testDomeRotunda:
  size = (7.2.m, 7.2.m, 4.8.m)
  ceiling = ckRibbedDome
  chandelier = true
  wall left: enclosedPlaster()
  wall back: enclosedPlaster()
  wall right: enclosedPlaster()
  wall rear: enclosedPlaster()

var art: Sculpture
let rootM = root().child("dsl_test", moveBy(0, 0, 0))
art.testVaultHall(rootM.child("hall", moveBy(0, 0, 0)))
art.testCofferedSalon(rootM.child("salon", moveBy(12, 0, 0)))
art.testDomeRotunda(rootM.child("rotunda", moveBy(-12, 0, 0)))

# 2. Lived-in dressing combinators & practical wall sconce
art.dressCafeTable(rootM.child("table", moveBy(0, 0, 0.5)), baroqueMuseumStyle(), seed = 42'u32, chairs = 2, hasFlowers = true)
art.dressSalonAlcove(rootM.child("alcove", moveBy(-2.0, 0, -2.0)), baroqueMuseumStyle(), rodinVerdigrisBronze(), seed = 99'u32)

# Verify every single generated mesh passes full topological & normal validation!
for p in art.pieces: p.mesh.validate()
doAssert art.pieces.len > 650

# 3. Verify all 4 cinemaLook presets emit physically valid directional sunlight & optics
for mood in CinemaLookKind:
  let cl = cinemaLookClimate(mood, wsLeft)
  doAssert cl.film == fmAgXPunchy
  doAssert cl.spectral
  doAssert cl.contactRange > 0.3'f32
  doAssert cl.bounces >= 4
  doAssert abs(length(cl.sunDir) - 1.0'f32) < 1e-4'f32

# 4. Progressive-disclosure escape hatches: RoomOverrides, BuiltRoom anchors & roomSunShaftVolume
block testRoomOverridesAndAnchors:
  let spec = testVaultHallSpec()
  let offsetSite = root().child("offset_hall", moveBy(5.0'f32, 0.0'f32, -3.0'f32))
  let anchors = roomAnchors(spec, offsetSite)

  # Verify windowSides, wall mounts, chandelier/hearth anchors, keepOuts & practicalLights
  doAssert anchors.windowSides == {wsLeft}
  let leftPt = anchors.walls[wsLeft].worldPoint(localPoint(0, 0, 0)).rawVec3
  let rightPt = anchors.walls[wsRight].worldPoint(localPoint(0, 0, 0)).rawVec3
  let backPt = anchors.walls[wsBack].worldPoint(localPoint(0, 0, 0)).rawVec3
  let rearPt = anchors.walls[wsRear].worldPoint(localPoint(0, 0, 0)).rawVec3
  doAssert abs(leftPt[0] - (5.0'f32 - spec.width * 0.5'f32)) < 1e-4'f32
  doAssert abs(rightPt[0] - (5.0'f32 + spec.width * 0.5'f32)) < 1e-4'f32
  doAssert abs(backPt[2] - (-3.0'f32 - spec.depth * 0.5'f32)) < 1e-4'f32
  doAssert abs(rearPt[2] - (-3.0'f32 + spec.depth * 0.5'f32)) < 1e-4'f32
  doAssert anchors.chandelierAnchor[1] > 2.5'f32 and anchors.chandelierAnchor[1] < spec.height
  doAssert abs(anchors.chandelierAnchor[0] - 5.0'f32) < 1e-4'f32
  doAssert anchors.hearthAnchor[0] > 5.0'f32 + spec.width * 0.5'f32 - 0.5'f32
  doAssert abs(anchors.hearthAnchor[1] - 0.32'f32) < 1e-3'f32
  # 3 mezzanine columns on wsBack + 1 fireplace hearth on wsRight
  doAssert anchors.keepOuts.len == 4
  for ko in anchors.keepOuts:
    doAssert ko.radius > 0.2'f32
  # 1 chandelier + 1 hearth + 2 sconces on wsBack + 2 sconces on wsRight = 6 practical lights
  doAssert anchors.practicalLights.len == 6
  for pl in anchors.practicalLights:
    doAssert pl.radius > 0'f32 and pl.power[0] > 0'f32

  # Custom palette + custom WallBuilder escape hatch via RoomOverrides
  let customPlaster = enamel(vec3(0.22, 0.34, 0.44), metal = 0.0'f32, roughness = 0.78'f32)
  var ov = RoomOverrides(palette: defaultRoomPalette(), hasPalette: true)
  ov.palette.plaster = customPlaster
  var customWallCalled = false
  ov.wallBuilders[wsRear] = proc(a: var Sculpture, wallSite: Mount, s: RoomSpec, p: RoomPalette) =
    customWallCalled = true
    a.put(wallSite, "custom_rear_mural", blockMesh(vec3(s.width, s.height, 0.24'f32)),
          p.velvet, moveBy(0'f32, s.height * 0.5'f32, -0.12'f32))
    a.put(wallSite, "custom_brass_bar", blockMesh(vec3(2.2'f32, 0.08'f32, 0.06'f32)),
          p.brass, moveBy(0'f32, 1.4'f32, 0.03'f32))

  var customArt: Sculpture
  let built = customArt.testVaultHall(offsetSite, ov)
  doAssert customWallCalled
  doAssert built.windowSides == anchors.windowSides
  doAssert built.keepOuts.len == anchors.keepOuts.len
  doAssert built.practicalLights.len == anchors.practicalLights.len

  var sawCustomMural = false
  var sawDefaultRearWall = false
  var sawOverriddenPlaster = false
  for p in customArt.pieces:
    p.mesh.validate()
    let id = string(p.id)
    if id.endsWith("/wall_wsRear/custom_rear_mural"):
      sawCustomMural = true
    if id.endsWith("/wall_wsRear/wall_body"):
      sawDefaultRearWall = true
    if id.endsWith("/wall_wsBack/plaster_core"):
      if abs(p.finish.base[0] - 0.22'f32) < 1e-4'f32 and abs(p.finish.base[2] - 0.44'f32) < 1e-4'f32:
        sawOverriddenPlaster = true
  doAssert sawCustomMural, "Expected custom WallBuilder geometry on wsRear"
  doAssert not sawDefaultRearWall, "Custom WallBuilder should replace default wsRear wall_body"
  doAssert sawOverriddenPlaster, "Expected custom RoomPalette plaster on wsBack"

  # Calibrated interior sun-shaft HeterogeneousVolume helper
  let shaftVol = roomSunShaftVolume(spec, density = 0.04'f32, anisotropy = 0.68'f32)
  doAssert shaftVol.name == "testVaultHall_sun_shafts"
  doAssert abs(shaftVol.majorant - 0.04'f32) < 1e-6'f32
  doAssert abs(shaftVol.anisotropy - 0.68'f32) < 1e-6'f32
  doAssert shaftVol.low[0] < shaftVol.high[0] and shaftVol.low[1] < shaftVol.high[1] and shaftVol.low[2] < shaftVol.high[2]
  doAssert abs(evalDensity(shaftVol, vec3(0, 1.5, 0), Tick(0)) - 0.04'f32) < 1e-6'f32
  var rng = 12345'u32
  let tr = ratioTransmittance(shaftVol, vec3(-3.0, 1.5, 0.0), vec3(1, 0, 0), 0.0'f32, 6.0'f32, Tick(0), rng)
  doAssert tr > 0.5'f32 and tr < 0.99'f32
  let shiftedVol = roomSunShaftVolume(spec, site = offsetSite)
  doAssert abs((shiftedVol.low[0] + shiftedVol.high[0]) * 0.5'f32 - 5.0'f32) < 1e-4'f32
  doAssert abs((shiftedVol.low[2] + shiftedVol.high[2]) * 0.5'f32 - (-3.0'f32)) < 1e-4'f32

# 5. Compile-time negative checks: dollhouse scale guards, mezzanine headroom & grammar checks!
static:
  doAssert not compiles(block:
    architecturalRoom badDollhouseHeight:
      size = (6.0.m, 6.0.m, 2.5.m)
  )
  doAssert not compiles(block:
    architecturalRoom badCrampedMezzanine:
      size = (7.0.m, 8.0.m, 4.0.m)
      wall back: walnutBoiserie(mezzanine = true)
  )
  doAssert not compiles(block:
    architecturalRoom badDuplicateWall:
      size = (7.0.m, 8.0.m, 4.8.m)
      wall left: enclosedPlaster()
      wall left: frenchArchWindows(count = 2)
  )
  doAssert not compiles(block:
    architecturalRoom badUnknownTreatment:
      size = (7.0.m, 8.0.m, 4.8.m)
      wall back: neonSciFiWall()
  )

echo "PASS room_dsl (architecturalRoom + cinemaLook + lived-in dressing): ", art.pieces.len, " validated pieces"
