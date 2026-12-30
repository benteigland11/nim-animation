## Rolling thrust brace and articulated aerial performance.
import std/math
from ./heatshield import vents
import sculpt/[compose,landinggear,socketrail]
import ./[timing,circuit,pressure]
from sculpt/mech_kit import hydraulicRam
from ../breakwater/foundry import bar,strip,dial,piston,beam,casework,fairing,
  joint,carbon,brass,alloy,nickel,dark,rubber,rx,ry,rz
from ./coachwork import lacquer

const
  outriggers = groundBrace(vec3(0,0,0),Tick(44*2000),Tick(52*2000),
    Tick(54*2000),Tick(60*2000),Tick(72*2000))
  catches = pawlBank(6,seconds(1.91),seconds(0.171),seconds(0.33),seconds(0.145),seconds(0.032))
  returnLocks = pawlBank(6,seconds(3.48),seconds(0.21),seconds(0.41),seconds(0.17),seconds(0.059))

func around*(c:Vec3,rotation:Pose):Pose =
  moveBy(c[0],c[1],c[2])*rotation*moveBy(-c[0],-c[1],-c[2])

func splitTail(s:float32):array[2,PanelPeel] =
  let delay=if s>0:0'f32 else:0.114'f32
  result[0]=panelPeel(seconds(2.36+delay),seconds(2.69+delay),seconds(3.66+delay),
    vec3(s*0.79,0.58,-2.13),vec3(s*0.985,0.065,-0.395),vec3(s*0.476,-0.042,0.18),vec3(0,87*s,0))
  result[1]=panelPeel(seconds(2.16+delay),seconds(2.39+delay),seconds(3.12+delay),
    vec3(s*0.45,0.39,-2.26),vec3(s*0.09,-0.12,-0.11),vec3(0,-0.117,0.069),vec3(-4,0,0))

const routes=[splitTail(-1),splitTail(1)]
func tailAt*(s,t:float32):tuple[panel,blade:Pose] =
  let route=routes[ord(s>0)]
  let pass=phase(t,2.76,3.17)*(1-phase(t,3.33,3.71))
  let carrier=moveBy(s*0.27*pass,0,0)*route[0].peelAt(seconds(t))
  (carrier,route[1].peelAt(seconds(t)))

proc pushOff*(a:var Sculpture,root:Mount,t:float32) =
  if t<1.975 or t>=foldEnd:return
  let state=outriggers.braceAt(Tick(round(t*48000).int64))
  let extend=state.engaged
  let load=pressureAt(t)
  let free=phase(t,launch,foldEnd)
  let length=if t<=launch:airborne(t) else:float32(stroke)*(1-free)
  for s in [-1'f32,1]:
    let m=root.child("brace" & $s,moveBy(0,0,0))
    let drop=0.184'f32-0.075*extend-length
    let x=s*(0.771+0.321*phase(t,1.99,2.16)*(1-free)+0.029*(1-phase(t,1.99,2.08)))
    let axle=vec3(x,drop,0.028+0.12*state.load-0.035*extend)
    let drum=m.child("roller",moveBy(axle[0],axle[1],axle[2]))
    let spin=drum.child("bearing",pitch(radians(float32(station(t)/0.109)))*ry(s*90))
    a.put(spin,"contact",cylinderMesh(0.109,0.235,sides=64),rubber,rx(90))
    a.dial(spin,alloy,0,0,0.119,0.091,0.018)
    a.dial(spin,carbon,0,0,0.13,0.072,0.014)
    a.dial(spin,brass,0,0,0.141,0.041,0.022)
    for i in 0..5:
      a.dial(spin.child("lug" & $i,rz(i.float32*60)),nickel,0,0.056,0.139,0.008,0.01)
    for k in [-1'f32,1]:
      let base=vec3(s*0.789,0.274,k*0.355+0.06)
      let elbow=vec3(x-s*0.057+s*0.095*state.load,0.213-0.44*length,k*(0.383+0.052*state.load-0.235*length)+0.036)
      let hub=axle+vec3(-s*0.117,0,0)
      a.hydraulicRam(m,"thrust" & $k,base,elbow,0.047,0.029,3,true,6,lacquer,nickel,brass)
      a.beam(m,joint,elbow,hub,0.051)
      a.piston(m,base+vec3(-s*0.035,0.10,-k*0.15),hub,0.041)
      a.dial(m,carbon,elbow[0],elbow[1],elbow[2],0.071,0.135,ry(90))
      a.dial(m,brass,elbow[0]+s*0.072,elbow[1],elbow[2],0.039,0.018,ry(90))
      let guard=m.child("leaf" & $k,moveBy(s*(0.759+0.248*extend-0.074*free),0.205+0.115*extend,k*0.252+0.073+0.107*free)*
        rz(s*(63*extend+26*state.load))*rx(k*27*extend))
      a.casework(guard,fairing,lacquer,0,0,0,0.105,0.204,0.444)
      for i,lock in catches:
        let u=lock.opening(seconds(t-0.022*k-0.017*s))
        let clip=guard.child("catch" & $i,moveBy(s*0.055,0.052*u,0.17-i.float32*0.068)*rx(-58*u))
        a.bar(clip,carbon,0,0,0,0.02,0.134,0.048)
        a.strip(clip,alloy,s*0.012,0,0.015,0.008,0.108,0.009)

        let v=load[if k>0:i else:5-i]
        let rocker=guard.child("dog" & $i,moveBy(-s*0.05,0.089,0.17-i.float32*0.068)*
          rz(-s*(12+68*v)))
        a.bar(rocker,joint,0,0.048,0,0.035,0.114,0.052)
        a.strip(rocker,nickel,s*0.018,0.061,0,0.007,0.079,0.033)
        a.dial(rocker,brass,0,0.093,0,0.019,0.057)

proc ribBank*(a:var Sculpture,base:Mount,s,t:float32) =
  let fan=phase(t,2.88,3.43)
  if fan<=0:return
  for i,key in returnLocks:
    let leaf=i.float32
    let v=phase(t,2.93+leaf*0.048,3.39+leaf*0.048)
    let release=key.opening(seconds(t-0.073*ord(s<0).float32))
    let pt=vec3(s*(0.078+0.112*v),-0.205+0.086*leaf,-0.069+0.169*v)
    let vane=base.child("vane" & $i,moveBy(pt[0],pt[1],pt[2])*
      ry(s*(76*(1-v)-36*release))*rz(s*(17+18*release)))
    a.casework(vane,fairing,if i mod 3==0:lacquer else:joint,s*0.129,0,0,0.315,0.084,0.087)
    a.bar(vane,nickel,s*0.128,0.029,0.041,0.23,0.009,0.009)
    a.vents(vane,moveBy(s*0.134,0,-0.043)*ry(180),0.242,0.064,0.016,t,3.09+leaf*0.074+0.087*s,83+i+6*ord(s>0),true)
    a.dial(vane,brass,0,0,0.046,0.023,0.015)
