## Repeatable office dressing. The desktop is the datum. No readable writing.
import std/math
import ./basin

func walnut(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.position.rawVec3
  let a = noise3(q*13)
  let b = noise3(vec3(q[0]*26,q[1]*78,q[2]*91+a*4))
  let c = noise3(vec3(q[0]*33,q[1]*273,q[2]*552+5*a+3*b))
  let grain = sin(q[2]*281+15*a+4*b+3*c)
  let pore = noise3(q*787)
  let scratches = noise3(vec3(q[0]*55,q[1]*316,q[2]*1593))
  let scuff = noise3(vec3((q[0]+q[2])*114,(q[0]-q[2])*780,0.91))
  let seam = ease(0.982,1,cos(47*q[2]+0.23*a))
  let ring = abs(sqrt((q[0]+0.121'f32)^2+(q[2]-0.423'f32)^2)-0.032)
  let faded = ease(0.0024,0,ring)*(0.5+a)
  s.dye = s.dye*(0.35+0.29*b+0.21*c+grain*0.095+0.21*scratches-0.19*faded+0.24*pore+0.24*scuff-0.13*seam)
  s.roughness = 0.71+0.033*grain+0.17*c
  s.normal = Normal[World](p.normal.rawVec3+vec3(b-0.5,0,c*0.64+pore*0.36-0.5)*0.032)

func stoneware(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let a = noise3(q*53)
  let b = noise3(q*649)
  let freckle = ease(0.801,0.91,b)
  let y = q[1]+0.00036*b+0.0031*a+0.0006*sin(q[0]*466)
  let glaze = ease(0.014,0.015,y)
  let rim = ease(0.092,0.096,y)
  let clay = vec3(0.407,0.253,0.126)
  let porcelain = vec3(0.65,0.586,0.45)*(0.96+0.037*sin(y*781+a))
  s.dye = (clay+(porcelain-clay)*(glaze*(1-rim)))*(0.73+0.44*a-0.61*freckle)
  s.coat = 0.39*glaze
  s.roughness = 0.56-0.32*glaze
  s.normal = Normal[World](p.normal.rawVec3+vec3(b-0.5,sin(q[1]*1101),a-0.5)*0.016)

func folio(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let f = noise3(q*177)
  let k = sin(q[1]*19600+1.1*f+2.2*sin(q[1]*550))
  s.dye = s.dye*(0.78+0.26*f+0.13*k+0.077*sin(q[1]*3320))
  s.normal = Normal[World](p.normal.rawVec3+vec3(0,k*0.11,0))

func linen(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let a = noise3(q*45)
  let b = noise3(q*291)
  let weave = sin(q[0]*1850)*cos(q[1]*2167)
  let rub = ease(0.61,0.82,0.44*a+0.56*b)
  s.dye = s.dye*(0.49+0.62*a+0.45*b+0.18*weave)+vec3(0.16,0.089,0.04)*rub
  s.normal = Normal[World](p.normal.rawVec3+vec3(b-0.5,weave,a-0.5)*0.061)

func worn(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.position.rawVec3
  let v = noise3(q*23)*0.46'f32+noise3(q*167)*0.38'f32+noise3(q*720)*0.16'f32
  let flake = ease(0.674,0.69,v)
  s.dye = s.dye*(0.79+v*0.38)*(1-flake)+vec3(0.053,0.029,0.016)*flake
  s.roughness = 0.47+0.29*v

func marks(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  # A layout of line lengths, ink density, margins and edits, with no alphabet.
  let x = p.u
  let y = p.v
  let row = (y-0.08'f32)*43
  let n = floor(row).int32
  let f = row-n.float32
  let word = tile(306,int32(floor(x*19)),n)
  let cx = x*164
  let ch = tile(304,int32(floor(cx)),n)
  let margin = tile(304,0,n)
  let fiber = noise3(vec3(x*513,y*710,7.89))
  let inText = x > 0.114 and x < 0.87-margin.draw(1)*(if n mod 7==6:0.52 else:0.057)
  let line = inText and f>0.26 and f<0.55+0.22*ch.draw(3) and n in 0..35 and n mod 7!=0
  let dx = cx-floor(cx)
  let ink = line and word.draw(2)>0.099 and ch.draw(4)>0.11 and
    (dx<0.27 or abs(f-0.49)<0.065 or (dx<0.78 and dx>0.55) or abs(f-0.32)<0.035)
  s.dye = s.dye*((if ink: 0.075'f32+ch.draw(1)*0.34'f32 else: 0.96'f32)+fiber*0.072)
  let q = vec3(x*1.6,y*32,0.87)
  let ring = (x-0.574'f32)*6.5'f32
  let dy = (y-0.414'f32+0.033'f32*(x-0.574'f32))*23
  let radius = sqrt(ring*ring+dy*dy)
  let pos = y+0.004*sin(31*x)
  if abs(radius-0.94-0.13*noise3(q))<0.042 or
     (x>0.18 and x<0.68 and abs(pos-0.606)<0.0024) or
     (x>0.91 and x<0.92 and y>0.51 and y<0.618):
    s.dye = vec3(0.39,0.014,0.008)*(0.75+0.49*fiber)

let
  wood = enamel(vec3(0.148,0.056,0.019),0.04,0.54,coat=0.015).coated(shader=walnut)
  ceramic = enamel(vec3(0.65,0.62,0.5),0,0.25).coated(shader=stoneware)
  binding = enamel(vec3(0.63,0.455,0.262),0,0.86).coated(shader=folio)
  brass = enamel(vec3(0.62,0.338,0.117),0.86,0.26).coated(shader=worn)
  trim = enamel(vec3(0.175,0.212,0.191),0.27,0.41).coated(shader=worn)
  leaf = enamel(vec3(0.73,0.633,0.477),0,0.98).coated(shader=marks)
  sheet = patch(18,24,proc(u,v:float32):Point[Local] =
    let x = u-0.5'f32
    let y = v-0.5'f32
    localPoint(x*0.214,0.0013*y*y+0.00095*x*x+0.0026*ease(0.20,0.5,x)*ease(0,0.47,-y),y*0.294))
  cup = revolve(@[(0'f32,0.005'f32),(0.029'f32,0.005'f32),(0.030'f32,0'f32),
    (0.033'f32,0'f32),(0.034'f32,0.0037'f32),(0.035'f32,0.0045'f32),(0.038'f32,0.0053'f32),(0.040'f32,0.0064'f32),(0.0418'f32,0.008'f32),(0.0431'f32,0.010'f32),(0.044'f32,0.014'f32),
    (0.045'f32,0.024'f32),(0.044'f32,0.047'f32),(0.0417'f32,0.078'f32),
    (0.0422'f32,0.094'f32),(0.0416'f32,0.096'f32),(0.0403'f32,0.0964'f32),
    (0.0392'f32,0.0958'f32),(0.0386'f32,0.094'f32),(0.0382'f32,0.078'f32),
    (0.0392'f32,0.02'f32),(0.033'f32,0.014'f32),(0'f32,0.014'f32)],92)
  handle = sweep(proc(v:float32):Point[Local]=
    localPoint(-0.039-0.031*sin(Turn*0.5*v),0.052+0.029*cos(Turn*0.5*v),0),
    proc(v:float32):float32=0.0052+0.0028*(1-sin(Turn*0.5*v)),42,14)
  drink = revolve(@[(0.0392'f32,0.078'f32),(0.0379'f32,0.076'f32),(0.036'f32,0.0755'f32),
                 (0'f32,0.0755'f32)],84)

proc volume(art:var Sculpture,base:Mount,w,h,d:float32,dye:Vec3) =
  let leather = enamel(dye,0.02,0.76).coated(shader=linen)
  let cover = blockMesh(vec3(w,0.0035,d),metres(0.0008),1)
  let blockPages = blockMesh(vec3(w-0.008,h-0.006,d-0.005),metres(0.001),1)
  let spine = blockMesh(vec3(w,h,0.012),metres(0.005),3)
  assembly art,base:
    part "bottom",cover,leather,moveBy(0,0.00175,0)
    part "top",cover,leather,moveBy(0,h-0.00175,0)
    part "pages",blockPages,binding,moveBy(0,h*0.5,0.001)
    part "back",spine,leather,moveBy(0,h*0.5,-d*0.5)
    repeatAlong "inset",2,i,moveBy((2*i.float32-1)*w*0.41,h*0.5,-d*0.5-0.006):
      part "line",box,brass,stretch(0.0013,h*0.64,0.0006)

proc study*(art:var Sculpture,cleared=false) =
  let mug = root().child("stoneware",moveBy(-0.121,0,0.423)*yaw(radians(0.39)))
  let desk = root().child("study",moveBy(0,0,0))
  assembly art,desk:
    part "desk",box,wood,fit(0,-0.036,0.505,2.68,0.072,0.96)
    part "sill",box,trim,fit(0,0.025,0.042,2.4,0.054,0.12)
    part "bead",box,dark,fit(0,0.056,0.016,2.4,0.01,0.023)
    repeatAlong "casement",4,i,moveBy(-0.672+0.52*i.float32,0,0):
      part "steel",box,trim,fit(0,0.81,0,0.039,1.59,0.061)
      part "lip",box,trim,fit(0,0.81,0.038,0.022,1.59,0.027)
      part "gasket",box,dark,fit(0,0.81,-0.024,0.049,1.59,0.017)
      part "bevel",box,brass,fit(0.012,0.81,0.037,0.001,1.59,0.006)
  if cleared:
    let inverted = root().child("stoneware",moveBy(-0.112,0.0966,0.409)*yaw(radians(0.38))*pitch(radians(Turn/2)))
    assembly art,inverted:
      part "cup",cup,ceramic
      part "loop",handle,ceramic
    let bead = ball(1,12,7)
    let wet = enamel(vec3(0.132,0.081,0.043),0.06,0.16,coat=0.81)
    for i in scatter(11,1232):
      let a = i.draw(0,0,Turn)
      let r = i.draw(1,0.012,0.027)
      let size = i.draw(2,0.00029,0.00172)
      assembly art,inverted:
        part "drop" & $i.index,bead,wet,fit(r*cos(a),0.005,r*sin(a),size,size*0.46,size*0.81)
    return
  let palette = [vec3(0.038,0.112,0.107),vec3(0.142,0.044,0.023),vec3(0.091,0.063,0.038),
                 vec3(0.029,0.054,0.068),vec3(0.16,0.104,0.048)]
  var height = 0'f32
  for i in scatter(5,38):
    let h = i.draw(1,0.019,0.044)
    let place = root().child("stack" & $i.index,moveBy(-0.349+i.draw(3,-0.019,0.012),height,0.303)*
                       yaw(radians(i.draw(4,-0.38,0.14))))
    art.volume(place,i.draw(5,0.246,0.305),h,i.draw(6,0.167,0.211),palette[i.index])
    height += h
  for i in scatter(8,351):
    let thick = i.draw(1,0.023,0.041)
    let h = i.draw(2,0.212,0.274)
    let place = root().child("shelf" & $i.index,moveBy(0.312+0.042*i.index.float32,h*0.5,0.183)*
        yaw(radians(i.draw(4,-0.08,0.04)))*roll(radians(-Turn/4))*yaw(radians(Turn/2)))
    art.volume(place,h,thick,0.145,palette[i.index mod palette.len])
  for note in 0..1:
    let tint = if note==0: vec3(0.58,0.295,0.067) else: vec3(0.33,0.077,0.022)
    assembly art,desk:
      part "marker" & $note,box,enamel(tint,0,0.84),fit(-0.271+0.055*note.float32,
        0.058+0.043*note.float32,0.421,0.018,0.00068,0.087)
  assembly art,mug:
    part "cup",cup,ceramic
    part "loop",handle,ceramic
    part "drink",drink,enamel(vec3(0.024,0.009,0.003),0.06,0.097,coat=0.6)
  for i in scatter(12,27):
    let u = i.draw(0)
    let x = 0.085+0.023*u
    let y = 0.00031*i.index.float32
    let rot = i.draw(1,-0.21,0.23)
    assembly art,desk:
      part "draft" & $i.index,sheet,leaf,moveBy(x,y+0.00047,0.439+0.044*u)*yaw(radians(rot))
  let pen = root().child("pen",moveBy(0.153,0.0084,0.521)*yaw(radians(0.42))*roll(radians(-Turn/4)))
  let shaft = revolve(@[(0'f32,-0.08'f32),(0.0038'f32,-0.08'f32),(0.0044'f32,0.03'f32),
    (0.0041'f32,0.059'f32),(0.0036'f32,0.062'f32),(0'f32,0.062'f32)],24)
  let point = revolve(@[(0.00377'f32,-0.08'f32),(0.00066'f32,-0.094'f32)],20)
  let tip = revolve(@[(0.0007'f32,-0.094'f32),(0.00009'f32,-0.097'f32)],14)
  assembly art,pen:
    part "lacquer",shaft,enamel(vec3(0.37,0.017,0.006),0.14,0.37)
    part "nib",point,brass
    part "tip",tip,dark
    part "clip",box,brass,fit(0.005,0.045,0,0.0012,0.031,0.0018)
    part "cap",box,brass,fit(0,0.059,0,0.0069,0.004,0.0069)

proc steam*(air:var Atmosphere,t:Tick) =
  ## Follow two continuous streams of condensation in the draft.
  air = mist(worldPoint(-0.224,0.077,0.319),worldPoint(0.043,0.385,0.526),
             0,vec3(2.98,2.23,1.41),[58,72,43],metres(0.006))
  for stream in 0..1:
    for i in 0..<72:
      let u = i.float32/72
      let phase = stream.float32*4.91+secs(t)*2.1-u*8.6
      let dx = (0.014+u*0.019)*sin(phase)+u*u*0.052
      let dz = 0.013*cos(phase*1.33)+u*0.023*sin(phase*0.76)
      let size = 0.009+u*0.025+0.005*sin(phase*1.5)
      let weight = (1-ease(0.03,0.79,u))*ease(0,0.11,u)
      air.puff(worldPoint(-0.121+dx,0.081+0.267*u,0.423+dz),metres(size),
        (1.08+0.58*sin(phase))*weight)
