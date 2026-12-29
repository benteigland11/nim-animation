import std/[json,os]
import ../../examples/performance/[rehearse,manifest]

proc checkTake(version:int):JsonNode =
  result=audit(version)
  let score=cuts[version]
  let start=score.atMark("insertShot") div frameTicks
  let jump=score.atMark("drawerJump") div frameTicks
  let pull=score.atMark("withdraw") div frameTicks
  doAssert start==226+12*version and jump==234+12*version and pull==jump+3
  let shot=edits[version].callbacks[3]
  let cfg:FrameTake=proc(f:int):Take = score.settings(f)
  let bad=shot.auditContacts([touches("/screwdriver/tip","/file17/bolt0/head",pull+4,pull+5,metres(0.0001))],cfg)[0]
  doAssert not bad.passed and bad.firstFailure.frame==pull+4
  result["negativeControl"]=bad.toJson
  echo "v",version," frames ",result["frames"]," jump ",jump," contact checks ",result["contactSamples"]," failed as expected at ",bad.firstFailure.frame

let dir=paramStr(1)
createDir(dir)
for i in 0..1:
  writeFile(dir/("take" & $i & ".json"),pretty(checkTake(i)))
for mark in cuts[0].marks:
  let shift=if mark.id in ["start","firstLine","heard","press"]:0 else:24000
  doAssert cuts[1].atMark(mark.id)==mark.tick+shift
let cfg=take(384,1,1,4,shutter=degrees(360),height=160)
var changed,samples=0
for f in 0..<292:
  let a=edits[0].plan.index.locate(FilmFrame(f))
  let b=edits[2].plan.index.locate(FilmFrame(f))
  if a.slot!=b.slot: inc changed
  for _,_,t in exposureTicks(f,cfg):
    for actor in Role:
      let offset=int(t)-f*frameTicks
      let x=int(a.local)*frameTicks+offset
      let y=int(b.local)*frameTicks+offset
      doAssert x==int(t) and y==int(t)
      doAssert cuts[0].readingAt(actor,x)==cuts[0].readingAt(actor,y)
      inc samples
doAssert changed==6
echo "angle-only edit ",changed," frames, ",samples," matched actor samples"
