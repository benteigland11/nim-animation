## Offline demo of universal-physical-foley-nim: synthesizes copyright-free 48 kHz dry atoms.
import std/strutils
import physical_foley_lib

let atoms = [
  ("ceramic_clink", synthCeramicClink()),
  ("ceramic_scoot", synthCeramicScoot()),
  ("crystal_toast", synthCrystalToast()),
  ("liquid_pour", synthLiquidPour(durSec = 1.2)),
  ("rain_window", synthRainBed(durSec = 1.5)),
  ("thunder", synthThunder(durSec = 1.8)),
  ("steel_impact", synthSteelImpact()),
  ("steel_latch", synthSteelLatch())
]

for (name, samples) in atoms:
  var peak = 0.0
  for v in samples:
    if abs(v) > peak: peak = abs(v)
  echo name, ": ", samples.len, " samples, peak=", formatFloat(peak, ffDecimal, 3)
