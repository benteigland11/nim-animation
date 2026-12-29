## Check the scene clock, acting priority and actual posed surfaces.
import std/strutils
import sculpt/[subtext,portraitcast,speech]
import ../../examples/outskirts/[principals,tovin]

let actors=[castList[edrinVale],castList[corinDace],castList[avenSolt],tovinRell]
let aim=worldPoint(0.18,0.05,1.2)

block clock:
  for value in [-1'f32,2.01'f32,NaN.float32]:
    var rejected=false
    try:discard faceRhythm(mouth=value)
    except ValueError:rejected=true
    doAssert rejected
  let custom=faceRhythm(seed=77)
  for t in [0'i64,98000,-1,46100,-57713,123456789123]:
    let sample=custom.reflexAt(Tick(t),1)
    discard custom.reflexAt(Tick(t-48112),8)
    doAssert sample==custom.reflexAt(Tick(t),2)
    doAssert faceRhythm(eyes=0,mouth=0).reflexAt(Tick(t),1)==Reflex()
  for i in -150000..150000:
    let a=custom.reflexAt(Tick(i),1)
    let b=custom.reflexAt(Tick(i+1),1)
    doAssert abs(a.yawDeg-b.yawDeg)<0.003 and abs(a.pitchDeg-b.pitchDeg)<0.003
    doAssert abs(a.press-b.press)<0.001
    for j in 0..1:
      doAssert abs(a.lid[j]-b.lid[j])<0.001 and abs(a.pull[j]-b.pull[j])<0.001
  echo "PASS stable overrides, out of order seeks and continuous event boundaries"

block priority:
  let full=Reflex(yawDeg:1,pitchDeg:1,lid:[0.33'f32,0.32],squeeze:[0.07'f32,0.04],
    press:0.6,pull:[0.5'f32,0.32])
  var shut=expression(blink=1)
  let muted=full.responsive(shut)
  doAssert muted.yawDeg==0 and muted.pitchDeg==0 and shut==expression(blink=1)
  doAssert muted.pull==full.pull
  for phone in ["p","b","m","f","v","u:","r","i:","a","E","d"]:
    let pose=speechTrack([(0,phone)],5000).articulate(2000)
    var speaking=pose
    let r=full.responsive(speaking)
    doAssert r.pull==[0'f32,0'f32] and r.press==0
    doAssert speaking[closeR]>0
    for u in partLips..corners:doAssert speaking[u]==pose[u]
  echo "PASS blink, dialogue and lip contact take precedence"

proc surface(art:Sculpture):Mesh =
  for part in art.pieces:
    if part.id.string.endsWith("/face") or part.id.string.endsWith("/skin"):
      return part.mesh
  raise newException(ValueError,"No skin in cast")

proc posed(actor:CastFace,frame:int,still=false):Mesh =
  var art=Sculpture(tick:Tick(frame*2000),stillFaces:still)
  art.addCastHead(root(),actor,expression(),aim)
  art.surface

block principalCast:
  var keys:seq[uint32]
  for actor in actors:
    let key=actor.role.identityKey
    doAssert key notin keys
    keys.add key
    var lid,lip:float32
    var eyeFrame,mouthFrame:int
    for i in 0..<72:
      let r=actor.rhythm.reflexAt(Tick(i*2000),key)
      doAssert abs(r.yawDeg)<2.1 and abs(r.pitchDeg)<1.25
      if r.lid[0]>lid:
        lid=r.lid[0]
        eyeFrame=i
      let w=max(abs(r.pull[0]),abs(r.pull[1]))+r.press
      if w>lip:
        lip=w
        mouthFrame=i
    doAssert lid>0.14 and lid<0.43 and lip>0.2
    let base=actor.posed(0,true)
    let moving=actor.posed(mouthFrame)
    let blink=actor.posed(eyeFrame)
    doAssert base.vertices==actor.posed(eyeFrame,true).vertices
    doAssert moving.triangles==base.triangles and moving.varying==base.varying
    var mouth,eyes:float32
    for i,q in base.varying:
      let y=q[1]-actor.role.eyes[0][1]
      if q[2]>0.06 and abs(y+0.066)<0.011:
        mouth=max(mouth,length(moving.vertices[i].rawVec3-base.vertices[i].rawVec3))
      if q[2]>0.06 and abs(y)<0.012:
        eyes=max(eyes,length(blink.vertices[i].rawVec3-base.vertices[i].rawVec3))
    echo "actor ",key," lids f",eyeFrame," ",eyes*1000," mm, lips f",mouthFrame," ",mouth*1000," mm"
    doAssert mouth>0.00009 and mouth<0.0013 and eyes>0.00025
  echo "PASS four identities, stable topology, eyelid and mouth geometry"

block portraits:
  let actor=castPortrait(adultBasis,FaceShape(),levels=2,hairs=500)
  var moving=Sculpture(tick:Tick(24000))
  var still=Sculpture(tick:Tick(24000),stillFaces:true)
  moving.addCastHead(root(),actor,expression(),aim)
  still.addCastHead(root(),actor,expression(),aim)
  doAssert moving.surface.vertices!=still.surface.vertices
  doAssert still.surface.vertices==actor.perform(expression()).vertices
  var a=Sculpture(tick:Tick(24000))
  var b=Sculpture(tick:Tick(24000),stillFaces:true)
  a.addHumanHead(root(),"pilot",HeadState(),hairStrands=500,subdivLevels=2)
  b.addHumanHead(root(),"pilot",HeadState(),hairStrands=500,subdivLevels=2)
  doAssert a.surface.vertices!=b.surface.vertices
  echo "PASS portrait cast and procedural head defaults"
