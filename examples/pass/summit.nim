## First light above a mountain pass.
import std/[math,json]
import sculpt/[cinema,alpine,flight,foley]
when isMainModule:
  import std/[os,strutils,monotimes,times]
  import sculpt/denoise

func peaks(x,d:float32):float32 =
  let p = vec3(x,0,d)
  let fold = fbm3(p*0.0012,5,410)
  let r = d+fold*216
  let xx = x+103*fbm3(p*0.0016,4,33)
  func peak(x,d,w,h,k:float32):float32 =
    h-sqrt(x*x+w*d*d)*k
  let far = max(max(peak(xx+1900,r-6780,1.4,1120,0.71),peak(xx+270,r-5450,0.78,1290,0.99)),
      max(peak(xx-837,r-6220,0.95,1000,0.88),peak(xx-2150,r-5750,1.14,760,0.87)))
  let shoulder = max(peak(xx-1320,r-2840,0.62,123,0.62),peak(xx+1210,r-3320,0.79,40,0.78))
  let spur = max(peak(xx+530,r-1110,0.86,-153,0.98),peak(xx-840,r-1520,1.1,-162,0.9))
  let uplift = max(spur,max(far,shoulder))
  let cracks = ridged3(vec3(xx*0.0022,fold,d*0.0019),7,54,2.07,0.56)
  let rough = fbm3(p*0.0082,5,623,2.1,0.52)
  uplift + 171*fold+(cracks-0.60)*304 + rough*54 + 11*fbm3(p*0.043,3,420)

const light = AlpineLight(sun: unit(vec3(-0.95,0.42,0.448)),
  irradiance:vec3(7.9,5.4,3.65),sky:vec3(0.58,0.92,1.48),
  haze:vec3(0.33,0.51,0.73),snowline:106,extinction:0.000056)
var relief:Massif
let land = addr relief
var fog, highCloud:LightGrid
let vapour = addr fog
let cirrus = addr highCloud

func moisture(p:Point[World],t:Tick):float32 =
  let q = p.rawVec3
  let u = vec3(q[0]*0.0024,q[1]*0.0064,q[2]*0.0026)
  let n = fbm3(u,6,301,2.07,0.61)
  let top = 64+510*valueNoise3(vec3(q[0]*0.0014,0,q[2]*0.0014),31)
  let layer = abs(q[1]-top)/215
  smoothstep(0.081,0.48,n-0.39*layer*layer+0.076*valueNoise3(q*0.008,814))*
    smoothstep(-205,-95,q[1])*smoothstep(445,285,q[1])

func billows(p:Point[World],t:Tick):float32 =
  let q = p.rawVec3
  let u = vec3(q[0]*0.0011,q[1]*0.00145,q[2]*0.0014)
  let warp = fbm3(u*1.4,4,173)
  let n = fbm3(u+vec3(warp*0.48,warp*0.45,0),6,382,2.13,0.61)
  smoothstep(0.185,0.55,n+warp*0.25)*smoothstep(580,1370,q[1])*smoothstep(3400,2480,q[1])

proc weather() =
  fog = mist(worldPoint(-2300,-210,-4240),worldPoint(2300,450,-1900),
    0.0023,vec3(0.63,0.77,0.97),[392,80,100],metres(83),modulation=moisture).bake(nil,Tick(0))
  fog.lightFromSun(Direction[World](light.sun),vec3(1.34,1.12,0.91))
  highCloud = mist(worldPoint(-5600,570,-10800),worldPoint(5600,3450,-6980),
    0.0029,vec3(0.8,0.91,1.17),[412,116,72],metres(124),modulation=billows).bake(nil,Tick(0))
  highCloud.lightFromSun(Direction[World](light.sun),vec3(2.52,2.12,1.74))

proc horizon(eye:Point[World],ray:Direction[World],t:Tick):Vec3 {.gcsafe,raises:[].} =
  let dir = ray.rawVec3
  let h = land.probe(eye.rawVec3,dir)
  let s = int64(t).float32/48000
  if h.piece>=0:
    result = land.slopeLight(h,light)
  else:
    result = lerp(vec3(1.16,1.09,1.07),vec3(0.108,0.341,0.675),smoothstep(-0.14,0.308,dir[1]))
    let c = cirrus[].integrate(eye.rawVec3-vec3(12,0,1)*s,dir,0,18000)
    result = result*c.transmission+c.radiance
  let a = vapour[].integrate(eye.rawVec3-vec3(8,0,-1.5)*s,dir,0,if h.piece>=0: h.dist else: 18000'f32)
  result = result*a.transmission+a.radiance

func beat(s:float32):Stroke =
  let first = ease(0.55,1.02,s)*ease(2.25,1.86,s)
  let last = ease(3.95,4.39,s)*ease(5.46,5.09,s)
  Stroke(phase:Turn*(s*1.82+0.08),effort:0.81*first+0.69*last,trim:0.137+0.048*sin(4*s))

func observer(s:float32):Point[World] = worldPoint(-62+7*s,35+s,-13*s)
func target(s:float32):Point[World] = worldPoint(-387,255,-5210)
func bird(s:float32):Point[World] =
  let b = beat(s)
  observer(s)+worldDirection(-3.12+s*0.80+0.36*sin(1.56*s),
    -0.053+0.24*sin(1.72*s)-0.063*b.effort*sin(b.phase-0.25),
    -9.0+4.25*sin(PI.float32*s/6))

func pose(s:float32):Pose =
  let p = bird(s)
  let v = (bird(s+0.03)-bird(s-0.03)).rawVec3
  let bank = arctan2(0.88*sin(1.56*s),9.81)
  moveBy(p.x,p.y,p.z)*yaw(radians(-arctan2(v[0],-v[2])))*
    pitch(radians(0.094+0.048*cos(s*1.72)))*roll(radians(bank))

func tip(s:float32, side:int):Point[World] =
  Point[World](apply(pose(s),Point[Local](beat(s).wingtip(side))).rawVec3)

proc sound():JsonNode =
  var stage = soundStage(Tick(288000))
  for i in countup(0,287999,200):
    let s = i.float32/48000
    let mic = listener(observer(s),target(s))
    stage.control("air",Tick(i),1+0.22*sin(3*s)+0.06*sin(16*s),mic,observer(s))
    for side in [-1,1]:
      let a = beat(s-1'f32/480).wingtip(side)
      let b = beat(s+1'f32/480).wingtip(side)
      let speed = length(b-a)*240
      # Primary air displacement on the downstroke, lighter return on recovery.
      let drive = speed*(if b[1]<a[1]:1'f32 else:0.47'f32)
      stage.control("wing" & $side,Tick(i),drive,mic,tip(s,side))
  stage.cueSheet()

proc camera(t:Tick):Exposure =
  let s = int64(t).float32/48000
  result = composeShot(t,observer(s),target(s),degrees(28))
  result.photograph(lens(36,18,4.2),metres(dot((bird(s)-observer(s)).rawVec3,unit((target(s)-observer(s)).rawVec3))))

proc landmarks(t:Tick):tuple[camera:Camera,marks:seq[Point[World]]] =
  let s = int64(t).float32/48000
  (camera(t).art.camera,@[tip(s,-1),bird(s),tip(s,1)])

proc preparePass*(scale=1440,clouds=true) =
  ## Prepare once before rendering. All shutter samples share this landscape.
  if scale notin 32..1488: raise newException(ValueError,"Grid width must be between 32 and 1488")
  relief = carveRange(-4000,420,8000'f32/scale.float32,scale,scale*9 div 10,peaks,3,0.042)
  if clouds: weather()
  else:
    fog = default(LightGrid)
    highCloud = default(LightGrid)

proc mountainLight*(studio:var Studio) =
  studio.illuminate(sunlight(Direction[World](light.sun),light.irradiance,degrees(1.2)),horizon,1)

proc shot(t:Tick):Exposure =
  let s = int64(t).float32/48000
  result = camera(t)
  result.art.addRaptor(root().child("raptor",pose(s)),beat(s),0.5+0.24*cos(2*s))
  result.light.mountainLight()
  result.light.film = fmAgXPunchy
  result.light.exposure = 1.12
  result.light.bloom = 0.035
  result.light.vignette = 0.29

when isMainModule:
  let args = commandLineParams()
  if args.len<5: quit "summit directory gridWidth pixels sppPerSlice frame... [--clear] [--linear]"
  let start = getMonoTime()
  let scale = parseInt(args[1])
  preparePass(scale,"--clear" notin args)
  echo "build ",(getMonoTime()-start).inMilliseconds," ms"
  let cfg = take(parseInt(args[2]),parseInt(args[3]),10,2,shutter=degrees(138))
  createDir(args[0])
  writeFile(args[0]/"events.json",$sound())
  var linearPath = ""
  let clean:LinearFinish = proc(img:var Image,g:Guides) =
    img.denoise(g)
  for arg in args[4..^1]:
    if arg.startsWith("--"): continue
    let f = arg.parseInt
    if f notin 0..143: quit "Expected a frame in 0..143"
    let then = getMonoTime()
    let plan = cfg.adaptShutter(f,landmarks,2.1,8)
    if "--linear" in args: linearPath=args[0]/(align($f,4,'0') & ".lin")
    let frame = expose(shot,f,plan,finish=clean,linearPath=linearPath)
    frame.writeFrame(args[0]/align($f,4,'0'))
    echo f," ",(getMonoTime()-then).inMilliseconds," ms ",plan.slices," slices"
