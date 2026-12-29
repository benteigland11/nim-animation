## A witness camera for the two rack loads. Preserve scene time and lighting.
when isMainModule: import std/os
import sculpt
import ./meridian

proc witness*(v:Vault,t:Tick):Exposure =
  result = v.exposeVault(t,false)
  result.art.camera = composeShot(t,worldPoint(0,2.51,16.4),worldPoint(0,4.02,0),degrees(35.5)).art.camera

when isMainModule:
  let args = commandLineParams()
  if args.len < 1 or args[0] notin ["normal","drag"]:
    quit "usage: meridian_review (normal|drag) [film arguments]",1
  let v = prepare(if args[0]=="normal":190'f32 else:800'f32)
  let camera:Composition = proc(t:Tick):Exposure = v.witness(t)
  film(camera,args[1..^1])
