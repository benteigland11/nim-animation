## Editable Nim scene authoring boundary (Ticket A).
##
## Owns: src/author/
## Contract port: ports.BuildShot (proc(): Report[Shot])
## Uses ordinary typed procedures + call-site Span capture via instantiationInfo.
## Normalizes frame events through src/clock/api.nim identically to src/reader/.
## Pure procedures only; no shared mutable singletons; no probes/ imports;
## never reads contracts/transfer.json at runtime.

import std/[os, strutils]
import ../../contracts/v1
import ../clock/api as clockApi
import ../math/api as mathApi

const
  PackageRoot = parentDir(parentDir(parentDir(currentSourcePath())))
  DefaultContactFrame* = 36'i64
  DefaultCargoAlbedo*: Vec3 = [0.9'f32, 0.3'f32, 0.04'f32]

type
  EntityRef* = object
    id*: Id

  EventRef* = object
    id*: Id

  ShotBuilder* = object
    id*: Id
    rate*: Rate
    frames*: int32
    camera*: Camera
    boxes*: seq[Box]
    frameEvents*: seq[clockApi.FrameEvent]
    tracks*: seq[Segment]
    bindings*: seq[Attachment]
    issues*: seq[Issue]

# ---------------------------------------------------------------------------
# Package-relative Span normalization (SPEC §4: relative UTF-8 path, 1-based line/col)
# ---------------------------------------------------------------------------

proc normalizeSourcePath*(rawPath: string): string =
  ## Converts an absolute or relative compiler path to a forward-slash
  ## package-relative path without leaking host home directories.
  if rawPath.len == 0:
    return ""
  let normPath = rawPath.replace('\\', '/')
  let normRoot = PackageRoot.replace('\\', '/').strip(leading = false, trailing = true, chars = {'/'})
  let prefix = normRoot & "/"
  if normPath.startsWith(prefix):
    return normPath[prefix.len .. ^1]
  if not isAbsolute(rawPath):
    return normPath
  # Fallback for external/tmp test files: strip leading path to basename
  extractFilename(normPath)

proc makeSpan*(path: string, line, column: int): Span =
  ## Constructs a valid 1-based Span (0,0 only for empty generated path).
  let rel = normalizeSourcePath(path)
  if rel.len == 0:
    return Span(path: "", line: 0'i32, column: 0'i32)
  let line1 = if line > 0: int32(line) else: 1'i32
  # Nim instantiationInfo column is 0-based; convert to 1-based byte column
  let col1 = if column >= 0: int32(column + 1) else: 1'i32
  Span(path: rel, line: line1, column: col1)

# ---------------------------------------------------------------------------
# Plain procedure builder API (SPEC §2.2)
# ---------------------------------------------------------------------------

proc initShot*(id: string, rate: Rate, frames: int32, camera: Camera): ShotBuilder =
  ## Initializes an empty typed ShotBuilder with explicit rate, frame count, and camera.
  ShotBuilder(
    id: Id(id),
    rate: rate,
    frames: frames,
    camera: camera,
    boxes: @[],
    frameEvents: @[],
    tracks: @[],
    bindings: @[],
    issues: @[]
  )

proc box*(b: var ShotBuilder, id: string, home: Point[World],
          extent: Vec3, albedo: Vec3): EntityRef =
  ## Adds a box entity with typed World home position, full linear extent (m), and linear albedo.
  let entityId = Id(id)
  b.boxes.add Box(
    id: entityId,
    home: home,
    extent: extent,
    albedo: albedo
  )
  EntityRef(id: entityId)

proc atWithSpan*(b: var ShotBuilder, id: string, frame: int64, source: Span): EventRef =
  ## Plain procedure: defines an origin-relative event at `frame` with explicit source Span.
  let eventId = Id(id)
  b.frameEvents.add clockApi.FrameEvent(
    id: eventId,
    after: Id(""),
    frames: frame,
    source: source
  )
  EventRef(id: eventId)

proc afterWithSpan*(b: var ShotBuilder, id: string, pred: EventRef,
                    frames: int64, source: Span): EventRef =
  ## Plain procedure: defines an event `frames` after `pred` with explicit source Span.
  let eventId = Id(id)
  b.frameEvents.add clockApi.FrameEvent(
    id: eventId,
    after: pred.id,
    frames: frames,
    source: source
  )
  EventRef(id: eventId)

template at*(b: var ShotBuilder, id: string, frame: int64): EventRef =
  ## Convenience template capturing call-site source Span and forwarding to `atWithSpan`.
  block:
    const loc = instantiationInfo(-1, fullPaths = true)
    atWithSpan(b, id, frame, makeSpan(loc.filename, loc.line, loc.column))

template after*(b: var ShotBuilder, id: string, pred: EventRef, frames: int64): EventRef =
  ## Convenience template capturing call-site source Span and forwarding to `afterWithSpan`.
  block:
    const loc = instantiationInfo(-1, fullPaths = true)
    afterWithSpan(b, id, pred, frames, makeSpan(loc.filename, loc.line, loc.column))

proc move*(b: var ShotBuilder, target: EntityRef, first, last: EventRef,
           a, dest: Point[World]) =
  ## Adds a cubic-timed world-space translation track segment on `target` over [first, last).
  b.tracks.add Segment(
    target: target.id,
    first: first.id,
    last: last.id,
    a: a,
    b: dest
  )

proc attach*(b: var ShotBuilder, parent, child: EntityRef,
             first, last: EventRef, offset: Direction[Local]) =
  ## Attaches `child` to `parent` over [first, last) at parent-local `offset` (metres).
  b.bindings.add Attachment(
    parent: parent.id,
    child: child.id,
    first: first.id,
    last: last.id,
    offset: offset
  )

proc hasErrors(issues: openArray[Issue]): bool {.inline.} =
  for iss in issues:
    if iss.severity == Severity.error:
      return true
  false

proc finish*(b: ShotBuilder): Report[Shot] =
  ## Normalizes rate and frame-based events via src/clock/api.nim into a contract Shot.
  ## Returns an unusable Report[Shot] if any error issues occur.
  var allIssues: seq[Issue] = b.issues

  let rateRep = clockApi.reduceRate(b.rate)
  let normRep = clockApi.normalize(b.frameEvents, b.rate, b.frames)

  if hasErrors(normRep.issues):
    for iss in normRep.issues:
      allIssues.add iss
  elif hasErrors(rateRep.issues):
    for iss in rateRep.issues:
      allIssues.add iss
  else:
    for iss in rateRep.issues:
      allIssues.add iss
    for iss in normRep.issues:
      allIssues.add iss

  if hasErrors(allIssues):
    return Report[Shot](issues: allIssues)

  Report[Shot](
    value: Shot(
      id: b.id,
      rate: rateRep.value,
      frames: b.frames,
      camera: b.camera,
      boxes: b.boxes,
      events: normRep.value,
      tracks: b.tracks,
      bindings: b.bindings
    ),
    issues: allIssues
  )

# ---------------------------------------------------------------------------
# Canonical Transfer Shot authored natively in typed Nim (SPEC §§2.2, 6)
# ---------------------------------------------------------------------------

proc buildTransfer*(contactFrame: int64 = DefaultContactFrame,
                    cargoAlbedo: Vec3 = DefaultCargoAlbedo,
                    pinLiftAtStartFrame: int64 = -1'i64): Report[Shot] =
  ## Parameterized editable Nim transfer shot (SPEC §6):
  ## - Baseline: buildTransfer() (contactFrame = 36, orange cargo)
  ## - Edit A:   buildTransfer(contactFrame = 42)
  ## - Edit B:   buildTransfer(contactFrame = 42, pinLiftAtStartFrame = 44)
  ## - Edit C:   buildTransfer(cargoAlbedo = [r, g, b])
  let camRep = mathApi.makeCamera(
    eye = mathApi.worldPoint(4.0'f32, 3.3'f32, 7.0'f32),
    target = mathApi.worldPoint(0.0'f32, 1.0'f32, 0.0'f32),
    up = mathApi.worldDirection(0.0'f32, 1.0'f32, 0.0'f32),
    vfov = mathApi.radians(0.62'f32),
    nearM = mathApi.metres(0.1'f32),
    farM = mathApi.metres(40.0'f32)
  )
  if hasErrors(camRep.issues):
    return Report[Shot](issues: camRep.issues)

  var shot = initShot(
    id = "transfer",
    rate = Rate(num: 30'i32, den: 1'i32),
    frames = 240'i32,
    camera = camRep.value
  )

  # Entities (ascending ASCII ID order matching baseline contract)
  let cargo = shot.box(
    id = "cargo",
    home = mathApi.worldPoint(-1.0'f32, 0.3'f32, 0.0'f32),
    extent = [0.8'f32, 0.6'f32, 0.6'f32],
    albedo = cargoAlbedo
  )
  discard shot.box(
    id = "floor",
    home = mathApi.worldPoint(0.0'f32, -0.05'f32, 0.0'f32),
    extent = [12.0'f32, 0.1'f32, 12.0'f32],
    albedo = [0.12'f32, 0.15'f32, 0.2'f32]
  )
  let head = shot.box(
    id = "head",
    home = mathApi.worldPoint(-1.0'f32, 1.7'f32, 0.0'f32),
    extent = [0.52'f32, 0.2'f32, 0.46'f32],
    albedo = [0.08'f32, 0.55'f32, 0.55'f32]
  )

  # Named event dependency graph (single timing edit propagates downstream)
  let start   = shot.at("start", frame = 0)
  let contact = shot.after("contact", start, frames = contactFrame)
  let locked  = shot.after("locked", contact, frames = 6)
  let lift    = if pinLiftAtStartFrame >= 0:
                  shot.after("lift", start, frames = pinLiftAtStartFrame)
                else:
                  shot.after("lift", locked, frames = 2)
  let high    = shot.after("high", lift, frames = 30)
  let cross   = shot.after("cross", high, frames = 10)
  let arrive  = shot.after("arrive", cross, frames = 60)
  let lower   = shot.after("lower", arrive, frames = 10)
  let land    = shot.after("land", lower, frames = 30)
  let release = shot.after("release", land, frames = 6)
  let clear   = shot.after("clear", release, frames = 6)
  let park    = shot.after("park", clear, frames = 30)

  # Motion tracks for the magnetic head
  shot.move(head, start, contact,
            mathApi.worldPoint(-1.0'f32, 1.7'f32, 0.0'f32),
            mathApi.worldPoint(-1.0'f32, 0.7'f32, 0.0'f32))
  shot.move(head, lift, high,
            mathApi.worldPoint(-1.0'f32, 0.7'f32, 0.0'f32),
            mathApi.worldPoint(-1.0'f32, 1.7'f32, 0.0'f32))
  shot.move(head, cross, arrive,
            mathApi.worldPoint(-1.0'f32, 1.7'f32, 0.0'f32),
            mathApi.worldPoint(1.0'f32, 1.7'f32, 0.0'f32))
  shot.move(head, lower, land,
            mathApi.worldPoint(1.0'f32, 1.7'f32, 0.0'f32),
            mathApi.worldPoint(1.0'f32, 0.7'f32, 0.0'f32))
  shot.move(head, clear, park,
            mathApi.worldPoint(1.0'f32, 0.7'f32, 0.0'f32),
            mathApi.worldPoint(1.0'f32, 1.7'f32, 0.0'f32))

  # Cargo attachment to magnetic head while locked
  shot.attach(head, cargo, locked, release, mathApi.localOffset(0.0'f32, -0.4'f32, 0.0'f32))

  shot.finish()

proc buildShot*(): Report[Shot] =
  ## Public port implementation matching contracts/ports.nim: ports.BuildShot.
  buildTransfer()
