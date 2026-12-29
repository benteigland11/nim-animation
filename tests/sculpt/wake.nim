import std/[math, sets]
import ../../src/sculpt/[effects, breakup]

template rejects(body: untyped) =
  block:
    var thrown = false
    try: body
    except ValueError: thrown = true
    doAssert thrown

const origin = worldPoint(-8,0,-6)
proc pond(): Basin =
  basin(Sea(),origin,129,97,metres(0.125),metres(0.81))

func crossing(t: Tick): Course =
  course(-5+int64(t).float32/12000,0)

func clear(t: Tick): Course =
  course(crossing(t).x,4.3)

func still(t: Tick): Course =
  course(0,0)

proc boat(bay:Basin, pilot:Pilot): Hull =
  bay.displace(pilot,metres(2.6),metres(0.94),metres(0.31))

proc cover(bay:Basin, driver:Hull): Breakup =
  bay.breakIce(driver,worldPoint(0,0,0),metres(3.7),metres(4.2),metres(0.11),8,10,seconds(3))

block:
  let quiet = pond()
  discard quiet.boat(still)
  doAssert quiet.at(Tick(65000)).disturbance(0,0) == WaterSample()
  rejects: discard quiet.boat(crossing)
  rejects: quiet.impact(Tick(70000),worldPoint(0,0,0),metres(1),metres(0.1))
  rejects: discard basin(Sea(),origin,21,21,metres(0.001),metres(9))
  rejects: discard basin(Sea(),origin,21,21,metres(1),metres(1),preroll=seconds(-1))
  static: doAssert not compiles(basin(Sea(),localPoint(0,0,0),3,3,metres(1),metres(1)))
  let wave = pond()
  wave.impact(Tick(1000),worldPoint(0,0,0),metres(1),metres(0.8))
  doAssert wave.at(Tick(1000)).disturbance(0,0) == WaterSample()
  let mid = wave.at(Tick(1250)).disturbance(0,0)
  let after = wave.at(Tick(1500)).disturbance(0,0)
  doAssert after.height < 0 and mid.foam > 0 and mid.height == after.height*0.5'f32
  echo "PASS static hull, event interval, substep interpolation and invalid inputs"

block:
  let bay = pond()
  discard bay.boat(crossing)
  let past = bay.at(Tick(96000))
  let here = past.disturbance(0,0)
  doAssert crossing(Tick(96000)).x == 3 and here.foam > 0.05
  let observer = past.afloat(0,0,metres(0.5),metres(0.5))
  doAssert abs(translationPart(observer)[1]) > 0.00001
  discard bay.at(Tick(154579))
  discard bay.at(Tick(398))
  doAssert past.disturbance(0,0) == here
  doAssert bay.at(Tick(96000)).disturbance(0,0) == here
  let fresh = pond()
  discard fresh.boat(crossing)
  let requested = fresh.at(Tick(96221))
  let replay = bay.at(Tick(96221))
  for x in -10..10:
    for z in -10..10:
      let a = x.float32*0.4'f32
      let b = z.float32*0.4'f32
      doAssert requested.disturbance(a,b) == replay.disturbance(a,b)
  let mesh = past.waterMesh(metres(3),metres(-3),metres(7),metres(8),21,18)
  mesh.validate()
  for i,v in mesh.vertices:
    let q = past.disturbance(v.x,v.z)
    doAssert mesh.varying[i] == vec3(q.foam,q.vx,q.vz)
    doAssert v.y == past.heightAt(v.x,v.z)
  echo "PASS wake survives passage, foam ",here.foam,", observer heave ",translationPart(observer)[1],
       " m, 441 exact replay samples, mesh consistency"

block:
  var total = 0'f32
  for piece in fracture(worldPoint(1,0,4),metres(6),metres(5),metres(0.2),9,6,seam=0):
    piece.mesh.validate()
    total += piece.area
  doAssert abs(total-30) < 0.0001
  let original = pond()
  let diversion = pond()
  let field = original.cover(original.boat(crossing))
  let missed = diversion.cover(diversion.boat(clear))
  var ids = initHashSet[int]()
  for hit in field.strikes:
    doAssert not ids.containsOrIncl(hit.piece)
    doAssert hit.at.int64 > 0
    doAssert field.fragment(hit.piece,hit.at).free
  for hit in missed.strikes: doAssert false
  doAssert ids.len > 0
  var separated = 0
  for i in 0..<field.fragments:
    let initial = field.fragment(i,Tick(0))
    doAssert initial == missed.fragment(i,Tick(0))
    doAssert initial == missed.fragment(i,Tick(144000))
    let final = field.fragment(i,Tick(144000))
    if final.free: inc separated
    doAssert final == field.fragment(i,Tick(200000))
  doAssert separated >= ids.len
  proc shot(t: Tick): Exposure =
    let w = original.at(t)
    result = composeShot(t,worldPoint(0,6,2),worldPoint(0,0,0))
    result.art.floatSheet("ice",field,w,enamel(vec3(0.1,0.6,0.8)))
    result.art.spray("drops",field,w)
    result.art.splinters("chips",field,w,enamel(vec3(1,1,1)))
  let frame = shot.expose(31,take(96,2,1,2))
  discard shot.expose(61,take(96,1,2))
  let same = shot.expose(31,take(96,2,4,2))
  doAssert frame.image.rgba == same.image.rgba and frame.image.depthM == same.image.depthM
  doAssert frame.names.len == same.names.len and frame.image.labels == same.image.labels
  for i,id in frame.names: doAssert string(id) == string(same.names[i])
  echo "PASS area ",total," m2, contacts ",ids.len," vs zero, released ",separated,
       ", identical shuffled two-slice frame across 1 and 4 workers"

block:
  func paint(p: ShadingPoint, surface: var SurfaceResponse) {.raises:[].} =
    surface.emission = p.varying
  var s = composeShot(Tick(0),worldPoint(0,0,3),worldPoint(0,0,0))
  s.light = meshLights(0)
  let quad = patch(1,1,proc(u,v:float32):Point[Local] = localPoint(2*u-1,2*v-1,0))
  for uv in quad.uv: quad.varying.add vec3(uv[0],uv[1],2)
  assembly s.art,root():
    part "quad",quad,enamel(vec3(0,0,0)).coated(shader=paint)
  let image = render(s.art,1,1,s.light,1,1,true)
  doAssert approxEq(image.rgba[0],vec4(0.5,0.5,2,1))
  quad.varying.setLen(3)
  rejects: quad.validate()
  echo "PASS shader data interpolated per hit and malformed attributes rejected"
