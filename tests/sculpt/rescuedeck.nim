## Exercise the physical envelope of all loaded trays, not just their skins.
import std/[os,strutils]
import sculpt/[tambour,clearance]
from sculpt/camerawork import CameraSample, screenMark
from ../../examples/breakwater/lenses import camera
import ../../examples/breakwater/[deck,armor,machine,loose_sand,powerclock]

static:
  const lifts=[1'f32,0,0.5,0]
  const stagger=bed.fanAt(3,lifts,[0.5'f32,0,0,0],0,radians(0))
  doAssert length(stagger.translationPart-vec3(0,-3*bed.spacing,1.5*bed.pitch))<1e-5
  doAssert not compiles(block:
    const blocked=bed.fanAt(3,lifts,[0'f32,0,0.5,0],0,radians(0))
    discard blocked)
  doAssert not compiles(block:
    const early=bed.fanAt(1,lifts,[0'f32,0,0,0],0,radians(0.1))
    discard early)
  doAssert not compiles(block:
    const early=bed.cascadeAt(2,0.9,[0'f32,1,0,0])
    discard early)
  doAssert not compiles(block:
    const short=bed.cascadeAt(2,1,[0'f32,0])
    discard short)
  doAssert not compiles(block:
    const early=bed.fanAt(1,0.99,[0'f32,0,0,0],0,radians(0.2))
    discard early)
  doAssert not compiles(block:
    const cross=bed.fanAt(0,0,[0'f32,0,0,0],0.3,radians(0))
    discard cross)
  const blade=bed.fanAt(2,1,[0.5'f32,0.5,0,0],0.25,radians(Turn/4))
  doAssert length(blade.apply(localPoint(1,0,0)).rawVec3-
    vec3(0.25,1-1.5*bed.spacing,2*bed.pitch))<1e-5
  const uneven=bed.cascadeAt(3,1,[0.75'f32,0,0.5,1])
  doAssert abs(uneven.translationPart[1]+2.25*bed.spacing)<1e-5
  for i in 0..<bed.count:
    doAssert bed.cascadeAt(i,0,[0'f32,0,0,0])==bed.stackAt(i,0,0)
    let seat=bed.cascadeAt(i,1,[1'f32,1,1,1])
    doAssert length(seat.translationPart-bed.stackAt(i,1,1).translationPart)<1e-5

# A fully collapsed stack would also pass a clearance check. Guard the
# seated silhouette and ensure only the road pose exposes the yellow face.
for side in RigSide:
  let road=deckAt(side,0)
  let seated=deckAt(side,114)
  doAssert seated.trays[^1].translationPart[1]-seated.trays[0].translationPart[1]>2.5
  doAssert seated.shutters[^1].translationPart[1]-seated.shutters[0].translationPart[1]>1
  for i,leaf in seated.shutters:
    let before=road.shutters[i]
    let normal=localPoint(0,0,1)
    doAssert (before.apply(normal).rawVec3-before.translationPart)[2] < -0.99
    doAssert (leaf.apply(normal).rawVec3-leaf.translationPart)[2]>0.8
  for i,tip in seated.spurs:
    doAssert road.trays[i]==road.spurs[i]
    doAssert length(tip.translationPart-seated.trays[i].translationPart)>0.2

proc checkStack() =
  var minimum=Inf.float32
  var rear,top:float32
  var moving:array[RigSide,array[bed.count,int]]
  for k in 64..228:
    let f=k.float32/2
    var art,panels:Sculpture
    art.rescueDeck(root(),f)
    for piece in art.pieces:
      let id=string(piece.id)
      # Limit the sweep in chassis space, independent of camera and body roll.
      for vertex in piece.mesh.vertices:
        let v=piece.toWorld.apply(vertex).rawVec3
        rear=max(rear,-v[2])
        top=max(top,v[1])
      if "/tailboard" in id or "/tray" in id or
          ("/spur" in id and "/spurDrive" notin id):
        panels.pieces.add piece
    for side in RigSide:
      let pose=deckAt(side,f)
      let reach=length(pose.shutters[0].translationPart-pose.rack.translationPart)
      doAssert reach<1.5,"Tailgate root too far from hinge at " & $f & " on " & $side
      # Count half frames in transit relative to each moving tray.
      # A second copy of the same stroke with a delay must fail here.
      let seated=deckAt(side,114)
      for i,tip in pose.spurs:
        let stroke=length(tip.translationPart-pose.trays[i].translationPart)
        let full=length(seated.spurs[i].translationPart-seated.trays[i].translationPart)
        if stroke>0.0001 and stroke<full-0.0001:inc moving[side][i]
      for j in 0..<2*bed.count+gate.count:
        let part=if j<bed.count:"tray" & $j
                 elif j<2*bed.count:"spur" & $(j-bed.count)
                 else:"tailboard" & $(j-2*bed.count)
        let name="/deck" & $side & "/" & part
        let scan=panels.scanClearance(clearanceProfile(name,0.003))
        let c=scan.closest
        doAssert scan.issues.len==0,c.subject & " vs " & c.obstacle & " at " & $f
        minimum=min(minimum,c.bound)
  doAssert rear<6.2 and top<4.85,"Excessive roof sweep " & $rear & " aft, " & $top & " high"
  for side in RigSide:
    let spans=moving[side]
    doAssert min(spans)>0 and max(spans)>=4*min(spans), $spans
    echo "PASS ",side," outer blades in transit (half frames) ",spans
  echo "PASS roof sweep, ",rear," aft, ",top," high"
  echo "PASS shoulder blades, ladder, hose, fittings and seven-leaf gates, minimum bound ",1000*minimum," mm"

proc checkRig(path:string) =
  let take=machine.machine.readRigid(path).onSand()
  var minimum=Inf.float32
  var closest=""
  const angles=[aft,crane]
  var margins=[1'f32,1'f32]
  var pursuitMargin=1'f32
  for half in 0..2*(filmFrames-1):
    let t=Tick(half*1000)
    var art,external:Sculpture
    let f=int64(mechanismTick(t)).float32/2000
    let p=take.inSand(t)
    art.dress(p,f,rigFrame(t))
    # A wider shoulder sweep can leave the top of the frame during the
    # overtake even if the vehicle and the final standing pose both fit.
    var views:array[angles.len,CameraSample]
    for i,angle in angles:
      let shot=camera(p,f,half.float32/2,angle)
      views[i]=CameraSample(eye:shot.eye,aim:shot.aim,mm:shot.mm,gate:24,
        focus:length((shot.aim-shot.eye).rawVec3))
    # Pursuit deliberately leaves the feet behind on the final push.
    # Check the whole vehicle through the catch, then protect the visor.
    let angle=camera(p,f,half.float32/2,pursuit)
    let chase=CameraSample(eye:angle.eye,aim:angle.aim,mm:angle.mm,gate:24,
      focus:length((angle.aim-angle.eye).rawVec3))
    var samples=0
    for piece in art.pieces:
      let id=string(piece.id)
      if half mod 2==0 and (half<=420 or id.startsWith("/rescue/pilot/")):
        for v in piece.mesh.vertices:
          let mark=chase.screenMark(piece.toWorld.apply(v),7'f32/3)
          let margin=min(min(mark.x,1-mark.x),min(mark.y,1-mark.y))
          doAssert margin>0,id & " clipped in pursuit at " & $(half div 2)
          pursuitMargin=min(pursuitMargin,margin)
          inc samples
      if id.startsWith("/rescue/deck"):
        # Root rams are installed through the fixed chassis bearing.
        if "/hoist/" in id:continue
        for v in piece.mesh.vertices:
          let world=piece.toWorld.apply(v)
          doAssert world.rawVec3[1]>0,id & " below ground"
          for i,view in views:
            let mark=view.screenMark(world,7'f32/3)
            let margin=min(min(mark.x,1-mark.x),min(mark.y,1-mark.y))
            doAssert margin>0,id & " out of frame in " & $angles[i] & " at " & $(half.float32/2)
            margins[i]=min(margins[i],margin)
      external.pieces.add piece
    if half mod 2==0:doAssert samples>0
    for side in RigSide:
      let scan=external.scanClearance(clearanceProfile("/rescue/deck" & $side,0.003))
      let c=scan.closest
      if c.bound<minimum:
        minimum=c.bound
        closest=c.subject & " vs " & c.obstacle & " at frame " & $(half.float32/2)
      doAssert scan.issues.len==0,closest
  echo "PASS pursuit, full vehicle through frame 210 then helmet, minimum margin ",pursuitMargin
  echo "PASS minimum frame margins for aft and crane ",margins
  echo "PASS both racks against the vehicle, minimum bound ",1000*minimum," mm, ",closest

checkStack()
let path=getEnv("BREAKWATER_TAKE")
if path.len>0:checkRig(path)
else:echo "Set BREAKWATER_TAKE to check the deployed racks against the whole vehicle."
