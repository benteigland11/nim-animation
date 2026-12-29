## Canonical macro geography and coordinate system for the shared sets.
## Right-handed metres, Y up.
##   +Y : Elevation above Valley Basin Floor (datum Y = 0 m).
##   -Z : East (Outskirts Ridge -> Valley Basin -> Downtown Core -> Outer-Rim Launch Gantry).
##   +Z : West (Launch Gantry -> Downtown -> Basin -> Outskirts Ridge).
##   +X : North (Sc. 3 celebratory light wave ripples North -> South, +X -> -X).

import std/math
import sculpt/api

const
  ValleyFloorY*      = 0.0'f32
  RidgeCrestY*       = 68.0'f32
  ViaductDeckY*      = 61.0'f32
  OuterRimPadY*      = 18.0'f32

  # West-to-East (+Z to -Z) macro landmarks
  ApartmentZ*        = 22.0'f32
  LibraryZ*          = 10.0'f32
  CourtyardZ*        = -6.0'f32
  LectureHallZ*      = -10.0'f32
  ValeOfficeZ*       = -16.0'f32
  CanteenZ*          = -22.0'f32
  RidgeRailZ*        = -34.0'f32
  ViaductZ*          = -58.0'f32
  DowntownFrontZ*    = -1120.0'f32
  DowntownCoreZ*     = -1260.0'f32
  LaunchGantryZ*     = -1960.0'f32

  # Canonical anchor points in World space
  OutskirtsOrigin*   = vec3(0.0'f32, RidgeCrestY, 0.0'f32)
  ValeApartmentPos*  = vec3(24.0'f32, RidgeCrestY + 6.0'f32, ApartmentZ)
  LibraryPos*        = vec3(-28.0'f32, RidgeCrestY, LibraryZ)
  CourtyardPos*      = vec3(0.0'f32, RidgeCrestY, CourtyardZ)
  LectureHallPos*    = vec3(-18.0'f32, RidgeCrestY, LectureHallZ)
  ValeOfficePos*     = vec3(-14.0'f32, RidgeCrestY + 7.5'f32, ValeOfficeZ)
  CanteenPos*        = vec3(22.0'f32, RidgeCrestY - 2.0'f32, CanteenZ)
  RidgePromenadePos* = vec3(0.0'f32, RidgeCrestY, RidgeRailZ)
  ViaductPlatformPos* = vec3(0.0'f32, ViaductDeckY, ViaductZ)
  DowntownCenterPos*  = vec3(0.0'f32, ValleyFloorY, DowntownCoreZ)
  ProgramFacilityPos* = vec3(48.0'f32, ValleyFloorY, DowntownFrontZ - 60.0'f32)
  SoltOfficePos*      = vec3(64.0'f32, 112.0'f32, DowntownFrontZ - 60.0'f32)
  ShipAssemblyPos*    = vec3(-56.0'f32, ValleyFloorY, DowntownCoreZ - 90.0'f32)
  LaunchGantryPos*    = vec3(-114.0'f32, OuterRimPadY, LaunchGantryZ)
  ControlOverlookPos* = vec3(-114.0'f32, OuterRimPadY + 26.0'f32, LaunchGantryZ + 185.0'f32)

  # Cardinal world directions
  DirEast*           = vec3(0.0'f32, 0.0'f32, -1.0'f32)  # Ridge -> Downtown -> Gantry
  DirWest*           = vec3(0.0'f32, 0.0'f32,  1.0'f32)  # Gantry / Solt -> Ridge
  DirNorth*          = vec3(1.0'f32, 0.0'f32,  0.0'f32)
  DirSouth*          = vec3(-1.0'f32, 0.0'f32, 0.0'f32)

type
  SetId* = enum
    setOutskirtsRidge      = "01_outskirts_ridge_transit_courtyard"
    setOutskirtsLecture    = "02_outskirts_lecture_room"
    setValesOffice         = "03_vales_office"
    setOutskirtsLibrary    = "04_outskirts_library_records"
    setOutskirtsCanteen    = "05_outskirts_canteen"
    setValesApartment      = "06_vales_apartment"
    setDowntownFacility    = "07_downtown_briefing_workroom_corridor"
    setSimCrewPrepBay      = "08_simulation_crew_prep_bay"
    setSoltsOffice         = "09_solts_office"
    setShipAssemblyGantry  = "10_ship_assembly_bay_launch_gantry"
    setShipFlightViewport  = "11_ship_flight_deck_viewport"
    setDeepSpaceOrbital    = "12_deep_space_orbital_exterior"

  WorldAnchor* = object
    id*: SetId
    position*: Vec3
    facing*: Vec3        ## Primary window/sightline direction in world space
    elevationM*: float32

func worldAnchor*(id: SetId): WorldAnchor =
  case id
  of setOutskirtsRidge:
    WorldAnchor(id: id, position: RidgePromenadePos, facing: DirEast, elevationM: RidgeCrestY)
  of setOutskirtsLecture:
    WorldAnchor(id: id, position: LectureHallPos, facing: DirEast, elevationM: RidgeCrestY)
  of setValesOffice:
    WorldAnchor(id: id, position: ValeOfficePos, facing: DirEast, elevationM: ValeOfficePos[1])
  of setOutskirtsLibrary:
    WorldAnchor(id: id, position: LibraryPos, facing: DirEast, elevationM: RidgeCrestY)
  of setOutskirtsCanteen:
    WorldAnchor(id: id, position: CanteenPos, facing: DirEast, elevationM: CanteenPos[1])
  of setValesApartment:
    WorldAnchor(id: id, position: ValeApartmentPos, facing: DirEast, elevationM: ValeApartmentPos[1])
  of setDowntownFacility:
    WorldAnchor(id: id, position: ProgramFacilityPos, facing: DirWest, elevationM: ValleyFloorY)
  of setSimCrewPrepBay:
    WorldAnchor(id: id, position: ProgramFacilityPos + vec3(40.0'f32, 0.0'f32, -30.0'f32),
                facing: DirWest, elevationM: ValleyFloorY)
  of setSoltsOffice:
    WorldAnchor(id: id, position: SoltOfficePos, facing: DirWest, elevationM: SoltOfficePos[1])
  of setShipAssemblyGantry:
    WorldAnchor(id: id, position: LaunchGantryPos, facing: DirWest, elevationM: OuterRimPadY)
  of setShipFlightViewport:
    WorldAnchor(id: id, position: vec3(0.0'f32, 0.0'f32, 0.0'f32), facing: DirEast, elevationM: 0.0'f32)
  of setDeepSpaceOrbital:
    WorldAnchor(id: id, position: vec3(0.0'f32, 0.0'f32, 0.0'f32), facing: DirEast, elevationM: 0.0'f32)

func siteMount*(id: SetId, name = ""): Mount =
  ## Mount a modular set at its canonical world coordinate in the Basin master space.
  let a = worldAnchor(id)
  let tag = if name.len > 0: name else: $id
  root().child(tag, moveBy(a.position[0], a.position[1], a.position[2]))

func stageMount*(name: string): Mount =
  ## Mount a modular set at local stage origin (0, 0, 0) for isolated chamber shots.
  root().child(name, moveBy(0.0'f32, 0.0'f32, 0.0'f32))

func bearingFromTo*(a, b: Vec3): Vec3 =
  ## Unit horizontal-and-vertical sightline vector from world point a to world point b.
  unit(b - a)

func distanceMetres*(a, b: Vec3): float32 =
  length(b - a)
