## Put a new identity through the existing lighting and performance studies.
import std/[os,strutils]
import sculpt/[cinema,casting,denoise]
import ./skin_study, ./cheek_study

proc renderAudition*(actor:CastFace,args=commandLineParams()) =
  if args.len<5:quit "audition DIR WIDTH SPP WORKERS wide|lights|take [FRAME ...]"
  let width=parseInt(args[1])
  let mode=args[4]
  let cfg=take(width,parseInt(args[2]),parseInt(args[3]),
    height=if mode=="wide":width*6 div 5 else:width*9 div 10)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  createDir(args[0])
  template shoot(stem:string,frame:int,body:untyped) =
    block:
      let output=args[0]/stem
      proc shot(t {.inject.}:Tick):Exposure=body
      expose(shot,frame,cfg,finish=clean,
        linearPath=if mode=="take":"" else:output & ".lin").writeFrame(output)
      echo output
  case mode
  of "wide","lights":
    for light in Condition:
      if mode=="wide" and light!=overcast:continue
      shoot(mode & "-" & $light,0):actor.portrait(Tick(0),light,mode=="wide")
  of "take":
    let baked=actor.performance()
    for i in 0..<(if args.len==5:60 else:args.len-5):
      let k=if args.len==5:i else:parseInt(args[i+5])
      if k notin 0..59:quit "Expected frames 0..59"
      shoot("frame-" & align($k,4,'0'),k):baked.study(t)
  else:quit "Expected wide, lights or take"

