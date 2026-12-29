## Track the file front at 100 Hz. Sound follows the underlying action, including
## the fractional-frame start of release, rather than the nearest camera sample.
import std/json
import sculpt/foley
import ../outskirts/catalogue
import ./rehearse

proc drawerSound*(score:StageScore):JsonNode =
  let origin=score.atMark("drawerJump")-98*frameTicks
  let mic=listener(worldPoint(0.38,0.79,0.56),worldPoint(-0.046,0.673,0.116))
  var stage=soundStage(Tick(score.duration))
  let latch=int(release.float64*48000+0.5)
  let first=score.atMark("insertShot")
  var closed=false
  var previous=action(Tick(first-origin))
  stage.impact("release",Tick(origin+latch),0.13,mic,worldPoint(screwX,screwY,0.027))
  for t in countup(first,score.duration-1,480):
    let a=action(Tick(t-origin))
    let speed=abs(a.travel-previous.travel)*100
    let front=worldPoint(0,drawerY,a.travel)
    stage.control("runner",Tick(t),speed,mic,front)
    if previous.push<1 and a.push>=1:
      stage.impact("close",Tick(t),0.081,mic,front)
      closed=true
    previous=a
  doAssert closed
  stage.cueSheet()
