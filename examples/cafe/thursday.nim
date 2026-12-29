## You Quit (Morning Café). Cut the camera, keep everyone playing.
import std/[os,json,strutils,math,times,monotimes]
import sculpt/[cinema,subtext,tailoring,speech,speechmotion,actorplan,denoise]
import ../outskirts/[players,tovin]
import ./counter

type
  Seat = enum left, middle, right
  Mark = enum archivist,pilot,professor,coffee
  Angle = enum table,her,him,guest
const
  scriptDir=currentSourcePath.parentDir
  looks:array[Seat,SightTrack[Mark]]=[
    # Corin (left): reads Tovin's nerves, shares a dry glance with Vale, lands "You quit.", softens during his confession, smiles warmly at the close.
    sightTrack(pilot,[(7.20'f32,professor),(9.10'f32,pilot),(21.60'f32,professor),
      (26.80'f32,pilot),(35.40'f32,professor),(41.40'f32,pilot),(51.80'f32,coffee),
      (53.40'f32,pilot),(61.40'f32,coffee),(63.20'f32,professor),(66.80'f32,pilot),
      (74.40'f32,professor),(78.80'f32,pilot)]),
    # Tovin (middle): nervous stall, darting between Corin & Vale, drops eyes to coffee when caught & vulnerable, lifts with relief at the close.
    sightTrack(professor,[(3.10'f32,coffee),(5.80'f32,archivist),(16.40'f32,archivist),
      (21.40'f32,professor),(27.30'f32,archivist),(29.70'f32,coffee),(35.20'f32,professor),
      (46.80'f32,archivist),(51.20'f32,professor),(58.10'f32,coffee),(63.40'f32,professor),
      (66.30'f32,coffee),(68.10'f32,professor),(70.80'f32,archivist),(74.70'f32,professor),
      (79.20'f32,archivist)],turn=0.52,lag=0.084),
    # Vale (right): calm observer over spectacles, checks Tovin's reaction, softens into quiet care and warm dry humor.
    sightTrack(coffee,[(2.40'f32,pilot),(10.20'f32,archivist),(16.90'f32,pilot),
      (27.90'f32,archivist),(30.80'f32,pilot),(61.10'f32,coffee),(62.90'f32,pilot),
      (70.90'f32,archivist),(74.10'f32,pilot),(79.60'f32,archivist)],turn=0.51)]
  cuts=[0,216,406,510,670,712,834,998,1220,1310,1484,1516,1606,1698,1778,1890,1981]
  angles=[table,her,guest,him,her,guest,him,guest,her,guest,table,him,guest,her,him,table]
  marks=[archivist,pilot,professor]
  cutsOfCloth=[shawl,flight,tweed]
let
  folder=paramStr(1)
  faces=[castList[corinDace],tovinRell,castList[edrinVale]]
  roles:array[Seat,Performer]=[faces[0].role,faces[1].role,faces[2].role]
  sites:array[Seat,Mount]=[
    root().child("Corin",moveBy(-0.49,-0.04,0.038)*yaw(radians(1.72))),
    root().child("Tovin",moveBy(0,0.014,-0.482)),
    root().child("Vale",moveBy(0.49,0,0.038)*yaw(radians(-1.72)))]
proc loadLines():seq[ActorLine[Seat]] =
  for i,row in parseFile(folder/"timing.json").getElems:
    let who=case row["role"].getStr
      of "corin":left
      of "vale":right
      of "tovin":middle
      else:raise newException(ValueError,"Unknown speaker")
    let duration=row["samples"].getInt
    let audio=readDelivery(readFile(scriptDir/"voices"/($i & ".wav")),who==left,duration)
    var cues:seq[Phone]
    var levels:seq[float32]
    for p in row["phones"]:cues.add (p[0].getInt,p[1].getStr)
    for x in row["levels"]:levels.add x.getFloat.float32
    result.add actorLine(who,row["start"].getInt,audio,speechTrack(cues,duration),levels)
let plans=block:
  let lines=loadLines()
  var a:array[Seat,ActorPlan]
  for who in Seat:a[who]=actorPlan(who,roles[who].identityKey,lines,mirror=who==left)
  a

proc castAt(art:var Sculpture,t:Tick,frame:Angle) =
  let s=float32(int64(t))/48000
  var targets:array[Mark,Point[World]]
  var poses:array[Seat,ActingPose]
  var stances:array[Seat,Stance]
  for who in Seat:targets[marks[who.ord]]=sites[who].worldPoint(localPoint(0,0,0.079))
  targets[coffee]=worldPoint(0,-0.349,0.01)
  for who in Seat:
    let p=plans[who].playAt(int(t))
    let side=if who==right: -1'f32 else:1'f32
    let tease=case who
      of left:beat(9.2,10.5,15.5,17.2,s)+beat(27.5,28.1,29.1,29.9,s)+beat(70.8,71.8,73.4,74.8,s)
      of middle:beat(0.5,1.8,5.8,8.5,s)
      of right:beat(21.2,22.4,26.6,28.1,s)+beat(74.0,75.2,79.4,81.4,s)
    let caught=case who
      of left:beat(49.5,51.2,54.2,56.4,s)
      of middle:beat(16.6,17.4,20.2,21.5,s)+beat(28.3,29.4,33.6,34.8,s)+beat(41.5,43.0,59.5,62.4,s)
      of right:beat(34.6,35.6,40.4,41.8,s)+beat(47.0,49.5,61.0,63.2,s)
    let smile=case who
      of middle:beat(66.9,67.8,69.6,70.7,s)+ease(72.6,75.2,s)
      of left:beat(13.8,15.0,16.8,18.2,s)+ease(70.8,72.6,s)
      of right:beat(14.5,15.8,17.4,19.0,s)+ease(73.4,75.4,s)
    let open=min(1'f32,p.speech.face[partLips]*6)*p.speech.voice
    let f=p.speech.face.accent(open,(partLips,0.085'f32),(lowerLipDown,0.05'f32))
      .accent(tease,(outerL,0.62'f32),(narrowR,0.26'f32),(corners,0.24'f32))
      .accent(caught,(wideL,0.58'f32),(wideR,0.50'f32),(innerR,0.44'f32),(outerR,0.25'f32))
      .accent(smile,(corners,0.64'f32),(narrowR,0.25'f32),(narrowL,0.22'f32))
    let r=Reaction(breath:p.speech.breath,voicing:p.speech.voice,brace:p.brace,swallow:p.swallow)
    let sway=0.017*sin(s*2.15+who.ord.float32*2)
    let change=looks[who].sightAt(sites[who],targets,t,follow=0.75)
    let shift=if who==middle:0.028*beat(41.6,43.0,50.5,53.0,s)-0.030*caught else:0.012*tease
    poses[who]=change.directLook(roles[who],t,f,r,bank=p.bank+side*(0.115*tease-0.115*caught+0.075*smile)+sway,
      pitchOffset=p.pitch+0.040*tease-0.072*caught+0.042*smile+0.013*cos(s*2.48),
      yawOffset=sway,lean=p.lean+shift).carrySpeech(p.posture).mouthCorners(tease*0.32+smile*0.20,smile*0.28)
    stances[who]=p.posture.stance.bodyAccent(tease,Stance(shoulders:[shoulderPose(0.070,0.032),shoulderPose(0.042,0.016)]))
    stances[who].bank+=sway
    stances[who].turn+=side*(0.085*tease+0.062*sin(s*1.58))
  let aims=ensembleTargets(sites,roles,poses,looks,marks,targets,t)
  for who in Seat:
    if frame!=table and frame!=[her,guest,him][who.ord]:continue
    let b=poses[who].body
    let site=sites[who]
    let focus=site.limitGaze(roles[who],poses[who],aims[who])
    if paramStr(2)=="audit":
      if focus.rawVec3!=aims[who].rawVec3:echo int64(t) div 2000," ",who
      continue
    art.dressTorso(site,cutsOfCloth[who.ord],b.response.breath,b.response.brace,b.collar,true,stance=stances[who])
    art.addReaction(site,faces[who.ord],b,focus,poses[who].crown)
    if who==right:art.spectacles(site.child("frames",b.head))

proc takeAt(i:int,t:Tick):Exposure =
  let u=(int64(t).float32/2000-cuts[i].float32)/float32(cuts[i+1]-cuts[i])
  let frame=angles[i]
  let side=if frame==her:1'f32 else: -1'f32
  let moves=if i in [10,15]:1-u else:u
  var eye,aim,subject:Point[World]
  var glass=lens(59,18,5)
  case frame
  of table:
    eye=worldPoint(-0.079+0.113*moves,0.103,2.13-0.105*moves)
    aim=worldPoint(0,-0.146,-0.04)
    subject=worldPoint(0,0,-0.118)
    glass=lens(52,17.6,8)
  of guest:
    let x=if i==2:0.24'f32 elif i in [5,12]:0.10'f32 else:0.0'f32
    eye=worldPoint(x-0.10*u,0.022,0.865-0.082*u)
    aim=worldPoint(if i==2:0.045'f32 else:0'f32,-0.006,-0.44)
    subject=worldPoint(0,0,-0.414)
    glass=lens(if i in [7,9]:69'f32 else:60'f32,18,5)
  of her,him:
    let y=if frame==her: -0.04'f32 else:0'f32
    eye=worldPoint(side*(0.721+0.058*u),y+0.028,0.611-0.127*u)
    aim=worldPoint(-side*(0.334+0.014*u),y-0.024,0.056)
    subject=worldPoint(-side*0.411,y,0.012)
    glass=lens(if i in [4,8,11,13]:67'f32 else:59'f32,18,5.2)
  result=composeShot(t,eye,aim)
  result.photograph(glass,metres(dot(subject.rawVec3-eye.rawVec3,unit(aim.rawVec3-eye.rawVec3))))
  result.coffeeHouse(t,frame==table)
  result.art.castAt(t,frame)

if paramStr(2)=="audit":
  var art:Sculpture
  for i,angle in angles:
    for f in cuts[i]..<cuts[i+1]:
      art.castAt(Tick(f*2000),angle)
  quit(0)

let cfg=take(1152,parseInt(paramStr(2)),parseInt(paramStr(3)),1,480)
let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
for arg in commandLineParams()[3..^1]:
  let frame=parseInt(arg)
  let start=getMonoTime()
  if frame notin 0..<cuts[^1]:quit "Outside scene"
  var i=0
  while frame>=cuts[i+1]:inc i
  let shot:Composition=proc(t:Tick):Exposure=takeAt(i,t)
  expose(shot,frame,cfg,finish=clean).writeFrame(folder/"film"/align($frame,4,'0'))
  echo frame," ",(getMonoTime()-start).inMilliseconds
