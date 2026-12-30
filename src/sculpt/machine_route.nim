## Plan in the rig's independent controls. A control may move a whole linked
## bank. The builder must be deterministic and preserve the same root frame.
import std/math
import ./[api,machine_check]
from ./sleeve_bank import SleeveTravelError
import ../../cg/modeling_joint_route_nim/src/joint_route_lib
export joint_route_lib

proc planChange*[K:enum](machine:MachineCheck, limits:array[K,JointLimit],
    start,goal:array[K,float32], build:proc(q:array[K,float32]):Sculpture,
    substeps,maxTests:int, margin=1e-5,
    allowed:proc(q:array[K,float32], pose:PoseInspection):bool=nil,confirmHz=0):JointRoute[K] =
  ## Sweep every attempted stroke, including shortcuts, in either direction.
  ## Actual rig samples per stroke control curvature resolution. Optional
  ## pose predicate can enforce support and joint interlocks at those samples.
  ## Floor and gap obstructions reject an edge. Invalid stock aborts the search.
  if not machine.permanentGuards:
    raise newException(ValueError,"Planning requires a bound machine with permanent guards")
  if build==nil or substeps<1 or confirmHz<0 or not (margin>=0 and margin<Inf):
    raise newException(ValueError,"Invalid rig, substeps or sweep margin")
  proc safe(q:array[K,float32], model:Sculpture):bool =
    try:
      let pose=machine.inspectSupport(model,0)
      result=allowed==nil or allowed(q,pose)
    except PoseObstruction:
      result=false
  proc stroke(a,b:array[K,float32],steps:int):bool =
    var prev=build(a)
    # Every nonstationary source has already passed as a destination.
    if a==b:
      return safe(a,prev) and machine.inspectInterval(prev,prev,0,1,margin).len==0
    for i in 1..steps:
      let q=between(a,b,i.float64/steps.float64)
      let next=build(q)
      if not safe(q,next) or machine.inspectInterval(prev,next,0,1,margin).len!=0:
        return false
      prev=next
    true
  proc clear(a,b:array[K,float32]):bool =
    try:result=stroke(a,b,substeps)
    except SleeveTravelError, PoseObstruction:result=false
  if confirmHz==0:return jointRoute(limits,start,goal,clear,maxTests)
  proc confirm(a,b:array[K,float32],seconds:float64):bool =
    let n=max(substeps,int(ceil(seconds*confirmHz.float64)))
    try:result=stroke(a,b,n)
    except SleeveTravelError, PoseObstruction:result=false
  refinedRoute(limits,start,goal,clear,confirm,maxTests)

proc sweepTimed*(machine:MachineCheck,cuts:openArray[float64],
    build:proc(seconds:float64):Sculpture,hz=96,workers=1,offset=0,
    supported:proc(pose:PoseInspection):bool=nil,margin=1e-5):int =
  ## Verify a continuous mechanism on its original source clock. Include
  ## endpoints, direction changes and all child corners in the sorted cuts.
  ## Run every offset to cover the route. Adjacent jobs share boundary poses.
  if not machine.permanentGuards or cuts.len<2 or build==nil or hz<=0 or
      workers<=0 or offset notin 0..<workers or not (cuts[0]>=0 and cuts[^1]<Inf and
      cuts[^1]>cuts[0] and margin>=0 and margin<Inf):
    raise newException(ValueError,"Invalid timed sweep or non-permanent guards")
  proc checked(t:float64):Sculpture =
    result=build(t)
    let pose=machine.inspectSupport(result,t.float32)
    if supported!=nil and not supported(pose):
      raise newException(PoseObstruction,"Unsupported at " & $t)
  var index=0
  for j in 1..<cuts.len:
    let duration=cuts[j]-cuts[j-1]
    if not (duration>=0):raise newException(ValueError,"Unordered sweep cuts")
    let n=int(ceil(duration*hz.float64))
    for step in 0..<n:
      inc index
      if (index-1) mod workers!=offset:continue
      let t=cuts[j-1]+duration*step.float64/n.float64
      let u=if step+1==n:cuts[j] else:cuts[j-1]+duration*(step+1).float64/n.float64
      # Permanent rules allow normalized time, including sub-float32 intervals.
      let hits=machine.inspectInterval(checked(t),checked(u),0,1,margin)
      if hits.len>0:
        raise newException(PoseObstruction,"Blocked in " & $t & ".." & $u & " " & $hits[0])
      inc result
