## Morning on the terrace. Relight the bell and silk against the flight set.
import std/[os,strutils]
import sculpt/[cinema,denoise]
from ../bell/bell import terraceShot
from ./summit import preparePass, mountainLight

when isMainModule:
  let args = commandLineParams()
  if args.len < 2: quit "terrace directory frame..."
  createDir(args[0])
  preparePass()
  let terrace = terraceShot()
  let morning:Composition = proc(t:Tick):Exposure =
    result = terrace(t)
    result.light.mountainLight()
    result.photograph(lens(51,18,9),metres(result.light.focus))
  let clean:LinearFinish = proc(img:var Image,g:Guides) = img.denoise(g)
  let cfg = take(1024,3,8,16,shutter=degrees(108))
  for arg in args[1..^1]:
    let f = parseInt(arg)
    if f notin 0..143: quit "Expected a frame in 0..143"
    let stem = args[0]/align($f,4,'0')
    let image = expose(morning,f,cfg,finish=clean,linearPath=stem & ".lin")
    image.writeFrame(stem)
    echo "Wrote ",stem
