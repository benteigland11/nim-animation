## Test the entire capture path independently of any particular character or set.
import std/[os, tempfiles]
import sculpt/director
when defined(checkOidn):
  import sculpt/denoise

template rejects(body: untyped) =
  block:
    var caught = false
    try: body
    except ValueError: caught = true
    doAssert caught

const cfg = take(5, 2, 2, slices=3, height=3)
let ink = vec3(0.25,0.5,1)
let paper = vec3(4,2,1)
proc chart(t: Tick): Exposure =
  result = composeShot(t, worldPoint(0,0,2), worldPoint(0,0,0))
  result.light = meshLights(0)
  var cells = newSeq[Vec3](15)
  for i in 0..cells.high: cells[i] = if i mod 2 == 0: ink else: paper
  result.light.backplate = cameraPlate(5,3,move(cells))
  result.light.bloom = 0.12
  result.light.grain = 0.02

block resolution:
  var calls = 0
  let inspect: LinearFinish = proc(image:var Image, g:Guides) =
    inc calls
    doAssert image.width == 10 and image.height == 6
    doAssert g.normal.len == 60 and g.albedo.len == 60
    # Bright highlight in one quarter of the first output pixel.
    image.rgba[0] = vec4(8,1,2,1)
    for j in [1,10,11]: image.rgba[j] = vec4(0,0,0,1)
  let plan = cfg.supersampled(inspect).checkedTake
  let path = createTempDir("sensor-", "-test")
  try:
    let stem = path / "shot"
    let shot = expose(chart, 1, plan, linearPath=stem & ".lin")
    doAssert calls == 1 and int64(shot.tick) == 2000
    doAssert shot.image.width == 5 and shot.image.height == 3
    doAssert shot.image.labels.len == 15 and shot.image.depthM.len == 15
    var hdr = readLinear(stem & ".lin")
    doAssert hdr.width == 5 and hdr.height == 3
    doAssert hdr.rgba[0] == vec4(2,0.25,0.5,1)
    for i in 1..<15:
      let v = if i mod 2 == 0: ink else: paper
      doAssert hdr.rgba[i] == vec4(v[0],v[1],v[2],1)
    hdr.develop(0.12,grain=0.02,grainSeed=7919)
    doAssert hdr.rgba == shot.image.rgba
    shot.writeFrame(stem,passes=true)
  finally: removeDir(path)
  rejects: discard take(2049,height=2048).supersampled(inspect)
  rejects: discard take(8193,height=1).supersampled(inspect)
  rejects: discard cfg.supersampled(nil)
  echo "PASS one filter per shutter, linear highlight energy, output plates, cache, grain and passes"

block picking:
  proc sensor(t:Tick):Exposure =
    result = chart(t)
    result.light.backplate = cameraPlate(10,6,newSeq[Vec3](60))
  let stamp: LinearFinish = proc(image:var Image, guides:Guides) =
    for i in [0,1,10,11]:
      image.labels[i] = if i == 0: 1 else: 2
      image.depthM[i] = if i == 0: 1 else: 4
  let image = expose(sensor, 0, cfg.supersampled(stamp), true).image
  doAssert image.labels[0] == 2 and image.depthM[0] == 4
  doAssert image.labels[1] == 0 and image.depthM[1] == 0
  echo "PASS capture-size plate and coverage-selected depth and ID"

when defined(checkOidn):
  block denoised:
    const plan = take(33, 2, 2, height=25).cinematic
    proc testShot(t:Tick):Exposure =
      result = composeShot(t,worldPoint(0,0,2),worldPoint(0,0,0))
      result.light = meshLights(0)
      result.light.horizon = paper
      result.light.zenith = ink
      result.art.put(root(),"orb",ball(0.34),enamel(ink,glow=ink))
    let full = expose(testShot,0,take(66,2,2,height=50),true,denoise.denoise).image
    let small = expose(testShot,0,plan,true).image
    let again = expose(testShot,0,plan.cinematic,true).image
    doAssert small == again and small.width == 33 and small.height == 25
    doAssert small.labels[412] == 1 and small.depthM[412] > 0
    for i,c in small.rgba:
      let start = (i div 33)*132 + (i mod 33)*2
      for k in 0..3:
        var sum = 0.0
        for j in [0,1,66,67]: sum += full.rgba[start+j][k].float64
        doAssert abs(c[k].float64-sum/4) < 1e-6
    echo "PASS cinematic matches an independent full-size OIDN render and linear reduction"

block nativeResolution:
  var hits=0
  let check:LinearFinish=proc(img:var Image,g:Guides) =
    doAssert (img.width,img.height)==(5'i32,3'i32)
    doAssert g.albedo.len==15 and g.normal.len==15
    inc hits
  let double:LinearFinish=proc(img:var Image,g:Guides) =
    doAssert (img.width,img.height)==(10'i32,6'i32)
    inc hits
  let native=cfg.supersampled(double).nativeFiltered(check)
  discard expose(chart,1,native)
  discard expose(chart,1,native.supersampled(double))
  doAssert hits==2
  rejects:discard cfg.nativeFiltered(nil)
  echo "PASS native guided filter and replacement in both directions"
