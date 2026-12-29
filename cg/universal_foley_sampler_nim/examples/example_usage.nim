import std/math
import ../src/foley_sampler_lib

const InlineCatalog = """{"packs": {"sample": {"atoms": ["latch_click"]}}}"""
bindFoleyCatalog(ExampleAtom, InlineCatalog)

var bank = initBank()
var raw = newSeq[float64](24000)
for i in 0 ..< raw.len:
  let t = float64(i) / 48000.0
  raw[i] = sin(2.0 * PI * 420.0 * t) * exp(-6.0 * t)
bank.registerAtom AudioAtom(name: $faSampleLatchClick, sampleRate: 48000, samples: raw)

foleyCueSheet ExampleRig, ExampleAtom:
  hit 0.00, faSampleLatchClick, 1.15, -0.4, 0.8
  hit 0.18, "sample/latch_click", 0.65, 0.4, 1.0

var pcm = renderFoleySheet(bank, ExampleRig, sampleRate = 48000)
normalizePeak(pcm, 0.84)
echo "Rendered ", pcm.left.len, " stereo samples (", round(float64(pcm.left.len) / 48000.0, 2), "s)"
