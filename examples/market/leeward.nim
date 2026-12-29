## From the loom to the lower ledge in one continuous exposure sequence.
import std/[math,os,strutils,monotimes,times,json]
import sculpt/[cinema,dynamics,surface,denoise,foley,contacts]
from ./lane import survey,gaps
import ./launch, ./descent, ./display, ./square
import ../ridge/[daybreak,brocade,passage]
from ../bell/bell import temple

when defined(thermal):
  import ./thermal, sculpt/flight
  static:doAssert not defined(hook)
  when defined(continuous):import ./pacing
  const endFrame=lastFrame
else:
  const endFrame=frames-1
when defined(hook):
  let site=listeningPerch()
  let flow:WindFn=eddy
else:
  const site=shelf
  let flow:WindFn=downdraft
let scarf=crossing(site,flow=flow)
let controlView=paramCount()>1 and paramStr(2)=="control"
let shown=if controlView:crossing(site,contact=false,flow=flow) else:scarf
let fabric=wornFinish()
var goat:Billy
var sky:Environment
var hill:Sculpture
let horizon=addr sky
const sunAxis=unit(vec3(-0.49,0.442,-0.83))
const goatFrame=157
const leaveFrame=135

proc view(t:Tick,f:ParticleFrame):MarketView =
  when defined(thermal):
    if int64(t)>=cutTick:return skyView(t)
  let s=motionTick(t).clock
  let open=scarf.opening(t,f)
  if s<1.56:return open
  # The cloth changes orientation from vertical to edge-on over the drop.
  var anchor=vec3(0,0,0)
  for i in 0..10:
    anchor=anchor+scarf.sheet.pointAt(f,0.15+0.07*i.float32,0.5).rawVec3*(1.0/11)
  let turn=ease(1.56,2.38,s)
  let curl=ease(2.42,2.91,s)-ease(2.94,3.64,s)
  let descent=ease(2.86,3.76,s)
  let unfurl=ease(1.88,2.27,s)-ease(2.37,2.79,s)
  let wide=ease(3.22,3.78,s)-ease(4.03,4.27,s)
  let follow=anchor+vec3(-0.59+0.23*curl,-0.125+0.19*descent,2.17+0.62*unfurl-1.07*curl+0.65*wide)
  let target=anchor+vec3(0,0.054-0.057*curl-0.059*descent-0.074*unfurl+0.067*(ease(2.47,2.69,s)-ease(2.78,2.91,s)),0)
  when defined(hook):
    let settle=ease(3.87,4.155,s)
    let push=ease(4.24,4.96,s)
    let pan=ease(4.04,4.21,s)
    let arc=ease(3.92,4.055,s)-ease(4.075,4.19,s)
    let lift=ease(4.22,4.36,s)-ease(4.37,4.59,s)
    let dolly=site.origin+vec3(-0.387+0.21*push,0.062,1.58+0.25*arc-0.257*pan-0.302*push)
    let gaze=site.origin+vec3(-0.058+0.067*pan-0.133*push,0.272+0.134*arc-0.155*pan-0.094*push+0.113*lift,0)
  else:
    let settle=ease(3.91,4.216,s)
    let push=ease(4.17,4.96,s)
    let arrival=ease(3.85,4.012,s)-ease(4.025,4.23,s)
    let dolly=site.origin+vec3(-0.87+0.422*push,0.056,1.77-0.367*push+0.66*arrival)
    let gaze=site.origin+vec3(-0.049,0.142-0.119*push+0.169*arrival,0)
  var eye=lerp(lerp(open.eye.rawVec3,follow,turn),dolly,settle)
  var aim=lerp(lerp(open.aim.rawVec3,target,turn),gaze,settle)
  when defined(thermal) and defined(continuous):
    (eye,aim)=driftView(t,eye,aim)
  let focus=lerp(anchor,site.origin+vec3(-0.06,0.048,0.075),settle)
  let depth=lerp(open.focus,dot(focus-eye,unit(aim-eye)),turn)
  (Point[World](eye),Point[World](aim),depth)

proc bounce(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let veil=exp(10*(dot(d.rawVec3,sunAxis)-1))
  horizon[](p,d,t)+vec3(0.85,0.697,0.566)*ease(0.19,1,d.z)+vec3(0.79,0.61,0.42)*veil

proc dress() =
  dressSquare(cliff=true)
  hill.temple(root().child("highPass",moveBy(31,-9.6,0)*stretch(6,6,6)))
  for part in hill.pieces.mitems:
    part.finish.glow=vec3(0.146,0.145,0.152)+part.finish.glow*0.04

proc market(s:var Sculpture,t:Tick) =
  if int64(t)<leaveFrame*2000:
    s.placeSquare(t,empty=int64(t)>=192000)
    for piece in hill.pieces:s.pieces.add piece
  else:
    let cam=s.camera
    s=hill
    s.tick=t
    s.camera=cam

proc shot(t:Tick):Exposure =
  let now=motionTick(t)
  let tracked=scarf.sim.sample(now)
  let (eye,aim,depth)=view(t,tracked)
  let f=if controlView:shown.sim.sample(now) else:tracked
  result=composeShot(t,eye,aim)
  let close=ease(1.84,2.87,now.clock)-ease(3.14,3.92,now.clock)
  let openingStop=4.7+1.1*close
  let stop=when defined(hook):openingStop-1.6*ease(3.54,4.05,now.clock) else:openingStop
  result.photograph(lens(36,18,stop),metres(depth))
  result.art.market(t)
  let cloth=shown.sheet.meshAt(f)
  cloth.dressWeft(shown.sheet,f)
  when defined(thermal):
    if int64(t)>=cutTick:
      let s=t.rising
      result.art.addRaptor(root().child("raptor",crossingBird(s)),strokeAt(s))
    elif int64(t)>=(when defined(continuous): 231*2000 else: span):
      let mount=root().child("ibex",moveBy(site.origin[0],site.origin[1],site.origin[2]))
      result.art.addBilly(goat,listenAgain(t),base=mount)
    elif int64(t)>=goatFrame*2000:
      result.art.animal(goat,now,cloth,site=site)
  else:
    if int64(t)>=goatFrame*2000:
      result.art.animal(goat,now,cloth,site=site)
  result.art.put(root(),"silk",cloth,fabric)
  result.art.selvedge(f,shown.sheet,flow)
  result.light.sunrise()
  when defined(hook):
    result.light.sun.energy=result.light.sun.energy*(1+0.52*ease(3.58,4.02,now.clock))
  result.light.air.vapor(now,site)
  result.light.environment=bounce
  result.light.halation=0.054
  result.light.bloom=0.034

proc plan(i:int):Take =
  take(marketWidth,4,12,3,shutter=degrees(96))

proc framing(cam:MarketView,f:ParticleFrame):array[4,float32] =
  # Project every simulation node through the same 36 mm lens as the render.
  let axis=unit((cam.aim-cam.eye).rawVec3)
  let right=unit(cross(axis,vec3(0,1,0)))
  let up=cross(right,axis)
  let tangent=0.25*(1-0.036/cam.focus)
  result=[Inf.float32,Inf.float32,-Inf.float32,-Inf.float32]
  for node in f.positions:
    let delta=node.rawVec3-cam.eye.rawVec3
    let distance=dot(delta,axis)
    if distance<=0:continue
    let x=0.5+0.28125*dot(delta,right)/(distance*tangent)
    let y=0.5-0.5*dot(delta,up)/(distance*tangent)
    result[0]=min(result[0],x)
    result[1]=min(result[1],y)
    result[2]=max(result[2],x)
    result[3]=max(result[3],y)

proc audit(folder:string) =
  dress()
  let skin=makeBilly(0.05,russet=true,winterRings=site.listening)
  let shutter=newJArray()
  let animalGaps=newJArray()
  for i in 0..<frames:
    for slice,_,t in exposureTicks(i,plan(i)):
      let now=motionTick(t)
      let f=scarf.sim.sample(now)
      let mesh=scarf.sheet.meshAt(f)
      let cam=view(t,f)
      var pair,set:Sculpture
      pair.put(root(),"rail",square.rail,fabric)
      pair.put(root(),"silk",mesh,fabric)
      let clearance=pair.surfaceGap("/rail","/silk").toFloat32
      var fold=0.005'f32
      for h in scarf.sim.foldContacts(f,metres(fold)):fold=min(fold,h.gap)
      # Include the full terrace in the audit after it has left the frame.
      set.placeSquare(t,empty=int64(t)>=192000)
      for piece in hill.pieces:set.pieces.add piece
      let space=survey(set).gaps(mesh,cam.eye,"/rack/rail")
      shutter.add %*[i,slice,int64(t),clearance,fold,space[0],space[1],framing(cam,f)]
      if int64(t)>=goatFrame*2000:
        let gaps=bodyGaps(skin,now,mesh,site)
        animalGaps.add %*[i,slice,int64(t),gaps]
  writeFile(folder/"shutter.json",$shutter)
  writeFile(folder/"surfaces.json",$animalGaps)

proc record(folder:string) =
  var stage=soundStage(Tick(span))
  let drift=stage.feet(scarf,192000,view)
  var prior=scarf.sim.sample(Tick(0))
  var source=vec3(-0.39,poleHeight,0)
  var horns:CatchTrack
  let steps=newJArray()
  let control=newJArray()
  let free=crossing(site,contact=false,flow=flow)
  for f,corrected in scarf.sim.faceSteps(Tick(start+span div 2)):
    let k=int64(f.time)
    let other=free.sim.sample(Tick(k))
    var peak,squared,delta:float32
    for j,p in f.positions:
      let dist=length(p-other.positions[j])
      peak=max(peak,dist)
      squared+=dist*dist
      delta=max(delta,length(p-prior.positions[j]))
    let diag=scarf.sim.diagnose(f)
    let i=(k-start)*2
    control.add %*[i,peak,sqrt(squared/f.positions.len.float32)]
    let (count,slip)=scarf.sim.railContact(f,source)
    var hits:array[3,int]
    if i>=0 and i<span:
      let t=Tick(i)
      let cam=view(t,f)
      let mic=listener(cam.eye,cam.aim)
      stage.flutter(t,mic,scarf.sheet,along,across,f,prior,diag,flow)
      stage.control("rail",t,slip,mic,Point[World](source))
      hits=horns.recordAnimal(stage,f,prior,t,mic,site,corrected,scarf.sim.faceHits(f,0.00001))
    var fold=0.005'f32
    for h in scarf.sim.foldContacts(f,metres(fold)):fold=min(fold,h.gap)
    steps.add %*[i,count,slip,diag.stretchByKind[structural],diag.maxPenetration,
                 hits[0],hits[1],hits[2],fold,delta,diag.maxSpeed]
    prior=f
  when defined(hook):
    writeFile(folder/"cue.json", $(%*{"strike":(site.delay-start)*2}))
  writeFile(folder/"events.json",$stage.cueSheet())
  writeFile(folder/"steps.json", $(%*{"samples":steps,"plantedDrift":drift}))
  writeFile(folder/"control.json",$control)
  when defined(thermal) and defined(continuous):
    # Keep this first angle on the ten-second scene clock for the Lead mix.
    # Check the moving camera against the panel until it rejoins the old path.
    for i in 179..195:
      for _,_,t in exposureTicks(i,plan(i)):
        let f=scarf.sim.sample(motionTick(t))
        for bound in view(t,f).framing(f):
          if not (bound in 0'f32..1'f32):
            raise newException(ValueError,"Clipped panel at frame " & $i)
  else:
    audit(folder)

when defined(thermal):
  proc coda(folder:string) =
    # Two microphones run through the cut, including half a second of handles
    # under the old ending. Never derive a sound key from a shutter slice.
    const first=228*2000
    const past=(endFrame+1)*2000
    var near,far=soundStage(Tick(past-first))
    var prior=scarf.sim.sample(motionTick(Tick(first-160)))
    let steps=newJArray()
    let poses=newJArray()
    for tick in countup(first,past-1,160):
      let t=Tick(tick)
      let k=Tick(tick-first)
      let f=scarf.sim.sample(motionTick(t))
      let diag=scarf.sim.diagnose(f)
      let close=view(Tick(min(tick,cutTick-1)),f)
      let wide=skyView(t)
      let a=listener(close.eye,close.aim)
      let b=listener(wide.eye,wide.aim)
      let ear=t.earSound
      near.flutter(k,a,scarf.sheet,along,across,f,prior,diag,flow)
      far.flutter(k,b,scarf.sheet,along,across,f,prior,diag,flow)
      near.control("ear",k,ear.speed,a,ear.source)
      far.wingSound(k,b,t.rising)
      var gap=0.005'f32
      for h in scarf.sim.foldContacts(f,metres(gap)):gap=min(gap,h.gap)
      steps.add %*[tick,diag.stretchByKind[structural],diag.maxSpeed,gap,diag.maxPenetration]
      prior=f
    writeFile(folder/"ledge.json",$near.cueSheet())
    writeFile(folder/"sky.json",$far.cueSheet())
    writeFile(folder/"steps.json",$steps)
    const firstPose=when defined(continuous):231 else:frames
    for i in firstPose..endFrame:
      for j,_,t in exposureTicks(i,plan(i)):
        let f=scarf.sim.sample(motionTick(t))
        let cam=view(t,f)
        let mid=scarf.sheet.pointAt(f,0.5,0.5).rawVec3
        let skyShot=i>=skyCut
        let centre=if skyShot:crossingBird(t.rising).translationPart else:site.origin
        let axis=unit(mid-centre)
        var front=Inf.float32
        var cameraGap=Inf.float32
        for q in f.positions:
          front=min(front,dot(q.rawVec3-centre,axis))
          cameraGap=min(cameraGap,length(q.rawVec3-cam.eye.rawVec3))
        # A separating plane bounds both triangle interiors and the fringe.
        var back=1'f32
        if skyShot:
          var bird:Sculpture
          bird.addRaptor(root().child("bird",crossingBird(t.rising)),strokeAt(t.rising))
          back= -Inf.float32
          for piece in bird.pieces:
            for v in piece.mesh.vertices:
              back=max(back,dot(apply(piece.toWorld,v).rawVec3-centre,axis))
        poses.add %*[i,j,int64(t),front-back-0.052,cameraGap,cam.framing(f)]
    writeFile(folder/"shutter.json",$poses)

proc render() =
  let args=commandLineParams()
  if args.len==0:quit "leeward folder [draft|film|control frame...]"
  createDir(args[0])
  when defined(thermal) and defined(continuous):
    if args.len==2 and args[1]=="lead":
      record(args[0])
      return
  if args.len==1:
    when defined(thermal):coda(args[0])
    else:record(args[0])
    return
  var clockMap:TimeMap
  when defined(thermal) and defined(continuous):
    if args[1]=="paced":clockMap=storyTime
  if args.len<3 or (clockMap==nil and args[1] notin ["draft","film","control"]):quit "Expected mode and frame numbers"
  let draft=args[1]=="draft"
  prepareDawn(if draft:576 else:1152,sunAxis=sunAxis)
  var studio:Studio
  studio.sunrise()
  sky=studio.environment
  dress()
  goat=makeBilly(if draft:0.183 else:0.94,russet=true,winterRings=site.listening)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  for arg in args[2..^1]:
    let i=parseInt(arg)
    if clockMap==nil:
      if i notin 0..endFrame:quit "Invalid frame"
    elif i notin 192..431:quit "Expected a paced ledge or sky frame"
    let start=getMonoTime()
    let stem=args[0]/align($i,4,'0')
    let cfg=if draft:take(512,3,12,1) else:plan(i)
    let img=expose(shot,i,cfg,finish=clean,linearPath=stem & ".lin",timeMap=clockMap)
    img.writeFrame(stem)
    echo i," ",(getMonoTime()-start).inMilliseconds," ",cfg.slices

when isMainModule:render()
