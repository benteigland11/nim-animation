## Surface nets over a bounded scalar field. Negative is inside.
## Uses the same Jet values as the engine's GLSL and CPU evaluators.
import std/math
import ./api
import ../kernel/api as fields
export api, fields.field

type
  Volume* = proc(inputs: seq[Vec4]): seq[Jet] {.closure.}
  Combine* = enum unionOp, intersectionOp, differenceOp, blendOp

proc volume*(program: Kernel): Volume =
  result = proc(inputs: seq[Vec4]): seq[Jet] =
    let data = fields.evaluateBatch(program, inputs)
    if data.issues.len > 0: raise newException(ValueError, data.issues[0].message)
    data.value

proc placed*(source: Volume, pose: Pose): Volume =
  ## Pull a sample into the source coordinate system. Derivatives transform
  ## as covectors, preserving gradient magnitude for later smooth blends.
  let inv = inverse(pose)
  if inv.issues.len != 0: raise newException(ValueError, "Invalid field transform")
  let q = inv.value
  result = proc(inputs: seq[Vec4]): seq[Jet] =
    var samples = newSeq[Vec4](inputs.len)
    for i, p in inputs:
      let v = apply(q, localPoint(p[0], p[1], p[2]))
      samples[i] = [v.x, v.y, v.z, p[3]]
    result = source(samples)
    if result.len != inputs.len: raise newException(ValueError, "Bad field batch length")
    for j in result.mitems:
      let d = j.d
      for k in 0..2:
        j.d[k] = q.cols[k][0]*d[0]+q.cols[k][1]*d[1]+q.cols[k][2]*d[2]

proc combine*(a, b: Volume, op: Combine, width = 0'f32): Volume =
  ## Polynomial smooth minimum. Width is in scalar field units.
  if op == blendOp and (not isFinite(width) or width <= 0):
    raise newException(ValueError, "Positive blend width required")
  result = proc(inputs: seq[Vec4]): seq[Jet] =
    result = a(inputs)
    let right = b(inputs)
    if result.len != inputs.len or right.len != inputs.len:
      raise newException(ValueError, "Bad field batch length")
    for i, x in result.mpairs:
      let y = right[i]
      case op
      of unionOp:
        if y.value < x.value: x = y
      of intersectionOp:
        if y.value > x.value: x = y
      of differenceOp:
        if -y.value > x.value:
          x.value = -y.value
          for k in 0..3: x.d[k] = -y.d[k]
      of blendOp:
        let h = clamp(0.5'f32+0.5'f32*(y.value-x.value)/width, 0'f32, 1'f32)
        x.value = y.value+(x.value-y.value)*h-width*h*(1-h)
        for k in 0..3: x.d[k] = y.d[k]+(x.d[k]-y.d[k])*h

proc contour*(shape: Volume, low, high: Point[Local], cells: int, at: Seconds): Mesh =
  ## Each cell straddling zero owns one vertex, shared by its incident quads.
  ## Open boundaries are rejected. Thin features may require a finer grid.
  if cells notin 3..128 or not isFinite(low) or not isFinite(high) or not isFinite(float32(at)):
    raise newException(ValueError, "Expected finite bounds and 3..128 cells per axis")
  let n = cells+1
  let count = n*n*n
  let size = (high-low).rawVec3
  for a in size:
    if a <= 0 or not isFinite(a): raise newException(ValueError, "Inverted or empty field bounds")
  let step = size*(1'f32/cells.float32)
  var inputs = newSeq[Vec4](count)
  for z in 0..cells:
    for y in 0..cells:
      for x in 0..cells:
        let i = x+n*(y+n*z)
        inputs[i] = [low.x+step[0]*x.float32, low.y+step[1]*y.float32,
                     low.z+step[2]*z.float32, float32(at)]
  let data = shape(inputs)
  if data.len != count: raise newException(ValueError, "Bad field batch length")
  for i, j in data:
    if not isFinite(j.value) or not isFinite(j.d):
      raise newException(ValueError, "Nonfinite field at sample " & $i)
    if j.value <= 0 and (i mod n in [0, cells] or (i div n) mod n in [0, cells] or
                         i div (n*n) in [0, cells]):
      raise newException(ValueError, "Surface touches boundary. Expand the sampling box.")
  let strides = [1, n, n*n]
  var owner = newSeq[int32](count)
  result = Mesh()
  for z in 0..<cells:
    for y in 0..<cells:
      for x in 0..<cells:
        let i = x+n*(y+n*z)
        var inside = 0
        for k in [0, 1, n, n+1, n*n, n*n+1, n*n+n, n*n+n+1]:
          if data[i+k].value < 0: inc inside
        if inside == 0 or inside == 8: continue
        var center, gradient: Vec3
        var cuts = 0
        for axis in 0..2:
          let u = strides[(axis+1) mod 3]
          let v = strides[(axis+2) mod 3]
          for offset in [0, u, v, u+v]:
            let first = i+offset
            let last = first+strides[axis]
            let a = data[first]
            let b = data[last]
            if (a.value < 0) == (b.value < 0): continue
            let t = float32(a.value.float64/(a.value.float64-b.value.float64))
            for k in 0..2:
              center[k] += inputs[first][k]+(inputs[last][k]-inputs[first][k])*t
              gradient[k] += a.d[k]+(b.d[k]-a.d[k])*t
            inc cuts
        center = center*(1'f32/cuts.float32)
        result.vertices.add Point[Local](center)
        result.normals.add Normal[Local](unit(gradient))
        result.uv.add [(center[0]-low.x)/size[0], (center[1]-low.y)/size[1]]
        owner[i] = int32(result.vertices.len)
        # The other three cells around an edge have already been visited.
        for axis in 0..2:
          let flip = data[i].value >= 0
          if flip == (data[i+strides[axis]].value >= 0): continue
          let u = strides[(axis+1) mod 3]
          let v = strides[(axis+2) mod 3]
          let a = owner[i]-1
          let b = owner[i-u]-1
          let c = owner[i-u-v]-1
          let d = owner[i-v]-1
          if min(b, min(c, d)) < 0: raise newException(ValueError, "Invalid contour neighborhood")
          if flip:
            result.triangles.add [a, c, b]
            result.triangles.add [a, d, c]
          else:
            result.triangles.add [a, b, c]
            result.triangles.add [a, c, d]
  if result.vertices.len == 0: raise newException(ValueError, "No resolved zero crossing")
  result.validate()
