import std/math
import sculpt/folding
from sculpt/socketrail import driveBank
import ../../examples/breakwater/banks

static:
  doAssert leafCount==232
  doAssert not compiles(block:
    const bad=foldBank(2,vec3(1,1,1),0,90,radius=1)
    discard bad)
  const pair=foldBank(2,vec3(1,1,0.05),0,90)
  doAssert not compiles(block:
    const bad=pair.drivenBy(driveBank(0,1,0.5,[1'f32]))
    discard bad)
  doAssert not compiles(block:
    const bad=pair.drivenBy(driveBank(0,2,0.5,[1'f32,2]))
    discard bad)
  const coupled=pair.drivenBy(driveBank(0,1,0.75,[4'f32,1]))
  doAssert coupled.foldAt(0.5)[0].progress in 0.3'f32..0.5'f32
  doAssert coupled.foldAt(0.5)[1].progress==1
  doAssert coupled.foldAt(0.25)[1].progress==0
  doAssert coupled.foldAt(1)==pair.foldAt(1)

proc checkTiming(bank:FoldBank) =
  # A delayed copy of one curve has the same active duration for every
  # leaf. Check local travel, independent of the parent or the camera.
  var active=newSeq[int](bank.count)
  for i in 0..1000:
    for j,leaf in bank.foldAt(i.float32/1000):
      if leaf.progress>0 and leaf.progress<1:inc active[j]
  doAssert min(active)>0 and max(active)>=3*min(active), $active

for bank in [shield,shutter,radiator,bracer,greave,mantle,collar,cooler]:
  checkTiming(bank)

proc check(bank:FoldBank,ring:bool,gap:float32) =
  var minimum=Inf.float32
  let half=Turn/(2*bank.count.float32)
  for sample in 0..1000:
    let leaves=bank.foldAt(sample.float32/1000)
    doAssert leaves.len==bank.count
    var edge=0'f32
    for i,b in leaves:
      if sample==0:doAssert b.progress==0
      if sample==1000:doAssert b.progress==1
      var high= -Inf.float32
      # Transform the eight corners independently of the layout solver.
      for x in [-0.5'f32,0.5'f32]:
        for y in [-0.5'f32,0.5'f32]:
          for z in [-0.5'f32,0.5'f32]:
            let vertex=localPoint(x*bank.size[0],y*bank.size[1],z*bank.size[2])
            let p=b.pose.apply(vertex)
            minimum=min(minimum,p.rawVec3[2])
            if ring:
              let v=roll(radians(-2*half*i.float32)).apply(p).rawVec3
              minimum=min(minimum,2*(sin(half)*v[1]-cos(half)*abs(v[0])))
            else:
              minimum=min(minimum,p.rawVec3[1]-edge)
              high=max(high,p.rawVec3[1])
      edge=high
  doAssert minimum>=gap-1e-6
  echo bank.count," leaves, minimum gap ",minimum*1000," mm"

check(shield,true,0.006)
check(rotor,true,0.002)
check(cooler,false,0.004)
check(shutter,false,0.006)
check(bracer,false,0.008)
check(radiator,false,0.009)
check(greave,false,0.011)
check(mantle,false,0.013)
check(collar,false,0.009)
let tight=foldBank(12,vec3(0.1,0.2,0.03),90,0,gap=0.01,radius=0.04)
doAssert tight.foldAt(1)[0].relief>0.25
check(tight,true,0.01)
echo "PASS 232 independent panels and forced clearance correction"

# Count what was put on the actual machine, independent of the declarations.
# Relative angles cancel rigid motion of the whole bank and its parents.
import std/[os, strutils, tables, tempfiles]
import ../../examples/breakwater/[armor, machine, deployment, powerclock, services]

# Check actual chest geometry in the shell frame, including the impeller
# bolts. A clear shutter housing alone says nothing about these inner lanes.
proc checkIntake(s:float32) =
  var gap=Inf.float32
  var rise=0'f32
  for half in 2*181..2*251:
    var art:Sculpture
    art.drawIntake(root(),half.float32/2,s)
    var front= -Inf.float32
    var panes:seq[tuple[y,z:float32]]
    for p in art.pieces:
      let id=string(p.id)
      if "/blower/" in id:
        for v in p.mesh.vertices:
          front=max(front,p.toWorld.apply(v).rawVec3[2])
      elif "/dustShield/" in id:
        let centre=p.toWorld.apply(localPoint(0,0,0)).rawVec3
        panes.add (centre[1],centre[2])
    doAssert panes.len==6 and front>0.1
    for i,p in panes:
      gap=min(gap,p.z-0.003-front)
      gap=min(gap,0.19-p.z-0.003) # wiper back
      if i>0:
        let prior=panes[i-1]
        gap=min(gap,max(prior.y-p.y-0.136,p.z-prior.z-0.006))
    rise=max(rise,panes[^1].y+0.345)
    if half in [2*181,2*251]:
      doAssert abs(panes[^1].y+0.345)<1e-5 and abs(panes[^1].z-0.13)<1e-5
  doAssert gap>=0.00199 and rise>0.68
  echo "PASS inlet ",s,", shield travel ",rise," m, minimum lane gap ",1000*gap," mm"

checkIntake(-1)
checkIntake(1)

type
  PrintedLeaf=tuple[centre,axis:Vec3]
  Assembly=Table[string,seq[PrintedLeaf]]

proc printed(take:RigidTake,frame:int):Assembly =
  var art:Sculpture
  let stamp=mechanismTick(Tick(frame*2000))
  let pose=take.deploy(stamp)
  art.dress(pose,int64(stamp).float32/2000,rigFrame(Tick(frame*2000)))
  var last=""
  for piece in art.pieces:
    let path=string(piece.id)
    let i=path.rfind("/leaf")
    if i<0:continue
    # A leaf may have its own nested cooling cartridge. Measure its panel
    # once at the hinge, even when trim is several mounts below the panel.
    let name=path[0..<path.find('/',i+1)]
    if name==last:continue
    doAssert name.len==path.rfind('/'), "Place the panel before its trim: " & path
    last=name
    let xf=piece.toWorld
    let face=xf.apply(localPoint(0,0,0.5)).rawVec3
    let axis=xf.apply(localPoint(0,0.5,0.5)).rawVec3-face
    result.mgetOrPut(path[0..<i],@[]).add (face,unit(axis))
  echo "Frame ",frame,": ",art.pieces.len," visible-model parts, ",result.len," folding banks"

proc travelAt(take:RigidTake,frame:int):Table[string,float32] =
  # Measure each fitted part against an anchor on its own parent.
  let t=Tick(frame*2000)
  let stamp=mechanismTick(t)
  var art:Sculpture
  art.dress(take.deploy(stamp),int64(stamp).float32/2000,rigFrame(t))
  var anchors:Table[string,Vec3]
  var previous=""
  for piece in art.pieces:
    let id=string(piece.id)
    let mount=id[0..<id.rfind('/')]
    let parent=mount[0..<mount.rfind('/')]
    let centre=piece.toWorld.apply(localPoint(0,0,0)).rawVec3
    if "/exhaust" in mount and "/band" notin mount:
      anchors[mount]=centre # pipe cap immediately before its collars
    if mount==previous:continue
    previous=mount
    if "/roadGlass/" in mount and "/light" in mount:
      if mount.endsWith("/light0"):anchors[parent]=centre
      else:
        # The side lights taper. Measure up the guide, ignoring width.
        let up=piece.toWorld.apply(localPoint(0,1,0)).rawVec3-centre
        result[mount]=abs(dot(centre-anchors[parent],unit(up)))
    elif "/exhaust" in mount and "/band" in mount:
      result[mount]=length(centre-anchors[parent])
    elif "/shinPlates/guide" in mount:
      if mount.endsWith("/edge"):
        let pivot=piece.toWorld.apply(localPoint(0,0,0.5)).rawVec3
        result[mount]=length(pivot-anchors[parent])
      else:anchors[mount]=piece.toWorld.apply(localPoint(0,-0.5,0)).rawVec3

proc checkTravel(take:RigidTake) =
  let start=take.travelAt(0)
  let finish=take.travelAt(filmFrames-1)
  var glass,guards,bands=0
  for mount,d in start:
    let change=d-finish[mount]
    if "/roadGlass/" in mount:
      doAssert change>0.10,mount
      inc glass
    elif "/band" in mount:
      doAssert change>0.04,mount
      inc bands
    else:
      doAssert change < -0.10,mount
      inc guards
  doAssert glass==48 and guards==16 and bands==20
  echo "Measured ",glass," sliding lights, ",guards," shin guards and ",bands," collars relative to their mounts"

proc checkVents(take:RigidTake) =
  # Project onto each housing's local rail. A camera move, a swinging
  # arm or a folding leaf cannot register as a sliding rack.
  type Range = tuple[rest,peak:float32]
  var slides:Table[string,Range]
  var peakChest=0'f32
  for frame in countup(0,filmFrames-1,3):
    let t=Tick(frame*2000)
    let stamp=mechanismTick(t)
    var art:Sculpture
    art.dress(take.deploy(stamp),int64(stamp).float32/2000,rigFrame(t))
    var origin,axis:Vec3
    var last=""
    var count=0
    for piece in art.pieces:
      let path=string(piece.id)
      if "/core/" notin path:continue
      let mount=path[0..<path.rfind('/')]
      if mount==last:continue
      last=mount
      let xf=piece.toWorld
      let p=xf.apply(localPoint(0,0,0)).rawVec3
      if mount.endsWith("/core"):
        origin=p
        axis=unit(xf.apply(localPoint(1,0,0)).rawVec3-p)
      elif "/core/rack" in mount:
        inc count
        let x=dot(p-origin,axis)
        if frame==0:slides[mount]=(x,0'f32)
        let travel=abs(x-slides[mount].rest)
        slides[mount].peak=max(slides[mount].peak,travel)
        if "/screen/" in mount and frame>=250:peakChest=max(peakChest,travel)
    doAssert count==254*6 and slides.len==count
  for mount,r in slides:
    doAssert r.peak>0.003, "Stationary cooling rack " & mount & " " & $r.peak
  doAssert peakChest>0.095
  echo "PASS ",slides.len," cooling racks moved relative to their housings, late chest stroke ",peakChest*1000," mm"

proc auditDress(baker:string) =
  let folder=createTempDir("sculpt-bank-","")
  defer:removeDir(folder)
  let plan=folder/"plan.json"
  let baked=folder/"take.json"
  machine.machine.writePlan(plan)
  doAssert execShellCmd(quoteShell(baker) & " " & quoteShell(plan) & " " & quoteShell(baked))==0
  let take=machine.machine.readRigid(baked)
  checkTravel(take)
  checkVents(take)
  let rest=printed(take,0)
  # The wrist vanes open during the rise and retract independently
  # before the last shoulder plates seat. Sample both assemblies.
  let rise=printed(take,story.transfer.frame)
  let opened=printed(take,128+extra)
  let finish=printed(take,filmFrames-1)
  var total,moving:int
  func angle(leaves:seq[PrintedLeaf],i:int):float32 =
    let j=if i==0:1 else:i-1
    dot(leaves[i].axis,unit(leaves[i].centre-leaves[j].centre))
  for name,leaves in rest:
    doAssert rise[name].len==leaves.len
    doAssert opened[name].len==leaves.len and finish[name].len==leaves.len
    for i in 0..<leaves.len:
      inc total
      let initial=angle(leaves,i)
      if max([abs(initial-angle(rise[name],i)),abs(initial-angle(opened[name],i)),
              abs(initial-angle(finish[name],i))])>0.00001:inc moving
      else:echo "No local movement ",name," leaf ",i
  echo "Measured ",moving," moving panels on ",total," physical mounts"
  doAssert rest.len==21 and moving==total and total==leafCount
  for side in RigSide:
    let start=derrick(0,side)
    let final=derrick(251,side)
    let p0=start.stages[2].socketAt(0,0,-0.669)
    let p1=final.stages[2].socketAt(0,0,-0.669)
    var peak=p0
    var tickOfPeak=0
    for tick in 1..2510:
      let t=tick.float32/10
      let a=derrick(t-0.1,side).stages[2].socketAt(0,0,-0.669)
      let b=derrick(t,side).stages[2].socketAt(0,0,-0.669)
      doAssert length(b-a)<0.10
      if b[1]>peak[1]:
        peak=b
        tickOfPeak=tick
    echo side," boom tip ",p0," -> ",peak," at frame ",tickOfPeak.float32/10," -> ",p1
    doAssert peak[1]-p0[1]>0.75 and peak[1]-p1[1]>0.5
    doAssert p1[2]-p0[2]>3 and side.signOf*p1[0]>3
  let loaded=take.deploy(Tick(201*2000))
  let neutral=take.deploy(Tick(235*2000))
  doAssert neutral.body.translationPart[1]-loaded.body.translationPart[1]>0.35
  echo "PASS nozzle continuity, moving panels and loaded chassis compression"

let baker=getEnv("SCULPT_BAKER","build/rigid/bake")
if baker.fileExists:auditDress(absolutePath(baker))
else:echo "Geometry only. Install the pinned baker for the fitted assembly test."
