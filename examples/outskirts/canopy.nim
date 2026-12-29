## A small stand along the embankment. Wind enters at the branch junctions.
import std/math
import ./basin

func vein(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let v = p.v
  let u = p.u
  let center = abs(u-0.5'f32)
  let rib = ease(0.066,0,center)
  let line = ease(0.83,1,sin((v-center*0.28)*52))
  let tint = s.dye*(0.8+0.33*noise3(p.local.rawVec3*24)+0.32*line+0.68*rib)
  s.dye = tint
  s.emission = tint*(0.29+0.67*p.facing+0.56*v)

let
  bark = enamel(vec3(0.049,0.027,0.015),0,0.93)
  leafMesh = patch(2,5,proc(u,v:float32):Point[Local]=
    localPoint((u-0.5)*0.56*(0.014+sin(v*Turn*0.5)),v,0.26*v*v+0.15*abs(u-0.5)*sin(v*Turn*0.5)))
  pigments = [vec3(0.125,0.119,0.022),vec3(0.157,0.061,0.017),vec3(0.162,0.026,0.015),
              vec3(0.073,0.065,0.019),vec3(0.189,0.106,0.015),vec3(0.052,0.071,0.016)]
proc crown*(art:var Sculpture,name:string,base:Vec3,scale:float32,seed:uint32,t:Tick,limbs:int) =
  let tree = root().child(name,moveBy(base[0],base[1],base[2])*stretch(scale,scale,scale))
  let time = secs(t)
  let trunk = sweep(proc(u:float32):Point[Local] = localPoint(0.061*sin(4*u),u*2.2-2.1,0.042*sin(5*u)),
    proc(u:float32):float32 = 0.093-0.064*u,10,7)
  assembly art,tree:
    part "bole",trunk,bark
  for b in scatter(limbs,seed):
    let h = b.draw(1,-0.84,0.054)
    let angle = b.draw(2)*Turn
    let reach = b.draw(3,0.36,1.19)
    let height = b.draw(4,0.46,1.11)
    let gust = 0.045*sin(time*1.83+base[0]+angle)+0.022*cos(3.4*time+angle*3)
    let a = vec3(0.061*sin(4*(h+2.1)/2.2),h,0.042*sin(5*(h+2.1)/2.2))
    let endp = vec3(sin(angle)*reach+gust,h+height,cos(angle)*reach)
    let path = proc(u:float32):Point[Local]=Point[Local](a+(endp-a)*u+
      vec3(0.031*sin(u*7.1),0.071*sin(u*3.14),0.041*sin(u*6.28)))
    let limb = sweep(path,proc(u:float32):float32=0.019*(1-0.83*u),7,5)
    let shoot = tree.child("limb" & $b.index,moveBy(0,0,0))
    assembly art,shoot:
      part "stem",limb,bark
    for s in scatter(9,seed+uint32(b.index*161)):
      let start = path(s.draw(0,0.36,1)).rawVec3
      let axis = s.draw(1)*Turn
      let flex = 0.074*sin(3.7*time+s.draw(2)*6+base[0])
      let ray = vec3(cos(axis)*(0.27+flex),s.draw(3,-0.22,0.31),sin(axis)*0.32)
      let twig = sweep(proc(u:float32):Point[Local]=Point[Local](start+ray*u),0.0041,1,3)
      let fork = shoot.child("shoot" & $s.index,moveBy(0,0,0))
      assembly art,fork:
        part "wood",twig,bark
      for k in scatter(10,seed+uint32(b.index*199+s.index*73)):
        let p = start+ray*k.draw(1,0.05,1.0)
        let size = k.draw(2,0.079,0.151)*(if scale>2:0.73'f32 else:1'f32)
        let hue = int(k.draw(3)*5.99)
        let color = enamel(pigments[hue]*k.draw(4,0.16,0.76),0,0.83).coated(shader=vein)
        let pose = moveBy(p[0],p[1],p[2])*yaw(radians(k.draw(5)*Turn))*
          roll(radians(k.draw(6,0.46,3.23)+flex*3))*pitch(radians(k.draw(7,-0.79,0.79)))*stretch(size,size,size)
        assembly art,fork:
          part "l" & $k.index,leafMesh,color,pose

proc foliage*(art:var Sculpture,t:Tick) =
  art.crown("plum",vec3(-2.41,-0.19,-4.2),1.22,123,t,25)
  art.crown("olive",vec3(2.94,-0.39,-4.46),1.39,251,t,28)
  for i in scatter(9,77):
    let x = (i.index.float32-4)*3.6
    let h = i.draw(1,2.1,2.94)
    art.crown("bank" & $i.index,vec3(x,-6.54-0.56*cos(x),i.draw(2,-32,-23)),h,158+uint32(i.index*12),t,19)
