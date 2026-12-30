## Cost and noise of more lights on the GPU: a room with N lights of one kind.
## many_lights "7900 XT" panel:1,panel:6,panel:7,bulb:12,point:8 16 2
## Arguments: card, kind:count list, samples, reference rounds of 128 samples.
## Run it on an idle card. `ms` times the trace, `median` is the typical pixel error.
import std/[os,strutils,math,algorithm]
import sculpt/[finalrender,gpu_trace]
import sculpt/craft
let quad = Mesh(vertices: @[localPoint(-0.5,-0.5,0),localPoint(0.5,-0.5,0),localPoint(0.5,0.5,0),localPoint(-0.5,0.5,0)],
  normals: @[localNormal(0,0,1),localNormal(0,0,1),localNormal(0,0,1),localNormal(0,0,1)],
  uv: @[[0'f32,0],[1'f32,0],[1'f32,1],[0'f32,1]],triangles: @[[0'i32,1,2],[0'i32,2,3]])
proc bulb(r:float32,s=12,t=8):Mesh =
  result=Mesh()
  for j in 0..t:
    for i in 0..s:
      let a=float32(i)/s.float32*TAU.float32
      let b=float32(j)/t.float32*PI.float32
      let n=vec3(sin(b)*cos(a),cos(b),sin(b)*sin(a))
      result.vertices.add localPoint(n[0]*r,n[1]*r,n[2]*r)
      result.normals.add localNormal(n[0],n[1],n[2])
      result.uv.add [i.float32/s.float32,j.float32/t.float32]
  for j in 0..<t:
    for i in 0..<s:
      let a=int32(j*(s+1)+i)
      let b=a+int32(s+1)
      if j>0:result.triangles.add [a,a+1,b]
      if j<t-1:result.triangles.add [a+1,b+1,b]

proc build(kind:string,n:int):Exposure =
  result=composeShot(Tick(0),worldPoint(0,1.7,6.5),worldPoint(0,1.1,0))
  result.light=meshLights(3)
  let paint=enamel(vec3(0.6,0.57,0.52))
  template wallAt(name:string,pose:untyped)=result.art.put(root(),name,quad,paint,pose)
  wallAt("floor",moveBy(0,0,0)*pitch(radians(float32(-PI/2)))*stretch(16,16,1))
  wallAt("ceil",moveBy(0,3.2,0)*pitch(radians(float32(PI/2)))*stretch(16,16,1))
  wallAt("back",moveBy(0,1.6,-7)*stretch(16,3.2,1))
  wallAt("left",moveBy(-7,1.6,0)*yaw(radians(float32(PI/2)))*stretch(16,3.2,1))
  wallAt("right",moveBy(7,1.6,0)*yaw(radians(float32(-PI/2)))*stretch(16,3.2,1))
  for i in 0..<14:
    let x=(i mod 7).float32*1.9-5.7
    let z= -5+(i div 7).float32*4
    result.art.put(root(),"ball"&($i),bulb(0.45,48,32),
      enamel(vec3(0.3+0.05*(i mod 7).float32,0.4,0.5),roughness=(if i mod 2==0:0.2 else:0.6)),moveBy(x,0.45,z))
  let side=max(1,ceil(sqrt(n.float32)).int)
  for i in 0..<n:
    let x=((i mod side).float32+0.5)/side.float32*12-6
    let z=((i div side).float32+0.5)/side.float32*11-6
    let power=1'f32/n.float32
    let tint=[vec3(1,0.7,0.4),vec3(0.5,0.7,1),vec3(1,0.95,0.9)][i mod 3]
    case kind
    of "panel":result.art.put(root(),"lamp"&($i),quad,enamel(vec3(0,0,0),glow=tint*(60*power)),
      moveBy(x,3.1,z)*pitch(radians(float32(PI/2)))*stretch(0.6,0.6,1))
    of "bulb":result.art.put(root(),"lamp"&($i),bulb(0.09),enamel(vec3(0,0,0),glow=tint*(260*power)),moveBy(x,2.4,z))
    of "point":result.light.air.pointLight(worldPoint(x,2.4,z),tint*(18*power),metres(0.06))
    else:quit "kind"
let cases=paramStr(2).split(',')
let spp=paramStr(3).parseInt
var pt=openDiscreteGpu(paramStr(1))

proc shot(kind:string,n,spp:int,seed:uint32):tuple[im:Image,ms:float,em:int]=
  let ex=build(kind,n)
  let r=pt.renderGpu(ex.art,1280,720,ex.light,spp=spp,frameSeed=seed,resident=true,matchLightSampling=true)
  (r.image,r.timing.gpuExecMs,0)
for c in cases:
  let q=c.split(':')
  let n=q[1].parseInt
  discard shot(q[0],n,1,1)
  var ms:seq[float]
  var im:Image
  for k in 0..4:
    let r=shot(q[0],n,spp,uint32(k+3))
    ms.add r.ms
    im=r.im
  # Reference: average independent takes so one long dispatch never hogs the card.
  var refc=newSeq[array[3,float64]](im.rgba.len)
  let rounds=if paramCount()>3:paramStr(4).parseInt else:12
  for k in 0..<rounds:
    let r=shot(q[0],n,128,uint32(1000+k))
    for i,p in r.im.rgba:
      for j in 0..2:refc[i][j]+=p[j].float64/rounds.float64
  var err,mean,meanRef=0.0
  for i,p in im.rgba:
    for j in 0..2:
      let a=min(p[j].float64,4.0)
      let b=min(refc[i][j],4.0)
      err+=(a-b)*(a-b)/(b*b+0.01)
      mean+=a
      meanRef+=b
  let cnt=im.rgba.len.float*3
  var each=newSeqOfCap[float32](im.rgba.len)
  for i,p in im.rgba:
    let a=(p[0]+p[1]+p[2]).float64
    let b=refc[i][0]+refc[i][1]+refc[i][2]
    each.add float32(abs(a-b)/(b+0.01))
  each.sort()
  let med=each[each.len div 2]
  let p90=each[each.len*9 div 10]
  let best=ms.min
  echo q[0].alignLeft(6)," n=",align($n,3)," ms=",formatFloat(best,ffDecimal,1).align(7),
    " ns/samp=",formatFloat(best*1e6/(1280*720*spp).float,ffDecimal,2).align(6),
    " relMSE=",formatFloat(err/cnt,ffDecimal,5)," mean/ref=",formatFloat(mean/meanRef,ffDecimal,4),
    " refMean=",formatFloat(meanRef/cnt,ffDecimal,5),
    " median=",formatFloat(med,ffDecimal,4)," p90=",formatFloat(p90,ffDecimal,4),
    " time-to-quality(med)=",formatFloat(best*med*med,ffDecimal,3)
pt.destroy()
