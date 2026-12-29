## "Sands of Arrakis" — 4.0-second 24 fps single-take Dune cinema shot in pure Nim (`sculpt/terrain`).
## Smooth Villeneuve / Greig Fraser rising crane + rack-focus reveal:
## - Opens 9.5 cm above a sunlit Sahara ripple crest packed with 100,000+ physical 3D quartz,
##   iron-oxide, feldspar, black magnetite & spice grains casting individual micro-shadows
## - Surging desert wind gust lifts 14,000 ballistic 3D saltating sand particles hopping & whipping
##   left-to-right across the sunlit ripple crest with 180-deg cinema shutter motion blur
## - Camera glides smoothly back and upward to 36 cm while pulling focus from 0.65m foreground grains
##   out to the monumental 3-chain star-dune erg, velvety 32-deg dark-umber slip faces & Wadi Rum mesas!
import std/math
import ../../src/sculpt
import ../../src/sculpt/cinema
import ./scifi_worlds

const
  ArrakisShotDurationSec* = 3.5'f32
  ArrakisShotFrames* = 84 # 3.5s @ 24 fps

func arrakisGust*(sec: float32): float32 =
  ## Organic desert wind gust envelope [0..1] shared between visual 3D saltation & stereo wind audio!
  let baseWind = 0.42'f32 + 0.08'f32 * sin(sec * 2.3'f32 + 0.4'f32)
  # Primary sweeping gust surging cleanly across 0.9s..2.8s (peaks right during the crane lift & focus pull!)
  let surge1 = 0.58'f32 * exp(-pow((sec - 1.75'f32) / 0.78'f32, 2'f32))
  let eddy = 0.10'f32 * sin(sec * 6.2'f32 - 0.9'f32) * smoothstep(0.4'f32, 1.5'f32, sec)
  clamp(baseWind + surge1 + eddy, 0.28'f32, 1.0'f32)

func easeInOutCubic(x: float32): float32 {.inline.} =
  let t = clamp(x, 0.0'f32, 1.0'f32)
  if t < 0.5'f32: 4.0'f32 * t * t * t
  else: 1.0'f32 - pow(-2.0'f32 * t + 2.0'f32, 3.0'f32) * 0.5'f32

proc arrakisCinemaShot*(t: Tick, bounces = 2): Exposure =
  ## Single-take 4.0s Dune cinema shot bridging tactile 3D sand-grain macro -> monumental star-dune erg!
  ensureArrakisMacro()
  let sec = clamp(float32(int64(t)) / 48000.0'f32, 0.0'f32, ArrakisShotDurationSec)
  let u = sec / ArrakisShotDurationSec # 0..1 across 4.0s

  # Phase curves:
  # 0.0..0.22 -> intimate macro glide right across the sand grains
  # 0.18..0.92 -> smooth rising crane + gentle backward/lateral arc + cinema rack focus to monumental dunes!
  let liftT = easeInOutCubic(smoothstep(0.14'f32, 0.96'f32, u))
  let focusT = easeInOutCubic(smoothstep(0.24'f32, 0.88'f32, u))
  let gust = arrakisGust(sec)

  # Subtle organic camera glide from macro perch (z=3.02, h=+9.5cm) to monumental ground-skimming wide (z=3.58, h=+34cm)!
  let driftX = 0.16'f32 * sin(u * float32(PI) * 0.85'f32)
  let ex = lerp(-2.22'f32, -2.16'f32, liftT) + driftX
  let ez = lerp(3.02'f32, 3.58'f32, liftT)
  let eg = sampleGround(arrakisPatch, ex, ez)
  let ripE = aeolianRipple(ex, ez)
  let camH = lerp(0.095'f32, 0.34'f32, liftT)
  let eye = worldPoint(ex, eg.height + ripE.h + camH, ez)

  # Smooth pitch-up & horizon reveal from near ripple crest (z=2.38) -> monumental star-dune erg (z=-34)!
  let tMacro = worldPoint(-2.14'f32 + driftX * 0.4'f32, sampleGround(arrakisPatch, -2.14'f32, 2.38'f32).height + aeolianRipple(-2.14'f32, 2.38'f32).h + 0.014'f32, 2.38'f32)
  let tWideBase = sampleGround(arrakisPatch, 1.5'f32, -34.0'f32)
  let tWide = worldPoint(1.5'f32, tWideBase.height + 1.55'f32, -34.0'f32)
  # Interpolate look direction smoothly on the unit sphere so tilt speed stays buttery constant (no pitch jump!)
  let dMacro = unit((tMacro - eye).rawVec3)
  let dWide = unit((tWide - eye).rawVec3)
  let lookDir = unit(lerp(dMacro, dWide, liftT))
  let target = worldPoint(eye.rawVec3[0] + lookDir[0] * 10.0'f32,
                          eye.rawVec3[1] + lookDir[1] * 10.0'f32,
                          eye.rawVec3[2] + lookDir[2] * 10.0'f32)

  # Gentle zoom-out from 27-deg tactile macro lens -> 34-deg sweeping 65mm wide!
  let fovDeg = lerp(27.0'f32, 34.0'f32, liftT)
  result = composeShot(t, eye, target, degrees(fovDeg))

  # Subtle living desert sunlight drifting slightly warmer & lower during the 4s take!
  let sunDir = unit(vec3(-0.92'f32, lerp(0.185'f32, 0.230'f32, liftT), lerp(-0.31'f32, -0.35'f32, liftT)))
  let sunEnergy = lerp(vec3(15.0, 8.6, 4.1), vec3(13.8, 8.2, 4.1), liftT)
  result.light.illuminate(sunlight(Direction[World](sunDir), sunEnergy, degrees(1.3)), arrakisSky, bounces)
  result.light.film = fmAgXPunchy
  result.light.exposure = 1.04'f32

  # Smooth cinema rack-focus from 0.65m (individual quartz grains!) -> 12m (monumental erg!)
  # Log-space interpolation feels identical to a real Zeiss/ARRI follow-focus pull!
  let focusDist = exp(lerp(ln(0.66'f32), ln(12.0'f32), focusT))
  result.light.focus = focusDist
  result.light.aperture = lerp(0.0048'f32, 0.0007'f32, focusT)
  result.light.stratifyLens = true
  result.light.bloom = 0.028'f32
  result.light.halation = 0.021'f32
  result.light.grain = 0.006'f32
  result.light.vignette = 0.25'f32
  result.light.extinction = vec3(0.0, 0.0, 0.0)
  result.light.hazeStart = 0.0'f32

  # Static cached planetary terrain & 180,000+ physical 3D surface grains (ZERO per-frame rebuild cost!)
  let m = root().child("arrakisShot", identity[Local, Local]())
  result.art.put(m, "erg", arrakisPatch.mesh, arrakisSand())
  result.art.put(m, "foreRipples", arrakisForeMesh, arrakisSand())
  result.art.put(m, "macroSand", arrakisMacroMesh, arrakisSand())
  result.art.put(m, "macroCoarse", arrakisMacroGrains, sandGrain())
  result.art.put(m, "macroFine", arrakisMacroFine, sandGrain())
  if arrakisForeGrains.triangles.len > 0:
    result.art.put(m, "foreGrains", arrakisForeGrains, sandGrain())

  # LIVE ANIMATED BALLISTIC SALTATION PARTICLES: 13,500 physical 3D quartz/magnetite/spice grains
  # whipping & hopping left-to-right across the sunlit ripple crest in the surging desert gust!
  let saltHeightFn: GroundUplift = proc(wx, wz: float32): float32 =
    let gs = sampleGround(arrakisPatch, wx, wz)
    let rip = aeolianRipple(wx, wz)
    gs.height + 0.0030'f32 + rip.h
  # Dense near-macro saltation stream whipping right over the sunlit ripple crests in front of the lens!
  let nearSalt = scatterSaltationAt(
    arrakisPatch, count = 11500, timeSec = sec,
    windVelX = 1.75'f32, windVelZ = -0.32'f32, gustFactor = gust,
    minRad = 0.00060'f32, maxRad = 0.00175'f32,
    boxMinX = -3.05'f32, boxMaxX = -1.10'f32, boxMinZ = 1.25'f32, boxMaxZ = 3.15'f32,
    maxHopH = 0.13'f32, seed = 10903'u32, surfaceHeightFn = saltHeightFn)
  if nearSalt.triangles.len > 0:
    result.art.put(m, "saltationNear", nearSalt, sandGrain())
  # Broader sweeping sand-drift stream skimming across the wider foreground erg as the camera rises!
  let wideSalt = scatterSaltationAt(
    arrakisPatch, count = 8500, timeSec = sec,
    windVelX = 2.45'f32, windVelZ = -0.48'f32, gustFactor = gust,
    minRad = 0.00090'f32, maxRad = 0.00240'f32,
    boxMinX = -4.5'f32, boxMaxX = 0.4'f32, boxMinZ = -1.8'f32, boxMaxZ = 3.2'f32,
    maxHopH = 0.24'f32, seed = 10979'u32, surfaceHeightFn = saltHeightFn)
  if wideSalt.triangles.len > 0:
    result.art.put(m, "saltationWide", wideSalt, sandGrain())

when isMainModule:
  film(proc(t: Tick): Exposure = arrakisCinemaShot(t))
