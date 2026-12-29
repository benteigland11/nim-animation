## Matched close-ups on an existing You Quit performance. Keep the eye mark,
## lens, light, speech clock and head fixed to isolate articulation.
import std/[os, strutils, json, monotimes, times]
import sculpt/[actorplan, speech, cinema, denoise]
when defined(sculptDevelopment):
  import sculpt/development
import ../outskirts/expression_study

type Speaker = enum tovin, corin, vale

proc reading(work:string, line:int, amount:float32):tuple[actor:Speaker,plan:ActorPlan] =
  let row=parseFile(work/"timing.json")[line]
  let who=parseEnum[Speaker](row["role"].getStr)
  let duration=row["samples"].getInt
  var phones:seq[Phone]
  var words:seq[WordWindow]
  var levels:seq[float32]
  for p in row["phones"]:phones.add (p[0].getInt,p[1].getStr)
  for w in row["windows"]:words.add (w[0].getInt,w[1].getInt,w[2].getInt,w[3].getInt)
  for x in row["levels"]:levels.add x.getFloat.float32
  let fitted=phones.fitWords(words,duration)
  let track=when defined(sculptDevelopment):expressiveSpeech(fitted,duration,amount)
            else:speechTrack(fitted,duration)
  let voice=readDelivery(readFile(work/"voices"/($line & ".wav")),who==corin,duration)
  let cue=actorLine(who,row["start"].getInt,voice,track,levels)
  result=(who,actorPlan(who,studyCast[ord(who)].role.identityKey,[cue],mirror=who==corin))

when isMainModule:
  if paramCount()<6:quit "diction_study WORK DIR LINE FIRST PAST AMOUNT [--detail] [--stock] [--gpu=MODEL_OR_EGL_INDEX] [--hip] [--resident|--pipeline] [--samples=N] [--linear]",2
  var detail,stock,hip,resident,pipeline,linear=false
  var samples=0
  var gpu=""
  for i in 7..paramCount():
    case paramStr(i)
    of "--detail":detail=true
    of "--stock":stock=true
    of "--hip":hip=true
    of "--resident":resident=true
    of "--pipeline":pipeline=true;hip=true
    of "--linear":linear=true
    else:
      if paramStr(i).startsWith("--gpu="):
        gpu=paramStr(i)[6..^1].strip
        if gpu.len==0:quit "Expected a model or device index",2
      elif paramStr(i).startsWith("--samples="):
        samples=paramStr(i)[10..^1].parseInt
        if samples notin 1..1024:quit "Expected 1..1024 samples",2
      else:quit "Unknown option " & paramStr(i),2
  if resident and pipeline:quit "Choose one GPU mode",2
  if (resident or pipeline) and gpu.len==0:quit "GPU mode needs --gpu=MODEL_OR_EGL_INDEX",2
  let amount=paramStr(6).parseFloat.float32
  when not defined(sculptDevelopment):
    if amount!=0:quit "Compile with -d:sculptDevelopment for expressive articulation",2
  let (actor,plan)=reading(paramStr(1),paramStr(3).parseInt,amount)
  let dir=paramStr(2)
  createDir(dir)
  var cfg=if detail:take(640,8,12,height=320) else:take(400,4,12,height=432)
  if samples>0:cfg.samples=samples
  var filter:LinearFinish=denoise.denoise
  when defined(sculptDevelopment):
    let mode=if pipeline:RenderDevice.gpuPipeline elif resident:RenderDevice.gpuResident else:RenderDevice.gpuPreview
    let renderer=if gpu.len==0:openRenderer(RenderDevice.cpu)
                 elif gpu[0] in {'0'..'9'} and ' ' notin gpu:openRenderer(mode,parseInt(gpu))
                 else:openRenderer(mode,gpu)
    echo renderer.deviceName
    cfg=cfg.usingRenderer(renderer,hip=hip)
    if hip:
      filter=nil
      echo "Denoising on HIP"
  else:
    if gpu.len>0 or hip:quit "GPU preview needs -d:sculptDevelopment -d:animWithGl",2
  var poseMs=0.0
  proc shot(t:Tick):Exposure =
    let poseStart=getMonoTime()
    let pose=plan.playAt(int(t))
    result=studyShot(ord(actor),t,pose.speech.face,true,pose.speech.tongue,stock)
    if detail:
      let role=studyCast[ord(actor)].role
      var seam=role.anatomy.mouth
      seam[1]-=(role.eyes[0][1]+role.eyes[1][1])*0.5
      result.art.camera.eye=worldPoint(0.07,seam[1]+0.03,1.08)
      result.art.camera.target=worldPoint(seam[0],seam[1]-0.004,seam[2])
      result.photograph(lens(85,3.6,16),metres(1.08-seam[2]))
    else:
      result.photograph(lens(85,15,10),metres(1.008))
    poseMs+=float64((getMonoTime()-poseStart).inMicroseconds)/1000
  let history=stabilizer()
  for frame in paramStr(4).parseInt..<paramStr(5).parseInt:
    poseMs=0
    let start=getMonoTime()
    let stem=dir/align($frame,4,'0')
    expose(shot,frame,cfg,finish=filter,history=history,
           linearPath=(if linear:stem & ".lin" else:"")).writeFrame(stem)
    echo actor," ",frame," ",(getMonoTime()-start).inMilliseconds," ms"
    when defined(sculptDevelopment):
      if gpu.len>0:echo renderer.lastTiming," poseMs: ",poseMs
  when defined(sculptDevelopment):renderer.close()
