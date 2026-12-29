## Direct the cameras in scene time. The performance is independent of coverage.
import ./direction
import film/direct
import ../outskirts/[quiet,records]
export direction,direct
when isMainModule:
  import std/[os,strutils,json]
  import sculpt/denoise

func readingAt*(score:StageScore,actor:Role,tick:int):Reading =
  let p=score.poseAt(actor,tick)
  let her=actor==archivist
  let side=if her: -1'f32 else: 1'f32
  let tilt=(if her: -0.013'f32 else: 0.096'f32)+0.084*p.nod+0.039*p.glance-0.024*p.breath
  let turn=side*(0.259-0.044*p.glance+0.019*p.nod)
  result.her=her
  result.emotion=p.face
  result.head=moveBy(0,0.0028*p.breath-0.003*p.nod,0)*yaw(radians(turn))*
    pitch(radians(tilt))*roll(radians(side*(-0.021+0.022*p.nod)))*moveBy(0,0.106,0)
  result.target=worldPoint(side*(0.33-0.18*p.glance),
    (if her:0.064'f32 else: -0.151'f32)-0.35*p.glance,1.19)

proc portrait(score:StageScore,role:Role,t:Tick):Exposure =
  let reading=score.readingAt(role,int(t))
  closeUp(t,reading,reading.emotion[breatheL])

func drawerTime*(score:StageScore,t:Tick):Tick =
  Tick(int(t)-score.atMark("drawerJump")+98*frameTicks)

proc drawer*(score:StageScore,t:Tick):Exposure =
  let local=score.drawerTime(t)
  insertCamera(t,local,local,local)

template directTake(version,moveCut:static int):untyped =
  block:
    const
      script=cuts[version]
      change=script.atMark("takeBreath") div frameTicks+moveCut
      listen=script.atMark("reaction") div frameTicks
      hand=script.atMark("insertShot") div frameTicks
      finish=script.duration div frameTicks
    proc first(t:Tick):Exposure = portrait(script,professor,t)
    proc reverseShot(t:Tick):Exposure = portrait(script,archivist,t)
    proc tool(t:Tick):Exposure = drawer(script,t)
    reel(Composition,24):
      clip valeAngle, first, frames(change), profile(6,1)
      clip corinAngle, reverseShot, frames(listen-change), profile(6,1), frame(change), frames(finish)
      clip reactionAngle, first, frames(hand-listen), profile(6,1), frame(listen), frames(finish)
      clip driver, tool, frames(finish-hand), profile(6,1), frame(hand), frames(finish)

let edits* = [directTake(0,0),directTake(1,0),directTake(0,6)]
func settings*(score:StageScore,f:int,width=384):Take =
  let local=int(score.drawerTime(Tick(f*frameTicks))) div frameTicks
  if local>=90:
    result=recordsTake(local,width,5,6)
    result.samples=if result.slices==1:6 else:2
  else: result=take(width,6,6,height=width*5 div 12)

when isMainModule:
  proc finishImage(image:var Image,g:Guides) =
    for c in image.rgba.mitems:
      for k in 0..2: c[k]=min(18'f32,c[k])
    image.denoise(g)
  if paramCount()<3: quit "rehearse DIR VERSION FRAME [FRAME ...]",2
  let dir=paramStr(1)
  let version=parseInt(paramStr(2))
  let movie=edits[version]
  let score=cuts[ord(version==1)]
  createDir(dir)
  for arg in 3..paramCount():
    let f=parseInt(paramStr(arg))
    let t=f*frameTicks
    let pos=movie.plan.index.locate(FilmFrame(f))
    doAssert int(pos.local)==f
    let cfg=score.settings(f)
    let img=expose(movie.callbacks[pos.slot],f,cfg,finish=finishImage)
    let path=dir/stem(f)
    img.writeFrame(path,true)
    var meta=movie.plan.metadata(f,cfg)
    meta["actors"]=newJObject()
    for who in Role: meta["actors"][$who]= %score.poseAt(who,t)
    if pos.slot==3: meta["drawerTick"]= %int(score.drawerTime(Tick(t)))
    writeFile(path & ".edit.json",$meta)
    echo f," ",img.faces
