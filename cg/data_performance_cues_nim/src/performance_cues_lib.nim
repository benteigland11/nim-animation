import std/math

type
  Mix* = enum exclusive, additive, overrideValue
  Window*[K] = object
    key*: K
    first*, past*: int
    mode*: Mix
    span*: string
  Delay* = object
    fixed, source, target: int64

func checked*[K](rows: openArray[Window[K]]):seq[Window[K]] =
  for i,r in rows:
    if r.first<0 or r.first>=r.past: raise newException(ValueError,"Invalid window " & r.span)
    for j in 0..<i:
      let a = rows[j]
      if a.key==r.key and a.first<r.past and r.first<a.past and
          (a.mode==exclusive or r.mode==exclusive):
        raise newException(ValueError,"Exclusive writers " & a.span & " and " & r.span)
    result.add r

func delay*(fixed,source,target:int64):Delay =
  if fixed<0 or source<=fixed or target<source or
      target-fixed > high(int64) div (source-fixed):
    raise newException(ValueError,"Unrepresentable delay")
  Delay(fixed:fixed,source:source,target:target)

func local*(d:Delay,t:int64):int64 =
  ## Linear time stretch only between the last fixed cue and the delayed cue.
  if t<=d.fixed: return t
  if t>=d.target: return t-(d.target-d.source)
  d.fixed+(t-d.fixed)*(d.source-d.fixed) div (d.target-d.fixed)

type CueKernel*[N:static int] = object
  weights*:array[N,float32]
  total*:float32

func cueKernel*(count:static int,first,centre,radius:int):CueKernel[count] =
  ## Triangular weights on a shared, evenly sampled cue grid. Negative
  ## offsets use history. Positive offsets allow authored anticipation.
  ## Reject a clipped lobe so its centroid is exact. Use as a const for
  ## zero setup at sampling time. Divide the weighted sum by total.
  static:doAssert count>0,"A cue filter needs samples"
  if radius<1 or radius>count or first>high(int)-(count-1) or
      centre<first or centre>first+(count-1) or
      centre-first<radius-1 or count-(centre-first)<radius:
    raise newException(ValueError,"Cue filter does not fit the sample grid")
  for i in 0..<count:
    result.weights[i]=max(0,radius-abs(i-(centre-first))).float32
    result.total+=result.weights[i]

type RateChange* = object
  source, screen, edge: int64

func rateChange*(source, screen, edge: int64): RateChange =
  ## Durations in a common integer timebase. The two smoothstep transitions
  ## each last edge ticks. Keep the middle rate positive and tick counts
  ## within the precision of the floating point integral.
  if edge <= 0 or edge > screen div 2 or source <= edge or
      max(source, screen) > (1'i64 shl 52):
    raise newException(ValueError, "Invalid rate change durations")
  RateChange(source: source, screen: screen, edge: edge)

func local*(r: RateChange, x: int64): int64 =
  ## Integrate the change in speed, mirroring the second half to land on
  ## the endpoint. Before and after the interval, keep moving at unit rate.
  if x <= 0: return x
  if x >= r.screen:
    if x-r.screen > high(int64)-r.source:
      raise newException(ValueError, "Mapped time overflow")
    return x-r.screen+r.source
  let d = min(x, r.screen - x).float64
  let e = r.edge.float64
  let u = min(1.0, d / e)
  let area = if d < e: d*u*u*(1.0-0.5*u) else: d-0.5*e
  let offset = round(area * float64(r.source-r.screen) / float64(r.screen-r.edge)).int64
  if x <= r.screen div 2: x + offset
  else: r.source - (r.screen - x + offset)
