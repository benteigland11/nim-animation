## Dye plants drying on the counter, with the orchard below the terrace.
import std/[math,strutils]
import sculpt/[cinema,bouquet,textile]
from ../../world/basin_world import addOliveBronzeTree
from ./lane import clay
import ./launch, ./descent

let
  table=root().child("plant",moveBy(0.194,0.968,1.53)*yaw(radians(0.086)))
  jug=table.child("pitcher",moveBy(-0.027,0,-0.294))
  tie=jug.child("neck",moveBy(0,0.228,0))

var gold,ivory:Bouquet
proc pick*(set:var Sculpture) =
  gold=bunch(metres(0.331),vec3(0.96,0.54,0.057),331,42,12,17)
  ivory=bunch(metres(0.294),vec3(0.965,0.848,0.58),780,21,9,13)
  let jugMesh=revolve(@[(0'f32,0'f32),(0.074,0),(0.083,0.019),(0.091,0.087),
    (0.094,0.121),(0.079,0.169),(0.049,0.195),(0.046,0.223),(0.054,0.228),
    (0.052,0.243),(0.039,0.243),(0.036,0.205),(0.054,0.115),(0,0.057)],56)
  set.put(jug,"body",jugMesh,enamel(vec3(0.29,0.16,0.08),0,0.5,coat=0.19).coated(shader=clay))
  let rope=enamel(vec3(0.285,0.175,0.052),0,0.78,sheen=0.16)
  for i in 0..4:
    set.put(jug,"twine" & $i,torus(0.049,0.0028,42,7),rope,
      moveBy(0,0.201+i.float32*0.005,0)*pitch(radians(0.067*cos(i.float32))))
  set.put(jug,"bundle",sweep(proc(t:float32):Point[Local]=localPoint(0,0.142+0.09*t,0),
    0.027,3,14),enamel(vec3(0.047,0.048,0.01),0,0.87))
  for i in 0..16:
    let v=variation(1041,i)
    let x= -6.51+1.127*i.float32
    let h=v.draw(0,0.34,0.515)
    let y=0.984+0.32*cos(i.float32*1.13)+v.draw(1,-0.12,0.361)
    let z= -10.1-v.draw(2,0.0,4.28)
    let base=set.pieces.len
    set.addOliveBronzeTree(root().child("grove" & $i,moveBy(x,y-h*7.05,z)),v.index.uint32+13,h,limbs=8)
    for k in base..<set.pieces.len:
      if "/spray" in set.pieces[k].id.string:
        let tint=variation(411,k)
        set.pieces[k].finish.base=lerp(vec3(0.022,0.051,0.028),vec3(0.17,0.151,0.056),tint.draw(0))

proc angles(t:Tick):tuple[x,z:Radians] =
  let now=motionTick(t)
  let air=downdraft(Point[Local](tie.worldPoint(localPoint(0,0.22,0)).rawVec3),now)
  (radians(0.051*air.x+0.029*sin(15.75*now.clock)),radians(0.045*air.z))

proc flowers*(art:var Sculpture,t:Tick) =
  let (x,z)=angles(t)
  art.arrange(tie.child("yellow",moveBy(0,0,0)),gold,x,z)
  art.arrange(tie.child("cream",moveBy(0,0,0)),ivory,x,z)

const flax=textile(metres(0.591),metres(0.449),metres(0.0014),metres(0.00147),0.982,0.973)
proc indigo(p:ShadingPoint,r:var SurfaceResponse) {.raises:[].} =
  let q=p.local.rawVec3
  let stain=fbm3(q*13,4,88)
  let wear=valueNoise3(q*179,392)
  let selvedge=min(p.v,1-p.v)
  let stripe=abs(p.u-0.49)
  let repeat=abs(p.v*13-round(p.v*13))
  let diamond=abs(15*(p.u-0.49))+repeat
  let pale=vec3(0.604,0.415,0.203)
  let madder=vec3(0.347,0.047,0.021)
  let light=selvedge<0.012 or abs(selvedge-0.03)<0.005 or
    abs(stripe-0.054)<0.005 or abs(diamond-0.426)<0.071 or diamond<0.144
  let dye=if light:pale elif stripe<0.046 or abs(selvedge-0.061)<0.018:madder else:r.dye
  let scale=0.81+0.44*stain+0.33*wear
  flax.weave(p,r,dye*scale,lerp(dye,pale,0.14)*scale)

proc runner*(art:var Sculpture,bench:Mount) =
  let fabric=patch(72,40,proc(u,v:float32):Point[Local]=
    let t=u*0.591
    let x=min(t,0.354)
    let bend=clamp((t-0.354)/0.018,0'f32,Turn/4)
    let ripple=0.004*sin(27*v+5*u)+0.002*cos(51*v-12*u)
    localPoint(0.041+x+sin(bend)*(0.018+ripple),0.009+0.65*ripple-0.018*(1-cos(bend))-
      max(0'f32,t-0.354-0.018*Turn/4),0.449*(v-0.5)))
  art.put(bench,"throw",fabric,enamel(vec3(0.013,0.049,0.065),0,0.82,sheen=0.17).coated(shader=indigo))

proc flowerCenter*(t:Tick):Point[World] =
  let (x,z)=angles(t)
  let heads=gold.tips(x,z) & ivory.tips(x,z)
  var total=vec3(0,0,0)
  for p in heads:total=total+p.rawVec3
  tie.worldPoint(Point[Local](total*(1'f32/heads.len.float32)))
