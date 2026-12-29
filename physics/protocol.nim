## Private file contract between two Nim compilers. SI, Y up, xyzw rotations.
import std/[json, jsonutils, math, sets, strutils]
const
  revision* = staticRead("revision").strip
  formatVersion* = 1
type
  XYZ* = array[3,float32]
  ShapeKind* = enum cuboid, sphere
  Part* = object
    name*: string
    kind*: ShapeKind
    center*, size*, rotation*, velocity*: XYZ
    mass*, friction*, rebound*: float32
  Pivot* = object
    support*, load*: string
    point*, axis*: XYZ
  Drive* = object
    load*: string
    start*, finish*: int  ## simulation steps
    target*, torque*, frequency*: float32
  Recipe* = object
    stepTicks*, steps*: int
    minSpeed*: float32
    parts*: seq[Part]
    hinges*: seq[Pivot]
    drives*: seq[Drive]
  TransformRow* = array[7,float32]
  Strike* = object
    step*, first*, second*: int
    point*, normal*: XYZ
    impulse*, speed*: float32

func valid*(x:float32):bool = abs(x)<Inf
func valid*(v:XYZ):bool = v[0].valid and v[1].valid and v[2].valid

func requireRigid*(ok:bool, why:string) =
  if not ok: raise newException(ValueError,"Rigid take: " & why)

func partIndex*(r:Recipe,name:string):int =
  for i,b in r.parts:
    if b.name==name:return i
  raise newException(ValueError,"Unknown rigid part " & name)

func validateRecipe*(r:Recipe) =
  requireRigid(r.stepTicks>0 and 48000 mod r.stepTicks==0 and r.steps>0 and
    r.parts.len>0 and r.steps<2_000_000 div r.parts.len and
    r.minSpeed.valid and r.minSpeed>=0,"invalid clock, size or hit threshold")
  var names:HashSet[string]
  for p in r.parts:
    requireRigid(p.name.len>0 and not names.containsOrIncl(p.name),"missing or duplicate name " & p.name)
    requireRigid(p.center.valid and p.rotation.valid and p.velocity.valid and p.size.valid and
      min(p.size)>0 and p.mass.valid and p.mass>=0 and p.friction.valid and p.friction>=0 and
      p.rebound>=0 and p.rebound<=1,"invalid geometry or material for " & p.name)
    if p.kind==sphere:
      requireRigid(p.size[0]==p.size[1] and p.size[1]==p.size[2],"sphere needs equal diameters")
    if p.mass==0:requireRigid(p.velocity==default(XYZ),"fixed body cannot move")
  for h in r.hinges:
    let a=r.parts[r.partIndex(h.support)]
    let b=r.parts[r.partIndex(h.load)]
    requireRigid(a.name!=b.name and b.mass>0 and h.point.valid and h.axis.valid and
      max([abs(h.axis[0]),abs(h.axis[1]),abs(h.axis[2])])>1e-6,"invalid hinge")
  for i,d in r.drives:
    var matches=0
    for h in r.hinges:
      if h.load==d.load:inc matches
    requireRigid(matches==1,"motor needs exactly one hinge for " & d.load)
    requireRigid(d.start>=0 and d.start<d.finish and d.finish<=r.steps and
      d.torque.valid and d.torque>0 and d.frequency.valid and d.frequency>0 and
      abs(d.target)<180,"invalid motor cue for " & d.load)
    for j in 0..<i:
      let prev=r.drives[j]
      if prev.load==d.load:
        requireRigid(prev.finish<=d.start,"overlapping or unordered cues for " & d.load)

proc recipeJson*(r:Recipe):JsonNode =
  result=toJson(r)
  if r.drives.len==0:result.delete("drives")

proc decodeRecipe*(node:JsonNode):Recipe =
  # Original passive takes predate the optional motor track.
  if not node.hasKey("drives"):node["drives"]=newJArray()
  jsonTo(node,Recipe)

proc readRecipe*(file:string):Recipe =
  result=decodeRecipe(parseFile(file))
  result.validateRecipe()
