## Voronoi fracture of floating sheets. Geometric clipping in local XZ, then
## planar contacts with a prescribed pilot or a motor under load.
import std/math
import ./surge
export surge

type
  Pair = array[2,float64]
  SheetMask* = proc(x,z: float32): bool {.closure.}
  Shard* = object
    mesh*: Mesh
    x*,z*,radius*,area*: float32
  Floe* = object
    x*,z*,angle*,kick*: float32
    free*: bool
  Body = object
    pose: Floe
    vx,vz,spin: float32
  Strike* = object
    at*: Tick
    position*: Point[World]
    piece*: int
    outward*: Vec3
  Breakup* = ref object
    pieces: seq[Shard]
    poses: seq[seq[Floe]]
    hits: seq[Strike]
    thickness: float32
    delta: int64

func bisect(poly: seq[Pair], a,b: Pair): seq[Pair] =
  let x = b[0]-a[0]
  let z = b[1]-a[1]
  let limit = 0.5*((a[0]+b[0])*x+(a[1]+b[1])*z)
  var prev = poly[^1]
  var dp = x*prev[0]+z*prev[1]-limit
  for p in poly:
    let d = x*p[0]+z*p[1]-limit
    if (d < 0 and dp > 0) or (dp < 0 and d > 0):
      let t = dp/(dp-d)
      result.add [prev[0]+t*(p[0]-prev[0]),prev[1]+t*(p[1]-prev[1])]
    if d <= 0: result.add p
    prev = p
    dp = d

proc fracture*(center: Point[World], width,depth,thickness: Metres, columns,rows: int,
               seed = 127'u32, seam = 0.025'f32): seq[Shard] =
  ## Cut a flat sheet into convex solids with a fractional gap. Cap UVs are
  ## local metres. Pitch the extrusions down by a quarter turn for XZ use.
  let w = width.toFloat64
  let d = depth.toFloat64
  if not (isFinite(center) and w > 0 and d > 0 and isFinite(w) and isFinite(d) and
      columns > 0 and rows > 0 and columns <= 1024 div rows and seam >= 0 and seam < 1):
    raise newException(ValueError,"Invalid sheet size, seam or cell count")
  var sites: seq[Pair]
  for item in scatter(columns*rows,seed):
    sites.add [w*((float64(item.index mod columns)+item.draw(0,0.05,0.95))/float64(columns)-0.5),
               d*((float64(item.index div columns)+item.draw(1,0.05,0.95))/float64(rows)-0.5)]
  for i,a in sites:
    var poly = @[[-w/2,-d/2],[w/2,-d/2],[w/2,d/2],[-w/2,d/2]]
    for j,b in sites:
      if i != j: poly = bisect(poly,a,b)
    var twice, cx, cz: float64
    for k,p in poly:
      let q = poly[(k+1) mod poly.len]
      let cross = p[0]*q[1]-p[1]*q[0]
      twice += cross
      cx += (p[0]+q[0])*cross
      cz += (p[1]+q[1])*cross
    cx /= 3*twice
    cz /= 3*twice
    var outline: seq[array[2,float32]]
    for p in poly:
      outline.add [float32(p[0]-cx)*(1-seam),float32(p[1]-cz)*(1-seam)]
    let area = float32(twice*0.5)*(1-seam)*(1-seam)
    let shape = extrude(outline,thickness)
    let x = center.x+cx.float32
    let z = center.z-cz.float32
    # Preserve undeformed coordinates through fracture for continuous grain.
    for p in shape.vertices: shape.varying.add vec3(x+p.x,p.z,z-p.y)
    result.add Shard(mesh:shape,area:area,radius:sqrt(area/PI.float32),x:x,z:z)

proc solveIce(basin: Basin, driver: Hull, center: Point[World], width,depth,thickness: Metres,
               columns,rows: int, duration: Seconds, seed = 127'u32,
               drag = 1.24'f32, stepTicks = 1000, mask: SheetMask = nil, drive: ptr Drive = nil): Breakup =
  ## Build once before sampling water. Register first-contact impulses in time
  ## order. Store compact transforms so a camera can seek without running a sim.
  if not (stepTicks in 1..48000 and isFinite(drag) and drag >= 0 and
          duration.toFloat32 > 0 and isFinite(duration.toFloat32) and center.y == 0):
    raise newException(ValueError,"Invalid ice timeline")
  var pieces: seq[Shard]
  for piece in fracture(center,width,depth,thickness,columns,rows,seed,seam=0.006):
    if mask == nil or mask(piece.x,piece.z): pieces.add piece
  if pieces.len == 0: raise newException(ValueError,"Mask removed every piece")
  let steps = ceil(duration.toFloat64*48000/stepTicks.float64)
  if steps > float64(4000000 div pieces.len): raise newException(ValueError,"Ice timeline too long")
  result = Breakup(pieces:pieces,thickness:thickness.toFloat32,delta:stepTicks)
  var bodies = newSeq[Body](pieces.len)
  for i,p in pieces: bodies[i].pose = Floe(x:p.x,z:p.z)
  var contacted = newSeq[bool](pieces.len)
  let dt = stepTicks.float32/48000
  let decay = exp(-drag*dt)
  var impulses: seq[tuple[t:Tick, p:Point[World],radius:Metres]]
  for step in 0..int(steps):
    let t = Tick(int64(step)*stepTicks)
    let boat = if drive == nil: driver.at(t) else: drive[].current
    let angle = boat.heading.toRadians.toFloat32
    let c = cos(angle)
    let s = sin(angle)
    for b in bodies.mitems:
      b.pose.x += b.vx*dt
      b.pose.z += b.vz*dt
      b.pose.angle += b.spin*dt
      b.pose.kick = max(0'f32,b.pose.kick-3*dt)
      b.vx *= decay
      b.vz *= decay
      b.spin *= decay
    var load = 0'f32
    if drive != nil:
      for i,b in bodies:
        if contacted[i]: continue
        let dx = b.pose.x-boat.x
        let dz = b.pose.z-boat.z
        let r = driver.beam.toFloat32*0.5'f32+pieces[i].radius
        let lateral = (dx*s+dz*c)/r
        if abs(lateral) >= 1: continue
        let reach = (driver.length.toFloat32*0.5'f32+pieces[i].radius)*sqrt(1-lateral*lateral)
        let gap = dx*c-dz*s-reach
        let intact = if b.pose.free: 0.22'f32 else: 1'f32
        load += intact*drive[].resistance(gap,pieces[i].area,result.thickness)
    for iteration in 0..2:
      for i,b in bodies.mpairs:
        let dx = b.pose.x-boat.x
        let dz = b.pose.z-boat.z
        let x = dx*c-dz*s
        let z = dx*s+dz*c
        let a = driver.length.toFloat32*0.5'f32+pieces[i].radius
        let r = driver.beam.toFloat32*0.5'f32+pieces[i].radius
        if abs(x) >= a or abs(z) >= r: continue
        let edge = sqrt(max(0'f32,1-x*x/(a*a)))*r
        if abs(z) >= edge: continue
        let sign = if z < 0: -1'f32 else: 1'f32
        let shift = sign*(edge-abs(z))
        if not contacted[i]:
          contacted[i] = true
          b.pose.free = true
          b.pose.kick = 1
          let hit = worldPoint(b.pose.x,0,b.pose.z)
          result.hits.add Strike(at:t,position:hit,piece:i,outward:vec3(sign*s,0,sign*c))
          impulses.add (t,hit,metres(pieces[i].radius*1.75'f32))
          b.spin = sign*variation(seed,i).draw(4,0.6,2.6)
          b.vx = 1.25'f32*c+1.95'f32*sign*s
          b.vz = -1.25'f32*s+1.95'f32*sign*c
        b.pose.x += s*shift
        b.pose.z += c*shift
      for i in 0..<bodies.len:
        template a: untyped = bodies[i]
        for j in i+1..<bodies.len:
          template b: untyped = bodies[j]
          if not (a.pose.free or b.pose.free): continue
          let proxy = (pieces[i].radius+pieces[j].radius)*0.94'f32
          let dx = b.pose.x-a.pose.x
          let dz = b.pose.z-a.pose.z
          let d2 = dx*dx+dz*dz
          if d2 >= proxy*proxy or d2 <= 1e-12: continue
          # A pre-cut pair can have overlapping bounding discs at rest.
          # Only new compression can cause it to separate.
          let x0 = pieces[i].x-pieces[j].x
          let z0 = pieces[i].z-pieces[j].z
          let r = min(proxy,sqrt(x0*x0+z0*z0))
          if d2 >= r*r: continue
          let dist = sqrt(d2)
          let move = (r-dist)/dist
          let share = pieces[j].area/(pieces[i].area+pieces[j].area)
          if move > 0.055:
            a.pose.free = true
            b.pose.free = true
          if not (a.pose.free and b.pose.free): continue
          a.pose.x -= dx*move*share
          a.pose.z -= dz*move*share
          b.pose.x += dx*move*(1-share)
          b.pose.z += dz*move*(1-share)
    var frame = newSeq[Floe](bodies.len)
    for i,b in bodies: frame[i] = b.pose
    result.poses.add move(frame)
    if drive != nil: drive[].integrate(t,load,result.hits.len)
  for entry in impulses:
    basin.impact(entry.t,entry.p,entry.radius,metres(0.75))

proc breakIce*(basin: Basin, driver: Hull, center: Point[World], width,depth,thickness: Metres,
               columns,rows: int, duration: Seconds, seed = 127'u32,
               drag = 1.24'f32, stepTicks = 1000, mask: SheetMask = nil): Breakup =
  solveIce(basin,driver,center,width,depth,thickness,columns,rows,duration,seed,drag,stepTicks,mask)

type Transit* = tuple[ship: Hull, ice: Breakup, motion: Journey]

proc crossIce*(basin: Basin, guide: Guide, engine: Motor, length,beam,draft: Metres,
               center: Point[World],width,depth,thickness: Metres,columns,rows:int,duration: Seconds,
               resistanceJm3: float32, compression = metres(0.8), seed = 127'u32,
               drag = 1.24'f32, stepTicks = 500, mask: SheetMask = nil, bubbles = 6'f32): Transit =
  ## Solve contact and propulsion before registering the wake source. The
  ## pilot supplied to water playback has no mutable solver or basin reference.
  var drive = initDrive(guide,engine,resistanceJm3,compression,stepTicks)
  let journey = drive.path
  let ship = vessel(proc(t: Tick): Course = journey.position(t),length,beam,draft,bubbles)
  let ice = solveIce(basin,ship,center,width,depth,thickness,columns,rows,duration,seed,drag,
                     stepTicks,mask,addr drive)
  basin.launch(ship)
  (ship,ice,journey)

func fragments*(sheet: Breakup): int = sheet.pieces.len
iterator strikes*(sheet: Breakup): Strike =
  for hit in sheet.hits: yield hit

func fragment*(sheet: Breakup, i: int, tick: Tick): Floe =
  let t = max(0'i64,int64(tick))
  let k = min(t div sheet.delta,sheet.poses.high.int64).int
  result = sheet.poses[k][i]
  if k < sheet.poses.high:
    let f = float32(t mod sheet.delta)/sheet.delta.float32
    let next = sheet.poses[k+1][i]
    result.x += (next.x-result.x)*f
    result.z += (next.z-result.z)*f
    result.angle += (next.angle-result.angle)*f
    result.kick += (next.kick-result.kick)*f

proc floatSheet*(art: var Sculpture,name: string,sheet: Breakup,water: Water,finish: Finish) =
  if art.tick.int64 != water.tick.int64: raise newException(ValueError,"Mismatched water clock")
  let base = root().child(name,moveBy(0,0,0))
  for i,p in sheet.pieces:
    let f = sheet.fragment(i,water.tick)
    let size = metres(1.65'f32*p.radius)
    let lift = 4*f.kick*(1-f.kick)
    let support = water.afloat(f.x,f.z,size,size,radians(f.angle).toDegrees,metres(0.045+lift*p.radius*0.54))
    if not f.free:
      # Adjacent bonded cells share the same support height at every corner.
      let solid = p.mesh.deform(proc(q:Point[Local],u,v:float32): Point[Local] =
        localPoint(q.x,q.y,q.z+water.heightAt(f.x+q.x,f.z-q.y)))
      assembly art,base:
        part $i,solid,finish,moveBy(f.x,0.045-sheet.thickness*0.5,f.z)*pitch(radians(-Turn/4))
      continue
    let pose = support*roll(radians(lift*sin(i.float32*31)*0.77))*moveBy(0,-sheet.thickness*0.5,0)*pitch(radians(-Turn/4))
    assembly art,base:
      part $i,p.mesh,finish,pose

proc spray*(art: var Sculpture,name:string,sheet:Breakup,water:Water,count = 18, seed = 31'u32) =
  ## Ballistic spray per contact. Cull particles below the moving waterline.
  if art.tick.int64 != water.tick.int64 or count notin 1..256:
    raise newException(ValueError,"Invalid water clock or spray budget")
  let base = root().child(name,moveBy(0,0,0))
  let bead = ball(1,6,4)
  let pearl = enamel(vec3(0.64,0.78,0.85),metal=0.09,roughness=0.14,
                     glow=vec3(0.12,0.16,0.18)).coated(opacity=0.73)
  for hit in sheet.strikes:
    let elapsed = (int64(art.tick)-int64(hit.at)).float32/48000
    if elapsed < 0 or elapsed > 1.15: continue
    let event = base.child($hit.piece,moveBy(0,0,0))
    for item in scatter(count,seed xor uint32(hit.piece)*0x9e3779b9'u32):
      let t = elapsed-item.draw(0,0,0.07)
      if t < 0: continue
      let speed = item.draw(1,1.1,4.7)
      let direction = hit.outward*item.draw(2,1,3.4)+vec3(item.draw(3,-1,2.7),0,item.draw(4,-1,1))
      let p = hit.position.rawVec3+direction*t+vec3(0,0.13+t*(speed-4.905*t),0)
      if p[1] < water.heightAt(p[0],p[2]): continue
      let r = item.draw(5,0.008,0.039)
      let pose = moveBy(p[0],p[1],p[2])*roll(radians(-arctan2(direction[0],speed-9.81*t)))*
                 stretch(r,r*(1.1+0.27*abs(speed-9.81*t)),r)
      assembly art,event:
        part $item.index,bead,pearl,pose

proc splinters*(art: var Sculpture,name:string,sheet:Breakup,water:Water,finish: Finish,
                count = 6, seed = 916'u32) =
  ## Small secondary fragments with ballistic flight and damped lateral drift.
  if art.tick.int64 != water.tick.int64 or count notin 1..64:
    raise newException(ValueError,"Invalid water clock or fragment budget")
  let shard = extrude(@[[-1'f32,-0.3'f32],[0.35'f32,-0.65'f32],[1'f32,0.33'f32],
                        [-0.19'f32,0.67'f32]],metres(0.4))
  for p in shard.vertices: shard.varying.add p.rawVec3
  let base = root().child(name,moveBy(0,0,0))
  for hit in sheet.strikes:
    let t = (int64(art.tick)-int64(hit.at)).float32/48000
    if t < 0: continue
    let event = base.child($hit.piece,moveBy(0,0,0))
    for item in scatter(count,seed xor uint32(hit.piece)*0x9e3779b9'u32):
      let speed = item.draw(1,1.4,4.7)
      let dir = hit.outward*item.draw(2,0.3,3.1)+vec3(item.draw(3,0,3.4),0,item.draw(4,-0.6,0.6))
      let flight = 2*speed/9.81'f32
      let age = min(t,flight)
      let drift = (1-exp(-2.7'f32*(t-age)))/2.7'f32
      let p = hit.position.rawVec3+dir*(age+drift)
      let r = item.draw(5,0.038,0.16)
      let angle = radians(item.draw(6,0,Turn)+5*(age+drift))
      let twist = 4*(age/flight)*(1-age/flight)*item.draw(7,-2,2)
      let support = water.afloat(p[0],p[2],metres(2*r),metres(r),angle.toDegrees,
                           metres(age*(speed-4.905*age)+0.01))
      let pose = support*roll(radians(twist))*pitch(radians(-Turn/4))*stretch(r,r,r)
      assembly art,event:
        part $item.index,shard,finish,pose
