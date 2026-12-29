## Geometry-only preflight. Each constraint spans [first, past) output frames.
## Samples the actual world-space triangle surfaces before camera clipping.
import std/[json, strformat]
import ./effects
import ../../cg/modeling_mesh_clearance_nim/src/mesh_clearance_lib
export effects

type
  FrameTake* = proc(frame: int): Take {.closure.}
  ContactKind* = enum mustTouch, mustClear
  ContactRule* = object
    a*, b*: string
    first*, past*: int
    kind*: ContactKind
    limit*: Metres
  ContactSample* = object
    frame*, slice*: int
    tick*: Tick
    sourceA*, sourceB*: Span
    gap*: Clearance
  ContactResult* = object
    rule*: ContactRule
    samples*, failures*: int
    nearest*, farthest*, firstFailure*: ContactSample

func touches*(a,b: string, first,past: int, tolerance: Metres): ContactRule =
  ## Distance must not exceed tolerance. Intersecting surfaces count as touching.
  ContactRule(a:a, b:b, first:first, past:past, kind:mustTouch, limit:tolerance)

func clears*(a,b: string, first,past: int, minimum: Metres): ContactRule =
  ## Distance must be at least minimum (strictly positive).
  ContactRule(a:a, b:b, first:first, past:past, kind:mustClear, limit:minimum)

func worldPoints(p: Piece): seq[Vec3] =
  result = newSeq[Vec3](p.mesh.vertices.len)
  for i, v in p.mesh.vertices: result[i] = apply(p.toWorld,v).rawVec3

func lookup(art: Sculpture, path: string): Piece =
  for piece in art.pieces:
    if string(piece.id) == path:
      if piece.mesh.curveSegments.len > 0:
        raise newException(ValueError,"Expected triangle geometry at " & path)
      return piece
  raise newException(ValueError,"Missing part " & path)

func measure(art: Sculpture, r: ContactRule, frame,slice: int): ContactSample =
  let a = art.lookup(r.a)
  let b = art.lookup(r.b)
  result = ContactSample(frame:frame, slice:slice, tick:art.tick,
                         sourceA:a.source, sourceB:b.source)
  result.gap = meshClearance(a.worldPoints,a.mesh.triangles,b.worldPoints,b.mesh.triangles)

func closestSurfaces*(art:Sculpture,a,b:string):tuple[gap:Metres,left,right:Point[World]] =
  ## Closest point on each named surface in argument order. Use the
  ## world-space pair to place a contact emitter at the actual contact.
  if a==b:raise newException(ValueError,"Expected two distinct parts")
  let pair=art.measure(ContactRule(a:a,b:b),-1,-1).gap
  result.gap=metres(pair.distance.float32)
  result.left=worldPoint(pair.pointA[0].float32,pair.pointA[1].float32,pair.pointA[2].float32)
  result.right=worldPoint(pair.pointB[0].float32,pair.pointB[1].float32,pair.pointB[2].float32)

func surfaceGap*(art:Sculpture,a,b:string):Metres =
  ## Unsigned triangle distance at the current tick, including between frames.
  ## Intersecting surfaces have zero distance. This does not measure penetration.
  art.closestSurfaces(a,b).gap

proc contactTick*(shot:Composition,a,b:string,apart,together:Tick,
                  tolerance=metres(0)):Tick =
  ## Refine a single separated-to-contact transition on the 48 kHz clock.
  ## The caller supplies a bracket with one entry and no release or cut.
  ## This is not a sweep for brief contacts between two separated poses.
  let limit=tolerance.toFloat32
  var lo=int64(apart)
  var hi=int64(together)
  if shot==nil or lo<0 or hi<=lo or not isFinite(limit) or limit<0:
    raise newException(ValueError,"Invalid contact bracket")
  proc touching(t:int64):bool =
    let scene=shot(Tick(t))
    if int64(scene.art.tick)!=t:
      raise newException(ValueError,"Shot lost the requested tick")
    scene.art.surfaceGap(a,b).toFloat32<=limit
  if touching(lo) or not touching(hi):
    raise newException(ValueError,"Expected separated then touching surfaces")
  while hi-lo>1:
    let mid=lo+(hi-lo) div 2
    if touching(mid):hi=mid
    else:lo=mid
  Tick(hi)

func record(report: var ContactResult, sample: ContactSample) =
  let d = sample.gap.distance
  if report.samples == 0 or d < report.nearest.gap.distance: report.nearest = sample
  if report.samples == 0 or d > report.farthest.gap.distance: report.farthest = sample
  inc report.samples
  let limit = report.rule.limit.toFloat64
  let failed = if report.rule.kind == mustTouch: d > limit else: d < limit
  if failed:
    if report.failures == 0: report.firstFailure = sample
    inc report.failures

proc auditContacts*(shot: Edit, rules: openArray[ContactRule],
                    settings: FrameTake): seq[ContactResult] =
  ## Evaluate each active shutter sample once, sharing the scene across rules.
  ## A bad path or sample is an error, never an implicit pass.
  if settings == nil: raise newException(ValueError,"Missing take settings")
  if rules.len == 0: raise newException(ValueError,"No contact rules")
  var frame = high(int)
  for r in rules:
    if r.a.len == 0 or r.b.len == 0 or r.a == r.b or r.first < 0 or r.past <= r.first or
       not isFinite(r.limit.toFloat32) or r.limit.toFloat32 < 0 or
       (r.kind == mustClear and r.limit.toFloat32 == 0):
      raise newException(ValueError,"Invalid contact rule for " & r.a & " and " & r.b)
    frame = min(frame,r.first)
    result.add ContactResult(rule:r)
  while frame < high(int):
    let cfg = settings(frame).checkedTake
    for slice, nominal, time in exposureTicks(frame,cfg):
      let scene = shot.compositionAt(nominal)(time)
      if int64(scene.art.tick) != int64(time):
        raise newException(ValueError,"Shot lost the requested tick at frame " & $frame)
      for report in result.mitems:
        let r = report.rule
        if frame >= r.first and frame < r.past:
          try:
            report.record(scene.art.measure(r,frame,slice))
          except ValueError as err:
            raise newException(ValueError,&"Frame {frame}, slice {slice}, tick {int64(time)}: {err.msg}")
    var next = high(int)
    for r in rules:
      if frame+1 < r.past: next = min(next,max(frame+1,r.first))
    frame = next

proc auditContacts*(shot: Edit, rules: openArray[ContactRule],
                    settings = take()): seq[ContactResult] =
  shot.auditContacts(rules, proc(frame: int): Take = settings)

proc auditContacts*(shot: Composition, rules: openArray[ContactRule],
                    settings: FrameTake): seq[ContactResult] =
  edit(shot).auditContacts(rules, settings)

proc auditContacts*(shot: Composition, rules: openArray[ContactRule],
                    settings = take()): seq[ContactResult] =
  edit(shot).auditContacts(rules, settings)

func worst*(report: ContactResult): ContactSample =
  if report.rule.kind == mustTouch: report.farthest else: report.nearest

func passed*(report: ContactResult): bool = report.samples > 0 and report.failures == 0

proc toJson*(report: ContactResult): JsonNode =
  proc detail(s: ContactSample): JsonNode =
    %*{"frame":s.frame, "slice":s.slice, "tick":int64(s.tick), "distanceM":s.gap.distance,
       "a":{"face":s.gap.faceA, "worldM":s.gap.pointA, "source":s.sourceA},
       "b":{"face":s.gap.faceB, "worldM":s.gap.pointB, "source":s.sourceB}}
  let r = report.rule
  result = %*{"a":r.a, "b":r.b, "first":r.first, "past":r.past, "kind": $r.kind,
              "limitM":r.limit.toFloat64, "passed":report.passed, "samples":report.samples,
              "failures":report.failures, "worst":detail(report.worst)}
  if report.failures > 0: result["firstFailure"] = detail(report.firstFailure)
