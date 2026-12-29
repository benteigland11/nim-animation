## Handwoven willow. Origin at the base centre, opening toward +Y. Units are metres.
import std/math
import ./surface, ./motion
import ../../cg/modeling_basket_weave_nim/src/basket_weave_lib
export surface, motion

proc fibre(p:ShadingPoint,r:var SurfaceResponse) {.raises:[].} =
  let streak = valueNoise3(vec3(74*p.u,23*p.v,0),38)
  let split = valueNoise3(vec3(212*p.u,47*p.v,0),60)
  let stain = valueNoise3(p.local.rawVec3*49,5)
  r.dye = r.dye*(0.87+0.21*streak+0.18*split+0.27*stain)
  r.roughness = 0.58+0.22*split

proc basket*(art:var Sculpture, parent:Mount, foot, lip, height:Metres,
             rows=24, stakes=48, seed=15'u32, stripe=vec3(0.046,0.113,0.094)) =
  ## The sides are individual flattened courses, stakes and rim lashings.
  ## The covered floor is an opaque disk. The crossed reeds are decorative.
  let h = height.toFloat32
  let b = foot.toFloat32
  let rim = lip.toFloat32
  if rows notin 3..256 or stakes notin 6..256:raise newException(ValueError,"Invalid strand count")
  let step = h/rows.float32
  let wire = min(step*0.26'f32,min(b,rim)*0.24'f32*sin(PI.float32/stakes.float32))
  let wraps = stakes*3
  let l = loom(b,rim,h,stakes,rows,wire,wire,0.14*wire,0.19,wraps)
  let straw = vec3(0.44,0.247,0.103)
  let wash = enamel(straw,0,0.59,sheen=0.07).coated(shader=fibre)
  let floor = revolve(@[(0'f32,0'f32),(b,0'f32),(b,wire*2),(0'f32,wire*2)],80)
  art.put(parent,"floor",floor,wash)
  for kind in Band:
    for i in 0..<l.count(kind):
      let item = variation(seed,i+ord(kind)*1000)
      let shade = if kind==course and (i in 3..4 or i==rows-5):stripe else:straw
      let color = shade*item.draw(1,0.55,1.45)
      let reed = enamel(color,0,0.56,sheen=0.045).coated(shader=fibre)
      let path:Curve = proc(t:float32):Point[Local] =
        let p = l.centre(kind,i,t)
        localPoint(p[0].float32,p[1].float32,p[2].float32)
      case kind
      of course:
        let width = item.draw(4,0.36,0.47)*step
        let mesh = patch(stakes*8,8,proc(u,v:float32):Point[Local] =
          let p = path(u)
          let a = Turn*u
          let dr = wire*0.5*cos(Turn*v)
          localPoint(p.x+dr*cos(a),p.y+width*sin(Turn*v),p.z-dr*sin(a)),true,true)
        art.put(parent,"weft" & $i,mesh,reed)
      of stake:
        art.put(parent,"stake" & $i,sweep(path,wire,rows*2,7),reed)
      of binding:
        art.put(parent,"lashing",sweep(path,wire*0.68'f32,wraps*10,6),reed)
  for edge in 0..1:
    let y = if edge==0: wire*1.6 else:h
    let r = if edge==0: b else:rim
    art.put(parent,"hem" & $edge,torus(r,wire*1.53,128,9),wash,moveBy(0,y,0))
