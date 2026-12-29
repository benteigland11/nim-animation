## Same actor, copper pigment, costume and studio through each change.
import sculpt/[cinema,casting,subtext,actorplan,tailoring]
import ./auditions
when isMainModule:import ./salon

type EdenCut* {.pure.}=enum waves, fringe, pixie, curls, sleek, pony, braid, bun, bob
const
  softWaves=groom:
    cut shoulderLength
    lengthMm 346
    texture looseWaves
    part left
    highlights chestnut
    clumping 0.72
    layers 0.58
    frizz 0.19
    flyaways 0.023
    seed 130
  copperCurls=groom:
    cut shoulderLength
    lengthMm 325
    texture ringlets
    part right
    highlights honey
    layers 0.60
    clumping 0.82
    frizz 0.22
    flyaways 0.027
    seed 429
  edenCuts*:array[EdenCut,HairPlan]=[
    softWaves,
    hairPlan(chinBob,fringe=0.93,layers=0.26,frizz=0.09,flyaways=0.023,seed=731),
    hairPlan(pixie,looseWaves,part=HairPart.right,layers=0.54,flyaways=0.026,seed=186),
    copperCurls,
    hairPlan(shoulderLength,lengthMm=402,layers=0.32,frizz=0.06,clumping=0.49,flyaways=0.016,seed=985),
    hairPlan(ponytail,looseWaves,clumping=0.71,frizz=0.15,flyaways=0.039,seed=522),
    hairPlan(braid,crossings=11,flyaways=0.043,seed=721),
    hairPlan(highBun),
    hairPlan(chinBob,looseWaves,part=HairPart.right,layers=0.52,frizz=0.18,flyaways=0.022,seed=24)]

proc edenReed*(cut:EdenCut,hairs=25000):CastFace =
  Candidate.eden.auditionFace(matched=false).withHair(edenCuts[cut],hairs)

func reading*(actor:CastFace,emotion:Emotion):Expression =
  ## Silence keeps the mouth free for one director note. The dialogue plan
  ## supplies the brow and lid response for the same performer throughout.
  let profile=actorProfile(actor.role.identityKey,Temperament.antsy,expressivity=1.18)
  let plan=dialoguePlan(Candidate.eden,profile,[],states=[feeling(emotion)])
  result=plan.playAt(24000).speech.face
  case emotion
  of Emotion.neutral:discard
  of Emotion.nervous:result=result.accent(0.19,(partLips,1'f32),(roundLips,0.41'f32))
  of Emotion.angry:result=result.accent(0.45,(seal,1'f32))
  of Emotion.sad:result=result.accent(0.21,(lowerLipDown,0.43'f32),(seal,0.50'f32))
  of Emotion.relieved:result=result.accent(0.51,(corners,1'f32),(partLips,0.24'f32))

when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  if paramCount()<5:quit "eden DIR WIDTH SPP HAIRS CUT ..."
  let dir=paramStr(1)
  createDir(dir)
  let width=parseInt(paramStr(2))
  let cfg=take(width,parseInt(paramStr(3)),5,height=width*6 div 5)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  for i in 5..paramCount():
    let cut=parseEnum[EdenCut](paramStr(i))
    let actor=edenReed(cut,parseInt(paramStr(4)))
    let moving=getEnv("MOVE")=="1"
    let settled=getEnv("SETTLE","1")=="1"
    for view in getEnv("VIEWS","front,side").split(','):
      let angle=case view
        of "front": -0.26'f32
        of "side": getEnv("ANGLE","-1.33").parseFloat.float32
        of "back": -2.62'f32
        else: -0.16'f32
      let styling=view in ["front","side","back"]
      let pose=if styling:expression() else:actor.reading(parseEnum[Emotion](view))
      proc shot(t:Tick):Exposure=
        actor.salonShot(t,angle,moving=moving,settled=settled,shoulders=styling,hairLight=true,rest=pose,
          swatch=suiting(vec3(0.022,0.103,0.086)))
      let stem=dir/(view & "-" & $cut)
      let first=if moving:getEnv("FIRST","0").parseInt else:0
      let last=if moving:getEnv("LAST","47").parseInt else:0
      for frame in first..last:
        let output=if moving:stem & "-" & align($frame,4,'0') else:stem
        expose(shot,frame,cfg,finish=clean).writeFrame(output)
        echo output
