## Cartesian, right handed. Origin on the backing sheet below the first pivot.
## +X along each hinge, +Y along the rail, +Z away from the backing sheet.
## For circular rails the origin is at the hub and +Y points radially outward.
import std/math

type
  FoldEnvelope* = object
    halfX*, halfY*, halfZ*: float64  ## Projected half extents in mm.

func valid(x: float64): bool = x >= 0 and x < Inf

func foldEnvelope*(width, height, depth, degrees: float64): FoldEnvelope =
  ## Positive full box dimensions in mm. Rotation about the centre hinge in degrees.
  if not (min(width,min(height,depth)) > 0 and valid(width+height+depth+abs(degrees))):
    raise newException(ValueError, "Expected finite angle and positive dimensions")
  let a = degToRad(degrees)
  let c = abs(cos(a))
  let s = abs(sin(a))
  FoldEnvelope(halfX: width/2, halfY: (c*height+s*depth)/2,
               halfZ: (s*height+c*depth)/2)

func railCentre*(box: FoldEnvelope, desired, previousEdge, gap: float64): float64 =
  ## Centres and previous high Y edge in mm. Nonnegative fit gap in mm.
  if not (valid(gap) and valid(abs(desired)) and valid(abs(previousEdge)) and
          valid(box.halfY)):
    raise newException(ValueError, "Invalid rail or clearance")
  max(desired, previousEdge+gap+box.halfY)

func ringCentre*(box: FoldEnvelope, count: int, desired, gap: float64): float64 =
  ## Equal sectors (at least three). Nonnegative requested radius and gap in mm.
  ## Keep the entire box half a gap inside each sector boundary.
  if count < 3 or not (valid(desired) and valid(gap) and valid(box.halfX) and valid(box.halfY)):
    raise newException(ValueError, "Invalid radial array")
  let halfAngle = PI / float64(count)
  max(desired, box.halfY + (box.halfX*cos(halfAngle)+gap/2)/sin(halfAngle))
