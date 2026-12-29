## Waist-up wardrobe check. Reuse each actor's actual close-up performance.
import std/math
import sculpt/[cinema,tailoring,subtext]
import ./ensemble, ./principals
from ./players import spectacles

func cyclorama(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.175,0.208,0.251)*(0.83+0.48*d.rawVec3[1])

proc fittingPose*(who:Player,t:Tick,angle:float32,note:ActingPose,stance:Stance,frame:DrapeFrame):Exposure =
  let actor = castList[who]
  let body = note.body
  result = composeShot(t,worldPoint(1.71*sin(angle),-0.074,1.71*cos(angle)),worldPoint(0,-0.21,0))
  result.photograph(lens(58,26,7.1),metres(1.66))
  result.light.illuminate(sunlight(worldDirection(-0.69,0.49,-0.51),
    vec3(1.58,2.13,2.75),degrees(9)),cyclorama,2)
  result.light.film=fmAgXPunchy
  result.light.exposure=1.19
  result.light.vignette=0.29
  # Keep the panels behind the camera orbit. Scale the emitters with
  # their distance so they subtend the same angle at the origin.
  # On reverse views turn the stage lights with the camera to keep
  # the opposite emitter out of the cyclorama.
  let orbit=arctan2(sin(angle),cos(angle))
  let rig=root().child("lights",yaw(radians(orbit*ease(1.62,2.18,abs(orbit)))))
  result.art.lightPanel(rig,"softbox",metres(1.08),metres(1.56),
    vec3(7.41,5.86,4.46),moveBy(1.52,0.64,1.28)*yaw(radians(0.84))*pitch(radians(-0.45)))
  result.art.lightPanel(rig,"bounce",metres(0.88),metres(1.46),
    vec3(1.41,1.77,2.25),moveBy(-1.52,0.008,1.12)*yaw(radians(-0.94)))
  result.art.dressPlayer(who,stance,body,frame)
  result.art.addReaction(root(),actor,body,note.mark,note.crown)
  if who==edrinVale: result.art.spectacles(root().child("cast",body.head))

proc fitting*(who:Player,t:Tick,angle:float32,frame:DrapeFrame=nil):Exposure =
  let sample=if frame==nil:drapeAt(who,t) else:frame
  let stance=fittedStance(who,t,sample)
  fittingPose(who,t,angle,direction(who,castList[who].role,t),stance,sample)

when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  let args=commandLineParams()
  if args.len<4:quit "fitting folder width samples workers [motion|locked [start] | actor:frame:degrees ...]"
  let width=parseInt(args[1])
  let cfg=take(width,parseInt(args[2]),parseInt(args[3]),height=width*6 div 5)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  createDir(args[0])
  let motion=args.len>=5 and args[4] in ["motion","locked"]
  proc render(who:Player,n:int,degrees:float32,stem:string) =
    let angle=degrees*Turn/360
    proc shot(t:Tick):Exposure=fitting(who,t,angle)
    let name=args[0]/stem
    let picture=expose(shot,n,cfg,finish=clean,linearPath=if motion:"" else:name & ".lin")
    picture.writeFrame(name)
    echo name
  if motion:
    # The three actors share the first 54 frames on the same 24 fps clock.
    const count=min(lengths[edrinVale],min(lengths[corinDace],lengths[avenSolt]))
    let start=if args.len==6:parseInt(args[5]) else:0
    if args.len>6 or start notin 0..<count:quit "Expected a start frame from 0 to 53"
    for n in start..<count:
      let pan=ease(0,count-1,n.float32)
      let angles=if args[4]=="locked":[-5'f32,-18,15]
        else:[-14'f32+31*pan,-27'f32+18*pan,12'f32+16*pan]
      for who in Player:
        render(who,n,angles[ord(who)],$ord(who) & "_" & align($n,4,'0'))
  else:
    let views=if args.len>4:args[4..^1] else: @["0:0:0","1:26:-26","2:53:24"]
    for view in views:
      let fields=view.split(':')
      if fields.len!=3:quit "Expected actor:frame:degrees"
      let id=parseInt(fields[0])
      if id notin 0..ord(high(Player)):quit "Unknown actor"
      let who=Player(id)
      let n=parseInt(fields[1])
      if n notin 0..<lengths[who]:quit "Frame outside performance"
      let angle=parseFloat(fields[2]).float32
      if not isFinite(angle):quit "Expected a finite view angle"
      render(who,n,angle,view.replace(':','_'))
