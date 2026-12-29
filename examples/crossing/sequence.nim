## Durations are in frames. Retiming the miss leaves the original take intact.
import sculpt/actionscore
export actionscore

type CityView* = enum sprint,intercept,challenge,flyover,pivot,pursuitShot
const
  missFrames* {.intdefine.} = 96
  chase* = actionScore(24):
    shot sprint:
      beat approach,84
    shot intercept:
      beat rise,168
    shot challenge:
      beat sightline,42
    shot flyover:
      beat launch,42
      ramp miss,missFrames,48,18
      beat landing,84
    shot pivot:
      beat seal,128
    shot pursuitShot:
      beat getaway,76
  timeline* = chase.plan
  lateCut* = chase.seal.source.float32/timeline.actionFps.float32
