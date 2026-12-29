type
  FilmFrame* = distinct int
  SourceFrame* = distinct int
  FrameCount* = distinct int
  ClipSpec* = object
    id*, source*: string
    first*: SourceFrame
    count*, available*: FrameCount
  ClipIndex* = object
    starts: seq[int]
    origins: seq[SourceFrame]
  Location* = tuple[slot: int, local: SourceFrame]

func frames*(n: int): FrameCount = FrameCount(n)
func frame*(n: int): SourceFrame = SourceFrame(n)
func spec*(id, source: string, count: FrameCount, first = frame(0),
           available = frames(high(int))): ClipSpec =
  ClipSpec(id:id, source:source, count:count, first:first, available:available)

func buildIndex*(clips: openArray[ClipSpec]): ClipIndex =
  if clips.len == 0: raise newException(ValueError,"Empty edit")
  result.starts.add 0
  for i,c in clips:
    if c.id.len == 0 or c.source.len == 0: raise newException(ValueError,"Missing identity")
    for j in 0..<i:
      if clips[j].id == c.id: raise newException(ValueError,"Duplicate placement " & c.id)
    let n = int(c.count)
    let start = int(c.first)
    if n <= 0 or start < 0 or int(c.available) < n or start > int(c.available)-n:
      raise newException(ValueError,"Invalid source range for " & c.id)
    if high(int)-n < result.starts[^1]: raise newException(ValueError,"Timeline overflow")
    result.starts.add result.starts[^1]+n
    result.origins.add c.first

func length*(idx: ClipIndex): int =
  if idx.starts.len == 0: 0 else: idx.starts[^1]
func startAt*(idx: ClipIndex, slot:int): int =
  if slot < 0 or slot >= idx.starts.len: raise newException(ValueError,"Invalid slot")
  idx.starts[slot]
func locate*(idx: ClipIndex, f: FilmFrame): Location =
  if int(f)<0 or int(f)>=idx.length: raise newException(ValueError,"Outside timeline")
  var lo = 0
  var hi = idx.origins.len
  while hi-lo>1:
    let mid = lo + (hi-lo) div 2
    if idx.starts[mid] <= int(f): lo = mid
    else: hi = mid
  (lo,frame(int(idx.origins[lo])+(int(f)-idx.starts[lo])))
