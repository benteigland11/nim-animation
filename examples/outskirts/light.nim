## Lighting-only changes on the original office takes. All dimensions in metres.
import std/math
import sculpt/cinema
import ./window, ./basin
when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  import sculpt/meter

func lastLight(eye:Point[World],ray:Direction[World],t:Tick):Vec3 {.raises:[].} =
  # Low-frequency radiance of the unseen walls and the open window.
  let d = ray.rawVec3
  let up = ease(-0.14,0.81,d[1])
  let opening = ease(0.08,-0.25,d[2])
  let wall = vec3(0.075,0.074,0.094)*(0.54+0.38*up+0.67*max(d[0],0'f32))
  let sky = vec3(0.31,0.39,0.66)*(0.16+0.84*up)+dusk(eye,ray,t)*1.47
  let light = max(0'f32,dot(d,vec3(0.914,0.247,0.32)))
  wall+(sky-wall)*opening+vec3(0.87,0.595,0.336)*pow(light,8)

const rising = vec3(-0.219,0.144,-0.966)
func morningLight(eye:Point[World],ray:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let d = ray.rawVec3
  const axis = unit(rising)
  let sky = basinSky(ray,t,axis[0],axis[1],0)
  if eye.z<0: return sky
  let opening = ease(0,-0.43,d[2])
  let wall = vec3(0.19,0.185,0.212)*(0.8+0.44*d[1]+0.52*d[0])
  wall+(sky-wall)*opening

proc relight*(s:var Exposure, morning=false, bounces=2) =
  if morning:
    let sun = sunlight(Direction[World](rising),vec3(9.2,5.81,2.56),degrees(0.88))
    s.light.illuminate(sun,morningLight,bounces)
    s.light.exposure *= 1.14
  else:
    let sun = sunlight(worldDirection(-0.496,0.203,-1),vec3(9.81,4.33,1.35),degrees(2.63))
    s.light.illuminate(sun,lastLight,bounces)
    s.light.exposure = 1

proc litOffice*(morning:bool,bounces=2,directOnly=false):Composition =
  result = proc(t:Tick):Exposure =
    result = if morning: officeShot(t) else: coda(t)
    result.relight(morning,bounces)
    if directOnly:
      # Retain sky visibility and the exact disc, lens and exposure of the take.
      result.light.bounceSky = false
      result.light.diffuseBounces = 0

proc sensor*(image:var Image,morning:bool) =
  ## Limit the intense visible star only in the recorded image. The illumination
  ## calculation itself always sees the full linear energy.
  if morning:
    for c in image.rgba.mitems:
      for i in 0..2: c[i] = min(19'f32,c[i])

when isMainModule:
  let args = commandLineParams()
  if args.len notin 8..9 or args[0] notin ["morning","coda"] or
      (args.len==9 and args[8] notin ["--passes","--meter","--direct"]):
    quit "light {coda|morning} directory first end width spp workers bounces [--passes|--meter|--direct]",1
  let width = parseInt(args[4])
  let morning = args[0]=="morning"
  let shot = litOffice(morning,parseInt(args[7]),args.len==9 and args[8]=="--direct")
  let settings = take(width,parseInt(args[5]),parseInt(args[6]),height=width*5 div 12)
  let start = parseInt(args[2])
  let stop = parseInt(args[3])
  if start<0 or stop<=start: quit "Expected a nonempty frame range",1
  createDir(args[1])
  for frame in start..<stop:
    let stem = args[1]/align($frame,4,'0')
    if args.len==9 and args[8]=="--meter":
      for r in shot.meter(frame,settings,["/","/stoneware","/study/desk"],19):
        echo frame," ",r
      continue
    let finish:LinearFinish = proc(image:var Image,guides:Guides) =
      image.sensor(morning)
      if getEnv("RAW")=="1":
        var grain = image
        grain.develop(if morning:0.075'f32 else:0.126'f32)
        RenderedFrame(image:grain).writeFrame(stem & "-raw")
      image.denoise(guides)
    let picture = expose(shot,frame,settings,finish=finish)
    picture.writeFrame(stem,args.len==9 and args[8]=="--passes")
    echo frame," ",picture.names.len," pieces"
