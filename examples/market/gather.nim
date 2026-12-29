## Rehearse a high-resolution section of the flight from its moving guide.
import sculpt/[sheetguide,cinema]
import ./launch, ./descent

const
  nx* = 96
  ny* = 24
  first* = 90
  past* = 162
  origin* = start+(first-12)*1000
  stop* = start+(past+3)*1000

proc gather*(guide:Drape):Drape =
  ## Fit a wider strip to a narrower span of the moving guide. Loose
  ## unilateral ties allow the silk to collect into self-contacting ridges.
  let path=guide.sim.recordSheet(guide.sheet,Tick(origin),Tick(stop+(dt-(stop-origin) mod dt) mod dt),dt)
  let initial=guide.sim.sample(Tick(origin))
  let next=guide.sim.sample(Tick(origin+dt))
  proc pattern(u,v:float32):Point[Local] =
    localPoint(u*scarfLength*1.01,v*scarfWidth*1.024,0)
  proc posed(u,v:float32):Point[Local] =
    guide.sheet.pointAt(initial,u,v)
  let speed:SheetVelocity=proc(u,v:float32):Direction[Local] =
    (guide.sheet.pointAt(next,u,v)-posed(u,v))*(48000'f32/dt)
  var model:System
  result.sheet=model.cloth(nx,ny,pattern,mass=0.021,stretch=0.0000005,
    shear=0.001,flex=9,initial=posed,drift=speed)
  for j in countup(0,ny,6):
    for i in countup(0,nx,4):
      let anchor=path.anchorAt(i.float32/nx,0.5+0.79*(j.float32/ny-0.5))
      model.guideNode(result.sheet.node(i,j),anchor,Tick(origin),metres(0.010),0.19)
  model.selfContact(metres(0.0018),0.21)
  model.airflow(downdraft)
  result.sim=model.simulate(settings(dt,20,damping=1.25,checkpointSteps=5,
    maxCheckpoints=240),start=Tick(origin))

