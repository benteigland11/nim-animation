## Test endpoint inheritance, a deliberately indirect route and the actual rig.
import std/[math,os,strutils,tables,sets]
import sculpt/socketrail
import ../../examples/breakwater/[carriages,powerclock,armor,machine]

const
  start=localPoint(0,0,0)
  stop=localPoint(2,0,0)
  points=[start,localPoint(1,1,0),stop]
  turn=track(cue(seconds(1),vec3(0,0,0)),cue(seconds(3),vec3(0,0,90)))
  route=socketRail(1,3,points,turn)
static:
  doAssert not compiles(block:
    const reversed=socketRail(4,3,points,turn)
    discard reversed)

  doAssert not compiles(block:
    const jam=route.indexedFeed(2,1.5,0.4)
    discard jam)
  doAssert not compiles(block:
    const missed=route.indexedFeed(1.5,2,1)
    discard missed)
  doAssert not compiles(block:
    const bad=pawlBank(3,seconds(0),seconds(1),seconds(1),seconds(0),seconds(0))
    discard bad)

const
  feed=route.indexedFeed(1.5,2.25,0.4)
  dogs=pawlBank(3,seconds(0),seconds(1),seconds(0.5),seconds(0.25),seconds(0.125))
  quick=pawlBank(1,seconds(0),seconds(1),seconds(0),seconds(0.5),seconds(0))
let caught=feed.carriageAt(seconds(1.5))
doAssert caught.atDetent and caught.progress==0.4'f32
for t in [1.51'f32,1.9,2.25]:
  let waiting=feed.carriageAt(seconds(t))
  doAssert waiting.atDetent
  for pt in [start,localPoint(1,2,3)]:
    doAssert waiting.pose.apply(pt).rawVec3==caught.pose.apply(pt).rawVec3
doAssert not feed.carriageAt(seconds(2.26)).atDetent
doAssert feed.carriageAt(seconds(3)).progress==1
doAssert quick[0].opening(seconds(1.25))==0.5
for i,dog in dogs:
  let stop=1.75+i.float32*0.125
  doAssert dog.opening(seconds(stop-0.5))==1
  doAssert dog.opening(seconds(stop))==0
  doAssert dog.opening(seconds(stop+0.02))>0
  doAssert dog.lockedBetween(seconds(stop-0.01),seconds(stop))
  doAssert not dog.lockedBetween(seconds(stop),seconds(stop+0.01))

func sample(t:float32):Pose =
  route.carriageAt(seconds(t),vec3(0,t,0),vec3(0,0,-t)).pose
let halfway=sample(2)
doAssert length(halfway.translationPart-vec3(1,2,-1))<0.0001
doAssert length(sample(0.5).translationPart-vec3(0,0.5,0))<0.00001
doAssert length(sample(4).translationPart-vec3(2,0,-4))<0.00001
doAssert length(sample(4).apply(localPoint(1,0,0)).rawVec3-vec3(2,1,-4))<0.0001
for endpoint in [1'f32,3'f32]:
  let a=sample(endpoint-0.001).translationPart
  let b=sample(endpoint).translationPart
  let c=sample(endpoint+0.001).translationPart
  doAssert length((c-b)-(b-a))<0.00001
for bad in [Inf.float32,NaN.float32]:
  try:
    discard route.carriageAt(seconds(1),targetShift=vec3(0,bad,0))
    doAssert false
  except ValueError:discard

# Direction changes survive the common cab motion. Opposite corners lead
# successive releases, and the seated lights stay on their shoulder bearings.
doAssert conversion(75,starboard).lamp.progress>0 and conversion(75,port).lamp.progress==0
doAssert conversion(86,starboard).glass.progress==0 and conversion(86,port).glass.progress>0
for side in RigSide:
  let s=side.signOf
  var peak=0'f32
  for step in 1..2510:
    let t=step.float32/10
    let a=conversion(t-0.1,side)
    let b=conversion(t,side)
    template continuity(k:untyped) =
      doAssert length(b.k.pose.translationPart-a.k.pose.translationPart)<0.038
      doAssert b.k.progress>=a.k.progress
    continuity(lamp)
    continuity(glass)
    continuity(hatch)
    continuity(tank)
    peak=max(peak,s*b.lamp.pose.translationPart[0])
    if b.lamp.progress==1:
      let goal=vec3(s*2.53,0.37,1.06)+shoulderOffset(t,side)
      doAssert length(b.lamp.pose.translationPart-goal)<0.00001
  doAssert peak>3
echo "PASS moving sockets, curved routes, staggered starts and seating"

# Measure relative travel on the actual screen clock. A sliding parent
# does not count as another active motor. Count each moving bank contact once.
var busiest,hits,drops:int
for i in 1..<(filmFrames*10):
  let t=int64(mechanismTick(Tick(i*200))).float32/2000
  let prev=int64(mechanismTick(Tick((i-1)*200))).float32/2000
  var active=0
  for side in RigSide:
    let b=conversion(t,side)
    let a=conversion(prev,side)
    template rails(f:float32,c:Conversion):untyped =
      [c.lamp,c.glass,c.hatch,c.tank,conversion(f-7,side).tank]
    let old=rails(prev,a)
    for j,r in rails(t,b):
      if r.progress>0 and r.progress<1 and not r.atDetent:inc active
      if r.atDetent and not old[j].atDetent:inc drops
    template locks(bank:untyped) =
      for k in bank[ord(side)]:
        if k.latched(prev,t):inc hits
    locks(canopy)
    locks(cuffs)
    locks(gills)
  busiest=max(busiest,active)
echo "Rail peak ",busiest," of 10, detents ",drops,", locks ",hits
doAssert drops==10 and hits==38 and busiest<=5

# Check actual vertices at the crossing and at load transfer. Use the
# pinned take if available. This is a floor test, not panel collision.
proc audit(take:RigidTake) =
  var groups:set[0..5]
  var rest=initTable[string,float32]()
  var moved=initHashSet[string]()
  # A short detent can begin and end between two named beats.
  for frame in 0..<filmFrames:
    let stamp=mechanismTick(Tick(frame*2000))
    let f=int64(stamp).float32/2000
    let p=take.deploy(stamp)
    var art:Sculpture
    art.dress(p,f,rigFrame(Tick(frame*2000)))
    groups={}
    var axes=initTable[string,Vec3]()
    for piece in art.pieces:
      let name=string(piece.id)
      # The first rigid piece on each parent supplies a reference axis.
      # A cue sheet alone cannot prove that the mounted part actually moved.
      let mount=name[0..<name.rfind('/')]
      if mount notin axes:
        let xf=piece.toWorld
        let axis=unit(xf.apply(localPoint(1,0,0)).rawVec3-xf.apply(localPoint(0,0,0)).rawVec3)
        axes[mount]=axis
        if "/canopy" in mount or "/cuff" in mount or "/gill" in mount:
          let parent=mount[0..<mount.rfind('/')]
          let alignment=dot(axis,axes[parent])
          if frame==0:rest[mount]=alignment
          elif abs(alignment-rest[mount])>0.01:moved.incl mount
      for i,key in ["/fender","/windscreen","/door","/tank","/boot","/guard"]:
        if key notin name:continue
        groups.incl i
        for v in piece.mesh.vertices:
          doAssert piece.toWorld.apply(v).rawVec3[1] >= -0.0001, name
        break
    doAssert groups.card==6
  echo "Measured ",moved.len," of ",rest.len," spring-loaded parts moving relative to their parents"
  doAssert rest.len==38 and moved.len==rest.len
  echo "PASS fitted panel, guard and boot floor clearance"
let path=getEnv("BREAKWATER_TAKE")
if path.len>0:audit(machine.machine.readRigid(path))
