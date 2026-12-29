## A fixed lens and shared styling isolate the geometry of the fitted cast.
import sculpt/cinema
when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
import ./adult, ./womenswear, ./holds

const styling* = faceDesign(tint=vec3(0.68,0.60,0.56),haircut=hairPlan(highBun))

proc testFace(who:Woman):CastFace =
  template audition(i:static[Woman]):CastFace =
    newFace(faceCards[i].matchedStyling(styling),femaleAdult)
  case who
  of Woman.miraSen:audition(Woman.miraSen)
  of Woman.lenaHart:audition(Woman.lenaHart)
  of Woman.inesVale:audition(Woman.inesVale)

proc castingPortrait*(actor:CastFace,t:Tick,mode:string):Exposure =
  let angle=case mode
    of "cast": -0.37'f32
    of "profile": -1.41'f32
    of "matched","smile","blink":0.07'f32
    else:raise newException(ValueError,"Unknown view")
  result=portraitStage(t,-1,true)
  result.photograph(lens(86,22.8,8),metres(1.01))
  let site=root().child("performer",moveBy(if mode=="profile":0.018'f32 else:0'f32,-0.012,0)*yaw(radians(angle)))
  let mark=worldPoint(0.06,0,1.5)
  let pose=case mode
    of "smile":expression(smile=0.64,jaw=0.14,narrow=0.23)
    of "blink":expression(blink=1)
    else:expression()
  let note=shiftFocus(mark,mark,0,follow=0).directLook(actor.role,t,pose)
  result.art.addReaction(site,actor,note.body,site.worldPoint(Point[Local](note.mark.rawVec3)),note.crown)

when isMainModule:
  if paramCount()<5:quit "face_range DIR WIDTH SPP ACTOR matched|cast|profile|smile|blink ..."
  let dir=paramStr(1)
  createDir(dir)
  let w=parseInt(paramStr(2))
  let cfg=take(w,parseInt(paramStr(3)),5,height=w*6 div 5)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  let who=Woman(parseInt(paramStr(4)))
  for j in 5..paramCount():
    let mode=paramStr(j)
    let actor=if mode=="cast":who.model(20000).face else:testFace(who)
    proc shot(t:Tick):Exposure=actor.castingPortrait(t,mode)
    let stem=dir/(mode & $who.ord)
    expose(shot,0,cfg,finish=clean).writeFrame(stem)
    echo stem
