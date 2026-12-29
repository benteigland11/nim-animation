## Spindle. A low pass over a dyer's bench as a gust lifts the scarf.
import std/[math,os,strutils,monotimes,times,json]
import sculpt/[cinema,dynamics,surface,denoise,wicker,yarn,rolling,foley,contacts]
import ./tansy
import ./marketsound, ./selvedge, ./roving
from ./lane import survey,gaps
import ./witness, ./launch, ./square, ./display, ./descent, ./produce
import ../ridge/[daybreak,brocade]

const frames=72

let closeup=paramCount()>0 and paramStr(1)=="--petals"
let bloom=closeup or paramCount()>0 and paramStr(1)=="--bloom"
let sunAxis=if bloom:unit(vec3(-0.795,0.421,-0.621)) else:unit(vec3(-0.49,0.442,-0.83))
let guide=crossing()
let loom=bloom or paramCount()>0 and paramStr(1)=="--loom"
let scarf=if loom:stir(guide,frames) else:guide
let route=if bloom:vec3(2.409,0,-0.246) elif loom:vec3(1.84,0,-0.246) else:vec3(1.68,0,0.175)
let silk=wornFinish()
let trader=castWitness(guide.observe(),bloom)
let plain=not loom and paramCount()>1 and paramStr(2)=="plain"
let hemp=enamel(vec3(0.235,0.127,0.059),0,0.76).coated(shader=oak)
var stock:Sculpture
var sky:Environment
let horizon=addr sky
let stall=if loom:vec3(0.194,0.968,1.53) else:vec3(-0.065,0.945,1.523)

let uncombed=loom and paramCount()>2 and paramStr(3)=="bare"

proc dress() =
  dressSquare(cliff=true,trimmed=bloom)
  if bloom:stock.pick()
  let table=root().child("bench",moveBy(stall[0],stall[1],stall[2])*yaw(radians(0.086)))
  let board=blockMesh(vec3(1.35,0.061,0.159),metres(0.004),2)
  for i in -2..2:
    stock.put(table,"board" & $i,board,hemp,moveBy(0.553,-0.031,i.float32*0.162))
  for i in 0..3:
    stock.put(table,"leg" & $i,blockMesh(vec3(0.085,0.884,0.085),metres(0.004),1),hemp,
      moveBy(0.01+1.09*(i mod 2).float32,-0.503,0.302*(2*(i div 2)-1).float32))
  let basket=table.child("skeins",moveBy(0.122,0,0.024)*yaw(radians(-0.22)))
  stock.basket(basket,metres(0.189),metres(0.218),metres(0.173),19,40,12)
  let dyes=[vec3(0.277,0.045,0.024),vec3(0.025,0.131,0.116),vec3(0.527,0.277,0.071),
    vec3(0.139,0.204,0.118),vec3(0.628,0.526,0.38),vec3(0.118,0.171,0.067),
    vec3(0.133,0.039,0.054),vec3(0.372,0.133,0.049)]
  let lining=revolve(@[(0'f32,0'f32),(0.173,0.002),(0.183,0.087),(0,0.087)],48)
  stock.put(basket,"lining",lining,enamel(vec3(0.116,0.065,0.039),0,0.77))
  var id=0
  for layer in closePack(0.065,1,0.087):
    for p in layer:
      let f=variation(33,id)
      let item=basket.child("ball" & $id,moveBy(p[0].float32,p[1].float32,p[2].float32)*
        yaw(radians(f.draw(0,0,Turn)))*pitch(radians(f.draw(1,-1,1))))
      let dye=dyes[(id*5+1) mod dyes.len]
      if plain:stock.put(item,"smooth",ball(0.065,48,32),enamel(dye,0,0.77,sheen=0.29))
      else:stock.yarnBall(item,metres(0.065),dye,444+id.uint32,turns=6+id mod 2)
      inc id

  let work=bobbins
  # A row of bobbins on the near workbench.
  for i in -1..1:
    stock.put(work,"slat" & $i,board,hemp,moveBy(-0.28,-0.031,i.float32*0.162))
  for i in 0..3:
    stock.put(work,"leg" & $i,blockMesh(vec3(0.083,0.961,0.083),metres(0.004),1),hemp,
      moveBy(-0.86+1.18*(i mod 2).float32,-0.542,0.18*(2*(i div 2)-1).float32))
  if bloom:stock.runner(bobbins)
  if loom:stock.details()
  else:
    let bobbin=revolve(@[(0'f32,0'f32),(0.048,0),(0.052,0.004),(0.052,0.009),
      (0.047,0.012),(0.022,0.015),(0.021,0.142),(0.047,0.145),(0.052,0.149),
      (0.052,0.155),(0.048,0.158),(0.007,0.158),(0.007,0.002),(0,0.002)],40)
    for j in 0..2:
      let item=work.child("bobbin" & $j,moveBy(0.288-0.094*j.float32,0,-0.104+0.092*j.float32))
      stock.put(item,"spool",bobbin,hemp)
      let cotton=enamel(dyes[[1,0,4][j]],0,0.77,sheen=0.27)
      for k in 0..42:
        let r=0.035+0.005*sin(0.072*k.float32)+0.002*sin(2.16*k.float32)
        stock.put(item,"turn" & $k,torus(r,0.00232,40,6),cotton,
          moveBy(0,0.016+0.00294*k.float32,0)*roll(radians(0.037*sin(1.17*k.float32))))
  # A compact row of pale bone needles between the outer balls and the rim.
  let bone=enamel(vec3(0.582,0.413,0.211),0,0.34)
  for j in 0..1:
    let rod=basket.child("needle" & $j,moveBy(0.153,0.126,0.086+0.015*j.float32)*
      yaw(radians(-0.39))*roll(radians(-0.205-0.097*j.float32)))
    stock.put(rod,"shaft",sweep(proc(u:float32):Point[Local]=localPoint(0,0.271*u,0),0.0034,1,10),bone)
    stock.put(rod,"cap",ball(0.007,16,8),bone,moveBy(0,0.271,0))

proc daylight(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let veil=exp(10*(dot(d.rawVec3,sunAxis)-1))
  if bloom:
    let sky=horizon[](p,d,t)
    return vec3(0.78*sky[0],0.843*sky[1],0.96*sky[2])+vec3(0.47,0.386,0.283)*ease(0.19,1,d.z)+vec3(0.65,0.51,0.33)*veil
  horizon[](p,d,t)+vec3(0.67,0.55,0.48)*ease(0.19,1,d.z)+vec3(0.79,0.61,0.42)*veil

proc view(t:Tick,f:ParticleFrame):MarketView =
  let s=motionTick(t).clock
  let slide=ease(-0.23,1.17,s)
  let pan=ease(0.09,1.17,s)
  let rise=ease(0.55,1.48,s)
  if closeup:
    let drift=ease(-0.11,1.089,s)
    let rack=ease(0.252,0.647,s)
    let eye=vec3(0.382-0.79*drift+0.082*ease(0.464,0.922,s),1.556+0.071*drift,2.161-0.134*drift)
    let near=flowerCenter(t).rawVec3+vec3(-0.046,0.024,0.062)
    let far=scarf.sheet.pointAt(f,0.47,0.5).rawVec3
    let subject=lerp(vec3(-0.436,1.577,0.015),far,ease(0.691,1.157,s))
    let aim=lerp(near,subject,ease(0.052,0.771,s))
    let axis=unit(aim-eye)
    let focus=pullFocus(metres(dot(near-eye,axis)),metres(dot(far-eye,axis)),rack)
    return (Point[World](eye),Point[World](aim),focus.toFloat32)
  if loom:
    let eye=if bloom:vec3(-0.351-0.427*slide,1.49+0.032*slide,3.73-0.692*slide)
            else:vec3(-0.482-0.37*slide,1.392+0.04*slide,3.58-0.554*slide)
    let at=if bloom:vec3(-0.024+0.164*pan,1.418+rise*0.645,0.01)
           else:vec3(-0.024+0.164*pan,1.403+rise*0.645,0.01)
    let depth=dot(scarf.sheet.pointAt(f,0.47,0.5).rawVec3-eye,unit(at-eye))
    return (Point[World](eye),Point[World](at),depth)
  let eye=vec3(-0.139-0.456*slide,1.348+0.168*slide,2.678+0.42*slide)
  let at=vec3(-0.132+0.483*pan,1.199+0.116*slide+0.655*rise,0.25)
  let axis=unit(at-eye)
  let near=dot(stall+vec3(0.09,0.244,0.118)-eye,axis)
  let far=dot(scarf.sheet.pointAt(f,0.47,0.5).rawVec3-eye,axis)
  (Point[World](eye),Point[World](at),pullFocus(metres(near),metres(far),ease(0.153,0.61,s)).toFloat32)

proc shot(t:Tick):Exposure =
  let f=scarf.sim.sample(motionTick(t))
  let (eye,aim,depth)=view(t,f)
  result=composeShot(t,eye,aim)
  result.photograph(if closeup:lens(56,19.4,5.4) elif bloom:lens(39,18,6.2) elif loom:lens(42,18,5.6) else:lens(33,18,3.15),metres(depth))
  result.art.placeSquare(t,offset=route)
  result.art.tick=Tick(int64(t) div 2)
  result.art.appear(trader,result.art.tick,wide=true)
  result.art.tick=t
  for part in stock.pieces:result.art.pieces.add part
  if bloom and not uncombed:result.art.flowers(t)
  if loom and (bloom or not uncombed):result.art.fibrePose(t)
  if loom:
    result.art.lightPanel(root(),"muslin",metres(1.1),metres(0.86),vec3(5.1,4.52,4.12),
      moveBy(-1.48,1.975,2.132)*yaw(radians(-1.18))*pitch(radians(-0.44)))
  else:
    result.art.lightPanel(root(),"canvas",metres(1.63),metres(1.07),vec3(6.3,5.4,4.6),
      moveBy(-1.255,2.25,2.381)*yaw(radians(-1.02))*pitch(radians(-0.55)))
  let cloth=scarf.sheet.meshAt(f)
  cloth.dressWeft(scarf.sheet,f)
  result.art.put(root(),"silk",cloth,silk)
  result.art.selvedge(f,scarf.sheet,downdraft)
  result.light.sunrise()
  result.light.environment=daylight
  if loom:
    result.light.vignette=0.335
    result.light.sun.energy=result.light.sun.energy*1.16
  if bloom:
    result.light.sun.energy=result.light.sun.energy*1.32
    result.light.exposure=0.92
    result.light.air=mist(worldPoint(-11,-1,-16),worldPoint(11,5,-1.8),0.011,
      vec3(0.51,0.566,0.671),[8,6,8],metres(1.4))
  result.light.bloom=0.033
  result.light.halation=0.052

proc plan():Take=take(marketWidth,if loom:6 else:7,12,3,shutter=degrees(86))

proc record(folder:string) =
  dress()
  var stage=soundStage(Tick(frames*2000))
  let steps=stage.marketSound(scarf,trader,frames,view,closeMic=false)
  let drift=stage.feet(scarf,frames*2000,view,route)
  if loom:
    var original=soundStage(Tick(frames*2000))
    discard original.marketSound(guide,trader,frames,view,closeMic=false)
    writeFile(folder/"guide.json",$original.cueSheet())
    let samples=newJArray()
    let rustle=newJArray()
    var prior:Point[World]
    if bloom:prior=flowerCenter(Tick(-2*dt))
    for i in countup(0,frames*2000-1,dt*2):
      let t=Tick(i)
      let f=scarf.sim.sample(motionTick(t))
      let g=guide.sim.sample(motionTick(t))
      let cam=view(t,f)
      let (source,speed)=woolMotion(t)
      stage.control("wool",t,speed,listener(cam.eye,cam.aim),source)
      if bloom:
        let center=flowerCenter(t)
        let motion=length(center-prior)*(48000'f32/(2*dt))
        stage.control("petals",t,motion,listener(cam.eye,cam.aim),center)
        rustle.add %*[i,center.rawVec3,cam.eye.rawVec3,motion]
        prior=center
      var free,bound=0'f32
      for j in 0..across:
        for k in 0..along:
          let distance=length(f.position(scarf.sheet.node(k,j))-g.position(guide.sheet.node(k,j)))
          if k<=hinge:bound=max(bound,distance)
          else:free=max(free,distance)
      samples.add %*[i,free,bound,speed]
    if bloom:writeFile(folder/"rustle.json",$rustle)
    writeFile(folder/"motion.json",$samples)
  writeFile(folder/"events.json",$stage.cueSheet())
  writeFile(folder/"steps.json", $(%*{"samples":steps,"plantedDrift":drift}))
  let goods=survey(stock)
  let shutter=newJArray()
  for i in 0..<frames:
    for slice,_,t in exposureTicks(i,plan()):
      let f=scarf.sim.sample(motionTick(t))
      let mesh=scarf.sheet.meshAt(f)
      let camera=view(t,f)
      var set:Sculpture
      set.placeSquare(t,offset=route)
      let space=survey(set).gaps(mesh,camera.eye,"/rack/rail")
      let prop=goods.gaps(mesh,camera.eye)
      let at=Tick(int64(t) div 2)
      var performer=Sculpture(tick:at)
      performer.appear(trader,at,wide=true)
      let actor=survey(performer).gaps(mesh,camera.eye)
      performer.put(root(),"silk",mesh,silk)
      let gap=performer.surfaceGap("/weaver/grasp/flesh","/silk").toFloat32
      let axis=unit((camera.aim-camera.eye).rawVec3)
      var near=dot(stall+vec3(0.09,0.244,0.118)-camera.eye.rawVec3,axis)
      let far=dot(scarf.sheet.pointAt(f,0.47,0.5).rawVec3-camera.eye.rawVec3,axis)
      if closeup:near=dot(flowerCenter(t).rawVec3+vec3(-0.046,0.024,0.062)-camera.eye.rawVec3,axis)
      let sample = %*[i,slice,int64(t),camera.focus,near,far,space[0],space[1],prop[0],prop[1],actor[0],actor[1],gap]
      if loom:
        var fibres,pair:Sculpture
        fibres.fibrePose(t)
        let clear=survey(fibres).gaps(mesh,camera.eye)
        pair.put(root(),"rail",square.rail,silk)
        pair.put(root(),"silk",mesh,silk)
        var fold=0.005'f32
        for h in scarf.sim.foldContacts(f,metres(fold)):fold=min(fold,h.gap)
        sample.add %clear[0]
        sample.add %clear[1]
        sample.add %pair.surfaceGap("/rail","/silk").toFloat32
        sample.add %fold
      if bloom:
        var heads:Sculpture
        heads.flowers(t)
        let space=survey(heads).gaps(mesh,camera.eye)
        sample.add %space[0]
        sample.add %space[1]
      shutter.add sample
    if i mod 18==0:echo i," ",shutter[^1]
  writeFile(folder/"shutter.json",$shutter)

proc render() =
  var args=commandLineParams()
  if loom:args.delete(0)
  if args.len==1:
    createDir(args[0])
    record(args[0])
    return
  if args.len<3 or not (args[1] in ["draft","film","overcrank"] or args[1]==(if loom:"bare" else:"plain")):
    quit "spindle [--loom|--bloom|--petals] folder draft|film|overcrank|plain (original)|bare (--loom) frame..."
  createDir(args[0])
  let draft=args[1]=="draft"
  let overcrank=args[1]=="overcrank"
  prepareDawn(if draft:560 else:1152,sunAxis=sunAxis,west=true)
  var studio:Studio
  studio.sunrise()
  sky=studio.environment
  dress()
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  for arg in args[2..^1]:
    let i=parseInt(arg)
    if i notin 0..<(if overcrank:frames*4 div 3 else:frames):quit "Invalid frame"
    let begin=getMonoTime()
    let stem=args[0]/align($i,4,'0')
    var cfg=if draft:take(608,5,12,1) else:plan()
    if overcrank:cfg.fps=Rate(num:32,den:1)
    let img=expose(shot,i,cfg,finish=clean,linearPath=stem & ".lin")
    img.writeFrame(stem)
    echo i," ",(getMonoTime()-begin).inMilliseconds," ",cfg.slices

when isMainModule:render()
