## Solt's lunge in the actor frame. The same pose drives every pass.
import std/[math,os,strutils]
import sculpt/[cinema,denoise,living,procession]
import ./actions, ./principals, ./passage

let args=commandLineParams()
if args.len<3:quit "flexion DIR form|drive|wool WORKERS [FRAME ...]"
let mode=args[1]
if mode notin ["form","drive","wool"]:quit "Unknown study pass"
let rig=rehearsal(avenSolt)
func path(t:Tick):WalkPose=blocking(avenSolt,t).gait
let passive=if mode=="drive":legPerformance(path,Tick(-14400),Tick(frames*2000),
    rig.style.fittedLegs(legMaterial(driveMm=0))) else:nil
let clay=enamel(vec3(0.29,0.39,0.42),0,0.69)
let wool=enamel(vec3(0.101,0.165,0.24),0,0.79)
let floorTile=blockMesh(bevel=metres(0.003))

func sky(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.14,0.18,0.22)*(1+0.46*d.rawVec3[1])

proc study(t:Tick):Exposure =
  let w=rig.beatAt(t)
  let frame=rig.sampleDrape(t)
  let tissue=rig.tissue.sampleLegs(t)
  let centre=vec3(0,0.60,0.075+0.5*(w.gait.legs[0].ankle[2]+w.gait.legs[1].ankle[2]))
  let a= -0.52-1.64*ease(0.36,3.73,int64(t).float32/48000)
  let eye=centre+vec3(4.1*sin(a),0.24,4.1*cos(a))
  result=composeShot(t,Point[World](eye),Point[World](centre))
  result.photograph(lens(71,24,8),metres(4.1))
  result.light.illuminate(sunlight(worldDirection(0.06,0.84,0.97),
    vec3(3.28,3.07,2.88),degrees(12)),sky,1)
  result.light.film=fmAgXPunchy
  result.light.exposure=1.39
  result.art.put(root(),"floor",floorTile,enamel(vec3(0.086,0.108,0.14),0,0.85),
    moveBy(0,-0.06,0)*stretch(12,0.12,12))
  result.art.put(root(),"torso",frame.waistForm,clay)
  var outfit:Sculpture
  outfit.addStride(root(),w,frame,wool,tissue)
  for p in outfit.pieces:
    if mode=="wool" or p.id.string.startsWith("/foot"):result.art.pieces.add p
  if mode!="wool":
    let shape=lowerBody(w,frame,tissue).surface
    if mode=="drive":
      let control=lowerBody(w,frame,passive.sampleLegs(t)).surface
      let map=travelMap(control,shape,metres(0.003))
      result.art.put(root(),"motion",map,enamel(vec3(0.048,0.070,0.10),0,0.72).coated(shader=travelDye))
    else:result.art.put(root(),"form",shape,clay)

let clean:LinearFinish=proc(image:var Image,g:Guides)=image.denoise(g)
let cfg=take(384,3,parseInt(args[2]),height=512)
createDir(args[0])
for n in 0..<frames:
  if args.len>3 and $n notin args[3..^1]:continue
  let name=args[0]/align($n,4,'0')
  let img=expose(study,n,cfg,finish=clean,linearPath=if n in [0,36,51,75,95]:name & ".lin" else:"")
  img.writeFrame(name)
  echo name
