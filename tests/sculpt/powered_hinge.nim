import std/[os, tempfiles]
import sculpt/rigid
from ../../physics/protocol import validateRecipe
from ../../examples/cafe/scout_bot import podRig

static:
  doAssert podRig.parts.len==8 and podRig.hinges.len==7 and podRig.drives.len==18
  doAssert podRig.parts[podRig.partIndex("wing.L")].center[0] ==
    -podRig.parts[podRig.partIndex("wing.R")].center[0]
  doAssert podRig.hinges[2].support=="wing.L"
  doAssert podRig.hinges[2].axis==vec3(0,0,-1)
  doAssert podRig.hinges[5].axis==vec3(0,0,1)

template invalid(body:untyped) =
  block:
    var scene {.inject.}=podRig
    var caught=false
    try:
      body
      scene.validateRecipe()
    except ValueError:caught=true
    doAssert caught

invalid:scene.driveHinge("wing.L",Tick(10),Tick(200),0,1)
invalid:scene.driveHinge("wing.L",Tick(60000),Tick(80000),0,1)
invalid:scene.driveHinge("core",Tick(0),Tick(200),0,1)
invalid:scene.drives[0].torque=0
invalid:scene.drives[0].frequency=NaN
invalid:scene.drives[0].target=180
invalid:scene.hinges[0].support="sensor"
invalid:scene.hinges.add scene.hinges[0]

proc exercise(baker:string) =
  let folder=createTempDir("sculpt-motors-","")
  defer: removeDir(folder)
  let plan=folder/"plan.json"
  let take=folder/"take.json"
  proc record(r:Recipe):RigidTake =
    r.writePlan(plan)
    doAssert execShellCmd(quoteShell(baker) & " " & quoteShell(plan) & " " & quoteShell(take))==0
    result=r.readRigid(take)
  let full=record(podRig)
  let first=readFile(take)
  discard record(podRig)
  doAssert readFile(take)==first
  for h in full.rigidHits:doAssert false,"unexpected impact in the deployment"
  for i,part in podRig.parts:
    doAssert length(full.rigidPose(i,Tick(336000)).translationPart-part.center)<0.002
  for k in 0..podRig.steps:
    let t=Tick(k*podRig.stepTicks)
    for name in ["wing","tip","guard"]:
      let l=full.rigidPose(port.sided(name),t).translationPart
      let r=full.rigidPose(starboard.sided(name),t).translationPart
      doAssert length(l-vec3(-r[0],r[1],r[2]))<0.0001
  var weak=podRig
  for d in weak.drives.mitems:
    if d.load in ["wing.L","wing.R"]:d.torque=0.08
  let under=record(weak)
  let high=full.rigidPose("tip.R",Tick(144000)).translationPart[1]
  let low=under.rigidPose("tip.R",Tick(144000)).translationPart[1]
  doAssert high>0.40 and low<0.10
  echo "PASS deterministic replay, symmetry, return and torque control ",high," vs ",low

let binary=getEnv("SCULPT_BAKER","build/rigid/bake")
if fileExists(binary):exercise(absolutePath(binary))
else:echo "Offline plan checks only. Set SCULPT_BAKER for motor simulation."
echo "PASS mirrored assembly and invalid drive rejection"
