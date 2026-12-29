import std/os
import sculpt/finalrender
import ./[machine,armor,dock,patina,runoff,lenses,powerclock,bay]

proc run() =
  if paramCount()!=3:quit "film TAKE.json finishes|proof|study|pump|lift|film|coverage|polish|master|resume|check DIRECTORY"
  let motion=machine.machine.readRigid(paramStr(1))
  let dest=paramStr(3)
  createDir(dest)
  let mode=paramStr(2)
  let inspect=mode in ["study","pump"]
  let timeline=if inspect:workshop.plan else:story.plan
  proc view(index:Angle):Composition =
    result=proc(t:Tick):Exposure =
      let sample=timeline.actionAt(t)
      let stamp=sample.source
      let f=int64(stamp).float32/2000
      let screen=int64(t).float32/2000
      let p=motion.deploy(stamp)
      let c=camera(p,f,screen,index,inspect)
      result=composeShot(t,c.eye,c.aim)
      if index==bayStudy:result.art.camera.up=worldDirection(0.102-0.169*phase(screen,62,122)+shudder(screen),1,0)
      let distance=length((c.eye-c.aim).rawVec3)
      let focus=if index==bayStudy:distance-0.195*(1-phase(screen,61,79))-0.026 elif index==visor:distance-0.66 else:distance
      result.photograph(lens(c.mm,24,if index==visor:2.0 elif index==bayStudy:2.8 else:3.2),metres(focus),samplePupilOnce=true)
      result.light.illuminate(sunlight(worldDirection(0.78,0.501,0.253),vec3(1.62,1.54,1.34),degrees(4)),nightSky,3)
      result.light.film=fmAgX
      result.light.exposure=1.032
      result.light.bloom=0.076
      result.light.halation=0.01
      result.light.grain=0.015
      if index==bayStudy:
        result.inspectBay(p.body*p.cab)
        result.art.gantry(p.body*p.cab)
      else:
        result.art.placeSet(portSet)
        if index==visor:
          let m=root().child("highBay",p.body*p.helmet)
          result.art.stripSoftbox(m,"key",moveBy(-3.85,1.54,2.79)*ry(-48)*rx(20),
            0.72,3.41,vec3(7.85,11.1,12.7),2)
          result.art.stripSoftbox(m,"kicker",moveBy(3.82,0.36,2.07)*ry(61),
            0.58,2.94,vec3(9.81,6.25,3.37))
      result.art.dress(p,f,int64(sample.aux).float32/2000)
      result.art.tick=stamp
      result.runoff(motion,p,f)
      result.art.tick=t
  let device=getEnv("SCULPT_GPU","7900 XTX")
  let movie=timeline.actionEdit(view)
  case mode
  of "study":
    let preset=take(700,9,12,height=300).finalRender
    for f in [55,69,79,87,94,100,108,114,121,126]:
      @[view(bayStudy)].renderGpuSurvey(dest / $f,f,device,preset,extraMaterialGlsl=dockGlsl,shaderBindings=dockBindings())
  of "finishes":
    let preset=take(840,14,12,height=360).finalRender
    for f in [0,32,74,96,135,185,225,275]:
      @[view(timeline.actionAt(Tick(f*2000)).angle)].renderGpuSurvey(dest / $f,f,device,preset,
        extraMaterialGlsl=dockGlsl,shaderBindings=dockBindings())
  of "proof":
    let preset=take(448,4,12,height=192).finalRender
    for f in [0,15,29,35,40,45,50,55,60,65,70,story.brace.frame,story.palm.frame,
              story.press.frame,story.rise.frame,story.transfer.frame,story.load.frame,
              story.settle.frame,story.upright.frame-1,story.upright.frame,story.awake.frame-1,
              story.step.frame,story.stride.frame,filmFrames-1]:
      @[view(timeline.actionAt(Tick(f*2000)).angle)].renderGpuSurvey(dest / $f,f,device,preset,extraMaterialGlsl=dockGlsl,shaderBindings=dockBindings())
  of "coverage","polish":
    let spp=if mode=="polish":20 else:10
    let preset=take(1260,spp,12,height=540).finalRender
    movie.renderGpuFinal(dest/"film",0,filmFrames,device,preset,
      extraMaterialGlsl=dockGlsl,shaderBindings=dockBindings(),pipeline=true,overlap=true)
  of "pump","lift","film","master","resume","check":
    let timed=paramStr(2)!="film"
    let preset=if timed:take(1260,7,12,slices=3,height=540,shutter=degrees(78)).finalRender
               else:take(784,8,12,height=336).finalRender
    let (first,past)=if paramStr(2)=="pump":(insertAt,returnAt)
                     elif paramStr(2)=="lift":(story.brace.frame,story.upright.frame)
                     elif paramStr(2)=="check":(story.upright.frame,story.upright.frame+3)
                     else:(0,filmFrames)
    movie.renderGpuFinal(dest/"film",first,past,device,preset,
      resume=paramStr(2)=="resume",extraMaterialGlsl=dockGlsl,shaderBindings=dockBindings(),
      pipeline=not timed,overlap=not timed,hip=timed,resident=timed)
  else:quit "Expected finishes, proof, study, pump, lift, film, coverage, polish, master, resume or check"
run()
