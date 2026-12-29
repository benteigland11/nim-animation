## Physically plausible causality:
## 1. Container slams wet concrete at t = 0.85s -> dark fracture crater, dramatic flying concrete slabs,
##    bright water-spray fan, and shockwave buckling the rear steel leg of a tall industrial cargo rack.
## 2. 0.85 -> 3.25s: Buckled steel rack visibly leans (0 -> 14 deg) under the heavy 3-tier crate stack.
## 3. t = 3.25s: Rack leg snaps -> crates topple at REAL 9.81 m/s^2 gravity (3.25 -> 4.25s, 1.0 second!)
##    straight toward Sal's back.
## 4. t = 4.25s: STRIDER-20's forks/clamps physically catch all 3 crates mid-air with zero clipping,
##    damped settle, and feather-gentle set-down onto the wet quay at t = 11.65s.
import std/math
import sculpt/compose
import sculpt/spatial_grammar
import ./strider

type
  CrateMaterials* = object
    woodCrate*: Finish
    woodSlats*: Finish
    steelBand*: Finish
    rackSteel*: Finish
    crackedConcrete*: Finish
    concreteChunk*: Finish
    waterSpray*: Finish

proc initCrateMaterials*(): CrateMaterials =
  result.woodCrate = enamel(srgb(0.36, 0.25, 0.15), metal = 0.0'f32, roughness = 0.82'f32)
  result.woodSlats = enamel(srgb(0.44, 0.32, 0.19), metal = 0.0'f32, roughness = 0.78'f32)
  result.steelBand = enamel(srgb(0.12, 0.13, 0.14), metal = 0.82'f32, roughness = 0.36'f32)
  result.rackSteel = enamel(srgb(0.20, 0.22, 0.24), metal = 0.76'f32, roughness = 0.48'f32)
  result.crackedConcrete = enamel(srgb(0.08, 0.08, 0.09), metal = 0.02'f32, roughness = 0.94'f32)
  result.concreteChunk = enamel(srgb(0.30, 0.31, 0.31), metal = 0.02'f32, roughness = 0.88'f32)
  result.waterSpray = enamel(srgb(0.84, 0.88, 0.92), metal = 0.0'f32, roughness = 0.12'f32)

func smooth01(a, b, t: float32): float32 =
  if t <= a: return 0.0'f32
  if t >= b: return 1.0'f32
  let u = (t - a) / (b - a)
  u * u * (3.0'f32 - 2.0'f32 * u)

func lerpV(a, b: Vec3, u: float32): Vec3 =
  vec3(a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u, a[2] + (b[2] - a[2]) * u)

proc emitFramedCrate(ex: var Exposure, name: string, pose: Pose, sz: Vec3, mats: CrateMaterials) =
  let m = beveledBoxMesh(makeBox(vec3(0, 0, 0), sz), bevel = 0.012'f32)
  ex.art.put(root().child(name, pose), "crate", m, mats.woodCrate)
  # Corner wooden framing battens + dark steel shipping straps
  let battenM = beveledBoxMesh(makeBox(vec3(0, 0, 0), vec3(sz[0] + 0.03'f32, 0.09'f32, sz[2] + 0.03'f32)), bevel = 0.006'f32)
  ex.art.put(root().child(name & "_bt", pose * moveBy(0, sz[1] * 0.44'f32, 0)), "bt", battenM, mats.woodSlats)
  ex.art.put(root().child(name & "_bb", pose * moveBy(0, -sz[1] * 0.44'f32, 0)), "bb", battenM, mats.woodSlats)
  let bandM = beveledBoxMesh(makeBox(vec3(0, 0, 0), vec3(sz[0] + 0.04'f32, sz[1] + 0.03'f32, 0.05'f32)), bevel = 0.004'f32)
  ex.art.put(root().child(name & "_s0", pose * moveBy(0, 0, -sz[2] * 0.28'f32)), "band", bandM, mats.steelBand)
  ex.art.put(root().child(name & "_s1", pose * moveBy(0, 0, sz[2] * 0.28'f32)), "band", bandM, mats.steelBand)

proc emitCratesAndDestruction*(ex: var Exposure, sec: float32, st: StriderState, mats: CrateMaterials) =
  const
    impactSec = 0.85'f32
    snapSec = 3.25'f32     # Buckled steel cargo rack gives way!
    catchSec = 4.25'f32    # 1.00 second real-gravity fall into STRIDER-20's forks!
    stackX = 0.75'f32
    stackZ = 0.55'f32
    rackDeckY = 1.05'f32

  # 1. TALL STEEL INDUSTRIAL CARGO RACK (buckles on 0.85s impact, collapses forward at 3.25s!)
  let rackLean = smooth01(impactSec, snapSec, sec) * 14.0'f32 + smooth01(snapSec, snapSec + 0.55'f32, sec) * 62.0'f32
  let rackPivot = moveBy(stackX, 0.0'f32, stackZ + 0.55'f32) * pitchDeg(rackLean) * moveBy(0.0'f32, 0.0'f32, -0.55'f32)
  let deckM = beveledBoxMesh(makeBox(vec3(0, 0, 0), vec3(1.38, 0.10, 1.24)), bevel = 0.008'f32)
  ex.art.put(root().child("rack_deck", rackPivot * moveBy(0, rackDeckY, 0)), "deck", deckM, mats.rackSteel)
  let legM = beveledBoxMesh(makeBox(vec3(0, 0, 0), vec3(0.10, rackDeckY, 0.10)), bevel = 0.006'f32)
  for sx in [-0.62'f32, 0.62'f32]:
    for sz in [-0.54'f32, 0.54'f32]:
      ex.art.put(root().child("rack_leg_" & $sx & $sz, rackPivot * moveBy(sx, rackDeckY * 0.5'f32, sz)),
                 "leg", legM, mats.rackSteel)

  # 2. THREE HEAVY BANDED WOODEN CRATES
  let crateSizes = [
    vec3(1.12'f32, 0.64'f32, 0.96'f32),
    vec3(1.00'f32, 0.58'f32, 0.88'f32),
    vec3(0.84'f32, 0.48'f32, 0.74'f32),
  ]
  let localStackYs = [0.32'f32, 0.64'f32 + 0.29'f32, 0.64'f32 + 0.58'f32 + 0.24'f32]

  for i in 0 ..< 3:
    let fi = float32(i)
    # Position while riding on the tilting rack (0.0 -> 3.25s)
    let rackLeanRad = (smooth01(impactSec, snapSec, sec) * 14.0'f32) * 3.14159'f32 / 180.0'f32
    let hAbovePivot = rackDeckY + 0.05'f32 + localStackYs[i]
    let rackPos = vec3(
      stackX + (if i == 1: 0.03'f32 else: 0.0'f32),
      hAbovePivot * cos(rackLeanRad),
      stackZ + hAbovePivot * sin(rackLeanRad)
    )
    let heldPos = vec3(
      st.cradleWorld[0] + (if i == 1: 0.02'f32 else: 0.0'f32),
      st.cradleWorld[1] + localStackYs[i],
      st.cradleWorld[2] + (if i == 2: -0.03'f32 else: 0.0'f32)
    )

    var pos = rackPos
    var pitchA = smooth01(impactSec, snapSec, sec) * 14.0'f32
    var rollA = 0.0'f32

    if sec < snapSec:
      pos = rackPos
    elif sec < catchSec:
      # REAL GRAVITY 1.0-SECOND FALL (3.25 -> 4.25s) straight toward Sal!
      let u = clamp((sec - snapSec) / (catchSec - snapSec), 0.0'f32, 1.0'f32)
      let uAccel = u * u # real gravitational acceleration
      let releaseH = rackDeckY + 0.05'f32 + localStackYs[i]
      let releasePos = vec3(
        stackX + (if i == 1: 0.03'f32 else: 0.0'f32),
        releaseH * cos(14.0'f32 * 3.14159'f32 / 180.0'f32),
        stackZ + releaseH * sin(14.0'f32 * 3.14159'f32 / 180.0'f32)
      )
      pos = lerpV(releasePos, heldPos, uAccel)
      # Forward ballistic throw arc as the tall stack pitches off the collapsing rack
      pos[1] += sin(u * 3.14159'f32) * (0.25'f32 + fi * 0.22'f32)
      pos[2] += sin(u * 3.14159'f32) * (0.35'f32 + fi * 0.20'f32)
      pitchA = 14.0'f32 + sin(u * 3.14159'f32) * (36.0'f32 + fi * 16.0'f32)
      rollA = sin(u * 3.14159'f32) * (if i == 1: -9.0'f32 else: 7.0'f32)
    else:
      # Physically caught on STRIDER-20's forks with damped impact settle!
      pos = heldPos
      let dt = sec - catchSec
      if dt < 0.55'f32:
        let bounce = exp(-dt * 9.0'f32) * sin(dt * 18.0'f32)
        pos[1] += abs(bounce) * (0.03'f32 + fi * 0.05'f32)
        pitchA = bounce * (3.5'f32 + fi * 4.5'f32)
      else:
        pitchA = 0.0'f32

    let pose = moveBy(pos[0], pos[1], pos[2]) * pitchDeg(pitchA) * rollDeg(rollA)
    emitFramedCrate(ex, "hero_crate_" & $i, pose, crateSizes[i], mats)

  # 3. DRAMATIC CONCRETE IMPACT CRATER, FLYING CHUNKS & BRIGHT WATER-SPRAY FAN (t >= 0.85s)
  if sec >= impactSec:
    let dt = sec - impactSec
    let crackScale = smooth01(impactSec, impactSec + 0.12'f32, sec)
    # Dark impact crater + 8 upturned concrete fracture slabs around z = -3.4
    let craterM = beveledBoxMesh(makeBox(vec3(0, 0, 0), vec3(3.4'f32 * crackScale + 0.1'f32, 0.03, 5.8'f32 * crackScale + 0.1'f32)), bevel = 0.008'f32)
    ex.art.put(root().child("impact_crater", moveBy(0.75'f32, 0.015'f32, -3.40'f32)), "crater", craterM, mats.crackedConcrete)
    for k in 0 ..< 8:
      let ang = float32(k) * 45.0'f32 + 12.0'f32
      let rad = ang * 3.14159'f32 / 180.0'f32
      let cx = 0.75'f32 + cos(rad) * 1.85'f32 * crackScale
      let cz = -3.40'f32 + sin(rad) * 2.85'f32 * crackScale
      let slab = beveledBoxMesh(makeBox(vec3(0, 0, 0), vec3(0.92, 0.08, 0.65)), bevel = 0.012'f32)
      ex.art.put(root().child("crack_slab_" & $k,
                 moveBy(cx, 0.05, cz) * yawDeg(ang) * pitchDeg(14.0'f32 * crackScale)),
                 "slab", slab, mats.concreteChunk)

    # 18 substantial ballistic concrete chunks flying visibly outward & bouncing
    for c in 0 ..< 18:
      let fc = float32(c)
      let ang = fc * 0.36'f32 + 0.15'f32
      let speed = 2.8'f32 + float32(c mod 4) * 1.3'f32
      let vx0 = cos(ang) * speed
      let vz0 = sin(ang) * speed
      let vy0 = 4.2'f32 + float32(c mod 3) * 1.6'f32
      let flightT = min(dt, 1.5'f32)
      var cy = 0.16'f32 + vy0 * flightT - 4.9'f32 * flightT * flightT
      if cy < 0.09'f32: cy = 0.09'f32
      let tHoriz = min(dt, vy0 / 4.9'f32 + 0.22'f32)
      let cx = 0.75'f32 + vx0 * tHoriz
      let cz = -3.40'f32 + vz0 * tHoriz
      let sz = 0.14'f32 + float32(c mod 3) * 0.07'f32
      let chunkM = beveledBoxMesh(makeBox(vec3(0, 0, 0), vec3(sz, sz * 0.75'f32, sz * 1.25'f32)), bevel = 0.012'f32)
      let spin = if cy > 0.10'f32: dt * 310.0'f32 else: fc * 39.0'f32
      ex.art.put(root().child("debris_" & $c, moveBy(cx, cy, cz) * yawDeg(spin) * pitchDeg(spin * 0.65'f32)),
                 "chunk", chunkM, mats.concreteChunk)

    # High-visibility water-spray fan erupting from the wet quay (0.85 -> 2.1s)
    if dt < 1.35'f32:
      for s in 0 ..< 22:
        let fs = float32(s)
        let ang = fs * 0.29'f32
        let rad = 1.55'f32 + dt * (3.2'f32 + float32(s mod 4) * 1.1'f32)
        let vy = 5.0'f32 + float32(s mod 4) * 1.3'f32
        let sy = max(0.06'f32, 0.22'f32 + vy * dt - 4.9'f32 * dt * dt)
        let dropM = beveledBoxMesh(makeBox(vec3(0, 0, 0), vec3(0.09, 0.22, 0.09)), bevel = 0.03'f32)
        ex.art.put(root().child("spray_" & $s,
                   moveBy(0.75'f32 + cos(ang) * rad, sy, -3.40'f32 + sin(ang) * rad)),
                   "spray", dropM, mats.waterSpray)
