## Upstream. Watch the gust from the other side of the display.
import std/[math,os,strutils,monotimes,times,json]
import sculpt/[tailoring,cinema,dynamics,surface,denoise,foley,contacts,subtext]
from ./lane import survey,gaps
from ./display import MarketView
import ./marketsound, ./secondlook
import ./launch, ./descent, ./witness, ./square
import ../ridge/[daybreak,brocade]

const frames=96
const sunAxis=unit(vec3(-0.49,0.442,-0.83))
let lead=paramCount()>0 and paramStr(1)=="--lead"
let sideControl=paramCount()>0 and paramStr(1)=="--hem-side"
let profileView=lead or sideControl
let edge=sideControl or (paramCount()>0 and paramStr(1)=="--hem")
let retry=lead or edge or (paramCount()>0 and paramStr(1)=="--second-look")
let glance=retry or (paramCount()>0 and paramStr(1)=="--glance")
let args=if glance:commandLineParams()[1..^1] else:commandLineParams()
let still=args.len>1 and args[1]=="still"
let scarf=crossing()
let silk=wornFinish()
let marks=scarf.observe(lead)
let trader=if lead:marks.leadTake() elif retry:marks.secondTake(edge) else:castWitness(marks,glance)
var sky:Environment
let horizon=addr sky

proc daylight(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let front=ease(0.22,0.98,d.z)*(if glance:0.46 else:1.0)
  let sunward=exp(10*(dot(d.rawVec3,sunAxis)-1))
  horizon[](p,d,t)+vec3(0.92,0.753,0.578)*front+vec3(0.79,0.61,0.42)*sunward

proc mount(t:Tick):tuple[eye,aim:Point[World],focus:float32] =
  let s=t.secondsAt
  let pan=ease(0.26,2.07,s)
  let lift=ease(0.57,1.49,s)
  var eye=vec3(-0.46+1.69*pan,1.463+0.112*lift,1.15-1.386*pan)
  var at=eyeLevel+vec3(-0.168+0.21*pan,-0.132+0.114*lift,0.076+0.05*pan)
  if profileView:
    let side=1-ease(0.955,1.58,s)
    eye=eye+(vec3(1.49,1.51,0.76)-eye)*side
    at=at+(eyeLevel+vec3(-0.114,-0.119+0.216*ease(0.71,0.946,s)-0.149*ease(1.00,1.32,s),0.413)-at)*side
  let focus=dot(eyeLevel+vec3(0,0,0.086)-eye,unit(at-eye))
  (Point[World](eye),Point[World](at),focus)

proc shot(t:Tick):Exposure =
  let at=Tick(int64(t) div 2)
  let (eye,target,depth)=mount(at)
  result=composeShot(t,eye,target)
  if profileView:result.photograph(lens(44+18*ease(0.987,1.58,at.secondsAt),19.6,6.5),metres(depth-0.16*(1-ease(1.01,1.55,at.secondsAt))))
  elif glance:result.photograph(lens(56+6*ease(0.74,1.626,at.secondsAt),19.6,3.75),metres(depth))
  else:result.photograph(lens(51,19.6,5.3),metres(depth))
  result.art.placeSquare(t,empty=true)
  result.art.lightPanel(root(),"linen",metres(0.75),metres(0.79),
    vec3(10.5,8.48,6.44),moveBy(1.16,2.021,0.274)*yaw(radians(0.68))*pitch(radians(-0.38)))
  if glance and not profileView:
    result.art.lightPanel(root(),"window",metres(0.34),metres(0.39),
      vec3(44.4,36.9,28.3),moveBy(-0.99,2.01,-0.418)*yaw(radians(-1.03))*pitch(radians(-0.24)))
  result.art.tick=if still:Tick(0) else:at
  result.art.appear(trader,result.art.tick)
  result.art.tick=t
  let f=scarf.sim.sample(motionTick(t))
  let cloth=scarf.sheet.meshAt(f)
  cloth.dressWeft(scarf.sheet,f)
  result.art.put(root(),"scarf",cloth,silk)
  result.art.selvedge(f,scarf.sheet,downdraft)
  result.light.sunrise()
  result.light.environment=daylight
  result.light.bloom=0.035
  result.light.halation=0.054

proc plan():Take=take(marketWidth,8,12,3,shutter=degrees(86))

proc record(folder:string) =
  var stage=soundStage(Tick(frames*2000))
  proc view(t:Tick,f:ParticleFrame):MarketView=mount(Tick(int64(t) div 2))
  let steps=stage.marketSound(scarf,trader,frames,view)
  writeFile(folder/"events.json",$stage.cueSheet())
  writeFile(folder/"steps.json",$steps)

proc audit(folder:string) =
  dressSquare(cliff=true)
  let shutter=newJArray()
  let motion=newJArray()
  let role=trader.actor.role
  for i in 0..<frames:
    for slice,_,t in exposureTicks(i,plan()):
      let at=Tick(int64(t) div 2)
      let state=scarf.sim.sample(motionTick(t))
      let mesh=scarf.sheet.meshAt(state)
      let camera=mount(at)
      var pair=Sculpture(tick:at)
      pair.appear(trader,at)
      var set:Sculpture
      set.placeSquare(t,empty=true)
      let space=survey(set).gaps(mesh,camera.eye,"/rack/rail")
      let actorSite=survey(pair)
      var actor=actorSite.gaps(mesh,camera.eye)
      if lead and actor[1]<=0:
        # A curve's box can overlap the full fringe allowance on a bare
        # side. Reserve seam clearance everywhere and tassel length on
        # both end strips. The separate hand check retains the full margin.
        actor=actorSite.gaps(mesh,camera.eye,padding=0.002)
        for edge in [0'f32,1'f32]:
          let edge=edge # closures need their own copy
          let endStrip=patch(1,across,proc(u,v:float32):Point[Local]=
            scarf.sheet.pointAt(state,abs(edge-u/along.float32),v))
          actor[1]=min(actor[1],actorSite.gaps(endStrip,camera.eye)[1])
      pair.put(root(),"scarf",mesh,silk)
      let contact=pair.closestSurfaces("/scarf","/weaver/grasp/flesh")
      let gap=contact.gap.toFloat32
      let coat=pair.surfaceGap("/weaver/coat","/weaver/grasp/flesh").toFloat32
      let note=trader.acting(at)
      if lead:
        let (socket,span)=stretchStance(at).reachSpan(witnessBuild)
        let wrist=apply(trader.target(at).hand,localPoint(0,-0.017,0)).rawVec3
        let centre=scarf.sheet.pointAt(state,0.5,0.5).rawVec3
        let where=apply(note.body.collar,Point[Local](wrist)).rawVec3+eyeLevel
        let direction=apply(note.body.collar,Point[Local](socket)).rawVec3+eyeLevel
        let future=marks.aim(Tick(int64(at)+leadTicks))+eyeLevel
        motion.add %*[i,slice,int64(t),length(wrist-socket),span,where[2]-eyeLevel[2],
          length(centre-contact.left.rawVec3),length(centre-contact.right.rawVec3),
          dot(unit(where-direction),unit(future-direction))]
      let local=apply(inverse(note.body.head).value,Point[Local](note.mark.rawVec3-eyeLevel))
      var yaw,pitch:float32
      for eye in role.eyes:
        let track=lineTo(eye,local.rawVec3)
        yaw=max(yaw,abs(track.yaw))
        pitch=max(pitch,abs(track.pitch))
      shutter.add %*[i,slice,int64(t),gap,coat,space[0],space[1],actor[0],actor[1],yaw,pitch]
    if i mod 16==0:echo i," ",shutter[^1]
  writeFile(folder/"shutter.json",$shutter)
  if lead:writeFile(folder/"reach.json",$motion)

proc render() =
  if args.len==1:
    createDir(args[0])
    record(args[0])
    audit(args[0])
    return
  if args.len<3 or args[1] notin ["draft","film","still","review","overcrank"]:quit "upstream [--glance|--second-look|--hem|--lead|--hem-side] folder draft|film|overcrank|still|review frame..."
  createDir(args[0])
  let draft=args[1]=="draft"
  let overcrank=args[1]=="overcrank"
  prepareDawn(if draft:560 else:1152,sunAxis=sunAxis,west=true)
  var studio:Studio
  studio.sunrise()
  sky=studio.environment
  dressSquare(cliff=true)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  for arg in args[2..^1]:
    let i=parseInt(arg)
    if i notin 0..<(if overcrank:frames*4 div 3 else:frames):quit "Invalid frame"
    let begin=getMonoTime()
    let stem=args[0]/align($i,4,'0')
    var cfg=if draft:take(544,4,12,1)
            elif args[1]=="review":take(640,5,8,3,shutter=degrees(86))
            else:plan()
    if overcrank:cfg.fps=Rate(num:32,den:1)
    let img=expose(shot,i,cfg,finish=clean,linearPath=stem & ".lin")
    img.writeFrame(stem)
    echo i," ",(getMonoTime()-begin).inMilliseconds," ",cfg.slices

when isMainModule:render()
