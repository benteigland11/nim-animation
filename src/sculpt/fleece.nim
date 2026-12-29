## A loose sheaf in a mount's XZ plane. Unbent fibres extend toward +Y.
import std/math
import ./groom, ./motion, ./surface
import ../../cg/modeling_crimped_tuft_nim/src/crimped_tuft_lib
export groom, motion, surface

type
  Staple = object
    shape:Tuft
    root:Vec3
    bendX,bendZ,give:float32
    seed:uint32
  Fleece* = object
    locks:seq[Staple]
    fibres:int
    strandRadius:float32

func cardWool*(radius,length:Metres,seed=1'u32,locks=42,fibres=160,
               strandRadius=metres(0.00048),steps:static[int]=20):Fleece =
  ## Bind a clumped, feathered hemisphere once. Give the outer locks more
  ## droop and the long guard hairs more room to separate near their tips.
  static:doAssert steps in 16..96, "Wool needs 16..96 segments to resolve the crimp"
  let r=radius.toFloat32
  let h=length.toFloat32
  let w=strandRadius.toFloat32
  if not (r>=0.001 and r<=5 and h>=0.001 and h<=5 and w>=0.00005 and
          w<min(r,h)*0.1 and locks in 1..4096 and fibres in 1..8192 and
          locks*fibres<=2000000 div steps):
    raise newException(ValueError,"Invalid fleece dimensions or curve budget")
  result.strandRadius=w
  result.fibres=fibres
  let patch=r*min(0.38'f32,0.86/sqrt(locks.float32))
  for i in 0..<locks:
    let v=variation(seed,i)
    let u=sqrt((i.float32+v.draw(0))/locks.float32)
    let angle=2.3999632*i.float32+v.draw(1,-0.094,0.094)
    let radial=vec3(cos(angle),0,sin(angle))
    let extent=h*v.draw(2,0.72,1.23)*(1-0.22*u*u)
    let arch=v.draw(3,39,117)*u
    let shape=tuft(extent*1000,patch*1000,v.draw(4,1.7,3.1),
      v.draw(5,0.117,0.36),v.draw(6,-7,9),steps)
    result.locks.add Staple(shape:shape,root:radial*((r-patch)*u),
      bendX:radial[0]*arch+v.draw(7,-21,21),bendZ:radial[2]*arch+v.draw(8,-21,21),
      give:v.draw(9,0.61,1.27),seed:seed+uint32(i)*0x9e3779b9'u32)

proc winnow*(wool:Fleece,x=degrees(0),z=degrees(0)):Mesh =
  ## Add two angular deflections in mount space. Reevaluate from rest on
  ## each call so arbitrary shutter and seek order preserve root identity.
  if wool.locks.len==0 or not (abs(x.toFloat32)<=90 and abs(z.toFloat32)<=90):
    raise newException(ValueError,"Expected bound fleece and bends within 90 degrees")
  var hairs=newSeqOfCap[groom.Strand](wool.locks.len*wool.fibres)
  for lock in wool.locks:
    for v in scatter(wool.fibres,lock.seed):
      let lengthScale=v.draw(0,0.74,1.22)
      let free=lengthScale*lock.give
      let r=wool.strandRadius*v.draw(1,0.46,1.38)
      var strand=groom.Strand(rRoot:r,rTip:r*0.18,strandId:v.draw(2),exposure:lengthScale*0.78)
      let line=lock.shape.fibre(sqrt(v.draw(3)),v.draw(4,0,360),v.draw(5,0,360),lengthScale,
        lock.bendX+v.draw(6,-8,8)+free*x.toFloat32,
        lock.bendZ+v.draw(7,-8,8)+free*z.toFloat32)
      for p in line:
        strand.points.add lock.root+vec3(p[0].float32,p[1].float32,p[2].float32)*0.001
      hairs.add move(strand)
  buildCurveMesh(hairs)

func stapleShade(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let tint=0.53+0.38*p.varying[0]+0.22*p.varying[1]
  s.dye=s.dye*tint
  s.sheen=0.19+0.29*p.varying[2]

func fleeceFinish*(dye:Vec3):Finish =
  enamel(dye,0,0.83,sheen=0.35).backlit(0.61).coated(shader=stapleShade)
