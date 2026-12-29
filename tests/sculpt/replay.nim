## End-to-end seek and contact audit of an authored shot (compile in release mode).
import std/[times, monotimes, tempfiles, os, json]
import ../../src/sculpt
import ../../examples/sculpt/contact

let cache = createTempDir("sculpt-checkpoints-", "-test")
proc checkShot() =
  let rig = prepare(cache)
  var states: seq[ParticleFrame]
  var maxStretch, maxCompression: array[LinkKind,float32]
  var maxPenetration, maxPin, maxSpeed: float32
  var touching, elapsed: int
  for frame in 0..<96:
    let time = Tick(frame*2000)
    let before = getMonoTime()
    let state = rig.sim.sample(time)
    elapsed += int((getMonoTime()-before).inMicroseconds)
    let stats = rig.sim.diagnose(state)
    for kind in LinkKind:
      maxStretch[kind] = max(maxStretch[kind],stats.stretchByKind[kind])
      maxCompression[kind] = max(maxCompression[kind],stats.compressionByKind[kind])
    maxPenetration = max(maxPenetration, stats.maxPenetration)
    maxPin = max(maxPin, stats.maxPinError)
    maxSpeed = max(maxSpeed,stats.maxSpeed)
    if stats.contacts > 0: inc touching
    let mesh = rig.panel.meshAt(state)
    mesh.validate()
    states.add state
  echo "96 samples in ", elapsed div 1000, " ms with checkpoint writes, ", rig.sim.stats
  echo "contact frames ", touching, ", max penetration (m) ", maxPenetration,
       ", pin error (m) ", maxPin, ", speed (m/s) ", maxSpeed
  for kind in LinkKind:
    echo kind, " extension ", maxStretch[kind], ", compression ", maxCompression[kind]
  doAssert touching > 10 and touching < 96 and maxPin == 0 and maxPenetration < 1e-5
  doAssert maxStretch[structural] < 0.15
  let other = prepare(cache)
  let before = getMonoTime()
  let seek = other.sim.sample(Tick(95*2000))
  echo "seek 95 in ",(getMonoTime()-before).inMicroseconds, " us, ", other.sim.stats
  doAssert other.sim.stats.diskHits == 1 and other.sim.stats.steps < 240
  doAssert seek.positions == states[^1].positions
  for frame in [33,4,89,67,0,16,95]:
    let state = other.sim.sample(Tick(frame*2000))
    let n = state.positions.len*sizeof(Vec3)
    doAssert equalMem(unsafeAddr state.positions[0],unsafeAddr states[frame].positions[0],n)
    doAssert equalMem(unsafeAddr state.velocities[0],unsafeAddr states[frame].velocities[0],n)
  let cfg = take(192,2,4,3)
  let a = expose(proc(t:Tick):Exposure = rig.compose(t), 32, cfg)
  let b = expose(proc(t:Tick):Exposure = other.compose(t), 32, cfg)
  doAssert a.image == b.image and a.faces == b.faces and a.dynamics == b.dynamics
  a.writeFrame(cache / "contact", passes=true)
  let meta = parseFile(cache / "contact.json")
  let d = meta["dynamics"][0]
  doAssert d["solver"].getStr == SolverVersion and d["particles"].getInt == 2199
  doAssert d["maxPinErrorM"].getFloat == 0 and d["contacts"].getInt > 0
  doAssert d["strain"]["structural"]["maxExtension"].getFloat < 0.1
  echo "PASS 96-frame contact and cross-cursor replay with identical multi-slice image"
try: checkShot()
finally: removeDir(cache)
