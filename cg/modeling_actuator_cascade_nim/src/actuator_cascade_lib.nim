## Schedule overlapping linear actuators in a common time window.
## Local frame of each slider: origin at the retracted bearing, +Z along
## the stroke, +Y toward its cover and +X across the guide.
type
  StrokeWindow* = object
    release*, seat*: float32  ## Seconds on the common clock.
  ActuatorCascade*[N: static[int]] = array[N, StrokeWindow]

func actuatorCascade*[N: static[int]](first, last, overlap: float32,
    effort: array[N, float32]): ActuatorCascade[N] =
  ## First release and final seat in finite seconds, first < last.
  ## Overlap in [0,1] is the fraction of the previous stroke still to run
  ## at the next release. Efforts are positive relative travel / speed.
  ## A fast follower can overtake a slower drive. Fit the longest path.
  static: doAssert N > 0
  if not (last > first and last-first < Inf and overlap in 0'f32..1'f32):
    raise newException(ValueError, "Invalid actuator window or overlap")
  var elapsed, span: float64
  for weight in effort:
    if not (weight > 0 and weight < Inf):
      raise newException(ValueError, "Expected positive finite stroke effort")
    span = max(span, elapsed + weight)
    elapsed += weight.float64 * (1.0 - overlap.float64)
  elapsed = 0
  for i, weight in effort:
    template at(t: float64): float32 =
      (first.float64 + (last.float64-first.float64) * (t / span)).float32
    result[i] = StrokeWindow(release: at(elapsed), seat: at(elapsed + weight))
    if result[i].seat <= result[i].release:
      raise newException(ValueError, "Stroke shorter than clock precision")
    elapsed += weight.float64 * (1.0 - overlap.float64)

func travelAt*(stroke: StrokeWindow, time: float32): float32 =
  ## Finite seconds. A linearly driven stroke stops against the end cap.
  if not (stroke.seat > stroke.release and stroke.seat-stroke.release < Inf and abs(time) < Inf):
    raise newException(ValueError, "Invalid stroke sample")
  clamp((time-stroke.release)/(stroke.seat-stroke.release), 0'f32, 1'f32)
