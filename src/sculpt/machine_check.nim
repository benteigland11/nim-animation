## One mechanical inspection plan, bound to a parked sculpture. Dimensions
## are metres in the model frame (+Y up, road at zero), time is seconds.
import std/[macros,sets,strutils,tables]
import ./[api,assemblyaudit,clearance]
import ../../cg/modeling_clearance_rules_nim/src/clearance_rules_lib
from ../../cg/modeling_mesh_clearance_nim/src/mesh_clearance_lib import SweptSurface, sweptSurface, SweepHit, sweepContact
import ../../cg/universal_named_directives_nim/src/named_directives_lib
export clearance_rules_lib, clearance

type
  PoseObstruction* = object of ValueError
  MachinePlan* = object
    rules:seq[ClearanceRule]
    parked:seq[PackingPlan]
    moving:seq[ClearanceProfile]
    tireCount:int
    tolerance:float32
    foot:string
  AssemblyName* = proc(id:string):string
  MachineCheck* = object
    plan:MachinePlan
    rest:Sculpture
    group:AssemblyName
    parkedGap*:ClearancePair
  PoseInspection* = object
    low*,high*:Vec3
    wheels*,grounded*,feet*:int
    nearest*:ClearancePair
    crossings*,other*:seq[AssemblyCrossing]

func machinePlan*(rules:openArray[ClearanceRule], tires=0, floorTolerance=0.004'f32,
                  footPath="", parked:openArray[PackingPlan]=[],
                  moving:openArray[ClearanceProfile]=[]):MachinePlan =
  ## Plain constructor. Parked plans reject containment at rest. Moving
  ## profiles also check for containment and minimum separation in motion.
  if rules.len==0 or tires<0 or not (floorTolerance>0 and floorTolerance<Inf):
    raise newException(ValueError,"Expected pair rules, a tire count and positive floor tolerance")
  if footPath!="" and (footPath.len<3 or footPath[0]!='/' or footPath[^1]!='/'):
    raise newException(ValueError,"Use a delimited foot path such as /runner/")
  MachinePlan(rules: @rules,parked: @parked,moving: @moving,tireCount:tires,
              tolerance:floorTolerance,foot:footPath)

macro machineInspection*(body:untyped):untyped =
  ## Validate declarations in NimVM. Mounts and mesh data stay at runtime.
  let spec=directiveCall(bindSym"machinePlan",body,["rules"],
    ["tires","floorTolerance","footPath","parked","moving"])
  result=quote do:
    block:
      const checked=`spec`
      checked

proc bindMachine*(plan:MachinePlan,parked:Sculpture,group:AssemblyName):MachineCheck =
  ## Bind once per worker, always to time zero, even on a partial scan.
  ## The caller must keep the parked geometry immutable.
  if group==nil:raise newException(ValueError,"Missing assembly naming function")
  var names:seq[string]
  var seen,ids:HashSet[string]
  var feet,tires=0
  for piece in parked.pieces:
    let id=piece.id.string
    let name=group(id)
    if name=="" or piece.mesh.triangles.len==0 or ids.containsOrIncl(id):
      raise newException(ValueError,"Unassigned, empty or duplicate part " & id)
    if not seen.containsOrIncl(name):names.add name
    if id.endsWith("/tire"):inc tires
    if plan.foot!="" and plan.foot in id:inc feet
  if tires!=plan.tireCount or (plan.foot!="" and feet==0):
    raise newException(ValueError,"Unexpected parked support inventory, tires " & $tires & ", feet " & $feet)
  plan.rules.validateRoster(names)
  result=MachineCheck(plan:plan,rest:parked,group:group)
  result.parkedGap.bound=Inf.float32
  for bay in plan.parked:
    let fit=parked.requirePacking(bay)
    if fit.bound<result.parkedGap.bound:result.parkedGap=fit

proc inspectSupport*(check:MachineCheck,art:Sculpture,seconds:float32):PoseInspection =
  ## Check stock, floor, support and explicit gap profiles only. Pair with
  ## inspectInterval when the swept query already tests both endpoints.
  if check.group==nil or not (seconds>=0 and seconds<Inf):
    raise newException(ValueError,"Expected a bound machine and a valid time")
  if art.pieces.len!=check.rest.pieces.len:
    raise newException(ValueError,"Part count changed at " & $seconds & " s")
  result.low=vec3(Inf,Inf,Inf)
  result.high= -result.low
  result.nearest.bound=Inf.float32
  for i,p in art.pieces:
    requireRigidStock(check.rest.pieces[i],p)
    let id=p.id.string
    var low=Inf.float32
    for v in p.mesh.vertices:
      let q=p.toWorld.apply(v).rawVec3
      for j in 0..2:
        if not (abs(q[j])<Inf):raise newException(ValueError,"Invalid vertex " & id)
        result.low[j]=min(result.low[j],q[j])
        result.high[j]=max(result.high[j],q[j])
      low=min(low,q[1])
    if low < -check.plan.tolerance:
      raise newException(PoseObstruction,"Floor penetration " & id & " at " & $seconds & " s: " & $low & " m")
    if id.endsWith("/tire"):
      inc result.wheels
      if low<check.plan.tolerance:inc result.grounded
    if check.plan.foot!="" and check.plan.foot in id and low<check.plan.tolerance:inc result.feet
  for profile in check.plan.moving:
    let scan=art.scanClearance(profile,refine=true)
    if scan.issues.len>0:
      raise newException(PoseObstruction,"Unresolved clearance at " & $seconds & " s: " & $scan.closest)
    if scan.closest.bound<result.nearest.bound:result.nearest=scan.closest

proc inspectPose*(check:MachineCheck,art:Sculpture,seconds:float32,
                  includeOther=true):PoseInspection =
  ## Full mode also returns unclassified contacts. Focused mode skips their
  ## triangle tests, while still checking all stock, floor and gap rules.
  result=check.inspectSupport(art,seconds)
  proc required(a,b:string):bool=check.plan.rules.needsCheck(a,b,seconds)
  let hits=if includeOther:art.assemblyCrossings(check.group)
           else:art.assemblyCrossings(check.group,required)
  for hit in hits:
    if required(hit.first,hit.second):result.crossings.add hit
    else:result.other.add hit

type
  MotionContact* = object
    ## Times in seconds. Unresolved brackets are failures requiring review.
    first*,last*,sample*:float64
    witnessed*:bool
    pieceA*,pieceB*:string
    faceA*,faceB*:int
  SweptBox = object
    low,high:Vec3
  SweepGroup = object
    box:SweptBox
    pieces:seq[int]

func emptySweep():SweptBox =
  SweptBox(low:vec3(Inf,Inf,Inf),high:vec3(-Inf,-Inf,-Inf))

func extend(box:var SweptBox,p:Vec3) =
  for j in 0..2:
    box.low[j]=min(box.low[j],p[j])
    box.high[j]=max(box.high[j],p[j])

func apart(a,b:SweptBox,margin:float64):bool =
  for j in 0..2:
    if a.low[j].float64-b.high[j].float64>margin or
       b.low[j].float64-a.high[j].float64>margin:return true

proc inspectInterval*(check:MachineCheck,start,finish:Sculpture,first,last:float32,
                      margin=1e-7,maxDepth=22):seq[MotionContact] =
  ## Continuous triangle surfaces between two poses with linear vertex paths.
  ## One witness or unresolved bracket per protected assembly pair. Use
  ## inspectPose as well for containment, support and floor checks.
  if check.group==nil or not (first>=0 and first<last and last<Inf and
      margin>=0 and margin<Inf) or maxDepth notin 0..48:
    raise newException(ValueError,"Invalid machine sweep")
  let count=check.rest.pieces.len
  if start.pieces.len!=count or finish.pieces.len!=count:
    raise newException(ValueError,"Part count changed during sweep")
  var boxes=newSeq[SweptBox](count)
  var groups:OrderedTable[string,SweepGroup]
  for i,p in start.pieces:
    let q=finish.pieces[i]
    requireRigidStock(check.rest.pieces[i],p)
    requireRigidStock(check.rest.pieces[i],q)
    let name=check.group(p.id.string)
    if name notin groups:groups[name]=SweepGroup(box:emptySweep())
    var box=emptySweep()
    for v in p.mesh.vertices:
      let a=p.toWorld.apply(v).rawVec3
      let b=q.toWorld.apply(v).rawVec3
      for j in 0..2:
        if not (abs(a[j])<Inf and abs(b[j])<Inf):
          raise newException(ValueError,"Non-finite sweep for " & p.id.string)
      box.extend(a)
      box.extend(b)
    boxes[i]=box
    groups[name].pieces.add i
    groups[name].box.extend(box.low)
    groups[name].box.extend(box.high)

  # Build swept trees lazily for nearby leaves and share across pair tests.
  var cache=newSeq[SweptSurface](count)
  proc surface(i:int):SweptSurface =
    if cache[i]==nil:
      let p=start.pieces[i]
      let q=finish.pieces[i]
      var a,b=newSeq[Vec3](p.mesh.vertices.len)
      for j,v in p.mesh.vertices:
        a[j]=p.toWorld.apply(v).rawVec3
        b[j]=q.toWorld.apply(v).rawVec3
      cache[i]=sweptSurface(a,b,p.mesh.triangles)
    cache[i]

  let span=last.float64-first.float64
  for a,left in groups:
    for b,right in groups:
      if a>=b or apart(left.box,right.box,margin):continue
      block pair:
        for window in check.plan.rules.activeWindows(a,b,first,last):
          let lo=(window.first.float64-first.float64)/span
          let hi=(window.last.float64-first.float64)/span
          for i in left.pieces:
            if apart(boxes[i],right.box,margin):continue
            for j in right.pieces:
              if apart(boxes[i],boxes[j],margin):continue
              var hit:SweepHit
              if sweepContact(surface(i),surface(j),margin,hit,lo,hi,maxDepth):
                result.add MotionContact(first:first.float64+span*hit.first,
                  last:first.float64+span*hit.last,sample:first.float64+span*hit.sample,
                  witnessed:hit.witnessed,pieceA:start.pieces[i].id.string,
                  pieceB:start.pieces[j].id.string,faceA:hit.pair.faceA,faceB:hit.pair.faceB)
                break pair

iterator sweepMotion*(check:MachineCheck,build:proc(t:float32):Sculpture,
                      intervals:int,hz:float32,step=1,offset=0,substeps=1):MotionContact =
  ## Shard by starting index. Always inspect i to i+1, even on worker i%step.
  ## For curved strokes, substeps evaluates the authored rig clock again,
  ## independently of the triangle solver's internal time bisection.
  if intervals<1 or step<1 or offset notin 0..<min(step,intervals) or substeps<1 or
      not (hz>0 and hz<Inf) or build==nil:
    raise newException(ValueError,"Invalid sweep clock or worker")
  var first=offset.float32/hz
  var start=build(first)
  for i in countup(offset,intervals-1,step):
    if step!=1 and i!=offset:
      first=i.float32/hz
      start=build(first)
    for part in 1..substeps:
      let last=(i.float32+part.float32/substeps.float32)/hz
      let finish=build(last)
      for hit in check.inspectInterval(start,finish,first,last):yield hit
      start=finish
      first=last


func permanentGuards*(check:MachineCheck):bool =
  check.group!=nil and check.plan.rules.timeIndependent
