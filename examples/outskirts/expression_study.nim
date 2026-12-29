## Matched portraits. Hold the light and gaze fixed while speech, laughter,
## blinking and a deliberately conflicting lip press cross one another.
import sculpt/[cinema,laughter,speech]
import ./holds, ./tovin, ./principals

let studyCast* = [tovinRell,castList[corinDace],castList[edrinVale]]
const
  studyNames* = ["Tovin","Corin","Vale"]
  pulses=chuckle([(0.55'f32,0.25'f32,1'f32),(0.83'f32,0.18'f32,0.63'f32)])
  peak=LaughSample(jaw:1,squeeze:1)
# Match the runtime floating-point path used for speech in moving shots.
let checks* = [
    ("Neutral",expression()),
    ("Concern",expression(concern=0.65,frown=0.33,press=0.35)),
    ("Smile",expression(smile=0.8,narrow=0.3)),
    ("Laugh",expression(smile=0.65).laughing(peak)),
    ("Oh",expression(jaw=0.195,purse=0.6).shareAperture()),
    ("Ah",expression(jaw=0.355,smile=0.04).shareAperture()),
    ("Wide",expression(concern=0.6,jaw=0.35).accent(0.85,
      (wideL,1'f32),(wideR,1'f32),(browL,1'f32),(browR,1'f32))),
    ("Blink",expression(blink=1,narrow=0.68,smile=0.65).laughing(peak)),
    ("Tense",expression(frown=0.85,narrow=0.84,press=0.82)),
    ("Stacked",expression(jaw=0.355,smile=0.78,narrow=0.55).shareAperture().laughing(peak)),
    ("Surprise",expression(jaw=0.85,concern=0.85)),
    ("Press",expression(jaw=0.36,press=0.9,purse=0.72,smile=0.85))]

func crossing*(t:Tick):Expression =
  let s=int64(t).float32/48000
  let smile=beat(0.06,0.46,1.2,1.79,s)
  let vowel=beat(0.21,0.5,0.62,0.81,s)
  let press=beat(0.97,1.4,1.46,1.92,s)
  result=expression(smile=0.78*smile,blink=blinkAt(s,0.56),narrow=0.48*smile,
    jaw=0.355*vowel).shareAperture().laughing(pulses.laughAt(t))
  result=result.accent(press,(partLips,0.36'f32),(seal,0.9'f32),
    (roundLips,0.72'f32),(corners,0.07'f32))

static:
  # The engine performs this resolution automatically at render time.
  doAssert crossing(Tick(67200)).resolveExpression[partLips]==0

proc studyShot*(index:int,t:Tick,face:Expression,freeze=false,tongue=TonguePose(),stock=false):Exposure =
  let actor=if stock:studyCast[index].withStockTeeth else:studyCast[index]
  let mark=worldPoint(-0.02,0.01,1.42)
  var note=shiftFocus(mark,mark,0).directLook(actor.role,t,face)
  note.body.tongue=tongue
  result=portraitStage(t,-1,freeze)
  result.photograph(lens(85,17,7.1),metres(1.008))
  result.art.addReaction(root(),actor,note.body,note.mark,note.crown)

when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  if paramCount() notin 1..2 or (paramCount()==2 and paramStr(2)!="poses"):
    quit "expression_study DIR [poses]"
  createDir(paramStr(1))
  let cfg=take(288,6,16,height=286)
  for i,name in studyNames:
    if paramCount()==2:
      for (label,face) in checks:
        proc hold(t:Tick):Exposure=studyShot(i,t,face,true)
        let path=paramStr(1)/(name & "-" & label)
        expose(hold,0,take(248,9,18,height=246),finish=denoise.denoise).writeFrame(path)
      continue
    let history=stabilizer()
    proc shot(t:Tick):Exposure=studyShot(i,t,crossing(t))
    for frame in 0..<48:
      let path=paramStr(1)/(name & "-" & align($frame,4,'0'))
      expose(shot,frame,cfg,finish=denoise.denoise,history=history).writeFrame(path)
      echo path
