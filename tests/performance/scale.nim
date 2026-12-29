## Synthetic alternating placements, two real rigs evaluated per frame.
import std/[times,monotimes,random,sequtils]
import clip_frame_index_lib
import ../../examples/performance/direction
when not defined(nimAllocStats): {.error:"Enable -d:nimAllocStats".}
const
  total=129600
  firstFrames=cuts[0].duration div frameTicks
  period=firstFrames+cuts[1].duration div frameTicks
type Pair=array[Role,ActingPose]

proc actors(score:StageScore,t:int):Pair =
  for who in Role: result[who]=score.poseAt(who,t)

proc trial(index:ClipIndex,scores:array[2,StageScore],reference:openArray[Pair],order:openArray[int]) =
  let start=getMonoTime()
  let before=getAllocStats()
  for f in order:
    let loc=index.locate(FilmFrame(f))
    let n=f mod period
    let later=ord(n>=firstFrames)
    doAssert loc.slot==2*(f div period)+later and int(loc.local)==n-firstFrames*later
    doAssert scores[loc.slot mod 2].actors(int(loc.local)*2000)==reference[n]
  let stats=getAllocStats()-before
  let elapsed=(getMonoTime()-start).inMicroseconds
  echo order.len," frames, both actors, ",elapsed," us ",stats
  doAssert stats==default(AllocStats)
  doAssert elapsed<1_000_000

var entries:seq[ClipSpec]
var remaining=total
while remaining>0:
  let slot=entries.len
  let size=min(remaining,cuts[slot mod 2].duration div frameTicks)
  entries.add spec("placement" & $slot,"dialogue",frames(size))
  remaining-=size
let index=buildIndex(entries)
var reference:seq[Pair]
for s in cuts:
  for f in 0..<s.duration div frameTicks: reference.add s.actors(f*frameTicks)
doAssert index.length==total and reference.len==period
echo "synthetic placements ",entries.len," distinct scores ",cuts.len," final length ",int(entries[^1].count)
var order=toSeq(0..<total)
trial(index,cuts,reference,order)
var rng=initRand(182)
rng.shuffle(order)
trial(index,cuts,reference,order)
