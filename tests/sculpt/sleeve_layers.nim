import std/[os,strutils]
import sculpt/[wardroberack,recovery,contacts]
import ../../examples/outskirts/[collection,passage,principals,arm_pass,steady,regain]

const
  crew=restyle oliveField:
    shirt shirts[ShirtId.ivory]
    front CoatFront.unbuttoned
  stiff=restyle crew:
    fabric suiting(vec3(0.165,0.182,0.086),SuitWeave.twill,weight=1.5,stretch=0.32,grip=1.65)
  henley=restyle crew:
    shirt shirts[ShirtId.rust]
static:
  doAssert not compiles(block:
    const bad=shirtSleeve(ease=1)
    discard bad)
  doAssert not compiles(block:
    const bad=shirtSleeve(gap=0)
    discard bad)
  doAssert not compiles(block:
    const bad=shirtSleeve(cuff=NaN.float32)
    discard bad)

let key=getEnv("SLEEVE_LOOK")
let who=parseEnum[Player](getEnv("SLEEVE_ACTOR","edrinVale"))
let free=steadyBody(who,armPass(who,walkingIntent(manners[who])),frameCount=durationFrames)
let prefix="/" & $who & "/tailoring/"
echo "look,actor,frame,side,pairs,touching,min_excess_mm,peak_slide_mm_s,arm_gap_mm,cuff_gap_mm,cap_turn_deg"
var reference:array[3,DrapeFrame]
for name in (if key.len>0: @[key] else: @["crew","stiff","henley"]):
  let look=case name
    of "crew":crew
    of "stiff":stiff
    of "henley":henley
    else:fromRack(name)
  let rig=free.dressed(look)
  var held:DrapeFrame
  for n in 52..79:
    let index=[52,63,79].find(n)
    if index<0 and key.len==0:continue
    let tick=Tick(n*2000)
    let f=rig.sampleDrape(tick)
    if n==63:held=f
    if name=="crew":reference[index]=f
    var art:Sculpture
    art.addWalker(who,tick,rig)
    for i in 0..1:
      let side= $(2*i-1)
      let a=prefix & "sleeve" & side
      let b=prefix & "shirtArm" & side
      let c=prefix & "shirtCuff" & side
      let contact=f.sleeveLayers[i]
      let gap=art.surfaceGap(a,b).toFloat32
      let cuff=art.surfaceGap(a,c).toFloat32
      var peak:float32
      for piece in art.pieces:
        if piece.id.string==a:
          for angle in piece.mesh.capTurns:peak=max(peak,angle)
      echo name,",",who,",",n,",",side,",",contact.samples,",",contact.touching,",",
        contact.minGap*1000,",",contact.maxSlide*1000,",",gap*1000,",",cuff*1000,",",peak
      doAssert f.shirtArms[i].len==contact.samples and contact.samples==f.sleevePoints[i].len
      doAssert contact.touching>0 and contact.touching<contact.samples
      doAssert contact.minGap > -0.000002 and contact.maxSlide>0
      doAssert gap>0 and cuff>0 and peak<40
      if name in ["stiff","henley"]:
        # Cloth on one side of the interface must move fabric on the other.
        let base=reference[index]
        let inner=name=="stiff"
        let x=if inner:f.shirtArms[i] else:f.sleevePoints[i]
        let y=if inner:base.shirtArms[i] else:base.sleevePoints[i]
        var delta=0'f32
        for j in 0..<x.len:delta=max(delta,length(x[j]-y[j]))
        doAssert delta>0.00001
  let replay=rig.sampleDrape(Tick(63*2000))
  doAssert held.shirtArms==replay.shirtArms and held.sleevePoints==replay.sleevePoints
