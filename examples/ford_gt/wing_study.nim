## Inspect the right door extractors on a stationary carrier during the
## actual airborne and touchdown cues. Frames 80..199, with the film clock.
import std/os
import sculpt/[compose,finalrender,preflight]
import ./[light,timing,actuators]
from ../breakwater/foundry import ry,rz,bar,carbon,dark

var daylight=trackLight()
daylight.climate.sunDir=unit(vec3(-0.69,0.61,0.42))
daylight.climate.exposure=1.17
func progress(t:Tick):float32=int64(t).float32/240000
proc eye(t:Tick):Point[World]=
  let u=progress(t)
  worldPoint(-0.96+1.89*u,0.60+0.14*u,1.46-0.10*u)
proc aim(t:Tick):Point[World]=
  worldPoint(-0.161+0.28*progress(t),1.022,0.143)
let movie=composeScene("Apex wing"):
  look daylight
  layer:
    let t=actionTime(Tick(160000+int64(ctx.tick)))
    let site=root().child("extractorBench",moveBy(0,1,0)*rz(-9))
    let door=site.child("door",ry(-90)*moveBy(-0.924,-0.475,-0.092))
    ex.art.wingBank(door,1,t)
    ex.art.bar(site,carbon,0,0,-0.079,1.16,0.158,0.115)
    ex.art.bar(root(),dark,0,2.5,-0.62,9,5,0.12)
    ex.art.bar(root(),carbon,0,0.021,0,8,0.04,8)
movie.stage.addShot("extractor",Tick(0),eye,aim,mm=40,gateMm=26,stop=11)
if paramCount()==0:
  let audit=movie.auditScene(@[0,19,39,63,81,87,91,107,119])
  echo "Wing inspection errors ",audit.errorCount
  if not audit.ok:echo audit
  doAssert audit.ok
elif paramCount()==1:
  movie.compileEdit().renderGpuFinal(paramStr(1),0,120,getEnv("SCULPT_GPU","7900 XTX"),
    take(704,7,8,height=396).finalRender)
else:
  for f in [0,19,39,63,81,87,91,107,119]:
    discard movie.renderFrame(f,take(560,4,12,height=315).cinematic,paramStr(1)/($f),exportPng=true)
