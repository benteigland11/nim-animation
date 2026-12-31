## Indexed geometry for the animation compiler. Y up. Local distances in metres.
import std/math
import ../../contracts/v1
import ../math/api as spatial
from ../../cg/modeling_strain_displacement_nim/src/strain_displacement_lib import StrainMetric, directionalStrain, interpolateMetric
export v1, spatial, StrainMetric, directionalStrain, interpolateMetric

type
  Mesh* = ref object
    wrapU*, wrapV*: bool
    vertices*: seq[Point[Local]]
    normals*: seq[Normal[Local]]
    uv*: seq[array[2, float32]]
    varying*: seq[Vec3]  ## Optional per-vertex shader data, interpolated without wrapping.
    strain*: seq[Vec3]  ## Optional triangle vertex compression, stretch and mean length ratio.
    metrics*:seq[StrainMetric]  ## Optional directional strain in rest coordinates.
    triangles*: seq[array[3, int32]]
    curveVertices*: seq[Vec4]   ## Optional Embree native round-linear curve points (x, y, z, radius).
    curveMotion*: seq[Slice[int]]  ## Inclusive spans from the last pinned vertex to the free tip.
    curveSegments*: seq[int32]  ## Start vertex index of each linear curve segment (v, v+1).
    vouched:pointer  # This very mesh, once `keep` has checked it. A copy of it is not vouched for.
    sheet:uint64  # The unbroken surface it is part of, see `sheetOf`. A copy is not.
  Curve* = proc(t: float32): Point[Local] {.closure.}
  Surface* = proc(u, v: float32): Point[Local] {.closure.}
  Warp* = proc(p: Point[Local], u, v: float32): Point[Local] {.closure.}
  Section* = proc(across, along: float32): array[2, float32] {.closure.}
  Profile* = tuple[radius, height: float32]
  Pose* = Affine[Local, Local]

const Turn* = float32(2*PI)

func moveBy*(x, y, z: float32): Pose = translation[Local, Local](x, y, z)
func stretch*(x, y, z: float32): Pose = scaling[Local, Local](x, y, z)
func pitch*(a: Radians): Pose = rotationX[Local, Local](a)
func yaw*(a: Radians): Pose = rotationY[Local, Local](a)
func roll*(a: Radians): Pose = rotationZ[Local, Local](a)
func `*`*(a, b: Pose): Pose = compose(a, b)

func `==`*(a, b: Tick): bool {.inline.} = int64(a) == int64(b)
func `<`*(a, b: Tick): bool {.inline.} = int64(a) < int64(b)
func `<=`*(a, b: Tick): bool {.inline.} = int64(a) <= int64(b)
func `+`*(a, b: Tick): Tick {.inline.} = Tick(int64(a) + int64(b))
func `-`*(a, b: Tick): Tick {.inline.} = Tick(int64(a) - int64(b))
func `-`*(a: Tick): Tick {.inline.} = Tick(-int64(a))

func unit*(v: Vec3): Vec3 {.inline.} =
  let n = length(v)
  if n <= 1e-12 or not isFinite(n):
    raise newException(ValueError, "Undefined direction in surface or sweep")
  v * (1'f32/n)

func safeUnit*(v: Vec3, fallback = vec3(0, 1, 0)): Vec3 {.inline, noSideEffect, gcsafe, raises: [].} =
  ## Non-raising unit vector helper safe inside `{.nimcall, gcsafe, raises: [].}` callbacks
  ## such as `Environment` and `VolumeDensityFn`. Returns `fallback` for zero or non-finite input.
  let n = length(v)
  if n <= 1e-12'f32 or not isFinite(n):
    return fallback
  v * (1'f32 / n)

func safeDirection*(v: Vec3, fallback = worldDirection(0, 1, 0)): Direction[World] {.inline, noSideEffect, gcsafe, raises: [].} =
  ## Non-raising `Direction[World]` normalizer safe inside `{.nimcall, gcsafe, raises: [].}` callbacks.
  Direction[World](safeUnit(v, fallback.rawVec3))

proc checkGrid(n, m: int) =
  if n < 1 or m < 1 or n > 65536 or m > 65536 or (n+1)*(m+1) > 2000000:
    raise newException(ValueError, "Grid must have 1..65536 steps per axis and at most 2M vertices")

proc validate*(mesh: Mesh) =
  if mesh == nil:
    raise newException(ValueError, "Incomplete mesh or inconsistent attribute counts")
  let hasTris = mesh.triangles.len > 0
  let hasCurves = mesh.curveSegments.len > 0
  if not hasTris and not hasCurves:
    raise newException(ValueError, "Incomplete mesh or inconsistent attribute counts")
  if mesh.metrics.len>0:
    if not hasTris or mesh.metrics.len!=mesh.vertices.len:
      raise newException(ValueError,"Expected one strain metric per surface vertex")
    for m in mesh.metrics:
      if not isFinite(m.diagonal) or not isFinite(m.mixed):
        raise newException(ValueError,"Invalid strain metric")
  if mesh.strain.len>0:
    if not hasTris or mesh.strain.len!=mesh.vertices.len:
      raise newException(ValueError,"Strain requires one sample per surface vertex")
    for s in mesh.strain:
      if not isFinite(s) or s[0]<0 or s[0]>1 or s[1]<0 or s[1]>1 or s[2]<0:
        raise newException(ValueError,"Invalid strain field")
  if hasTris:
    if mesh.vertices.len < 3 or mesh.uv.len != mesh.vertices.len or mesh.normals.len != mesh.vertices.len:
      raise newException(ValueError, "Incomplete mesh or inconsistent attribute counts")
    if mesh.varying.len != 0 and mesh.varying.len != mesh.vertices.len:
      raise newException(ValueError, "Inconsistent shader data")
    for data in mesh.varying:
      if not isFinite(data): raise newException(ValueError, "Invalid shader data")
    for i, p in mesh.vertices:
      if not isFinite(p) or not isFinite(mesh.normals[i]) or
          abs(length(mesh.normals[i])-1) > 1e-4 or
          not isFinite(mesh.uv[i][0]) or not isFinite(mesh.uv[i][1]):
        raise newException(ValueError, "Invalid attributes at vertex " & $i)
    for i, t in mesh.triangles:
      for j in t:
        if j < 0 or j.int >= mesh.vertices.len:
          raise newException(ValueError, "Vertex out of range at triangle " & $i)
      let a = mesh.vertices[t[0]]
      if length64(cross(mesh.vertices[t[1]]-a, mesh.vertices[t[2]]-a)) < 1e-15:
        raise newException(ValueError, "Degenerate triangle " & $i)
  if hasCurves:
    let nc = mesh.curveVertices.len
    if nc < 2 or mesh.uv.len != nc:
      raise newException(ValueError, "Incomplete curve mesh or inconsistent UV counts")
    if mesh.varying.len != 0 and mesh.varying.len != nc:
      raise newException(ValueError, "Inconsistent curve shader data")
    var previous= -1
    for span in mesh.curveMotion:
      if span.a<=previous or span.a>=span.b or span.b>=nc:
        raise newException(ValueError,"Overlapping or invalid free curve span")
      previous=span.b
    for i, cv in mesh.curveVertices:
      if not isFinite(cv) or cv[3] <= 0'f32 or not isFinite(mesh.uv[i][0]) or not isFinite(mesh.uv[i][1]):
        raise newException(ValueError, "Invalid curve vertex at " & $i)
    for data in mesh.varying:
      if not isFinite(data): raise newException(ValueError, "Invalid curve shader data")
    for i, seg in mesh.curveSegments:
      if seg < 0 or seg.int + 1 >= nc:
        raise newException(ValueError, "Curve segment index out of range at " & $i)

proc keep*(mesh:Mesh,sheet=0'u64):Mesh {.discardable.} =
  ## Check a mesh once and promise never to change it again. A film draws the same car or
  ## the same broken road thousands of times, and a kept mesh is not looked through each
  ## time. Copies are ordinary meshes. To change a kept one, copy it: `Mesh()[]=old[]`.
  ## Give several the same `sheet` when together with whatever else is drawn there they make
  ## one surface, and nobody can see where one ends: how it is cut then does not count as a
  ## change of picture.
  mesh.validate()
  mesh.vouched=cast[pointer](mesh)
  mesh.sheet=sheet
  mesh

func kept*(mesh:Mesh):bool =
  ## Whether `keep` has checked this very mesh.
  mesh!=nil and mesh.vouched==cast[pointer](mesh)

func sheetOf*(mesh:Mesh):uint64 =
  ## The seamless surface a kept mesh is a part of, or 0.
  if mesh.kept:mesh.sheet else:0

proc addFace(m: Mesh, a, b, c: int) =
  let n = cross(m.vertices[b]-m.vertices[a], m.vertices[c]-m.vertices[a]).rawVec3
  if dot(n, n) < 1e-30: return # collapsed pole
  m.triangles.add [int32(a), int32(b), int32(c)]
  for i in [a, b, c]:
    m.normals[i] = Normal[Local](m.normals[i].rawVec3 + n)

proc finishNormals(m: Mesh) =
  for i, n in m.normals:
    if dot(n.rawVec3, n.rawVec3) < 1e-30:
      raise newException(ValueError, "Zero normal at vertex " & $i)
    m.normals[i] = Normal[Local](unit(n.rawVec3 * 1e6'f32))

proc patch*(nu, nv: int, surface: Surface, wrapU = false, wrapV = false): Mesh =
  ## Periodic axes share seam vertices. UVs on these axes are in [0,1).
  checkGrid(nu, nv)
  if (wrapU and nu < 3) or (wrapV and nv < 3):
    raise newException(ValueError, "Wrapped surfaces need at least three steps")
  let w = nu + ord(not wrapU)
  let h = nv + ord(not wrapV)
  let count = w*h
  result = Mesh(wrapU: wrapU, wrapV: wrapV, vertices: newSeq[Point[Local]](count), normals: newSeq[Normal[Local]](count),
                uv: newSeq[array[2, float32]](count), triangles: newSeqOfCap[array[3, int32]](2*nu*nv))
  for j in 0..<h:
    for i in 0..<w:
      let u = i.float32 / nu.float32
      let v = j.float32 / nv.float32
      let p = surface(u, v)
      if not isFinite(p): raise newException(ValueError, "Non-finite surface at " & $[u, v])
      result.vertices[j*w+i] = p
      result.uv[j*w+i] = [u, v]
  for j in 0..<nv:
    for i in 0..<nu:
      let a = j*w+i
      let b = j*w+(i+1) mod w
      let c = ((j+1) mod h)*w+(i+1) mod w
      let d = ((j+1) mod h)*w+i
      result.addFace(a, b, c)
      result.addFace(a, c, d)
  result.finishNormals()

proc deform*(base: Mesh, warp: Warp): Mesh =
  ## Recompute normals from deformed triangles, keeping the source reusable.
  base.validate()
  result = Mesh(wrapU: base.wrapU, wrapV: base.wrapV, vertices: newSeq[Point[Local]](base.vertices.len),
    normals: newSeq[Normal[Local]](base.vertices.len), uv: base.uv, varying: base.varying)
  for i, p in base.vertices:
    result.vertices[i] = warp(p, base.uv[i][0], base.uv[i][1])
    if not isFinite(result.vertices[i]): raise newException(ValueError, "Non-finite deformation")
  for t in base.triangles: result.addFace(t[0], t[1], t[2])
  if result.triangles.len != base.triangles.len:
    raise newException(ValueError, "Deformation collapsed a triangle")
  result.finishNormals()

proc loft*(sections: seq[seq[Point[Local]]], closed = true): Mesh =
  if sections.len < 2: raise newException(ValueError, "Loft needs at least two sections")
  let n = sections[0].len
  for row in sections:
    if row.len != n: raise newException(ValueError, "Loft sections need matching sample counts")
  let cols = n-ord(not closed)
  let rows = sections.len-1
  result = patch(cols, rows, proc(u, v: float32): Point[Local] =
    sections[round(v*rows.float32).int][round(u*cols.float32).int], closed)

proc revolve*(profile: seq[Profile], sides = 96): Mesh =
  ## Ordered (radius, height) section around Y. No end caps unless on axis.
  let rows = profile.len-1
  for p in profile:
    if p.radius < 0: raise newException(ValueError, "Negative radius in revolution")
  result = patch(sides, rows, proc(u, v: float32): Point[Local] =
    let p = profile[int(round(v*rows.float32))]
    localPoint(p.radius*cos(Turn*u), p.height, -p.radius*sin(Turn*u)), true)

proc torus*(radius, tube: float32, sides = 96, slices = 12): Mesh =
  if tube <= 0 or radius <= tube: raise newException(ValueError, "Torus needs radius > tube > 0")
  patch(sides, slices, proc(u, v: float32): Point[Local] =
    let r = radius+tube*cos(Turn*v)
    localPoint(r*cos(Turn*u), tube*sin(Turn*v), -r*sin(Turn*u)), true, true)

proc ball*(r: float32, sides = 32, slices = 18): Mesh =
  if r <= 0 or slices < 2: raise newException(ValueError, "Invalid sphere dimensions")
  checkGrid(sides, slices)
  var section: seq[Profile]
  for i in 0..slices:
    let a = Turn*(i.float32/slices.float32-0.5'f32)*0.5'f32
    section.add ((if i in [0, slices]: 0'f32 else: r*cos(a)), r*sin(a))
  result = revolve(section, sides)
  for i, p in result.vertices: result.normals[i] = Normal[Local](unit(p.rawVec3))

proc transport(path: Curve, offset: proc(j: int, v: float32, n, b: Vec3): Vec3 {.closure.},
               steps, sides: int, closed: bool,
               reference = default(Vec3)): Mesh =
  ## Carry a changing cross section along a spine by parallel transport.
  ## Reference is the preferred initial across-axis, projected off the tangent.
  checkGrid(sides, steps)
  if closed and sides < 3: raise newException(ValueError, "A closed section needs three sides")
  var pts = newSeq[Vec3](steps+1)
  for i in 0..steps:
    pts[i] = path(i.float32/steps.float32).rawVec3
    if i > 0 and length(pts[i]-pts[i-1]) < 1e-9:
      raise newException(ValueError, "Coincident sweep samples")
  var rings = newSeq[seq[Point[Local]]](steps+1)
  var n, prev: Vec3
  for i in 0..steps:
    let t = unit(pts[min(i+1, steps)]-pts[max(i-1, 0)])
    if i == 0:
      if reference != default(Vec3):
        n = unit(reference - t*dot(reference, t))
      else:
        n = unit(cross(t, if abs(t[1]) < 0.85: vec3(0, 1, 0) else: vec3(1, 0, 0)))
    else:
      let axis = cross(prev, t)
      let den = 1+dot(prev, t)
      if den < 1e-5: raise newException(ValueError, "Sweep spine reverses direction")
      n = unit(n + cross(axis, n) + cross(axis, cross(axis, n))*(1'f32/den))
    prev = t
    let b = cross(t, n)
    for j in 0..<(sides+ord(not closed)):
      let delta = offset(j, i.float32/steps.float32, n, b)
      rings[i].add Point[Local](pts[i]+delta)
  loft(rings, closed)

proc skin*(path: Curve, section: Section, steps = 48, sides = 8, closed = true,
           reference = default(Vec3)): Mesh =
  transport(path, proc(j: int, v: float32, n, b: Vec3): Vec3 =
    let q = section(j.float32/sides.float32, v)
    n*q[0]+b*q[1], steps, sides, closed, reference)

proc sweep*(path: Curve, radius: proc(t: float32): float32 {.closure.},
            steps = 48, sides = 8): Mesh =
  var r: float32
  transport(path, proc(j: int, v: float32, n, b: Vec3): Vec3 =
    if j == 0:
      r = radius(v)
      if not isFinite(r) or r <= 0: raise newException(ValueError, "Invalid sweep radius")
    let a = Turn*j.float32/sides.float32
    (n*cos(a)+b*sin(a))*r, steps, sides, true)

proc sweep*(path: Curve, radius: float32, steps = 48, sides = 8): Mesh =
  sweep(path, proc(t: float32): float32 = radius, steps, sides)

proc twist*(mesh: Mesh, perMetre: Radians): Mesh =
  ## Rotate each horizontal section about the local Y axis.
  deform(mesh, proc(p: Point[Local], u, v: float32): Point[Local] =
    apply(yaw(perMetre*p.y), p))

proc taper*(mesh: Mesh, bottom, top: Metres, startScale, endScale: float32): Mesh =
  if top <= bottom or min(startScale, endScale) <= 0:
    raise newException(ValueError, "Expected positive scales and ascending taper interval")
  deform(mesh, proc(p: Point[Local], u, v: float32): Point[Local] =
    let t = clamp((p.y-bottom.toFloat32)/(top-bottom).toFloat32, 0'f32, 1'f32)
    let scale = startScale+(endScale-startScale)*t
    localPoint(p.x*scale, p.y, p.z*scale))

proc bend*(mesh: Mesh, perMetre: Radians): Mesh =
  ## Map the Y axis onto a circular arc in XY, preserving length on the axis.
  let k = perMetre.toFloat32
  deform(mesh, proc(p: Point[Local], u, v: float32): Point[Local] =
    if abs(k) < 1e-7: return p
    let theta = p.y*k
    if p.x*k >= 1: raise newException(ValueError, "Bend radius is smaller than the profile")
    let c = sin(theta/2)
    localPoint(2*c*c/k+p.x*cos(theta), sin(theta)*(1/k-p.x), p.z))

proc extrude*(outline: seq[array[2, float32]], height: Metres, levels = 1): Mesh =
  ## Closed, convex XY profile extruded along +Z. Flat split caps and sides.
  let h = height.toFloat32
  let n = outline.len
  if n < 3 or n > 1024 or h <= 0 or not isFinite(h):
    raise newException(ValueError, "Expected 3..1024 points and positive height")
  checkGrid(n*2, levels)
  result = Mesh()
  for i, a in outline:
    let j = (i+1) mod n
    let b = outline[j]
    let dx = b[0]-a[0]
    let dy = b[1]-a[1]
    for k, c in outline:
      if k != i and k != j and dx*(c[1]-a[1])-dy*(c[0]-a[0]) <= 0:
        raise newException(ValueError, "Expected a strictly convex counterclockwise outline")
    let side = unit(vec3(dy, -dx, 0))
    let start = result.vertices.len.int32
    for row in 0..levels:
      let t = row.float32/levels.float32
      for q, p in [a, b]:
        result.vertices.add localPoint(p[0], p[1], t*h)
        result.uv.add [q.float32, t]
        result.normals.add Normal[Local](side)
      if row > 0:
        let base = start+int32((row-1)*2)
        result.triangles.add [base, base+1, base+3]
        result.triangles.add [base, base+3, base+2]
  for cap in 0..1:
    let first = result.vertices.len.int32
    for p in outline:
      result.vertices.add localPoint(p[0], p[1], h*cap.float32)
      result.normals.add localNormal(0, 0, float32(2*cap-1))
      result.uv.add p
    for k in 1..<n-1:
      let i = first+k.int32
      result.triangles.add (if cap == 0: [first, i+1, i] else: [first, i, i+1])
  result.validate()

proc blockMesh*(size = vec3(1, 1, 1), bevel = metres(0), segments = 2): Mesh =
  ## Centered box with flat faces, rounded edges and per-face UVs.
  let r = bevel.toFloat32
  if not isFinite(size) or not isFinite(r) or r < 0 or
     min(size[0], min(size[1], size[2])) <= 2*r or segments notin 1..64:
    raise newException(ValueError, "Box needs positive dimensions and a smaller edge radius")
  let half = size*0.5'f32
  let count = if r == 0: 1 else: segments*2+1
  result = Mesh()
  func coord(i: int, h: float32): float32 =
    if i == 0: return -h
    if i == count: return h
    if i <= segments: -h+r*(i.float32/segments.float32)
    else: h-r*((count-i).float32/segments.float32)
  for axis in 0..2:
    for side in [-1'f32, 1'f32]:
      let offset = result.vertices.len.int32
      let a = (axis+1) mod 3
      let b = (axis+2) mod 3
      for j in 0..count:
        for i in 0..count:
          var p, n: Vec3
          p[axis] = side*half[axis]
          p[a] = side*coord(i, half[a])
          p[b] = coord(j, half[b])
          if r > 0:
            var center: Vec3
            for k in 0..2: center[k] = clamp(p[k], r-half[k], half[k]-r)
            n = unit(p-center)
            p = center+n*r
          else:
            n[axis] = side
          result.uv.add [0.5'f32+side*p[a]/size[a], 0.5'f32+p[b]/size[b]]
          result.vertices.add Point[Local](p)
          result.normals.add Normal[Local](n)
          if i*j > 0:
            let d = offset+int32(j*(count+1)+i)
            let c = d-int32(count+1)
            result.triangles.add [c-1, c, d]
            result.triangles.add [c-1, d, d-1]
  result.validate()

type PressProfile* = object
  ## Normalized die. End widths relative to the middle section, followed
  ## by shoulder roundness, rolled edge depth and crown along the spine.
  heel, nose, exponent, roll, crown:float32

func pressProfile*(heel,nose,exponent,roll,crown:float32):PressProfile =
  if not (heel in 0.2'f32..1'f32 and nose in 0.2'f32..1'f32 and
          exponent in 0.2'f32..1'f32 and roll in 0.02'f32..0.32'f32 and
          abs(crown)<=0.35):
    raise newException(ValueError,"Invalid shell taper, roundness, rim or crown")
  PressProfile(heel:heel,nose:nose,exponent:exponent,roll:roll,crown:crown)

proc pressedShell*(die:PressProfile,sides=24):Mesh =
  ## Closed, centred stock. The long axis is Z. Rings turn into the end
  ## faces to keep the rim highlight separate from the flat mounting land.
  if sides<8 or die.roll<=0:raise newException(ValueError,"Invalid press or sample count")
  let r=die.roll
  let rings=[(-0.5'f32,0'f32),(-0.5'f32,0.63'f32),(-0.5'f32,0.81'f32),
    (-0.5'f32+r*0.24,0.95'f32),(-0.5'f32+r,1'f32),(-0.15'f32,1'f32),
    (0.15'f32,1'f32),(0.5'f32-r,1'f32),(0.5'f32-r*0.24,0.95'f32),
    (0.5'f32,0.81'f32),(0.5'f32,0.63'f32),(0.5'f32,0'f32)]
  func bend(x:float32):float32 =
    if abs(x)<1e-6:0'f32 else:copySign(pow(abs(x),die.exponent),x)
  result=patch(sides,rings.high,proc(u,v:float32):Point[Local] =
    let (z,k)=rings[round(v*rings.high.float32).int]
    let endScale=if z<0:die.heel else:die.nose
    let taper=1-(1-endScale)*4*z*z
    let x=bend(cos(Turn*u))*0.5*k*taper
    let y=bend(sin(Turn*u))*0.5*k
    localPoint(x,y-(0.5+y)*die.crown*4*z*z,z),true)

proc facetedPlate*(outline:openArray[array[2,float32]],depth:Metres,
                   inset=0.085'f32,land=0.14'f32,crown=0.18'f32):Mesh =
  ## Stamped convex XY blank, centred in Z. Split normals at every fold.
  ## Inset is the inward fraction to the vertex centroid. Land and crown
  ## are fractions of the total depth. Set crown to zero for a flat face.
  let h=depth.toFloat32
  if not (inset>0 and inset<1 and land>0 and crown>=0 and land+crown<1):
    raise newException(ValueError,"Invalid plate edge or crown")
  # Reuse the extrusion's convexity check, sides and flat back.
  result=extrude(@outline,metres(h*(1-land-crown)))
  let n=outline.len
  result.vertices.setLen(result.vertices.len-n)
  result.uv.setLen(result.vertices.len)
  result.normals.setLen(result.vertices.len)
  result.triangles.setLen(result.triangles.len-n+2)
  for p in result.vertices.mitems:p=Point[Local](p.rawVec3-vec3(0,0,h*0.5))
  var centre=vec3(0,0,0)
  for p in outline:centre=centre+vec3(p[0],p[1],0)
  centre=centre*(1'f32/n.float32)
  let top=centre+vec3(0,0,h*0.5)
  let mesh=result
  proc face(a,b,c:Vec3) =
    let normal=Normal[Local](unit(cross(b-a,c-a)))
    let base=mesh.vertices.len.int32
    for p in [a,b,c]:
      mesh.vertices.add Point[Local](p)
      mesh.normals.add normal
      mesh.uv.add [p[0],p[1]]
    mesh.triangles.add [base,base+1,base+2]
  for i in 0..<n:
    let a=mesh.vertices[4*i+2].rawVec3
    let b=mesh.vertices[4*i+3].rawVec3
    let c=b+(vec3(centre[0],centre[1],b[2])-b)*inset+vec3(0,0,land*h)
    let d=a+(vec3(centre[0],centre[1],a[2])-a)*inset+vec3(0,0,land*h)
    face(a,b,c)
    face(a,c,d)
    face(d,c,top)
  result.validate()
