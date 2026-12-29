import std/math
import speech_prosody_lib

var samples=newSeq[float32](12000)
for i,x in samples.mpairs:
  x=float32(0.3*sin(2*PI*130*i.float/48000))
let track=voiceFrames(samples,48000)
doAssert abs(track[10].hz-130)<1
echo track[10]
