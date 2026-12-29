## A simulated impact can cue a reaction at a non-frame-aligned tick.
import sculpt/[rolling,embodiment]

let motion = recordRoll([sphereBody([0.0,0.24,0.0],0.04,0.1)],Tick(20000),
                        Response(gravity:9.81,sleepSpeed:0.03))
var count = 0
for hit in motion.impacts:
  inc count
  let t = int64(hit.tick)
  doAssert t mod 2000 != 0
  let cue = recognize(hit.tick).holdBreath(0.5).suppressFear(0.7)
  let peak = cue.respond(Tick(t+9000))
  doAssert peak.startle>0.5
  doAssert cue.respond(Tick(t-1))==default(Reaction)
  doAssert cue.respond(Tick(t+25000)).breath>0.8
  doAssert cue.respond(Tick(t+9000))==peak
  doAssert cue.respond(Tick(t+144000))==default(Reaction)
doAssert count==1
echo "PASS physical impact cues a seekable reaction between output frames"
