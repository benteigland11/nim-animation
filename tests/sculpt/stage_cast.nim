import std/strutils
import sculpt/[stagecast,garment_algebra,clearance]
import ../../examples/office/morning
import ../../examples/outskirts/[principals,passage,collection]

let s=morning(walking=false)
let at=Tick(int64(s.beatAt("lift"))+57500)
let preset=take(96,1,1,height=40).finalRender
let skin=edrinVale.handSkin
let coat=preset.bindStageCast(castList[edrinVale],graphiteSuit,skin,spectacles=true)
let training=preset.bindStageCast(castList[edrinVale],driFitRunnerKit(),skin)
let tank=preset.bindStageCast(castList[edrinVale],gymMuscleTank(),skin)
proc inspect(c:StageCast,custom:bool,openCut=false):Vec3 =
  let rig=s.rehearseStage(Vale,c,at,Tick(3701),still=true)
  let planned=s.stageAt(Vale,at)
  doAssert rig.human.skeleton!=nil
  doAssert rig.human.skeleton.motorFrame(Tick(0)).force==planned.forces
  doAssert planned.forces[0][1]<0
  let baked=rig.human.sampleHuman(Tick(0))
  for i in 0..1:
    let world=apply(baked.beat.placement,Point[Local](baked.hands.wrist[i])).rawVec3
    doAssert length(world-planned.wrists[i])<0.00002
  var art:Sculpture
  art.playStage("actor",rig,at)
  # Verify the actual dressed hands clear the desktop during the lift.
  var desk:Sculpture
  desk.put(root(),"desk",blockMesh(vec3(1.56,0.06,0.84)),skin,moveBy(-0.57,0.741,0.48))
  let top=clearanceHull(desk.pieces[0])
  var checked:set[range[0..1]]
  var face,skin,glasses,bareArm,bareLeg:bool
  for piece in art.pieces:
    let name=string(piece.id)
    if name.endsWith("/face"):face=true
    if name.endsWith("/anatomicalSkin"):skin=true
    if name.endsWith("/bareArm0"):bareArm=true
    if name.endsWith("/bareLeg0"):bareLeg=true
    if name.endsWith("/cast/bridge"):glasses=true
    for i in 0..1:
      if "/palm" & $i & "/" in name:
        doAssert clearanceBound(top,clearanceHull(piece))>0
        checked.incl i
  let palms=checked.card==2
  echo art.pieces.len," pieces, face ",face," hand ",palms," anatomical skin ",skin," spectacles ",glasses
  doAssert face and palms and skin==openCut and glasses!=custom
  if custom:
    if openCut:doAssert not bareArm
    else:doAssert bareArm and bareLeg
  rig.human.sampleHuman(Tick(0)).hands.wrist[0]
let reference=inspect(coat,false)
doAssert reference==inspect(training,true)
doAssert reference==inspect(tank,true,true)
echo "PASS same wrist across rack outfit and procedural cloth"
