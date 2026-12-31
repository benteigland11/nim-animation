## Know whether a shot would come out the same as last time, without rendering it.
##
## A finished film renders again for one changed shot, and most of that work makes pictures
## that already exist. So every frame leaves a print: what was in front of the lens, how it
## was lit, the lens and shutter, and what is drawn on top. When the next version of the film
## poses the same frames and every print agrees, the old pictures are the new ones.
##
## The prints are taken from the composed scene, not from the film's source, so rewriting a
## film's code costs nothing unless a picture changes. The drawing code itself is read at
## compile time: `engine` moves when any module, shader or switch that draws does.
import std/[macros, math, os, strutils, tables]
import ./api, ./studio, ./director, ./rows
from ./atmosphere import Atmosphere
import ../../cg/universal_structural_fingerprint_nim/src/structural_fingerprint_lib
export fingerprint

# ---------------------------------------------------------------- The code that draws
const describes = ["casting", "dynamics", "facialfit", "forms", "implicit", "motion"]
  ## These build scenes. What they build is printed, so their code need not be. Anything
  ## else the renderer imports counts as drawing until it is named here.

iterator mentions(text, opening: string, legal: set[char]): tuple[token: string, before, after: char] =
  var here = text.find(opening)
  while here >= 0:
    var past = here + opening.len
    while past < text.len and text[past] in legal: inc past
    yield (text[here + opening.len ..< past], (if here > 0: text[here - 1] else: ' '), (if past < text.len: text[past] else: ' '))
    here = text.find(opening, past)

macro drawing(root: static string): untyped =
  ## (print of all drawing source, the switches it asks about), found by following imports.
  let home = currentSourcePath.parentDir
  var queue = @[home / root]
  var seen, met, switches: seq[string]
  var f: Fingerprint
  while queue.len > 0:
    let path = queue.pop
    if path in seen: continue
    seen.add path
    let name = path.splitFile.name
    if name in describes:
      met.add name
      continue
    let text = staticRead(path)
    f.absorb name
    f.absorb text
    if not path.endsWith(".nim"): continue
    let folder = path.parentDir
    # A path that is only mentioned is read as well. That costs nothing.
    for (token, before, _) in mentions(text, "./", {'a'..'z', 'A'..'Z', '0'..'9', '_', '/', '.'}):
      var file = token
      file.removeSuffix '.'
      if file.len > 0:
        let up = before == '.'
        var base = if up: folder.parentDir else: folder
        while file.startsWith("../"):
          file = file[3 .. ^1]
          base = base.parentDir
        let target = base / (if file.endsWith(".nim"): file else: file & ".nim")
        if target.fileExists: queue.add target
    for (token, _, _) in mentions(text, "\"", {'a'..'z', 'A'..'Z', '0'..'9', '_', '.'}):
      if token.splitFile.ext in [".c", ".cpp", ".m", ".h", ".glsl", ".comp"] and fileExists(folder / token):
        queue.add folder / token
    for (token, _, after) in mentions(text, "defined(", {'a'..'z', 'A'..'Z', '0'..'9'}):
      if token.len > 0 and token[0] in {'a'..'z'} and token notin switches and after == ')':
        switches.add token
  var idle: seq[string]
  for name in describes:
    if name notin met: idle.add name
  if idle.len > 0: error("No drawing module imports " & idle.join(", ") & " any more. Take them out of `describes`")
  let print = newLit(f.digest)
  let asked = nnkBracket.newTree
  for s in switches:
    let word = ident(s)
    asked.add quote do: defined(`word`)
  let count = newLit(seen.len - met.len)
  result = quote do: (print: `print`, switches: `asked`, files: `count`)

const drawn = drawing("finalrender.nim")
const engine* = fingerprint((drawn.print, @(drawn.switches), NimVersion)) ## The code that draws, as one number.
const engineFiles* = drawn.files ## How many source files that is.

# ---------------------------------------------------------------- What is in the frame
type
  SurfaceShader = typeof(Finish().shader)
  Aspect* = enum ## What a frame is made of, kept apart so a change can be named.
    lens, light, air, shapes, drawnOver, shutter
  Print* = array[Aspect, uint64]
  Printer* = ref object
    ## Takes the prints of one render. Shaders and kept meshes are read once.
    base*: uint64
    bindings: seq[SurfaceShader]
    passing: seq[tuple[start, stop: float32, line: string]]
    sources: Table[pointer, uint64]
    still: Table[pointer, tuple[mesh: Mesh, print: uint64]] # Held, so an address is never another mesh.
    said: string

func absorb(f: var Fingerprint, x: Mesh) =
  f.absorb x != nil
  if x != nil: f.absorbFields(x[], ["vouched", "sheet"])
func absorb(f: var Fingerprint, x: SurfaceProgram) = f.absorbFields(x, ["host", "glsl"])
func absorb(f: var Fingerprint, x: Finish) =
  f.absorbFields(x, ["shader", "stationaryShader", "program", "hitProgram", "dermis", "pigment"])
func absorb(f: var Fingerprint, x: Atmosphere) = f.absorbFields(x, ["modulation", "puffField", "shape"])
func absorb(f: var Fingerprint, x: Studio) = f.absorbFields(x, ["environment", "filterRay", "volumes"])
func absorb(f: var Fingerprint, x: Sculpture) = f.absorbFields(x, ["camera", "pieces", "dynamics", "names", "checked"])

proc unclear*(p: Printer, scene: Exposure): string =
  ## What in this scene only a renderer could tell apart, or "" when it can be printed. A
  ## painted pigment or a mist function is code, and code has no contents to compare.
  for name, field in fieldPairs(scene.light.air):
    when field is (proc):
      if field != nil: return "a mist function (" & name & ")"
  if scene.light.filterRay != nil: return "a lens filter function"
  if scene.light.volumes.len > 0: return "volumes"
  for piece in scene.art.pieces:
    let m = piece.finish
    if m.pigment != nil or m.dermis != nil: return "a painted surface on " & string(piece.id)
    if m.shader != nil and m.program.glsl == nil and m.shader notin p.bindings:
      return "an unbound shader on " & string(piece.id)

proc source(p: Printer, program: SurfaceProgram): uint64 =
  if program.glsl == nil: return 0
  let key = cast[pointer](program.glsl)
  if key notin p.sources: p.sources[key] = fingerprint(program.glsl())
  p.sources[key]

proc shape(p: Printer, mesh: Mesh): uint64 =
  if not mesh.kept: return fingerprint(mesh)
  let key = cast[pointer](mesh)
  if key notin p.still: p.still[key] = (mesh, fingerprint(mesh))
  p.still[key].print

proc sky(scene: Exposure): uint64 =
  ## The sky function, at every direction the card is given.
  let environment = scene.light.environment
  if environment == nil: return 0
  const (wide, high) = (256, 128)
  var seen = newSeq[Vec4](wide * high)
  let (eye, tick, into) = (scene.art.camera.eye, scene.art.tick, cast[ptr UncheckedArray[Vec4]](addr seen[0]))
  acrossRows(high, proc(first, past: int) {.gcsafe, raises: [].} =
    for y in first ..< past:
      let up = (float32(y) - 63.5'f32) * Turn / 256
      for x in 0 ..< wide:
        let round = (float32(x) - 127.5'f32) * Turn / 256
        let c = environment(eye, worldDirection(cos(up) * cos(round), sin(up), cos(up) * sin(round)), tick)
        into[y * wide + x] = [c[0], c[1], c[2], 1'f32]
  , least = 8)
  fingerprint(seen)

func timed*(glsl: string): tuple[always: string, passing: seq[tuple[start, stop: float32, line: string]]] =
  ## A film writes every puff of dust it will ever need into one shader. A line that ends in
  ## `//@ START STOP` only shows between those seconds. Kept apart, a new puff in one shot
  ## leaves the prints of the others alone.
  for line in glsl.splitLines:
    let mark = line.rfind("//@ ")
    let window = if mark < 0: @[] else: line[mark + 4 .. ^1].splitWhitespace
    if window.len == 2:
      result.passing.add (parseFloat(window[0]).float32, parseFloat(window[1]).float32,
        line[0 ..< mark].strip(chars = {' ', ','}))
    else: result.always.add line & "\n"

proc printer*(fixed: uint64, glsl: string, bindings: openArray[SurfaceShader]): Printer =
  ## `fixed` covers what one render holds fixed beside `engine` and the film's own shader.
  let (always, passing) = glsl.timed
  Printer(base: fingerprint((engine, fixed, always)), bindings: @bindings, passing: passing)

iterator pieces*(p: Printer, scene: Exposure): tuple[id: string, print: uint64] =
  ## Every piece as it shows. The parts of one unbroken surface come once, as "sheet": where
  ## it is cut cannot be seen, and what it leaves open is filled by the pieces that differ.
  var sheets: seq[uint64]
  for piece in scene.art.pieces:
    let m = piece.finish
    let sheet = piece.mesh.sheetOf
    var f: Fingerprint
    f.absorb p.bindings.find(m.shader)
    f.absorb [p.source(m.program), p.source(m.hitProgram)]
    if sheet != 0:
      f.absorb sheet
      f.absorb piece.toWorld
      f.absorb m
      if f.digest notin sheets:
        sheets.add f.digest
        yield ("sheet", f.digest)
    else:
      # Where a piece was written and what it is called do not show.
      f.absorbFields(piece, ["source", "id", "mesh"])
      f.absorb p.shape(piece.mesh)
      yield (string(piece.id), f.digest)

proc print*(p: Printer, scene: Exposure, frame: int, cfg: Take, overlays: openArray[LinearOverlay] = []): Print =
  ## The print of a frame from its first shutter slice. Everything drawn over the picture is
  ## tried on a small grey card, across the whole exposure. All zero when it cannot be told.
  let why = p.unclear(scene)
  if why.len > 0:
    if why != p.said: stderr.writeLine("[same shot] Always rendered: this film uses " & why)
    p.said = why
    return
  result[lens] = fingerprint(scene.art.camera)
  result[light] = fingerprint((fingerprint(scene.light), sky(scene)))
  var f: Fingerprint
  f.absorb scene.art
  for piece in p.pieces(scene): f.absorb piece.print
  result[shapes] = f.digest
  var open, close: Tick
  var times: seq[Tick]
  for _, nominal, at in exposureTicks(frame, cfg):
    times.add at
    let half = Tick(int64(24000.0 * cfg.fps.den.float64 / cfg.fps.num.float64 * cfg.shutter.toFloat64 / 360))
    (open, close) = (nominal - half, nominal + half)
  result[shutter] = fingerprint((times, cfg.samples))
  var live: seq[string]
  for p in p.passing:
    if p.start <= float32(int64(close)) / 48000 and p.stop >= float32(int64(open)) / 48000: live.add p.line
  result[air] = fingerprint(live)
  var card = Image(width: int32(max(1, cfg.width div 4)), height: int32(max(1, cfg.height div 4)))
  let size = card.width.int * card.height.int
  card.rgba = newSeq[Vec4](size)
  for c in card.rgba.mitems: c = [0.18'f32, 0.18, 0.18, 1]
  card.depthM = newSeq[float32](size)
  card.labels.setLen size
  for overlay in overlays:
    if overlay != nil: overlay(card, frame, open, close)
  result[drawnOver] = if overlays.len == 0: 1'u64 else: fingerprint(card.rgba)

# ---------------------------------------------------------------- Prints on disk
type Album* = object
  ## The prints beside a folder of finished frames.
  folder*: string
  prints: Table[int, Print]

func told(p: Print): bool = p != default(Print)

proc file*(dir: string, first: int): string = dir / "prints" / align($first, 4, '0') & ".txt"

proc opening(page: string): string =
  for row in page.lines: return row

proc start*(dir: string, first: int, base: uint64) =
  ## A fresh page for one shot, or go on with a page the same renderer began.
  let page = dir.file(first)
  createDir(page.parentDir)
  if not fileExists(page) or page.opening != toHex(base): writeFile(page, toHex(base) & "\n")

proc write*(dir: string, first, frame: int, p: Print) =
  var row = align($frame, 4, '0')
  for x in p: row.add " " & toHex(x)
  let page = open(dir.file(first), fmAppend)
  defer: page.close()
  page.writeLine row

proc album*(folder: string, base: uint64): Album =
  ## The frames in `folder` that this very renderer made. A frame with two different prints
  ## was rendered over, and nobody can say which one is there, so it counts as unknown.
  result.folder = folder
  for page in walkFiles(folder / "prints" / "*.txt"):
    var known = false
    var number = 0
    for row in page.lines:
      inc number
      if number == 1:
        known = row == toHex(base)
        continue
      let w = row.splitWhitespace
      if w.len != 1 + Print.len: continue # Cut short.
      let frame = parseInt(w[0])
      var p: Print
      if known:
        for a in Aspect: p[a] = fromHex[uint64](w[1 + ord(a)])
      if frame in result.prints and result.prints[frame] != p: p = default(Print)
      result.prints[frame] = p

func holds*(a: Album, first, past: int): bool =
  ## Whether every frame from `first` up to `past` has a print to compare.
  result = past > first
  for f in first ..< past:
    if not a.prints.getOrDefault(f).told: return false

func changes*(a: Album, frame: int, now: Print): set[Aspect] =
  ## What is not as it was. Everything, when nobody can tell.
  let was = a.prints.getOrDefault(frame)
  for x in Aspect:
    if not (now.told and was.told and now[x] == was[x]): result.incl x

iterator likeliest*(first, past: int): int =
  ## Every frame once. The ends and the middle come first, since a changed shot nearly
  ## always shows there, and is then given up on after a frame or two.
  let early = [past - 1, first, (first + past) div 2, first + (past - first) div 4, first + 3 * (past - first) div 4]
  for i, f in early:
    if f notin early[0 ..< i]: yield f
  for f in first ..< past:
    if f notin early: yield f
