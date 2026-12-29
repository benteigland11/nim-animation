## Coupled hydraulic droplet erosion, thermal talus weathering, D8 drainage flow,
## priority-flood puddle pooling, and capillary soil wetness solver on a 2D elevation grid.
##
## Coordinate frame (Cartesian, right-handed):
## - Origin: corner cell (col = 0, row = 0) of the heightfield grid
## - +X: column index increasing (metres = col * cellSize)
## - +Y: elevation upward (metres)
## - +Z: row index increasing (metres = row * cellSize)
import std/[math, heapqueue]

type
  ErosionConfig* = object
    droplets*: int           ## Number of rain droplets to simulate (0..500000)
    maxSteps*: int           ## Maximum integration steps per droplet (1..256)
    inertia*: float32        ## Droplet direction momentum in [0, 0.95]
    capacityFactor*: float32 ## Sediment carrying capacity multiplier (> 0)
    minSlope*: float32       ## Minimum slope floor for sediment capacity (> 0)
    erodeRate*: float32      ## Hydraulic erosion rate in [0, 1]
    depositRate*: float32    ## Alluvial deposition rate in [0, 1]
    evaporateRate*: float32  ## Per-step water evaporation fraction in (0, 1)
    gravity*: float32        ## Downslope acceleration (m/s^2, > 0)
    brushRadius*: int        ## Erosion brush radius in cells (1..4)
    thermalIters*: int       ## Number of thermal talus relaxation passes (0..200)
    talusAngleDeg*: float32  ## Angle of repose threshold in degrees (15..75)
    thermalRate*: float32    ## Fraction of excess slope slumped per pass in [0, 0.5]
    puddleFill*: float32     ## Fraction of depression volume filled with rainwater in [0, 1]
    capillaryPasses*: int    ## Number of capillary wicking diffusion passes (0..16)
    seed*: uint32            ## Deterministic PRNG seed for droplet placement

  TerrainField* = object
    cols*, rows*: int
    cellSize*: float32
    elevation*: seq[float32]  ## Eroded ground elevation (metres)
    slope*: seq[float32]      ## Surface gradient magnitude |grad h| (rise/run)
    flow*: seq[float32]       ## Log-normalized upstream drainage accumulation in [0, 1]
    sediment*: seq[float32]   ## Net alluvial sediment deposited (metres, >= 0)
    talus*: seq[float32]      ## Cumulative thermal rockfall talus deposited (metres, >= 0)
    waterDepth*: seq[float32] ## Standing rainwater depth in pooled depressions (metres, >= 0)
    wetness*: seq[float32]    ## Surface capillary moisture in [0, 1]

  FloodCell = object
    h: float32
    idx: int

func `<`(a, b: FloodCell): bool {.inline.} =
  a.h < b.h

func defaultErosionConfig*(): ErosionConfig =
  ## Sensible physical defaults for metre-scale realistic ground terrain.
  ErosionConfig(
    droplets: 12000,
    maxSteps: 48,
    inertia: 0.28'f32,
    capacityFactor: 3.8'f32,
    minSlope: 0.012'f32,
    erodeRate: 0.28'f32,
    depositRate: 0.32'f32,
    evaporateRate: 0.025'f32,
    gravity: 9.81'f32,
    brushRadius: 2,
    thermalIters: 16,
    talusAngleDeg: 36.0'f32,
    thermalRate: 0.22'f32,
    puddleFill: 0.85'f32,
    capillaryPasses: 5,
    seed: 1337'u32,
  )

func nextRand(state: var uint32): float32 {.inline.} =
  state = state xor (state shl 13)
  state = state xor (state shr 17)
  state = state xor (state shl 5)
  float32(state shr 8) * (1.0'f32 / 16777216.0'f32)

func sampleField*(data: openArray[float32], cols, rows: int, u, v: float32): float32 =
  ## Bilinearly sample any grid field at normalized coordinates `u, v in [0, 1]`.
  if cols <= 0 or rows <= 0 or data.len < cols * rows:
    raise newException(ValueError, "Invalid grid dimensions for sampleField")
  let fx = clamp(u, 0.0'f32, 1.0'f32) * float32(cols - 1)
  let fy = clamp(v, 0.0'f32, 1.0'f32) * float32(rows - 1)
  let x0 = min(cols - 2, max(0, int(floor(fx))))
  let y0 = min(rows - 2, max(0, int(floor(fy))))
  let x1 = min(cols - 1, x0 + 1)
  let y1 = min(rows - 1, y0 + 1)
  let tx = fx - float32(x0)
  let ty = fy - float32(y0)
  let h00 = data[y0 * cols + x0]
  let h10 = data[y0 * cols + x1]
  let h01 = data[y1 * cols + x0]
  let h11 = data[y1 * cols + x1]
  let a = h00 + (h10 - h00) * tx
  let b = h01 + (h11 - h01) * tx
  a + (b - a) * ty

func sampleHeightGrad(h: openArray[float32], cols, rows: int, px, py: float32): tuple[height, gx, gz: float32] {.inline.} =
  let x0 = min(cols - 2, max(0, int(floor(px))))
  let y0 = min(rows - 2, max(0, int(floor(py))))
  let tx = clamp(px - float32(x0), 0.0'f32, 1.0'f32)
  let ty = clamp(py - float32(y0), 0.0'f32, 1.0'f32)
  let i00 = y0 * cols + x0
  let h00 = h[i00]
  let h10 = h[i00 + 1]
  let h01 = h[i00 + cols]
  let h11 = h[i00 + cols + 1]
  let gx = (h10 - h00) * (1.0'f32 - ty) + (h11 - h01) * ty
  let gz = (h01 - h00) * (1.0'f32 - tx) + (h11 - h10) * tx
  let height = (h00 * (1.0'f32 - tx) + h10 * tx) * (1.0'f32 - ty) +
               (h01 * (1.0'f32 - tx) + h11 * tx) * ty
  (height, gx, gz)

func buildBrush(radius: int): tuple[dx, dz: seq[int], w: seq[float32]] =
  let r = clamp(radius, 1, 4)
  var sumW = 0.0'f32
  for dz in -r..r:
    for dx in -r..r:
      let d = sqrt(float32(dx * dx + dz * dz))
      if d <= float32(r):
        let weight = max(0.0'f32, 1.0'f32 - d / (float32(r) + 0.5'f32))
        result.dx.add dx
        result.dz.add dz
        result.w.add weight
        sumW += weight
  if sumW > 0.0'f32:
    for i in 0..<result.w.len:
      result.w[i] /= sumW

func erodeTerrain*(
    heights: openArray[float32],
    cols: int,
    cellSize = 0.05'f32,
    cfg = defaultErosionConfig(),
    hardness: openArray[float32] = @[],
): TerrainField =
  ## Run coupled hydraulic droplet erosion, thermal talus slumping, D8 drainage flow,
  ## priority-flood puddle pooling, and capillary soil moisture diffusion.
  let n = heights.len
  if cols < 3 or n < 9 or n mod cols != 0:
    raise newException(ValueError, "Expected rectangular grid with cols >= 3 and rows >= 3")
  let rows = n div cols
  if rows < 3:
    raise newException(ValueError, "Expected rows >= 3")
  if not (cellSize > 0.0'f32 and cellSize < Inf):
    raise newException(ValueError, "cellSize must be finite and positive")
  if cfg.droplets < 0 or cfg.maxSteps < 1 or cfg.thermalIters < 0 or cfg.capillaryPasses < 0:
    raise newException(ValueError, "Invalid negative iteration count in ErosionConfig")
  if hardness.len != 0 and hardness.len != n:
    raise newException(ValueError, "hardness length must be 0 or match heights length")
  for v in heights:
    if not (abs(v) < Inf):
      raise newException(ValueError, "heights contains non-finite value")

  var elev = @heights
  var sedAcc = newSeq[float32](n)
  var talusAcc = newSeq[float32](n)
  let brush = buildBrush(cfg.brushRadius)
  var rng = if cfg.seed == 0'u32: 0x9e3779b9'u32 else: cfg.seed

  # 1. Lagrangian hydraulic droplet erosion & alluvial deposition
  for _ in 0..<cfg.droplets:
    var px = 1.0'f32 + nextRand(rng) * float32(cols - 3)
    var py = 1.0'f32 + nextRand(rng) * float32(rows - 3)
    var dirX = 0.0'f32
    var dirZ = 0.0'f32
    var speed = 1.0'f32
    var water = 1.0'f32
    var sediment = 0.0'f32

    for _ in 0..<cfg.maxSteps:
      let ix = int(floor(px))
      let iy = int(floor(py))
      if ix < 1 or ix >= cols - 2 or iy < 1 or iy >= rows - 2: break
      let tx = px - float32(ix)
      let ty = py - float32(iy)
      let g = sampleHeightGrad(elev, cols, rows, px, py)

      dirX = dirX * cfg.inertia - (g.gx / cellSize) * (1.0'f32 - cfg.inertia)
      dirZ = dirZ * cfg.inertia - (g.gz / cellSize) * (1.0'f32 - cfg.inertia)
      let dLen = sqrt(dirX * dirX + dirZ * dirZ)
      if dLen < 1e-6'f32:
        let ang = nextRand(rng) * 2.0'f32 * float32(PI)
        dirX = cos(ang)
        dirZ = sin(ang)
      else:
        dirX /= dLen
        dirZ /= dLen

      let nx = px + dirX
      let ny = py + dirZ
      if nx < 1.0'f32 or nx >= float32(cols - 2) or ny < 1.0'f32 or ny >= float32(rows - 2):
        break

      let gNew = sampleHeightGrad(elev, cols, rows, nx, ny)
      let deltaH = gNew.height - g.height
      let slopeMag = max(-deltaH / cellSize, cfg.minSlope)
      let capacity = slopeMag * speed * water * cfg.capacityFactor * cellSize

      if sediment > capacity or deltaH > 0.0'f32:
        let depositAmt =
          if deltaH > 0.0'f32: min(deltaH, sediment)
          else: (sediment - capacity) * cfg.depositRate
        sediment -= depositAmt
        let i00 = iy * cols + ix
        let w00 = (1.0'f32 - tx) * (1.0'f32 - ty)
        let w10 = tx * (1.0'f32 - ty)
        let w01 = (1.0'f32 - tx) * ty
        let w11 = tx * ty
        elev[i00] += depositAmt * w00
        elev[i00 + 1] += depositAmt * w10
        elev[i00 + cols] += depositAmt * w01
        elev[i00 + cols + 1] += depositAmt * w11
        sedAcc[i00] += depositAmt * w00
        sedAcc[i00 + 1] += depositAmt * w10
        sedAcc[i00 + cols] += depositAmt * w01
        sedAcc[i00 + cols + 1] += depositAmt * w11
      else:
        let rawErode = min((capacity - sediment) * cfg.erodeRate, -deltaH)
        var actualErode = 0.0'f32
        for k in 0..<brush.w.len:
          let bx = ix + brush.dx[k]
          let bz = iy + brush.dz[k]
          if bx >= 0 and bx < cols and bz >= 0 and bz < rows:
            let bi = bz * cols + bx
            let hard = if hardness.len == n: clamp(hardness[bi], 0.0'f32, 0.98'f32) else: 0.0'f32
            let dh = rawErode * brush.w[k] * (1.0'f32 - hard)
            elev[bi] -= dh
            sedAcc[bi] = max(0.0'f32, sedAcc[bi] - dh * 0.5'f32)
            actualErode += dh
        sediment += actualErode

      speed = sqrt(max(0.01'f32, speed * speed - deltaH * cfg.gravity))
      water *= (1.0'f32 - clamp(cfg.evaporateRate, 0.001'f32, 0.5'f32))
      px = nx
      py = ny
      if water < 0.01'f32: break

  # 2. Thermal weathering & angle-of-repose talus slumping
  let talusThresh = tan(clamp(cfg.talusAngleDeg, 10.0'f32, 80.0'f32) * float32(PI) / 180.0'f32) * cellSize
  var nextElev = elev
  const nDx = [-1, 1, 0, 0, -1, 1, -1, 1]
  const nDz = [0, 0, -1, 1, -1, -1, 1, 1]
  const nDist = [1.0'f32, 1.0'f32, 1.0'f32, 1.0'f32, 1.4142135'f32, 1.4142135'f32, 1.4142135'f32, 1.4142135'f32]
  for _ in 0..<cfg.thermalIters:
    for z in 1 ..< rows - 1:
      for x in 1 ..< cols - 1:
        let idx = z * cols + x
        let h0 = elev[idx]
        var maxDiff = 0.0'f32
        var totalExcess = 0.0'f32
        var excess: array[8, float32]
        for k in 0..7:
          let j = (z + nDz[k]) * cols + (x + nDx[k])
          let diff = h0 - elev[j]
          let lim = talusThresh * nDist[k]
          if diff > lim:
            let ex = diff - lim
            excess[k] = ex
            totalExcess += ex
            if diff > maxDiff: maxDiff = diff
        if totalExcess > 1e-7'f32:
          let hard = if hardness.len == n: clamp(hardness[idx], 0.0'f32, 0.95'f32) else: 0.0'f32
          let moveAmt = clamp(cfg.thermalRate, 0.0'f32, 0.45'f32) * (maxDiff - talusThresh) * (1.0'f32 - 0.7'f32 * hard)
          nextElev[idx] -= moveAmt
          for k in 0..7:
            if excess[k] > 0.0'f32:
              let j = (z + nDz[k]) * cols + (x + nDx[k])
              let share = moveAmt * (excess[k] / totalExcess)
              nextElev[j] += share
              talusAcc[j] += share
    elev = nextElev

  # 3. Exact D8 downslope flow accumulation + surface slope gradient
  var slope = newSeq[float32](n)
  var receiver = newSeq[int](n)
  var incoming = newSeq[int8](n)
  var flowCells = newSeq[float32](n)
  for z in 0..<rows:
    for x in 0..<cols:
      let idx = z * cols + x
      flowCells[idx] = 1.0'f32
      let xl = max(0, x - 1)
      let xr = min(cols - 1, x + 1)
      let zd = max(0, z - 1)
      let zu = min(rows - 1, z + 1)
      let gx = (elev[z * cols + xr] - elev[z * cols + xl]) / (float32(max(1, xr - xl)) * cellSize)
      let gz = (elev[zu * cols + x] - elev[zd * cols + x]) / (float32(max(1, zu - zd)) * cellSize)
      slope[idx] = sqrt(gx * gx + gz * gz)

      var bestSlope = 0.0'f32
      var dest = idx
      for k in 0..7:
        let nx = x + nDx[k]
        let nz = z + nDz[k]
        if nx < 0 or nx >= cols or nz < 0 or nz >= rows: continue
        let j = nz * cols + nx
        let s = (elev[idx] - elev[j]) / (nDist[k] * cellSize)
        if s > bestSlope:
          bestSlope = s
          dest = j
      receiver[idx] = dest
      if dest != idx: inc incoming[dest]

  var order = newSeqOfCap[int](n)
  for i in 0..<n:
    if incoming[i] == 0: order.add i
  var head = 0
  while head < order.len:
    let i = order[head]
    inc head
    let j = receiver[i]
    if i != j:
      flowCells[j] += flowCells[i]
      dec incoming[j]
      if incoming[j] == 0: order.add j

  var maxLogFlow = 1e-4'f32
  var flow = newSeq[float32](n)
  for i in 0..<n:
    let lf = ln(flowCells[i])
    flow[i] = lf
    if lf > maxLogFlow: maxLogFlow = lf
  for i in 0..<n:
    flow[i] = clamp(flow[i] / maxLogFlow, 0.0'f32, 1.0'f32)

  # 4. Priority-flood (Barnes et al.) depression filling -> exact standing rainwater puddle depth!
  var waterDepth = newSeq[float32](n)
  if cfg.puddleFill > 0.0'f32:
    var closed = newSeq[bool](n)
    var pq = initHeapQueue[FloodCell]()
    for z in 0..<rows:
      for x in 0..<cols:
        if x == 0 or x == cols - 1 or z == 0 or z == rows - 1:
          let idx = z * cols + x
          closed[idx] = true
          pq.push FloodCell(h: elev[idx], idx: idx)
    while pq.len > 0:
      let cur = pq.pop()
      let cx = cur.idx mod cols
      let cz = cur.idx div cols
      for k in 0..7:
        let nx = cx + nDx[k]
        let nz = cz + nDz[k]
        if nx < 0 or nx >= cols or nz < 0 or nz >= rows: continue
        let j = nz * cols + nx
        if closed[j]: continue
        closed[j] = true
        if elev[j] < cur.h:
          waterDepth[j] = (cur.h - elev[j]) * clamp(cfg.puddleFill, 0.0'f32, 1.0'f32)
          pq.push FloodCell(h: cur.h, idx: j)
        else:
          pq.push FloodCell(h: elev[j], idx: j)

  # 5. Capillary soil moisture & wicking halo around puddles and drainage channels
  var wet = newSeq[float32](n)
  for i in 0..<n:
    let puddleWet = if waterDepth[i] > 0.0005'f32: 1.0'f32 else: 0.0'f32
    let flowWet = pow(flow[i], 1.65'f32) * (1.0'f32 - clamp(slope[i] * 0.45'f32, 0.0'f32, 0.75'f32))
    wet[i] = clamp(max(puddleWet, flowWet * 0.92'f32), 0.0'f32, 1.0'f32)

  var wetTmp = wet
  for _ in 0..<cfg.capillaryPasses:
    for z in 1 ..< rows - 1:
      for x in 1 ..< cols - 1:
        let idx = z * cols + x
        let avg = (wet[idx] * 2.0'f32 + wet[idx - 1] + wet[idx + 1] + wet[idx - cols] + wet[idx + cols]) / 6.0'f32
        let boost = if waterDepth[idx] > 0.0005'f32: 1.0'f32 else: max(wet[idx] * 0.85'f32, avg * 0.94'f32)
        wetTmp[idx] = clamp(boost, 0.0'f32, 1.0'f32)
    wet = wetTmp

  TerrainField(
    cols: cols,
    rows: rows,
    cellSize: cellSize,
    elevation: elev,
    slope: slope,
    flow: flow,
    sediment: sedAcc,
    talus: talusAcc,
    waterDepth: waterDepth,
    wetness: wet,
  )
