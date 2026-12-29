## Project the sound generator's continuous oral gestures onto an acting rig.
import ./acting
export acting

func voiceFace*(gesture:auto,base=default(Expression)):Expression =
  ## Preserve the eyes, brows and breath of an independent performance.
  result=base
  result[partLips]=float32(gesture.jaw*(1.0-gesture.seal))
  result[seal]=float32(0.58*gesture.seal)
  result[roundLips]=float32(gesture.rounding)
  result[corners]=float32(gesture.spread)
  result.validate()
