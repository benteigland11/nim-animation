import std/[os,strutils]
import sculpt/cinema
import ./essay
import ./ridge
import ./burn
import ./bulletin
import ./window
when isMainModule:
  let args = commandLineParams()
  if args.len notin 8..9: quit "first {ridge|macro|essay|signal|window|burn} directory first end width spp workers slices [passes]",1
  let shot:Composition = case args[0]
    of "essay": essay.essay
    of "macro": macroLens
    of "ridge": ridgeShot
    of "burn": staticFire
    of "signal": signalShot
    of "window": officeShot
    else: quit "unknown insert",1
  let w = parseInt(args[4])
  let cfg = take(w,parseInt(args[5]),parseInt(args[6]),parseInt(args[7]),height=w*5 div 12)
  createDir(args[1])
  for i in parseInt(args[2])..<parseInt(args[3]):
    let frame = expose(shot,i,cfg)
    frame.writeFrame(args[1]/align($i,4,'0'),args.len==9)
    echo i," ",frame.names.len," parts ",frame.faces," triangles"
