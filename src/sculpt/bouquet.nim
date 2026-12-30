## A tied bunch of branching stems. Local +Y points up from the tie.
import std/math
import ./groom, ./motion, ./surface
import ../../cg/modeling_phyllotactic_cap_nim/src/phyllotactic_cap_lib
export groom, motion, surface

type
  Spray = object
    leaves,petals,seeds,stems:Mesh
    tip:Point[Local]
    give,hue:float32
  Bouquet* = object
    stalks:seq[Spray]
    leaf,ray,seed:Finish

proc attach(batch,shape:Mesh,axis:Pose,size,tint:float32) =
  # The axis is rigid, so a uniform size preserves the rotated normals.
  let first=batch.vertices.len.int32
  for i,p in shape.vertices:
    batch.vertices.add apply(axis,Point[Local](p.rawVec3*size))
    batch.normals.add Normal[Local](apply(axis,Direction[Local](shape.normals[i].rawVec3)).rawVec3)
    batch.uv.add shape.uv[i]
    batch.varying.add vec3(tint,0,0)
  for face in shape.triangles:
    batch.triangles.add [first+face[0],first+face[1],first+face[2]]

dualSurface tissue:
  let edge = abs(v - 0.5)
  let fold = 1.0 - ease(0.012, 0.065, edge)
  let veins = pow(max(0.0, cos(64.0 * u - 11.0 * edge)), 13.0)
  let fleck = noise(x * 513.0 + 13.7, y * 513.0 - 9.2, z * 513.0 + 5.3)
  let mul = (0.66 + 0.44 * u + 0.13 * veins + 0.35 * fold + 0.19 * fleck) * varyingX
  red = red * mul
  green = green * mul
  blue = blue * mul

proc bunch*(height:Metres,colour:Vec3,seed=19'u32,stems=32,
            rays:static[int]=11,florets:static[int]=17):Bouquet =
  ## Bake the branches and folded petals once. Each stem carries three
  ## heads. The mounting origin is the point of support at the vase neck.
  static:
    doAssert rays in 4..32 and florets in 3..80, "Expected 4..32 rays and 3..80 florets"
  let length=height.toFloat32
  if not (length in 0.05'f32..3'f32 and stems in 1..256 and isFinite(colour) and
      min(colour[0],min(colour[1],colour[2]))>=0):
    raise newException(ValueError,"Invalid bunch size or colour")
  result.ray=enamel(colour,0,0.64,sheen=0.12).backlit(0.42).withSurface(tissue)
  result.seed=enamel(vec3(colour[0]*0.64,colour[1]*0.39,colour[2]*0.21),0,0.81).backlit(0.17).withSurface(tissue)
  result.leaf=enamel(vec3(0.061,0.102,0.021),0,0.68).backlit(0.33).withSurface(tissue)
  let leaf=patch(7,4,proc(u,v:float32):Point[Local]=
    let x=2*v-1
    let w=0.026*(0.03+sin(u*PI))*(1.3-u*0.61)
    localPoint(0.223*u,0.066*sin(3.6*u)-0.062*u*u+w*abs(x)*0.57+0.012*u*x,w*x))
  let petal=patch(4,2,proc(u,v:float32):Point[Local]=
    let x=2*v-1
    let w=0.011*(0.13+sin(2.89*u))
    localPoint(0.009+0.033*u,0.013*u*u+0.006*x*x*u,-w*x))
  let bud=ball(0.00365,5,3)
  for i in 0..<stems:
    let v=variation(seed,i)
    let site=capSite(i,stems,1,0.68,phase=(seed mod 360).float64)
    let angle=degToRad(site.azimuth).float32+v.draw(0,-0.21,0.21)
    let radius=hypot(site.point[0],site.point[2]).float32
    let radial=vec3(cos(angle),0,-sin(angle))
    let side=vec3(-radial[2],0,radial[0])
    let rise=length*(1-0.36*radius*radius)*v.draw(1,0.73,1.19)
    let spread=length*radius*v.draw(2,0.39,0.78)
    let bend=length*v.draw(3,-0.051,0.051)
    func axis(t:float32):Vec3 =
      radial*(0.045*radius*length+spread*t*(0.68+0.32*t))+
        vec3(0,rise*t,0)+side*(bend*sin(4*t))
    var spray=Spray(leaves:Mesh(),petals:Mesh(),seeds:Mesh(),tip:Point[Local](axis(1)),
      give:v.draw(4,0.61,1.24),hue:v.draw(5,0.5,1.48))
    var stalk=Strand(rRoot:0.006*length,rTip:0.0028*length)
    for j in 0..10:stalk.points.add axis(j.float32/10)
    var branches= @[stalk]
    for j in 0..9:
      let b=variation(seed xor 3101,i*10+j)
      let p=axis(0.081+0.079*j.float32)
      let frame=moveBy(p[0],p[1],p[2])*yaw(radians(angle+2.4*j.float32))*
        roll(radians(b.draw(0,-0.12,0.963)))*pitch(radians(b.draw(1,-0.87,0.87)))
      spray.leaves.attach(leaf,frame,length*b.draw(2,0.56,1.12),spray.hue*b.draw(3,0.7,1.36))
    for j in 0..2:
      let b=variation(seed xor 817,i*3+j)
      var tip=axis(1)
      if j>0:
        let base=axis(0.46+0.156*j.float32)
        let offset=side*float32(2*j-3)*length*b.draw(0,0.086,0.198)
        tip=axis(b.draw(1,0.78,0.972))+offset
        branches.add Strand(rRoot:0.0033*length,rTip:0.0026*length,
          points: @[base,(base+tip)*0.5+offset*0.26,tip])
      let frame=moveBy(tip[0],tip[1],tip[2])*yaw(radians(angle+b.draw(2,-1.4,1.4)))*
        roll(radians(-0.75*radius+b.draw(3,-0.66,0.28)))
      let scale=length*b.draw(4,0.69,1.39)
      let dye=b.draw(5,0.66,1.32)
      spray.seeds.attach(bud,frame,scale*3.12,dye)
      for k in 0..<florets:
        let f=capSite(k,florets,12,8)
        let p=f.point
        let spot=frame*moveBy(p[0].float32*scale*0.001,(p[1].float32+6)*scale*0.001,p[2].float32*scale*0.001)
        spray.seeds.attach(bud,spot,scale,dye*1.71)
      for k in 0..<rays:
        let r=variation(seed xor 91,(i*3+j)*rays+k)
        let dir=frame*yaw(radians(Turn*k.float32/rays.float32+r.draw(0,-0.08,0.08)))*
          roll(radians(r.draw(1,-0.67,0.4)))*pitch(radians(r.draw(2,-0.52,0.52)))
        spray.petals.attach(petal,dir,scale*r.draw(3,0.78,1.21),dye*r.draw(4,0.75,1.22))
    spray.stems=buildCurveMesh(branches)
    result.stalks.add spray

func sway(branch:Spray,across,away:Radians):Pose =
  let a=across.toFloat32
  let b=away.toFloat32
  if not (abs(a)<=1 and abs(b)<=1):raise newException(ValueError,"Bunch sway outside ±1 radian")
  pitch(radians(branch.give*b))*roll(radians(-branch.give*a))

func tips*(bundle:Bouquet,across,away:Radians):seq[Point[Local]] =
  ## Positions of the main flower heads, for clearance or rustle cues.
  for branch in bundle.stalks:
    result.add apply(branch.sway(across,away),branch.tip)

proc arrange*(art:var Sculpture,site:Mount,bundle:Bouquet,across,away:Radians) =
  for i,b in bundle.stalks:
    let stem=site.child("spray" & $i,b.sway(across,away))
    art.put(stem,"stalk",b.stems,enamel(vec3(0.094,0.092,0.02)*b.hue,0,0.85))
    art.put(stem,"leaves",b.leaves,bundle.leaf)
    art.put(stem,"seeds",b.seeds,bundle.seed)
    art.put(stem,"petals",b.petals,bundle.ray)
