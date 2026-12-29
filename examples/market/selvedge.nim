## An art-directed swing lets the longer end emerge behind the short end.
import std/math
import sculpt/[sheetguide,cinema]
import ./launch, ./descent

const hinge* = 31
func swing(fixed,tail:PathFn):PathFn =
  result=func(t:Tick):Point[Local]=
    let s=t.clock
    let pulse=ease(-0.25,0.025,s)-ease(0.043,0.51,s)
    let arc=0.56*pulse
    let c=fixed(t)
    let d=tail(t)-c
    # Shorten the guide chord as the hem arcs away so it can fold around
    # the pinned shoulder without pulling the edge diagonals taut.
    c+localOffset(d.x*cos(arc)-d.y*sin(arc),d.x*sin(arc)+d.y*cos(arc),
                  d.z+0.12*d.y*pulse)*(1-0.156*pulse)

proc stir*(guide:Drape,duration:int):Drape =
  let stop=start+duration*1000
  let track=guide.sim.recordSheet(guide.sheet,Tick(0),Tick(stop+dt-stop mod dt),dt)
  var model:System
  result.sheet=model.rig(downdraft)
  for j in 0..across:
    for i in 0..hinge:
      let target=track.anchorAt(i.float32/along,j.float32/across)
      model.guideNode(result.sheet.node(i,j),target,Tick(0),metres(0))
  let pivot=track.anchorAt(hinge.float32/along,0.5)
  for i in countup(40,60,5):
    let target=swing(pivot,track.anchorAt(i.float32/along,0.5))
    model.guideNode(result.sheet.node(i,across div 2),target,Tick(0),metres(0.016),0.32)
  result.sim=model.simulate(settings(dt,32,damping=0.86,checkpointSteps=8,maxCheckpoints=130))
