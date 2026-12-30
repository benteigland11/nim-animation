## Sound for a small flame in a quiet room, read from the recorded take so every
## crackle, flutter and pop lands on its frame. Record breaths, sighs and laughs
## with the voice department and add them with `voicetake`.
import std/math
import ./[candle, motion, platesound]
export platesound.StereoTrack, platesound.saveWav

type
  Filter = object
    b0, a1, a2, x1, x2, y1, y2: float64

func band(hertz, q: float64, rate: int): Filter =
  ## Band pass with unit peak gain.
  let w = 2*PI*hertz/rate.float64
  let alpha = sin(w)/(2*q)
  Filter(b0: alpha/(1+alpha), a1: -2*cos(w)/(1+alpha), a2: (1-alpha)/(1+alpha))

proc run(f: var Filter, x: float64): float64 =
  result = f.b0*(x-f.x2)-f.a1*f.y1-f.a2*f.y2
  f.x2 = f.x1
  f.x1 = x
  f.y2 = f.y1
  f.y1 = result

type Hiss = object
  state: uint64
func hiss(seed: int): Hiss = Hiss(state: uint64(seed)*0x9E3779B97F4A7C15'u64+88172645463325252'u64)
proc next(h: var Hiss): float64 =
  h.state = h.state xor (h.state shl 13)
  h.state = h.state xor (h.state shr 7)
  h.state = h.state xor (h.state shl 17)
  float64(h.state shr 11)/4503599627370496.0-1

proc mix(track: var StereoTrack, i: int, v, pan: float64) =
  if i < 0 or i >= track.left.len: return
  track.left[i] += v*cos((pan+1)*PI/4)
  track.right[i] += v*sin((pan+1)*PI/4)

proc quietRoom*(seconds: float64, level = 0.008, hum = 0.0022, rate = 48000): StereoTrack =
  ## Night air and a refrigerator somewhere behind you.
  if not (seconds > 0): raise newException(ValueError, "Expected a duration")
  result = StereoTrack(rate: rate, left: newSeq[float64](int(seconds*rate.float64)), right: newSeq[float64](int(seconds*rate.float64)))
  var a = hiss(3)
  var b = hiss(4)
  var la, lb: float64
  for i in 0..<result.left.len:
    let t = i.float64/rate.float64
    la += 0.03*(a.next-la)
    lb += 0.03*(b.next-lb)
    let motor = hum*(sin(2*PI*50*t)+0.6*sin(2*PI*100*t+0.4)+0.25*sin(2*PI*150*t+1.1))*(1+0.15*sin(2*PI*0.7*t))
    result.left[i] = level*4*la+0.8*motor
    result.right[i] = level*4*lb+motor

proc addTicks*(track: var StereoTrack, every = 1.0, first = 0.4, level = 0.012, pan = 0.5) =
  ## A wall clock across the room.
  var at = first
  var k = 0
  while at < track.left.len/track.rate:
    var n = hiss(900+k)
    var f = band((if k mod 2 == 0: 2300.0 else: 1900.0), 9, track.rate)
    for i in 0..<track.rate div 25:
      let t = i/track.rate
      track.mix(int(at*track.rate.float64)+i, level*(f.run(n.next*exp(-900*t))*7+0.2*sin(2*PI*310*t)*exp(-150*t)), pan)
    at += every
    inc k

proc addFlame*(track: var StereoTrack, take: FlameTake, level = 1.0, pan = -0.15) =
  ## Flutter from how fast the flame moves, a crackle for each new spark, a soft
  ## clap when it goes out and a thump when it catches again.
  var n = hiss(51)
  var low, last = 0.0
  var f = band(95, 0.7, track.rate)
  proc busy(t: float64): float64 =
    let k = clamp(int(t*take.rate), 1, take.frames.high)
    let a = take.frames[k]
    let b = take.frames[k-1]
    if a.power < 0.02 and b.power < 0.02: return 0
    let d = [a.centre[0]-b.centre[0], a.centre[1]-b.centre[1], a.centre[2]-b.centre[2]]
    min(1.0, sqrt(float64(d[0]*d[0]+d[1]*d[1]+d[2]*d[2]))*take.rate/0.45+abs(a.power-b.power)*take.rate*0.05)
  for i in 0..<track.left.len:
    let goal = busy(i.float64/track.rate.float64)
    last += 0.0016*(goal-last)
    low += 0.09*(n.next-low)
    track.mix(i, level*0.55*last*(f.run(low)*2.2+0.12*low), pan)
  var known = 0
  for k, frame in take.frames:
    let fresh = max(0, frame.sparks.len-known)
    known = frame.sparks.len
    let r = variation(4099, k)
    for j in 0..<min(fresh, 3):
      let at = (k.float64+r.draw(uint32(2*j)).float64)/take.rate
      var c = hiss(k*7+j)
      var g = band(2600+3800*r.draw(uint32(2*j+1)).float64, 2.5, track.rate)
      for i in 0..<track.rate div 50:
        track.mix(int(at*track.rate.float64)+i, level*0.55*g.run(c.next*exp(-650*i/track.rate)), pan+0.3*(r.draw(uint32(j+7)).float64-0.5))
  for at in take.outs:
    var c = hiss(int(at*100))
    var g = band(210, 0.8, track.rate)
    for i in 0..<track.rate div 4:
      let t = i/track.rate
      track.mix(int(at.float64*track.rate.float64)+i, level*0.5*g.run(c.next)*exp(-26*t)*min(1.0, t*300), pan)
  for k, at in take.lights:
    # No two catches sound alike.
    let r = variation(5003, k)
    let pitch = 0.88+0.30*r.draw(0).float64
    let body0 = 0.8+0.4*r.draw(1).float64
    var c = hiss(int(at*100)+5)
    var g = band(700*pitch, 0.7, track.rate)
    for i in 0..<track.rate div 3:
      let t = i/track.rate
      let body = body0*sin(2*PI*pitch*(62*t+3.1*(1-exp(-18*t))))*exp(-15*pitch*t)
      track.mix(int(at.float64*track.rate.float64)+i, level*(0.42*body+0.5*g.run(c.next)*exp(-34*t))*min(1.0, t*500), pan)

proc settle*(track: var StereoTrack, peak = 0.7, wet = 0.16) =
  ## A little kitchen around everything, then one safe level.
  let dry = [track.left, track.right]
  for (delay, gain) in [(0.0113, 0.5), (0.0191, 0.42), (0.0297, 0.33), (0.0433, 0.24), (0.0617, 0.17), (0.089, 0.10)]:
    let d = int(delay*track.rate.float64)
    let e = int(delay*1.13*track.rate.float64)
    for i in e..<track.left.len:
      track.left[i] += wet*gain*dry[1][i-d]
      track.right[i] += wet*gain*dry[0][i-e]
  var top = 0.0
  for i in 0..<track.left.len: top = max(top, max(abs(track.left[i]), abs(track.right[i])))
  let gain = if top > 0: peak/top else: 1.0
  let fade = track.rate div 50
  for i in 0..<track.left.len:
    let edge = min(1.0, min(i, track.left.len-1-i)/fade)
    track.left[i] *= gain*edge
    track.right[i] *= gain*edge
