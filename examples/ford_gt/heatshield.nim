## A bank of heat shields spans a moving armor plate. Run two distinct
## passes, first to unload it, then to vent after touchdown. Source seconds.
import sculpt/[compose,powerpack,socketrail,mechanical_rhythm]
import ./timing
from ../breakwater/foundry import joint,carbon,alloy,brass,dark

const
  slots* = 12
  trip = shuttleBank(
    driveBank(0,0.63,0.65,[1.88'f32,0.67,1.15,0.58,1.51,0.79,1.24,0.69,1.73,0.82,1.14,0.61]),
    driveBank(0.78,1.27,0.51,[0.55'f32,1.67,0.94,1.31,0.84,1.71,0.68,1.2,0.86,1.32,0.61,1.05]),true)
  purge = shuttleBank(
    driveBank(0,0.37,0.54,[0.61'f32,1.03,1.85,0.72,1.45,0.65,1.13,0.58,1.31,0.94,1.67,0.77]),
    driveBank(0.58,1.53,0.73,[1.71'f32,0.55,0.89,1.35,0.76,1.64,0.91,1.11,0.61,1.43,0.76,1.29]))
checkRhythm(rhythm(minRatio=2.5),trip,purge)
let
  oxblood=enamelHex("#811B15",0.52,0.29,coat=0.71)
  bright=buildCassette(slots,14,powerFinishes(joint,alloy,brass,dark,oxblood))
  smoked=buildCassette(slots,14,powerFinishes(carbon,joint,alloy,dark,brass))

proc vents*(a:var Sculpture,m:Mount,pose:Pose,w,h,d,t,onset:float32,order:int,
            polished=false) =
  # Permute physical slot order by a coprime stride so opposite banks
  # interleave. Rate is local to the cassette, independent of the parent.
  let speed=[1.32'f32,0.83,1.64,1.03,0.94,1.46,1.12][order mod 7]
  let release=seconds((t-onset)*speed)
  let cool=seconds((t-max(onset+1.27/speed,4.68+0.099*(order mod 9).float32))*
    (1.96-0.66*speed))
  var stroke:array[slots,float32]
  for i in 0..<slots:
    let j=(i*[1,5,11,7][order mod 4]+order) mod slots
    let run=trip.opening(j,release)
    let dump=purge.opening(slots-1-j,cool)
    let bleed=cooling(t,0.26+0.064*j.float32+0.043*(order mod 11).float32)
    stroke[i]=max(run,max(0.89*dump,0.47*bleed))
  let base=m.child("bypass",pose)
  if polished:a.slideShields(base,bright,w,h,d,stroke)
  else:a.slideShields(base,smoked,w,h,d,stroke)
