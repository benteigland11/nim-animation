import std/[math,strutils]
import sculpt/cinema
import ../../examples/outskirts/[study,basin]

template rejects(body:untyped) =
  block:
    var failed = false
    try: body
    except ValueError: failed = true
    doAssert failed

let eye = worldPoint(0,0.19,1)
var camera = composeShot(Tick(0),eye,worldPoint(0,0.19,0))
camera.photograph(lens(50,24,2),metres(1))
doAssert abs(camera.light.aperture-0.0125)<1e-6
doAssert abs(tan(camera.art.camera.vfovRad*0.5)-0.228)<1e-6
doAssert abs(pullFocus(metres(1),metres(3),0.5).toFloat32-1.5)<1e-5
doAssert pullFocus(metres(1),metres(720),1) == metres(720)
static: doAssert not compiles(camera.photograph(lens(50,24,2),degrees(35)))
rejects: discard lens(50,24,0)
rejects: camera.photograph(lens(50,24,2),metres(0.04))
rejects: discard pullFocus(metres(1),metres(2),1.1)
rejects: discard pullFocus(metres(1),metres(0),0.1)
let white = vec3(1,1,1)
var filtered = white
glazing(eye,worldDirection(0,0,-1),metres(0.5),Tick(0),filtered)
doAssert filtered == white
glazing(eye,worldDirection(0,0,-1),metres(2),Tick(0),filtered)
doAssert filtered != white
echo "PASS focus, gate, pupil, units, window depth"

block portrait:
  const limits=focusBand(metres(0.12),0.4,1.2)
  const glass=lens(75,18,8)
  let opening=metres(1.34)
  let near=metres(1.19)
  var shot=camera
  shot.photograph(glass,opening)
  let fov=shot.art.camera.vfovRad
  let pupil=shot.light.aperture
  shot.holdFocus(glass,opening,opening,near,960)
  let working=shot.light.aperture
  doAssert working<pupil and shot.light.stratifyLens and shot.light.samplePupilOnce
  # Independently project rays from the two ends of the pupil onto each
  # plane. Check a forward push, a small nod, an overrun and a reverse seek.
  for d in [1.34'f32,1.335,1.26,1.19,1.13,1.39,1.34]:
    shot.holdFocus(glass,metres(d),opening,near,960,limits)
    doAssert shot.art.camera.vfovRad==fov
    if d>=near.toFloat32:doAssert shot.light.aperture==working
    else:doAssert shot.light.aperture<working
    for (z,budget) in [(d,0.4'f32),(d+0.12'f32,1.2'f32)]:
      let lateral=shot.light.aperture*(1-z/shot.light.focus)
      let blur=abs(lateral)*960/(z*tan(fov/2))
      doAssert blur<=budget+0.0001
      if d<=near.toFloat32:doAssert abs(blur-budget)<0.0001
  shot.holdFocus(glass,opening,opening,near,1920)
  doAssert abs(shot.light.aperture*2-working)<1e-7
  let stopped=lens(75,18,64)
  shot.holdFocus(stopped,opening,opening,near,960)
  doAssert abs(shot.light.aperture-0.075/128)<1e-7
  rejects:discard focusBand(metres(-0.12),0.4,1.2)
  rejects:discard focusBand(metres(0.12),NaN,1.2)
  rejects:shot.holdFocus(glass,opening,opening,near,960,FocusBand())
  rejects:shot.holdFocus(glass,opening,opening,metres(1.42),960)
  rejects:shot.holdFocus(glass,opening,opening,near,0)
  rejects:shot.holdFocus(glass,metres(0.075),opening,near,960)
  static:doAssert not compiles(shot.holdFocus(glass,opening,opening,1.2,960))
  echo "PASS portrait blur bounds, steady gate and pupil, closest approach and return"

proc inventory(shot:Exposure,cleared:bool): Mesh =
  var cups, drinks, nibs, papers, handles:int
  for p in shot.art.pieces:
    let name = string(p.id)
    if name == "/stoneware/cup":
      inc cups
      result = p.mesh
      var bottom = Inf.float32
      for v in p.mesh.vertices:
        bottom = min(bottom,apply(p.toWorld,v).y)
      doAssert abs(bottom) < 0.00025
      let foot = apply(p.toWorld,localPoint(0,0,0)).y
      let lip = apply(p.toWorld,localPoint(0,0.0964,0)).y
      doAssert (foot > lip) == cleared
    if name == "/stoneware/loop": inc handles
    if name == "/stoneware/drink": inc drinks
    if name == "/pen/nib": inc nibs
    if name.startsWith("/study/draft"): inc papers
  doAssert cups == 1 and handles == 1
  doAssert (drinks,nibs,papers) == (if cleared: (0,0,0) else: (1,1,12))

# Exercise the repeatable office set directly. The window example is now a portrait.
proc desk(t:Tick,cleared:bool):Exposure =
  result=composeShot(t,worldPoint(0.044,0.231,0.961),worldPoint(-0.072,0.047,0.408))
  result.photograph(lens(49,15,4.1),metres(0.55))
  result.art.study(cleared)
proc officeShot(t:Tick):Exposure=desk(t,false)
doAssert officeShot(Tick(0)).inventory(false) == desk(Tick(238000),true).inventory(true)
echo "PASS shared cup, placement, orientation and cleared desk"

let single = expose(officeShot,121,take(192,1,1,height=80),true)
let spiral = expose(officeShot,121,take(192,4,1,height=80),true)
let parallel = expose(officeShot,121,take(192,4,5,height=80),true)
doAssert spiral.image.rgba == parallel.image.rgba
doAssert single.image.rgba != spiral.image.rgba
doAssert single.image.depthM == spiral.image.depthM
doAssert single.image.labels == spiral.image.labels
echo "PASS lens sampling preserves depth and IDs, repeatable across worker counts"

block calibration:
  # A 6 mm luminous square at 1 m covers the central pixel at focus.
  # At 5 m focus the pupil projects a 20 mm circle onto the square's plane.
  var test = composeShot(Tick(0),worldPoint(0,0,1),worldPoint(0,0,0))
  test.light = meshLights(0)
  let square = patch(1,1,proc(u,v:float32):Point[Local] =
    localPoint((u-0.5)*0.006,(v-0.5)*0.006,0))
  assembly test.art,root():
    part "square",square,enamel(vec3(0,0,0),glow=white)
  test.photograph(lens(50,24,2),metres(1))
  let sharp = render(test.art,101,101,test.light,64,3,true)
  test.photograph(lens(50,24,2),metres(5))
  let soft = render(test.art,101,101,test.light,64,3,true)
  const centre = 50*101+50
  doAssert sharp.rgba[centre][0] > 0.99
  doAssert soft.rgba[centre][0] < 0.24
  doAssert sharp.rgba[centre+2][0] == 0 and soft.rgba[centre+2][0] > 0
  let pin = render(test.art,101,101,test.light,1,1,true)
  test.photograph(lens(50,24,2),metres(5),samplePupilOnce=true)
  let once = render(test.art,101,101,test.light,1,1,true)
  let threaded = render(test.art,101,101,test.light,1,4,true)
  doAssert pin.labels != once.labels
  doAssert once.labels == threaded.labels and once.rgba == threaded.rgba
  doAssert render(test.art,101,101,test.light,64,3,true).rgba == soft.rgba
  test.photograph(lens(50,24,2),metres(5))
  doAssert render(test.art,101,101,test.light,1,1,true).rgba == pin.rgba
  echo "PASS focus target, centre radiance ",sharp.rgba[centre][0]," to ",soft.rgba[centre][0]

block subject:
  var shot=composeShot(Tick(0),worldPoint(0,0,1),worldPoint(0,0,0))
  shot.light=meshLights(0)
  shot.photograph(lens(50,24,2),metres(1),samplePupilOnce=true)
  let tile=patch(1,1,proc(u,v:float32):Point[Local]=
    localPoint((u-0.5)*0.001,(v-0.5)*0.001,0))
  shot.art.put(root(),"target",tile,enamel(vec3(0,0,0),glow=white))
  template sample(n,w:int):untyped=render(shot.art,101,101,shot.light,n,w,true)
  let pin=sample(1,1)
  let multi=sample(3,1)
  rejects:shot.refineSubject(worldPoint(0,0,1),metres(0.01))
  rejects:shot.refineSubject(worldPoint(0,0,0),metres(0))
  shot.refineSubject(worldPoint(0,0,0),metres(0.002))
  let close=sample(1,1)
  const centre=50*101+50
  doAssert pin.rgba[centre][0]>0.99 and close.rgba[centre][0]<0.01
  for i in 0..pin.rgba.high:
    if i!=centre:doAssert pin.rgba[i]==close.rgba[i]
  shot.refineSubject(worldPoint(0,0,0),metres(0.002))
  doAssert sample(1,3).rgba==close.rgba and sample(3,2).rgba==multi.rgba
  echo "PASS local subject sampling, overlaps, worker counts and unchanged multi-sample path"
