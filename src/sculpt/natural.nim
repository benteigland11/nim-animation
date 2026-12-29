## Default realism for a shot you light and compose by hand.
##
## `composeScene`, `SceneStage` and `environment` worlds do this by themselves.
## For anything else, wrap the finished shot or the whole film once:
##
##   let film = natural(edit(opening, cuts))
##
## Plain finishes get wear, wide land gets earth, a blank sky gets clouds lit by
## the shot's sun, and far things fade into haze. Light, lens, exposure, skies
## with clouds, haze you set and surfaces with their own shader stay as they are.
import ./[api, studio, director, effects, realism, openair]
export openair.OpenAir

proc addOpenAir*(light: var Studio; clouds = 0.36'f32; visibility = 3200'f32) =
  ## Clouds and distance haze for a sunlit studio with a sky. Does nothing to
  ## studio lighting, or where `openAir` is already set.
  if not (clouds in 0'f32..1'f32) or not (visibility >= 0 and visibility < Inf.float32):
    raise newException(ValueError, "Clouds run 0..1 and visibility is in metres, 0 for clear air")
  if not light.useMeshLights or light.environment == nil or light.sun.solidAngle <= 0 or
      light.openAir != default(OpenAir): return
  light.openAir = airOver(light.environment, light.sun.axis, light.sun.energy,
    clouds = clouds, extinction = light.extinction, visibility = visibility)

proc natural*(shot: Composition; start = Tick(0); past = Tick(0); clouds = 0.36'f32;
              visibility = 3200'f32; keep: seq[string] = @[]): Composition =
  ## The same shot with default realism. It runs from `start` until `past`, or to
  ## the end when `past` is zero. Pieces whose path starts with a `keep` prefix
  ## stay plain. A build with `-d:sculptPristine` returns the shot unchanged.
  if shot == nil: raise newException(ValueError, "Missing composition")
  when defined(sculptPristine): shot
  else:
    let authored = shot
    let kept = keep
    var known = false
    var steady: Steady
    result = proc(t: Tick): Exposure =
      if not known:
        steady = steadyOver(authored, start, past)
        known = true
      result = authored(t)
      result.light.addOpenAir(clouds, visibility)
      if result.light.openAir != default(OpenAir):
        result.art.camera.farM = max(result.art.camera.farM, farSight)
      result.art.liven(steady, kept)

proc natural*(film: Edit; clouds = 0.36'f32; visibility = 3200'f32; keep: seq[string] = @[]): Edit =
  ## Every shot of a film with default realism.
  film.mapShots(proc(shot: Composition; start, past: Tick): Composition =
    natural(shot, start, past, clouds, visibility, keep))
