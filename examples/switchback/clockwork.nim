## The carriage release, steering impulse and foley share source seconds.
from ../transformers/cast_strength import Machine, physicalModel
const switchbackStrength* = physicalModel(Machine.switchback)
from sculpt/surface import smoothstep
import std/math
import sculpt/[story,pursuit,landinggear,suspension,socketrail,mechanical_rhythm]
import ./beats
export pursuit,landinggear,beats,story,suspension
func atSec(name:string):float32=int64(plan.at(name)).float32/48000
const
  release* = atSec("release")
  catch* = atSec("catch")
  exitAt* = atSec("exit")
  contact* = catch+0.48
  releaseHand* = exitAt-0.13
  approach=brakeRun(36,storyTick(1.43),storyTick(5.8),storyTick(0.66))
  brake=skidBrake(approach,storyTick(contact),storyTick(releaseHand),storyTick(0.27),
    storyTick(0.325),9.1,2.29,1.58,0.335)
  overtake=[roadChange(0.32,3.4,0,3.34),roadChange(4.7,2.89,0,-2.8)]
  latches* = driveBank(release-0.27,release+0.59,0.58,[1'f32,0.74,1.25,0.88,1.24,0.69])
  vanes* = driveBank(release+1.34,catch+0.36,0.71,[1'f32,0.64,1.33,0.83,1.04,0.64,0.83,0.97])
  knuckles* = driveBank(exitAt+0.06,exitAt+0.95,0.59,[0.95'f32,1.22,0.84,0.75])
  cheeks* = driveBank(exitAt+0.93,exitAt+2.39,0.55,[1.28'f32,0.61,1.14,0.88,0.86])
  ride* = suspension(2.18,0.48,2.4,5.4,0.08,0.4)
func skid*(t:float32):SkidSample=brake.skidAt(Tick(round(t*48000).int64))
func drive*(t:float32):DriveState=
  let motion=skid(t)
  result=overtake.driveAt(t,0)
  result.distance=skid(0).road.remaining-motion.road.remaining
  result.speed=motion.road.speed
  result.accel=(skid(t+0.002).road.speed-skid(t-0.002).road.speed)*250
func rideAtTime*(t:float32):RideSample =
  ride.rideAt(t,drive,coupling=1-smoothstep(release-0.12,release+0.52,t))
func headingAt*(t:float32):float32 =
  let d=drive(t)
  result=arctan2(d.sideSpeed,max(6'f32,d.speed))+skid(t).angle
func frame*(t:float32):Pose =
  let d=drive(t)
  moveBy(d.offset-1.3,0,-skid(t).road.remaining)*yaw(radians(headingAt(t)))
func secondsAt*(t:Tick):float32=int64(t).float32/48000

# Relative efforts on the way in are deliberately different from the way
# out. The slowest drive doesn't get to dictate the rhythm of either bank.
const
  offside* = 0.132'f32
  bonnet* = shuttleBank(
    driveBank(release+0.53,release+1.11,0.44,[0.6'f32,1.7,0.95,0.68,1.3,0.81,1.74,0.83]),
    driveBank(release+1.23,catch-0.16,0.28,[1.47'f32,0.59,1.14,0.86,0.54,1.73,0.72,1.2]),true)
  brakeVents* = shuttleBank(
    driveBank(contact-0.43,contact+0.06,0.58,[1.2'f32,0.83,1.74,0.62,1.41,0.73,1.12,0.85]),
    driveBank(releaseHand-0.11,releaseHand+0.63,0.38,[0.71'f32,1.84,1.2,0.6,0.84,1.66,0.68,1.1]))
  purge* = shuttleBank(
    driveBank(exitAt+1.34,exitAt+1.98,0.49,[1.88'f32,0.62,1.47,0.7,0.99,0.61,1.63,0.81]),
    driveBank(exitAt+2.13,exitAt+2.96,0.22,[0.63'f32,1.6,1.2,0.78,1.47,0.59,1.3,0.87]),true)
  intake* = shuttleBank(
    driveBank(release-0.23,release+0.22,0.41,[0.69'f32,1.51,0.88,1.23,0.57]),
    driveBank(release+0.56,release+1.04,0.34,[1.36'f32,0.72,1.75,0.96,0.59]),true)
  bracers* = shuttleBank(
    driveBank(release+1.18,release+1.88,0.29,[1.5'f32,0.52,1.24,0.77,1.6]),
    driveBank(catch-0.13,contact-0.01,0.37,[0.88'f32,1.7,0.65,1.13,0.57]))
  shins* = shuttleBank(
    driveBank(catch-0.97,catch-0.45,0.38,[0.67'f32,1.8,0.95,1.31,0.61]),
    driveBank(catch-0.3,catch+0.23,0.27,[1.34'f32,0.68,1.65,0.62,1.1]),true)
  recover* = shuttleBank(
    driveBank(releaseHand-0.32,releaseHand+0.24,0.3,[1.7'f32,0.52,1.1,0.74,1.27]),
    driveBank(exitAt+0.56,exitAt+1.15,0.42,[1.39'f32,0.71,1.66,1.1,0.5]),true)
  crown* = driveBank(exitAt+1.44,exitAt+2.37,0.26,[1.45'f32,0.64,1.94,0.59])

func sideLag*(s:float32):float32 = (if s>0:0'f32 else:offside)

# The lid, doors and light pods reach different mechanical stops. Progress
# advances on the local joint, independent of the accelerating torso.
func throwTrack(a,b,c,d,k:float32):Track[float32] =
  track(cue(seconds(a),0'f32,linear),cue(seconds(b),k,hold),
        cue(seconds(c),k,linear),cue(seconds(d),1'f32))
const
  bankDoor* = throwTrack(0.24,0.49,0.89,1.48,0.36)
  bankRoof* = throwTrack(0.37,0.99,1.16,1.51,0.54)
  bankLamp* = throwTrack(0.57,0.77,1.35,1.58,0.63)
  bankJaw* = throwTrack(0.91,1.18,1.66,1.89,0.34)
  bankHood* = throwTrack(0.61,0.88,1.09,1.84,0.29)

# Window frames clear the center spine from back to front, then the rear
# rails seat first to let the doors swing past the rear glass.
const canopyRails* = shuttleBank(
  driveBank(release+0.46,release+1.21,0.39,[0.72'f32,1.45,0.68,1.84,0.85,1.33,0.62]),
  driveBank(release+1.12,release+1.635,0.25,[0.67'f32,0.75,1.47,0.95,1.61,0.77,1.21]))

# Check the two strokes of each shuttle separately, preserving their dwell.
checkRhythm(rhythm(minRatio=1.5),latches,vanes,knuckles,cheeks,crown)
checkRhythm(rhythm(minRatio=2),bonnet,brakeVents,purge,intake,bracers,shins,recover,canopyRails)
