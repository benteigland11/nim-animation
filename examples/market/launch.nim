## First light. Let a gust lift a loose scarf from a rounded display rail.
import std/math
import sculpt/[dynamics,cinema]
from ../ridge/brocade import longSide,shortSide
const
  marketWidth* {.intdefine.} = 1024  # Shared 16:9 film gate for all four angles.
  pegs* = 61
  across* = 10
  along* = 60
  scarfLength* = longSide
  scarfWidth* = shortSide
  poleHeight* = 1.736'f32
  poleStart* = -0.918'f32
  poleEnd* = -0.168'f32
  poleRadius* = 0.026'f32
  start* = 12000
  dt* = 80

func motionTick*(t:Tick):Tick=Tick(start+int64(t) div 2)
func clock*(t:Tick):float32=(int64(t)-start).float32/48000
func wind*(p:Point[Local],t:Tick):Direction[Local]=
  let s=t.clock
  let gust=ease(0.35,0.96,s)
  let flutter=sin(9*s+7*p.x+6*p.z)+0.34*sin(18*s-10*p.y)
  let a=ease(0.83,1.24,s)
  let surge=ease(1.08,1.52,s)
  localOffset(0.8+1.12*surge+gust*3.8+0.41*flutter,0.34+gust*1.92+a*1.32+surge*(1.54*sin(p.x*5-7*s)-1.0)+0.64*flutter,
    -0.56-gust*3.05+0.5*flutter+2.5*a+surge*(2.78+1.17*cos(p.z*9-6*s)))

func folded(u,v:float32):Point[Local] =
  const r=poleRadius+0.0048
  let d=(u-0.429)*scarfLength
  let angle=clamp(d/r,-Turn/4,Turn/4)
  let hang=max(0'f32,abs(d)-r*Turn/4)
  let dx=(v-0.5)*scarfWidth
  let crinkle=sin(v*21.3+u*6)*0.008+sin(v*46-u*13)*0.002
  localPoint(-0.39+dx+0.027*sin(7*u)*hang,
    poleHeight+r*cos(angle)-hang,-r*sin(angle)+ease(0,0.21,hang)*(crinkle-0.13*hang*sin(angle)))

func peg(x:float32):PathFn =
  result=proc(t:Tick):Point[Local]=localPoint(x,poleHeight,0)

type Drape* = object
  sheet*:Sheet
  sim*:Simulation

proc rig*(model:var System,flow:WindFn,friction=0.13'f32):Sheet =
  result=model.cloth(along,across,folded,mass=0.021,stretch=0.0000005,shear=0.000003,flex=0.57)
  model.airflow(flow)
  model.selfContact(metres(0.003),0.23)
  for j in 0..<pegs:
    model.faceSphere(peg(poleStart+(poleEnd-poleStart)*j.float32/float32(pegs-1)),metres(poleRadius+0.0024),friction)

proc hang*(friction=0.13'f32):Drape =
  var model:System
  result.sheet=model.rig(wind,friction)
  result.sim=model.simulate(settings(dt,20,damping=0.59,checkpointSteps=12,maxCheckpoints=256))

when isMainModule:
  import std/[os,strutils,strformat]
  let r=hang(if paramCount()>0:parseFloat(paramStr(1)).float32 else:0.13'f32)
  for i in countup(-12,156,4):
    let f=r.sim.sample(motionTick(Tick(2000*i)))
    let p=r.sheet.pointAt(f,0.5,0.5)
    var lo,hi=p.rawVec3
    for q in f.positions:
      for k in 0..2:
        lo[k]=min(lo[k],q.rawVec3[k])
        hi[k]=max(hi[k],q.rawVec3[k])
    echo &"{i:3} {r.sim.faceHits(f).len:3} {p.x:6.2f} {p.y:6.2f} {p.z:6.2f}     {lo[0]:6.2f} {hi[0]:6.2f} {lo[1]:6.2f} {hi[1]:6.2f} {lo[2]:6.2f} {hi[2]:6.2f}  {r.sim.diagnose(f).stretchByKind[structural]:.3f}"
