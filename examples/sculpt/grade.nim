## Develop one or more cached linear frames with the same finish used by expose.
import std/[os, strutils, math, monotimes, times]
import sculpt/director

when isMainModule:
  let args = commandLineParams()
  if args.len < 7: quit "grade NEW_DIRECTORY aces|agx|punchy STOPS BLOOM HALATION GRAIN FRAME.lin ..."
  let film = case args[1]
             of "aces": fmAcesLegacy
             of "agx": fmAgX
             of "punchy": fmAgXPunchy
             else: quit "Unknown film"
  let gain = pow(2.0,parseFloat(args[2])).float32
  if not (gain>0 and isFinite(gain)): quit "Invalid exposure"
  let bloom = parseFloat(args[3]).float32
  let halation = parseFloat(args[4]).float32
  let grain = parseFloat(args[5]).float32
  if dirExists(args[0]): quit "Use a new output directory"
  createDir(args[0])
  for path in args[6..^1]:
    let then = getMonoTime()
    let stem = splitFile(path).name
    let dst = args[0]/stem
    if fileExists(dst & ".ppm"): quit "Duplicate frame " & stem
    let seed = if grain>0: parseUInt(stem).uint32*7919'u32 else: 0'u32
    var image = readLinear(path)
    for pixel in image.rgba.mitems:
      for k in 0..2: pixel[k] *= gain
    image.develop(bloom,film,halation,grain,seed)
    RenderedFrame(image:move(image)).writeFrame(dst)
    echo stem, " ", (getMonoTime()-then).inMilliseconds, " ms"
