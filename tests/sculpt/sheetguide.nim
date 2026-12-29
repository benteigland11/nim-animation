import sculpt/sheetguide

template rejects(body:untyped) =
  block:
    var caught=false
    try:body
    except ValueError:caught=true
    doAssert caught

proc flat(u,v:float32):Point[Local]=localPoint(u,v,0)
proc drift(u,v:float32):Direction[Local]=localOffset(0,0,2)
var model:System
let sheet=model.cloth(4,3,flat,drift=drift)
let cfg=settings(stepTicks=80,damping=0,gravity=localOffset(0,0,0),airDensity=0)
let sim=model.simulate(cfg,start=Tick(140))
let path=sim.recordSheet(sheet,Tick(140),Tick(940),80)
let track=path.anchorAt(0.235,0.54)
for t in [940,140,278,660,603,220]:
  let expected=localPoint(0.235,0.54,2*(t-140).float32/48000)
  doAssert approxEq(track(Tick(t)),expected)
rejects:discard path.anchorAt(0.5,1.2)
rejects:discard track(Tick(139))
rejects:discard track(Tick(941))
rejects:discard sim.recordSheet(sheet,Tick(140),Tick(941),80)
var driven:System
let held=driven.particle(localPoint(0,0,0))
let free=driven.particle(track(Tick(140)))
rejects:driven.guideNode(free,track,Tick(140),metres(1e-10))
rejects:driven.guideNode(free,track,Tick(100),metres(0.01))
doAssert driven.count==2
driven.guideNode(held,track,Tick(140),metres(0))
driven.guideNode(free,track,Tick(140),metres(0.01))
doAssert driven.count==3 and driven.constraintCount==1
let joined=driven.simulate(cfg,start=Tick(140))
let final=joined.sample(Tick(940))
doAssert approxEq(final.position(held),track(Tick(940)))
doAssert abs(length(final.position(held)-final.position(free))-0.01)<1e-6
doAssert approxEq(joined.sample(Tick(220)).position(free),track(Tick(140)))
echo "PASS recorded guides, off-grid interpolation, pinned and slack motion"
