import std/[json, strutils]
import sculpt/contacts
import ../../examples/outskirts/[contacts_check, essay]

template rejects(message: string, body: untyped) =
  block:
    var failed = false
    try: discard body
    except ValueError as err:
      failed = true
      doAssert message in err.msg, err.msg
    doAssert failed

let slab = blockMesh(vec3(1,1,1))
let paint = enamel(vec3(1,1,1))
var calls: seq[int64]
proc pair(t: Tick): Exposure =
  calls.add int64(t)
  result = composeShot(t, worldPoint(0,0,4), worldPoint(0,0,0))
  assembly result.art, root():
    part "floor", slab, paint, moveBy(0,-0.5,0) * stretch(3,1,4)
    group "arm", moveBy(0,0.25,0):
      part "pad", slab, paint, stretch(0.2,0.5,0.1)

proc lifted(t: Tick): Exposure =
  result = pair(t)
  result.art.pieces[1].toWorld.cols[3][1] += 0.002

let contact = touches("/arm/pad","/floor",0,4,metres(0.00001))
let separate = clears("/arm/pad","/floor",2,4,metres(0.001))

block event:
  let art = lifted(Tick(117)).art
  let points = art.closestSurfaces("/arm/pad","/floor")
  doAssert abs(points.left.y-0.002)<1e-7 and abs(points.right.y)<1e-7
  doAssert abs(length((points.left-points.right).rawVec3)-points.gap.toFloat32)<1e-7
  doAssert abs(art.surfaceGap("/arm/pad","/floor").toFloat32-0.002) < 1e-7
  rejects("distinct",art.surfaceGap("/floor","/floor"))
  calls.setLen(0)

block cuts:
  let cfg = take(64,1,1,3,shutter=degrees(360))
  let scene = edit(pair,Beat(name:"up",tick:Tick(4000)).cut(lifted))
  let results = scene.auditContacts([contact,separate],cfg)
  let bad = results[0]
  doAssert bad.samples == 12 and bad.failures == 6 and not bad.passed
  doAssert bad.firstFailure.frame == 2 and bad.firstFailure.slice == 0
  doAssert int64(bad.firstFailure.tick) == 3334 # before cut, using the new camera
  doAssert abs(bad.worst.gap.distance-0.002) < 1e-7
  doAssert bad.worst.sourceA.path == "contacts.nim" and bad.worst.sourceB.line > 0
  doAssert bad.toJson["firstFailure"]["a"]["face"].getInt >= 0
  doAssert results[1].passed and results[1].samples == 6 and calls.len == 12
  let recorded = calls
  calls.setLen(0)
  for frame in 0..<4: discard scene.expose(frame,cfg)
  doAssert calls == recorded
  echo "PASS shutter audit matches rendered ticks, holds camera through cut and shares samples"

block isolated:
  calls.setLen(0)
  let set = pair.auditContacts([separate, touches("/arm/pad","/floor",8,9,metres(0))])
  doAssert calls == @[4000'i64,6000,16000]
  doAssert set[0].failures == 2 and set[1].passed
  doAssert not set[1].toJson.hasKey("firstFailure")
  rejects("Frame 3, slice 0, tick 6000: Missing part /bad",
          pair.auditContacts([touches("/bad","/floor",3,4,metres(0))]))
  rejects("Invalid contact",pair.auditContacts([clears("/arm/pad","/floor",0,1,metres(0))]))
  rejects("Invalid contact",pair.auditContacts([touches("/arm/pad","/floor",2,2,metres(1))]))
  rejects("Invalid contact",pair.auditContacts([touches("/floor","/floor",0,1,metres(1))]))
  rejects("Invalid contact",pair.auditContacts([touches("/arm/pad","/floor",0,1,metres(NaN))]))
  rejects("No contact",pair.auditContacts([]))
  rejects("Invalid take",pair.auditContacts([contact], Take()))
  proc wrong(t:Tick):Exposure = pair(Tick(77))
  rejects("lost the requested tick",wrong.auditContacts([contact]))
  echo "PASS disjoint windows, clearance failures, invalid rules, missing geometry and bad clock"

block shutter:
  let probe = clears("/pen/iridium","/essay",14,15,metres(0.001))
  let centre = macroLens.auditContacts([probe])[0]
  let samples = macroLens.auditContacts([probe],take(slices=4))[0]
  doAssert centre.passed and samples.failures == 2
  doAssert samples.firstFailure.slice == 2 and samples.worst.slice == 3
  echo "PASS frame 14 centre ",centre.worst.gap.distance*1000,
       " mm, closest shutter sample ",samples.worst.gap.distance*1000," mm"

block injection:
  proc slip(t: Tick): Exposure =
    result = macroLens(t)
    if int64(t) == 72100:
      for p in result.art.pieces.mitems:
        if string(p.id).startsWith("/pen/"): p.toWorld.cols[3][1] += 0.002
  let bad = slip.auditContacts([touches("/pen/iridium","/essay",35,38,metres(0.00001))],
                               take(slices=4))[0]
  doAssert bad.failures == 1 and bad.worst.frame == 36 and bad.worst.slice == 2
  doAssert bad.worst.gap.distance > 0.0019 and bad.worst.sourceA.path == "essay.nim"
  echo "PASS injected two millimetre pen slip isolated to one of twelve samples"

block films:
  let reports = penContacts() & drawerContacts()
  var samples = 0
  for report in reports:
    doAssert report.passed, $report.toJson
    doAssert report.worst.sourceA.line > 0 and report.worst.sourceB.line > 0
    samples += report.samples
  doAssert samples == 1162
  echo "PASS ",reports.len," real contact rules across ",samples," pair samples"

block onset:
  proc approach(t:Tick):Exposure =
    result=pair(t)
    result.art.pieces[1].toWorld.cols[3][1]+=max(0'i64,3817-int64(t)).float32/1024
  calls.setLen(0)
  doAssert int64(contactTick(approach,"/arm/pad","/floor",Tick(2000),Tick(4000)))==3817
  doAssert calls.len<=13
  doAssert int64(contactTick(approach,"/arm/pad","/floor",Tick(3816),Tick(3817)))==3817
  doAssert int64(contactTick(approach,"/arm/pad","/floor",Tick(0),Tick(4000),metres(0.003)))==3814
  rejects("Invalid contact bracket",contactTick(approach,"/arm/pad","/floor",Tick(3),Tick(2)))
  rejects("Invalid contact bracket",contactTick(approach,"/arm/pad","/floor",Tick(0),Tick(9),metres(NaN)))
  rejects("separated then touching",contactTick(approach,"/arm/pad","/floor",Tick(0),Tick(1000)))
  rejects("separated then touching",contactTick(approach,"/arm/pad","/floor",Tick(3817),Tick(4000)))
  proc lost(t:Tick):Exposure=pair(Tick(0))
  rejects("lost the requested tick",contactTick(lost,"/arm/pad","/floor",Tick(20),Tick(80)))
  echo "PASS bracketed contact onset and tolerances on the audio clock"
