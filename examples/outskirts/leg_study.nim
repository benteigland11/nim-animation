## Isolate tissue-driven garment travel with identical joint and garment guides.
import std/[os,strutils]
import sculpt/[procession,cinema,living]
import ./principals, ./passage

const fullScale* = 0.004'f32

proc displacement*(rig:Walker,who:Player,t:Tick,layers=false,bodyView=false):Exposure =
  let centre=if layers:0.555'f32 else:0.49'f32
  result=composeShot(t,worldPoint(-1.92,0.72,1.63),worldPoint(0,centre,0.035),degrees(27))
  result.light.horizon=vec3(0.012,0.019,0.028)
  result.light.key=vec3(1.55,1.65,1.75)
  result.light.keyDir=unit(vec3(-0.45,0.57,0.87))
  result.light.bloom=0
  result.light.aperture=0
  let w=if layers:rig.style.steps(t) else:steps(who,t)
  let frame=rig.sampleDrape(t)
  let cloth=enamel(vec3(0.134,0.163,0.20),0,0.91)
  if layers:
    let still=lowerBody(w,frame)
    let moving=lowerBody(w,frame,rig.tissue.sampleLegs(t))
    let a=if bodyView:still.surface else:still.trouserShell
    let b=if bodyView:moving.surface else:moving.trouserShell
    result.art.put(root(),"layer",travelMap(a,b,metres(0.006)),cloth.coated(shader=travelDye))
    return
  var control:Sculpture
  control.addStride(root(),w,frame,cloth)
  result.art.addStride(root(),w,frame,cloth,rig.tissue.sampleLegs(t))
  for i,p in result.art.pieces.mpairs:
    let base=control.pieces[i]
    doAssert base.id.string==p.id.string and base.toWorld==p.toWorld
    if p.id.string in ["/trouser0","/trouser1","/seat"]:
      p.mesh=travelMap(base.mesh,p.mesh,metres(fullScale))
      p.finish=cloth.coated(shader=travelDye)

when isMainModule:
  if paramCount() notin 1..2 or (paramCount()==2 and paramStr(2)!="--layers"):
    quit "leg_study FOLDER [--layers]"
  let folder=paramStr(1)
  createDir(folder)
  if paramCount()==2:
    let actor=corinDace
    let walker=prepareWalk(actor,streetClothes,manners[actor])
    let twin=take(336,2,6,height=480)
    for showBody in [true,false]:
      let dir=folder/(if showBody:"body" else:"cloth")
      createDir(dir)
      proc layer(t:Tick):Exposure=displacement(walker,actor,t,true,showBody)
      for n in 0..<frames div 2:
        expose(layer,n,twin).writeFrame(dir/align($n,4,'0'))
    quit 0
  let who=avenSolt
  let rig=prepareWalk(who)
  proc view(t:Tick):Exposure=displacement(rig,who,t)
  let cfg=take(480,4,6,height=480)
  echo "frame,part,peak_mm,mean_mm"
  for n in 0..<frames:
    let image=expose(view,n,cfg)
    image.writeFrame(folder/align($n,4,'0'))
    let shot=view(Tick(n*2000))
    for piece in shot.art.pieces:
      if piece.mesh.varying.len==0:continue
      var peak,total:float32
      for d in piece.mesh.varying:
        let mm=length(d)*fullScale*1000
        peak=max(peak,mm)
        total+=mm
      echo n,",",piece.id.string,",",peak,",",total/piece.mesh.varying.len.float32
