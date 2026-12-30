import sculpt/[actionscore,effects]
import ../../examples/breakwater/powerclock

type View = enum nearView,farView

template retake(holdFor:static int):untyped =
  actionScore(24):
    shot nearView:
      beat runUp,10
      beat plant,holdFor,0,5
    shot farView:
      beat pushOff,8,6

const
  short=retake(4)
  long=retake(10)
  manual=actionPlan(24,[actionStep(nearView,10,10,10),actionStep(nearView,4,0,5),
                         actionStep(farView,8,6,8)])
static:
  doAssert short.plant.frame==14 and long.plant.frame==20
  doAssert short.pushOff.source==long.pushOff.source
  doAssert short.pushOff.aux==long.pushOff.aux
  # Motion blur across a cut never samples the shot before it.
  doAssert short.plan.actionAt(short.plan.shutterTick(Tick(14*2000-900))).angle==farView
  doAssert int64(short.plan.shutterTick(Tick(14*2000-1100)))==14*2000-1100
  doAssert int64(short.plan.shutterTick(Tick(14*2000+300)))==14*2000+300
  doAssert int64(short.plan.shutterTick(Tick(10*2000-300)))==10*2000-300 # A beat is not a cut.
  doAssert not compiles(block:
    const bad=actionScore(24):
      shot nearView:
        beat lost,0
    discard bad)
  doAssert not compiles(block:
    const bad=actionScore(24):
      shot nearView:
        beat same,1
        beat same,2
    discard bad)
  doAssert not compiles(block:
    const bad=actionPlan(24,[actionStep(nearView,2,-1,2)])
    discard bad)
  doAssert not compiles(block:
    const bad=actionScore(24):
      shot nearView:
        speed jump,3
    discard bad)

for t in countup(-200,46000,17):
  let a=short.plan.actionAt(Tick(t))
  let b=manual.actionAt(Tick(t))
  doAssert a.angle==b.angle and int64(a.source)==int64(b.source) and int64(a.aux)==int64(b.aux)
let held=short.plan.actionAt(Tick(24000))
doAssert int64(held.source)==20000 and int64(held.aux)==25000
doAssert long.plan.actionAt(Tick(30000)).angle==nearView
doAssert short.plan.actionAt(Tick(30000)).angle==farView

proc view(angle:Angle):Composition =
  result=proc(t:Tick):Exposure=discard

let movie=story.plan.actionEdit(view)
let continuous=widePlan.actionEdit(view)
var last= -1'i64
var shots=0
for i in 0..<filmFrames*10:
  let t=Tick(i*200)
  let a=story.plan.actionAt(t)
  let master=widePlan.actionAt(t)
  doAssert master.angle==wideMaster and int64(continuous.cameraAt(t).tick)==0
  doAssert int64(master.source)==int64(a.source) and int64(master.aux)==int64(a.aux)
  let cut=movie.cameraAt(t)
  if int64(cut.tick)!=last:
    inc shots
    last=int64(cut.tick)
  doAssert a.angle!=bayStudy
  doAssert cut.name==(if a.angle==tracking:"opening" else: $a.angle)
  if i<story.upright.frame*10:doAssert last==0
doAssert shots==5
echo "PASS single-angle master preserves the two clocks across all four original cuts"
# Hardware catches must not slow the entire rig in the middle of a lift.
# One source tick of rounding is allowed at any shutter sample.
for (a,b) in [(story.press,story.rise),(story.transfer,story.load),
              (story.upright,story.awake)]:
  let span=b.frame-a.frame
  for t in countup(0,span*2000,200):
    let sample=widePlan.actionAt(Tick(a.frame*2000+t))
    let expected=a.source*2000+t*(b.source-a.source) div span
    doAssert abs(int64(sample.source)-expected)<=1
echo "PASS uninterrupted body drive through the lift, knee transfer and reveal"
for tick in countup(0,(filmFrames-story.brace.frame)*2000,200):
  let a=story.plan.actionAt(Tick(story.brace.frame*2000+tick))
  let b=workshop.plan.actionAt(Tick(workshop.brace.frame*2000+tick))
  doAssert int64(a.source)==int64(b.source) and int64(a.aux)==int64(b.aux)
  doAssert a.angle==b.angle
echo "PASS score retake, hold, cut and both rig clocks. First cut at ",story.upright.frame

# The same named angle is used by the GPU edit and the 240 Hz sound pass.
import ../../examples/breakwater/[blocking,lenses]
block masterPasses:
  for shot in skimmer..high(Angle):
    let plan=story.plan.singleAngle(masterAngle($shot))
    let pass=plan.actionEdit(view)
    let pose=Deployment()
    let first=camera(pose,0,0,shot)
    var previous=first.eye
    for i in 0..<filmFrames*10:
      let t=Tick(i*200)
      let tick=plan.actionAt(t)
      let master=widePlan.actionAt(t)
      doAssert tick.angle==shot and int64(pass.cameraAt(t).tick)==0
      doAssert int64(tick.source)==int64(master.source) and int64(tick.aux)==int64(master.aux)
      let c=camera(pose,int64(tick.source).float32/2000,i.float32/10,shot)
      doAssert c.mm==first.mm and c.eye.rawVec3[1]>0.3
      doAssert length((c.eye-c.aim).rawVec3)>4
      doAssert length((c.eye-previous).rawVec3)<0.12
      previous=c.eye
    doAssert length((previous-first.eye).rawVec3)>2
  doAssert masterAngle("wide")==wideMaster
  echo "PASS independent one-shot camera rails, fixed focal lengths and shared timing"
