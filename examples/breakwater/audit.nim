import std/[os,strutils,tables]
import sculpt/assemblyaudit
import ./[machine,powerclock,armor,loose_sand]

if paramCount() notin 1..4:quit "audit TAKE.json [FIRST_HALF [LAST_HALF [ROSTER.tsv]]]"
let motion=machine.machine.readRigid(paramStr(1)).onSand()
proc sample(half:int):Sculpture =
  let t=Tick(half*1000)
  var p=motion.inSand(t)
  p.body=rx(0) # factor out the common world transform, retain the loaded pose
  var art:Sculpture
  art.dress(p,int64(mechanismTick(t)).float32/2000,rigFrame(t))
  var counts:Table[string,int]
  for piece in art.pieces:
    let id=string(piece.id)
    let split=id.rfind('/')+1
    # Pump spray is transient. Insertion numbers after it change, so
    # number fabricated pieces locally under each mount in the report.
    if id.startsWith("/rescue/cab/pump/") and id[split..^1].startsWith("spray"):continue
    var part=piece
    if id[split]=='p' and split+1<id.len and id[split+1] in Digits:
      let mount=id[0..<split]
      part.id=Id(mount & "#" & $counts.getOrDefault(mount))
      counts.mgetOrPut(mount,0)+=1
    result.pieces.add part

const last=2*(filmFrames-1)
let first=if paramCount()>1:parseInt(paramStr(2)) else:0
let stop=if paramCount()>2:parseInt(paramStr(3)) else:last
doAssert first in 0..last and stop in first..last
# Register every pose even for a partial scan. Independent workers must
# agree on groups when one of the mechanisms only moves late in the film.
var registry:MotionRegistry
for half in 0..last:registry.registerPose(sample(half))
stderr.writeLine registry.members," mechanical parts in ",registry.assemblies," motion groups"
if paramCount()==4:
  let roster=open(paramStr(4),fmWrite)
  roster.writeLine "group\tpart"
  for i,p in sample(0).pieces:roster.writeLine registry.assemblyOf(i),"\t",string(p.id)
  roster.close()
for half in first..stop:
  let scan=registry.scanAssemblies(sample(half))
  stderr.writeLine half," ",scan.candidates," ",scan.queries," ",scan.contacts.len
  if scan.contacts.len==0:echo half
  for hit in scan.contacts:
    echo half,"\t",hit.groups.a,"\t",hit.groups.b,"\t",hit.first,"\t",hit.second,
      "\t",hit.point[0],"\t",hit.point[1],"\t",hit.point[2]
