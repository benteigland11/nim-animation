import std/[math, tables]
import ../../src/sculpt/implicit
import ../../src/sculpt/studio
import ../../src/author/api as author
import ../../src/planner/api as planner
import ../../src/sampler/api as sampler

template rejects(body: untyped) =
  block:
    var failed = false
    try: body
    except ValueError: failed = true
    doAssert failed

let finish = enamel(vec3(0.23, 0.3, 0.045))
let orb = ball(0.35)
let disk = torus(1, 0.1, 12, 6)
doAssert disk.vertices.len == 72 and disk.triangles.len == 144
disk.validate()
orb.validate()
rejects: discard ball(-1)
rejects: discard torus(1, 2)
rejects: discard sweep(proc(t: float32): Point[Local] = localPoint(0, 0, 0), 1)
rejects: discard patch(0, 1, proc(u, v: float32): Point[Local] = localPoint(u, v, 0))
rejects: discard patch(3, 2, proc(u, v: float32): Point[Local] = localPoint(0, 0, 0))
rejects: discard loft(@[@[localPoint(0, 0, 0)], @[localPoint(1, 1, 1), localPoint(0, 0, 0)]])
rejects: discard enamel(vec3(1, 2, 3), metal = 4)
rejects: discard phase(Tick(1), Tick(0))
doAssert phase(Tick(-1), Tick(4)) == 0.75
let spine = sweep(proc(t: float32): Point[Local] = localPoint(sin(t), t, t*t),
                  proc(t: float32): float32 = 0.1'f32*(1-t*0.4'f32))
spine.validate()
let before = spine.vertices[0]
let curled = spine.twist(radians(2)).taper(metres(0), metres(1), 1, 0.5).bend(radians(0.25))
curled.validate()
doAssert spine.vertices[0] == before and curled.vertices[^1] != spine.vertices[^1]
let square = @[[0'f32, 0'f32], [1'f32, 0'f32], [1'f32, 1'f32], [0'f32, 1'f32]]
let prism = extrude(square, metres(3), 2)
doAssert prism.triangles.len == 20
rejects: discard extrude(@[square[0], square[2], square[1]], metres(1))
echo "PASS parametric forms, transport, deformation, extrusion and invalid inputs"

proc testImplicit() =
  let sphere = volume(field("breathing", x*x+y*y+z*z-(1.0'f32+t)*(1.0'f32+t)))
  let low = localPoint(-2, -2, -2)
  let high = localPoint(2, 2, 2)
  let m = contour(sphere, low, high, 31, seconds(0.2))
  var edges = initCountTable[(int32, int32)]()
  for i, v in m.vertices:
    doAssert abs(length(v.rawVec3)-1.2) < 0.014
    doAssert dot(v.rawVec3, m.normals[i].rawVec3) > 1.17
  for face in m.triangles:
    let a = m.vertices[face[0]]
    let normal = cross(m.vertices[face[1]]-a, m.vertices[face[2]]-a)
    doAssert dot(normal.rawVec3, a.rawVec3) > 0
    for k in 0..2:
      let u = face[k]
      let v = face[(k+1) mod 3]
      edges.inc((min(u, v), max(u, v)))
  for v in edges.values: doAssert v == 2
  let b = sphere.placed(moveBy(0.6, 0, 0)*stretch(0.65, 0.6, 0.8))
  for op in Combine:
    let c = combine(sphere, b, op, 0.36)
    contour(c, low, high, 27, seconds(0)).validate()
  rejects: discard contour(sphere, localPoint(0, 0, 0), high, 10, seconds(0))
  rejects: discard combine(sphere, b, blendOp, 0)
  echo "PASS differentiated surface nets, closed sphere, outward winding, CSG and smooth blend"
testImplicit()

static:
  doAssert not compiles(block:
    var bad: Sculpture
    assembly bad, root():
      part "duplicate", orb, finish
      part "duplicate", orb, finish)
  doAssert not compiles(block:
    var bad: Sculpture
    assembly bad, root():
      part "invalid", orb, finish, translation[World, World](1, 0, 0))

let plan = planner.resolve(author.buildShot().value)
let snap = sampler.sample(plan.value, Tick(114*1600)).value
var model = Sculpture(tick: snap.tick, camera: snap.camera)
let hook = mount(snap, "head")
assembly model, hook:
  group "pivot", moveBy(0, 0, 0):
    radial "leaf", 4, i:
      part "enamel", orb, finish, moveBy(0.6, 0, 0)
    part "rim", disk, finish
doAssert model.pieces.len == 5 and model.pieces[0].source.line > 0
doAssert model.pieces[0].mesh == model.pieces[2].mesh
doAssert string(model.pieces[0].id) == "head/pivot/leaf[0]/enamel"
doAssert approxEq(translationPart(model.pieces[0].toWorld), vec3(0.6, 1.7, 0))
rejects: discard mount(snap, "missing")
rejects: model.put(hook, "broken", orb, finish, stretch(0, 1, 1))
rejects:
  assembly model, hook:
    radial "zero", 0, i:
      part "nothing", orb, finish
echo "PASS scene mount on transfer at frame 114, macro hygiene, shared mesh and pose validation"

let first = render(model, 160, 90, atelier(), 2, 1)
let second = render(model, 160, 90, atelier(), 2, 4)
doAssert first == second
var visible = 0
for i, label in first.labels:
  doAssert isFinite(first.rgba[i])
  if label != 0:
    doAssert first.depthM[i] > 0 and label.int <= model.pieces.len
    inc visible
doAssert visible > 40 and visible < first.labels.len
rejects: discard render(model, 0, 10, atelier())
echo "PASS deterministic ray rendering and depth, ", visible, " foreground pixels"

block persistentSet:
  let furniture=staticSet(room):
    room.put(root(),"seat",orb,finish,moveBy(0,1,0))
    room.put(root(),"rail",disk,finish)
  var a=Sculpture(tick:Tick(37))
  var b=Sculpture(tick:Tick(11))
  a.placeSet(furniture)
  b.placeSet(furniture)
  doAssert a.tick.int64==37 and a.pieces.len==2
  doAssert a.pieces[0].mesh==b.pieces[0].mesh and a.pieces[1].mesh==disk
  a.pieces[0].finish.metal=1
  doAssert b.pieces[0].finish==finish
  rejects:a.placeSet(furniture)
  var conflict:Sculpture
  conflict.put(root(),"rail",orb,finish)
  rejects:conflict.placeSet(furniture)
  doAssert conflict.pieces.len==1
  conflict.put(root(),"seat",orb,finish)
  echo "PASS static set shares meshes and preserves per-frame names, materials and tick"

# Do not expose stale user-generated indices to Embree after an edit.
orb.triangles[0][0] = -1
rejects: discard render(model, 32, 18, atelier())
