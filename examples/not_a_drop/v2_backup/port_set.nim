## Rain-wet container port at golden dawn — restrained weathered maritime palette,
## corrugated ISO container stacks, broken damp concrete quay (no mirror tiles),
## bollards, harbor seawall, and distant STS gantry cranes filling the horizon.
import std/math
import sculpt/compose
import sculpt/spatial_grammar
import sculpt/asset_craft

type
  PortMaterials* = object
    wetConcrete*: Finish
    dampPatch*: Finish
    oilSheen*: Finish
    fadedStripe*: Finish
    slateContainer*: Finish
    rustContainer*: Finish
    navyContainer*: Finish
    oliveContainer*: Finish
    steelDark*: Finish
    galvSteel*: Finish
    craneOxide*: Finish

proc initPortMaterials*(): PortMaterials =
  # Restrained, weathered industrial maritime palette (linear srgb <= 0.45, no toy colors)
  result.wetConcrete = enamel(srgb(0.16, 0.17, 0.18), metal = 0.04'f32, roughness = 0.36'f32, coat = 0.35'f32)
  result.dampPatch = enamel(srgb(0.11, 0.12, 0.13), metal = 0.05'f32, roughness = 0.16'f32, coat = 0.65'f32)
  result.oilSheen = enamel(srgb(0.13, 0.14, 0.15), metal = 0.06'f32, roughness = 0.24'f32, coat = 0.50'f32)
  result.fadedStripe = enamel(srgb(0.56, 0.44, 0.16), metal = 0.02'f32, roughness = 0.68'f32)
  result.slateContainer = enamel(srgb(0.24, 0.27, 0.30), metal = 0.24'f32, roughness = 0.64'f32)
  result.rustContainer = enamel(srgb(0.32, 0.17, 0.13), metal = 0.20'f32, roughness = 0.72'f32)
  result.navyContainer = enamel(srgb(0.13, 0.19, 0.27), metal = 0.24'f32, roughness = 0.62'f32)
  result.oliveContainer = enamel(srgb(0.22, 0.25, 0.20), metal = 0.22'f32, roughness = 0.68'f32)
  result.steelDark = castIron()
  result.galvSteel = enamel(srgb(0.36, 0.38, 0.40), metal = 0.72'f32, roughness = 0.46'f32)
  result.craneOxide = enamel(srgb(0.40, 0.19, 0.14), metal = 0.26'f32, roughness = 0.60'f32)

proc putBox(ex: var Exposure, name: string, pos, sz: Vec3, mat: Finish, rotY = 0.0'f32) =
  let b = makeBox(vec3(0, 0, 0), sz)
  let m = beveledBoxMesh(b, bevel = min(0.015'f32, min(sz[0], min(sz[1], sz[2])) * 0.08'f32))
  let pose = moveBy(pos[0], pos[1], pos[2]) * yawDeg(rotY)
  ex.art.put(root().child(name, pose), "box", m, mat)

proc emitCorrugatedContainer(ex: var Exposure, name: string, pos: Vec3, rotY: float32,
                             mat, frameMat: Finish) =
  const
    cw = 2.44'f32
    ch = 2.56'f32
    cl = 6.04'f32
  let base = moveBy(pos[0], pos[1], pos[2]) * yawDeg(rotY)
  let bodyM = beveledBoxMesh(makeBox(vec3(0, 0, 0), vec3(cw - 0.08'f32, ch - 0.08'f32, cl - 0.08'f32)), bevel = 0.012'f32)
  ex.art.put(root().child(name & "_b", base), "body", bodyM, mat)
  # Structural steel end-frames & top/bottom rails so containers read as real ISO boxes, not flat cubes
  let railM = beveledBoxMesh(makeBox(vec3(0, 0, 0), vec3(0.11'f32, 0.11'f32, cl)), bevel = 0.008'f32)
  for sx in [-1.0'f32, 1.0'f32]:
    for sy in [-1.0'f32, 1.0'f32]:
      ex.art.put(root().child(name & "_r" & $sx & $sy, base * moveBy(sx * (cw * 0.48'f32), sy * (ch * 0.48'f32), 0)),
                 "rail", railM, frameMat)
  # Corrugation ribs along both long sides (every 0.65m)
  let ribM = beveledBoxMesh(makeBox(vec3(0, 0, 0), vec3(cw + 0.02'f32, ch - 0.24'f32, 0.14'f32)), bevel = 0.008'f32)
  for k in -4 .. 4:
    ex.art.put(root().child(name & "_rib" & $k, base * moveBy(0, 0, float32(k) * 0.64'f32)),
               "rib", ribM, mat)

proc emitContainerStack(ex: var Exposure, prefix: string, x, z: float32, tiers: int,
                        rotY: float32, mats: array[4, Finish], frameMat: Finish, seed: int) =
  const ch = 2.59'f32
  for tier in 0 ..< tiers:
    let y = ch * 0.5'f32 + float32(tier) * ch
    let mat = mats[(seed + tier) mod mats.len]
    let jitter = float32(((seed * 17 + tier * 31) mod 7) - 3) * 0.05'f32
    emitCorrugatedContainer(ex, prefix & "_t" & $tier, vec3(x + jitter, y, z), rotY, mat, frameMat)

proc emitPortSet*(ex: var Exposure, mats: PortMaterials) =
  # Subtle faded quay lane markings
  putBox(ex, "quay_stripe_L", vec3(-3.3, 0.003, 1.0), vec3(0.12, 0.006, 40.0), mats.fadedStripe)
  putBox(ex, "quay_stripe_R", vec3(3.6, 0.003, 1.0), vec3(0.12, 0.006, 40.0), mats.fadedStripe)

  # Broken, irregular damp patches (varied roughness, NO flat mirror rectangles!)
  let dampSpots = [
    (vec3(-0.8, 0.004, 4.2), vec3(2.2, 0.003, 1.6), 24.0'f32, true),
    (vec3(1.1, 0.004, 2.1), vec3(1.8, 0.003, 2.6), -18.0'f32, false),
    (vec3(-1.8, 0.004, -1.6), vec3(2.4, 0.003, 1.9), 11.0'f32, true),
    (vec3(0.6, 0.004, -3.8), vec3(2.9, 0.003, 2.2), -9.0'f32, false),
    (vec3(2.1, 0.004, 6.2), vec3(1.9, 0.003, 2.1), 32.0'f32, true),
    (vec3(-0.4, 0.004, 0.2), vec3(1.5, 0.003, 1.3), -27.0'f32, false),
  ]
  for i, p in dampSpots:
    putBox(ex, "damp_" & $i, p[0], p[1], if p[3]: mats.dampPatch else: mats.oilSheen, p[2])

  # Flanking corrugated shipping container stacks — wide quay lane (-8.2 .. +7.6) for unobstructed side-on & opposite-side cameras!
  let cMats = [mats.slateContainer, mats.rustContainer, mats.navyContainer, mats.oliveContainer]
  # Left canyon wall (far enough back that x = -5.8 side-on camera is 100% clear)
  emitContainerStack(ex, "cL0", -8.8, -11.0, 3, 2.0, cMats, mats.steelDark, 0)
  emitContainerStack(ex, "cL1", -8.6, -4.0, 2, -1.5, cMats, mats.steelDark, 1)
  emitContainerStack(ex, "cL2", -8.9, 3.5, 2, 1.5, cMats, mats.steelDark, 2)
  emitContainerStack(ex, "cL3", -8.7, 10.5, 3, -1.0, cMats, mats.steelDark, 3)
  emitContainerStack(ex, "cLback", -12.0, -7.5, 4, 0.5, cMats, mats.steelDark, 2)

  # Right canyon wall (angled slightly with dawn sun-shaft gaps, filling the right side of every shot!)
  emitContainerStack(ex, "cR0", 7.8, -12.0, 3, -1.5, cMats, mats.steelDark, 3)
  emitContainerStack(ex, "cR1", 7.6, -4.8, 2, 1.0, cMats, mats.steelDark, 0)
  emitContainerStack(ex, "cR2", 7.9, 2.6, 3, -1.0, cMats, mats.steelDark, 1)
  emitContainerStack(ex, "cR3", 7.7, 10.2, 2, 2.0, cMats, mats.steelDark, 2)
  emitContainerStack(ex, "cRback", 11.2, -1.2, 4, -0.5, cMats, mats.steelDark, 0)

  # Background horizon stacks (fills depth behind every camera angle)
  emitContainerStack(ex, "cFar0", -3.2, -17.5, 3, 88.0, cMats, mats.steelDark, 1)
  emitContainerStack(ex, "cFar1", 3.8, -18.2, 2, 91.0, cMats, mats.steelDark, 2)
  emitContainerStack(ex, "cFar2", 10.5, -17.0, 3, 87.0, cMats, mats.steelDark, 0)

  # Low quay steel bollards along left edge (far from center sightlines)
  let bollardMesh = cylinderMesh(0.15'f32, 0.54'f32, 16)
  for i, bz in [-7.5'f32, -1.5'f32, 4.5'f32, 10.5'f32]:
    ex.art.put(root().child("bollard_" & $i, moveBy(-3.8, 0.27, bz)), "post", bollardMesh, mats.fadedStripe)

  # Two distant STS Gantry Cranes (muted oxidized red-brown) framing the port horizon
  for k, cx in [(-4.5'f32), (8.5'f32)]:
    let cz = -24.0'f32 - float32(k) * 5.0'f32
    putBox(ex, "crane" & $k & "_L", vec3(cx - 5.5, 9.5, cz), vec3(1.0, 19.0, 1.0), mats.craneOxide)
    putBox(ex, "crane" & $k & "_R", vec3(cx + 5.5, 9.5, cz), vec3(1.0, 19.0, 1.0), mats.craneOxide)
    putBox(ex, "crane" & $k & "_boom", vec3(cx, 16.8, cz), vec3(26.0, 1.2, 1.2), mats.craneOxide)
    putBox(ex, "crane" & $k & "_cross", vec3(cx, 11.8, cz), vec3(12.0, 0.75, 0.85), mats.craneOxide)
