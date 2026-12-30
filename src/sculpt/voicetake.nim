## Play a recorded voice in a scene and let the face follow it. The same cue
## goes in the soundtrack, opens the mouth and gives a laugh its puffs, so a
## new reading retimes all three.
import std/math
import ../../cg/data_speech_prosody_nim/src/speech_prosody_lib
import ./[laughter, platesound]
export platesound.StereoTrack

type
  VoiceClip* = object
    ## Mono speech with its loudest 20 ms at full level.
    rate*: int
    samples*: seq[float32]
    loud: seq[float32]
  VoiceCue* = object
    ## Part of a clip placed on the scene clock, seconds.
    clip*: VoiceClip
    start*, first*, past*, strength*: float32

const hop = 0.010'f32

func voiceClip*(rate: int, samples: seq[float32]): VoiceClip =
  if rate < 8000 or samples.len < rate div 20: raise newException(ValueError, "Expected at least 50 ms of voice")
  result = VoiceClip(rate: rate, samples: samples)
  let step = int(hop*rate.float32)
  var top = 0'f32
  for k in 0..<samples.len div step:
    var sum = 0.0
    var n = 0
    for i in max(0, k*step-step div 2)..<min(samples.len, k*step+step*3 div 2):
      sum += samples[i].float64*samples[i].float64
      inc n
    result.loud.add float32(sqrt(sum/n.float64))
    top = max(top, result.loud[^1])
  if top <= 1e-5: raise newException(ValueError, "The recording is silent")
  for x in result.loud.mitems: x /= top
  for x in result.samples.mitems: x /= top

proc openVoice*(path: string): VoiceClip =
  ## Mono 16-bit WAV, as the voice department writes it.
  let audio = readFile(path).monoPcm16
  voiceClip(audio.rate, audio.samples)

func seconds*(clip: VoiceClip): float32 = clip.samples.len.float32/clip.rate.float32

func cue*(clip: VoiceClip, start, strength: float32, first = 0'f32, past = Inf.float32): VoiceCue =
  ## Place first..past of the clip at start. Strength is 0 to 1.
  let last = min(past, clip.seconds)
  if not (first >= 0 and last-first >= 0.05 and strength > 0 and strength <= 1 and start >= 0):
    raise newException(ValueError, "Expected a cue of 50 ms or more inside the clip")
  VoiceCue(clip: clip, start: start, first: first, past: last, strength: strength)

func ending*(c: VoiceCue): float32 = c.start+c.past-c.first

func level*(c: VoiceCue, t: float32): float32 =
  ## Loudness at a scene time, 0 to 1 against the loudest moment of the clip.
  if t < c.start or t >= c.ending: return 0
  let x = (t-c.start+c.first)/hop
  let k = clamp(int(x), 0, c.clip.loud.high)
  let u = clamp(x-k.float32, 0'f32, 1'f32)
  c.clip.loud[k]*(1-u)+c.clip.loud[min(k+1, c.clip.loud.high)]*u

func puffs*(cues: openArray[VoiceCue], least = 0.12'f32, strength = 1'f32): seq[LaughPuff] =
  ## The separate bursts of a recorded laugh, for `chuckle`. A dip to under half
  ## of a burst starts a new one. Least drops anything quieter.
  for c in cues:
    var from0 = -1'f32
    var top, dip = 0'f32
    var runs: seq[LaughPuff]
    template finish(at: float32) =
      if from0 >= 0 and top >= least:
        runs.add (from0, clamp(at-from0, 0.08'f32, 0.8'f32), clamp(strength*sqrt(top), 0.02'f32, 1'f32))
      from0 = -1
    var t = c.start
    while t < c.ending:
      let v = c.level(t)
      if from0 < 0:
        if v >= 0.5'f32*least: (from0 = t; top = v; dip = v)
      elif v < 0.5'f32*least: finish(t)
      else:
        dip = min(dip, v)
        if v > top: (if dip >= 0.5'f32*top: dip = v; top = v)
        if dip < 0.5'f32*top and v > 2*dip and v >= least:
          finish(t)
          (from0 = t; top = v; dip = v)
      t += hop
    finish(c.ending)
    for p in runs:
      if result.len > 0 and p.onset < result[^1].onset+result[^1].length:
        result[^1].length = p.onset-result[^1].onset
        if result[^1].length < 0.08'f32:
          # Too close to be two puffs.
          result[^1].length = p.onset+p.length-result[^1].onset
          result[^1].strength = max(result[^1].strength, p.strength)
          continue
      result.add p

proc addVoice*(track: var StereoTrack, c: VoiceCue, gain = 0.30, pan = 0.0, fade = 0.035) =
  ## Mix a cue in. Fade, seconds, softens both cuts.
  if c.clip.rate != track.rate: raise newException(ValueError, "The voice and the track need one sample rate")
  let a = int(c.first*c.clip.rate.float32)
  let n = min(int(c.past*c.clip.rate.float32), c.clip.samples.len)-a
  let ramp = max(1, min(int(fade*track.rate.float64), n div 3))
  let at = int(c.start*track.rate.float32)
  for i in 0..<n:
    if at+i >= track.left.len: break
    let edge = min(1.0, min(i, n-1-i)/ramp)
    let v = gain*c.strength.float64*edge*c.clip.samples[a+i].float64
    track.left[at+i] += v*cos((pan+1)*PI/4)
    track.right[at+i] += v*sin((pan+1)*PI/4)
