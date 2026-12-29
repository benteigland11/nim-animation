## Cartesian right-handed frame, origin at the filament root.
## +Z follows the guide axis. The first transverse step points along +X
## at zero phase. Positive turns rotate the transverse step toward +Y.
import std/math

iterator coilSteps*(length, axial, turns, phase: float32, segments: int): array[3,float32] =
  ## Equal-length displacements for a discrete helix. Axial is the fraction
  ## of contour length advancing along Z, phase is in radians. Integrate
  ## these steps in a fixed frame or one carried along a curved guide.
  if not (length > 0 and length < Inf and axial in 0'f32..1'f32 and
          abs(phase) < Inf and segments > 0 and abs(turns) < segments.float32/2):
    raise newException(ValueError, "Invalid length, axial fraction, phase or undersampled coil")
  let step = length/segments.float32
  let reach = step*sqrt((1-axial)*(1+axial))
  let angle = turns*(2*PI.float32/segments.float32)
  for k in 0..<segments:
    let a = phase + angle*k.float32
    yield [reach*cos(a), reach*sin(a), step*axial]
