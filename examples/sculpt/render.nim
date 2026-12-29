## Compatibility launcher. New shots can run directly with film(myShot).
import std/os
import ../../src/sculpt
import ./heliotrope, ./vermilion, ./confluence
let args = commandLineParams()
if args.len == 0: quit "expected flower, silk or alloy", 2
case args[0]
of "flower": film(flower, args[1..^1])
of "silk": film(textile, args[1..^1])
of "alloy": film(alloy, args[1..^1])
else: quit "unknown shot", 2
