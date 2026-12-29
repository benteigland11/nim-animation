## A motion test. The print, edge stitching and weights all follow the solved surface.
import std/math
when isMainModule: import std/os
import ../../src/sculpt

const
  cols = 52
  rows = 40
  width = 3.38'f32
  height = 2.57'f32
  top = 1.49'f32
  radius = 0.54'f32
  bronze = enamel(vec3(0.76,0.33,0.083),0.94,0.29)
  braid = enamel(vec3(0.81,0.41,0.115),0.75,0.41)
  xMotion = track(cue(seconds(0), 2.32'f32, smoother),cue(seconds(1.95),-0.85'f32,smooth),
                  cue(seconds(4), 2.26'f32))
  zMotion = track(cue(seconds(0),0.98'f32), cue(seconds(1.38),0.08'f32),
                  cue(seconds(2.19),0.16'f32),cue(seconds(3.78),1.05'f32))
func impact*(t: Tick): Point[Local] =
  let sec = float32(int64(t))/48000
  localPoint(xMotion.at(t), -0.23+0.34*sin(1.6*sec-1.25), zMotion.at(t))

func textile(u,v: float32): Point[Local] =
  localPoint((u-0.5)*width, top-height*v, 0.049*cos(Turn*u*6))

func breeze(p: Point[Local], time: Tick): Direction[Local] =
  let t = float32(int64(time))/48000
  localOffset(-0.8+0.55*sin(t*5+p.y),0.25,0.72+0.75*cos(3*t+p.x*2)+0.51*sin(t*8-p.y*2))

type Rig* = object
  sim*: Simulation
  panel*: Sheet
  cords*: array[2, Strand]

proc prepare*(cache = ""): Rig =
  var model: System
  result.panel = model.cloth(cols,rows,textile,mass=0.51,stretch=5e-7,shear=0.000002,flex=0.015)
  for i in 0..cols:
    let pin = result.panel.node(i,0)
    model.pin(pin)
    for j in 2..rows:
      model.limitSpan(pin,result.panel.node(i,j),metres(height*j.float32/rows.float32*1.006))
  for side in 0..1:
    let u = side.float32
    let start = textile(u,1)
    let cord = model.strand(12, proc(v:float32): Point[Local] =
      start+localOffset(0,-0.032-0.38*v,0), mass=0.003, stretch=0, flex=0.0012)
    model.connect(result.panel.node(side*cols,rows),cord.node(0))
    for k in 9..12: model.setMass(cord.node(k),0.00049)
    result.cords[side] = cord
  model.sphereCollider(impact,metres(radius+0.013),friction=0.009)
  model.airflow(breeze)
  result.sim = model.simulate(settings(stepTicks=50, iterations=14, damping=1.55,
    checkpointSteps=240, maxCheckpoints=20),start=Tick(-12000))
  const revision = staticRead(currentSourcePath())
  if cache.len > 0: result.sim.enableCache(cache, revision)

func textilePrint(p: ShadingPoint, s: var SurfaceResponse) {.raises: [].} =
  let u = p.u
  let v = p.v
  let x = (u-0.50'f32)*1.32'f32
  let y = v-0.46'f32
  let a = arctan2(y,x)
  let r = sqrt(x*x+y*y)
  let k = 0.5'f32+0.5'f32*cos(75*v+3*sin(11*u)+1.9*sin(28*u))
  let b = min(min(u,1-u)*1.32'f32,min(v,1-v))
  let gold = vec3(0.97,0.48,0.115)
  var dye = vec3(0.012,0.054,0.125)*(1+0.24'f32*k)
  let flare = 0.5'f32+0.5'f32*cos(56*a)
  if r < 0.145 or (r > 0.156 and r < 0.163) or
     (r > 0.175 and r < 0.21+0.10*flare*flare and flare > 0.72):
    dye = gold
  if abs(r-0.31) < 0.002 or abs(r-0.318) < 0.001 or
      (abs(r-0.348) < 0.012 and cos(a*112) > 0.82):
    dye = gold
  let line = 0.5'f32+0.5'f32*sin(89*y+1.7*sin(16*x+11*y)+1.05*cos(22*x-7*y))
  let coast = 0.19'f32+0.11'f32*sin(7*x+0.35)+0.028'f32*cos(15*x)
  if y > coast:
    dye = vec3(0.007,0.26,0.32)*(0.27'f32+0.87'f32*line)
    if line > 0.95: dye = vec3(0.39,0.73,0.58)
    if y-coast < 0.008: dye = gold
  if b < 0.048: dye = vec3(0.011,0.017,0.042)
  if b < 0.007 or abs(b-0.045) < 0.003 or abs(b-0.034) < 0.0015: dye = gold
  let weave = 0.89'f32+0.07'f32*cos(1210*u)*sin(785*v)+0.04'f32*cos(847*v)
  s.dye = dye*weave + vec3(0.17,0.22,0.3)*pow(1-p.facing,3'f32)

proc compose*(rig: Rig, t: Tick): Exposure =
  let time = float32(int64(t))/48000
  result = composeShot(t,worldPoint(-2.65+0.83*sin(time*1.6),0.42,6.95),
                       worldPoint(0.1,0.043,0),degrees(31.5))
  let f = result.art.solve("hanging textile", rig.sim)
  let fabric = rig.panel.meshAt(f)
  let satin = enamel(vec3(0.034,0.057,0.121),0.07,0.69).coated(shader=textilePrint)
  let orb = ball(radius,72,40)
  let rod = sweep(proc(u:float32):Point[Local]=localPoint(4.2*(u-0.5),top+0.067,0),0.031,2,16)
  let hook = torus(0.102,0.008,28,6)
  let bead = ball(0.032,16,10)
  let cap = ball(0.072,16,10)
  let location = impact(t)
  assembly result.art, root():
    part "panel", fabric, satin
    part "contact", orb, bronze, translation[Local,Local](location.rawVec3)
    part "support", rod, bronze
    repeatAlong "ring", 14, i, moveBy((i.float32/13-0.5)*width,top+0.057,0):
      part "clip",hook,bronze,roll(radians(Turn*0.25))
    repeatAlong "end",2,i,moveBy((i.float32-0.5)*4.2,top+0.067,0):
      part "cap",cap,bronze
  for i, cord in rig.cords:
    let thread = sweep(cord.curveAt(f),0.0055,36,6)
    let hem = sweep(proc(u:float32):Point[Local]=rig.panel.pointAt(f,i.float32,u),0.006,rows,6)
    assembly result.art, root():
      group "edge" & $i, identity[Local,Local]():
        part "cord", thread, braid
        part "stitch", hem, braid
        repeatAlong "stud",4,j,translation[Local,Local](f.position(cord.node(9+j)).rawVec3):
          part "bead",bead,bronze,stretch(0.61,0.49,0.61)
  result.light.horizon = vec3(0.093,0.038,0.031)
  result.light.zenith = vec3(0.012,0.011,0.026)
  result.light.key = vec3(2.35,2.03,1.64)
  result.light.rim = vec3(1.24,0.65,0.43)
  result.light.fill = vec3(0.26,0.48,0.75)
  result.light.aperture = 0.019
  result.light.vignette = 0.61
  result.light.exposure = 0.79
  result.light.shadeReflections = true

when isMainModule:
  let rig = prepare(getEnv("SCULPT_CACHE"))
  film(proc(t: Tick): Exposure = rig.compose(t))
  echo rig.sim.stats
