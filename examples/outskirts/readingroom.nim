## The library, looking across the card catalogue to the circulation desk.
import std/math
import ./catalogue, ./walkers
from sculpt/face import directHead, addEyeUnit

import sculpt/tailoring

let
  cardigan = coatCloth(shawl)
  coat = coatCloth(tweed)
  waistcoat = enamel(vec3(0.034,0.036,0.033),0,0.88)
  complexion = enamel(vec3(0.383,0.172,0.099),0,0.56,sss=0.31,sssRadius=vec3(0.0028,0.0011,0.0006))
  iron = enamel(vec3(0.082,0.07,0.049),0.68,0.36)
  orb = ball(1,32,18)
  bun = enamel(vec3(0.083,0.095,0.088),0,0.61).coated(shader=knit)
  rims = torus(0.026,0.0015,42,7)
  chalk = enamel(vec3(0.68,0.578,0.458),0,0.87)

proc performer(art:var Sculpture,site:Mount,corin:bool,s,look:float32) =
  let state = directHead(if corin:3'f32 else: -27*look,
    if corin: -23'f32 else: -32+9*look,s,headFollow=0.62,blinkPeriod=2.7)
  let head = site.child("head",yaw(degrees(state.headYawDeg).toRadians)*
    pitch(degrees(-state.headPitchDeg).toRadians)*roll(degrees(state.headRollDeg).toRadians)*
    moveBy(0,0.111,0))
  art.castHead(head,corin,complexion)
  for i in 0..1:
    let side = 2*i.float32-1
    let offset = if corin:0.005'f32 else:0'f32
    art.addEyeUnit(head,"eye" & $i,vec3(0.032*side,-0.104-offset,0.070+offset),0.012,
      state.gazeYawDeg,state.gazePitchDeg,state.blink,side=side)
    if not corin:
      assembly art,head:
        part "rim" & $i,rims,iron,moveBy(side*0.033,-0.116,0.098)*stretch(1.12,0.849,1)*pitch(radians(Turn/4))
        part "temple" & $i,box,iron,moveBy(side*0.070,-0.106,0.036)*yaw(radians(-side*0.12))*stretch(0.003,0.003,0.125)
  if corin:
    assembly art,head:
      part "bun",orb,bun,fit(0,-0.119,-0.103,0.064,0.048,0.041)
      part "pin",box,brass,moveBy(0,-0.112,-0.129)*roll(radians(0.36))*stretch(0.146,0.005,0.006)
  else:
    art.put(head,"bridge",box,iron,fit(0,-0.111,0.099,0.016,0.003,0.003))

proc sleeve(art:var Sculpture,site:Mount,id:string,shoulder,elbow,wrist:Vec3,f:Finish) =
  let arm = skin(proc(u:float32):Point[Local] =
    let t = (u-0.135)/0.865
    let a = shoulder+(elbow-shoulder)*(2*t)
    let b = elbow+(wrist-elbow)*(2*t-1)
    # Ease through the elbow with a tangent-continuous quadratic fillet.
    let blend=clamp((t-0.36)/0.28,0'f32,1'f32)
    let p=shoulder*0.28+elbow*0.72
    let q=elbow*0.72+wrist*0.28
    Point[Local](if t<0.36:a elif t>0.64:b else:
      p*((1-blend)^2)+elbow*(2*blend*(1-blend))+q*(blend^2)),
    proc(u,v:float32):array[2,float32] =
      let a = u*Turn
      let r = (0.078-0.031*v+0.003*sin(a*5+v*4)+
        (0.003*sin(49*v+1.45*sin(a*2))+0.0024*sin(88*v+0.96*sin(a*3)))*ease(0.36,0,abs(v-0.646)))*
        (0.033+0.967*sqrt(1-(1-clamp(v/0.138,0'f32,1'f32))^2))
      [r.float32*cos(a),r.float32*sin(a)],64,68)
  # Use the sleeve pattern coordinates so the weave follows arm motion.
  for st in arm.uv:
    let a=st[0]*Turn
    arm.varying.add vec3(0.067*sin(a),-0.62*st[1],0.067*cos(a))
  art.put(site,id,arm,f)

proc corin(art:var Sculpture,t:Tick,a:Repair,shared:bool) =
  let s = secs(t)
  let lean = 0.023*a.load+0.004*sin(3*s)
  let body = moveBy(-0.405+lean,0.474,0.533-lean)*yaw(radians(2.53))*pitch(radians(0.161+lean*2))
  let site = root().child("Corin",body)
  let shoulderFrame=moveBy(0,0.598,0.112)*pitch(radians(0.116))
  art.dressTorso(site,shawl,0.25+0.18*sin(2.7*s),a.load,shoulderFrame,sleeves=false)
  assembly art,site:
    part "neck",orb,complexion,fit(0,0.524,0.094,0.066,0.105,0.07)
    part "hips",orb,waistcoat,fit(0,-0.079,0.016,0.174,0.145,0.126)
    repeatAlong "leg",2,i,moveBy(0.107*(i.float32*2-1),0,0):
      part "thigh",orb,waistcoat,moveBy(0,-0.219,0.117)*pitch(radians(-0.544))*stretch(0.109,0.213,0.12)
      part "shin",orb,waistcoat,fit(0,-0.363,0.059,0.093,0.085,0.24)
  art.performer(site.child("neckPivot",moveBy(0,0.584,0.122)*yaw(radians(0.14))*pitch(radians(0.254+lean))),true,s,0)
  for i in 0..1:
    let right = i==0
    let shoulder = apply(body,localPoint(if right: -0.166'f32 else:0.166'f32,0.388,0.062)).rawVec3
    let elbow = if right:vec3(-0.306,0.501+0.086*a.load,0.339) else:vec3(-0.607,0.734,0.25)
    let hand = if right:a.gripPose elif shared:a.pressPose else:bracePose()
    art.sleeve(root(),"arm" & $i,shoulder,elbow,apply(hand,localPoint(0,-0.091,0)).rawVec3,cardigan)

proc vale(art:var Sculpture,t:Tick,gaze:float32) =
  let s = secs(t)
  let watch = if gaze>=0: gaze else: ease(0.86,1.49,s)-ease(1.87,2.65,s)
  let site = root().child("Vale",moveBy(0.119,0,-0.686))
  let chest = site.child("torso",moveBy(0,0.981,0)*pitch(radians(0.128-0.063*watch)))
  art.dressTorso(chest,tweed,0.23+0.17*sin(2.1*s),collar=moveBy(0,0.622,0.108)*
    pitch(radians(0.129)),sleeves=false)
  assembly art,chest:
    part "neck",orb,complexion,fit(0,0.511,0.054,0.056,0.087,0.052)
    repeatAlong "fastener",3,i,moveBy(0,0.188+0.045*i.float32,0.176):
      part "button",orb,iron,stretch(0.007,0.007,0.004)
  art.performer(chest.child("neckPivot",moveBy(0,0.626,0.126)*pitch(radians(0.211-0.075*watch))),false,s,watch)
  let cuff = revolve(@[(0.004'f32,-0.018'f32),(0.037,-0.018),(0.039,-0.029),
    (0.043,-0.037),(0.046,-0.097),(0.051,-0.115),(0.002,-0.115)],20)
  let flick = ease(0.13,0.78,s)+ease(1.97,2.52,s)
  let tray = site.child("tray",moveBy(0,1.12,0.392))
  assembly art,tray:
    part "box",box,walnut,fit(0,0.05,0,0.215,0.097,0.235)
    part "brass",box,brass,fit(0,0.053,0.118,0.084,0.028,0.002)
    part "ticket",box,paper,fit(0,0.053,0.12,0.064,0.018,0.001)
  for i in 0..<27:
    let f = ease(i.float32-0.99,i.float32,flick+12)
    let d = 0.088-i.float32*0.0066
    art.put(tray,"card" & $i,box,if i mod 5==0:shirt else:chalk,
      moveBy(0,0.087,d)*pitch(radians(0.71*f-0.37))*fit(0,0.034,0,0.19,0.076,0.0039))
  for i in 0..1:
    let side = 2*i.float32-1
    let hand = if i==0:
      moveBy(-0.137,1.194,0.408)*yaw(radians(0.26))*pitch(radians(1.47))*roll(radians(-0.29))
    else:
      moveBy(0.148,1.296,0.337+0.022*sin(flick*PI.float32*2))*
        yaw(radians(-0.898))*pitch(radians(1.848+0.155*sin(flick*PI.float32*2)))*stretch(-0.91,0.91,0.91)
    art.put(site,"wrist" & $i,cuff,shirt,hand)
    art.put(site,"overcuff" & $i,cuff,coat,hand*moveBy(0,-0.029,0)*stretch(1.28,1,1.28))
    art.addHand(site.child("hand" & $i,hand),press,complexion)
    art.sleeve(site,"arm" & $i,vec3(0.172*side,1.378,0.068),
      vec3(0.245*side,1.102,0.156),apply(hand,localPoint(0,-0.095,0)).rawVec3,coat)

const leather = [vec3(0.118,0.028,0.014),vec3(0.058,0.022,0.015),vec3(0.024,0.048,0.038),
  vec3(0.182,0.086,0.036),vec3(0.105,0.091,0.062),vec3(0.02,0.029,0.033)]

proc stack*(art:var Sculpture,site:Mount,seed:int) =
  assembly art,site:
    part "back",box,walnut,fit(0,1.45,-0.18,1.58,2.9,0.06)
    repeatAlong "jamb",2,i,moveBy((i.float32*2-1)*0.759,1.45,0):
      part "post",box,oak,stretch(0.095,2.9,0.41)
      part "bead",box,trim,fit(0,0,0.211,0.06,2.89,0.03)
    repeatAlong "tier",8,i,moveBy(0,0.134+i.float32*0.375,0):
      part "plank",box,oak,stretch(1.53,0.042,0.389)
      part "lip",box,walnut,fit(0,-0.014,0.194,1.5,0.043,0.012)
  for j in 0..6:
    var x = -0.697'f32
    for r in scatter(33,(seed*41+j+29).uint32):
      let w = r.draw(0,0.032,0.081)
      let h = r.draw(1,0.223,0.329)
      if x+w>=0.69:break
      let color = leather[((r.index+seed) div (3+j mod 4) + j*7+seed*3) mod 6]*(r.draw(2,0.63,1.48))
      let book = site.child("b" & $j & "_" & $r.index,
        moveBy(x+w/2,0.157+j.float32*0.375,r.draw(3,0.132,0.184))*roll(radians(r.draw(4,-0.014,0.014))))
      assembly art,book:
        part "cover",box,enamel(color,0,0.52),fit(0,h/2,-0.108,w,h,0.216)
        part "foil",box,brass,fit(0,h*0.773,0.0005,w*0.79,0.005,0.002)
        part "band",box,trim,fit(0,0.039,0.001,w,0.012,0.004)
      x+=w+0.003

proc deskLamp*(art:var Sculpture,desk:Mount,i:int) =
  let light = enamel(vec3(0.013,0.072,0.038),0.1,0.26,coat=0.36)
  let shade = revolve(@[(0'f32,0'f32),(0.162'f32,0'f32),(0.162,0.009),(0.151,0.014),
    (0.081,0.098),(0.076,0.106),(0.048,0.114),(0,0.114)],52)
  let stem = revolve(@[(0'f32,0'f32),(0.092'f32,0'f32),(0.091,0.009),(0.083,0.012),
    (0.081,0.022),(0.047,0.028),(0.027,0.041),(0.017,0.086),(0.023,0.097),
    (0.023,0.109),(0.011,0.12),(0.011,0.257),(0.019,0.268),(0.013,0.3)],32)
  let diffuser = enamel(vec3(0.9,0.71,0.38),0,0.41,glow=vec3(4.6,2.54,0.71))
  assembly art,desk:
    part "post",stem,brass
    part "shade",shade,light,moveBy(0,0.299,0)
    part "beading",torus(0.16,0.0035,48,6),brass,moveBy(0,0.3,0)
    part "finial",orb,brass,fit(0,0.414,0,0.018,0.021,0.018)
    part "glass",orb,diffuser,fit(0,0.296,0,0.148,0.011,0.148)
    part "pull",box,brass,fit(0.095,0.237,0,0.0018,0.121,0.0018)
    part "bead",orb,brass,fit(0.095,0.178,0,0.006,0.011,0.006)
    repeatAlong "pile",5,j,moveBy(-0.372+0.76*i.float32,0.022+0.044*j.float32,0)*yaw(radians(0.45*sin(4*j.float32+i.float32))):
      part "pages",box,paper,stretch(0.262,0.039,0.193)
      part "cover",box,walnut,fit(0,0.019,0,0.278,0.005,0.207)
      part "spine",box,trim,fit(0,0,0.097,0.278,0.042,0.009)

proc library(art:var Sculpture) =
  assembly art,root():
    part "floor",box,walnut,fit(0,-0.057,0,28,0.1,21)
    repeatAlong "board",48,i,moveBy(0,-0.012,-4.03+0.19*i.float32):
      part "flooring",box,oak,stretch(14,0.024,0.187)
    part "counter",box,oak,fit(0.146,0.552,-0.305,4.84,1.098,0.241)
    part "desk",box,walnut,fit(0,1.094,-0.312,4.91,0.048,0.316)
  for j in 0..8:
    art.put(root(),"inlay" & $j,box,trim,fit(-2.09+j.float32*0.526,0.545,-0.175,0.056,1.065,0.049))
  for j in 0..1:
    art.put(root(),"trim" & $j,box,oak,fit(0,0.11+j.float32*0.89,-0.169,4.851,0.095,0.041))
  for i in 0..2:
    art.stack(root().child("stacks" & $i,moveBy(-4.69,0,-1.85+i.float32*1.64)*yaw(radians(Turn/4))),i)
    art.stack(root().child("back" & $i,moveBy(-0.086+i.float32*1.64,0,-3.23)),i+3)
  for i in 0..2:
    let win = root().child("window" & $i,moveBy(-1.89-2.14*i.float32,0,-4.1))
    let arch = sweep(proc(u:float32):Point[Local] =
      localPoint(0.91*cos(u*Turn/2),2.417+0.91*sin(u*Turn/2),0),0.075,36,10)
    assembly art,win:
      part "arch",arch,oak
      part "wall",box,walnut,fit(0,0.327,0,2.14,0.656,0.32)
      part "sill",box,oak,fit(0,0.663,0,2.14,0.067,0.44)
      repeatAlong "pier",2,j,moveBy((j.float32*2-1)*0.997,1.861,0):
        part "column",box,oak,stretch(0.163,3.727,0.32)
      repeatAlong "bar",5,j,moveBy((j.float32-2)*0.298,1.548,0):
        part "lead",box,iron,stretch(0.026,1.742,0.05)
      repeatAlong "row",5,j,moveBy(0,0.986+0.356*j.float32,0):
        part "transom",box,oak,stretch(1.83,0.033,0.044)
      repeatAlong "fan",7,j,moveBy(0,2.417,0)*roll(radians((j.float32-3)*Turn/16)):
        part "spoke",box,iron,fit(0,0.463,0,0.031,0.921,0.042)
  let china = enamel(vec3(0.284,0.311,0.251),0.092,0.24,coat=0.31)
  let cup = revolve(@[(0'f32,0'f32),(0.032'f32,0'f32),(0.036,0.013),(0.041,0.069),
    (0.041,0.089),(0.038,0.09),(0.035,0.082),(0.031,0.012),(0,0.011)],36)
  for i in 0..1:
    let mug = root().child("cup" & $i,moveBy(-0.324-0.151*i.float32,1.12,-0.252+0.107*i.float32)*yaw(radians(2.793*i.float32)))
    let glaze = if i==0:china else:trim
    assembly art,mug:
      part "body",cup,glaze,stretch(1,1-0.216*i.float32,1)
      part "handle",torus(0.026,0.0045,24,6),glaze,moveBy(-0.042,0.041,0)*pitch(radians(Turn/4))
      part "rim",torus(0.041,0.0019,32,6),iron,moveBy(0,0.088-0.019*i.float32,0)
  # Off-camera lightside window. Real crossbars interrupt the solar disc.
  assembly art,root():
    group "east",moveBy(3.78,1.732,1.552)*yaw(radians(-Turn/4)):
      repeatAlong "stiles",13,i,moveBy((i.float32-6)*0.841,0,0):
        part "post",box,oak,stretch(0.118,7,0.12)
      repeatAlong "rails",7,i,moveBy(0,(i.float32-3)*0.893+0.112,0):
        part "transom",box,oak,stretch(10,0.11,0.11)
  for i in 0..1:
    let desk = root().child("lamp" & $i,moveBy(-1.395+2.118*i.float32,1.121,-0.207))
    art.deskLamp(desk,i)

func lightThrough(eye:Point[World],ray:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let d = ray.rawVec3
  if d[2] < -0.38:
    return vec3(1.794,1.37,0.862)*(1+1.2*d[1])
  vec3(0.176,0.24,0.36)*(0.87+d[1]*0.58)

func atmosphere(eye:Point[World],ray:Direction[World],distance:Metres,t:Tick,c:var Vec3) {.raises:[].} =
  let d = ray.rawVec3
  let path = clamp(distance.toFloat32-2.66,0'f32,4'f32)
  let fog = 1-exp(-path*0.044)
  let rayZ = min(-0.001'f32,d[2])
  let q = eye.rawVec3+d*((-4.1-eye.z)/rayZ)
  if distance.toFloat32>9 and d[2] < -0.38:
    let grime = noise3(q*5.3)+0.16*noise3(q*33)
    c = c*(0.471+0.88*grime+0.53*ease(1.28,2.54,q[1]))
  let amount = 0.028+0.327*ease(0.14,0.76,-d[2])*ease(0.06,0.41,d[1]+0.31)
  c = c*(1-fog)+vec3(0.82,0.61,0.347)*(amount*fog)

let mote = ball(1,6,4)
proc dust(art:var Sculpture,t:Tick) =
  let s = secs(t)
  for r in scatter(327,1701):
    let x = r.draw(0,-2.5,0.84)+0.047*s
    let y = r.draw(1,0.54,1.867)+0.021*sin(1.8*s+2.85*x)-0.023*s
    let z = r.draw(2,-0.8,0.799)
    let rad = r.draw(3,0.00028,0.00122)
    let speck = enamel(vec3(0.67,0.52,0.321),0,0.8)
    art.put(root(),"lint" & $r.index,mote,speck,fit(x,y,z,rad,rad*0.8,rad))

proc wideCamera*(t:Tick,shared:bool,gaze = -1'f32):Exposure =
  let s = secs(t)
  let a = action(t)
  let p = s/2.5
  result = composeShot(t,worldPoint(1.76-0.31*p,1.16-0.023*p,2.51-0.153*p),
                       worldPoint(-0.25,1.061-0.025*p,0.086))
  result.photograph(lens(30,15,1.68),pullFocus(metres(3.45),metres(2.57),ease(0.84,2.46,s)))
  result.light.illuminate(sunlight(worldDirection(0.86,0.41,0.24),vec3(3.03,2.08,1.26),degrees(1.41)),lightThrough,1)
  result.light.exposure = 1.043
  result.light.filterRay = atmosphere
  result.light.vignette = 0.55
  result.light.bloom = 0.069
  for i in 0..1:
    result.light.air.pointLight(worldPoint(-1.395+2.118*i.float32,1.388,-0.207),vec3(0.094,0.042,0.016),metres(0.098))
  result.art.library()
  result.art.dust(t)
  result.art.catalogue(a)
  result.art.hands(a,shared)
  result.art.corin(t,a,shared)
  result.art.vale(t,gaze)

proc readingRoom*(t:Tick):Exposure = wideCamera(t,false)
