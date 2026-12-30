## Armour that never stops working. Cut a car's skin into thick plates, and give
## every small part its own clock behind the body's.
##
## The body moves once, fast and smoothly. Each `Hand` follows it a little late
## and at its own speed: it opens, travels, and slams shut. Nothing is stored, so
## the parts stay right when a change is stopped, reversed or sampled out of order.
##
##   const crew = hands(7, leaves = 0.10, lands = 0.70, late = 0.6)
##   let skin = platesOf(flank, cols = 7, rows = 3)            # once, at module scope
##   for c in 0 ..< skin.cols:
##     for i, pose in skin.columnAt(c, crew[c].work(trail), closeUp = 0.05, tilt = 14):
##       ... place skin.plates[skin.at(c, i)] at pose
import std/[algorithm, math]
import ./[forms, mechanical_rhythm, shapes, surface]
from ./industrial import stopRecoil
from ./surface_network import bodySkin
from ./socketrail import actuatorCascade, StrokeWindow
export shapes, mechanical_rhythm, StrokeWindow

type
  Hand* = object
    ## One small part's clock: when it goes, on the body's dial, and how late.
    stroke*: Leg
    late*: float32
  Work* = object
    along*: float32  ## 0 to 1 through the whole stroke
    open*: float32   ## 0 to 1 and back: how far it is swung out of the way
    done*: float32   ## 0 to 1: how far it has travelled to its new seat
    shake*: float32  ## rings for a moment after it hits its stop

func spreadOut(i: int; seed: float32): float32 =
  let x = i.float32 * 0.61803399'f32 + seed
  x - floor(x)

func crewOf*[N: static[int]](leaves, lands, late, overlap, seed: float32): array[N, Hand] =
  ## Plain version of `hands`, without the compile-time check.
  var effort: array[N, float32]
  for i in 0 ..< N: effort[i] = 0.4'f32 * pow(4.6'f32, spreadOut(i, seed))
  let row = actuatorCascade(leaves, lands, overlap, effort)
  for i, w in row:
    result[i] = Hand(stroke: leg(w.release, w.seat), late: late * (0.55'f32 * (i.float32 + 0.5'f32) / N.float32 + 0.45'f32 * spreadOut(i * 3 + 1, seed * 1.7'f32)))

func strokes*[N: static[int]](crew: array[N, Hand]): array[N, StrokeWindow] =
  for i, h in crew: result[i] = StrokeWindow(release: h.stroke.leaves + h.late, seat: h.stroke.lands + h.late)

template hands*(n: static[int]; leaves, lands: float32; late = 0.55'f32; overlap = 0.72'f32; seed = 0.13'f32): untyped =
  ## `n` clocks between two places on the dial, up to `late` seconds behind the
  ## body. A crew that moves in step, or stands idle in the middle, does not compile.
  block:
    const crew = crewOf[n](leaves, lands, late, overlap, seed)
    const windows = crew.strokes
    checkRhythm(rhythm(minRatio = 2.2, maxGap = 0.2), windows)
    crew

func raw(h: Hand; trail: Trail; extra: float32): float32 =
  clamp((trail.ago(h.late + extra) - h.stroke.leaves) / (h.stroke.lands - h.stroke.leaves), 0'f32, 1'f32)

func work*(h: Hand; trail: Trail; after = 0'f32): Work =
  ## Where this part is now. `after` seconds later still, for the next in a row.
  let u = h.raw(trail, after)
  result.along = u
  result.open = smoothstep(0'f32, 0.34'f32, u) - smoothstep(0.60'f32, 1'f32, u)
  result.done = smoothstep(0.26'f32, 0.94'f32, u)
  if (u == 0 or u == 1) and h.raw(trail, after + 0.36'f32) != u:
    # It has just hit a stop. Find when, and let it ring.
    var lo = 0'f32
    var hi = 0.36'f32
    for _ in 0 .. 6:
      let mid = 0.5'f32 * (lo + hi)
      if h.raw(trail, after + mid) == u: lo = mid else: hi = mid
    result.shake = stopRecoil(lo, 8.5, 15)

func landed*(h: Hand; before, now: Trail): bool =
  ## Did this part hit one of its stops between two moments? For the sound of it.
  let a = h.raw(before, 0)
  let b = h.raw(now, 0)
  a != b and (b == 0 or b == 1)

# ------------------------------------------------------------------- the plates
type
  Plate* = object
    face*: Mesh             ## painted side, with rolled edges. `varying` is its place on the car
    shell*: Mesh            ## edges and back
    hinge*: Pose            ## middle of the upper edge: X along it, Y up the skin, Z outward
    wide*, tall*: float32
  Plating* = object
    cols*, rows*: int
    thick*, gap*: float32
    plates*: seq[Plate]

func at*(p: Plating; col, row: int): int = col * p.rows + row
  ## Row 0 is the top row. It stays put, and the others close up under it.

proc merged*(parts: openArray[Mesh]): Mesh =
  ## One rigid mesh from several. Plain triangles only.
  result = Mesh()
  for m in parts:
    let base = result.vertices.len.int32
    result.vertices.add m.vertices
    result.normals.add m.normals
    result.uv.add m.uv
    for t in m.triangles: result.triangles.add [base + t[0], base + t[1], base + t[2]]

proc platesOf*(skin: proc(u, v: float32): Vec3; cols, rows: int; reverse = false; thick = 0.014'f32;
               gap = 0.0035'f32; roll = 0.004'f32; fine = 5): Plating =
  ## Cuts `skin(u, v)` into closed plates with a real thickness. v = 1 is the top.
  ## Shut, they are the panel they were cut from, with a hairline between them.
  if cols < 1 or rows < 1 or not (thick > 0 and gap >= 0 and roll > 0):
    raise newException(ValueError, "Plates need at least one row and column, and a thickness")
  result = Plating(cols: cols, rows: rows, thick: thick, gap: gap)
  let side = if reverse: -1'f32 else: 1'f32
  proc normal(u, v: float32): Vec3 =
    let e = 0.002'f32
    unit(cross(skin(min(u + e, 1), v) - skin(max(u - e, 0), v), skin(u, min(v + e, 1)) - skin(u, max(v - e, 0)))) * side
  for c in 0 ..< cols:
    for r in 0 ..< rows:
      let u0 = c.float32 / cols.float32
      let u1 = (c + 1).float32 / cols.float32
      let v1 = 1 - r.float32 / rows.float32
      let v0 = 1 - (r + 1).float32 / rows.float32
      let wide = length(skin(u1, 0.5'f32 * (v0 + v1)) - skin(u0, 0.5'f32 * (v0 + v1)))
      let tall = length(skin(0.5'f32 * (u0 + u1), v1) - skin(0.5'f32 * (u0 + u1), v0))
      if min(wide, tall) < 2.5'f32 * (gap + roll): raise newException(ValueError, "Plate too small for its gap: column " & $c & ", row " & $r)
      let n = fine + 2
      # Lines across a plate: its edge, the end of the rolled lip, then evenly.
      proc line(i: int; size: float32): float32 =
        let g = 0.5'f32 * gap / size
        let lip = g + roll / size
        if i == 0: g elif i == n: 1 - g
        else: lerp(lip, 1 - lip, (i - 1).float32 / (n - 2).float32)
      proc on(i, j: int; depth: float32): Vec3 =
        let u = lerp(u0, u1, line(i, wide))
        let v = lerp(v0, v1, line(j, tall))
        let rolled = if i == 0 or j == 0 or i == n or j == n: 0.55'f32 * roll else: 0'f32
        skin(u, v) - normal(u, v) * (if depth > 0: depth else: rolled)
      proc grid(u: float32): int = int(round(u * n.float32))
      var p: Plate
      p.face = bodySkin(n, n, proc(u, v: float32): Vec3 = on(grid(u), grid(v), 0), reverse)
      var walls = @[patch(n, n, proc(u, v: float32): Point[Local] =
        let q = on(grid(if reverse: u else: 1 - u), grid(v), thick)
        localPoint(q[0], q[1], q[2]))]
      proc wall(edge: proc(i: int; depth: float32): Vec3; flip: bool) =
        walls.add patch(n, 1, proc(u, v: float32): Point[Local] =
          let q = edge(grid(if flip != reverse: 1 - u else: u), if v > 0.5: 0'f32 else: thick)
          localPoint(q[0], q[1], q[2]))
      wall(proc(i: int; depth: float32): Vec3 = on(i, 0, depth), false)
      wall(proc(i: int; depth: float32): Vec3 = on(i, n, depth), true)
      wall(proc(i: int; depth: float32): Vec3 = on(0, i, depth), true)
      wall(proc(i: int; depth: float32): Vec3 = on(n, i, depth), false)
      p.shell = merged(walls)
      p.shell.validate()
      let um = 0.5'f32 * (u0 + u1)
      let root = 0.5'f32 * (on(0, n, 0) + on(n, n, 0))
      let foot = 0.5'f32 * (on(0, 0, 0) + on(n, 0, 0))
      # Turn about the outer face at the top edge, square to the plate itself.
      let out0 = normal(um, 0.5'f32 * (v0 + v1))
      let y = unit(root - foot)
      let z = unit(out0 - y * dot(out0, y))
      let x = cross(y, z)
      p.hinge = moveBy(root[0], root[1], root[2])
      for k in 0 .. 2:
        p.hinge.cols[0][k] = x[k]
        p.hinge.cols[1][k] = y[k]
        p.hinge.cols[2][k] = z[k]
      p.wide = wide
      p.tall = length(root - foot)
      result.plates.add p

proc columnAt*(p: Plating; col: int; rows: openArray[Work]; closeUp, tilt: float32; swing = 34'f32;
               lift = 0'f32): seq[Pose] =
  ## Poses for one column, top row first. Every plate swings its lower edge out,
  ## slides up `closeUp` metres under the plate above, and settles at `tilt` degrees.
  ## A plate stays open for as long as the next one is still underneath it, in
  ## either direction, so they never pass through each other.
  if rows.len != p.rows: raise newException(ValueError, "One stroke per row")
  var slide, angle = newSeq[float32](p.rows)
  var closeUp = closeUp
  for r in 0 ..< p.rows: closeUp = min(closeUp, 0.42'f32 * p.plates[p.at(col, r)].tall)
  for r, w in rows:
    slide[r] = closeUp * r.float32 * w.done
    angle[r] = tilt * w.done + swing * w.open * (0.75'f32 + 0.5'f32 * spreadOut(col * 5 + r, 0.3)) + 5 * abs(w.shake)
  for r in countdown(p.rows - 2, 0):
    let up = p.plates[p.at(col, r)]
    let under = slide[r + 1] - slide[r]
    if under > 0:
      # The lower plate has gone `under` metres beneath this one. Clear its top
      # edge, and clear it again where this plate ends and it has swung outward.
      let top = max(0.25'f32 * up.tall, up.tall + p.gap - under)
      let spare = 1.35'f32 * p.thick + 0.003'f32
      let need = max(arcsin(min(0.9'f32, spare / top)),
        arcsin(min(0.9'f32, (spare + max(0'f32, up.tall - top) * tan(degToRad(angle[r + 1]))) / up.tall)))
      angle[r] = max(angle[r], radToDeg(need) * smoothstep(0'f32, max(p.gap, 0.001'f32), under))
  for r in 0 ..< p.rows:
    let home = p.plates[p.at(col, r)].hinge
    # Travel along the skin, from this plate's hinge towards the ones above.
    var spot = home
    var left = slide[r]
    var k = r
    while left > 0 and k > 0:
      let step = p.plates[p.at(col, k - 1)].tall + p.gap
      spot = settle(p.plates[p.at(col, k)].hinge, p.plates[p.at(col, k - 1)].hinge, min(1'f32, left / step))
      left -= step
      dec k
    result.add spot * moveBy(0, 0, lift * rows[r].done) * pitch(radians(-degToRad(angle[r]))) * home.invert

func byLateness*[N: static[int]](crew: array[N, Hand]): array[N, Hand] =
  ## The same crew in order of finishing, for a wave that runs one way.
  result = crew
  result.sort(proc(a, b: Hand): int = cmp(a.stroke.lands + a.late, b.stroke.lands + b.late))
