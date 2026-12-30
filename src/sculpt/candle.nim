## Candlelight you can blow out: a flame, its smoke, its light, running wax and
## the breath that moves them. Simulate once, then replay any frame.
##
## World metres, seconds and Y up.
import std/[math, strutils]
import ./[forms, motion, studio]
from ./surface import material, dualSurface, withSurface, smoothstep
import ../../cg/modeling_candle_flame_nim/src/candle_flame_lib as flameLib
import ../../cg/modeling_wax_run_nim/src/wax_run_lib as waxLib
export flameLib, waxLib

type
  Breath* = object
    ## One breath leaving pursed lips.
    start*, duration*: float32   ## Seconds.
    speed*: float32              ## Fastest air at the lips, m/s. Soft 4, birthday 9, furious 16.
    mouth*, aim*: Vec3           ## World position of the lips and the way they blow.
    opening*: float32            ## Width of the gap between the lips, metres.
  Spark* = object
    head*, tail*: Vec3
    heat*: float32
  FlameFrame* = object
    sections*: seq[FlameSection]
    smoke*: seq[SmokeKnot]
    sparks*: seq[Spark]
    power*, heat*: float32
    centre*: Vec3
  FlameTake* = ref object
    rate*: float32
    wick*: Vec3
    frames*: seq[FlameFrame]
    outs*, lights*: seq[float32] ## Seconds at which it went out and came back.

const
  flameSlices = 48
  smokeKnots = 120
  sparkSlots = 20

func breath*(start, duration, speed: float32, mouth, aim: Vec3, opening = 0.008'f32): Breath =
  if not (duration > 0 and speed > 0 and opening > 0 and length(aim) > 0 and isFinite(start)):
    raise newException(ValueError, "A breath needs a duration, a speed and a direction")
  Breath(start: start, duration: duration, speed: speed, mouth: mouth, aim: unit(aim), opening: opening)

func strength*(b: Breath, t: float32): float32 =
  ## Swells fast, holds, then runs out of lung.
  let u = (t-b.start)/b.duration
  if u <= 0 or u >= 1: 0'f32 else: ease(0, 0.14, u)*(1-ease(0.55, 1, u))

func airAt*(breaths: openArray[Breath], p: Vec3, t: float32): Vec3 =
  ## Air velocity of a free round jet at a point. It arrives late, widens and slows.
  for b in breaths:
    let d = p-b.mouth
    let x = dot(d, b.aim)
    if x < -0.01: continue
    let ahead = max(x, 0'f32)
    let core = min(1'f32, 6.3'f32*b.opening/max(ahead, 1e-4'f32))
    let wide = 0.5'f32*b.opening+0.085'f32*ahead
    let off = d-b.aim*x
    # The front crosses the slowing jet behind the air that drives it.
    let late = t-ahead/(b.speed*max(core, 0.05'f32))
    let push = b.strength(late)
    if push <= 0: continue
    let flutter = 1+0.16'f32*sin(83*t+9*x)+0.11'f32*sin(131*t+1.7'f32)
    result = result+b.aim*(b.speed*core*push*flutter*exp(-0.5'f32*dot(off, off)/(wide*wide)))

func roomAir*(t: float32, strength = 0.05'f32, seed = 0'f32): Vec3 =
  ## The slow uneven draught of a closed room. This is what makes a flame alive.
  let a = sin(1.7'f32*t+seed)+0.6'f32*sin(3.1'f32*t+2.3'f32*seed+1)+0.35'f32*sin(7.3'f32*t+0.4'f32)
  let b = sin(1.3'f32*t+1.9'f32*seed+2)+0.5'f32*sin(4.3'f32*t+seed)
  let gust = 0.35'f32+0.65'f32*ease(0.1, 0.9, 0.5'f32+0.5'f32*sin(0.61'f32*t+3*seed))
  vec3(a*0.6'f32, 0, b*0.45'f32)*(strength*gust)

proc flameTake*(wick: Vec3, seconds: float32, breaths: openArray[Breath] = [],
                relight: openArray[float32] = [], draught = 0.05'f32, spec = flameSpec(),
                rate = 48'f32, seed = 1'u64, lit = true): FlameTake =
  ## Simulate from zero. A relight throws sparks for a moment before the flame
  ## catches, as a trick candle does.
  if not (seconds > 0 and rate >= 24): raise newException(ValueError, "Expected a duration and a rate")
  result = FlameTake(rate: rate, wick: wick)
  var flame = newFlame(spec, [wick[0].float64, wick[1].float64, wick[2].float64], seed, lit)
  let puffs = @breaths
  let field: AirField = proc(p: Vec, t: float64): Vec =
    let a = puffs.airAt(vec3(p[0].float32, p[1].float32, p[2].float32), t.float32)+
            roomAir(t.float32, draught, seed.float32)
    [a[0].float64, a[1].float64, a[2].float64]
  if lit: flame.advance(0.5, nil)
  flame.seconds = 0
  type Hot = tuple[p, v: Vec3, born, life: float32]
  var hot: seq[Hot]
  let dt = 1/rate
  for frame in 0..int(ceil(seconds*rate)):
    let t = float32(frame)*dt
    if frame > 0:
      let was = flame.lit
      flame.advance(dt.float64, field)
      if was and not flame.lit: result.outs.add t
    for at in relight:
      # Crackle for a fifth of a second, then catch.
      if t-dt < at and t >= at and not flame.lit:
        flame.ignite()
        result.lights.add t
      if t >= at-0.22'f32 and t < at+0.06'f32:
        let r = variation(uint32(seed)+77, frame)
        for k in 0..int(r.draw(0, 0.4, 2.6)):
          let q = variation(uint32(seed)+991, frame*8+k)
          let turn = q.draw(1, 0, Turn)
          let v = vec3(cos(turn), q.draw(2, 0.1, 2.4), sin(turn))*q.draw(3, 0.12, 0.42)
          hot.add (wick, v, t, q.draw(4, 0.05, 0.2))
    var shot = FlameFrame(sections: flame.sections(flameSlices), smoke: flame.smoke(smokeKnots),
                          power: flame.power.float32, heat: flame.heat.float32)
    let c = flame.centre
    shot.centre = vec3(c[0].float32, c[1].float32, c[2].float32)
    for h in hot:
      let age = t-h.born
      if age < h.life and shot.sparks.len < sparkSlots:
        let past = max(0'f32, age-0.012'f32)
        shot.sparks.add Spark(head: h.p+h.v*age-vec3(0, 4.9'f32*age*age, 0),
                              tail: h.p+h.v*past-vec3(0, 4.9'f32*past*past, 0), heat: 1-age/h.life)
    # Sparks light the room for an instant too.
    shot.power += 0.05'f32*shot.sparks.len.float32
    result.frames.add shot

func at*(take: FlameTake, t: float32): lent FlameFrame =
  take.frames[clamp(int(round(t*take.rate)), 0, take.frames.high)]

proc addFlameLight*(art: var Sculpture, name: string, take: FlameTake, t: float32,
                    colour = vec3(2850, 1690, 747), wickWidth = 0.0009'f32) =
  ## Light the set from the flame's own place and size, unseen by the camera, and
  ## make the wick glow. Colour is radiance in linear light.
  let now = take.at(t)
  if now.power > 0.02:
    var top = now.centre
    for s in now.sections:
      if s.strength > 0: top = vec3(s.p[0].float32, s.p[1].float32, s.p[2].float32)
    let lean = top-take.wick
    let tall = max(0.003'f32, 0.42'f32*length(lean))
    let up = if length(lean) > 1e-4: unit(lean) else: vec3(0, 1, 0)
    let mid = if now.sections[0].strength > 0: now.centre else: take.wick+vec3(0, 0.002, 0)
    let axis = cross(vec3(0, 1, 0), up)
    var pose = moveBy(mid[0], mid[1], mid[2])
    if length(axis) > 1e-4:
      pose = pose*yaw(radians(arctan2(up[0], up[2])))*pitch(radians(arccos(clamp(up[1], -1'f32, 1'f32))))
    let wide = 0.0031'f32
    # Radiance carries the brightness so a small flame keeps its real size.
    let share = now.power*0.0105'f32/tall
    art.put(root(), name, ball(1, 12, 8), enamel(vec3(0, 0, 0), 0, 0.5, glow = colour*share).unseenLight,
            pose*stretch(wide, tall, wide))
  # The flame outshines its own wick. Only a dead one shows its coal.
  let ember = now.heat*now.heat*(if now.power > 0.1: 0'f32 else: 1'f32)
  if ember > 0.01:
    art.put(root(), name & "_ember", ball(1, 12, 8),
            enamel(vec3(0.02, 0.012, 0.01), 0, 0.9, glow = vec3(4.4, 0.92, 0.10)*ember),
            moveBy(take.wick[0], take.wick[1]+0.0016'f32, take.wick[2])*
            stretch(wickWidth, 0.0011, wickWidth))

func flameSamples*(take: FlameTake, t: float32, smokeLight = vec3(0.1, 0.13, 0.2),
                   brightness = 3.4'f32, density = 0.75'f32): seq[Vec4] =
  ## Values for Studio.airSamples. Smoke light is what the room gives the smoke.
  let now = take.at(t)
  result.add [float32(flameSlices), float32(smokeKnots), float32(now.sparks.len), brightness]
  result.add [smokeLight[0], smokeLight[1], smokeLight[2], now.heat]
  result.add [now.centre[0], now.centre[1], now.centre[2], now.power]
  result.add [density, 0'f32, 0'f32, 0'f32]
  for s in now.sections:
    result.add [s.p[0].float32, s.p[1].float32, s.p[2].float32, float32(s.radius*min(1.0, s.strength*3))]
  for k in now.smoke: result.add [k.p[0].float32, k.p[1].float32, k.p[2].float32, k.radius.float32]
  for i in countup(0, now.smoke.high, 4):
    var lane: Vec4
    for k in i..min(i+3, now.smoke.high): lane[k-i] = now.smoke[k].amount.float32
    result.add lane
  for s in now.sparks:
    result.add [s.head[0], s.head[1], s.head[2], 0.00008'f32]
    result.add [s.tail[0], s.tail[1], s.tail[2], s.heat]

dualSurface waxSurface:
  # param0: light in the flame. param1: depth the light soaks in, metres.
  let depth = max(0.0, -y)
  let soak = param0*exp(-depth/max(param1, 0.0001))
  let grainy = noise(900*x, 700*y, 900*z)
  let wet = clamp(varyingX, 0.0, 1.0)
  let band = clamp(varyingY, 0.0, 1.0)
  red = red*(1.0-band)+0.86*band
  green = green*(1.0-band)+0.84*band
  blue = blue*(1.0-band)+0.80*band
  roughness = clamp(roughness*(1.0-0.72*wet)+0.05*(grainy-0.5)*(1.0-wet), 0.06, 0.8)
  coat = max(coat, 0.75*wet)
  coatRoughness = 0.05
  emitRed = red*soak
  emitGreen = green*soak*0.50
  emitBlue = blue*soak*0.20

func waxFinish*(dye: Vec3, flame = 0'f32, soak = 0.008'f32, glow = 0.6'f32): Finish =
  ## Candle wax lit from within by its own flame. Use it on `candleWax`, whose
  ## origin is the top of the candle. Flame is the current FlameFrame.power.
  result = enamel(dye, 0, 0.42, sss = 0.55, sssRadius = vec3(0.0024, 0.0011, 0.0005)).withSurface(waxSurface)
  result.params = [flame*glow, soak, 0'f32, 0'f32]

proc candleWax*(run: WaxRun, pool = 0.0009, lip = 0.0005, melted = 1.0, stripes = 0,
                pitch = 0.014'f32): Mesh =
  ## Side, rim and melted dish. Origin at the centre of the unmelted top face.
  ## Stripes wind around it, one turn every `pitch` metres.
  let raw = run.waxMesh(pool, lip, melted)
  result = Mesh()
  for i, v in raw.vertices:
    result.vertices.add localPoint(v[0].float32, v[1].float32, v[2].float32)
    let nv = vec3(raw.normals[i][0].float32, raw.normals[i][1].float32, raw.normals[i][2].float32)
    result.normals.add Normal[Local](if length(nv) > 1e-6'f32: unit(nv) else: vec3(0'f32, 1'f32, 0'f32))
    result.uv.add [float32(i mod run.spec.around)/run.spec.around.float32, -v[1].float32/run.spec.length.float32]
    let turn = arctan2(-v[2].float32, v[0].float32)+Turn*v[1].float32/pitch
    let band = if stripes > 0 and i < run.spec.around*(run.spec.along+7): smoothstep(-0.12'f32, 0.12'f32, sin(stripes.float32*turn)-0.35'f32) else: 0'f32
    result.varying.add vec3(raw.wet[i].float32, band, 0)
  for t in raw.triangles:
    let i0 = t[0].int32
    let i1 = t[1].int32
    let i2 = t[2].int32
    # Keep fixed triangle topology across wax spills so GPU warm-refit never busts `compatible()`.
    let a = result.vertices[i0]
    if length64(cross(result.vertices[i1]-a, result.vertices[i2]-a)) <= 4e-15:
      var e1 = (result.vertices[i1] - a).rawVec3
      if length(e1) < 1e-6'f32:
        result.vertices[i1] = Point[Local](a.rawVec3 + vec3(1e-6'f32, 0'f32, 0'f32))
        e1 = (result.vertices[i1] - a).rawVec3
      let refAxis = if abs(e1[1]) < 0.9'f32 * length(e1): vec3(0'f32, 1'f32, 0'f32) else: vec3(1'f32, 0'f32, 0'f32)
      let ortho = unit(cross(e1, refAxis))
      result.vertices[i2] = Point[Local](result.vertices[i2].rawVec3 + ortho * 2e-6'f32)
    result.triangles.add [i0, i1, i2]

type WaxTake* = ref object
  rate: float32
  meshes: seq[Mesh]

proc waxTake*(run: WaxRun, seconds: float32, spills: openArray[tuple[at, angle, volume: float]],
              melted: proc(t: float32): float32, rate = 24'f32, stripes = 0): WaxTake =
  ## Record a candle that keeps dripping. Melted is how liquid the dish is, 0 to 1.
  ## Frames without change share one mesh.
  result = WaxTake(rate: rate)
  var now = run
  var last = -1'f32
  for frame in 0..int(ceil(seconds*rate)):
    let t = float32(frame)/rate
    for s in spills:
      if s.at > t-1/rate and s.at <= t: now.spill(s.angle, s.volume)
    let moving = now.beads.len > 0
    if frame > 0: now.advance(1/rate.float)
    let pool = clamp(melted(t), 0'f32, 1'f32)
    if moving or result.meshes.len == 0 or abs(pool-last) > 0.02:
      result.meshes.add now.candleWax(melted = pool, stripes = stripes)
      last = pool
    else: result.meshes.add result.meshes[^1]

func at*(take: WaxTake, t: float32): Mesh =
  take.meshes[clamp(int(round(t*take.rate)), 0, take.meshes.high)]

const flameGlsl* = """
#define SCULPT_CAMERA_AIR
#define SCULPT_AIR_GLOWS
vec3 cameraHaze(vec3 ray,float reach,vec3 color) { return color; }
// Radius on the focal plane's scale of a point at depth z, in world metres there.
float lensBlur(float z) {
  return upAperture.w*abs(z-rightFocal.w)/max(rightFocal.w,1e-4);
}
// Share along the segment, distance from the ray, depth on the ray.
vec3 nearLine(vec3 eye,vec3 ray,vec3 a,vec3 b) {
  vec3 u=b-a, w=a-eye;
  vec3 up=u-ray*dot(u,ray), wp=w-ray*dot(w,ray);
  float s=clamp(-dot(wp,up)/max(dot(up,up),1e-14),0.,1.);
  return vec3(s,length(wp+up*s),dot(w+u*s,ray));
}
float bell(float x) { return .5+.5*tanh(1.2*x); }
// Column through a soft tube of unit mass per metre. Neighbours add up without a seam.
vec2 softLine(vec3 eye,vec3 ray,vec3 a,vec3 b,float width) {
  vec3 u=b-a, w=a-eye;
  vec3 up=u-ray*dot(u,ray), wp=w-ray*dot(w,ray);
  float span=max(length(up),1e-6);
  float z=dot(w+u*.5,ray);
  float blur=.5*lensBlur(z), pixel=.6*eyeScale.w*z/float(dimsSppBounces.y);
  float s2=width*width+blur*blur+pixel*pixel, s=sqrt(s2);
  vec3 dir=up/span;
  float along=-dot(wp,dir);
  vec3 off=wp+dir*along;
  float part=bell(along/s)-bell((along-span)/s);
  return vec2(length(u)/span*part*exp(-.5*dot(off,off)/s2)/(2.5066*s),z);
}
vec3 flameBody(float u,float x) {
  float core=sqrt(max(0.,1.-x*x));
  float body=smoothstep(.10,.46,u)*(1.-.45*smoothstep(.72,1.,u));
  vec3 warm=mix(vec3(1.,.24,.025),vec3(1.,.52,.135),core*(1.-.55*smoothstep(.5,1.,u)));
  vec3 blue=vec3(.045,.13,.62)*.16*(1.-smoothstep(.06,.34,u))*(.35+x*x);
  // Thin fuel-rich vapour near the wick is almost clear.
  vec3 low=vec3(.62,.19,.05)*.10*(1.-smoothstep(.2,.5,u))*core;
  return warm*body*pow(core,.75)+blue+low;
}
vec4 cameraAir(vec3 eye,vec3 ray,float reach,float sec,out float depth) {
  depth=reach;
  vec4 head=airSample(0), room=airSample(1), hot=airSample(2);
  float density=airSample(3).x;
  int slices=int(head.x), knots=int(head.y), sparks=int(head.z);
  const int base=4;
  vec3 light=vec3(0.);
  // Smoke first. The flame shines through it.
  float tau=0.; vec3 scatter=vec3(0.);
  int smokeAt=base+slices, amountAt=smokeAt+knots;
  for (int i=0;i<knots-1;i++) {
    float m0=airSample(amountAt+(i>>2))[i&3], m1=airSample(amountAt+((i+1)>>2))[(i+1)&3];
    if (m0<=0. || m1<=0.) continue;
    vec4 a=airSample(smokeAt+i), b=airSample(smokeAt+i+1);
    float r=.5*(a.w+b.w);
    vec2 hit=softLine(eye,ray,a.xyz,b.xyz,r);
    if (hit.y<=0. || hit.y>=reach) continue;
    float add=.5*(m0*a.w*a.w+m1*b.w*b.w)*hit.x*density*2000.;
    if (add<1e-6) continue;
    vec3 toFlame=hot.xyz-.5*(a.xyz+b.xyz);
    vec3 glow=vec3(1.,.55,.22)*(hot.w*.0016/(dot(toFlame,toFlame)+.0004));
    tau+=add; scatter+=add*(room.rgb+glow);
  }
  float cover=1.-exp(-tau);
  light+=scatter*(tau>1e-6 ? cover/tau : 1.);
  if (hot.w>0.) {
    // A crisp body where the lens is sharp, a soft one where it is not.
    float widest=1e-6, best=1e9, at=0., z=0.;
    vec3 soft=vec3(0.);
    float total=float(slices-1);
    for (int i=0;i<slices-1;i++) {
      vec4 a=airSample(base+i), b=airSample(base+i+1);
      if (a.w<=0. && b.w<=0.) continue;
      widest=max(widest,a.w);
      vec3 q=nearLine(eye,ray,a.xyz,b.xyz);
      float x=q.y/max(mix(a.w,b.w,q.x),2e-5);
      if (x<best) { best=x; at=(float(i)+q.x)/total; z=q.z; }
      float r=.5*(a.w+b.w);
      vec2 column=softLine(eye,ray,a.xyz,b.xyz,r*.52);
      if (column.y<reach) soft+=flameBody((float(i)+.5)/total,.45)*(column.x*r*3.6); // A clipped source keeps its energy when it spreads.
    }
    vec3 body=vec3(0.);
    if (best<1. && z<reach) body=flameBody(at,best)*(1.-smoothstep(.9,1.,best));
    float blur=lensBlur(dot(hot.xyz-eye,ray));
    light+=mix(body,soft,smoothstep(.12,.6,blur/widest))*head.w;
    // Light scattered in the lens and the eye around a bright point.
    vec3 w=hot.xyz-eye;
    float zc=dot(w,ray), off=length(w-ray*zc)/max(zc,1e-3);
    if (zc>0. && zc<reach+.02)
      light+=vec3(1.,.50,.19)*(hot.w*head.w*2.2e-6/(off*off+3.5e-4)*zc*zc/(zc*zc+.02));
  }
  int sparkAt=amountAt+((knots+3)>>2);
  for (int i=0;i<sparks;i++) {
    vec4 a=airSample(sparkAt+2*i), b=airSample(sparkAt+2*i+1);
    vec2 hit=softLine(eye,ray,a.xyz,b.xyz+vec3(0.,1e-5,0.),a.w);
    if (hit.y>0. && hit.y<reach) light+=mix(vec3(1.,.28,.05),vec3(1.,.72,.38),b.w)*(b.w*hit.x*a.w*30.);
  }
  return vec4(light,cover);
}
"""
