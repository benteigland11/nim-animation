## Scene 10, seen from the ridge. Animate every light and emission from one cue.
import std/math
import sculpt/cinema
import ./basin, ./ridge

const
  ignition* = 1.625'f32
  duration* = 5'f32
  padX = -114'f32
  padZ = -737'f32
  copper = vec3(1,0.281,0.049)

func powerAt*(t:Tick):float32 =
  let age = secs(t)-ignition
  let f = ease(0,0.146,age)*(1-ease(duration-0.18,duration,age))
  f*(0.94+0.08*noise3(vec3(age*14,1.2,0.4))+0.49*exp(-abs(age-0.16'f32)*8))

func indigo(eye:Point[World],ray:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let d = ray.rawVec3
  let h = max(0'f32,d[1])
  let low = exp(-h*12)
  let sky = (vec3(0.007,0.013,0.043)+vec3(0.065,0.081,0.112)*low)*(1.19-0.39*ease(0,8,secs(t)))
  let u = d[0]*169
  let v = d[1]*169
  let id = tile(291,int32(floor(u)),int32(floor(v)))
  let dx = u-floor(u)-id.draw(1,0.17,0.83)
  let dy = v-floor(v)-id.draw(2,0.17,0.83)
  let point = max(0'f32,1-(dx*dx+dy*dy)*85)
  let stars = ease(0.88,1,id.draw(0))*point*point*2.13*ease(0.09,0.26,h)
  let p = vec3(d[0]*5.71-secs(t)*0.017,h*26,0.89)
  let f = 0.08*noise3(p*42)+0.048*noise3(p*83)+noise3(p)+0.48*noise3(p*2.46)+0.24*noise3(p*6.8)+0.13*noise3(p*16)
  let vapor = ease(0.69,1.19,f)*ease(0.274,0.136,h)*ease(0.05,0.145,h)
  let a = (padZ-eye.z)/d[2]
  let r = vec3(eye.x+a*d[0]-padX,eye.y+a*d[1]-28,0)
  let cloud = exp(-abs(r[0])*0.007-abs(r[1]-72)*0.017)
  let halo = exp(-length(r)*0.016)
  sky*(1-0.53*vapor)+vec3(0.62,0.76,1)*stars*(1-ease(0,0.42,vapor))+
    copper*powerAt(t)*(cloud*vapor*2.34+halo*0.83)

func lights(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.position.rawVec3
  let x = if abs(p.normal.rawVec3[0])>0.5:q[2] else:q[0]
  let u = x*0.57
  let v = q[1]*0.268
  let id = tile(928,int32(floor(u)),int32(floor(v)))
  let f = tile(27,int32(floor(q[2]*0.035)),int32(floor(v))).draw(1)
  let pane = u-floor(u)>0.174 and v-floor(v)>0.25 and v-floor(v)<0.81
  let near = exp(-abs(q[0]-padX)*0.0066)
  let glint = ease(0.42,1,abs(p.normal.rawVec3[0]))
  s.dye = vec3(0.011,0.021,0.044)
  s.metal = 0.02
  s.roughness = 0.81
  s.emission = vec3(0.001,0.002,0.006)+copper*(near*powerAt(p.tick)*(glint*0.41+0.027))
  if pane and id.draw(1)<0.086+f*f*0.43:
    let lamp = if id.draw(2)>0.36: vec3(1,0.52,0.18) else: vec3(0.42,0.72,1)
    s.emission = s.emission+lamp*(0.14+1.18*id.draw(3)*id.draw(4))

proc testStand*(art:var Sculpture) =
  let metal = enamel(vec3(0.091,0.102,0.126),0.36,0.51)
  let white = enamel(coal,glow=vec3(1.18,1.43,1.68))
  let marker = enamel(coal,glow=vec3(9.41,0.081,0.026))
  let tube = revolve(@[(3.7'f32,0'f32),(6.2'f32,7'f32),(6.2'f32,32'f32),
    (5.1'f32,36'f32),(0'f32,36'f32)],32)
  let rig = root().child("stand",moveBy(padX,0,padZ))
  assembly art,rig:
    part "article",tube,metal,moveBy(0,29,0)
    repeatAlong "bank",2,i,moveBy((2*i.float32-1)*16,0,0):
      part "cap",box,metal,fit(0,76,0,9,2.41,13.6)
      part "signal",box,marker,fit(0,78.06,0,1.6,1.7,1.6)
      part "mast",box,metal,fit(0,81,0,0.56,17,0.56)
      repeatAlong "leg",2,k,moveBy((2*k.float32-1)*3.2,0,0):
        part "column",box,dark,fit(0,4,0,1.24,143,9)
      repeatAlong "stage",13,j,moveBy(0,75-j.float32*10.33,0):
        part "floor",box,metal,stretch(10.2,1.47,12)
        part "brace",box,metal,moveBy(0,-5,4.82)*roll(radians((j mod 2).float32*1.16-0.58))*stretch(0.84,11.7,0.99)
        part "lamp",box,white,fit(0,0.7,6.12,5.4,0.52,0.74)
    repeatAlong "walkway",3,i,moveBy(0,33+i.float32*13,0):
      part "gantry",box,metal,stretch(32,2.19,7.33)
      part "line",box,white,fit(0,1.12,3.82,27,0.33,0.32)

func billows(at:Point[World],t:Tick):float32 {.raises:[].} =
  let age = secs(t)-ignition
  let x = at.x-padX
  let core = ease(25,6,abs(x))*ease(29,8,abs(at.z-padZ-7))*ease(38,23,at.y)
  let velocity = 11-36*core
  let side = 7+19*x/(abs(x)+19)
  let q = vec3(x-age*side,at.y-age*11,at.z-padZ)*0.099
  let shear = vec3(0,age*(11-velocity),0)*0.099
  let warp = noise3(q*0.67)
  let p = q+vec3(1.43*warp,-warp,warp)
  let f = noise3(p)+0.52*noise3(p*2.31)+0.24*noise3(p*4.6)
  let jet = noise3(q+shear)+0.43*noise3((q+shear)*2.51)
  0.013+2.68*ease(0.65,1.31,f*(1-core)+jet*core)

proc exhaust*(air:var Atmosphere,t:Tick) =
  let age = secs(t)-ignition
  if age<=0: return
  let power = powerAt(t)
  air = mist(worldPoint(padX-181,-65,padZ-43),worldPoint(padX+214,149,padZ+58),
     0,vec3(0.026,0.041,0.079),[314,162,32],metres(2.57))
  air.puffField = billows
  if power>0:
    air.pointLight(worldPoint(padX,16,padZ+7),vec3(1,0.36,0.072)*(19400*power),metres(9.3))
    for i in 0..42:
      let f = i.float32/42
      let q = vec3(f*3,age*8,0.27)
      let bend = (noise3(q)-0.5)*7
      air.puff(worldPoint(padX+bend*f,30-65*f,padZ+7+3*f),metres(3+f*11),
        0.17,vec3(1,0.52,0.17)*(power*(10+13*noise3(q*1.67))))
  # Released parcels keep their velocities at shutdown. Curl and cool downwind.
  for i in scatter(460,141):
    let birth = i.draw(1,0,duration)
    let a = age-birth
    if a<0: continue
    let direction = if i.index mod 2==0: -1'f32 else: 1'f32
    let flow = 1-exp(-a*0.68)
    let travel = i.draw(2,34,129)*flow
    let drift = a*6.6
    let lift = i.draw(3,4,17)*a+7.6*sin(3*flow+i.draw(4)*Turn)
    let y = -24+lift+20*flow
    let x = padX+travel*direction+drift
    let z = padZ+i.draw(5,-18,20)
    let radius = i.draw(6,5.1,17.9)*(0.57+0.56*flow+0.13*a)
    let heat = exp(-a*1.08)*power+0.073*exp(-max(0'f32,age-duration))
    let glow = copper*(heat*(0.21+0.69*i.draw(7)))
    air.puff(worldPoint(x,y,z),metres(radius),0.147*ease(0,0.12,a)*exp(-a*0.38),glow)

proc staticFire*(t:Tick):Exposure =
  let travel = ease(0,8.5,secs(t))
  let eye = worldPoint(1.7-2.7*travel,-2.17,42-3.8*travel)
  result = composeShot(t,eye,worldPoint(eye.x-0.035,eye.y+0.066,eye.z-1),far=metres(4900))
  result.photograph(lens(35.5+4.1*travel,15,3.5),metres(694))
  let power = powerAt(t)
  template sky:untyped = result.light
  sky.environment = indigo
  sky.keyDir = unit(vec3(-0.19,0.22,-1))
  sky.key = vec3(0.14,0.19,0.34)+copper*(2.37*power)
  sky.fill = vec3(0.031,0.052,0.093)
  sky.rim = vec3(0.048,0.078,0.19)
  sky.extinction = vec3(0.00021,0.00029,0.00043)
  sky.roughnessAttenuation = true
  sky.bloom = 0.148
  sky.vignette = 0.54
  sky.exposure = 1.19-0.54*power
  sky.air.exhaust(t)
  result.art.districts(lights)
  result.art.commute(35-secs(t)*17.1,true)
  result.art.testStand()
