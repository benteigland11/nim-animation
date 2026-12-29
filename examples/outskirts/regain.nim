## Resume the journey. One shove and one walking intention per actor.
import sculpt/recovery
import ./passage, ./principals, ./steady
from ./ensemble import builds

const
  durationFrames* = 144
  stopTick* = Tick(2000*durationFrames)
  onward* = [walkOn(loose),walkOn(proper),walkOn(slouchy)]

proc resumeStudy*(who:Player):tuple[take:BalanceTake,path:Continuation] =
  let push:PushTrack=case who
    of edrinVale:impulse
    of corinDace:sideways
    of avenSolt:backward
  let take=recoverArticulated(push,stopTick,styles[who],builds[who],close=regroup())
  (take,take.continueFrom(styles[who],onward[who.ord]))

proc returningActor*(who:Player):Walker =
  let (take,path)=resumeStudy(who)
  func motion(t:Tick):WalkBeat=path.continuedBeat(t)
  steadyActor(who,take,motion,durationFrames)

import std/[os,math,strutils]
import sculpt/[cinema,denoise,anatomyview]

proc renderReturn*(who:Player,rig:Walker,args:seq[string],
                   azimuth=[-0.99'f32,0.41,1.03][who.ord],upperBody=false,formStudy=false,showShirtArms=false) =
  let width=parseInt(args[2])
  let cfg=take(width,2,parseInt(args[3]),height=width*3 div 2)
  let stage=blockMesh(vec3(22,0.1,22))
  let slab=blockMesh(vec3(0.748,0.024,0.748),bevel=metres(0.0008))
  let wall=blockMesh(vec3(18,5,0.1))
  let seam=blockMesh(vec3(0.008,5,0.012))
  func sky(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
    vec3(0.16,0.20,0.26)*(1+0.4*d.rawVec3[1])
  proc shot(t:Tick):Exposure =
    # Dolly along the stage. The tiled floor stays fixed in world space.
    var focus:Vec3
    for j in -12..12:
      focus=focus+rig.beatAt(Tick(clamp(int64(t)+j*2000,0'i64,int64(stopTick)))).gait.pelvis*0.04
    # Leave room for the hands during a large forward recovery reach.
    var lead=0'f32
    for j in -5..5:
      let arms=rig.beatAt(Tick(clamp(int64(t)+j*2000,0'i64,int64(stopTick)))).stance.arms
      lead+=ease(0.44,0.89,max(arms[0].swing,arms[1].swing))*(0.18/11)
    let x=cos(azimuth)*focus[0]+sin(azimuth)*(focus[2]+lead)
    let z=cos(azimuth)*focus[2]-sin(azimuth)*focus[0]
    if upperBody:
      result=composeShot(t,worldPoint(x,1.50,7+z),worldPoint(x,1.33,z))
      result.photograph(lens(113,24,8),metres(7))
    else:
      result=composeShot(t,worldPoint(x,1.23,7+z),worldPoint(x,0.94,z))
      result.photograph(lens(69,24,8),metres(7))
    result.light.illuminate(sunlight(worldDirection(-0.62,0.79,0.56),vec3(3.4,3.23,3.0),degrees(8)),sky,2)
    result.light.film=fmAgXPunchy
    result.light.exposure=1.24
    let base=root().child("studio",identity[Local,Local]())
    result.art.put(base,"base",stage,enamel(vec3(0.033,0.048,0.068),0,0.7),moveBy(0,-0.052,0))
    let wallZ=if cos(azimuth) < -0.5: -7.5'f32 else: -1.5'f32
    result.art.put(base,"wall",wall,enamel(vec3(0.085,0.135,0.182),0,0.82),moveBy(0,2,wallZ))
    for i in -5..5:
      result.art.put(base,"joint" & $i,seam,enamel(vec3(0.052,0.085,0.125),0,0.9),
        moveBy(1.37*i.float32+0.46,2,wallZ+0.053))
    for i in -8..8:
      for j in -2..8:
        let tone=0.97+0.03*cos(i.float32*9+j.float32*7)
        result.art.put(base,"stone" & $i & "_" & $j,slab,
          enamel(vec3(0.155,0.18,0.205)*tone,0,0.71),moveBy(i.float32*0.75,-0.012,j.float32*0.75))
    let site=root().child("performer",yaw(radians(azimuth)))
    if formStudy:
      result.art.studyHuman(site,t,rig.free,castList[who].role,rig.actingAt(t))
    else:result.art.dressWalker(site,who,t,rig,showShirtArms=showShirtArms)
  let clean:LinearFinish=proc(image:var Image,g:Guides)=image.denoise(g)
  createDir(args[0])
  var selected:set[0..durationFrames-1]
  for i in 4..<args.len:selected.incl(parseInt(args[i]))
  for n in 0..<durationFrames:
    if selected!={} and n notin selected:continue
    let name=args[0]/align($n,4,'0')
    let frame=expose(shot,n,cfg,finish=clean,linearPath=if n in [0,20,35,51,62,72,87,110,143]:name & ".lin" else:"")
    frame.writeFrame(name)
    echo name

when isMainModule:
  let args=commandLineParams()
  if args.len<4:quit "regain folder actor width workers [frames]"
  let who=Player(parseInt(args[1]))
  renderReturn(who,returningActor(who),args)
