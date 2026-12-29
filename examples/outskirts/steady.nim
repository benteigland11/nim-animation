## Same acting rig as West Hall. Only external forces are authored.
import sculpt/[recovery,subtext]
import ./passage, ./principals
from ./ensemble import builds

template frame(n:static[int]):Tick=Tick(2000*n)

func impulse*(t:Tick):Vec3 =
  shoveScore t:
    push frame(12),frame(13),frame(15),frame(16),vec3(0,0,460)

func sideways*(t:Tick):Vec3 =
  shoveScore t:
    push frame(26),frame(27),frame(29),frame(30),vec3(338,0,0)

func backward*(t:Tick):Vec3 =
  shoveScore t:
    push frame(41),frame(42),frame(44),frame(45),vec3(0,0,-300)

proc balanceStudy*(who:Player,locked=false,articulated=false,feedback=true):BalanceTake =
  let disturbance:PushTrack=case who
    of edrinVale:impulse
    of corinDace:sideways
    of avenSolt:backward
  let rules=balanceRules(maxSteps=if locked:0 else:4)
  if articulated:
    return recoverArticulated(disturbance,frame(frames),styles[who],builds[who],
                              rules,actorMass,feedback=feedback)
  recoverBalance(disturbance,frame(frames),rules)

proc steadyBody*(who:Player,take:BalanceTake,motion:BodyTrack=nil,frameCount=frames):Walker =
  func path(t:Tick):WalkBeat=
    if motion==nil:take.recoveryBeat(styles[who],t) else:motion(t)
  func acting(role:Performer,t:Tick,w:WalkBeat):ActingPose =
    let f=take.balanceAt(t)
    let focus=worldPoint(0.3*w.stance.turn,-0.13-0.32*f.response.float32,2.2)
    let startled=clamp(f.response.float32*1.5,0'f32,1'f32)
    let face=expression().accent(startled,(innerR,0.4'f32),(innerL,0.4'f32))
    let note=shiftFocus(focus,focus,0).directLook(role,t,face,
      Reaction(breath:0.35+0.28*startled),bank=w.stance.bank*0.45)
    w.carryStep(note,builds[who])
  prepareActor(who,blocking=path,look=acting,motors=take.recoveryMotors,frameCount=frameCount)

proc steadyActor*(who:Player,take:BalanceTake,motion:BodyTrack=nil,frameCount=frames):Walker =
  steadyBody(who,take,motion,frameCount).dressed(streetClothes)

when isMainModule:
  import std/[os,strutils]
  import sculpt/[cinema,denoise]
  let args=commandLineParams()
  if args.len<4:quit "steady folder width workers locked|recover|cast|inertia|ensemble|isolated [frames]"
  let mode=args[3]
  if mode notin ["locked","recover","cast","inertia","ensemble","isolated"]:quit "Unknown study"
  createDir(args[0])
  let width=parseInt(args[1])
  let company=mode in ["cast","ensemble"]
  let cfg=take(width,2,parseInt(args[2]),height=if company:width div 2 else:width*3 div 2)
  var rigs:Company
  var stop=frames-1
  for who in Player:
    if company or who==edrinVale:
      let study=balanceStudy(who,mode=="locked",mode in ["inertia","ensemble","isolated"],mode!="isolated")
      stop=min(stop,int(int64(study.lastBalanceTick) div 2000))
      rigs[who]=steadyActor(who,study)
  func sky(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
    vec3(0.12,0.16,0.21)*(1+0.40*d.rawVec3[1])
  proc shot(t:Tick):Exposure =
    result=composeShot(t,worldPoint(0,1.10,7),worldPoint(0,0.95,0))
    result.photograph(lens((if company:72 else:63),24,8),metres(7))
    result.light.illuminate(sunlight(worldDirection(-0.65,0.75,0.58),vec3(3.8,3.5,3.2),degrees(7)),sky,2)
    result.light.film=fmAgXPunchy
    result.light.exposure=1.24
    let base=root().child("stage",identity[Local,Local]())
    result.art.put(base,"floor",blockMesh(vec3(11,0.1,9)),enamel(vec3(0.12,0.15,0.17),0,0.78),moveBy(0,-0.05,0))
    result.art.put(base,"wall",blockMesh(vec3(12,6,0.1)),enamel(vec3(0.06,0.095,0.125),0,0.83),moveBy(0,2,-1.8))
    for who in Player:
      if not company and who!=edrinVale:continue
      let x=if company:[-1.41'f32,-0.18,1.46][who.ord] else:0.375'f32
      let angle=if company:[0.89'f32,0.08,0.84][who.ord] else: -1.15'f32
      let site=root().child("stage" & $who,moveBy(x,0,0)*yaw(radians(angle)))
      result.art.dressWalker(site,who,t,rigs[who])
  let clean:LinearFinish=proc(image:var Image,g:Guides)=image.denoise(g)
  var selected:set[0..frames-1]
  for i in 4..<args.len:selected.incl(parseInt(args[i]))
  for n in 0..stop:
    if selected!={} and n notin selected:continue
    let name=args[0]/align($n,4,'0')
    let frame=expose(shot,n,cfg,finish=clean,linearPath=if n in [0,19,23,33,51,stop]:name & ".lin" else:"")
    frame.writeFrame(name)
    echo name
