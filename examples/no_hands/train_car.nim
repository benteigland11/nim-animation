## Crafted Night Commuter Train Car Interior, Animated Sliding Doors,
## Rolling Aluminum Can & Deep Tunnel/Station Environment (Pass 2)
import std/math
import sculpt/compose
import sculpt/industrial
import sculpt/mech_kit
import sculpt/vehicle_frame

type
  TrainMaterials* = object
    floorRubber*: Finish
    floorRib*: Finish
    sillSteel*: Finish
    poleSteel*: Finish
    railChrome*: Finish
    wallCream*: Finish
    wallTrim*: Finish
    ceilingPanel*: Finish
    seatFabric*: Finish
    seatBolster*: Finish
    seatBase*: Finish
    heaterLouvre*: Finish
    windowGasket*: Finish
    windowGlass*: Finish
    strapWebbing*: Finish
    strapHandle*: Finish
    doorSteel*: Finish
    doorWarnYellow*: Finish
    lightWarmWhite*: Finish
    lightDoorRed*: Finish
    lightNextCar*: Finish
    routeMapBg*: Finish
    routeLineRed*: Finish
    routeLineBlue*: Finish
    routeLineAmber*: Finish
    tunnelConcrete*: Finish
    tunnelSteel*: Finish
    tunnelLampAmber*: Finish
    stationTile*: Finish
    stationFloor*: Finish
    stationSignLight*: Finish
    canRed*: Finish
    canSilver*: Finish
    canStripe*: Finish

proc initTrainMaterials*(): TrainMaterials =
  TrainMaterials(
    floorRubber:     enamel(srgb(0.11, 0.12, 0.135), metal = 0.04'f32, roughness = 0.52'f32, coat = 0.14'f32),
    floorRib:        enamel(srgb(0.17, 0.18, 0.20),  metal = 0.10'f32, roughness = 0.36'f32),
    sillSteel:       enamel(srgb(0.64, 0.67, 0.70),  metal = 0.90'f32, roughness = 0.24'f32).brushedStock,
    poleSteel:       enamel(srgb(0.84, 0.87, 0.90),  metal = 0.96'f32, roughness = 0.12'f32).turnedSteel,
    railChrome:      enamel(srgb(0.76, 0.79, 0.82),  metal = 0.94'f32, roughness = 0.16'f32).turnedSteel,
    wallCream:       enamel(srgb(0.68, 0.65, 0.58),  metal = 0.06'f32, roughness = 0.38'f32, coat = 0.22'f32),
    wallTrim:        enamel(srgb(0.24, 0.27, 0.31),  metal = 0.78'f32, roughness = 0.28'f32),
    ceilingPanel:    enamel(srgb(0.60, 0.62, 0.65),  metal = 0.10'f32, roughness = 0.42'f32),
    seatFabric:      enamel(srgb(0.11, 0.18, 0.30),  metal = 0.0'f32,  roughness = 0.84'f32),
    seatBolster:     enamel(srgb(0.14, 0.22, 0.36),  metal = 0.0'f32,  roughness = 0.78'f32),
    seatBase:        enamel(srgb(0.22, 0.25, 0.29),  metal = 0.82'f32, roughness = 0.30'f32).brushedStock,
    heaterLouvre:    enamel(srgb(0.46, 0.48, 0.51),  metal = 0.88'f32, roughness = 0.24'f32).turnedSteel,
    windowGasket:    enamel(srgb(0.05, 0.055, 0.06), metal = 0.02'f32, roughness = 0.68'f32),
    windowGlass:     enamel(srgb(0.07, 0.09, 0.12),  metal = 0.18'f32, roughness = 0.08'f32, coat = 0.85'f32),
    strapWebbing:    enamel(srgb(0.09, 0.08, 0.075), metal = 0.0'f32,  roughness = 0.68'f32),
    strapHandle:     enamel(srgb(0.92, 0.85, 0.64),  metal = 0.04'f32, roughness = 0.28'f32, coat = 0.30'f32),
    doorSteel:       enamel(srgb(0.56, 0.59, 0.62),  metal = 0.88'f32, roughness = 0.22'f32).brushedStock,
    doorWarnYellow:  enamel(srgb(0.90, 0.68, 0.08),  metal = 0.04'f32, roughness = 0.34'f32),
    lightWarmWhite:  enamel(vec3(1.0'f32, 1.0'f32, 1.0'f32), metal = 0'f32, roughness = 0.2'f32, glow = vec3(8.2, 7.6, 6.4)),
    lightDoorRed:    enamel(vec3(1.0'f32, 1.0'f32, 1.0'f32), metal = 0'f32, roughness = 0.2'f32, glow = vec3(9.5, 1.1, 0.35)),
    lightNextCar:    enamel(vec3(1.0'f32, 1.0'f32, 1.0'f32), metal = 0'f32, roughness = 0.2'f32, glow = vec3(4.8, 4.2, 3.2)),
    routeMapBg:      enamel(srgb(0.86, 0.85, 0.80),  metal = 0.02'f32, roughness = 0.32'f32, coat = 0.38'f32),
    routeLineRed:    enamel(srgb(0.78, 0.14, 0.12),  metal = 0.02'f32, roughness = 0.34'f32),
    routeLineBlue:   enamel(srgb(0.12, 0.34, 0.72),  metal = 0.02'f32, roughness = 0.34'f32),
    routeLineAmber:  enamel(srgb(0.86, 0.56, 0.08),  metal = 0.02'f32, roughness = 0.34'f32),
    tunnelConcrete:  enamel(srgb(0.08, 0.09, 0.105), metal = 0.0'f32,  roughness = 0.92'f32),
    tunnelSteel:     enamel(srgb(0.14, 0.15, 0.17),  metal = 0.72'f32, roughness = 0.44'f32),
    tunnelLampAmber: enamel(vec3(1.0'f32, 1.0'f32, 1.0'f32), metal = 0'f32, roughness = 0.2'f32, glow = vec3(24.0, 13.0, 3.8)),
    stationTile:     enamel(srgb(0.58, 0.56, 0.50),  metal = 0.04'f32, roughness = 0.34'f32, coat = 0.25'f32),
    stationFloor:    enamel(srgb(0.28, 0.29, 0.31),  metal = 0.02'f32, roughness = 0.72'f32),
    stationSignLight:enamel(vec3(1.0'f32, 1.0'f32, 1.0'f32), metal = 0'f32, roughness = 0.2'f32, glow = vec3(9.5, 11.5, 13.5)),
    canRed:          enamel(srgb(0.76, 0.09, 0.08),  metal = 0.68'f32, roughness = 0.22'f32, coat = 0.40'f32),
    canSilver:       enamel(srgb(0.84, 0.86, 0.88),  metal = 0.95'f32, roughness = 0.16'f32).turnedSteel,
    canStripe:       enamel(srgb(0.94, 0.93, 0.90),  metal = 0.18'f32, roughness = 0.26'f32),
  )

const
  carHalfW* = 1.32'f32
  carH*     = 2.38'f32
  carHalfL* = 5.40'f32
  poleX*    = 0.38'f32   ## Closer to passenger so the reach-and-refuse reads instantly!
  poleZ*    = 0.12'f32
  doorCenterZ* = -1.78'f32
  doorHalfW*   = 0.64'f32

func doorOpenFrac*(t: Tick): float32 =
  ## Sliding commuter doors open cleanly from 14.90s to 16.25s as the payoff button!
  let s = float32(int64(t)) / 48000.0'f32
  let u = clamp((s - 14.90'f32) / 1.35'f32, 0'f32, 1'f32)
  u * u * (3'f32 - 2'f32 * u)

proc emitGrabStrap(ex: var Exposure, name: string, anchor: Vec3,
                   thetaX, thetaZ: float32, lengthM: float32, mats: TrainMaterials) =
  let p = moveBy(anchor[0], anchor[1], anchor[2]) * roll(radians(-thetaX)) * pitch(radians(thetaZ))
  let m = root().child(name, p)
  let boxM = assemblyPlate(bevel = 0.05'f32)
  ex.art.put(m, "clamp", boxM, mats.railChrome, stretch(0.052'f32, 0.056'f32, 0.052'f32))
  let strapLen = lengthM - 0.13'f32
  ex.art.put(m, "strap", boxM, mats.strapWebbing,
             moveBy(0'f32, -strapLen * 0.5'f32 - 0.02'f32, 0'f32) * stretch(0.036'f32, strapLen, 0.012'f32))
  ex.art.put(m, "buckle", boxM, mats.railChrome,
             moveBy(0'f32, -strapLen - 0.025'f32, 0'f32) * stretch(0.048'f32, 0.026'f32, 0.022'f32))
  let hy = -strapLen - 0.04'f32
  ex.art.emitBeam(m, "h_left",  vec3(0'f32, hy, 0'f32), vec3(-0.068'f32, hy - 0.115'f32, 0'f32), 0.022'f32, 0.022'f32, mats.strapHandle)
  ex.art.emitBeam(m, "h_right", vec3(0'f32, hy, 0'f32), vec3( 0.068'f32, hy - 0.115'f32, 0'f32), 0.022'f32, 0.022'f32, mats.strapHandle)
  ex.art.emitBeam(m, "h_grip",  vec3(-0.072'f32, hy - 0.118'f32, 0'f32), vec3(0.072'f32, hy - 0.118'f32, 0'f32), 0.028'f32, 0.028'f32, mats.strapHandle)

proc emitRollingCan(ex: var Exposure, t: Tick, canTrack: FloorRollTrack, mats: TrainMaterials) =
  let rs = canTrack.floorRollAt(t)
  let r = canTrack.radiusM
  let halfL = 0.061'f32
  # Cylinder lies on its side along local X, rolls around local X by rollAngle, oriented by headingRad
  let canPose = moveBy(rs.x, r, rs.z) * yaw(radians(rs.headingRad)) * pitch(radians(rs.rollAngle))
  let cm = root().child("rolling_can", canPose)
  # Metallic red aluminum body
  ex.art.emitBeam(cm, "body", vec3(-halfL, 0'f32, 0'f32), vec3(halfL, 0'f32, 0'f32), r * 2.0'f32, r * 2.0'f32, mats.canRed)
  # Brushed aluminum crimped rims at both ends
  ex.art.emitBeam(cm, "rim_l", vec3(-halfL - 0.008'f32, 0'f32, 0'f32), vec3(-halfL + 0.004'f32, 0'f32, 0'f32), r * 1.82'f32, r * 1.82'f32, mats.canSilver)
  ex.art.emitBeam(cm, "rim_r", vec3( halfL - 0.004'f32, 0'f32, 0'f32), vec3( halfL + 0.008'f32, 0'f32, 0'f32), r * 1.82'f32, r * 1.82'f32, mats.canSilver)
  # High-contrast white label stripe on one side so the rolling rotation is 100% readable!
  let boxM = assemblyPlate(bevel = 0.02'f32)
  ex.art.put(cm, "stripe_a", boxM, mats.canStripe,
             moveBy(0'f32, r * 0.96'f32, 0'f32) * stretch(0.088'f32, 0.006'f32, 0.026'f32))
  ex.art.put(cm, "stripe_b", boxM, mats.canSilver,
             moveBy(0'f32, -r * 0.96'f32, 0'f32) * stretch(0.072'f32, 0.006'f32, 0.018'f32))

proc emitTrainCar*(ex: var Exposure, t: Tick, vm: VehicleMotion,
                   straps: openArray[PendulumTrack],
                   canTrack: FloorRollTrack,
                   mats: TrainMaterials) =
  let boxM = assemblyPlate(bevel = 0.03'f32)
  let carM = root().child("train_car", identity[Local, Local]())
  let dOpen = doorOpenFrac(t)

  # 1. Floor deck, anti-slip tread ribs, vestibule threshold & yellow door-zone warning strip
  ex.art.put(carM, "floor_base", boxM, mats.floorRubber,
             moveBy(0'f32, -0.04'f32, 0'f32) * stretch(carHalfW * 2.0'f32, 0.08'f32, carHalfL * 2.0'f32))
  for rx in [-0.56'f32, -0.32'f32, -0.08'f32, 0.16'f32, 0.40'f32, 0.62'f32]:
    ex.art.put(carM, "rib_" & $int((rx + 1.0'f32)*100), boxM, mats.floorRib,
               moveBy(rx, 0.002'f32, 0'f32) * stretch(0.028'f32, 0.004'f32, carHalfL * 1.96'f32))
  for si, sz in [doorCenterZ, 1.95'f32]:
    ex.art.put(carM, "sill_" & $si, boxM, mats.sillSteel,
               moveBy(0'f32, 0.003'f32, sz) * stretch(carHalfW * 1.98'f32, 0.006'f32, 0.42'f32))
    ex.art.put(carM, "warn_L_" & $si, boxM, mats.doorWarnYellow,
               moveBy(-carHalfW + 0.14'f32, 0.005'f32, sz) * stretch(0.14'f32, 0.004'f32, 1.24'f32))
    ex.art.put(carM, "warn_R_" & $si, boxM, mats.doorWarnYellow,
               moveBy( carHalfW - 0.14'f32, 0.005'f32, sz) * stretch(0.14'f32, 0.004'f32, 1.24'f32))
    ex.art.emitBoltRow(carM, "sill_b_" & $si,
                       vec3(-0.62'f32, 0.007'f32, sz - 0.16'f32), vec3(0.62'f32, 0.007'f32, sz - 0.16'f32),
                       vec3(0, 1, 0), count = 8, radius = 0.008'f32, height = 0.004'f32, finish = mats.railChrome)

  # 2. Ceiling, curved side coves, louvered LED diffuser housings & transit route maps
  ex.art.put(carM, "ceiling_center", boxM, mats.ceilingPanel,
             moveBy(0'f32, carH + 0.04'f32, 0'f32) * stretch(carHalfW * 2.06'f32, 0.08'f32, carHalfL * 2.04'f32))
  for side in [-1.0'f32, 1.0'f32]:
    let sTag = if side < 0: "L" else: "R"
    ex.art.emitCasework(carM, "cove_" & sTag, ckFairing,
                        moveBy(side * 0.98'f32, carH - 0.16'f32, 0'f32) * roll(radians(side * 0.45'f32)),
                        vec3(0.55'f32, 0.18'f32, carHalfL * 1.96'f32), mats.ceilingPanel)
    for li in 0 ..< 4:
      let lz = -3.6'f32 + float32(li) * 2.4'f32
      # Recessed diffuser frame around each overhead lamp for real lighting shape
      ex.art.put(carM, "lamp_fr_" & sTag & "_" & $li, boxM, mats.wallTrim,
                 moveBy(side * 0.56'f32, carH - 0.015'f32, lz) * stretch(0.22'f32, 0.040'f32, 2.08'f32))
      ex.art.put(carM, "lamp_" & sTag & "_" & $li, boxM, mats.lightWarmWhite,
                 moveBy(side * 0.56'f32, carH - 0.032'f32, lz) * stretch(0.14'f32, 0.022'f32, 1.94'f32))
      ex.art.put(carM, "ceil_rib_" & sTag & "_" & $li, boxM, mats.wallTrim,
                 moveBy(0'f32, carH - 0.018'f32, lz - 1.18'f32) * stretch(carHalfW * 1.92'f32, 0.040'f32, 0.065'f32))
    # Transit route-map & service notice signage along upper header cove
    for mi in 0 ..< 3:
      let mz = -2.4'f32 + float32(mi) * 2.2'f32
      let cx = side * (carHalfW - 0.075'f32)
      ex.art.put(carM, "map_fr_" & sTag & "_" & $mi, boxM, mats.wallTrim,
                 moveBy(cx + side * 0.008'f32, 2.06'f32, mz) * roll(radians(side * 0.24'f32)) * stretch(0.022'f32, 0.27'f32, 1.40'f32))
      ex.art.put(carM, "map_" & sTag & "_" & $mi, boxM, mats.routeMapBg,
                 moveBy(cx, 2.06'f32, mz) * roll(radians(side * 0.24'f32)) * stretch(0.015'f32, 0.23'f32, 1.32'f32))
      ex.art.put(carM, "map_r_" & sTag & "_" & $mi, boxM, mats.routeLineRed,
                 moveBy(cx - side * 0.010'f32, 2.09'f32, mz) * roll(radians(side * 0.24'f32)) * stretch(0.010'f32, 0.032'f32, 1.12'f32))
      ex.art.put(carM, "map_b_" & sTag & "_" & $mi, boxM, mats.routeLineBlue,
                 moveBy(cx - side * 0.010'f32, 2.04'f32, mz) * roll(radians(side * 0.24'f32)) * stretch(0.010'f32, 0.024'f32, 1.02'f32))
      ex.art.put(carM, "map_a_" & sTag & "_" & $mi, boxM, mats.routeLineAmber,
                 moveBy(cx - side * 0.010'f32, 1.99'f32, mz) * roll(radians(side * 0.24'f32)) * stretch(0.010'f32, 0.022'f32, 0.88'f32))

  # 3. Side Walls with Real Doorway Opening at z in [doorCenterZ-doorHalfW .. doorCenterZ+doorHalfW],
  #    Animated Sliding Double Doors, Recessed Windows, and Rounded Commuter Benches!
  for side in [-1.0'f32, 1.0'f32]:
    let sTag = if side < 0: "L" else: "R"
    let wx = side * carHalfW
    # Lower wall segments split around the doorway opening on BOTH sides
    for wi, seg in [(-carHalfL, doorCenterZ - doorHalfW), (doorCenterZ + doorHalfW, carHalfL)]:
      let sz = 0.5'f32 * (seg[0] + seg[1])
      let sl = seg[1] - seg[0]
      ex.art.put(carM, "wall_lo_" & sTag & "_" & $wi, boxM, mats.wallCream,
                 moveBy(wx, 0.47'f32, sz) * stretch(0.09'f32, 0.94'f32, sl))
      ex.art.put(carM, "wsill_" & sTag & "_" & $wi, boxM, mats.wallTrim,
                 moveBy(wx - side * 0.03'f32, 0.95'f32, sz) * stretch(0.11'f32, 0.048'f32, sl))
    # Continuous upper header wall + window header rail
    ex.art.put(carM, "wall_hi_" & sTag, boxM, mats.wallCream,
               moveBy(wx, 2.16'f32, 0'f32) * stretch(0.09'f32, 0.46'f32, carHalfL * 2.0'f32))
    ex.art.put(carM, "whead_" & sTag, boxM, mats.wallTrim,
               moveBy(wx - side * 0.03'f32, 1.90'f32, 0'f32) * stretch(0.11'f32, 0.048'f32, carHalfL * 1.98'f32))

    # Doorway frame pillars & overhead door-mechanism track box
    ex.art.put(carM, "door_hdr_" & sTag, boxM, mats.wallTrim,
               moveBy(wx - side * 0.03'f32, 1.97'f32, doorCenterZ) * stretch(0.12'f32, 0.14'f32, doorHalfW * 2.25'f32))
    for di, dz in [doorCenterZ - doorHalfW, doorCenterZ + doorHalfW]:
      ex.art.put(carM, "door_jamb_" & sTag & "_" & $di, boxM, mats.wallTrim,
                 moveBy(wx - side * 0.01'f32, 0.96'f32, dz) * stretch(0.11'f32, 1.92'f32, 0.09'f32))

    # Animated Sliding Double Doors (left side opens onto the station platform at 14.9-16.25s!)
    let slideAmt = if side < 0: dOpen * 0.56'f32 else: 0'f32
    for leaf in [-1.0'f32, 1.0'f32]:
      let lTag = if leaf < 0: "A" else: "B"
      let lz = doorCenterZ + leaf * (doorHalfW * 0.5'f32 + slideAmt)
      let lx = wx + side * 0.025'f32
      ex.art.put(carM, "door_lo_" & sTag & "_" & lTag, boxM, mats.doorSteel,
                 moveBy(lx, 0.52'f32, lz) * stretch(0.055'f32, 1.02'f32, doorHalfW * 0.96'f32))
      ex.art.put(carM, "door_hi_" & sTag & "_" & lTag, boxM, mats.doorSteel,
                 moveBy(lx, 1.84'f32, lz) * stretch(0.055'f32, 0.16'f32, doorHalfW * 0.96'f32))
      ex.art.put(carM, "door_stL_" & sTag & "_" & lTag, boxM, mats.doorSteel,
                 moveBy(lx, 1.40'f32, lz - doorHalfW * 0.42'f32) * stretch(0.055'f32, 0.78'f32, 0.09'f32))
      ex.art.put(carM, "door_stR_" & sTag & "_" & lTag, boxM, mats.doorSteel,
                 moveBy(lx, 1.40'f32, lz + doorHalfW * 0.42'f32) * stretch(0.055'f32, 0.78'f32, 0.09'f32))
      # Dark rubber meeting gasket & yellow stripe decal
      ex.art.put(carM, "door_gask_" & sTag & "_" & lTag, boxM, mats.windowGasket,
                 moveBy(lx, 0.96'f32, lz - leaf * doorHalfW * 0.48'f32) * stretch(0.062'f32, 1.90'f32, 0.036'f32))
      ex.art.put(carM, "door_warn_" & sTag & "_" & lTag, boxM, mats.doorWarnYellow,
                 moveBy(lx - side * 0.03'f32, 0.92'f32, lz) * stretch(0.008'f32, 0.042'f32, doorHalfW * 0.72'f32))

    # Window mullions (skipping doorway opening) + deep rubber gaskets + top transom glass reflection bar
    for mi, mz in [-4.5'f32, -3.15'f32, -0.35'f32, 1.05'f32, 2.50'f32, 3.95'f32]:
      ex.art.put(carM, "mullion_" & sTag & "_" & $mi, boxM, mats.wallCream,
                 moveBy(wx, 1.42'f32, mz) * stretch(0.11'f32, 0.96'f32, 0.22'f32))
      ex.art.put(carM, "gasket_" & sTag & "_" & $mi, boxM, mats.windowGasket,
                 moveBy(wx - side * 0.02'f32, 1.42'f32, mz) * stretch(0.10'f32, 0.92'f32, 0.26'f32))
    # Subtle dark tinted transom bar along top of windows for real glazing depth
    ex.art.put(carM, "transom_" & sTag, boxM, mats.windowGlass,
               moveBy(wx + side * 0.02'f32, 1.80'f32, 1.75'f32) * stretch(0.014'f32, 0.14'f32, 5.8'f32))

    # Longitudinal Commuter Benches with Rounded Bolsters & Clean Brushed Steel End Shields
    for bi, bRange in [(-4.7'f32, -2.55'f32), (-1.02'f32, 1.55'f32), (2.35'f32, 4.7'f32)]:
      let bz = 0.5'f32 * (bRange[0] + bRange[1])
      let bl = bRange[1] - bRange[0]
      let bx = side * 1.02'f32
      ex.art.put(carM, "sbase_" & sTag & "_" & $bi, boxM, mats.seatBase,
                 moveBy(bx + side * 0.04'f32, 0.19'f32, bz) * stretch(0.46'f32, 0.36'f32, bl - 0.04'f32))
      let louvrePose = moveBy(side * 0.78'f32, 0.19'f32, bz) * yaw(radians(if side < 0: PI.float32 * 0.5'f32 else: -PI.float32 * 0.5'f32))
      ex.art.emitLouvreBank(carM, "heater_" & sTag & "_" & $bi, louvrePose,
                            width = bl * 0.76'f32, height = 0.18'f32,
                            slatCount = 6, slatAngleDeg = 25'f32, depth = 0.022'f32, finish = mats.heaterLouvre)
      ex.art.put(carM, "cushion_" & sTag & "_" & $bi, boxM, mats.seatFabric,
                 moveBy(bx, 0.41'f32, bz) * stretch(0.48'f32, 0.095'f32, bl))
      # Rounded front knee bolster & top backrest bolster (breaks up boxy seat silhouette!)
      ex.art.emitBeam(carM, "knee_" & sTag & "_" & $bi,
                      vec3(side * 0.78'f32, 0.41'f32, bRange[0] + 0.02'f32),
                      vec3(side * 0.78'f32, 0.41'f32, bRange[1] - 0.02'f32),
                      0.095'f32, 0.095'f32, mats.seatBolster)
      ex.art.put(carM, "backrest_" & sTag & "_" & $bi, boxM, mats.seatFabric,
                 moveBy(side * 1.21'f32, 0.69'f32, bz) * roll(radians(side * 0.10'f32)) * stretch(0.09'f32, 0.46'f32, bl))
      ex.art.emitBeam(carM, "headbol_" & sTag & "_" & $bi,
                      vec3(side * 1.20'f32, 0.91'f32, bRange[0] + 0.02'f32),
                      vec3(side * 1.20'f32, 0.91'f32, bRange[1] - 0.02'f32),
                      0.088'f32, 0.088'f32, mats.seatBolster)
      for ei, ez in [bRange[0], bRange[1]]:
        ex.art.put(carM, "armdiv_" & sTag & "_" & $bi & "_" & $ei, boxM, mats.sillSteel,
                   moveBy(bx - side * 0.02'f32, 0.56'f32, ez) * stretch(0.48'f32, 0.44'f32, 0.026'f32))
        ex.art.emitPipingRun(carM, "stanch_" & sTag & "_" & $bi & "_" & $ei,
                             @[vec3(side * 0.78'f32, 0.74'f32, ez),
                               vec3(side * 0.78'f32, 1.40'f32, ez),
                               vec3(side * 0.50'f32, 2.04'f32, ez)],
                             radius = 0.017'f32, finish = mats.railChrome)

  # 4. Rear Bulkhead & Vestibule Door + Next-Car Dark Gangway Enclosure
  ex.art.put(carM, "bulk_L", boxM, mats.wallCream,
             moveBy(-0.88'f32, carH * 0.5'f32, -5.20'f32) * stretch(0.92'f32, carH, 0.14'f32))
  ex.art.put(carM, "bulk_R", boxM, mats.wallCream,
             moveBy( 0.88'f32, carH * 0.5'f32, -5.20'f32) * stretch(0.92'f32, carH, 0.14'f32))
  ex.art.put(carM, "bulk_top", boxM, mats.wallTrim,
             moveBy(0'f32, 2.18'f32, -5.20'f32) * stretch(0.92'f32, 0.42'f32, 0.16'f32))
  ex.art.put(carM, "bulk_door_lo", boxM, mats.sillSteel,
             moveBy(0'f32, 0.52'f32, -5.18'f32) * stretch(0.84'f32, 1.04'f32, 0.08'f32))
  ex.art.put(carM, "bulk_door_frameL", boxM, mats.wallTrim,
             moveBy(-0.38'f32, 1.50'f32, -5.18'f32) * stretch(0.10'f32, 0.96'f32, 0.08'f32))
  ex.art.put(carM, "bulk_door_frameR", boxM, mats.wallTrim,
             moveBy( 0.38'f32, 1.50'f32, -5.18'f32) * stretch(0.10'f32, 0.96'f32, 0.08'f32))
  ex.art.put(carM, "door_lamp", boxM, mats.lightDoorRed,
             moveBy(0'f32, 2.08'f32, -5.10'f32) * stretch(0.14'f32, 0.035'f32, 0.03'f32))
  ex.art.put(carM, "next_car_back", boxM, mats.wallTrim,
             moveBy(0'f32, 1.20'f32, -7.80'f32) * stretch(2.60'f32, 2.60'f32, 0.16'f32))
  ex.art.put(carM, "next_car_ceil", boxM, mats.ceilingPanel,
             moveBy(0'f32, 2.38'f32, -6.50'f32) * stretch(2.60'f32, 0.12'f32, 2.60'f32))
  ex.art.put(carM, "next_car_wallL", boxM, mats.tunnelConcrete,
             moveBy(-1.10'f32, 1.20'f32, -6.50'f32) * stretch(0.14'f32, 2.50'f32, 2.60'f32))
  ex.art.put(carM, "next_car_wallR", boxM, mats.tunnelConcrete,
             moveBy( 1.10'f32, 1.20'f32, -6.50'f32) * stretch(0.14'f32, 2.50'f32, 2.60'f32))
  ex.art.put(carM, "next_car_lamp", boxM, mats.lightNextCar,
             moveBy(0'f32, 2.26'f32, -6.60'f32) * stretch(0.24'f32, 0.04'f32, 1.20'f32))
  ex.art.put(carM, "front_bulk", boxM, mats.wallCream,
             moveBy(0'f32, carH * 0.5'f32, 5.20'f32) * stretch(carHalfW * 2.0'f32, carH, 0.14'f32))

  # 5. HERO VERTICAL GRAB POLE at (poleX=0.38, poleZ=0.12) + secondary vestibule poles
  for pi, pp in [(poleX, poleZ), (-0.42'f32, -2.52'f32), (0.42'f32, -2.52'f32)]:
    let pTag = "pole_" & $pi
    ex.art.emitBeam(carM, pTag & "_shaft", vec3(pp[0], 0.02'f32, pp[1]), vec3(pp[0], carH - 0.02'f32, pp[1]),
                    0.044'f32, 0.044'f32, mats.poleSteel)
    ex.art.layeredStack(carM, pTag & "_flange_bot",
                        moveBy(pp[0], 0.0'f32, pp[1]) * pitch(radians(-PI.float32 * 0.5'f32)),
                        radius = 0.080'f32, height = 0.032'f32, boltCount = 6,
                        primaryFinish = mats.wallTrim, metalFinish = mats.poleSteel, boltFinish = mats.railChrome)
    ex.art.layeredStack(carM, pTag & "_flange_top",
                        moveBy(pp[0], carH, pp[1]) * pitch(radians(PI.float32 * 0.5'f32)),
                        radius = 0.074'f32, height = 0.030'f32, boltCount = 6,
                        primaryFinish = mats.wallTrim, metalFinish = mats.poleSteel, boltFinish = mats.railChrome)

  # 6. Overhead Handrail Tubes & 14 Larger Foreground-Readable Pendulum Grab-Straps!
  for side in [-1.0'f32, 1.0'f32]:
    let sTag = if side < 0: "L" else: "R"
    let rx = side * 0.50'f32
    ex.art.emitBeam(carM, "rail_" & sTag, vec3(rx, 2.04'f32, -4.8'f32), vec3(rx, 2.04'f32, 4.6'f32),
                    0.030'f32, 0.030'f32, mats.railChrome)
    for bi in 0 ..< 5:
      let bz = -4.0'f32 + float32(bi) * 2.0'f32
      ex.art.emitBeam(carM, "rail_br_" & sTag & "_" & $bi,
                      vec3(rx, 2.04'f32, bz), vec3(rx, carH, bz), 0.020'f32, 0.020'f32, mats.wallTrim)
    for si in 0 ..< 7:
      let sz = -2.20'f32 + float32(si) * 0.72'f32
      let trIdx = (if side < 0: 0 else: 7) + si
      let pTrack = straps[trIdx mod straps.len]
      let ps = pTrack.pendulumAt(t)
      emitGrabStrap(ex, "strap_" & sTag & "_" & $si, vec3(rx, 2.04'f32, sz),
                    ps.thetaX, ps.thetaZ, pTrack.lengthM, mats)

  # 7. Live Rolling Aluminum Soda Can on the Ribbed Floor!
  emitRollingCan(ex, t, canTrack, mats)

  # 8. Deep 3D Tunnel / Station Platform Environment Outside the Windows & Sliding Doors!
  let travel = vm.carTravelAt(t, stepSec = 0.03'f32)
  let dist = travel.distM
  let spacing = 9.0'f32
  let phase = dist mod spacing
  let inStation = dist > 142.0'f32
  for side in [-1.0'f32, 1.0'f32]:
    let sTag = if side < 0: "L" else: "R"
    if not inStation:
      # Deep dark concrete tunnel wall + steel I-beam columns + hooded warm sodium sconces
      ex.art.put(carM, "tun_wall_" & sTag, boxM, mats.tunnelConcrete,
                 moveBy(side * 3.85'f32, 1.50'f32, 0'f32) * stretch(0.24'f32, 4.80'f32, 30.0'f32))
      # Horizontal cable conduit along tunnel wall for speed-parallax depth
      ex.art.emitBeam(carM, "tun_pipe_" & sTag,
                      vec3(side * 3.55'f32, 1.25'f32, -14.0'f32), vec3(side * 3.55'f32, 1.25'f32, 14.0'f32),
                      0.075'f32, 0.075'f32, mats.tunnelSteel)
      for ki in -1 .. 3:
        let wz = float32(ki) * spacing - phase + 4.5'f32
        ex.art.put(carM, "tun_col_" & sTag & "_" & $ki, boxM, mats.tunnelSteel,
                   moveBy(side * 2.85'f32, 1.50'f32, wz) * stretch(0.28'f32, 4.20'f32, 0.34'f32))
        # Hooded sodium tunnel light fixture (metal cage + compact warm tube, NOT a flat box!)
        ex.art.put(carM, "tun_hood_" & sTag & "_" & $ki, boxM, mats.tunnelSteel,
                   moveBy(side * 3.35'f32, 1.92'f32, wz + 2.8'f32) * stretch(0.24'f32, 0.14'f32, 1.05'f32))
        ex.art.put(carM, "tun_lamp_" & sTag & "_" & $ki, boxM, mats.tunnelLampAmber,
                   moveBy(side * 3.26'f32, 1.84'f32, wz + 2.8'f32) * stretch(0.10'f32, 0.08'f32, 0.88'f32))
    else:
      # Illuminated commuter station platform: tiled wall, concrete platform floor, yellow safety edge, framed fixtures!
      ex.art.put(carM, "sta_wall_" & sTag, boxM, mats.stationTile,
                 moveBy(side * 3.60'f32, 1.60'f32, 0'f32) * stretch(0.22'f32, 4.40'f32, 30.0'f32))
      ex.art.put(carM, "sta_floor_" & sTag, boxM, mats.stationFloor,
                 moveBy(side * 2.55'f32, -0.05'f32, 0'f32) * stretch(2.20'f32, 0.10'f32, 30.0'f32))
      ex.art.put(carM, "sta_edge_" & sTag, boxM, mats.doorWarnYellow,
                 moveBy(side * 1.56'f32, 0.004'f32, 0'f32) * stretch(0.18'f32, 0.012'f32, 30.0'f32))
      for ki in -1 .. 3:
        let wz = float32(ki) * spacing - phase + 4.5'f32
        ex.art.put(carM, "sta_col_" & sTag & "_" & $ki, boxM, mats.wallTrim,
                   moveBy(side * 2.45'f32, 1.50'f32, wz) * stretch(0.22'f32, 3.80'f32, 0.22'f32))
        ex.art.put(carM, "sta_box_" & sTag & "_" & $ki, boxM, mats.wallTrim,
                   moveBy(side * 3.38'f32, 2.02'f32, wz + 2.5'f32) * stretch(0.18'f32, 0.28'f32, 2.20'f32))
        ex.art.put(carM, "sta_lamp_" & sTag & "_" & $ki, boxM, mats.stationSignLight,
                   moveBy(side * 3.32'f32, 2.00'f32, wz + 2.5'f32) * stretch(0.10'f32, 0.18'f32, 2.00'f32))
