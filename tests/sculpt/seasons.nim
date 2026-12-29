import std/[os,strutils]
import sculpt/[wardroberack,recovery,contacts]
import ../../examples/outskirts/[collection,passage,principals,arm_pass,steady,regain]

const summer=restyle bretonKnit:
  upper jersey
  sleeves SleeveLength.short
  legs LegLength.midThigh

static:
  doAssert summer==fromRack("jersey/sand/walnut@short/midThigh")
  const layered=fromRack("field/indigo/suede/pine+rust/buttoned@full/full/beanie")
  doAssert layered.headwear==Headwear.beanie and layered.innerShirt==shirts[ShirtId.rust]
  doAssert fromRack("jersey/sand/trainers").shoeStyle==ShoeStyle.trainer
  doAssert fromRack("breton@full/full")==bretonKnit
  for sleeve in SleeveLength:
    for hem in LegLength:
      let change=summer.changePieces(sleeves=sleeve,legs=hem).changePieces(fit=choreFit)
      doAssert change.onActor(edrinVale).garment.pattern.sleeveLength==sleeve
      doAssert change.legPattern.legLength==hem
  doAssert not compiles(block:
    const bad=restyle oliveField:
      sleeves SleeveLength.short
    discard bad)
  doAssert not compiles(block:
    discard restyle summer:
      legs SleeveLength.short)

let who=parseEnum[Player](getEnv("SEASON_ACTOR","edrinVale"))
let free=steadyBody(who,armPass(who,walkingIntent(manners[who])),frameCount=durationFrames)
let prefix="/" & $who & "/"
echo "actor,sleeve,leg,frame,side,sleeve_nodes,leg_nodes,arm_gap_mm,leg_gap_mm,wrist_gap_mm,hand_trouser_gap_mm"
let cap=castList[who].watchCap()
cap.crown.validate()
cap.band.validate()
let filter=getEnv("HEM")
doAssert filter in ["","midThigh","bermuda","cropped"]
for key in ["jersey/sand/trainers/clay@short/midThigh","breton/indigo/trainers@elbow/bermuda",
            "varsity/bark/walnut@threeQuarter/cropped"]:
  if filter!="" and not key.endsWith(filter):continue
  let look=fromRack(key)
  let rig=free.dressed(look)
  var held:DrapeFrame
  for n in 52..79:
    if n notin [52,63,79] and getEnv("SCAN")=="":continue
    let tick=Tick(n*2000)
    let frame=rig.sampleDrape(tick)
    doAssert frame.sleeveLength==look.onActor(who).garment.pattern.sleeveLength
    doAssert rig.pants.legLength==look.legPattern.legLength
    if n==63:
      held=frame
      let body=lowerBody(rig.beatAt(tick),frame,rig.tissue.sampleLegs(tick))
      let shell=rig.pants.dressedLegs(body,tick)
      doAssert shell.triangles.len<body.surface.triangles.len
      let tape=shell.trouserTape(cut=rig.pants.legLength)
      doAssert tape.cuffMm>0 and (tape.kneeMm>0)==(rig.pants.legLength==LegLength.cropped)
    var art:Sculpture
    art.addWalker(who,tick,rig)
    for i in 0..1:
      let a=art.surfaceGap(prefix & "tailoring/sleeve" & $(2*i-1),prefix & "bareArm" & $i).toFloat32
      let b=art.surfaceGap(prefix & "trouser" & $i,prefix & "bareLeg" & $i).toFloat32
      let hand=prefix & "hand" & $i & "/flesh"
      let c=art.surfaceGap(prefix & "bareArm" & $i,hand).toFloat32
      let d=art.surfaceGap(prefix & "trouser" & $i,hand).toFloat32
      echo who,",",frame.sleeveLength,",",rig.pants.legLength,",",n,",",i,",",
        frame.sleevePoints[i].len,",",rig.pants.legParticles,",",a*1000,",",b*1000,",",c*1000,",",d*1000
      doAssert a>0 and b>0 and c<0.0001 and d>0
      doAssert frame.sleevePoints[i].len<1080 and rig.pants.legParticles<941
  doAssert held.sleevePoints==rig.sampleDrape(Tick(63*2000)).sleevePoints
