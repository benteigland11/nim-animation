import std/json
import sculpt/foley

template rejects(body:untyped) =
  block:
    var failed = false
    try: body
    except ValueError: failed = true
    doAssert failed

var s = soundStage(Tick(48000))
let eye = worldPoint(0,0,1)
let mic = listener(eye,worldPoint(0,0,0))
let side = worldPoint(2,0,1)
doAssert mic.locate(side)==(1'f32,2'f32)
doAssert mic.locate(eye)==(0'f32,0'f32)
doAssert listener(eye,worldPoint(0,0,2)).locate(side).pan == -1
s.impact("metal",Tick(1513),0.2,mic,side)
s.impact("wood",Tick(1513),0.12,mic,eye)
s.control("fabric",Tick(0),0,mic,eye)
let sheet = s.cueSheet()
s.control("fabric",Tick(47999),1,mic,side)
doAssert sheet["controls"]["fabric"].len == 1
doAssert s.cueSheet()["controls"]["fabric"].len == 2
doAssert sheet["impacts"].len==2 and sheet["impacts"][0]["tick"].getInt==1513
doAssert sheet["rate"].getInt==48000 and sheet["samples"].getInt==48000
rejects: discard listener(eye,eye)
rejects: s.impact("late",Tick(48000),0.1,mic,eye)
rejects: s.impact("bad",Tick(0),NaN,mic,eye)
rejects: s.control("fabric",Tick(0),0,mic,eye)
rejects: s.control("fabric",Tick(47999),0,mic,eye)
echo "PASS screen orientation, sample timing, concurrent impacts and immutable cue snapshots"
