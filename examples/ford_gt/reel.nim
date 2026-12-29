## Sample arbitrary edit frames. With no frame selection render the circuit cut.
import std/[os, strutils, times, json]
import sculpt/[compose,denoise,preflight]
import ./[race_gt,timing]
when defined(animWithGl):
  import sculpt/finalrender

if paramCount()<1: quit "usage: reel DIRECTORY [width samples frame|first..last ...]",2
let inspecting=paramStr(1)=="--inspect"
let folder=if inspecting:"build/gt_race/inspect" else:paramStr(1)
let replay = bakeRig(apexRig, folder, "apex_gt")
let scene = buildRaceScene(replay)
when defined(gtStandingStudy):
  # Secondary review only. Start history at the first frame of this camera.
  from ./circuit import raceFrame
  let fixed=raceFrame(timing.stop.float32)
  scene.stage.addShot("fixed",sec(8.5),Point[World](fixed.apply(localPoint(0.39,1.87,2.87)).rawVec3),
    Point[World](fixed.apply(localPoint(0,2.63,0.20)).rawVec3),25.5,5.6)
if inspecting:
  var frames:seq[int]
  for arg in commandLineParams():
    if arg.startsWith("--frames="):
      for item in arg.split('=')[1].split(','):frames.add parseInt(item)
  if frames.len==0:frames = @[0,51,66,78,96,117,146,159,165,211,251,299]
  let audit=scene.auditScene(frames)
  echo pretty(audit.toJson())
  quit(if audit.ok:0 else:1)
var checks:seq[int]
for f in 0..<shotFrames: checks.add f
let report = scene.verify(checks)
doAssert report.ok, report.summary
echo "Proxy rig checked over ",report.checkedFrames," frames. Max hover ",report.maxHoverErrorM," m"
let audio = scene.compileAudio(sec(duration)).audioSummary()
doAssert audio.impacts == 4 and audio.samples == shotFrames * 2000

when defined(animWithGl):
  if paramCount()==1 or paramStr(2)=="film":
    let w=getEnv("GT_WIDTH","1920").parseInt
    let samples=getEnv("GT_SPP","16").parseInt
    let past=if paramCount()>2:paramStr(3).parseInt else:shotFrames
    doAssert w mod 32==0 and past in 1..shotFrames
    let preset=take(w div 2,samples,12,height=w*9 div 32).finalRender
    const first=when defined(gtStandingStudy):204 else:0
    scene.compileEdit().renderGpuFinal(folder/"film",first,past,getEnv("SCULPT_GPU","7900 XTX"),
      preset,resume=true)
    quit(0)

proc capture(f:int,cfg:Take) =
  if f notin 0..<shotFrames: raise newException(ValueError,"Outside edit")
  let start = epochTime()
  let prefix = folder / align($f, 4, '0')
  let tmp = prefix & ".pending"
  try:
    if getEnv("GT_METER")=="1":
      discard expose(scene.compileEdit(),f,cfg,linearPath=prefix & ".lin")
    let frame = scene.renderFrame(f,cfg,tmp,exportPng=true)
    moveFile(tmp & ".png",prefix & ".png")
    echo f," ",frame.faces," ",epochTime()-start," s"
  finally:
    if fileExists(tmp & ".ppm"):removeFile(tmp & ".ppm")

proc exposure(w,spp,slices:int,native:bool):Take =
  let base = take(w,spp,22,height=w*9 div 16,slices=slices,shutter=degrees(54))
  if native:base.nativeFiltered(denoise.denoise) else:base.cinematic

if paramCount()==1 or paramStr(2)=="film":
  quit "Film delivery needs -d:animWithGl -d:sculptDevelopment. Use race.sh or request explicit CPU scout frames.",2
elif paramCount()>=4:
  let cfg = exposure(paramStr(2).parseInt,paramStr(3).parseInt,
                     getEnv("GT_SLICES","1").parseInt,getEnv("GT_NATIVE")=="1")
  for arg in 4..paramCount():
    let bounds=paramStr(arg).split("..")
    for f in bounds[0].parseInt .. bounds[^1].parseInt:capture(f,cfg)
else:quit "Specify width, samples and at least one frame",2
