## Root stability, direction, contact and replay for the film cast's grooms.
import std/math
import sculpt/[casting,embodiment]
import ../../examples/outskirts/[adult,mira,nell,tovin,principals]

const loose = groom:
  cut shoulderLength
  part left
  texture looseWaves
  layers 0.64
  highlights chestnut
  motion natural
  seed 919

const woven = groom:
  cut braid
  frizz 0.4
  clumping 0.83
  crossings 11

const clipped = groom:
  taper(guardMm=2, crownMm=32, frontMm=48, fade=0.52, flow=brushedForward, templeGrey=0.88)
  texture tightCoils
  seed 119

static:
  const swept = groom:
    cut shoulderLength
    sweepBack 0.94
  doAssert compiles(hairPlan(chinBob,lengthMm=168,sweepBack=0.84))
  doAssert not compiles(block:
    const bad=hairPlan(chinBob,lengthMm=130))
  doAssert swept==hairPlan(shoulderLength,sweepBack=0.94)
  doAssert not compiles(block:
    const bad=hairPlan(shoulderLength,sweepBack=1.1))
  doAssert not compiles(block:
    const bad=hairPlan(braid,sweepBack=0.4))
  doAssert clipped==hairPlan(taperCut,tightCoils,seed=119,profile=barberProfile(
    guardMm=2,crownMm=32,frontMm=48,fade=0.52,flow=brushedForward,templeGrey=0.88))
  doAssert not compiles(block:
    const bad = groom:
      taper(guardMm=5, crownMm=2))
  doAssert not compiles(block:
    const bad = groom:
      taper(guardMm=2)
      cut braid)
  doAssert not compiles(block:
    const bad = groom:
      taper(fade=1.4))
  doAssert compiles(newFace(faceDesign(haircut=clipped)))
  doAssert woven==hairPlan(braid,frizz=0.4,clumping=0.83,crossings=11)
  doAssert hairPlan(braid).crossings==13
  doAssert not compiles(block:
    const bad = groom:
      cut braid
      crossings 25)
  doAssert not compiles(block:
    const bad = groom:
      cut chinBob
      frizz -0.1)
  doAssert loose==hairPlan(shoulderLength,looseWaves,part=HairPart.left,layers=0.64,
    highlights=HairLight.chestnut,seed=919)
  doAssert compiles(newFace(faceDesign(haircut=loose),femaleAdult))
  doAssert not compiles(block:
    const bad = groom:
      cut pixie
      cut highBun)
  doAssert not compiles(block:
    const bad = groom:
      cut chinBob
      fringe 1.01)
  doAssert not compiles(block:
    const bad = groom:
      cut chinBob
      unknown 1)
  doAssert not compiles(newFace(faceDesign(haircut=HairPlan(cut:braid,density:2))))

template rejected(op:untyped) =
  block:
    var caught=false
    try:discard op
    except ValueError:caught=true
    doAssert caught
rejected hairPlan(braid,fringe=1)
rejected hairPlan(ponytail,crossings=8)
rejected hairPlan(braid,crossings=0)
rejected hairPlan(waistLength,clumping=NaN)
rejected plaitSection(0,NaN)
rejected hairPlan(highBun,layers=NaN)
rejected hairPlan(roundedCrop,density=0)
rejected hairLoad(wind=vec3(NaN,0,0))
rejected barberProfile(whorl=NaN)
rejected barberProfile(templeGrey=1.001)
rejected hairPlan(braid,profile=barberProfile())
echo "PASS typed groom, invalid parameters and duplicate clauses"

for step in 0..<24:
  let t=step.float32
  let side=if step mod 2==0: -1'f32 else:1'f32
  var outer,inner,idle:Vec3
  for hank in 0..2:
    let x=plaitSection(hank,t)[0]
    let p=plaitSection(hank,t+0.5)
    if x==side:outer=p
    elif x==0:inner=p
    else:idle=p
    if step>0:
      let l=plaitSection(hank,t)-plaitSection(hank,t-0.001)
      let r=plaitSection(hank,t+0.001)-plaitSection(hank,t)
      doAssert length(l-r)<0.000015
  doAssert abs(inner[0]-outer[0])<1e-6 and outer[2]<0 and inner[2]>0
  doAssert idle[0]*side < -1 and abs(idle[2])<1e-6
echo "PASS alternating braid crossings and smooth centre lines"

proc hair(actor:CastFace,load=HairLoad()):Mesh =
  var art:Sculpture
  art.stillFaces=true
  art.addCastHead(root(),actor,expression(),worldPoint(0,0,1),hairLoad=load)
  for part in art.pieces:
    if part.id.string=="/hair":return part.mesh
  raise newException(ValueError,"Missing groom")

func point(m:Mesh,k:int):Vec3 =
  let p=m.curveVertices[k]
  vec3(p[0],p[1],p[2])

let rest=miraSen.role.perform(expression())
# Measure the back where the combed arc releases into the hanging length.
# A part extending to the nape leaves a bare band between the two sides.
for cut in [chinBob,shoulderLength,waistLength]:
  let plan=hairPlan(cut,seed=731,fringe=0.93)
  let fibres=dressHair(rest,plan,4800).strands
  var centre=0
  for span in fibres.curveMotion:
    let p=fibres.point(span.a)
    if p[2] < -0.075 and abs(p[0])<0.007:inc centre
  echo cut," locks at rear centre ",centre
  doAssert centre>=24
block:
  # Same part and strand count. The leading bank should clear the face,
  # and the rear bank should keep its coverage when the temples move.
  let ordinary=dressHair(rest,hairPlan(shoulderLength,looseWaves,seed=902),1800).strands
  let swept=dressHair(rest,hairPlan(shoulderLength,looseWaves,seed=902,sweepBack=1),1800).strands
  doAssert ordinary.curveMotion==swept.curveMotion
  var behind,forward:int
  for span in ordinary.curveMotion:
    let start=ordinary.point(span.a)
    let finish=swept.point(span.a)
    if span.b-span.a<=14: # Fine wisps have an independent growth direction.
      doAssert start==finish
      continue
    if start[2]>0.032:
      inc forward
      if finish[2]<start[2]-0.03:inc behind
    if start[2] < -0.095:doAssert length(start-finish)<1e-5
  echo "Swept temple guides ",behind," / ",forward
  doAssert forward>40 and behind*10>forward*9
block curtainPart:
  const plan=groom:
    taper(guardMm=17,crownMm=89,frontMm=104,fade=0.05,flow=curtains,whorl=0.18)
    part center
    texture looseWaves
    seed 902
  var control=plan
  control.profile.flow=parted
  let fall=dressHair(rest,plan,1800).strands
  let back=dressHair(rest,control,1800).strands
  fall.validate()
  doAssert fall.curveMotion==back.curveMotion
  var forward,side:int
  for span in fall.curveMotion:
    let root=fall.point(span.a-1) # Tapers pin the first segment.
    doAssert root==back.point(span.a-1)
    if root[2]>0.025 and span.b-span.a>12:
      let tip=fall.point(span.b)
      if tip[2]>back.point(span.b)[2]:inc forward
      if tip[0]*root[0]>0:inc side
  echo "Curtain tips forward and on their own side ",forward," / ",side
  doAssert forward>80 and side>80
let original=miraSen.hair()
for cut in succ(classicCut)..high(HairCut):
  let plan=hairPlan(cut,if cut==roundedCrop:tightCoils else:looseWaves,
                    fringe=if cut==chinBob:0.88'f32 else:0'f32)
  let a=dressHair(rest,plan,450)
  let b=dressHair(rest,plan,450)
  doAssert a.strands.curveVertices==b.strands.curveVertices
  doAssert a.strands.curveSegments==b.strands.curveSegments
  doAssert a.base.vertices==b.base.vertices
  a.strands.validate()
  a.base.validate()
  var roots=0
  for k,v in a.strands.varying:
    if v[1]==0:inc roots
    doAssert isFinite(a.strands.point(k)) and a.strands.curveVertices[k][3]>0
  doAssert roots>=450
for actor in [miraSen,nellArvo]:
  let fresh=actor.withHair(loose,640)
  doAssert fresh.role==actor.role and fresh.hair()!=actor.hair()
  doAssert fresh.hair().curveVertices==actor.withHair(loose,640).hair().curveVertices
doAssert original==miraSen.hair()
let fresh=newFace(faceDesign(haircut=hairPlan(pixie,density=0.2)),femaleAdult)
doAssert fresh.hair().curveSegments.len>1000
echo "PASS all cuts, deterministic binding, two wearers, newFace and immutable restyle"

let packed=dressHair(rest,loose,820).strands
for changed in [hairPlan(shoulderLength,looseWaves,part=HairPart.left,layers=0.64,
                         highlights=HairLight.chestnut,seed=919,frizz=0),
                hairPlan(shoulderLength,looseWaves,part=HairPart.left,layers=0.64,
                         highlights=HairLight.chestnut,seed=919,clumping=0)]:
  let groomed=dressHair(rest,changed,820).strands
  doAssert groomed.curveSegments==packed.curveSegments and groomed.varying==packed.varying
  doAssert groomed.curveVertices!=packed.curveVertices
  for k,v in packed.varying:
    if v[1]==0:doAssert groomed.point(k)==packed.point(k)
let hairline=rest.fineHairline(loose,120)
doAssert hairline.curveVertices==rest.fineHairline(loose,120).curveVertices
var receded=loose
receded.recession=0.21
doAssert hairline.curveVertices!=rest.fineHairline(receded,120).curveVertices
echo "PASS guide edits retain roots and pigment, fine growth follows recession"
block:
  # An upward breath lifts only the fringe and never stretches a hair.
  let cut=hairPlan(chinBob,fringe=0.9)
  let bob=rest.dressHair(cut,2400).strands
  let up=bob.swayedHair(cut,root(),hairLoad().liftFringe(1.1,0.3))
  var lifted:int
  var worst,stray:float32
  for i,n in bob.curveSegments:
    let k=n.int
    worst=max(worst,abs(length(up.point(k+1)-up.point(k))-length(bob.point(k+1)-bob.point(k))))
    if i<bob.curveSegments.high and bob.curveSegments[i+1].int==k+1:continue
    let gain=up.point(k+1)-bob.point(k+1)
    if gain[1]>0.008 and gain[2]>0.004:inc lifted
  for span in bob.curveMotion:stray=max(stray,length(up.point(span.b)-bob.point(span.b)))
  doAssert lifted>150 and stray<1e-5 and worst<1e-5
  doAssert bob.swayedHair(cut,root(),hairLoad().liftFringe(0,0.3))==bob
echo "PASS a breath lifts the fringe alone"
let steady=hairLoad(vec3(3.1,0,0))
let moving=packed.swayedHair(loose,root(),steady)
doAssert packed.swayedHair(loose,root())==packed
doAssert packed.swayedHair(hairPlan(shoulderLength,motion=HairMotion.fixed),root(),steady)==packed
var peak,error,shift:float32
for k,p in packed.curveVertices:
  let delta=moving.point(k)-packed.point(k)
  if packed.varying[k][1]==0:doAssert length(delta)==0
  doAssert p[3]==moving.curveVertices[k][3]
  peak=max(peak,length(delta))
  shift+=delta[0]
for n in packed.curveSegments:
  let k=int(n)
  let a=length(packed.point(k+1)-packed.point(k))
  let b=length(moving.point(k+1)-moving.point(k))
  error=max(error,abs(b-a))
doAssert shift>0 and peak>0.02 and error<1e-6
doAssert moving.varying==packed.varying and moving.curveSegments==packed.curveSegments
echo "PASS fixed roots and strand lengths. Peak wind travel (mm) ",1000*peak," error (um) ",error*1e6

proc head(t:Tick):Mount =
  let turn=0.56*ease(0.1,0.37,int64(t).float32/48000)
  root().child("head",yaw(radians(turn)))
proc wind(t:Tick):Vec3=vec3(2,0,-1)
let lag=hairResponse(Tick(18900),head)
let early=packed.swayedHair(loose,head(Tick(18900)),lag)
let after=packed.swayedHair(loose,head(Tick(76000)),hairResponse(Tick(76000),head))
discard hairResponse(Tick(41111),head,wind)
let replay=packed.swayedHair(loose,head(Tick(18900)),hairResponse(Tick(18900),head))
doAssert early.curveVertices==replay.curveVertices and early.curveVertices!=packed.curveVertices
doAssert after.curveVertices==packed.curveVertices
echo "PASS inertia, rest recovery and nonchronological sampling"

proc stationary(t:Tick):Mount=root()
block movingField:
  # A translating head must see the air at every historical location.
  proc travelling(t:Tick):Mount =
    root().child("moving",moveBy(t.int64.float32/48000,1.6,0))
  proc gust(t:Tick,p:Point[World]):Vec3 =
    doAssert abs(p.rawVec3[0]-t.int64.float32/48000)<1e-6
    vec3(2+p.rawVec3[0],0,-1)
  proc equivalent(t:Tick):Vec3 = vec3(2+t.int64.float32/48000,0,-1)
  let t=Tick(28000)
  let a=packed.swayedHair(loose,travelling(t),hairResponse(t,travelling,field=gust))
  let b=packed.swayedHair(loose,travelling(t),hairResponse(t,travelling,equivalent))
  doAssert a.curveVertices==b.curveVertices and a.curveVertices!=packed.curveVertices
  try:
    discard hairResponse(t,travelling,wind,field=gust)
    doAssert false
  except ValueError:discard
proc onset(t:Tick):Vec3=
  if int64(t)>=0:vec3(3.1,0,0) else:vec3(0,0,0)
let transient=hairResponse(Tick(6000),stationary,onset)
let flowing=packed.swayedHair(loose,root(),transient)
var near,nearSteady,tip,tipSteady:float32
for span in packed.curveMotion:
  let anchorY=packed.point(span.a)[1]
  for k in span.a+1..span.b:
    let drop=anchorY-packed.point(k)[1]
    let dx=packed.point(k)[0]-packed.point(k-1)[0]
    let gust=flowing.point(k)[0]-flowing.point(k-1)[0]-dx
    let held=moving.point(k)[0]-moving.point(k-1)[0]-dx
    if drop in 0.07'f32..0.10'f32:
      near+=gust
      nearSteady+=held
    if drop>0.19:
      tip+=gust
      tipSteady+=held
doAssert tip>0 and near>0 and tipSteady>0 and nearSteady>0
doAssert tip/tipSteady < near/nearSteady
echo "PASS delayed response to gust, near and end fractions ",near/nearSteady," ",tip/tipSteady

let body=Reaction().directBody(expression(),moveBy(0,0.106,0),vec3(0,-0.106,0.07))
let jacket=body.shoulderGuard()
doAssert jacket(vec3(0.09,-0.17,0.03))>0 and jacket(vec3(0.09,-0.35,-0.02))<0
let contacted=packed.swayedHair(loose,root(),hairLoad(contact=jacket))
var penetrations,corrected:int
var worst=0'f32
for k in 0..<packed.curveVertices.len:
  let d=jacket(packed.point(k))
  let adjusted=jacket(contacted.point(k))
  if d<0:inc penetrations
  if d<0 and adjusted>=0:inc corrected
  worst=min(worst,adjusted)
echo "Shoulder contact ",corrected,"/",penetrations," worst (mm) ",1000*worst
doAssert penetrations>0 and corrected==penetrations and worst >= -0.0001
for n in packed.curveSegments:
  let k=int(n)
  let a=length(packed.point(k+1)-packed.point(k))
  let b=length(contacted.point(k+1)-contacted.point(k))
  doAssert abs(a-b)<1e-6

for plan in [hairPlan(braid,crossings=5),woven,hairPlan(braid,crossings=24),
             hairPlan(highBun,flyaways=0.38),hairPlan(ponytail,looseWaves)]:
  let groomed=dressHair(rest,plan,320).strands
  let displaced=groomed.swayedHair(plan,root(),steady)
  doAssert groomed.curveMotion.len>0 and displaced.curveMotion==groomed.curveMotion
  var fixed=0
  var swept=false
  for span in groomed.curveMotion:
    for k in fixed..span.a:doAssert groomed.point(k)==displaced.point(k)
    if length(groomed.point(span.b)-displaced.point(span.b))>0.00001:swept=true
    fixed=span.b+1
  doAssert swept
  doAssert displaced.varying==groomed.varying
  for n in groomed.curveSegments:
    let k=int(n)
    let a=length(groomed.point(k+1)-groomed.point(k))
    let b=length(displaced.point(k+1)-displaced.point(k))
    doAssert abs(a-b)<1e-6
echo "PASS variable braid pitch, pinned bun, free wisps and length-preserving contact"

# Measure physical contours across different tessellations of the same roots.
func contours(m:Mesh):seq[float32] =
  for k,v in m.varying:
    if v[1]==0:result.add 0
    else:result[^1]+=length(m.point(k)-m.point(k-1))

for performer in [tovinRell,castList[edrinVale]]:
  let short=performer.withHair(clipped,1500)
  let still=short.hair()
  var smooth=clipped
  smooth.texture=straight
  let combed=performer.withHair(smooth,1500).hair()
  let lengths=contours(still)
  let flat=contours(combed)
  doAssert lengths.len>1500 and lengths.len<=2250 and flat.len==lengths.len
  var upper,lower,temple,topGrey,templeGrey,n:int
  var upperTotal,lowerTotal,largest:float32
  for k,v in still.varying:
    if v[1]!=0:continue
    let rootPoint=still.point(k)
    if rootPoint[1] > -0.047:
      inc upper
      upperTotal+=lengths[n]
      if v[2]<0:inc topGrey
    if abs(rootPoint[0])>0.058 and rootPoint[1] < -0.076:
      inc lower
      lowerTotal+=lengths[n]
      if rootPoint[2]>0:
        inc temple
        if v[2]<0:inc templeGrey
    largest=max(largest,abs(lengths[n]-flat[n]))
    inc n
  doAssert largest<1e-6 and upper>10 and lower>10 and temple>10
  doAssert upperTotal/upper.float32>lowerTotal/lower.float32*2
  doAssert templeGrey*upper>topGrey*temple
  let swaying=short.hair(steady)
  var peak=0'f32
  for span in still.curveMotion:
    doAssert still.point(span.a)==swaying.point(span.a)
    peak=max(peak,length(swaying.point(span.b)-still.point(span.b)))
  let deflected=contours(swaying)
  doAssert peak>0.00005 and peak<0.012
  for j,l in lengths:doAssert abs(deflected[j]-l)<1e-6
  echo "PASS taper, temple greys, wind travel (mm) ",peak*1000,
    " worst contour change from straight to coiled (um) ",largest*1e6

block earClearance:
  # Known concentric surfaces. The outer patch imitates an ear 8 mm off
  # the scalp. It must not become the growth surface for a close cut.
  let shell=ball(0.080,96,64)
  let center=vec3(0,-0.103,0)
  for v in shell.vertices.mitems:v=Point[Local](v.rawVec3+center)
  let clean=dressHair(shell,clipped,3200).strands
  let count=shell.vertices.len.int32
  let outer=ball(0.088,96,64)
  for v in outer.vertices:shell.vertices.add Point[Local](v.rawVec3+center)
  for t in outer.triangles:
    let q=outer.vertices[t[0]].rawVec3
    if q[0]>0 and abs(q[1])<0.028 and abs(q[2])<0.026:
      shell.triangles.add [t[0]+count,t[1]+count,t[2]+count]
  let withEar=dressHair(shell,clipped,3200).strands
  var samples=0
  var gap=0'f32
  for k,v in clean.varying:
    if v[1]!=0:continue
    let q=clean.point(k)-center
    if q[0]>0 and abs(q[1])<0.024 and abs(q[2])<0.022:
      inc samples
      gap=max(gap,length(clean.point(k)-withEar.point(k)))
  doAssert samples>5 and gap<0.0001
  echo "PASS inner scalp over outer ear, samples ",samples," shift (mm) ",gap*1000
