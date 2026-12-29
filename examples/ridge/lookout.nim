## A winter morning above the cloud line.
import std/[math,os,strutils,monotimes,times,json]
import sculpt/[denoise,foley,effects,surface]
import ./billy
from ../pass/summit import preparePass, mountainLight

const frames=72
const stone=14320
var animal:Billy
let bare=getEnv("BARE")=="1"

func pulse(x,w:float32):float32=exp(-x*x/(w*w))
func act(t:Tick):Look =
  let s=int64(t).float32/48000
  let cue=(int64(t)-stone).float32/48000
  let lift=ease(0.63,1.41,s)
  let turn=ease(0.72,1.71,s)
  result=Look(turn:0.45+1.07*turn-0.38*ease(1.72,2.71,s)+0.013*sin(4.23*s),nod:0.098-0.25*lift+0.065*ease(1.43,2.08,s)+0.039*pulse(s-2.102,0.127)+0.014*sin(7.26*s),
    tilt:0.031*cos(3*s)+0.049*pulse(s-1.63,0.26),ear:0.37*pulse(cue-0.24,0.087)-0.23*pulse(cue-0.398,0.105)+0.119*pulse(s-2.26,0.12)+0.049*sin(6*s),
    blink:pulse(s-1,0.061)+0.33*pulse(s-2.064,0.067),gaze:ease(0.48,0.88,s),wind:0.21+0.33*sin(s*4.2)+0.96*pulse(s-1.96,0.39),
    breath:pulse(s-1.79,0.38))

func blow(t:Tick):float32 =
  let s=int64(t).float32/48000
  pulse(s-2.07,0.163)+0.32*pulse(s-2.32,0.19)

func eddies(p:Point[World],t:Tick):float32 {.raises:[].} =
  let s=int64(t).float32/48000
  let q=p.rawVec3*27-vec3(2.1,1.4,3.1)*s
  clamp(0.8+1.72*fbm3(q,4,48),0'f32,1.83'f32)

proc exhale(air:var Atmosphere,t:Tick) =
  if int64(t)<70000:return
  air=mist(worldPoint(-0.56,-0.36,-0.051),worldPoint(0.341,0.17,0.817),0,
    vec3(1.22,1.33,1.47),[81,53,81],metres(0.009),0.93)
  air.puffField=eddies
  for j in 0..1:
    let sign=if j==0:1'f32 else: -1'f32
    air.plume(t,proc(birth:Tick):Vent =
      let state=act(birth)
      let dir=apply(state.skullPose,Direction[Local](vec3(-0.89,-0.54,0.48*sign)))
      Vent(source:state.nostril(sign),velocity:dir.rawVec3*1.46,rate:blow(birth)),
      metres(0.019),seconds(0.72),wind=vec3(-0.37,0.27,0.13),spread=0.164,
      drag=4.8,turbulence=0.078,density=6.1,intervalTicks=660,seed=uint32(700+j))

func view(t:Tick):tuple[eye,aim:Point[World]] =
  let s=int64(t).float32/48000
  let drift=ease(0,3,s)
  (worldPoint(-0.09+0.094*drift,-0.041,1.92-0.356*drift),
   worldPoint(-0.059+0.083*drift,0.012+0.054*drift,0))

proc camera(t:Tick):Exposure =
  let (eye,aim)=view(t)
  result=composeShot(t,eye,aim)
  let iris=apply(act(t).headPose,localPoint(-0.049,0.014,0.078))
  let d=dot(iris.rawVec3-eye.rawVec3,unit((aim-eye).rawVec3))
  result.photograph(lens(46,18,3.0),metres(d))

proc probe(t:Tick):tuple[camera:Camera,marks:seq[Point[World]]] =
  let state=act(t)
  result.camera=camera(t).art.camera
  for side in [-1'f32,1'f32]:
    result.marks.add state.nostril(side)
    let tip=apply(state.headPose,localPoint(0.139,0.298,side*0.091))
    result.marks.add Point[World](tip.rawVec3)
    result.marks.add state.earTip(side)

proc sounds():JsonNode =
  var stage=soundStage(Tick(frames*2000))
  for j,sample in [stone,stone+4970,stone+8120]:
    let t=Tick(sample)
    let (eye,aim)=view(t)
    stage.impact("scree",t,[0.17'f32,0.079,0.034][j],listener(eye,aim),
      worldPoint(1.47-0.19*j.float32,-0.29-0.16*j.float32,-0.53+0.17*j.float32))
  for n in countup(0,frames*2000-1,240):
    let t=Tick(n)
    let (eye,aim)=view(t)
    let mic=listener(eye,aim)
    let state=act(t)
    let ear=state.earTip(1)
    let speed=length((ear-act(Tick(n-240)).earTip(1)).rawVec3)*200
    stage.control("ear",t,speed,mic,ear)
    stage.control("coat",t,abs(state.wind),mic,worldPoint(0.17,-0.24,0.137))
    for sign in [-1,1]:
      stage.control("air" & $sign,t,blow(t),mic,state.nostril(sign.float32))
  stage.cueSheet()

proc shot(t:Tick):Exposure =
  result=camera(t)
  result.art.addBilly(animal,act(t),bare)
  result.light.mountainLight()
  result.light.air.exhale(t)
  result.light.sun=sunlight(Direction[World](unit(vec3(-0.92,0.455,0.18))),vec3(7.4,5.35,3.83),degrees(1.85))
  result.light.exposure=1.074
  result.light.film=fmAgX
  result.light.vignette=0.35
  result.light.halation=0.041
  result.light.bloom=0.038

when isMainModule:
  let args=commandLineParams()
  if args.len!=1 and args.len<4:quit "lookout directory [width samples frame...]"
  createDir(args[0])
  writeFile(args[0]/"events.json",$sounds())
  if args.len==1:quit(0)
  animal=makeBilly(parseFloat(getEnv("DENSITY","1")).float32)
  preparePass(832)
  let cfg=take(parseInt(args[1]),parseInt(args[2]),12,2,shutter=degrees(118))
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  for arg in args[3..^1]:
    let f=parseInt(arg)
    if f notin 0..<frames:quit "Expected frame 0 through 71"
    let start=getMonoTime()
    let plan=cfg.adaptShutter(f,probe,2.3,5)
    let stem=args[0]/align($f,4,'0')
    let frame=expose(shot,f,plan,finish=clean,linearPath=stem & ".lin")
    frame.writeFrame(stem)
    echo f," ",plan.slices," slices ",(getMonoTime()-start).inMilliseconds," ms"
