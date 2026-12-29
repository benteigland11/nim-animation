## Optional display print pass for cached P6 exposures. The highlight mask
## is display-referred, so this cannot recover clipped sensor radiance.
import std/math
import ../output/api as writer

type PrintStock* = object
  streak*,span*,falloff*,contrast*,cool*:float32

func printStock*(streak=0.0'f32,span=0.06'f32,falloff=0.0'f32,
                 contrast=1.0'f32,cool=0.0'f32):PrintStock =
  ## Streak intensity and e-folding span as a fraction of frame width.
  ## Corner falloff is fractional. Contrast pivots about mid grey.
  if not (streak in 0'f32..2'f32 and span in 0.001'f32..1'f32 and
          falloff in 0'f32..1'f32 and contrast in 0.5'f32..2'f32 and cool in 0'f32..1'f32):
    raise newException(ValueError,"Invalid optical print parameters")
  PrintStock(streak:streak,span:span,falloff:falloff,contrast:contrast,cool:cool)

proc lensPrint*(image:writer.PpmImage,stock:PrintStock):writer.PpmImage =
  ## Spread small bright sources along the long axis. Forward and backward
  ## exponential passes make cost independent of streak length.
  let w=image.width.int
  let h=image.height.int
  if w<=0 or h<=0 or image.rgb.len mod 3!=0 or w*h!=image.rgb.len div 3 or stock.span<=0:
    raise newException(ValueError,"Invalid plate or stock")
  result=writer.PpmImage(width:image.width,height:image.height,rgb:newSeq[byte](image.rgb.len))
  let decay=exp(-1'f32/(w.float32*stock.span))
  let scale=(1-decay)/(1+decay)*stock.streak
  var energy=newSeq[float32](w*h)
  for y in 0..<h:
    var acc=0'f32
    for x in 0..<w:
      let i=y*w+x
      let v=(0.22*image.rgb[i*3].float32+0.64*image.rgb[i*3+1].float32+
             0.14*image.rgb[i*3+2].float32)/255
      let source=max(0'f32,(v-0.725)/0.275)
      acc=decay*acc+source*source*scale
      energy[i]=acc
    acc=0
    for x in countdown(w-1,0):
      let i=y*w+x
      let src=energy[i]-(if x>0:decay*energy[i-1] else:0'f32)
      energy[i]+=acc
      acc=decay*(acc+src)
  for y in 0..<h:
    let v=(y.float32+0.5)*2/h.float32-1
    for x in 0..<w:
      let u=(x.float32+0.5)*2/w.float32-1
      let r=(u*u+v*v)*0.5
      let i=y*w+x
      let light=energy[i]*0.5+0.25*(energy[max(0,y-1)*w+x]+energy[min(h-1,y+1)*w+x])
      let g=image.rgb[i*3+1].float32/255
      for k in 0..2:
        let val=image.rgb[i*3+k].float32/255
        let toe=val*(1-val)
        let c=val+4*toe*(val-0.42)*(stock.contrast-1)
        let tint=stock.cool*toe*(1-g)*[-0.22'f32,0.09,0.24][k]
        let glare=light*[0.36'f32,0.65,1][k]
        let value=(c+tint)*(1-stock.falloff*r*r)+glare*(1-c)
        result.rgb[i*3+k]=byte(clamp(value*255+0.5,0'f32,255'f32))
