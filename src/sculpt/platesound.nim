## The sound of a resonance score: bowed plate, hissing sand and water. Uses the
## same notes, film clock and recorded takes as the picture, so slow motion
## lowers the pitch and every split or merge of the drop is heard on its frame.
import std/[math, streams]
import ./resonance

type
  PlateVoice* = object
    pitchFollow*: float64   ## 1 lowers pitch as much as time slows, 0 keeps it. Near 0.5 stays audible.
    ring*: float64          ## Seconds for the plate to fade after the bow leaves.
    partials*: int
    bowNoise*, sandNoise*, waterGain*, room*: float64
  StereoTrack* = object
    rate*: int
    left*, right*: seq[float64]

func plateVoice*(pitchFollow = 0.55, ring = 1.1, partials = 7, bowNoise = 0.05, sandNoise = 0.10,
                 waterGain = 0.35, room = 0.38): PlateVoice =
  PlateVoice(pitchFollow: pitchFollow, ring: ring, partials: partials, bowNoise: bowNoise,
             sandNoise: sandNoise, waterGain: waterGain, room: room)

func dropEvents*(take: DropTake, hold = 4, share = 0.12): seq[tuple[frame, before, after: int]] =
  ## Lasting changes in the number of separate drops. Ignores flicker shorter
  ## than hold frames and spray below a share of the largest drop.
  func whole(f: int): int =
    let b = take.bodies[f]
    for d in b: result += ord(d[2] >= share*b[0][2])
  var count = whole(0)
  var f = 1
  while f < take.frames:
    let n = whole(f)
    if n != count:
      var steady = true
      for k in 1..<hold:
        if f+k < take.frames and (whole(f+k) > count) != (n > count): steady = false
        if f+k < take.frames and whole(f+k) == count: steady = false
      if steady:
        result.add (f, count, n)
        count = n
    inc f

func movingGrains*(take: SandTake, frame: int): float64 =
  ## Share of grains that changed place since the last frame.
  if frame <= 0: return 0
  for i in countup(0, take.count-1, 5):
    let a = take.grainAt(frame-1, i)
    let b = take.grainAt(frame, i)
    if abs(a[0]-b[0])+abs(a[1]-b[1])+abs(a[2]-b[2]) > 4e-5'f32: result += 5
  result /= float64(take.count)

proc plateSound*(score: PlateScore, clock: FilmClock, sand: SandTake, drops: DropTake, fps: int,
                 voice = plateVoice(), rate = 48000): StereoTrack =
  ## Render one stereo track as long as the recorded sand.
  let seconds = float64(sand.frames)/float64(fps)
  let n = int(seconds*float64(rate))
  result = StereoTrack(rate: rate, left: newSeq[float64](n), right: newSeq[float64](n))
  var modes: seq[int]
  for note in score.notes:
    if note.mode notin modes: modes.add note.mode
  var level = newSeq[float64](modes.len)
  var phase = newSeq[float64](modes.len)
  var slowPhase = newSeq[float64](modes.len)
  var state = 0x9E3779B97F4A7C15'u64
  proc noise(): float64 =
    state = state xor (state shl 13)
    state = state xor (state shr 7)
    state = state xor (state shl 17)
    float64(state shr 11)/4503599627370496.0-1.0
  var moving = newSeq[float64](sand.frames+1)
  for f in 0..<sand.frames: moving[f] = sand.movingGrains(f)
  moving[^1] = moving[^2]
  var physical, wander, bowBand, bowLow, hiss, hissLow, hissR, hissLowR = 0.0
  let dt = 1/float64(rate)
  for i in 0..<n:
    let s = float64(i)*dt
    let r = clock.rateAt(s)
    physical += r*dt
    let lower = pow(r, voice.pitchFollow)
    wander += (noise()-wander)*0.0004
    var l, q = 0.0
    var bowing = 0.0
    for m in 0..<modes.len:
      var want = 0.0
      for note in score.notes:
        if note.mode == modes[m] and physical >= note.start and physical <= note.stop:
          want = max(want, note.swell(physical))
      bowing = max(bowing, want)
      # A bow builds quickly and the metal lets go slowly.
      level[m] += (want-level[m])*(if want > level[m]: 1-exp(-dt/0.05) else: 1-exp(-dt*3/voice.ring))
      if level[m] < 1e-5: continue
      let hz = score.modes.hertz[modes[m]]
      phase[m] += hz*lower*(1+0.05*wander)*dt
      slowPhase[m] += hz*r*dt
      # Once the true vibration is slower than hearing, let it be felt as a pulse.
      let felt = clamp((40-hz*r)/25, 0.0, 1.0)
      let pulse = 1-0.65*felt*(0.5+0.5*cos(2*PI*slowPhase[m]))
      var a, b = 0.0
      for h in 1..voice.partials:
        if hz*lower*float64(h) > 0.42*float64(rate): break
        let w = pow(float64(h), -1.25)*(if h mod 2 == 0: 0.6 else: 1.0)*pow(0.55+0.45*level[m], float64(h-1))
        a += w*sin(2*PI*(phase[m]*float64(h)))
        b += w*sin(2*PI*(phase[m]*float64(h)*1.0009+0.11*float64(h)))
      # Equal loudness, roughly: low notes need more level than high ones.
      let gain = 0.20*pow(400/max(hz*lower, 60.0), 0.35)*level[m]*pulse
      l += gain*a
      q += gain*b
    # Rosin: a narrow band that follows the bow.
    let cut = 0.30*pow(r, 0.4)
    bowBand += (noise()-bowBand)*cut
    bowLow += (bowBand-bowLow)*cut*0.35
    let rosin = (bowBand-bowLow)*voice.bowNoise*bowing*(1+2*abs(wander)*10)
    # Sand: bright and thin, sparser in slow motion.
    let at = s*float64(fps)
    let f = min(int(at), sand.frames-1)
    let busy = moving[f]+(moving[f+1]-moving[f])*(at-float64(f))
    let open = 0.65*pow(r, 0.35)
    hiss += (noise()-hiss)*open
    hissLow += (hiss-hissLow)*open*0.45
    hissR += (noise()-hissR)*open
    hissLowR += (hissR-hissLowR)*open*0.45
    let grit = voice.sandNoise*sqrt(clamp(busy, 0, 1))*(0.4+0.6*pow(r, 0.3))
    result.left[i] = l+rosin+grit*(hiss-hissLow)
    result.right[i] = q+rosin+grit*(hissR-hissLowR)
  # Water: a rising pair when a drop parts, one round falling tone when it heals.
  for e in drops.dropEvents:
    let start = int(float64(e.frame)/float64(fps)*float64(rate))
    let parting = e.after > e.before
    for v in 0..(if parting: 1 else: 2):
      let base = if parting: [780.0, 1010.0][v] else: [392.0, 523.0, 262.0][v]
      let late = int(float64(v)*(if parting: 0.055 else: 0.012)*float64(rate))
      let fade = if parting: 0.10 else: 0.55
      var p = 0.0
      for k in 0..<int(fade*6*float64(rate)):
        let i = start+late+k
        if i >= n: break
        let u = float64(k)*dt
        p += base*(if parting: 1+0.55*(1-exp(-u/0.03)) else: 1+0.35*exp(-u/0.045))*dt
        let g = voice.waterGain*(if v == 2: 0.5 else: 1.0)*(1-exp(-u/0.002))*exp(-u/fade)*sin(2*PI*p)
        let side = if parting: (if v == 0: 0.75 else: 0.25) else: 0.5
        result.left[i] += g*side
        result.right[i] += g*(1-side)
  # A dark, quiet room. Four crossed delay lines with soft tops.
  if voice.room > 0:
    const spans = [0.0437, 0.0531, 0.0613, 0.0719]
    var lines: array[4, seq[float64]]
    var soft: array[4, float64]
    for k in 0..3: lines[k] = newSeq[float64](int(spans[k]*float64(rate)))
    for i in 0..<n:
      var o: array[4, float64]
      for k in 0..3:
        soft[k] += (lines[k][i mod lines[k].len]-soft[k])*0.38
        o[k] = soft[k]
      let sum = 0.5*(o[0]+o[1]+o[2]+o[3])
      for k in 0..3:
        lines[k][i mod lines[k].len] = 0.84*(o[k]-sum)+(if k mod 2 == 0: result.left[i] else: result.right[i])*0.5
      result.left[i] += voice.room*(o[0]+0.6*o[2])
      result.right[i] += voice.room*(o[1]+0.6*o[3])
  var peak = 1e-9
  for i in 0..<n: peak = max(peak, max(abs(result.left[i]), abs(result.right[i])))
  let fadeIn = 0.3*float64(rate)
  let fadeOut = 1.2*float64(rate)
  for i in 0..<n:
    let edge = min(1.0, float64(i)/fadeIn)*min(1.0, float64(n-1-i)/fadeOut)
    result.left[i] *= 0.80/peak*edge
    result.right[i] *= 0.80/peak*edge

proc saveWav*(track: StereoTrack, path: string) =
  ## 16-bit stereo PCM.
  let s = openFileStream(path, fmWrite)
  defer: s.close()
  let bytes = uint32(track.left.len*4)
  s.write "RIFF"
  s.write 36'u32+bytes
  s.write "WAVEfmt "
  s.write 16'u32
  s.write 1'u16
  s.write 2'u16
  s.write uint32(track.rate)
  s.write uint32(track.rate*4)
  s.write 4'u16
  s.write 16'u16
  s.write "data"
  s.write bytes
  for i in 0..<track.left.len:
    s.write int16(clamp(track.left[i], -1.0, 1.0)*32767)
    s.write int16(clamp(track.right[i], -1.0, 1.0)*32767)
