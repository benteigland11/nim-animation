## A flight-deck lighting pass. Same action, lens, exposure and materials as Rell.
import sculpt/cinema
from ./rell import screenTest, opticsTest
from sculpt/acting import projectedIris, ease

type PortMode* = enum original, diffuse, shutter

proc addWindow*(shot:var Exposure,t:Tick,mode=shutter) =
  if mode==original:return
  let window = root().child("window",moveBy(0,0,0.083)*yaw(radians(0.82))*pitch(radians(-0.39)))
  if mode==diffuse:
    shot.art.lightPanel(window,"day",metres(0.34),metres(0.44),vec3(10,9.15,8.65),moveBy(0,0,0.78))
    return
  shot.art.lightPanel(window,"sky",metres(0.85),metres(0.85),vec3(3.1,3.6,4.5),moveBy(0,0,1.28))
  # A slatted shade travels 44 mm as Rell looks up. It moves on the
  # simulation clock and has no dependency on mesh, camera or gaze.
  let travel = 0.044*(1-ease(5,27,float32(int64(t))/2000))
  let axis = root().child("port",moveBy(0,-0.004,0.09)*yaw(radians(0.95))*
    pitch(radians(-0.245))*roll(radians(0.16)))
  shot.art.slitLight(axis,"beam",vec3(2110,1640,1160),
    width=metres(0.071),height=metres(0.027),distance=metres(1.08),
    flagDistance=metres(0.54),flagWidth=metres(0.27),flagHeight=metres(0.16),
    gap=metres(0.03),offset=metres(travel-0.002))

proc portlight*(t:Tick,mode=shutter):Exposure =
  if mode==original:return screenTest(t)
  result = opticsTest(t,projectedIris,port=false)
  result.addWindow(t,mode)

when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  let args = commandLineParams()
  if args.len<6:quit "portlight out width samples workers original|diffuse|shutter frame [frame ...]",1
  createDir(args[0])
  let width = parseInt(args[1])
  let cfg = take(width,parseInt(args[2]),parseInt(args[3]),height=width*9 div 16)
  let clean:LinearFinish = proc(image:var Image,g:Guides) = image.denoise(g)
  let variant = parseEnum[PortMode](args[4])
  proc shot(t:Tick):Exposure = portlight(t,variant)
  for ix in 5..<args.len:
    let frame = parseInt(args[ix])
    if frame notin 0..47:quit "Expected frame 0 through 47",1
    let stem = args[0]/align($frame,4,'0')
    let picture = expose(shot,frame,cfg,finish=clean,linearPath=stem & ".lin")
    picture.writeFrame(stem)
    echo frame
