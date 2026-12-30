## One fan or rail per mount. All trim lies inside the clearance envelope.
import sculpt/[folding,socketrail,mechanical_rhythm]
import ./blocking
export folding

# A powered rail can carry a slow loaded leaf while a light catch
# overtakes it. Each array is relative travel / speed in mount order.
const
  shield* = foldBank(18,vec3(0.058,0.174,0.032),29,6,gap=0.006,radius=0.178,travel=0.168).drivenBy(
    driveBank(0,1,0.9,[1.8'f32,0.6,1.1,0.48,1.44,0.72,1.8,0.6,1.1,0.48,1.44,0.72,1.8,0.6,1.1,0.48,1.44,0.72]))
  shutter* = foldBank(7,vec3(0.681,0.103,0.024),87,14,gap=0.006).drivenBy(
    driveBank(0,1,0.74,[1.7'f32,0.47,0.93,1.42,0.39,0.62,1.21]))
  radiator* = foldBank(9,vec3(0.983,0.134,0.039),8,61,gap=0.009).drivenBy(
    driveBank(0,1,0.68,[0.5'f32,1.68,0.36,1,0.41,0.65,1.92,0.75,1.2]))
  bracer* = foldBank(10,vec3(0.461,0.088,0.037),5,56,gap=0.008).drivenBy(
    driveBank(0,1,0.65,[1.6'f32,0.35,0.68,1.18,0.42,1.86,0.38,0.86,0.5,1.2]))
  greave* = foldBank(7,vec3(0.609,0.102,0.047),74,19,gap=0.011).drivenBy(
    driveBank(0,1,0.83,[1.5'f32,0.68,0.4,1.23,1.7,0.55,1.04]))
  mantle* = foldBank(6,vec3(0.749,0.164,0.069),81,26,gap=0.013).drivenBy(
    driveBank(0,1,0.56,[1.60'f32,0.51,1.2,0.61,0.34,1.15]))
  collar* = foldBank(6,vec3(0.347,0.131,0.053),83,22,gap=0.009).drivenBy(
    driveBank(0,1,0.59,[0.52'f32,1.81,0.36,0.71,1.25,0.49]))
  cooler* = foldBank(16,vec3(1.245,0.038,0.005),16,69,gap=0.004).drivenBy(
    driveBank(0,1,0.79,[0.52'f32,1.81,0.36,0.71,1.25,0.49,1.61,0.72,0.52,1.81,0.36,0.71,1.25,0.49,1.61,0.72]))
  rotor* = foldBank(16,vec3(0.028,0.083,0.019),7,56,lag=0.74,gap=0.002,radius=0.169)
  leafCount* = 6*shield.count+2*shutter.count+4*radiator.count+2*bracer.count+
               2*greave.count+2*mantle.count+2*collar.count+cooler.count

# A common motor phase still needs distinct local stroke durations.
# The rotor is a rigidly driven wheel, outside the armor check.
checkRhythm(rhythm(minRatio=3,requirePass=true),
  shield,shutter,radiator,bracer,greave,mantle,collar,cooler)

func wheelPhase*(f,s:float32,j:int):float32 =
  let start=[53'f32,79,102][j]+s*[5'f32,-7,4][j]
  phase(f,start,start+[15'f32,8,20][j])

func screenPhase*(frame,s:float32):float32 =
  # Each winding motor continues during the chassis speed ramp.
  let start=if s<0:181'f32 else:204'f32
  phase(frame,start,start+17)


# Load the wrist at the palm catch, then unload the shoulder when the
# support leg takes over. The chest draws air after the foot comes down.
# The closing stroke runs against the opening order.
type VentDrive* = enum wristRelief, shoulderRelief, chestDraw
const
  relief = shuttleBank(
    driveBank(91/24,142/24,0.19,[0.62'f32,1.36]),
    driveBank(146/24,176/24,0.36,[1.25'f32,0.54]),reverseReturn=true)
  breath = shuttleBank(
    driveBank(202/24,227/24,0.38,[0.69'f32,1.33]),
    driveBank(230/24,249/24,0.43,[1.18'f32,0.59]),reverseReturn=true)

checkRhythm(rhythm(minRatio=1.8),relief,breath)

func reliefAt*(drive:VentDrive,f,s:float32):float32 =
  case drive
  of wristRelief,shoulderRelief:
    relief.opening(ord(drive),seconds((f-4*s)/24))
  of chestDraw:
    breath.opening(ord(s>0),seconds(f/24))

func shutterAt*(screen,f,s:float32):float32 =
  screenPhase(screen,s)-0.74*chestDraw.reliefAt(f,s)

func drawSeat*(s:float32):float32 =
  breath.inward[ord(s>0)].seat*24
