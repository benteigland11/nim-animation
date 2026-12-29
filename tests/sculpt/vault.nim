## A held-out scene using only the public interface of the Full Ahead engine.
import std/[sets,strutils]
import sculpt
import ../../examples/sculpt/meridian as gate
import ../../examples/sculpt/meridian_review

let normal = gate.prepare()
let heavy = gate.prepare(800)
let jammed = gate.prepare(1200)
let timeline = normal.screening()
doAssert normal.lift.detected and normal.flash.detected and normal.clear.detected
doAssert heavy.lift.detected and heavy.flash.detected and heavy.clear.detected
for pair in [(normal.lift,heavy.lift),(normal.flash,heavy.flash),(normal.clear,heavy.clear)]:
  doAssert int64(pair[0].beat.tick) < int64(pair[1].beat.tick)
  echo pair[0].beat.name,"  normal ",int64(pair[0].beat.tick),"  drag ",int64(pair[1].beat.tick)," ticks"
doAssert timeline.cameraAt(Tick(int64(normal.lift.beat.tick)-1)).name == "opening"
doAssert timeline.cameraAt(normal.lift.beat.tick).name == "lift"
doAssert not jammed.lift.detected and not jammed.flash.detected and not jammed.clear.detected
doAssert jammed.motion.states[^1].distance == metres(0)
doAssert jammed.screening().cameraAt(Tick(358000)).name == "opening"
echo "PASS resistance delays the cues, blocked drive omits them"

proc inventory(v:Vault) =
  let shot = v.exposeVault(Tick(72000),false)
  var meshes, sources:HashSet[int]
  var names:HashSet[string]
  var counts:array[5,int]
  var faces = 0
  for p in shot.art.pieces:
    let name = string(p.id)
    doAssert name notin names
    names.incl name
    doAssert p.source.path.endsWith("meridian.nim") and p.source.line > 0
    sources.incl p.source.line.int
    meshes.incl cast[int](p.mesh)
    faces += p.mesh.triangles.len
    if name.startsWith("/gate/"): inc counts[0]
    elif name.startsWith("/banner") or name.startsWith("/edge"): inc counts[1]
    elif name.startsWith("/dust"): inc counts[2]
    elif name in ["/heavens","/eclipse"]: inc counts[3]
    else: inc counts[4]
  for j in 0..<12:
    doAssert "/gate/iris/leaf[" & $j & "]/plate" in names
  doAssert "/banner0/silk" in names and "/banner1/silk" in names
  doAssert counts[2] == 420 and counts[3] == 2
  doAssert meshes.len < names.len div 10
  echo "PASS parts ",names.len,", meshes ",meshes.len,", placement sites ",sources.len,", triangles ",faces
  echo "gate, banners, motes, sky, chamber  ",counts
normal.inventory()

let preview = take(192,2,3,1)
proc captured(v:Vault,i:int): RenderedFrame =
  let shot:Composition = proc(t:Tick):Exposure = v.witness(t)
  shot.expose(i,preview,true)

let before = normal.captured(24)
let reference = heavy.captured(24)
doAssert before.image.rgba == reference.image.rgba and before.image.depthM == reference.image.depthM
let opened = normal.captured(66)
let narrow = heavy.captured(66)
doAssert opened.image.depthM != narrow.image.depthM and opened.image.rgba != narrow.image.rgba
doAssert timeline.expose(34,preview).cameraCue == "opening"
doAssert timeline.expose(35,preview).cameraCue == "lift"
echo "PASS witness frames agree before release and diverge in geometry and light"

# Sample every delivered frame and check that both pinned fabrics respond and settle.
var worst, maxTravel: float32
let start = normal.sim.sample(Tick(0))
var peak: ParticleFrame
for i in 0..<180:
  let frame = normal.sim.sample(Tick(i*2000))
  let stats = normal.sim.diagnose(frame)
  doAssert stats.maxPinError == 0 and stats.maxPenetration < 0.0001
  worst = max(worst,stats.stretchByKind[structural])
  for sheet in normal.silk:
    let hem = sheet.node(sheet.cols div 2,sheet.rows)
    let delta = frame.position(hem).z-start.position(hem).z
    maxTravel = max(maxTravel,delta)
    if i == 92: doAssert delta > 2
    if i == 179: doAssert abs(delta) < 0.25
  if i == 92: peak = frame
doAssert worst < 0.09
doAssert normal.sim.sample(peak.time).positions == peak.positions
echo "PASS fixed anchors, replay, max forward travel ",maxTravel," m, max structural extension ",worst
