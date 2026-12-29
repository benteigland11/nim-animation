import glottal_pulse_lib
var p=source(48000,1)
var peak=0.0
for i in 0..<480:
  peak=max(peak,p.flow(Excitation(hz:100,effort:0.8,openness:0.65)))
doAssert peak>0.79
