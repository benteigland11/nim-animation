## Crosswind. A loose festival streamer catches on a mountain goat’s horns.
import std/[math,os,strutils,strformat,monotimes,times,json]
import sculpt/[dynamics,surface,foley,denoise,groom]
from sculpt/contacts import closestSurfaces
from ../../cg/modeling_mesh_clearance_nim/src/mesh_clearance_lib import closePairs
import ./billy
when defined(daybreak):
  import ./daybreak, sculpt/effects
else:from ../pass/summit import preparePass, mountainLight

const
  cols=50
  rows=8
  segments=22
  frames=60
  duration=2000*frames
  step=50
  thickness=0.0025'f32
  searchRadius=0.004'f32

func second(t:Tick):float32=int64(t).float32/48000
func pulse(s,w:float32):float32=exp(-s*s/(w*w))

func motion(t:Tick):Look =
  let s=t.second
  let flinch=pulse(s-0.42,0.117)
  let up=ease(0.44,0.79,s)-ease(1.07,1.95,s)
  let swivel=ease(0.29,0.87,s)
  Look(turn:0.31-0.28*swivel+0.67*ease(1.04,2.26,s)+0.025*sin(4*s),
       nod:0.12+0.12*flinch-0.46*up+0.03*sin(7.1*s),tilt:0.04+0.14*flinch-0.16*up,
       ear:0.43*pulse(s-0.265,0.066)-0.37*flinch+0.19*pulse(s-1.65,0.13)+0.06*sin(7*s),
       blink:pulse(s-0.36,0.075)+pulse(s-1.47,0.052),gaze:swivel,
       wind:0.42+0.27*sin(s*3.72)+0.85*pulse(s-0.78,0.32),breath:pulse(s-1.81,0.47))

func centre(side,v:float32):PathFn =
  result=proc(t:Tick):Point[Local]=motion(t).hornAxis(side,v)

func mounted(p:Point[Local]):PathFn =
  result=proc(t:Tick):Point[Local]=apply(motion(t).headPose,p)

func ear(sign:float32):PathFn =
  result=proc(t:Tick):Point[Local]=Point[Local](motion(t).earTip(sign).rawVec3)

type Rig=object
  sheet:Sheet
  sim:Simulation

proc rigging(touch=true,folds=true,brushTest=false):Rig =
  var model:System
  let height=0.35'f32
  let tilt=0.48'f32
  let lift=3.5'f32
  let surge=3.3'f32
  let delay=0.39'f32
  proc banner(u,v:float32):Point[Local] =
    let phase=10.8*u+1.1*v
    let a=tilt+0.42*sin(8.6*u)
    localPoint(0.9*u-0.51,height+(v-0.5)*0.144*cos(a)+0.035*cos(phase),
      0.373+(v-0.5)*0.144*sin(a)+0.044*sin(phase)+0.08*(u-0.5))
  result.sheet=model.cloth(cols,rows,banner,mass=0.012,stretch=2e-7,shear=0.000002,flex=0.34)
  model.airflow(proc(p:Point[Local],t:Tick):Direction[Local]=
    let s=t.second
    let gust=ease(delay,delay+0.18,s)
    localOffset(0.54+gust*surge+0.47*sin(9*p.z+13*s),
      0.21+lift*gust+0.37*sin(13*p.x-8*s),-2.17+0.8*gust+0.44*cos(12*p.y-9*s)))
  if touch:
    # Keep the earlier low-friction drape as a fur-contact regression.
    let padding=if brushTest:0.0039'f32 else:0.0033'f32
    let grip=if brushTest:0.47'f32 else:0.85'f32
    for sign in [1'f32,-1'f32]:
      for i in 0..segments:
        let v=i.float32/segments.float32
        let radius=0.0008+0.029*pow(1-v,0.76'f32)
        model.faceSphere(centre(sign,v),metres(padding+radius*1.12),grip)
    model.faceSphere(mounted(localPoint(0,0.023,0)),metres(0.109),0.25)
    model.faceSphere(mounted(localPoint(0.062,0.005,0)),metres(0.094),0.31)
    model.faceSphere(mounted(localPoint(0.078,-0.084,0)),metres(0.134),0.31)
    model.faceSphere(mounted(localPoint(0.116,-0.162,0)),metres(0.16),0.31)
    model.faceSphere(mounted(localPoint(0.25,-0.218,0)),metres(0.166),0.31)
    model.faceSphere(mounted(localPoint(-0.079,-0.03,0)),metres(0.083),0.25)
    model.faceSphere(mounted(localPoint(-0.175,-0.093,0)),metres(0.07),0.25)
    for sign in [1'f32,-1'f32]:
      model.faceSphere(mounted(localPoint(0.062,0.048,0.11*sign)),metres(0.067),0.25)
      model.faceSphere(ear(sign),metres(0.033),0.22)
  if folds:model.selfContact(metres(thickness),0.18)
  result.sim=model.simulate(settings(step,18,damping=0.56,checkpointSteps=12,maxCheckpoints=220))

proc rehearse(r:Rig)=
  var worst:float32
  for j in 0..32:
    let f=r.sim.sample(Tick(j*2400))
    let m=r.sim.diagnose(f)
    worst=max(worst,m.maxPenetration)
    var count:array[3,int]
    for h in r.sim.faceHits(f,0.001):inc count[min(2,h.obstacle div (segments+1))]
    let p=r.sheet.pointAt(f,0.5,0.5)
    let a=r.sheet.pointAt(f,0,0.5)
    let b=r.sheet.pointAt(f,1,0.5)
    echo &"{j*5:3} {p.x:6.2f} {p.y:6.2f} {p.z:6.2f} L {a.y:5.2f} R {b.y:5.2f} hits {count} {m.maxPenetration*1000:.2f}mm strain {m.maxStretch:.3f}"
  echo "worst at 20Hz ", worst


func loom(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].}=
  let v=p.v
  let u=p.u
  let edge=min(v,1-v)
  let tip=min(u,1-u)*6.25
  let drift=valueNoise3(vec3(u*870,v*28,4),2)
  let warp=sin(v*621+0.4*drift)
  let weft=sin(u*3291+v*1.5)
  let cloud=fbm3(vec3(u*41,v*7,1),3,17)
  let x=(u-0.5)*6.25
  let a=x-0.78*round(x/0.78)
  let y=v-0.5
  let petal=sqrt(a*a+y*y)-0.041*cos(6*arctan2(y,a))
  let outline=abs(petal-0.173)<0.012 or abs(petal-0.205)<0.005 or abs(a)+abs(y)<0.073
  let spot=abs(abs(a)+abs(y)-0.344)<0.009
  let leaf=abs(abs(a)-0.39)+1.5*abs(y)<0.104
  let border=min(tip,edge)
  let braid=abs(border-0.092-0.012*sin(82*x))<0.007
  let gilt=border<0.015 or abs(border-0.049)<0.008 or braid or
    abs(tip-0.164)<0.019 or (border>0.109 and (outline or leaf or spot))
  let sea=lerp(vec3(0.005,0.052,0.123),vec3(0.009,0.338,0.34),0.57+0.4*cloud)
  let wash=when defined(daybreak):lerp(vec3(0.106,0.001,0.004),vec3(0.436,0.014,0.029),0.46+0.42*cloud)
           else:sea
  let tint=if gilt:vec3(0.97,0.545,0.119)
           elif border<0.066 or abs(tip-0.213)<0.032:vec3(0.53,0.058,0.012)
           else:wash
  s.dye=tint*(0.86+0.19*drift+0.08*warp+0.08*weft+0.13*cloud)
  if gilt:
    s.metal=0.34
    s.roughness=0.42
    s.sunScatter=0.13

let silk=enamel(vec3(0.02,0.18,0.2),0,0.64,sheen=0.21).backlit(0.42).coated(shader=loom)
let yarn=enamel(vec3(0.85,0.43,0.089),0.18,0.64,sheen=0.19)
var r:Rig
var goat:Billy

func physical(t:Tick):Tick=Tick(max(0'i64,int64(t)*5 div 8))

proc finishEdges(art:var Sculpture,f:ParticleFrame,t:Tick)=
  var cords:seq[groom.Strand]
  for endU in [0'f32,1'f32]:
    for j in 0..95:
      let v=0.003+0.994*j.float32/95
      let p=r.sheet.pointAt(f,endU,v).rawVec3
      let d=unit(p-r.sheet.pointAt(f,0.019+endU*0.962,v).rawVec3)
      let h=0.025+0.006*sin(7*v)+0.005*cos(j.float32*247)
      let gust=vec3(sin(43*v+17*t.second)*0.23,-0.53+0.31*sin(62*v+14*t.second),-0.35)
      var strand=groom.Strand(rRoot:0.00054,rTip:0.00023)
      for k in 0..5:
        let u=k.float32*0.2
        strand.points.add p+(d*(1-0.22*u)+gust*u)*(u*h)
      cords.add strand
  for v in [0.003'f32,0.997'f32]:
    var hem=groom.Strand(rRoot:0.00071,rTip:0.00071)
    for i in 0..cols:hem.points.add r.sheet.pointAt(f,i.float32/cols.float32,v).rawVec3
    cords.add hem
  art.put(root(),"hem",buildCurveMesh(cords),yarn)

func view(t:Tick):tuple[eye,aim:Point[World]] =
  let s=t.second
  let drift=ease(0,2.5,s)
  let follow=pulse(s-1.74,0.41)
  let eye=when defined(daybreak):worldPoint(-1.01+0.43*drift,0.036+0.093*drift,2.29-0.62*drift)
          else:worldPoint(-0.73+0.75*drift,0.076+0.043*drift,2.53-0.76*drift)
  (eye,
   worldPoint(-0.01+0.069*follow,0.119+0.041*follow-0.082*drift,0))

proc camera(t:Tick):Exposure =
  let (eye,aim)=view(t)
  result=composeShot(t,eye,aim)
  let near=apply(motion(physical(t)).headPose,localPoint(-0.03,0.054,0.074))
  let d=dot(near.rawVec3-eye.rawVec3,unit((aim-eye).rawVec3))
  when defined(daybreak):result.photograph(lens(47,18,4.4),metres(d))
  else:result.photograph(lens(45,18,2.8),metres(d))

var pressed:int
let free=paramCount()>=2 and paramStr(2)=="free"
when defined(daybreak):
  let dry=paramCount()>=2 and paramStr(2)=="dry"
proc brush(art:Sculpture,cloth:Mesh):int =
  for part in art.pieces:
    if string(part.id).endsWith("Fur"):
      let inv=inverse(part.toWorld)
      if inv.issues.len>0:raise newException(ValueError,"Bad fur mount")
      result+=part.mesh.deflectPelt(cloth,compose(inv.value,identity[Local,World]()))

when defined(daybreak):
  func snort(t:Tick):float32 =
    pulse(t.second-1.216,0.071)+0.39*pulse(t.second-1.326,0.087)

  func turbulence(p:Point[World],t:Tick):float32 {.raises:[].} =
    clamp(0.84+1.68*fbm3(p.rawVec3*29-vec3(2.4,1.9,3.1)*t.second,4,48),0'f32,1.86'f32)

  proc condense(air:var Atmosphere,t:Tick) =
    if t.second<0.983:return
    air=mist(worldPoint(-0.69,-0.42,-0.21),worldPoint(0.21,0.22,0.62),0,
      vec3(1.35,1.44,1.57),[83,55,77],metres(0.011),0.93)
    air.puffField=turbulence
    for j in 0..1:
      let sign=if j==0:1'f32 else: -1'f32
      air.plume(t,proc(birth:Tick):Vent =
        let state=motion(birth)
        let dir=apply(state.skullPose,Direction[Local](vec3(-0.89,-0.54,0.48*sign)))
        Vent(source:state.nostril(sign),velocity:dir.rawVec3*1.62,rate:snort(birth)),
        metres(0.017),seconds(0.54),wind=vec3(0.42,0.65,-0.31),spread=0.18,
        drag=4.8,turbulence=0.071,density=6.9,intervalTicks=530,seed=uint32(700+j))

proc shot(t:Tick):Exposure =
  result=camera(t)
  let tick=physical(t)
  let f=r.sim.sample(tick)
  result.art.addBilly(goat,motion(tick))
  let cloth=r.sheet.meshAt(f)
  if not free:pressed+=result.art.brush(cloth)
  result.art.put(root(),"streamer",cloth,silk)
  result.art.finishEdges(f,tick)
  when defined(daybreak):
    result.light.sunrise()
    if not dry:result.light.air.condense(tick)
  else:
    result.light.mountainLight()
    result.light.sun=sunlight(Direction[World](unit(vec3(-0.89,0.51,-0.17))),vec3(8.6,6.05,4.18),degrees(1.7))
    result.light.exposure=1.075
    result.light.film=fmAgX
    result.light.vignette=0.324
    result.light.halation=0.048
    result.light.bloom=0.032


proc plan(frame:int):Take =
  take(1024,if frame in 5..46:5 else:8,12,if frame in 5..46:4 else:2,shutter=degrees(92))

func inspect(m:Mesh):tuple[gap:float32,crossings:int] =
  var vertices:seq[Vec3]
  for p in m.vertices:vertices.add p.rawVec3
  result.gap=searchRadius
  for h in closePairs(vertices,m.triangles,searchRadius):
    result.gap=min(result.gap,h.distance.float32)
    if h.distance<1e-7:inc result.crossings

proc audit(outdir:string)=
  let loose=rigging(true,false)
  var results=newJArray()
  for i in 0..<frames:
    for slice,_,t in exposureTicks(i,plan(i)):
      let tick=physical(t)
      let f=r.sim.sample(tick)
      var art:Sculpture
      art.addBilly(goat,motion(tick),bare=true)
      let m=r.sheet.meshAt(f)
      art.put(root(),"streamer",m,silk)
      let corrected=m.inspect()
      let baseline=loose.sheet.meshAt(loose.sim.sample(tick)).inspect()
      var gaps=newJObject()
      for path in ["/head/side0/horn","/head/side1/horn","/head/face","/head/side0/ear/ear","/head/side1/ear/ear","/mantle","/head/nose"]:
        let gap=art.closestSurfaces("/streamer",path).gap.toFloat32
        gaps[path]= %gap
        if gap<0.0001:echo "intersection ",i," ",slice," ",path," ",gap
      results.add %*{"frame":i,"slice":slice,"tick":int64(t),"gaps":gaps,
        "foldGap":corrected.gap,"crossings":corrected.crossings,"uncheckedCrossings":baseline.crossings}
  writeFile(outdir/"gaps.json",$results)

proc record(outdir:string) =
  # Five physical ticks per eight playback ticks. Sample each solver step
  # exactly once, regardless of how many times the camera opens its shutter.
  var mix=soundStage(Tick(duration))
  var prior=r.sim.sample(Tick(0))
  var first=[-1,-1]
  var last=[-1,-1]
  var counts:array[2,int]
  var peakStretch,peakIntrusion:float32
  var log=newJArray()
  var layers=newJArray()
  var origin:Vec3
  var located=false
  for clock in countup(0,duration,80):
    let t=Tick(clock)
    let tick=physical(t)
    let f=r.sim.sample(tick)
    let (eye,aim)=view(t)
    let mic=listener(eye,aim)
    var gap=searchRadius
    var weightedPoint:Vec3
    var speed,energy:float32
    var patches=0
    for pair in r.sim.foldContacts(f,metres(searchRadius)):
      gap=min(gap,pair.gap)
      if pair.gap>thickness*1.08:continue
      inc patches
      let slip=pair.slide*0.625
      speed+=slip
      energy+=slip*slip
      weightedPoint=weightedPoint+pair.point.rawVec3*slip
    let drive=sqrt(energy/max(1,patches).float32)
    layers.add %*[clock,gap,patches,drive]
    if clock==duration:break
    if speed>0:
      let point=weightedPoint*(1'f32/speed)
      origin=if located:lerp(origin,point,0.08) else:point
      located=true
    else:
      origin=r.sheet.pointAt(f,0.5,0.5).rawVec3
      located=false
    mix.control("folds",t,drive,mic,Point[World](origin))
    let state=motion(tick)
    let prev=motion(prior.time)
    let diag=r.sim.diagnose(f)
    peakStretch=max(peakStretch,diag.stretchByKind[structural])
    peakIntrusion=max(peakIntrusion,diag.maxPenetration)
    var rub,approach:array[2,float32]
    var contact:array[2,Vec3]
    var n:array[2,int]
    for h in r.sim.faceHits(f,0.00001):
      let side=h.obstacle div (segments+1)
      if side>=2:continue
      let sign=if side==0:1'f32 else: -1'f32
      let v=(h.obstacle mod (segments+1)).float32/segments.float32
      let carried=(state.hornAxis(sign,v)-prev.hornAxis(sign,v)).rawVec3*960
      var before,after:Vec3
      for k,id in h.particles:
        before=before+prior.velocities[int(id)].rawVec3*h.weights[k]
        after=after+f.velocities[int(id)].rawVec3*h.weights[k]
      approach[side]=max(approach[side],dot(carried-before,h.normal))
      let slip=after-carried
      rub[side]+=length(slip-h.normal*dot(slip,h.normal))
      contact[side]=contact[side]+h.point.rawVec3
      inc n[side]
    for side in 0..1:
      if n[side]>0:
        inc counts[side]
        last[side]=clock
        if first[side]<0:
          first[side]=clock
          # Approximate the effective mass of the small contacting patch.
          mix.impact("catch",t,0.0012*max(0.01'f32,approach[side]),mic,
            Point[World](contact[side]*(1'f32/n[side].float32)))
      if clock mod 160==0:
        let sign=if side==0:1'f32 else: -1'f32
        let source=state.hornAxis(sign,0.58)
        mix.control("slide" & $side,t,rub[side]/sqrt(1+n[side].float32),mic,Point[World](source.rawVec3))
        let col=side*cols
        let endPoint=r.sheet.node(col,rows div 2)
        let velocity=f.velocities[int(endPoint)].rawVec3
        let twist=length(f.velocities[int(r.sheet.node(col,0))]-f.velocities[int(r.sheet.node(col,rows))])
        mix.control("hem" & $side,t,length(velocity)*0.625+twist*0.52,mic,
          Point[World](f.position(endPoint).rawVec3))
    if clock mod 160==0:
      when defined(daybreak):
        for sign in [-1,1]:
          mix.control("air" & $sign,t,snort(tick),mic,state.nostril(sign.float32))
      mix.control("coat",t,abs(state.wind),mic,worldPoint(0.12,-0.14,0.085))
      mix.control("ear",t,length(state.earTip(1)-prev.earTip(1))*600,mic,state.earTip(1))
      mix.control("strain",t,diag.stretchByKind[structural],mic,
        Point[World](r.sheet.pointAt(f,0.5,0.5).rawVec3))
    if n[0]+n[1]>0:log.add %*[clock,n[0],n[1]]
    prior=f
  writeFile(outdir/"events.json",$mix.cueSheet())
  writeFile(outdir/"motion.json", $(%*{"first":first,"last":last,"counts":counts,
    "maxExtension":peakStretch,"maxOverlap":peakIntrusion,"contacts":log,"layers":layers}))

when isMainModule:
  let args=commandLineParams()
  let mode=if args.len>1:args[1] else:""
  r=rigging(not free,mode notin ["legacy","brush"],mode=="brush")
  if args.len==0:
    r.rehearse()
    quit(0)
  createDir(args[0])
  goat=makeBilly(if args.len>=2 and args[1]=="draft":0.38'f32 else:1'f32,russet=defined(daybreak))
  if args.len==1:
    record(args[0])
    audit(args[0])
    quit(0)
  let valid=mode in ["draft","film","free","legacy","brush"] or
    (defined(daybreak) and mode in ["dry","clear"])
  if args.len<3 or not valid:quit "Expected an output directory, render mode and frame numbers"
  when defined(daybreak):prepareDawn(if mode=="draft":720 else:1200,clear=mode=="clear")
  else:preparePass(832)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  for arg in args[2..^1]:
    let f=parseInt(arg)
    if f notin 0..<frames:quit "Expected frame 0 through 59"
    let start=getMonoTime()
    let stem=args[0]/align($f,4,'0')
    let settings=if args[1]=="draft":take(544,4,12,1) else:plan(f)
    pressed=0
    let frame=expose(shot,f,settings,finish=clean,linearPath=stem & ".lin")
    frame.writeFrame(stem)
    echo f," ",settings.slices," slices ",(getMonoTime()-start).inMilliseconds," ms ",pressed," bent"
