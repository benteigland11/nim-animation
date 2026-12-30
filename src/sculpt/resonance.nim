## A bowed or driven plate moves loose sand and drops of water. One score of
## notes drives the picture and the sound. Record once, then replay by frame.
##
## Plate space: origin at the centre of the top surface, X right, Z toward the
## viewer, Y up. Metres and seconds.
import std/[math, os, hashes, streams, strutils]
import ./forms
import ../../cg/modeling_plate_modes_nim/src/plate_modes_lib as plateModesLib
import ../../cg/modeling_bouncing_grains_nim/src/bouncing_grains_lib as grainsLib
import ../../cg/modeling_sessile_drop_nim/src/sessile_drop_lib as dropLib
export plateModesLib, grainsLib, dropLib

type
  PlateNote* = object
    start*, stop*: float64      ## Seconds on the physical clock.
    attack*, release*: float64  ## Seconds to swell and to ring out.
    mode*: int                  ## Index in PlateModes.hertz.
    speed*: float64             ## Peak plate speed at full swell, m/s.
    dropLift*: array[2, float64] ## Drop's vertical shaking at start and stop, m/s^2.
    dropPull*: float64          ## Largest sideways pull on the drop, m/s^2.
  PlateScore* = object
    modes*: PlateModes
    bow*: array[2, float64]     ## Driving point on the plate, metres.
    damping*: float64
    notes*: seq[PlateNote]
  FilmClock* = object
    ## Physical seconds per screen second at each screen mark, eased between.
    marks*: seq[tuple[screen, rate: float64]]
  SandTake* = ref object
    count*, frames*: int
    data: seq[array[4, int16]]  ## x, y, z, spin per grain, frame major.
  DropTake* = ref object
    cells*, frames*: int
    size*, cut*: float64
    key: string
    data: seq[uint16]
    bodies*: seq[seq[array[3, float64]]]

const
  sideScale = 1.0/100000.0      ## Ten microns, reaching 0.32 m.
  riseScale = 1.0/50000.0       ## Twenty microns, reaching 0.65 m.
  depthScale = 1.0/5_000_000.0  ## A fifth of a micron, reaching 13 mm.

func rateAt*(clock: FilmClock, screen: float64): float64 =
  if clock.marks.len == 0: return 1.0
  if screen <= clock.marks[0].screen: return clock.marks[0].rate
  for i in 1..<clock.marks.len:
    let a = clock.marks[i-1]
    let b = clock.marks[i]
    if screen <= b.screen:
      let u = (screen-a.screen)/max(b.screen-a.screen, 1e-9)
      # Interpolate the exponent so a hundredfold slowdown feels even.
      return exp(ln(a.rate)+(ln(b.rate)-ln(a.rate))*u*u*(3-2*u))
  clock.marks[^1].rate

func physical*(clock: FilmClock, screen: float64): float64 =
  ## Physical seconds elapsed at a screen time.
  let n = max(1, int(ceil(screen*480)))
  let h = screen/float64(n)
  for i in 0..<n: result += h*clock.rateAt((float64(i)+0.5)*h)

func frameTimes*(clock: FilmClock, frames, fps: int): seq[float64] =
  ## Physical time of every film frame, by one running integral.
  var t = 0.0
  for f in 0..<frames:
    result.add t
    for k in 0..<20: t += clock.rateAt((float64(f)+(float64(k)+0.5)/20)/float64(fps))/float64(fps*20)

func swell*(note: PlateNote, t: float64): float64 =
  ## 0..1 loudness. Rings out exponentially after the bow leaves.
  if t < note.start: return 0
  let rise = 1-exp(-(t-note.start)*3/max(note.attack, 1e-4))
  if t <= note.stop: rise
  else: (1-exp(-(note.stop-note.start)*3/max(note.attack, 1e-4)))*exp(-(t-note.stop)*3/max(note.release, 1e-4))

type NoteField = object
  note: PlateNote
  omega, peak: float64
  map: AmplitudeMap

func fields(score: PlateScore): seq[NoteField] =
  for n in score.notes:
    let hz = score.modes.hertz[n.mode]
    let map = score.modes.amplitudeMap(score.modes.drive(score.bow[0], score.bow[1], 1, hz, score.damping), 161, 161)
    result.add NoteField(note: n, omega: 2*PI*hz, peak: float64(map.peak), map: map)

func rounded(values: openArray[float64]): string =
  ## Stable across builds whose last floating point bits differ.
  for v in values: result.add formatFloat(v, ffDecimal, 5) & ","

func stamp(score: PlateScore, times: openArray[float64]): string =
  ## Cache identity. Any changed note, plate or frame time records a new take.
  for n in score.notes:
    result.add rounded([n.start, n.stop, n.attack, n.release, float64(n.mode), n.speed, n.dropLift[0], n.dropLift[1], n.dropPull])
  let p = score.modes.spec
  result.add rounded([p.width, p.depth, p.thickness*1000, p.young/1e9, p.density, p.poisson,
                      score.bow[0], score.bow[1], score.damping*100])
  for hz in score.modes.hertz: result.add formatFloat(hz, ffDecimal, 1) & ","
  result.add rounded(times)

proc recordSand*(score: PlateScore, spec: BedSpec, count: int, seed: uint64, times: seq[float64],
                 drops: DropTake = nil, cache = ""): SandTake =
  ## Shake sand through the score and keep one pose per film frame.
  ## Grains keep clear of recorded drops.
  let key = $hash(score.stamp(times) & $spec & $count & "," & $seed & (if drops == nil: "" else: drops.key) & "sand6")
  let path = if cache.len > 0: cache/("sand-" & key & ".bin") else: ""
  result = SandTake(count: count, frames: times.len, data: newSeq[array[4, int16]](count*times.len))
  if path.len > 0 and fileExists(path) and getFileSize(path) == result.data.len*8:
    let s = openFileStream(path)
    defer: s.close()
    discard s.readData(addr result.data[0], result.data.len*8)
    return
  let notes = score.fields
  var sounding: seq[tuple[field: ptr NoteField, level: float64]]
  proc shake(x, z: float32): Shake =
    for s in sounding:
      let f = s.field
      let a = f.map.amplitudeAt(x, z)
      let v = float32(s.level*f.note.speed/f.peak)
      let speed = a*v
      if speed <= result.speed: continue
      const e = 0.0012'f32
      let gx = (f.map.amplitudeAt(x+e, z)-f.map.amplitudeAt(x-e, z))*v/(2*e)
      let gz = (f.map.amplitudeAt(x, z+e)-f.map.amplitudeAt(x, z-e))*v/(2*e)
      let g = sqrt(gx*gx+gz*gz)
      result = Shake(speed: speed, acceleration: speed*float32(f.omega),
                     downX: (if g > 1e-6: -gx/g else: 0), downZ: (if g > 1e-6: -gz/g else: 0), steep: g)
  proc around(f: int): seq[Obstacle] =
    if drops == nil: return
    for b in drops.bodies[min(f, drops.frames-1)]:
      # Radius of a cap about half as tall as it is wide.
      result.add Obstacle(x: float32(b[0]), z: float32(b[1]), radius: float32(1.12*pow(b[2]*3/(2*PI)/0.52, 1.0/3.0)))
  var bed = scatterGrains(spec, count, seed, obstacles = around(0))
  var now = times[0]
  for f, t in times:
    let span = t-now
    if span > 0:
      let guard = around(f)
      let steps = max(1, int(ceil(span*600)))
      for k in 0..<steps:
        let at = now+span*(float64(k)+0.5)/float64(steps)
        sounding.setLen 0
        for i in 0..<notes.len:
          let level = notes[i].note.swell(at)
          if level > 0.004: sounding.add((unsafeAddr notes[i], level))
        bed.advance(float32(span/float64(steps)), shake, guard)
      now = t
    for i, g in bed.grains:
      result.data[f*count+i] = [int16(clamp(g.x/sideScale, -32000, 32000)), int16(clamp(g.y/riseScale, -32000, 32000)),
                                int16(clamp(g.z/sideScale, -32000, 32000)), int16((g.spin mod float32(2*PI))*5000)]
  if path.len > 0:
    createDir(cache)
    let s = openFileStream(path, fmWrite)
    defer: s.close()
    s.writeData(addr result.data[0], result.data.len*8)

func grainAt*(take: SandTake, frame, grain: int): Vec3 =
  let g = take.data[clamp(frame, 0, take.frames-1)*take.count+grain]
  vec3(float32(g[0])*sideScale, float32(g[1])*riseScale, float32(g[2])*sideScale)

proc sandMesh*(take: SandTake, frame: int, radius: float32, lost = -0.2'f32): Mesh =
  ## Every grain as one tumbled, slightly irregular octahedron in a single mesh.
  ## Topology never changes, so a resident GPU scene only refits it. varying.x is
  ## a fixed random tone per grain. Grains below lost shrink out of sight.
  let n = take.count
  result = Mesh(vertices: newSeq[Point[Local]](n*6), normals: newSeq[Normal[Local]](n*6),
                uv: newSeq[array[2, float32]](n*6), varying: newSeq[Vec3](n*6),
                triangles: newSeq[array[3, int32]](n*8))
  const axes = [[1'f32, 0, 0], [-1'f32, 0, 0], [0'f32, 1, 0], [0'f32, -1, 0], [0'f32, 0, 1], [0'f32, 0, -1]]
  const faces = [[0, 2, 4], [4, 2, 1], [1, 2, 5], [5, 2, 0], [0, 4, 3], [4, 1, 3], [1, 5, 3], [5, 0, 3]]
  let base = clamp(frame, 0, take.frames-1)*n
  for i in 0..<n:
    let g = take.data[base+i]
    var h = uint32(i)*2654435761'u32
    template roll(): float32 =
      h = (h xor (h shr 15))*2246822519'u32
      h = h xor (h shr 13)
      float32(h and 0xffff'u32)/65535'f32
    let tone = roll()
    let y = float32(g[1])*riseScale
    let r = radius*(0.72'f32+0.5'f32*roll())*(if y < lost: 0.05'f32 else: 1'f32)
    let stretch = [0.8'f32+0.45'f32*roll(), 0.8'f32+0.4'f32*roll(), 0.8'f32+0.45'f32*roll()]
    let a = float32(g[3])/5000'f32+6.283'f32*roll()
    let b = 6.283'f32*roll()+0.5'f32*float32(g[3])/5000'f32
    let (sa, ca, sb, cb) = (sin(a), cos(a), sin(b), cos(b))
    for k in 0..5:
      let p = [axes[k][0]*stretch[0], axes[k][1]*stretch[1], axes[k][2]*stretch[2]]
      let q = [ca*p[0]-sa*p[1], sa*p[0]+ca*p[1], p[2]]
      let d = vec3(cb*q[0]+sb*q[2], q[1], -sb*q[0]+cb*q[2])
      result.vertices[i*6+k] = localPoint(float32(g[0])*sideScale+r*d[0], y+r*d[1], float32(g[2])*sideScale+r*d[2])
      result.normals[i*6+k] = Normal[Local](unit(d))
      result.uv[i*6+k] = [tone, float32(k)/6]
      result.varying[i*6+k] = vec3(tone, roll(), 0)
    for k in 0..7:
      result.triangles[i*8+k] = [int32(i*6+faces[k][0]), int32(i*6+faces[k][1]), int32(i*6+faces[k][2])]

proc recordDrop*(score: PlateScore, liquid: LiquidSpec, radius, height: float64, times: seq[float64],
                 dish = 1.0, size = 0.064, cells = 200, cache = ""): DropTake =
  ## Shake one drop at the plate's centre. Dish is the radius of the shallow
  ## bowl in the plate, metres. Halves of a split drop roll together in it.
  let key = $hash(score.stamp(times) & $liquid & $[radius, height, dish, size] & $cells & "drop2")
  let path = if cache.len > 0: cache/("drop-" & key & ".bin") else: ""
  var field = dropField(liquid, size, cells)
  field.addDrop(0.0002, 0.0001, radius, height, stretch = 0.01)
  result = DropTake(cells: cells, frames: times.len, size: size, cut: 2.2*field.film, key: key,
                    data: newSeq[uint16](cells*cells*times.len))
  proc measure(take: DropTake, f: int) =
    let n = take.cells*take.cells
    for i in 0..<n: field.height[i] = float64(take.data[f*n+i])*depthScale
    take.bodies.add field.drops(cut = 1.6*take.cut, smallest = 8)
  if path.len > 0 and fileExists(path) and getFileSize(path) == result.data.len*2:
    let s = openFileStream(path)
    defer: s.close()
    discard s.readData(addr result.data[0], result.data.len*2)
    for f in 0..<times.len: result.measure(f)
    return
  let count = cells*cells
  let centre = (cells div 2)*cells+cells div 2
  # Signed shape per note, scaled so lift is one at the centre and the largest
  # pull inside the patch is one. Liquid is drawn toward louder places.
  var shapes: seq[Forcing]
  for note in score.notes:
    var g = newSeq[float64](count)
    let r = score.modes.drive(score.bow[0], score.bow[1], 1, score.modes.hertz[note.mode], score.damping)
    for k in 0..<score.modes.hertz.len:
      if abs(r.quadrature[k]) < 1e-9: continue
      for i in 0..<count:
        let p = field.position(i mod cells, i div cells)
        g[i] += r.quadrature[k]*score.modes.shapeAt(k, p[0], p[1])
    var f = field.calmForcing
    var strongest = 1e-30
    for i in 0..<count:
      let c = i mod cells
      let row = i div cells
      f.lift[i] = g[i]
      f.pushX[i] = g[i]*(g[row*cells+min(c+1, cells-1)]-g[row*cells+max(c-1, 0)])
      f.pushZ[i] = g[i]*(g[min(row+1, cells-1)*cells+c]-g[max(row-1, 0)*cells+c])
      strongest = max(strongest, sqrt(f.pushX[i]*f.pushX[i]+f.pushZ[i]*f.pushZ[i]))
    let loud = max(abs(g[centre]), 1e-30)
    for i in 0..<count:
      f.lift[i] = f.lift[i]/loud
      f.pushX[i] = f.pushX[i]/strongest
      f.pushZ[i] = f.pushZ[i]/strongest
    shapes.add f
  var calm = field.calmForcing
  for i in 0..<count:
    let p = field.position(i mod cells, i div cells)
    calm.restX[i] = -liquid.gravity*p[0]/dish
    calm.restZ[i] = -liquid.gravity*p[1]/dish
  field.advance(0.08, calm)
  let began = field.seconds
  var now = times[0]
  for f, t in times:
    while now < t-1e-9:
      # The loudest note for the drop acts alone over a short span.
      var loudest = -1
      var most = 1e-3
      for i, n in score.notes:
        if n.dropLift[0]+n.dropLift[1]+n.dropPull > 0 and n.swell(now) > most:
          most = n.swell(now)
          loudest = i
      let span = min(t-now, 0.004)
      if loudest < 0: field.advance(span, calm)
      else:
        let n = score.notes[loudest]
        let w = 2*PI*score.modes.hertz[n.mode]
        shapes[loudest].restX = calm.restX
        shapes[loudest].restZ = calm.restZ
        field.advance(span, shapes[loudest], proc(s: float64): Drive =
          let at = s-began+times[0]
          let level = n.swell(at)
          let u = clamp((at-n.start)/(n.stop-n.start), 0.0, 1.0)
          (lift: level*(n.dropLift[0]+(n.dropLift[1]-n.dropLift[0])*u)*cos(w*at), push: level*level*n.dropPull))
      now += span
    for i in 0..<count: result.data[f*count+i] = uint16(clamp(field.height[i]/depthScale, 0, 65535))
  for f in 0..<times.len: result.measure(f)
  if path.len > 0:
    createDir(cache)
    let s = openFileStream(path, fmWrite)
    defer: s.close()
    s.writeData(addr result.data[0], result.data.len*2)

func heights*(take: DropTake, frame: int): seq[float64] =
  let n = take.cells*take.cells
  let f = clamp(frame, 0, take.frames-1)
  result = newSeq[float64](n)
  for i in 0..<n: result[i] = float64(take.data[f*n+i])*depthScale

func refined(h: seq[float64], n: int): seq[float64] =
  ## Twice the cells through a cubic B-spline, so close-ups show no facets.
  # Weights of four neighbours at a quarter and three quarters of a cell.
  const near = [27.0/384, 235.0/384, 121.0/384, 1.0/384]
  let m = 2*n
  var wide = newSeq[float64](m*n)
  for r in 0..<n:
    for c in 0..<m:
      # Child centres sit a quarter cell to either side of the parent centre.
      let base = if (c and 1) == 0: c div 2-1 else: c div 2
      for k in 0..3:
        let w = if (c and 1) == 0: near[3-k] else: near[k]
        wide[r*m+c] += w*h[r*n+clamp(base-1+k, 0, n-1)]
  result = newSeq[float64](m*m)
  for r in 0..<m:
    let base = if (r and 1) == 0: r div 2-1 else: r div 2
    for k in 0..3:
      let w = if (r and 1) == 0: near[3-k] else: near[k]
      let row = clamp(base-1+k, 0, n-1)*m
      for c in 0..<m: result[r*m+c] += w*wide[row+c]

proc liquidMesh*(take: DropTake, frame: int, lift = 0.00002'f32, underside = true): Mesh =
  ## Smooth, separately shelled drops for a refractive finish. Nil when dry.
  ## Drop the underside to let camera rays reach a plate the liquid wets.
  var raw = dropMesh(refined(take.heights(frame), take.cells), 2*take.cells, take.size, take.cut)
  if not underside:
    raw.triangles.setLen raw.triangles.len div 2
    raw.vertices.setLen raw.vertices.len div 2
    raw.normals.setLen raw.normals.len div 2
  if raw.triangles.len == 0: return nil
  result = Mesh()
  for i, v in raw.vertices:
    result.vertices.add localPoint(v[0], v[1]+lift, v[2])
    result.normals.add Normal[Local](unit(vec3(raw.normals[i][0], raw.normals[i][1], raw.normals[i][2])))
    result.uv.add [v[0]/float32(take.size)+0.5'f32, v[2]/float32(take.size)+0.5'f32]
  for t in raw.triangles:
    # Clipping can leave slivers the renderer rejects.
    let a = result.vertices[t[0]]
    if length64(cross(result.vertices[t[1]]-a, result.vertices[t[2]]-a)) > 4e-15: result.triangles.add t
