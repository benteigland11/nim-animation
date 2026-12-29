## Deep water height field. One spectrum supplies the visible surface and
## matched support samples for floating props at arbitrary shutter times.
import std/math
import ./motion
export motion

type
  Wave = object
    x, z, speed, phase, height: float32
  Sea* = object
    waves: seq[Wave]

proc swell*(sea: var Sea, wavelength, amplitude: Metres, heading: Degrees, phase = radians(0)) =
  let l = wavelength.toFloat32
  let a = heading.toRadians.toFloat32
  if not (l > 0 and isFinite(l) and amplitude.toFloat32 >= 0 and isFinite(amplitude.toFloat32) and
          isFinite(a) and isFinite(phase.toFloat32)):
    raise newException(ValueError,"Invalid wave")
  let k = Turn/l
  sea.waves.add Wave(x: k*cos(a), z: k*sin(a), speed: sqrt(9.81'f32*k),
                     height: amplitude.toFloat32, phase: phase.toFloat32)

func at*(sea: Sea, tick: Tick): Sea =
  ## Freeze the wave phases for repeated sampling at the same instant.
  for w in sea.waves:
    var v = w
    v.phase = float32((float64(w.phase)-float64(w.speed)*float64(int64(tick))/48000.0) mod float64(Turn))
    result.waves.add v

func heightAt*(sea: Sea, x,z: float32): float32 =
  for w in sea.waves:
    result += w.height*sin(x*w.x+z*w.z+w.phase)

func fitSupport*[T](sea: T, x,z: float32, length, width: Metres, heading = degrees(0),
             trim = metres(0)): Pose =
  ## Fit slopes across the footprint. Local bow is +X, beam is along Z.
  mixin heightAt
  let a = heading.toRadians.toFloat32
  let l = length.toFloat32*0.5'f32
  let b = width.toFloat32*0.5'f32
  if not (l > 0 and b > 0 and isFinite(l) and isFinite(b)):
    raise newException(ValueError,"Invalid floating footprint")
  let c = cos(a)
  let s = sin(a)
  template level(dx,dz: float32): float32 = sea.heightAt(x+c*dx+s*dz,z-s*dx+c*dz)
  let bow = level(l,0'f32)
  let stern = level(-l,0'f32)
  let left = level(0'f32,b)
  let right = level(0'f32,-b)
  moveBy(x, (bow+stern+left+right+sea.heightAt(x,z))*0.2'f32+trim.toFloat32,z)*
    yaw(heading.toRadians)*roll(radians(arctan2(bow-stern,2*l)))*
    pitch(radians(arctan2(right-left,2*b)))

proc waterMesh*(sea: Sea, nearZ, farZ, nearWidth, farWidth: Metres, across = 320,
                depth = 240, centerX = metres(0)): Mesh =
  ## Trapezoidal footprint with denser surface detail near the camera.
  let w = nearWidth.toFloat32
  let dw = farWidth.toFloat32-w
  let z0 = nearZ.toFloat32
  let dz = farZ.toFloat32-z0
  if not (w > 0 and w+dw > 0 and dz < 0):
    raise newException(ValueError,"Expected positive widths and decreasing Z")
  patch(across, depth, proc(u,v: float32): Point[Local] =
    let f = v*(0.25'f32+0.75'f32*v)
    let x = centerX.toFloat32+(u-0.5'f32)*(w+dw*f)
    let z = z0+dz*f
    localPoint(x,sea.heightAt(x,z),z))

func afloat*(sea: Sea, x,z: float32, length, width: Metres, heading = degrees(0),
             trim = metres(0)): Pose =
  fitSupport(sea,x,z,length,width,heading,trim)
