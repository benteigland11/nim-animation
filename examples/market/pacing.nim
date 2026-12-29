## The Dyer's Pass. The edit, shutter and stereo mix share a 48 kHz clock.
import sculpt/motion

func frames24(n:int64):Tick = Tick(n*2000)

const
  glance = speedRamp(frames24(36),frames24(60),frames24(12))
  glide = speedRamp(frames24(48),frames24(66),frames24(12))

func storyTime*(t:Tick):Tick =
  let x=int64(t)
  if x<120*2000: return Tick(x*3 div 4) # 32 fps projected at 24
  if x<220*2000: return Tick(x-30*2000)
  if x<280*2000: return Tick(190*2000+int64(glance.sourceTime(Tick(x-220*2000))))
  if x<366*2000: return Tick(x-54*2000)
  Tick(312*2000+int64(glide.sourceTime(Tick(x-366*2000))))

when isMainModule:
  # 80 ticks divides both the 24 fps frame and the 300 Hz control step.
  for i in countup(0,432*2000,80):
    echo int64(storyTime(Tick(i))), " ", i
