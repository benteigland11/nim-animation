## No compiler, network or checkout of nim-physics required beyond normal Sculpt.
import std/[json,jsonutils,os,tempfiles,math]
import sculpt/rigid
from ../../physics/protocol import revision,formatVersion
from ../../examples/cafe/chime import machine

const pair=rigidPlan(Tick(200),r):
  r.rigidBox("anchor",vec3(0,0,0),vec3(1,1,1))
  r.rigidBall("bob",vec3(0,1,0),0.1,0.24)
  r.hingeAt("anchor","bob",vec3(0,0,0),vec3(0,0,1))

# The same sum, done while compiling and while running, and off by a digit or not.
func nudged(x:float32):Recipe =
  result=rigidScene(Tick(200))
  result.rigidBox("a",vec3(x,0,0),vec3(1,1,1))
  result.rigidBox("b",vec3(0,x,0),vec3(1,1,1),1)
  result.hingeAt("a","b",vec3(0,0,x),vec3(1,0,0))
const early=nudged(-0.10'f32+0.54'f32*0.5'f32+0.025'f32*0.5'f32).toMicrons
doAssert nudged(0.18250001966953278'f32)!=nudged(0.18250000476837158'f32)
doAssert nudged(0.18250001966953278'f32).toMicrons==early and nudged(0.18250000476837158'f32).toMicrons==early
doAssert early.hinges[0].axis==vec3(1,0,0)

template rejects(body:untyped) =
  block:
    var caught=false
    try:body
    except ValueError:caught=true
    doAssert caught

proc test() =
  let folder=createTempDir("sculpt-rigid-","")
  defer:removeDir(folder)
  let path=folder/"test.json"
  machine.writePlan(path)
  doAssert parseFile(path)["parts"].len==20
  let q=sqrt(0.5)
  let fixed=[0.0,0,0,0,0,0,1]
  var data= %*{"version":formatVersion,"revision":revision,"plan":toJson(pair),
    "rows":[fixed,[0.0,1,0,0,0,0,1],fixed,[1.0,1,0,0,0,-q,-q]],
    "hits":[{"step":1,"first":0,"second":1,"point":[0,1,0],"normal":[0,1,0],
             "impulse":0.03,"speed":0.31}]}
  writeFile(path,$data)
  let take=pair.readRigid(path)
  let mid=take.rigidPose("bob",Tick(100))
  doAssert length(apply(mid,localPoint(1,0,0)).rawVec3-vec3(0.5+q,1+q,0))<1e-5
  doAssert take.rigidPose("bob",Tick(210))==take.rigidPose(1,Tick(200))
  doAssert take.rigidPose(1,Tick(-1)).translationPart==vec3(0,1,0)
  doAssert take.rigidPose(1,Tick(100))==mid
  var n=0
  for h in take.rigidHits:
    inc n
    doAssert int64(h.tick)==200 and h.first=="anchor" and h.second=="bob"
  doAssert n==1
  rejects:discard take.rigidPose("missing",Tick(1))
  rejects:discard rigidScene(Tick(123))
  var altered=pair
  altered.parts[1].mass=1.0
  rejects:discard altered.readRigid(path)
  altered.parts[1].name="anchor"
  rejects:altered.writePlan(folder/"bad.json")
  for key in ["revision","rows","hits","quat"]:
    var bad=data.copy()
    case key
    of "revision":bad["revision"]= %"different"
    of "rows":bad["rows"]=newJArray()
    of "hits":bad["hits"][0]["step"]= %3
    else:bad["rows"][0].elems[6]= %0
    writeFile(path,$bad)
    rejects:discard pair.readRigid(path)

test()
echo "PASS rigid plan, interpolation, seek, impacts and stale take rejection"
