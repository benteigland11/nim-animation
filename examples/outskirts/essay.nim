## Scene 2. Paper coordinates are millimetres across (+x) and down (+z).
import std/math
import sculpt/[cinema,letterpress]
import ./basin

const
  clause* = "absent any means of refusal."
  landing* = 0.71'f32
  release* = 2.49'f32
  scale = 36'f32
  steps = 256
var plate:Plate[4096,2048]
proc printEssay*(wording = clause) =
  ## Set once before rendering, never while shader workers are active.
  var lines:seq[Line]
  for i,text in [
    "the committee may proceed on behalf of the settlements.",
    "The council will take the silence of the three villages as",
    "evidence of consent. The vote is said to bind even those",
    "who were unable to make their objections known,",
    wording,
    "The report records the date of the hearing, the number",
    "present and the full cost of laying the canal. It makes",
    "no distinction between those who spoke in favour",
    "and those who could not attend the proceedings."]:
    lines.add Line(text:text,family:"Liberation Serif",centre:2048,
      baseline:1024+scale*(1.29+(i-4).float32*6.93),
      size:scale*(if i==4:3.88 else:3.74),italic:i==4)
  plate.typeset(lines)
printEssay()

proc stock(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3*1000
  let grain = noise3(q*10)
  let fibre = noise3(vec3(q[0]*5+q[2]*8,q[2]*29,3.1))
  let tooth = noise3(q*28)
  let speck = ease(0.77,0.97,tooth)
  let ink = plate.coverage(q[0]*scale+2048+(grain-0.5)*1.43,
                           q[2]*scale+1024+(tooth-0.5)*1.38)
  let warm = vec3(0.696,0.598,0.458)*(0.36+0.46*grain+0.41*fibre+0.41*tooth-0.27*speck)
  let black = vec3(0.026,0.018,0.011)*(0.47+1.22*tooth)
  s.dye = warm+(black-warm)*ink
  s.normal = Normal[World](p.normal.rawVec3+vec3(grain-0.5,0,fibre-0.5)*0.45)

func mark(u:float32):Vec3 =
  let a = 0.857'f32+u*6.68'f32
  vec3(26.5*cos(a)+0.18*sin(3*a)+0.44*u,0,
      -3.94*sin(a)+0.15*cos(3*a)+0.16*sin(2*a)-0.68*u+0.35)

const distances = block:
  var table:array[steps+1,float32]
  for i in 1..steps:
    table[i] = table[i-1]+length(mark(i/steps)-mark((i-1)/steps))
  for i in 0..steps: table[i] /= table[steps]
  table

func stroke*(t:Tick):float32 =
  # Travel by arc length. A slight hesitation before closing the loop.
  let u = clamp((secs(t)-landing)/(release-landing),0'f32,1'f32)
  let path = (0.73*u+0.27*ease(0,1,u)+0.021*sin(u*Turn*2)).float32
  var a = 0
  var b = steps
  while b-a>1:
    let mid = (a+b) div 2
    if distances[mid]<path: a=mid
    else: b=mid
  clamp((a.float32+(path-distances[a])/(distances[b]-distances[a]))/steps,0'f32,1'f32)

func touch*(t:Tick):Vec3 =
  let a = ease(landing,0,secs(t))
  let b = ease(release,3.16,secs(t))
  (mark(stroke(t))+vec3(11*a+26*b,12*a+24*b,-4*a-8*b))*0.001

func scarlet(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let tooth = noise3(q*19600)
  let wash = 0.67+tooth*0.45+ease(0.65,1,abs(2*p.u-1))*0.48
  s.dye = s.dye*wash
  s.roughness = 0.32+0.38*(1-ease(0.76,1,p.v))

proc lineMesh(t:Tick):Mesh =
  let stop = stroke(t)
  patch(2,max(2,int(ceil(steps*stop))),proc(u,v:float32):Point[Local] =
    let f = v*stop
    let c = mark(f)
    let d = unit(mark(f+0.0001)-mark(f-0.0001))
    let width = (0.21+0.056*sin(f*Turn*2)+0.019*sin(385*f))*
                (0.44+0.56*ease(0,0.029,f))*(1-0.74*ease(0.979,1,f))
    Point[Local]((c+vec3(-d[2],0,d[0])*(width*(2*u-1))+vec3(0,0.012+0.003*f,0))*0.001))

func brass(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let u = abs(q[0])
  let y = q[1]
  let grain = noise3(vec3(q[0]*28,y*3,q[2]*50))
  let vent = sqrt(q[0]*q[0]+(y-6.6'f32)^2)
  let filigree = abs(y-7.81+0.73*u+0.11*sin(u*6))
  let etched = filigree<0.077 or abs(filigree-0.27)<0.046 or abs(u-0.91-0.21*(y-3.7))<0.039
  if (u<0.048 and y<6.59) or vent<0.31:
    s.dye = vec3(0.013,0.002,0.001)
    s.roughness = 0.76
  elif etched:
    s.dye = s.dye*0.32
    s.roughness = 0.45
  else:
    s.roughness = 0.185+0.17*grain
    s.normal = Normal[World](p.normal.rawVec3+vec3(grain-0.5,0,0)*0.087)

let
  paper = blockMesh(vec3(0.214,0.00032,0.294))
  goldNib = enamel(vec3(0.86,0.545,0.203),0.91,0.21).coated(shader=brass)
  collar = enamel(vec3(0.72,0.41,0.15),0.92,0.19)
  resin = enamel(vec3(0.245,0.006,0.003),0.13,0.26,coat=0.67)
  ebonite = enamel(vec3(0.014,0.009,0.006),0.1,0.3)
  nib = patch(48,64,proc(u,v:float32):Point[Local] =
    let y = v*13.1
    let w = 0.16+0.22*v+2.44*pow(v,1.43'f32)+0.94*ease(0.07,0.61,v)*(1-ease(0.64,0.91,v))
    let x = (2*u-1)*w
    localPoint(x,y,0.068+2.4*v*v-0.156*x*x))
  feed = revolve(@[(0'f32,3.16'f32),(0.46'f32,3.61'f32),(1.65'f32,10.6'f32),(2.21'f32,13.3'f32)],40)
  grip = revolve(@[(0'f32,12.2'f32),(3.64'f32,12.2'f32),(3.94'f32,12.5'f32),
        (4.01'f32,12.9'f32),(3.82'f32,13.7'f32),(3.68'f32,15.8'f32),
        (4.59'f32,26.1'f32),(4.74'f32,27.5'f32),(4.8'f32,82'f32)],72)
  ring = revolve(@[(3.9'f32,12.88'f32),(4.047'f32,12.99'f32),(4.02'f32,13.52'f32),(3.86'f32,13.58'f32)],72)

proc hand(art:var Sculpture,t:Tick) =
  let tip = touch(t)
  let f = stroke(t)
  let pivot = moveBy(tip[0],tip[1]+0.00018,tip[2])*yaw(radians(0.39+0.13*sin(f*Turn)))*
    roll(radians(-0.91+0.09*cos(f*Turn)))*yaw(radians(-0.34))*stretch(0.001,0.001,0.001)
  assembly art,root().child("pen",pivot):
    part "iridium",ball(0.183,20,10),collar
    part "nib",nib,goldNib
    part "feed",feed,ebonite,moveBy(0,0,-0.47)
    part "lacquer",grip,resin
    part "band",ring,collar
    part "fillet",ring,collar,moveBy(0,12.86,0)*stretch(1.15,1,1.15)

proc essay*(t:Tick):Exposure =
  let f = ease(0,3.98,secs(t))
  let eye = worldPoint(-0.013+0.019*f,0.092-0.011*f,0.083-0.008*f)
  result = composeShot(t,eye,worldPoint(0,0,0),near=metres(0.004))
  result.photograph(lens(40,15,6.3),metres(length(eye-worldPoint(0,0,0))))
  result.light.keyDir = unit(vec3(-0.87,0.54,-0.61))
  result.light.key = vec3(2.51,1.61,0.79)
  result.light.rimDir = unit(vec3(0.7,0.52,0.91))
  result.light.rim = vec3(0.19,0.24,0.32)
  result.light.fill = vec3(0.45,0.45,0.53)
  result.light.contactRange = 0.0041
  result.light.keySpread = 0.22
  result.light.roughnessAttenuation = true
  result.light.exposure = 0.98
  result.light.bloom = 0.054
  result.light.vignette = 0.61
  assembly result.art,root():
    part "essay",paper,enamel(vec3(0.68,0.52,0.32),0,0.84).coated(shader=stock),moveBy(0,-0.00016,0)
  if secs(t)>landing:
    assembly result.art,root():
      part "correction",lineMesh(t),enamel(vec3(0.37,0.004,0.003),0,0.41).coated(shader=scarlet)
  result.art.hand(t)

proc macroLens*(t:Tick):Exposure =
  result = essay(t)
  let shot = result.light
  result.light = meshLights(1)
  result.light.aperture = shot.aperture
  result.light.focus = shot.focus
  result.light.stratifyLens = true
  result.light.vignette = 0.55
  result.light.bloom = 0.043
  let panel = patch(1,1,proc(u,v:float32):Point[Local] = localPoint(u-0.5,v-0.5,0))
  assembly result.art,root():
    part "window",panel,enamel(coal,glow=vec3(27,17,8.6)),
      moveBy(-0.119,0.054,-0.088)*yaw(radians(0.94))*stretch(0.084,0.107,1)
    part "bounce",panel,enamel(coal,glow=vec3(1.7,1.98,2.51)),
      moveBy(0.11,0.126,0.062)*pitch(radians(Turn/4))*stretch(0.152,0.124,1)
