## Two fixed transverse locks, a moving double row of eyes, one lift.
import sculpt/socketrail
import ./blocking
export socketrail

const
  arriveAt* = 113
  lockAt* = 121
  lagFrames* = 4
  pitchY* = 0.229'f32
  lockY* = 0.105'f32
  axisZ* = 0.159'f32
  pinTip* = 0.152'f32
  eyeEdge* = 0.248'f32
  freeGap* = 0.048'f32
  pinTravel* = eyeEdge-pinTip+freeGap
  pinRadius* = 0.033'f32
  boreRadius* = 0.035'f32

func sequence(delay:int):PinnedSlide =
  pinnedSlide(pitchY,eyeEdge-pinTip,freeGap,
    seconds((77+delay)/24),seconds((88+delay)/24),
    seconds(93/24),seconds(arriveAt/24),
    seconds((114+delay)/24),seconds((lockAt+delay)/24))

const interlocks=[sequence(0),sequence(lagFrames)]
func hoistAt*(side:RigSide,frame:float32):SlideSample =
  interlocks[ord(side)].slideAt(seconds(frame/24))
