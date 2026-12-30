## How busy is a machine? Counts the things that move on their own.
##
## A whole arm swinging is one motion, however many parts it has. Forty catches
## closing at their own moments are forty. Compare two moments a frame apart:
##
##   echo bustle(before, after).motions
import std/[math, tables]
import ./api

type
  Bustle* = object
    parts*: int      ## render pieces in the machine
    motions*: int    ## groups of parts that each moved differently
    moving*: int     ## parts that do not simply ride with the largest group
  Travel = Affine[World, World]

func near(a, b: Travel; tolerance: float32): bool =
  for i in 0 .. 3:
    for j in 0 .. 2:
      if abs(a.cols[i][j] - b.cols[i][j]) > tolerance: return false
  true

proc bustle*(before, after: Sculpture; under = ""; tolerance = 0.0008'f32): Bustle =
  ## `under` keeps only parts whose name starts with it. `tolerance` is metres
  ## for travel and radians for turns: less than that between frames is still.
  if before.pieces.len != after.pieces.len: raise newException(ValueError, "The machine gained or lost parts between the two moments")
  var bins: Table[array[3, int], seq[int]]
  var travels: seq[Travel]
  var counts: seq[int]
  for i, p in after.pieces:
    let was = before.pieces[i]
    if was.id.string != p.id.string: raise newException(ValueError, "Parts changed order at " & p.id.string)
    if under.len > 0 and (p.id.string.len < under.len or p.id.string[0 ..< under.len] != under): continue
    inc result.parts
    let inv = inverse(was.toWorld)
    if inv.issues.len > 0: raise newException(ValueError, "Flattened part " & p.id.string)
    let t = compose(p.toWorld, inv.value)
    let size = 8 * tolerance
    var home: array[3, int]
    for k in 0 .. 2: home[k] = int(floor(t.cols[3][k] / size))
    var found = -1
    block search:
      for dx in -1 .. 1:
        for dy in -1 .. 1:
          for dz in -1 .. 1:
            for g in bins.getOrDefault([home[0] + dx, home[1] + dy, home[2] + dz]):
              if near(travels[g], t, tolerance): found = g; break search
    if found < 0:
      found = travels.len
      travels.add t
      counts.add 0
      bins.mgetOrPut(home, @[]).add found
    inc counts[found]
  result.motions = travels.len
  var most = 0
  for n in counts: most = max(most, n)
  result.moving = result.parts - most
