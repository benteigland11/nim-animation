## Compiled Live Environment Language & Metaprogramming Engine (`sculpt/environment`).
##
## Turns declarative Nim environment blocks into compiled, coupled multi-domain worlds:
## - Compile-time generated typed `Mark` and `Setup` enums (typos fail at `nim c`)
## - Compile-time checked climate, atmosphere, light, mark, and multi-camera setup contracts
## - Typed parameterized world constructors (`params:`) for live world derivation
## - Cached `StaticSet` world geometry + 48 kHz `live(t)` animated world layer
## - Coupled volumetric light grid (`atmosphere.nim`), surface height queries (`heightAt`),
##   blocking keep-out checks (`blocking.KeepOut`), multi-setup cinema camera tracks,
##   and synchronized 48 kHz spatial ambient foley (`foley.nim`).
import std/[macros, math, sets, strutils]
import ./[api, forms, surface, studio, cinema, director, camerawork, blocking, foley, groom, entropy]
import ./[livedin, realism]
export api, forms, surface, studio, cinema, director, camerawork, blocking, foley, groom, entropy

type
  EnvLensKind* {.pure.} = enum
    thin, cooke40, doubleGauss50, anamorphic50

  EnvClimate* = object
    sunDir*: Vec3
    sunColor*: Vec3
    sunDiameterDeg*: float32
    skyHorizon*, skyZenith*, ambient*: Vec3
    wind*: Vec3                 ## Ambient wind vector in metres/second.
    humidity*: float32          ## 0..1 moisture factor shared by shaders, mist & audio.
    dust*: float32              ## 0..5 airborne particulate scale.
    waterLevel*: float32        ## NaN when dry; otherwise world Y in metres.
    exposure*: float32
    film*: FilmEmulsion
    bounces*: int
    bloom*, halation*, grain*, vignette*: float32
    extinction*: Vec3
    hazeStart*: float32
    clouds*: float32            ## 0 clear .. 1 overcast, over any sky that has no clouds of its own.
    visibility*: float32        ## Metres until far things fade out. Used when `extinction` is zero; 0 means clear air.
    contactRange*: float32
    spectral*: bool             ## Hero-wavelength 4-lane spectral path transport (Gate P1).
    sunKelvin*: float32         ## Planckian solar temperature when spectral=true (default 5778 K).
    entropyRadius*: float32     ## > 0 automatically bakes per-vertex edge wear, crevice dust & contact grime!

  EnvLightKind* {.pure.} = enum
    spot, point

  EnvLight* = object
    name*: string
    kind*: EnvLightKind
    position*, target*: Point[World]
    power*: Vec3
    angleDeg*: float32
    softness*: float32
    radius*: float32
    flickerAmp*: float32        ## Fractional amplitude (0..0.6) on the 48 kHz clock.
    flickerHz*: float32         ## Dominant flicker frequency in Hz.
    phase*: float32

  EnvAir* = object
    enabled*: bool
    low*, high*: Point[World]
    extinction*: float32
    ambient*: Vec3
    resolution*: array[3, int]
    step*: float32
    albedo*: float32
    sunScatter*: float32
    modulation*: MistField

  EnvMark* = object
    name*: string
    position*: Point[World]
    facing*: Direction[World]
    clearance*: float32
    grounded*: bool

  EnvCameraMove* = object
    startSec*, endSec*: float32
    slide*, rise*, advance*: float32
    arcDeg*, panDeg*, tiltDeg*: float32

  EnvCameraSetup*[M] = object
    name*: string
    eye*: Point[World]
    aimMark*: M
    aimOffset*: Vec3
    focusMark*: M
    hasRack*: bool
    rackToMark*: M
    rackStartSec*, rackEndSec*: float32
    mm*, gateMm*, stop*, fovDeg*: float32
    lensKind*: EnvLensKind
    support*: Support
    durationSec*: float32
    exposureScale*: float32
    moves*: seq[EnvCameraMove]

  EnvSoundProfile* = object
    roomReverb*: float32        ## 0 = open desert, 1 = deep stone cavern.
    airGain*: float32
    windGain*: float32
    dripRateHz*: float32
    rumbleGain*: float32
    seed*: uint32

  EnvCameraSample* = object
    eye*, aim*: Point[World]
    focusM*, fovDeg*, apertureM*, mm*, stop*: float32

  EnvSetupIssue* = object
    setupName*: string
    kind*: string
    detail*: string

  EnvLiveControl* = object
    ## Real-time physical cause overrides driven on the 48 kHz clock (zero static mesh rebuild).
    sunShiftX*, sunShiftZ*: float32  ## Lateral sun & primary shaft offset in metres.
    sunPower*: float32               ## Solar + primary shaft irradiance multiplier (>= 0).
    practicalPower*: float32         ## Practical point light (braziers / hearth) multiplier (>= 0).
    dustScale*: float32              ## Volumetric extinction & airborne dust multiplier (>= 0).
    waterDeltaY*: float32            ## Vertical shift of standing water surface in metres (flood / tide).
    windScale*: float32              ## Wind vector multiplier fed into live vines, ferns & dust (>= 0).
    exposureScale*: float32          ## Live exposure trim (> 0).

  EnvHeightFn* = proc(x, z: float32): float32 {.closure, gcsafe, raises: [].}
  EnvLiveFn* = proc(art: var Sculpture, climate: EnvClimate, t: Tick) {.closure.}

  WorldEnvironment*[M, S] = ref object
    name*: string
    climate*: EnvClimate
    air*: EnvAir
    lights*: seq[EnvLight]
    marks*: array[M, EnvMark]
    keepOuts*: seq[KeepOut]
    setups*: array[S, EnvCameraSetup[M]]
    sound*: EnvSoundProfile
    heightFn*: EnvHeightFn
    skyFn*: Environment
    staticPieces*: seq[Piece]
    liveFn*: EnvLiveFn
    pristine*: bool  ## Render the world exactly as authored.
    dressed: tuple[count: int, pieces: seq[Piece]]

# ---------------------------------------------------------------------------
# Helpers & Defaults
# ---------------------------------------------------------------------------

func sunFromAngles*(azimuthDeg, elevationDeg: float32): Vec3 =
  ## Unit vector pointing toward the sun. Azimuth 0 = -Z, +90 = +X.
  let az = degToRad(azimuthDeg)
  let el = degToRad(elevationDeg)
  let c = cos(el)
  unit(vec3(sin(az) * c, sin(el), -cos(az) * c))

func defaultEnvClimate*(): EnvClimate =
  EnvClimate(
    sunDir: sunFromAngles(-22'f32, 54'f32),
    sunColor: vec3(12.0, 9.8, 7.2),
    sunDiameterDeg: 1.2'f32,
    skyHorizon: vec3(0.08, 0.11, 0.14),
    skyZenith: vec3(0.02, 0.04, 0.08),
    ambient: vec3(0.015, 0.018, 0.022),
    wind: vec3(0.2, 0.0, 0.0),
    humidity: 0.45'f32,
    dust: 0.35'f32,
    waterLevel: NaN,
    exposure: 1.0'f32,
    film: fmAgXPunchy,
    bounces: 2,
    bloom: 0.032'f32,
    halation: 0.024'f32,
    grain: 0.007'f32,
    vignette: 0.24'f32,
    extinction: vec3(0.0, 0.0, 0.0),
    hazeStart: 0.0'f32,
    clouds: 0.36'f32,
    visibility: 3200.0'f32,
    contactRange: 0.0'f32,
    spectral: false,
    sunKelvin: 5778.0'f32,
    entropyRadius: 0.0'f32,
  )

func defaultEnvAir*(): EnvAir =
  EnvAir(
    enabled: false,
    low: worldPoint(-4, 0, -4),
    high: worldPoint(4, 5, 4),
    extinction: 0.03'f32,
    ambient: vec3(0.006, 0.008, 0.010),
    resolution: [64, 48, 64],
    step: 0.12'f32,
    albedo: 0.85'f32,
    modulation: nil,
  )

func defaultEnvSound*(): EnvSoundProfile =
  EnvSoundProfile(
    roomReverb: 0.4'f32,
    airGain: 0.25'f32,
    windGain: 0.15'f32,
    dripRateHz: 0.0'f32,
    rumbleGain: 0.10'f32,
    seed: 1337'u32,
  )

func defaultEnvSky*(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  let y = clamp(ray.rawVec3[1], 0'f32, 1'f32)
  lerp(vec3(0.06, 0.08, 0.10), vec3(0.01, 0.02, 0.04), pow(y, 0.6'f32))

func defaultEnvCameraSetup*[M](name: string, aimMark: M): EnvCameraSetup[M] =
  EnvCameraSetup[M](
    name: name,
    eye: worldPoint(0, 1.5, 4.0),
    aimMark: aimMark,
    aimOffset: vec3(0, 0, 0),
    focusMark: aimMark,
    hasRack: false,
    rackToMark: aimMark,
    rackStartSec: 0'f32,
    rackEndSec: 1'f32,
    mm: 35'f32,
    gateMm: 18'f32,
    stop: 4.0'f32,
    fovDeg: 0'f32,
    support: Support.tripod,
    durationSec: 3.0'f32,
    exposureScale: 1.0'f32,
    moves: @[],
  )

# ---------------------------------------------------------------------------
# Plain-Proc Validation & Spatial Queries
# ---------------------------------------------------------------------------

func checkedClimate*(c: EnvClimate): EnvClimate =
  if not isFinite(c.sunDir) or length(c.sunDir) <= 1e-5'f32:
    raise newException(ValueError, "Environment sunDir must be finite and nonzero")
  if not isFinite(c.sunColor) or min(c.sunColor[0], min(c.sunColor[1], c.sunColor[2])) < 0'f32:
    raise newException(ValueError, "Environment sunColor must be finite and nonnegative")
  if not (c.humidity in 0'f32..1'f32):
    raise newException(ValueError, "Environment humidity must be in 0..1")
  if not (c.clouds in 0'f32..1'f32):
    raise newException(ValueError, "Environment clouds must be in 0..1")
  if not (c.visibility >= 0'f32 and isFinite(c.visibility)):
    raise newException(ValueError, "Environment visibility must be nonnegative metres")
  if not (c.dust >= 0'f32 and c.dust <= 5'f32):
    raise newException(ValueError, "Environment dust must be in 0..5")
  if not (c.exposure > 0'f32 and isFinite(c.exposure)):
    raise newException(ValueError, "Environment exposure must be positive")
  if c.bounces notin 0..8:
    raise newException(ValueError, "Environment bounces must be in 0..8")
  result = c
  result.sunDir = unit(c.sunDir)

func checkedLight*(l: EnvLight): EnvLight =
  if l.name.len == 0:
    raise newException(ValueError, "Environment light must have a name")
  if not isFinite(l.position.rawVec3) or not isFinite(l.power) or
      min(l.power[0], min(l.power[1], l.power[2])) < 0'f32:
    raise newException(ValueError, "Invalid position or power for light " & l.name)
  if l.radius < 0'f32 or not isFinite(l.radius):
    raise newException(ValueError, "Invalid radius for light " & l.name)
  if l.kind == EnvLightKind.spot:
    if not isFinite(l.target.rawVec3) or length((l.target - l.position).rawVec3) < 1e-4'f32:
      raise newException(ValueError, "Spotlight target coincides with position for " & l.name)
    if not (l.angleDeg > 0.5'f32 and l.angleDeg < 89.5'f32):
      raise newException(ValueError, "Spotlight angle must be in (0.5, 89.5) degrees for " & l.name)
    if not (l.softness in 0'f32..1'f32):
      raise newException(ValueError, "Spotlight softness must be in 0..1 for " & l.name)
  if not (l.flickerAmp in 0'f32..0.75'f32) or l.flickerHz < 0'f32:
    raise newException(ValueError, "Invalid flicker parameters for light " & l.name)
  l

func checkedAir*(a: EnvAir): EnvAir =
  if not a.enabled: return a
  for k in 0..2:
    if a.high.rawVec3[k] <= a.low.rawVec3[k]:
      raise newException(ValueError, "Atmosphere bounds must satisfy high > low")
    if a.resolution[k] < 4 or a.resolution[k] > 512:
      raise newException(ValueError, "Atmosphere grid resolution out of range 4..512")
  if a.extinction < 0'f32 or not isFinite(a.extinction):
    raise newException(ValueError, "Atmosphere extinction must be nonnegative")
  if a.step <= 0'f32 or not isFinite(a.step):
    raise newException(ValueError, "Atmosphere step must be positive")
  if not (a.albedo in 0'f32..1'f32):
    raise newException(ValueError, "Atmosphere albedo must be in 0..1")
  a

proc heightAt*[M, S](env: WorldEnvironment[M, S], x, z: float32): float32 {.inline.} =
  if env.heightFn == nil: 0'f32 else: env.heightFn(x, z)

func markPos*[M, S](env: WorldEnvironment[M, S], m: M): Point[World] {.inline.} =
  env.marks[m].position

func markFacing*[M, S](env: WorldEnvironment[M, S], m: M): Direction[World] {.inline.} =
  env.marks[m].facing

func segmentDist2D(a, b, p: Vec3): float32 =
  let abx = b[0] - a[0]
  let abz = b[2] - a[2]
  let len2 = abx * abx + abz * abz
  let t = if len2 <= 1e-8'f32: 0'f32
          else: clamp(((p[0] - a[0]) * abx + (p[2] - a[2]) * abz) / len2, 0'f32, 1'f32)
  let cx = a[0] + abx * t - p[0]
  let cz = a[2] + abz * t - p[2]
  sqrt(cx * cx + cz * cz)

func setupCameraAt*[M, S](env: WorldEnvironment[M, S], s: S, seconds: float32): EnvCameraSample =
  let cfg = env.setups[s]
  let sec = max(0'f32, seconds)
  let baseAim = env.marks[cfg.aimMark].position.rawVec3 + cfg.aimOffset
  var slide, rise, advance, arcDeg, panDeg, tiltDeg = 0'f32
  for mv in cfg.moves:
    let u = ease(mv.startSec, mv.endSec, sec)
    slide += mv.slide * u
    rise += mv.rise * u
    advance += mv.advance * u
    arcDeg += mv.arcDeg * u
    panDeg += mv.panDeg * u
    tiltDeg += mv.tiltDeg * u

  let gain = [0'f32, 1.0'f32, 2.4'f32][ord(cfg.support)]
  panDeg += gain * (0.065'f32 * sin(2.1'f32 * sec) + 0.018'f32 * sin(6.9'f32 * sec))
  tiltDeg += gain * (0.048'f32 * sin(2.7'f32 * sec) + 0.014'f32 * sin(7.8'f32 * sec))
  rise += gain * 0.0022'f32 * sin(3.0'f32 * sec)

  let offset = cfg.eye.rawVec3 - baseAim
  let theta = degToRad(arcDeg)
  let orbited = vec3(
    offset[0] * cos(theta) + offset[2] * sin(theta),
    offset[1],
    -offset[0] * sin(theta) + offset[2] * cos(theta),
  )
  let fwd0 = unit(baseAim - (baseAim + orbited))
  let right0 = unit(cross(fwd0, vec3(0, 1, 0)))
  let eyeVec = baseAim + orbited + right0 * slide + vec3(0, rise, 0) + fwd0 * advance

  var aimDir = unit(baseAim - eyeVec)
  if abs(panDeg) > 1e-5'f32:
    let pr = degToRad(panDeg)
    aimDir = unit(vec3(aimDir[0] * cos(pr) + aimDir[2] * sin(pr), aimDir[1],
                       -aimDir[0] * sin(pr) + aimDir[2] * cos(pr)))
  if abs(tiltDeg) > 1e-5'f32:
    let tr = degToRad(tiltDeg)
    let right1 = unit(cross(aimDir, vec3(0, 1, 0)))
    let up1 = unit(cross(right1, aimDir))
    aimDir = unit(aimDir * cos(tr) + up1 * sin(tr))

  let aimDist = max(0.02'f32, length(baseAim - eyeVec))
  let aimVec = eyeVec + aimDir * aimDist

  let focusA = max(0.02'f32, length(env.marks[cfg.focusMark].position.rawVec3 - eyeVec))
  let focusM =
    if cfg.hasRack:
      let focusB = max(0.02'f32, length(env.marks[cfg.rackToMark].position.rawVec3 - eyeVec))
      let u = ease(cfg.rackStartSec, cfg.rackEndSec, sec)
      exp(lerp(ln(focusA), ln(focusB), u))
    else:
      focusA

  let glass = lens(cfg.mm, cfg.gateMm, cfg.stop)
  var optical: Exposure
  optical.photograph(glass, metres(focusM))
  let fovDeg = if cfg.fovDeg > 0'f32: cfg.fovDeg else: radToDeg(optical.art.camera.vfovRad)
  EnvCameraSample(
    eye: Point[World](eyeVec),
    aim: Point[World](aimVec),
    focusM: focusM,
    fovDeg: fovDeg,
    apertureM: optical.light.aperture,
    mm: cfg.mm,
    stop: cfg.stop,
  )

proc validateEnvironment*[M, S](env: WorldEnvironment[M, S]): seq[EnvSetupIssue] =
  ## Structural & staging audit: grounded marks, camera keep-out clearance, and sightline checks.
  for m in M:
    let mk = env.marks[m]
    if not isFinite(mk.position.rawVec3):
      raise newException(ValueError, "Nonfinite mark " & mk.name)
    if mk.grounded:
      let groundY = env.heightAt(mk.position.rawVec3[0], mk.position.rawVec3[2])
      if abs(mk.position.rawVec3[1] - groundY) > 0.25'f32:
        result.add EnvSetupIssue(
          setupName: mk.name,
          kind: "ungroundedMark",
          detail: "Mark Y=" & $mk.position.rawVec3[1] & " deviates from floor Y=" & $groundY,
        )
  for s in S:
    let cfg = env.setups[s]
    if cfg.mm <= 0'f32 or cfg.stop <= 0'f32 or cfg.durationSec <= 0'f32:
      raise newException(ValueError, "Invalid optical or timing setup for " & cfg.name)
    for frac in [0.0'f32, 0.5'f32, 1.0'f32]:
      let cam = env.setupCameraAt(s, cfg.durationSec * frac)
      let floorY = env.heightAt(cam.eye.rawVec3[0], cam.eye.rawVec3[2])
      if cam.eye.rawVec3[1] < floorY + 0.05'f32:
        result.add EnvSetupIssue(
          setupName: cfg.name,
          kind: "belowFloor",
          detail: "Camera eye below floor at t=" & $(cfg.durationSec * frac),
        )
      for ko in env.keepOuts:
        let dx = cam.eye.rawVec3[0] - ko.center[0]
        let dz = cam.eye.rawVec3[2] - ko.center[2]
        let dist = sqrt(dx * dx + dz * dz)
        if dist < ko.radius + 0.12'f32:
          result.add EnvSetupIssue(
            setupName: cfg.name,
            kind: "cameraInKeepOut",
            detail: "Camera intersects keepOut '" & ko.name & "' (dist=" & $dist & "m)",
          )
        let aimTarget = env.marks[cfg.aimMark].position.rawVec3 + cfg.aimOffset
        let targetDx = aimTarget[0] - ko.center[0]
        let targetDz = aimTarget[2] - ko.center[2]
        let targetDistToKo = sqrt(targetDx * targetDx + targetDz * targetDz)
        if targetDistToKo > ko.radius * 1.05'f32:
          let lineDist = segmentDist2D(cam.eye.rawVec3, aimTarget, ko.center)
          if lineDist < ko.radius * 0.72'f32:
            result.add EnvSetupIssue(
              setupName: cfg.name,
              kind: "sightlineBlocked",
              detail: "Sightline to '" & env.marks[cfg.aimMark].name & "' clipped by '" & ko.name & "'",
            )

# ---------------------------------------------------------------------------
# Exposure Rendering & Multi-Setup Edit Composition
# ---------------------------------------------------------------------------

func lightFlicker(l: EnvLight, sec: float32): float32 {.inline.} =
  if l.flickerAmp <= 0'f32 or l.flickerHz <= 0'f32: return 1'f32
  let w = float32(2.0 * PI) * l.flickerHz * sec + l.phase
  let wave = 0.55'f32 * sin(w) + 0.30'f32 * sin(w * 2.17'f32 + 1.3'f32) + 0.15'f32 * sin(w * 3.71'f32 - 0.7'f32)
  max(0.2'f32, 1'f32 + l.flickerAmp * wave)

func defaultEnvLiveControl*(): EnvLiveControl =
  EnvLiveControl(
    sunShiftX: 0'f32,
    sunShiftZ: 0'f32,
    sunPower: 1'f32,
    practicalPower: 1'f32,
    dustScale: 1'f32,
    waterDeltaY: 0'f32,
    windScale: 1'f32,
    exposureScale: 1'f32,
  )

proc openAir*(c: EnvClimate; sky: Environment = nil): OpenAir =
  ## Clouds and distance haze for a climate. Without a sky function the climate's
  ## own `skyHorizon` and `skyZenith` make the sky.
  airOver(if sky == defaultEnvSky: nil else: sky, c.sunDir, c.sunColor, c.skyHorizon, c.skyZenith,
    c.wind, c.clouds, c.extinction, c.visibility)

func daylightClimate*(ahead = vec3(0, 0, -1)): EnvClimate =
  ## Clear daylight for a scene that names no look. The sun stands to the left
  ## and a little behind what a lens facing `ahead` sees, so shapes have a shadow side.
  let front = unit(vec3(ahead[0], 0, ahead[2]))
  let left = vec3(front[2], 0, -front[0])
  result = defaultEnvClimate()
  result.sunDir = unit(left * 0.88'f32 + front * 0.30'f32 + vec3(0, 0.62, 0))
  result.sunColor = vec3(11.0, 9.6, 8.0)
  result.sunKelvin = 5200
  result.sunDiameterDeg = 0.9
  result.skyHorizon = vec3(0.72, 0.68, 0.62)
  result.skyZenith = vec3(0.15, 0.27, 0.50)
  result.film = fmAgX
  result.bounces = 4
  result.exposure = 0.92
  result.bloom = 0.035
  result.halation = 0.012
  result.grain = 0.006
  result.vignette = 0.16

proc dressedPieces[M, S](env: WorldEnvironment[M, S]): seq[Piece] =
  ## The world's still pieces with wear, and land around its terrain. Kept.
  if env.dressed.count != env.staticPieces.len:
    var art = Sculpture(pieces: env.staticPieces)
    art.pieces.add landAround(env.staticPieces, env.heightFn, env.climate.waterLevel)
    var still: Steady
    var probe: MeshProbe
    still.observe(probe, art)
    art.liven(still)
    env.dressed = (env.staticPieces.len, art.pieces)
  env.dressed.pieces

proc renderLive*[M, S](env: WorldEnvironment[M, S], setup: S, t: Tick,
                       ctrl: EnvLiveControl, localSecOverride = -1'f32): Exposure =
  ## Compose an Exposure while modulating physical causes LIVE on the 48 kHz clock:
  ## shifts sun & volumetric light shaft, scales fog/dust density, flares practical braziers/hearth,
  ## raises/lowers standing rainwater/swamp water, and scales wind without rebuilding static geometry!
  let cfg = env.setups[setup]
  let worldSec = float32(int64(t)) / 48000'f32
  let camSec = if localSecOverride >= 0'f32: localSecOverride else: worldSec
  let cam = env.setupCameraAt(setup, camSec)

  result = composeShot(t, cam.eye, cam.aim, degrees(cam.fovDeg))
  let sky = if env.skyFn != nil: env.skyFn else: defaultEnvSky
  var c = env.climate
  let sunPower = max(0'f32, ctrl.sunPower)
  let pracPower = max(0'f32, ctrl.practicalPower)
  let dustScale = max(0'f32, ctrl.dustScale)
  let windScale = max(0'f32, ctrl.windScale)
  let expScale = max(0.05'f32, ctrl.exposureScale)

  # Shift directional sun vector coherently with lateral shaft offset
  if abs(ctrl.sunShiftX) > 1e-5'f32 or abs(ctrl.sunShiftZ) > 1e-5'f32:
    let shifted = c.sunDir + vec3(ctrl.sunShiftX * 0.145'f32, 0'f32, ctrl.sunShiftZ * 0.145'f32)
    if length(shifted) > 1e-4'f32:
      c.sunDir = unit(shifted)
  c.sunColor = c.sunColor * sunPower
  c.dust = clamp(c.dust * dustScale, 0'f32, 5'f32)
  c.wind = c.wind * windScale
  if classify(c.waterLevel) notin {fcNan, fcInf, fcNegInf}:
    c.waterLevel += ctrl.waterDeltaY

  result.light.illuminate(
    sunlight(Direction[World](c.sunDir), c.sunColor, degrees(c.sunDiameterDeg)),
    sky, c.bounces)
  result.light.film = c.film
  result.light.exposure = c.exposure * cfg.exposureScale * expScale
  result.light.focus = cam.focusM
  result.light.aperture = cam.apertureM
  result.light.stratifyLens = true
  result.light.bloom = c.bloom
  result.light.halation = c.halation
  result.light.grain = c.grain
  result.light.vignette = c.vignette
  result.light.extinction = c.extinction * dustScale
  result.light.hazeStart = c.hazeStart
  result.light.contactRange = c.contactRange
  result.light.spectral = c.spectral
  result.light.sunKelvin = c.sunKelvin
  result.light.horizon = c.skyHorizon
  result.light.zenith = c.skyZenith
  result.light.bounceSky = c.bounces > 0
  if not env.pristine:
    c.extinction = result.light.extinction
    result.light.openAir = c.openAir(sky)
    result.art.camera.farM = max(result.art.camera.farM, farSight)
  result.light.shadeReflections = true
  case cfg.lensKind
  of EnvLensKind.thin: discard
  of EnvLensKind.cooke40:
    result.light.opticalLens = cookeTriplet40mm(fNumber = cfg.stop)
    result.light.sensorHeightMm = cfg.gateMm
  of EnvLensKind.doubleGauss50:
    result.light.opticalLens = doubleGauss50mm(fNumber = cfg.stop)
    result.light.sensorHeightMm = cfg.gateMm
  of EnvLensKind.anamorphic50:
    result.light.opticalLens = anamorphic50mm(fNumber = cfg.stop)
    result.light.sensorHeightMm = cfg.gateMm

  if env.air.enabled:
    result.light.air = mist(
      env.air.low, env.air.high,
      env.air.extinction * dustScale, env.air.ambient,
      env.air.resolution, metres(env.air.step),
      env.air.albedo, env.air.modulation)
    result.light.air.sunScatter = env.air.sunScatter

  for idx, l in env.lights:
    let flk = lightFlicker(l, worldSec)
    case l.kind
    of EnvLightKind.spot:
      let isHeroSun = (idx == 0) or ("Sun" in l.name) or ("canopy" in l.name)
      let scale = if isHeroSun: sunPower else: 1'f32
      let pos = if isHeroSun:
                  worldPoint(l.position.rawVec3[0] + ctrl.sunShiftX,
                             l.position.rawVec3[1],
                             l.position.rawVec3[2] + ctrl.sunShiftZ)
                else: l.position
      result.light.air.spotlight(
        pos, l.target, l.power * (flk * scale),
        degrees(l.angleDeg), l.softness, metres(l.radius))
    of EnvLightKind.point:
      let isBounce = ("Bounce" in l.name)
      let scale = if isBounce: sunPower else: pracPower
      result.light.air.pointLight(l.position, l.power * (flk * scale), metres(l.radius))

  if env.staticPieces.len > 0:
    result.art.pieces = if env.pristine: env.staticPieces else: env.dressedPieces
    if abs(ctrl.waterDeltaY) > 1e-5'f32 or abs(pracPower - 1'f32) > 1e-3'f32:
      for p in result.art.pieces.mitems:
        let idStr = string(p.id)
        if abs(ctrl.waterDeltaY) > 1e-5'f32 and ("rainwater" in idStr or "swampWater" in idStr):
          p.toWorld.cols[3][1] += ctrl.waterDeltaY
        if abs(pracPower - 1'f32) > 1e-3'f32 and ("ember" in idStr or "Hearth" in idStr):
          p.finish.glow = p.finish.glow * pracPower

  if env.liveFn != nil:
    env.liveFn(result.art, c, t)

proc renderSetup*[M, S](env: WorldEnvironment[M, S], setup: S, t: Tick,
                        localSecOverride = -1'f32): Exposure =
  ## Compose a complete Exposure for any named camera setup on the shared 48 kHz world clock.
  env.renderLive(setup, t, defaultEnvLiveControl(), localSecOverride)

proc setupComposition*[M, S](env: WorldEnvironment[M, S], setup: S): Composition =
  result = proc(t: Tick): Exposure =
    env.renderSetup(setup, t)

proc multiSetupSequence*[M, S](env: WorldEnvironment[M, S],
    cuts: seq[tuple[setup: S, durationSec: float32]]): Composition =
  ## Sequence multiple camera setups on one continuous 48 kHz world clock.
  ## Dust motes, vines, torches, and ambient acoustics stay seamless across cuts.
  if cuts.len == 0:
    raise newException(ValueError, "Expected at least one cut in multiSetupSequence")
  for cut in cuts:
    if cut.durationSec <= 0'f32 or not isFinite(cut.durationSec):
      raise newException(ValueError, "Each cut duration must be positive")
  let savedCuts = cuts
  result = proc(t: Tick): Exposure =
    let sec = max(0'f32, float32(int64(t)) / 48000'f32)
    var acc = 0'f32
    for i, cut in savedCuts:
      if sec < acc + cut.durationSec or i == savedCuts.high:
        return env.renderSetup(cut.setup, t, localSecOverride = sec - acc)
      acc += cut.durationSec
    env.renderSetup(savedCuts[^1].setup, t, localSecOverride = 0'f32)

proc buildAmbientStage*[M, S](env: WorldEnvironment[M, S], setup: S,
                              durationSec: float32): SoundStage =
  ## Emit deterministic 48 kHz spatialized ambient & drip cues tied to the live camera listener.
  let durTick = Tick(int64(round(durationSec * 48000'f32)))
  result = soundStage(durTick)
  let stepSec = 0.25'f32
  let steps = max(1, int(ceil(durationSec / stepSec)))
  let windMag = length(env.climate.wind)
  for i in 0..<steps:
    let s = min(durationSec - 0.01'f32, float32(i) * stepSec)
    let t = Tick(int64(round(s * 48000'f32)))
    let cam = env.setupCameraAt(setup, s)
    let mic = listener(cam.eye, cam.aim)
    let airOrigin = worldPoint(cam.eye.rawVec3[0], cam.eye.rawVec3[1] + 2.0'f32, cam.eye.rawVec3[2] - 2.0'f32)
    result.control("cavernAir", t, env.sound.airGain * (0.85'f32 + 0.15'f32 * sin(s * 0.9'f32)), mic, airOrigin)
    if env.sound.windGain > 0'f32 and windMag > 0'f32:
      result.control("windBed", t, env.sound.windGain * clamp(windMag * 0.35'f32, 0.1'f32, 1.0'f32), mic, airOrigin)

  if env.sound.dripRateHz > 0'f32:
    var seed = env.sound.seed xor 0x9e3779b9'u32
    var tSec = 0.35'f32
    while tSec < durationSec - 0.15'f32:
      seed = seed * 1664525'u32 + 1013904223'u32
      let u1 = float32((seed shr 8) and 0xFFFF'u32) / 65535'f32
      seed = seed * 1664525'u32 + 1013904223'u32
      let u2 = float32((seed shr 8) and 0xFFFF'u32) / 65535'f32
      let cam = env.setupCameraAt(setup, tSec)
      let mic = listener(cam.eye, cam.aim)
      let dripPos = worldPoint((u1 - 0.5'f32) * 5.2'f32, 0.05'f32, (u2 - 0.5'f32) * 6.5'f32 - 1.0'f32)
      let tTick = Tick(int64(round(tSec * 48000'f32)))
      result.impact("stoneDrip", tTick, 0.25'f32 + 0.45'f32 * u1, mic, dripPos)
      tSec += (0.55'f32 + 0.9'f32 * u2) / env.sound.dripRateHz

# ---------------------------------------------------------------------------
# Reusable Architectural & Natural Motifs (Shared across Temple, Dagobah, Arrakis)
# ---------------------------------------------------------------------------

func fract(x: float32): float32 {.inline.} = x - floor(x)

func motifHash(ix, iz: int, seed: uint32): float32 {.inline.} =
  var h = uint32(ix) * 374761393'u32 xor uint32(iz) * 668265263'u32 xor (seed * 2246822519'u32)
  h = (h xor (h shr 13)) * 1274126177'u32
  float32((h xor (h shr 16)) and 0x00FFFFFF'u32) / 16777215'f32

proc addFlagstoneFloor*(art: var Sculpture, parent: Mount, prefix: string,
                        cols, rows: int, tileW, tileD, thickness: float32,
                        originX, originZ, baseY: float32,
                        finish: Finish, trapFinish: Finish,
                        trapMask: proc(ix, iz: int): bool {.closure.} = nil,
                        gap = 0.018'f32, wear = 0.65'f32, seed = 409'u32) =
  ## Procedural weathered flagstone pavement with individual beveled slabs,
  ## dark recessed mortar subfloor (zero sky leaks!), subtle settlement/tilt,
  ## and optional raised pressure-plate trap tiles.
  let totalW = float32(cols) * tileW + 0.4'f32
  let totalD = float32(rows) * tileD + 0.4'f32
  let mortarBed = blockMesh(vec3(totalW, 0.16'f32, totalD))
  let mortarMat = enamel(vec3(0.035, 0.032, 0.028), roughness = 0.92'f32)
  art.put(parent, prefix & "_subfloor", mortarBed, mortarMat,
          moveBy(originX + float32(cols) * tileW * 0.5'f32, baseY - 0.115'f32,
                 originZ + float32(rows) * tileD * 0.5'f32))

  let slab = blockMesh(vec3(tileW - gap, thickness, tileD - gap), bevel = metres(min(tileW, tileD) * 0.042'f32), segments = 2)
  for iz in 0..<rows:
    for ix in 0..<cols:
      let h0 = motifHash(ix, iz, seed)
      let h1 = motifHash(ix + 17, iz - 9, seed + 19'u32)
      let h2 = motifHash(ix - 31, iz + 23, seed + 47'u32)
      let isTrap = trapMask != nil and trapMask(ix, iz)
      let cx = originX + (float32(ix) + 0.5'f32) * tileW + (h0 - 0.5'f32) * gap * 0.45'f32
      let cz = originZ + (float32(iz) + 0.5'f32) * tileD + (h1 - 0.5'f32) * gap * 0.45'f32
      let settleY = (h2 - 0.5'f32) * 0.022'f32 * wear + (if isTrap: 0.026'f32 else: 0'f32)
      let tiltX = (h0 - 0.5'f32) * 0.032'f32 * wear
      let tiltZ = (h1 - 0.5'f32) * 0.032'f32 * wear
      let mat = if isTrap: trapFinish else: finish
      let pose = moveBy(cx, baseY - thickness * 0.5'f32 + settleY, cz) *
                 pitch(radians(tiltX)) * roll(radians(tiltZ))
      art.put(parent, prefix & "_" & $ix & "_" & $iz, slab, mat, pose)

proc addSteppedAshlarWall*(art: var Sculpture, parent: Mount, prefix: string,
                           lengthM, heightM, thicknessM: float32,
                           courses, blocksPerCourse: int,
                           finish: Finish, pose: Pose,
                           reliefDepth = 0.035'f32, seed = 911'u32) =
  ## Staggered dry-stone ashlar masonry wall with recessed dark mortar backing
  ## so stone joints read as crisp shadowed crevices with zero sky leaks.
  let wallMount = parent.child(prefix, pose)
  let backing = blockMesh(vec3(lengthM + 0.5'f32, heightM + 0.4'f32, thicknessM * 0.45'f32))
  let mortarMat = enamel(vec3(0.032, 0.028, 0.024), roughness = 0.94'f32)
  art.put(wallMount, "mortarBack", backing, mortarMat,
          moveBy(0, heightM * 0.5'f32, -thicknessM * 0.30'f32))

  let courseH = heightM / float32(courses)
  let blockL = lengthM / float32(blocksPerCourse)
  let unitBlock = blockMesh(vec3(blockL - 0.014'f32, courseH - 0.012'f32, thicknessM),
                            bevel = metres(0.018'f32), segments = 2)
  for cy in 0..<courses:
    let stagger = if (cy and 1) == 1: 0.45'f32 * blockL else: 0'f32
    let y = (float32(cy) + 0.5'f32) * courseH
    for bx in 0..<blocksPerCourse:
      let h0 = motifHash(bx, cy, seed)
      let h1 = motifHash(bx + 13, cy + 7, seed + 37'u32)
      var x = -lengthM * 0.5'f32 + (float32(bx) + 0.5'f32) * blockL + stagger
      if x > lengthM * 0.5'f32 - blockL * 0.25'f32: x -= lengthM
      let zJitter = (h0 - 0.5'f32) * reliefDepth
      let yawJ = (h1 - 0.5'f32) * 0.018'f32
      art.put(wallMount, "b_" & $cy & "_" & $bx, unitBlock, finish,
              moveBy(x, y, zJitter) * yaw(radians(yawJ)))

proc addCarvedColumn*(art: var Sculpture, parent: Mount, keepOuts: var seq[KeepOut],
                      name: string, x, baseY, z, heightM, radiusM: float32,
                      stoneFinish, trimFinish: Finish, seed = 313'u32) =
  ## Monumental carved stone column (stepped plinth + tapered/banded drums + capital)
  ## that automatically registers its physical KeepOut obstacle for camera & actor blocking!
  keepOuts.add KeepOut(name: name, center: vec3(x, baseY, z), radius: radiusM * 1.28'f32)
  let colMount = parent.child(name, moveBy(x, baseY, z))
  let plinthH = heightM * 0.11'f32
  let capH = heightM * 0.12'f32
  let shaftH = heightM - plinthH - capH

  # Stepped Mayan/Chachapoyan square plinth
  let p1 = blockMesh(vec3(radiusM * 2.55'f32, plinthH * 0.55'f32, radiusM * 2.55'f32), bevel = metres(0.025'f32))
  let p2 = blockMesh(vec3(radiusM * 2.18'f32, plinthH * 0.45'f32, radiusM * 2.18'f32), bevel = metres(0.022'f32))
  art.put(colMount, "plinthBase", p1, stoneFinish, moveBy(0, plinthH * 0.275'f32, 0))
  art.put(colMount, "plinthStep", p2, trimFinish, moveBy(0, plinthH * 0.775'f32, 0))

  # Stacked carved drums with subtle twist/offset & horizontal relief bands
  const drums = 5
  let drumH = shaftH / float32(drums)
  for i in 0..<drums:
    let f0 = float32(i) / float32(drums)
    let f1 = float32(i + 1) / float32(drums)
    let r0 = radiusM * lerp(1.03'f32, 0.86'f32, f0)
    let r1 = radiusM * lerp(1.03'f32, 0.86'f32, f1)
    let h0 = motifHash(i, 1, seed)
    let h1 = motifHash(i, 2, seed + 53'u32)
    let drum = revolve(@[
      (r0 * 0.96'f32, 0'f32),
      (r0, drumH * 0.06'f32),
      (r0 * 1.035'f32, drumH * 0.14'f32),
      (r0 * 0.985'f32, drumH * 0.20'f32),
      (lerp(r0, r1, 0.5'f32), drumH * 0.50'f32),
      (r1 * 0.985'f32, drumH * 0.80'f32),
      (r1 * 1.03'f32, drumH * 0.88'f32),
      (r1, drumH * 0.95'f32),
      (r1 * 0.96'f32, drumH),
    ], sides = 16)
    let y = plinthH + float32(i) * drumH
    art.put(colMount, "drum_" & $i, drum, (if (i and 1) == 1: trimFinish else: stoneFinish),
            moveBy((h0 - 0.5'f32) * 0.016'f32, y, (h1 - 0.5'f32) * 0.016'f32) *
            yaw(radians((h0 - 0.5'f32) * 0.25'f32)))

  # Stepped corbel capital
  let c1 = blockMesh(vec3(radiusM * 2.15'f32, capH * 0.45'f32, radiusM * 2.15'f32), bevel = metres(0.022'f32))
  let c2 = blockMesh(vec3(radiusM * 2.60'f32, capH * 0.55'f32, radiusM * 2.60'f32), bevel = metres(0.026'f32))
  art.put(colMount, "capLow", c1, trimFinish, moveBy(0, plinthH + shaftH + capH * 0.225'f32, 0))
  art.put(colMount, "capTop", c2, stoneFinish, moveBy(0, plinthH + shaftH + capH * 0.725'f32, 0))

proc addOculusCeiling*(art: var Sculpture, parent: Mount, name: string,
                       widthM, depthM, ceilingY, slabThick: float32,
                       centerX, centerZ: float32,
                       oculusX, oculusZ, oculusW, oculusD: float32,
                       stoneFinish, rimFinish: Finish) =
  ## Solid stone temple roof with a real physical carved rectangular oculus aperture
  ## so volumetric light shafts and sunlight stream through actual geometry!
  let m = parent.child(name, moveBy(0, ceilingY, 0))
  let minX = centerX - widthM * 0.5'f32
  let maxX = centerX + widthM * 0.5'f32
  let minZ = centerZ - depthM * 0.5'f32
  let maxZ = centerZ + depthM * 0.5'f32
  let ox0 = oculusX - oculusW * 0.5'f32
  let ox1 = oculusX + oculusW * 0.5'f32
  let oz0 = oculusZ - oculusD * 0.5'f32
  let oz1 = oculusZ + oculusD * 0.5'f32

  template slabRect(id: string, x0, x1, z0, z1: float32) =
    if x1 - x0 > 0.05'f32 and z1 - z0 > 0.05'f32:
      let mesh = blockMesh(vec3(x1 - x0, slabThick, z1 - z0), bevel = metres(0.02'f32))
      art.put(m, id, mesh, stoneFinish, moveBy((x0 + x1) * 0.5'f32, slabThick * 0.5'f32, (z0 + z1) * 0.5'f32))

  # 4 slabs framing the real open skylight shaft
  slabRect("northSlab", minX, maxX, minZ, oz0)
  slabRect("southSlab", minX, maxX, oz1, maxZ)
  slabRect("westSlab", minX, ox0, oz0, oz1)
  slabRect("eastSlab", ox1, maxX, oz0, oz1)

  # Carved coffered shaft collar rising above the oculus opening (shapes crisp light beam!)
  let collarH = 1.15'f32
  let collarT = 0.28'f32
  let collarNS = blockMesh(vec3(oculusW + collarT * 2, collarH, collarT), bevel = metres(0.024'f32))
  let collarEW = blockMesh(vec3(collarT, collarH, oculusD), bevel = metres(0.024'f32))
  art.put(m, "collarN", collarNS, rimFinish, moveBy(oculusX, collarH * 0.45'f32, oz0 - collarT * 0.5'f32))
  art.put(m, "collarS", collarNS, rimFinish, moveBy(oculusX, collarH * 0.45'f32, oz1 + collarT * 0.5'f32))
  art.put(m, "collarW", collarEW, rimFinish, moveBy(ox0 - collarT * 0.5'f32, collarH * 0.45'f32, oculusZ))
  art.put(m, "collarE", collarEW, rimFinish, moveBy(ox1 + collarT * 0.5'f32, collarH * 0.45'f32, oculusZ))

proc buildHangingVines*(anchors: openArray[tuple[pos: Vec3, length, rRoot, rTip: float32]],
                        wind: Vec3, timeSec: float32, seed = 701'u32): Mesh =
  ## Live Embree 4 curve mesh for hanging jungle vines, roots, or Spanish moss
  ## swaying gently with the environment's wind field on the 48 kHz clock.
  var strands = newSeqOfCap[Strand](anchors.len)
  const segs = 10
  for idx, a in anchors:
    var pts = newSeq[Vec3](segs)
    let h0 = motifHash(idx, 1, seed)
    let h1 = motifHash(idx, 2, seed + 17'u32)
    let phase = h0 * float32(2.0 * PI)
    let freq = 0.85'f32 + 0.55'f32 * h1
    let sway = (0.04'f32 + 0.14'f32 * length(wind)) * sin(timeSec * freq + phase)
    let curl = 0.05'f32 + 0.09'f32 * h0
    for j in 0..<segs:
      let v = float32(j) / float32(segs - 1)
      let bend = v * v
      let wx = wind[0] * 0.18'f32 * bend + sway * bend + curl * sin(v * 5.2'f32 + phase) * v
      let wz = wind[2] * 0.18'f32 * bend + sway * 0.45'f32 * bend + curl * cos(v * 4.7'f32 + phase) * v
      pts[j] = vec3(a.pos[0] + wx, a.pos[1] - a.length * v, a.pos[2] + wz)
    strands.add Strand(
      points: pts,
      rRoot: a.rRoot,
      rTip: a.rTip,
      strandId: h0,
      exposure: 0.65'f32 + 0.35'f32 * h1,
    )
  buildCurveMesh(strands, radiusFloor = 0.0012'f32)

proc buildCobwebStrands*(anchors: openArray[tuple[a, b: Vec3, sag: float32]],
                         wind: Vec3, timeSec: float32, seed = 1801'u32): Mesh =
  ## Delicate backlit spiderweb / ancient dust-thread catenaries between stone corners & vines.
  var strands = newSeqOfCap[Strand](anchors.len)
  const segs = 8
  for idx, c in anchors:
    var pts = newSeq[Vec3](segs)
    let h = motifHash(idx, 3, seed)
    let phase = h * float32(2.0 * PI)
    let flutter = (0.004'f32 + 0.016'f32 * length(wind)) * sin(timeSec * (1.8'f32 + h) + phase)
    for j in 0..<segs:
      let u = float32(j) / float32(segs - 1)
      let bell = 4'f32 * u * (1'f32 - u)
      var p = lerp(c.a, c.b, u)
      p[1] -= c.sag * bell
      p[0] += flutter * bell
      p[2] += flutter * 0.6'f32 * bell
      pts[j] = p
    strands.add Strand(
      points: pts,
      rRoot: 0.0014'f32,
      rTip: 0.0011'f32,
      strandId: h,
      exposure: 0.95'f32,
    )
  buildCurveMesh(strands, radiusFloor = 0.0008'f32)

proc buildDustMotes*(centerBottom, centerTop: Vec3, radiusBottom, radiusTop: float32,
                     count: int, timeSec: float32, wind: Vec3,
                     minRad = 0.0028'f32, maxRad = 0.0075'f32, seed = 2027'u32): Mesh =
  ## Real 3D suspended dust motes drifting inside a volumetric sunbeam cone on the 48 kHz clock!
  ## Each mote is a tiny 4-triangle octahedron/tetrahedron catching golden light & out-of-focus bokeh.
  if count <= 0: return Mesh()
  var verts = newSeqOfCap[Point[Local]](count * 4)
  var norms = newSeqOfCap[Normal[Local]](count * 4)
  var tris = newSeqOfCap[array[3, int32]](count * 4)
  var uvs = newSeqOfCap[array[2, float32]](count * 4)
  var vary = newSeqOfCap[Vec3](count * 4)

  let axis = centerTop - centerBottom
  let n0 = Normal[Local](unit(vec3(0'f32, 1'f32, 0'f32)))
  let n1 = Normal[Local](unit(vec3(-0.87'f32, -0.5'f32, 0.5'f32)))
  let n2 = Normal[Local](unit(vec3(0.87'f32, -0.5'f32, 0.5'f32)))
  let n3 = Normal[Local](unit(vec3(0'f32, -0.5'f32, -1'f32)))
  for i in 0..<count:
    let h0 = motifHash(i, 1, seed)
    let h1 = motifHash(i, 2, seed + 13'u32)
    let h2 = motifHash(i, 3, seed + 29'u32)
    let h3 = motifHash(i, 4, seed + 61'u32)
    let vFrac = fract(h0 + timeSec * (0.015'f32 + 0.025'f32 * h3) * (if (i and 1) == 0: 1'f32 else: -0.6'f32))
    let rad = sqrt(h1) * lerp(radiusBottom, radiusTop, vFrac)
    let ang = h2 * float32(2.0 * PI) + timeSec * (0.18'f32 + 0.35'f32 * h3) * (if (i and 2) == 0: 1'f32 else: -1'f32)
    let swirlX = 0.06'f32 * sin(timeSec * (0.7'f32 + h1) + h2 * 6.28'f32) + wind[0] * 0.05'f32 * sin(timeSec * 0.5'f32 + h0 * 6.28'f32)
    let swirlZ = 0.06'f32 * cos(timeSec * (0.6'f32 + h2) + h0 * 6.28'f32) + wind[2] * 0.05'f32 * cos(timeSec * 0.5'f32 + h1 * 6.28'f32)
    let pos = centerBottom + axis * vFrac + vec3(cos(ang) * rad + swirlX, 0'f32, sin(ang) * rad + swirlZ)
    let r = lerp(minRad, maxRad, h3 * h3)
    let base = int32(verts.len)
    verts.add localPoint(pos[0], pos[1] + r, pos[2])
    verts.add localPoint(pos[0] - r * 0.87'f32, pos[1] - r * 0.5'f32, pos[2] + r * 0.5'f32)
    verts.add localPoint(pos[0] + r * 0.87'f32, pos[1] - r * 0.5'f32, pos[2] + r * 0.5'f32)
    verts.add localPoint(pos[0], pos[1] - r * 0.5'f32, pos[2] - r)
    norms.add n0
    norms.add n1
    norms.add n2
    norms.add n3
    for _ in 0..<4:
      uvs.add [h0, h1]
      vary.add [h2, h3, vFrac]
    tris.add [base, base + 1, base + 2]
    tris.add [base, base + 2, base + 3]
    tris.add [base, base + 3, base + 1]
    tris.add [base + 1, base + 3, base + 2]

  result = Mesh(vertices: verts, normals: norms, triangles: tris, uv: uvs, varying: vary)
  result.validate()

# ---------------------------------------------------------------------------
# Programmatic Realism Geometry: Fractured Masonry, Puddles, Roots & Ferns
# ---------------------------------------------------------------------------

proc weatheredBlock*(size: Vec3, chipAmp = 0.012'f32, roughAmp = 0.006'f32,
                     sub = 4, seed = 101'u32): Mesh =
  ## Watertight subdivided stone block with organic 3D edge spalling, corner chipping,
  ## and chiseled face irregularity. Every silhouette edge breaks away from flat CG boxes.
  let n = max(2, sub)
  let stride = n + 1
  let vertsPerFace = stride * stride
  var verts = newSeqOfCap[Point[Local]](6 * vertsPerFace)
  var uvs = newSeqOfCap[array[2, float32]](6 * vertsPerFace)
  var tris = newSeqOfCap[array[3, int32]](6 * n * n * 2)

  let hx = size[0] * 0.5'f32
  let hy = size[1] * 0.5'f32
  let hz = size[2] * 0.5'f32
  let minDim = min(size[0], min(size[1], size[2]))
  let chip = min(chipAmp, minDim * 0.14'f32)
  let rough = min(roughAmp, minDim * 0.08'f32)
  let seedOff = vec3(float32(seed mod 97'u32) * 1.37'f32,
                     float32((seed div 97'u32) mod 89'u32) * 1.91'f32,
                     float32((seed div 8633'u32) mod 79'u32) * 2.23'f32)

  func displaceCorner(raw: Vec3): Vec3 =
    let nx = abs(raw[0]) / max(hx, 1e-4'f32)
    let ny = abs(raw[1]) / max(hy, 1e-4'f32)
    let nz = abs(raw[2]) / max(hz, 1e-4'f32)
    # Count how close to edges/corners (sum of two largest normalized coords approaches 2.0)
    let edgeAB = max(nx + ny, max(ny + nz, nx + nz))
    let edgeMask = smoothstep(1.52'f32, 1.96'f32, edgeAB)
    let cornerMask = smoothstep(2.45'f32, 2.95'f32, nx + ny + nz)
    let q = raw * 3.8'f32 + seedOff
    let fLarge = fbm3(q, 3, seed = seed)
    let fChip = ridged3(q * 2.15'f32 + vec3(3.1'f32, -1.7'f32, 2.4'f32), 3, seed = seed + 37'u32)
    # Bevel + irregular spalling pulls edges/corners organically inward!
    let inward = (edgeMask * (0.35'f32 + 0.95'f32 * fChip) + cornerMask * 0.65'f32 * fChip) * chip
    let dirIn = unit(vec3(
      (if raw[0] >= 0: 1'f32 else: -1'f32) * smoothstep(0.65'f32, 1.0'f32, nx),
      (if raw[1] >= 0: 1'f32 else: -1'f32) * smoothstep(0.65'f32, 1.0'f32, ny),
      (if raw[2] >= 0: 1'f32 else: -1'f32) * smoothstep(0.65'f32, 1.0'f32, nz),
    ))
    let jitter = vec3(
      fbm3(q * 1.4'f32 + vec3(1.1'f32, 0'f32, 0'f32), 2, seed = seed + 71'u32),
      fbm3(q * 1.4'f32 + vec3(0'f32, 2.3'f32, 0'f32), 2, seed = seed + 107'u32),
      fbm3(q * 1.4'f32 + vec3(0'f32, 0'f32, 3.7'f32), 2, seed = seed + 149'u32),
    ) * (rough * (1.0'f32 - edgeMask * 0.4'f32))
    raw - dirIn * (inward + max(0'f32, fLarge) * rough * 0.35'f32) + jitter

  # 6 outward-oriented faces: (+X, -X, +Y, -Y, +Z, -Z)
  let faceFrames = [
    (vec3(hx, 0, 0), vec3(0, 0, -hz), vec3(0, hy, 0)),
    (vec3(-hx, 0, 0), vec3(0, 0, hz), vec3(0, hy, 0)),
    (vec3(0, hy, 0), vec3(hx, 0, 0), vec3(0, 0, -hz)),
    (vec3(0, -hy, 0), vec3(hx, 0, 0), vec3(0, 0, hz)),
    (vec3(0, 0, hz), vec3(hx, 0, 0), vec3(0, hy, 0)),
    (vec3(0, 0, -hz), vec3(-hx, 0, 0), vec3(0, hy, 0)),
  ]
  for faceIdx, frame in faceFrames:
    let base = int32(verts.len)
    for iv in 0..n:
      let v = float32(iv) / float32(n)
      let sv = v * 2'f32 - 1'f32
      for iu in 0..n:
        let u = float32(iu) / float32(n)
        let su = u * 2'f32 - 1'f32
        let raw = frame[0] + frame[1] * su + frame[2] * sv
        verts.add Point[Local](displaceCorner(raw))
        uvs.add [u, v]
    for iv in 0..<n:
      for iu in 0..<n:
        let a = base + int32(iv * stride + iu)
        let b = a + 1
        let c = a + int32(stride)
        let d = c + 1
        tris.add [a, b, d]
        tris.add [a, d, c]

  # Compute crisp area-weighted vertex normals per face
  var acc = newSeq[Vec3](verts.len)
  for t in tris:
    let p0 = verts[t[0]].rawVec3
    let p1 = verts[t[1]].rawVec3
    let p2 = verts[t[2]].rawVec3
    let fn = cross(p1 - p0, p2 - p0)
    acc[t[0]] = acc[t[0]] + fn
    acc[t[1]] = acc[t[1]] + fn
    acc[t[2]] = acc[t[2]] + fn
  var norms = newSeq[Normal[Local]](verts.len)
  for i, a in acc:
    let l = length(a)
    norms[i] = Normal[Local](if l > 1e-8'f32: a * (1'f32 / l) else: vec3(0, 1, 0))

  result = Mesh(vertices: verts, normals: norms, triangles: tris, uv: uvs)
  result.validate()

proc addWeatheredFlagstoneFloor*(art: var Sculpture, parent: Mount, prefix: string,
                                 cols, rows: int, tileW, tileD, thickness: float32,
                                 originX, originZ, baseY: float32,
                                 finish, trapFinish: Finish,
                                 puddleFinish: Finish,
                                 waterLevel: float32 = NaN,
                                 trapMask: proc(ix, iz: int): bool {.closure.} = nil,
                                 gap = 0.024'f32, wear = 0.85'f32, seed = 409'u32) =
  ## Programmatic-realism stone floor: pool of 8 fractured/chipped stone slabs with
  ## silt/mud mortar bed, organic subsidence hollows, raised trap plates, and
  ## automatic standing rainwater puddles wherever subsidence dips below `waterLevel`!
  let totalW = float32(cols) * tileW + 0.5'f32
  let totalD = float32(rows) * tileD + 0.5'f32
  let cxMid = originX + float32(cols) * tileW * 0.5'f32
  let czMid = originZ + float32(rows) * tileD * 0.5'f32
  let mortarBed = blockMesh(vec3(totalW, 0.18'f32, totalD))
  let mortarMat = enamel(vec3(0.028, 0.026, 0.022), roughness = 0.90'f32)
  art.put(parent, prefix & "_mudSubfloor", mortarBed, mortarMat,
          moveBy(cxMid, baseY - 0.125'f32, czMid))

  var slabPool: array[8, Mesh]
  for k in 0..<8:
    slabPool[k] = weatheredBlock(
      vec3(tileW - gap, thickness, tileD - gap),
      chipAmp = 0.020'f32 * wear,
      roughAmp = 0.008'f32 * wear,
      sub = 4,
      seed = seed + uint32(k * 97 + 13),
    )

  for iz in 0..<rows:
    for ix in 0..<cols:
      let h0 = motifHash(ix, iz, seed)
      let h1 = motifHash(ix + 17, iz - 9, seed + 19'u32)
      let h2 = motifHash(ix - 31, iz + 23, seed + 47'u32)
      let isTrap = trapMask != nil and trapMask(ix, iz)
      let cx = originX + (float32(ix) + 0.5'f32) * tileW + (h0 - 0.5'f32) * gap * 0.45'f32
      let cz = originZ + (float32(iz) + 0.5'f32) * tileD + (h1 - 0.5'f32) * gap * 0.45'f32
      # Organic floor subsidence bowls so puddles collect naturally in low areas!
      let basinDip = -0.028'f32 * smoothstep(0.32'f32, 0.82'f32,
        fbm3(vec3(cx * 0.42'f32, 0'f32, cz * 0.42'f32), 2, seed = seed + 311'u32) * 0.5'f32 + 0.5'f32)
      let settleY = basinDip + (h2 - 0.5'f32) * 0.022'f32 * wear + (if isTrap: 0.032'f32 else: 0'f32)
      let tiltX = (h0 - 0.5'f32) * 0.040'f32 * wear
      let tiltZ = (h1 - 0.5'f32) * 0.040'f32 * wear
      let rot90 = float32((ix * 3 + iz * 5) and 3) * float32(PI * 0.5)
      let mat = if isTrap: trapFinish else: finish
      let pose = moveBy(cx, baseY - thickness * 0.5'f32 + settleY, cz) *
                 yaw(radians(rot90)) * pitch(radians(tiltX)) * roll(radians(tiltZ))
      art.put(parent, prefix & "_" & $ix & "_" & $iz, slabPool[(ix * 7 + iz * 13) and 7], mat, pose)

  # Automatic standing rainwater sheet when waterLevel is finite!
  if classify(waterLevel) notin {fcNan, fcInf, fcNegInf}:
    let puddleMesh = patch(24, 32, proc(u, v: float32): Point[Local] =
      let wx = originX + u * float32(cols) * tileW
      let wz = originZ + v * float32(rows) * tileD
      localPoint(wx, waterLevel, wz)
    )
    art.put(parent, prefix & "_rainwater", puddleMesh, puddleFinish)

proc addWeatheredAshlarWall*(art: var Sculpture, parent: Mount, prefix: string,
                             lengthM, heightM, thicknessM: float32,
                             courses, blocksPerCourse: int,
                             finish: Finish, pose: Pose,
                             reliefDepth = 0.048'f32, wear = 0.85'f32, seed = 911'u32) =
  ## Staggered chipped ashlar masonry built from 6 fractured stone variants + dark mortar backing.
  let wallMount = parent.child(prefix, pose)
  let backing = blockMesh(vec3(lengthM + 0.6'f32, heightM + 0.5'f32, thicknessM * 0.45'f32))
  let mortarMat = enamel(vec3(0.025, 0.022, 0.019), roughness = 0.94'f32)
  art.put(wallMount, "mortarBack", backing, mortarMat,
          moveBy(0, heightM * 0.5'f32, -thicknessM * 0.28'f32))

  let courseH = heightM / float32(courses)
  let blockL = lengthM / float32(blocksPerCourse)
  var blockPool: array[6, Mesh]
  for k in 0..<6:
    blockPool[k] = weatheredBlock(
      vec3(blockL - 0.018'f32, courseH - 0.016'f32, thicknessM),
      chipAmp = 0.024'f32 * wear,
      roughAmp = 0.011'f32 * wear,
      sub = 3,
      seed = seed + uint32(k * 73 + 5),
    )

  for cy in 0..<courses:
    let stagger = if (cy and 1) == 1: 0.45'f32 * blockL else: 0'f32
    let y = (float32(cy) + 0.5'f32) * courseH
    for bx in 0..<blocksPerCourse:
      let h0 = motifHash(bx, cy, seed)
      let h1 = motifHash(bx + 13, cy + 7, seed + 37'u32)
      var x = -lengthM * 0.5'f32 + (float32(bx) + 0.5'f32) * blockL + stagger
      if x > lengthM * 0.5'f32 - blockL * 0.25'f32: x -= lengthM
      let zJitter = (h0 - 0.5'f32) * reliefDepth
      let yawJ = (h1 - 0.5'f32) * 0.024'f32
      let pitchJ = (h0 - 0.5'f32) * 0.018'f32
      let mesh = blockPool[(bx * 5 + cy * 3) mod 6]
      art.put(wallMount, "b_" & $cy & "_" & $bx, mesh, finish,
              moveBy(x, y, zJitter) * yaw(radians(yawJ)) * pitch(radians(pitchJ)))

proc addGnarledRoot*(art: var Sculpture, parent: Mount, name: string,
                     pts: seq[Vec3], rStart, rEnd: float32,
                     barkFinish: Finish, steps = 28, sides = 10, seed = 601'u32,
                     flutes = 0, fluteAmp = 0.0'f32) =
  ## Swept gnarled tree root / mangrove limb with organic longitudinal bark fluting & twists.
  if pts.len < 2: return
  let savedPts = pts
  let curveFn: Curve = proc(t: float32): Point[Local] =
    let f = clamp(t, 0'f32, 1'f32) * float32(savedPts.high)
    let i0 = min(savedPts.high - 1, int(floor(f)))
    let u = f - float32(i0)
    let p0 = savedPts[max(0, i0 - 1)]
    let p1 = savedPts[i0]
    let p2 = savedPts[min(savedPts.high, i0 + 1)]
    let p3 = savedPts[min(savedPts.high, i0 + 2)]
    # Catmull-Rom organic curve
    let u2 = u * u
    let u3 = u2 * u
    var res: Vec3
    for k in 0..2:
      res[k] = 0.5'f32 * (
        2'f32 * p1[k] +
        (-p0[k] + p2[k]) * u +
        (2'f32 * p0[k] - 5'f32 * p1[k] + 4'f32 * p2[k] - p3[k]) * u2 +
        (-p0[k] + 3'f32 * p1[k] - 3'f32 * p2[k] + p3[k]) * u3
      )
    Point[Local](res)

  let seedPhase = float32(seed and 31'u32) * 0.41'f32
  let raw =
    if flutes > 0 and fluteAmp > 1e-4'f32:
      let nFlutes = float32(flutes)
      let fAmp = fluteAmp
      let secFn: Section = proc(across, along: float32): array[2, float32] =
        let a = across * float32(2.0 * PI)
        let baseR = lerp(rStart, rEnd, pow(along, 0.78'f32))
        let knot = 1.0'f32 + 0.14'f32 * sin(along * 15.0'f32 + seedPhase)
        # Buttress flutes strongest near trunk base, gently twisting upward along the bark!
        let twistA = a + along * 1.45'f32 + seedPhase
        let buttress = 1.0'f32 + fAmp * (1.25'f32 - 0.65'f32 * along) *
                       (0.72'f32 * cos(twistA * nFlutes) + 0.28'f32 * sin(twistA * (nFlutes * 2.0'f32 - 1.0'f32)))
        let r = max(0.005'f32, baseR * knot * buttress)
        [cos(a) * r, sin(a) * r]
      skin(curveFn, secFn, steps = steps, sides = max(16, sides), closed = true)
    else:
      let radFn = proc(t: float32): float32 {.closure.} =
        let baseR = lerp(rStart, rEnd, pow(t, 0.78'f32))
        let knot = 1.0'f32 + 0.16'f32 * sin(t * 17.0'f32 + float32(seed and 15'u32))
        max(0.004'f32, baseR * knot)
      sweep(curveFn, radFn, steps = steps, sides = sides)

  let bumpScale = max(0.012'f32, rStart * 0.045'f32)
  let fluted = deform(raw, proc(p: Point[Local], u, v: float32): Point[Local] {.closure.} =
    let q = p.rawVec3
    let bump = fbm3(q * 5.2'f32, 2, seed = seed) * bumpScale
    localPoint(q[0] + bump, q[1] + bump * 0.6'f32, q[2] - bump)
  )
  art.put(parent, name, fluted, barkFinish)

proc addSwampReeds*(art: var Sculpture, parent: Mount, name: string,
                    spots: openArray[tuple[pos: Vec3, scale: float32]],
                    wind: Vec3, timeSec: float32,
                    bladeFinish, cattailFinish: Finish, seed = 4603'u32) =
  ## Dense 3D shoreline sedge/reed clumps (Embree 4 arching grass blades + velvety cattail spikes)
  ## breaking up smooth mud banks along bog channels and wetlands!
  var strands: seq[Strand]
  let m = parent.child(name, moveBy(0, 0, 0))
  let cattailHead = taper(ball(0.022'f32, 10, 8), metres(-0.022'f32), metres(0.022'f32), 0.72'f32, 0.72'f32)
  for sIdx, sp in spots:
    let blades = 16
    for b in 0..<blades:
      let h0 = motifHash(sIdx * 23 + b, 1, seed)
      let h1 = motifHash(sIdx * 23 + b, 2, seed + 17'u32)
      let h2 = motifHash(sIdx * 23 + b, 3, seed + 53'u32)
      let ang = float32(b) * float32(2.0 * PI) / float32(blades) + (h0 - 0.5'f32) * 0.45'f32
      let offR = (0.04'f32 + 0.24'f32 * h1) * sp.scale
      let baseP = sp.pos + vec3(cos(ang) * offR, -0.03'f32, sin(ang) * offR)
      let hBlade = (0.58'f32 + 0.64'f32 * h2) * sp.scale
      let lean = (0.14'f32 + 0.22'f32 * h0) * sp.scale
      let sway = (0.025'f32 + 0.08'f32 * length(wind)) * sin(timeSec * (1.4'f32 + h1) + h0 * 6.28'f32)
      var pts = newSeq[Vec3](6)
      for j in 0..<6:
        let u = float32(j) / 5.0'f32
        let arch = u * u
        let droop = if j == 5: -0.06'f32 * hBlade else: 0.0'f32
        pts[j] = vec3(
          baseP[0] + cos(ang) * lean * arch + (wind[0] * 0.14'f32 + sway) * arch,
          baseP[1] + hBlade * u + droop,
          baseP[2] + sin(ang) * lean * arch + (wind[2] * 0.14'f32 + sway * 0.5'f32) * arch
        )
      strands.add Strand(points: pts, rRoot: 0.0085'f32 * sp.scale, rTip: 0.0018'f32 * sp.scale,
                         strandId: h0, exposure: 0.80'f32)
      # Place 3 velvety dark-brown cattail spikes per clump near the upper stalk!
      if (b mod 5) == 0:
        let tip = pts[4]
        art.put(m, "cattail_" & $sIdx & "_" & $b, cattailHead, cattailFinish,
                moveBy(tip[0], tip[1], tip[2]) * stretch(0.85'f32 * sp.scale, 3.6'f32 * sp.scale, 0.85'f32 * sp.scale))
  if strands.len > 0:
    art.put(m, "reedBlades", buildCurveMesh(strands, radiusFloor = 0.0014'f32), bladeFinish)

proc addStratifiedMesa*(art: var Sculpture, parent: Mount, keepOuts: var seq[KeepOut],
                        name: string, x, baseY, z: float32,
                        widthM, heightM, depthM, yawDeg: float32,
                        rockFinish: Finish, seed = 6421'u32,
                        embedDepthM = 5.5'f32) =
  ## True geological stratified sandstone mesa / Wadi Rum massif:
  ## - Monotonically outward-flaring conical talus apron buried deep (`-embedDepthM`) below terrain
  ##   so rock bases NEVER pinch or float above sloping dunes or hills!
  ## - High-res (84×48) stepped horizontal sedimentary bedding ledges + eroded shale undercuts
  ## - Vertical columnar cliff fissures, twin asymmetric eroded spires & flat weathered caprock crown
  keepOuts.add KeepOut(name: name, center: vec3(x, baseY + 2.0'f32, z), radius: max(widthM, depthM) * 0.52'f32)
  let m = parent.child(name, moveBy(x, baseY - embedDepthM, z) * yaw(radians(degToRad(yawDeg))))
  let totalH = heightM + embedDepthM
  let sSeed = seed
  let halfW = widthM * 0.5'f32
  let halfD = depthM * 0.5'f32

  # Build a closed top-capped geological cliff column whose base ALWAYS flares wide into the earth!
  let mesaMesh = patch(84, 48, proc(u, v: float32): Point[Local] =
    let th = u * float32(2.0 * PI)
    let ct = cos(th)
    let st = sin(th)
    # v in [0..0.88]: tall stratified cliff + flared talus skirt; v in [0.88..1.0]: eroded plateau cap closing to apex
    let isCap = v > 0.88'f32
    let hFrac = if isCap: 1.0'f32 else: v / 0.88'f32
    let capFrac = if isCap: (v - 0.88'f32) / 0.12'f32 else: 0.0'f32

    # Asymmetric directional angular footprint (elongated ridge + wind-scoured buttress ribs!)
    let angDir = vec3(ct * 1.4'f32, hFrac * 1.1'f32, st * 1.4'f32)
    let buttress = 1.0'f32 + 0.28'f32 * fbm3(vec3(ct * 2.2'f32, hFrac * 0.45'f32, st * 2.2'f32), 3, seed = sSeed) +
                   0.16'f32 * (ridged3(vec3(ct * 4.2'f32, hFrac * 0.85'f32, st * 4.2'f32), 3, seed = sSeed + 17'u32) - 0.45'f32)

    # Monotonic outward-flaring talus apron at bottom (`v=0`: 1.72× width!) -> sheer stepped cliff (`v=0.4..0.85`)
    let talusFlare = 1.72'f32 * exp(-hFrac * 3.4'f32)
    let cliffCore = lerp(1.06'f32, 0.56'f32, pow(hFrac, 1.25'f32))
    let baseProfile = max(cliffCore, cliffCore * 0.65'f32 + talusFlare * 0.65'f32)

    # True stepped horizontal sedimentary bedding strata (rugged caprock ledges + eroded shale!)
    let strataWarp = fbm3(angDir * 1.15'f32, 2, seed = sSeed + 37'u32) * 0.65'f32
    let strataCoord = hFrac * 7.5'f32 + strataWarp
    let strataFrac = strataCoord - floor(strataCoord)
    let strataStep = smoothstep(0.18'f32, 0.44'f32, strataFrac) - 0.50'f32 * smoothstep(0.76'f32, 0.96'f32, strataFrac)
    let strataOut = (strataStep - 0.35'f32) * 0.072'f32 * smoothstep(0.12'f32, 0.32'f32, hFrac) * (1.0'f32 - capFrac)

    # Deep vertical columnar cliff jointing cracks carved down the steep rock faces
    let jointFissure = ridged3(vec3(ct * 7.5'f32, hFrac * 1.2'f32, st * 7.5'f32), 3, seed = sSeed + 71'u32)
    let fissureCut = -smoothstep(0.68'f32, 0.94'f32, jointFissure) * 0.14'f32 * smoothstep(0.18'f32, 0.42'f32, hFrac) * (1.0'f32 - capFrac)

    let radScale = max(0.008'f32, (baseProfile * buttress + strataOut + fissureCut) * (1.0'f32 - capFrac * 0.99'f32))
    let lx = ct * halfW * radScale
    let lz = st * halfD * radScale

    # Smooth eroded mesa plateau crown: angular relief fades to 0 at cap center (`capFrac -> 1`) so ZERO apex fin occurs!
    let angVar = 0.14'f32 * cos(th - 0.65'f32) + 0.08'f32 * cos(th * 2.0'f32 + 0.9'f32) +
                 0.06'f32 * fbm3(vec3(ct * 3.0'f32, 0.5'f32, st * 3.0'f32), 3, seed = sSeed + 109'u32)
    let crownRelief = 0.90'f32 + angVar * (1.0'f32 - smoothstep(0.0'f32, 0.85'f32, capFrac))
    let plateauDome = 0.035'f32 * totalH * sin(capFrac * float32(PI) * 0.5'f32)
    let ly = totalH * hFrac * lerp(1.0'f32, crownRelief, smoothstep(0.35'f32, 0.95'f32, hFrac)) +
             (if isCap: plateauDome else: 0.0'f32)
    localPoint(lx, ly, lz),
    wrapU = true, wrapV = false)
  art.put(m, "mesaBody", mesaMesh, rockFinish)

proc addRockDebrisField*(art: var Sculpture, parent: Mount, name: string,
                         centerX, centerZ, minRadius, maxRadius: float32,
                         count: int, minSize, maxSize: float32,
                         groundFn: proc(x, z: float32): float32 {.closure.},
                         rockFinish: Finish, seed = 6907'u32) =
  ## Scatters wind-scoured angular sedimentary boulders half-buried along a mesa talus skirt
  ## or foreground dune trough, grounded cleanly to `groundFn(x, z)`!
  let m = parent.child(name, moveBy(0, 0, 0))
  # Pre-build 4 distinct fractured angular rock templates (fast instanced geometry!)
  var pool: array[4, Mesh]
  for k in 0..<4:
    pool[k] = weatheredBlock(vec3(1.0'f32, 0.62'f32, 0.84'f32),
                             chipAmp = 0.16'f32, roughAmp = 0.08'f32,
                             sub = 4, seed = seed + uint32(k * 97 + 13))
  for i in 0..<max(1, count):
    let h0 = motifHash(i, 1, seed)
    let h1 = motifHash(i, 2, seed + 23'u32)
    let h2 = motifHash(i, 3, seed + 61'u32)
    let h3 = motifHash(i, 4, seed + 97'u32)
    let ang = h0 * float32(2.0 * PI)
    let r = lerp(minRadius, maxRadius, sqrt(h1))
    let px = centerX + cos(ang) * r
    let pz = centerZ + sin(ang) * r
    let gy = groundFn(px, pz)
    let sc = lerp(minSize, maxSize, h2 * h2) # power-law distribution: lots of small cobbles, few big boulders!
    let sx = sc * (0.78'f32 + 0.48'f32 * h3)
    let sy = sc * (0.52'f32 + 0.50'f32 * h0)
    let sz = sc * (0.74'f32 + 0.52'f32 * h1)
    # Bury bottom 38% of each boulder cleanly into sand/mud so zero rock ever floats!
    art.put(m, "boulder_" & $i, pool[i and 3], rockFinish,
            moveBy(px, gy + sy * 0.16'f32, pz) *
            yaw(radians(h3 * float32(2.0 * PI))) *
            pitch(radians((h1 - 0.5'f32) * 0.35'f32)) *
            roll(radians((h2 - 0.5'f32) * 0.30'f32)) *
            stretch(sx, sy, sz))

proc buildJungleFerns*(spots: openArray[tuple[pos: Vec3, scale: float32]],
                       wind: Vec3, timeSec: float32, seed = 4339'u32): Mesh =
  ## Clumped Embree 4 curve fern fronds & wild temple moss-grass tufts swaying gently on 48 kHz clock.
  var strands: seq[Strand]
  for sIdx, sp in spots:
    let frondCount = 11
    for f in 0..<frondCount:
      let h0 = motifHash(sIdx * 17 + f, 1, seed)
      let h1 = motifHash(sIdx * 17 + f, 2, seed + 29'u32)
      let ang = (float32(f) + h0 * 0.65'f32) * float32(2.0 * PI) / float32(frondCount)
      let lengthM = sp.scale * (0.24'f32 + 0.28'f32 * h1)
      let archH = lengthM * (0.48'f32 + 0.32'f32 * h0)
      let sway = (0.012'f32 + 0.04'f32 * length(wind)) * sin(timeSec * (1.1'f32 + h0) + ang)
      var pts = newSeq[Vec3](7)
      for j in 0..<7:
        let u = float32(j) / 6.0'f32
        let reach = lengthM * u
        let lift = archH * sin(u * float32(PI) * 0.72'f32) - lengthM * 0.12'f32 * u * u
        pts[j] = vec3(
          sp.pos[0] + cos(ang) * reach + (wind[0] * 0.06'f32 + sway) * u * u,
          sp.pos[1] + max(0.002'f32, lift),
          sp.pos[2] + sin(ang) * reach + (wind[2] * 0.06'f32 + sway * 0.5'f32) * u * u,
        )
      strands.add Strand(
        points: pts,
        rRoot: 0.0085'f32 * sp.scale,
        rTip: 0.0014'f32 * sp.scale,
        strandId: h0,
        exposure: 0.75'f32 + 0.25'f32 * h1,
      )
  buildCurveMesh(strands, radiusFloor = 0.0010'f32)

proc addCyclopeanWall*(art: var Sculpture, parent: Mount, prefix: string,
                       lengthM, heightM, thicknessM: float32,
                       finish: Finish, pose: Pose,
                       reliefDepth = 0.062'f32, wear = 0.92'f32, seed = 1481'u32) =
  ## Irregular ancient cyclopean / Inca megalithic stone masonry:
  ## Non-uniform course heights (heavier monolithic courses at base, shallower above)
  ## and per-block variable widths built from chipped/spalled stone meshes over dark mortar.
  let wallMount = parent.child(prefix, pose)
  let backing = blockMesh(vec3(lengthM + 0.6'f32, heightM + 0.5'f32, thicknessM * 0.45'f32))
  let mortarMat = enamel(vec3(0.022, 0.020, 0.017), roughness = 0.94'f32)
  art.put(wallMount, "mortarBack", backing, mortarMat,
          moveBy(0, heightM * 0.5'f32, -thicknessM * 0.28'f32))

  # 5 reusable width-class chipped monolith meshes (reused with scaling & mirroring for fast builds)
  var monoPool: array[5, Mesh]
  for k in 0..<5:
    monoPool[k] = weatheredBlock(
      vec3(1.0'f32, 1.0'f32, thicknessM),
      chipAmp = 0.032'f32 * wear,
      roughAmp = 0.015'f32 * wear,
      sub = 4,
      seed = seed + uint32(k * 83 + 7),
    )

  var y = 0'f32
  var cy = 0
  while y < heightM - 0.08'f32:
    let hFrac = clamp(y / max(heightM, 0.5'f32), 0'f32, 1'f32)
    let hc = motifHash(cy, 3, seed + 17'u32)
    # Heavier courses at the bottom (0.88m), shallower courses toward the roof (0.50m)
    var courseH = lerp(0.86'f32, 0.50'f32, hFrac) * (0.86'f32 + 0.28'f32 * hc)
    if y + courseH > heightM: courseH = heightM - y
    if courseH < 0.22'f32: break

    var x = -lengthM * 0.5'f32
    var bx = 0
    while x < lengthM * 0.5'f32 - 0.08'f32:
      let h0 = motifHash(bx, cy, seed)
      let h1 = motifHash(bx + 19, cy + 11, seed + 41'u32)
      let h2 = motifHash(bx - 7, cy + 29, seed + 79'u32)
      var bw = lerp(1.55'f32, 0.72'f32, hFrac * 0.65'f32) * (0.68'f32 + 0.66'f32 * h0)
      # Keep joints staggered across courses
      if bx == 0 and (cy and 1) == 1: bw *= 0.58'f32
      if x + bw > lengthM * 0.5'f32: bw = lengthM * 0.5'f32 - x
      if bw < 0.24'f32: break

      let cx = x + bw * 0.5'f32
      let cyMid = y + courseH * 0.5'f32
      let zJitter = (h1 - 0.5'f32) * reliefDepth
      let yawJ = (h2 - 0.5'f32) * 0.022'f32
      let pitchJ = (h0 - 0.5'f32) * 0.016'f32
      let mesh = monoPool[(bx * 3 + cy * 7) mod 5]
      let sx = max(0.18'f32, bw - 0.018'f32)
      let sy = max(0.18'f32, courseH - 0.016'f32)
      let mirrorX = if ((bx + cy) and 1) == 1: -sx else: sx
      art.put(wallMount, "c_" & $cy & "_" & $bx, mesh, finish,
              moveBy(cx, cyMid, zJitter) * yaw(radians(yawJ)) * pitch(radians(pitchJ)) *
              stretch(mirrorX, sy, 1.0'f32))
      x += bw
      inc bx
    y += courseH
    inc cy

proc addBranchingRoot*(art: var Sculpture, parent: Mount, name: string,
                       pts: seq[Vec3], rStart, rEnd: float32,
                       barkFinish: Finish, forks = 3, depth = 1,
                       spread = 0.65'f32, seed = 601'u32) =
  ## Organic recursive gnarled root/branch network: sweeps the main fluted root along `pts`
  ## and spawns gnarled secondary forks & rootlets that curl outward and anchor downward.
  if pts.len < 2: return
  addGnarledRoot(art, parent, name, pts, rStart, rEnd, barkFinish,
                 steps = (if depth > 0: 26 else: 16),
                 sides = (if depth > 0: 10 else: 7), seed = seed)
  if depth <= 0 or forks <= 0: return

  for f in 0..<forks:
    let frac = clamp(0.28'f32 + 0.52'f32 * (float32(f) + 0.5'f32) / float32(forks), 0.22'f32, 0.84'f32)
    let idxF = frac * float32(pts.high)
    let i0 = min(pts.high - 1, int(floor(idxF)))
    let u = idxF - float32(i0)
    let origin = lerp(pts[i0], pts[i0 + 1], u)
    let tangent = unit(pts[i0 + 1] - pts[i0])
    let h0 = motifHash(f, depth, seed + 13'u32)
    let h1 = motifHash(f + 7, depth, seed + 47'u32)
    let sideSign = if (f and 1) == 0: 1'f32 else: -1'f32
    var side = cross(tangent, vec3(0, 1, 0))
    if length(side) < 0.08'f32: side = vec3(1, 0, 0)
    side = unit(side) * sideSign
    let outVec = unit(cross(side, tangent)) * (0.35'f32 * (h0 - 0.5'f32))
    let reach = spread * (0.65'f32 + 0.70'f32 * h1)
    let pMid = origin + tangent * (reach * 0.45'f32) + side * (reach * 0.52'f32) + outVec * reach +
               vec3(0, -reach * 0.22'f32, 0)
    let pEnd = origin + tangent * (reach * 0.82'f32) + side * (reach * 0.92'f32) + outVec * (reach * 1.3'f32) +
               vec3(0, -reach * 0.65'f32, 0)
    let pClamped = vec3(pEnd[0], max(-0.08'f32, pEnd[1]), pEnd[2])
    let r0 = lerp(rStart, rEnd, frac) * 0.68'f32
    let r1 = max(0.007'f32, r0 * 0.26'f32)
    addBranchingRoot(art, parent, name & "_f" & $f,
                     @[origin, pMid, pClamped], r0, r1, barkFinish,
                     forks = max(0, forks - 1), depth = depth - 1,
                     spread = spread * 0.58'f32, seed = seed + uint32(f * 37 + 19))

proc addSwampMangrove*(art: var Sculpture, parent: Mount, keepOuts: var seq[KeepOut],
                       name: string, x, baseY, z: float32,
                       heightM, trunkRad: float32,
                       barkFinish, canopyFinish: Finish,
                       vineAnchors: var seq[tuple[pos: Vec3, length, rRoot, rTip: float32]],
                       propRoots = 6, boughs = 5, seed = 2309'u32,
                       avoidCenter = vec3(0, 0, 0), avoidRadius = 0.0'f32) =
  ## Monumental mesoscale swamp mangrove / bog cypress tree:
  ## - Twisted fluted trunk (registers KeepOut automatically)
  ## - Wide arching prop/buttress roots plunging into bog water with secondary forks
  ##   (automatically routing clear of optional `avoidCenter`/`avoidRadius` sanctuaries!)
  ## - Spreading gnarled canopy boughs + leafy moss-canopy clusters + Spanish moss anchor hooks!
  keepOuts.add KeepOut(name: name, center: vec3(x, baseY, z), radius: trunkRad * 1.65'f32)
  let hLean = motifHash(1, 2, seed)
  let leanAng = hLean * float32(2.0 * PI)
  let leanAmt = heightM * (0.06'f32 + 0.08'f32 * motifHash(2, 3, seed))
  let lx = cos(leanAng) * leanAmt
  let lz = sin(leanAng) * leanAmt

  # 1. Twisted deeply-fluted buttress mangrove trunk rising from submerged mud into canopy crown
  let trunkPts = @[
    vec3(x, baseY - 0.45'f32, z),
    vec3(x + lx * 0.22'f32, baseY + heightM * 0.26'f32, z + lz * 0.22'f32),
    vec3(x + lx * 0.55'f32 + lz * 0.18'f32, baseY + heightM * 0.56'f32, z + lz * 0.55'f32 - lx * 0.18'f32),
    vec3(x + lx * 0.92'f32, baseY + heightM * 0.85'f32, z + lz * 0.92'f32),
    vec3(x + lx, baseY + heightM, z + lz),
  ]
  addGnarledRoot(art, parent, name & "_trunk", trunkPts, trunkRad * 1.48'f32, trunkRad * 0.42'f32,
                 barkFinish, steps = 24, sides = 18, seed = seed, flutes = 6, fluteAmp = 0.22'f32)

  # 2. Iconic arching mangrove buttress / prop roots plunging into dark bog water!
  for r in 0..<propRoots:
    let hr0 = motifHash(r, 11, seed + 19'u32)
    let hr1 = motifHash(r, 17, seed + 53'u32)
    let ang = (float32(r) + (hr0 - 0.5'f32) * 0.55'f32) * float32(2.0 * PI) / float32(propRoots)
    let startH = baseY + heightM * (0.16'f32 + 0.18'f32 * hr1)
    let reach = trunkRad * (4.2'f32 + 3.4'f32 * hr0)
    let p0 = vec3(x + cos(ang) * trunkRad * 0.45'f32, startH, z + sin(ang) * trunkRad * 0.45'f32)
    let p1 = vec3(x + cos(ang) * reach * 0.56'f32, startH * 0.82'f32 + 0.28'f32, z + sin(ang) * reach * 0.56'f32)
    let p2 = vec3(x + cos(ang + 0.14'f32) * reach * 0.92'f32, baseY + 0.15'f32, z + sin(ang + 0.14'f32) * reach * 0.92'f32)
    let p3 = vec3(x + cos(ang + 0.18'f32) * reach * 1.12'f32, baseY - 0.45'f32, z + sin(ang + 0.18'f32) * reach * 1.12'f32)
    if avoidRadius > 0.0'f32:
      var blocked = false
      for pt in [p1, p2, p3]:
        if hypot(pt[0] - avoidCenter[0], pt[2] - avoidCenter[2]) < avoidRadius:
          blocked = true
          break
      if blocked: continue
    addBranchingRoot(art, parent, name & "_root_" & $r, @[p0, p1, p2, p3],
                     trunkRad * 0.34'f32, trunkRad * 0.10'f32, barkFinish,
                     forks = 2, depth = 1, spread = reach * 0.38'f32,
                     seed = seed + uint32(r * 41 + 101))

  # 3. Spreading gnarled canopy limbs + feathery botanical foliage clusters + Spanish moss hooks!
  let crownBase = vec3(x + lx * 0.82'f32, baseY + heightM * 0.76'f32, z + lz * 0.82'f32)
  var canopyStrands: seq[Strand]

  for b in 0..<boughs:
    let hb0 = motifHash(b, 23, seed + 71'u32)
    let hb1 = motifHash(b, 29, seed + 97'u32)
    let ang = (float32(b) + (hb0 - 0.5'f32) * 0.5'f32) * float32(2.0 * PI) / float32(boughs)
    let span = heightM * (0.44'f32 + 0.30'f32 * hb1)
    let p0 = crownBase + vec3(0, -heightM * 0.08'f32 * hb0, 0)
    let p1 = p0 + vec3(cos(ang) * span * 0.52'f32, heightM * (0.14'f32 + 0.10'f32 * hb0), sin(ang) * span * 0.52'f32)
    let p2 = p0 + vec3(cos(ang + 0.18'f32) * span, heightM * (0.18'f32 + 0.12'f32 * hb1), sin(ang + 0.18'f32) * span)
    addBranchingRoot(art, parent, name & "_bough_" & $b, @[p0, p1, p2],
                     trunkRad * 0.42'f32, trunkRad * 0.10'f32, barkFinish,
                     forks = 2, depth = 1, spread = span * 0.32'f32,
                     seed = seed + uint32(b * 29 + 211))

    # Feathery botanical Embree curve foliage sprays radiating from mid & outer boughs (no smooth spheres!)
    for clusterIdx in 0..1:
      let center = if clusterIdx == 0: p1 else: p2
      let sprayCount = 16
      for sp in 0..<sprayCount:
        let hs0 = motifHash(b * 37 + clusterIdx * 19 + sp, 3, seed + 311'u32)
        let hs1 = motifHash(b * 37 + clusterIdx * 19 + sp, 7, seed + 353'u32)
        let hs2 = motifHash(b * 37 + clusterIdx * 19 + sp, 11, seed + 397'u32)
        let sAng = hs0 * float32(2.0 * PI)
        let sLen = span * (0.28'f32 + 0.26'f32 * hs1)
        let sLift = (hs2 - 0.30'f32) * sLen * 0.65'f32
        var pts = newSeq[Vec3](6)
        for j in 0..<6:
          let u = float32(j) / 5.0'f32
          pts[j] = center + vec3(
            cos(sAng) * sLen * u,
            sLift * u - 0.32'f32 * sLen * u * u,
            sin(sAng) * sLen * u,
          )
        canopyStrands.add Strand(
          points: pts,
          rRoot: 0.045'f32 + 0.035'f32 * hs2,
          rTip: 0.008'f32,
          strandId: hs0,
          exposure: 0.6'f32 + 0.4'f32 * hs1,
        )

    # Register Spanish moss & hanging swamp vine curtains anchored directly to real boughs!
    for m in 0..<5:
      let mf = 0.24'f32 + 0.72'f32 * (float32(m) / 4.0'f32)
      let mp = lerp(p0, p2, mf) + vec3(0, -0.02'f32, 0)
      let mLen = 1.8'f32 + 2.8'f32 * motifHash(b * 7 + m, 31, seed + 409'u32)
      vineAnchors.add (mp, mLen, 0.026'f32, 0.004'f32)

  if canopyStrands.len > 0:
    art.put(parent, name & "_foliage", buildCurveMesh(canopyStrands, radiusFloor = 0.003'f32), canopyFinish)

# ---------------------------------------------------------------------------
# Compile-Time Metaprogramming Macro: `environment`
# ---------------------------------------------------------------------------

proc parseEnvName(head: NimNode): tuple[isPub: bool, name: NimNode] {.compileTime.} =
  if head.kind == nnkCommand and head.len == 2 and head[0].eqIdent("pub"):
    head[1].expectKind nnkIdent
    (true, head[1])
  elif head.kind == nnkIdent:
    (false, head)
  else:
    error("Expected `environment Name:` or `environment pub Name:`", head)

proc capitalizeFirst(s: string): string {.compileTime.} =
  if s.len == 0: return ""
  result = s
  result[0] = toUpperAscii(result[0])

proc makeExportedIdent(name: string, isPub: bool): NimNode {.compileTime.} =
  if isPub: nnkPostfix.newTree(ident("*"), ident(name))
  else: ident(name)

proc assignField(obj: NimNode, field: string, val: NimNode): NimNode {.compileTime.} =
  newAssignment(nnkDotExpr.newTree(obj, ident(field)), val)

proc assignCast(obj: NimNode, field, typ: string, val: NimNode): NimNode {.compileTime.} =
  newAssignment(nnkDotExpr.newTree(obj, ident(field)), newCall(ident(typ), val))

proc tryStaticFloat(n: NimNode): tuple[ok: bool, val: float64] {.compileTime.} =
  case n.kind
  of nnkIntLit..nnkUInt64Lit: (true, float64(n.intVal))
  of nnkFloatLit..nnkFloat128Lit: (true, n.floatVal)
  of nnkPrefix:
    if n.len == 2 and n[0].kind == nnkIdent:
      let inner = tryStaticFloat(n[1])
      if inner.ok:
        if n[0].strVal == "-": return (true, -inner.val)
        if n[0].strVal == "+": return (true, inner.val)
    (false, 0.0)
  else: (false, 0.0)

proc checkStaticRange(label: string, v: NimNode, lo, hi: float64) {.compileTime.} =
  let parsed = tryStaticFloat(v)
  if parsed.ok and (parsed.val < lo or parsed.val > hi):
    error("Compile-time physical bound violation: `" & label & "` = " & $parsed.val &
          " outside [" & $lo & " .. " & $hi & "]", v)

macro environment*(head: untyped, body: untyped): untyped =
  ## Compile-time checked live environment compiler macro.
  ## Generates:
  ## - `<Name>Params` typed parameter object (from `params:`)
  ## - `<Name>Mark` typed landmark enum (from `marks:`)
  ## - `<Name>Setup` typed camera setup enum (from `setups:`)
  ## - `default<Name>Params()` constructor
  ## - `<name>(params = default<Name>Params()): WorldEnvironment[<Name>Mark, <Name>Setup]`
  ##
  ## Validates duplicate clauses, required sections, mark references in camera setups
  ## (including rack focus `markA -> markB (t0..t1)`), light kinds, and physical ranges
  ## at compile time while preserving call-site spans.
  let (isPub, nameNode) = parseEnvName(head)
  let baseName = nameNode.strVal
  let typePrefix = capitalizeFirst(baseName)
  let paramsTypeName = ident(typePrefix & "Params")
  let defaultParamsName = ident("default" & typePrefix & "Params")
  let markEnumName = ident(typePrefix & "Mark")
  let setupEnumName = ident(typePrefix & "Setup")

  if body.kind != nnkStmtList or body.len == 0:
    error("environment body must declare at least climate, marks, and setups", body)

  var
    paramsBlock: NimNode = nil
    climateBlock: NimNode = nil
    airBlock: NimNode = nil
    lightsBlock: NimNode = nil
    marksBlock: NimNode = nil
    setupsBlock: NimNode = nil
    soundBlock: NimNode = nil
    groundNode: NimNode = nil
    skyNode: NimNode = nil
    staticBlock: NimNode = nil
    liveNode: NimNode = nil
    seenTop = initHashSet[string]()

  for st in body:
    if st.kind == nnkCommentStmt: continue
    var secName = ""
    if st.kind == nnkStaticStmt:
      secName = "static"
    elif st.kind == nnkCall and st.len >= 2 and st[0].kind == nnkIdent:
      secName = st[0].strVal
    elif st.kind == nnkCommand and st.len >= 2 and st[0].kind == nnkIdent:
      secName = st[0].strVal
    else:
      error("Expected environment section (params, climate, ground, sky, marks, lights, atmosphere, sound, setups, static, live)", st)

    if seenTop.containsOrIncl(secName):
      error("Duplicate environment section: " & secName, st)

    case secName
    of "params": paramsBlock = st[^1]
    of "climate": climateBlock = st[^1]
    of "atmosphere": airBlock = st[^1]
    of "lights": lightsBlock = st[^1]
    of "marks": marksBlock = st[^1]
    of "setups": setupsBlock = st[^1]
    of "sound": soundBlock = st[^1]
    of "static", "stage": staticBlock = st[^1]
    of "ground": groundNode = st
    of "sky": skyNode = st
    of "live": liveNode = st
    else:
      error("Unknown environment section '" & secName & "'", st)

  if climateBlock == nil: error("environment requires a `climate:` block", body)
  if marksBlock == nil: error("environment requires a `marks:` block", body)
  if setupsBlock == nil: error("environment requires a `setups:` block", body)

  # 1. Parse `params:` into typed object + default proc
  var paramRecList = newNimNode(nnkRecList)
  var paramDefaultArgs = nnkObjConstr.newTree(paramsTypeName)
  if paramsBlock != nil:
    var seenParams = initHashSet[string]()
    for pst in paramsBlock:
      if pst.kind == nnkCommentStmt: continue
      # Accept `name: Type = defaultVal` (represented as Call/ExprColonExpr or Asgn)
      var pName, pType, pDef: NimNode
      if pst.kind == nnkCall and pst.len == 2 and pst[1].kind == nnkStmtList and pst[1].len == 1 and pst[1][0].kind == nnkAsgn:
        pName = pst[0]
        pType = pst[1][0][0]
        pDef = pst[1][0][1]
      elif pst.kind == nnkExprColonExpr and pst[1].kind == nnkAsgn:
        pName = pst[0]
        pType = pst[1][0]
        pDef = pst[1][1]
      elif pst.kind == nnkAsgn and pst[0].kind == nnkExprColonExpr:
        pName = pst[0][0]
        pType = pst[0][1]
        pDef = pst[1]
      elif pst.kind == nnkAsgn and pst[0].kind == nnkIdent:
        pName = pst[0]
        pType = ident("float32")
        pDef = pst[1]
      else:
        error("Expected `paramName: Type = default` or `paramName = default` inside `params:`", pst)
      pName.expectKind nnkIdent
      if seenParams.containsOrIncl(pName.strVal):
        error("Duplicate environment param: " & pName.strVal, pName)
      paramRecList.add newIdentDefs(makeExportedIdent(pName.strVal, true), pType)
      paramDefaultArgs.add nnkExprColonExpr.newTree(pName, pDef)
  else:
    paramRecList.add newIdentDefs(makeExportedIdent("seed", true), ident("uint32"))
    paramDefaultArgs.add nnkExprColonExpr.newTree(ident("seed"), newLit(1'u32))

  let paramsTypeDef = nnkTypeSection.newTree(
    nnkTypeDef.newTree(
      makeExportedIdent(typePrefix & "Params", isPub),
      newEmptyNode(),
      nnkObjectTy.newTree(newEmptyNode(), newEmptyNode(), paramRecList)
    )
  )

  # 2. Parse `marks:` into compile-time Mark enum + runtime mark initializers
  var markEnumTy = nnkEnumTy.newTree(newEmptyNode())
  var markNames = initHashSet[string]()
  var markInits = newStmtList()
  let marksVar = ident("marksArr")
  let paramsId = ident("params")
  let climateId = ident("climate")
  let heightFnId = ident("heightFn")

  for mst in marksBlock:
    if mst.kind == nnkCommentStmt: continue
    if mst.kind != nnkCall or mst.len != 2 or mst[0].kind != nnkIdent:
      error("Expected `markName:` block inside `marks:`", mst)
    let mIdent = mst[0]
    if markNames.containsOrIncl(mIdent.strVal):
      error("Duplicate environment mark: " & mIdent.strVal, mIdent)
    markEnumTy.add mIdent

    var posExpr: NimNode = nil
    var faceExpr: NimNode = quote do: worldDirection(0'f32, 0'f32, -1'f32)
    var clearExpr: NimNode = newLit(0.45'f32)
    var groundedExpr: NimNode = newLit(false)

    let mBody = mst[1]
    if mBody.kind == nnkStmtList:
      for prop in mBody:
        if prop.kind == nnkCommentStmt: continue
        if prop.kind == nnkAsgn and prop[0].kind == nnkIdent:
          case prop[0].strVal
          of "at", "pos", "position": posExpr = prop[1]
          of "facing", "dir": faceExpr = prop[1]
          of "clearance": clearExpr = prop[1]
          of "grounded": groundedExpr = prop[1]
          else: error("Unknown mark field: " & prop[0].strVal, prop)
        elif prop.kind == nnkIdent and prop.eqIdent("grounded"):
          groundedExpr = newLit(true)
        else:
          error("Expected `at = ...`, `facing = ...`, `clearance = ...`, or `grounded` in mark", prop)
    else:
      error("Expected indented mark properties", mst)

    if posExpr == nil:
      error("Mark '" & mIdent.strVal & "' must specify `at = worldPoint(...)`", mst)

    let mNameLit = newLit(mIdent.strVal)
    let mEnumDot = nnkDotExpr.newTree(markEnumName, mIdent)
    let initNode = quote do:
      `marksVar`[`mEnumDot`] = EnvMark(
        name: `mNameLit`,
        position: `posExpr`,
        facing: `faceExpr`,
        clearance: float32(`clearExpr`),
        grounded: bool(`groundedExpr`),
      )
    initNode.copyLineInfo(mst)
    markInits.add initNode

  if markNames.len == 0:
    error("`marks:` must declare at least one named landmark", marksBlock)

  let markEnumDef = nnkTypeSection.newTree(
    nnkTypeDef.newTree(
      nnkPragmaExpr.newTree(
        makeExportedIdent(typePrefix & "Mark", isPub),
        nnkPragma.newTree(ident("pure"))
      ),
      newEmptyNode(),
      markEnumTy
    )
  )

  # 3. Parse `setups:` into compile-time Setup enum + compile-time mark reference checking!
  var setupEnumTy = nnkEnumTy.newTree(newEmptyNode())
  var setupNames = initHashSet[string]()
  var setupInits = newStmtList()
  let setupsVar = ident("setupsArr")

  proc resolveMarkRef(n: NimNode, role: string): NimNode =
    if n.kind != nnkIdent:
      error("Expected a declared mark identifier for " & role, n)
    if n.strVal notin markNames:
      error("Unknown mark '" & n.strVal & "' in " & role & " (not declared in `marks:`)", n)
    nnkDotExpr.newTree(markEnumName, n)

  for sst in setupsBlock:
    if sst.kind == nnkCommentStmt: continue
    if sst.kind != nnkCall or sst.len != 2 or sst[0].kind != nnkIdent:
      error("Expected `setupName:` block inside `setups:`", sst)
    let sIdent = sst[0]
    if setupNames.containsOrIncl(sIdent.strVal):
      error("Duplicate camera setup: " & sIdent.strVal, sIdent)
    setupEnumTy.add sIdent

    let sEnumDot = nnkDotExpr.newTree(setupEnumName, sIdent)
    let sNameLit = newLit(sIdent.strVal)
    var eyeExpr: NimNode = nil
    var aimMarkRef: NimNode = nil
    var focusMarkRef: NimNode = nil
    var hasRack = false
    var rackToRef: NimNode = nil
    var rackStartExpr: NimNode = newLit(0'f32)
    var rackEndExpr: NimNode = newLit(1'f32)
    var cfgStmts = newStmtList()
    let cfgSym = genSym(nskVar, "setupCfg")

    for prop in sst[1]:
      if prop.kind == nnkCommentStmt: continue
      if prop.kind == nnkAsgn and prop[0].kind == nnkIdent:
        let k = prop[0].strVal
        let v = prop[1]
        case k
        of "eye":
          eyeExpr = v
        of "aim":
          aimMarkRef = resolveMarkRef(v, "setup `" & sIdent.strVal & "` aim")
        of "aimOffset":
          cfgStmts.add assignField(cfgSym, "aimOffset", v)
        of "focus":
          # Supports `focus = idol` OR `focus = rack(nearMark, farMark, t0..t1)`
          if v.kind == nnkCall and v[0].eqIdent("rack") and v.len == 4:
            focusMarkRef = resolveMarkRef(v[1], "rack focus start")
            rackToRef = resolveMarkRef(v[2], "rack focus target")
            if v[3].kind != nnkInfix or not v[3][0].eqIdent(".."):
              error("rack focus third argument must be a `startSec..endSec` range", v[3])
            rackStartExpr = v[3][1]
            rackEndExpr = v[3][2]
            hasRack = true
          else:
            focusMarkRef = resolveMarkRef(v, "setup `" & sIdent.strVal & "` focus")
        of "mm":
          checkStaticRange("mm", v, 8.0, 600.0)
          cfgStmts.add assignCast(cfgSym, "mm", "float32", v)
        of "gateMm":
          checkStaticRange("gateMm", v, 4.0, 120.0)
          cfgStmts.add assignCast(cfgSym, "gateMm", "float32", v)
        of "stop":
          checkStaticRange("stop", v, 0.7, 64.0)
          cfgStmts.add assignCast(cfgSym, "stop", "float32", v)
        of "fov":
          checkStaticRange("fov", v, 2.0, 165.0)
          cfgStmts.add assignCast(cfgSym, "fovDeg", "float32", v)
        of "lens":
          cfgStmts.add assignField(cfgSym, "lensKind", v)
        of "duration":
          checkStaticRange("duration", v, 0.01, 3600.0)
          cfgStmts.add assignCast(cfgSym, "durationSec", "float32", v)
        of "exposureScale":
          cfgStmts.add assignCast(cfgSym, "exposureScale", "float32", v)
        of "support":
          cfgStmts.add assignField(cfgSym, "support", v)
        else:
          error("Unknown camera setup property: " & k, prop)
      elif prop.kind in {nnkCall, nnkCommand} and prop[0].eqIdent("move"):
        # move(t0..t1, slide = ..., rise = ..., advance = ..., arc = ..., pan = ..., tilt = ...)
        if prop.len < 2 or prop[1].kind != nnkInfix or not prop[1][0].eqIdent(".."):
          error("Expected `move(startSec..endSec, slide=..., rise=..., advance=..., arc=..., pan=..., tilt=...)`", prop)
        let t0 = prop[1][1]
        let t1 = prop[1][2]
        let mvSym = genSym(nskVar, "mv")
        var mvAssigns = newStmtList()
        for argIdx in 2..<prop.len:
          let a = prop[argIdx]
          if a.kind != nnkExprEqExpr or a[0].kind != nnkIdent:
            error("Expected named move argument (slide, rise, advance, arc, pan, tilt)", a)
          let av = a[1]
          case a[0].strVal
          of "slide": mvAssigns.add assignCast(mvSym, "slide", "float32", av)
          of "rise": mvAssigns.add assignCast(mvSym, "rise", "float32", av)
          of "advance": mvAssigns.add assignCast(mvSym, "advance", "float32", av)
          of "arc": mvAssigns.add assignCast(mvSym, "arcDeg", "float32", av)
          of "pan": mvAssigns.add assignCast(mvSym, "panDeg", "float32", av)
          of "tilt": mvAssigns.add assignCast(mvSym, "tiltDeg", "float32", av)
          else: error("Unknown move parameter: " & a[0].strVal, a)
        cfgStmts.add quote do:
          var `mvSym` = EnvCameraMove(startSec: float32(`t0`), endSec: float32(`t1`))
          `mvAssigns`
          `cfgSym`.moves.add `mvSym`
      else:
        error("Expected setup field assignment or `move(...)` inside setup `" & sIdent.strVal & "`", prop)

    if eyeExpr == nil: error("Setup `" & sIdent.strVal & "` must declare `eye = worldPoint(...)`", sst)
    if aimMarkRef == nil: error("Setup `" & sIdent.strVal & "` must declare `aim = <mark>`", sst)
    if focusMarkRef == nil: focusMarkRef = aimMarkRef

    var rackAssign = newStmtList()
    if hasRack:
      rackAssign.add quote do:
        `cfgSym`.hasRack = true
        `cfgSym`.rackToMark = `rackToRef`
        `cfgSym`.rackStartSec = float32(`rackStartExpr`)
        `cfgSym`.rackEndSec = float32(`rackEndExpr`)

    let setupNode = quote do:
      var `cfgSym` = defaultEnvCameraSetup[`markEnumName`](`sNameLit`, `aimMarkRef`)
      `cfgSym`.eye = `eyeExpr`
      `cfgSym`.focusMark = `focusMarkRef`
      `rackAssign`
      `cfgStmts`
      `setupsVar`[`sEnumDot`] = `cfgSym`
    setupNode.copyLineInfo(sst)
    setupInits.add setupNode

  if setupNames.len == 0:
    error("`setups:` must declare at least one named camera setup", setupsBlock)

  let setupEnumDef = nnkTypeSection.newTree(
    nnkTypeDef.newTree(
      nnkPragmaExpr.newTree(
        makeExportedIdent(typePrefix & "Setup", isPub),
        nnkPragma.newTree(ident("pure"))
      ),
      newEmptyNode(),
      setupEnumTy
    )
  )

  # 4. Parse `climate:` assignments
  var climateStmts = newStmtList()
  for cst in climateBlock:
    if cst.kind == nnkCommentStmt: continue
    if cst.kind != nnkAsgn or cst[0].kind != nnkIdent:
      error("Expected `field = value` in `climate:`", cst)
    let k = cst[0].strVal
    let v = cst[1]
    case k
    of "sunDir": climateStmts.add assignField(climateId, "sunDir", v)
    of "sunColor": climateStmts.add assignField(climateId, "sunColor", v)
    of "sunDiameter": climateStmts.add assignCast(climateId, "sunDiameterDeg", "float32", v)
    of "skyHorizon": climateStmts.add assignField(climateId, "skyHorizon", v)
    of "skyZenith": climateStmts.add assignField(climateId, "skyZenith", v)
    of "ambient": climateStmts.add assignField(climateId, "ambient", v)
    of "wind": climateStmts.add assignField(climateId, "wind", v)
    of "humidity":
      checkStaticRange("humidity", v, 0.0, 1.0)
      climateStmts.add assignCast(climateId, "humidity", "float32", v)
    of "dust":
      checkStaticRange("dust", v, 0.0, 5.0)
      climateStmts.add assignCast(climateId, "dust", "float32", v)
    of "waterLevel": climateStmts.add assignCast(climateId, "waterLevel", "float32", v)
    of "exposure":
      checkStaticRange("exposure", v, 0.01, 64.0)
      climateStmts.add assignCast(climateId, "exposure", "float32", v)
    of "film": climateStmts.add assignField(climateId, "film", v)
    of "bounces":
      checkStaticRange("bounces", v, 0.0, 8.0)
      climateStmts.add assignCast(climateId, "bounces", "int", v)
    of "bloom": climateStmts.add assignCast(climateId, "bloom", "float32", v)
    of "halation": climateStmts.add assignCast(climateId, "halation", "float32", v)
    of "grain": climateStmts.add assignCast(climateId, "grain", "float32", v)
    of "vignette": climateStmts.add assignCast(climateId, "vignette", "float32", v)
    of "extinction": climateStmts.add assignField(climateId, "extinction", v)
    of "clouds":
      checkStaticRange("clouds", v, 0.0, 1.0)
      climateStmts.add assignCast(climateId, "clouds", "float32", v)
    of "visibility": climateStmts.add assignCast(climateId, "visibility", "float32", v)
    of "hazeStart": climateStmts.add assignCast(climateId, "hazeStart", "float32", v)
    of "contactRange": climateStmts.add assignCast(climateId, "contactRange", "float32", v)
    of "spectral": climateStmts.add assignCast(climateId, "spectral", "bool", v)
    of "sunKelvin":
      checkStaticRange("sunKelvin", v, 1000.0, 25000.0)
      climateStmts.add assignCast(climateId, "sunKelvin", "float32", v)
    of "entropyRadius":
      checkStaticRange("entropyRadius", v, 0.0, 1.5)
      climateStmts.add assignCast(climateId, "entropyRadius", "float32", v)
    else: error("Unknown climate field: " & k, cst)

  # 5. Parse `atmosphere:`
  let airVar = ident("airSpec")
  var airStmts = newStmtList()
  if airBlock != nil:
    airStmts.add assignField(airVar, "enabled", newLit(true))
    for ast in airBlock:
      if ast.kind == nnkCommentStmt: continue
      if ast.kind == nnkAsgn and ast[0].kind == nnkIdent:
        let k = ast[0].strVal
        let v = ast[1]
        case k
        of "low": airStmts.add assignField(airVar, "low", v)
        of "high": airStmts.add assignField(airVar, "high", v)
        of "bounds":
          if v.kind != nnkTupleConstr or v.len != 2:
            error("`bounds` must be a `(lowPoint, highPoint)` tuple", v)
          airStmts.add assignField(airVar, "low", v[0])
          airStmts.add assignField(airVar, "high", v[1])
        of "extinction": airStmts.add assignCast(airVar, "extinction", "float32", v)
        of "ambient": airStmts.add assignField(airVar, "ambient", v)
        of "resolution": airStmts.add assignField(airVar, "resolution", v)
        of "step": airStmts.add assignCast(airVar, "step", "float32", v)
        of "albedo": airStmts.add assignCast(airVar, "albedo", "float32", v)
        of "sunScatter": airStmts.add assignCast(airVar, "sunScatter", "float32", v)
        of "modulation": airStmts.add assignField(airVar, "modulation", v)
        else: error("Unknown atmosphere field: " & k, ast)
      elif ast.kind == nnkCall and ast[0].eqIdent("modulation") and ast.len == 4:
        let pId = ast[1]; let tId = ast[2]; let mBody = ast[3]
        airStmts.add quote do:
          `airVar`.modulation = proc(`pId`: Point[World], `tId`: Tick): float32 {.nimcall, gcsafe, raises: [].} =
            `mBody`
      else:
        error("Expected atmosphere assignment or `modulation(p, t):`", ast)

  # 6. Parse `lights:`
  let lightsVar = ident("lightsSeq")
  var lightStmts = newStmtList()
  if lightsBlock != nil:
    for lst in lightsBlock:
      if lst.kind == nnkCommentStmt: continue
      if lst.kind notin {nnkCall, nnkCommand} or lst.len != 3 or lst[0].kind != nnkIdent:
        error("Expected `spot \"name\":` or `point \"name\":` inside `lights:`", lst)
      let kindStr = lst[0].strVal
      let lKind =
        if kindStr == "spot": nnkDotExpr.newTree(bindSym("EnvLightKind"), ident("spot"))
        elif kindStr == "point": nnkDotExpr.newTree(bindSym("EnvLightKind"), ident("point"))
        else: error("Light kind must be `spot` or `point`, got: " & kindStr, lst[0])
      let lName = lst[1]
      let lSym = genSym(nskVar, "envLight")
      var lProps = newStmtList()
      for lp in lst[2]:
        if lp.kind == nnkCommentStmt: continue
        if lp.kind != nnkAsgn or lp[0].kind != nnkIdent:
          error("Expected `field = value` in light declaration", lp)
        let k = lp[0].strVal; let v = lp[1]
        case k
        of "at", "position": lProps.add assignField(lSym, "position", v)
        of "aim", "target": lProps.add assignField(lSym, "target", v)
        of "power": lProps.add assignField(lSym, "power", v)
        of "angle": lProps.add assignCast(lSym, "angleDeg", "float32", v)
        of "softness": lProps.add assignCast(lSym, "softness", "float32", v)
        of "radius": lProps.add assignCast(lSym, "radius", "float32", v)
        of "phase": lProps.add assignCast(lSym, "phase", "float32", v)
        of "flicker":
          if v.kind != nnkTupleConstr or v.len != 2:
            error("`flicker` must be `(amplitude, hz)`", v)
          lProps.add assignCast(lSym, "flickerAmp", "float32", v[0])
          lProps.add assignCast(lSym, "flickerHz", "float32", v[1])
        else: error("Unknown light property: " & k, lp)
      lightStmts.add quote do:
        var `lSym` = EnvLight(name: `lName`, kind: `lKind`, angleDeg: 28'f32, softness: 0.25'f32, radius: 0.15'f32)
        `lProps`
        `lightsVar`.add checkedLight(`lSym`)

  # 7. Parse `sound:`
  let soundVar = ident("soundSpec")
  var soundStmts = newStmtList()
  if soundBlock != nil:
    for sst in soundBlock:
      if sst.kind == nnkCommentStmt: continue
      if sst.kind != nnkAsgn or sst[0].kind != nnkIdent:
        error("Expected `field = value` inside `sound:`", sst)
      let k = sst[0].strVal; let v = sst[1]
      case k
      of "roomReverb": soundStmts.add assignCast(soundVar, "roomReverb", "float32", v)
      of "airGain": soundStmts.add assignCast(soundVar, "airGain", "float32", v)
      of "windGain": soundStmts.add assignCast(soundVar, "windGain", "float32", v)
      of "dripRateHz": soundStmts.add assignCast(soundVar, "dripRateHz", "float32", v)
      of "rumbleGain": soundStmts.add assignCast(soundVar, "rumbleGain", "float32", v)
      of "seed": soundStmts.add assignCast(soundVar, "seed", "uint32", v)
      else: error("Unknown sound field: " & k, sst)

  # 8. Parse `ground(x, z):`, `sky(eye, ray, tick):`, `static:`, and `live(t):`
  let groundInit =
    if groundNode != nil:
      if groundNode.kind != nnkCall or groundNode.len != 4:
        error("Expected `ground(x, z): <expr>`", groundNode)
      let gx = groundNode[1]; let gz = groundNode[2]; let gBody = groundNode[3]
      quote do:
        proc(`gx`, `gz`: float32): float32 {.closure, gcsafe, raises: [].} =
          `gBody`
    else:
      quote do:
        proc(x, z: float32): float32 {.closure, gcsafe, raises: [].} = 0'f32

  let skyInit =
    if skyNode != nil:
      if skyNode.kind == nnkCall and skyNode.len == 2 and skyNode[1].kind == nnkStmtList and skyNode[1].len == 1:
        skyNode[1][0]
      elif skyNode.kind == nnkCommand and skyNode.len == 2:
        skyNode[1]
      else:
        error("Expected `sky: mySkyProc` (nimcall Environment proc)", skyNode)
    else:
      bindSym("defaultEnvSky")

  let artId = ident("art")
  let rootMountId = ident("rootMount")
  let keepOutsId = ident("keepOuts")
  let markHelperId = ident("mark")
  let staticPiecesId = ident("staticPiecesBuilt")

  let staticBuildStmt =
    if staticBlock != nil:
      quote do:
        var staged: Sculpture
        block:
          var `artId` {.inject.} = staged
          let `rootMountId` {.inject.} = root()
          `staticBlock`
          staged = move(`artId`)
        if staged.dynamics.len != 0:
          raise newException(ValueError, "Environment static block cannot own a live simulation")
        if `climateId`.entropyRadius > 0'f32:
          bakeSceneEntropy(staged, contactRadiusM = `climateId`.entropyRadius, preserveExisting = true)
        `staticPiecesId` = move(staged.pieces)
    else:
      newStmtList()

  let liveInit =
    if liveNode != nil:
      if liveNode.kind != nnkCall or liveNode.len != 3:
        error("Expected `live(t): <stmts>`", liveNode)
      let tArg = liveNode[1]
      let lBody = liveNode[2]
      quote do:
        proc(`artId`: var Sculpture, `climateId`: EnvClimate, `tArg`: Tick) {.closure.} =
          let `rootMountId` {.inject.} = root()
          `lBody`
    else:
      quote do: nil

  let envNameLit = newLit(baseName)
  let defParamsExport = makeExportedIdent("default" & typePrefix & "Params", isPub)
  let ctorExport = makeExportedIdent(baseName, isPub)

  result = quote do:
    `paramsTypeDef`
    `markEnumDef`
    `setupEnumDef`

    func `defParamsExport`(): `paramsTypeName` =
      `paramDefaultArgs`

    proc `ctorExport`(`paramsId`: `paramsTypeName` = `defaultParamsName`()): WorldEnvironment[`markEnumName`, `setupEnumName`] =
      var `climateId` = defaultEnvClimate()
      `climateStmts`
      `climateId` = checkedClimate(`climateId`)

      let `heightFnId`: EnvHeightFn = `groundInit`
      template heightAt(x, z: float32): float32 {.used.} = `heightFnId`(x, z)

      var `marksVar`: array[`markEnumName`, EnvMark]
      `markInits`
      template `markHelperId`(m: `markEnumName`): Point[World] {.used.} = `marksVar`[m].position

      var `setupsVar`: array[`setupEnumName`, EnvCameraSetup[`markEnumName`]]
      `setupInits`

      var `airVar` = defaultEnvAir()
      `airStmts`
      `airVar` = checkedAir(`airVar`)

      var `lightsVar`: seq[EnvLight]
      `lightStmts`

      var `soundVar` = defaultEnvSound()
      `soundStmts`

      var `keepOutsId`: seq[KeepOut]
      var `staticPiecesId`: seq[Piece]
      `staticBuildStmt`

      let liveProc: EnvLiveFn = `liveInit`

      result = WorldEnvironment[`markEnumName`, `setupEnumName`](
        name: `envNameLit`,
        climate: `climateId`,
        air: `airVar`,
        lights: `lightsVar`,
        marks: `marksVar`,
        keepOuts: `keepOutsId`,
        setups: `setupsVar`,
        sound: `soundVar`,
        heightFn: `heightFnId`,
        skyFn: `skyInit`,
        staticPieces: `staticPiecesId`,
        liveFn: liveProc,
        pristine: defined(sculptPristine),
      )

  result.copyLineInfo(body)
  when defined(showEnvironment):
    echo result.repr

# ---------------------------------------------------------------------------
# Compile-Time Metaprogrammed Live World Control Macro: `envControl`
# ---------------------------------------------------------------------------

macro envControl*(head, setupEnumTy, body: untyped): untyped =
  ## Compile-time checked live choreography macro over ANY compiled `WorldEnvironment[M, S]`.
  ## Syntax:
  ##   envControl pub myChoreography, ChachapoyanTempleSetup:
  ##     at 0.0..2.5:
  ##       setup establishing
  ##       sweep sunShiftX, -1.2 -> 0.6
  ##       sweep waterDeltaY, -0.02 -> 0.01
  ##       sweep dust, 0.5 -> 1.7
  ##       sweep practicalPower, 0.4 -> 1.9
  ##       hold windScale, 1.8
  ##
  ## Validates at compile time:
  ## - Strictly forward, non-overlapping beat intervals (`t0 < t1`, chronological order)
  ## - Typed `Setup` enum resolution on every `setup` directive
  ## - Valid physical channel names & physical bounds (`dust >= 0`, `sunPower >= 0`, etc.)
  ## Generates:
  ## - `const <name>DurationSec*`
  ## - `func <name>State*(sec: float32): tuple[setup: S, localSec: float32, ctrl: EnvLiveControl]`
  ## - `proc <name>*[M](env: WorldEnvironment[M, S]): Composition`
  let (isPub, nameNode) = parseEnvName(head)
  let baseName = nameNode.strVal
  if body.kind != nnkStmtList or body.len == 0:
    error("envControl requires at least one `at t0..t1:` beat", body)

  let secId = ident("sec")
  let ctrlId = ident("ctrl")
  let uId = ident("u")
  var ifBranches = newNimNode(nnkIfStmt)
  var prevEnd = -1.0e9
  var maxEndExpr: NimNode = newLit(0.0'f32)
  var beatCount = 0

  proc channelField(chName: string, node: NimNode): tuple[field: string, lo, hi: float64] =
    case chName
    of "sunShiftX": ("sunShiftX", -25.0, 25.0)
    of "sunShiftZ": ("sunShiftZ", -25.0, 25.0)
    of "sunPower": ("sunPower", 0.0, 12.0)
    of "practicalPower": ("practicalPower", 0.0, 12.0)
    of "dust", "dustScale": ("dustScale", 0.0, 5.0)
    of "waterDeltaY": ("waterDeltaY", -5.0, 5.0)
    of "windScale": ("windScale", 0.0, 10.0)
    of "exposure", "exposureScale": ("exposureScale", 0.05, 16.0)
    else:
      error("Unknown live environment channel '" & chName &
            "' (expected sunShiftX, sunShiftZ, sunPower, practicalPower, dust, waterDeltaY, windScale, exposure)", node)

  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind notin {nnkCommand, nnkCall} or st.len != 3 or not st[0].eqIdent("at"):
      error("Expected `at startSec..endSec:` beat inside envControl", st)
    let spanNode = st[1]
    if spanNode.kind != nnkInfix or not spanNode[0].eqIdent(".."):
      error("Expected `startSec..endSec` interval after `at`", spanNode)
    let t0Node = spanNode[1]
    let t1Node = spanNode[2]
    let t0Static = tryStaticFloat(t0Node)
    let t1Static = tryStaticFloat(t1Node)
    if t0Static.ok and t1Static.ok:
      if t0Static.val < 0.0 or t1Static.val <= t0Static.val:
        error("Beat interval must satisfy 0 <= startSec < endSec", spanNode)
      if beatCount > 0 and t0Static.val < prevEnd - 1e-6:
        error("Overlapping or out-of-order envControl beat (starts at " & $t0Static.val &
              "s before previous beat ends at " & $prevEnd & "s)", spanNode)
      prevEnd = t1Static.val
    maxEndExpr = t1Node

    var setupExpr: NimNode = nil
    var modStmts = newStmtList()
    for line in st[2]:
      if line.kind == nnkCommentStmt: continue
      if line.kind notin {nnkCommand, nnkCall} or line.len < 2 or line[0].kind != nnkIdent:
        error("Expected `setup <name>`, `sweep <channel>, a -> b`, or `hold <channel>, val`", line)
      let verb = line[0].strVal
      case verb
      of "setup":
        if line.len != 2 or line[1].kind != nnkIdent:
          error("Expected `setup <SetupEnumValue>`", line)
        if setupExpr != nil:
          error("Duplicate `setup` inside the same beat", line)
        setupExpr = nnkDotExpr.newTree(setupEnumTy, line[1])
      of "hold":
        if line.len != 3 or line[1].kind != nnkIdent:
          error("Expected `hold <channel>, <value>`", line)
        let ch = channelField(line[1].strVal, line[1])
        checkStaticRange(line[1].strVal, line[2], ch.lo, ch.hi)
        modStmts.add assignCast(ctrlId, ch.field, "float32", line[2])
      of "sweep":
        if line.len != 3 or line[1].kind != nnkIdent:
          error("Expected `sweep <channel>, startVal -> endVal`", line)
        let ch = channelField(line[1].strVal, line[1])
        let arrow = line[2]
        if arrow.kind != nnkInfix or not arrow[0].eqIdent("->"):
          error("Expected `startVal -> endVal` in sweep", arrow)
        let aVal = arrow[1]
        let bVal = arrow[2]
        checkStaticRange(line[1].strVal & " start", aVal, ch.lo, ch.hi)
        checkStaticRange(line[1].strVal & " end", bVal, ch.lo, ch.hi)
        let lhs = nnkDotExpr.newTree(ctrlId, ident(ch.field))
        modStmts.add quote do:
          `lhs` = lerp(float32(`aVal`), float32(`bVal`), `uId`)
      else:
        error("Unknown envControl directive '" & verb & "' (expected setup, sweep, or hold)", line)

    if setupExpr == nil:
      error("Each `at` beat must declare a `setup <name>`", st)

    let branchBody = quote do:
      let `uId` {.used.} = ease(float32(`t0Node`), float32(`t1Node`), `secId`)
      var `ctrlId` = defaultEnvLiveControl()
      `modStmts`
      return (`setupExpr`, max(0'f32, `secId` - float32(`t0Node`)), `ctrlId`)
    branchBody.copyLineInfo(st)

    let cond = quote do:
      `secId` < float32(`t1Node`)
    ifBranches.add nnkElifBranch.newTree(cond, branchBody)
    inc beatCount

  # Fallback `else:` holds the final beat's end state cleanly
  let lastBody = copyNimTree(ifBranches[^1][1])
  ifBranches.add nnkElse.newTree(lastBody)

  let durConstName = makeExportedIdent(baseName & "DurationSec", isPub)
  let stateFuncName = makeExportedIdent(baseName & "State", isPub)
  let stateCallIdent = ident(baseName & "State")
  let compProcName = makeExportedIdent(baseName, isPub)
  let mGen = ident("M")

  result = quote do:
    const `durConstName`* = float32(`maxEndExpr`)

    func `stateFuncName`(`secId`: float32): tuple[setup: `setupEnumTy`, localSec: float32, ctrl: EnvLiveControl] =
      `ifBranches`

    proc `compProcName`[`mGen`](env: WorldEnvironment[`mGen`, `setupEnumTy`]): Composition =
      result = proc(t: Tick): Exposure =
        let s = max(0'f32, float32(int64(t)) / 48000'f32)
        let st = `stateCallIdent`(s)
        env.renderLive(st.setup, t, st.ctrl, localSecOverride = st.localSec)

  # Avoid double `*` when isPub=true on durConstName
  if isPub:
    result[0][0][0] = nnkPostfix.newTree(ident("*"), ident(baseName & "DurationSec"))
  else:
    result[0][0][0] = ident(baseName & "DurationSec")
  result.copyLineInfo(body)
  when defined(showEnvControl):
    echo result.repr
