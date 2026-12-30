## The dialogue clock survives movement at a different speed and nonzero start.
import sculpt/compose
import sculpt/speech
import std/math
var samples=newSeq[float32](48000)
for i in 0..<samples.len:samples[i]=float32(0.15*sin(2*PI*180*i.float/48000))
let audio=inferSpeech(samples)
let line=audio.recordedSpeech([(0,"a"),(24000,"m"),(28800,"a")],[(0,48000,0,48000)])
let scene=composeScene("Moving speech"):
  actors:
    actor "maya", at=(0,0,0), facing=(0,0,1)
    walk "maya", to=(0,0,1), fromSec=0.2, toSec=0.85
    say "maya", line, atSec=0.35
  cameras:
    cut "main", at=secs(0.0), eye=(1,1,3), aim=(0,1,0)
for at in [0.85,0.6,1.20,0.85]:
  let s=scene.actorPoseAt("maya",secs(at)).performance.speech
  if at==0.85:
    doAssert s.face[seal]>=lipContact and s.face[partLips]==0
  else:
    doAssert s.face[partLips]>0.1 and s.tongue.back>0
echo "PASS recorded say follows the audio clock across a retimed walk and reverse seeks"
