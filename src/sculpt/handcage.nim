## Weighted HM08 skin driven by HumanHand. Bind positions and link lengths
## are in metres. See bake_hand.py for the optional offline conversion.
import std/strutils
import ./anatomy, ./subdiv

type
  Influence = object
    bone: int
    weight: float32
    local: Vec3
  BoundVertex = object
    rest: Vec3
    nail: float32
    links: seq[Influence]
  Binding = object
    roots: array[5,Vec3]
    lengths: array[15,float32]
    points: seq[BoundVertex]
    faces: seq[seq[int32]]

proc readBinding():Binding =
  const data = staticRead("hand.cage")
  let lines = data.splitLines()
  let sizes = lines[0].splitWhitespace
  let nv = parseInt(sizes[0])
  for i in 0..4:
    let row = lines[i+1].splitWhitespace()
    for k in 0..2:
      result.roots[i][k] = parseFloat(row[k]).float32
      result.lengths[i*3+k] = parseFloat(row[3+k]).float32
  for i in 0..<nv:
    let row = lines[i+6].splitWhitespace()
    template xyz(j:int):Vec3 = vec3(parseFloat(row[j]),parseFloat(row[j+1]),parseFloat(row[j+2]))
    var v = BoundVertex(rest:xyz(0),nail:parseFloat(row[3]).float32)
    for j in countup(4,row.high,5):
      v.links.add Influence(bone:parseInt(row[j])-1,weight:parseFloat(row[j+1]).float32,local:xyz(j+2))
    result.points.add v
  for i in 0..<parseInt(sizes[1]):
    var f:seq[int32]
    for field in lines[6+nv+i].splitWhitespace():f.add parseInt(field).int32
    result.faces.add f

let binding = readBinding()

proc posedHand*(skel:var SkeletonPose,levels:int):Mesh =
  ## Retarget FK rotations to this cast member's measured knuckles and
  ## phalanges. Update bone frames too, so fingertip mounts follow the cast.
  const names = ["thumbMeta","thumbProx","thumbDist","indexProx","indexMid","indexDist",
    "middleProx","middleMid","middleDist","ringProx","ringMid","ringDist","pinkyProx","pinkyMid","pinkyDist"]
  var frames:array[15,Pose]
  let wrist = skel.bonePose("wrist")*moveBy(0,0.017,0)
  for i,name in names:
    let k = skel.findBone(name)
    let start = if i mod 3==0:apply(wrist,Point[Local](binding.roots[i div 3])).rawVec3
                else:skel.bones[skel.findBone(names[i-1])].endPos
    if i>0 and i mod 3==0:
      let parent = skel.bones[k].parent
      let offset = start-skel.bones[parent].endPos
      skel.bones[parent].tipPose = translation[Local,Local](offset)*skel.bones[parent].tipPose
      skel.bones[parent].endPos = start
    let delta = start-skel.bones[k].startPos
    let f = translation[Local,Local](delta)*skel.bones[k].pose
    frames[i] = f
    skel.bones[k].pose = f
    skel.bones[k].startPos = start
    skel.bones[k].tipPose = f*moveBy(0,binding.lengths[i],0)
    skel.bones[k].endPos = skel.bones[k].tipPose.translationPart
  var cage:ControlCage
  for v in binding.points:
    var total,crease:float32
    var p:Vec3
    for link in v.links:
      let j = link.bone
      total += link.weight
      p = p + apply(frames[j],Point[Local](link.local)).rawVec3*link.weight
      let m = link.local[1]
      crease += link.weight*ease(0.009,0,min(abs(m),abs(binding.lengths[j]-m)))
    let base = apply(wrist,Point[Local](v.rest)).rawVec3
    let forearm = ease(-0.008,-0.045,v.rest[1])
    p = (p+(base+(v.rest-base)*forearm)*max(0'f32,1-total))*(1/max(1'f32,total))
    # Dorsal extensor ridges converge towards the wrist. Bind-space
    # coordinates keep their relief attached while the knuckles turn.
    let t = ease(-0.014,0.078,v.rest[1])
    let mask = ease(0,-0.01,v.rest[2])*ease(-0.033,0.015,v.rest[1])*
      ease(0.082,0.062,v.rest[1])
    for i in 1..4:
      let x = binding.roots[i][0]*(0.48+0.52*t)
      let d = (v.rest[0]-x)*267
      let bulge = 0.0021*mask/(1+d*d)
      p = p + apply(wrist,Direction[Local](vec3(0,0,-bulge))).rawVec3
    discard cage.addVertex(p,[v.rest[0],v.rest[1]],vec3(crease,v.rest[2],v.nail))
  cage.faces = binding.faces
  cage.toMesh(levels)
