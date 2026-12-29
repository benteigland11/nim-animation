## Static wool ball for a basket or tabletop. Radius and centre in mount space.
import std/math
import ./groom, ./motion, ./surface
import ../../cg/modeling_spherical_winding_nim/src/spherical_winding_lib
export groom, motion, surface

func nap(p:ShadingPoint,r:var SurfaceResponse) {.raises:[].} =
  let fibre=valueNoise3(p.local.rawVec3*914,318)
  let fleck=valueNoise3(p.local.rawVec3*137,11)
  r.dye=r.dye*(0.62+0.52*p.varying[0]+0.23*fibre+0.22*fleck)
  r.roughness=0.77+0.11*fibre
  r.sheen=0.26+0.19*p.varying[2]

proc yarnBall*(art:var Sculpture,site:Mount,radius:Metres,dye:Vec3,seed=13'u32,
               layers=12,turns=9,fuzz=700) =
  ## Strands overlap like compressed wool. This is a surface groom, so the
  ## inner windings and transitions between bands are hidden in a solid core.
  let r=radius.toFloat32
  if not (r>=0.005 and r<=1 and isFinite(dye) and min(dye[0],min(dye[1],dye[2]))>=0 and
          layers in 2..32 and turns in 3..36 and fuzz in 0..20000):
    raise newException(ValueError,"Invalid wool ball dimensions or colour")
  let mat=enamel(dye,0,0.79,sheen=0.3).coated(shader=nap)
  let thread=0.244'f32*r/turns.float32
  var yarn:seq[Strand]
  # A nearly pole-to-pole underlayer fills the windows between crossed bands.
  let base=r*0.889
  let rows=int(PI*base.float64/(1.92*thread.float64))
  let spiral=winding(base,PI*base.float64/(rows+1).float64,rows)
  var wrap=Strand(rRoot:thread,rTip:thread,strandId:0.4,exposure:0.18)
  for j in 0..rows*96:
    let p=spiral.sample(j.float64/(rows*96).float64).center
    wrap.points.add vec3(p[0].float32,p[1].float32,p[2].float32)
  yarn.add wrap
  for i in 0..<layers:
    let v=variation(seed,i)
    let level=i.float32/(layers-1).float32
    let rad=r*(0.903+0.097*level)-thread
    let rot=yaw(radians(2.39996*i.float32))*roll(radians(v.draw(1,0.38,1.72)))
    let course=winding(rad,thread*1.89,turns,v.draw(2,0,360))
    let count=turns*104
    for k in 0..1:
      var s=Strand(rRoot:thread*0.665,rTip:thread*0.665,strandId:v.draw(5+k.uint32),
        exposure:level)
      for j in 0..count:
        let u=j.float64/count.float64
        let a=180*k.float64+u*turns.float64*360*15
        let p=course.ply(u,thread*0.355,a)
        s.points.add apply(rot,localPoint(p[0].float32,p[1].float32,p[2].float32)).rawVec3
      yarn.add s
    for j in countup(i,fuzz-1,layers):
      let f=variation(seed xor 2324'u32,j)
      let span=f.draw(2,0.015,0.046)/turns.float32
      let start=f.draw(1,0,1-span)
      let lift=f.draw(3,0.83,2.37)
      var hair=Strand(rRoot:max(0.000065'f32,thread*0.072),rTip:0.00005,
        strandId:f.draw(4,0.45,1),exposure:1)
      for k in 0..4:
        let t=k.float32/4
        let p=course.ply(start+t*span,thread*(0.39+lift*sin(t*2.72)),f.draw(6,-60,60)+t*42)
        hair.points.add apply(rot,localPoint(p[0].float32,p[1].float32,p[2].float32)).rawVec3
      yarn.add hair
  art.put(site,"core",ball(r*0.884,40,28),enamel(dye*0.53,0,0.88,sheen=0.16))
  art.put(site,"winding",buildCurveMesh(yarn),mat)
