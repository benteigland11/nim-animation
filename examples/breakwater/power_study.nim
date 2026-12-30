## Fixed pose benchmark. Use the same saved take, compiler and CPU on both
## runs. Count each manufactured item with -d:powerIndividual.
import std/[os,times,algorithm,sets,strutils]
import ./[machine,blocking,powerclock,armor]

if paramCount()!=1:quit "power_study TAKE.json"
let take=machine.machine.readRigid(paramStr(1))
let t=Tick(250*2000)
var pose=take.deploy(t)
for side in RigSide:pose.sides[side].contactKit=true
var samples:seq[float64]
for i in 0..12:
  let start=cpuTime()
  var art:Sculpture
  art.dress(pose,250,rigFrame(t))
  let elapsed=cpuTime()-start
  if i>1:samples.add 1000*elapsed
  if i==0:
    var triangles=0
    var meshes:HashSet[pointer]
    var coolers,valves,rotors,rackParts:int
    var racks:HashSet[string]
    for p in art.pieces:
      let name=p.id.string
      if "/core/" in name:
        inc coolers
        if "/core/rack" in name:
          inc rackParts
          racks.incl name[0..<name.rfind('/')]
      elif "/manifold/" in name:inc valves
      elif "/volute/" in name:inc rotors
      triangles+=p.mesh.triangles.len
      meshes.incl cast[pointer](p.mesh)
    echo "pieces ",art.pieces.len," distinct meshes ",meshes.len," triangles ",triangles
    echo "coolers ",coolers," valve banks ",valves," pump rotors ",rotors
    echo "cooler rack mounts ",racks.len," carrying ",rackParts,
      (when defined(powerIndividual): " solids" else: " finish batches")
    echo "Use ./sculpt test fold-bank to verify travel relative to each housing."
    when defined(powerIndividual) and defined(breakwaterMacro):
      doAssert art.pieces.len>=50000
    elif defined(powerIndividual):
      doAssert art.pieces.len>=30000
samples.sort()
echo "median dress CPU ms ",samples[samples.len div 2].formatFloat(ffDecimal,2)
