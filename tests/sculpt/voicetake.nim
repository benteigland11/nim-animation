import std/math
import sculpt/[voicetake, laughter]

# Three bursts of a 200 Hz tone, with a quiet one last.
const rate = 48000
var tone = newSeq[float32](rate*2)
for (at, length, loud) in [(0.20, 0.15, 0.5), (0.60, 0.20, 0.25), (1.50, 0.12, 0.10)]:
  for i in 0..<int(length*rate): tone[int(at*rate)+i] = float32(loud*sin(PI*i.float/(length*rate))*sin(2*PI*200*i.float/rate))
let clip = voiceClip(rate, tone)
let cue = clip.cue(3, 0.5)
doAssert abs(clip.seconds-2) < 1e-6 and abs(cue.ending-5) < 1e-5
doAssert cue.level(2.9) == 0 and cue.level(3.05) < 0.01 and cue.level(3.275) > 0.95
echo "PASS level follows the recording on the scene clock"

let found = [cue].puffs
doAssert found.len == 3
for i, at in [3.20'f32, 3.60, 4.50]: doAssert abs(found[i].onset-at) < 0.04
doAssert found[0].strength > found[1].strength and found[1].strength > found[2].strength
doAssert [cue].puffs(least = 0.3).len == 2
let glee = chuckle(found)
doAssert glee.laughAt(Tick(int64(3.28*48000))).jaw > 0.5
doAssert glee.laughAt(Tick(int64(4.2*48000))).jaw < 0.05
echo "PASS a laugh opens the jaw on each recorded puff"

# A shorter gap moves the last puff and nothing else.
let tight = [clip.cue(3, 0.5, past = 1.0), clip.cue(4, 0.5, first = 1.4)].puffs
doAssert tight.len == 3 and tight[0] == found[0] and abs(tight[2].onset-4.10) < 0.04
echo "PASS cues trim a pause"

var track = StereoTrack(rate: rate, left: newSeq[float64](rate*6), right: newSeq[float64](rate*6))
track.addVoice(cue, gain = 0.4)
var peak = 0.0
for i, x in track.left:
  doAssert x == 0 or (i >= 3*rate and i <= 5*rate)
  peak = max(peak, abs(x))
doAssert peak in 0.1..0.4
var refused = 0
try: discard clip.cue(0, 0.5, first = 1.99) except ValueError: inc refused
try: discard voiceClip(rate, newSeq[float32](rate)) except ValueError: inc refused
var wrong = StereoTrack(rate: 24000, left: newSeq[float64](100), right: newSeq[float64](100))
try: wrong.addVoice(cue) except ValueError: inc refused
doAssert refused == 3
echo "PASS mix, silence and rate checks"
