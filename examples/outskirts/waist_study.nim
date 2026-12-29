## Inspect the moving trouser rise without a coat. Set MUSCLE_VIEW=1 to
## expose the underlying body with the same pose, lighting and framing.
import std/[os, strutils]
import sculpt/[cinema, procession]
import sculpt/denoise
import ./passage, ./principals

proc inspect(art:var Sculpture,site:Mount,w:WalkBeat,frame:DrapeFrame,tissue:LegSample) =
  let clay=enamel(vec3(0.27,0.40,0.45),0,0.66)
  if getEnv("MUSCLE_VIEW")=="1":
    art.put(site,"muscle",lowerBody(w,frame,tissue).surface,clay)
  else:art.addStride(site,w,frame,clay,tissue)
  art.put(site,"form",frame.waistForm,clay)

when isMainModule:
  let args=commandLineParams()
  if args.len<3:quit "waist_study DIR WIDTH WORKERS [FRAME ...]"
  createDir(args[0])
  let width=parseInt(args[1])
  let cfg=take(width,4,parseInt(args[2]),height=width div 2)
  var rigs:Company
  for who in Player:rigs[who]=prepareWalk(who,streetClothes,manners[who])
  let clean:LinearFinish=proc(image:var Image,g:Guides)=image.denoise(g)
  func sky(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
    vec3(0.19,0.26,0.31)*(1+0.5*d.rawVec3[1])
  proc shot(t:Tick):Exposure =
    result=composeShot(t,worldPoint(0,0,5),worldPoint(0,0,0))
    result.photograph(lens(136,24,8),metres(5))
    result.light.illuminate(sunlight(worldDirection(-0.8,0.68,0.54),
      vec3(2.1,2.04,1.92),degrees(10)),sky,1)
    result.light.film=fmAgXPunchy
    result.light.exposure=1.12
    for who in Player:
      let rig=rigs[who]
      let w=rig.style.steps(t)
      let frame=rig.sampleDrape(t)
      let motion=rig.tissue.sampleLegs(t)
      let x=0.62*(who.ord-1).float32
      let centre=rig.style.standingLandmarks.hipHeight*0.001+0.077
      let spin=1.85*ease(0.1,1.2,int64(t).float32/48000)
      let mount=moveBy(x,-centre,0)*yaw(radians(spin))
      let site=root().child($who,mount)
      result.art.inspect(site,w,frame,motion)
  var selected:set[0..47]
  for i in 3..<args.len:selected.incl(parseInt(args[i]))
  for n in 0..47:
    if selected!={} and n notin selected:continue
    let name=args[0]/align($n,4,'0')
    let img=expose(shot,n,cfg,finish=clean,linearPath=if selected!={}:name & ".lin" else:"")
    img.writeFrame(name)
    echo name
