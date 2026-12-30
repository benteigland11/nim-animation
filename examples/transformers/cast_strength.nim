## Shared physical cast. SI units. Hardware sizes are fictional design
## estimates, independent of whether a particular stunt passes inspection.
import sculpt/machine_strength
export machine_strength

type Machine* {.pure.} = enum
  breakwater, apex, switchback, ironclad, steady, dragster, needle, bruiser,
  heavyFighter, quickFighter

func build(name:string,kg,bore,pin,arm:float64,grip=0.82,reserve=0.02):MachineStrength =
  machineStrength(name,kg,hydraulicLeg(bore,32e6,pin,90e6,arm),grip,reserve)

const fleet*:array[Machine,MachineStrength]=[
  Machine.breakwater: build("Breakwater",16_000,0.30,0.115,0.65),
  Machine.apex: build("GT",1450,0.110,0.040,0.29),
  Machine.switchback: build("Switchback",1650,0.115,0.042,0.32),
  Machine.ironclad: build("Ironclad",5400,0.190,0.075,0.44),
  Machine.steady: build("Steady",2100,0.130,0.048,0.34),
  Machine.dragster: build("Needle (dragster)",1500,0.110,0.040,0.28,0.8,0.01),
  Machine.needle: build("Needle (coupe)",1800,0.125,0.045,0.31),
  Machine.bruiser: build("Bruiser",2800,0.155,0.058,0.37),
  Machine.heavyFighter: build("Breakwater (fight)",40_000,0.42,0.16,0.85),
  Machine.quickFighter: build("GT (fight)",18_000,0.27,0.10,0.47)]
static:
  for k,a in fleet:
    for j,b in fleet:
      if j!=k:doAssert a.name!=b.name

template physicalModel*(id:static Machine):MachineStrength=fleet[id]
