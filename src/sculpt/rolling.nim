## Record one immutable pose per sample so edits, motion blur and sound
## query the same contacts. Table at y=0. Metres, kilograms and seconds.
import ./forms
import ../../cg/modeling_rolling_spheres_nim/src/rolling_spheres_lib
export forms, rolling_spheres_lib

type
  Impact* = tuple[tick:Tick, contact:Collision]
  RollTake* = ref object
    hits:seq[Impact]
    count, last:int
    samples:seq[Body]

proc recordRoll*(initial:openArray[Body],duration:Tick,response:Response):RollTake =
  ## Holds the first and last poses beyond the simulated interval.
  if initial.len==0 or int64(duration)<=0 or int64(duration)>=8_000_000 div initial.len:
    raise newException(ValueError,"Expected a nonempty take up to eight million body samples")
  result = RollTake(count:initial.len,last:int(int64(duration)))
  var state = @initial
  result.samples = newSeqOfCap[Body]((result.last+1)*initial.len)
  result.samples.add state
  for i in 1..result.last:
    for hit in state.advance(1/48000,response):
      result.hits.add (Tick(i),hit)
    result.samples.add state

iterator impacts*(take:RollTake):Impact =
  for hit in take.hits:yield hit

func bodyAt*(take:RollTake,id:int,t:Tick):Body =
  if id notin 0..<take.count:raise newException(ValueError,"Unknown body")
  take.samples[clamp(int64(t),0,take.last.int64).int*take.count+id]

func rollPose*(body:Body):Pose =
  let p = body.centre
  result = moveBy(p[0].float32,p[1].float32,p[2].float32)
  for k in 0..2:
    for j in 0..2: result.cols[k][j]=body.axes[k][j].float32
