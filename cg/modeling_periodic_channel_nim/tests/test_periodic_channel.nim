import std/unittest
import periodic_channel_lib
const wave=periodicChannel([0.0,1.0,0.0,-1.0,0.0])
suite "wrapped interpolation":
  test "keys, signed time and continuous velocity":
    check wave.sampleCycle(-0.25) == -1
    check wave.sampleCycle(4.25)==1
    check abs(wave.sampleCycle(0.001)+wave.sampleCycle(0.999))<1e-10
    check wave.sampleCycle(0.125)==0.625
  test "validation":
    expect ValueError:discard periodicChannel([0.0,0,0,0,1])
    expect ValueError:discard periodicChannel([0.0,1,NaN,0,0])
    expect ValueError:discard wave.sampleCycle(Inf)
    expect ValueError:discard default(PeriodicChannel[5]).sampleCycle(0)
