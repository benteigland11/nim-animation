## Cartesian, right handed. Origin on the base of the exponential layer.
## +X east, +Y up, +Z south. Heights are signed metres above the base.
import std/math

func columnLength*(distance, startHeight, endHeight, scaleHeight:float32):float32 =
  ## Equivalent length (metres) at base density along a straight segment.
  ## Distance is nonnegative. Positive scale height is the rise in metres
  ## for a factor of e decrease. Below the base, density stays constant.
  ## Multiply the result by extinction in inverse metres for optical depth.
  if not (distance>=0 and distance<Inf and scaleHeight>0 and scaleHeight<Inf and
          abs(startHeight)<Inf and abs(endHeight)<Inf):
    raise newException(ValueError,"Expected finite heights, positive scale and nonnegative range")
  let low=min(startHeight,endHeight).float64
  let high=max(startHeight,endHeight).float64
  if high<=0 or distance==0:return distance
  let above=max(0.0,low)
  let lowerFraction=if low<0: -low/(high-low) else:0.0
  let span=(high-above)/scaleHeight.float64
  # Mean exponential over the upper interval, including horizontal rays.
  let mean=if span<1e-5:1.0-span*(0.5-span/6)
           else:(1.0-exp(-span))/span
  let upper=exp(-above/scaleHeight.float64)*mean
  (distance.float64*(lowerFraction+(1.0-lowerFraction)*upper)).float32
