## The last bell. Clockwork on a jeweller's bench.
import std/[os,math,json,strutils,tables]
import sculpt/[rigid,cinema,finalrender,interior,foley,surface]
import ./chime
const
  count=200
  cuts=[22,36,78,93,145]
func playTime(t:Tick):Tick = Tick(int64(t)*3 div 5)
func screenTime(t:Tick):Tick = Tick((int64(t)*5+1) div 3)
func angle(f:float32):int =
  for c in cuts:
    if f>=c.float32:inc result

let
  brass=enamel(vec3(0.85,0.48,0.13),0.85,0.23,coat=0.27)
  rim=enamel(vec3(0.78,0.39,0.105),0.82,0.32)
  lacquer=enamel(vec3(0.012,0.113,0.128),0.18,0.24,coat=0.42)
  cherry=enamel(vec3(0.49,0.041,0.015),0.19,0.2,coat=0.65)
  ivory=enamel(vec3(0.87,0.729,0.489),0.07,0.33,coat=0.2)
  onyx=enamel(vec3(0.009,0.021,0.026),0.28,0.36)
  wall=enamel(vec3(0.015,0.053,0.067),0.03,0.77)
  amber=enamel(vec3(0.85,0.42,0.12),0,0.3,glow=vec3(3.4,1.4,0.42))
  wood=darkWalnutTrim()
  plank=oiledWalnutWood()
  cube=blockMesh(bevel=metres(0.017))
  pin=ball(1,16,10)
  marble=ball(0.032,64,40)
  band=torus(0.0316,0.0006,64,8)
  cog=torus(0.067,0.002,88,10)
  dial=torus(0.046,0.0009,80,10)
  disk=revolve(@[(0'f32,-0.008'f32),(0.026,-0.008),(0.054,-0.0065),
    (0.070,-0.008),(0.073,-0.006),(0.073,0.006),(0.070,0.008),(0.0,0.008)],96)
  tile=blockMesh(machine.parts[machine.partIndex("key0")].size,metres(0.00165),3)

proc bar(a:var Sculpture,m:Mount,id:string,mat:Finish,x,y,z,w,h,d:float32)=
  a.put(m,id,cube,mat,moveBy(x,y,z)*stretch(w,h,d))

proc stud(a:var Sculpture,m:Mount,id:string,mat:Finish,x,y,z,size:float32)=
  a.put(m,id,pin,mat,moveBy(x,y,z)*stretch(size,size,size))

proc bench():Sculpture =
  let b=root()
  result.bar(b,"back",wall,0,0,-0.86,8,4,0.1)
  result.bar(b,"worktop",wood,0,-0.36,0,8,0.08,5)
  result.bar(b,"plinth",onyx,0.04,-0.298,0,2.34,0.044,0.37)
  result.bar(b,"base",plank,0.04,-0.263,0,2.31,0.026,0.35)
  result.bar(b,"gold",rim,0.04,-0.284,0.186,2.334,0.003,0.001)
  for i in -14..14:
    let x=i.float32*0.184
    result.bar(b,"panel" & $i,onyx,x,0,-0.785,0.012,2,0.062)
    result.bar(b,"bead" & $i,rim,x,0,-0.751,0.0025,2,0.006)
    if i mod 3 == 0:
      result.bar(b,"glow" & $i,amber,x+0.092,0.35,-0.76,0.009,0.65,0.01)
  for i,x in [-0.966'f32,-0.651,-0.36,-0.095,0.153,0.429,0.739,1.052]:
    let site=b.child("pillar" & $i,moveBy(x,-0.25,0))
    let h=if x < -0.50:0.225+(-0.5-x)*0.1566 elif x<0.2:0.226 elif x<0.62:0.225-(x-0.205)*0.506 else:0.016
    result.bar(site,"support",lacquer,0,h/2,0,0.055,h,0.085)
    for j,y in [0.006'f32,h-0.006]:
      result.bar(site,"collar" & $j,rim,0,y,0,0.067,0.011,0.093)
    if h>0.06:
      result.bar(site,"line",rim,0,h/2,0.043,0.003,h-0.025,0.001)
  block cantilever:
    const s = -1'f32
    let mount=b.child("pillarGong" & $s,moveBy(0.864,0,0.092*s))
    result.bar(mount,"post",lacquer,0,-0.072,0,0.036,0.354,0.026)
    for j,y in [-0.235'f32,0.092]:
      result.bar(mount,"bracket" & $j,brass,0,y,0,0.043,0.014,0.032)
    result.stud(b,"end",brass,0.864,0.115,0.101,0.01)
  result.lightPanel(b,"edge",metres(2.4),metres(0.24),vec3(12,7.2,4),
    moveBy(0,0.98,-0.42)*pitch(radians(1.03)))
  result.lightPanel(b,"top",metres(1.8),metres(0.44),vec3(4.2,5.3,6.3),
    moveBy(-0.3,0.88,0.32)*pitch(radians(1.86)))
  result.lightPanel(b,"left",metres(0.35),metres(0.94),vec3(5,3.7,2.3),
    moveBy(-1.73,0.29,0.20)*yaw(radians(1.6)))

proc dress(a:var Sculpture,m:Mount,b:Part) =
  let w=b.size[0]
  case b.name
  of "gong":
    let hub=m.child("hub",roll(radians(-Turn/4)))
    a.put(hub,"plate",disk,rim)
    a.put(hub,"ring",cog,brass,moveBy(0,-0.007,0))
    a.put(hub,"line",dial,onyx,moveBy(0,-0.007,0))
    a.put(hub,"boss",pin,brass,moveBy(0,-0.006,0)*stretch(0.024,0.007,0.024))
    a.bar(m,"rod",brass,0,0.155,0,0.006,0.175,0.006)
    a.bar(m,"clip",onyx,0,0.074,0,0.012,0.022,0.013)
    a.stud(m,"pin",brass,0,0.074,0.007,0.004)
  of "striker","starter":
    a.put(m,"ball",marble,if b.name=="starter":cherry else:brass)
    for j in [-1'f32,1'f32]:
      a.put(m,"band" & $j,band,if b.name=="starter":brass else:onyx,moveBy(0,j*0.003,0)*roll(radians(0.43)))
  of "deck","start","chute","runout","stop","beam":
    a.put(m,"wood",blockMesh(b.size,metres(0.001)),wood)
    a.bar(m,"bead",brass,0,0,b.size[2]/2,w,0.003,0.001)
    if b.name notin ["beam","stop"]:
      for side in [-1'f32,1'f32]:
        a.bar(m,"line" & $side,rim,0,0.012,side*0.05,w,0.0005,0.002)
      for i in 0..int(w/0.096):
        a.stud(m,"stud" & $i,brass,0.015-w/2+0.096*i.float32,0,0.061,0.0024)
  else:
    let i=parseInt(b.name[3..^1])
    let bright=i mod 3==1
    let mat=if bright:ivory elif i==tileCount-1:cherry else:lacquer
    a.put(m,"tile",tile,mat)
    for j in [-1'f32,1'f32]:
      a.bar(m,"stripe" & $j,brass,0,j*0.039,0.024,0.015,0.002,0.0005)
      let side=m.child("face" & $j,moveBy(j*0.009,0,0)*yaw(radians(j*Turn/4)))
      a.bar(side,"bar",brass,0,0,0,0.043,0.0014,0.0004)
      for k in [-1,1]:
        let num=1+(i+2+k) mod 5
        for dot in 0..<num:
          let x=if dot==4 or num==1:0'f32 elif dot mod 2==0: -0.011'f32 else:0.011'f32
          let y=if dot==4 or num==1:0'f32 elif dot in [0,3]: -0.011'f32 else:0.011'f32
          a.put(side,"pip" & $k & $dot,pin,if bright:onyx else:ivory,
            moveBy(x,y+0.025*k.float32,0)*stretch(0.0036,0.0036,0.00028))

func camera(f:float32,shot:int):tuple[eye,aim:Point[World],mm:float32] =
  case shot
  of 0:
    (worldPoint(-0.54+0.008*f,0.67,2.20-0.008*f),worldPoint(-0.018,-0.056,0),36'f32)
  of 1:
    let x= -0.78+0.016*(f-22)
    (worldPoint(x-0.21,0.158,0.398),worldPoint(x,0.054,0),43'f32)
  of 2:
    let x= -0.327+0.0153*(f-41)
    (worldPoint(x-0.274,0.199,0.382),worldPoint(x,0.042,0),46'f32)
  of 3:
    let x=0.20+0.021*(f-74)
    let y=0.03-0.21*smoothstep(75,96,f)
    (worldPoint(x-0.088,y+0.251,0.596),worldPoint(x,y,0),42'f32)
  of 4:
    let phase=(f-93)/52
    (worldPoint(0.36+phase*0.10,0.064,0.542-phase*0.105),
      worldPoint(0.76+0.105*smoothstep(93,106,f)-0.088*smoothstep(115,145,f),-0.097,0),51'f32)
  else:
    let u=(f-145)/55
    (worldPoint(0.21-u*0.24,0.32,0.847+u*0.234),worldPoint(0.745-u*0.12,-0.071,0),46'f32)

func sky(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].}=
  vec3(0.26,0.31,0.42)*(0.45+0.55*max(0'f32,d.rawVec3[1]))

proc score(r:RigidTake,dest:string)=
  var stage=soundStage(Tick(count*2000))
  var last:Table[(int,int),int64]
  for (t,a,b,h) in r.rigidHits:
    let k=screenTime(t)
    if int64(k)>=count*2000:break
    let pair=(h.first,h.second)
    if int64(k)-last.getOrDefault(pair,-10000'i64)<8000:continue
    last[pair]=int64(k)
    let f=int64(k).float32/2000
    let c=camera(f,angle(f))
    let kind=if "gong" in [a,b]:"gong" elif a.startsWith("key") and b.startsWith("key"):"click" else:"thud"
    stage.impact(kind,k,h.impulse,listener(c.eye,c.aim),Point[World](h.point))
  for k in countup(0,count*2000-1,240):
    let t=playTime(Tick(k))
    let f=k.float32/2000
    let c=camera(f,angle(f))
    for name in ["starter","striker"]:
      let p=r.rigidPose(name,t).translationPart
      let v=length(p-r.rigidPose(name,Tick(int64(t)-200)).translationPart)*240
      stage.control(name,Tick(k),v,listener(c.eye,c.aim),Point[World](p))
  writeFile(dest/"sounds.json",$stage.cueSheet)

proc run() =
  if paramCount()!=3:quit "chime_player TAKE.json proof|film DEST"
  let r=machine.readRigid(paramStr(1))
  let dest=paramStr(3)
  createDir(dest)
  r.score(dest)
  let base=staticSet(a):
    a=bench()
  proc view(index:int):Composition =
    result=proc(t:Tick):Exposure =
      let c=camera(int64(t).float32/2000,index)
      result=composeShot(t,c.eye,c.aim)
      result.photograph(lens(c.mm,24,7),metres(length((c.eye-c.aim).rawVec3)),samplePupilOnce=true)
      result.light.illuminate(sunlight(worldDirection(-0.64,0.81,0.46),vec3(3.02,2.36,1.89),degrees(8)),sky,2)
      result.light.film=fmAgXPunchy
      result.light.exposure=1.26
      result.art.placeSet(base)
      for i,b in machine.parts:
        result.art.dress(root().child(b.name,r.rigidPose(i,playTime(t))),b)
  let device=getEnv("SCULPT_GPU","7900 XTX")
  let preset=take(640,8,12,height=360).finalRender
  case paramStr(2)
  of "proof":
    for f in [0,21,36,77,78,92,93,98,107,112,144,145,199]:
      @[view(angle(f.float32))].renderGpuSurvey(dest / $f,f,device,preset)
  of "film":
    template change(i:static[int],id:string):Cut =
      Beat(tick:Tick(cuts[i-1]*2000),name:id).cut(view(i))
    let movie=edit(view(0),change(1,"release"),change(2,"fall"),change(3,"chute"),
      change(4,"strike"),change(5,"return"))
    movie.renderGpuFinal(dest/"film",0,count,device,preset,pipeline=true,overlap=true)
  else:quit "Expected proof or film"
run()
