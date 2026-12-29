## Loads on a translating level support. Drive the support, then sample
## the recorded body response and sound events independently of frame rate.
import std/math
import ./motion
import ../../cg/modeling_sliding_loads_nim/src/sliding_loads_lib
export motion, Slider, SlideHit

type
  SlidePose* = object
    offset*, speed*: float32  ## Position and velocity in the support's frame.
    slope*: float32           ## Optional liquid surface dy/dx, before spill.
  SlideRecord* = ref object
    count, last: int
    positions, velocities: seq[float32]
    poses: seq[SlidePose]
    hits: seq[tuple[tick:Tick, contact:SlideHit]]

proc recordSlide*(loads:openArray[Slider], halfLength:float64,
                  drive:Track[float32], duration:Tick, rebound=0.25,
                  sloshHz=0.0, decay=3.5, coupling=0.25):SlideRecord =
  ## Drive in m/s. Start in the moving frame at x=0. Slosh is a damped
  ## first-mode approximation driven by world velocity changes, with decay
  ## in 1/s and dimensionless coupling. Zero frequency disables it.
  if loads.len==0 or int64(duration)<=0 or int64(duration)>=8_000_000 div loads.len or
      not (sloshHz>=0 and sloshHz<1000 and decay>=0 and decay<48000 and
           coupling>=0 and coupling<=1):
    raise newException(ValueError,"Invalid slide duration, load count or liquid response")
  var lane=slideLane(loads,halfLength,rebound)
  let n=loads.len
  let last=int(int64(duration))
  result=SlideRecord(count:n,last:last,positions:newSeq[float32](last+1),
    velocities:newSeq[float32](last+1),poses:newSeq[SlidePose](n*(last+1)))
  const dt=1/48000
  let omega2=(2*PI*sloshHz)^2
  var height=newSeq[float64](n)
  var rate=newSeq[float64](n)
  var prev=newSeq[float64](n)
  var x=0.0
  var v=drive.at(Tick(0)).float64
  for k in 0..last:
    let next=drive.at(Tick(k)).float64
    if k>0:
      for hit in lane.advanceSlide(dt,next-v):
        result.hits.add (Tick(k),hit)
      x+=(next+v)*0.5*dt
    v=next
    result.positions[k]=x.float32
    result.velocities[k]=v.float32
    for i in 0..<n:
      let b=lane.loadAt(i)
      let world=v+b.speed
      if k>0 and sloshHz>0:
        rate[i]-=omega2*(height[i]*dt+coupling*(world-prev[i])/9.81)
        rate[i]/=1+2*decay*dt
        height[i]+=rate[i]*dt
      prev[i]=world
      result.poses[k*n+i]=SlidePose(offset:b.x.float32,speed:b.speed.float32,
                                     slope:height[i].float32)

func index(r:SlideRecord,t:Tick):int = int(clamp(int64(t),0,r.last.int64))
func deckAt*(r:SlideRecord,t:Tick):float32 = r.positions[r.index(t)]
func deckSpeed*(r:SlideRecord,t:Tick):float32 = r.velocities[r.index(t)]
func slideAt*(r:SlideRecord,i:int,t:Tick):SlidePose =
  if i notin 0..<r.count: raise newException(ValueError,"Unknown slider")
  r.poses[r.index(t)*r.count+i]

iterator slideImpacts*(r:SlideRecord):tuple[tick:Tick,contact:SlideHit] =
  for h in r.hits: yield h
