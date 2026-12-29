## One fan or rail per mount. All trim lies inside the clearance envelope.
import sculpt/folding
import ./blocking
export folding

const
  shield* = foldBank(18,vec3(0.058,0.174,0.032),29,6,lag=0.62,gap=0.006,radius=0.178,travel=0.168)
  shutter* = foldBank(7,vec3(0.681,0.103,0.024),87,14,lag=0.48,gap=0.006)
  radiator* = foldBank(9,vec3(0.983,0.134,0.039),8,61,lag=0.51,gap=0.009)
  bracer* = foldBank(10,vec3(0.461,0.088,0.037),5,56,lag=0.57,gap=0.008)
  greave* = foldBank(7,vec3(0.609,0.102,0.047),74,19,lag=0.62,gap=0.011)
  mantle* = foldBank(6,vec3(0.749,0.164,0.069),81,26,lag=0.53,gap=0.013)
  collar* = foldBank(6,vec3(0.347,0.131,0.053),83,22,lag=0.52,gap=0.009)
  cooler* = foldBank(16,vec3(1.245,0.038,0.005),16,69,lag=0.58,gap=0.004)
  rotor* = foldBank(16,vec3(0.028,0.083,0.019),7,56,lag=0.74,gap=0.002,radius=0.169)
  leafCount* = 6*shield.count+2*shutter.count+4*radiator.count+2*bracer.count+
               2*greave.count+2*mantle.count+2*collar.count+cooler.count

func wheelPhase*(f,s:float32,j:int):float32 =
  let start=[53'f32,79,102][j]+s*[5'f32,-7,4][j]
  phase(f,start,start+11)

func screenPhase*(frame,s:float32):float32 =
  # Each winding motor continues during the chassis speed ramp.
  let start=if s<0:181'f32 else:204'f32
  phase(frame,start,start+17)
