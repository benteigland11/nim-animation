## Scene 1. Approach to the old stone viaduct on the university ridge.
import std/math
import sculpt/cinema
import ./basin, ./canopy

func granite(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.position.rawVec3
  let a = noise3(q*0.74)
  let b = noise3(q*3.44)
  let c = noise3(q*17.6)
  let x = (q[0]+q[2]*0.45)*1.37
  let y = q[1]*2.91
  let blockId = tile(781,int32(floor(x+floor(y)*0.5)),int32(floor(y)))
  let seam = min(abs(sin(Turn*0.5*(x+floor(y)*0.5))),abs(sin(Turn*0.5*y)))
  let damp = noise3(vec3(3*q[0],q[1]*0.16,q[2]*2.9))
  s.dye = s.dye*(0.24+0.42*a+0.34*b+0.31*c+0.19*blockId.draw(2)-0.31*damp)*(0.72+0.28*ease(0,0.22,seam))
  s.normal = Normal[World](p.normal.rawVec3+vec3(b-0.5,c-0.5,damp-0.5)*0.24)

func brushed(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let x = p.position.x
  let sky = ease(-0.37,0.19,p.normal.rawVec3[1])
  let glint = exp(-abs(x+17)*0.27)
  let fluting = pow(max(0'f32,sin(44*q[1])),8)
  let streak = noise3(vec3(q[0]*1.6,q[1]*56,q[2]*6))
  s.emission = vec3(0.15,0.157,0.164)*(0.58+sky)*(0.69+streak*0.36+fluting*0.44)+
     vec3(1,0.624,0.24)*(glint*(0.41+fluting*5.7))
  s.roughness = 0.28+0.28*streak

let
  ashlar = enamel(vec3(0.32,0.263,0.194),0.02,0.94).coated(shader=granite)
  lintel = enamel(vec3(0.48,0.42,0.313),0.03,0.78).coated(shader=granite)
  brick = enamel(vec3(0.34,0.103,0.047),0.01,0.86).coated(shader=granite)
  slate = enamel(vec3(0.048,0.068,0.076),0.21,0.54)
  copper = enamel(vec3(0.071,0.15,0.12),0.56,0.51)
  metal = enamel(vec3(0.34,0.38,0.41),0.62,0.49).coated(shader=brushed)
  glass = enamel(vec3(0.028,0.037,0.046),0.7,0.19)
  arch = patch(48,1,proc(u,v:float32):Point[Local] =
    let a = u*Turn*0.5
    localPoint(9.12*cos(a),-11.6+8.83*sin(a)*(1-v)+10.21*v,2.34))
  soffit = patch(48,1,proc(u,v:float32):Point[Local] =
    let a = u*Turn*0.5
    localPoint(9.12*cos(a),-11.6+8.83*sin(a),2.34-4.68*v))
  wedge = extrude(@[[9.04'f32,0.009'f32],[9.81'f32,0.009'f32],
    [9.756'f32,0.977'f32],[8.995'f32,0.898'f32]],metres(0.21))

func approach*(t:Tick):float32 =
  let sec = clamp(secs(t),0'f32,7.2'f32)
  47.2'f32-21.2'f32*sec+1.45'f32*sec*sec

proc commute*(art:var Sculpture,lead:float32,night=false) =
  let metal = if night: enamel(vec3(0.091,0.092,0.096),0.26,0.69) else: metal
  let route = root().child("ridge",moveBy(0,-7.3,0)*yaw(radians(0.58)))
  art.railway(route,lead,metal,true,night)
  let amber = enamel(coal,glow=vec3(2.31,1.16,0.41))
  let lamp = enamel(coal,glow=vec3(14,10,5))
  let cab = blockMesh(vec3(0.28,1.84,3.03),metres(0.13),3)
  let convoy = route.child("equipment",moveBy(lead,1.98,0))
  if night:
    let fabric = enamel(vec3(0.038,0.034,0.031),0,0.9)
    let head = ball(1,10,8)
    for i in scatter(45,248):
      let pane = (i.index mod 9-4).float32*1.55+(i.index div 9).float32*15.56
      let x = i.draw(1,-0.32,0.27)
      let bay = convoy.child("bay" & $i.index,moveBy(pane,0,1.679))
      assembly art,bay:
        part "back",box,fabric,fit(0,-0.061,0,1.3,0.297,0.025)
        part "bar",box,dark,fit(-0.32,0.41,0.009,0.053,1.03,0.013)
      if i.draw(2)<0.69:
        assembly art,bay:
          part "shoulders",head,fabric,fit(x,0.058,0,0.235,0.194,0.043)
          part "head",head,fabric,fit(x-0.037,0.245,0,0.119,0.152,0.034)
  assembly art,convoy:
    part "windscreen",cab,glass,moveBy(-7.54,0.34,0)
    part "destination",box,amber,fit(-7.69,0.927,0,0.03,0.23,1.25)
    part "headlamp",box,lamp,fit(-7.58,-0.71,-1.05,0.19,0.23,0.4)
    part "bar",box,dark,fit(-7.68,0.2,0.37,0.12,1.39,0.11)
    part "pilot",box,dark,fit(-7.59,-1.26,0,0.42,0.23,2.85)
    part "hitch",box,ashlar,fit(-7.99,-1.21,0,0.52,0.36,0.56)
    repeatAlong "coach",5,i,moveBy(i.float32*15.56,0,0):
      repeatAlong "axle",2,k,moveBy((k.float32-0.5)*10.7,0,0):
        part "truck",box,dark,fit(0,-1.49,0,2.43,0.69,2.93)
        part "insulator",box,slate,fit(0,1.63,0,1.3,0.25,1.5)
        part "strip",box,amber,fit(0,0.86,1.695,0.53,0.142,0.035)
        part "drain",box,dark,fit(0,-1.07,1.621,1.29,0.19,0.044)
      repeatAlong "rib",4,j,moveBy(0,-1.13+j.float32*0.099,1.609):
        part "bead",box,metal,stretch(14.45,0.039,0.062)
      repeatAlong "exhaust",13,j,moveBy(0.411*j.float32-2.5,1.81,0):
        part "outlet",box,slate,stretch(0.13,0.11,1.86)
      repeatAlong "door",2,k,moveBy((k.float32-0.5)*9.32,0,1.726):
        part "pane",box,glass,fit(0,0.25,0,1.19,1.12,0.08)
        part "split",box,metal,fit(0,-0.28,0.06,0.052,2.46,0.05)
        part "mark",box,amber,fit(0,1.08,0,0.37,0.103,0.12)
      repeatAlong "reflection",9,k,moveBy((k.float32-4)*1.55,0.53,1.68):
        part "sky",box,glass,stretch(1.27,0.43,0.022)
        part "trim",box,dark,fit(0,-0.19,0.016,1.27,0.064,0.03)
  assembly art,route:
    repeatAlong "pier",10,i,moveBy((i.float32-5)*21.7+6.9,0,0):
      part "abutment",box,ashlar,fit(0,-20,0,3.58,37.1,4.68)
      part "spring",box,lintel,fit(0,-11.79,0,4.08,0.56,5.11)
      part "foot",box,ashlar,fit(0,-30.1,0,4.14,13,5.11)
      part "belt",box,lintel,fit(0,-2.21,2.37,21.7,0.24,0.34)
      part "face",arch,ashlar,moveBy(10.85,0,0)
      part "vault",soffit,ashlar,moveBy(10.85,0,0)
      group "trim",moveBy(10.85,-11.6,2.32)*stretch(1,0.968,1):
        repeatAlong "ring",31,k,roll(radians(k.float32*Turn/62)):
          part "stone",wedge,lintel
        part "key",box,lintel,fit(0,9.47,0.18,0.91,1.28,0.38)
    repeatAlong "feeder",2,i,moveBy(0,-1.24-0.23*i.float32,2.65):
      part "tube",box,dark,stretch(211,0.15,0.14)

func slateTiles(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let row = floor(q[1]*7.6)
  let z = q[2]*3.4+row*0.5
  let lichen = noise3(p.position.rawVec3*0.47)
  let a = tile(263,int32(row),int32(floor(z))).draw(1)
  s.dye = s.dye*(0.34+0.79*lichen+0.76*a)
  s.roughness = 0.49+0.31*a
  s.normal = Normal[World](p.normal.rawVec3+vec3(a*0.12,0.05*cos(q[1]*47),0))

proc spray(seed:uint32):Mesh =
  ## A distributed shell of small sprays. The shaded core fills distant gaps.
  result = Mesh()
  for k in scatter(141,seed):
    let y = k.draw(1,-0.89,1)
    let r = sqrt(1-y*y)
    let a = k.draw(2)*Turn
    let n = vec3(cos(a)*r,y,sin(a)*r)
    let base = n*k.draw(3,0.78,1.12)
    let across = vec3(-sin(a),0,cos(a))
    let along = cross(across,n)
    for j in scatter(4,k.index.uint32+5521):
      let b = j.draw(1)*Turn
      let u = (across*cos(b)+along*sin(b))*j.draw(2,0.06,0.16)
      let v = (along*cos(b)-across*sin(b))*j.draw(3,0.038,0.115)
      let c = base+v+u
      let i = result.vertices.len.int32
      for p in [c-u-v,c+u-v,c+v+n*j.draw(4,0.012,0.14)]:
        result.vertices.add Point[Local](p)
        result.normals.add Normal[Local](unit(n+u*3))
        result.uv.add [0'f32,0'f32]
      result.triangles.add [i,i+1,i+2]

let
  sprays = [spray(531),spray(783),spray(223)]
  roofTile = enamel(vec3(0.095,0.123,0.141),0.16,0.56).coated(shader=slateTiles)
proc college*(art:var Sculpture,where:Mount) =
  let roof = extrude(@[[-10'f32,0'f32],[10'f32,0'f32],[0'f32,6.2'f32]],metres(46))
  let cap = revolve(@[(4.32'f32,0'f32),(3.78'f32,0.56'f32),(3.14'f32,0.69'f32),
      (3.02'f32,1.64'f32),(2.44'f32,2.78'f32),(1.46'f32,3.64'f32),(0.53'f32,4.29'f32),
      (0.31'f32,5.16'f32),(0.14'f32,6.2'f32),(0'f32,7.03'f32)],12)
  assembly art,where:
    part "hall",box,brick,fit(0,0,0,45,22,18.6)
    part "roof",roof,roofTile,moveBy(-23,11,0)*yaw(radians(Turn/4))
    part "cornice",box,lintel,fit(0,10.76,0,45.76,0.59,19.63)
    part "ridge",box,copper,fit(0,17.22,0,46.15,0.52,0.67)
    repeatAlong "dormer",7,i,moveBy(i.float32*6.35-19,13.27,6.31):
      part "wall",box,slate,stretch(2.41,2.28,3.1)
      part "cap",box,copper,fit(0,1.1,0,2.71,0.27,3.43)
      part "frame",box,ashlar,fit(0,0,1.57,1.93,1.58,0.19)
      part "pane",box,glass,fit(0,0,1.72,1.66,1.32,0.18)
      part "post",box,dark,fit(0,0,1.82,0.096,1.36,0.12)
    repeatAlong "side",5,j,moveBy(22.61,0,j.float32*3.35-6.7):
      part "column",box,brick,fit(1.21,0,1.64,0.79,22,0.51)
      repeatAlong "bay",4,i,moveBy(0,7.99-4.71*i.float32,0):
        part "window",box,glass,stretch(0.31,3.51,1.79)
        part "sill",box,lintel,fit(0,-1.76,0,0.58,0.29,2.14)
        part "mullion",box,dark,fit(0.24,0,0,0.16,3.46,0.12)
    repeatAlong "floor",4,j,moveBy(0,8.02-j.float32*4.71,9.32):
      part "belt",box,ashlar,fit(0,-1.97,0,45.5,0.31,0.41)
      repeatAlong "bay",15,i,moveBy(2.96*(i.float32-7),0,0):
        part "pane",box,glass,stretch(1.61,3.47,0.19)
        part "sill",box,lintel,fit(0,-1.73,0.11,2.13,0.21,0.32)
        part "head",box,ashlar,fit(0,1.75,0.11,2.02,0.32,0.28)
        part "mullion",box,dark,fit(0,0,0.14,0.092,3.5,0.1)
        part "transom",box,dark,fit(0,0.46,0.14,1.63,0.093,0.1)
    repeatAlong "flue",5,i,moveBy(i.float32*9.41-19,16,-2):
      part "shaft",box,brick,stretch(1.46,5.12,1.94)
      part "cap",box,ashlar,fit(0,2.48,0,1.82,0.47,2.27)
    group "tower",moveBy(5,0,9.4):
      part "belfry",box,brick,fit(0,6,0,7.8,33,7.8)
      part "ledge",box,lintel,fit(0,16.61,0,8.36,0.44,8.31)
      part "crown",box,ashlar,fit(0,22.81,0,8.42,0.74,8.42)
      part "cupola",cap,copper,moveBy(0,23,0)
      group "dial",moveBy(0,12.4,3.98):
        part "clock",ball(1,40,12),lintel,stretch(2.43,2.43,0.18)
        part "rim",torus(2.41,0.13,48,6),copper,pitch(radians(Turn/4))
        repeatAlong "hour",12,j,roll(radians(j.float32*Turn/12)):
          part "mark",box,dark,fit(0,1.89,0.22,0.123,0.44,0.11)
        part "short",box,dark,roll(radians(2.1))*fit(0,0.61,0.24,0.19,1.33,0.14)
        part "long",box,dark,roll(radians(-0.87))*fit(0,0.91,0.32,0.123,2.03,0.13)
        part "cog",ball(0.23,12,6),copper,moveBy(0,0,0.43)
      repeatAlong "edge",2,k,moveBy(k.float32*6.98-3.49,6.22,4):
        part "buttress",box,brick,stretch(0.78,20.09,0.78)
        part "coping",box,ashlar,fit(0,3.37,0,0.94,0.46,0.86)
      repeatAlong "wall",4,i,yaw(radians(i.float32*Turn/4)):
        repeatAlong "slit",3,k,moveBy((k.float32-1)*1.88,19.46,3.96):
          part "shade",box,dark,stretch(1.23,3.98,0.22)
          repeatAlong "louvre",6,l,moveBy(0,1.52-0.598*l.float32,0.19):
            part "board",box,slate,stretch(1.31,0.14,0.31)

func leaves(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.position.rawVec3
  let a = noise3(q*1.7)
  let b = noise3(q*6.4)
  let detail = noise3(q*17.2)
  let light = max(0'f32,p.normal.rawVec3[1]+b*0.68-0.41)
  let dye = s.dye*(0.13+0.67*a*a+0.72*b+0.64*detail)
  s.normal = Normal[World](p.normal.rawVec3+vec3(a-0.5,b-0.5,detail-0.5)*1.66)
  s.dye = dye
  s.emission = dye*(0.09+0.76*light*light)

proc grove(art:var Sculpture) =
  let clump = deform(ball(1,12,9),proc(v:Point[Local],u,w:float32):Point[Local] =
    Point[Local](v.rawVec3*(0.74+noise3(v.rawVec3*7.8)*0.31)))
  let pigments = [vec3(0.144,0.141,0.022),vec3(0.21,0.096,0.021),vec3(0.148,0.025,0.014),
    vec3(0.055,0.066,0.011),vec3(0.193,0.132,0.033),vec3(0.054,0.067,0.016)]
  for i in scatter(253,973):
    let x = i.draw(1,-123,123)
    let z = i.draw(2,-119,48)
    let h = -24+0.093*z+4.6*sin(x*0.17+z*0.076)+i.draw(3,-3.7,4.2)
    let dye = pigments[int(i.draw(4)*5.99)]*i.draw(5,0.43,1.26)
    let site = root().child("copse" & $i.index,moveBy(x,h,z))
    for k in scatter(7,i.index.uint32+331):
      let r = k.draw(5,1.81,4.29)
      let finish = enamel(dye*k.draw(6,0.74,1.29),0,0.93).coated(shader=leaves)
      assembly art,site:
        part "mass" & $k.index,clump,finish,fit(k.draw(2,-4,4),k.draw(3,-3,3),k.draw(4,-4,4),r,r*1.29,r)
      if z > -68 and abs(x)<73:
        assembly art,site:
          part "spray" & $k.index,sprays[k.index mod 3],finish,fit(k.draw(2,-4,4),k.draw(3,-3,3),k.draw(4,-4,4),r,r*1.29,r)
  assembly art,root():
    part "ridge",box,ashlar,fit(0,-39,-42,259,11,219)
    part "terrace",box,brick,fit(-19,-29,-47,236,14,11)

proc ridgeShot*(t:Tick):Exposure =
  let arc = ease(-1.1,7.2,secs(t))
  let eye = worldPoint(4.3-7.1*arc,3.8+0.47*arc,79-5.7*arc)
  result = composeShot(t,eye,worldPoint(eye.x+0.024-0.059*arc,eye.y-0.073,eye.z-1),far=metres(4900))
  result.photograph(lens(30,15,5.6),metres(87))
  template sky:untyped = result.light
  sky.environment = daylight
  sky.keyDir = unit(vec3(-0.52,0.31,-0.81))
  sky.key = vec3(4.58,2.68,1.16)
  sky.fill = vec3(0.32,0.42,0.58)
  sky.rimDir = unit(vec3(0.19,0.59,0.72))
  sky.rim = vec3(0.309,0.27,0.21)
  sky.extinction = vec3(0.00047,0.00054,0.00058)
  sky.keySpread = 0.031
  sky.roughnessAttenuation = true
  sky.vignette = 0.56
  sky.bloom = 0.116
  sky.exposure = 0.68
  result.art.districts(quiet)
  result.art.commute(approach(t))
  result.art.college(root().child("college",moveBy(-48,-14,-38)*yaw(radians(-0.29))))
  result.art.grove()
  result.art.crown("beech",vec3(14.3,-1.5,53),3.18,142,t,32)
  result.art.crown("maple",vec3(-13.2,-2.1,57),2.63,43,t,34)
