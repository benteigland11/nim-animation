## Shared rail shot, boot cues and barycentric sliding velocity.
import sculpt/[cinema,dynamics,foley,surface]
import ./launch, ./square

type MarketView* = tuple[eye,aim:Point[World],focus:float32]
proc opening*(scarf:Drape,t:Tick,f:ParticleFrame):MarketView =
  let s=motionTick(t).clock
  let outwards=ease(0,1.25,s)
  let turn=ease(0.38,1.19,s)
  let follow=ease(0.9,1.636,s)
  var anchor=vec3(0,0,0)
  for i in 0..6:
    anchor=anchor+scarf.sheet.pointAt(f,0.335+0.055*i.float32,0.5).rawVec3*(1.0/7)
  let at=lerp(vec3(-0.063-0.046*turn,1.186+0.43*turn,-0.07),anchor+vec3(0,0.065,0),follow)
  let shift=vec3(-0.913+0.493*outwards,1.216-0.15*turn,3.216-0.859*outwards)
  let eye=lerp(shift,anchor+vec3(-0.95,-0.24,1.54),follow)
  let axis=unit(at-eye)
  (Point[World](eye),Point[World](at),dot(anchor-eye,axis))

proc feet*(stage:var SoundStage,scarf:Drape,duration:int,view:proc(t:Tick,f:ParticleFrame):MarketView,
           offset=vec3(0,0,0)):float32 =
  ## Test transitions on the sample clock, including those between cloth steps.
  var planted:array[2,Point[World]]
  var down:array[2,bool]
  for i in 0..<duration:
    let t=Tick(i)
    let now=motionTick(t)
    let a=traveller(now,offset)
    for k,leg in a.pose.legs:
      if leg.planted:
        let foot=Point[World](apply(a.site,Point[Local](leg.ankle-vec3(0,0.083,0))).rawVec3)
        if not down[k]:
          planted[k]=foot
          if i>0:
            let approach=traveller(Tick(int64(now)-dt),offset).pose.legs[k]
            let speed=max(0'f32,approach.ankle[1]-0.083)*(48000.0/dt)
            let cam=view(t,scarf.sim.sample(now))
            # Effective striking mass of the boot and foot, in kg.
            stage.impact("step",t,1.35*speed,listener(cam.eye,cam.aim),foot)
        result=max(result,length(foot-planted[k]))
      down[k]=leg.planted

proc railContact*(sim:Simulation,f:ParticleFrame,source:var Vec3):tuple[count:int,speed:float32] =
  var hits:seq[FaceHit]
  for h in sim.faceHits(f,0.00001):
    if h.obstacle<pegs:hits.add h
  var slip=0'f32
  if hits.len>0:
    source=vec3(0,0,0)
    let weight=1'f32/hits.len.float32
    for h in hits:
      var velocity=vec3(0,0,0)
      for j,id in h.particles:
        velocity=velocity+f.velocities[int(id)].rawVec3*h.weights[j]
      slip+=length(velocity-h.normal*dot(velocity,h.normal))*weight
      source=source+h.point.rawVec3*weight
  (hits.len,slip)
