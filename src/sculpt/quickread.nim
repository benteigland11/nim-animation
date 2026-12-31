## Read a big JSON file once, and the same data in milliseconds from then on. A packed copy
## stands beside it as `NAME.quick`, and is made again whenever the file is written.
##
##   let take = quickRead(path, FightTake)
import std/[json, jsonutils, os, times]
import ./packing

const quickVersion = 1

proc quickRead*(path: string, T: typedesc, least = 100_000): T =
  ## The file as a `T`. Files under `least` bytes are simply read.
  let info = getFileInfo(path)
  if info.size < least: return parseFile(path).jsonTo(T)
  let made = info.lastWriteTime
  let mark = "sculpt quick " & $quickVersion & " " & $info.size & " " & $made.toUnix & "." & $made.nanosecond & " " & layout(T) & "\n"
  let quick = path & ".quick"
  if fileExists(quick):
    try:
      let text = readFile(quick)
      if text.len > mark.len and text[0 ..< mark.len] == mark:
        var at = mark.len
        text.unpack(at, result)
        if at == text.len: return
    except IOError, ValueError: discard
  result = parseFile(path).jsonTo(T)
  # Two programs may do this at once, so it only appears whole. No room for it is no fault.
  let half = quick & "." & $getCurrentProcessId()
  try:
    var text = mark
    text.pack result
    writeFile(half, text)
    moveFile(half, quick)
  except CatchableError: discard tryRemoveFile(half)
