## Records room. Coordinates in metres from the face of the card catalogue.
import std/math
import sculpt/[cinema,handrig,letterpress]
import ./basin
import ../sculpt/knitwear
export basin, cinema, handrig

const
  drawerY* = 0.673'f32
  screwX* = -0.081'f32
  screwY* = drawerY+0.012
  cut* = 60
  count* = 156
  release* = 4.06'f32

type Repair* = object
  travel*,turn*,withdraw*,load*,push*,contact*: float32

func action*(t:Tick):Repair =
  let s = secs(t)
  let crack = ease(release,release+0.127,s)
  let age = max(0'f32,s-release)
  let force = ease(0.13,0.84,s)-ease(0.92,1.53,s)+
    0.58*(ease(2.48,2.94,s)-ease(3.08,3.48,s))+ease(3.52,release,s)
  result.push = ease(5.36,6.08,s)
  result.contact = ease(4.69,5.36,s)-ease(6.095,6.493,s)
  result.load = force*(1-crack)
  result.turn = -0.53*force-0.46*crack+0.017*force*sin(54*s)*(1-crack)
  result.travel = (0.027+0.064*crack+0.011*crack*sin(44*age)*exp(-9*age))*(1-result.push)
  result.withdraw = ease(4.19,4.99,s)

func toolPose*(a:Repair):Pose =
  let w = a.withdraw
  moveBy(screwX-0.18*w,screwY-0.222*w,a.travel+0.008+0.126*w)*
    yaw(radians(-w*0.95))*pitch(radians(w*0.61))*roll(radians(a.turn))

func gripPose*(a:Repair):Pose =
  handOnHandle(a.toolPose(),0.144,radians(-0.417))

func pressPose*(a:Repair):Pose =
  let h = 1-a.contact
  let exit = a.push*h
  moveBy(-0.019-0.198*h-0.119*exit,drawerY-0.005+0.311*h-0.482*exit,
         a.travel+0.04993+0.102*h+0.024*sin(Turn*0.5*h))*
    roll(radians(-1.68+h*0.16-0.54*exit))*yaw(radians(Turn/2-0.047))*moveBy(0,-0.063,0)

func bracePose*():Pose =
  moveBy(-0.277,drawerY+0.285,0.04993)*roll(radians(-1.23))*yaw(radians(Turn/2-0.047))*moveBy(0,-0.063,0)

func oakGrain*(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let r = noise3(q*2.9)
  let u = vec3(q[0]*3.8,q[1]*104+2.7*r,5*q[2])
  let vein = noise3(u*2.4)
  let streak = noise3(u+vec3(0,0.83*vein,0))
  let fiber = noise3(vec3(32*q[0],630*q[1]+3*vein,q[2]*28))
  let ring = abs(sin(streak*10+2*vein))
  s.dye = s.dye*(0.11+0.41*streak+0.29*ring+0.44*fiber+0.28*r)
  s.roughness = 0.28+0.33*vein
  s.normal = Normal[World](p.normal.rawVec3+vec3((vein-0.5)*0.055,(fiber-0.5)*0.14,0))

func oldBrass(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let pits = noise3(q*263)
  let stain = noise3(q*59)
  let haze = ease(0.45,0.83,stain+0.19*pits)
  s.dye = s.dye*(0.92-0.71*haze+0.16*pits)
  s.roughness = 0.213+0.3*haze+0.077*pits
  s.normal = Normal[World](p.normal.rawVec3+vec3(pits-0.5,stain-0.5,0)*0.11)

func knit*(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let thread = 0.5+0.5*sin(p.u*Turn*83+1.47*sin(p.v*159))
  let ink = ease(0.45,0.81,noise3(q*51)+noise3(q*156)*0.11)
  s.dye = s.dye*(0.747+0.229*thread+0.18*noise3(q*274))*(1-0.44*ink)
  s.normal = Normal[World](p.normal.rawVec3+vec3(0,thread-0.5,ink-0.5)*0.11)

proc palmRest(curl=0'f32):HandModel =
  var p = defaultHumanHandPose()
  p.thumbMeta = joint(4+7*curl,-1-6*curl,8)
  p.thumbProx = joint(5)
  p.indexProx = joint(-4+6*curl,-7-1*curl)
  p.middleProx = joint(-5+8*curl,-1)
  p.ringProx = joint(-4+9*curl,5+curl)
  p.pinkyProx = joint(-6+9*curl,10+curl)
  p.indexMid = joint(3+12*curl)
  p.middleMid = joint(2+17*curl)
  p.ringMid = joint(1+22*curl)
  p.pinkyMid = joint(4+25*curl)
  p.indexDist = joint(6*curl)
  p.middleDist = joint(10*curl)
  p.ringDist = joint(12*curl)
  p.pinkyDist = joint(15*curl)
  result = castHand(p)

let
  brass* = enamel(vec3(0.72,0.411,0.116),0.89,0.31).coated(shader=oldBrass)
  oak* = enamel(vec3(0.122,0.052,0.025),0,0.44,coat=0.095).coated(shader=oakGrain)
  walnut* = enamel(vec3(0.071,0.021,0.009),0,0.52).coated(shader=oakGrain)
  trim* = enamel(vec3(0.097,0.05,0.025),0.43,0.54)
  wool* = enamel(vec3(0.072,0.082,0.049),0,0.82,sheen=0.5).coated(shader=knit)
  shirt* = enamel(vec3(0.224,0.21,0.158),0,0.82).coated(shader=knit)
  paper* = enamel(vec3(0.62,0.504,0.32),0,0.82)
  handsFinish* = castSkin()
  grip* = powerGrip()
  press* = palmRest()
  escutcheon = blockMesh(vec3(0.179,0.051,0.004),metres(0.0018),3)
  front = blockMesh(vec3(0.239,0.136,0.026),metres(0.0045),3)
  face = blockMesh(vec3(0.215,0.113,0.006),metres(0.0028),3)
  bolt = ball(1,22,10)
  pull = sweep(proc(u:float32):Point[Local] =
    localPoint((u-0.5)*0.087,-0.004*sin(Turn*u*0.5),0.026*pow(max(0'f32,sin(Turn*u*0.5)),0.48)),0.0045,32,10)
  driver = revolve(@[(0'f32,0.073'f32),(0.008'f32,0.073'f32),(0.011'f32,0.081'f32),
    (0.011,0.087),(0.014,0.091),(0.017,0.096),(0.016,0.101),(0.016,0.191),
    (0.017,0.194),(0.017,0.201),(0.014,0.204),(0.009,0.207),(0,0.207)],36)
  shaft = revolve(@[(0.0028'f32,0.011'f32),(0.0028'f32,0.071'f32),(0.0048,0.072),(0.0048,0.077)],24)
  flat = blockMesh(vec3(0.009,0.0014,0.015),metres(0.00044))
  blank = blockMesh(vec3(0.133,0.032,0.001),metres(0.0003))

const cards = ["A — B","C — D","E — F","G — H","I — K","L — M","N — P","Q — R","S — T","U — Z"]
var labels:Plate[768,1920]
block:
  var lines:seq[Line]
  for i,c in cards:
    lines.add Line(text:c,family:"Liberation Serif",bold:true,centre:384,baseline:float32(192*i+128),size:96)
  labels.typeset(lines)

proc stock(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let ix = int(s.dye[0])
  let density = labels.coverage(384+q[0]*5740,96+ix.float32*192-q[1]*5740)
  let stain = noise3(vec3(q[0]*110,q[1]*165,ix.float32))
  s.dye = vec3(0.534,0.427,0.291)*(0.61+0.32*stain+0.071*sin(ix.float32*4))*(1-0.94*density)

proc drawer(art:var Sculpture,site:Mount,n:int,active:bool,a:Repair) =
  let card = enamel(vec3(n.float32,0,0),0,0.92).coated(shader=stock)
  let stain = enamel(vec3(0.129,0.044,0.015)*(0.82+0.26*sin(n.float32*4)),0,0.49).coated(shader=oakGrain)
  assembly art,site:
    part "drawer",front,stain,moveBy(0,0,-0.013)
    part "panel",face,oak
    part "brass",escutcheon,brass,moveBy(0,0.012,0.004)
    part "lip",box,trim,fit(0,0.012,0.006,0.139,0.037,0.001)
    part "tab",blank,card,moveBy(0,0.012,0.0067)
    part "handle",pull,brass,moveBy(0,-0.033,0.005)
    repeatAlong "fixing",2,i,moveBy((i.float32*2-1)*0.043,-0.033,0.005):
      part "lug",bolt,brass,stretch(0.008,0.008,0.006)
  for i in 0..1:
    let x = screwX*(1-i.float32*2)
    let angle = if active and i==0:a.turn else: n.float32*2.81+i.float32
    assembly art,site:
      group "bolt" & $i,moveBy(x,0.012,0.006)*roll(radians(angle)):
        part "head",bolt,brass,stretch(0.006,0.006,0.0025)
        part "slot",box,trim,fit(0,0,0.00252,0.009,0.00165,0.00011)
  if active:
    assembly art,site:
      part "side",box,oak,fit(0,0,-0.191,0.231,0.109,0.337)
      repeatAlong "card",28,i,moveBy(0,0.057,-0.032-i.float32*0.003):
        part "edge",box,paper,stretch(0.211,0.009,0.0026)

proc catalogue*(art:var Sculpture,a:Repair) =
  assembly art,root():
    group "case",moveBy(0,drawerY,0):
      part "inside",box,walnut,fit(0,-0.166,-0.245,1.85,1.056,0.428)
      part "rim",box,oak,fit(0,0.397,-0.2,1.89,0.044,0.49)
      part "crown",box,walnut,fit(0,0.432,-0.2,1.94,0.028,0.51)
      part "plinth",box,walnut,fit(0,-0.643,-0.2,1.89,0.071,0.49)
      repeatAlong "rib",8,i,moveBy((i.float32-3.5)*0.258,-0.106,-0.012):
        part "stile",box,walnut,stretch(0.016,0.969,0.033)
      repeatAlong "ledge",7,i,moveBy(0,(i.float32-3.5)*0.15,-0.012):
        part "slat",box,walnut,stretch(1.81,0.012,0.034)
  for j in -3..2:
    for k in -3..3:
      let live = j==0 and k==0
      let off = if live:a.travel else: 0'f32
      let i = (2-j)*7+k+3
      art.drawer(root().child("file" & $i,moveBy(k.float32*0.258,drawerY+0.15*j.float32,off)),i mod 10,live,a)

proc hands*(art:var Sculpture,a:Repair,insert=false) =
  let tool = root().child("screwdriver",a.toolPose)
  let hard = enamel(vec3(0.28,0.286,0.275),0.78,0.236)
  assembly art,tool:
    part "grip",driver,brass,pitch(radians(Turn/4))
    part "shank",shaft,hard,pitch(radians(Turn/4))
    part "tip",flat,hard,moveBy(0,0,0.0068)
    repeatAlong "band",4,i,moveBy(0,0,0.08+0.003*i.float32):
      part "lathe",torus(0.011,0.00067,32,6),trim,pitch(radians(Turn/4))
  for i in 0..1:
    let hand = root().child(if i==0:"driverHand" else:"steadyHand",
      if i==0:a.gripPose else:(if insert:a.pressPose else:bracePose())*stretch(0.917,0.90,0.908))
    let model = if i==0:
        (if a.load>0:powerGrip(squeeze=a.load) else:grip)
      elif insert and a.contact<1:
        palmRest(1-a.contact)
      else:press
    art.addHand(hand,model,handsFinish)
    assembly art,hand:
      part "linen",linenCuff,shirt
      # The insert carries the full forearm. At the desk the posed sleeve
      # meets the turned cuff a hand's breadth below the wrist.
      part "wool",sweater,wool,(if insert:identity[Local,Local]() else:
        moveBy(0,-0.031,0)*stretch(1,0.42,1))
      part "button",bolt,trim,fit(0.017,-0.043,-0.019,0.0043,0.0043,0.0026)
    if insert:
      art.put(hand,"sleeve",sweater,wool,moveBy(0,-0.05,0)*stretch(1.18,2.15,1.18))

proc disturbed*(art:var Sculpture,t:Tick) =
  let age = secs(t)-release
  if age<=0 or age>1.52: return
  let dust = ball(1,6,4)
  let chalk = enamel(vec3(0.61,0.453,0.241),0,0.78,glow=vec3(0.26,0.19,0.073))
  for i in scatter(228,1117):
    let u = age-i.draw(0,0.01,0.51)
    if u<=0: continue
    let a = i.draw(1,-0.7,1.43)
    let v = i.draw(2,0.079,0.31)
    let puff = 1-exp(-2.8*u)
    let x = i.draw(3,-0.117,0.059)+v*puff*0.54
    let y = drawerY+0.065+v*sin(a)*puff*0.46-0.093*u*u
    let z = 0.075+v*0.51*puff
    let r = i.draw(4,0.000085,0.00052)*ease(0,0.09,u)*ease(1.48,0.48,u)
    if r>0.00007:
      art.put(root(),"fleck" & $i.index,dust,chalk,fit(x,y,z,r,r*0.61,r))
