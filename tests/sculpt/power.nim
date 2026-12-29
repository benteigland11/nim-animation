import ../../src/sculpt/[effects,breakup,trace]
from ../../examples/sculpt/full_ahead import voyage, idle, filmEdit
func `==`(a,b:Tick):bool {.borrow.}

template rejects(body: untyped) =
  block:
    var refused = false
    try: body
    except ValueError: refused = true
    doAssert refused

block:
  # An independent sensor history. The first pulse ends too early.
  let samples = [(tick:Tick(0),on:true),(Tick(2200),false),(Tick(2800),true),
                 (Tick(7200),true),(Tick(7600),true),(Tick(9900),false)]
  observe events,samples,s:
    first = s.on
    held = sustained(seconds(0.1),s.on)
    absent = sustained(seconds(1),s.on)
  doAssert int64(events.first.beat.tick) == 0
  doAssert int64(events.held.beat.tick) == 7600
  doAssert int64(events.held.after(seconds(0.05)).beat.tick) == 10000
  doAssert not events.absent.detected
  doAssert events.absent.fade(Tick(10000),seconds(0.5)) == 0
  rejects: discard events.absent.beat
  proc shot(t:Tick): Exposure = discard
  let cut = edit(shot,events.absent.after(seconds(2)).cut(shot),events.held.cut(shot))
  doAssert cut.cameraAt(Tick(7599)).name == "opening"
  doAssert cut.cameraAt(Tick(7600)).name == "held"
  rejects:
    observe bad,[samples[0],samples[0]],s:
      start = s.on
    discard bad
  static:
    doAssert not compiles(block:
      observe duplicate,samples,s:
        test = s.on
        test = not s.on)
    doAssert not compiles(block:
      observe wrong,samples,s:
        test = sustained(metres(2),s.on))
  echo "PASS event confirmation, resets, absent cuts and typed rules"

block:
  func straight(d:Metres): Course = course(d.toFloat32,0)
  func half(t:Tick,s:RunningState):float32 = 0.5
  let m = motor(2,8,0,2,half)
  var d = initDrive(straight,m,12,metres(2),48000)
  doAssert d.resistance(1,4,0.5) == 12
  doAssert d.resistance(3,4,0.5) == 0
  d.integrate(Tick(0),12,0) # a = -4 m/s², stop at 0.5 s after travelling 0.5 m
  d.integrate(Tick(48000),12,1)
  d.integrate(Tick(96000),0,1)
  d.integrate(Tick(144000),0,1)
  let j = d.path
  doAssert j.at(Tick(-24000)).distance == metres(-1)
  doAssert j.states[1].speedMps == 0 and j.states[1].distance == metres(0.5)
  doAssert j.states[2].stoppedFor == seconds(1) and j.states[2].workJ == 6
  doAssert j.states[3].speedMps == 2 and j.states[3].distance == metres(1.5)
  doAssert j.at(Tick(150000)) == j.states[^1]
  rejects: d.integrate(Tick(144000),0,1)
  rejects: discard motor(0,1,0,0,half)
  rejects: discard initDrive(straight,m,1,metres(0),500)
  var invalid: Drive
  rejects: invalid.integrate(Tick(0),0,0)
  echo "PASS partial step stop, restart, ice work and playback bounds"

block:
  proc pulse(t:Tick): Vent =
    if int64(t) == 0: return Vent(source:worldPoint(0,0,0),velocity:vec3(1,0,0),rate:1)
  proc opacity(t:Tick): float32 =
    var air = mist(worldPoint(-2,-1,-1),worldPoint(2,1,1),0,vec3(1,1,1),[41,21,21],metres(0.05))
    air.plume(t,pulse,metres(0.34),seconds(1),turbulence=0)
    var mesh:WorldMesh
    let g = air.bake(addr mesh,t)
    1-g.integrate(vec3(-2,0,0),vec3(1,0,0),0,4).transmission
  let after = opacity(Tick(14321))
  doAssert after > 0 and after < opacity(Tick(0))
  doAssert opacity(Tick(48000)) == 0 and opacity(Tick(-50)) == 0
  doAssert after == opacity(Tick(14321))
  echo "PASS historical emissions survive shutoff, decay, expire and replay"

block:
  let hold = voyage(idle)
  let run = voyage()
  let noLoad = voyage(strength=0)
  let jam = voyage(strength=95000)
  let motion = run.trip.motion
  let cut = filmEdit(run)
  let clear = filmEdit(noLoad)
  let stranded = filmEdit(jam)
  var cues: seq[string]
  for frame in 0..<192:
    let t = Tick(frame*2000)
    let name = cut.cameraAt(t).name
    if cues.len == 0 or cues[^1] != name:
      cues.add name
      echo "frame ",frame,"  ",name
    doAssert clear.cameraAt(t).name in ["opening","free"]
    doAssert stranded.cameraAt(t).name != "free"
  doAssert cues == @["opening","firstLoad","stalled","full","free"]
  doAssert stranded.cameraAt(Tick(384000)).name == "full"
  doAssert clear.cameraAt(Tick(384000)).name == "free"
  for i,s in motion.states:
    if int64(s.tick) < 135000: doAssert hold.trip.motion.states[i] == s
    if i > 0:
      doAssert s.distance >= motion.states[i-1].distance
      doAssert s.workJ >= motion.states[i-1].workJ
    doAssert noLoad.trip.motion.states[i].speedMps == 4
  let endTime = Tick(384000)
  let a = hold.trip.motion.at(endTime)
  let b = motion.at(endTime)
  doAssert a.speedMps == 0 and a.distance < metres(6)
  doAssert b.distance > metres(32) and b.contacts > a.contacts
  doAssert jam.trip.motion.at(endTime).speedMps == 0
  doAssert motion.states == voyage().trip.motion.states
  for t in [Tick(257219),Tick(66402),Tick(-1)]:
    doAssert motion.position(t) == run.trip.ship.at(t)
  let t = Tick(333333)
  let foam = run.bay.at(t).disturbance(0,0).foam
  doAssert foam > hold.bay.at(t).disturbance(0,0).foam
  discard run.bay.at(Tick(581))
  doAssert foam == run.bay.at(t).disturbance(0,0).foam
  echo "PASS unchanged course, throttle-dependent crossing, failed escape, edits and wake replay"
