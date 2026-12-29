## Public shot surface for reviewed production techniques. Export by name so
## adding a proc to a shared engine module never silently promotes it.
import std/[macros, strutils]
# Alias modules so exporting a same-named function (e.g. finalRender)
# cannot also export every other declaration from that module.
import ./cinema as lensApi, ./subtext as performanceApi, ./tailoring as costumeApi
import ./speech as speechApi, ./actorplan as actorApi, ./laughter as laughApi
import ./finalrender as deliveryApi, ./denoise as filterApi

macro publishShotApi(): untyped =
  result = newNimNode(nnkExportStmt)
  for row in staticRead("production.api").splitLines:
    if row.len == 0 or row[0] == '#': continue
    let entry = row.splitWhitespace()
    for i in 1..<entry.len:
      result.add ident(entry[i])

publishShotApi()
