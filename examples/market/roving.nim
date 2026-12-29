## Dyed wool, a tally tag and the rack's weathered lashings.
import std/math
import sculpt/[cinema,fleece,wicker]
import ./launch, ./descent

let
  combed=cardWool(metres(0.142),metres(0.161),seed=741,locks=24,fibres=222,
                  strandRadius=metres(0.00097))
  carded=cardWool(metres(0.14),metres(0.087),seed=13,locks=38,fibres=84,
                  strandRadius=metres(0.00094))
  cream=fleeceFinish(vec3(0.828,0.755,0.608))
  bobbins* = root().child("dyer",moveBy(-0.738,1.022,1.754)*yaw(radians(-0.061)))
  hamper=bobbins.child("wool",moveBy(-0.065,0,-0.063))
  cord=enamel(vec3(0.237,0.129,0.064),0,0.79,sheen=0.13)
  pale=enamel(vec3(0.448,0.282,0.139),0,0.82,sheen=0.14)

func deflection(t:Tick):tuple[bend:float64,side:float32] =
  let now=motionTick(t)
  let air=downdraft(localPoint(-0.80,1.273,1.689),now)
  let bend=7.5*air.x+3.5*sin(now.clock*12.8)
  (bend,air.z)

proc woolMotion*(t:Tick):tuple[source:Point[World],speed:float32] =
  # Tip speed from the change of the long locks' angle at playback speed.
  let (x,z)=deflection(t)
  let (a,b)=deflection(Tick(int64(t)-2*dt))
  let rate=degToRad(hypot(x-a,(z-b)*4.6))*(48000'f32/(2*dt))
  (hamper.worldPoint(localPoint(0,0.302,0)),(rate*0.161).float32)

proc fibrePose*(art:var Sculpture,t:Tick) =
  let (bend,side)=deflection(t)
  let wool=combed.winnow(degrees(bend),degrees(side*4.6))
  art.put(hamper,"locks",wool,cream,moveBy(0,0.215,0))
  art.put(hamper,"down",carded.winnow(degrees(bend*0.59),degrees(side*2.1)),cream,moveBy(0,0.215,0))

proc details*(stock:var Sculpture) =
  stock.basket(hamper,metres(0.134),metres(0.157),metres(0.212),20,40,17,
    stripe=vec3(0.14,0.068,0.031))
  stock.put(hamper,"bale",revolve(@[(0'f32,0.12'f32),(0.139,0.12),(0.143,0.216),(0,0.229)],48),cream)
  let ticket=hamper.child("label",yaw(radians(0.47))*moveBy(0,0.136,0.165)*
    pitch(radians(0.12))*roll(radians(0.264)))
  stock.put(ticket,"paper",blockMesh(vec3(0.041,0.077,0.002),metres(0.0008),1),
    enamel(vec3(0.654,0.501,0.321),0,0.91))
  stock.put(ticket,"tie",sweep(proc(t:float32):Point[Local]=
    localPoint(-0.018*t,0.027+0.056*t,0.002-0.016*t*t),0.0014,10,4),cord)
  let ink=enamel(vec3(0.072,0.043,0.029),0,0.82)
  for i in -1..1:
    stock.put(ticket,"stroke" & $i,blockMesh(vec3(0.0023,0.023,0.0004)),ink,
      moveBy(0.007*i.float32,-0.008,0.0012)*roll(radians(-0.21)))
  let joint= root().child("brace",moveBy(poleStart,poleHeight,0))
  for i in 0..8:
    let u=i.float32
    stock.put(joint,"loop" & $i,sweep(proc(t:float32):Point[Local]=
      let a=Turn*t+u
      let r=0.045+0.0016*sin(3*a+u)
      localPoint(r*cos(a),0.028+0.005*u+0.004*sin(2*a+u*0.46),r*sin(a)),
      0.0027,41,6),if i mod 3==0:pale else:cord)
  for i in 0..4:
    let u=i.float32
    stock.put(joint,"cross" & $i,sweep(proc(t:float32):Point[Local]=
      let a=Turn*t
      localPoint(0.023+0.051*cos(a),0.04*sin(a),0.045*cos(a+0.27)+u*0.004-0.01),
      0.0026,42,6),cord)
