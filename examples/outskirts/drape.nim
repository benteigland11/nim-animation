## Fixed camera test. Show the independent support and both sides of one solve.
import std/math
import sculpt/[cinema,tailoring]

const build=TorsoBuild.regular
func turnTest*(t:Tick):TorsoPose =
  # Step into a turn, check the motion, then hold absolutely still.
  let s=int64(t).float32/48000
  let enter=ease(0.23,0.97,s)
  let pivot=ease(1.27,1.79,s)
  let recover=ease(2.13,2.66,s)
  let reach=enter-pivot
  let weight=enter-1.64*pivot+0.64*recover
  result.stance=Stance(turn:0.29*weight,bank: -0.078*weight,incline:0.095*reach,
    arms:[ArmPose(swing:0.28*reach-0.06,bend:0.11+0.19*reach,outward:0.029),
          ArmPose(swing:0.06-0.152*weight,bend:0.12,outward:0.022)])
  result.breath=0.19+0.71*reach
  result.brace=0.38*reach
  let d=result.stance.shift
  result.collar=moveBy(d[0]+0.041*weight,-0.013*reach,d[2])

func grid(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let h=abs(sin(p.v*Turn*drapeRows.float32/2))
  let v=abs(sin(p.u*Turn*drapeCols.float32/2))
  s.dye=s.dye+vec3(0.18,0.38,0.43)*ease(0.14,0.025,min(h,v))
  if p.u<0.002 or p.u>0.998:s.dye=vec3(0.98,0.53,0.12)

func studio(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.111,0.141,0.181)*(1+0.78*d.rawVec3[1])

proc study(rig:DrapeRig,t:Tick):Exposure =
  result=composeShot(t,worldPoint(0,-0.26,3.25),worldPoint(0,-0.409,0))
  result.photograph(lens(90,22,11),metres(3.2))
  result.light.illuminate(sunlight(worldDirection(-0.68,0.59,-0.48),
    vec3(2.18,2.64,3.1),degrees(8)),studio,2)
  result.light.film=fmAgXPunchy
  result.light.exposure=1.21
  result.art.lightPanel(root(),"key",metres(1.04),metres(1.1),
    vec3(6.2,5.7,5.4),moveBy(1.09,0.35,0.93)*yaw(radians(0.74))*pitch(radians(-0.48)))
  let frame=rig.sampleDrape(t)
  let form=patch(drapeCols,drapeRows,proc(u,v:float32):Point[Local]=
    frame.body[int(round(v*drapeRows.float32))*drapeCols+int(round(u*drapeCols.float32))],true)
  result.art.put(root(),"form",form,enamel(vec3(0.024,0.075,0.094),0,0.77).coated(shader=grid),
    moveBy(-0.56,0,0)*yaw(radians(0.17)))
  let p=turnTest(t)
  func motion(at:Tick):Stance=turnTest(at).stance
  let arms=settleSleeves(motion,t,build)
  for i in 0..1:
    let site=root().child("view" & $i,if i==0:identity[Local,Local]()
      else:moveBy(0.635,0,0)*yaw(radians(Turn/2-0.19)))
    result.art.dressTorso(site,uniform,p.breath,p.brace,p.collar,build=build,
      stance=arms,drape=frame)

when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  let args=commandLineParams()
  if args == @["--trace"]:
    # Registered points in the common parent space before display transforms.
    let probe=prepareDrape(uniform,build,turnTest)
    echo "frame,region,body_x_mm,body_y_mm,body_z_mm,cloth_x_mm,cloth_y_mm,cloth_z_mm"
    for n in 0..<84:
      let d=probe.sampleDrape(Tick(n*2000))
      for (label,row,col) in [("chest",12,0),("back",12,drapeCols div 2),
          ("waist",18,0),("hem",22,0)]:
        let i=row*drapeCols+col
        stdout.write n,",",label
        for q in [d.body[i],d.garment[i]]:
          for x in q.rawVec3:stdout.write ",",formatFloat(x*1000,ffDecimal,4)
        stdout.writeLine ""
    quit 0
  if args.len<4:quit "drape --trace | folder width samples workers [frame ...]"
  let width=parseInt(args[1])
  let cfg=take(width,parseInt(args[2]),parseInt(args[3]),height=width*2 div 5)
  createDir(args[0])
  let rig=prepareDrape(uniform,build,turnTest)
  proc shot(t:Tick):Exposure=study(rig,t)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  for n in 0..<84:
    if args.len>4 and $n notin args[4..^1]:continue
    let name=args[0]/align($n,4,'0')
    let picture=expose(shot,n,cfg,finish=clean)
    picture.writeFrame(name)
    echo name
