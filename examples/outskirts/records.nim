## The Unasked, Scene 4. A silent two-shot and insert covering the jammed file drawer.
import std/math
import ./catalogue
import ./readingroom
when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise

func sky(p:Point[World],ray:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let d = ray.rawVec3
  vec3(0.118,0.154,0.201)*(0.86+0.53*d[1])+vec3(0.95,0.63,0.32)*pow(max(0'f32,d[0]),4)

proc insertCamera*(t,movement,focus,dust:Tick):Exposure =
  let s = secs(focus)
  let a = action(movement)
  let drift = ease(2.5,6.5,s)
  let eye = worldPoint(0.38-drift*0.112,0.79+drift*0.029,0.559)
  let target = worldPoint(-0.046,0.673,0.116)
  result = composeShot(t,eye,target)
  result.photograph(lens(42,15,6.3),metres(0.594-0.058*drift))
  result.light.illuminate(sunlight(worldDirection(0.86,0.41,0.24),vec3(3.03,2.08,1.26),degrees(2.2)),sky,1)
  result.light.exposure = 1.21
  result.light.vignette = 0.62
  result.light.bloom = 0.081
  result.art.catalogue(a)
  result.art.hands(a,true)
  result.art.disturbed(dust)

proc records*(t:Tick):Exposure =
  if int64(t)<cut*2000: return readingRoom(t)
  insertCamera(t,t,t,t)

func recordsTake*(frame:int, width=1152, samples=28, workers=21):Take =
  # Share the rapid-gesture shutter schedule with geometry preflight.
  if samples < 1: raise newException(ValueError,"Expected positive sample count")
  let n = if frame in 98..112 or frame in 118..128 or frame in 147..155: min(5,samples) else: 1
  take(width,(samples+n-1) div n,workers,slices=n,height=width*5 div 12,shutter=degrees(120))

when isMainModule:
  let args = commandLineParams()
  if args.len!=6: quit "records out first end width samples workers",1
  let width = parseInt(args[3])
  let samples = parseInt(args[4])
  let workers = parseInt(args[5])
  createDir(args[0])
  for frame in parseInt(args[1])..<parseInt(args[2]):
    let cfg = recordsTake(frame,width,samples,workers)
    let fin:LinearFinish = proc(image:var Image,g:Guides) =
      for c in image.rgba.mitems:
        for k in 0..2: c[k] = min(15'f32,c[k])
      image.denoise(g)
    let picture = expose(records,frame,cfg,finish=fin)
    picture.writeFrame(args[0]/align($frame,4,'0'))
    echo frame," ",picture.faces," triangles"
