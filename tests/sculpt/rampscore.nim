## Smooth retimes, repeated angles, first-reached audio cues and actual film marks.
import std/json
import sculpt/[actionscore, motion]
import ../../examples/crossing/sequence

type Lens = enum front,side

const
  retake=actionScore(30):
    shot front:
      beat lead,7,7,4
    shot side:
      ramp passBy,30,12,5
      beat settle,2,0,2
    shot front:
      ramp exit,10,18,4
  plan=retake.plan
  manual=actionPlan(30,[actionStep(front,7,7,4),rampStep(side,30,12,5),
                        actionStep(side,2,0,2),rampStep(front,10,18,4)])
  ranges=plan.shotRanges
  period=1600
  slow=speedRamp(Tick(12*period),Tick(30*period),Tick(5*period))

static:
  doAssert retake.passBy==ActionMark(frame:37,source:19,aux:16)
  doAssert ranges.len==3 and ranges[1].first==retake.lead and ranges[1].past==retake.settle
  doAssert ranges[2].angle==front and ranges[2].past==plan.actionEnd
  doAssert plan.singleAngle(front).shotRanges.len==1
  doAssert plan.actionFps==30
  doAssert not compiles(block:
    const bad=actionScore(24):
      shot front:
        ramp noEase,20,9
    discard bad)
  doAssert not compiles(block:
    const bad=actionScore(24):
      shot front:
        ramp tooShort,20,6,6
    discard bad)
  doAssert not compiles(block:
    const bad=actionScore(24):
      shot front:
        ramp duplicate,20,9,4
        beat duplicate,10
    discard bad)
  doAssert not compiles(block:
    const bad=rampStep(front,9,8,5)
    discard bad)
  doAssert not compiles(block:
    const bad=actionPlan(24,[actionStep(front,high(int),1,1)])
    discard bad)

# Exercise every audio tick, including fast-forward skips and the hold.
var previous = -1'i64
for i in 0..49*period:
  let a=plan.actionAt(Tick(i))
  let b=manual.actionAt(Tick(i))
  doAssert a.angle==b.angle and int64(a.source)==int64(b.source) and int64(a.aux)==int64(b.aux)
  doAssert a.angle==(if i in 7*period..<39*period:side else:front)
  if i in 7*period..37*period:
    let advance=int64(slow.sourceTime(Tick(i-7*period)))
    doAssert int64(a.source)==7*period+advance and int64(a.aux)==4*period+advance
  doAssert int64(a.source)>=previous
  for tick in previous+1..int64(a.source):
    doAssert int64(plan.actionCue(Tick(tick)))==i
  previous=int64(a.source)
doAssert previous==37*period
for s in [-1'i64,previous+1]:
  var rejected=false
  try:discard plan.actionCue(Tick(s))
  except ValueError:rejected=true
  doAssert rejected
echo "PASS two smooth ramps, independent auxiliary offset, hold, repeated lens and first-tick inverse"

let edit=timeline.actionManifest
doAssert edit["frames"].getInt==624+missFrames and edit["fps"].getInt==24
doAssert edit["shots"].len==6
doAssert edit["shots"][3]["first"].getInt==294
doAssert edit["shots"][3]["past"].getInt==420+missFrames
doAssert edit["shots"][5]["first"].getInt==548+missFrames
doAssert edit["shots"][5]["sourceFirst"].getInt==596
doAssert timeline.actionEnd.source==672
doAssert timeline.sourceSeconds(timeline.actionCue(Tick(15*48000)))==15
when missFrames==96:
  # Two neighboring screen ticks can map to the same source tick.
  doAssert int64(timeline.actionCue(Tick(15*48000)))==16*48000-1
  doAssert timeline.screenSeconds(17.5)==19.5
echo "PASS Eighth Avenue shot list, source and output durations"
