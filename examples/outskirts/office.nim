## Vale's desk at two ends of the story. The morning opens on the corrected
## draft, then focus travels out of the window to the celebration. At dusk the
## cup has been washed and put back, and the camera stays with it.
##
## The desktop is y = 0 and the window is z = 0, in metres (see study.nim).
import std/math
import sculpt/cinema
import ./basin, ./study

const
  seat = vec3(0.044,0.231,0.961)
  draft = vec3(-0.072,0.047,0.408)
  rooftops = vec3(12,31,-720)   ## Where the camera ends its tilt.
  pullStart = 1.6'f32           ## Seconds. The tilt and the focus move together.
  pullEnd = 3.4'f32             ## Over before the first rocket at 3.74 s.

func aimAt(t:Tick):Vec3 =
  # Blend directions, not targets, so the tilt keeps an even speed.
  let u = ease(pullStart,pullEnd,secs(t))
  seat+unit(unit(draft-seat)*(1-u)+unit(rooftops-seat)*u)

proc officeShot*(t:Tick):Exposure =
  ## 168 frames at 24 fps, one morning. The steam and the distant plumes share
  ## the one volume grid, and change over once the desk has left the frame.
  let near = metres(length(draft-seat))
  result = composeShot(t,Point[World](seat),Point[World](aimAt(t)),
                       near=metres(0.018),far=metres(4900))
  result.photograph(lens(41,15,4.1),
    pullFocus(near,metres(720),ease(pullStart,pullEnd,secs(t))))
  result.light.environment = daylight
  result.light.keyDir = unit(vec3(-0.52,0.31,-0.81))
  result.light.key = vec3(4.58,2.68,1.16)
  result.light.fill = vec3(0.32,0.42,0.58)
  result.light.exposure = 0.68
  result.light.vignette = 0.53
  result.light.bloom = 0.07
  result.light.filterRay = glazing
  result.art.study()
  result.art.districts()
  result.art.transit(t)
  if secs(t)<pullEnd: result.light.air.steam(t)
  result.celebration(t)

proc coda*(t:Tick):Exposure =
  ## 120 frames at 24 fps, last light on the cleared desk.
  let drift = 0.006*ease(0,5,secs(t))
  result = composeShot(t,Point[World](seat-vec3(drift,0,drift)),Point[World](draft),
                       near=metres(0.018),far=metres(4900))
  result.photograph(lens(46,15,4.1),metres(length(draft-seat)-0.021))
  result.light.environment = dusk
  result.light.keyDir = unit(vec3(-0.496,0.203,-1))
  result.light.key = vec3(3.1,1.42,0.51)
  result.light.fill = vec3(0.21,0.25,0.38)
  result.light.exposure = 0.9
  result.light.vignette = 0.53
  result.light.bloom = 0.048
  result.light.filterRay = glazing
  result.art.study(cleared=true)
  result.art.districts()
  result.art.transit(t)

when isMainModule:
  import std/[os,strutils]
  let args = commandLineParams()
  if args.len notin 6..7 or (args.len==7 and args[6]!="passes"):
    quit "SCULPT_CODA=0|1 office DIR FIRST END WIDTH SPP WORKERS [passes]",1
  let evening = getEnv("SCULPT_CODA")=="1"
  let shot:Composition = if evening: coda else: officeShot
  let width = parseInt(args[3])
  let cfg = take(width,parseInt(args[4]),parseInt(args[5]),height=width*5 div 12)
  createDir(args[0])
  for frame in parseInt(args[1])..<parseInt(args[2]):
    if frame notin 0..<(if evening: 120 else: 168): quit "Frame outside the shot"
    let picture = expose(shot,frame,cfg)
    picture.writeFrame(args[0]/align($frame,4,'0'),args.len==7)
    echo frame," ",picture.names.len," pieces"
