## One differentiable polynomial, three coordinate systems, one blended surface.
import std/math
import ../../src/sculpt/implicit
import ../../src/sculpt/studio

proc alloy*(tick: Tick): tuple[art: Sculpture, light: Studio] =
  let angle = Turn*phase(tick, Tick(288000))
  let toroid = volume(field("toroid",
    (x*x + y*y + z*z + 0.94'f32 - t)*(x*x + y*y + z*z + 0.94'f32 - t) -
    4.0'f32*(x*x + z*z)))
  let b = toroid.placed(pitch(radians(Turn/4)))
  let c = toroid.placed(roll(radians(Turn/4)))
  let union = combine(combine(toroid, b, blendOp, 0.28), c, blendOp, 0.28)
  let shell = contour(union, localPoint(-1.5, -1.5, -1.5), localPoint(1.5, 1.5, 1.5),
                      70, seconds(0.035*sin(angle)))
  let chrome = enamel(vec3(0.29, 0.39, 0.61), 0.95, 0.2, vec3(0.84, 0.48, 0.34), 0.68)
  let lamp = enamel(vec3(0.99, 0.38, 0.18), 0.7, 0.4, glow = vec3(3, 0.6, 0.12))
  var art = Sculpture(tick: tick, camera: Camera(eye: worldPoint(0, 0, 5.8), target: worldPoint(0, 0, 0),
    up: worldDirection(0, 1, 0), vfovRad: 0.52, nearM: 0.1, farM: 20))
  assembly art, root():
    group "gyre", roll(radians(0.37))*yaw(radians(0.49+angle))*pitch(radians(0.54)):
      part "alloy", shell, chrome
      part "heart", ball(0.37, 48, 32), lamp
  var sky = atelier()
  sky.zenith = vec3(0.03, 0.008, 0.026)
  sky.horizon = vec3(0.17, 0.058, 0.055)
  sky.fill = vec3(0.54, 0.27, 0.53)
  sky.rim = vec3(0.54, 0.81, 1.98)
  sky.bloom = 0.13
  sky.power = vec3(1.76, 0.35, 0.17)
  (art, sky)
