## Meridian. One linear drive, twelve shutters, two suspended silks.
## The only scene import is the public Sculpt interface.
import std/math
import sculpt

const
  axisY = 4.35'f32
  faceOut = radians(Turn/4)
  cols = 16
  rows = 39
  travelLimit = 2.96'f32
  blue = vec3(0.026,0.076,0.093)
  ember = vec3(1,0.39,0.081)
  black = vec3(0.001,0.001,0.002)

score bell:
  unlock = seconds(0.18)
  release = unlock + seconds(1.21)

type Vault* = object
  motion*: Journey
  lift*, flash*, clear*: Trigger
  silk*: array[2,Sheet]
  sim*: Simulation

func groove(d:Metres):Course = course(d.toFloat32,0)
func engage(t:Tick,p:RunningState):float32 =
  if int64(t) < int64(bell.release.tick) or p.distance > metres(2.67): 0 else: 1

func gust(flash,clear:Trigger,t:Tick):float32 =
  flash.fade(t,seconds(0.55))*(1-0.78'f32*flash.fade(t,seconds(2.52)))*(1-clear.fade(t,seconds(1.35)))

proc prepare*(loadN = 190'f32):Vault =
  # The earlier hull drive now moves the rack. Constant friction and an end brake.
  var motorRack = initDrive(groove,motor(520,1130,720,0,engage),0,metres(1),500)
  for i in 0..768:
    let brake = if motorRack.current.x >= 2.67: 870'f32 else: 0'f32
    motorRack.integrate(Tick(i*500),loadN+brake,0)
  let run = motorRack.path
  observe gate,run.states,s:
    lift = s.speedMps > 0.065
    flash = sustained(seconds(0.04),s.distance > metres(0.27))
    clear = s.distance > metres(2.68)
  result.motion = run
  result.lift = gate.lift
  result.flash = gate.flash
  result.clear = gate.clear
  var model:System
  for side in 0..1:
    let cx = 4.86'f32*(2*side-1).float32
    let sheet = model.cloth(cols,rows,proc(u,v:float32):Point[Local] =
      let scallop = 0.095'f32*cos(u*Turn*3.5+cx)
      localPoint(cx+1.64*(u-0.5),7.85-v*(5.65+0.73*(1-abs(2*u-1))),1.85+scallop),
      mass=3.4,stretch=1e-6,shear=0.000006,flex=0.006)
    for i in 0..cols:
      let anchor = sheet.node(i,0)
      model.pin(anchor)
      let span = 5.65'f32+0.73'f32*(1-abs(2*i.float32/cols.float32-1))
      for j in 2..rows:
        model.limitSpan(anchor,sheet.node(i,j),metres(span*j.float32/rows.float32*1.004))
    result.silk[side] = sheet
  let flash = gate.flash
  let clear = gate.clear
  model.ground(localPoint(0,0,0.96),localOffset(0,0,1))
  for side in [-1,1]:
    model.ground(localPoint(side.float32*5.83,0,0),localOffset(-side.float32,0,0))
  model.airflow(proc(p:Point[Local],t:Tick):Direction[Local] =
    let age = float32(int64(t))/48000
    let push = gust(flash,clear,t)
    let wave = sin(p.x*1.9+age*5.4-p.y*1.45)
    localOffset(push*(p.x*0.084+wave*0.72),push*(0.36+wave),0.34+push*(4.35+wave*1.78)))
  result.sim = model.simulate(settings(stepTicks=160,iterations=13,damping=1.5,
    checkpointSteps=60,maxCheckpoints=45),start=Tick(-12000))

func ageMetal(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let a = noise3(q*6+vec3(4,1,2))
  let b = noise3(q*47)
  let grit = noise3(q*332)
  let oxide = ease(0.58,0.76,0.57*a+0.29*b+0.14*grit)
  s.dye = s.dye*((0.48+0.68*b+0.49*grit)*(1-oxide))+vec3(0.018,0.108,0.089)*oxide
  s.roughness = 0.21+0.17*grit+0.36*oxide
  s.normal = Normal[World](p.normal.rawVec3+vec3(b-0.5,grit-0.5,a-0.5)*0.061)

func basalt(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.position.rawVec3
  let a = noise3(q*3.4)
  let b = noise3(q*38)
  let vein = ease(0.88,0.99,cos(q[0]*3+q[1]*6+q[2]*1.7+9*a+b))
  s.dye = s.dye*(0.48+0.61*a+0.55*b+0.32*vein)
  s.normal = Normal[World](p.normal.rawVec3+vec3(b-0.5,a-0.5,vein-0.4)*0.094)

func sunSilk(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let x = p.u-0.5'f32
  let y = (p.v-0.42'f32)*3.55'f32
  let r = sqrt(x*x+y*y)
  let a = arctan2(y,x)
  let star = cos(a*16)
  let rim = min(p.u,1-p.u)
  let border = abs(rim-0.047)<0.013 or abs(rim-0.074)<0.004 or abs(p.v-0.958)<0.004
  let disc = abs(r-0.169)<0.015 or abs(r-0.125)<0.006 or
    (r < 0.25+0.09*cos(a*8) and r>0.19 and star>0.38) or
    (abs(x)<0.009 and r>0.28 and abs(y)<1.2) or abs(abs(x)+abs(abs(y)-0.73)-0.11)<0.011
  let gold = border or disc
  let dye = if gold: vec3(0.98,0.55,0.145) else: vec3(0.61,0.014,0.018)
  let fiber = 0.86'f32+0.14'f32*sin(p.u*356)*cos(1380*p.v)
  s.dye = dye*fiber
  s.emission = dye*(0.023+0.035*(1-p.facing))
  s.metal = if gold: 0.32 else: 0.02

let
  gold = enamel(vec3(0.84,0.436,0.125),0.78,0.29).coated(shader=ageMetal)
  bronze = enamel(vec3(0.29,0.105,0.032),0.62,0.32).coated(shader=ageMetal)
  teal = enamel(blue,0.37,0.35).coated(shader=ageMetal)
  iron = enamel(vec3(0.032,0.024,0.027),0.78,0.37)
  stone = enamel(vec3(0.113,0.141,0.155),0.09,0.64).coated(shader=basalt)
  floorStone = enamel(vec3(0.047,0.061,0.072),0.17,0.26,coat=0.27).coated(shader=basalt)
  silk = enamel(blue,0.05,0.7).coated(shader=sunSilk)
  cube = blockMesh()
  bead = ball(0.046,12,7)
  blade = extrude(@[[0'f32,0'f32],[4.4'f32*tan(Turn/24),4.4'f32],
                    [-4.4'f32*tan(Turn/24),4.4'f32]],metres(0.11))
  spear = extrude(@[[0'f32,-0.51'f32],[0.114'f32,0.04'f32],[0'f32,0.29'f32],
                    [-0.114'f32,0.04'f32]],metres(0.047))
  lockBlock = blockMesh(vec3(0.39,0.77,0.18),metres(0.046))
  stud = blockMesh(vec3(0.106,0.23,0.14),metres(0.013),1)

func place(x,y,z,sx,sy,sz:float32):Pose = moveBy(x,y,z)*stretch(sx,sy,sz)
func spoke(i,n:int):Pose = roll(radians(Turn*i.float32/n.float32))
func dial(z:float32):Pose = moveBy(0,0,z)*pitch(faceOut)
proc lip(inner,outer,depth:float32):Mesh =
  let bevel = min(0.037'f32,(outer-inner)*0.21'f32)
  revolve(@[(inner,0'f32),(inner,depth-bevel),(inner+bevel,depth),
            (outer-bevel,depth),(outer,depth-bevel),(outer,0'f32)],160)

proc clockwork(art:var Sculpture,v:Vault,t:Tick) =
  let time = bell.unlock.age(t).toFloat32
  let rack = min(travelLimit,v.motion.at(t).distance.toFloat32)
  let unlocked = ease(0,1.21,time)
  let hot = enamel(black,glow=ember*(0.04+3.9*unlocked*(1-0.82*v.flash.fade(t,seconds(1.69)))))
  let ring = root().child("gate",moveBy(0,axisY,0))
  let cam = ring.child("cam",roll(radians(-0.55*unlocked-0.54*rack)))
  let dialMark = blockMesh(vec3(0.023,0.144,0.026),metres(0.005),1)
  let button = torus(0.118,0.022,32,7)
  let track = torus(0.26,0.026,48,7)
  assembly art,ring:
    part "wall",lip(3.04,24,0.22),stone,dial(0.12)
    part "archivolt",lip(4.12,4.28,0.081),bronze,dial(0.345)
    part "inlay",torus(4.39,0.019,160,6),gold,dial(0.362)
    part "frieze",torus(5.73,0.12,160,8),iron,dial(0.361)
    repeatAlong "ray",96,i,spoke(i,96):
      part "filigree",cube,bronze,place(0,4.996,0.371,0.031,1.23,0.046)
      part "pearl",bead,gold,moveBy(0,4.195,0.434)
    repeatAlong "point",24,j,spoke(j,24):
      part "finial",spear,gold,place(0,4.72,0.403,0.72,1.7,0.7)
    part "arch",lip(2.94,3.94,0.31),iron,dial(0.16)
    part "bezel",lip(2.86,3.055,0.48),gold,dial(0.13)
    part "fillet",torus(2.89,0.027,160),hot,dial(0.619)
    part "rim",torus(3.81,0.125,160),bronze,dial(0.46)
    part "outer",torus(3.97,0.031,160),gold,dial(0.39)
    group "iris",roll(radians(rack*0.39)):
      repeatAlong "leaf",12,i,spoke(i,12)*moveBy(1.09*rack,0,0):
        part "plate",blade,teal
        part "spine",cube,gold,roll(radians(Turn/24))*place(0.032,1.74,0.135,0.039,3.19,0.042)
        part "needle",spear,bronze,place(0,1.76,0.121,1.6,2.56,1)
        part "eye",button,gold,moveBy(0,1.89,0.184)*pitch(faceOut)
        part "pin",bead,hot,moveBy(0,1.89,0.189)
    repeatAlong "keeper",12,i,spoke(i,12)*moveBy(0,3.45+0.39*unlocked,0.759):
      part "slide",lockBlock,bronze
      part "rib",spear,gold,moveBy(0,-0.065,0.094)
      part "collar",button,iron,dial(0.166)
      part "seal",bead,hot,place(0,0,0.18,1.61,1.61,0.64)
      part "tail",cube,gold,place(0,0.48,0,0.08,0.24,0.107)
  assembly art,cam:
    part "race",lip(3.08,3.59,0.114),bronze,dial(0.48)
    part "stripe",torus(3.36,0.021,160),gold,dial(0.6)
    repeatAlong "index",144,j,spoke(j,144):
      part "mark",dialMark,gold,place(0,3.225,0.612,1,(if j mod 3==0:1.62 else:0.73),1)
      part "tooth",stud,gold,moveBy(0,3.63,0.508)
    repeatAlong "wheel",12,i,spoke(i,12)*moveBy(0,3.45,0.601)*roll(radians(6*unlocked+3*rack)):
      part "hoop",track,gold,dial(0.017)
      part "bearing",button,iron,dial(0.013)
      repeatAlong "bar",6,j,spoke(j,6):
        part "rod",cube,gold,place(0,0.161,0.02,0.043,0.193,0.034)
      part "axle",bead,gold,moveBy(0,0,0.029)

proc sanctuary(art:var Sculpture,v:Vault,t:Tick) =
  let floorTile = blockMesh(vec3(1.985,0.22,1.383),metres(0.015),1)
  let pier = blockMesh(vec3(1.5,11,1.55),metres(0.086))
  let pillar = revolve(@[(0.88'f32,0'f32),(0.88'f32,0.28'f32),(0.64'f32,0.41'f32),
                         (0.64'f32,0.78'f32),(0.48'f32,0.93'f32),(0.445'f32,9'f32)],32)
  let binding = torus(0.509,0.054,32,8)
  let light = enamel(black,glow=ember*3.1)
  let clip = torus(0.108,0.018,18,6)
  assembly art,root():
    part "subfloor",cube,iron,place(0,-0.21,8,30,0.26,20)
    repeatAlong "aisle",11,i,moveBy((i.float32-5)*2,0,0):
      repeatAlong "tile",14,j,moveBy(0,-0.11,0.7+1.4*j.float32):
        part "stone",floorTile,floorStone
    repeatAlong "step",3,i,moveBy(0,0.095+i.float32*0.19,1.05-i.float32*0.33):
      part "riser",cube,stone,stretch(7.18-i.float32*0.59,0.188,2.12)
      part "line",cube,gold,place(0,0.055,1.067,7.18-i.float32*0.59,0.024,0.018)
    repeatAlong "side",2,i,moveBy((2*i-1).float32*2.02,0,0):
      part "guide",cube,gold,place(0,0.003,10,0.048,0.009,16)
      part "thread",cube,bronze,place(0.093*(2*i-1).float32,0.004,10,0.015,0.009,16)
    repeatAlong "arcade",2,i,moveBy((2*i-1).float32*6.55,0,0):
      part "lintel",pier,stone,moveBy(0,5.5,1.05)
      repeatAlong "column",5,j,moveBy(0,0,2.1+3.43*j.float32):
        part "shaft",pillar,stone
        part "collar",binding,gold,moveBy(0,0.96,0)
        part "crown",binding,bronze,moveBy(0,7.52,0)
        radial "cane",12,k:
          part "reed",cube,bronze,place(0,4.25,0.471,0.061,6.46,0.061)
        part "sconce",cube,light,place(0,2.15,0.555,0.059,1.57,0.066)
  let f = art.solve("standards",v.sim)
  for i,sheet in v.silk:
    let x = (2*i-1).float32*4.86
    let flag = sheet.meshAt(f)
    let pole = sweep(proc(u:float32):Point[Local]=localPoint(x+2.4*(u-0.5),7.96,1.85),0.046,2,12)
    assembly art,root():
      group "banner" & $i,moveBy(0,0,0):
        part "silk",flag,silk
        part "bar",pole,gold
        repeatAlong "hook",9,k,moveBy(x+1.64*(k.float32/8-0.5),7.934,1.85):
          part "loop",clip,bronze,roll(faceOut)
    for j in 0..1:
      let braid = sweep(proc(u:float32):Point[Local]=sheet.pointAt(f,j.float32,u),0.012,rows,6)
      assembly art,root():
        part "edge" & $i & $j,braid,gold

func corona(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.position.rawVec3
  let x = q[0]
  let y = q[1]-axisY-0.285'f32
  let a = arctan2(y,x)
  let r = sqrt(x*x+y*y)
  let t = int64(p.tick).float32/48000
  let n = vec3(cos(a),sin(a),t*0.057)
  let streaks = noise3(n*14)+0.45*noise3(n*53)+0.26*noise3(n*128)
  let clouds = noise3(q*1.56+vec3(t*0.17,0,0))+noise3(q*4.42)*0.42
  let g = max(0'f32,r-1.63'f32)
  let glow = exp(-g*2.7)*(0.44+1.49*streaks*streaks)*(0.38+clouds)
  let hot = exp(-g*16)*8.9
  s.emission = vec3(0.052,0.032,0.045)*clouds+vec3(1,0.295,0.04)*glow+vec3(1,0.69,0.27)*hot

proc exposeVault*(v:Vault,t:Tick,detail:bool):Exposure =
  let sec = float32(int64(t))/48000
  let phase = v.lift.fade(t,seconds(6.38))
  let touch = v.flash.fade(t,seconds(0.55))
  let totality = v.clear.fade(t,seconds(2.19))
  let power = touch*(1-0.985*totality)
  if detail:
    result = composeShot(t,worldPoint(-4.04+0.41*sec,2.5+0.25*sec,2.76+sec*0.075),
        worldPoint(-2.92-0.17*sec,2.81+0.36*sec,0.58),degrees(32))
  else:
    result = composeShot(t,worldPoint(-1.96*(1-phase),0.84+3.39*phase,17.76-7.17*phase),
        worldPoint(0,3.77+0.79*phase,0),degrees(36.8))
  template sky:untyped = result.light
  sky.keyDir = unit(vec3(-0.65,0.92,0.43))
  sky.rimDir = unit(vec3(0.7,0.46,0.48))
  sky.key = vec3(0.35,0.68,0.88)
  sky.rim = vec3(0.58,0.31,0.14)
  sky.fill = vec3(0.126,0.195,0.275)
  sky.horizon = vec3(0.009,0.012,0.018)
  sky.zenith = vec3(0.002,0.006,0.009)
  sky.bloom = 0.123
  sky.aperture = if detail: 0.021 else: 0.009
  sky.vignette = 0.67
  sky.shadeReflections = true
  sky.air = mist(worldPoint(-9,0,0.15),worldPoint(9,10,16.8),0.025,
      vec3(0.031,0.058,0.092),[112,66,106],metres(0.29))
  sky.air.pointLight(worldPoint(-3.56,3.45,1.79),vec3(2.4,1.08,0.36),metres(0.31))
  sky.air.pointLight(worldPoint(3.68,3.67,1.87),vec3(1.6,0.63,0.18),metres(0.38))
  if power>0:
    sky.air.spotlight(worldPoint(0,axisY,-3.55),worldPoint(0,1,8),
      vec3(695,316,88)*power,degrees(40),0.26,metres(0.45))
  result.art.clockwork(v,t)
  result.art.sanctuary(v,t)
  let skyfire = enamel(black,0,0.8).coated(shader=corona)
  let moon = enamel(black,0,0.96)
  let orb = revolve(@[(0'f32,0'f32),(1.561'f32,0'f32),(1.561'f32,0.021'f32),
                      (1.559'f32,0.024'f32),(0'f32,0.024'f32)],180)
  let transit = v.flash.fade(t,seconds(4.88))
  assembly result.art,root():
    part "heavens",cube,skyfire,place(0,axisY,-5.7,48,30,0.1)
    part "eclipse",orb,moon,moveBy(3.52*(1-transit),axisY+0.28,-5.42)*pitch(faceOut)
  let motes = ball(1,6,4)
  for m in scatter(420,575):
    let x = m.draw(0,-6.6,6.6)
    let y = m.draw(1,0.36,8)
    let z = m.draw(2,1.5,7.18)
    let grain = m.draw(3,0.002,0.012)
    let drift = sin(sec*m.draw(5,0.51,1.57)+z)
    let lit = power*ease(0.86,0.06,sqrt(x*x+(y-axisY)*(y-axisY))/(z+3.55))
    let dust = enamel(black,glow=vec3(1,0.63,0.23)*((0.24+lit*7)*(0.8+0.34*drift)))
    assembly result.art,root():
      part "dust" & $m.index,motes,dust,place(x+0.18*drift,y+0.17*cos(x+sec),z+phase*2.19,grain,grain,grain)

proc screening*(v:Vault):Edit =
  proc gears(t:Tick):Exposure = v.exposeVault(t,true)
  proc nave(t:Tick):Exposure = v.exposeVault(t,false)
  edit(gears,v.lift.cut(nave))

when isMainModule: film(screening(prepare()))
