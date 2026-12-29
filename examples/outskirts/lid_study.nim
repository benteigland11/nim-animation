## Fixed camera and mark. All faces perform exactly the same control take.
import sculpt/[casting,cinema]
import ./eye_study

func lidPose*(t:Tick):Expression =
  let sec=int64(t).float32/48000
  let read=beat(0.19,0.71,0.91,1.39,sec)
  expression(narrow=0.52*read,smile=0.19*read,blink=blinkAt(sec,1.56,0.242))

proc lidStudy*(actor:CastFace,t:Tick):Exposure =
  actor.studyEyes(daylight,t,lidPose(t))

when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  import ./binding
  let args=commandLineParams()
  if args.len<5:quit "lid_study DIR WIDTH SPP WORKERS ACTOR [FRAME ...]"
  let index=labels.find(args[4])
  if index<0:quit "Expected one of " & labels.join(", ")
  let width=parseInt(args[1])
  let cfg=take(width,parseInt(args[2]),parseInt(args[3]),height=width div 3)
  let actor=if getEnv("PLAIN_LIDS")=="1":company[index].withLids(lidProfile(0,0))
            else:company[index]
  proc shot(t:Tick):Exposure=actor.lidStudy(t)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  createDir(args[0])
  for k in 0..<(if args.len==5:60 else:args.len-5):
    let frame=if args.len==5:k else:parseInt(args[k+5])
    if frame notin 0..59:quit "Expected frames 0..59"
    let stem=args[0]/(args[4] & "-" & align($frame,4,'0'))
    let img=expose(shot,frame,cfg,finish=clean,
      linearPath=if getEnv("KEEP_LINEAR")=="1":stem & ".lin" else:"")
    img.writeFrame(stem)
    echo stem
