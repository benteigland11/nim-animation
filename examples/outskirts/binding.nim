## Same lighting as the neutral cast. A fifth identity uses only newFace.
when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
import sculpt/[cinema,subtext]
import ./holds, ./principals, ./tovin

let understudy* = newFace(FaceShape(jaw: -0.68,chin:0.65,angular: -0.65,
  hollow: -0.82,cheekbones:0.76,noseTip: -0.56,noseWidth: -0.65,
  lip: -0.45,lowerLip:0.34,asymmetry: -0.56,underEye:0.47),
  style=sidePart,stubbleMm=0.35,lidLift=[0.19'f32,0.16'f32])

let company* = [castList[edrinVale],castList[corinDace],castList[avenSolt],
  tovinRell,understudy]
const labels* = ["vale","corin","solt","tovin","understudy"]

func reactionAt*(actor:CastFace,i:int,t:Tick):ActingPose =
  let sec=int64(t).float32/48000
  let side=if i mod 2==0:1'f32 else: -1'f32
  let delay=[0.36'f32,0.09,0.62,0.21,0.4][i]
  let at=sec-delay
  let glance=shiftFocus(worldPoint(0.42*side,-0.16,1.37),
    worldPoint(-0.09*side,0.056,1.45),delay,follow=0.58,turn=0.61)
  let read=beat(0.16,0.58,0.77,1.41,at)
  let hold=beat(0.37,0.99,1.24,1.94,at)
  let strength=[-0.36'f32,0.66,-0.29,0.38,0.58][i]
  let blink=blinkAt(sec,([12,29,19,36,15][i].float32-2)/24,0.20)
  var e=expression(blink=blink,narrow=0.19*hold,concern=0.21*read,
    jaw=[0.033'f32,0.027,0.078,0.012,0.030][i]*read,press=0.15*hold,smile=max(0'f32,strength)*0.29*hold)
  e[outerL]=read*0.29
  result=glance.directLook(actor.role,t,e,Reaction(breath:0.24*read),
    pitchOffset=0.049*(1-read)-0.052*hold,bank=side*0.034*hold)
  result=result.mouthCorners(hold*strength,read*strength*0.52)

proc recognitionBeat*(i:int,t:Tick):Exposure =
  ## A familiar face in the crowd. One performance, no role-specific cues.
  let actor=company[i]
  let role=actor.role
  let look=shiftFocus(worldPoint(0.11,-0.085,1.4),worldPoint(-0.31,0.042,1.3),
                      0.16,follow=0.48,turn=0.49)
  func gesture(at:Tick):ActingPose =
    let sec=int64(at).float32/48000
    let see=beat(0.15,0.56,0.63,1.04,sec)
    let smile=beat(0.35,0.91,1.11,1.87,sec)
    let eyes=beat(0.45,0.85,1.15,1.73,sec)
    let face=expression(blink=blinkAt(sec,1.41),concern=0.26*see,
      smile=0.60*smile,narrow=0.46*eyes,press=0.12*smile)
    result=look.directLook(role,at,face,bank=0.045*smile,pitchOffset=0.046*(1-see))
    result=result.mouthCorners(0.52*smile,0.15*smile)
  let pose=gesture.followThrough(role,t)
  result=portraitStage(t,-1,true)
  result.art.addReaction(root(),actor,pose.body,pose.mark,pose.crown)

proc fittingShot*(i:int,t:Tick,still=false):Exposure =
  let actor=company[i]
  let side=if still or i mod 2==1: -1'f32 else:1'f32
  result=portraitStage(t,side,still)
  let mark=worldPoint(-0.237,0.012,1.41)
  let pose=if still:shiftFocus(mark,mark,0,follow=0.71).directLook(actor.role,t,expression())
           else:reactionAt(actor,i,t)
  result.art.addReaction(root(),actor,pose.body,pose.mark,pose.crown)

when isMainModule:
  let args=commandLineParams()
  if args.len<5:quit "binding DIRECTORY WIDTH SPP WORKERS ACTOR [FRAME ...]"
  let width=parseInt(args[1])
  let cfg=take(width,parseInt(args[2]),parseInt(args[3]),height=width*3 div 4)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  let still=getEnv("STILL")=="1"
  let i=labels.find(args[4])
  if i<0:quit "Unknown actor"
  let actor=company[i]
  let fit=actor.role.anatomy
  for side in fit.side:
    let lid=side.lidSection(side.eye[0])
    echo labels[i]," aperture (mm) ",(lid.upper-lid.lower)*1000," mobility ",side.mobility
  let recognize=getEnv("RECOGNIZE")=="1"
  proc shot(t:Tick):Exposure =
    if recognize:recognitionBeat(i,t) else:fittingShot(i,t,still)
  createDir(args[0]/labels[i])
  for j in 0..<(if args.len==5:48 else:args.len-5):
    let frame=if args.len==5:j else:parseInt(args[j+5])
    let base=args[0]/labels[i]/align($frame,4,'0')
    let picture=expose(shot,frame,cfg,finish=clean,linearPath=if still or recognize:base & ".lin" else:"")
    picture.writeFrame(base)
    echo labels[i]," ",frame
