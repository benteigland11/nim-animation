## Same planted action, exposed study surface and two independent fittings.
import sculpt/[bodyaction,subtext]
import ./principals, ./passage
from ./ensemble import builds

const transfer* = performBody(true):
  plant vec3(-0.15,0,-0.07),vec3(0.14,0,0.10)
  reach 3..21,vec3(0.10,-0.54,0.79)
  grasp 23..29,4.6
  lift 30..48,vec3(0.10,0.36,0.67)
  turn 48..60,0.36
  hold 60..69
  lower 69..88
  release 91..97
  rest 98..115

const studyLength* = 120
proc rehearse*(who:Player,action=transfer,count=studyLength):Walker =
  let intent=action.actionTrack(styles[who],builds[who])
  func acting(role:Performer,t:Tick,w:WalkBeat):ActingPose =
    let focus=worldPoint(0.26+0.55*w.stance.turn,-0.62+0.74*w.stance.arms[int(action.left)].swing,1.48)
    let note=shiftFocus(focus,focus,0).directLook(role,t,expression(),Reaction(breath:0.4),pitchShare=0.72)
    w.carryStep(note,builds[who])
  prepareActor(who,blocking=intent,look=acting,motors=driveSettings(resistance=action.resistance),frameCount=count)

when isMainModule:
  import std/[os,strutils]
  import sculpt/[anatomyview,cinema,denoise]
  let args=commandLineParams()
  if args.len<3:quit "unified_study folder width workers [frames ...]"
  let width=parseInt(args[1])
  createDir(args[0])
  let cfg=take(width,2,parseInt(args[2]),height=width*9 div 16)
  let actor=rehearse(edrinVale)
  let upper=getEnv("UPPER")=="1"
  let knit=if upper:actor else:actor.dressed(streetClothes)
  let suit=if upper:actor else:actor.dressed()
  let dock=carrySphere(1).sphereCenter(actor.actor.handAnchors(transfer.phaseEnd(grasping)))
  let clean:LinearFinish=proc(image:var Image,g:Guides)=image.denoise(g)
  func sky(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].}=vec3(0.095,0.14,0.18)*(1+0.40*d.rawVec3[1])
  proc shot(t:Tick):Exposure =
    if upper:
      result=composeShot(t,worldPoint(0,1.58,7),worldPoint(0,1.39,0))
    else:
      result=composeShot(t,worldPoint(0,0.94,7),worldPoint(0,0.91,0))
    let focal=if upper:162 else:74
    result.photograph(lens(focal.float32,24,8),metres(7))
    result.light.illuminate(sunlight(worldDirection(-0.65,0.75,0.58),vec3(3.8,3.5,3.2),degrees(7)),sky,2)
    result.light.film=fmAgXPunchy
    result.light.exposure=1.23
    let base=root().child("stage",identity[Local,Local]())
    result.art.put(base,"floor",blockMesh(vec3(11,0.1,9)),enamel(vec3(0.12,0.15,0.17),0,0.78),moveBy(0,-0.05,0))
    result.art.put(base,"wall",blockMesh(vec3(12,6,0.1)),enamel(vec3(0.06,0.095,0.125),0,0.83),moveBy(0,2,-1.8))
    let sample=actor.free.sampleHuman(t)
    let grip=carrySphere(transfer.closureAt(t))
    let load=dock+(grip.sphereCenter(sample.hands)-dock)*transfer.closureAt(t)
    let brass=enamel(vec3(0.90,0.43,0.06),0.55,0.33)
    for i in 0..(if upper:1 else:2):
      let angle=if upper:[-0.28'f32,-1.33][i] else: -1.41'f32
      let x=if upper:[-0.42'f32,0.61][i] else:(i-1).float32*1.20+0.19
      let site=root().child("view" & $i,moveBy(x,0,0)*yaw(radians(angle)))
      let h=dock[1]-0.036
      result.art.put(site,"pedestal",blockMesh(vec3(0.045,h,0.045)),enamel(vec3(0.15,0.19,0.23),0,0.58),moveBy(dock[0],h/2,dock[2]))
      result.art.put(site,"weight",ball(0.036,24,18),brass,translation[Local,Local](load))
      if upper or i==0:
        let clay=enamel(vec3(0.28,0.50,0.55),0,0.75)
        let note=actor.actingAt(t)
        result.art.put(site,"surface",actor.free.studySkin(t,vale,note),clay)
        result.art.addFootwear(site,sample.beat,clay,clay,clay)
        result.art.walkingHands(site,sample.beat,sample.hands,clay,grip,trouserGuard=false)
      else:
        result.art.dressWalker(site,edrinVale,t,if i==1:knit else:suit,grip=grip)
  var selected:set[0..studyLength-1]
  for i in 3..<args.len:selected.incl(parseInt(args[i]))
  for n in 0..<studyLength:
    if selected!={} and n notin selected:continue
    let name=args[0]/align($n,4,'0')
    let frame=expose(shot,n,cfg,finish=clean,linearPath=if n in [0,29,60,119]:name & ".lin" else:"")
    frame.writeFrame(name)
    echo name
