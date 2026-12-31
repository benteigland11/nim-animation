## Movement in plain grey: the real shapes through the real cameras, with no colour, light or
## dust, so a whole film can be watched again a few seconds after a change. Judge timing,
## weight, contact, staging and cuts here. Nothing about the look can be judged here.
##
##   let film = proc(frame: int): ClayFrame = (lens: ..., shown: @[clay(robot, 0.75), clay(car, 0.45)])
##   film.renderClay("build/film/clay.mp4", 0, frames)
##   movie.compileEdit().renderClay("build/film/clay.mp4", 0, frames)   # a composed scene
##
## Every frame is drawn in a copy of the program, many at once, so `film` may only read.
import std/[math, os, osproc, streams, strformat, tables]
import ./[api, compose, director, spread]

type
  ClayLens* = tuple[eye, aim: Vec3; mm: float32]
  ClayPart* = tuple[art: Sculpture; shade: float32]
    ## Who is who, by how pale the clay is: 0 is black, 1 white.
  ClayFrame* = tuple[lens: ClayLens; shown: seq[ClayPart]]
  Form = object
    ## A mesh with its small detail melted together.
    keep: Mesh
    points: seq[Vec3]
    triangles: seq[array[3, int32]]
    low, high, middle: Vec3
    radius: float32
    used: int
  Spot = object
    x, y, w: float32            ## Pixels, and one over the distance. Behind the lens w is 0.
  Bench* = ref object
    ## One picture, and what stays the same from one to the next.
    wide*, high*: int
    picture*: seq[uint8]        ## One grey byte a pixel, from the top.
    depth: seq[float32]         ## One over the distance. 0 is the sky.
    forms: Table[pointer, Form]
    count: int
    world: seq[Vec3]
    spots: seq[Spot]

const
  sun = vec3(0.36, 0.86, 0.36)
  near = 0.1'f32

func clay*(art: Sculpture; shade = 0.7'f32): ClayPart = (art, shade)

proc bench*(wide = 800; high = 342): Bench =
  if wide notin 16..4096 or high notin 16..4096 or wide mod 2 != 0 or high mod 2 != 0:
    raise newException(ValueError, "A clay picture is 16 to 4096 pixels each way, in even numbers")
  Bench(wide: wide, high: high, picture: newSeq[uint8](wide * high), depth: newSeq[float32](wide * high))

proc melted(mesh: Mesh; whole: bool): Form =
  ## `whole` leaves it as it is, for a shape too short-lived to be worth the trouble.
  result.keep = mesh  # Alive as long as it is known by its address.
  if mesh.vertices.len == 0: return
  (result.low, result.high) = (vec3(Inf, Inf, Inf), vec3(-Inf, -Inf, -Inf))
  for v in mesh.vertices:
    let p = v.rawVec3
    for k in 0..2: (result.low[k], result.high[k]) = (min(result.low[k], p[k]), max(result.high[k], p[k]))
  result.middle = (result.low + result.high) * 0.5'f32
  result.radius = length(result.high - result.low) * 0.5'f32
  let cell = clamp(result.radius * 0.1'f32, 0.004'f32, 0.07'f32)
  let fine = whole or mesh.triangles.len <= 24
  if fine:
    result.points = newSeqOfCap[Vec3](mesh.vertices.len)
    for v in mesh.vertices: result.points.add v.rawVec3
    result.triangles = mesh.triangles
    return
  var stands = newSeq[int32](mesh.vertices.len)
  var known: Table[array[3, int32], int32]
  for i, v in mesh.vertices:
    let p = v.rawVec3
    var key: array[3, int32]
    for k in 0..2: key[k] = int32((p[k] - result.low[k]) / cell)
    let at = known.mgetOrPut(key, result.points.len.int32)
    if at == result.points.len.int32: result.points.add p
    stands[i] = at
  for t in mesh.triangles:
    let q = [stands[t[0]], stands[t[1]], stands[t[2]]]
    if q[0] != q[1] and q[1] != q[2] and q[0] != q[2]: result.triangles.add q

template fill(b: Bench; p, q, r: Spot; body: untyped) =
  ## Every pixel of a triangle, with its place `n` and one over its distance `over`.
  block:
    let area = (q.x - p.x) * (r.y - p.y) - (r.x - p.x) * (q.y - p.y)
    if abs(area) > 1e-6'f32:
      let top = max(0, int(ceil(max(min(p.y, min(q.y, r.y)), -1'f32) - 0.5'f32)))
      let foot = min(b.high - 1, int(floor(min(max(p.y, max(q.y, r.y)), b.high.float32) - 0.5'f32)))
      let left = max(0, int(ceil(max(min(p.x, min(q.x, r.x)), -1'f32) - 0.5'f32)))
      let right = min(b.wide - 1, int(floor(min(max(p.x, max(q.x, r.x)), b.wide.float32) - 0.5'f32)))
      if left <= right:
        let (du, dv) = ((r.y - p.y) / area, (p.y - q.y) / area)
        for row in top..foot:
          let (sx, sy) = (left.float32 + 0.5'f32 - p.x, row.float32 + 0.5'f32 - p.y)
          var u = (sx * (r.y - p.y) - (r.x - p.x) * sy) / area
          var v = ((q.x - p.x) * sy - sx * (q.y - p.y)) / area
          for column in left..right:
            if u >= 0 and v >= 0 and u + v <= 1:
              let over {.inject.} = p.w + (q.w - p.w) * u + (r.w - p.w) * v
              let n {.inject.} = row * b.wide + column
              body
            u += du
            v += dv

const digits = [0b111_101_101_101_111, 0b010_110_010_010_111, 0b111_001_111_100_111, 0b111_001_111_001_111, 0b101_101_111_001_001,
  0b111_100_111_001_111, 0b111_100_111_101_111, 0b111_001_010_010_010, 0b111_101_111_101_111, 0b111_101_111_001_111]
proc stamp*(b: Bench; number: int) =
  ## The frame's number in the corner, so a remark can say where.
  var at = 8
  for c in $number:
    for row in -1..5:
      for column in -1..3:
        let on = row in 0..4 and column in 0..2 and (digits[ord(c) - ord('0')] shr (14 - row * 3 - column) and 1) == 1
        for y in 0..2:
          for x in 0..2:
            let (px, py) = (at + column * 3 + x, 10 + row * 3 + y)
            if px < b.wide and py < b.high: b.picture[py * b.wide + px] = if on: 255 else: 40
    at += 12

proc draw*(b: Bench; frame: ClayFrame; gate = 24'f32; road = true) =
  ## One frame into `picture`. `gate` is the height of the film in millimetres, as given to
  ## `lens`. `road` lays level ground at zero with a five metre grid and shadows on it.
  inc b.count
  if b.count mod 16 == 0: # Let go of shapes that were only there for a frame.
    var gone: seq[pointer]
    for key, form in b.forms:
      if form.used < b.count - 16 and form.used > 1: gone.add key
    for key in gone: b.forms.del key
  let eye = frame.lens.eye
  let z = unit(frame.lens.aim - eye)
  let x = unit(cross(z, vec3(0, 1, 0)))
  let y = cross(x, z)
  let k = frame.lens.mm / gate * b.high.float32
  let (halfW, halfH) = (b.wide.float32 * 0.5'f32, b.high.float32 * 0.5'f32)
  func seen(p: Vec3): Spot =
    let d = p - eye
    let far = dot(d, z)
    if far > near:
      result.w = 1 / far
      result.x = halfW + dot(d, x) * k * result.w
      result.y = halfH - dot(d, y) * k * result.w
  func grey(v: float32): uint8 = uint8(255 * clamp(v, 0'f32, 1'f32))
  func aired(v, far: float32): float32 = 0.80'f32 + (v - 0.80'f32) * exp(-far * 0.006'f32)

  for row in 0..<b.high:
    let up = z + y * ((halfH - row.float32 - 0.5'f32) / k)
    for column in 0..<b.wide:
      let n = row * b.wide + column
      let d = up + x * ((column.float32 + 0.5'f32 - halfW) / k)
      b.depth[n] = 0
      b.picture[n] = grey(0.80'f32 - 0.12'f32 * clamp(d[1], 0'f32, 1'f32))
      if road and d[1] < -1e-5'f32 and eye[1] > 0:
        let far = -eye[1] / d[1]
        let p = eye + d * far
        let edge = 0.03'f32 + 0.0016'f32 * far
        let line = abs(p[0] - round(p[0] / 5) * 5) < edge or abs(p[2] - round(p[2] / 5) * 5) < edge
        b.depth[n] = 0.998'f32 / far
        b.picture[n] = grey(aired(if line: 0.62'f32 else: 0.50'f32, far))

  let wideAngle = sqrt(1 + (halfW / k) * (halfW / k) + (halfH / k) * (halfH / k))
  template placed(piece: Piece; form, size: untyped; body: untyped) =
    if piece.mesh != nil and piece.mesh.triangles.len > 0 and not piece.finish.unseen:
      let key = cast[pointer](piece.mesh)
      if key notin b.forms: b.forms[key] = melted(piece.mesh, whole = b.count > 1)
      b.forms.withValue(key, form):
        form.used = b.count
        var size = 0'f32
        for c in 0..2: size = max(size, length(vec3(piece.toWorld.cols[c][0], piece.toWorld.cols[c][1], piece.toWorld.cols[c][2])))
        size *= form.radius
        body
  func at(m: Affine[Local, World]; p: Vec3): Vec3 {.inline.} =
    for i in 0..2: result[i] = m.cols[0][i] * p[0] + m.cols[1][i] * p[1] + m.cols[2][i] * p[2] + m.cols[3][i]

  if road: # Every piece's box, thrown on to the ground. It shows what touches and what flies.
    for part in frame.shown:
      for piece in part.art.pieces:
        placed(piece, form, size):
          let middle = piece.toWorld.at(form.middle)
          if size > 0.12'f32 and middle[1] > -0.5'f32 and dot(middle - eye, z) > -20:
            var on: array[8, Spot]
            var whole = true
            for i in 0..7:
              let q = piece.toWorld.at(vec3((if (i and 1) > 0: form.high[0] else: form.low[0]), (if (i and 2) > 0: form.high[1] else: form.low[1]), (if (i and 4) > 0: form.high[2] else: form.low[2])))
              let high = max(0'f32, q[1]) / sun[1]
              on[i] = seen(vec3(q[0] - sun[0] * high, 0, q[2] - sun[2] * high))
              if on[i].w == 0: whole = false
            if whole:
              for s in [[0, 2, 6], [0, 6, 4], [1, 5, 7], [1, 7, 3], [0, 4, 5], [0, 5, 1], [2, 3, 7], [2, 7, 6], [0, 1, 3], [0, 3, 2], [4, 6, 7], [4, 7, 5]]:
                b.fill(on[s[0]], on[s[1]], on[s[2]]):
                  # Shaded ground is marked by its depth, so it darkens once.
                  if b.depth[n] > 0:
                    b.depth[n] = -b.depth[n]
                    b.picture[n] = uint8(b.picture[n].float32 * 0.62'f32)
    for d in b.depth.mitems: d = abs(d)

  for part in frame.shown:
    for piece in part.art.pieces:
      placed(piece, form, size):
        let away = piece.toWorld.at(form.middle) - eye
        let far = dot(away, z)
        # In front of the lens, not off to a side, and at least most of a pixel.
        if far > near - size and abs(dot(away, x)) * k < halfW * max(far, near) + size * wideAngle * k and
            abs(dot(away, y)) * k < halfH * max(far, near) + size * wideAngle * k and size * k > 0.5'f32 * (far - size):
          b.world.setLen form.points.len
          b.spots.setLen form.points.len
          for i, p in form.points:
            b.world[i] = piece.toWorld.at(p)
            b.spots[i] = seen(b.world[i])
          for t in form.triangles:
            let (p, q, r) = (b.spots[t[0]], b.spots[t[1]], b.spots[t[2]])
            let behind = ord(p.w == 0) + ord(q.w == 0) + ord(r.w == 0)
            if behind == 3: continue
            if behind == 0:
             if max(p.x, max(q.x, r.x)) < 0 or min(p.x, min(q.x, r.x)) > b.wide.float32: continue
             if max(p.y, max(q.y, r.y)) < 0 or min(p.y, min(q.y, r.y)) > b.high.float32: continue
            let a = b.world[t[0]]
            var facing = cross(b.world[t[1]] - a, b.world[t[2]] - a)
            let size2 = length(facing)
            if size2 < 1e-12'f32: continue
            facing = facing * (1 / size2)
            if dot(facing, a - eye) > 0: facing = facing * -1'f32  # The side we see.
            let lit = 0.34'f32 + 0.20'f32 * (0.5'f32 + 0.5'f32 * facing[1]) + 0.62'f32 * max(0'f32, dot(facing, sun))
            template ink(p, q, r: Spot) =
              let tone = grey(aired(part.shade * lit, 1 / p.w))
              b.fill(p, q, r):
                if over > b.depth[n]:
                  b.depth[n] = over
                  b.picture[n] = tone
            if behind == 0: ink(p, q, r)
            else: # It runs past the lens: keep what is in front, three or four corners.
              var (cut, count) = (default(array[4, Spot]), 0)
              for i in 0..2:
                let (g, h) = (b.world[t[i]], b.world[t[(i + 1) mod 3]])
                let (u, v) = (dot(g - eye, z) - near * 1.01'f32, dot(h - eye, z) - near * 1.01'f32)
                if u >= 0: (cut[count] = seen(g); inc count)
                if (u < 0) != (v < 0): (cut[count] = seen(g + (h - g) * (u / (u - v)) + z * 1e-4'f32); inc count)
              for i in 1..<count - 1: ink(cut[0], cut[i], cut[i + 1])

  # A dark line where something stands well in front of what is behind it.
  for row in 0..<b.high - 1:
    for column in 0..<b.wide - 1:
      let n = row * b.wide + column
      let here = b.depth[n]
      let most = max(b.depth[n + 1], b.depth[n + b.wide])
      let least = min(b.depth[n + 1], b.depth[n + b.wide])
      if here > least * 1.07'f32 + 1e-3'f32 or most > here * 1.07'f32 + 1e-3'f32: b.picture[n] = uint8(b.picture[n].float32 * 0.5'f32)

proc renderClay*(film: proc(frame: int): ClayFrame; path: string; first, past: int; wide = 800; high = 342; fps = 24; gate = 24'f32; road = true) =
  ## Frames first..<past as one silent video, each with its number in the corner.
  if first < 0 or past <= first or fps < 1: raise newException(ValueError, "A clay film needs at least one frame")
  if findExe("ffmpeg").len == 0: raise newException(IOError, "Clay is written as a video, which needs ffmpeg. Install it first")
  let b = bench(wide, high)
  # Shapes met here are shared by every copy.
  b.draw(film((first + past) div 2), gate, road)
  if path.parentDir.len > 0: createDir path.parentDir
  let encoder = startProcess("ffmpeg", args = ["-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "gray", "-s", &"{wide}x{high}", "-r", $fps, "-i", "-",
    "-c:v", "libx264", "-preset", "ultrafast", "-crf", "20", "-pix_fmt", "yuv420p", "-movflags", "+faststart", path], options = {poUsePath, poStdErrToStdOut})
  let into = encoder.inputStream
  for picture in inTurn(past - first, proc(i: int): seq[uint8] =
      b.draw(film(first + i), gate, road)
      b.stamp first + i
      b.picture):
    into.writeData(unsafeAddr picture[0], picture.len)
  into.close
  let said = encoder.outputStream.readAll
  let code = encoder.waitForExit
  encoder.close
  if code != 0: raise newException(IOError, "ffmpeg could not write the clay film: " & said)

proc clayOf*(scene: Exposure; gate = 24'f32): ClayFrame =
  ## A composed scene through its own camera.
  let c = scene.art.camera
  ((c.eye.rawVec3, c.target.rawVec3, gate * 0.5'f32 / tan(c.vfovRad * 0.5'f32)), @[clay(scene.art, 0.72)])

proc renderClay*(film: Edit; path: string; first, past: int; wide = 800; high = 342; fps = 24; road = false) =
  ## A composed film. It stands on its own floor, unless `road` lays one.
  let frame = proc(i: int): ClayFrame =
    let tick = Tick(int64(i) * 48000 div fps)
    film.compositionAt(tick)(tick).clayOf
  frame.renderClay(path, first, past, wide, high, fps, road = road)
