## The guided cab latch. Positive Y is up, Z points out of the engine bay.
import sculpt/asset_craft
import ./[foundry,hardware,bay,hoist,scales]

assetCraft liftTool:
  flutes = 14
  fasteners = 6
  seed = 317

const stock=liftTool()
let
  caution=enamel(vec3(0.522,0.26,0.032),0.31,0.336,coat=0.42).chippedPaint
  japanned=enamel(vec3(0.038,0.043,0.041),0.48,0.39).chippedPaint
  casing=enamel(vec3(0.087,0.101,0.089),0.63,0.366).sandCast
  chrome=enamel(vec3(0.71,0.713,0.681),0.94,0.153).turnedSteel
  eye=machinedSleeveMesh(stock,boreRadius,0.066,0.091,0.004,0.0014)
  lip=machinedSleeveMesh(stock,boreRadius,0.053,0.009,0.001,0)
  pin=cylinderMesh(pinRadius,0.29,48)
  endFace=cylinderMesh(0.027,0.004,40)
  pack=machinedSleeveMesh(stock,0.034,0.063,0.042,0.004,0.004)
  lockCase=machinedSleeveMesh(stock,0.034,0.069,0.262,0.006,0)
  gland=machinedSleeveMesh(stock,0.032,0.057,0.039,0.004,0.003)
  tube=machinedSleeveMesh(stock,0.032,0.049,0.277,0.005,0)
  shaft=cylinderMesh(0.031,0.295,44)
  guide=cylinderMesh(0.019,0.715,28)
  coupling=cylinderMesh(0.021,0.032,8)
  ferrule=cylinderMesh(0.017,0.036,24)
  bands=cylinderMesh(0.018,0.003,24)
  wiper=machinedSleeveMesh(stock,0.0312,0.037,0.009,0.001,0)

proc pressureLine(a:var Sculpture,m:Mount,name:string,p,q,bow:Vec3,stock:float32) =
  let h=serviceHose(p,q,bow,stock,0.012,0.061)
  let line=m.child(name,rx(0))
  a.put(line,"rubber",h.hoseMesh(55),rubber)
  for outflow in [false,true]:
    let endcap=line.child($outflow,h.fittingFrame(outflow))
    a.put(endcap,"union",coupling,bright)
    a.put(endcap,"collar",ferrule,parker,moveBy(0,0.029,0))
    for i in 0..2:
      a.put(endcap,"ring" & $i,bands,gunmetal,moveBy(0,0.022+i.float32*0.009,0))

proc crosshead*(a:var Sculpture,m:Mount,f:float32) =
  let travel=hoistAt(port,f).travel
  let y=lockY+travel
  let bridge=m.child("yoke",moveBy(0,y,axisZ))
  # Recessed heat exchanger and slotted steel back plate.
  a.bar(m,seal,0,0.053,0.001,1.37,0.813,0.035)
  for i in -33..33:
    a.strip(m,parker,i.float32*0.019,0.063,0.023,0.006,0.769,0.016)
  a.scales(m.child("cooler",moveBy(0,-0.299,0.033)),cooler,phase(f,69,107),joint,steel,vent=pulse(f,93,124,161))
  for q in [-0.309'f32,0.441]:
    a.bar(m,casing,0,q,0.048,1.34,0.057,0.082)
    for k in -5..5:a.fasten(m,k.float32*0.118,q,0.089,0.54)
  a.bar(bridge,iron,0,0,0,0.298,0.107,0.111)
  a.panel(bridge,caution,0,0,0.074,0.287,0.097,0.022)
  for i in -2..2:
    a.strip(bridge,japanned,i.float32*0.039,0,0.0857,0.020,0.097,0.0018,rz(-27))
  a.bar(bridge,iron,0,0.295,0,0.298,0.061,0.104)
  a.bar(bridge,signal,0,0.309,0.041,0.337,0.034,0.035)
  for i in -2..2:a.fasten(bridge,i.float32*0.063,0.309,0.059,0.37)
  for side in RigSide:
    let s=side.signOf
    let u=hoistAt(side,f)
    let bay=m.child($side,rx(0))
    # The ram transfers its stroke into the upper cradle through a pair
    # of box sections. The band on the moving shoe is visible under load.
    a.bar(bridge,casing,s*0.084,0.175,-0.008,0.076,0.261,0.082)
    a.bar(bridge,parker,s*0.084,0.186,0.034,0.040,0.210,0.008)
    a.bar(bridge,gunmetal,s*0.084,0.081,0.039,0.076,0.054,0.013)
    a.fasten(bridge,s*0.084,0.081,0.045,0.62)
    a.fasten(bridge,s*0.124,0,0.086,0.39)
    let upright=bridge.child("runner" & $side,moveBy(s*0.195,0,0))
    # Both bored eyes travel together on a rigid rail shoe.
    a.bar(upright,casing,0,-pitchY/2,-0.081,0.113,pitchY+0.082,0.058)
    a.bar(upright,signal,0,-pitchY/2,-0.036,0.077,pitchY-0.070,0.049)
    for j in 0..1:
      let dy= -pitchY*j.float32
      let lug=upright.child("eye" & $j,moveBy(s*(eyeEdge-0.009-0.195),dy,0)*rz(s*90))
      a.put(lug,"bush",eye,gunmetal)
      a.put(lug,"lip",lip,ochre,moveBy(0,-0.009,0))
      a.bar(upright,parker,0,dy,0.064,0.072,0.045,0.014)
      for i in [-1'f32,1'f32]:
        a.fasten(upright,i*0.022,dy,0.071,0.32)
    a.bar(upright,iron,0,-pitchY/2,-0.006,0.052,0.086,0.024)
    a.bar(upright,caution,0,-pitchY/2,0.008,0.041,0.056,0.008)
    a.put(bay,"rail",guide,chrome,moveBy(s*0.194,0.065,0.071))
    # Cylinder barrels stay fixed. The entire rod travels inside the bore.
    let ram=bay.child("ram",moveBy(s*0.083,-0.296,axisZ))
    a.put(ram,"barrel",tube,casing)
    a.put(ram,"collar",gland,parker,moveBy(0,0.275,0))
    a.put(ram,"seal",wiper,seal,moveBy(0,0.313,0))
    a.put(bridge,"rod" & $side,shaft,chrome,moveBy(s*0.083,-0.1975,0))
    for k in [0.022'f32,0.249]:
      a.put(ram,"band" & $k,gland,gunmetal,moveBy(0,k-0.019,0))
      for q in [-1'f32,1'f32]:
        a.beam(ram,bright,vec3(q*0.036,0.022,0.036),vec3(q*0.036,0.249,0.036),0.004)
        a.fasten(ram,q*0.032,k,0.047,0.31)
    a.bar(bay,casing,s*0.083,-0.289,axisZ,0.122,0.063,0.113)
    # The lock body sits outside the yoke. Its bolt has an exposed
    # witness band and a solid end face that clears both moving eyes.
    let blockMount=bay.child("lock",moveBy(0,lockY,axisZ)*rz(-s*90))
    a.put(blockMount,"barrel",lockCase,iron,moveBy(0,0.347,0))
    a.put(blockMount,"packing",pack,gunmetal,moveBy(0,0.307,0))
    let nose=blockMount.child("bolt",moveBy(0,pinTip+u.withdrawal,0))
    a.put(nose,"shank",pin,chrome,moveBy(0,0.145,0))
    a.put(nose,"face",endFace,parker,moveBy(0,-0.001,0))
    for i in [0.118'f32,0.125]:
      a.put(nose,"witness" & $i,bands,signal,moveBy(0,i,0)*stretch(1.865,1,1.865))
    for k in [0.37'f32,0.56]:
      a.bar(blockMount,casing,0,k,-0.068,0.187,0.062,0.084)
      a.put(blockMount,"clamp" & $k,pack,parker,moveBy(0,k-0.016,0)*stretch(1.18,0.81,1.18))
      for q in [-1'f32,1'f32]:a.fasten(blockMount,q*0.081,k,-0.024,0.49)
    a.dial(bay,steel,s*0.611,lockY,axisZ,0.069,0.026,ry(s*90))
    a.bar(bay,casing,s*0.508,-0.175,0.097,0.209,0.181,0.133)
    for i in 0..2:
      let x=s*(0.443+i.float32*0.064)
      a.dial(bay,parker,x,-0.206,0.168,0.029,0.031)
      a.fasten(bay,x,-0.206,0.182,0.63)
      a.beam(bay,gunmetal,vec3(x,-0.13,0.17),vec3(x,-0.13,0.223),0.017)
    a.pressureLine(bay,"supply",vec3(s*0.442,-0.13,0.222),vec3(s*0.083,-0.287,0.219),
      vec3(0,-1,0),0.417)
    for j in 0..1:
      let x=s*(0.417+j.float32*0.096)
      a.dial(bay,parker,x,lockY,0.221,0.026,0.053)
      a.pressureLine(bay,"feed" & $j,vec3(s*(0.507+j.float32*0.064),-0.13,0.224),
        vec3(x,lockY,0.245),vec3(s,0,0.23),0.277+j.float32*0.009)
    for j in 0..3:
      let dx=s*(0.379+j.float32*0.032)
      a.beam(bay,if j==2:ochre else:gunmetal,vec3(dx,0.236,0.097),vec3(dx,0.436,0.097),0.011)
      a.bar(bay,parker,dx,0.291,0.102,0.032,0.028,0.033)
    a.bar(bay,casing,s*0.444,0.216,0.105,0.171,0.092,0.089)
    for i in [-1'f32,1'f32]:
      a.fasten(bay,s*0.444+i*0.067,0.228,0.149,0.335)
    if side==port:
      a.bar(bay,parker,-0.444,0.229,0.153,0.108,0.042,0.006)
      a.stampNumber(bay.child("stamp",moveBy(-0.445,0.229,0.157)),240,0.023,stencil)
      for j in 0..1:
        let offset=j.float32*0.039
        a.dial(bay,steel,-0.56-offset,0.358,0.086,0.021,0.117)
        a.dial(bay,parker,-0.535-offset,0.116,0.225,0.019,0.033)
        a.pressureLine(bay,"pilot" & $j,vec3(-0.56-offset,0.358,0.146),
          vec3(-0.535-offset,0.116,0.241),vec3(-1,0,0.24),0.294+offset*0.49)
