## The west hall. Keep the camera and the three acting clocks independent.
import std/[math,os]
import sculpt/[cinema,skeletaldynamics,procession,costume,subtext,handrig]
import ./principals, ./ensemble
import sculpt/human
import sculpt/wardroberack
export human
from ./gestures import suitingStudy
from ./players import spectacles

const
  frames* = 96
  cinnamon = dress edrinVale:
    wear garment(CoatCut.pullover)
    fabric suiting(vec3(0.29,0.086,0.036),sheen=0.26)
    physics responsive
  sage = dress corinDace:
    wear CorinJacket
    fabric suiting(vec3(0.124,0.228,0.17),weight=0.85,flex=1.25)
    physics responsive
  originalStreet* = castWardrobe(cinnamon,sage,suitingStudy[avenSolt])
  panelStudy* = castWardrobe(
    cinnamon.panelCut(chest=17,waist=12,hem=16,front=15,blade=15,shortenFront=10),
    sage.panelCut(chest=18,waist=16,hem=17,front=18,blade=13,shortenFront=5),
    suitingStudy[avenSolt].panelCut(chest=18,waist=14,hem=19,front=17,blade=15,shortenFront=8))
  everydayKnit* = fitProfile(chest=17,waist=12,hem=16,front=15,blade=15,shortenFront=10,
    sleeve=5,crown=2.92,underarm=5.36,scye=0.59,roll=4)
  softJacket* = fitProfile(chest=18,waist=16,hem=17,front=18,blade=13,shortenFront=5,
    sleeve=6,crown=2.88,underarm=5.40,scye=0.58,roll=9)
  businessSuit* = fitProfile(chest=20,waist=17,hem=14,front=9,blade=14,shortenFront=10,
    sleeve=6,crown=2.92,underarm=5.42,scye=0.56,roll=6)
  streetClothes* = castWardrobe(cinnamon.refit(everydayKnit),sage.refit(softJacket),
    suitingStudy[avenSolt].refit(businessSuit))
  # The same roles can change gait without changing wardrobe or anatomy.
  manners*:array[Player,Gait]=[gait(loose),gait(proper),gait(slouchy)]
  # Each garment keeps its own cut. Grade the wearer before sewing.
  styles*:array[Player,WalkStyle]=[
    walkStyle(0.562,0.21,0.24,0.057,scale=1.025,
      grade=fittedTorso(builds[edrinVale],sockets=362,eyeToSocket=245,upperArm=302,
        forearm=248,chest=306,waist=304,eyeToHem=734,hips=342).fitHips(232,578).fitNeck(382),
      balance=strideBalance(follow=0.90),carriage=armCarriage(lead=0.062,room=29)).standingFit(1643,908,493),
    walkStyle(0.523,0.78,0.193,0.025,scale=0.954,
      grade=fittedTorso(builds[corinDace],sockets=332,eyeToSocket=249,upperArm=278,
        forearm=240,chest=294,waist=270,eyeToHem=688,hips=358).fitHips(243,606).fitNeck(334),
      balance=strideBalance(follow=0.80),carriage=armCarriage(lead=0.058,lag=0.067,room=42,hang=0.60)).standingFit(1607,895,479),
    walkStyle(0.596,1.54,0.273,0.039,scale=1.036,
      grade=fittedTorso(builds[avenSolt],sockets=364,eyeToSocket=252,upperArm=306,
        forearm=246,chest=308,waist=294,eyeToHem=751,hips=346).fitHips(238,596).fitNeck(369),
      carriage=armCarriage(lead=0.069,lag=0.093,room=28,hang=0.50)).standingFit(1655,918,491)]
  lanes:array[Player,Vec3]=[vec3(-0.975,0,0.11),vec3(0,0,0.28),vec3(0.97,0,-0.18)]
  skin:array[Player,Vec3]=[vec3(0.38,0.19,0.116),vec3(0.45,0.232,0.157),vec3(0.165,0.082,0.046)]
  trousers:array[Player,Vec3]=[vec3(0.055,0.043,0.035),vec3(0.032,0.038,0.053),vec3(0.026,0.051,0.094)]
  speed=1.064'f32

proc walkingWardrobe*():array[Player,Costume[Player]] =
  ## Render and measurement programs select the same cast before simulation.
  if getEnv("STREET_CLOTHES")=="1":streetClothes else:suitingStudy

func seconds(t:Tick):float32=int64(t).float32/48000
func steps*(style:WalkStyle,t:Tick):WalkBeat=style.walkBeat(style.walkingSpeed(speed)*seconds(t))
func steps*(who:Player,t:Tick):WalkBeat=styles[who].steps(t)

func expressionAt(who:Player,role:Performer,t:Tick,w:WalkBeat):ActingPose =
  let s=seconds(t)
  let phase=w.gait.phase
  let onset=[0.58'f32,1.05,2.08][who.ord]
  let look=beat(onset,onset+0.49,onset+1.04,onset+1.61,s)
  let blinkAt=[2.04'f32,0.59,1.67][who.ord]
  let blink=beat(blinkAt,blinkAt+0.066,blinkAt+0.09,blinkAt+0.22,s)
  let turn=[0.54'f32,-0.48,-0.32][who.ord]*look
  let focus=worldPoint(3.4*sin(turn*1.6),-0.105+0.085*look,3.4*cos(turn*1.6))
  let face=expression().accent(blink,(closeL,1'f32),(closeR,1'f32)).accent(look,
    (corners,0.17'f32),(innerR,0.16'f32),(narrowL,0.18'f32))
  let action=shiftFocus(focus,focus,0,follow=0).directLook(role,t,face,
    Reaction(breath:0.29+0.22*sin(s*1.93+who.ord.float32)),
    yawOffset=turn+0.018*sin(phase-0.25),bank=0.013*cos(phase)-0.034*look,
    pitchOffset=0.024+0.013*sin(2*phase-0.61)+0.042*look)
  w.carryStep(action,builds[who])

type
  BodyTrack* = proc(t:Tick):WalkBeat {.closure,noSideEffect.}
  LookTrack* = proc(role:Performer,t:Tick,w:WalkBeat):ActingPose {.closure,noSideEffect.}

type Walker* = object
  free*:HumanTake
  wearer:Player
  role:Performer
  count:int
  blocking:BodyTrack
  look:LookTrack
  style*:WalkStyle
  wardrobe*:DrapeRig
  tissue*:LegTake
  actor*:BodyTake
  pants*:TrouserTake
  pantsFinish,shoes:Finish
  shoeStyle:ShoeStyle
  cap:tuple[crown,band:Mesh]
  detail:GarmentDetail
  skeleton*:SkeletalTake

proc sampleDrape*(w:Walker,t:Tick):DrapeFrame=w.wardrobe.sampleDrape(t)

func beatAt*(rig:Walker,t:Tick):WalkBeat =
  if rig.blocking==nil:rig.style.steps(t) else:rig.blocking(t)

proc prepareActor*(who:Player,manner=Gait(),
                  blocking:BodyTrack=nil,look:LookTrack=nil,drive=1'f32,
                  plan=humanFrame,
                  motors=DriveSettings(),score=castMotors,frameCount=frames):Walker =
  if (blocking==nil)!=(look==nil):raise newException(ValueError,"Pair body and gaze tracks")
  result.blocking=blocking
  result.look=look
  let style=styles[who].withGait(manner)
  result.style=style
  result.wearer=who
  result.role=castList[who].role
  result.count=frameCount
  let role=castList[who].role
  func intent(t:Tick):WalkBeat =
    if blocking==nil:style.steps(t) else:blocking(t)
  func response(t:Tick,w:WalkBeat):TorsoPose =
    let b=if look==nil:expressionAt(who,role,t,w).body else:look(role,t,w).body
    TorsoPose(collar:b.collar,breath:b.response.breath)
  let free=fittedRig(plan,score).bakeHuman(style,builds[who],intent,response,
    Tick(frameCount*2000),motors,drive)
  result.free=free
  result.blocking=free.motion
  result.skeleton=free.skeleton
  result.actor=free.body
  result.tissue=free.legs

func actingAt*(rig:Walker,t:Tick):ActingPose =
  let role=rig.role
  let w=rig.beatAt(t)
  if rig.look==nil:expressionAt(rig.wearer,role,t,w) else:rig.look(role,t,w)

proc dressTake(actor:Walker,choice:Costume[Player],feedback:bool,pattern:TrouserPattern,sleeves=fittingSleeves):Walker =
  ## Costumes get separate simulation cursors over the identical free take.
  if actor.free==nil:raise newException(ValueError,"Missing performance")
  let who=actor.wearer
  if choice.wearer!=who:raise newException(ValueError,"Mismatched walking costume")
  result=actor
  let style=actor.style
  let frameCount=actor.count
  let motion=actor.free.motion
  let track=actor.free.torso
  func acting(t:Tick):ActingPose=actor.actingAt(t)
  var cloth=sleeves
  cloth.armSupport=true
  cloth.stretchLimit=0.064
  result.pants=sewTrousers(result.actor,result.tissue,motion,Tick(frameCount*2000),pattern)
  result.wardrobe=wardrobeTake(choice,frameCount,track,cloth=cloth,grade=style.grade,
    actor=result.actor,feedback=feedback,under=result.pants.waistbandTrack)
  result.wardrobe.fitCollars(castList[who].role,acting,Tick(frameCount*2000))

proc dressed*(actor:Walker,looks=suitingStudy,feedback=true,pattern=trouserPattern()):Walker =
  result=actor.dressTake(looks[actor.wearer],feedback,pattern)
  result.pantsFinish=enamel(trousers[actor.wearer],0,0.84,sheen=0.18)
  result.shoes=enamel(vec3(0.046,0.025,0.017),0,0.36)
  result.detail=GarmentDetail.standard

proc dressed*(actor:Walker,look:Outfit,feedback=true):Walker =
  result=actor.dressTake(look.onActor(actor.wearer),feedback,look.legPattern,tailoredSleeves)
  result.pantsFinish=look.trouserFinish
  result.shoes=look.shoeFinish
  result.detail=look.details
  result.shoeStyle=look.shoeStyle
  if look.headwear==Headwear.beanie:result.cap=castList[actor.wearer].watchCap()

proc prepareWalk*(who:Player,looks=suitingStudy,manner=Gait(),
                  blocking:BodyTrack=nil,look:LookTrack=nil,feedback=true,drive=1'f32,
                  plan=humanFrame,pattern=trouserPattern(),
                  motors=DriveSettings(),score=castMotors,frameCount=frames):Walker =
  prepareActor(who,manner,blocking,look,drive,plan,motors,score,frameCount).dressed(looks,feedback,pattern)

func handSkin*(who:Player):Finish=castSkin(skin[who])

proc dressWalker*(art:var Sculpture,site:Mount,who:Player,t:Tick,rig:Walker,enabled=true,grip=HeldSphere(),showHands=true,showShirtArms=false) =
  let w=rig.beatAt(t)
  let note=rig.actingAt(t)
  let frame=rig.sampleDrape(t)
  let body=note.body
  let motion=if enabled:rig.tissue.sampleLegs(t) else:LegSample()
  art.addStride(site,w,frame,rig.pantsFinish,motion,rig.pants,t,rig.shoes,who.handSkin,rig.shoeStyle)
  art.addExposedArms(site,rig.actor,t,frame,who.handSkin)
  art.dressTorso(site,frame.wornCut,body.response.breath,body.response.brace,body.collar,
    build=builds[who],stance=w.stance,drape=frame,detail=rig.detail,showShirtArms=showShirtArms)
  if showHands:art.walkingHands(site,w,rig.actor.handAnchors(t),who.handSkin,grip,trouserGuard=frame.sleeveLength==SleeveLength.full)
  let mark=site.worldPoint(Point[Local](note.mark.rawVec3+w.lift))
  art.addReaction(site,castList[who],body,mark,note.crown)
  if rig.cap.crown!=nil:
    let hat=site.child("beanie",body.head)
    let wool=coatCloth(pullover,suiting(vec3(0.54,0.196,0.044),sheen=0.26))
    art.put(hat,"crown",rig.cap.crown,wool)
    art.put(hat,"fold",rig.cap.band,wool)
  if who==edrinVale:art.spectacles(site.child("cast",body.head))

proc addWalker*(art:var Sculpture,who:Player,t:Tick,rig:Walker,enabled=true,lane=who) =
  let w=rig.beatAt(t)
  let origin=lanes[lane]
  let site=root().child($who,moveBy(origin[0],0,origin[2])*w.placement)
  art.dressWalker(site,who,t,rig,enabled)

let
  slab=blockMesh(bevel=metres(0.004))
  stone=enamel(vec3(0.186,0.174,0.155),0,0.51)
  jointLine=enamel(vec3(0.058,0.055,0.05),0,0.71)
  bronze=enamel(vec3(0.218,0.135,0.061),0.67,0.36)
  slate=enamel(vec3(0.041,0.082,0.088),0.30,0.45)
  frameMetal=enamel(vec3(0.028,0.033,0.038),0.55,0.41)
  concrete=enamel(vec3(0.31,0.265,0.208),0,0.81)
  glass=enamel(vec3(0.038,0.069,0.078),0.48,0.22)
  lit=enamel(vec3(0.5,0.32,0.15),0,0.5,glow=vec3(3.6,2.12,0.91))

proc hall(art:var Sculpture) =
  let hall=root().child("hall",identity[Local,Local]())
  template blockAt(name:string,x,y,z,sx,sy,sz:float32,material:Finish) =
    art.put(hall,name,slab,material,moveBy(x,y,z)*stretch(sx,sy,sz))
  blockAt("floor",0,-0.056,2,8,0.108,20,jointLine)
  blockAt("doors",0,1.8,-6.8,6.6,3.6,0.14,slate)
  blockAt("ceiling",0,3.65,2,6.4,0.14,18,concrete)
  for k in -3..3:
    let x=k.float32*0.91
    for j in -7..10:
      blockAt("tile" & $k & "_" & $j,x,-0.022,j.float32*0.94,0.907,0.044,0.937,stone)
    blockAt("inlay" & $k,x+0.45,1.7,-6.71,0.018,3.35,0.03,bronze)
    blockAt("pane" & $k,x,1.61,-6.69,0.83,2.69,0.046,glass)
    blockAt("line" & $k,x,2.93,-6.65,0.8,0.017,0.036,lit)
  for s in [-1,1]:
    let sign=s.float32
    blockAt("sill" & $s,sign*2.87,0.16,1,0.22,0.32,16,slate)
    blockAt("rail" & $s,sign*2.78,0.34,1,0.18,0.033,16,bronze)
    for j in -4..6:
      let z=j.float32*1.48
      let id= $s & "_" & $j
      blockAt("pier" & id,sign*2.89,1.81,z,0.35,3.62,0.34,concrete)
      blockAt("trim" & id,sign*2.69,1.82,z,0.06,3.62,0.37,frameMetal)
      blockAt("lamp" & id,sign*2.652,1.68,z+0.13,0.017,1.15,0.04,lit)
      blockAt("mullion" & id,sign*2.91,1.83,z+0.74,0.06,3.44,0.043,frameMetal)
      if s==1:blockAt("panel" & id,sign*3.08,1.79,z+0.74,0.08,3.6,1.48,slate)
      else:blockAt("lintel" & id,0,3.49,z,5.66,0.21,0.24,slate)

func sky(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.42,0.54,0.68)*(1.23+0.56*d.rawVec3[1])

type Company* = array[Player,Walker]

proc passage*(castRigs:Company,t:Tick,profile=false,enabled=true,locked=false,portrait=false,stationary=false):Exposure =
  let subject=if portrait:edrinVale else:avenSolt
  let z=if stationary:0'f32
        elif portrait:seconds(t)*castRigs[subject].style.walkingSpeed(speed)+lanes[avenSolt][2]
        else:seconds(t)*speed
  let x=if profile or portrait:lanes[avenSolt][0] else:0
  let a=if stationary:0'f32
        elif portrait: -1.41+1.47*ease(1.05,3.76,seconds(t))
        elif profile: -1.38 else:0.41-0.77*ease(0,4,seconds(t))
  let d=if profile or portrait:3.28'f32 elif stationary:4.90'f32 else:5.29'f32
  let fixed=profile and locked and not portrait
  let centre=lanes[avenSolt][2]+seconds(Tick(frames*1000))*speed
  if fixed:
    result=composeShot(t,worldPoint(x-3.45,1.02,centre),worldPoint(x,0.92,centre))
    result.photograph(lens(24,24,6.3),metres(3.45))
  else:
    result=composeShot(t,worldPoint(x+sin(a)*d,1.13,z+d*cos(a)),worldPoint(x,0.922,z))
    result.photograph(lens(if profile or portrait:34 else:53,24,6.3),metres(d))
  result.light.illuminate(sunlight(worldDirection(-0.89,0.37,0.34),
    vec3(3.46,2.93,2.12),degrees(5)),sky,2)
  result.light.film=fmAgXPunchy
  result.light.exposure=1.17
  result.light.vignette=0.23
  result.art.hall()
  # Keep both emitters outside the wider field of view for the sole check.
  let lighting=if fixed:moveBy(x,0,centre)*yaw(radians(-0.25*Turn))*moveBy(0,0,1)
               else:moveBy(x,0,z)*yaw(radians(a))
  let rig=root().child("lights",lighting)
  result.art.lightPanel(rig,"key",metres(2.55),metres(2.4),vec3(4.63,4.11,3.57),
    moveBy(-2.19,2.23,2.51)*yaw(radians(-0.74))*pitch(radians(-0.27)))
  result.art.lightPanel(rig,"fill",metres(1.84),metres(2.1),vec3(2.04,2.54,3.12),
    moveBy(2.34,1.81,1.59)*yaw(radians(1.04)))
  if portrait:result.art.addWalker(subject,t,castRigs[subject],enabled,avenSolt)
  else:
    for who in Player:
      if not profile or who==subject:result.art.addWalker(who,t,castRigs[who],enabled)

when isMainModule:
  import std/strutils
  import sculpt/denoise
  let args=commandLineParams()
  if args.len<4:quit "passage folder width samples workers [profile|company|loose|proper|slouchy|neutral] [frame ...]"
  createDir(args[0])
  let mode=if args.len>4:args[4] else:""
  let profile=mode=="profile"
  let company=mode=="company"
  let portrait=mode in ["neutral","loose","proper","slouchy"]
  let width=parseInt(args[1])
  let cfg=take(width,parseInt(args[2]),parseInt(args[3]),height=if portrait:width*3 div 2 else:0)
  let looks=walkingWardrobe()
  var castRigs:Company
  if portrait:
    castRigs[edrinVale]=prepareWalk(edrinVale,streetClothes,gait(parseEnum[GaitKind](mode)))
  else:
    for who in Player:
      if not profile or who==avenSolt:
        castRigs[who]=if company:prepareWalk(who,streetClothes,manners[who]) else:prepareWalk(who,looks)
  let clean:LinearFinish=proc(image:var Image,g:Guides)=image.denoise(g)
  let enabled=getEnv("RIGID_LEGS")!="1"
  let locked=getEnv("FIXED_CAMERA")=="1"
  proc shot(t:Tick):Exposure=passage(castRigs,t,profile,enabled,locked,portrait)
  var selected:set[0..frames-1]
  for i in (4+int(profile or company or portrait))..<args.len:
    let n=parseInt(args[i])
    if n notin 0..<frames:quit "Invalid frame"
    selected.incl(n)
  for n in 0..<frames:
    if selected!={} and n notin selected:continue
    let name=args[0]/align($n,4,'0')
    let frame=expose(shot,n,cfg,finish=clean,linearPath=if selected!={}:name & ".lin" else:"")
    frame.writeFrame(name)
    echo name
