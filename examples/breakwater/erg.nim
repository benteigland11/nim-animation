## Breakwater on the Arrakis erg. Reuse the five camera marks and the contact score.
import std/[os, math, json, strutils]
import sculpt/[scene_stage,finalrender,industrial,sandwake,motion]
from ../environments/arrakis_desert import arrakisDuneSample, duneCrest1X, arrakisDesertSky
from sculpt/terrain import buildCrestAlignedDuneMesh, aeolianRipple, buildFracturedRockSlabMesh
import ./[machine,armor,lenses,powerclock,loose_sand,rockers]

const crosswind=vec3(2.24,0,0.48)
proc impactWind(take:ContactTake,ground:Interdune,sheet:JsonNode):DustWake =
  result=dustWake(crosswind)
  # Advect each release independently. Keep the trailing plume alive on
  # frame zero, then throw a lower sheet off the leading contact under brake.
  for f in countup(-24,102,3):
    let t=Tick(max(f,0)*2000)
    let p=take.inSand(t)
    let r=if f<0:handBrake.skidAt(Tick(f*2000)).road else:p.roadState
    let speed=r.speed/approachRun.speed
    let sec=f.float32/24
    if speed<0.05:continue
    for side in RigSide:
      let s=side.signOf
      for j in [0,1,2]:
        if f<0 and j!=2:continue
        let pos=p.pos(p.sides[side].wheels[j])+(r.rear-p.roadState.rear)
        if pos[1]>tireR+0.03:continue
        let lip=vec3(pos[0]+s*0.18,0.043,pos[2]-0.15)
        if j==2:
          result.release dustCue(lip,vec3(2.4*s,0,-4.8*speed),sec,2.76,
            1.52,0.61+1.27*speed,2.95*speed)
        elif f>=0 and (j==0 or f mod 2==0):
          let bite=speed*(0.52+0.86*r.pressure)
          result.sandFan(lip,vec3(s,0,-1.43+1.75*r.pressure),sec,
            2.1+2.4*bite,0.14+0.31*bite,1.41*bite,145)
  # The loaded tandem scrubs sideways as the rear swings out. Only
  # grounded tires throw sand, and the dust stays at the release point.
  for i in countup(2,17,3):
    let tick=Tick(int64(palmTouch)+2000*i)
    let q=take.inSand(tick)
    for side in RigSide:
      let hub=q.pos(q.sides[side].wheels[2])
      let slip=q.skid.rate*(hub[2]-q.body.translationPart[2])
      if hub[1]>tireR+0.042 or abs(slip)<0.35:continue
      let edge=vec3(hub[0]-0.2,0.056,hub[2])
      result.sandFan(edge,vec3(slip,0,-0.7),int64(tick).float32/48000,
        abs(slip)+1.7,0.14+0.17*abs(slip),min(0.82'f32,0.29*abs(slip)),490)
  # The treads shed their packed sand as the front axles lift.
  for side in RigSide:
    let sign=side.signOf
    for f in [50,56,63,70,78]:
      let t=Tick(f*2000)
      let p=take.inSand(t)
      let axle=p.pos(p.sides[side].wheels[0])
      let lip=axle+vec3(0.24*sign,-0.36,0)
      result.release dustCue(lip,vec3(1.52*sign,-1.35,-0.79),f.float32/24,1.74,
        0.79,0.58,0.58)
  # Long, low drifts keep travelling after the step.
  for i in 0..7:
    let gust=variation(809,i)
    result.release dustCue(vec3(-7,0.064,gust.draw(2,-8,-3)),vec3(1,0,0),
      -1.3+i.float32*1.72,5.64,2.18,gust.draw(4,0.36,0.81),0.28)
  for event in sheet["impacts"]:
    let id=event["id"].getStr
    if id notin ["plant","palm","unload"]:continue
    let t=Tick(event["tick"].getInt)
    let sec=float32(int64(t))/48000
    let p=take.inSand(t)
    if id=="palm":
      # The heel and the leading shoe shovel two overlapping streams.
      # Track the dressed finger including its spring travel at each release.
      proc lips(tick:Tick):array[2,Vec3] =
        let pose=take.inSand(tick)
        let hand=pose.sides[starboard]
        let f=int64(mechanismTick(tick)).float32/2000
        let digit=digitPose(1,f,pose.open,pose.brace.engaged,3,hand.fingerLoad[3],true)
        result[0]=pose.pos(hand.fist*moveBy(0.33,-palmHeight,-0.06))
        result[1]=pose.pos(hand.fist*digit[2]*moveBy(0.067,-0.0985,-0.16))
        for lip in result.mitems:
          lip[2]+=0.075
          lip[1]=max(0'f32,ground.hand.sandHeight(lip[0],lip[2],int64(tick).float32/48000))+0.036
      var last=lips(t)
      let slices=int((int64(palmStop)-int64(t)) div 2000)
      for i in 0..<slices:
        let tick=Tick(int64(t)+2000*(i+1))
        let next=lips(tick)
        let at=sec+i.float32/24
        let power=handBrake.skidAt(Tick(int64(tick)-1000)).drag
        for j in 0..1:
          result.sandSweep(last[j],next[j],at,1'f32/24,
            min(1'f32,0.26+0.080*power)*(if j==0:1'f32 else:0.68'f32),995)
        if i mod 2==0 and i<7:
          # Coarser sheets break sideways around the outermost finger
          # where the displaced sand escapes the moving front.
          let release=Tick(int64(tick)-600)
          let q=take.inSand(release)
          let hand=q.sides[starboard]
          let outer=digitPose(1,int64(mechanismTick(release)).float32/2000,
            q.open,q.brace.engaged,0,hand.fingerLoad[0],true)
          var edge=q.pos(hand.fist*outer[2]*moveBy(0,-0.0985,-0.18))
          let now=int64(release).float32/48000
          edge[1]=0.055+max(0'f32,ground.hand.sandHeight(edge[0],edge[2],now))
          let jet=variation(393,i)
          let kick=sqrt(1.84*length(handCatch.catchAt(release).velocity))
          let axis=vec3(1,0,jet.draw(0,-0.36,0.75))
          let rise=kick*kick/9.81*jet.draw(1,0.89,1.26)
          result.sandFan(edge,axis,now,kick*jet.draw(2,1.7,2.4),rise,0.73,1360)
          result.release dustCue(edge,axis*kick*1.67,now,1.53,0.93,1.34*rise,0.62)
        last=next
      let lip=lips(t)
      # Short sideways splash at first bite. The moving lip takes over.
      for j in 0..1:
        let s=2*j.float32-1
        result.sandFan(lip[j],vec3(s,0,0.42),sec,4.6,0.42,0.31,1450)
        result.release dustCue(lip[j],vec3(s*2.5,0,2.8),sec+0.03,1.98,1.09,1.08,0.38)
    elif id=="unload":
      for i in 0..3:
        # Find the first free pad on the 240 Hz load clock. Grit falls
        # from the travelling shoe and carries some of its lateral speed.
        var previous=vec3(0,0,0)
        for step in 0..60:
          let lift=Tick(int64(t)+200*step)
          let q=take.inSand(lift)
          let hand=q.sides[starboard]
          let digit=digitPose(1,int64(mechanismTick(lift)).float32/2000,q.open,
            q.brace.engaged,i,hand.fingerLoad[i],true)
          let tip=q.pos(hand.fist*digit[2]*moveBy(0,-0.0985,-0.188))
          let sec=int64(lift).float32/48000
          if step>0 and tip[1]>ground.hand.sandHeight(tip[0],tip[2],sec)+0.115:
            let v=(tip-previous)*128
            let drift=vec3(v[0],-0.78,v[2]+(i.float32-1.5)*0.23)
            result.sandFan(tip,drift,sec,length(drift),0.061,0.077,310)
            break
          previous=tip
    else:
      # Match the exact source interval used by the foley pass. A fast
      # stroke can cross more than one source tick per sound sample.
      let prior=int64(mechanismTick(Tick(int64(t)-machine.machine.stepTicks)))
      let stamp=int64(mechanismTick(t))
      for side in RigSide:
        let toeFirst=prior<int64(gather[side].toe) and stamp>=int64(gather[side].toe)
        let heelFirst=prior<int64(gather[side].heel) and stamp>=int64(gather[side].heel)
        let stride=side==starboard and sec>story.step.frame.float32/24
        if not (toeFirst or heelFirst or stride):continue
        let boot=p.body*p.sides[side].foot
        let k=clamp(event["impulse"].getFloat.float32/6,0.55,1.5)
        let offset=if toeFirst:toeEdge elif heelFirst:heelEdge else:vec3(0,-0.29,-0.67)
        let contact=(boot*offset.shift).translationPart
        if side==port and toeFirst:
          # The leading edge punches a sheet of sand in the direction
          # of the incoming boot. Let the grains fly past the fixed toe.
          let previous=take.inSand(Tick(int64(t)-6000))
          let path=contact-previous.pos(previous.sides[port].foot*toeEdge.shift)
          let throw=vec3(path[0],0,path[2])*8
          for j in -2..2:
            let tip=(boot*toeEdge.shift*moveBy(j.float32*0.22,0,0)).translationPart
            result.sandFan(tip+vec3(0,0.054,0),throw,sec,length(throw),0.78,0.62,890)
        for i in 0..<10:
          let r=variation(uint32(int64(t)+ord(side)),i)
          let angle=(i.float32+r.draw(0))*Turn/10
          let axis=vec3(cos(angle),0,sin(angle))
          let span=if toeFirst or heelFirst:0.12'f32 else:0.79'f32
          let edge=vec3(contact[0]+0.57*axis[0],0.078,contact[2]+span*axis[2])
          result.sandFan(edge,axis,sec+r.draw(1,0,0.068),r.draw(2,3.3,5.4)*sqrt(k),
            r.draw(3,0.29,0.94)*k,0.53*k,450)
        result.release dustCue(vec3(contact[0],0.05,contact[2]),vec3(2.4,0,-2.8),sec,2.65,1.32,1.42*k,1.02*k)

proc ergMesh():Mesh =
  # Let the replay run on a compacted interdune pan. Blend the original
  # six-ridge height field into its edges away from the tires and soles.
  result=buildCrestAlignedDuneMesh(
    crestXFn=proc(z:float32):float32=duneCrest1X(z),
    sampleFn=proc(x,z:float32):tuple[h,slipMask:float32]=
      let sand=arrakisDuneSample(x,z)
      let pan=max(abs(x)-5.7'f32,max(-z-48,z-6))
      let blend=smoothstep(0,18,pan)
      let ripple=aeolianRipple(x,z).h
      let edge=max(abs(x)-5.55,abs(z)-6.45)
      (blend*(sand.h-4.1)+ripple*0.58*smoothstep(0,2,edge),sand.slipMask*blend),
    halfSpanX=218,minZ= -342,maxZ=68,heroZ= -6,cols=519,rows=487,crestFocus=0.885,zFocus=0.903)

  result.openBed(handBed)
  result.openBed(strideBed)

proc sandShader(p:ShadingPoint,r:var SurfaceResponse) {.gcsafe,raises:[].} =
  r.dye=r.dye*(1+0.11*valueNoise3(p.position.rawVec3*17,71))
let sand=enamel(vec3(0.52,0.313,0.149),0,0.83).coated(shader=sandShader)
let fines=enamel(vec3(0.61,0.425,0.247),0,0.81)

proc treadShader(take:ContactTake):string =
  # Record the leading patch until it lifts. Use the measured world-space
  # limit on the edit clock rather than predicting distance from a timer.
  result="const float noseZ[]=float[]("
  var limit= -100'f32
  for f in 0..story.brace.frame:
    let p=take.inSand(Tick(f*2000))
    let patch=p.pos(p.sides[starboard].wheels[0])
    if patch[1]<tireR+0.015:limit=max(limit,patch[2])
    if f>0:result.add ","
    result.add formatFloat(limit,ffScientific,7)
  result.add ");\nconst float bend=" & $duneBend & ";\nconst float straightEnd=" & $(duneStraight-bogieZ) & ";\n"

const sandGlsl="""
void evalProceduralMaterial(uint id,vec3 p,vec3 lp,inout vec3 dye,
    inout float rough,inout float metal,inout float coat,inout float cr,inout vec3 N) {
  if(id!=1u)return;
  float dist=length(eyeScale.xyz-p);
  float warp=fbm3(p*.36,3,6427u);
  float field=fbm3(p*.084,4,6407u);
  float grain=valueNoise3(p*115.,64u);
  float ripples=(1.-smoothstep(13.,58.,dist))*smoothstep(.89,.99,N.y);
  float phi=19.5*p.x+46.*p.z+11.5*field+4.7*warp;
  float rib=cos(phi+.54*sin(phi));
  float crust=fbm3(p*vec3(4.7,3.,9.2),3,6537u);
  float minor=cos(48.*p.x+92.*p.z+9.*field+3.*warp+crust);
  float scoured=smoothstep(-.46,.58,warp+.47*field+.6*crust);
  rib=mix(rib,cos(31.*p.x+38.5*p.z-9.*field+4.*warp),scoured);
  rib=(rib+.44*minor)*(.54+.76*scoured);
  float sweep=sin(p.x*.85+p.z*1.45+field*3.8);
  float bank=(1.-smoothstep(4.7,5.4,abs(p.x)))*(1.-smoothstep(6.2,7.2,abs(p.z)));
  float cut=bank*smoothstep(.008,.13,-p.y);
  float heap=bank*smoothstep(.012,.12,p.y);
  ripples*=1.-max(heap,cut);
  dye*=1.-cut*.37+heap*(.12+.27*grain);
  dye*=1.+.18*crust+.055*sweep+.045*minor*ripples;
  float frame=clamp(clipPlanes.z*24.,0.,float(noseZ.length()-2));
  float limit=mix(noseZ[int(frame)],noseZ[int(frame)+1],fract(frame));
  float runout=min(0.,p.z+straightEnd);
  float lateral=p.x-.5*bend*runout*runout;
  float tracks=(1.-smoothstep(.154,.262,abs(abs(lateral)-1.62)))*smoothstep(-49.,-43.,p.z)
    *(1.-smoothstep(-.21,.06,p.z-limit));
  float mark=sin(p.z*63.7+13.*abs(abs(lateral)-1.62));
  float grit=grain*(1.-smoothstep(6.,22.,dist));
  dye*=1.+.21*field+.079*warp+.09*grit+.036*ripples*rib-tracks*(.17+.069*mark);
  N=normalize(N+vec3(.065,0,.131)*rib*ripples*(1.-tracks)+
    vec3(.05,.0,.046)*grit+vec3(.084,0,.095)*tracks*mark);
}
"""

proc sky(eye:Point[World],ray:Direction[World],t:Tick):Vec3 {.gcsafe,raises:[].} =
  let d=ray.rawVec3
  let sky=arrakisDesertSky(eye,ray,t)
  lerp(sky,vec3(0.104,0.213,0.358),0.64*smoothstep(0.0,0.52,d[1]))

proc scree(a:var Sculpture) =
  # Sparse fractured sandstone collects along the hardpan margins.
  let stone=enamel(vec3(0.204,0.107,0.055),0.04,0.85)
  var kit:array[5,Mesh]
  for i in 0..4:
    kit[i]=buildFracturedRockSlabMesh(1,0.49,0.82,rings=8,slices=10,seed=811'u32+i.uint32)
  for i in 0..<481:
    let r=variation(8104,i)
    let s=if i mod 2==0:1'f32 else: -1'f32
    let x=r.draw(0,if i<245:3.32 elif i<357:4.35 else:5.2,6.5)*s
    let z=if i<245:r.draw(1,-18,5) elif i<357:r.draw(1,-30,-18) else:r.draw(1,-46,-30)
    if abs(x-3.67)<1.28 and abs(z-0.53)<2.16:continue
    let h=arrakisDuneSample(x,z).h
    let floor=(h-4.1)*smoothstep(0,18,abs(x)-5.7)
    let size=0.022+0.247*pow(r.draw(2),5)
    a.put(root(),"shale" & $i,kit[i mod kit.len],stone,
      moveBy(x,floor+size*0.036,z)*ry(r.draw(3,0,360))*rz(r.draw(4,-13,13))*stretch(size,size,size))

proc desert(take:ContactTake,wind:DustWake,ground:Interdune,pressureStudy=false,study="",master=wideMaster):SceneStage =
  let timeline=if study in ["wide","wide-scout","wide-review","rail-scout"]:story.plan.singleAngle(master) else:story.plan
  let planet=staticSet(a):
    a.put(root(),"erg",ergMesh(),sand)
    a.scree()
  var climate=defaultEnvClimate()
  climate.sunDir=unit(vec3(-0.80,0.569,-0.475))
  climate.sunColor=vec3(12.0,8.96,5.73)
  climate.sunDiameterDeg=1.02
  climate.bounces=3
  climate.film=fmAgX
  climate.exposure=0.79
  climate.grain=0.009
  climate.bloom=0.022
  climate.halation=0.01
  climate.vignette=0.21
  climate.wind=crosswind
  proc frame(t:Tick):tuple[eye,aim:Point[World],mm:float32] =
    let track=timeline.actionAt(t)
    let screen=float32(int64(t))/2000
    result=camera(take.inSand(t),float32(int64(track.source))/2000,screen,track.angle)
    if study=="axle-scout":
      let center=take.inSand(t).body.translationPart[2]+0.85*phase(screen,72,91)-1.67*phase(screen,106,142)
      result.eye=worldPoint(10,1.69,center)
      result.aim=worldPoint(1.3,1.71+0.49*phase(screen,68,90)+2.12*phase(screen,105,132),center)
      result.mm=38-10*phase(screen,65,84)
    elif study in ["front","side"]:
      result.eye=if study=="side":worldPoint(16,2.45,-1) else:worldPoint(0,2.45,15)
      result.aim=worldPoint(0,3.55,-1)
      result.mm=38-10*phase(screen,65,84)
    elif pressureStudy:
      result.eye=worldPoint(5.85-0.024*(screen-86),0.77+0.011*(screen-86),5.23-0.009*(screen-86))
      result.aim=worldPoint(3.69,0.45,0.84)
      result.mm=62
  result=sceneStage:
    climate climate, sky=sky
    layer:
      let sample=timeline.actionAt(ctx.tick)
      let f=float32(int64(sample.source))/2000
      let p=take.inSand(ctx.tick)
      let c=frame(ctx.tick)
      let close=sample.angle==visor
      let focus=length((c.eye-c.aim).rawVec3)-(if close:0.66'f32 else:0'f32)
      let mm=if sample.angle==tracking:c.mm-1.82*pulse(f,0,38,81) else:c.mm
      ex.photograph(lens(mm,24,if close:2.8 else:5.6),metres(focus),samplePupilOnce=true)
      ex.art.placeSet(planet)
      ex.art.put(root(),"handPrint",ground.hand.sandMesh(ctx.seconds),sand)
      ex.art.put(root(),"footPrint",ground.boots.sandMesh(ctx.seconds),sand)
      let first=ex.art.pieces.len
      ex.art.dress(p,f,rigFrame(ctx.tick))
      for i in first..<ex.art.pieces.len:
        ex.art.pieces[i].finish=ex.art.pieces[i].finish.sandPacked
      let airborne=wind.grains(ctx.seconds)
      if airborne.triangles.len>0:ex.art.put(root(),"ejecta",airborne,fines)
  var previous=tracking
  for f in 0..<filmFrames:
    let t=Tick(f*2000)
    let angle=timeline.actionAt(t).angle
    if f==0 or angle!=previous:
      result.addShot($angle,t,(proc(t:Tick):Point[World]=frame(t).eye),
        (proc(t:Tick):Point[World]=frame(t).aim),mm=frame(t).mm,gateMm=24)
      previous=angle

proc main() =
  if paramCount() notin 4..5:quit "erg TAKE.json sounds.json wide|wide-scout|axle-scout|scout|front|side|detail|locked|hand|film|wide-review|rail-scout DIRECTORY [wide|skimmer|crane|ridge|aft|pursuit]"
  if paramCount()==5 and paramStr(3) notin ["wide","wide-review","wide-scout"]:
    quit "Select a master only for wide, wide-review or wide-scout"
  let master=if paramCount()==5:masterAngle(paramStr(5)) else:wideMaster
  let motion=machine.machine.readRigid(paramStr(1)).onSand(locked=paramStr(3)=="locked")
  let ground=motion.impressions()
  var wind=impactWind(motion,ground,parseFile(paramStr(2)))
  wind.landOn(proc(x,z,sec:float32):float32 =
    ground.hand.sandHeight(x,z,sec)+ground.boots.sandHeight(x,z,sec))
  let movie=desert(motion,wind,ground,paramStr(3) in ["hand","detail","locked"],paramStr(3),master).compileEdit()
  let shader=motion.treadShader & sandGlsl & wind.dustGlsl(0.005)
  let dir=paramStr(4)
  let device=getEnv("SCULPT_GPU","7900 XTX")
  case paramStr(3)
  of "rail-scout":
    var passes:seq[Edit]
    for angle in skimmer..high(Angle):
      passes.add desert(motion,wind,ground,false,"rail-scout",angle).compileEdit()
    for f in [0,38,69,86,96,106,112,122,130,156,196,240,267,294]:
      var views:seq[Composition]
      for pass in passes:views.add pass.compositionAt(Tick(f*2000))
      views.renderGpuSurvey(dir / $f,f,device,take(420,7,12,height=180).finalRender,
        extraMaterialGlsl=shader,shaderBindings= @[sandShader])
  of "wide-review":
    movie.renderGpuFinal(dir/"film",0,filmFrames,device,take(700,10,12,height=300).finalRender,
      extraMaterialGlsl=shader,shaderBindings= @[sandShader],pipeline=true,overlap=true)
  of "front","side":
    movie.renderGpuFinal(dir/"film",84,story.upright.frame,device,
      take(504,14,12,height=216).finalRender,extraMaterialGlsl=shader,
      shaderBindings= @[sandShader],pipeline=true,overlap=true)
  of "wide-scout","axle-scout","scout","detail","locked":
    let marks=if paramStr(3) in ["detail","locked"]: @[82,84,86,88,91,94,99,104,108,110,112,114,124,131]
              elif paramStr(3)=="axle-scout": @[30,42,51,55,60,65,70,75,78,80,82,85,88,92,98,104,112,118,121,125,129,134,142,155,180,240,294]
              elif paramStr(3)=="wide-scout": @[0,6,12,18,24,30,36,42,48,51,54,57,60,63,66,69,72,75,77,78,79,80,81,82,83,85,87,89,91,93,95,97,99,101,103,105,109,112,114,115,120,123,125,132,141,155,165,179,188,202,218,230,237,240,241,248,260,274,284,294]
              else: @[0,48,85,87,90,94,100,108,111,115,120,124,128,132,136,140,144,148,152,155,156,182,194,224,240,244,253,294]
    for f in marks:
      @[movie.compositionAt(Tick(f*2000))].renderGpuSurvey(dir / $f,f,device,
        take(574,12,12,height=246).finalRender,extraMaterialGlsl=shader,shaderBindings= @[sandShader])
  of "hand":
    movie.renderGpuFinal(dir/"film",79,132,device,take(840,19,12,height=360).finalRender,
      extraMaterialGlsl=shader,shaderBindings= @[sandShader],pipeline=true,overlap=true)
  of "wide","film":
    movie.renderGpuFinal(dir/"film",0,filmFrames,device,take(1260,17,12,height=540).finalRender,
      extraMaterialGlsl=shader,shaderBindings= @[sandShader],pipeline=true,overlap=true)
  else:quit "Choose wide, wide-scout, axle-scout, scout, detail, locked, hand or film"
main()
