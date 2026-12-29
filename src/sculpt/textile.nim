## Finite-width yarns on a UV-mapped surface. Physical lengths in metres.
import std/math
import ./surface
import ../../cg/modeling_plain_weave_nim/src/plain_weave_lib
export surface

type Textile* = object
  grid:PlainWeave
  width,height,pitchU,pitchV:float32

func textile*(width,height,warpPitch,weftPitch:Metres, warpFill=0.81, weftFill=0.76):Textile =
  ## Warp runs parallel to V, weft parallel to U. Fill is diameter / pitch.
  for v in [width,height,warpPitch,weftPitch]:
    if not (v.toFloat32>0 and isFinite(v.toFloat32)):
      raise newException(ValueError,"Cloth and thread dimensions must be positive")
  Textile(grid:plainWeave(warpFill,weftFill),width:width.toFloat32,height:height.toFloat32,
          pitchU:warpPitch.toFloat32,pitchV:weftPitch.toFloat32)

func weave*(cloth:Textile,p:ShadingPoint,s:var SurfaceResponse,
            warp,weft:Vec3,registration=[0'f32,0'f32]) {.raises:[].} =
  ## Approximate the oblique pixel by an equal-area square in the rest fabric.
  ## Registration displaces the yarns in pitches, for irregular spinning or seams.
  ## The underlying finish supplies sheen and single-yarn sun scatter.
  if cloth.pitchU<=0 or cloth.pitchV<=0:return
  let cosine=clamp(p.facing,0'f32,1'f32)
  let span=p.pixelSpan/sqrt(max(0.01'f32,cosine))
  var c:Coverage
  try:
    c=cloth.grid.coverage(p.u*cloth.width/cloth.pitchU+registration[0],
      p.v*cloth.height/cloth.pitchV+registration[1],span/cloth.pitchU,span/cloth.pitchV,p.backFace)
  except ValueError:return
  let covered=c.warp+c.weft
  if covered>0:
    let double=c.overlap/covered
    s.dye=(warp*c.warp+weft*c.weft)*(1/covered)
    # At an overlap, the second layer tints the transmitted light again.
    s.sunScatter*=1-0.5*double
    s.opacity*=clamp(1-c.gap*cosine,0'f32,1'f32)
  else:s.opacity=0
