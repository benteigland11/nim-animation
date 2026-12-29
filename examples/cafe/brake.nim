## Last orders. Only the tray has a motion track.
import sculpt/sliding
const
  takeFrames* = 116
  takeDuration* = Tick(takeFrames*2000)
  railLimit* = 0.201
  cups* = [
    Slider(x: -0.112,radius:0.0465,mass:0.385,hold:0.27,drag:0.135),
    Slider(x: 0.046,radius:0.0465,mass:0.295,hold:0.48,drag:0.38)]

func drive(brake,returnBrake:float32):Track[float32] =
  ## Stretch each stop about its midpoint to preserve total displacement.
  track(cue(seconds(0.277),0'f32),cue(seconds(1.047),0.91'f32),
    cue(seconds(1.437-brake/2),0.91'f32),cue(seconds(1.437+brake/2),0'f32),
    cue(seconds(2.465),0'f32),cue(seconds(3.125),-0.86'f32),
    cue(seconds(3.410-returnBrake/2),-0.86'f32),cue(seconds(3.410+returnBrake/2),0'f32))

const
  hardStop* = drive(0.10,0.11)
  softStop* = drive(0.7,0.56)

proc rehearsal*(traySpeed=hardStop):SlideRecord =
  recordSlide(cups,railLimit,traySpeed,takeDuration,rebound=0.37,sloshHz=3.35,decay=3.6,coupling=0.32)

when isMainModule:
  include ./brake_player
