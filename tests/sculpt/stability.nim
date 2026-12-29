## Temporal stability, independent of actor names, shader choices and OIDN.
import std/[math,os,tempfiles]
import sculpt/effects

template rejects(body:untyped) =
  block:
    var caught = false
    try: body
    except ValueError: caught = true
    doAssert caught

proc stage(x=0'f32, distance=2'f32, name="surface", reorder=false): Sculpture =
  result = composeShot(Tick(0),worldPoint(0,0,distance),worldPoint(0,0,0),degrees(90)).art
  let card = patch(1,1,proc(u,v:float32):Point[Local] = localPoint(u*12-6,v*12-6,0))
  let dye = enamel(vec3(0.2,0.3,0.4))
  if reorder: result.put(root(),"extra",card,dye,moveBy(0,0,-5))
  result.put(root(),name,card,dye,moveBy(x,0,0))

proc chart(centre=0.4'f32, label=1'u32, z=2'f32):Image =
  result.width = 5
  result.height = 3
  for i in 0..<15:
    let v = centre + (i mod 5-2).float32*0.1'f32
    result.rgba.add vec4(v,v,v,0.75)
    result.labels.add label
    result.depthM.add z

proc guide(normal=0.65'f32, albedo=0.12'f32):Guides =
  for i in 0..<15:
    result.normal.add vec3(0,0,normal)
    result.albedo.add vec3(albedo,albedo,albedo)

let start = captureSceneState(stage(),5,3)
let shifted = stage(x=2'f32/3,reorder=true)
let finish = captureSceneState(shifted,5,3)
let g = guide()

block reprojection:
  let motion = computeMotionVectors(shifted,chart(label=2),start)
  doAssert abs(motion[7][0]-0.5) < 1e-5 and abs(motion[7][1]) < 1e-5
  let history = stabilizer()
  var first = chart()
  var current = chart(label=2)
  let before = current
  history.stabilize(0,start,first,g)
  doAssert first == chart()
  history.stabilize(1,finish,current,g)
  # The previous sample is halfway between 0.3 and 0.4. Either nearest
  # neighbour would miss this interval. The label changed from 1 to 2.
  doAssert current.rgba[7][0] in 0.37'f32..0.38'f32
  doAssert current.rgba[7][3] == 0.75 and current.depthM == before.depthM
  doAssert current.labels == before.labels
  echo "PASS fractional motion, short fibre normals, label reorder and unchanged passes"

block visibility:
  proc centre(previous:Image, prevState=start, currentState=start, guideNow=g):float32 =
    var a = previous
    var b = chart()
    let h = stabilizer()
    h.stabilize(0,prevState,a,g)
    h.stabilize(1,currentState,b,guideNow)
    b.rgba[7][0]
  let raw = chart().rgba[7][0]
  doAssert centre(chart(0.35)) < raw
  doAssert centre(chart(0.35,z=3),captureSceneState(stage(distance=3),5,3)) < raw
  doAssert centre(chart(0.35,z=3)) == raw
  doAssert centre(chart(0.35,label=0)) == raw
  doAssert centre(chart(0.35),currentState=captureSceneState(stage(name="other"),5,3)) == raw
  doAssert centre(chart(0.35),guideNow=guide(-1)) == raw
  doAssert centre(chart(0.35),guideNow=guide(albedo=0.9)) == raw
  doAssert centre(chart(6)) == raw
  echo "PASS predicted dolly depth, reveal, renamed piece, normal, pigment and glint rejection"

block continuity:
  rejects: discard stabilizer(0)
  rejects: discard stabilizer(varianceGamma=NaN)
  let h = stabilizer()
  var a = chart(0.36)
  h.stabilize(0,start,a,g)
  for f in [2,2,1]:
    var b = chart()
    h.stabilize(f,start,b,g)
    doAssert b == chart()
  var b = chart(0.36)
  h.reset()
  h.stabilize(2,start,b,g)
  doAssert b == chart(0.36)
  b.labels.setLen(2)
  rejects: h.stabilize(3,start,b,g)
  echo "PASS gaps, repeat, reverse, explicit reset and validation"

block strand:
  # A one-pixel vertical strand under alternating sampling noise. Accumulation
  # should reduce error without erasing the known signal or inventing a halo.
  let h = stabilizer()
  var before, after: float32
  for f in 0..<12:
    let noise = if f mod 2 == 0: 0.025'f32 else: -0.025'f32
    var image = chart()
    for i,p in image.rgba.mpairs:
      let value = (if i mod 5 == 2: 0.5'f32 else: 0.25'f32) + noise
      p = vec4(value,value,value,1)
    if f > 0: before += abs(image.rgba[7][0]-0.5'f32)
    h.stabilize(f,start,image,g)
    if f > 0:
      after += abs(image.rgba[7][0]-0.5'f32)
      doAssert image.rgba[7][0]-image.rgba[6][0] > 0.22
      for p in image.rgba: doAssert p[0] in 0.2249'f32..0.5251'f32
  doAssert after < before*0.5
  # Background plates have no tracked surface and cannot borrow old colour.
  var sky = chart(label=0)
  h.stabilize(12,start,sky,g)
  var changed = chart(0.35,label=0)
  h.stabilize(13,start,changed,g)
  doAssert changed == chart(0.35,label=0)
  echo "PASS one-pixel strand contrast, noise reduction and untracked plates"

block sequence:
  var builds, finishes: int
  proc shot(t:Tick):Exposure =
    inc builds
    result.art = stage()
    result.art.tick = t
    result.light = meshLights(0)
  score cues:
    again = seconds(0.125)
  let movie = edit(shot,cues.again.cut(shot))
  var level = 0.35'f32
  let stamp: LinearFinish = proc(img:var Image, guides:Guides) =
    inc finishes
    doAssert img.width == 10 and img.height == 6
    for i in 0..<img.rgba.len:
      let v = level+(i mod 10 div 2-2).float32*0.1'f32
      img.rgba[i] = vec4(v,v,v,1)
  let cfg = take(5,2,2,3,height=3).supersampled(stamp)
  let h = stabilizer()
  let a = movie.expose(1,cfg,true,history=h)
  level = 0.4
  let dir = createTempDir("stability-", "-check")
  try:
    let path = dir / "frame.lin"
    let b = movie.expose(2,cfg,true,linearPath=path,history=h)
    let c = movie.expose(3,cfg,true,history=h)
    doAssert builds == 9 and finishes == 3
    doAssert a.image.rgba[7][0] < b.image.rgba[7][0] and b.image.rgba[7][0] < level
    doAssert b.image.rgba == readLinear(path).rgba
    doAssert c.image.rgba[7][0] == level and c.cameraCue == "again"
    doAssert c.image == movie.expose(3,cfg,true).image
  finally: removeDir(dir)
  echo "PASS one update per shutter, no scene rebuild, cache and automatic edit boundaries"
