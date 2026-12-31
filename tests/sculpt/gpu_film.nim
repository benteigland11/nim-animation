## Every way the GPU delivers a film, on a scene small enough for any card: Linux or a Mac.
## Give a folder to keep the frames, and compare two machines with tests/sculpt/gpu_film_same.py.
## Without -d:animWithGl it only checks that the missing GPU is reported.
import std/[math,os,strutils,tempfiles]
import sculpt/[studio,finalrender,gpu_trace]

const wide=320
const high=180

proc ballAt(t:Tick):Vec3 =
  let s=float32(int64(t))/48000
  vec3(-0.5'f32+5*s,0.12,0.1)

let sphere=ball(0.12,40,26)
let panel=patch(1,1,proc(u,v:float32):Point[Local]=localPoint(u-0.5'f32,v-0.5'f32,0))
let slab=blockMesh(vec3(3,0.08,2))
let back=blockMesh(vec3(3,2,0.08))
for m in [sphere,panel,slab,back]:m.keep

proc stage(t:Tick):Exposure =
  result=composeShot(t,worldPoint(0.0,0.42,1.9),worldPoint(0.0,0.2,0.0),degrees(30))
  result.light=meshLights(bounces=2)
  result.light.horizon=vec3(0.10,0.12,0.16)
  result.light.zenith=vec3(0.05,0.07,0.12)
  result.light.bloom=0.05
  let p=ballAt(t)
  assembly result.art,root():
    part "floor",slab,enamel(vec3(0.30,0.22,0.16),metal=0.0,roughness=0.45),moveBy(0,-0.04,0)
    part "wall",back,enamel(vec3(0.20,0.22,0.24),metal=0.0,roughness=0.9),moveBy(0,0.9,-0.8)
    part "lamp",panel,enamel(vec3(0,0,0),metal=0,glow=vec3(12,11,10)),moveBy(-0.7,1.1,0.6)*pitch(degrees(40).toRadians)
    part "still",sphere,enamel(vec3(0.92,0.91,0.89),metal=1.0,roughness=0.08),moveBy(0.35,0.12,-0.1)
    part "moving",sphere,enamel(vec3(0.75,0.12,0.08),metal=0.0,roughness=0.35,coat=1.0,coatRoughness=0.05),moveBy(p[0],p[1],p[2])

proc probe(t:Tick):tuple[camera:Camera,marks:seq[Point[World]]] =
  let p=ballAt(t)
  (stage(t).art.camera,@[worldPoint(p[0],p[1],p[2])])

proc mark(image:var Image,frame:int,open,close:Tick) =
  # A bright bar, so the light drawn on the picture blooms with the rest.
  for y in 8..<12:
    for x in 20..<image.width.int-20:image.rgba[y*image.width.int+x]=[4'f32,3,1,1]

proc bytesOf(path:string):tuple[w,h:int,data:string] =
  let all=readFile(path)
  let head=all[0..all.find("255\n")].splitWhitespace
  (head[1].parseInt,head[2].parseInt,all[all.find("255\n")+4..^1])

proc level(data:string):float =
  for c in data:result+=c.ord.float
  result/=data.len.float

when not defined(animWithGl):
  doAssertRaises(IOError):discard openDiscreteGpu("any")
  echo "PASS no GPU in this build, and it says so"
else:
  let keep=paramCount()>0
  let dir=if keep:paramStr(1) else:createTempDir("sculpt_film_","")
  let device=getEnv("SCULPT_GPU","7900 XTX")
  let base=take(wide,16,8,height=high).finalRender
  let native=base.nativeDelivery(16)
  let movie=edit(stage)
  const frames=3
  movie.renderGpuFinal(dir/"native",0,frames,device,native)
  movie.renderGpuFinal(dir/"again",0,frames,device,native)
  movie.renderGpuFinal(dir/"blur",0,frames,device,native.followMotion(probe,3,8))
  movie.renderGpuFinal(dir/"drawn",0,frames,device,native.followMotion(probe,3,8).withOverlay("bar",mark))
  movie.renderGpuFinal(dir/"cinema",0,frames,device,base)
  movie.renderGpuFinal(dir/"hybrid",0,frames,device,native,hip=true)

  proc frame(kind:string,n:int):string =
    # A finished film is twice the size asked for each way.
    let (w,h,data)=bytesOf(dir/kind/align($n,4,'0') & ".ppm")
    doAssert w==wide*2 and h==high*2 and data.len==w*h*3,kind
    data
  let usual=level(frame("native",2))
  doAssert usual in 20.0..200.0,"exposure " & $usual
  for n in 0..<frames:
    doAssert frame("native",n)==frame("again",n),"The same frame came out differently"
    for kind in ["blur","cinema","hybrid"]:
      let here=level(frame(kind,n))
      doAssert abs(here/level(frame("native",n))-1)<0.03,kind & " is lit differently: " & $here
  # The ball crosses about 50 pixels while the shutter is open, and its edges must show it.
  var moved=0
  let (sharp,soft)=(frame("native",1),frame("blur",1))
  for i in 0..<sharp.len:
    if abs(sharp[i].ord-soft[i].ord)>24:inc moved
  doAssert moved>400,"No motion blur: " & $moved
  let bar=frame("drawn",1)
  let at=3*(10*2*wide+wide)
  doAssert bar[at].ord>soft[at].ord+40,"The overlay is missing"
  if not keep:removeDir(dir)
  echo "PASS native, repeated, motion blur, overlay, double sensor and hybrid delivery"
