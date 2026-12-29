## Cartesian frame. Origin is the lower left of the indexed patch, +X runs
## along columns, +Y up rows, +Z towards the orthographic ray source.
## All lengths must share one unit. The projection discards Z.
import std/math

type ProjectedGrid*[T; W,H:static[int]] = object
  origin: array[2,float32]
  pitch: float32
  cells: seq[seq[T]]

func projectedGrid*[T; W,H:static[int]](origin:array[2,float32],
                                       pitch:float32):ProjectedGrid[T,W,H] =
  ## W/H are positive cell counts. Pitch is the positive edge length of a cell.
  static: doAssert W > 0 and H > 0
  if not (pitch > 0 and pitch < Inf and abs(origin[0]) < Inf and abs(origin[1]) < Inf):
    raise newException(ValueError, "Expected a finite origin and positive finite pitch")
  result.origin=origin
  result.pitch=pitch
  result.cells.setLen(W*H)

func cell(x,origin,pitch:float32,n:int):int {.inline.} =
  # Clamp before conversion. Overflow outside the patch maps to an edge cell.
  if x != x:raise newException(ValueError,"Invalid projection coordinate")
  int(clamp((x-origin)/pitch,0'f32,float32(n-1)))

func insert*[T; W,H:static[int]](g:var ProjectedGrid[T,W,H],a,b,c:array[3,float32],
                                 item:T,padding=0'f32) =
  ## Insert a triangle's payload once in each overlapping XY bounding-box cell.
  ## Padding is a nonnegative distance for tolerant intersection tests.
  if not (padding >= 0 and padding < Inf):raise newException(ValueError,"Invalid padding")
  template bounds(axis,n:int):untyped =
    cell(min(a[axis],min(b[axis],c[axis]))-padding,g.origin[axis],g.pitch,n)..
      cell(max(a[axis],max(b[axis],c[axis]))+padding,g.origin[axis],g.pitch,n)
  let columns = bounds(0,W)
  for row in bounds(1,H):
    for col in columns:g.cells[row*W+col].add item

func candidates*[T; W,H:static[int]](g:ProjectedGrid[T,W,H],x,y:float32):lent seq[T] =
  ## Borrow insertion-ordered candidates for a ray parallel to Z, even outside
  ## the patch. The caller still performs its own exact intersection test.
  g.cells[cell(y,g.origin[1],g.pitch,H)*W+cell(x,g.origin[0],g.pitch,W)]
