## Evening wind. A cast bronze bell and its silk sail on a mountain terrace.
import std/[math, json]
import sculpt/[cinema, dynamics, surface, foley, groom]
when isMainModule:
  import std/[os, strutils, monotimes, times]
  import sculpt/denoise
import ../../cg/modeling_stopped_pendulum_nim/src/stopped_pendulum_lib

const
  rate = 48000
  frames = 144
  samples = frames * (rate div 24)
  pivot = 0.090
  arm = 0.104
  rim = 0.061
  bead = 0.017
  lip = 0.004
  rod = 0.16'f32
  width = 0.089'f32
  height = 0.233'f32
  cols = 14
  rows = 38
  # Intersection of the clapper path and the Minkowski sum of bead and lip.
  reach = sqrt(rim*rim+pivot*pivot)
  stop = arctan2(rim,pivot)-arccos((arm*arm+reach*reach-(lip+bead)^2)/(2*arm*reach))
  bell = Pendulum(mass:0.019,arm:arm,gravity:9.81,limit:stop,restitution:0.39,damping:2.9)

func gust(t:float64):float64 =
  func pulse(x,w:float64):float64 = exp(-x*x/(w*w))
  0.43*sin(5*t)+3.9*pulse(t-0.99,0.29)-3.1*pulse(t-2.12,0.3)+
    4.7*pulse(t-3.46,0.33)+2.8*pulse(t-4.23,0.16)+0.28*sin(12*t)
func load(t:float64, pose:Swing):float64 =
  # Lumped tangential wind load at the clapper, including sail leverage.
  let rel = gust(t)*cos(pose.angle)-pose.omega*0.24
  0.009*rel*abs(rel)

type Rig = ref object
  insert: bool
  marks: seq[Vec3]
  motion: Motion
  silk: Sheet
  sim: Simulation

func angle(r:Rig,t:Tick):float32 =
  r.motion.poses[clamp(int(t),0,samples-1)].angle.float32
func bar(a:float32):Pose =
  moveBy(0,pivot,0)*roll(radians(a))*moveBy(0,-rod,0)*yaw(radians(0.43))
func anchor(x:float32, r:Rig):PathFn =
  result = func(t:Tick):Point[Local] = apply(bar(r.angle(t)),localPoint(x,0,0))
func wind(p:Point[Local],t:Tick):Direction[Local] =
  let s = int64(t).float64/rate
  let w = gust(s-0.12*p.x)
  localOffset(w.float32,0.12*sin(9*s).float32,
    (-0.85-0.47*sin(12*s+14*p.y)-0.39*abs(w)+0.21*cos(28*s)).float32)

proc rigging():Rig =
  result = Rig(motion:bell.integrateStops(samples,rate,load))
  var m:System
  result.silk = m.cloth(cols,rows,proc(u,v:float32):Point[Local] =
    apply(bar(0),localPoint(width*(u-0.5),-v*height,0.0015*v*sin(Turn*u*2))),
    mass=0.0036,stretch=0.00008,shear=0.0009,flex=0.18)
  for i in 0..cols:
    let x = width*(i.float32/cols.float32-0.5)
    let pin = result.silk.node(i,0)
    m.pin(pin,anchor(x,result))
    for j in 2..rows:
      m.limitSpan(pin,result.silk.node(i,j),metres(height*j.float32/rows.float32*1.01))
  m.airflow(wind)
  result.sim = m.simulate(settings(stepTicks=80, iterations=9, damping=1.8,
    checkpointSteps=120,maxCheckpoints=36),start=Tick(-18000))

func bronze(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let rough = fbm3(q*140,4,32)
  let grit = valueNoise3(q*1950)
  let oxide = ease(0.04,0.49,rough+0.14*grit+0.19*sin(88*q[1]))
  let band = 0.5+0.5*cos(2450*q[1]+4*rough)
  s.dye = lerp(vec3(0.68,0.337,0.108)*(0.85+0.14*band+grit*0.13),vec3(0.036,0.125,0.105),oxide)
  s.metal = 0.94-0.61*oxide
  s.roughness = 0.21+0.42*oxide+0.08*band+0.055*grit
  let n = p.normal.rawVec3
  let (a,b) = tangentFrame(n)
  s.normal = Normal[World](perturbNormal(n,a,b,rough+grit*0.4,grit,0.09))

func brocade(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let u = p.u
  let v = p.v
  let x = u-0.5
  let y = (v-0.57)*height/width
  let r = sqrt(x*x+y*y)
  let phi = arctan2(y,x)
  let edge = min(min(u,1-u),min(v,1-v)*height/width)
  let yarn = 0.64*valueNoise3(vec3(u*83,v*690,0))+0.36*sin(421*v)
  let woven = valueNoise3(vec3(u*214,v*17,0))
  let border = abs(edge-0.038)<0.009 or abs(edge-0.07)<0.003 or abs(edge-0.09)<0.004
  let scallop = abs(sin(8*phi))*0.028
  let petals = abs(r-0.20-0.098*cos(8*phi))<0.009 or r<0.068 or
    abs(r-0.33)<0.006 or abs(r-0.385+scallop)<0.008 or
    (abs(sin(16*phi))<0.12 and r>0.32 and r<0.37)
  let diamonds = abs(abs(x)+abs(abs(y)-0.74)-0.255)<0.012 or
    abs(abs(x)+abs(abs(y)-0.74)-0.185)<0.01
  let gold = border or (edge>0.10 and (petals or diamonds))
  s.dye = (if gold: vec3(0.96,0.59,0.18) else: vec3(0.61,0.017,0.018))*
    (0.82+0.18*yarn+0.14*woven-0.18*pow(cos(u*11-v*4),2))
  if gold:
    s.metal = 0.42
    s.roughness = 0.46
    s.sunScatter = min(s.sunScatter,0.19'f32)
  if edge < 0.017: s.dye = s.dye*0.38'f32

let
  aged = enamel(vec3(0.6,0.3,0.08),0.9,0.32).coated(shader=bronze)
  gold = enamel(vec3(0.81,0.47,0.14),0.94,0.245)
  rope = enamel(vec3(0.125,0.024,0.012),0,0.92,sheen=0.18)
  silk = enamel(vec3(0.6,0.02,0.02),0,0.8,sheen=0.15).backlit(0.51).coated(shader=brocade)
  casting = revolve(@[(0.061'f32,0'f32),(0.062,0.004),(0.059,0.009),
    (0.057,0.015),(0.054,0.026),(0.052,0.058),(0.051,0.065),
    (0.049,0.07),(0.044,0.077),(0.035,0.083),(0.023,0.088),
    (0.011,0.091),(0.008,0.094),(0.003,0.094),(0.003,0.09),
    (0.023,0.084),(0.035,0.079),(0.045,0.071),(0.048,0.063),
    (0.05,0.027),(0.053,0.013),(0.057,0.001),(0.061,0)],128)
  stud = ball(0.002,12,8)
  bob = ball(bead,56,24)
  wire = sweep(proc(u:float32):Point[Local] = localPoint(0,-u*rod,0),0.00135,2,12)
  spar = sweep(proc(u:float32):Point[Local] = localPoint((u-0.5)*(width+0.009),0,0),0.0019,2,12)
  eyelet = torus(0.010,0.0023,40)
  ring = torus(rim,lip,128)
  ropeTwist = sweep(proc(u:float32):Point[Local] =
    localPoint(0.00165*cos(54*Turn*u),0.114+0.38*u,0.00165*sin(54*Turn*u)),0.00156,420,6)

proc embroidery(art:var Sculpture,r:Rig,f:ParticleFrame) =
  # The stitch positions live in the very same UV space as the print.
  # Native curves have a round cross section even at a grazing angle.
  var stitches,flyaways:seq[groom.Strand]
  for i in 0..1:
    for j in 0..<146:
      let u = if i==0:0.037'f32 else:0.963'f32
      let v = 0.016+0.966*j.float32/146
      var stitch = groom.Strand(rRoot:0.00023,rTip:0.00021)
      for k in 0..4:
        let a = k.float32*0.25
        let p = r.silk.pointAt(f,u+0.002*a,v+0.0052*a)
        let right = r.silk.pointAt(f,u+0.005,v+0.0052*a)-p
        let down = r.silk.pointAt(f,u+0.002*a,v+0.0052*a+0.003)-p
        let n = unit(cross(down.rawVec3,right.rawVec3))
        stitch.points.add p.rawVec3+n*(0.00025*sin(PI.float32*a))
      stitches.add stitch
  for b in scatter(420,1920):
    let u = float32(b.index mod 2)
    let v = b.draw(0,0.002,0.985)
    let p = r.silk.pointAt(f,u,v).rawVec3
    let d = unit(p-r.silk.pointAt(f,0.01+u*0.98,v).rawVec3)
    let tangent = unit(r.silk.pointAt(f,u,v+0.008).rawVec3-p)
    let loose = b.draw(1,0.0005,0.0034)
    var thread = groom.Strand(rRoot:0.000074,rTip:0.00005)
    for k in 0..4:
      let a = k.float32*0.25
      thread.points.add p+(d*(0.56*a+0.3*sin(4*a))+tangent*(a*b.draw(3,-1,1))+
        cross(d,tangent)*(b.draw(2,-0.31,0.31)*sin(4*a)))*loose
    flyaways.add thread
  art.put(root(),"stitches",buildCurveMesh(stitches),gold)
  art.put(root(),"flyaways",buildCurveMesh(flyaways),rope)

proc hang(art:var Sculpture, r:Rig,t:Tick,transmit:bool) =
  let mount = root()
  art.put(mount,"body",casting,aged)
  art.put(mount,"lip",ring,gold)
  art.put(mount,"eye",eyelet,aged,moveBy(0,0.103,0)*pitch(radians(1.57)))
  art.put(mount,"link",eyelet,gold,moveBy(0,0.119,0)*roll(radians(1.57)))
  for i in 0..2:
    art.put(mount,"braid" & $i,ropeTwist,rope,yaw(radians(i.float32*Turn/3)))
  for i,p in [(0.058'f32,0.012'f32),(0.0555,0.019),(0.0535,0.031),(0.052,0.056),(0.0516,0.06),(0.046,0.074)]:
    art.put(mount,"fillet" & $i,torus(p[0],0.00094,112,8),gold,moveBy(0,p[1],0))
  for i in 0..<32:
    let a = i.float32*Turn/32
    art.put(mount,"boss" & $i,stud,gold,yaw(radians(a))*moveBy(0,0.043,0.0528))
  let a = r.angle(t)
  let swing = mount.child("swing",moveBy(0,pivot,0)*roll(radians(a)))
  art.put(swing,"rod",wire,gold)
  art.put(swing,"clapper",bob,aged,moveBy(0,-arm,0))
  art.put(mount,"crossbar",spar,gold,bar(a))
  let f = art.solve("sail",r.sim)
  if r.marks.len>0: art.embroidery(r,f)
  var material = silk
  if not transmit: material = material.backlit(0)
  art.put(mount,"silk",r.silk.meshAt(f),material)
  for i in 0..1:
    let edge = sweep(proc(v:float32):Point[Local] = r.silk.pointAt(f,i.float32,v),
      0.00054,rows,6)
    art.put(mount,"hem" & $i,edge,rope)
  for b in scatter(41,57):
    let u = b.index.float32/40
    let endP = r.silk.pointAt(f,u,1)
    let tangent = unit((endP-r.silk.pointAt(f,u,0.97)).rawVec3)
    let d = (tangent+vec3(b.draw(0,-0.11,0.11),-0.7,b.draw(1,-0.21,0.21)))*b.draw(2,0.006,0.011)
    let tassel = sweep(proc(v:float32):Point[Local] =
      endP+Direction[Local](d*v+vec3(0,-0.004,0)*v*v),0.00048,4,5)
    art.put(mount,"fringe" & $b.index,tassel,if b.index mod 5==0:gold else:rope)

const sun = vec3(-0.305,0.121,-1)
func valley(eye:Point[World],ray:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let d = ray.rawVec3
  let y = d[1]
  let h = ease(-0.06,0.32,y)
  let az = d[0]
  const axis = unit(sun)
  let c = max(0'f32,dot(d,axis))
  let glow = vec3(1.8,0.61,0.21)*(0.84*pow(c,22)+1.5*pow(c,180)+4*pow(c,1300))
  let wall = max(0'f32,d[2])
  let sky = lerp(vec3(1.34,0.79,0.52),vec3(0.18,0.36,0.70),h)+glow
  if y > 0.22: return sky
  if d[2] > -0.65:
    return lerp(vec3(0.072,0.054,0.036),sky,ease(-0.21,0.20,y))+
      vec3(1.4,1.19,0.85)*ease(0.51,0.89,wall)*ease(0.3,0.61,abs(az))
  let x = az/(-d[2])
  let far = 0.029+0.081*abs(sin(5*x+1.38))+0.088*fbm3(vec3(x*7,2,3),6)
  let mid = 0.008+0.052*sin(6*x-0.86)+0.048*fbm3(vec3(x*10,4,0),6)
  let near = -0.132+0.074*cos(8*x+2.1)+0.042*fbm3(vec3(x*16,1,0),5)
  let haze = vec3(0.33,0.217,0.165)*pow(c,12)
  if y < near: return vec3(0.014,0.021,0.028)+haze*0.065
  let terrain = vec3(41*x+12*y,y*19,1)
  let gully = fbm3(terrain,4,2)
  let cloudBank = ease(0.16,0.56,fbm3(vec3(13*x,90*y,3),4)+0.02)
  let vapour = vec3(0.19,0.14,0.12)*cloudBank*ease(0.1,-0.04,y)
  let scarp = vec3(0.097,0.081,0.079)*gully
  if y < mid: return vec3(0.038,0.058,0.092)+haze*0.27+vapour*0.7+scarp*0.47+vec3(0.077,0.075,0.081)*ease(mid,mid-0.10,y)
  if y < far:
    return vec3(0.119,0.144,0.199)+haze+scarp+vapour+vec3(0.12,0.11,0.10)*ease(far,far-0.08,y)
  let cloud = fbm3(vec3(x*7,y*43,1),5)
  sky*(0.97-0.47*ease(0.02,0.52,cloud))

let
  lightDot = ball(1,8,5)
  timber = enamel(vec3(0.084,0.046,0.026),0,0.86)
  beam = blockMesh(vec3(1,1,1),metres(0.012))
  lamp = enamel(vec3(0.82,0.38,0.065),0,0.7,glow=vec3(19,6.5,1.3))

# Long-lens background. Roof edges and finials retain actual parallax.
let
  tileRoof = enamel(vec3(0.055,0.069,0.089),0.13,0.56)
  vermilion = enamel(vec3(0.31,0.058,0.021),0,0.68)
  paper = enamel(vec3(0.53,0.31,0.14),0,0.68,glow=vec3(1.65,0.65,0.18))
  hip = patch(48,10,proc(u,v:float32):Point[Local] =
    let a = u*Turn
    let x = cos(a)
    let z = sin(a)
    let radius = (1-v*0.89)/max(abs(x),abs(z))
    localPoint(x*radius,0.092*pow(abs(sin(2*a)),4)*(1-v)+0.065*v+0.34*v*v,-z*radius),true)
  needle = revolve(@[(0.0'f32,0'f32),(0.046,0.01),(0.024,0.51),(0.0,0.93)],12)
  trees = patch(13,32,proc(u,v:float32):Point[Local] =
    let r = (0.24-0.231*v)*(0.64+0.25*cos(Turn*7*v+u*3)+0.4*valueNoise3(vec3(cos(u*Turn)*6,sin(u*Turn)*6,v*33)))
    localPoint(cos(u*Turn)*r,v,-sin(u*Turn)*r),true)
  pine = enamel(vec3(0.038,0.066,0.036),0,0.88)

proc temple*(art:var Sculpture,m:Mount) =
  let base = m.child("temple",moveBy(-2.19,-2.53,-9)*yaw(radians(0.43)))
  art.put(base,"shaft",beam,timber,moveBy(0,0.55,0)*stretch(0.91,1.55,0.91))
  for i in 0..4:
    let scale = 0.76-0.061*i.float32
    let deck = base.child("floor" & $i,moveBy(0,0.85+0.493*i.float32,0)*stretch(scale,scale,scale))
    art.put(deck,"room",beam,vermilion,moveBy(0,-0.285,0)*stretch(1.05,0.75,1.05))
    art.put(deck,"eave",hip,tileRoof)
    art.put(deck,"trim",hip,gold,moveBy(0,-0.03,0)*stretch(0.99,1,0.99))
    art.put(deck,"balcony",beam,timber,moveBy(0,-0.48,0)*stretch(1.37,0.057,1.37))
    for j in 0..3:
      let side = deck.child("side" & $j,yaw(radians(Turn*j.float32/4)))
      for k in 0..4:
        let x = (k.float32-2)*0.18
        art.put(side,"lantern" & $k,beam,paper,moveBy(x,-0.26,0.532)*stretch(0.124,0.246,0.016))
        art.put(side,"post" & $k,beam,vermilion,moveBy(x*1.38,-0.225,0.627)*stretch(0.043,0.52,0.043))
  art.put(base,"spire",needle,aged,moveBy(0,2.92,0))
  for i in 0..7:
    art.put(base,"tier" & $i,lightDot,gold,moveBy(0,3.08+i.float32*0.062,0)*stretch(0.078-i.float32*0.006,0.022,0.078-i.float32*0.006))

proc terrace(art:var Sculpture, villageLights:bool) =
  let m = root().child("terrace",moveBy(0,0,0))
  art.temple(m)
  art.put(m,"sill",beam,timber,moveBy(0,-0.58,-1.3)*stretch(4,0.055,0.15))
  for i in 0..10:
    art.put(m,"rail" & $i,beam,timber,moveBy(i.float32*0.27-1.35,-0.947,-1.3)*stretch(0.055,0.73,0.055))
  for b in scatter(125,81):
    let x = b.draw(0,-5.7,3.5)
    let dist = b.draw(1,5.5,8.6)
    let y = -1.91+0.54*cos(x*1.6+3.1)+b.draw(2,-0.30,0.26)
    let h = b.draw(3,0.51,1.11)
    art.put(m,"cedar" & $b.index,trees,pine,moveBy(x,y,-dist)*stretch(h,h,h))
  # These distant lights sit against the evening valley only.
  if not villageLights: return
  for b in scatter(49,847):
    let x = b.draw(0,-0.52,0.49)
    let dist = b.draw(1,11,31)
    let h = -0.146+0.044*cos(9*x+2.1)+b.draw(2,-0.057,0.016)
    let sz = b.draw(3,0.001,0.0026)*dist
    let village = m.child("house" & $b.index,moveBy(x*dist,h*dist,-dist))
    art.put(village,"roof",hip,tileRoof,moveBy(0,0.075,0)*stretch(0.38,0.38,0.38))
    art.put(village,"house",beam,timber,moveBy(0,-0.078,0)*stretch(0.47,0.3,0.3))
    for i in 0..2:
      art.put(village,"window" & $i,lightDot,if b.index mod 5==0:lamp else:paper,
        moveBy((i.float32-1)*0.118,0,0.158)*stretch(sz,sz,sz))

let
  blade = patch(6,12,proc(u,v:float32):Point[Local] =
    let x = (u-0.5)*0.029*pow(0.003+sin(v*3.14159),0.81)
    localPoint(x,-0.058*v,0.011*v*v-0.23*abs(x)+0.001*sin(25*v)*x/0.008))
proc bough(art:var Sculpture,t:Tick) =
  let s = int64(t).float32/48000
  let phase = gust(s.float64).float32
  let m = root().child("maple",moveBy(0.155,0.097,0.136))
  for j in 0..2:
    let shoot = m.child("twig" & $j,moveBy(0.072*j.float32,0.031*j.float32,0)*
      roll(radians(-0.47+0.34*j.float32+0.042*phase)))
    let branch = sweep(proc(u:float32):Point[Local] =
      localPoint(0.16*u,0.007+0.14*u+0.011*sin(6*u),-0.043*u),
      proc(u:float32):float32 = 0.001+0.003*u,14,7)
    art.put(shoot,"stem",branch,timber)
    for l in scatter(21,uint32(350+j)):
      let u = l.draw(0,0.01,0.93)
      let x = l.draw(1,-0.84,0.85)
      let size = l.draw(2,0.58,1.25)
      let pose = moveBy(0.16*u,0.007+0.14*u+0.011*sin(6*u),-0.043*u)*
        roll(radians(x+0.07*phase+0.13*sin(s*7+16*u)))*
        yaw(radians(l.draw(3,-1.9,1.9)))*pitch(radians(l.draw(5,-1.4,1.3)+0.11*phase))*stretch(size,size,size)
      let dye = lerp(vec3(0.68,0.092,0.014),vec3(0.66,0.36,0.028),l.draw(4))
      art.put(shoot,"leaf" & $l.index,blade,enamel(dye*l.draw(6,0.28,1),0,0.82).backlit(0.48),pose)

proc followSilk(r:Rig) =
  # A symmetric smoothing window avoids lag and permits nonsequential renders.
  var marks:seq[Vec3]
  for i in countup(0,samples-1,400):
    let state = r.sim.sample(Tick(i))
    marks.add r.silk.pointAt(state,0.5,0.57).rawVec3
  for i in 0..<marks.len:
    var centre:Vec3
    var total = 0'f32
    for j in -18..18:
      let weight = 0.5+0.5*cos(PI.float32*j.float32/19)
      centre = centre+marks[clamp(i+j,0,marks.high)]*weight
      total += weight
    r.marks.add centre*(1/total)

func closeCamera(r:Rig,t:Tick):tuple[eye,target:Point[World]] =
  let key = clamp(int(t).float32/400,0'f32,r.marks.high.float32)
  let i = int(key)
  let point = lerp(r.marks[i],r.marks[min(i+1,r.marks.high)],key-i.float32)
  let sec = int64(t).float32/48000
  let distance = 0.39+0.36*ease(0.35,1.03,sec)-0.37*ease(4.38,6,sec)
  let yawAngle = 0.51-0.22*ease(0,6,sec)
  let offset = vec3(sin(yawAngle),-0.24,cos(yawAngle))*distance
  let aim = point+vec3(0.021,0.01+0.019*ease(0.1,1,sec),0)
  (Point[World](aim+offset),Point[World](aim))

func camera(r:Rig,t:Tick):tuple[eye,target:Point[World]] =
  if r.insert:
    let phase = ease(1.50,2.75,int64(t).float32/rate)
    let p = worldPoint(-0.010-0.018*phase,-0.010,0.006)
    return (p+worldDirection(0.121-0.055*phase,-0.096,0.262-0.045*phase),p)
  if r.marks.len>0: return r.closeCamera(t)
  let sec = int64(t).float32/48000
  let travel = ease(0,6.4,sec)
  let dolly = ease(0.14,4.95,sec)
  (worldPoint(0.046-0.090*travel,-0.012-0.102*dolly,0.82+0.81*dolly),
   worldPoint(-0.060-0.022*dolly,0.002-0.116*dolly,0))

func clapper(r:Rig,t:Tick):Point[World] =
  let a = r.angle(t)
  worldPoint(arm*sin(a),pivot-arm*cos(a),0)

proc setupCamera(r:Rig,t:Tick):Exposure =
  let (eye,at) = r.camera(t)
  result = composeShot(t,eye,at)
  let depth = dot(unit((at-eye).rawVec3),(worldPoint(0,at.y,0.026)-eye).rawVec3)
  if r.insert:
    let focus = dot(unit((at-eye).rawVec3),(r.clapper(t)-eye).rawVec3)-bead*0.65
    result.photograph(lens(51,18,9.5),metres(focus))
  elif r.marks.len>0:
    let mark = r.silk.pointAt(r.sim.sample(t),0.5,0.57)
    let focus = dot(unit((at-eye).rawVec3),(Point[World](mark.rawVec3)-eye).rawVec3)
    result.photograph(lens(51,18,8),metres(focus))
  else:
    result.photograph(lens(51,18,6.3),metres(depth))

proc landmarks(r:Rig,t:Tick):tuple[camera:Camera,marks:seq[Point[World]]] =
  result.camera = r.setupCamera(t).art.camera
  if r.insert:
    result.marks = @[r.clapper(t),worldPoint(-rim,0,0),worldPoint(0,0,rim)]
    return
  let state = r.sim.sample(t)
  for row in 0..4:
    for col in 0..2:
      result.marks.add Point[World](r.silk.pointAt(state,col.float32/2,row.float32/4).rawVec3)

proc compose(r:Rig,t:Tick,transmit:bool,villageLights=true):Exposure =
  result = r.setupCamera(t)
  result.art.hang(r,t,transmit)
  result.art.terrace(villageLights)
  result.art.bough(t)
  result.light.illuminate(sunlight(Direction[World](sun),vec3(5.6,3.1,1.55),degrees(1.0)),valley,1)
  result.light.extinction = vec3(0.014,0.017,0.024)
  result.light.hazeStart = 4
  result.light.film = fmAgXPunchy
  result.light.bloom = 0.072
  result.light.vignette = 0.36
  result.light.exposure = if r.insert: 1.46 else: 1.09
  result.light.halation = 0.06

proc terraceShot*():Composition =
  ## Keep a single simulated rig alive across frames when relighting this set.
  let r = rigging()
  result = proc(t:Tick):Exposure = r.compose(t,true,villageLights=false)

proc events(r:Rig):JsonNode =
  var stage = soundStage(Tick(samples))
  for e in r.motion.strikes:
    if e.impulse < 0.001: continue
    let t = Tick(e.sample)
    let (eye,at) = r.camera(t)
    stage.impact("bronze",t,e.impulse.float32,listener(eye,at),worldPoint(e.side.float32*rim,0,0))
  for i in countup(0,samples-1,400):
    let t = Tick(i)
    let state = r.sim.sample(t)
    let tip = r.silk.node(cols div 2,rows)
    let (eye,at) = r.camera(t)
    let mic = listener(eye,at)
    stage.control("silk",t,length(state.velocities[int(tip)]),mic,Point[World](state.position(tip).rawVec3))
    stage.control("wind",t,abs(gust(i.float64/rate)).float32,mic,eye)
  stage.cueSheet()

when isMainModule:
  let args = commandLineParams()
  if args.len<2: quit "bell directory events | bell directory width spp slices frame... [--opaque] [--detail|--insert] [--fixed|--schedule]"
  createDir(args[0])
  let r = rigging()
  r.insert = "--insert" in args
  if r.insert and "--detail" in args: quit "Choose one camera"
  if "--detail" in args: r.followSilk()
  if args[1]=="events":
    let score = r.events()
    # Verify every retained strike against the geometry sent to the renderer.
    for hit in score["impacts"]:
      let a = r.angle(Tick(hit["tick"].getInt)).float64
      let gap = hypot(arm*sin(abs(a))-rim,pivot-arm*cos(a))-bead-lip
      doAssert abs(gap)<1e-7
    writeFile(args[0]/"events.json",$score)
    echo score["impacts"]
  else:
    let width = args[1].parseInt
    let shutter = if r.insert: degrees(90) else: degrees(162)
    let cfg = take(width,args[2].parseInt,10,args[3].parseInt,height=width*9 div 16,shutter=shutter)
    let transmit = "--opaque" notin args
    let shot:Composition = proc(t:Tick):Exposure = r.compose(t,transmit)
    let probe:MotionProbe = proc(t:Tick):tuple[camera:Camera,marks:seq[Point[World]]] = r.landmarks(t)
    var linearPath = ""
    let clean:LinearFinish = proc(img:var Image,g:Guides) =
      for c in img.rgba.mitems:
        for k in 0..2: c[k] = min(40'f32,c[k])
      img.denoise(g)
    for arg in args[4..^1]:
      if arg.startsWith("--"):continue
      let f = arg.parseInt
      if f notin 0..<frames: quit "Expected a frame in 0..143"
      if "--linear" in args: linearPath = args[0]/(align($f,4,'0') & ".lin")
      let then = getMonoTime()
      let exposure = if "--fixed" in args: cfg
                     else: cfg.adaptShutter(f,probe,2.4,max(cfg.slices,min(12,cfg.samples*cfg.slices div 2)))
      if "--schedule" in args:
        echo f," ",exposure.slices," ",exposure.samples
        continue
      let image = expose(shot,f,exposure,finish=clean,linearPath=linearPath)
      image.writeFrame(args[0]/align($f,4,'0'))
      echo f," ",(getMonoTime()-then).inMilliseconds," ms ", image.faces," tris ",exposure.slices," slices"
