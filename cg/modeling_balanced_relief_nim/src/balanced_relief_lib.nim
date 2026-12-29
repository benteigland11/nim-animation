## Cartesian frame with origin at the patch centre, +X along its first
## tangent, +Y along the second, +Z along the outward normal.
func balancedRelief*(areas, rise, sink: openArray[float32], peak: float32): seq[float32] =
  ## Vertex areas in square length units and dimensionless nonnegative
  ## rise/sink weights on the same samples. Peak is a nonnegative length.
  ## Returns normal offsets whose area integral is zero to roundoff.
  ## Unpaired or zero-area supports contribute nothing. The larger lobe
  ## is attenuated, never amplify a weak or clipped mask.
  if areas.len != rise.len or areas.len != sink.len or not (peak >= 0 and peak < Inf):
    raise newException(ValueError, "Expected matching samples and finite nonnegative peak")
  var a,b,maximum: float64
  result = newSeq[float32](areas.len)
  for i,area in areas:
    for x in [area,rise[i],sink[i]]:
      if not (x >= 0 and x < Inf): raise newException(ValueError, "Invalid area or mask")
    a += area.float64*rise[i]
    b += area.float64*sink[i]
    if area > 0: maximum = max(maximum,max(rise[i],sink[i]).float64)
  if min(a,b) == 0 or peak == 0: return
  let scale = peak.float64/max(1.0,maximum)
  let up = scale*min(1.0,b/a)
  let down = scale*min(1.0,a/b)
  for i,area in areas:
    if area > 0: result[i] = float32(up*rise[i]-down*sink[i])
