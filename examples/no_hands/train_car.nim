## Crafted Night Commuter Train Car Interior, Animated Sliding Doors,
## Rolling Aluminum Can & Warm Tunnel / Detailed Station Environment (Pass 3)
import std/math
import sculpt/compose
import sculpt/industrial
import sculpt/mech_kit
import sculpt/asset_craft
import sculpt/vehicle_frame

type
  TrainMaterials* = object
    floorRubber*: Finish
    floorRib*: Finish
    sillSteel*: Finish
    poleSteel*: Finish
    poleYellow*: Finish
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
    stationBand*: Finish
    stationFloor*: Finish
    stationSignBg*: Finish
    stationLampWarm*: Finish
    stationBenchWood*: Finish
    canRed*: Finish
    canSilver*: Finish
    canStripe*: Finish

proc initTrainMaterials*(): TrainMaterials =
  TrainMaterials(
    floorRubber:     enamel(srgb(0.11, 0.11, 0.115), metal = 0.04'f32, roughness = 0.48'f32, coat = 0.16'f32),
    floorRib:        enamel(srgb(0.18, 0.18, 0.19),  metal = 0.12'f32, roughness = 0.34'f32),
    sillSteel:       enamel(srgb(0.66, 0.68, 0.70),  metal = 0.90'f32, roughness = 0.24'f32).brushedStock,
    poleSteel:       enamel(srgb(0.86, 0.88, 0.90),  metal = 0.97'f32, roughness = 0.10'f32).turnedSteel,
    poleYellow:      enamel(srgb(0.92, 0.68, 0.05),  metal = 0.28'f32, roughness = 0.22'f32, coat = 0.86'f32),
    railChrome:      enamel(srgb(0.78, 0.80, 0.82),  metal = 0.94'f32, roughness = 0.16'f32).turnedSteel,
    wallCream:       enamel(srgb(0.56, 0.52, 0.45),  metal = 0.06'f32, roughness = 0.44'f32, coat = 0.16'f32),
    wallTrim:        enamel(srgb(0.22, 0.23, 0.25),  metal = 0.78'f32, roughness = 0.28'f32),
    ceilingPanel:    enamel(srgb(0.68, 0.66, 0.62),  metal = 0.08'f32, roughness = 0.42'f32),
    seatFabric:      enamel(srgb(0.11, 0.16, 0.26),  metal = 0.0'f32,  roughness = 0.84'f32),
    seatBolster:     enamel(srgb(0.14, 0.20, 0.32),  metal = 0.0'f32,  roughness = 0.78'f32),
    seatBase:        enamel(srgb(0.22, 0.23, 0.25),  metal = 0.82'f32, roughness = 0.30'f32).brushedStock,
    heaterLouvre:    enamel(srgb(0.46, 0.47, 0.49),  metal = 0.88'f32, roughness = 0.24'f32).turnedSteel,
    windowGasket:    enamel(srgb(0.05, 0.05, 0.055), metal = 0.02'f32, roughness = 0.68'f32),
    windowGlass:     enamel(srgb(0.07, 0.08, 0.10),  metal = 0.18'f32, roughness = 0.08'f32, coat = 0.85'f32),
    strapWebbing:    enamel(srgb(0.08, 0.075, 0.07), metal = 0.0'f32,  roughness = 0.72'f32),
    strapHandle:     enamel(srgb(0.86, 0.84, 0.79),  metal = 0.02'f32, roughness = 0.34'f32, coat = 0.22'f32),
    doorSteel:       enamel(srgb(0.58, 0.60, 0.62),  metal = 0.88'f32, roughness = 0.22'f32).brushedStock,
    doorWarnYellow:  enamel(srgb(0.90, 0.66, 0.08),  metal = 0.04'f32, roughness = 0.34'f32),
    lightWarmWhite:  enamel(vec3(1.0'f32, 0.96'f32, 0.88'f32), metal = 0'f32, roughness = 0.28'f32, glow = vec3(4.2, 3.5, 2.4)),
    lightDoorRed:    enamel(vec3(1.0'f32, 1.0'f32, 1.0'f32), metal = 0'f32, roughness = 0.2'f32, glow = vec3(4.8, 0.7, 0.22)),
    lightNextCar:    enamel(vec3(1.0'f32, 1.0'f32, 1.0'f32), metal = 0'f32, roughness = 0.2'f32, glow = vec3(2.8, 2.4, 1.8)),
    routeMapBg:      enamel(srgb(0.88, 0.86, 0.80),  metal = 0.02'f32, roughness = 0.32'f32, coat = 0.35'f32),
    routeLineRed:    enamel(srgb(0.78, 0.14, 0.12),  metal = 0.02'f32, roughness = 0.34'f32),
    routeLineBlue:   enamel(srgb(0.12, 0.34, 0.72),  metal = 0.02'f32, roughness = 0.34'f32),
    routeLineAmber:  enamel(srgb(0.86, 0.56, 0.08),  metal = 0.02'f32, roughness = 0.34'f32),
    tunnelConcrete:  enamel(srgb(0.08, 0.075, 0.07), metal = 0.0'f32,  roughness = 0.92'f32),
    tunnelSteel:     enamel(srgb(0.16, 0.16, 0.17),  metal = 0.75'f32, roughness = 0.42'f32),
    tunnelLampAmber: enamel(vec3(1.0'f32, 1.0'f32, 1.0'f32), metal = 0'f32, roughness = 0.2'f32, glow = vec3(38.0, 18.0, 4.5)),
    stationTile:     enamel(srgb(0.52, 0.49, 0.44),  metal = 0.04'f32, roughness = 0.34'f32, coat = 0.25'f32),
    stationBand:     enamel(srgb(0.08, 0.24, 0.30),  metal = 0.04'f32, roughness = 0.30'f32, coat = 0.28'f32),
    stationFloor:    enamel(srgb(0.20, 0.21, 0.22),  metal = 0.02'f32, roughness = 0.72'f32),
    stationSignBg:   enamel(vec3(1.0'f32, 1.0'f32, 1.0'f32), metal = 0'f32, roughness = 0.2'f32, glow = vec3(3.8, 3.4, 2.7)),
    stationLampWarm: enamel(vec3(1.0'f32, 1.0'f32, 1.0'f32), metal = 0'f32, roughness = 0.2'f32, glow = vec3(20.0, 17.2, 12.8)),
    stationBenchWood:enamel(srgb(0.36, 0.22, 0.11),  metal = 0.02'f32, roughness = 0.56'f32),
    canRed:          enamel(srgb(0.78, 0.09, 0.08),  metal = 0.68'f32, roughness = 0.22'f32, coat = 0.40'f32),
    canSilver:       enamel(srgb(0.84, 0.86, 0.88),  metal = 0.95'f32, roughness = 0.16'f32).turnedSteel,
    canStripe:       enamel(srgb(0.94, 0.93, 0.90),  metal = 0.18'f32, roughness = 0.26'f32),
  )

const
  carHalfW* = 1.32'f32
  carH*     = 2.38'f32
  carHalfL* = 5.40'f32
  poleX*    = 0.63'f32   ## Outside solver footprint (>0.26m clearance), within fingertip reach at start!
  poleZ*    = 0.06'f32
  doorCenterZ* = -0.55'f32
  doorHalfW*   = 0.64'f32
  doorOpenStartSec* = 12.15'f32
  doorOpenEndSec*   = 13.25'f32

func doorOpenFrac*(t: Tick): float32 =
  ## Sliding commuter doors open cleanly from 12.25s to 13.45s as the payoff button!
  let s = float32(int64(t)) / 48000.0'f32
  let u = clamp((s - doorOpenStartSec) / (doorOpenEndSec - doorOpenStartSec), 0'f32, 1'f32)
  u * u * (3'f32 - 2'f32 * u)

proc emitGrabStrap(ex: var Exposure, name: string, anchor: Vec3,
                   thetaX, thetaZ: float32, lengthM: float32, mats: TrainMaterials) =
  ## Realistic commuter grab strap: slender webbing + compact molded triangular handle
  let p = moveBy(anchor[0], anchor[1], anchor[2]) * roll(radians(-thetaX)) * pitch(radians(thetaZ))
  let m = root().child(name, p)
  let boxM = assemblyPlate(bevel = 0.05'f32)
  ex.art.put(m, "clamp", boxM, mats.railChrome, stretch(0.036'f32, 0.040'f32, 0.036'f32))
  let strapLen = lengthM - 0.095'f32
  ex.art.put(m, "strap", boxM, mats.strapWebbing,
             moveBy(0'f32, -strapLen * 0.5'f32 - 0.015'f32, 0'f32) * stretch(0.020'f32, strapLen, 0.005'f32))
  ex.art.put(m, "buckle", boxM, mats.railChrome,
             moveBy(0'f32, -strapLen - 0.018'f32, 0'f32) * stretch(0.028'f32, 0.018'f32, 0.014'f32))
  let hy = -strapLen - 0.028'f32
  ex.art.emitBeam(m, "h_left",  vec3(0'f32, hy, 0'f32), vec3(-0.044'f32, hy - 0.078'f32, 0'f32), 0.011'f32, 0.011'f32, mats.strapHandle)
  ex.art.emitBeam(m, "h_right", vec3(0'f32, hy, 0'f32), vec3( 0.044'f32, hy - 0.078'f32, 0'f32), 0.011'f32, 0.011'f32, mats.strapHandle)
  ex.art.emitBeam(m, "h_grip",  vec3(-0.046'f32, hy - 0.080'f32, 0'f32), vec3(0.046'f32, hy - 0.080'f32, 0'f32), 0.014'f32, 0.014'f32, mats.strapHandle)

proc emitRollingCan(ex: var Exposure, t: Tick, canTrack: FloorRollTrack, mats: TrainMaterials) =
  let rs = canTrack.floorRollAt(t)
  let r = canTrack.radiusM
  let halfL = 0.074'f32
  let canPose = moveBy(rs.x, r, rs.z) * yaw(radians(rs.headingRad)) * pitch(radians(rs.rollAngle))
  let cm = root().child("rolling_can", canPose)
  ex.art.emitBeam(cm, "body", vec3(-halfL, 0'f32, 0'f32), vec3(halfL, 0'f32, 0'f32), r * 2.0'f32, r * 2.0'f32, mats.canRed)
  ex.art.emitBeam(cm, "rim_l", vec3(-halfL - 0.008'f32, 0'f32, 0'f32), vec3(-halfL + 0.004'f32, 0'f32, 0'f32), r * 1.82'f32, r * 1.82'f32, mats.canSilver)
  ex.art.emitBeam(cm, "rim_r", vec3( halfL - 0.004'f32, 0'f32, 0'f32), vec3( halfL + 0.008'f32, 0'f32, 0'f32), r * 1.82'f32, r * 1.82'f32, mats.canSilver)
  let boxM = assemblyPlate(bevel = 0.02'f32)
  ex.art.put(cm, "stripe_a", boxM, mats.canStripe,
             moveBy(0'f32, r * 0.96'f32, 0'f32) * stretch(0.088'f32, 0.006'f32, 0.026'f32))
  ex.art.put(cm, "stripe_b", boxM, mats.canSilver,
             moveBy(0'f32, -r * 0.96'f32, 0'f32) * stretch(0.072'f32, 0.006'f32, 0.018'f32))

proc emitTrainCar*(ex: var Exposure, t: Tick, vm: VehicleMotion,
                   straps: openArray[PendulumTrack],
                   canTrack: FloorRollTrack,
                   mats: TrainMaterials,
                   heroPoleX = poleX,
                   heroPoleZ = poleZ,
                   heroPole2X = 99.0'f32,
                   heroPole2Z = 99.0'f32,
                   showCan = false) =
  let boxM = assemblyPlate(bevel = 0.03'f32)
  let carM = root().child("train_car", identity[Local, Local]())
  let dOpen = doorOpenFrac(t)

  # 1. Floor deck, anti-slip tread ribs, vestibule threshold & yellow door-zone warning strip
  ex.art.put(carM, "floor_base", boxM, mats.floorRubber,
             moveBy(0'f32, -0.04'f32, 0'f32) * stretch(carHalfW * 2.0'f32, 0.08'f32, carHalfL * 2.0'f32))
  for rx in [-0.56'f32, -0.32'f32, -0.08'f32, 0.16'f32, 0.40'f32, 0.62'f32]:
    ex.art.put(carM, "rib_" & $int((rx + 1.0'f32)*100), boxM, mats.floorRib,
               moveBy(rx, 0.002'f32, 0'f32) * stretch(0.028'f32, 0.004'f32, carHalfL * 1.96'f32))
  for si, sz in [doorCenterZ, 2.85'f32]:
    ex.art.put(carM, "sill_" & $si, boxM, mats.sillSteel,
               moveBy(0'f32, 0.003'f32, sz) * stretch(carHalfW * 1.98'f32, 0.006'f32, 0.42'f32))
    ex.art.put(carM, "warn_L_" & $si, boxM, mats.doorWarnYellow,
               moveBy(-carHalfW + 0.14'f32, 0.005'f32, sz) * stretch(0.14'f32, 0.004'f32, 1.24'f32))
    ex.art.put(carM, "warn_R_" & $si, boxM, mats.doorWarnYellow,
               moveBy( carHalfW - 0.14'f32, 0.005'f32, sz) * stretch(0.14'f32, 0.004'f32, 1.24'f32))

  # 2. Ceiling, curved side coves, warm overhead diffuser housings & transit route maps
  ex.art.put(carM, "ceiling_center", boxM, mats.ceilingPanel,
             moveBy(0'f32, carH + 0.04'f32, 0'f32) * stretch(carHalfW * 2.06'f32, 0.08'f32, carHalfL * 2.04'f32))
  for side in [-1.0'f32, 1.0'f32]:
    let sTag = if side < 0: "L" else: "R"
    ex.art.emitCasework(carM, "cove_" & sTag, ckFairing,
                        moveBy(side * 0.98'f32, carH - 0.16'f32, 0'f32) * roll(radians(side * 0.45'f32)),
                        vec3(0.40'f32, 0.16'f32, carHalfL * 1.96'f32), mats.ceilingPanel)
    if side < 0:
      for li in 0 ..< 4:
        let lz = -3.6'f32 + float32(li) * 2.4'f32
        ex.art.put(carM, "lamp_fr_C_" & $li, boxM, mats.wallTrim,
                   moveBy(-0.62'f32, carH - 0.014'f32, lz) * stretch(0.28'f32, 0.032'f32, 2.08'f32))
        ex.art.put(carM, "lamp_C_" & $li, boxM, mats.lightWarmWhite,
                   moveBy(-0.62'f32, carH - 0.028'f32, lz) * stretch(0.20'f32, 0.018'f32, 1.94'f32))
        ex.art.put(carM, "ceil_rib_C_" & $li, boxM, mats.wallTrim,
                   moveBy(0'f32, carH - 0.018'f32, lz - 1.18'f32) * stretch(carHalfW * 1.92'f32, 0.040'f32, 0.065'f32))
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
    for wi, seg in [(-carHalfL, doorCenterZ - doorHalfW), (doorCenterZ + doorHalfW, carHalfL)]:
      let sz = 0.5'f32 * (seg[0] + seg[1])
      let sl = seg[1] - seg[0]
      ex.art.put(carM, "wall_lo_" & sTag & "_" & $wi, boxM, mats.wallCream,
                 moveBy(wx, 0.47'f32, sz) * stretch(0.09'f32, 0.94'f32, sl))
      ex.art.put(carM, "wall_kick_" & sTag & "_" & $wi, boxM, mats.seatBase,
                 moveBy(wx - side * 0.014'f32, 0.17'f32, sz) * stretch(0.088'f32, 0.34'f32, sl - 0.02'f32))
      ex.art.put(carM, "wall_dado_" & sTag & "_" & $wi, boxM, mats.wallTrim,
                 moveBy(wx - side * 0.022'f32, 0.56'f32, sz) * stretch(0.095'f32, 0.028'f32, sl - 0.02'f32))
      for seamIdx in 0 ..< int(sl / 0.95'f32):
        let seamZ = seg[0] + 0.48'f32 + float32(seamIdx) * 0.95'f32
        if seamZ < seg[1] - 0.12'f32:
          ex.art.put(carM, "wall_seam_" & sTag & "_" & $wi & "_" & $seamIdx, boxM, mats.wallTrim,
                     moveBy(wx - side * 0.018'f32, 0.65'f32, seamZ) * stretch(0.092'f32, 0.58'f32, 0.018'f32))
      ex.art.put(carM, "wsill_" & sTag & "_" & $wi, boxM, mats.wallTrim,
                 moveBy(wx - side * 0.03'f32, 0.95'f32, sz) * stretch(0.11'f32, 0.048'f32, sl))
    ex.art.put(carM, "wall_hi_" & sTag, boxM, mats.wallCream,
               moveBy(wx, 2.16'f32, 0'f32) * stretch(0.09'f32, 0.46'f32, carHalfL * 2.0'f32))
    ex.art.put(carM, "whead_" & sTag, boxM, mats.wallTrim,
               moveBy(wx - side * 0.03'f32, 1.90'f32, 0'f32) * stretch(0.11'f32, 0.048'f32, carHalfL * 1.98'f32))

    ex.art.put(carM, "door_hdr_" & sTag, boxM, mats.wallTrim,
               moveBy(wx - side * 0.03'f32, 1.97'f32, doorCenterZ) * stretch(0.12'f32, 0.14'f32, doorHalfW * 2.25'f32))
    for di, dz in [doorCenterZ - doorHalfW, doorCenterZ + doorHalfW]:
      ex.art.put(carM, "door_jamb_" & sTag & "_" & $di, boxM, mats.wallTrim,
                 moveBy(wx - side * 0.01'f32, 0.96'f32, dz) * stretch(0.11'f32, 1.92'f32, 0.09'f32))

    # Animated Sliding Double Doors (left side opens onto the station platform at 12.25-13.45s!)
    let slideAmt = if side < 0: dOpen * 0.58'f32 else: 0'f32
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
      ex.art.put(carM, "door_gask_" & sTag & "_" & lTag, boxM, mats.windowGasket,
                 moveBy(lx, 0.96'f32, lz - leaf * doorHalfW * 0.48'f32) * stretch(0.062'f32, 1.90'f32, 0.036'f32))
      ex.art.put(carM, "door_warn_" & sTag & "_" & lTag, boxM, mats.doorWarnYellow,
                 moveBy(lx - side * 0.03'f32, 0.92'f32, lz) * stretch(0.008'f32, 0.042'f32, doorHalfW * 0.72'f32))

    # Window mullions (skipping doorway opening at -1.69..-0.41)
    for mi, mz in [-4.50'f32, -3.10'f32, 0.55'f32, 1.95'f32, 3.35'f32, 4.55'f32]:
      ex.art.put(carM, "mullion_" & sTag & "_" & $mi, boxM, mats.wallCream,
                 moveBy(wx, 1.42'f32, mz) * stretch(0.11'f32, 0.96'f32, 0.22'f32))
      ex.art.put(carM, "gasket_" & sTag & "_" & $mi, boxM, mats.windowGasket,
                 moveBy(wx - side * 0.02'f32, 1.42'f32, mz) * stretch(0.10'f32, 0.92'f32, 0.26'f32))

    # Longitudinal Commuter Benches with Rounded Bolsters
    for bi, bRange in [(-4.70'f32, -1.85'f32), (-0.25'f32, 2.45'f32), (3.25'f32, 4.70'f32)]:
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
        if abs(ez) > 2.6'f32:
          ex.art.emitPipingRun(carM, "stanch_" & sTag & "_" & $bi & "_" & $ei,
                               @[vec3(side * 0.78'f32, 0.74'f32, ez),
                                 vec3(side * 0.78'f32, 1.40'f32, ez),
                                 vec3(side * 0.46'f32, 1.96'f32, ez)],
                               radius = 0.016'f32, finish = mats.railChrome)

  # 4. Rear Bulkhead & Vestibule Door + Next-Car Gangway Enclosure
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

  # 5. HERO BRIGHT YELLOW VERTICAL GRAB POLES + rear vestibule poles
  var poleList = @[(heroPoleX, heroPoleZ, true), (-0.64'f32, -3.40'f32, false), (0.64'f32, -3.40'f32, false)]
  if abs(heroPole2X) < 10.0'f32:
    poleList.add((heroPole2X, heroPole2Z, true))
  for pi, pp in poleList:
    let pTag = "pole_" & $pi
    let pMat = if pp[2]: mats.poleYellow else: mats.poleSteel
    let pRad = if pp[2]: 0.015'f32 else: 0.017'f32
    let poleCyl = cylinderMesh(pRad, carH - 0.04'f32, sides = 28)
    ex.art.put(carM, pTag & "_shaft", poleCyl, pMat, moveBy(pp[0], carH * 0.5'f32, pp[1]))
    ex.art.layeredStack(carM, pTag & "_flange_bot",
                        moveBy(pp[0], 0.0'f32, pp[1]) * pitch(radians(-PI.float32 * 0.5'f32)),
                        radius = 0.056'f32, height = 0.024'f32, boltCount = 6,
                        primaryFinish = mats.wallTrim, metalFinish = mats.poleSteel, boltFinish = mats.railChrome)
    ex.art.layeredStack(carM, pTag & "_flange_top",
                        moveBy(pp[0], carH, pp[1]) * pitch(radians(PI.float32 * 0.5'f32)),
                        radius = 0.054'f32, height = 0.022'f32, boltCount = 6,
                        primaryFinish = mats.wallTrim, metalFinish = mats.poleSteel, boltFinish = mats.railChrome)

  # 6. Overhead Handrail Tubes & 12 Realistic-Scale Pendulum Grab-Straps
  for side in [-1.0'f32, 1.0'f32]:
    let sTag = if side < 0: "L" else: "R"
    let rx = if side < 0: -0.34'f32 else: 0.44'f32
    let ry = 1.90'f32
    ex.art.emitBeam(carM, "rail_" & sTag, vec3(rx, ry, -4.8'f32), vec3(rx, ry, 4.6'f32),
                    0.024'f32, 0.024'f32, mats.railChrome)
    for bi in 0 ..< 6:
      let bz = -4.0'f32 + float32(bi) * 1.6'f32
      ex.art.emitBeam(carM, "rail_br_" & sTag & "_" & $bi,
                      vec3(rx, ry, bz), vec3(rx, carH, bz), 0.016'f32, 0.016'f32, mats.wallTrim)
    for si, sz in [-1.65'f32, -1.05'f32, -0.40'f32, 0.25'f32, 0.90'f32, 1.55'f32]:
      if side > 0 and (abs(sz - heroPoleZ) < 0.42'f32 or abs(sz - heroPole2Z) < 0.42'f32):
        continue
      let trIdx = (if side < 0: 0 else: 6) + si
      let pTrack = straps[trIdx mod straps.len]
      let ps = pTrack.pendulumAt(t)
      emitGrabStrap(ex, "strap_" & sTag & "_" & $si, vec3(rx, ry, sz),
                    ps.thetaX, ps.thetaZ, pTrack.lengthM, mats)
  # Soft warm backlit transit ad/bounce strip on the -X camera-side wall (off-camera to -X shots, gently keys the passenger's face & jacket!)
  let faceKeyMat = enamel(vec3(1.0'f32, 0.95'f32, 0.88'f32), metal = 0'f32, roughness = 0.6'f32, glow = vec3(1.9, 1.65, 1.35))
  ex.art.put(carM, "soft_face_key_panel", boxM, faceKeyMat,
             moveBy(-carHalfW + 0.06'f32, 1.48'f32, 0.25'f32) * stretch(0.02'f32, 0.95'f32, 4.4'f32))

  # 7. Live Rolling Aluminum Soda Can on the Ribbed Floor
  if showCan:
    emitRollingCan(ex, t, canTrack, mats)

  # 8. Enclosed Warm-Lit Tunnel -> Detailed Station Platform Environment!
  let travel = vm.carTravelAt(t, stepSec = 0.03'f32)
  let dist = travel.distM
  let spacing = 3.6'f32
  let phase = dist mod spacing
  let inStation = false

  # Overhead tunnel/station roof slab so cool blue sky NEVER leaks inside!
  ex.art.put(carM, "env_roof", boxM, mats.tunnelConcrete,
             moveBy(0'f32, 3.25'f32, 0'f32) * stretch(8.4'f32, 0.20'f32, 30.0'f32))

  for side in [-1.0'f32, 1.0'f32]:
    let sTag = if side < 0: "L" else: "R"
    if not inStation:
      # Enclosed dark concrete tunnel wall + steel I-columns + window-height warm sodium sconces
      ex.art.put(carM, "tun_wall_" & sTag, boxM, mats.tunnelConcrete,
                 moveBy(side * 3.65'f32, 1.50'f32, 0'f32) * stretch(0.24'f32, 4.40'f32, 30.0'f32))
      ex.art.emitBeam(carM, "tun_pipe_" & sTag,
                      vec3(side * 3.35'f32, 1.12'f32, -14.0'f32), vec3(side * 3.35'f32, 1.12'f32, 14.0'f32),
                      0.075'f32, 0.075'f32, mats.tunnelSteel)
      for ki in -1 .. 3:
        let wz = float32(ki) * spacing - phase + 4.5'f32
        ex.art.put(carM, "tun_col_" & sTag & "_" & $ki, boxM, mats.tunnelSteel,
                   moveBy(side * 2.75'f32, 1.50'f32, wz) * stretch(0.26'f32, 4.00'f32, 0.32'f32))
        # Window-height sodium tunnel sconce casting rich warm amber light streaks into the car!
        ex.art.put(carM, "tun_back_" & sTag & "_" & $ki, boxM, mats.tunnelSteel,
                   moveBy(side * 3.25'f32, 1.48'f32, wz + 2.8'f32) * stretch(0.14'f32, 0.24'f32, 1.15'f32))
        ex.art.put(carM, "tun_lamp_" & sTag & "_" & $ki, boxM, mats.tunnelLampAmber,
                   moveBy(side * 3.12'f32, 1.48'f32, wz + 2.8'f32) * stretch(0.08'f32, 0.14'f32, 0.96'f32))
    else:
      # Detailed tiled metro station platform: slate floor, tactile yellow edge, tiled wall + teal metro band,
      # backlit station signboards, dark steel columns, hanging canopy lamps & wooden platform bench!
      ex.art.put(carM, "sta_wall_" & sTag, boxM, mats.stationTile,
                 moveBy(side * 3.50'f32, 1.60'f32, 0'f32) * stretch(0.22'f32, 4.00'f32, 30.0'f32))
      ex.art.put(carM, "sta_band_" & sTag, boxM, mats.stationBand,
                 moveBy(side * 3.38'f32, 1.42'f32, 0'f32) * stretch(0.04'f32, 0.30'f32, 30.0'f32))
      ex.art.put(carM, "sta_dado_" & sTag, boxM, mats.wallTrim,
                 moveBy(side * 3.38'f32, 0.38'f32, 0'f32) * stretch(0.06'f32, 0.76'f32, 30.0'f32))
      ex.art.put(carM, "sta_floor_" & sTag, boxM, mats.stationFloor,
                 moveBy(side * 2.55'f32, -0.05'f32, 0'f32) * stretch(2.20'f32, 0.10'f32, 30.0'f32))
      ex.art.put(carM, "sta_edge_" & sTag, boxM, mats.doorWarnYellow,
                 moveBy(side * 1.56'f32, 0.004'f32, 0'f32) * stretch(0.18'f32, 0.012'f32, 30.0'f32))
      for ki in -1 .. 3:
        let wz = float32(ki) * spacing - phase + 4.5'f32
        ex.art.put(carM, "sta_col_" & sTag & "_" & $ki, boxM, mats.wallTrim,
                   moveBy(side * 2.38'f32, 1.60'f32, wz) * stretch(0.22'f32, 3.40'f32, 0.22'f32))
        # Framed backlit metro station signboard
        ex.art.put(carM, "sta_sfr_" & sTag & "_" & $ki, boxM, mats.wallTrim,
                   moveBy(side * 3.34'f32, 1.42'f32, wz + 2.4'f32) * stretch(0.08'f32, 0.44'f32, 1.90'f32))
        ex.art.put(carM, "sta_sgn_" & sTag & "_" & $ki, boxM, mats.stationSignBg,
                   moveBy(side * 3.29'f32, 1.42'f32, wz + 2.4'f32) * stretch(0.03'f32, 0.34'f32, 1.76'f32))
        # Overhead warm station canopy lamp trough
        ex.art.put(carM, "sta_lfr_" & sTag & "_" & $ki, boxM, mats.wallTrim,
                   moveBy(side * 2.38'f32, 2.86'f32, wz + 2.4'f32) * stretch(0.26'f32, 0.10'f32, 2.20'f32))
        ex.art.put(carM, "sta_lmp_" & sTag & "_" & $ki, boxM, mats.stationLampWarm,
                   moveBy(side * 2.38'f32, 2.80'f32, wz + 2.4'f32) * stretch(0.18'f32, 0.04'f32, 2.04'f32))
      # Platform commuter bench + warm doorway canopy lamp visible right outside the open left doorway
      if side < 0:
        let bz = doorCenterZ - 0.15'f32
        ex.art.put(carM, "sta_door_lamp", boxM, mats.stationLampWarm,
                   moveBy(-2.05'f32, 2.55'f32, doorCenterZ) * stretch(0.24'f32, 0.05'f32, 1.90'f32))
        ex.art.put(carM, "sta_bench_seat", boxM, mats.stationBenchWood,
                   moveBy(-2.68'f32, 0.44'f32, bz) * stretch(0.46'f32, 0.06'f32, 1.65'f32))
        ex.art.put(carM, "sta_bench_back", boxM, mats.stationBenchWood,
                   moveBy(-2.90'f32, 0.78'f32, bz) * stretch(0.06'f32, 0.44'f32, 1.65'f32))
        for li, lz in [bz - 0.65'f32, bz + 0.65'f32]:
          ex.art.put(carM, "sta_bench_leg_" & $li, boxM, mats.wallTrim,
                     moveBy(-2.68'f32, 0.22'f32, lz) * stretch(0.42'f32, 0.44'f32, 0.06'f32))
