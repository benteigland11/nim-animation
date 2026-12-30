## Bending resonances of a thin rectangular plate with free edges and optional
## elastic point supports, and its steady response to a sinusoidal point force.
##
## Coordinate frame: cartesian, right-handed.
## Origin: centre of the plate's mid-surface.
## +X: along the plate width (metres). +Z: along the plate depth (metres).
## +Y: out of the plate, the direction of deflection (metres).
##
## Kirchhoff plate theory solved by the Rayleigh-Ritz method in normalized
## Legendre polynomials. Free edges are natural conditions of the energy, so no
## edge shape is assumed. Valid for thickness well under a tenth of the width.
## SI units: metres, kilograms, seconds, newtons, pascals, hertz.
import std/[math, algorithm]

type
  PlateSpec* = object
    width*, depth*: float64     ## Edge lengths along X and Z, metres, > 0.
    thickness*: float64         ## Metres, > 0 and below a tenth of the shorter edge.
    young*: float64             ## Young's modulus, pascals, > 0.
    density*: float64           ## kg/m^3, > 0.
    poisson*: float64           ## 0 <= ratio < 0.5.
  PointSupport* = object
    x*, z*: float64             ## Position on the plate, metres.
    stiffness*: float64         ## Vertical spring rate, N/m, >= 0.
  PlateModes* = object
    spec*: PlateSpec
    terms*: int                 ## Polynomials per axis.
    hertz*: seq[float64]        ## Ascending natural frequencies. Rigid motions are near zero.
    shapes: seq[seq[float64]]   ## Mass-normalized Ritz coefficients, one list per mode.
  Response* = object
    ## Complex deflection per mode, metres.
    hz*: float64
    inPhase*, quadrature*: seq[float64]
  AmplitudeMap* = object
    ## Peak deflection sampled on a regular grid, metres.
    columns*, rows*: int
    width*, depth*: float64
    values*: seq[float32]

func plateSpec*(width = 0.24, depth = 0.24, thickness = 0.001, young = 100e9,
                density = 8500.0, poisson = 0.33): PlateSpec =
  ## Defaults describe one millimetre brass sheet, 240 mm square.
  for v in [width, depth, thickness, young, density]:
    if not (v > 0 and v < Inf): raise newException(ValueError, "Plate dimensions and material must be positive")
  if not (poisson >= 0 and poisson < 0.5): raise newException(ValueError, "Poisson ratio outside 0..0.5")
  if thickness > 0.1*min(width, depth): raise newException(ValueError, "Too thick for thin plate theory")
  PlateSpec(width: width, depth: depth, thickness: thickness, young: young,
            density: density, poisson: poisson)

func legendre(n: int, x: float64): seq[array[3, float64]] =
  ## Value, first and second derivative of the first n normalized polynomials.
  result = newSeq[array[3, float64]](n)
  result[0] = [1.0, 0.0, 0.0]
  if n > 1: result[1] = [x, 1.0, 0.0]
  for k in 2..<n:
    let a = (2.0*float64(k)-1.0)/float64(k)
    let b = (float64(k)-1.0)/float64(k)
    let p = result[k-1]
    let q = result[k-2]
    result[k] = [a*x*p[0]-b*q[0], a*(p[0]+x*p[1])-b*q[1], a*(2.0*p[1]+x*p[2])-b*q[2]]
  for k in 0..<n:
    let s = sqrt(float64(k)+0.5)
    for j in 0..2: result[k][j] *= s

func gaussRule(n: int): seq[array[2, float64]] =
  ## Gauss-Legendre nodes and weights on [-1, 1].
  for i in 0..<n:
    var x = cos(PI*(float64(i)+0.75)/(float64(n)+0.5))
    var slope = 1.0
    for _ in 0..<60:
      var p = 1.0
      var q = 0.0
      for k in 1..n:
        let r = ((2.0*float64(k)-1.0)*x*p-(float64(k)-1.0)*q)/float64(k)
        q = p
        p = r
      slope = float64(n)*(x*p-q)/(x*x-1.0)
      let step = p/slope
      x -= step
      if abs(step) < 1e-15: break
    result.add [x, 2.0/((1.0-x*x)*slope*slope)]

func symmetricEigen(a: var seq[float64], n: int): seq[seq[float64]] =
  ## Cyclic Jacobi. Leaves eigenvalues on the diagonal, returns row eigenvectors.
  result = newSeq[seq[float64]](n)
  for i in 0..<n:
    result[i] = newSeq[float64](n)
    result[i][i] = 1.0
  var scale = 0.0
  for i in 0..<n: scale = max(scale, abs(a[i*n+i]))
  for sweep in 0..<60:
    var off = 0.0
    for i in 0..<n:
      for j in i+1..<n: off = max(off, abs(a[i*n+j]))
    if off <= 1e-13*scale: break
    for p in 0..<n-1:
      for q in p+1..<n:
        let g = a[p*n+q]
        if abs(g) <= 1e-16*scale: continue
        let h = (a[q*n+q]-a[p*n+p])/(2.0*g)
        let t = (if h >= 0: 1.0 else: -1.0)/(abs(h)+sqrt(h*h+1.0))
        let c = 1.0/sqrt(t*t+1.0)
        let s = t*c
        for k in 0..<n:
          let u = a[k*n+p]
          let v = a[k*n+q]
          a[k*n+p] = c*u-s*v
          a[k*n+q] = s*u+c*v
        for k in 0..<n:
          let u = a[p*n+k]
          let v = a[q*n+k]
          a[p*n+k] = c*u-s*v
          a[q*n+k] = s*u+c*v
        for k in 0..<n:
          let u = result[p][k]
          let v = result[q][k]
          result[p][k] = c*u-s*v
          result[q][k] = s*u+c*v

func rigidity*(spec: PlateSpec): float64 =
  ## Bending stiffness, N m.
  spec.young*spec.thickness^3/(12.0*(1.0-spec.poisson*spec.poisson))

func plateModes*(spec: PlateSpec, supports: openArray[PointSupport] = [],
                 terms = 12, count = 60): PlateModes =
  ## Natural modes in ascending frequency. Twelve terms per axis resolve about
  ## the first forty modes of a square plate. Raise it for finer figures.
  if terms notin 4..20 or count < 1 or count > terms*terms:
    raise newException(ValueError, "Expected 4..20 terms and count within terms squared")
  let n = terms
  let size = n*n
  var bend, slope, cross = newSeq[float64](size)
  for node in gaussRule(n+2):
    let f = legendre(n, node[0])
    for i in 0..<n:
      for j in 0..<n:
        bend[i*n+j] += node[1]*f[i][2]*f[j][2]
        slope[i*n+j] += node[1]*f[i][1]*f[j][1]
        cross[i*n+j] += node[1]*f[i][2]*f[j][0]
  let sx = 4.0/(spec.width*spec.width)
  let sz = 4.0/(spec.depth*spec.depth)
  let area = spec.width*spec.depth/4.0
  let mass = spec.density*spec.thickness*area
  let energy = spec.rigidity*area/mass
  let nu = spec.poisson
  var k = newSeq[float64](size*size)
  for m in 0..<n:
    for o in 0..<n:
      for p in 0..<n:
        for q in 0..<n:
          var e = 2.0*(1.0-nu)*sx*sz*slope[m*n+p]*slope[o*n+q]
          if o == q: e += sx*sx*bend[m*n+p]
          if m == p: e += sz*sz*bend[o*n+q]
          e += nu*sx*sz*(cross[m*n+p]*cross[q*n+o]+cross[p*n+m]*cross[o*n+q])
          k[(m*n+o)*size+p*n+q] = energy*e
  for s in supports:
    if abs(s.x) > spec.width/2 or abs(s.z) > spec.depth/2 or not (s.stiffness >= 0):
      raise newException(ValueError, "Support must lie on the plate with nonnegative stiffness")
    let u = legendre(n, 2.0*s.x/spec.width)
    let v = legendre(n, 2.0*s.z/spec.depth)
    for i in 0..<size:
      for j in 0..<size:
        k[i*size+j] += s.stiffness/mass*u[i div n][0]*v[i mod n][0]*u[j div n][0]*v[j mod n][0]
  let vectors = symmetricEigen(k, size)
  var order = newSeq[int](size)
  for i in 0..<size: order[i] = i
  order.sort(proc(a, b: int): int = cmp(k[a*size+a], k[b*size+b]))
  result = PlateModes(spec: spec, terms: n)
  let norm = 1.0/sqrt(mass)
  for i in 0..<count:
    let e = order[i]
    result.hertz.add sqrt(max(k[e*size+e], 0.0))/(2.0*PI)
    var c = vectors[e]
    for v in c.mitems: v *= norm
    result.shapes.add c

func shapeAt*(modes: PlateModes, mode: int, x, z: float64): float64 =
  ## Mass-normalized deflection of one mode, kg^-1/2.
  let n = modes.terms
  let u = legendre(n, 2.0*x/modes.spec.width)
  let v = legendre(n, 2.0*z/modes.spec.depth)
  for i in 0..<n:
    for j in 0..<n: result += modes.shapes[mode][i*n+j]*u[i][0]*v[j][0]

func drive*(modes: PlateModes, x, z, newtons, hz: float64, damping = 0.004): Response =
  ## Steady deflection under a sinusoidal force at one point. Damping is the
  ## fraction of critical shared by all modes, above 0.
  if not (hz > 0 and damping > 0): raise newException(ValueError, "Frequency and damping must be positive")
  result = Response(hz: hz)
  let w = 2.0*PI*hz
  for i, f in modes.hertz:
    let m = 2.0*PI*f
    let re = m*m-w*w
    let im = 2.0*damping*max(m, w*0.05)*w
    let push = newtons*modes.shapeAt(i, x, z)/(re*re+im*im)
    result.inPhase.add push*re
    result.quadrature.add -push*im

func amplitudeMap*(modes: PlateModes, response: Response, columns = 129, rows = 129): AmplitudeMap =
  ## Peak deflection over the plate. Still lines are the sand figure.
  if columns < 2 or rows < 2: raise newException(ValueError, "Amplitude map needs two samples per axis")
  let n = modes.terms
  var re, im = newSeq[float64](n*n)
  for i, shape in modes.shapes:
    for j in 0..<n*n:
      re[j] += shape[j]*response.inPhase[i]
      im[j] += shape[j]*response.quadrature[i]
  result = AmplitudeMap(columns: columns, rows: rows, width: modes.spec.width,
                        depth: modes.spec.depth, values: newSeq[float32](columns*rows))
  var across = newSeq[seq[array[3, float64]]](columns)
  for c in 0..<columns: across[c] = legendre(n, 2.0*float64(c)/float64(columns-1)-1.0)
  for r in 0..<rows:
    let v = legendre(n, 2.0*float64(r)/float64(rows-1)-1.0)
    for c in 0..<columns:
      var a, b = 0.0
      for i in 0..<n:
        for j in 0..<n:
          let e = across[c][i][0]*v[j][0]
          a += re[i*n+j]*e
          b += im[i*n+j]*e
      result.values[r*columns+c] = float32(sqrt(a*a+b*b))

func amplitudeAt*(map: AmplitudeMap, x, z: float32): float32 =
  ## Bilinear lookup, metres. Positions beyond the edge use the edge value.
  let u = clamp((x/float32(map.width)+0.5'f32)*float32(map.columns-1), 0'f32, float32(map.columns-1)-1e-3'f32)
  let v = clamp((z/float32(map.depth)+0.5'f32)*float32(map.rows-1), 0'f32, float32(map.rows-1)-1e-3'f32)
  let c = int(u)
  let r = int(v)
  let fu = u-float32(c)
  let fv = v-float32(r)
  let i = r*map.columns+c
  (map.values[i]*(1-fu)+map.values[i+1]*fu)*(1-fv)+
    (map.values[i+map.columns]*(1-fu)+map.values[i+map.columns+1]*fu)*fv

func peak*(map: AmplitudeMap): float32 =
  ## Largest deflection on the grid, metres.
  for v in map.values: result = max(result, v)
