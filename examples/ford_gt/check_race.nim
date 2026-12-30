## Check actual dressed geometry on the edit clock in addition to the proxy rig.
import std/[os,strutils,tables,sets]
import sculpt/[compose,auto_body]
import ./[race_gt,timing,circuit]
from sculpt/landinggear import bottomOutAt,compressionAt

# Follow one mesh per moving subassembly and measure it in the parent mesh's
# orthonormal frame. Translation of the car, a flip, or a camera cut scores zero.
type Movement = object
  origin,previous: Vec3
  travel: float32
  family: string

var tracks:Table[string,Movement]
type Rates=object
  active,quick,slow,gears,blades:int
var speeds:array[shotFrames,Rates]
proc measure(model:Sculpture,frame:int) =
  var references:Table[string,int]
  var sampled:HashSet[string]
  for i,p in model.pieces:
    let id=p.id.string
    let slash=id.rfind('/')
    let group=id[0..<slash]
    if not references.hasKey(group):references[group]=i
    let base=group.rfind('/')
    if base<0:continue
    let name=group[base+1..^1]
    var family=""
    for token in ["catch","vane","shinLock","cuffLock","rib","iris","dog","shutter","fin","petal","spine","clutch","damper","cheek","crest","brow","jaw","guard","chevron","pauldron","gill","truss","turbine","sprocket","plunger",
        "quill","flightTip","meter","keeper","pawl","scute","lockPin","ribScale","slider"]:
      if name.startsWith(token) and name.len>token.len and name[token.len].isDigit:
        family=token
        break
    if name=="tail" and id.endsWith("/rear_fascia_half"):family="fascia"
    if name=="bumper" and id.endsWith("/rear_painted_bumper_half"):family="bumper"
    if name=="window" and id.endsWith("/side_glass"):family="glass"
    if family=="" or group in sampled:continue
    let parent=group[0..<base]
    if not references.hasKey(parent):continue
    sampled.incl group
    let refPose=model.pieces[references[parent]].toWorld
    template axis(matrix:untyped,k:int):Vec3 =
      vec3(matrix.cols[k][0],matrix.cols[k][1],matrix.cols[k][2])
    # Track a point on the first actual triangle, even for a pure hinge.
    let offset=apply(p.toWorld,p.mesh.vertices[0]).rawVec3-axis(refPose,3)
    let here=vec3(dot(offset,unit(axis(refPose,0))),dot(offset,unit(axis(refPose,1))),dot(offset,unit(axis(refPose,2))))
    if not tracks.hasKey(group):tracks[group]=Movement(origin:here,previous:here,family:family)
    let rate=length(here-tracks[group].previous)*24
    tracks[group].previous=here
    if rate>0.024:
      inc speeds[frame].active
      if family=="sprocket":inc speeds[frame].gears
      if family=="turbine":inc speeds[frame].blades
      if rate<0.12:inc speeds[frame].slow
      if rate>0.48:inc speeds[frame].quick
    tracks[group].travel=max(tracks[group].travel,length(here-tracks[group].origin))

let takeDir=paramStr(1)
let rig=apexRig.readRigid(takeDir / "apex_gt_take.json")
for h in rig.rigidHits:raise newException(ValueError,h.first & " hit " & h.second)
let scene=buildRaceScene(rig)
# Continuous lens and target, including the approach to the final portrait.
doAssert scene.stage.shots.len==1
let lensShot=scene.stage.shots[0]
var previousEye=lensShot.eye(Tick(0)).rawVec3
var previousAim=lensShot.aim(Tick(0)).rawVec3
var fastestEye,fastestAim:float32
for sample in 1..shotFrames*10:
  let tick=Tick(sample*200)
  let eye=lensShot.eye(tick).rawVec3
  let aim=lensShot.aim(tick).rawVec3
  fastestEye=max(fastestEye,240*length(eye-previousEye))
  fastestAim=max(fastestAim,240*length(aim-previousAim))
  doAssert length(aim-eye)>1.8
  previousEye=eye
  previousAim=aim
echo "Single lens at ",lensShot.mm," mm. Peak camera and target speeds ",fastestEye," ",fastestAim," m/s"
doAssert fastestEye<40 and fastestAim<30
let gp=scene.transformers[0].ground
var groundError,drift:float32
var resting:seq[Vec3]
var maxExtent=0'f32
var tightest=0
var minLift=100'f32
var maxLift=0'f32
for frame in 0..<shotFrames:
  let tick=Tick(frame*2000)
  let s=actionTime(tick)
  var edgeMax=0'f32
  let shot=scene.stage.activeShotAt(tick)
  doAssert shot.name=="corner exit"
  let eye=shot.eye(tick).rawVec3
  let forward=unit(shot.aim(tick).rawVec3-eye)
  let right=unit(cross(forward,vec3(0,1,0)))
  let up=cross(right,forward)
  let car=root().child("run",raceFrame(s)*raceAttitude(s))
  var model:Sculpture
  model.emitRunner(car,rig,gp,rigTime(s),autoGlassFinish(),s)
  measure(model,frame)
  var floor=100'f32
  var highY= -100'f32
  var part=""
  var contacts=0
  var pad=[[100'f32,100'f32],[100'f32,100'f32]]
  var rollers=0
  var soles:seq[Vec3]
  for p in model.pieces:
    let id=p.id.string
    let tire=id.endsWith("/tire")
    let sole="/sabot/" in id
    # Measure the entire planted shoe including the damper housings.
    # Its internal cooling slides have their own movement contract.
    # They still participate in floor, silhouette and crossing checks.
    let planted=sole and "/bypass/cassette/slider" notin id
    var low=100'f32
    for v in p.mesh.vertices:
      let world=apply(p.toWorld,v).rawVec3
      if frame<228 or "/helm/" in id:
        let ray=world-eye
        let edge=max(abs(dot(ray,right))*9/16,abs(dot(ray,up)))*2*shot.mm/(shot.gateMm*dot(ray,forward))
        edgeMax=max(edgeMax,edge)
        if edge>maxExtent:
          maxExtent=edge
          tightest=frame
      low=min(low,world[1])
      highY=max(highY,world[1])
      if s>=stop and planted:soles.add world
    if low<floor:floor=low;part=id
    if id.endsWith("/bearing/contact") and abs(low)<0.0005:inc rollers
    if tire and abs(low)<0.0005:inc contacts
    if sole:
      let side=ord("boot.R" in id)
      if "/tread0/" in id:pad[side][0]=min(pad[side][0],low)
      if "/tread6/" in id:pad[side][1]=min(pad[side][1],low)
  if s>=stop:
    if resting.len==0:resting=soles
    doAssert soles.len>0 and soles.len==resting.len
    for i,v in soles:drift=max(drift,length(v-resting[i]))
  if s<=launch or s>=touch:
    groundError=max(groundError,abs(floor))
    if s<=thrust:doAssert contacts==4
    if s>=rollersDown and s<=launch:doAssert rollers==2, "missed drum contact at " & $frame
    if s>thrust and s<=launch:doAssert contacts==0
    if frame in 159..188:echo "support ",frame," L toe heel ",pad[0]," R toe heel ",pad[1]
    if s>=touch:
      for side in 0..1:
        let toe=if side==0:touch else:catchToe
        let heel=if side==0:leadHeel else:catchHeel
        if s>=toe:doAssert abs(pad[side][0])<0.0005, "missed toe at " & $frame & " " & $pad
        else:doAssert pad[side][0]>0
        if s>=heel:doAssert abs(pad[side][1])<0.0005, "missed heel at " & $frame & " " & $pad
        else:doAssert pad[side][1]>0
      if frame==159:doAssert pad[0][1]>0.13 and pad[1][0]>0.28
      if frame==168:doAssert pad[1][1]>0.22
    if abs(floor)>0.0005:
      echo frame," floor ",floor," ",part," tires ",contacts
  else:
    minLift=min(minLift,floor)
    maxLift=max(maxLift,floor)
    if floor<0:echo frame," flight ",floor," ",part
  echo "framing ",frame," ",edgeMax
  if frame in [0,45,66,69,73,78,82,90,110,128,159,166,185,205,228,270,299]:
    echo "sample ",frame," y ",floor,"..",highY," at ",part," drums ",rollers," tires ",contacts," extent ",maxExtent
echo "largest normalized image extent ",maxExtent," frame ",tightest
echo "groundError ",groundError," drift ",drift," air ",minLift,"..",maxLift
doAssert groundError<0.0005 and drift<0.0005 and minLift>0
doAssert maxExtent < 1, "Clipped silhouette or helmet"

var count:CountTable[string]
for key,motion in tracks:
  if motion.travel>0.008:count.inc motion.family
  else:echo "Small stroke ",key," ",motion.travel
var movingTotal=0
for n in count.values:movingTotal+=n
echo "Moving mounted assemblies (>8 mm relative to parent) ", movingTotal," ",count
for (label,expected) in [("catch",24),("vane",12),("shinLock",10),("cuffLock",10),
                         ("rib",8),("iris",12),("fascia",2),("bumper",2),("glass",2),
                         ("dog",24),("fin",14),("cheek",8),("clutch",12),("spine",12),
                         ("damper",12),("shutter",16),("petal",40),("gill",12),("pauldron",16),
                         ("truss",20),("brow",2),("crest",2),("chevron",2),("guard",2),
                         ("jaw",8),("turbine",18),("sprocket",4),("plunger",2),
                         ("quill",42),("flightTip",42),("meter",32),("keeper",40),("pawl",80),
                         ("scute",36),("lockPin",40),("ribScale",24),("slider",1848)]:
  doAssert count[label]==expected, label

echo "Launch stroke ",stroke," m, release ",circuit.drive.releaseSpeed," m/s, descent ",circuit.drive.impactSpeed,
  " m/s, compression ",circuit.drive.compressionAt(circuit.drive.bottomOutAt)," m at ",screenTime(touch+circuit.drive.bottomOutAt/replayRate)," seconds"
var mixed,peak,peakFrame=0
for i in 60..<shotFrames:
  let r=speeds[i]
  if r.active>peak:
    peak=r.active
    peakFrame=i
  if r.quick>0 and r.slow>0:inc mixed
  if i mod 6==0 or i in [69,159,163]:
    echo "frame ",i," moving ",r.active," slow ",r.slow," fast ",r.quick
echo "Peak simultaneous ",peak," at ",peakFrame," mixed speeds on ",mixed," of 240 intervals"
doAssert mixed>=141 and peak>=154 and movingTotal>=2492

# A camera move or a rigid upper-body sway must not pass this check.
var minimum=high(int)
for frame in 211..<shotFrames:
  let rate=speeds[frame]
  minimum=min(minimum,rate.active)
  doAssert rate.gears==4 and rate.blades==18, "Drive stopped at " & $frame & " " & $rate
  doAssert rate.active>22, "Only rotors moving at " & $frame
echo "Standing interval 211..299, minimum active ",minimum," final ",speeds[299]
