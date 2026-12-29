## Separate material and light study for the coda, with finite area emitters.
import std/[os,strutils]
import sculpt/cinema
import ./basin, ./study

proc printShot(t:Tick):Exposure =
  let eye = worldPoint(0.044,0.231,0.961)
  let centre = worldPoint(-0.072,0.047,0.408)
  result = composeShot(t,eye,centre,near=metres(0.018))
  result.light = meshLights(2)
  result.photograph(lens(49,15,4.1),metres(length(eye-centre)-0.021))
  result.light.vignette = 0.53
  result.light.bloom = 0.048
  result.art.study(cleared=true)

  let panel = patch(1,1,proc(u,v:float32):Point[Local] = localPoint(u-0.5,v-0.5,0))
  proc light(power:Vec3):Finish = enamel(vec3(0,0,0),glow=power)
  assembly result.art,root():
    part "sun",panel,light(vec3(387,162,52)),fit(-0.422,0.186,-0.206,0.089,0.067,1)
    part "sky",panel,light(vec3(0.69,0.83,1.18)),fit(-0.14,0.47,-0.245,1.82,0.94,1)
    part "bounce",panel,light(vec3(1.29,1.04,0.73)),
      moveBy(0.57,0.31,0.63)*yaw(radians(Turn/4))*stretch(0.58,0.48,1)
    part "wall",panel,light(vec3(0.27,0.35,0.51)),fit(-0.36,0.383,1.19,0.59,0.75,1)

when isMainModule:
  let args = commandLineParams()
  if args.len!=4: quit "proof stem width spp workers",1
  let width = parseInt(args[1])
  let cfg = take(width,parseInt(args[2]),parseInt(args[3]),height=width*5 div 12)
  expose(printShot,60,cfg).writeFrame(args[0])
