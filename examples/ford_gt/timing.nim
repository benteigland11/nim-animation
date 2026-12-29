from sculpt/motion import speedRamp,sourceTime,screenCue
from sculpt/compose import Tick
import std/math
## Source seconds except for duration and shotFrames. Keep the original actuator take in its own 48 kHz clock.
const
  launch* = 2.50
  touch* = 4.75
  leadHeel* = touch + 5/36
  catchToe* = touch + 9/36
  catchHeel* = touch + 20/36
  stop* = 5.92
  duration* = 12.50
  shift* = launch - 1.20
  shotFrames* = int(duration * 24)
  bendRadius* = 36.0
  roadSpeed* = 20.0
  airSeconds* = 1.44
  slowStart* = 1.79
  replayRate* = airSeconds/(touch-launch)
  releaseZ* = 0.5*roadSpeed*(1-replayRate)*(launch-slowStart)
  touchdownZ* = releaseZ + roadSpeed * airSeconds
  finishZ* = touchdownZ + roadSpeed * replayRate * (stop-touch) / 2
  rollersDown* = 52/24
  thrust* = 54/24
  foldEnd* = 72/24

  # Vent return and shutter locks. Both the drive and foley use these seats.
  finStart* = 2.69
  finOpen* = 0.42
  finHold* = 0.54
  finReturn* = 0.19
  finStagger* = 0.093
  finOffset* = 0.061
  grilleSeat* = 5.91
  grilleStagger* = 0.064

# Ease the chase into a 2/3-speed pass and return to real time for the portrait.
const passRamp = speedRamp(Tick(312000),Tick(432000),Tick(72000))
func actionTime*(screen:Tick):float32 =
  let t=int64(sourceTime(passRamp,Tick(int64(screen)-12000)))+12000
  max(0'f32,t.float32/48000)
func screenTime*(cue:float64):float64 =
  # Use the same integrated rate curve for the sound and particle clocks.
  let relative=Tick(round(cue*48000).int64-12000)
  (int64(passRamp.screenCue(relative))+12000).float64/48000

# Integral of a smooth speed ramp. Use the action clock even after the
# transformer's baked hinges have reached the end of their travel.
func spinTime(t,span:float32):float32 =
  let u=clamp(t/span,0'f32,1'f32)
  span*u*u*u*(1-0.5*u)+max(t-span,0'f32)

func pumpDegrees*(s:float32):float32 =
  # Pressure recovery, governor cutback, a short demand from the neck.
  151*spinTime(s-5.15,0.66)-68*spinTime(s-6.53,0.75)+
    41*spinTime(s-7.72,0.33)-38*spinTime(s-8.34,0.63)

func cooling*(s:float32,delay=0'f32):float32 =
  let t=s-5.72-delay
  let u=clamp(t/0.71,0'f32,1'f32)
  u*u*(3-2*u)*(0.51+0.36*sin(4.52*t-1.6)+0.13*sin(7.11*t))
