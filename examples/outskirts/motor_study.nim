## Effort and resistance. One reach and one clock across all three fittings.
import sculpt/[skeletaldynamics,cinema,subtext]
import ./principals, ./passage
from ./ensemble import builds

type Trial* = enum passiveArms, freeReach, loadedReach

func handLoad*(t:Tick):HandForces =
  template frame(n:static[int]):Tick=Tick(2000*n)
  forceScore t:
    leftHand frame(36),frame(42),frame(58),frame(61),vec3(0,-32,0)

func reaching*(t:Tick):WalkBeat =
  let f=int64(t).float32/2000
  let x=ease(8,31,f)*ease(88,68,f)
  let stance=Stance(incline:0.026+0.052*x,turn: -0.09*x,
    shoulders:[shoulderPose(0,0),shoulderPose(0.055*x,0.12*x)],
    arms:[ArmPose(swing: -0.13-0.06*x,carry:0.14,outward:0.07),
          ArmPose(swing: -0.11+1.12*x,flexion:0.30*x,carry:0.14-0.12*x,outward:0.09)])
  styles[edrinVale].plantedBeat([vec3(-0.14,0,-0.08),vec3(0.14,0,0.10)],
    stance,0.5,0.021,0.012)

proc studyRig*(trial:Trial):Walker =
  func acting(role:Performer,t:Tick,w:WalkBeat):ActingPose =
    let look=worldPoint(0.21,-0.33,1.86)
    let f=int64(t).float32/2000
    let blink=beat(0.46,0.55,0.60,0.74,f/24)
    let face=expression().accent(blink,(closeL,1'f32),(closeR,1'f32))
    let note=shiftFocus(look,look,0).directLook(role,t,face,Reaction(breath:0.4))
    w.carryStep(note,builds[edrinVale])
  let settings=case trial
    of passiveArms:driveSettings(armDrive=0)
    of freeReach:driveSettings()
    of loadedReach:driveSettings(resistance=handLoad)
  prepareWalk(edrinVale,streetClothes,blocking=reaching,look=acting,motors=settings)

when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  import ./actions
  let args=commandLineParams()
  if args.len<4:quit "motor_study folder width workers passiveArms|freeReach|loadedReach|cast|walk [frame ...]"
  createDir(args[0])
  let width=parseInt(args[1])
  let mode=args[3]
  let comparison=mode notin ["cast","walk"]
  let cfg=take(width,2,parseInt(args[2]),height=if comparison:width*3 div 2 else:width div 2)
  var rigs:Company
  if comparison:
    rigs[edrinVale]=studyRig(parseEnum[Trial](mode))
  else:
    for who in Player:
      rigs[who]=if mode=="cast":rehearsal(who,who,motors=driveSettings())
                else:prepareWalk(who,streetClothes,manners[who],motors=driveSettings())
  func sky(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
    vec3(0.12,0.16,0.21)*(1+0.40*d.rawVec3[1])
  proc shot(t:Tick):Exposure =
    if not comparison:return passage(rigs,t,stationary=mode=="cast")
    result=composeShot(t,worldPoint(0,1.10,7),worldPoint(0,0.95,0))
    result.photograph(lens(74,24,8),metres(7))
    result.light.illuminate(sunlight(worldDirection(-0.65,0.75,0.58),vec3(3.8,3.5,3.2),degrees(7)),sky,2)
    result.light.film=fmAgXPunchy
    result.light.exposure=1.24
    let base=root().child("stage",identity[Local,Local]())
    result.art.put(base,"floor",blockMesh(vec3(11,0.1,9)),enamel(vec3(0.12,0.15,0.17),0,0.78),moveBy(0,-0.05,0))
    result.art.put(base,"wall",blockMesh(vec3(12,6,0.1)),enamel(vec3(0.06,0.095,0.125),0,0.83),moveBy(0,2,-1.8))
    let site=root().child("view",moveBy(0.14,0,0)*yaw(radians(-1.00)))
    result.art.dressWalker(site,edrinVale,t,rigs[edrinVale])
  let clean:LinearFinish=proc(image:var Image,g:Guides)=image.denoise(g)
  var selected:set[0..frames-1]
  for i in 4..<args.len:selected.incl(parseInt(args[i]))
  for n in 0..<frames:
    if selected!={} and n notin selected:continue
    let name=args[0]/align($n,4,'0')
    let frame=expose(shot,n,cfg,finish=clean,linearPath=if n in [0,33,49,64,95]:name & ".lin" else:"")
    frame.writeFrame(name)
    echo name
