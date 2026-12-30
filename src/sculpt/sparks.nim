## Sparks that look like burning metal. Each contact of a fight or a scrape throws
## grains out of the gap between the two bodies, along the slide, at about the speed
## of the rubbing metal. They fly, slow by size, skip off the road, cool from
## yellow-white to dull red, and some burst.
##
## Draw them with `streaks` as a `LinearOverlay`, not as meshes. A grain is far thinner
## than a pixel, so a mesh fat enough to render turns into orange confetti. Each trail is
## as long as the shutter was open, seen through the moving camera, and bends to a V at
## a bounce. Then let them light the scene with `sparkLight`.
import std/[math,algorithm]
import ./director
import ./airflow
import ./rows
import ../../cg/modeling_spark_flight_nim/src/spark_flight_lib as flightLib
export flightLib

type
  Spark* = SparkFlight
  SparkField* = object
    ## Every spark of a scene. Ask for any instant, in any order.
    flights*:seq[SparkFlight] ## In order of birth.
    longest:float32
  SparkEye* = tuple[t:float32,camera:Camera]
    ## Where the lens is at one instant of the exposure, in scene seconds.

func raw(v:Triple):Vec3=vec3(v[0],v[1],v[2])
func triple(v:Vec3):Triple=[v[0],v[1],v[2]]
func smoothstep(a,b,x:float32):float32 {.inline.} = ease(a,b,x)
func lerp(a,b:Vec3,t:float32):Vec3 {.inline.} = a+(b-a)*t

func strike*(spec:SparkSpec,at,normal,slip:Vec3,t,energy,speed:float32,seed:uint32,
             floor= -Inf.float32,lasting=0.045'f32,most=5200,amount=1'f32):seq[SparkFlight] =
  ## One contact. `normal` crosses the gap between the bodies, `slip` is how fast one
  ## slides over the other, `speed` how fast they met, `energy` what was lost in joules.
  if energy<=0 or amount<=0 or lasting<0:return
  let n=unit(normal)
  let side=unit(cross(n,if abs(n[1])<0.9:vec3(0,1,0) else:vec3(1,0,0)))
  let up=cross(side,n)
  let flat=slip-n*dot(slip,n)
  let rub=length(flat)
  # A slide throws everything one way. A square hit squeezes it out all round, in jets.
  let drawn=smoothstep(1.5,6,rub)
  let count=min(most,int(amount*55*pow(energy/1000,0.62)))
  # Hard blows meet over a wide patch, so light escapes round the edges of both bodies.
  let patch=min(1.3'f32,0.05'f32+0.042*sqrt(energy/1000))
  let pace=clamp(max(rub*1.1,speed*0.85),4,32)
  var jets:array[6,tuple[way:Vec3,force:float32]]
  for k in 0..jets.high:
    let r=variation(seed+977,k)
    let a=r.draw(0)*Turn
    let out0=side*cos(a)+up*sin(a)
    let way=if rub<0.05:out0 else:unit(out0*(1-drawn)+unit(flat)*(drawn*1.5+0.001)+out0*(0.16*drawn))
    jets[k]=(way,r.draw(1,0.45,1.15))
  for i in 0..<count:
    let r=variation(seed,i)
    let jet=jets[int(r.draw(0)*0.9999*jets.len.float32)]
    # Most fly close to their jet. A few go anywhere the gap lets them.
    let loose=0.10'f32+0.75*pow(r.draw(1),3)
    let a=r.draw(2)*Turn
    let lift=(if r.draw(3)<0.5: -1'f32 else:1'f32)*r.draw(4,0.02,0.45)*(0.4+loose)
    let way=unit(jet.way+(side*cos(a)+up*sin(a))*loose+n*lift)
    let quick=pace*jet.force*(0.25'f32+0.95*sqrt(r.draw(5)))
    # Dust-fine grains flare and die at the contact. The rare heavy ones cross the street.
    let mm=min(1.5'f32,0.08'f32*pow(max(1e-4'f32,1-r.draw(6)),-0.66))
    # Torn edges go on dripping hot metal for a moment after a hard blow.
    let drip=r.draw(13)<0.10 and energy>2e4
    let when0=if drip:lasting+0.45'f32*r.draw(7)*r.draw(7) else:r.draw(7)*lasting
    let from0=at+(side*(r.draw(8)-0.5)+up*(r.draw(9)-0.5))*(2*patch)+flat*(min(when0,lasting)*0.5)
    var f=spec.launch(t+when0,from0.triple,(way*(if drip:quick*0.22'f32 else:quick)+vec3(0,0.5,0)).triple,mm*0.001,
      floor,seed*31+uint32(i))
    if mm>0.22 and r.draw(10)<0.16:
      let crack=f.life*r.draw(11,0.16,0.5)
      let pieces=spec.burst(f,f.born+crack,3+int(r.draw(12)*5),seed*77+uint32(i)*13,force=2+pace*0.12,floor=floor)
      f.life=crack
      result.add pieces
    result.add f

proc gather*(flights:sink seq[SparkFlight]):SparkField =
  result.flights=flights
  result.flights.sort(proc(a,b:SparkFlight):int=cmp(a.born,b.born))
  for f in result.flights:result.longest=max(result.longest,f.life)

proc sparksFrom*[F](hits:openArray[F],floor=0'f32,spec=sparkSpec(start=1980),least=2500'f32,
                 slowest=2.5'f32,amount=1'f32):SparkField =
  ## Every hard contact of a simulated fight, from `flashes`. Metal on road sparks less
  ## than metal on metal.
  var all:seq[SparkFlight]
  for i,h in hits:
    if h.energy<least or h.speed<slowest:continue
    let road=h.a=="ground" or h.b=="ground"
    all.add spec.strike(h.at,Vec3(h.normal),Vec3(h.slip),h.t,h.energy,h.speed,uint32(i*7919+17),floor,
      amount=amount*(if road:0.3'f32 else:1'f32))
  all.gather

proc sparkStream*(
    pathAt: proc(t: float32): tuple[pos, vel: Vec3],
    t0, t1: float32,
    ratePerSec = 120.0'f32,
    floorY = 0.0'f32,
    seed = 17'u32,
    airflow = newAirflowField(),
    spec = sparkSpec(start = 1980),
    spread = 2.4'f32
): seq[Spark] =
  ## Emit a continuous stream of floor-bouncing, shutter-streakable incandescent sparks
  ## along a moving scrape/contact path `pathAt(t) -> (pos, vel)` over `[t0, t1]`,
  ## advected by `airflow` (`AirflowField`). Pass the result to `gather()` for `streaks`/`sparkLight`.
  if pathAt == nil:
    raise newException(ValueError, "sparkStream requires a non-nil pathAt callback")
  if not (isFinite(t0) and isFinite(t1) and isFinite(ratePerSec) and isFinite(floorY) and isFinite(spread)):
    raise newException(ValueError, "sparkStream requires finite time, rate, floorY, and spread")
  if t1 <= t0 or ratePerSec <= 0'f32:
    return @[]
  let span = t1 - t0
  let count = clamp(int(round(span * ratePerSec)), 1, 50_000)
  result = newSeqOfCap[Spark](count + count div 8)
  for i in 0 ..< count:
    let r = variation(seed, i)
    let tEmit = t0 + span * ((float32(i) + r.draw(0)) / float32(count))
    let sample = pathAt(tEmit)
    let pos = sample.pos
    let vel = sample.vel
    if not (isFinite(pos) and isFinite(vel)): continue
    let spd = length(vel)
    let u = r.draw(1, -1'f32, 1'f32)
    let az = r.draw(2) * Turn
    let h = sqrt(max(0'f32, 1'f32 - u * u))
    let iso = vec3(h * cos(az), abs(u) * 0.75'f32 + 0.15'f32, h * sin(az))
    var eject: Vec3
    if spd > 0.05'f32:
      let dir = vel * (1.0'f32 / spd)
      let side = unit(cross(dir, if abs(dir[1]) < 0.9'f32: vec3(0'f32, 1'f32, 0'f32) else: vec3(1'f32, 0'f32, 0'f32)))
      let up = cross(side, dir)
      let coneR = r.draw(3, 0.12'f32, 0.65'f32)
      let coneDir = unit(dir + (side * cos(az) + up * sin(az)) * coneR + vec3(0'f32, r.draw(5, 0.10'f32, 0.55'f32), 0'f32))
      let launchSpd = spd * r.draw(6, 0.55'f32, 1.35'f32) + spread * r.draw(7, 0.25'f32, 0.85'f32)
      eject = coneDir * launchSpd
    else:
      eject = iso * (spread * r.draw(6, 0.35'f32, 1.25'f32))
    let mm = min(1.35'f32, 0.11'f32 * pow(max(1e-4'f32, 1'f32 - r.draw(4)), -0.58'f32))
    let wind = sampleAirflow(airflow, pos, tEmit)
    let windGain = clamp(0.80'f32 + 0.32'f32 / max(0.20'f32, mm), 0.80'f32, 1.85'f32)
    let v0 = eject + wind * windGain
    let emitPos = vec3(pos[0], max(pos[1], floorY + 0.002'f32), pos[2])
    var f = spec.launch(tEmit, emitPos.triple, v0.triple, mm * 0.001'f32,
                        floor = floorY, seed = seed * 31'u32 + uint32(i))
    if mm > 0.26'f32 and r.draw(8) < 0.10'f32:
      let crack = f.life * r.draw(9, 0.20'f32, 0.52'f32)
      let pieces = spec.burst(f, f.born + crack, 3 + int(r.draw(10) * 4'f32),
                              seed * 77'u32 + uint32(i) * 13'u32, force = 2.0'f32 + spd * 0.12'f32,
                              floor = floorY)
      f.life = crack
      result.add pieces
    result.add f

iterator indices(s:SparkField,open,close:float32):int =
  var lo=0
  var hi=s.flights.len
  while lo<hi:
    let mid=(lo+hi) div 2
    if s.flights[mid].born<open-s.longest:lo=mid+1 else:hi=mid
  for i in lo..<s.flights.len:
    if s.flights[i].born>close:break
    if s.flights[i].born+s.flights[i].life>open:yield i

iterator during*(s:SparkField,open,close:float32):lent SparkFlight =
  ## Sparks seen at any moment between two instants.
  for i in s.indices(open,close):yield s.flights[i]

type
  Glass=object ## The lens at one instant, ready to project.
    eye,ahead,right,up:Vec3
    scale:float32
  Exposed=object ## Everything a trail needs while the shutter is open.
    open,close,w,h,gain,focus,aperture,finest,taper:float32
    glass:seq[Glass]
    stops:seq[float32]
    heat:array[128,Vec3]
  Dot=tuple[x,y,z,wide,light:float32,t:float32]
  Dab=object ## One soft round dot of a trail.
    x,y,z,wide:float32
    light:Vec3
    spark:int32
  Dabs=object
    ## Grown by a worker and read after it has gone, so the memory is C's and not the
    ## worker's own heap.
    at:ptr UncheckedArray[Dab]
    len,cap:int

proc regrow(at:pointer,bytes:csize_t):pointer {.importc:"realloc",header:"<stdlib.h>".}
proc release(at:pointer) {.importc:"free",header:"<stdlib.h>".}

proc add(list:var Dabs,d:Dab) {.raises:[ValueError].} =
  if list.len==list.cap:
    let cap=max(1024,2*list.cap)
    let more=regrow(list.at,csize_t(cap*sizeof(Dab)))
    if more==nil:raise newException(ValueError,"Out of memory for spark trails")
    list.at=cast[ptr UncheckedArray[Dab]](more)
    list.cap=cap
  list.at[list.len]=d
  inc list.len

func through(e:Exposed,c:Glass,p:Vec3):Vec3 =
  let d=p-c.eye
  let z=dot(d,c.ahead)
  if z<0.15:return vec3(0,0,-1)
  vec3(e.w*0.5+dot(d,c.right)*c.scale/z,e.h*0.5-dot(d,c.up)*c.scale/z,z)

func see(e:Exposed,f:SparkFlight,t:float32):Dot =
  let u=clamp((t-e.open)/(e.close-e.open),0'f32,1'f32)*(e.glass.len-1).float32
  let i=min(int(u),e.glass.len-2)
  let k=u-i.float32
  let p=f.position(t).raw
  let (a,b)=(e.through(e.glass[i],p),e.through(e.glass[i+1],p))
  if a[2]<0 or b[2]<0:return (0'f32,0'f32,-1'f32,0'f32,0'f32,t)
  let q=a*(1-k)+b*k
  let scale=e.glass[i].scale*(1-k)+e.glass[i+1].scale*k
  let size=f.radius*scale/q[2]
  let blur=if e.focus<=0 or e.aperture<=0:0'f32 else:e.aperture*abs(1-e.focus/q[2])/e.focus*scale
  (q[0],q[1],q[2],min(40'f32,max(e.finest,size)+blur),PI.float32*size*size,t)

proc trail(e:Exposed,f:SparkFlight,spark:int,stops:var seq[float32],dabs:var Dabs) {.raises:[ValueError].} =
  let a=max(e.open,f.born)
  let b=min(e.close,f.born+f.life)
  if b<=a:return
  stops.setLen(0)
  for t in e.stops:
    if t>a and t<b:stops.add t
  for t in f.turns:
    if t>a and t<b:stops.add t
  stops.add b
  stops.sort
  var was=e.see(f,a)
  for t in stops:
    let now=e.see(f,t)
    let last=was
    was=now
    if last.z<0 or now.z<0 or t-last.t<=0:continue
    let reach=max(last.wide,now.wide)*2.2+1
    if max(last.x,now.x)< -reach or min(last.x,now.x)>e.w+reach or
       max(last.y,now.y)< -reach or min(last.y,now.y)>e.h+reach:continue
    let long=hypot(now.x-last.x,now.y-last.y)
    if long>4*e.w:continue # Passing the lens itself.
    let warm=clamp((f.temperature((last.t+t)*0.5'f32)-900)/12,0'f32,126.99'f32)
    let glow=lerp(e.heat[int(warm)],e.heat[int(warm)+1],warm-floor(warm))*(e.gain*(t-last.t)/(e.close-e.open))
    let n=max(1,int(ceil(long/(0.75'f32*min(last.wide,now.wide)))))
    for i in 0..<n:
      let u=(i.float32+0.5)/n.float32
      # From 0 at the tail to 1 at the head of this spark's own trail.
      let along=(last.t+(t-last.t)*u-a)/(b-a)
      dabs.add Dab(x:last.x+(now.x-last.x)*u,y:last.y+(now.y-last.y)*u,z:last.z+(now.z-last.z)*u,
        wide:max(e.finest*0.8'f32,(last.wide+(now.wide-last.wide)*u)*(1-0.3'f32*e.taper*(1-along))),
        light:glow*((last.light+(now.light-last.light)*u)*(1+e.taper*(2*along-1))/n.float32),spark:spark.int32)

proc streaks*(image:var Image,s:SparkField,eyes:openArray[SparkEye],gain=15000'f32,
              focus=0'f32,aperture=0'f32,finest=0.62'f32,taper=0.8'f32):int {.discardable.} =
  ## Add the light of every trail to a linear picture. `eyes` are the camera at even
  ## instants from shutter open to close, at least two. Light is conserved: a fast spark
  ## is a long faint line and a slow one a short bright line. `gain` is the brightness
  ## of the hottest metal, 1 being about where the film starts to glow. Give `focus` and
  ## `aperture` in metres to throw near sparks out of focus. `taper` fades and thins the
  ## tail of each trail towards its bright head, 0 for an even line. Returns how many
  ## were drawn. Trails, then rows, are shared out over the processor's cores, and the
  ## picture is the same to the last bit however many there are.
  if eyes.len<2 or gain<=0:raise newException(ValueError,"Expected two camera instants and a gain")
  let (open,close)=(eyes[0].t,eyes[^1].t)
  if not (close>open):return
  let (w,h)=(image.width.int,image.height.int)
  if image.depthM.len!=w*h or image.rgba.len!=w*h:raise newException(ValueError,"Expected a linear picture with depth")
  var lit:seq[int]
  for i in s.indices(open,close):lit.add i
  if lit.len==0:return
  var shot=Exposed(open:open,close:close,w:w.float32,h:h.float32,gain:gain,focus:focus,aperture:aperture,
    finest:finest,taper:taper)
  for e in eyes:
    let b=cameraBasis(e.camera)
    if b.issues.len>0:raise newException(ValueError,b.issues[0].message)
    shot.stops.add e.t
    shot.glass.add Glass(eye:e.camera.eye.rawVec3,ahead:b.value.forward.rawVec3,right:b.value.right.rawVec3,
      up:b.value.correctedUp.rawVec3,scale:h.float32/(2*tan(e.camera.vfovRad*0.5'f32)))
  # Glow by temperature, looked up. The exact curve is slow for ten thousand trails.
  for i in 0..shot.heat.high:shot.heat[i]=incandescence(900'f32+i.float32*12).raw
  const hands=12
  var dabs:array[hands,Dabs]
  defer:
    for d in dabs:release(d.at)
  var drawn=newSeq[bool](lit.len)
  # Workers may only follow plain addresses. Counting a reference from two of them breaks it.
  let
    count=lit.len
    seen=cast[ptr UncheckedArray[bool]](addr drawn[0])
    which=cast[ptr UncheckedArray[int]](addr lit[0])
    flights=cast[ptr UncheckedArray[SparkFlight]](unsafeAddr s.flights[0])
    light=cast[ptr UncheckedArray[Vec4]](addr image.rgba[0])
    depth=cast[ptr UncheckedArray[float32]](addr image.depthM[0])
    lens=addr shot
    lists=addr dabs
  # Where a trail runs needs no picture. Each hand keeps its own list, in order.
  acrossRows(hands,proc(first,past:int) {.gcsafe,raises:[ValueError].} =
    var stops:seq[float32]
    for k in first..<past:
      for i in k*count div hands..<(k+1)*count div hands:
        lens[].trail(flights[which[i]],i,stops,lists[][k])
  ,hands,least=1)
  acrossRows(h,proc(first,past:int) {.gcsafe,raises:[ValueError].} =
    var wx = newSeq[float32](256)
    for k in 0..<hands:
      let listLen = lists[][k].len
      let listAt = lists[][k].at
      for i in 0..<listLen:
        let d = listAt[i]
        # A soft round dot whose total is one, whatever its size.
        let r = d.wide * 2.2'f32
        let (y0, y1) = (max(first, int(floor(d.y - r))), min(past - 1, int(ceil(d.y + r))))
        if y0 > y1: continue
        let (x0, x1) = (max(0, int(floor(d.x - r))), min(w - 1, int(ceil(d.x + r))))
        if x0 > x1: continue
        let spanX = x1 - x0 + 1
        if spanX > wx.len: wx.setLen(spanX)
        let sharp = 0.5'f32 / (d.wide * d.wide)
        let share = sharp / PI.float32
        # Separable 2D Gaussian: evaluate 1D exp() O(r) times instead of O(r^2) times.
        for jx in 0..<spanX:
          let dx = float32(x0 + jx) + 0.5'f32 - d.x
          wx[jx] = exp(-dx * dx * sharp)
        var hitAny = false
        for yy in y0..y1:
          let dy = yy.float32 + 0.5'f32 - d.y
          let wy = share * exp(-dy * dy * sharp)
          let r0 = d.light[0] * wy
          let r1 = d.light[1] * wy
          let r2 = d.light[2] * wy
          let rowOff = yy * w
          for jx in 0..<spanX:
            let at = rowOff + x0 + jx
            let behind = depth[at]
            if behind > 0'f32 and d.z > behind * 1.002'f32 + 0.04'f32: continue
            let ex = wx[jx]
            light[at][0] += r0 * ex
            light[at][1] += r1 * ex
            light[at][2] += r2 * ex
            hitAny = true
        if hitAny: seen[d.spark] = true
  )
  for one in drawn:
    if one:inc result

proc sparkLight*(a:var Sculpture,s:SparkField,t:float32,gain=15000'f32,lamps=5,room=1.6'f32,least=0.02'f32) =
  ## The light sparks throw on armour, road and dust: a few lamps the camera cannot see,
  ## where most of the burning metal is at this instant. Use the gain given to `streaks`.
  type Knot=tuple[at,power:Vec3,weight:float32]
  var knots:seq[Knot]
  for f in s.during(t,t):
    if not f.alive(t):continue
    let c=incandescence(f.temperature(t)).raw*(f.radius*f.radius)
    let p=f.position(t).raw
    var home= -1
    for i,k in knots:
      if length(k.at*(1/k.weight)-p)<room:
        home=i
        break
    if home<0:
      if knots.len>=64:continue
      knots.add (vec3(0,0,0),vec3(0,0,0),0'f32)
      home=knots.high
    knots[home].at=knots[home].at+p*c[0]
    knots[home].power=knots[home].power+c
    knots[home].weight+=c[0]
  knots.sort(proc(a,b:Knot):int=cmp(b.weight,a.weight))
  const size=0.16'f32
  for i in 0..<min(lamps,knots.len):
    let glow=knots[i].power*(gain/(size*size))
    if glow[0]<least:break
    let p=knots[i].at*(1/knots[i].weight)
    a.put(root(),"sparkLight" & $i,ball(size,10,6),enamel(vec3(0,0,0),0,0.5,glow=glow).unseenLight,
      moveBy(p[0],max(p[1],size+0.02),p[2]))
