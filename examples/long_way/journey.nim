## Two performers on one clock across seven locations.
import std/[os,json,strutils,math,times,monotimes]
import sculpt/[cinema,subtext,tailoring,speech,speechmotion,actorplan,denoise]
import ../outskirts/players

const
  width = 1152
  height = 480
  roles = [corinDace,edrinVale]
  side = [1'f32,-1'f32]
type
  Speaker = enum her,him
  Mark = enum partner,path,view
  Angle = object
    first,past:int
    actor:Speaker

const scriptDir=when defined(transmission):currentSourcePath.parentDir/"transmission"
                else:currentSourcePath.parentDir
let folder=paramStr(1)
proc loadLines():seq[ActorLine[Speaker]] =
  for i,row in parseFile(folder/"timing.json").getElems:
    let who=if row["role"].getStr=="corin":her else:him
    let duration=row["samples"].getInt
    let audio=readDelivery(readFile(scriptDir/"voices"/($i & ".wav")),who==her,duration)
    var cues:seq[Phone]
    var levels:seq[float32]
    for p in row["phones"]:cues.add (p[0].getInt,p[1].getStr)
    for x in row["levels"]:levels.add x.getFloat.float32
    result.add actorLine(who,row["start"].getInt,audio,speechTrack(cues,duration),levels)

let parts=loadLines()
let plans=[actorPlan(her,castList[corinDace].role.identityKey,parts,mirror=true),
           actorPlan(him,castList[edrinVale].role.identityKey,parts)]
var angles:seq[Angle]
for shot in parseFile(folder/"shots.json"):
  if shot["role"].getStr=="pair":break
  angles.add Angle(first:shot["first"].getInt,past:shot["past"].getInt,
    actor:if shot["role"].getStr=="corin":her else:him)

when defined(transmission):
  const gaze=[
    sightTrack(path,[(5.24'f32,partner),(6.72'f32,view),(9.32'f32,partner),(11.71'f32,path),
      (13.47'f32,partner),(14.09'f32,path),(17.51'f32,partner),(19.07'f32,view)],turn=0.44,lag=0.075),
    sightTrack(view,[(3.58'f32,partner),(6.31'f32,path),(7.51'f32,partner),
      (10.56'f32,view),(11.35'f32,partner),(13.64'f32,path),(15.41'f32,partner)],turn=0.54,lag=0.085)]
else:
  const gaze=[
    sightTrack(view,[(0.18'f32,partner),(2.49'f32,path),(3.15'f32,partner),(5.30'f32,view),
      (6.69'f32,partner),(9.52'f32,path),(10.32'f32,view),(11.68'f32,partner),
      (13.76'f32,path),(14.70'f32,partner)],turn=0.46,lag=0.074),
    sightTrack(partner,[(4.74'f32,view),(5.59'f32,partner),(8.01'f32,path),
      (8.85'f32,partner),(12.65'f32,path),(14.97'f32,partner),(16.58'f32,path),
      (18.13'f32,partner)],turn=0.53,lag=0.093)]
func act(plan:ActorPlan,who:Speaker,role:Performer,t:Tick):tuple[note:ActingPose,stance:Stance] =
  let s=int64(t).float32/48000
  let p=plan.playAt(int(t))
  let sign=side[who.ord]
  let targets=[worldPoint(sign*0.81,if who==her:0.086'f32 else: -0.084'f32,0.97),
               worldPoint(sign*0.19,-0.26,0.88),worldPoint(-sign*0.23,0.16,1)]
  when defined(transmission):
    let tease=if who==her:beat(8.92,9.48,9.73,10.86,s)
              else:beat(7.30,8.12,8.34,9.11,s)
    let remember=beat(13.09,13.45,13.71,14.30,s)+beat(14.82,15.70,16.11,17.2,s)
    let tender=if who==her:0.6*beat(16.35,16.79,17.03,17.53,s)+ease(17.59,19.16,s)
               else:0.92*ease(14.76,16.0,s)
    let doubt=beat(7.02,7.36,7.49,8.19,s)+beat(10.93,11.3,11.85,12.9,s)
  else:
    let tease=if who==her:beat(0.18,1.45,3.59,5.14,s)+beat(5.90,6.6,7.29,9.75,s)
              else:beat(1.86,2.33,4.9,6.68,s)
    let remember=beat(8.6,9.42,10.05,12.24,s)
    let tender=beat(12.3,14.11,14.83,16.52,s)+ease(17.6,19.29,s)
    let doubt=beat(6.03,6.67,7.35,8.27,s)
  # Keep the relaxed smile between lines, then give vowels room to open.
  let open=min(1'f32,p.speech.face[partLips]*5.9'f32)*p.speech.voice
  let f=p.speech.face.accent(open,(partLips,0.083'f32),(lowerLipDown,0.043'f32))
    .accent(tease,(outerL,0.60'f32),(narrowR,0.29'f32),(corners,0.32'f32))
    .accent(doubt,(wideL,0.65'f32),(wideR,0.53'f32),(browR,0.41'f32))
    .accent(remember,(narrowL,0.16'f32),(corners,0.31'f32))
    .accent(tender,(innerL,0.31'f32),(innerR,0.23'f32),(corners,0.46'f32),(narrowR,0.18'f32))
  let r=Reaction(breath:p.speech.breath,voicing:p.speech.voice,brace:p.brace,swallow:p.swallow)
  let sway=0.022*sin(s*2.31+sign)
  result.note=gaze[who.ord].sightAt(root(),targets,t,follow=0.64).directLook(role,t,f,r,
    bank=p.bank+sign*(0.124*tease-0.14*doubt+0.096*tender)+sway,
    pitchOffset=p.pitch+0.04*tease-0.077*doubt+0.034*tender+0.018*cos(s*2.7),
    yawOffset=sign*(0.063+0.052*tease)+sway,lean=p.lean).carrySpeech(p.posture)
  result.note=result.note.mouthCorners(tease*0.36+tender*0.14,tease*0.07+tender*0.26)
  result.stance=p.posture.stance
  result.stance.turn+=sign*(0.245+0.09*tender+0.06*sin(1.94*s))
  result.stance.bank+=sway
  result.stance=result.stance.bodyAccent(tease,Stance(shoulders:[shoulderPose(0.078,0.04),shoulderPose(0.043,0.022)]))

func vault(p:Point[World],ray:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.11,0.141,0.19)*(0.75+0.6*ray.y)

let lut=block:
  var a:array[256,float32]
  for i in 0..255:
    let v=i.float32/255
    a[i]=pow(v,1.85'f32)*0.44/(1.16-v)
  a

proc plate(frame:int):CameraPlate =
  let raw=readFile(folder/"plates"/(align($frame,4,'0') & ".rgb"))
  if raw.len!=width*height*3:quit "Broken camera plate"
  var px=newSeq[Vec3](width*height)
  for i,x in px.mpairs:
    for c in 0..2:x[c]=lut[ord(raw[3*i+c])]
  cameraPlate(width,height,move(px))

proc portrait(i:int,t:Tick,back:CameraPlate):Exposure =
  let angle=angles[i]
  let u=(int64(t).float32/2000-angle.first.float32)/float32(angle.past-angle.first)
  let who=angle.actor
  let sign=side[who.ord]
  let castMember=castList[roles[who.ord]]
  let a=act(plans[who.ord],who,castMember.role,t)
  let b=a.note.body
  when defined(transmission):
    let distance=[1.29'f32,1.17,1.33,1.06,1.25,1.16,1.13,1.01][i]-0.085*u
    let targetX=sign*([0.216'f32,0.155,0.236,0.124,0.185,0.192,0.121,0.080][i]-0.025*u)
  else:
    let distance=[1.13'f32,1.138,1.19,1.28,1.07,1.18,1.08][i]-0.062*u
    let targetX=sign*([0.151'f32,0.145,0.159,0.203,0.137,0.133,0.125][i]-0.028*u)
  let eye=worldPoint(targetX+sign*(0.066-0.074*u),0.005+0.009*sin(u*3),distance)
  let aim=worldPoint(targetX,-0.035,0)
  result=composeShot(t,eye,aim)
  result.photograph(lens(48,20.5,6.8),metres(dot(root().eyeMark(castMember.role,a.note).rawVec3-
    eye.rawVec3,unit(aim.rawVec3-eye.rawVec3))))
  let gold=vec3(1,0.79,0.575)
  let ice=vec3(0.56,0.78,1)
  when defined(transmission):
    let fire=vec3(1,0.56,0.255)
    let key=[gold,gold,vec3(0.81,0.92,1),ice,ice,fire,vec3(0.59,0.735,1),gold][i]
    let power=[8.7'f32,9.62,6.04,9.91,7.9,4.88,4.18,8.45][i]
    let rim=[fire,gold,ice,vec3(0.70,0.86,1),gold,fire,gold,fire][i]
    let wardrobe=if who==her:flight else:uniform
  else:
    let key=[gold,vec3(1,0.86,0.68),vec3(1,0.78,0.65),vec3(1,0.88,0.74),ice,
             vec3(0.53,0.725,1),gold][i]
    let power=[8.4'f32,8.7,7.8,9.4,10,2.91,6.48][i]
    let rim=[gold,gold,gold,ice,vec3(1,0.89,0.66),ice,gold][i]
    let wardrobe=if who==her:shawl else:tweed
  result.light.illuminate(sunlight(worldDirection(-0.85*sign,0.47,-0.48),
    rim*(if i==5:3'f32 else:8.7'f32),degrees(12)),vault,1)
  result.light.backplate=back
  result.light.film=fmAgXPunchy
  result.light.exposure=1
  result.light.bloom=0.037
  result.light.vignette=0.25
  result.art.lightPanel(root(),"sky",metres(0.56),metres(0.57),key*(power*1.83),
    moveBy(sign*0.82,0.405,0.48)*yaw(radians(sign*0.74))*pitch(radians(-0.42)))
  result.art.lightPanel(root(),"bounce",metres(0.47),metres(0.46),
    (if i==5:gold*1.65 else:ice*4.85),moveBy(-sign*0.925,0.105,0.52)*yaw(radians(-sign*0.77)))
  result.art.lightPanel(root(),"edge",metres(0.24),metres(0.38),rim*(if i==5:25.5'f32 else:61'f32),
    moveBy(-sign*1.11,0.40,-0.31)*yaw(radians(-sign*1.93)))
  result.art.dressTorso(root(),wardrobe,b.response.breath,b.response.brace,
    b.collar,true,stance=a.stance)
  result.art.addReaction(root(),castMember,b,a.note.mark,a.note.crown)
  if who==him:result.art.spectacles(root().child("specs",b.head))

let cfg=take(width,parseInt(paramStr(2)),parseInt(paramStr(3)),1,height)
let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
for arg in commandLineParams()[3..^1]:
  let frame=parseInt(arg)
  let start=getMonoTime()
  var i=0
  while i<angles.len and frame>=angles[i].past:inc i
  if i==angles.len or frame<0:quit "Outside cast coverage"
  let back=plate(frame)
  let shot:Composition=proc(t:Tick):Exposure=portrait(i,t,back)
  expose(shot,frame,cfg,finish=clean).writeFrame(folder/"film"/align($frame,4,'0'))
  echo frame," ",(getMonoTime()-start).inMilliseconds
