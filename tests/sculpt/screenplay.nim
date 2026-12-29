import sculpt/[screenplay,actorplan,laughter]
import ../../examples/cafe/you_quit_scene

# A second cast with its own camera, targets, actions and timed emotion.
type
  Role = enum June, Sam
  Target = enum window, partner
  View = enum wide, close
  ActionKey = enum hesitate, relax

const scene = screenplay(Role, Target, View, ActionKey):
  actor June, window
  actor Sam, partner
  shot 0, wide:
    say June, "Wait."
    hearOut Sam
    play June, hesitate, 0.5..2.5
    look June, partner, 0.75
    feel Sam, feeling(Emotion.nervous).during(0.5, 0.8, 1.2, 2.0)
  shot 24, close:
    continueLine June, "I can explain."
    push 25, 42, 0.15
    ramp Sam, relax, 1.2, 1.7
    laugh Sam, 1.4, 0.2, 0.45
    play Sam, relax, 1.7..1.8, 2.0..2.1, -0.4
  finish 60

block:
  doAssert scene.cuts == @[0,24,60] and scene.angles == @[wide,close]
  doAssert scene.lines.len==1 and scene.lines[0].text=="Wait. I can explain."
  doAssert scene.notes[Sam] == @[hearOut(1)]
  doAssert scene.states[June].len==0 and scene.states[Sam].len==1
  doAssert scene.looks[June]==sightTrack(window,[(0.75'f32,partner)])
  doAssert scene.pushAt(0,20)==0 and scene.pushAt(1,45)==0.15'f32
  doAssert scene.reactionsAt(June,1.2)[hesitate]==1
  doAssert abs(scene.reactionsAt(Sam,1.9)[relax]-0.6)<1e-6
  doAssert scene.reactionsAt(Sam,2.2)[relax]==1
  doAssert scene.laughs[Sam].laughAt(Tick(69000)).jaw>0
  doAssert scene.laughs[June].laughAt(Tick(69000))==default(LaughSample)
  doAssert not compiles(block:
    const bad = screenplay(Role, Target, View, ActionKey):
      actor June, window
      actor Sam, partner
      shot 0, wide:
        look June, wide, 0.1
      finish 12)
  doAssert not compiles(block:
    const bad = screenplay(Role, Target, View, ActionKey):
      actor June, window
      actor Sam, partner
      shot 0, wide:
        wobble June
      finish 12)

template rejected(body:untyped) =
  block:
    var failed=false
    try:discard body
    except ValueError:failed=true
    doAssert failed

rejected scene.checkRecording(0,"Sam","Wait. I can explain.")
rejected scene.checkRecording(0,"June","Outdated words")
rejected scene.checkRecording(1,"June","Extra")
doAssert scene.checkRecording(0,"June","Wait. I can explain.")==June

template invalidScene(body:untyped) =
  rejected(screenplay(Role, Target, View, ActionKey, body))
invalidScene:
  actor June, window
  shot 0, wide:
    say June, "No Sam"
  finish 12
invalidScene:
  actor June, window
  actor Sam, partner
  shot 1, wide:
    say June, "Late"
  finish 24
invalidScene:
  actor June, window
  actor Sam, partner
  shot 0, wide:
    say Sam, "Hello"
    continueLine June, "Wrong speaker"
  finish 12
invalidScene:
  actor June, window
  actor Sam, partner
  shot 0, wide:
    push 2, 14, 0.12
  shot 12, close:
    say Sam, "Stop"
  finish 24
invalidScene:
  actor June, window
  actor Sam, partner
  shot 0, wide:
    play June, relax, 1.0..0.5
  finish 60

# A director can write this without a single timestamp, then lock one cut.
const exchange = recordedScene(Role, Target, View, ActionKey):
  actor June, window
  actor Sam, partner
  shot wide:
    June "Wait. Wait."
    feel June, Emotion.nervous, 0.8
    play June, hesitate
    look Sam, window, onWord("wait", occurrence=2)
  shot onWord("wait", occurrence=2), close:
    hearOut Sam
    play Sam, relax, onWord("wait", occurrence=2)..afterLine(0.25)
  shot wide:
    continueLine June, "I can't explain."
    look June, partner
    play June, relax, weight=0.5
    laugh Sam, afterWord("CAN'T"), 0.20, 0.45
    ramp Sam, hesitate, onWord("explain"), afterLine()
  shot 96, close:
    Sam "I know."
    look Sam, partner, 4.25
    play June, hesitate, 4.0..onWord("know"), afterLine()..5.25
  finish()

func reading(pause:int):seq[RecordedLine] =
  # Leading silence, then a variable hesitation before the second "wait".
  @[RecordedLine(role:"June",text:"Wait. Wait. I can't explain.",
      start:24000,samples:168000,
      windows: @[(0,1,0,12000),(1,2,24000+pause,36000+pause),
                 (2,3,72000+pause,84000+pause),(3,4,84000+pause,96000+pause),
                 (4,5,96000+pause,120000+pause)]),
    RecordedLine(role:"Sam",text:"I know.",start:192000,samples:72000,
      windows: @[(0,1,12000,24000),(1,2,24000,48000)])]

block:
  let a=exchange.perform(reading(0))
  let b=exchange.perform(reading(24000))
  doAssert a.cuts == @[0,24,48,96,132] and b.cuts == @[0,36,60,96,132]
  doAssert exchange.perform(reading(0),fps=30).cuts == @[0,30,60,96,165]
  doAssert a.looks[Sam]==sightTrack(partner,[(1'f32,window),(4.25'f32,partner)])
  doAssert b.looks[Sam]==sightTrack(partner,[(1.5'f32,window),(4.25'f32,partner)])
  doAssert b.looks[June]==sightTrack(window,[(2.5'f32,partner)])
  doAssert a.states[June].len==1 and a.states[June]!=b.states[June]
  doAssert b.states[June] == @[feeling(Emotion.nervous,0.8).during(0.5,0.8125,1.25,1.75)]
  doAssert a.reactionsAt(June,0.8)[hesitate]==1
  doAssert a.reactionsAt(June,1.4)[hesitate]==0 and b.reactionsAt(June,1.4)[hesitate]>0
  doAssert a.reactionsAt(June,2.4)[relax]==0.5 and b.reactionsAt(June,2.4)[relax]==0
  doAssert a.reactionsAt(Sam,1.2)[relax]==1 and b.reactionsAt(Sam,1.2)[relax]==0
  doAssert a.reactionsAt(Sam,3.1)[hesitate]==1 and b.reactionsAt(Sam,3.1)[hesitate]<1
  doAssert a.reactionsAt(June,4.75)[hesitate]==1
  doAssert a.laughs[Sam]==chuckle([(2.5'f32,0.20'f32,0.45'f32)])
  doAssert b.notes[Sam] == @[hearOut(1)]
  doAssert exchange.perform(reading(0))==a
  rejected exchange.cuts
  rejected exchange.perform(reading(0),0)
  rejected exchange.perform(reading(0)[0..0])
  # At 48 fps the automatic return and the locked close-up both land on 96.
  rejected exchange.perform(reading(0),48)
  var tail=reading(0)
  inc tail[1].samples
  doAssert exchange.perform(tail).cuts[^1]==133
  var broken=reading(0)
  broken[0].role="Sam"
  rejected exchange.perform(broken)
  broken=reading(0)
  broken[0].windows[1].onset=100
  rejected exchange.perform(broken)
  broken=reading(0)
  broken[0].windows.setLen(4)
  rejected exchange.perform(broken)
  broken=reading(0)
  broken[0].windows[4].release=180000
  rejected exchange.perform(broken)

template badWord(cue:untyped) =
  rejected(block:
    let script=recordedScene(Role, Target, View, ActionKey):
      actor June, window
      actor Sam, partner
      shot wide:
        June "Go. Go."
        look June, partner, cue
      finish 48
    script)
badWord(onWord("leave"))
badWord(onWord("go"))
badWord(afterWord("go", occurrence=3))

block:
  const movingCut=recordedScene(Role, Target, View, ActionKey):
    actor June, window
    actor Sam, partner
    shot wide:
      June "Wait. Wait. I can't explain."
      push 12,30,0.12
    shot onWord("wait", occurrence=2), close:
      Sam "I know."
    finish()
  doAssert movingCut.perform(reading(24000)).cuts == @[0,36,132]
  rejected movingCut.perform(reading(0))   # push would cross the earlier cut

block wordPush:
  const approach=recordedScene(Role, Target, View, ActionKey):
    actor June, window
    actor Sam, partner
    shot wide:
      June "Wait. Wait."
      push onWord("wait",2), afterWord("wait",2,offset=0.25), 0.12
      continueLine June, "I can't explain."
    shot onWord("explain"), close:
      Sam "I know."
    finish()
  let early=approach.perform(reading(0))
  let late=approach.perform(reading(24000))
  doAssert early.pushAt(0,24)==0 and early.pushAt(0,36)==0.12'f32
  doAssert late.pushAt(0,36)==0 and late.pushAt(0,48)==0.12'f32
  doAssert abs(early.pushAt(0,30)-0.06)<1e-6
  doAssert early.pushAt(0,30)==late.pushAt(0,42) and late.pushAt(1,100)==0
  doAssert approach.perform(reading(0),30).pushAt(0,45)==0.12'f32
  doAssert approach.perform(reading(0))==early
  var short=reading(0)
  short[0].windows[1].release=72000
  short[0].windows[2]=(2,3,72000,73000)
  short[0].windows[3]=(3,4,73000,74000)
  short[0].windows[4].onset=74000
  rejected approach.perform(short) # the next shot starts before the move ends
  const backwards=recordedScene(Role, Target, View, ActionKey):
    actor June, window
    actor Sam, partner
    shot wide:
      June "Wait. Wait. I can't explain."
      push onWord("explain"), onWord("wait",2), 0.1
      Sam "I know."
    finish()
  rejected backwards.perform(reading(0))

invalidScene:
  actor June, window
  actor Sam, partner
  shot wide:
    June "Wait."
    push onLine(), afterLine(), 0.12
    push 1, 4, 0.08
  finish 24

invalidScene:
  actor June, window
  actor Sam, partner
  shot wide:
    look June, partner   # no phrase to follow
  finish 24

invalidScene:
  actor June, window
  actor Sam, partner
  shot wide:
    June "Wait."
  shot close:
    hearOut Sam          # cannot infer a silent shot's opening
  finish 48

# Preserve the café's approved edit and its first three alignments. Other
# lines have fixed cues, so use evenly spaced words for those in this test.
func cafeReading():seq[RecordedLine] =
  for i,line in boothScript.lines:
    var r=RecordedLine(role: $line.speaker,text:line.text,samples:480000)
    case i
    of 0:
      r.start=26400
      for (a,b) in [(145,221),(243,317),(317,358),(358,406),(406,464),(574,626),(626,648),(648,664),(664,704),(704,720),(720,776)]:
        r.windows.add (0,1,a*480,b*480)
    of 1:
      r.start=450240
      for (a,b) in [(0,58),(151,170),(170,226),(226,282),(282,308),(308,342),(342,406),(406,478),(478,524),(524,602),(602,644),(644,682),(682,743)]:
        r.windows.add (0,1,a*480,b*480)
    of 2:
      r.start=813120
      for (a,b) in [(0,18),(18,42),(42,52),(52,79),(79,120),(152,188),(188,200),(200,211),(211,228),(228,262),(262,306),(306,338),(338,380)]:
        r.windows.add (0,1,a*480,b*480)
    else:
      const counts=[11,13,13,15,2,5,9,43,6,5,5,8]
      for n in 0..<counts[i]:
        r.windows.add (n,n+1,n*4800,(n+1)*4800)
    result.add r

let booth=boothScript.perform(cafeReading())
doAssert boothScript.fixedEdit and booth.cuts==boothScript.cuts
doAssert booth.cuts == @[0,138,318,468,639,822,969,1191,1293,1497,1677,1758,1983]
doAssert booth.lines.len==12 and booth.lines[7].speaker==Tovin
doAssert booth.notes[Corin] == @[hearOut(8)] and booth.notes[Vale] == @[hearOut(8)]
doAssert booth.pushAt(8,1332)==0 and booth.pushAt(8,1404)==0.12'f32
doAssert booth.reactionsAt(Vale,77)[smile]<0.5 and booth.reactionsAt(Vale,81)[smile]==1
echo "PASS two casts, cuts, shared takes, gestures, moods, gaze, laughter, push and recording checks"
