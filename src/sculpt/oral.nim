## Development cast. Bind a permanent anterior arcade from neutral landmarks.
## Dimensions below are millimetres in the lip seam frame, +Z toward the lens.
when defined(sculptProduction):
  {.error: "Dental identity requires the development channel".}
import std/math
import ./acting, ./dentition
from ./motion import variation, draw
from ./surface import material,dualSurface,withSurface

type
  Kind = enum central,lateral,canine
  Profile = tuple[width,height,depth,step,cusp,roundness:float32]
  Arch = object
    crowns:array[6,Mesh]
    shades:array[6,Finish]
    gum:Mesh
  DentalRig* = ref object
    bite:Bite
    scale:float32
    upper,lower:Arch
    gingiva,muscle:Finish

const
  upperShapes:array[Kind,Profile]=[
    (8.5'f32,10.6'f32,5.2'f32,0'f32,0.12'f32,0.55'f32),
    (6.5'f32,9.3'f32,5.0'f32,0.94'f32,0.43'f32,0.69'f32),
    (5.9'f32,10.3'f32,6.0'f32,1.47'f32,1.84'f32,0.86'f32)]
  lowerShapes:array[Kind,Profile]=[
    (5.6'f32,8.8'f32,4.0'f32,0'f32,0.08'f32,0.58'f32),
    (5.9'f32,9.0'f32,4.2'f32,0.15'f32,0.25'f32,0.64'f32),
    (6.3'f32,9.8'f32,5.2'f32,0.02'f32,1.62'f32,0.82'f32)]
static:
  for row in [upperShapes,lowerShapes]:
    for p in row:
      doAssert p.width>0 and p.depth>0 and p.height>p.cusp+p.step
      doAssert p.roundness>0 and p.roundness<=1
    doAssert row[canine].cusp>row[lateral].cusp

dualSurface edge:
  # The thin rim has less dentin behind it than the neck.
  let thin=1-ease(0.08,0.29,v)
  let neck=ease(0.45,0.84,v)
  opacity=opacity*(1-0.105*thin)
  sss=sss+0.17*thin
  red=red*(1-0.10*thin)
  green=green*(1-0.055*neck)
  blue=blue*(1+0.08*thin-0.18*neck)
  let flank=ease(0.006,0.022,abs(x))
  let light=(1-0.22*thin-0.24*neck)*(1-0.54*flank)*(0.62+0.38*facing)
  emitRed=emitRed*light
  emitGreen=emitGreen*light
  emitBlue=emitBlue*light

material papillae:
  base:
    metal=0
    roughness=0.43
    coat=0.22
    coatRoughness=0.20
    sss=0.28
    sssRadius=vec3(0.0015,0.0006,0.00035)
    glow=vec3(0.032,0.010,0.009)
  paired:
    # Material-space detail follows articulation on both rendering paths.
    let throat=ease(0.57,0.97,v)
    let centre=1-ease(0.003,0.016,abs(x))
    let angle=6.283185307*u
    let grain=noise(cos(angle)*54,sin(angle)*54,v*108)*0.5
    let relief=grain*(1-ease(0.00018,0.00055,pixelSpan))
    let furrow=exp(-x*x*220000)
    let bounce=(0.18+0.82*throat)*(0.33+0.67*centre)*(0.45+0.55*facing)
    let scatter=bounce*(1+0.54*relief-0.24*furrow)
    emitRed=emitRed*scatter
    emitGreen=emitGreen*scatter
    emitBlue=emitBlue*scatter
    roughness=roughness+0.11*relief
    let texture=1+0.36*relief-0.19*furrow
    red=red*texture
    green=green*texture
    blue=blue*texture

func mm(x,y,z:float32):Point[Local] = localPoint(x*0.001,y*0.001,z*0.001)
func signedPower(x,n:float32):float32 = copySign(pow(abs(x),n),x)

proc bindArch(rig:DentalRig,key:uint32,upper:static bool,age,tone,shift,breadth:float32):Arch =
  # Specialize both arches from a single surface definition. U winds the
  # perimeter, V runs from the cutting edge to the buried end of the crown.
  const
    row=when upper:upperShapes else:lowerShapes
    sign=when upper:1'f32 else: -1'f32
    front=when upper: -2.75'f32 else: -8.25'f32
    offset=when upper:0 else:6
    base=when upper: -1.90'f32 else: -0.97'f32
  let scale=rig.scale
  let arch=variation(key,20+offset)
  let gap=arch.draw(0,0.005,0.16)
  let line=base+sign*(age*0.76+arch.draw(1,-0.32,0.24))
  let curve=arch.draw(2,0.016,0.020)
  let ratio=arch.draw(3,-0.055,0.065)
  let rake=arch.draw(4,-0.024,0.024)
  var centres,halves,necks:array[6,float32]
  for side in [-1,1]:
    var cursor=gap*0.5
    for kind,p in row:
      let i=if side<0:2-ord(kind) else:3+ord(kind)
      let r=variation(key,i+offset)
      let width=p.width*breadth*r.draw(0,0.968,1.032)*(if kind==central:1+ratio else:1-ratio)
      let centre=shift+side.float32*(cursor+width*0.5)
      let half=0.5*width
      cursor+=width+r.draw(1,0.015,0.085)
      let depth=p.depth*r.draw(2,0.94,1.05)
      let height=p.height*r.draw(3,0.975,1.04)-age*0.68
      let incisal=line+sign*(p.step+r.draw(4,-0.32,0.32))+centre*rake
      let twist=r.draw(5,-0.105,0.105)
      let crowd=r.draw(6,-0.28,0.29)
      let cusp=p.cusp*(1-0.48*age)
      let cant=r.draw(7,-0.079,0.079)
      let tint=tone*r.draw(8,0.97,1.025)*(if kind==canine:0.91'f32 else:1'f32)
      let warmth=age+(if kind==canine:0.24'f32 else:0'f32)
      let dye=vec3(0.47,0.409-0.059*warmth,0.333-0.092*warmth)*tint
      result.shades[i]=enamel(dye,0,0.34+0.045*age,coat=0.12,coatRoughness=0.19,
        sss=0.23,sssRadius=vec3(0.0012,0.00083,0.00051),
        glow=vec3(dye[0]*0.083,dye[1]*0.072,dye[2]*0.063)).withSurface(edge)
      centres[i]=centre
      halves[i]=half
      necks[i]=incisal+sign*(height-2.1)
      result.crowns[i]=patch(32,20,proc(u,v:float32):Point[Local] =
        let a=2*PI.float32*u
        let h=0.5'f32-0.5'f32*cos(PI.float32*v)
        let radial=if v==0 or v==1:0'f32 else:pow(sin(PI.float32*v),0.038'f32)
        let w=signedPower(cos(a),p.roundness)*radial
        let f= -sign*signedPower(sin(a),p.roundness)*radial
        let dx=half*w*(1-0.075*h*h-0.085*max(0'f32,-f))
        let x=centre+dx
        let lobes=0.085*(1-age)*cos(3*PI.float32*w)
        let rise=(cusp*w*w+0.64*w*w*w*w+lobes)*(1-h)
        let y=incisal+sign*(height*h+rise)+cant*dx
        # Roll the facial surface toward both contacts and under the edge.
        let convex=0.58*w*w+0.48*(1-ease(0,0.26,h))
        let z=front-curve*x*x+crowd+twist*dx-convex-depth*(0.50-0.5*f)*(0.41+0.59*ease(0,0.48,h))
        mm(x*scale,y*scale,z*scale),true)
  let span=max(abs(centres[0])+halves[0],abs(centres[5])+halves[5])
  result.gum=patch(20,64,proc(u,v:float32):Point[Local] =
    let x=(2*v-1)*span
    var k=0
    for i in 1..5:
      if abs(x-centres[i])<abs(x-centres[k]):k=i
    let t=min(1'f32,abs(x-centres[k])/halves[k])
    let a=2*PI.float32*u
    let y=necks[k]+sign*(3.8-1.58*t*t+4.3*cos(a))
    let z=front-curve*x*x-2.6+sign*3.0*sin(a)
    mm(x*scale,y*scale,z*scale),true)

proc bindDentition*(role:Performer,bite:Bite):DentalRig =
  bite.validateBite()
  let key=role.identityKey
  let r=variation(key,31)
  let fit=role.anatomy
  let age=if fit==nil:0.4'f32 else:fit.maturity
  let width=if fit==nil:0.05'f32 else:fit.side[1].seam[5][0]-fit.side[0].seam[5][0]
  let breadth=clamp(1+(width-0.05)*3,0.95'f32,1.05'f32)
  let tone=r.draw(0,0.9,1.04)*(1-0.11*age)
  let shift=r.draw(1,-0.48,0.48)
  result=DentalRig(bite:bite,scale:bite.width/0.036)
  result.upper=result.bindArch(key,true,age,tone,shift,breadth)
  result.lower=result.bindArch(key,false,age,tone,shift+r.draw(2,-0.4,0.4),breadth)
  let blush=r.draw(3,0.78,1.06)
  result.gingiva=enamel(vec3(0.34,0.085,0.065)*blush,0,0.4,coat=0.24,
    sss=0.31,sssRadius=vec3(0.0018,0.0007,0.0004),glow=vec3(0.019,0.005,0.004))
  result.muscle=papillae(albedo=vec3(0.155,0.030,0.026)*blush)

proc tongueMesh(rig:DentalRig,jaw:float32,pose:TonguePose):Mesh =
  for value in fields(pose):
    if not (value>=0 and value<=1):raise newException(ValueError,"Tongue controls must be in [0,1]")
  let scale=rig.scale
  patch(32,28,proc(u,v:float32):Point[Local] =
    let a=2*PI.float32*u
    let r=if v==0 or v==1:0'f32 else:sin(PI.float32*v)
    let t=0.5'f32-0.5'f32*cos(PI.float32*v)
    let x=18*r*cos(a)*(1-0.24*t)
    let tip=ease(0.76,1,t)
    let blade=ease(0.38,0.78,t)*(1-tip)
    let rear=1-tip-blade
    let lift=tip*pose.tip*10+blade*pose.blade*5+rear*pose.back*6
    let groove=0.86*max(0'f32,sin(a))*r*exp(-x*x/7)
    let y= -7.9+8.1*signedPower(r*sin(a),0.73)+lift-groove+jaw*(13+tip*pose.tip*6)
    let z= -46+t*(28.5+4.1*pose.advance)
    mm(x*scale,y*scale,z*scale),true)

proc addDentition*(art:var Sculpture,site:Mount,rig:DentalRig,pose:Expression,
                   hinge=identity[Local,Local](),tongue=TonguePose()) =
  let drive=pose.resolveExpression
  let jaw=drive[partLips]
  let (mouth,lower)=dentalMounts(site,rig.bite,jaw,hinge)
  let muscle=rig.tongueMesh(jaw,tongue)
  for i in 0..5:
    art.put(mouth,"upper" & $i,rig.upper.crowns[i],rig.upper.shades[i].shelteredEnamel(drive,i,true))
    art.put(lower,"lower" & $i,rig.lower.crowns[i],rig.lower.shades[i].shelteredEnamel(drive,i,false))
  art.put(mouth,"gingiva",rig.upper.gum,rig.gingiva)
  art.put(lower,"gingiva",rig.lower.gum,rig.gingiva)
  art.put(lower,"tongue",muscle,rig.muscle)
  art.addOralVault(mouth,rig.bite,jaw)
