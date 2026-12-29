## Included by brake.nim. Geometry, lighting, camera and contact score.
import std/[os,json,math]
import sculpt/[cinema,finalrender,gpu_interior,interior,foley]
import ./counter

const
  deckY=0.889'f32
  front=0.63'f32
let
  oak=oiledWalnutWood()
  edge=darkWalnutTrim()
  gold=agedCafeBrass()
  steel=forgedSteelBracket()
  board=blockMesh(bevel=metres(0.024))
  espresso=espressoCrema()
  foam=latteArt()
  # Sample across the disk for the GPU material bake, including the rosetta.
  pool=patch(112,46,proc(u,v:float32):Point[Local]=
    let radius=0.041*(1-v)
    localPoint(radius*cos(u*Turn),0.062+0.0007*exp(-v*66),-radius*sin(u*Turn)),true)
  veneer=patch(100,96,proc(u,v:float32):Point[Local]=
    localPoint(0.425*(u-0.5),0,0.221*(0.5-v)))
  stone=patch(228,132,proc(u,v:float32):Point[Local]=
    localPoint(2.2*(u-0.5),0.87,1.22-1.3*v))
  cap=ball(0.0028,18,10)
  grip=revolve(@[(0'f32,-0.084'f32),(0.006,-0.084),(0.006,0.084),(0.0,0.084)],48)

proc blockAt(a:var Sculpture,m:Mount,id:string,mat:Finish,x,y,z,w,h,d:float32)=
  a.put(m,id,board,mat,moveBy(x,y,z)*stretch(w,h,d))

let counterSet=staticSet(a):
  let base=root().child("kitchen",identity[Local,Local]())
  a.barRoom(base.child("pass",moveBy(-0.48,1.50,-2.28)))
  a.blockAt(base,"wall",limewash(),0,1.6,-3.86,9,4,0.08)
  a.blockAt(base,"counter",honedMarbleBar(),0,0.836,0.55,3,0.066,1.36)
  a.put(base,"stone",stone,honedMarbleBar())
  a.blockAt(base,"backsplash",edge,0,0.895,-0.058,3,0.05,0.04)
  a.breakfast(base.child("order",moveBy(0.313,0.87,0.303)))
  a.breakfast(base.child("second",moveBy(-0.572,0.87,0.257)*yaw(radians(2.18))))
  a.lightPanel(base,"key",metres(1.3),metres(1.1),vec3(3.6,3.2,2.72),
    moveBy(1.68,2,0.53)*yaw(radians(-1.66)))
  a.lightPanel(base,"edge",metres(1.1),metres(0.45),vec3(5.2,4.1,2.9),
    moveBy(-0.45,2.62,-0.96)*pitch(radians(0.71)))

func centre(r:SlideRecord,t:Tick):float32=r.deckAt(t)-0.355
func view(r:SlideRecord,t:Tick):tuple[eye,aim:Point[World]] =
  let x=0.94*r.centre(Tick(int64(t)-2300))
  (worldPoint(x+0.068,1.385,1.266),worldPoint(x,0.916,front))

proc service(a:var Sculpture,r:SlideRecord,t:Tick)=
  let tray=root().child("tray",moveBy(r.centre(t),deckY,front))
  a.blockAt(tray,"deck",oak,0,-0.0096,0,0.432,0.0188,0.227)
  a.put(tray,"veneer",veneer,oak)
  for side in [-1'f32,1'f32]:
    let endCap=tray.child("stop" & $side,moveBy(side*(railLimit+0.006),0,0))
    a.blockAt(endCap,"lip",edge,0,0.005,0,0.012,0.012,0.227)
    a.put(endCap,"handle",grip,gold,moveBy(0,0.068,0)*pitch(radians(Turn/4)))
    for j in [-1'f32,1'f32]:
      a.blockAt(endCap,"bracket" & $j,steel,0,0.040,0.086*j,0.012,0.066,0.011)
      a.put(endCap,"bolt" & $j,cap,gold,moveBy(0,0.068,0.092*j))
    a.blockAt(tray,"rim" & $side,edge,0,0.001,0.11*side,0.432,0.011,0.007)
    a.blockAt(tray,"inlay" & $side,gold,0,-0.011,0.1135*side,0.429,0.002,0.0006)
  for i in 0..1:
    let p=r.slideAt(i,t)
    let cup=tray.child("mug" & $i,moveBy(p.offset,0,0))
    a.china(cup.child("glaze",yaw(radians(if i==0:1.13 else: 2.07))),1-i)
    let surface=pool.deform(proc(q:Point[Local],u,v:float32):Point[Local]=
      let w=q.rawVec3
      localPoint(w[0],w[1]+p.slope*w[0],w[2]))
    a.put(cup,"crema",surface,if i==0:foam else:espresso)

proc score(r:SlideRecord,path:string)=
  var s=soundStage(takeDuration)
  for (t,h) in r.slideImpacts:
    let (eye,aim)=r.view(t)
    s.impact(if h.first<0 or h.second<0:"rail" else:"cup",t,h.impulse.float32,
      listener(eye,aim),worldPoint(r.centre(t)+h.x.float32,deckY+0.068,front))
  for k in countup(0,int64(takeDuration)-1,240):
    let t=Tick(k)
    let (eye,aim)=r.view(t)
    let mic=listener(eye,aim)
    s.control("tray",t,abs(r.deckSpeed(t)),mic,worldPoint(r.centre(t),deckY,front))
    for i in 0..1:
      let p=r.slideAt(i,t)
      s.control("skid" & $i,t,abs(p.speed),mic,worldPoint(r.centre(t)+p.offset,deckY,front))
  writeFile(path,pretty(s.cueSheet))

proc run() =
  if paramCount()!=2:quit "brake proof|film|soft DIRECTORY"
  let dest=paramStr(2)
  createDir(dest)
  let r=rehearsal(if paramStr(1)=="soft":softStop else:hardStop)
  r.score(dest/"sounds.json")
  proc shot(t:Tick):Exposure =
    let (eye,aim)=r.view(t)
    result=composeShot(t,eye,aim)
    result.photograph(lens(46,24,8),metres(length((eye-aim).rawVec3)),samplePupilOnce=true)
    result.light.illuminate(sunlight(worldDirection(-0.92,0.63,0.59),
      vec3(3.65,3.21,2.73),degrees(7)),morningDaylight,2)
    result.light.film=fmAgXPunchy
    result.light.exposure=1.16
    result.art.placeSet(counterSet)
    result.art.service(r,t)
  let device=getEnv("SCULPT_GPU","7900 XTX")
  let preset=take(640,8,12,height=360).finalRender
  case paramStr(1)
  of "proof":
    for f in [0,38,40,90,115]:
      let view:Composition=shot
      @[view].renderGpuSurvey(dest / $f,f,device,preset,extraMaterialGlsl=interiorGlsl,shaderBindings=interiorBindings())
  of "film","soft":
    edit(shot).renderGpuFinal(dest/"film",0,takeFrames,device,preset,
      extraMaterialGlsl=interiorGlsl,shaderBindings=interiorBindings(),pipeline=true,overlap=true)
  else:quit "Unknown mode"
run()
