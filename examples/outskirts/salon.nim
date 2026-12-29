## Same head, hair pigment and studio for every cut.
import sculpt/[cinema,casting,tailoring,subtext]
import ./holds

const fade = groom:
  taper(guardMm=1.8, crownMm=28, frontMm=35, fade=0.52, flow=brushedForward)
  texture tightCoils
  clumping 0.84
  recession 0.08
  flyaways 0.025

const waves* = groom:
  cut shoulderLength
  texture looseWaves
  part left
  density 0.84
  layers 0.65
  clumping 0.68
  frizz 0.27
  flyaways 0.05
  highlights chestnut
  motion natural

const plait = groom:
  cut braid
  crossings 13

const twist = groom:
  taper(guardMm=4, crownMm=50, frontMm=66, fade=0.28, flow=brushedForward)
  texture ringlets
  clumping 0.91
  layers 0.62
  part left

const sweep = groom:
  taper(guardMm=8, crownMm=59, frontMm=82, fade=0.23, flow=parted, templeGrey=0.53)
  texture looseWaves
  part left
  grey 0.19
  recession 0.65

const brush = groom:
  taper(guardMm=5, crownMm=45, frontMm=78, fade=0.28, flow=sweptBack)
  texture looseWaves
  recession 0.34
  layers 0.48

const temples = groom:
  taper(guardMm=6, crownMm=25, frontMm=30, fade=0.20, flow=parted,
        whorl= -0.65, templeGrey=0.62)
  part right
  recession 0.96
  layers 0.52
  density 0.86
  grey 0.13
  seed 532

const crew = groom:
  taper(guardMm=1.6, crownMm=14, frontMm=16, fade=0.38, flow=sweptBack)
  texture tightCoils
  clumping 0.62
  recession 0.18
  flyaways 0.01

const looks* = [
  hairPlan(buzzCut,grey=0.22,recession=0.26),
  hairPlan(pixie,looseWaves,part=HairPart.right),
  hairPlan(roundedCrop,tightCoils,layers=0.76),
  hairPlan(chinBob,fringe=0.96,layers=0.18),
  waves,
  hairPlan(shoulderLength,ringlets,part=HairPart.right,highlights=HairLight.honey),
  hairPlan(highBun),hairPlan(ponytail,looseWaves),plait,
  hairPlan(waistLength,looseWaves),fade,twist,sweep,brush,temples,crew]
const labels* = ["buzz","pixie","coils","bob","waves","ringlets","bun","pony","braid","long",
  "fade","twist","sweep","brush","temples","crew"]
static: doAssert labels.len==looks.len

func breeze(t:Tick):Vec3 =
  let s=int64(t).float32/48000
  vec3(2.78,0.55,-0.52)*beat(0.10,0.49,0.78,1.35,s)

proc salonShot*(actor:CastFace,t:Tick,angle:float32,moving=false,fullLength=false,
                hairLight=false,shoulders=false,rest=expression(),
                swatch=Swatch(),settled=true):Exposure =
  result=portraitStage(t,-1,not moving)
  if hairLight:
    result.art.lightPanel(root(),"hair-light",metres(0.46),metres(0.14),
      vec3(10.2,9.4,8.6),moveBy(-0.16,0.40,-0.14)*pitch(radians(1.25)))
  let profile=angle < -1
  let rear=shoulders and angle < -2
  let focal=if fullLength:36 elif rear:48 elif shoulders:56 elif profile:63 else:76
  result.photograph(lens(focal.float32,26.5,7.1),metres(1.016))
  let site=root().child("performer",moveBy(if profile and shoulders: -0.029'f32 elif profile: -0.017'f32 else:0'f32,
    if fullLength:0.176'f32 elif rear:0.088'f32 elif shoulders:0.049'f32 else: -0.014'f32,0)*yaw(radians(angle)))
  # Direct the performance in shoulder space, then carry the eye mark
  # to the stage. A rear view is still a forward gaze for the performer.
  let mark=worldPoint(0.22,0,1.3)
  let change=shiftFocus(mark,if moving:worldPoint(-0.52,0.01,1.3) else:mark,
    0.27,follow=if moving:0.80'f32 else:0'f32,lag=0.09,turn=0.40)
  func direction(t:Tick):ActingPose =
    let s=int64(t).float32/48000
    let pose=if moving:expression(blink=blinkAt(s,0.28,0.17),smile=0.28*beat(0.6,1.22,1.47,2.12,s))
             else:rest
    result=change.directLook(actor.role,t,pose)
    result.mark=site.worldPoint(Point[Local](result.mark.rawVec3))
  proc head(t:Tick):Mount=site.child("cast",direction(t).body.head)
  let note=direction(t)
  let guard=note.body.shoulderGuard()
  let load=if moving:hairResponse(t,head,breeze,guard) else:hairLoad(contact=guard)
  let first=result.art.pieces.len
  result.art.dressTorso(site,pullover,collar=note.body.collar,build=TorsoBuild.compact,swatch=swatch)
  result.art.addReaction(site,actor,note.body,note.mark,note.crown,load)
  if settled:result.art.settleHair(actor,first,load)

when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  import ./principals, ./tovin, ./mira, ./nell
  from ./binding import understudy
  let args=commandLineParams()
  if args.len<5:quit "salon DIR WIDTH SPP WORKERS HAIRS [LOOK ...]"
  createDir(args[0])
  let width=args[1].parseInt
  let base=take(width,args[2].parseInt,args[3].parseInt,height=width*6 div 5)
  let stable=getEnv("STABLE")=="1"
  let highQuality=stable or getEnv("CINEMATIC")=="1"
  let cfg=if highQuality:base.cinematic else:base
  let clean:LinearFinish=if highQuality:nil else:denoise.denoise
  let wearer=case getEnv("ACTOR","mira")
    of "mira":miraSen
    of "nell":nellArvo
    of "tovin":tovinRell
    of "vale":castList[edrinVale]
    of "understudy":understudy
    else:quit "Expected ACTOR=mira, nell, tovin, vale or understudy"
  for i in 0..labels.len:
    let name=if i==labels.len:"original" else:labels[i]
    if args.len>5 and name notin args[5..^1]:continue
    if args.len==5 and name=="original":continue
    let actor=if name=="original":wearer else:wearer.withHair(looks[i],args[4].parseInt)
    let angle=getEnv("ANGLE",if name in ["braid","pony","bun"]:"-1.22" else:"-0.18").parseFloat.float32
    let moving=getEnv("MOVE")=="1"
    let light=getEnv("HAIR_LIGHT")=="1"
    proc shot(t:Tick):Exposure=actor.salonShot(t,angle,moving,name=="long",light)
    if moving:
      let history=if stable:stabilizer() else:nil
      for frame in getEnv("FIRST","0").parseInt..getEnv("LAST","47").parseInt:
        let output=args[0]/(name & "-" & align($frame,4,'0'))
        expose(shot,frame,cfg,finish=clean,history=history).writeFrame(output)
        echo output
      continue
    let stem=args[0]/name
    expose(shot,0,cfg,finish=clean,linearPath=stem & ".lin").writeFrame(stem)
    echo stem
