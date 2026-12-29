import std/math
import sculpt/[tailoring,dynamics,contacts]
import ../../examples/outskirts/[principals,gestures,ensemble]

const shrug=Stance(shoulders:[shoulderPose(0.23,0.18),ShoulderPose()])
static:
  doAssert cuts[corinDace]==easedCut(patterns[shawl],travel=6,gusset=17,stay=6)
  doAssert cuts[corinDace]==withShoulderEase(patterns[shawl],6,17,6)
  doAssert not compiles(easedCut(CoatPattern(),6,17,6))
  doAssert not compiles(easedCut(patterns[tweed],0,15,9))
  doAssert not compiles(easedCut(patterns[shawl],6,33,6))
  doAssert not compiles(easedCut(patterns[uniform],10,15,1))
  doAssert not compiles(block:
    const bad=shoulderPose(0.7,0)
    discard bad)
for invalid in [NaN.float32,Inf.float32,-0.6'f32,1'f32]:
  var caught=false
  try: discard shoulderPose(0,invalid)
  except ValueError:caught=true
  doAssert caught
  caught=false
  try: discard withShoulderEase(patterns[uniform],8,16,invalid)
  except ValueError:caught=true
  doAssert caught

# The opposite shoulder and the neck stay still. The projected width
# shrinks but the distance from the clavicle pivot remains constant.
let delta=shrug.shoulderTravel(TorsoBuild.regular,false)
doAssert delta[0]>0 and delta[1]>0.03 and delta[2]>0.02
doAssert abs(length(delta+vec3(-0.139,0,0))-0.139)<1e-6
doAssert shrug.shoulderTravel(TorsoBuild.regular,true)==vec3(0,0,0)
doAssert shrug.shift==vec3(0,0,0)
doAssert Stance().bodyAccent(0.5,shrug).shoulders[0]==shoulderPose(0.115,0.09)
doAssert Stance().bodyAccent(0,shrug)==Stance()

func lifted(t:Tick):TorsoPose =
  TorsoPose(collar:identity[Local,Local](),stance:Stance().bodyAccent(
    ease(0,24000,int64(t).float32),shrug))
let rig=prepareDrape(uniform,TorsoBuild.regular,lifted,sleevePhysics=true)
let rest=rig.sampleDrape(Tick(0))
let up=rig.sampleDrape(Tick(24000))
let shoulder=6*drapeCols+drapeCols div 4
doAssert up.body[shoulder].y-rest.body[shoulder].y>0.029
doAssert up.garment[shoulder].y-rest.garment[shoulder].y>0.029
doAssert up.body[shoulder+drapeCols div 2]==rest.body[shoulder+drapeCols div 2]
doAssert up.body[0]==rest.body[0] and up.body[^1]==rest.body[^1]
doAssert up.sleevePoints[0][^1].y-rest.sleevePoints[0][^1].y>0.025
func still(t:Tick):TorsoPose=lifted(Tick(0))
let quiet=prepareDrape(uniform,TorsoBuild.regular,still,sleevePhysics=true).sampleDrape(Tick(24000))
doAssert up.sleevePoints[1]==quiet.sleevePoints[1]
echo "PASS clavicle arc, side isolation, shell, sleeve and pinned seam"

# Changing just the seam allowance should affect the moving coat,
# while the body and independent shirt solve remain identical.
proc fit(travel:float32):DrapeFrame =
  let cut=withShoulderEase(patterns[shawl],travel,17,6)
  prepareDrape(shawl,TorsoBuild.regular,lifted,pattern=cut).sampleDrape(Tick(24000))
let snug=fit(6)
let loose=fit(14)
doAssert snug.body==loose.body and snug.garment!=loose.garment
doAssert snug.shirtFront.len==221 and snug.shirtFront==loose.shirtFront
doAssert up.shirtFront.len==0
echo "PASS independent shirt, moving armhole and fixed body"

for who in Player:
  let take=rehearse(who)
  let opening=gestureStance(who,Tick(0))
  var peak,overlap,armTravel:float32
  var frame,hit:int
  var gap=Inf.float32
  var mid:DrapeFrame
  for n in 0..<gestureFrames:
    let at=Tick(n*2000)
    let d=take.sampleDrape(at)
    let stats=d.report.metrics
    let extension=stats.stretchByKind[structural]
    doAssert isFinite(extension) and stats.maxPinError<0.00001
    if who==edrinVale and n in [0,gestureFrames-1]:doAssert extension<0.063
    if extension>peak:
      peak=extension
      frame=n
    overlap=max(overlap,stats.maxPenetration)
    doAssert d.shirtFront.len==(if who==avenSolt:0 else:221)
    for q in d.shirtFront:doAssert isFinite(q)
    if n==30:mid=d
    if who==avenSolt:
      let view=gestureShot(who,at,d)
      let dist=view.art.surfaceGap("/right/flesh","/coat").toFloat32
      if dist<gap:
        gap=dist
        hit=n
    for q in d.sleevePoints[0]: doAssert isFinite(q)
    let now=gestureStance(who,at)
    armTravel=max(armTravel,length(now.shoulderTravel(builds[who],false)))
  echo who," peak structural strain ",peak," at ",frame," support overlap ",overlap*1000," mm"
  if who==avenSolt:
    echo "Open hand gap ",gap*1000," mm at ",hit
    doAssert gap>0.005
  # Regression limits for these three takes. Check every link, including
  # the compressed inner cap that used to collapse on the quick turn.
  const ceiling:array[Player,float32]=[0.085'f32,0.14,0.09]
  doAssert peak<ceiling[who] and overlap<0.00001
  doAssert armTravel>0.01
  doAssert opening==gestureStance(who,Tick((gestureFrames-1)*2000))
  let replay=take.sampleDrape(Tick(60000))
  doAssert mid.body==replay.body and mid.garment==replay.garment
  doAssert mid.shirtFront==replay.shirtFront
  doAssert mid.sleevePoints==replay.sleevePoints
echo "PASS turn, shrug, signal, hand clearance and rewind"
