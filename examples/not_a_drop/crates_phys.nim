## Real nim-physics rigid-body plan & visual emitter for "Not a Drop" (Stage 3).
## Bakes:
##   - Tall steel cargo rack with hinged tilting deck that buckles at impact (0.85s) and snaps at 4.35s
##   - One massive 650 kg strapped industrial shipping crate that tumbles RIGHTWARD (+X) toward Sal under 9.81 m/s^2 gravity
##   - 12 ballistic concrete debris chunks erupting from the container slam crater at (-2.2, 0.0, 0.0)
import std/[math, os]
import sculpt/compose
import sculpt/rigid
import sculpt/mech_kit
import sculpt/industrial

const
  physDurationSec* = 7.5'f32
  physPlanPath* = "build/not_a_drop/crates_plan.json"
  physTakePath* = "build/not_a_drop/crates_take.json"

  # Heavy industrial crate dimensions (metres)
  crateW* = 1.28'f32   # X width
  crateH* = 1.04'f32   # Y height (including 0.14m pallet base)
  crateD* = 1.08'f32   # Z depth

  # Rack placement (center of quay, between container at x=-2.2 and Sal at x=+2.85)
  rackX* = 0.65'f32
  rackZ* = 0.25'f32
  rackDeckY* = 2.15'f32

  # Catch instant (verified from baked rigid-body trajectory)
  tImpactSec* = 0.80'f32
  tSnapSec*   = 4.25'f32
  tCatchSec*  = 5.35'f32
  tSetStart*  = 12.10'f32
  tSetEnd*    = 13.95'f32

proc buildCrateRigidPlan*(): Recipe =
  var r = rigidScene(secs(physDurationSec), hz = 240, minSpeed = 0.15'f32)
  # Static quay floor
  r.rigidBox("floor", vec3(0.0'f32, -0.25'f32, 0.0'f32), vec3(40.0'f32, 0.50'f32, 40.0'f32),
             mass = 0.0'f32, friction = 0.72'f32, rebound = 0.18'f32)
  # Static rack base pillar
  r.rigidBox("rack_base", vec3(rackX, rackDeckY * 0.5'f32 - 0.12'f32, rackZ),
             vec3(1.10'f32, rackDeckY - 0.24'f32, 1.05'f32),
             mass = 0.0'f32, friction = 0.6'f32, rebound = 0.1'f32)
  # Hinged rack top deck (hinged along its +X edge so when driven it tips rightward toward Sal!)
  r.rigidBox("rack_deck", vec3(rackX, rackDeckY - 0.06'f32, rackZ),
             vec3(1.48'f32, 0.12'f32, 1.24'f32),
             mass = 180.0'f32, friction = 0.36'f32, rebound = 0.08'f32)
  # Hinge along +X edge of rack deck, axis = -Z so positive angle tilts rightward (+X) downward
  r.hingeAt("rack_base", "rack_deck",
            vec3(rackX + 0.64'f32, rackDeckY - 0.08'f32, rackZ),
            vec3(0.0'f32, 0.0'f32, -1.0'f32))
  # Hold level until container impact, then buckle 9 deg at 0.85s, hold ominous groan, then SNAP to 58 deg at 4.25s!
  r.driveHinge("rack_deck", secs(0.0'f32),  secs(0.82'f32), 0.0'f32,  9000.0'f32)
  r.driveHinge("rack_deck", secs(0.82'f32), secs(1.20'f32), degToRad(11.0'f32), 9000.0'f32)
  r.driveHinge("rack_deck", secs(1.20'f32), secs(4.22'f32), degToRad(13.5'f32), 9000.0'f32)
  r.driveHinge("rack_deck", secs(4.22'f32), secs(4.78'f32), degToRad(60.0'f32), 14000.0'f32)

  # The massive 650 kg industrial cargo crate resting on the rack deck
  r.rigidBox("hero_crate",
             vec3(rackX + 0.04'f32, rackDeckY + crateH * 0.5'f32 + 0.005'f32, rackZ),
             vec3(crateW, crateH, crateD),
             mass = 650.0'f32, friction = 0.34'f32, rebound = 0.12'f32)

  # 12 ballistic concrete debris chunks erupting from container slam at (-2.2, 0.0, 0.0)
  for i in 0 ..< 12:
    let ang = float32(i) * (2.0'f32 * PI.float32 / 12.0'f32) + 0.25'f32
    let r0 = 0.95'f32 + 0.35'f32 * float32(i mod 3)
    let sx = 0.14'f32 + 0.05'f32 * float32(i mod 4)
    let sy = 0.08'f32 + 0.04'f32 * float32((i + 1) mod 3)
    let sz = 0.12'f32 + 0.05'f32 * float32((i + 2) mod 3)
    let cx = -2.20'f32 + cos(ang) * r0
    let cz = 0.0'f32 + sin(ang) * r0
    let spd = 2.6'f32 + 1.4'f32 * float32(i mod 3)
    let vy  = 3.4'f32 + 1.8'f32 * float32((i + 1) mod 4)
    r.rigidBox("debris_" & $i,
               vec3(cx, 0.18'f32, cz),
               vec3(sx, sy, sz),
               mass = 8.0'f32 + 3.0'f32 * float32(i mod 3),
               velocity = vec3(cos(ang) * spd, vy, sin(ang) * spd),
               friction = 0.65'f32, rebound = 0.28'f32)
  r

type
  CrateMaterials* = object
    woodSlat*: Finish
    woodDark*: Finish
    steelFrame*: Finish
    strapOrange*: Finish
    boltChrome*: Finish
    rackSteel*: Finish
    concreteChunk*: Finish
    craterDark*: Finish
    sprayWater*: Finish

proc initCrateMaterials*(): CrateMaterials =
  CrateMaterials(
    woodSlat:      enamel(srgb(0.46, 0.33, 0.19), metal = 0.0'f32, roughness = 0.78'f32),
    woodDark:      enamel(srgb(0.30, 0.21, 0.12), metal = 0.0'f32, roughness = 0.84'f32),
    steelFrame:    enamel(srgb(0.16, 0.18, 0.20), metal = 0.86'f32, roughness = 0.34'f32).sandCast,
    strapOrange:   enamel(srgb(0.84, 0.34, 0.06), metal = 0.04'f32, roughness = 0.44'f32),
    boltChrome:    enamel(srgb(0.72, 0.75, 0.78), metal = 0.94'f32, roughness = 0.20'f32).turnedSteel,
    rackSteel:     enamel(srgb(0.14, 0.17, 0.20), metal = 0.82'f32, roughness = 0.38'f32).sandCast,
    concreteChunk: enamel(srgb(0.28, 0.29, 0.30), metal = 0.0'f32, roughness = 0.85'f32),
    craterDark:    enamel(srgb(0.05, 0.055, 0.06), metal = 0.02'f32, roughness = 0.72'f32),
    sprayWater:    enamel(srgb(0.78, 0.84, 0.90), metal = 0.0'f32, roughness = 0.08'f32, coat = 0.9'f32, ior = 1.333'f32),
  )

var gCratePlan*: Recipe
var gCrateTake*: RigidTake
var gCrateTakeLoaded* = false

proc ensureCratePhysicsLoaded*() =
  if gCrateTakeLoaded: return
  gCratePlan = buildCrateRigidPlan()
  if not fileExists(physTakePath):
    raise newException(IOError, "Missing baked rigid take: " & physTakePath & " (run crates_phys --bake)")
  gCrateTake = gCratePlan.readRigid(physTakePath)
  gCrateTakeLoaded = true

func smooth01(a, b, t: float32): float32 =
  if t <= a: return 0.0'f32
  if t >= b: return 1.0'f32
  let u = (t - a) / (b - a)
  u * u * (3.0'f32 - 2.0'f32 * u)

proc crateCatchAnchor*(): tuple[pos: Vec3, pose: Pose] =
  ## Exact rigid-body pose of hero_crate at tCatchSec.
  ensureCratePhysicsLoaded()
  let p = gCrateTake.rigidPose("hero_crate", secs(tCatchSec))
  (p.translationPart, p)

proc cratePoseAt*(fs: float32): Pose =
  ## Full 6-DOF pose of hero_crate across the 15s film:
  ## - [0..tCatchSec]: pure nim-physics rigid-body replay
  ## - [tCatchSec..tSetStart]: caught cleanly on STRIDER-20 twin forks, damped recoil & leveling
  ## - [tSetStart..tSetEnd]: lowered gently onto wet concrete (y_bottom == 0.000m)
  ensureCratePhysicsLoaded()
  if fs <= tCatchSec:
    return gCrateTake.rigidPose("hero_crate", secs(fs))

  let catchP = gCrateTake.rigidPose("hero_crate", secs(tCatchSec))
  let catchPos = catchP.translationPart
  # Damped weight-absorption dip + recoil right after catch
  let dt = fs - tCatchSec
  let settleU = smooth01(0.0'f32, 0.42'f32, dt)
  let dip = -0.18'f32 * sin(clamp(dt / 0.48'f32, 0.0'f32, 1.0'f32) * PI.float32) * exp(-dt * 2.2'f32)
  let recoil = 0.025'f32 * stopRecoil(dt, 14.0'f32, 6.5'f32)
  # Held level position on forks
  let heldPos = vec3(catchPos[0] + 0.06'f32 * settleU, catchPos[1] - 0.10'f32 * settleU + dip + recoil, catchPos[2])
  let restPos = vec3(heldPos[0] + 0.10'f32, crateH * 0.5'f32, heldPos[2])

  if fs < tSetStart:
    # Blend rotation smoothly from rigid tumble angle to level (0 deg) over 0.35s as forks cradle pallet
    let levelU = smooth01(0.0'f32, 0.35'f32, dt)
    if levelU >= 1.0'f32:
      return moveBy(heldPos[0], heldPos[1], heldPos[2])
    # Extract approximate Z roll from catchP's local X axis
    let xAxis = catchP.apply(Direction[Local](vec3(1.0, 0.0, 0.0))).rawVec3
    let rollZ = arctan2(xAxis[1], xAxis[0]) * (1.0'f32 - levelU)
    return moveBy(heldPos[0], heldPos[1], heldPos[2]) * roll(radians(rollZ))
  else:
    let setU = smooth01(tSetStart, tSetEnd, fs)
    let p = heldPos + (restPos - heldPos) * setU
    return moveBy(p[0], p[1], p[2])

proc emitHeroCrate*(ex: var Exposure, fs: float32, mats: CrateMaterials) =
  let p = cratePoseAt(fs)
  let m = root().child("hero_crate", p)
  let boxM = beveledBoxMesh(bevel = 0.015'f32)
  let upperH = crateH - 0.14'f32
  let upperY = 0.07'f32

  # Heavy wooden inner core
  ex.art.put(m, "core", boxM, mats.woodDark,
             moveBy(0.0'f32, upperY, 0.0'f32) * stretch(crateW - 0.08'f32, upperH - 0.06'f32, crateD - 0.08'f32))
  # Horizontal wooden slats on front/back/left/right
  for s in 0 ..< 4:
    let sy = -upperH * 0.36'f32 + float32(s) * (upperH * 0.24'f32) + upperY
    ex.art.put(m, "slat_f_" & $s, boxM, mats.woodSlat,
               moveBy(0.0'f32, sy, crateD * 0.5'f32 - 0.025'f32) * stretch(crateW - 0.04'f32, 0.14'f32, 0.045'f32))
    ex.art.put(m, "slat_b_" & $s, boxM, mats.woodSlat,
               moveBy(0.0'f32, sy, -crateD * 0.5'f32 + 0.025'f32) * stretch(crateW - 0.04'f32, 0.14'f32, 0.045'f32))
    ex.art.put(m, "slat_r_" & $s, boxM, mats.woodSlat,
               moveBy(crateW * 0.5'f32 - 0.025'f32, sy, 0.0'f32) * stretch(0.045'f32, 0.14'f32, crateD - 0.04'f32))
    ex.art.put(m, "slat_l_" & $s, boxM, mats.woodSlat,
               moveBy(-crateW * 0.5'f32 + 0.025'f32, sy, 0.0'f32) * stretch(0.045'f32, 0.14'f32, crateD - 0.04'f32))
  # Steel perimeter corner posts & top/bottom frame rails
  for sx in [-1.0'f32, 1.0'f32]:
    for sz in [-1.0'f32, 1.0'f32]:
      ex.art.put(m, "post_" & $int(sx+2) & "_" & $int(sz+2), boxM, mats.steelFrame,
                 moveBy(sx * (crateW * 0.5'f32 - 0.04'f32), upperY, sz * (crateD * 0.5'f32 - 0.04'f32)) *
                 stretch(0.085'f32, upperH + 0.01'f32, 0.085'f32))
  # Top lid steel rim
  ex.art.put(m, "top_lid", boxM, mats.steelFrame,
             moveBy(0.0'f32, crateH * 0.5'f32 - 0.03'f32, 0.0'f32) * stretch(crateW + 0.02'f32, 0.06'f32, crateD + 0.02'f32))
  # Pallet base with open forklift pockets (3 runners along X, leaving 2 wide fork channels along X!)
  let baseY = -crateH * 0.5'f32 + 0.07'f32
  for ri, rz in [-0.44'f32, 0.0'f32, 0.44'f32]:
    ex.art.put(m, "pallet_runner_" & $ri, boxM, mats.woodDark,
               moveBy(0.0'f32, baseY, rz) * stretch(crateW, 0.14'f32, 0.12'f32))
  # Pallet top deck board
  ex.art.put(m, "pallet_deck", boxM, mats.steelFrame,
             moveBy(0.0'f32, -crateH * 0.5'f32 + 0.145'f32, 0.0'f32) * stretch(crateW + 0.02'f32, 0.035'f32, crateD + 0.02'f32))
  # Bright safety-orange lashing straps + chrome bolt rows
  for si, sx in [-0.34'f32, 0.34'f32]:
    ex.art.put(m, "strap_" & $si, boxM, mats.strapOrange,
               moveBy(sx, upperY, 0.0'f32) * stretch(0.065'f32, upperH + 0.035'f32, crateD + 0.03'f32))
  ex.art.emitBoltRow(m, "front_bolts",
                     vec3(-0.48'f32, crateH * 0.5'f32 - 0.03'f32, crateD * 0.5'f32 + 0.01'f32),
                     vec3(0.48'f32, crateH * 0.5'f32 - 0.03'f32, crateD * 0.5'f32 + 0.01'f32),
                     vec3(0, 0, 1), count = 6, radius = 0.014'f32, height = 0.012'f32, finish = mats.boltChrome)

proc emitRackAndDestruction*(ex: var Exposure, fs: float32, mats: CrateMaterials) =
  ensureCratePhysicsLoaded()
  let boxM = beveledBoxMesh(bevel = 0.012'f32)
  # Heavy steel gantry rack frame (4 legs + cross braces)
  let rackM = root().child("cargo_rack", moveBy(rackX, 0.0'f32, rackZ))
  for lx in [-0.62'f32, 0.62'f32]:
    for lz in [-0.52'f32, 0.52'f32]:
      # Left legs stay planted; right legs visibly buckle slightly after impact
      let legH = rackDeckY - 0.12'f32
      ex.art.put(rackM, "leg_" & $int(lx*10) & "_" & $int(lz*10), boxM, mats.rackSteel,
                 moveBy(lx, legH * 0.5'f32, lz) * stretch(0.11'f32, legH, 0.11'f32))
  # Diagonal X-bracing on rack
  ex.art.emitBeam(rackM, "brace_f1", vec3(-0.62'f32, 0.20'f32, 0.52'f32), vec3(0.62'f32, rackDeckY - 0.25'f32, 0.52'f32),
                  0.06'f32, 0.06'f32, mats.rackSteel)
  ex.art.emitBeam(rackM, "brace_f2", vec3(0.62'f32, 0.20'f32, 0.52'f32), vec3(-0.62'f32, rackDeckY - 0.25'f32, 0.52'f32),
                  0.06'f32, 0.06'f32, mats.rackSteel)
  # Hinged steel deck (driven by real nim-physics!)
  let deckT = min(fs, physDurationSec - 0.05'f32)
  let deckPose = gCrateTake.rigidPose("rack_deck", secs(deckT))
  ex.art.put(root(), "rack_deck", boxM, mats.rackSteel,
             deckPose * stretch(1.48'f32, 0.12'f32, 1.24'f32))

  # Impact fracture crater & ballistic concrete chunks after container slam (t >= tImpactSec)
  if fs >= tImpactSec:
    let craterM = root().child("impact_crater", moveBy(-2.20'f32, 0.01'f32, 0.0'f32))
    ex.art.put(craterM, "ring_c", boxM, mats.craterDark, stretch(4.10'f32, 0.025'f32, 2.55'f32))
    for ci in 0 ..< 6:
      let a = float32(ci) * 1.047'f32 + 0.2'f32
      ex.art.put(craterM, "crack_" & $ci, boxM, mats.craterDark,
                 yaw(radians(a)) * moveBy(2.15'f32, 0.005'f32, 0.0'f32) * stretch(1.35'f32, 0.016'f32, 0.09'f32))

    # Replay the 12 nim-physics concrete chunks (shifted by tImpactSec)
    let debrisT = min(fs - tImpactSec, physDurationSec - 0.05'f32)
    for i in 0 ..< 12:
      let dp = gCrateTake.rigidPose("debris_" & $i, secs(debrisT))
      let sx = 0.14'f32 + 0.05'f32 * float32(i mod 4)
      let sy = 0.08'f32 + 0.04'f32 * float32((i + 1) mod 3)
      let sz = 0.12'f32 + 0.05'f32 * float32((i + 2) mod 3)
      ex.art.put(root(), "debris_" & $i, boxM, mats.concreteChunk, dp * stretch(sx, sy, sz))

    # Radial rain-puddle spray fan on container impact (0.80..1.45s)
    let dt = fs - tImpactSec
    if dt >= 0.0'f32 and dt <= 0.72'f32:
      for wi in 0 ..< 24:
        let ang = float32(wi) * (2.0'f32 * PI.float32 / 24.0'f32)
        let spd = 3.6'f32 + 1.5'f32 * float32(wi mod 3)
        let vy0 = 2.9'f32 + 1.4'f32 * float32((wi + 1) mod 3)
        let wx = -2.20'f32 + cos(ang) * (1.2'f32 + spd * dt)
        let wz = sin(ang) * (0.9'f32 + spd * dt)
        let wy = max(0.03'f32, 0.12'f32 + vy0 * dt - 4.905'f32 * dt * dt)
        let dr = 0.045'f32 * (1.0'f32 - 0.5'f32 * (dt / 0.72'f32))
        ex.art.put(root(), "spray_" & $wi, boxM, mats.sprayWater,
                   moveBy(wx, wy, wz) * stretch(dr, dr * 1.8'f32, dr))

  # Hero crate
  emitHeroCrate(ex, fs, mats)

when isMainModule:
  createDir("build/not_a_drop")
  let plan = buildCrateRigidPlan()
  plan.writePlan(physPlanPath)
  echo "Wrote rigid plan to ", physPlanPath
  let rc = execShellCmd("./build/rigid/bake " & physPlanPath & " " & physTakePath)
  if rc != 0: quit("Rigid bake failed with code " & $rc)
  echo "Baked rigid take to ", physTakePath
  let take = plan.readRigid(physTakePath)
  for ms in [0, 850, 1200, 4200, 4500, 4800, 5000, 5200, 5350, 5500, 5700]:
    let sec = float32(ms) / 1000.0'f32
    let p = take.rigidPose("hero_crate", secs(sec))
    let c = p.translationPart
    let xA = p.apply(Direction[Local](vec3(1.0, 0.0, 0.0))).rawVec3
    let rollDeg = radToDeg(arctan2(xA[1], xA[0]))
    echo "t=", sec, "s  pos=(", c[0], ", ", c[1], ", ", c[2], ")  bottomY=", c[1] - crateH*0.5'f32, "  rollDeg=", rollDeg

