## Fail in the Nim VM, before a bake or a GPU render. Positive controls
## use the same call shapes as the rejected schedules.
import sculpt/[mechanical_rhythm,actionscore,folding,industrial,socketrail]

func ram(first,last:int):RamStroke =
  ramStroke(seconds(first.float32/24),seconds(last.float32/24))

const
  quick=[ram(0,12),ram(3,6),ram(5,10)]
  staggered=[ram(67,81),ram(70,84),ram(73,87),ram(76,90),
             ram(79,93),ram(82,96),ram(85,99)] # former rear plates
  feed=driveBank(0,1,0.75,[4'f32,1,2])
  vent=foldBank(3,vec3(1,0.1,0.02),70,12)
  driven=vent.drivenBy(feed)
  shuttle=shuttleBank(feed,driveBank(2,3,0.5,[1'f32,3,2]),true)
  rules=rhythm(minRatio=3,requirePass=true)

checkRhythm(rules,quick,feed,driven)
checkRhythm(rhythm(),shuttle)
checkInterlock([ram(0,3),ram(1,5)],[ram(3,7),ram(5,10)])

template rejects(test:untyped) =
  static:
    doAssert not compiles(block:
      test),astToStr(test)

rejects:
  checkRhythm(rhythm(),quick,staggered)
rejects:
  checkRhythm(rhythm(),[ram(0,20),ram(2,6),ram(5,9),ram(8,12)])
rejects:
  checkRhythm(rhythm(),vent)
rejects:
  checkRhythm(rhythm(),foldBank(3,vec3(1,0.1,0.02),12,12).drivenBy(feed))
rejects:
  checkRhythm(rhythm(),shuttleBank(feed,driveBank(2,3,0.5,[1'f32,1,1])))
rejects:
  checkRhythm(rhythm(),[ram(0,12),ram(0,5),ram(0,3)]) # common release
rejects:
  checkRhythm(rhythm(),[ram(0,12),ram(6,12),ram(9,12)]) # common stop
rejects:
  checkRhythm(rhythm(clusterWidth=0.1),[ram(0,12),ram(6,11),ram(9,15)])
rejects:
  checkRhythm(rhythm(),[ram(0,4),ram(8,10)]) # dead interval
rejects:
  checkRhythm(rhythm(requirePass=true),[ram(0,6),ram(5,17)])
rejects:
  checkInterlock([ram(0,3),ram(1,6)],[ram(3,7),ram(5,10)])

# A containing stroke bridges the gap between two quick latches.
checkRhythm(rhythm(maxGap=0),[ram(0,18),ram(2,5),ram(12,15)])
# A deliberate dwell can be permitted on this bank alone.
checkRhythm(rhythm(maxGap=0.4),[ram(0,4),ram(8,10)])
type View=enum wide
const
  normal=actionPlan(24,[actionStep(wide,12,12,12)])
  paused=actionPlan(24,[actionStep(wide,6,6,6),actionStep(wide,3,0,3),
                         actionStep(wide,6,6,6)])
checkActivity(normal,0,12,0,quick)
checkActivity(paused,0,15,3,quick)
rejects:
  checkActivity(paused,0,15,2,quick)
rejects:
  checkActivity(normal,0,12,0,[ram(0,4),ram(5,12)])
rejects:
  checkActivity(normal,0,12,0,[ram(1,12)])
rejects:
  checkActivity(normal,0,12,0,[ram(0,11)])
rejects:
  checkActivity(normal,0,13,0,quick)

echo "PASS compile-time mechanical rhythm, independent lift, overtake and edit holds"

# A row on each moving plate, including a carrier that returns first.
const shoes=nestedBank(shuttle,[1'f32,2.7,1.6],[2.3'f32,0.8,1.3],0.28,0.04)
checkRhythm(rhythm(),shoes)
static:
  doAssert shoes.len==3 and shoes[0].outward.len==3
  for i,row in shoes:
    doAssert abs(row.outward[0].release-(shuttle.outward[i].release+0.04'f32))<1e-6'f32
    doAssert abs(row.inward[2].release-(shuttle.inward[i].release+0.04'f32))<1e-6'f32
    for slot in 0..2:
      doAssert row.outward[slot].seat<=shuttle.outward[i].seat+0.04'f32+1e-6'f32
      doAssert row.inward[slot].seat<=shuttle.inward[i].seat+0.04'f32+1e-6'f32
  doAssert shoes[1].outward[0].seat>shoes[1].outward[1].release
rejects:
  checkRhythm(rhythm(),nestedBank(shuttle,[1'f32,1],[1'f32,3],0.25,0))
rejects:
  const invalid=nestedBank(shuttle,[1'f32,3],[2'f32,1],0.25,-0.1)
  discard invalid

const
  carrier=StrokeWindow(release:1,seat:3)
  pack=followerBank(carrier,1,3.2,0.73,[1.8'f32,0.4,1.1,0.72,1.55])
  simple=planFollowers(carrier,1,3.2,0.73,[1.8'f32,0.4,1.1,0.72,1.55])
static:
  doAssert pack==simple
  doAssert pack.carrierAt(2)==0.5
  doAssert pack.catches[1].seat<pack.catches[0].seat
  for i,catch in pack.catches:
    doAssert pack.followerAt(i,0)==FollowerMotion()
    doAssert pack.followerAt(i,catch.release).lift==1
    doAssert pack.followerAt(i,catch.seat)==FollowerMotion(slide:1,lock:1)
    doAssert pack.followerAt(i,8)==pack.followerAt(i,catch.seat)
rejects:
  const bad=followerBank(carrier,1,3,0.8,[1'f32,1,1,1])
rejects:
  const late=followerBank(carrier,4,6,0.7,[1.8'f32,0.4,1.1,0.72,1.55])
