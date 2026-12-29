import tract_voice_lib

const
  tract=Gesture[3](areas:[1.0,2.0,1.0],excitation:Excitation(hz:129,openness:0.65,effort:0.5))
  score=utterance(3,48000):
    key start,0,tract
    key stop,4800,tract
var stream=voice(score,Boundaries(inlet:0.9,outlet: -0.97,carry:0.99),7)
var peak=0.0
for i in 0..<score.duration: peak=max(peak,abs(stream.nextSample()))
doAssert peak>0
echo peak
