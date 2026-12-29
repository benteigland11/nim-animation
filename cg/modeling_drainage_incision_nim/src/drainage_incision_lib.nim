## D8 flow on a square grid. Elevation and grid spacing use the same unit.
## Sinks and flats hold their elevation. No uplift or sediment deposition.
import std/math

type Catchment* = object
  receiver*: seq[int]       ## row-major index, self at a sink
  cells*: seq[int]          ## upstream area in cell units, including self
  elevation*: seq[float32]  ## elevation after one implicit step

func incise*(heights: openArray[float32], columns: int, strength: float32): Catchment =
  ## One step of dh/dt = -K sqrt(area) slope with strength = K dt.
  ## Cell width cancels against the slope denominator. Re-route between steps.
  let n = heights.len
  if n == 0 or columns <= 0 or n mod columns != 0 or not (strength >= 0 and strength < Inf):
    raise newException(ValueError, "Expected a rectangular field and finite nonnegative strength")
  result.receiver = newSeq[int](n)
  result.cells = newSeq[int](n)
  result.elevation = @heights
  var incoming = newSeq[int8](n)
  var order = newSeqOfCap[int](n)
  var length = newSeq[float32](n)
  for i,h in heights:
    if not (abs(h) < Inf): raise newException(ValueError, "Invalid elevation")
    result.cells[i] = 1
    let x = i mod columns
    var best = 0.0
    var dest = i
    for dz in -1..1:
      if (dz < 0 and i < columns) or (dz > 0 and i >= n-columns): continue
      for dx in max(-1,-x)..min(1,columns-1-x):
        let j = i + dz*columns + dx
        let d = if dx*dz == 0: 1.0 else: sqrt(2.0)
        let slope = (float64(h)-float64(heights[j]))/d
        if slope > best:
          best = slope
          dest = j
          length[i] = float32(d)
    result.receiver[i] = dest
    if dest != i: inc incoming[dest]
  for i,k in incoming:
    if k == 0: order.add i
  var head = 0
  while head < order.len:
    let i = order[head]
    inc head
    let j = result.receiver[i]
    if i != j:
      result.cells[j] += result.cells[i]
      dec incoming[j]
      if incoming[j] == 0: order.add j
  # Strict downhill edges form a DAG. Solve from fixed sinks to divides.
  for k in countdown(order.high,0):
    let i = order[k]
    let j = result.receiver[i]
    if i == j: continue
    let a = strength.float64*sqrt(result.cells[i].float64)/length[i].float64
    result.elevation[i] = float32((heights[i].float64+a*result.elevation[j].float64)/(1+a))
