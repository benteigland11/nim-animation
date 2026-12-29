## The Answer. An original, one-shot lighting and timing study at 24 fps.
import std/math
import sculpt/[effects, swell]

score story:
  launch = seconds(0.75)
  fadeOut = launch + seconds(1.75)
  listen = fadeOut + seconds(0.40)
  reply = fadeOut + seconds(0.95)
  sweepStart = reply + seconds(0.36)
  found = sweepStart + seconds(1.72)

const
  iron = enamel(vec3(0.027,0.035,0.036),metal=0.65,roughness=0.46)
  paint = enamel(vec3(0.43,0.38,0.28),metal=0.05,roughness=0.56)
  red = enamel(vec3(0.3,0.036,0.012),metal=0.14)
  warm = vec3(1,0.33,0.069)
  fire = vec3(1,0.095,0.012)
  cold = vec3(0.53,0.87,1)
  beacon = worldPoint(15,13.9,-24)
  dark = vec3(0.003,0.004,0.005)

func lamp(c: Vec3): Finish = enamel(dark,metal=0,glow=c)

func weather(t: Tick): float32 = float32(int64(t))/48000
func sky(eye: Point[World], dir: Direction[World], t: Tick): Vec3 {.raises: [].} =
  let d = dir.rawVec3
  let h = max(0'f32,d[1])
  var p = vec3(d[0]*4-weather(t)*0.04'f32, (h+0.14'f32*d[0])*10, 4.37)
  var f = 0'f32
  var a = 0.54'f32
  for j in 0..4:
    f += a*noise3(p)
    p = p*2.08'f32
    a *= 0.51'f32
  let gap = ease(0.35,0.8,f)
  let horizon = exp(-h*6)
  let cloud = vec3(0.015,0.055,0.115)*(0.18'f32+gap*1.6'f32)
  cloud+vec3(0.079,0.108,0.14)*(horizon*(0.3'f32+gap))

func banks(p: Point[World], t: Tick): float32 {.raises: [].} =
  let v = p.rawVec3
  let n = noise3(vec3(v[0]*0.2'f32-weather(t)*0.22'f32,v[1]*0.69'f32,v[2]*0.21'f32))
  (0.26'f32+1.45'f32*n*n)*(0.68'f32+1.4'f32*ease(4,0,v[1]))

func seaState(): Sea =
  result.swell(metres(13),metres(0.245),degrees(29))
  result.swell(metres(8),metres(0.14),degrees(121),radians(1.7))
  result.swell(metres(4.7),metres(0.08),degrees(70))
  for i in scatter(13, 418):
    let l = i.draw(0,0.46,2.75)
    result.swell(metres(l),metres(l*0.0095'f32),degrees(i.draw(1,-35,160)),radians(i.draw(2)*Turn))

const swellSet = seaState()
func trawlerPose(sea: Sea): Pose =
  sea.afloat(-5.2,0,metres(5.4),metres(2.25),degrees(18),metres(0.12))

proc rod(a,b: Vec3, r: float32, sag = 0'f32): Mesh =
  sweep(proc(t: float32): Point[Local] =
    Point[Local](a+(b-a)*t-vec3(0,4*sag*t*(1-t),0)), r, if sag == 0: 2 else: 14, 7)

func ripples(p: ShadingPoint, s: var SurfaceResponse) {.raises: [].} =
  let q = p.position.rawVec3
  let t = weather(p.tick)
  let v = vec3(q[0]*3.7'f32-t*1.8'f32,q[2]*6.2'f32-t*3.6'f32,t*1.12'f32)
  let x = noise3(v)-0.5'f32
  let z = noise3(v*1.71'f32)-0.5'f32
  let n = p.normal.rawVec3
  let near = ease(-24,4,q[2])
  s.normal = Normal[World](n+vec3(x,0,z)*(near*0.19'f32))
  let coast = ease(-9,-18,q[2])*ease(0,10,q[0])
  let wake = ease(5,3,abs(q[0]+5.2'f32))*ease(2.7,0,abs(q[2]+(q[0]+5.2'f32)*0.32'f32))
  let crest = ease(0.2,0.52,q[1])
  let froth = ease(0.09,0.41,x+z*0.47'f32+0.095'f32*crest)*min(1'f32,coast+wake+0.44'f32*crest)
  s.dye = s.dye+vec3(0.37,0.54,0.62)*froth
  s.roughness = 0.31'f32+0.37'f32*froth
  s.metal = 0.14'f32*(1-froth)

func salt(p: ShadingPoint, s: var SurfaceResponse) {.raises: [].} =
  let q = p.local.rawVec3
  let streak = noise3(vec3(q[0]*23,q[1]*2,q[2]*23))
  let f = 0.24'f32+streak*0.71'f32+noise3(q*8)*0.4'f32
  s.dye = s.dye*f
  s.roughness = 0.35'f32+streak*0.39'f32

func cabin(p: ShadingPoint, s: var SurfaceResponse) {.raises: [].} =
  let q = p.local.rawVec3
  let film = noise3(q*8)
  let light = ease(0.53,0,abs(q[1]-0.045'f32))
  let brace = ease(0.016,0.04,abs(q[1]-0.24'f32))
  s.emission = s.emission*((0.29'f32+light)*(0.54'f32+0.62'f32*film)*(0.21'f32+0.79'f32*brace))

proc trawler*(art: var Sculpture, hull: Pose, lit: float32, fitted = false) =
  let base = root().child("trawler",hull)
  let cube = blockMesh()
  template box(name: string, pos, size: Vec3, finish: Finish) =
    art.put(base,name,cube,finish,moveBy(pos[0],pos[1],pos[2])*stretch(size[0],size[1],size[2]))
  let window = lamp(warm*(1.68'f32+lit*2)).coated(shader=cabin)
  proc strake(bottom,top: float32): Mesh =
    patch(96,4,proc(u,v: float32): Point[Local] =
      let a = u*Turn
      let c = cos(a)
      let h = bottom+(top-bottom)*v
      let beam = (1.21'f32-c*0.33'f32)*(0.9'f32+h*0.11'f32)
      localPoint(c*(3.65'f32+0.3'f32*h),h+0.24'f32*c*c+0.15'f32*c,sin(a)*beam),true)
  func fender(i: int): Pose =
    let x = -2.6'f32+float32(i)*1.11'f32
    if not fitted: return moveBy(x,0.72,1.32-0.026*float32(i)*float32(i-1))
    let c = x/3.87'f32
    let z = (1.21'f32-0.33'f32*c)*sqrt(1-c*c)
    moveBy(x,0.78+0.24*c*c+0.15*c,z+0.078)*yaw(radians(c*0.4+0.07))
  if fitted:
    let wood = enamel(vec3(0.28,0.13,0.052),metal=0.04,roughness=0.69).coated(shader=salt)
    let crate = blockMesh(vec3(0.67,0.48,0.61),metres(0.024))
    let hoop = torus(0.28,0.037,26,6)
    assembly art,base:
      repeatAlong "bins",3,j,moveBy(-1.48-0.65*float32(j mod 2),1.22,0.33-0.73*float32(j div 2)):
        part "bin",crate,wood
        part "strap",cube,iron,stretch(0.081,0.50,0.62)
      repeatAlong "rope",7,j,moveBy(-1.45,1.52+0.051*float32(j),0.35):
        part "coil",hoop,paint,stretch(1,1,0.8)
      repeatAlong "cleat",4,j,moveBy(-3.04+float32(j)*0.59,1.18,0.89):
        part "bar",cube,iron,stretch(0.037,0.54,0.037)
      part "aftRail", rod(vec3(-3.04,1.45,0.89),vec3(-1.27,1.45,0.89),0.027),iron
      part "vent",rod(vec3(-1.28,2.95,-0.32),vec3(-1.28,2.96,-0.32),0.191),iron
      part "dome",ball(0.22,20,10),paint,moveBy(0.57,2.72,0)
      part "foreLocker",crate,wood,moveBy(2.33,1.21,-0.19)
    for i in 0..4:
      let p = fender(i)
      let q = translationPart(p)
      assembly art,base:
        part "farTire" & $i,torus(0.23,0.074,24,8),iron,moveBy(q[0],q[1],-q[2])*pitch(radians(Turn/4))
  assembly art,base:
    part "hull", strake(-1,0.52), red.coated(shader=salt)
    part "sheer", strake(0.52,0.84), iron
    part "trim", strake(0.84,0.90), paint
    part "gunwale", strake(0.90,1.01), iron
    part "deck", ball(1), iron, moveBy(0,0.91,0)*stretch(3.64,0.085,1.12)
    part "wheelhouse", blockMesh(vec3(2.28,1.28,1.72),metres(0.04)), paint, moveBy(0.44,1.58,0)
    part "roof", blockMesh(vec3(2.72,0.12,2.03),metres(0.025)), red, moveBy(0.45,2.29,0)
    repeatAlong "port", 4, i, moveBy(-0.34+float32(i)*0.525,1.89,0.873):
      part "frame", cube, iron, stretch(0.51,0.58,0.045)
      part "glass", cube, window, moveBy(0,0,0.028)*stretch(0.425,0.493,0.02)
    repeatAlong "windscreen", 3, i, moveBy(1.594,1.91,0.51-float32(i)*0.51):
      part "frame", cube, iron, stretch(0.04,0.599,0.497)
      part "glass", cube, window, moveBy(0.022,0,0)*stretch(0.02,0.48,0.423)
    repeatAlong "fender", 5, i, fender(i):
      part "tire", torus(0.23,0.074,24,8), iron, pitch(radians(Turn/4))
      part "line", cube, iron, moveBy(0,0.36,0)*stretch(0.023,0.51,0.023)
    part "stack", revolve(@[(0.25'f32,0'f32),(0.22'f32,1.8'f32),(0.27'f32,1.82'f32),(0.27'f32,1.98'f32)],20), iron, moveBy(-1.1,0.93,-0.32)*roll(radians(0.1))
    part "mast", rod(vec3(-0.24,2.3,0),vec3(-0.58,4.98,0),0.045), paint
    part "stay", rod(vec3(-3.45,1,0),vec3(-0.56,4.8,0),0.018,0.16), iron
    part "forestay", rod(vec3(-0.55,4.36,0),vec3(3.75,1.33,0),0.017,0.27), iron
    part "aerial", rod(vec3(1,2.3,0),vec3(0.83,3.66,0),0.02), iron
    part "winch", rod(vec3(-2.66,0.88,0),vec3(-2.88,2.76,0),0.067), iron
    part "cable", rod(vec3(-2.88,2.76,0),vec3(-0.5,4.05,0),0.018,0.28), iron
    part "telltale", ball(0.066,12,8), lamp(warm*14), moveBy(-0.58,5,0)
    part "nav", ball(0.074,12,8), lamp(fire*9), moveBy(1.48,2.39,0.89)
    part "lifering", torus(0.254,0.068,32,8), red, moveBy(-0.31,1.3,0.94)*pitch(radians(Turn/4))
    part "bowRail", rod(vec3(1.69,1.47,0.9),vec3(3.91,1.81,0),0.025), paint
    repeatAlong "post", 6, i, moveBy(1.69+0.44*float32(i),1.27+0.068*float32(i),0.90-0.18*float32(i)):
      part "stanchion", cube, paint, stretch(0.039,0.49,0.039)
  box("spar",vec3(-0.47,4.06,0),vec3(1.11,0.081,0.075),iron)
  box("radar",vec3(0.54,2.55,0),vec3(0.63,0.33,0.5),paint)

proc headland(art: var Sculpture, power: float32) =
  let base = root().child("station",moveBy(15,0,-24))
  let stone = enamel(vec3(0.054,0.067,0.081),metal=0.17,roughness=0.62).coated(shader=salt)
  let rock = deform(ball(1,26,18),proc(p: Point[Local],u,v: float32): Point[Local] =
    Point[Local](p.rawVec3*(0.84'f32+noise3(p.rawVec3*4)*0.24'f32)))
  for i in scatter(108,716):
    let x = i.draw(1,-10,23)
    let h = 0.62'f32+3.4'f32*ease(-10,0,x)
    let r = i.draw(4,1.3,3.55)
    assembly art,base:
      part "rock" & $i.index,rock,stone, moveBy(x,-0.53,i.draw(2,-5,4))*yaw(radians(i.draw(5)*Turn))*roll(radians(-0.36))*stretch(r,h*i.draw(3,0.49,1.23),r)
  assembly art,base:
    part "footing", revolve(@[(2.4'f32,0'f32),(2'f32,4.5'f32),(0'f32,4.5'f32)],48), stone
    part "tower", revolve(@[(1.64'f32,4'f32),(1.12'f32,12.1'f32),(1.6'f32,12.6'f32)],48), paint.coated(shader=salt)
    part "band", revolve(@[(1.38'f32,8.6'f32),(1.24'f32,10.7'f32)],48), red
    part "gallery", revolve(@[(1.85'f32,12.6'f32),(1.85'f32,12.89'f32),(0'f32,12.89'f32)],48), iron
    part "roof", revolve(@[(0'f32,14.9'f32),(1.37'f32,14.9'f32),(1.37'f32,15.15'f32),(0.08'f32,15.93'f32)],48), iron
    part "spire", rod(vec3(0,15.7,0),vec3(0,16.9,0),0.059), iron
    part "lantern", ball(0.65,20,10),lamp(cold*(0.08'f32+power*22)),moveBy(0,13.9,0)
    part "railing", torus(1.78,0.039,48,6),iron,moveBy(0,13.58,0)
    radial "galleryPosts", 20, i:
      part "bar", rod(vec3(1.78,12.8,0),vec3(1.78,13.6,0),0.035), iron
    radial "glazing",8,i:
      part "support",rod(vec3(1.07,12.85,0),vec3(1.07,14.96,0),0.057),iron
    repeatAlong "slits",3,i,moveBy(-0.4,5.59+float32(i)*2.65,1.49-0.17*float32(i)):
      part "window", blockMesh(vec3(0.25,0.59,0.18)), lamp(warm*1.7)

proc answer*(t: Tick): Exposure =
  let secondsIn = weather(t)
  let sea = swellSet.at(t)
  let sighted = story.found.fade(t,seconds(0.48))
  let on = story.reply.fade(t,seconds(0.19))
  let pan = story.sweepStart.fade(t,story.sweepStart.until(story.found))
  let boat = sea.trawlerPose()
  let eye = worldPoint(-1.8+0.34*secondsIn,2.21+0.11*sin(secondsIn*2),23-0.31*secondsIn)
  result = composeShot(t,eye,worldPoint(0,4.04+0.24*sin(0.7*secondsIn),0),degrees(31),far=metres(120))
  template light: untyped = result.light
  light.environment = sky
  light.fill = vec3(0.035,0.074,0.143)
  light.rim = vec3(0.14,0.28,0.44)
  light.rimDir = unit(vec3(-0.28,0.24,-0.91))
  light.key = vec3(0.063,0.089,0.12)
  light.bloom = 0.13
  light.shadeReflections = true
  light.vignette = 0.52
  light.air = mist(worldPoint(-18,-1,-29),worldPoint(22,19,16),0.024,
    vec3(0.028,0.064,0.099), [158,80,148], metres(0.42), modulation=banks)
  result.art.trawler(boat,sighted)
  result.art.headland(on)
  let ocean = enamel(vec3(0.009,0.027,0.038),metal=0.19,roughness=0.24).coated(shader=ripples)
  assembly result.art,root():
    part "sea",sea.waterMesh(metres(18),metres(-69),metres(11),metres(101),400,320),ocean

  let launchPose = swellSet.at(story.launch.tick).trawlerPose()
  let origin = apply(launchPose,localPoint(-2.04,1.55,0.66)).rawVec3
  proc path(age: Seconds): Point[World] =
    let s = age.toFloat32
    Point[World](origin+vec3(2.46*s,11.15*s-4.905*s*s,0.88*s))
  result.flare("distress",story.launch,story.fadeOut,path,fire,wind=vec3(1.16,0.65,-0.4))
  let deck = apply(boat,localPoint(0.27,1.87,1.25))
  light.air.pointLight(Point[World](deck.rawVec3),warm*(1.3+4*sighted),metres(0.55))
  if on > 0:
    let aim = worldPoint(16-21.2*pan,0.83+1.1*pan,0)
    light.air.spotlight(beacon,aim,cold*((36000+24000*pan)*on),degrees(5.2),0.24,metres(2.25))

when isMainModule: film(answer)

proc lantern(t: Tick): Exposure =
  ## A second camera. Resample the exact same world at the requested time.
  result = answer(t)
  let x = story.reply.age(t).toFloat32
  result.art.camera.eye = worldPoint(4.8+1.48*x,10.6,-12)
  result.art.camera.target = worldPoint(15.7,13.81,-24)
  result.art.camera.vfovRad = degrees(25).toRadians.toFloat32
  result.light.air.regrid(worldPoint(3,7,-28),worldPoint(22,20,-10),[192,132,182],metres(0.105))
  let glass = enamel(vec3(0.035,0.14,0.18),metal=0.65,roughness=0.14,
                     glow=cold*(0.012+story.reply.fade(t,seconds(0.19))*0.8)).coated(opacity=0.36)
  let lens = root().child("optics",moveBy(15,13.9,-24))
  let prism = revolve(@[(0.712'f32,0'f32),(0.756'f32,0.043'f32),(0.712'f32,0.064'f32)],64)
  assembly result.art,lens:
    repeatAlong "steps",22,i,moveBy(0,-0.715+0.065*float32(i),0):
      part "glass",prism,glass
    repeatAlong "rim",2,i,moveBy(0,-0.73+1.46*float32(i),0):
      part "rim",torus(0.75,0.053,64,8),iron
      part "base",revolve(@[(0.47'f32,-0.13'f32),(0.47'f32,0.13'f32)],32),iron
    part "crossbar",torus(1.78,0.021,64,6),iron,moveBy(0,-0.62,0)
    part "fascia",torus(1.84,0.043,64,6),red,moveBy(0,-1.1,0)

proc coverage*(): Edit =
  edit(answer,story.listen.cut(lantern),story.sweepStart.cut(answer))
