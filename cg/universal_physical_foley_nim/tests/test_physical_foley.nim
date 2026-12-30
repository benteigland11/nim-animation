import std/[math, unittest]
import physical_foley_lib

defineModalBody CustomBrassPlate:
  strikeMs: 1.5
  noise 0.40, 600..7500
  dispersion: 0.015
  mode 320.0, 0.80, 0.14
  mode 790.0, 0.90, 0.11
  mode 1640.0, 0.55, 0.08

proc checkCleanAtom(x: seq[float64], minLen: int) =
  check x.len >= minLen
  var peak = 0.0
  var sum = 0.0
  for v in x:
    check classify(v) notin {fcNan, fcInf, fcNegInf}
    if abs(v) > peak: peak = abs(v)
    sum += v
  check peak > 0.70 and peak <= 0.90
  check abs(sum / float64(x.len)) < 0.005
  check abs(x[0]) < 0.04 and abs(x[^1]) < 0.04

suite "universal-physical-foley-nim":
  test "defineModalBody compile-time validation and strikeModal":
    check CustomBrassPlate.modes.len == 3
    let hit = strikeModal(CustomBrassPlate, durSec = 0.40, pitchScale = 1.0)
    checkCleanAtom(hit, 18000)

    check not compiles(block:
      defineModalBody BadFreqBody:
        mode 5.0, 1.0, 0.1
    )
    check not compiles(block:
      defineModalBody EmptyBody:
        strikeMs: 2.0
    )

  test "organic tableware, room, and weather generators produce clean DC-free 48 kHz atoms":
    checkCleanAtom(synthCeramicClink(), 18000)
    checkCleanAtom(synthCeramicScoot(), 15000)
    checkCleanAtom(synthPorcelainSetdown(), 18000)
    checkCleanAtom(synthCrystalToast(), 38000)
    checkCleanAtom(synthWoodStep(), 10000)
    checkCleanAtom(synthDoorClose(), 28000)
    checkCleanAtom(synthLampSwitch(), 9000)
    checkCleanAtom(synthChairCreak(), 20000)
    checkCleanAtom(synthClothRustle(), 18000)
    checkCleanAtom(synthBronzeBell(durSec = 1.5), 65000)
    checkCleanAtom(synthLiquidPour(durSec = 1.2), 50000)
    checkCleanAtom(synthRainBed(durSec = 1.5), 65000)
    checkCleanAtom(synthThunder(durSec = 1.8), 80000)
    checkCleanAtom(synthStormWind(durSec = 1.5), 65000)
    checkCleanAtom(synthBistroRoom(durSec = 1.5), 65000)

  test "mechanical steel, hydraulic, pneumatic, sand, and servo generators":
    checkCleanAtom(synthSteelImpact(), 24000)
    checkCleanAtom(synthSteelLatch(), 10000)
    checkCleanAtom(synthHydraulicClunk(), 14000)
    checkCleanAtom(synthPneumaticBurst(), 16000)
    checkCleanAtom(synthSandSlide(durSec = 1.2), 50000)
    checkCleanAtom(synthServoSweep(durSec = 1.0), 44000)
