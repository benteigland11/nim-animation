## Included inside city(). A block shares one batch per material, including
## trees, vehicle trim and storefronts. Build detailed curb props only on the
## running route. The central intersection stays open for the camera orbit.
let globe=ball(1,8,5)
let spray=patch(2,1,proc(u,v:float32):Point[Local]=localPoint(u-0.5,0.29*sin(u*3.142)-0.25*v,0.5-v))
let trunk=revolve(@[(0.56'f32,-0.5'f32),(0.38'f32,0.5'f32)],7)
let unitBox=blockMesh()

proc elm(x,z:float32,seed:int) =
  let r=variation(4837,seed)
  let h=r.draw(0,3.45,4.53)
  box(iron,x,0.29,z,1.33,0.24,1.86)
  box(soil,x,0.416,z,1.23,0.022,1.76)
  mountShape(soil,trunk,moveBy(x,h/2+0.38,z),0.245,h,0.245)
  # Broken crowns with overlapping sprays allow small patches of sky through.
  for i in 0..8:
    let branch=variation(6113,seed*12+i)
    let a=2.4*i.float32+r.draw(2,0,6.28)
    let high=i.float32/8
    let wide=(1.33-high*0.87)*branch.draw(3,0.68,1.18)
    let y=h-1.57+high*1.64
    let rise=branch.draw(5,1,1.62)
    let arm=moveBy(x,y,z)*yaw(radians(a))*roll(radians(-arctan2(wide,rise)))
    let span=hypot(wide,rise)
    mountShape(soil,trunk,arm*moveBy(0,span/2,0),0.097,span,0.097)
    let endPt=moveBy(x+wide*cos(a),y+rise,z-wide*sin(a))
    let tone=if high<0.3:leafDark elif high<0.8:leaf else:tip
    mountShape(tone,globe,endPt,0.77,0.83,0.77)
    for j in 0..39:
      let p=variation(33457,seed*470+i*40+j)
      let da=p.draw(0,0,6.28)
      let dy=p.draw(1,-0.99,0.99)
      let dr=sqrt(1-dy*dy)*p.draw(2,0.63,1.03)
      let site=endPt*moveBy(dr*cos(da),dy,dr*sin(da))*yaw(radians(da))*roll(radians(p.draw(3,-1,1)))
      mountShape(if j mod 4==0:leaf else:tone,spray,site,0.37,0.25,0.36)

proc sedan(x,z,heading:float32,paint:Stock) =
  # Nobody parks on the part of the road that is about to break.
  if x>cut[0][0] and x<cut[1][0] and z>cut[0][1] and z<cut[1][1]:return
  sedanParts(moveBy(x,0,z)*yaw(radians(heading)),paint==cab,unitBox,proc(trim:SedanTrim,shape:Mesh,at:Pose,w,h,d:float32) =
    let stock=case trim
      of SedanTrim.body:paint
      of SedanTrim.glass:window
      of SedanTrim.black:black
      of SedanTrim.iron:iron
      of SedanTrim.white:snow
      of SedanTrim.tail:stop
      of SedanTrim.rubber:rubber
      of SedanTrim.rim:rim
      of SedanTrim.ivory:ivory
    mountShape(stock,shape,at,w,h,d))

proc canopy(x,z,angle:float32,colour:Stock) =
  let axis=moveBy(x,3.38,z)*yaw(radians(angle))
  for i in -6..6:
    let cloth=if i mod 3==0:ivory else:colour
    let post=axis*moveBy(0.387*i.float32,0,0)
    mountShape(cloth,unitBox,post*moveBy(0,-0.42,0.81)*pitch(radians(0.49)),0.39,0.064,1.86)
    mountShape(cloth,unitBox,post*moveBy(0,-0.96,1.62),0.39,0.29,0.066)

proc kiosk(x,z:float32,skin:Stock) =
  box(iron,x,0.37,z,1.12,0.4,2.46)
  box(skin,x,1.61,z,1.04,2.21,2.37)
  box(black,x,2.76,z,1.31,0.18,2.68)
  box(iron,x,2.91,z,1.21,0.14,2.57)
  for side in [-1'f32,1]:
    box(window,x+side*0.531,1.94,z,0.049,1.07,2.05)
    box(ivory,x+side*0.584,1.37,z,0.16,0.1,2.15)
    box(black,x,1.6,z+side*1.2,0.934,1.87,0.05)
    box(art,x,1.6,z+side*1.23,0.81,1.72,0.032)
    for j in 0..3:box(snow,x,2.28-j.float32*0.106,z+side*1.25,0.66-0.09*j.float32,0.051,0.016)

# A limestone arcade on either side of the cross street, viewed over the
# shoulder during the vault. Recessed shop bays, pilasters and a blade sign.
proc corner(side:float32,parked=true) =
  let z=side*28
  box(stone,-31,12,z,27,24,24)
  box(marine,-17.46,12,z,0.35,23.9,23.91)
  box(iron,-30,24.1,z,27.76,0.55,24.61)
  for j in -6..6:
    let u=z+j.float32*1.96
    box(ivory,-17.12,14.96,u,0.52,17.97,0.34)
    if j mod 3==0:box(stone,-16.8,3.07,u,1.13,6.14,0.75)
    if j<6:
      box(window,-16.97,2.85,u+0.98,0.08,5.52,1.76)
      box(lit,-16.87,4.56,u+0.98,0.16,0.18,1.71)
      for floor in 0..4:
        let y=7.66+3.53*floor.float32
        if (j*31+floor*7) mod 5==0:box(lit,-17.254,y+0.83,u+0.98,0.036,0.086,1.4)
        box(brass,-17.2,y,u+0.98,0.18,2.72,0.052)
  for j in 0..5:
    let y=6.03+3.53*j.float32
    box(ivory,-17, y,z,1.53,0.71,24.35)
    box(brass,-16.16,y+0.29,z,0.17,0.09,24.51)
    box(marine,-30,y+1.62,side*15.86,26.94,2.63,0.2)
    for bay in -5..5:
      box(ivory,-30+bay.float32*2.39,y+1.62,side*15.68,0.27,2.92,0.52)
  for j in -1..1:canopy(-16.78,z+5.88*j.float32,1.570796,if side<0:green else:sign)
  box(cement,-29,0.086,z,35.54,0.172,29)
  box(black,-14.8,3.32,z-side*9,4.01,0.56,5.21)
  box(lit,-12.78,3.31,z-side*9,0.075,0.31,5.17)
  for dz in [-2.4'f32,2.4]:
    box(brass,-13.05,1.64,z-side*9+dz,0.119,3.01,0.119)
  if side>0:
    let u=z-side*10.11
    box(iron,-15.82,9.27,u,2.74,10.11,0.37)
    box(sign,-15.82,9.27,u-0.211,2.39,9.87,0.09)
    for edge in [-1'f32,1]:box(lit,-15.82+edge*1.17,9.27,u-0.273,0.045,9.91,0.04)
    # HOTEL, baked into the projecting fixture. The lens looks towards +Z.
    const letters=[[17,17,17,31,17,17,17],[14,17,17,17,17,17,14],
      [31,4,4,4,4,4,4],[31,16,16,30,16,16,31],[16,16,16,16,16,16,31]]
    for g,rows in letters:
      for row,bits in rows:
        for column in 0..4:
          if (bits and (16 shr column))!=0:
            box(bulb,-15.82+(2-column).float32*0.238,13.67-g.float32*1.89-row.float32*0.206,u-0.294,0.24,0.21,0.088)
  elm(-12.22,z+side*6.2,if side>0:601 else:613)
  if parked:
    sedan(-9.36,z+side*0.28,0,if side>0:cab else:pearl)
    sedan(-9.39,z+side*7,0,if side>0:navy else:cab)
  for j in 0..2:
    let x= -24.3-j.float32*7.5
    if parked:sedan(x,side*10.71,side*1.570796,[pearl,navy,cab][j])
    elm(x,side*14.47,809+int(side)*4+j)

# Move the eye along the lane without placing paint under the hand plant.
proc laneArrow(x,z,facing:float32) =
  box(snow,x,0.006,z,0.208,0.01,2.27)
  for side in [-1'f32,1]:
    let wing=moveBy(x+0.255*side,0.006,z+0.78*facing)*yaw(radians(-side*facing*0.48))
    mountShape(snow,unitBox,wing,0.18,0.01,1.29)
