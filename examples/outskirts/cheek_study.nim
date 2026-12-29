## One controlled change of attention, followed by a smile and release.
import std/strutils
import sculpt/[cheeks,cinema,living]
import ./principals, ./tovin, ./holds

let players* = [castList[corinDace],tovinRell,castList[edrinVale]]
const names* = ["corin","tovin","vale"]

func attention*(role:Performer,t:Tick):ActingPose =
  let sec=int64(t).float32/48000
  let smile=beat(0.81,1.21,1.44,2.04,sec)
  let look=shiftFocus(worldPoint(0.50,0,1.10),worldPoint(-0.31,0.038,1.10),
    0.16,lag=0.09,turn=0.24,follow=0.75)
  look.directLook(role,t,expression(blink=blinkAt(sec,0.205,0.17),
    smile=0.57*smile,narrow=0.29*smile),bank= -0.028*smile).mouthCorners(0.085*smile,0.026*smile)

proc performance*(actor:CastFace,material=naturalCheeks):CheekTake =
  actor.cheekPerformance(attention,Tick(-2000),Tick(120000),material)

proc study*(take:CheekTake,t:Tick,enabled=true,coupling=naturalCoupling):Exposure =
  result=portraitStage(t,-1,true)
  result.photograph(lens(86,14.2,6.3),metres(1.005))
  result.art.addCheeks(root(),take,t,enabled,coupling)

proc compare*(take:CheekTake,t:Tick,transferOnly=false,reference:CheekTake=nil):Exposure =
  result=take.study(t)
  let control=if reference!=nil:reference.study(t)
              else:take.study(t,transferOnly,default(FacialCoupling))
  let scale=if reference!=nil:metres(0.00065)
            elif transferOnly:metres(0.001) else:metres(0.002)
  result.light=atelier()
  result.light.aperture=0
  result.light.bloom=0
  result.light.horizon=vec3(0.012,0.019,0.028)
  result.light.key=vec3(1.55,1.65,1.75)
  result.light.keyDir=unit(vec3(-0.45,0.57,0.87))
  var parts:seq[Piece]
  for i,p in result.art.pieces:
    let id=p.id.string
    var part=p
    if id.endsWith("/face"):
      let base=control.art.pieces[i]
      doAssert base.id.string==id and base.toWorld==p.toWorld
      part.mesh=travelMap(base.mesh,p.mesh,scale)
      part.finish=enamel(vec3(0.134,0.163,0.20),0,0.91).coated(shader=travelDye)
    elif id.endsWith("/brows") or id.endsWith("/lashes"):
      part.finish=enamel(vec3(0.018,0.027,0.043),0,0.9)
    elif not (id.endsWith("/eye0") or id.endsWith("/eye1")):continue
    parts.add part
  result.art.pieces=parts

when isMainModule:
  import std/os
  import sculpt/denoise
  let args=commandLineParams()
  if args.len<5:quit "cheek_study DIR ACTOR WIDTH SPP WORKERS [FRAME ...]"
  let index=names.find(args[1])
  if index<0:quit "Expected " & names.join(", ")
  let feedback=getEnv("FEEDBACK")=="1"
  let original=getEnv("ONE_WAY")=="1" or getEnv("PAD_ONLY")=="1"
  let baked=performance(players[index],if original and not feedback:feedForwardCheeks else:naturalCheeks)
  let reference=if feedback:performance(players[index],feedForwardCheeks) else:nil
  let active=getEnv("CONTROL")!="1"
  let mapping=getEnv("TRAVEL")=="1" or feedback
  let transferOnly=getEnv("TRANSFER")=="1"
  let response=if getEnv("PAD_ONLY")=="1":default(FacialCoupling) else:naturalCoupling
  proc shot(t:Tick):Exposure=
    if mapping or transferOnly:compare(baked,t,transferOnly,reference)
    else:study(baked,t,active,response)
  let width=parseInt(args[2])
  let cfg=take(width,parseInt(args[3]),parseInt(args[4]),height=width*9 div 10)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  createDir(args[0])
  for k in 0..<(if args.len==5:60 else:args.len-5):
    let frame=if args.len==5:k else:parseInt(args[k+5])
    if frame notin 0..59:quit "Expected frames 0..59"
    let stem=args[0]/(args[1] & "-" & align($frame,4,'0'))
    let img=expose(shot,frame,cfg,finish=(if mapping or transferOnly:nil else:clean),
      linearPath=if getEnv("KEEP_LINEAR")=="1":stem & ".lin" else:"")
    img.writeFrame(stem)
    echo stem
