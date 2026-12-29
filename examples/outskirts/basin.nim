## The view is built around a window at z = 0, in metres, Y up.
import std/math
import sculpt/effects
export effects

const
  coal* = vec3(0.009,0.009,0.009)
  gold* = vec3(1,0.51,0.16)
  dark* = enamel(vec3(0.052,0.061,0.065),0.49,0.39)
  concrete = enamel(vec3(0.099,0.11,0.116),0.03,0.75)
  ivory = enamel(vec3(0.46,0.41,0.33),0.24,0.34)
  window = enamel(vec3(0.014,0.033,0.048),0.6,0.31)
  axis = radians(Turn/4)
let box* = blockMesh()
func fit*(x,y,z,w,h,d:float32):Pose = moveBy(x,y,z)*stretch(w,h,d)
func secs*(t:Tick):float32 = int64(t).float32/48000

func basinSky*(ray:Direction[World],t:Tick,sunX,sunY,disc:float32):Vec3 {.raises:[].} =
  let d = ray.rawVec3
  let h = max(-0.04'f32,d[1])
  let sun = sqrt((d[0]-sunX)^2+(d[1]-sunY)^2)
  let low = exp(-max(0'f32,h)*13)
  let sunset = exp(-sun*5)
  let p = vec3(d[0]*6+0.015*secs(t),h*19+0.43*d[0],6.02)
  let noise = noise3(p)*0.64'f32+noise3(p*2.3)*0.25'f32+noise3(p*6.4)*0.11'f32
  let cloud = ease(0.42,0.77,noise)*ease(0.021,0.11,h)
  let milk = vec3(1.15,0.88,0.56)
  let slate = vec3(0.214,0.436,0.625)
  let sky = slate+(milk-slate)*low+vec3(0.82,0.36,0.058)*sunset
  sky*(1-0.66*cloud)+vec3(0.586,0.522,0.53)*cloud+vec3(1.7,0.88,0.26)*
    (exp(-sun*25)+ease(0.0068,0.0055,sun)*disc)*(1-0.64*cloud)

func daylight*(eye:Point[World],ray:Direction[World],t:Tick):Vec3 {.raises:[].} =
  basinSky(ray,t,-0.199,0.077,3.8)

func glazing*(eye:Point[World],ray:Direction[World],distance:Metres,t:Tick,c:var Vec3) {.raises:[].} =
  let d = ray.rawVec3
  if d[2]>=0: return
  let depth = -eye.z/d[2]
  if depth<0 or depth>=distance.toFloat32: return
  let x = eye.x+depth*d[0]
  let y = eye.y+depth*d[1]
  let p = vec3(x*16,y*14,3.46)
  let film = noise3(p)+0.45*noise3(p*3.3)
  let streaks = noise3(vec3(x*330,y*6,4.1))
  let mote = ease(0.77,0.96,noise3(p*68))
  let dust = (film*0.039+0.032*streaks+0.34*mote)*(0.45+1.55*ease(0.16,0.04,y))
  let glint = exp(-abs(d[0]+0.24'f32)*8-abs(d[1]-0.12'f32)*8)
  let edge = 1+d[2]
  let fresnel = 0.078'f32+0.922'f32*edge*edge*edge*edge*edge
  c = c*((1-fresnel)*(1-dust))+vec3(0.12,0.11,0.081)*fresnel+
    vec3(1,0.61,0.29)*(0.21+glint*3.7)*dust

func office(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.position.rawVec3
  let side = abs(p.normal.rawVec3[0])>0.5
  let x = (if side: q[2] else: q[0])*0.54'f32
  let y = q[1]/3.68'f32
  let floorNo = floor(y)
  let grid = tile(1223,int32(floor(x)),int32(floorNo))
  let row = tile(773,int32(floorNo),int32(floor(q[2]*0.01'f32)))
  let u = x-floor(x)
  let v = y-floorNo
  let shade = if side: 0.38'f32 else: 1'f32
  let glass = (0.21+0.55*grid.draw(1)+0.23*row.draw(0))*shade
  let delay = secs(p.tick)-0.0017*q[0]-0.004*q[1]-0.57*row.draw(3)
  let light = ease(3.64,4.09,delay)
  let wave = ease(4.18,4.39,delay)*(1-ease(4.39,4.98,delay))
  let mullion = u<0.081 or v<0.12 or v>0.943
  let reflection = max(0'f32,1-abs(q[0]+53+q[1]*0.43)/48)
  if mullion:
    s.dye = s.dye*0.19
    s.emission = vec3(0.06,0.061,0.064)*shade
  else:
    s.dye = s.dye*0.09
    s.emission = vec3(0.132,0.206,0.256)*glass + gold*(reflection*reflection*0.48)
    if q[2] < -1100 and grid.draw(4)>0.34:
      s.emission = s.emission+vec3(1,0.709,0.35)*wave*2.4
    if grid.draw(2) < 0.013+light*0.083 and v>0.34:
      s.emission = s.emission + vec3(1,0.675,0.316)*(0.68+0.79*grid.draw(3))
  s.metal = 0.08
  s.roughness = 0.74

func brickwork(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.position.rawVec3
  let x = q[0]+q[2]
  let row = floor(q[1]*10)
  let tileId = floor(x*3.6+row*0.5)
  let grain = noise3(q*0.93)
  let f = tile(31,tileId.int32,row.int32).draw(1)
  let band = abs(sin(q[1]*Turn/7.6))
  let k = if band<0.081: 0.34'f32 else: 0.75'f32
  s.dye = s.dye*(k*(0.52+grain)*(0.8+f*0.45))

func institute(i:Variation):tuple[x,z,h,w,depth:float32] =
    let row = i.index div 27
    let z = -1190'f32-row.float32*104
    let x = (i.index mod 27-13).float32*66+i.draw(1,-8,8)
    let peak = exp(-abs(x-132)*0.0066)+0.45*exp(-abs(x+430)*0.021)
    let h = (i.draw(2,25,113)+peak*i.draw(3,61,185))*(if row>3:0.56'f32 else:1'f32)
    let w = i.draw(4,18,49)
    let depth = i.draw(5,31,68)
    (x,z,h,w,depth)

func quiet*(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  var q = p
  q.tick = Tick(-480000)
  office(q,s)

proc districts*(art:var Sculpture,facade:typeof(office)=office) =
  let towers = enamel(vec3(0.27,0.29,0.339),0.25,0.43).coated(shader=facade)
  let chimney = revolve(@[(1.62'f32,0'f32),(0.86'f32,27'f32),(1.03'f32,27.3'f32),(1.03'f32,28'f32),(0.74'f32,28'f32)],20)
  let roof = enamel(vec3(0.037,0.043,0.046),0,0.8)
  let rust = enamel(vec3(0.21,0.069,0.037),0.06,0.7).coated(shader=brickwork)
  let back = root().child("basin",moveBy(0,-68,0))
  let mass = enamel(vec3(0.086,0.127,0.14),0,0.68)
  for layer in 0..2:
    let hills = patch(320,1,proc(u,v:float32):Point[Local] =
      let x = (u-0.5'f32)*5100
      let a = vec3(u*9,layer.float32*4.71,1.51)
      let f = noise3(a)+0.45*noise3(a*3.7)+0.18*noise3(a*11)
      localPoint(x,-165+v*(169+layer.float32*66+110*f),-1900-layer.float32*820))
    assembly art,back:
      part "hill" & $layer,hills,mass
  for i in scatter(162,875):
    let (x,z,h,w,depth) = institute(i)
    let partRoot = back.child("spire" & $i.index,moveBy(x,0,z)*yaw(radians(i.draw(7,-0.25,0.35))))
    assembly art,partRoot:
      part "front",box,towers,fit(0,h*0.5,0,w,h,depth)
      part "plant",box,concrete,fit(w*0.075,h+2,0,w*0.64,5,depth*0.69)
      part "blade",box,ivory,fit(-w*0.46,h*0.5,depth*0.51,0.7,h+1,0.6)
    if i.draw(8)>0.67:
      let glass = enamel(vec3(0.055,0.071,0.079),0.23,0.51)
      assembly art,partRoot:
        repeatAlong "rib",6,j,moveBy((j.float32/5-0.5)*w*0.89,h*0.5,depth*0.515):
          part "fin",box,glass,stretch(1.31,h+2.1,1.62)
    if i.draw(6)>0.51:
      assembly art,partRoot:
        part "crown",box,towers,fit(0,h+10.5,0,w*0.79,21,depth*0.71)
        part "mast",box,dark,fit(0,h+23,0,0.68,28,0.68)
        part "lantern",box,enamel(coal,glow=vec3(1.28,0.64,0.29)),fit(0,h+20,0,w*0.8,1.52,depth*0.74)
  # Nearer artisan districts occupy the slope below the window.
  for i in scatter(410,211):
    let row = i.index div 41
    let x = (i.index mod 41-20).float32*(7+row.float32*2.31)
    let z = -145-row.float32*88+i.draw(1,-13,13)
    let width = i.draw(2,10,21)
    let h = i.draw(3,6,36)+row.float32*1.3
    let shade = [rust,towers,towers,concrete,towers,towers,towers][i.index mod 7]
    assembly art,back:
      group "slope" & $i.index,moveBy(x,0,z):
        part "hall",box,shade,fit(0,h*0.5,0,width,h,27)
        part "utility",box,roof,fit(0,h+0.51,0,width*0.63,1.21,12)
        part "roof",box,roof,fit(0,h+0.061,0,width*1.06,0.14,27.29)
        part "pipe",box,concrete,fit(0,h+i.draw(7,1.5,3),2,0.89,i.draw(8,3,8),0.92)
        part "duct",box,dark,fit(width*0.21,h+1.63,-0.6,1.67,1.2,2.41)
        part "aerial",box,dark,fit(-width*0.37,h+2.71,4,0.18,5.5,0.18)
  assembly art,root():
    repeatAlong "utilityPole",2,i,moveBy(-22+i.float32*44,-16,-57):
      part "post",box,dark,fit(0,5,0,0.19,10,0.19)
      part "cross",box,dark,fit(0,9.41,0,2.61,0.12,0.19)
    repeatAlong "cable",3,i,moveBy(0,-6.48-i.float32*0.216,-57):
      part "strand",sweep(proc(u:float32):Point[Local] = localPoint(44*(u-0.5),-0.92*sin(u*Turn/2),0),0.023,32,6),dark
    part "ground",box,mass,fit(0,-73,-530,2600,10,1700)
    repeatAlong "works",2,i,moveBy((i.float32*2-1)*37,-33,-82):
      part "brick",box,rust,fit(0,10.8,0,39,21.6,26)
      part "parapet",box,roof,fit(0,21.61,0,39.9,0.47,26.7)
      repeatAlong "installation",9,j,moveBy(j.float32*3.1-14,21.98,3.1):
        part "housing",box,dark,fit(0,0.57,0,2.5,1.21,4.1)
        part "extractor",box,concrete,fit(0,1.37,0,1.7,0.57,2.82)
      repeatAlong "guard",13,j,moveBy(j.float32*2.5-15,22.41,11.4):
        part "upright",box,dark,stretch(0.061,1.48,0.074)
      part "rail",box,dark,fit(0,23.11,11.4,30,0.066,0.066)
      part "stack",chimney,rust,moveBy(-5,4,0)
      part "cap",box,dark,fit(5,22,0,7,2,4)
      repeatAlong "bay",16,j,moveBy(j.float32*2.4-18,18.7,13.1):
        part "glass",box,window,stretch(1.91,3.6,0.13)
        part "head",box,concrete,fit(0,1.91,0.052,2.1,0.22,0.31)
        part "bar",box,dark,fit(0,0,0.085,0.067,3.56,0.04)

proc railway*(art:var Sculpture,rootRail:Mount,start:float32,skin:Finish,heritage=false,lit=false) =
  let steel = enamel(vec3(0.095,0.108,0.106),0.52,0.53)
  assembly art,rootRail:
    part "span",box,concrete,fit(0,-0.78,0,235,1.34,5.11)
    part "edge",box,steel,fit(0,-0.31,2.68,235,0.392,0.27)
    part "pipe",box,dark,fit(0,-0.83,2.71,235,0.18,0.22)
    part "track",box,steel,fit(0,0,0,235,0.22,3.2)
    repeatAlong "brace",162,i,moveBy((i.float32-81)*1.24,0.17,2.69):
      part "post",box,steel,stretch(0.053,1.22,0.053)
    repeatAlong "handrail",2,i,moveBy(0,0.36+0.39*i.float32,2.69):
      part "tube",box,steel,stretch(209,0.049,0.061)
    repeatAlong "pylon",9,i,moveBy((i.float32-4)*21.7+6.9,0,0):
      part "post",box,concrete,fit(0,-14,0,(if heritage:3.6 else:1.54),26,3.14)
      part "capital",box,concrete,fit(0,-1.9,0,3.8,1.2,3.65)
      part "support",box,steel,fit(0,2.32,-2.11,0.16,5.04,0.2)
      part "arm",box,steel,fit(0,4.72,-0.72,0.16,0.16,3.4)
      part "line",sweep(proc(u:float32):Point[Local]=localPoint(21.7*u,4.63-0.29*sin(0.5*Turn*u),0),0.034,12,5),dark
  let carriage = blockMesh(vec3(15.2,3.03,3.2),metres(0.43),2)
  let stripe = enamel(vec3(0.29,0.060,0.018),0.35,0.45)
  let cabin = enamel(vec3(0.14,0.195,0.22),0.47,0.3,glow=(if lit:vec3(2.39,1.29,0.39) else:vec3(0.188,0.135,0.077)))
  let lamp = enamel(coal,glow=vec3(16,10,4.5))
  for j in 0..4:
    let train = rootRail.child("coach" & $j,moveBy(start+j.float32*15.56,1.98,0))
    assembly art,train:
      part "skin",carriage,skin
      part "belt",box,stripe,fit(0,-0.59,1.601,14.47,0.31,0.044)
      part "glass",box,window,fit(0,0.32,1.61,14.41,1.29,0.061)
      part "bogie",box,steel,fit(0,-1.59,0,13.9,0.45,2.82)
      part "edge",box,dark,fit(0,1.06,1.595,14.48,0.078,0.058)
      part "coupler",box,steel,fit(7.79,-1,0,0.62,0.41,1.8)
      part "vent",box,concrete,fit(0,1.63,0,6.4,0.27,1.91)
      repeatAlong "seat",9,i,moveBy((i.float32-4)*1.55,0.28,1.65):
        part "pane",box,cabin,stretch(1.29,1.04,0.028)
        part "mullion",box,window,fit(0.21,0,0.017,0.053,1.061,0.02)
        part "reflection",box,window,fit(0,-0.412,0.027,1.3,0.21,0.02)
      repeatAlong "doors",2,i,moveBy((2*i.float32-1)*4.66,-0.25,1.69):
        part "entry",box,steel,stretch(1.39,2.48,0.037)
        part "divider",box,ivory,fit(0,0,0.04,0.072,2.44,0.044)
    if j==0:
      assembly art,train:
        part "cab",box,window,fit(-7.586,0.31,0,0.094,1.29,2.66)
        part "beam",box,lamp,fit(-7.58,-0.71,1.05,0.19,0.23,0.4)

proc transit*(art:var Sculpture,t:Tick) =
  let route = root().child("transit",moveBy(0,-12.47,-113)*yaw(radians(-0.37)))
  art.railway(route,123'f32-secs(t)*29.2'f32,ivory)

func dusk*(eye:Point[World],ray:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let d = ray.rawVec3
  let streak = noise3(vec3(d[0]*7,d[1]*24,1.54))
  let light = exp(-max(0'f32,d[1])*17-abs(d[0]+0.33'f32)*3.3)
  vec3(0.037,0.079,0.144)+vec3(0.698,0.233,0.049)*(light*(0.6+streak))

proc celebration*(s:var Exposure,t:Tick) =
  # Bounded distant plumes. The opaque roofline and foreground occlude them.
  let time = secs(t)
  if time < 3.52: return
  s.light.air = mist(worldPoint(-431,-28,-1230),worldPoint(497,270,-1110),
    0,vec3(0.9,0.73,0.55),[364,130,32],metres(1.8))
  let rocket = ball(1,10,6)
  for i in scatter(13,652):
    let site = variation(875,i.index+7)
    let tower = institute(site)
    let x = tower.x
    let height = tower.h-68+(if site.draw(6)>0.51:21'f32 else:4.5'f32)
    let depth = tower.z+3
    let age = time-(3.74+abs(x-86)*0.004+i.draw(3,0,0.64))
    if age<=0: continue
    let flare = ease(0,0.078,age)*(1-ease(0.12,0.53,age))
    let base = vec3(x,height,depth)
    let wind = i.draw(7,3,11)
    let shade = if i.index mod 4==0: vec3(0.59,0.84,1) else: vec3(1,0.69,0.32)
    for j in 0..34:
      let v = j.float32/34
      let birth = 0.81*v
      let a = age-birth
      if a<0: continue
      let seed = variation(814+uint32(j),i.index)
      let h = (1-exp(-a*1.31))*(1-0.83*v)*i.draw(5,35,68)
      let pos = base+vec3(wind*a+seed.draw(1,-3.29,3.29)*a,h+seed.draw(2,-2,2),seed.draw(3,-6,6))
      let size = seed.draw(4,2.42,5.7)*(0.83+0.76*a)
      let density = 0.112'f32*ease(3.09,0.5,a)/(1+0.96*a)
      s.light.air.puff(Point[World](pos),metres(size),density,shade*(3.29*exp(-a*1.91)+0.29))
    let p = base+vec3(0,2,0)
    assembly s.art,root():
      part "signal" & $i.index,rocket,enamel(coal,glow=shade*(flare*63+1.7)),
          fit(p[0],p[1],p[2],2.57,1.79,2.57)
    # A short fan of incandescent fragments separates the signal from exhaust.
    let burst = Beat(tick: Tick(int64((time-age)*48000)),name:"roof")
    let fromRoof = proc(at:Seconds):Point[World] = Point[World](p)
    s.sparks("shower" & $i.index,burst,fromRoof,seconds(0.22),shade*41,
      velocity=vec3(2.1,28,0),spread=27,life=seconds(1.08),radius=metres(0.78),
      streak=seconds(0.114),count=54,seed=352+uint32(i.index))
