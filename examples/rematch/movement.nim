## Drive each machine directly from the pose stream. No contact events, no
## minimum stroke length. A torso twisting in free fall still drives its gears.
import std/[json, math, os]
import ../../cg/universal_foley_sampler_nim/src/foley_sampler_lib

type
  Circuit = enum core, arms, legs, air
  MotionProfile* = object
    ratio*, inertia*, spread*: float64

const
  winch* = MotionProfile(ratio: 0.69, inertia: 0.084, spread: 0.24)
  turbine* = MotionProfile(ratio: 1.23, inertia: 0.046, spread: 0.18)

proc fragment(path, name: string, a, b: float64): AudioAtom =
  result = loadWavAtom(name, path / (name & ".wav"))
  let sr = result.sampleRate.float64
  result.samples = result.samples[int(a*sr)..<int(b*sr)]

proc movement*(cue: JsonNode, who, path: string, spec: MotionProfile,
               rate: int): StereoPcm =
  let
    fps = cue["fps"].getInt
    n = cue["frames"].getInt * rate div fps
    body = cue["bodies"][who]
    rows = cue["joints"]["rows"][who]
    hz = cue["joints"]["rate"].getFloat
    start = cue["joints"]["first"].getFloat
    clock = cue["source_s"]
    count = rows["waist"].len
  result = StereoPcm(sampleRate: rate, left: newSeq[float64](n), right: newSeq[float64](n))
  var feeds: array[Circuit, RigJointTrack]
  var energy: array[Circuit, float64]
  for c in Circuit:
    feeds[c] = RigJointTrack(name: $c, pitchRatio: spec.ratio,
      pan: [0.0, spec.spread, -spec.spread, 0.0][c.ord])
  # Interpolate the edit first. Different playback rates affect the machinery
  # as well as the time at which a motion starts.
  for i in 0..int(n.float64*hz/rate.float64):
    let t = i.float64/hz
    let frame = min(clock.len-2, int(t*fps.float64))
    let dt = clock[frame+1].getFloat - clock[frame].getFloat
    let pace = clamp(dt*fps.float64, 0.0, 3.0)
    let sample = (clock[frame].getFloat + (t*fps.float64-frame.float64)*dt - start)*hz
    let k = clamp(round(sample).int, 0, count-1)
    template omega(joint: static[string]): float64 =
      rows[joint][k].getFloat * pace
    template pair(joint: static[string]): float64 =
      max(omega(joint & ".L"),omega(joint & ".R"))
    let demand = [
      max(omega("waist"), 0.44*omega("neck")),
      max(pair("shoulder"), max(0.83*pair("elbow"), 0.42*pair("wrist"))),
      max(pair("hip"), max(0.78*pair("knee"), 0.41*pair("ankle"))),
      body["speed"][frame].getFloat * pace * 0.18]
    for c in Circuit:
      let drive = 3.6*tanh(max(0.0,demand[c.ord]-0.12)/4.1)
      let tau = if drive>energy[c]: 0.018 else: spec.inertia
      energy[c] += (drive-energy[c])*(1-exp(-1/(hz*tau)))
      feeds[c].samples.add RigJointSample(timeSec: t, speedRadS: energy[c])

  let motor = fragment(path,"giant",1.35,3.52)
  let rack = fragment(path,"rotor",0.28,4.55)
  let turbineRun = fragment(path,"flux",2.68,5.23)
  let wash = fragment(path,"giant",4.05,6.45)
  template layer(c: static[Circuit], sound: AudioAtom, speed, level, grain, hp, lp: float64, grainSeed: uint64) =
    result.driveAtomTexture(sound, feeds[c], baseRate=speed, speedPitchDepth=0.86,
      gain=level, grainDurSec=grain, hpHz=hp, lpHz=lp, seed=grainSeed)
  layer(core, motor, 0.92, 0.62, 0.34, 52, 1800, 103)
  layer(arms, turbineRun, 0.78, 0.56, 0.25, 108, 4500, 404)
  layer(arms, rack, 0.62, 0.23, 0.19, 260, 7000, 507)
  layer(legs, rack, 0.48, 0.24, 0.23, 95, 3700, 207)
  layer(legs, motor, 1.15, 0.32, 0.31, 95, 2500, 215)
  layer(air, wash, 0.94, 0.46, 0.38, 56, 1350, 607)
  var pan = 0.0
  for i in 0..<n:
    let frame = min(clock.len-1, i*fps div rate)
    pan += (body["pan"][frame].getFloat-pan)*0.0014
    let gain = min(1.1, sqrt(15/(body["d"][frame].getFloat+5)))
    result.left[i] *= gain*sqrt(1-clamp(pan,-0.85,0.85))
    result.right[i] *= gain*sqrt(1+clamp(pan,-0.85,0.85))
