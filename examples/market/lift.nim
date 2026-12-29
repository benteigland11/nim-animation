## First pick. Grip the fruit, take its weight, then turn it in the light.
import std/[math,os,strutils,times,monotimes,json]
import sculpt/[cinema,denoise,surface,motion,grasp,groom,foley,contacts]
from ../pass/summit import preparePass, mountainLight
import ../sculpt/knitwear, ./produce

const frames=72
const duration=frames*2000
let plain=getEnv("PLAIN_MARKET")=="1"
type Reach = object
  socket,fruit,hand:Pose
  closure:float32

func reach(t:Tick):Reach =
  let s=int64(t).float32/48000
  let aim=ease(0.06,1.03,s)
  let descend=ease(0.31,1.04,s)
  let rise=ease(1.31,2.16,s)
  let turn=ease(1.59,2.61,s)
  let settle=ease(2.16,2.89,s)
  let approach=moveBy(0.291*(1-aim),0.139*(1-descend),-0.022*sin(aim*PI.float32))
  let carry=moveBy(0.083+0.033*rise-0.051*turn,0.036+0.157*rise-0.014*settle+0.0019*sin(7*s)*rise,
    0.151+0.034*rise-0.016*turn)*yaw(radians(0.49*turn))*roll(radians(-0.43*turn+0.065*settle))
  result.fruit=carry*pitch(radians(0.91))*roll(radians(-0.41))
  result.socket=approach*carry*yaw(radians(-0.19+0.11*aim))*roll(radians(0.21+0.18*(1-descend)))*
    pitch(radians(Turn/4))*roll(radians(Turn/4))*stretch(-1,1,1)
  result.hand=result.socket*ballSocket()
  result.closure=ease(0.86,1.27,s)

func stitch(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q=p.local.rawVec3
  let v=p.v
  let yarn=valueNoise3(q*952,932)
  let wear=fbm3(q*115,3,93)
  let loop=cos(72*Turn*p.u+0.97*sin(311*v))
  let knit=sin(472*v+1.87*loop+0.51*yarn)
  let row=abs(v-0.29+0.0029*wear)
  let motif=abs(cos(Turn*p.u*14))
  let diamond=abs(row+0.051*motif-0.054)
  let band=if row<0.071 and (diamond<0.014 or row>0.061):1'f32 else:0'f32
  let thread=lerp(s.dye,vec3(0.462,0.261,0.119),band)
  s.dye=thread*max(0.19'f32,0.83+0.16*loop+0.19*knit+0.37*yarn+0.34*wear)
  s.normal=Normal[World](normalize(p.normal.rawVec3+vec3(loop,knit,yarn)*0.18).value)

let
  pullover=sweater.deform(proc(q:Point[Local],u,v:float32):Point[Local] =
    let a=u*Turn
    let ribs=ease(0.272,0.204,v)
    let relaxed=0.0031*sin(a*7+1.3*v)*sin(17*v+cos(3*a))
    let dr=0.0012*ribs*sin(32*a+v)+relaxed
    localPoint(q.x+dr*sin(a),q.y,q.z+dr*cos(a)))
  sweaterMount=moveBy(0,0.041,0)*stretch(1.12,1.19,1.12)
  wool=enamel(vec3(0.171,0.013,0.008),0,0.81,sheen=0.32).coated(shader=stitch)
  fibres=block:
    var strands:seq[Strand]
    for i,v in pullover.vertices:
      for j in 0..1:
        let seed=variation(473,2*i+j)
        let n=unit(vec3(v.x,0,v.z))
        let t=vec3(n[2],0,-n[0])
        let rise=seed.draw(1,0.00019,0.0011)
        let d=t*seed.draw(2,-0.0028,0.0028)+vec3(0,seed.draw(3,-0.0021,0.0021),0)
        let q=v.rawVec3
        strands.add Strand(points: @[q-n*0.0003,q+d*0.47+n*rise,q+d+n*rise*0.4],
          rRoot:0.000062,rTip:0.00005)
    buildCurveMesh(strands)

func herringbone(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let fibre=valueNoise3(p.local.rawVec3*843,43)
  let rib=sin(510*p.u+1.7*sin(234*p.v))
  let line=ease(0.044,0.021,abs(p.v-0.284))
  s.dye=lerp(s.dye,vec3(0.271,0.196,0.132),line)*(0.83+0.17*rib+0.52*fibre)
  s.normal=Normal[World](normalize(p.normal.rawVec3+vec3(fibre,rib,0)*0.13).value)

proc oldOak(p:ShadingPoint,r:var SurfaceResponse) {.raises:[].} =
  oak(p,r)
  let q=p.position.rawVec3
  let wood=vec3(q[0]*47,q[1]*200,q[2]*577)
  let rough=fbm3(wood,4,65)
  let scars=valueNoise3(vec3(wood[0]*0.27,0,wood[2]*2.4),41)
  let knot=length(vec3((q[0]-0.019)*29,0,(q[2]-0.173)*104))
  let grain=sin(wood[2]*2.3+rough*3.6+9/(1+knot*knot))
  let crack=ease(0.5,0.74,scars+rough*0.37)
  let marks=abs(sin(q[0]*308+q[2]*714+0.31*rough))
  let cuts=ease(0.16,0,marks)*ease(0.35,0.69,valueNoise3(q*68,13))
  r.dye=r.dye*max(0.061'f32,(0.87+0.27*grain+rough*0.56+cuts*0.74)*(1-crack*0.86)*
    (1-ease(1.04,0.23,knot)*(0.7+0.3*cos(knot*39))))
  r.normal=Normal[World](normalize(r.normal.rawVec3+vec3(cuts,0,scars*0.21+grain*0.086)).value)

proc counter():Sculpture =
  result=dress()
  if plain:return
  for piece in result.pieces.mitems:
    if string(piece.id).startsWith("/board"):piece.finish.shader=oldOak
  for i in 0..168:
    let v=variation(329,i)
    let x=v.draw(1,-0.115,0.25)
    let z=v.draw(2,0.076,0.209)
    if abs(x-0.083)<0.031 or (abs(z-0.18)>0.019 and i mod 3>0):continue
    let scale=v.draw(3,0.00018,0.0014)
    let pose=moveBy(x,scale*0.19,z)*yaw(radians(v.draw(4,-1,1)))*stretch(scale,scale*0.28,scale*0.43)
    let dry=lerp(vec3(0.047,0.014,0.009),vec3(0.46,0.196,0.045),v.draw(6))
    result.put(root(),"crumb" & $i,ball(1,5,3),enamel(dry,0,0.87),pose)

proc buyer(a:var Sculpture,r:Reach) =
  let mount=root().child("buyer",r.hand)
  let offset=apply(inverse(r.socket).value,Point[Local](r.fruit.translationPart)).rawVec3
  let model=ballGrip(r.closure,offset=offset)
  a.addHand(mount,model,if plain:castSkin(vec3(0.283,0.13,0.074)) else:wornSkin())
  let white=enamel(vec3(0.032,0.046,0.041),0,0.87,sheen=0.12).coated(shader=herringbone)
  a.put(mount,"shirt",linenCuff,if plain:white.coated() else:white,
    moveBy(0,0.008,0)*stretch(0.98,1,0.98))
  a.put(mount,"knit",pullover,if plain:wool.coated() else:wool,sweaterMount)
  if not plain:
    a.put(mount,"nap",fibres,enamel(vec3(0.143,0.016,0.011),0,0.93),sweaterMount)

func view(t:Tick):tuple[eye,aim:Point[World]] =
  let s=int64(t).float32/48000
  let push=ease(0,2.81,s)
  let pan=ease(1.37,2.25,s)
  (worldPoint(0.007-0.084*push,0.143+0.091*pan,0.824-0.075*push),
   worldPoint(0.082+0.019*push-0.018*pan,0.071+0.133*pan,0.151))

var set:Sculpture
proc shot(t:Tick):Exposure =
  let (eye,aim)=view(t)
  result=composeShot(t,eye,aim)
  let cam=result.art.camera
  result.art=set
  result.art.camera=cam
  result.art.tick=t
  let motion=reach(t)
  let s=int64(t).float32/48000
  result.art.sprigs(0.018*sin(s*4))
  result.art.orange(root().child("picked",motion.fruit),48)
  result.art.buyer(motion)
  let focus=length(motion.fruit.translationPart-eye.rawVec3)-0.029
  result.photograph(lens(59,18,6.4),metres(focus))
  result.light.mountainLight()
  result.light.exposure=1.02
  result.light.diffuseBounces=2
  result.light.halation=0.04
  result.light.vignette=0.43
  result.light.film=fmAgX
  result.light.bloom=0.039

proc probe(t:Tick):tuple[camera:Camera,marks:seq[Point[World]]] =
  let (eye,aim)=view(t)
  let r=reach(t)
  result.camera=composeShot(t,eye,aim,degrees(17)).art.camera
  for p in [vec3(0,0,0),vec3(-0.04,0.06,0),vec3(0,-0.09,-0.053)]:
    result.marks.add Point[World](apply(r.socket,Point[Local](p)).rawVec3)

type GripMark = tuple[index:int,position:Vec3]

proc checkGrip(t:Tick,marks:var seq[GripMark]):JsonNode =
  let r=reach(t)
  let a=shot(t).art
  var below=1'f32
  var minRadial=1'f32
  var maxRadial=0'f32
  var slip=0'f32
  let toFruit=inverse(r.fruit).value
  let register=r.closure==1 and marks.len==0
  for obj in a.pieces:
    if string(obj.id) in ["/buyer/flesh","/picked/skin"]:
      for j,pt in obj.mesh.vertices:
        let w=apply(obj.toWorld,pt).rawVec3
        let radial=length(w-r.fruit.translationPart)-0.036
        if string(obj.id)=="/buyer/flesh":
          below=min(below,w[1])
          minRadial=min(minRadial,radial)
          if register and abs(radial)<0.00001:
            marks.add (j,apply(toFruit,Point[Local](w)).rawVec3)
        else:maxRadial=max(maxRadial,radial)
      # Distance alone cannot distinguish a firm grip from sliding.
      # Follow the same skin vertices in the rotating fruit's frame.
      if string(obj.id)=="/buyer/flesh":
        for mark in marks:
          let w=apply(obj.toWorld,obj.mesh.vertices[mark.index]).rawVec3
          slip=max(slip,length(apply(toFruit,Point[Local](w)).rawVec3-mark.position))
  let pair=a.closestSurfaces("/buyer/flesh","/picked/skin")
  result= %*{"tick":int64(t),"gapM":pair.gap.toFloat32,"floorM":below,"radiusGapM":minRadial,
    "contactM":pair.right.rawVec3,"centreM":r.fruit.translationPart,
    "peelExcessM":maxRadial,"closure":r.closure,"marks":marks.len,"slipM":slip}

proc events(onset:Tick):JsonNode =
  var score=soundStage(Tick(duration))
  let (eye,aim)=view(onset)
  let point=shot(onset).art.closestSurfaces("/buyer/flesh","/picked/skin").right
  # Approximate pad mass times mean approach speed over the preceding 5 ms.
  let earlier=Tick(int64(onset)-240)
  let approach=shot(earlier).art.surfaceGap("/buyer/flesh","/picked/skin").toFloat32*200
  score.impact("palm",onset,0.057*approach,listener(eye,aim),point)
  for n in countup(0,duration-1,240):
    let t=Tick(n)
    let (eye,aim)=view(t)
    let mic=listener(eye,aim)
    let r=reach(t)
    let prev=reach(Tick(n-240))
    let cuff=localPoint(0,-0.064,0)
    let loc=apply(r.hand,cuff)
    let speed=length((loc-apply(prev.hand,cuff)).rawVec3)*200
    let curl=abs(r.closure-prev.closure)*200
    score.control("wool",t,speed,mic,Point[World](loc.rawVec3))
    if n>int64(onset) and n-240<int64(onset):
      score.control("rub",onset,0,mic,point)
    score.control("rub",t,if n>int64(onset):curl else:0'f32,mic,Point[World](r.fruit.translationPart))
  score.cueSheet()

proc inspect(folder:string,cfg:Take) =
  let onset=contactTick(shot,"/buyer/flesh","/picked/skin",Tick(46000),Tick(48000))
  var marks:seq[GripMark]
  let before=checkGrip(Tick(int64(onset)-1),marks)
  let first=checkGrip(onset,marks)
  var checks=newJArray()
  for f in 0..<frames:
    let plan=cfg.adaptShutter(f,probe,2.4,8)
    for slice,nominal,t in exposureTicks(f,plan):
      var record=checkGrip(t,marks)
      record["frame"]= %f
      record["slice"]= %slice
      checks.add record
  let audit= %*{"before":before,"onset":first,"exposures":checks}
  writeFile(folder/"contacts.json",audit.pretty())
  writeFile(folder/"events.json",$events(onset))
  echo "Contact tick ",int64(onset),", audited ",checks.len," shutter samples"

when isMainModule:
  let args=commandLineParams()
  if args.len<2 or (args[1]!="--inspect" and args.len<4):
    quit "lift directory [--inspect | width samples frame...]"
  createDir(args[0])
  set=counter()
  if args[1]=="--inspect":
    inspect(args[0],take(1152,10,10,2,shutter=degrees(116)))
    quit(0)
  preparePass(864)
  let cfg=take(parseInt(args[1]),parseInt(args[2]),10,2,shutter=degrees(116))
  let clean:LinearFinish = proc(img:var Image,g:Guides)=img.denoise(g)
  for arg in args[3..^1]:
    let start=getMonoTime()
    let f=arg.parseInt
    if f notin 0..<frames:quit "Expected frame 0 through 71"
    let stem=args[0]/align($f,4,'0')
    let plan=cfg.adaptShutter(f,probe,2.4,8)
    let frame=expose(shot,f,plan,finish=clean,linearPath=stem & ".lin")
    frame.writeFrame(stem)
    echo f," ",frame.faces," faces ",plan.slices," slices ",(getMonoTime()-start).inMilliseconds," ms"
