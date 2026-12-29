## One performer and walk. Fit a fresh pattern for each change.
import std/[os,strutils]
import sculpt/[cinema,denoise]
import ./[eden,womenswear,collection]

const sample=Woman.miraSen
let folder=paramStr(1)
let width=getEnv("WIDTH","452").parseInt
let samples=getEnv("SPP","8").parseInt
let frame=getEnv("FRAME","14").parseInt
let cut=parseEnum[EdenCut](getEnv("CUT","sleek"))
var form=forms[sample]
form.style.grade=form.style.grade.withBustResponse(responses[sample])
let actor=walkingModel(edenReed(cut,getEnv("HAIRS","21000").parseInt),form,vec3(0.51,0.279,0.192))
let walk=actor.walkModel(intentions[sample],frame+6)
let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
createDir(folder)
for i in 2..paramCount():
  let key=paramStr(i)
  let fit=case key
    of "cardigan":walk.fitOutfit(plumCardigan)
    of "field":walk.fitOutfit(oliveField)
    of "shorts":walk.fitOutfit(fromRack("jersey/sand/trainers/pine@short/midThigh").changePieces(fit=knitFit))
    of "suit":walk.fitOutfit(graphiteSuit)
    elif key.startsWith("day-"):walk.fitOutfit(parseEnum[DayStyle](key[4..^1]).daytime)
    else:walk.fitOutfit(parseEnum[SummerStyle](key).summerLook)
  for view in getEnv("VIEWS","front,portrait").split(','):
    let close=view=="portrait"
    let angle=case view
      of "portrait": -0.16'f32
      of "front":0.25'f32
      of "side":1.52'f32
      of "back":2.93'f32
      else:quit "Expected front, portrait, side or back"
    proc shot(t:Tick):Exposure=fit.fittingView(t,angle,close)
    let cfg=take(width,samples,4,height=if close:width*6 div 5 else:width*3 div 2)
    let name=folder/(key & "-" & view)
    expose(shot,frame,cfg,finish=clean).writeFrame(name)
    echo name
