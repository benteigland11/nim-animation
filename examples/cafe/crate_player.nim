## Included by crate. Both studies use identical optics and lighting.
import std/[os,strutils,math]
import sculpt/[cinema,finalrender,gpu_interior,interior]
import ./counter

let
  wood=oiledWalnutWood()
  iron=forgedSteelBracket()
  brass=agedCafeBrass()
  paint=enamel(vec3(0.023,0.122,0.158),0.26,0.36)
  mahogany=darkWalnutTrim()
  barMesh=blockMesh(bevel=metres(0.012))
  rod=revolve(@[(0'f32,-0.087'f32),(0.016,-0.087),(0.016,0.087),(0.0,0.087)],48)
  stud=ball(0.0045,14,8)
proc bar(a:var Sculpture,site:Mount,name:string,mat:Finish,x,y,z,w,h,d:float32)=
  a.put(site,name,barMesh,mat,moveBy(x,y,z)*stretch(w,h,d))

let workshop=staticSet(a):
  let base=root().child("kitchen",identity[Local,Local]())
  a.barRoom(base.child("pass",moveBy(-0.48,1.50,-2.28)))
  a.bar(base,"wall",limewash(),0,1.6,-3.86,9,4,0.08)
  a.bar(base,"floor",wood,0,-0.03,0,10,0.06,10)
  a.bar(base,"counter",wood,0,counterTop-0.033,0.715,3,0.066,0.824)
  a.bar(base,"facade",mahogany,0,0.405,0.77,3,0.81,0.59)
  a.bar(base,"trim",brass,0,0.821,1.127,3,0.005,0.002)
  a.breakfast(base.child("order",moveBy(0.679,counterTop,0.63)))
  a.lightPanel(base,"key",metres(1.3),metres(1.1),vec3(3.6,3.2,2.72),
    moveBy(1.68,2,0.53)*yaw(radians(-1.66)))
  a.lightPanel(base,"edge",metres(1.1),metres(0.45),vec3(5.2,4.1,2.9),
    moveBy(-0.45,2.62,-0.96)*pitch(radians(0.71)))

proc parcel(a:var Sculpture,p:HandlingPose) =
  let site=root().child("parcel",translation[Local,Local](p.center))
  a.bar(site,"chest",paint,0,-0.034,0,0.224,0.272,0.234)
  a.bar(site,"lid",mahogany,0,0.112,0,0.246,0.020,0.236)
  a.bar(site,"trim",brass,0,0.10,0,0.242,0.005,0.235)
  a.bar(site,"seal",brass,0,0.077,0.121,0.035,0.069,0.009)
  a.bar(site,"latch",iron,0,0.061,0.127,0.023,0.016,0.011)
  a.bar(site,"plate",brass,0,-0.047,0.118,0.090,0.037,0.003)
  a.bar(site,"inset",mahogany,0,-0.047,0.121,0.081,0.026,0.003)
  for i in -1..1:
    a.put(site,"roast" & $i,stud,brass,moveBy(0.018*i.float32,-0.047,0.123)*roll(radians(-0.44))*stretch(1,1.82,0.45))
  for side in [-1'f32,1'f32]:
    let handle=site.child("handle" & $side,moveBy(goods.handleAt(vec3(0,0,0),side>0)[0],0,0))
    a.put(handle,"grip",rod,brass)
    a.bar(site,"rail" & $side,iron,side*0.098,-0.034,0.118,0.018,0.269,0.006)
    for j in [-1'f32,1'f32]:
      a.bar(handle,"mount" & $j,iron,-side*0.034,j*0.09,0,0.103,0.018,0.044)
      a.put(site,"stud" & $side & $j,stud,brass,moveBy(side*0.098,j*0.112-0.034,0.122))

proc run() =
  if paramCount()!=3:quit "crate slide|lift check|proof|film DIRECTORY"
  let mode=parseEnum[HandlingKind](paramStr(1))
  let m=delivery(mode)
  let dest=paramStr(3)
  let rig=rehearse(m)
  proc shot(t:Tick):Exposure =
    let p=m.action(t)
    let eye=worldPoint(0.74,1.53,2.63)
    let aim=worldPoint(0,1.272,0.23)
    result=composeShot(t,eye,aim)
    result.photograph(lens(50,24,8),metres(length((eye-aim).rawVec3)),samplePupilOnce=true)
    result.light.illuminate(sunlight(worldDirection(-0.92,0.63,0.59),vec3(3.65,3.21,2.73),degrees(7)),morningDaylight,2)
    result.light.film=fmAgXPunchy
    result.light.exposure=1.16
    result.art.placeSet(workshop)
    if mode==HandlingKind.lift:
      result.art.bar(root(),"riser",honedMarbleBar(),0.285,counterTop+0.035,0.537,0.563,0.070,0.40)
    result.art.parcel(p)
    let who=root().child("worker",p.body.placement)
    result.art.dressWalker(who,carrier,t,rig,showHands=false)
    result.art.loadHands(who,p,carrier.handSkin)
  let device=getEnv("SCULPT_GPU","7900 XTX")
  let preset=take(480,4,12,height=270).finalRender
  case paramStr(2)
  of "check":
    for n in 0..<lengthFrames:
      let t=Tick(n*2000)
      let p=m.action(t)
      let body=lowerBody(p.body,rig.sampleDrape(t),rig.tissue.sampleLegs(t))
      discard rig.pants.dressedLegs(body,t)
    echo "PASS wardrobe ",mode
  of "proof":
    for f in [9,12,15,18,23,56,96]:
      let view:Composition=shot
      @[view].renderGpuSurvey(dest / $f,f,device,preset,extraMaterialGlsl=interiorGlsl,shaderBindings=interiorBindings())
  of "film":
    edit(shot).renderGpuFinal(dest,0,lengthFrames,device,preset,
      extraMaterialGlsl=interiorGlsl,shaderBindings=interiorBindings(),pipeline=true,overlap=true)
  else:quit "Unknown mode"
run()
