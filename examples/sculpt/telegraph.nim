## Brass wheelhouse instrument. Dimensions in metres, face in the XY plane.
import std/math
import sculpt/[effects,breakup]

func wear(p: ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let a = noise3(q*65)
  let b = noise3(q*690)
  let file = noise3(vec3(q[0]*125,q[1]*2500,q[2]*150))
  let oxide = ease(0.58,0.92,a*0.6'f32+b*0.4'f32)
  s.dye = s.dye*((0.6'f32+0.42'f32*b+0.24'f32*file)*(1-oxide))+vec3(0.015,0.08,0.059)*oxide
  s.roughness = 0.18'f32+file*0.18'f32+oxide*0.4'f32
  s.normal = Normal[World](p.normal.rawVec3+vec3(b-0.5,file-0.5,0)*0.048'f32)

func parchment(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let r = sqrt(q[0]*q[0]+q[1]*q[1])
  let shade = (1-0.65'f32*ease(0.128,0.158,r))*(0.75'f32+0.26'f32*noise3(q*590))
  s.emission = s.emission*shade
  s.dye = s.dye*shade

const
  brass = enamel(vec3(0.8,0.42,0.12),metal=0.81).coated(shader=wear)
  iron = enamel(vec3(0.071,0.094,0.096),metal=0.91).coated(shader=wear)
  copper = enamel(vec3(0.49,0.14,0.035),metal=0.8).coated(shader=wear)
  enamelRed = enamel(vec3(0.44,0.019,0.005),metal=0.22,roughness=0.22,coat=0.85)
  ink = enamel(vec3(0.011,0.006,0.004),metal=0,roughness=0.9)
  paper = enamel(vec3(0.41,0.29,0.135),metal=0,roughness=0.69,glow=vec3(0.84,0.37,0.084)).coated(shader=parchment)
  upright = radians(Turn/4)

proc disc(r,h:float32): Mesh =
  revolve(@[(0'f32,0'f32),(r,0'f32),(r,h),(0'f32,h)],96)

func strokes(c:char):string =
  # Pairs of digits in a 6 by 10 engraver's grid.
  case c
  of 'A': "003960 1454"
  of 'C': "591911000050" # unused
  of 'D': "00093967523000"
  of 'E': "69090060 0555"
  of 'F': "000969 0555"
  of 'H': "0009 0565 6069"
  of 'L': "090060"
  of 'N': "00096069"
  of 'O','0': "100108195968615010"
  of 'P': "00095968665505"
  of 'R': "00095968665505 3560"
  of 'S': "685919080615546361501001"
  of 'T': "0969 3930"
  of 'U': "090110506169"
  of 'W': "0910345069"
  of '1': "173930 1050"
  of '2': "08195968650060"
  of '3': "091959686555 25556361501001"
  of '4': "5950 590363"
  of '5': "690905556361501001"
  else: ""

proc lettering(art:var Sculpture, base: Mount, name, line:string, x,y,z,h:float32, finish:Finish) =
  let parent = base.child(name,moveBy(x,y,z))
  let stroke = blockMesh()
  let unit = h/9
  for i,c in line:
    var start = true
    var a,b:float32
    var j = 0
    let code = strokes(c)
    while j < code.len:
      if code[j] == ' ':
        start = true
        inc j
        continue
      let u = ((i.float32-(line.len-1).float32*0.5'f32)*9+float32(ord(code[j])-ord('0'))-3)*unit
      let v = (float32(ord(code[j+1])-ord('0'))-4.5'f32)*unit
      if not start and (u != a or v != b):
        let len = sqrt((u-a)*(u-a)+(v-b)*(v-b))
        let m = moveBy(0.5*(a+u),0.5*(b+v),0)*roll(radians(arctan2(v-b,u-a)))*
                stretch(len+unit*0.86,unit*1.28,0.00017)
        art.put(parent,$i & "-" & $j,stroke,finish,m)
      start = false
      a = u
      b = v
      j += 2

proc instrument(art:var Sculpture, base:Mount, value:float32, main:bool) =
  let cube = blockMesh()
  let ring = torus(0.155,0.006,128,14)
  assembly art,base:
    part "housing",disc(0.188,0.06),iron,pitch(upright)
    part "bezel",disc(0.18,0.021),brass,moveBy(0,0,0.055)*pitch(upright)
    part "seat",disc(0.162,0.007),ink,moveBy(0,0,0.074)*pitch(upright)
    part "dial",disc(0.154,0.003),paper,moveBy(0,0,0.079)*pitch(upright)
    part "lip",ring,brass,moveBy(0,0,0.084)*pitch(upright)
    part "outer",torus(0.18,0.005,120),copper,moveBy(0,0,0.072)*pitch(upright)
    part "fillet",torus(0.093,0.00073,128,5),ink,moveBy(0,0,0.0823)*pitch(upright)
    part "line",torus(0.089,0.00039,128,5),ink,moveBy(0,0,0.0823)*pitch(upright)
    repeatAlong "screw",10,j,roll(radians(Turn*float32(j)/10))*moveBy(0,0.169,0.076):
      part "head",disc(0.0043,0.0027),iron,pitch(upright)
      part "slot",cube,ink,moveBy(0,0,0.0027)*roll(radians(j.float32*3.71))*stretch(0.0068,0.0012,0.0002)
  for j in 0..60:
    let a = (0.5'f32-j.float32/60)*3.9'f32
    let major = j mod 5 == 0
    let size = if major: 0.014'f32 else: 0.007'f32
    art.put(base,"mark" & $j,cube,if j>54:enamelRed else: ink,roll(radians(a))*
      moveBy(0,0.146-size*0.5,0.0826)*stretch(if major:0.0026 else:0.001,size,0.00039))
  if main:
    for i,word in ["STOP","SLOW","HALF","FULL"]:
      let sector = base.child("sector" & $i,roll(radians([1.74'f32,0.305'f32,-0.53'f32,-1.57'f32][i])))
      art.lettering(sector,"legend",word,0,0.114,0.0826,0.0145,ink)
    art.lettering(base,"maker","AHEAD",0,-0.065,0.0826,0.015,ink)
  else:
    for i in 0..5:
      let a = 1.95'f32-0.78'f32*i.float32
      art.lettering(base,"num" & $i,$i,-sin(a)*0.111,cos(a)*0.111,0.0826,0.021,ink)
    art.lettering(base,"speed","KNOTS",0,-0.052,0.0826,0.014,ink)
  let arm = base.child("arm",moveBy(0,0,0.091)*roll(radians((0.5-value)*3.9)))
  assembly art,arm:
    part "index",extrude(@[[-0.011'f32,-0.037'f32],[0.011'f32,-0.037'f32],[0'f32,0.139'f32]],metres(0.005)),ink
    part "stripe",cube,enamelRed,moveBy(0,0.057,0.006)*stretch(0.0037,0.102,0.002)
    part "pivot",disc(0.029,0.013),iron,pitch(upright)
    part "boss",disc(0.022,0.017),brass,pitch(upright)
    part "stud",disc(0.009,0.021),copper,pitch(upright)
  if main:
    assembly art,arm:
      part "lever",blockMesh(vec3(0.026,0.198,0.015),metres(0.005)),brass,moveBy(0,0.094,0.034)
      part "insert",cube,iron,moveBy(0,0.097,0.042)*stretch(0.006,0.152,0.002)
      part "stem",disc(0.019,0.075),copper,moveBy(0,0.184,0.028)*pitch(upright)
      part "grip",ball(0.036),enamelRed,moveBy(0,0.184,0.115)
      part "cap",disc(0.038,0.011),brass,moveBy(0,0,0.029)*pitch(upright)
      part "spindle",disc(0.023,0.018),iron,moveBy(0,0,0.032)*pitch(upright)

proc wheelhouse*(t: Tick, engine: RunningState, secondsIn:float32): Exposure =
  let x = secondsIn
  result = composeShot(t,worldPoint(0.26-0.17*x,0.102+0.032*sin(x*2),0.91),
                         worldPoint(0.015,0.02,0.077),degrees(31),near=metres(0.015))
  template sky:untyped = result.light
  sky.key = vec3(0.82,0.53,0.35)
  sky.fill = vec3(0.097,0.155,0.19)
  sky.rim = vec3(0.18,0.72,0.94)
  sky.rimDir = unit(vec3(0.77,0.43,0.26))
  sky.bloom = 0.061
  sky.aperture = 0.006
  sky.vignette = 0.45
  sky.air.pointLight(worldPoint(-0.25,0.27,0.22),vec3(0.19,0.073,0.013),metres(0.08))
  let panel = enamel(vec3(0.012,0.105,0.102),metal=0.33,roughness=0.53).coated(shader=wear)
  let plate = blockMesh(vec3(0.47,0.51,0.055),metres(0.025))
  let cube = blockMesh()
  assembly result.art,root():
    part "bulkhead",cube,iron,moveBy(0,0,-0.11)*stretch(2,1,0.06)
    repeatAlong "panel",3,j,moveBy((float32(j)-1)*0.475,0,-0.032):
      part "cast",plate,panel
      repeatAlong "mount",4,k,moveBy((float32(k mod 2)-0.5)*0.412,(float32(k div 2)-0.5)*0.446,0.026):
        part "bolt",disc(0.011,0.009),brass,pitch(upright)
    repeatAlong "grille",12,j,moveBy(-0.34,0.15-0.026*j.float32,0):
      part "slit",cube,ink,stretch(0.125,0.012,0.014)
      part "cowl",cube,iron,moveBy(0,0.008,0.012)*pitch(radians(-0.46))*stretch(0.144,0.005,0.026)
    repeatAlong "lamp",3,j,moveBy(0.29,-0.075+0.075*j.float32,0.006):
      part "socket",disc(0.027,0.03),brass,pitch(upright)
      part "lens",ball(0.019),enamel(vec3(0.02,0.01,0.005),glow=(if j == 2 and engine.speedMps < 0.12:vec3(8,0.31,0.06) elif j == 0 and engine.throttle > 0.5:vec3(0.12,4,1) else:vec3(0.18,0.048,0.012))),moveBy(0,0,0.031)
  result.art.instrument(root().child("order",moveBy(0,0,0)),1'f32/3+2'f32/3*(engine.throttle-0.125'f32)/0.875'f32,true)
  result.art.instrument(root().child("speed",moveBy(0.469,0,0)*stretch(0.71,0.71,0.71)),min(1'f32,engine.speedMps*1.944'f32/5),false)
