## The animal stands below the market. All times here use the physical clock.
import std/[math,strutils]
import sculpt/[dynamics,foley,effects,surface]
import ./billy
export billy
const
  ledge* = vec3(3.43,-3.081,-0.796)
  sections* = 24
type Perch* = object
  origin*:Vec3
  delay*:int64
  firstGuard*:int
  listening*:bool  ## In this take delay is the physical tick of the first strike.

const original* = Perch(origin:ledge)

func localTime*(site:Perch,t:Tick):Tick =
  if site.listening:Tick(88320+max(0'i64,int64(t)-site.delay))
  else:Tick(int64(t)-site.delay)
func elapsed*(t:Tick):float32 = int64(t).float32/48000-1.84
func pulse(s,w:float32):float32=exp(-s*s/(w*w))
func alert*(t:Tick):Look =
  let s=elapsed(t)
  let startled=pulse(s-0.099,0.069)
  let toss=ease(0.108,0.356,s)-ease(0.406,0.689,s)
  Look(turn:0.26-0.23*ease(-0.04,0.14,s)+0.54*ease(0.32,0.689,s),
       nod:0.086+0.14*startled-0.49*toss,tilt:0.02+0.09*startled-0.19*toss,
       ear:0.35*pulse(s+0.063,0.052)-0.32*startled+0.4*pulse(s-0.49,0.08),
       blink:pulse(s-0.069,0.058)+pulse(s-0.44,0.05),gaze:ease(-0.24,0.02,s),
       wind:0.74+0.31*sin(s*11),breath:pulse(s-0.476,0.24))

func expression(site:Perch,now:Tick):Look =
  if not site.listening:return alert(now)
  # The jaw stays level during the startle, then drives the horns back.
  let t=now.elapsed
  let flinch=ease(0.026,0.102,t)-ease(0.106,0.172,t)
  let toss=ease(0.115,0.327,t)-ease(0.385,0.681,t)
  let close=ease(0.022,0.067,t)-ease(0.087,0.152,t)
  Look(close:true,turn:0.19-0.19*ease(0.06,0.23,t)+0.35*ease(0.36,0.755,t),
    nod:0.087+0.132*flinch-0.43*toss+0.041*pulse(t-0.714,0.068),
    tilt:0.017+0.081*flinch-0.207*toss,
    ear:0.061-0.53*flinch+0.32*pulse(t-0.41,0.074)-0.18*pulse(t-0.56,0.061),
    blink:close+0.83*pulse(t-0.47,0.043),gaze:0.81-0.78*ease(0.47,0.77,t),
    wind:0.69+0.34*sin(12*t),breath:pulse(t-0.476,0.24))

func horn(site:Perch,sign,v:float32):PathFn =
  result=proc(t:Tick):Point[Local]=Point[Local](site.origin+site.expression(site.localTime(t)).hornAxis(sign,v).rawVec3)
func guard(site:Perch,p:Point[Local]):PathFn =
  result=proc(t:Tick):Point[Local]=Point[Local](site.origin+apply(site.expression(site.localTime(t)).headPose,p).rawVec3)
func ear(site:Perch,sign:float32):PathFn =
  result=proc(t:Tick):Point[Local]=Point[Local](site.origin+site.expression(site.localTime(t)).earTip(sign).rawVec3)

proc protect*(model:var System,site=original)=
  for sign in [1'f32,-1'f32]:
    for i in 0..sections:
      let v=i.float32/sections.float32
      model.faceSphere(site.horn(sign,v),metres(0.0048+0.033*pow(1-v,0.76'f32)),0.85)
  model.faceSphere(site.guard(localPoint(0,0.023,0)),metres(0.111),0.34)
  model.faceSphere(site.guard(localPoint(0.062,0.005,0)),metres(0.097),0.31)
  model.faceSphere(site.guard(localPoint(0.078,-0.084,0)),metres(0.143),0.31)
  model.faceSphere(site.guard(localPoint(0.116,-0.162,0)),metres(0.174),0.31)
  model.faceSphere(site.guard(localPoint(0.25,-0.218,0)),metres(0.183),0.31)
  model.faceSphere(site.guard(localPoint(-0.079,-0.03,0)),metres(0.09),0.25)
  model.faceSphere(site.guard(localPoint(-0.175,-0.093,0)),metres(0.079),0.25)
  for sign in [1'f32,-1'f32]:
    model.faceSphere(site.guard(localPoint(0.062,0.048,0.11*sign)),metres(0.069),0.25)
    model.faceSphere(site.ear(sign),metres(0.035),0.22)

proc scout*(sim:Simulation,sheet:Sheet)=
  for j in countup(76,120,2):
    let t=Tick(4800+j*1000)
    let f=sim.sample(t)
    let d=sim.diagnose(f)
    var counts:array[3,int]
    for h in sim.faceHits(f,0.0002):inc counts[min(2,h.obstacle div (sections+1))]
    var gap=0.004'f32
    for h in sim.foldContacts(f,metres(gap)):gap=min(gap,h.gap)
    echo j," ",counts," ",sheet.pointAt(f,0.5,0.5).rawVec3," ",gap," ",d.stretchByKind[structural]

proc animal*(art:var Sculpture,goat:Billy,t:Tick,cloth:Mesh,bare=false,site=original) =
  let now=site.localTime(t)
  let mount=root().child("ibex",moveBy(site.origin[0],site.origin[1],site.origin[2]))
  art.addBilly(goat,site.expression(now),bare,mount)
  if not bare and now.elapsed > -0.22 and now.elapsed < 0.58:
    for part in art.pieces:
      if string(part.id).endsWith("Fur"):
        let inv=inverse(part.toWorld)
        discard part.mesh.deflectPelt(cloth,compose(inv.value,identity[Local,World]()))

func puff*(t:Tick):float32 =
  pulse(t.elapsed-0.46,0.074)+0.32*pulse(t.elapsed-0.545,0.078)

func nostrilWorld*(t:Tick,sign:float32,site=original):Point[World] =
  Point[World](site.expression(t).nostril(sign).rawVec3+site.origin)

func turbulence(p:Point[World],t:Tick):float32 {.raises:[].} =
  clamp(0.92+1.73*fbm3((p.rawVec3-ledge)*31-vec3(2.4,1.9,3.1)*(t.elapsed+0.61),4,48),0'f32,1.84'f32)

proc vapor*(air:var Atmosphere,time:Tick,site=original) =
  let t=site.localTime(time)
  if t.elapsed<0.23:return
  air=mist(Point[World](site.origin+vec3(-0.69,-0.42,-0.21)),Point[World](site.origin+vec3(0.21,0.23,0.62)),
    0,vec3(1.43,1.48,1.55),[83,55,77],metres(0.011),0.93)
  air.puffField=turbulence
  for j in 0..1:
    let sign=if j==0:1'f32 else: -1'f32
    air.plume(t,proc(birth:Tick):Vent =
      let dir=apply(site.expression(birth).skullPose,Direction[Local](vec3(-0.89,-0.54,0.48*sign)))
      Vent(source:birth.nostrilWorld(sign,site),velocity:dir.rawVec3*1.59,rate:birth.puff),
      metres(0.016),seconds(0.46),wind=vec3(0.42,0.59,-0.31),spread=0.18,
      drag=4.8,turbulence=0.07,density=(if site.listening:18.6 else:7.8),intervalTicks=530,seed=uint32(902+j))

from sculpt/contacts import surfaceGap

proc bodyGaps*(goat:Billy,t:Tick,cloth:Mesh,site=original):array[7,float32] =
  var art:Sculpture
  art.animal(goat,t,cloth,bare=true,site=site)
  art.put(root(),"silk",cloth,enamel(vec3(1,1,1)))
  for i,path in ["head/side0/horn","head/side1/horn","head/face","head/side0/ear/ear",
                 "head/side1/ear/ear","mantle","head/nose"]:
    result[i]=art.surfaceGap("/silk","/ibex/" & path).toFloat32

type CatchTrack* = object
  seen:array[2,bool]

proc recordAnimal*(state:var CatchTrack,stage:var SoundStage,f,prior:ParticleFrame,t:Tick,
                   mic:Listener,site:Perch,impacts,settled:openArray[FaceHit]):array[3,int] =
  let now=site.localTime(f.time)
  let look=site.expression(now)
  let before=site.expression(site.localTime(prior.time))
  if site.listening:
    let tip=look.earTip(1)
    let speed=length(tip-before.earTip(1))*600
    stage.control("ear",t,speed,mic,Point[World](site.origin+tip.rawVec3))
  func hornVelocity(guard,side:int):Vec3 =
    let sign=if side==0:1'f32 else: -1'f32
    let v=(guard mod (sections+1)).float32/sections.float32
    (look.hornAxis(sign,v)-before.hornAxis(sign,v)).rawVec3*600
  func materialSpeed(hit:FaceHit,sample:ParticleFrame):Vec3 =
    for k,id in hit.particles:
      result=result+sample.velocities[int(id)].rawVec3*hit.weights[k]
  var slip,approach:array[2,float32]
  var centre:array[2,Vec3]
  var sliding:array[2,int]
  for hit in impacts:
    let guard=hit.obstacle-site.firstGuard
    if guard<0:continue
    let side=guard div (sections+1)
    inc result[min(side,2)]
    if side>=2:continue
    let incident=hornVelocity(guard,side)-hit.materialSpeed(prior)
    approach[side]=max(approach[side],dot(incident,hit.normal))
    centre[side]=centre[side]+hit.point.rawVec3
  for hit in settled:
    let guard=hit.obstacle-site.firstGuard
    if guard<0:continue
    let side=guard div (sections+1)
    if side>=2:continue
    inc sliding[side]
    let relative=hit.materialSpeed(f)-hornVelocity(guard,side)
    slip[side]+=length(relative-hit.normal*dot(relative,hit.normal))
  for side in 0..1:
    let sign=if side==0:1'f32 else: -1'f32
    if result[side]>0 and not state.seen[side]:
      state.seen[side]=true
      stage.impact("catch",t,0.0012*max(0.01'f32,approach[side]),mic,
        Point[World](centre[side]*(1'f32/result[side].float32)))
    stage.control("slide" & $side,t,slip[side]/sqrt(1+sliding[side].float32),mic,
      Point[World](site.origin+look.hornAxis(sign,0.57).rawVec3))
    stage.control("air" & $int(sign),t,puff(now),mic,now.nostrilWorld(sign,site))

proc recordAnimal*(state:var CatchTrack,stage:var SoundStage,sim:Simulation,
                   f,prior:ParticleFrame,t:Tick,mic:Listener):array[3,int] =
  let hits=sim.faceHits(f,0.00001)
  state.recordAnimal(stage,f,prior,t,mic,original,hits,hits)
