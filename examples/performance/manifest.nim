import std/json
when isMainModule: import std/os
import ./rehearse
import ./drawer_audio

proc audit*(version:int):JsonNode =
  let score=cuts[version]
  let plan=edits[version].plan
  let start=score.atMark("insertShot") div frameTicks
  let jump=score.atMark("drawerJump") div frameTicks
  let pull=score.atMark("withdraw") div frameTicks
  let last=score.duration div frameTicks
  doAssert pull==jump+3 and start<jump
  doAssert plan.index.length==last and plan.index.startAt(3)==start
  doAssert int(score.drawerTime(Tick(jump*frameTicks)))==98*frameTicks
  result= %*{"frames":last,"marks":score.marks,"curves":score.curves,"lines":[],
             "cameras":[],"contacts":[]}
  result["foley"]=score.drawerSound()
  for i,e in plan.entries:
    result["cameras"].add %*{"id":e.clip.id,"first":plan.index.startAt(i),"past":plan.index.startAt(i+1),"span":e.span}
  for role in Role:
    let at=score.atMark(if role==professor:"firstLine" else:"reply")
    let d=dialogue[role]
    var words=newJArray()
    for w in d.words:
      let t=at+w.tick
      words.add %*{"text":w.text,"tick":t,"frame":t div frameTicks,"pose":score.poseAt(role,t)}
    result["lines"].add %*{"speaker":["vale","corin"][ord(role)],"line":d.line,
      "text":d.text,"tick":at,"samples":d.track.duration,"words":words}
  let shot=edits[version].callbacks[3]
  let cfg:FrameTake=proc(f:int):Take = score.settings(f)
  let reports=shot.auditContacts([
    touches("/driverHand/flesh","/screwdriver/grip",start,last,metres(0.0001)),
    touches("/screwdriver/tip","/file17/bolt0/head",start,pull,metres(0.0001)),
    clears("/screwdriver/tip","/file17/bolt0/head",pull+3,last,metres(0.005)),
    touches("/steadyHand/flesh","/file17/handle",jump+31,jump+49,metres(0.001)),
    clears("/steadyHand/flesh","/file17/handle",jump+55,last,metres(0.01))],cfg)
  var samples=0
  for r in reports:
    doAssert r.passed,$r.toJson
    samples+=r.samples
    result["contacts"].add r.toJson
  result["contactSamples"]= %samples

when isMainModule:
  let dir=paramStr(1)
  createDir(dir)
  when defined(proceduralVoices):
    writeFile(dir/"take0.json",pretty(audit(0)))
  let take=audit(1)
  writeFile(dir/"take1.json",pretty(take))
  echo take["frames"].getInt
