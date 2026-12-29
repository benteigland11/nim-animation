import std/strutils
import sculpt/phonation
import ../../examples/voice/score

doAssert direct.duration==24*2000
doAssert direct.keys[1].span.contains("score.nim")
doAssert direct.poseAt(3888).voiceFace()[seal]==0.58'f32
doAssert direct.poseAt(10080).voiceFace()[partLips]==0.49'f32
doAssert direct.poseAt(48000).voiceFace()==default(Expression)
let base=expression(blink=0.75,frown=0.32,inhale=0.24)
for tick in countup(0,rate,250):
  let g=direct.poseAt(tick)
  let e=voiceFace(g,base)
  for alternative in [guarded,urgent]:
    doAssert alternative.poseAt(tick).voiceFace(base)==e
    doAssert alternative.poseAt(tick).areas==g.areas
  for muscle in Muscle:
    if muscle notin {partLips..corners}: doAssert e[muscle]==base[muscle]
echo "PASS one sample clock, three deliveries, identical articulation and independent acting"
proc renderInto(v:var Voice[22],output:var openArray[float64]) =
  for f in output.mitems: f=v.nextSample()
var complete,chunked=newSeq[float64](rate)
var straight=voice(direct,wordWalls,seed)
straight.renderInto(complete)
for stride in [1,193,2000,4096]:
  var stream=voice(direct,wordWalls,seed)
  for i in countup(0,rate-1,stride):
    stream.renderInto(chunked.toOpenArray(i,min(i+stride,rate)-1))
  doAssert complete==chunked
echo "PASS 48,000 samples identical across single samples, prime buffers, frames and blocks"
