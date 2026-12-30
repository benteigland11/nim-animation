import std/[math,tables]
import sculpt/[anatomyview,dynamics]
import ../../examples/outskirts/actor_plan

static:
  doAssert trainingRig.routes.len==2 and humanFrame.routes.len==14
  doAssert trainingRig.routes[0].via[0]==18*40+1
  doAssert trainingRig.routes[1].via[0]==18*40+39
  doAssert not compiles(block:
    const bad=humanAnatomy:
      anchor repeated, pubic, 1, 18
      anchor repeated, pubic, 2, 18)
  doAssert not compiles(block:
    const bad=humanAnatomy:
      pair rectus, missing, chest, curl, 22, 0.25)
  doAssert not compiles(block:
    const bad=jointRange(25,10))
  doAssert not compiles(block:
    const bad=attach(iliac,1,4))
  doAssert not compiles(block:
    const bad=trouserPattern(1))
  doAssert not compiles(block:
    const flare=trouserLine(450,400))
  doAssert not compiles(block:
    const long=trouserLine(380,450,breakMm=45))
  doAssert not compiles(block:
    const empty=trouserPattern(line=TrouserLine()))
  doAssert straightLeg==trouserLine(406,466,4,6)
  doAssert not compiles(block:
    const high=trouserLine(400,460,pressMm=9))
  var plain=AnatomyPlan(limits:trainingRig.limits,fat:trainingRig.fat,stiffness:1900,damping:32)
  plain.routePair("rectus",attach(pubic,1,18),attach(ribMargin,2,12),curl,24,0.25)
  doAssert plain.finishPlan==trainingRig

const
  grade=fittedTorso(TorsoBuild.regular,364,252,306,246,308,294,751,346).fitHips(238,596)
  style=walkStyle(0.54,0,0.2,0.03,grade=grade)
  stop=Tick(48000)

func pose(t:Tick):TorsoPose =
  let u=ease(0,7200,float32(int64(t)))
  result=TorsoPose(collar:moveBy(0,1.65,0.065*u),breath:0.5,brace:u,
    stance:Stance(turn:0.12*u,incline:0.13*u,arms:[ArmPose(swing:0.4*u),ArmPose()]))
func stanceAt(t:Tick):WalkBeat =
  style.plantedBeat([vec3(-0.13,0,0),vec3(0.13,0,0)],pose(t).stance)
func gaitAt(t:Tick):WalkPose=stanceAt(t).gait

let active=bakeBody(TorsoBuild.regular,grade,pose,stop)
let passive=bakeBody(TorsoBuild.regular,grade,pose,stop,drive=0)
let trainee=bakeBody(TorsoBuild.regular,grade,pose,stop,plan=trainingRig)
doAssert trainee.bodyPlan==trainingRig and trainee.bodySample(stop).routes.len==2
doAssert trainee.bodyLayer(stop)!=active.bodyLayer(stop)
let legs=legPerformance(gaitAt,Tick(-14400),stop)
let limited=trainingRig.articulate(TorsoPose(stance:Stance(turn:2,incline:2)))
doAssert limited.stance.turn==trainingRig.limits[spinalTwist].high
doAssert limited.stance.incline==trainingRig.limits[lumbarFlex].high
block:
  var invalid=gaitAt(Tick(0))
  invalid.legs[0].ankle=invalid.legs[0].hip
  var rejected=false
  try:trainingRig.requireLegLimits(invalid)
  except ValueError:rejected=true
  doAssert rejected
var maxLag,maxMotion,maxTravel:float32
for j in 0..120:
  let t=Tick(j*bodyStep)
  let a=active.bodySample(t)
  let b=passive.bodySample(t)
  doAssert a.skeleton==b.skeleton
  doAssert a.volume.minRatio>0.7 and a.volume.maxRatio<1.3 and abs(a.volume.totalRatio-1)<0.02
  maxLag=max(maxLag,a.lagMm)
  for i,r in a.routes:
    let original=b.routes[i].state
    doAssert abs((r.state.radius^2*r.state.length)/(original.radius^2*original.length)-1)<1e-5
    doAssert r.state.tension>=0 and b.routes[i].excitation==0
    maxTravel=max(maxTravel,abs(r.state.radius-original.radius))
  for i,q in a.layers[adipose]:
    maxMotion=max(maxMotion,length((q-b.layers[adipose][i]).rawVec3))
doAssert maxLag>0.2 and active.bodySample(stop).lagMm<0.01
doAssert maxMotion>0.0001 and maxTravel>0.0001
echo "PASS active vs passive skin ",1000*maxMotion," mm, lag ",maxLag," mm"

for t in [Tick(0),Tick(7200),stop]:
  let mesh=active.bodySurface(legs,t,stanceAt(t))
  mesh.validate()
  var edges=initCountTable[(int32,int32)]()
  for face in mesh.triangles:
    for j,k in face:edges.inc((k,face[(j+1) mod 3]))
  for e,n in edges:
    doAssert n==1 and edges[(e[1],e[0])]==1
  doAssert mesh.vertices.len-edges.len div 2+mesh.triangles.len==2
echo "PASS welded neck, arms, waist and legs"

let frozen=active.bodyLayer(Tick(7525))
let coupled=prepareDrape(tweed,TorsoBuild.regular,pose,grade=grade,actor=active)
let rigid=prepareDrape(tweed,TorsoBuild.regular,pose,grade=grade,actor=active,feedback=false)
let knit=prepareDrape(pullover,TorsoBuild.regular,pose,grade=grade,actor=active)
let t=Tick(7200)
let a=coupled.sampleDrape(t)
let b=rigid.sampleDrape(t)
let c=knit.sampleDrape(t)
doAssert active.loadedVolume(a).minRatio>0
doAssert abs(active.loadedVolume(b).totalRatio-active.bodySample(t).volume.totalRatio)<1e-5
doAssert b.body[0..<frozen.len]==active.bodyLayer(t)
doAssert a.body!=b.body and a.garment!=b.garment and a.garment!=c.garment
doAssert frozen==active.bodyLayer(Tick(7525))
doAssert a.body[waistRow*drapeCols]==b.body[waistRow*drapeCols]
var response:float32
for i,v in a.reactions:
  response=max(response,length(v))
  doAssert length(b.reactions[i])==0
doAssert response>1e-6 and response<0.025
discard coupled.sampleDrape(Tick(0))
doAssert coupled.sampleDrape(t).body==a.body
echo "PASS wardrobe independence, feedback ",1000*response," mm and replay"

# Isolate the sign of the contact response without gravity or base motion.
proc checkReaction() =
  var system:System
  let clothMesh=patch(2,2,proc(u,v:float32):Point[Local]=localPoint(u,0,-v))
  let cloth=system.fabric(clothMesh)
  func support(t:Tick):seq[Point[Local]]=clothMesh.vertices
  system.drapeOver(cloth,support,clothMesh.vertices,clearance=metres(0.006))
  let pad=system.responseNode(0.3,1200,20)
  system.yieldRegion(cloth,pad,[1'f32,1,1,1,1,1,1,1,1])
  let sim=system.simulate(settings(gravity=localOffset(0,0,0)))
  let f=sim.sample(Tick(200))
  let y=f.position(cloth.node(4)).y
  let z=f.position(pad).y
  doAssert y>0 and z<0 and y-z>=0.00599
  echo "PASS opposing contact displacement ",y," ",z," m"

checkReaction()
let loose=sewTrousers(active,legs,stanceAt,stop,trouserPattern(20))
let slim=sewTrousers(active,legs,stanceAt,stop,trouserPattern(9))
let body=lowerBody(stanceAt(t),active.freeTorso(t),legs.sampleLegs(t))
let outer=loose.dressedLegs(body,t)
let other=slim.dressedLegs(body,t)
let restCloth=loose.dressedLegs(body,Tick(0))
doAssert outer.vertices!=other.vertices and outer.triangles==body.surface.triangles
doAssert restCloth.vertices!=outer.vertices
doAssert loose.dressedLegs(body,Tick(7600)).vertices!=outer.vertices
doAssert loose.dressedLegs(body,t).vertices==outer.vertices
echo "PASS two trouser patterns on one body and identical replay"

# Compare finished leg openings while holding the body and upper ease fixed.
const narrow=trouserPattern(9,line=trouserLine(340,410,pressMm=0,breakMm=0))
let tapered=sewTrousers(active,legs,stanceAt,stop,narrow)
let fitted=tapered.dressedLegs(body,t)
for left in [false,true]:
  let regular=other.trouserTape(left)
  let smaller=fitted.trouserTape(left)
  echo "Finished circumference mm ",regular," tapered ",smaller
  doAssert regular.cuffMm>smaller.cuffMm+25
  doAssert regular.kneeMm>smaller.kneeMm
let jacket=prepareDrape(shawl,TorsoBuild.regular,pose,grade=grade,actor=active,
  under=slim.waistbandTrack)
let coat=jacket.sampleDrape(t)
let overhang=coat.hemOverhang(other)
# The hem hangs about 14 cm below the fullest part of the seat, where the leg has
# tapered away. Overhang alone cannot tell a plumb hang from a flared skirt, so
# compare the hem with the seat it falls from.
var hem,seat=vec3(0,0,Inf.float32)
for i in drapeRows*coat.garmentColumns..<coat.garment.len:
  if coat.garment[i].z<hem[2]:hem=coat.garment[i].rawVec3
for v in other.vertices:
  if v.y>hem[1] and v.z<seat[2]:seat=v.rawVec3
let kick=1000*(seat[2]-hem[2])
echo "Shawl rear overhang ",overhang," mm, hem past the seat ",kick," mm"
doAssert seat[1]-hem[1]>0.08
doAssert overhang > -5 and kick in -25'f32..20'f32
doAssert active.bodyLayer(Tick(7525))==frozen
