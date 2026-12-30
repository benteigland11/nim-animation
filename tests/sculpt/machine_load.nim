## An accelerated slider tips even when all static poses are centered.
import sculpt/[api,machine_load]
import std/strutils
let cube=blockMesh()
let finish=enamel(vec3(0.1,0.2,0.3))
proc rig(x:float32):Sculpture =
  result.put(root(),"base",cube,finish,moveBy(0,0.05,0)*stretch(2,0.1,2))
  result.put(root(),"slider",cube,finish,moveBy(x,2,0)*stretch(0.1,0.1,0.1))
func pads(id:string):bool=id.endsWith("/base")
func weigh(p:Piece):MassPoint =
  if p.id.string.endsWith("/slider"):result.kg=1
let art=rig(0)
let model=stockLoad(art,20,pads,weigh)
let still=model.loadSample(art)
let shifted=model.loadSample(rig(0.4))
let samples=[still,still,shifted,shifted,shifted]
let fast=samples.auditLoad(0.1,0.8)
doAssert fast.firstFailure==1 and fast.counts[tipping]>0
let timing=samples.loadClock(0.1,0.8)
doAssert timing.report.firstFailure<0 and timing.report.counts[supported]==5
doAssert timing.arrivals[^1]>0.4 and timing.sourceAt(0)==0
for i,t in timing.arrivals:
  doAssert abs(timing.sourceAt(t)-i.float64*0.1)<1e-10
  if i>0:doAssert t-timing.arrivals[i-1]>=0.1-1e-10
let staticTip=model.loadSample(rig(2))
let invalid=loadClock([staticTip,staticTip,staticTip],0.1,0.8)
doAssert invalid.arrivals.len==0
var airborne=still
airborne.contacts.setLen(0)
doAssert loadClock([still,airborne,still],0.1,0.8).report.counts[noSupport]==1
doAssert envelopeMass(art.pieces[0]).kg>0
var altered=rig(0)
altered.pieces[0].toWorld.cols[0][0]*=2
try:
  discard model.loadSample(altered)
  doAssert false
except ValueError:discard
echo "PASS stock, pressure, acceleration, local retiming, immovable overhang and missing support"

block:
  let locked=timing.arrivals[0..2]
  let inherited=samples.loadClock(0.1,0.8,locked=locked)
  doAssert inherited.arrivals.len==samples.len and inherited.arrivals[0..2]==locked
  let unsafe=samples.loadClock(0.1,0.8,locked= @[0.0,0.1,0.2])
  doAssert unsafe.arrivals.len==0
  for bad in [@[0.5],@[0.0,0.0],@[0.0,Inf]]:
    var caught=false
    try:discard samples.loadClock(0.1,0.8,locked=bad)
    except ValueError:caught=true
    doAssert caught
  echo "PASS shared playback history and unsafe prefix rejection"
