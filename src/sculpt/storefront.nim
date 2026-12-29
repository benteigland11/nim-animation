## A street-facing window bay with real setbacks, reveals and a canvas awning.
## The mount is the sill centre at the wall face. +Z points into the street.
import std/math
import ./[api, forms]

type ShopFinishes* = object
  masonry*, casing*, pane*, canvas*, stripe*: Finish

proc shopfront*(art: var Sculpture, site: Mount, width, height, projection: Metres,
                finish: ShopFinishes, panes = 3, stripes = 9) =
  ## Repeat at 'width' intervals for adjoining shops. Set projection to zero
  ## for an uncovered bay. No light cards or camera-facing geometry.
  let w = width.toFloat32
  let h = height.toFloat32
  let d = projection.toFloat32
  if not (isFinite(w) and isFinite(h) and isFinite(d) and
          w >= 0.75 and h >= 1 and d >= 0 and panes in 1..24 and
          w > 0.46 + 0.10 * panes.float32 and stripes in 1..64):
    raise newException(ValueError, "Invalid shop bay dimensions or divisions")
  let slab = blockMesh()
  template part(name, mat, x,y,z, sx,sy,sz: untyped) =
    art.put(site,name,slab,mat,moveBy(x,y,z)*stretch(sx,sy,sz))
  let opening = w - 0.40'f32
  part("plinth", finish.masonry, 0,-0.5,-0.15, w,1,0.30)
  part("lintel", finish.masonry, 0,h+0.6,-0.15, w,1.2,0.30)
  for sign in [-1'f32, 1'f32]:
    let x = sign*(w/2-0.1)
    part("pier" & $sign, finish.masonry, x,h/2,-0.15, 0.20,h,0.30)
    part("reveal" & $sign, finish.casing, sign*(opening/2-0.035),h/2,-0.07, 0.07,h,0.14)
  part("sill", finish.masonry, 0,0.035,0.005, w-0.25,0.07,0.23)
  part("glass", finish.pane, 0,h/2,-0.15, opening,h,0.018)
  part("transom", finish.casing, 0,h*0.78,-0.092, opening,0.065,0.09)
  for i in 1..<panes:
    let x = opening*(i.float32/panes.float32-0.5)
    part("mullion" & $i, finish.casing, x,h/2,-0.11, 0.045,h,0.06)
  if d == 0: return
  let pitchHeight = 0.19'f32*h
  let hem = patch(8,1,proc(u,v:float32):Point[Local] =
    localPoint(u-0.5,-v*(0.125+0.045*sin(PI.float32*u)),0))
  let span = (w-0.10'f32)/stripes.float32
  for i in 0..<stripes:
    let cloth = if i mod 2 == 0: finish.canvas else: finish.stripe
    let x = (i.float32+0.5)*span - (w-0.10)*0.5
    art.put(site,"awning" & $i,slab,cloth,moveBy(x,h-pitchHeight/2,d/2) *
      pitch(radians(arctan2(pitchHeight,d))) * stretch(span,0.009,hypot(pitchHeight,d)))
    art.put(site,"valance" & $i,hem,cloth,moveBy(x,h-pitchHeight,d)*stretch(span,1,1))

type
  ShelfRun*[T] = object
    item: T
    centre, pitch: float32
    count: int
  ShelfLayout*[T; N: static int] = object
    groups: array[N,ShelfRun[T]]

func rowOf*[T](item:T, first, footprint:Metres, count=1): ShelfRun[T] =
  ## The first item's centre is relative to the shelf midpoint. Footprint
  ## includes clearance for handles and gaps between items.
  ShelfRun[T](item:item, centre:first.toFloat32, pitch:footprint.toFloat32, count:count)

func checkedShelf*[T; N:static int](width:Metres, groups:array[N,ShelfRun[T]]):ShelfLayout[T,N] =
  ## Validate reserved intervals in left-to-right order, before emitting geometry.
  let half = width.toFloat32/2
  if not (isFinite(half) and half>0):
    raise newException(ValueError,"Invalid shelf width")
  var edge = -half
  for i, group in groups:
    let left = group.centre-group.pitch/2
    let right = left+group.pitch*group.count.float32
    if not (group.count in 1..65536 and group.pitch>0 and
            left>=edge-1e-6'f32 and right<=half+1e-6'f32):
      raise newException(ValueError,"Invalid, overlapping or overhanging shelf group " & $i)
    edge = right
  result.groups = groups

template shelfPlan*(width:Metres, groups:untyped):untyped =
  ## Reject a bad set dressing declaration during compilation.
  block:
    const layout = checkedShelf(width,groups)
    layout

iterator shelfPlaces*[T; N:static int](site:Mount, layout:ShelfLayout[T,N]):tuple[item:T,index:int,place:Mount] =
  ## Origin is the centre of the supporting surface. Keep IDs independent
  ## of the art-directed coordinates so moving a row preserves its history.
  for i, group in layout.groups:
    for j in 0..<group.count:
      let x = group.centre+group.pitch*j.float32
      yield (group.item,j,site.child("row" & $i & "_" & $j,moveBy(x,0,0)))
