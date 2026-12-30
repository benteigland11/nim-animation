## Render actual temporal frames, including a cut between two nominal ticks.
import std/[os,strutils,tempfiles]
import sculpt/[finalrender,casting,interior]
import ../../examples/outskirts/tovin

template rejects(body:untyped) =
  block:
    var caught=false
    try:body
    except ValueError:caught=true
    doAssert caught

const standard=finalRender()
const quick=standard.nativeDelivery()
const small=take(16,1,2,height=12).finalRender
static:
  doAssert quick.settings.width==2304 and quick.settings.height==960
  doAssert quick.settings.samples==1 and quick.settings.fps.num==24
  doAssert standard.settings.width==2304 and standard.settings.height==960
  doAssert standard.settings.samples==4 and standard.settings.fps.num==24
  doAssert finalRender(samples=16).settings.samples==16
  doAssert small.settings.width==32 and small.settings.height==24
  let custom=take(72,6,5,3,height=40,shutter=degrees(200)).finalRender.settings
  doAssert custom.samples==6 and custom.slices==3 and custom.workers==5
  doAssert custom.shutter.toFloat32==200
  doAssert not compiles(block:
    const huge=take(2000,height=1200).finalRender
    discard huge)
rejects:discard default(FinalRender).settings
rejects:discard standard.nativeDelivery(0)
rejects:discard standard.nativeDelivery(1025)

block restart:
  var calls:seq[int]
  proc shot(t:Tick):Exposure =
    calls.add int64(t).int div 2000
    result=composeShot(t,worldPoint(0,0,2),worldPoint(0,0,0))
    result.light=meshLights(0)
    let glow=vec3(0.2,0.27,0.12)*(1+0.035*float32(calls[^1]))
    result.art.put(root(),"sphere",ball(0.42),enamel(glow,glow=glow))
    result.art.put(root(),"ceramic",ball(0.14),creamStoneware(),moveBy(0.49,0,0))
  let movie=edit(shot,Beat(name:"second",tick:Tick(5100)).cut(shot))
  let dir=createTempDir("final-render-", "-check")
  proc file(i:int):string=dir/align($i,4,'0') & ".ppm"
  try:
    rejects:movie.renderFinal(dir,2,2,small)
    doAssert movie.renderFinal(dir,0,6,small)==6
    doAssert calls == @[0,1,2,3,4,5]
    let h=stabilizer()
    for i in 0..5:
      let reference=movie.expose(i,small.settings,history=h)
      reference.writeFrame(dir/"reference")
      doAssert readFile(file(i))==readFile(dir/"reference.ppm")
    let original=readFile(file(5))
    calls.setLen(0)
    doAssert movie.renderFinal(dir,0,6,small,resume=true)==0
    doAssert calls.len==0
    writeFile(file(5),"short")
    doAssert movie.renderFinal(dir,5,6,small,resume=true)==1
    doAssert calls == @[3,4,5] and readFile(file(5))==original
    rejects:movie.renderFinal(dir,0,1,standard,resume=true)
    # Same dimensions and sample count still cannot share history or frames.
    rejects:movie.renderFinal(dir,0,1,small.nativeDelivery(4),resume=true)
    let fast=small.nativeDelivery()
    let nativeDir=dir/"native"
    doAssert movie.renderFinal(nativeDir,0,6,fast)==6
    let prior=readFile(nativeDir/"0004.ppm")
    writeFile(nativeDir/"0004.ppm","interrupted")
    calls.setLen(0)
    doAssert movie.renderFinal(nativeDir,4,6,fast,resume=true)==1
    doAssert calls == @[3,4] and readFile(nativeDir/"0004.ppm")==prior
    # Slices follow the motion: a still probe keeps one, a sweeping landmark asks for more.
    proc probe(t:Tick):tuple[camera:Camera,marks:seq[Point[World]]] =
      result.camera=composeShot(t,worldPoint(0,0,2),worldPoint(0,0,0),degrees(90)).art.camera
      result.marks= @[worldPoint(int64(t).float32/1000,0,0)]
    let moving=small.followMotion(probe,2,4)
    calls.setLen(0)
    doAssert movie.renderFinal(dir/"moving",0,1,moving)==1 and calls.len>1 and calls.len<=4
    rejects:movie.renderFinal(dir/"moving",0,1,small,resume=true) # Not the same shutter.
    rejects:discard small.followMotion(nil)
    # An overlay draws on the linear picture once a frame, and a resumed render must name it.
    var drawn=0
    let sparked=small.withOverlay("glint",proc(image:var Image,frame:int,open,close:Tick) =
      doAssert image.width==32 and image.height==24 and int64(close)>int64(open)
      inc drawn
      for c in image.rgba.mitems:c[0]+=4)
    doAssert movie.renderFinal(dir/"glint",0,1,sparked)==1 and drawn==1
    doAssert readFile(dir/"glint"/"0000.ppm")!=readFile(file(0))
    rejects:movie.renderFinal(dir/"glint",0,1,small,resume=true)
    rejects:discard small.withOverlay("",proc(image:var Image,frame:int,open,close:Tick) = discard)
    rejects:discard small.withOverlay("none",nil)
    rejects:movie.renderFinal(dir,0,1,small)
    removeFile(dir/"final.json")
    rejects:movie.renderFinal(dir,0,1,small,resume=true)
    echo "PASS cut isolation, exact mid-shot recovery and protection from mixed settings"
  finally:removeDir(dir)

block actor:
  let original=tovinRell
  let refined=standard.prepareCast([original])[0]
  doAssert refined.role==original.role and refined!=original
  doAssert refined.withFaceDetail(2)==refined and original.withFaceDetail(1)==original
  rejects:discard original.withFaceDetail(3)
  proc count(actor:CastFace):int =
    var art:Sculpture
    art.addCastHead(root(),actor,expression(blink=1,smile=0.45),worldPoint(0,0,2))
    var beard=false
    for piece in art.pieces:
      if piece.id.string.endsWith("/face"):result=piece.mesh.vertices.len
      if piece.id.string.endsWith("/stubble"):beard=piece.mesh.curveSegments.len>0
    doAssert beard and result>0
  let before=count(original)
  doAssert count(refined)>3*before
  doAssert count(refined.withLids(naturalLids).withTissue(naturalTissue))==count(refined)
  doAssert count(original)==before
  echo "PASS refined face, lids, tissue and beard with preview cast unchanged"
