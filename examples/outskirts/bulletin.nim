## Scene 3. A worn receiver on the right return of the desk.
import std/math
import sculpt/[letterpress,cinema]
import ./basin, ./study

const
  interruption* = 0.98'f32
  verified* = 1.34'f32
  cyan = vec3(0.31,0.76,0.91)
  amber = vec3(1,0.461,0.071)

var titleCard,traceCard: Plate[2048,1024]
proc labels() =
  proc row(text:string,base,size:float32,family="Liberation Sans",bold=false,centre=1024'f32):Line =
    Line(text:text,baseline:base,size:size,family:family,bold:bold,centre:centre)
  titleCard.typeset([
    row("M O R N I N G   /   C I V I C   B U L L E T I N",126,61,bold=true),
    row("Outskirts",478,254,"Liberation Serif"),
    row("RIDGE   •   CAMPUS   •   BASIN",634,62),
    row("NEXT     /     COMMUTER SERVICE",906,51,"Liberation Mono")])
  traceCard.typeset([
    row("HIGH-RIDGE OBSERVATORY CONSORTIUM  —  VERIFIED RELEASE",119,57,bold=true),
    row("ARRAY   01   /   02   /   03",255,52,"Liberation Mono",centre=498),
    row("SYNCHRONIZED",255,52,"Liberation Mono",centre=1680),
    row("RELATIVE INTENSITY",940,53,"Liberation Mono",centre=384),
    row("TIME   →",940,54,"Liberation Mono",centre=1742)])
labels()

func pulse*(u,time:float32):float32 =
  ## A repeating group with a longer gap after each fourth pulse.
  let x = u-0.244+(1.18'f32/3.5)*(time-verified)
  let local = x-floor((x+0.294)/1.18)*1.18
  let d = abs(local-clamp(round(local/0.193),0'f32,3'f32)*0.193)
  1/(1+(d*158)^2)

proc broadcast*(u,v,time:float32):Vec3 =
  if u<0.012 or u>0.988 or v<0.019 or v>0.981: return vec3(0,0,0)
  if time<interruption:
    let text = titleCard.coverage(u*2048,v*1024)
    let rule = if abs(v-0.73)<0.003 or abs(v-0.197)<0.002: 1'f32 else: 0'f32
    return cyan*(0.043+0.021*v+text*1.41)+amber*rule
  if time<verified:return vec3(0,0,0)
  let a = time-verified
  let text = traceCard.coverage(u*2048,v*1024)
  if v<0.176:
    return amber*((0.98+1.63*exp(-a*14))*(1-text))
  result = cyan*(0.019+0.84*text)
  if v<0.29 or v>0.829 or u<0.046 or u>0.954:return
  let x = (u-0.046)/0.908
  let y = (v-0.29)/0.539
  let line = min(abs(sin(x*Turn*8)),abs(sin(y*Turn*4)))
  result = result+cyan*(0.22*ease(0.135,0.01,line)+0.027)
  if a<0.133:return
  let f = pulse(x,time)
  let noise = 0.026*(noise3(vec3((x+a*(1.18'f32/3.5))*504,0.24,0.78))-0.5)
  let d = abs(y-(0.848-0.642*f+noise))
  let trace = 1/(1+(d/(0.010+0.053*f))^2)
  let bar = if y>0.848-0.642*f and y<0.855: f else: 0'f32
  result = result+vec3(0.79,0.97,0.84)*(trace*2.71+bar*0.74)+cyan*(0.36*exp(-d*24))
  if y>0.91:
    result = result+amber*(noise*3+f*1.26+0.067)

proc phosphor(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let time = secs(p.tick)
  let addressing = 0.881+0.119*sin(p.v*Turn*184)
  let dust = noise3(p.local.rawVec3*714)
  let glint = ease(0.72,1,p.u+0.31*p.v)
  let brightness = broadcast(p.u,1-p.v,time)
  s.emission = brightness*addressing+vec3(0.012,0.013,0.012)*(dust+0.76*glint)
  s.roughness = 0.22+0.20*dust

func shell(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let grain = noise3(q*1977)
  let scuff = noise3(vec3(q[0]*1716,q[1]*83,q[2]*55))
  let rubbed = ease(0.71,0.96,0.39*grain+0.61*scuff)
  s.dye = s.dye*(0.69+grain*0.46)+vec3(0.34,0.25,0.19)*rubbed
  s.roughness = 0.47+0.13*grain
  s.normal = Normal[World](p.normal.rawVec3+vec3(grain-0.5,scuff-0.5,0)*0.09)

let
  bakelite = enamel(vec3(0.13,0.147,0.112),0.14,0.46).coated(shader=shell)
  trim = enamel(vec3(0.34,0.224,0.116),0.58,0.28).coated(shader=shell)
  gasket = enamel(vec3(0.012,0.009,0.007),0,0.45)
  front = patch(48,28,proc(u,v:float32):Point[Local] =
    localPoint(0.224*(u-0.5),0.112*(v-0.5),0.0054*(1-2*(u-0.5)^2-2*(v-0.5)^2)))
  control = revolve(@[(0.011'f32,0'f32),(0.011'f32,0.005'f32),(0.0099'f32,0.006'f32),
    (0.0099'f32,0.008'f32),(0.0092'f32,0.0083'f32),(0'f32,0.0083'f32)],40)
  caseBody = blockMesh(vec3(0.307,0.156,0.115),metres(0.009),4)
  rim = blockMesh(vec3(0.237,0.127,0.015),metres(0.005),3)
  foot = blockMesh(vec3(0.272,0.019,0.105),metres(0.005),2)
  cord = sweep(proc(u:float32):Point[Local]=localPoint(0.118+0.25*u,-0.064-0.018*ease(0,0.3,u),-0.091-0.098*sin(u*4.1)),0.0026,42,8)

proc receiver*(art:var Sculpture,t:Tick) =
  let place = root().child("radio",moveBy(0.434,0.091,0.48)*yaw(radians(-1.29)))
  let led = enamel(coal,glow=(if secs(t)<verified:cyan else:amber)*2)
  let crt = enamel(vec3(0.013,0.018,0.025),0.29,0.31,coat=0.29).coated(shader=phosphor)
  assembly art,place:
    part "housing",caseBody,bakelite,moveBy(0,0,-0.0575)
    part "base",foot,dark,moveBy(0,-0.0815,-0.067)
    part "edge",rim,trim,moveBy(-0.022,0,0.0006)
    part "rubber",rim,gasket,moveBy(-0.022,0,0.003)*stretch(0.975,0.969,1)
    part "glass",front,crt,moveBy(-0.022,0,0.011)
    part "pilot",ball(0.0021,14,7),led,moveBy(0.118,0.059,0.001)
    part "divider",box,trim,fit(0.099,0,0,0.0013,0.149,0.002)
    part "cord",cord,dark
    repeatAlong "grille",10,i,moveBy(0.122,0.048-0.0037*i.float32,0.0001):
      part "cut",box,gasket,stretch(0.031,0.0017,0.0013)
    repeatAlong "dial",2,k,moveBy(0.122,-0.009-0.035*k.float32,0):
      part "sleeve",control,dark,pitch(radians(Turn/4))*stretch(1.23,0.41,1.23)
      part "wheel",control,trim,moveBy(0,0,0.003)*pitch(radians(Turn/4))
      part "mark",box,gasket,roll(radians(0.53-1.49*k.float32))*fit(0,0.006,0.01146,0.0011,0.0062,0.0008)
    repeatAlong "vent",23,i,moveBy(-0.121+i.float32*0.011,0.078,-0.056):
      part "channel",box,gasket,stretch(0.0045,0.001,0.057)
    repeatAlong "screw",4,i,moveBy(((i mod 2)*2-1).float32*0.142,((i div 2)*2-1).float32*0.066,0.0001):
      part "bolt",control,trim,pitch(radians(Turn/4))*stretch(0.21,0.097,0.21)
      part "slot",box,dark,moveBy(0,0,0.00094)*roll(radians(i.float32*1.14))*stretch(0.0036,0.00057,0.00047)

proc signalShot*(t:Tick):Exposure =
  let u = ease(0,5,secs(t))
  let eye = worldPoint(-0.456+0.156*u,0.126-0.003*u,0.542+0.018*u)
  let target = worldPoint(0.424,0.091,0.407+0.054*u)
  result = composeShot(t,eye,target,near=metres(0.018))
  result.photograph(lens(58+1.8*u,15,5.2),metres(length(eye-target)-0.013))
  template sky:untyped = result.light
  sky.keyDir = unit(vec3(-0.17,0.43,-1))
  sky.key = vec3(4.26,2.36,0.82)
  sky.rimDir = unit(vec3(-0.41,0.85,0.43))
  sky.rim = vec3(0.25,0.23,0.22)
  sky.fill = vec3(0.38,0.432,0.61)
  sky.contactRange = 0.058
  sky.keySpread = 0.068
  sky.bloom = 0.064
  sky.shadeReflections = true
  sky.roughnessAttenuation = true
  sky.exposure = 0.79
  sky.vignette = 0.51
  sky.air.steam(t)
  result.art.study()
  result.art.receiver(t)
  assembly result.art,root():
    part "wall",box,bakelite,fit(1.25,0.54,0.52,0.041,2.4,2.4)
    repeatAlong "panel",16,i,moveBy(1.21,0.41,i.float32*0.105-0.06):
      part "trim",box,dark,stretch(0.056,1.1,0.013)
