# Included by the story player so surveys use the identical posed set and lens.
proc inspectCamera(i,f:int,option:Framing[Seat]):JsonNode =
  let t=Tick(f*2000)
  let eyes=marksAt(i,t)
  let setup=baseCamera(i,t,custom=true)
  let base=setup.eye
  var track=booth.cameras[i]
  track.frame=option
  let cam=track.solveCamera(i,t,base,eyes)
  let who=option.subject
  let mark=eyes[who]
  let crown=Point[World](mark.rawVec3+vec3(0,0.105,0))
  var obstacles:seq[Blocker]
  for actor in angles[i].inFrame-{who}:
    obstacles.add (eyes[actor],0.09'f32)
  var issues=cam.inspectFrame(mark,crown,2.4,obstacles)
  var reference=cam
  reference.eye=base
  reference.aim=setup.aim
  for other in angles[i].inFrame-{who}:
    issues=issues+checkAxis(reference,cam,eyes[who],eyes[other])
  # Follow the outgoing focus, which may have left the framing anchor.
  if i>0 and booth.cameras[i-1].frame.active:
    let previous=booth.cameras[i-1]
    let endTick=Tick((cuts[i]-1)*2000)
    let partner=previous.focusSubjectAt(int64(endTick).float32/48000)
    if partner!=who:
      let outgoing=previous.solveCamera(i-1,endTick,baseCamera(i-1,endTick).eye,marksAt(i-1,endTick))
      issues=issues+checkAxis(outgoing,cam,eyes[who],eyes[partner])
  let centre=cam.screenMark(mark,2.4)
  result= %*{"frame":f,"shot":i+1,"subject": $who,"mm":option.mm,"arc":option.arc,
    "stop":option.stop,"x":centre.x,"y":centre.y,"headroom":cam.screenMark(crown,2.4).y,
    "focus":cam.focus,"depth":centre.depth,"issues":newJArray()}
  for issue in issues:result["issues"].add %($issue)

if paramStr(2)=="camera-report":
  for i,track in booth.cameras:
    if track.frame.active:
      for f in cuts[i]..<cuts[i+1]:echo inspectCamera(i,f,track.frame)
  quit(0)

when defined(animWithGl):
  if scouting:
    if paramCount() notin [5,6]:quit "Expected scout WORKERS FRAME NEW_DIRECTORY [ACTOR]",2
    let f=parseInt(paramStr(4))
    let output=paramStr(5)
    if f notin 0..<cuts[^1] or dirExists(output):quit "Choose a valid frame and fresh scout folder",2
    var i=0
    while f>=cuts[i+1]:inc i
    var option=booth.cameras[i].frame
    if paramCount()==6:
      let who=parseEnum[Seat](paramStr(6).toLowerAscii)
      if who notin angles[i].inFrame:quit "Requested actor is outside this setup",2
      if not option.active or option.subject!=who:option=framing(who)
    if not option.active:
      let who=case angles[i]
        of onCorin,corinPair:Corin
        of onVale,valePair:Vale
        else:Tovin
      option=framing(who)
    let variants=option.scoutGrid([max(option.mm-10,option.mm*0.5'f32),option.mm,option.mm+10,option.mm+20],
                                   [option.arc-14,option.arc,option.arc+14])
    var views:seq[Composition]
    var cells=newJArray()
    proc scoutShot(spec:Framing[Seat]):Composition =
      result=proc(t:Tick):Exposure=takeAt(i,t,spec)
    for j,spec in variants:
      let path=align($(j+1),2,'0')
      views.add scoutShot(spec)
      let cell=inspectCamera(i,f,spec)
      cell["file"]= %(path / (align($f,4,'0') & ".ppm"))
      cells.add cell
    views.renderGpuSurvey(output,f,getEnv("SCULPT_GPU","7900 XTX"),
      take(432,4,workers,height=180).finalRender,extraMaterialGlsl=interiorGlsl,
      shaderBindings=interiorBindings())
    writeFile(output/"survey.json",pretty(cells))
    quit(0)
