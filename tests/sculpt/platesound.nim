## Sound follows the recorded picture: pitch, slow motion, silence, water cues.
import std/[math, os]
import sculpt/platesound
import sculpt/resonance

let modes = plateModes(plateSpec(0.24, 0.24), [], terms = 10, count = 16)
let score = PlateScore(modes: modes, bow: [0.03, 0.12], damping: 0.003,
  notes: @[PlateNote(start: 0.5, stop: 1.5, attack: 0.05, release: 0.05, mode: 9, speed: 0.4)])
const fps = 24
let still = FilmClock()
let dry = plateVoice(bowNoise = 0, sandNoise = 0, room = 0, ring = 0.2, partials = 1)

proc bodies(counts: openArray[int], small = 1.0): DropTake =
  result = DropTake(frames: counts.len)
  for n in counts:
    var now = @[[0.0, 0.0, 1.0]]
    for k in 1..<n: now.add [0.01*float(k), 0.0, small]
    result.bodies.add now

# Lasting splits and merges count. Flicker and spray do not.
var counts: seq[int]
for f in 0..<72: counts.add(if f == 10 or f in 30..<50: 2 else: 1)
let halves = bodies(counts)
doAssert halves.dropEvents == @[(30, 1, 2), (50, 2, 1)]
doAssert bodies(counts, small = 0.05).dropEvents.len == 0

proc crossings(track: StereoTrack, a, b: float): float =
  ## Rising zero crossings per second.
  for i in int(a*48000)+1..<int(b*48000): result += float(ord(track.left[i-1] < 0 and track.left[i] >= 0))
  result /= b-a
proc loud(track: StereoTrack, a, b: float): float =
  for i in int(a*48000)..<int(b*48000): result += track.left[i]*track.left[i]
  sqrt(result/((b-a)*48000))

var one: array[72, int]
for n in one.mitems: n = 1
let quiet = bodies(one)
let sand = score.recordSand(bedSpec(radius = 0.001), 100, 1, still.frameTimes(72, fps))
let track = score.plateSound(still, sand, quiet, fps, dry)
doAssert track.left.len == 3*48000
doAssert abs(track.crossings(0.8, 1.4)/modes.hertz[9]-1) < 0.03
doAssert track.loud(0.0, 0.45) < 1e-6 and track.loud(2.7, 3.0) < 0.01*track.loud(0.8, 1.4)
for v in track.left: doAssert abs(v) <= 0.81

# The healed drop is heard in the silence after the note.
let healed = score.plateSound(still, sand, halves, fps, dry)
doAssert healed.loud(2.1, 2.4) > 20*track.loud(2.1, 2.4)

# Half speed lowers pitch by the chosen share of an octave.
let half = FilmClock(marks: @[(0.0, 0.5)])
let slowSand = score.recordSand(bedSpec(radius = 0.001), 100, 1, half.frameTimes(72, fps))
let slow = score.plateSound(half, slowSand, quiet, fps, dry)
doAssert abs(slow.crossings(1.6, 2.6)/(modes.hertz[9]*pow(0.5, dry.pitchFollow))-1) < 0.03

let path = getTempDir()/("plate-" & $getCurrentProcessId() & ".wav")
track.saveWav(path)
doAssert getFileSize(path) == 44+3*48000*4
removeFile(path)
echo "platesound: pitch, silence, slow motion and water cues agree"
