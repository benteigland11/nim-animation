## Cartesian raster. Origin at the upper left pixel centre, +X right, +Y down.
## Positive depth increases away from the viewer. Samples stored in row order.

import std/math

type
  VisibleTap* = tuple[index: int, weight: float32]
  Footprint* = object
    taps*: array[4, VisibleTap]
    count*: int
    coverage*: float32

func visibleFootprint*(width, height: int, labels: openArray[uint32],
                       depths: openArray[float32], x, y: float32,
                       label: uint32, predicted, tolerance: float32): Footprint =
  ## Width and height in pixels. (x,y) is a fractional pixel centre.
  ## Depths, positive predicted depth and nonnegative tolerance share units.
  ## Missing, out-of-frame and occluded taps contribute zero weight. Divide a
  ## weighted sum by the accepted coverage only after additional rejection.
  if width < 1 or height < 1 or labels.len div width != height or
      labels.len mod width != 0 or depths.len != labels.len:
    raise newException(ValueError, "Expected matching label and depth rasters")
  if not (tolerance >= 0 and tolerance < Inf):
    raise newException(ValueError, "Expected a finite nonnegative depth tolerance")
  if not (x > -1 and x < width.float32 and y > -1 and y < height.float32 and
          predicted > 0 and predicted < Inf): return
  let x0 = floor(x).int
  let y0 = floor(y).int
  let fx = x-x0.float32
  let fy = y-y0.float32
  for j in 0..1:
    if y0+j notin 0..<height: continue
    let wy = if j == 0: 1-fy else: fy
    for i in 0..1:
      if x0+i notin 0..<width: continue
      let idx = (y0+j)*width+x0+i
      let weight = wy*(if i == 0: 1-fx else: fx)
      if weight > 0 and labels[idx] == label and depths[idx] > 0 and
          abs(depths[idx]-predicted) <= tolerance:
        result.taps[result.count] = (idx,weight)
        inc result.count
        result.coverage += weight
