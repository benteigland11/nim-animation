## Cartesian, right handed. Origin at the first warp and weft crossing.
## +X across warp strands, +Y along warp strands, +Z toward the front.
## X and Y are measured in their respective thread pitches.
import std/math

type
  PlainWeave* = object
    x,y:float64
  Coverage* = object
    warp*,weft*,gap*:float32  ## Visible area fractions, summing to one.
    overlap*:float32          ## Fraction under two yarns, included in warp/weft.

func plainWeave*(warpWidth=0.81, weftWidth=0.76):PlainWeave =
  ## Each yarn width divided by its own pitch, in [0,1].
  if not (warpWidth>=0 and warpWidth<=1 and weftWidth>=0 and weftWidth<=1):
    raise newException(ValueError,"Expected yarn widths between zero and one pitch")
  PlainWeave(x:warpWidth,y:weftWidth)

func bands(p,span,width:float64):array[2,float64] =
  # Box average of two disjoint sets of strips. Shift the origin onto
  # the left edge of an even strip before integrating whole two-cell repeats.
  func primitive(x:float64):float64 =
    let cycles=floor(x*0.5)
    cycles*width+clamp(x-2*cycles,0.0,width)
  let centre=p-2*floor(p*0.5)+0.5*width
  for k in 0..1:
    let c=centre-float64(k)
    if span<1e-9:
      result[k]=if c-2*floor(c*0.5)<width:1.0 else:0.0
    else:
      result[k]=clamp((primitive(c+span*0.5)-primitive(c-span*0.5))/span,0.0,1.0)

func coverage*(loom:PlainWeave,x,y,spanX,spanY:float32,reverse=false):Coverage =
  ## Centre coordinates in yarn pitches. Full footprint widths are nonnegative.
  ## A zero extent point samples that axis. Reverse shows the other cloth face.
  if not (abs(x)<Inf and abs(y)<Inf and spanX>=0 and spanX<Inf and spanY>=0 and spanY<Inf):
    raise newException(ValueError,"Invalid weave location or footprint")
  let a=bands(x,spanX,loom.x)
  let b=bands(y,spanY,loom.y)
  let ax=min(1.0,a[0]+a[1])
  let by=min(1.0,b[0]+b[1])
  let both=ax*by
  let even=min(both,a[0]*b[0]+a[1]*b[1])
  let over=if reverse:both-even else:even
  Coverage(warp:(ax*(1-by)+over).float32,weft:(by*(1-ax)+(both-over)).float32,
           gap:((1-ax)*(1-by)).float32,overlap:both.float32)
