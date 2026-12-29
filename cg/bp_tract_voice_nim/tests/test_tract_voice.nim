import std/unittest
import tract_voice_lib

const
  a=Gesture[3](areas:[2.0,1.0,2.0],excitation:Excitation(hz:120,effort:0.6,openness:0.6))
  b=Gesture[3](areas:[1.0,3.0,1.0],jaw:0.5,seal:1,friction:0.2,
    excitation:Excitation(hz:180,effort:0.2,openness:0.5,breath:0.25))
  s=utterance(3,48000):
    key start,0,a
    key middle,400,b
    key final,950,a
  walls=Boundaries(inlet:0.93,outlet: -0.98,carry:0.996)

suite "tract voice":
  test "clamped lookup, interpolation and source location":
    check s.poseAt(-1)==a
    check s.poseAt(200).areas==[1.5,2.0,1.5]
    check s.poseAt(200).excitation.hz==150
    check s.poseAt(400)==b
    check s.poseAt(1000)==a
    check s.keys[1].span.len>0 and s.keys[1].id=="middle"
    check resampleAreas[3]([2.0,4.0])==[2.0,3.0,4.0]
  test "stream copies preserve phase and a seal blocks radiation":
    var v=voice(s,walls,42)
    for i in 0..<397: discard v.nextSample()
    var other=v
    for i in 397..<s.duration:
      let f=v.nextSample()
      if i==400: check f==0
      check f==other.nextSample()
    expect ValueError: discard v.nextSample()
  test "unvoiced stop stores pressure and releases only after opening":
    const
      closed=Gesture[3](areas:a.areas,pressure:1,seal:1,excitation:Excitation(hz:120,openness:0.6))
      released=Gesture[3](areas:a.areas,excitation:closed.excitation)
      stop=utterance(3,48000):
        key start,0,closed
        key hold,1200,closed
        key release,1300,released
        key finish,6000,released
    var stream=voice(stop,walls,42)
    var peak=0.0
    for i in 0..<stop.duration:
      let sample=abs(stream.nextSample())
      if i<=1200: check sample==0
      elif i<2000: peak=max(peak,sample)
      elif i>=5900: check sample<1e-9
    check peak>0.01
  test "nasal sound survives lip closure":
    var g=a
    g.seal=1
    g.velum=1
    var v=voice(build[3](48000,[Key[3](pose:g),Key[3](pose:g,tick:1000)]),walls,42)
    var peak=0.0
    for i in 0..<1000: peak=max(peak,abs(v.nextSample()))
    check peak>0.001

func compileLine(speaker,style:int,line:LineDirection):LineDirection = line
const marked=dialogue(1):
  line answer,"ten ten"
  pronounce "ten","T EH N"
  focus answer,"ten",2
  delivery 2
doAssert marked.occurrence==2 and marked.overrides[0].phones=="T EH N" and marked.span.len>0

suite "radiation":
  test "legacy default, damping and LF replay keep exact lengths":
    var legacy=voice(s,walls,14)
    var original=voice(s,walls,14,Radiation())
    var alt=voice(s,walls,14,Radiation(fold:integratedLF,dampingHz:4300,coupling:0.54))
    var changed=false
    for i in 0..<s.duration:
      let old=legacy.nextSample()
      check original.nextSample()==old
      var snapshot=alt
      let x=alt.nextSample()
      check x==snapshot.nextSample()
      if x!=old:changed=true
    check changed
    expect ValueError:discard alt.nextSample()
    expect ValueError:discard voice(s,walls,14,Radiation(dampingHz:24000))
    expect ValueError:discard voice(s,walls,14,Radiation(coupling:1.1))
