## An open-air watch on a small island. All distances in metres.
import std/math
import sculpt/[production,cinema,effects]

func reply*(s:float32):float32 =
  ease(17.04,17.43,s)*ease(18.36,17.94,s)+ease(18.56,18.95,s)

func seascape(x,y,s:float32):Vec3 {.raises:[].} =
  let bearing=x-0.46
  let glow=1/(1+4*bearing*bearing)
  let flame=reply(s)
  let dx=bearing
  let dy=y-0.081
  let r=dx*dx+dy*dy
  let lamp=vec3(1,0.43,0.10)*flame*(0.00025/(r+0.000014)+0.00035/(r+0.001))
  if y<0:
    let u=ln(0.024-y)
    let wave=noise3(vec3(41*x,94*u-1.45*s,0.33*s))
    let ripple=2.4*(wave-0.5)+1.6*(noise3(vec3(120*x,261*u+3*wave-2.1*s,0.47*s))-0.5)
    let reflection=(0.45+0.25*ripple)/(1+280*bearing*bearing)
    return vec3(0.018,0.052,0.086)*(1.1+0.29*ripple+0.8*ease(-0.16,0,y))+
      vec3(0.98,0.39,0.12)*reflection*(0.37+flame*ease(-0.15,0,y))
  let land=0.011+0.014*sin(22*x)+0.004*sin(61*x)+0.001*sin(411*x)+0.022/(1+300*dx*dx)
  if y<land or (abs(dx)<0.006-0.036*y and y<0.078) or
    (abs(dx)<0.006 and abs(dy)<0.002) or (abs(dx)<0.006-(dy-0.004)*0.9 and dy in 0.004..0.011):
    return vec3(0.017,0.032,0.052)+lamp
  if y<0.035+0.019*sin(13*x+2)+0.013*sin(33*x)+0.003*sin(89*x)+0.0014*sin(233*x):
    return vec3(0.090,0.123,0.167)+lamp
  let stripe=noise3(vec3(4*x+0.027*s,23*y,1.3))+0.52*noise3(vec3(16*x+0.076*s,77*y,0.2))
  let cloud=ease(0.81,1.32,stripe+0.22*noise3(vec3(49*x+0.15*s,200*y,1.0)))
  let sky=vec3(0.027,0.093,0.21)+vec3(0.99,0.29,0.071)*((0.88+1.8*glow)*exp(-12*y))+
    vec3(0.085,0.12,0.16)*exp(-3*y)
  sky*(1-0.53*cloud)+lamp

func dusk*(p:Point[World],ray:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let s=int64(t).float32/48000
  let d=ray.rawVec3
  let x=arctan2(d[0],d[2])
  let y=d[1]+0.04
  result=seascape(x,y,s)
  # Use the same cloud and wave samples on either side of the azimuth wrap.
  if x>2.72:
    result=result+(seascape(x-2*PI.float32,y,s)-result)*ease(2.72,PI.float32,x)

proc terraceSet*(art:var Sculpture,dock,sun:Vec3,light:float32) =
  let deck=root().child("terrace",identity[Local,Local]())
  let metal=enamel(vec3(0.39,0.16,0.049),0.73,0.29)
  let iron=enamel(vec3(0.034,0.071,0.079),0.50,0.37)
  let stone=enamel(vec3(0.115,0.137,0.146),0.04,0.82)
  let post=deck.child("socket",moveBy(dock[0],dock[1],dock[2]))
  art.put(post,"stem",revolve(@[(0'f32,-dock[1]),(0.132'f32,-dock[1]),(0.13'f32,0.05'f32-dock[1]),
    (0.065'f32,0.072'f32-dock[1]),(0.039'f32,0.14'f32-dock[1]),(0.016'f32,-0.127'f32),
    (0.024'f32,-0.107'f32),(0.018'f32,-0.079'f32),(0.012'f32,-0.058'f32),(0'f32,-0.056'f32)],48),iron)
  art.put(post,"cup",revolve(@[(0'f32,-0.082'f32),(0.019'f32,-0.081'f32),(0.014'f32,-0.052'f32),
    (0.022'f32,-0.032'f32),(0.017'f32,-0.032'f32),(0'f32,-0.039'f32)],48),metal)
  for i in 0..2:
    art.put(post,"band" & $i,torus(0.022,0.002,40,8),metal,moveBy(0,-0.099-i.float32*0.009,0))
  art.put(deck,"glass",ball(0.036,48,24),enamel(vec3(0.83,0.26,0.041),0.21,0.19,
    glow=vec3(1,0.41,0.073)*(0.25+light*8),coat=0.78),moveBy(sun[0],sun[1],sun[2]))
  art.put(deck,"floor",blockMesh(vec3(5,0.15,4.6)),stone,moveBy(0,-0.075,0))
  for i in [-1,1]:
    let z=i.float32*2.18
    art.put(deck,"sill" & $i,blockMesh(vec3(5,0.25,0.24)),stone,moveBy(0,0.125,z))
    for j in 0..1:
      art.put(deck,"rail" & $i & $j,blockMesh(vec3(5,0.033,0.047)),iron,moveBy(0,0.51+0.35*j.float32,z))
    for j in -3..3:
      let x=j.float32*0.826
      let rod=deck.child("post" & $i & $j,moveBy(x,0,z))
      art.put(rod,"upright",blockMesh(vec3(0.050,0.72,0.050)),iron,moveBy(0,0.55,0))
      art.put(rod,"finial",ball(0.044,16,8),metal,moveBy(0,0.92,0))
    art.put(deck,"return" & $i,blockMesh(vec3(0.24,0.25,4.60)),stone,moveBy(2.38*i.float32,0.125,0))
    for j in 0..1:
      art.put(deck,"side" & $i & $j,blockMesh(vec3(0.047,0.033,4.36)),iron,moveBy(2.478*i.float32,0.51+0.35*j.float32,0))
    for j in -2..2:
      let rod=deck.child("sidepost" & $i & $j,moveBy(2.478*i.float32,0,0.727*j.float32))
      art.put(rod,"upright",blockMesh(vec3(0.050,0.72,0.050)),iron,moveBy(0,0.55,0))
      art.put(rod,"finial",ball(0.044,16,8),metal,moveBy(0,0.92,0))
