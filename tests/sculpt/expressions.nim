## Test the final pose, the fitted corner travel and the camera-visible mouth.
import std/strutils
import sculpt/[cinema,laughter,speech]
import ../../examples/outskirts/expression_study

const conflict=expression(jaw=0.36,press=0.9,purse=0.72,smile=0.85)
static:
  let closed=conflict.resolveExpression
  doAssert closed[partLips]==0 and closed[corners]<0.2 and closed[roundLips]<0.2
  let wink=expression(narrow=0.63).accent(1,(closeL,1'f32)).resolveExpression
  doAssert wink[narrowL]==0 and wink[narrowR]==0.63'f32
  for pose in [expression(smile=0.8,narrow=0.3),expression(jaw=0.85),
               expression(jaw=0.195,purse=0.6).shareAperture(),
               expression(jaw=0.355,smile=0.04).shareAperture(),
               expression(jaw=0.055,press=0.31,smile=0.08)]:
    doAssert pose.resolveExpression==pose
  let laugh=LaughSample(jaw:1,squeeze:1)
  let vowel=expression(jaw=0.355,smile=0.78,narrow=0.55).shareAperture()
  let layered=vowel.laughing(laugh).resolveExpression
  doAssert layered[partLips]>vowel[partLips] and layered[partLips]<0.35
  doAssert layered[narrowR]<0.72 and layered[corners]>0.65

block combinations:
  for k in 0..<14641: # 11 levels on each of four competing mouth controls
    let pose=expression(jaw=(k mod 11).float32/10,press=(k div 11 mod 11).float32/10,
      purse=(k div 121 mod 11).float32/10,smile=(k div 1331).float32/10)
    let drive=pose.resolveExpression
    drive.validate()
    doAssert drive.resolveExpression==drive
    if pose[seal]>=lipContact:doAssert drive[partLips]==0
    for unit in Muscle:doAssert drive[unit]<=pose[unit]
  var previous=crossing(Tick(0)).resolveExpression
  for tick in countup(48,96000,48):
    let drive=crossing(Tick(tick)).resolveExpression
    for u in Muscle:doAssert abs(drive[u]-previous[u])<0.04,$u
    previous=drive
  doAssert previous==expression()
  echo "PASS four-control sweep, idempotent resolution and continuous recovery"

proc visibleMouth(index:int,pose:Expression):int =
  proc shot(t:Tick):Exposure =
    result=studyShot(index,t,pose,true)
    result.light=atelier()
    result.light.aperture=0
  let frame=expose(shot,0,take(240,1,4,height=238))
  for id in frame.image.labels:
    if id!=0 and "/mouth/" in frame.names[id.int-1].string:inc result

for index,actor in studyCast:
  let role=actor.role
  let rest=role.perform(expression(),levels=0)
  let pressed=role.perform(expression(press=1),levels=0)
  let smiling=role.perform(expression(smile=0.8),levels=0)
  for side in role.anatomy.side:
    var nearest=1'f32
    var lift,smirk:float32
    for i,p in rest.vertices:
      let d=length(p.rawVec3-side.seam[5])
      if d<nearest:
        nearest=d
        lift=smiling.vertices[i].rawVec3[1]-p.rawVec3[1]
        smirk=pressed.vertices[i].rawVec3[1]-p.rawVec3[1]
    doAssert nearest<0.003 and lift>0.003 and smirk<0.0005
  let shut=role.perform(expression(blink=1),levels=0)
  doAssert role.perform(expression(blink=1,narrow=1),levels=0).vertices==shut.vertices
  let closed=visibleMouth(index,conflict)
  let speaking=visibleMouth(index,expression(jaw=0.355).shareAperture())
  echo studyNames[index]," visible interior pixels pressed / speaking ",closed," / ",speaking
  doAssert closed<10 and speaking>40
