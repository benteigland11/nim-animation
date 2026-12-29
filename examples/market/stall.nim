## Last light at a fruit stall.
import std/[math,os,strutils,monotimes,times,json]
import sculpt/[cinema,denoise,rolling,foley,contacts]
from ../pass/summit import preparePass, mountainLight

import ./produce

const
  frames = 84
  samples = frames*2000
  startDrop = 8700
  law = Response(gravity:9.81,rebound:0.37,pairRebound:0.54,friction:0.29,rollDrag:0.108,spinDrag:8,sleepSpeed:0.078)

let motion = recordRoll([
  sphereBody([-0.293,0.424,0.112],0.036,0.114,[0.396,0.0,0.012],[0.2,1.0,-1.4]),
  sphereBody([0.116,0.036,0.151],0.036,0.122)],Tick(samples-startDrop),law)

func view(t:Tick):tuple[eye,aim:Point[World]] =
  let s = int64(t).float32/48000
  let a = ease(0,3.5,s)
  (worldPoint(0.012+0.078*a,0.19-0.051*a,0.961-0.317*a),
   worldPoint(-0.036+0.13*a,0.127-0.069*ease(0.1,1.9,s),0.02+0.092*a))

var stage:Sculpture
proc sway(t:Tick):float32 =
  let s = int64(t).float32/48000
  result = 0.017*sin(3.2*s)+0.007*cos(6.74*s)
  for h in motion.impacts:
    let age = (int64(t)-int64(h.tick)-startDrop).float32/48000
    if h.contact.second<0 and age>0:
      result += 0.118*h.contact.impulse.float32*exp(-age*4.9)*sin(age*27)

proc shot(t:Tick):Exposure =
  let (eye,aim) = view(t)
  result = composeShot(t,eye,aim)
  let cam = result.art.camera
  result.art = stage
  result.art.camera = cam
  result.art.tick = t
  result.art.sprigs(sway(t))
  let s = int64(t).float32/48000
  let l = length((aim-eye).rawVec3)
  result.photograph(lens(39,18,4.5),metres(l+0.087-0.217*ease(0.012,0.62,s)+0.108*ease(0.63,2.8,s)))
  result.light.mountainLight()
  result.light.exposure = 1.06
  result.light.diffuseBounces = 2
  result.light.halation = 0.038
  result.light.vignette = 0.48
  result.light.film = fmAgXPunchy
  result.light.bloom = 0.032
  for i in 0..1:
    let body = motion.bodyAt(i,Tick(int64(t)-startDrop))
    let pose = body.rollPose()*pitch(radians(0.8+i.float32*0.6))
    result.art.orange(root().child("loose" & $i,pose),48+i)

proc events():JsonNode =
  var score = soundStage(Tick(samples))
  for hit in motion.impacts:
    let tick = Tick(int64(hit.tick)+startDrop)
    let p = hit.contact.point
    let (eye,aim) = view(tick)
    let name = if hit.contact.second<0:"oak" else:"rind"
    score.impact(name,tick,hit.contact.impulse.float32,listener(eye,aim),
      worldPoint(p[0].float32,p[1].float32,p[2].float32))
    echo name," ",int64(tick)," ",p," ",hit.contact.impulse
  for at in countup(0,samples-1,200):
    let t = Tick(at)
    let (eye,aim) = view(t)
    score.control("leaves",t,abs(sway(t)),listener(eye,aim),worldPoint(0.066,0.27,-0.471))
    for i in 0..1:
      let b = motion.bodyAt(i,Tick(at-startDrop))
      let p = b.centre
      let energy = if p[1]<=b.radius+1e-6:b.velocity.magnitude else:0.0
      score.control("roll" & $i,t,energy.float32,listener(eye,aim),
        worldPoint(p[0].float32,p[1].float32,p[2].float32))
  result = score.cueSheet()

proc probe(t:Tick):tuple[camera:Camera,marks:seq[Point[World]]] =
  let (eye,aim) = view(t)
  result.camera = composeShot(t,eye,aim,degrees(26)).art.camera
  for i in 0..1:
    let b = motion.bodyAt(i,Tick(int64(t)-startDrop))
    let p = b.centre
    result.marks.add worldPoint(p[0].float32,p[1].float32,p[2].float32)

proc inspect():JsonNode =
  ## Measure the rendered peel at the exact impact tick, before light transport.
  result = newJArray()
  for hit in motion.impacts:
    let tick = Tick(int64(hit.tick)+startDrop)
    let art = shot(tick).art
    let other = if hit.contact.second<0:"/board1" else:"/loose1/skin"
    let gap = art.surfaceGap("/loose0/skin",other)
    var base = Inf.float32
    for obj in art.pieces:
      if string(obj.id)=="/loose0/skin":
        for v in obj.mesh.vertices:
          base = min(base,apply(obj.toWorld,v).y)
    result.add %*{"tick":int64(tick),"against":other,"gapM":gap.toFloat32,"bottomM":base}

when isMainModule:
  let args = commandLineParams()
  if args.len!=1 and args.len<5 and not (args.len==2 and args[1]=="--inspect"):
    quit "stall directory [--inspect | width samples slices frame...]"
  createDir(args[0])
  writeFile(args[0]/"events.json",$events())
  if args.len==1:quit(0)
  stage = dress()
  writeFile(args[0]/"contacts.json",inspect().pretty())
  if args[1]=="--inspect":quit(0)
  preparePass(864)
  let cfg = take(parseInt(args[1]),parseInt(args[2]),10,parseInt(args[3]),shutter=degrees(108))
  let clean:LinearFinish = proc(img:var Image,g:Guides) = img.denoise(g)
  for arg in args[4..^1]:
    let start = getMonoTime()
    let f = arg.parseInt
    if f notin 0..<frames:quit "Expected a frame in 0..83"
    let stem = args[0]/align($f,4,'0')
    let plan = if getEnv("FIXED_SHUTTER")=="1":cfg else:cfg.adaptShutter(f,probe,2.0,12)
    let linear = if getEnv("KEEP_LINEAR")=="1":stem & ".lin" else:""
    let frame = expose(shot,f,plan,finish=clean,linearPath=linear)
    frame.writeFrame(stem)
    echo f," ",frame.faces," faces ",plan.slices," slices ",(getMonoTime()-start).inMilliseconds," ms"
