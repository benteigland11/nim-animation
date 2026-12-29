## Recover the authored part and source line for an image-space pixel.
import std/[os, strutils, json]
import ../../src/output/api as writer

let args = commandLineParams()
if args.len != 3: quit "usage: pick directory/0000 x y", 2
let base = args[0]
let meta = parseFile(base & ".json")
let width = meta["width"].getInt
let height = meta["height"].getInt
let x = parseInt(args[1])
let y = parseInt(args[2])
if x < 0 or x >= width or y < 0 or y >= height: quit "pixel outside image", 2
let ids = writer.readIds(base & ".ids", width.int32, height.int32)
let depth = writer.readDepth(base & ".depth", width.int32, height.int32)
if ids.issues.len != 0: quit ids.issues[0].message, 1
if depth.issues.len != 0: quit depth.issues[0].message, 1
let i = x+y*width
let id = ids.value[i].int
if id > meta["pieces"].len: quit "pixel label is missing from manifest", 1
let piece = if id == 0: %*{"label": 0, "path": "background"} else: meta["pieces"][id-1]
echo %*{"tick": meta["tick"], "x": x, "y": y, "depthM": depth.value[i], "part": piece}
