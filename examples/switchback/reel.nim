import sculpt/compose
import std/[os,strutils,math,json]
import sculpt/[preflight,pursuit,story]
from ./beats import plan
import ./rig
import ../crossing/avenue
when defined(animWithGl): import sculpt/finalrender

import ./camera
proc eye(t:Tick):Point[World]=camera(secondsAt(t)).eye
proc aim(t:Tick):Point[World]=camera(secondsAt(t)).aim
let street=staticSet(a):a=city()
let day=avenueDay()
let movie=composeScene("Switchback"):
  look day
  layer:
    let t=secondsAt(ctx.tick)
    let c=camera(t)
    ex.photograph(lens(c.mm,24,6.3),metres(length((c.eye-c.aim).rawVec3)))
    ex.art.camera.farM=820
    ex.art.placeSet(street)
    ex.art.skidSparks(t)
    ex.art.switchback(root().child("coupe",frame(t)),t,drive(t).distance)
movie.stage.withPristine("/coupe")
movie.stage.addShot("inside",Tick(0),eye,aim,mm=37,gateMm=24,stop=6.3)
if paramCount()<1:quit "Use --inspect, --scout or an output directory"
if paramStr(1) in ["--inspect","--scout","--light-sweep"]:
  var width=608
  var spp=2
  var outDir="build/switchback/scout"
  var frames:seq[int]
  for arg in commandLineParams():
    if arg.startsWith("--width="):width=parseInt(arg.split('=')[1])
    if arg.startsWith("--spp="):spp=parseInt(arg.split('=')[1])
    if arg.startsWith("--out="):outDir=arg.split('=')[1]
    if arg.startsWith("--frames="):
      for n in arg.split('=')[1].split(','):frames.add parseInt(n)
  if frames.len==0:frames=plan.reviewFrames
  if paramStr(1)=="--scout":
    discard movie.scoutScene(frames,outDir,width,width*3 div 7,spp)
    quit(0)
  if paramStr(1)=="--light-sweep":
    discard movie.scoutLightSweep(frames[0],outDir,width=width,height=width*3 div 7,samples=spp)
    quit(0)
  # The batched street slab extends below grade. check.nim tests moving
  # geometry against the road plane separately, in vehicle coordinates.
  let report=movie.auditScene(frames,floorY= -0.24)
  echo pretty(report.toJson())
  quit(if report.ok:0 else:1)
when defined(animWithGl):
  let dir=paramStr(1)
  let edit=movie.compileEdit()
  let gpu="7900 XTX"
  if paramStr(2)=="film":
    edit.renderGpuFinal(dir/"film",parseInt(paramStr(3)),parseInt(paramStr(4)),gpu,
      take(840,12,12,height=360).finalRender,extraMaterialGlsl=urbanGlsl,
      shaderBindings= @[pavement,pane,crownDye],pipeline=true,overlap=true)
  else:
    for i in 3..paramCount():
      let f=paramStr(i).parseInt
      @[edit.compositionAt(Tick(f*2000))].renderGpuSurvey(dir/align($f,4,'0'),f,gpu,
        take(448,5,12,height=192).finalRender,extraMaterialGlsl=urbanGlsl,shaderBindings= @[pavement,pane,crownDye])
