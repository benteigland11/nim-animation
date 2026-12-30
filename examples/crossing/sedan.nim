## One city sedan as parts, so a street can batch it and a fight can crush it.
## Four and a half metres long, wheels on y=0, facing -Z.
import sculpt/compose

type SedanTrim* {.pure.} = enum body,glass,black,iron,white,tail,rubber,rim,ivory
let tyre* = revolve(@[(0.01'f32,-0.48'f32),(0.86'f32,-0.48'f32),(1'f32,-0.36'f32),
                   (1'f32,0.36'f32),(0.86'f32,0.48'f32),(0.01'f32,0.48'f32)],16)

# Loft the sill, beltline and glasshouse from one transverse section family.
proc coach(sections:openArray[array[4,float32]]):Mesh =
  var ring:seq[seq[Point[Local]]]
  for row in sections:
    let (z,w,y,b)=(row[0],row[1],row[2],row[3])
    ring.add @[localPoint(w,b,z),localPoint(w,y-0.07,z),localPoint(w*0.88,y,z),
      localPoint(0,y+0.031,z),localPoint(-w*0.88,y,z),localPoint(-w,y-0.07,z),
      localPoint(-w,b,z),localPoint(0,b-0.02,z)]
  loft(ring)
let lower* = coach([[-2.34'f32,0.68,0.71,0.29],[-2.14'f32,0.88,0.81,0.21],
  [-1.24'f32,0.91,0.91,0.19],[1.64'f32,0.905,0.97,0.19],[2.25'f32,0.84,0.9,0.28]])
let glazing* = coach([[-1.29'f32,0.838,0.99,0.83],[-0.45'f32,0.687,1.45,0.86],
  [0.78'f32,0.68,1.46,0.88],[1.61'f32,0.83,1.01,0.89]])
let roof* = blockMesh(vec3(1.34,0.093,1.43),metres(0.041),1)

proc sedanParts*(car:Pose,taxi:bool,unitBox:Mesh,
                 put:proc(trim:SedanTrim,shape:Mesh,at:Pose,w,h,d:float32)) =
  ## Hands over one part at a time with its trim, place and size.
  template bar(k:SedanTrim,u,y,v,ww,hh,dd:float32) =
    put(k,unitBox,car*moveBy(u,y,v),ww,hh,dd)
  put(SedanTrim.body,lower,car,1,1,1)
  put(SedanTrim.glass,glazing,car,1,1,1)
  put(SedanTrim.body,roof,car*moveBy(0,1.467,0.16),1,1,1)
  bar(SedanTrim.body,0,0.536,2.25,1.67,0.534,0.044)
  bar(SedanTrim.body,0,0.512,-2.34,1.37,0.409,0.05)
  bar(SedanTrim.black,0,0.49,-2.38,0.74,0.193,0.025)
  bar(SedanTrim.white,0,0.58,2.28,0.41,0.16,0.04)
  bar(SedanTrim.iron,0,0.35,2.27,1.63,0.065,0.048)
  if taxi:
    bar(SedanTrim.black,0,1.55,0.12,0.71,0.13,0.34)
    bar(SedanTrim.ivory,0,1.643,0.12,0.62,0.106,0.33)
  for side in [-1'f32,1]:
    bar(SedanTrim.tail,side*0.628,0.765,2.27,0.397,0.127,0.05)
    bar(SedanTrim.white,side*0.545,0.65,-2.365,0.31,0.1,0.05)
    bar(SedanTrim.body,side*0.904,1.012,-0.73,0.22,0.121,0.16)
    bar(SedanTrim.rim,side*0.914,0.79,0.44,0.022,0.04,0.175)
    bar(SedanTrim.iron,side*0.9,0.888,0.14,0.024,0.033,2.57)
    bar(SedanTrim.black,side*0.702,1.174,0.184,0.045,0.547,0.121)
    for v in [-1.47'f32,1.43]:
      let wheel=car*moveBy(side*0.88,0.33,v)*roll(radians(1.570796))
      put(SedanTrim.rubber,tyre,wheel,0.33,0.214,0.33)
      put(SedanTrim.rim,tyre,wheel,0.198,0.232,0.198)
