import sculpt/[feature,cinema]

type
  Actor=enum Anna, Ben
  Mark=enum left,right
  View=enum wide, single
  Act=enum smile

template rejected(call:untyped) =
  block:
    var failed=false
    try:call
    except ValueError:failed=true
    doAssert failed

const
  setUp=filmSet(Actor,Act,left,[
    Anna:coverage(left,right,single),Ben:coverage(right,left,single)])
  script=scene("Switch",setUp):
    interior "Café", morning
    roles:
      Anna as perceptive
      Ben as guarded
    establish wide
    frameOn Anna, x=0.33, y=0.38, mm=55, stop=4
    Anna "There you are."
    travel onLine(), onWord("are"), slide=0.3, rise=0.04, arc=6
    travel onWord("you"), afterLine(), advance=0.05, tilt=1, pan=2
    rackFocus Anna, Ben, onWord("you"), afterLine()
    push onLine(), afterLine(), 0.12
    atFrame 48:
      close Ben
    finish 72

func takeAt(start:int):seq[RecordedLine] =
  @[RecordedLine(role:"Anna",text:"There you are.",start:start,samples:36000,
     windows: @[(0,1,0,12000),(1,2,12000,24000),(2,3,24000,36000)])]
let first=script.script.perform(takeAt(0))
let later=script.script.perform(takeAt(24000))
let t=first.cameras[0]
let shifted=later.cameras[0]
doAssert t.focusSubjectAt(0)==Anna and t.focusSubjectAt(1)==Ben
doAssert t.subjects=={Anna,Ben} and first.cameras[1].subjects=={}
doAssert t.motionAt(0.25)==shifted.motionAt(0.75)
doAssert t.motionAt(0.25).slide==0.15'f32 and t.motionAt(0.75).advance==0.05'f32
doAssert t.motionAt(0.5).arc==6 and t.motionAt(0.75).pan==2
doAssert t.motionAt(0.5)==script.script.perform(takeAt(0),60).cameras[0].motionAt(0.5)
doAssert t.motionAt(0.25)==first.cameras[0].motionAt(0.25)
rejected:discard script.script.perform(takeAt(72000))

let origin=worldPoint(0,0,2)
let eyes=[Anna:worldPoint(0,0,0),Ben:worldPoint(0.4,0,-1)]
let camera=t.cameraAtMark(origin,eyes,eyes,0,2.4)
let eye=camera.screenMark(eyes[Anna],2.4)
doAssert abs(eye.x-0.33)<0.0001 and abs(eye.y-0.38)<0.0001
let final=t.cameraAtMark(origin,eyes,eyes,0.75,2.4)
doAssert abs(final.focus-final.screenMark(eyes[Ben],2.4).depth)<1e-5
doAssert final==shifted.cameraAtMark(origin,eyes,eyes,1.25,2.4)
var shot=composeShot(Tick(0),origin,eyes[Anna])
shot.applyCamera(camera)
doAssert shot.light.focus==camera.focus and shot.light.aperture>0
let grid=t.frame.scoutGrid([35'f32,50,70,85],[-20'f32,0,20])
doAssert grid.len==12 and grid[5].mm==50 and grid[5].arc==0 and grid[5].subject==Anna
let crown=worldPoint(0,0.1,0)
doAssert camera.inspectFrame(eyes[Anna],crown,2.4)=={}
doAssert obstructed in camera.inspectFrame(eyes[Anna],crown,2.4,[(worldPoint(0,0,1),0.1'f32)])
doAssert lowHeadroom in camera.inspectFrame(eyes[Anna],worldPoint(0,1,0),2.4)
doAssert offScreen in camera.inspectFrame(worldPoint(0,0,3),crown,2.4)
let back=t.cameraAtMark(worldPoint(0,0,-2),eyes,eyes,0,2.4)
doAssert checkAxis(camera,back,eyes[Anna],eyes[Ben])=={axisCrossed,reversedOrder}
doAssert checkAxis(camera,camera,eyes[Anna],eyes[Ben])=={}

var track=CameraTrack[Actor](frame:framing(Anna))
var moved=eyes
moved[Anna]=worldPoint(0.12,0,0)
let fixed=track.cameraAtMark(origin,eyes,moved,0,2.4)
doAssert fixed.aim==track.cameraAtMark(origin,eyes,eyes,0,2.4).aim
track.frame=framing(Anna,follow=1)
let follower=track.cameraAtMark(origin,eyes,moved,0,2.4)
doAssert abs(follower.screenMark(moved[Anna],2.4).x-0.5)<1e-5
track.frame=framing(Anna,support=Support.handheld)
doAssert track.motionAt(0.1)!=track.motionAt(0.2)
track.addRack(0,1,Anna,Ben)
rejected:track.addRack(0.5,1.5,Ben,Anna)
rejected:track.addRack(1,2,Anna,Ben)
track.addRack(1,2,Ben,Anna)
rejected:track.addTravel(1,0,travelBy(rise=0.1))
rejected:discard framing(Anna,x=1.1)
rejected:discard framing(Anna,mm=0)
rejected:discard t.cameraAtMark(origin,eyes,eyes,0,2.4,3)
static:
  doAssert not compiles(block:
    const wrong=recordedScene(Actor,Mark,View,Act):
      actor Anna, left
      actor Ben, right
      shot wide:
        travel 0.2, 0.4, rise=0.1
      finish 24)
echo "PASS actor framing, overlapping moves, retakes, focus, survey, continuity and seek"
