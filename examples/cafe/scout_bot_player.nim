## The test bay. Every moving detail rides one of the baked rigid bodies.
import std/[os,math,json,strutils]
import sculpt/[rigid,cinema,finalrender,foley,surface]
import ./scout_bot

let
  shell=enamel(vec3(0.78,0.79,0.74),0.27,0.31,coat=0.48)
  safety=enamel(vec3(0.98,0.185,0.015),0.28,0.29,coat=0.38)
  edge=enamel(vec3(0.075,0.115,0.15),0.7,0.28)
  joint=enamel(vec3(0.019,0.032,0.048),0.54,0.36)
  glass=enamel(vec3(0.002,0.02,0.036),0.45,0.14,coat=0.91)
  steel=enamel(vec3(0.42,0.49,0.54),0.87,0.26)
  glow=enamel(vec3(0.33,0.82,1),0.2,0.25,glow=vec3(0.2,4.6,7.2))
  amber=enamel(vec3(1,0.3,0.03),0.2,0.28,glow=vec3(3.8,0.47,0.02))
  black=enamel(vec3(0.014,0.022,0.038),0.1,0.54)
  roller=revolve(@[(0'f32,-0.5'f32),(0.92,-0.5),(1.0,-0.43),(1.0,0.43),(0.92,0.5),(0,0.5)],48)
  ring=torus(1,0.039,56,8)
  cube=blockMesh(bevel=metres(0.047),segments=2)

proc bar(a:var Sculpture,m:Mount,id:string,mat:Finish,x,y,z,w,h,d:float32) =
  a.put(m,id,cube,mat,moveBy(x,y,z)*stretch(w,h,d))
proc dial(a:var Sculpture,m:Mount,id:string,mat:Finish,x,y,z,r,d:float32) =
  a.put(m,id,roller,mat,moveBy(x,y,z)*pitch(radians(Turn/4))*stretch(r,d,r))
proc axle(a:var Sculpture,m:Mount,x,y,z,r,d:float32) =
  let s=m.child("axle",moveBy(x,y,z))
  a.dial(s,"case",joint,0,0,0,r,d)
  a.dial(s,"rim",steel,0,0,d/2,r*0.77,0.003)
  a.dial(s,"hub",edge,0,0,d/2+0.002,r*0.61,0.003)
  a.dial(s,"bolt",safety,0,0,d/2+0.004,r*0.28,0.002)

proc housing(a:var Sculpture,m:Mount) =
  a.bar(m,"keel",joint,0,0,0,0.182,0.216,0.146)
  a.bar(m,"cap",shell,0,0.092,0,0.182,0.033,0.146)
  a.bar(m,"belt",edge,0,-0.074,0.001,0.182,0.059,0.146)
  a.bar(m,"chin",safety,0,-0.091,0.071,0.107,0.023,0.011)
  a.dial(m,"collar",steel,0,0.009,0.071,0.064,0.012)
  a.dial(m,"iris",joint,0,0.009,0.077,0.058,0.006)
  a.dial(m,"plate",safety,0,0.009,0.08,0.042,0.003)
  a.dial(m,"lens",glass,0,0.009,0.082,0.036,0.002)
  a.dial(m,"lamp",glow,0,0.009,0.083,0.022,0.001)
  for i in 0..15:
    let s=m.child("vent" & $i,moveBy(0,0.009,0.08)*roll(radians(i.float32*Turn/16)))
    a.bar(s,"mark",steel,0,0.05,0,0.003,0.009,0.001)
  for i in [-1'f32,1'f32]:
    a.bar(m,"root" & $i,edge,i*0.096,0.094,0,0.036,0.016,0.063)
  a.bar(m,"neck",edge,0,0.101,-0.088,0.061,0.018,0.054)
  a.bar(m,"spine",edge,0,-0.067,-0.106,0.066,0.072,0.085)

proc head(a:var Sculpture,m:Mount) =
  a.bar(m,"stem",joint,0,0.057,0.017,0.041,0.032,0.03)
  a.bar(m,"helmet",shell,0,0,0,0.152,0.096,0.079)
  a.bar(m,"mask",joint,0,0.002,-0.039,0.141,0.070,0.018)
  a.bar(m,"visor",glass,0,0.002,-0.049,0.125,0.05,0.007)
  for i in [-1'f32,1'f32]:
    let s=m.child("optic" & $i,moveBy(i*0.031,0,-0.054))
    a.bar(s,"lamp",glow,0,0,0,0.033,0.011,0.003)
    a.bar(s,"ear",safety,i*0.043,0,0.052,0.013,0.061,0.053)
  a.bar(m,"notch",safety,0,-0.038,-0.037,0.034,0.017,0.013)

proc plates(a:var Sculpture,m:Mount,b:Part,sign:float32) =
  let w=b.size[0]
  let h=b.size[1]
  let d=b.size[2]
  if b.name.startsWith("guard"):
    a.bar(m,"shell",shell,0,0,0,w,h,d)
    a.bar(m,"rail",joint,sign*0.031,0,0.014,0.011,0.189,0.003)
    a.bar(m,"inset",edge,-sign*0.014,0.05,0.015,0.048,0.074,0.003)
    for i in 0..5:
      a.bar(m,"fin" & $i,steel,-sign*0.014,0.027+0.01*i.float32,0.017,0.038,0.003,0.003)
    a.bar(m,"stripe",safety,0,-0.033,0.016,w,0.032,0.004)
    a.bar(m,"light",amber,0,-0.033,0.019,0.034,0.005,0.002)
    a.axle(m,sign*0.044,-0.105,0,0.018,0.042)
  else:
    let tip=b.name.startsWith("tip")
    a.bar(m,"body",joint,0,0,0,w,h,d)
    a.bar(m,"enamel",if tip:safety else:shell,0,0,d/2,w*0.92,h-0.015,0.009)
    a.bar(m,"edge",if tip:safety else:shell,sign*w/2,0,0,0.005,h-0.012,d-0.011)
    a.bar(m,"badge",edge,0,0,d/2+0.005,w*0.7,0.079,0.004)
    for i in 0..4:
      a.bar(m,"vent" & $i,steel,0,(i.float32-2)*0.012,d/2+0.008,0.015,0.004,0.002)
    if tip:
      a.axle(m,-sign*0.0205,-0.087,0,0.020,0.154)
      a.bar(m,"bar",glow,0,0.062,d/2+0.005,0.018,0.006,0.002)
      a.bar(m,"trim",edge,sign*0.017,0,0,0.004,0.115,0.044)
    else:
      a.axle(m,0,0.102,0,0.023,0.16)
      a.bar(m,"trim",safety,0,0.059,d/2+0.006,w,0.016,0.003)

let stage=staticSet(a):
  let b=root()
  a.bar(b,"floor",black,0,-0.207,0,8,0.04,8)
  a.bar(b,"backdrop",black,0,0,-1.25,8,5,0.06)
  a.bar(b,"stand",edge,0,-0.025,-0.125,0.047,0.25,0.044)
  for i in -12..12:
    let x=i.float32*0.213
    a.bar(b,"seam" & $i,joint,x,0,-1.19,0.035,4,0.07)
    if abs(i) mod 3==2:
      a.bar(b,"line" & $i,glow,x,0.15,-1.15,0.008,1.15,0.012)
  a.put(b,"base",roller,joint,moveBy(0,-0.171,0)*stretch(0.394,0.032,0.394))
  a.put(b,"platform",roller,edge,moveBy(0,-0.152,0)*stretch(0.366,0.012,0.366))
  a.put(b,"track",torus(0.341,0.0017,112,8),glow,moveBy(0,-0.146,0))
  for i in 0..47:
    a.put(b,"mark" & $i,cube,if i mod 6==0:safety else:steel,
      yaw(radians(i.float32*Turn/48))*moveBy(0,-0.145,0.318)*stretch(0.004,0.001,0.018))
  a.lightPanel(b,"kicker",metres(1.6),metres(0.28),vec3(3,7.8,12),
    moveBy(0,1.16,-0.66)*pitch(radians(0.87)))
  a.lightPanel(b,"warm",metres(0.38),metres(1.15),vec3(13,6,1.9),
    moveBy(1.85,0.46,0.01)*yaw(radians(-1.28)))
  a.lightPanel(b,"fill",metres(1.1),metres(0.49),vec3(3.2,3.9,5.7),
    moveBy(-0.49,0.85,0.94)*pitch(radians(2.3)))

func sky(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.24,0.31,0.48)*(0.38+0.61*max(0'f32,d.rawVec3[1]))

func camera(t:Tick):tuple[eye,aim:Point[World]] =
  let u=int64(t).float32/(frameCount*2000)
  let f=sin(u*Turn/2)
  let opened=smoothstep(0.022,0.162,u)-smoothstep(0.864,0.986,u)
  let dist=0.963+0.855*opened+0.08*f
  let yaw=0.58*cos(u*Turn/2)
  (worldPoint(dist*sin(yaw),0.482-0.127*f,dist*cos(yaw)),worldPoint(0,0.194+0.018*f,0))

proc score(motion:RigidTake,dest:string) =
  # Measure rotation relative to the parent. A carried joint stays quiet.
  var s=soundStage(Tick(frameCount*2000))
  for h in podRig.hinges:
    let parent=podRig.partIndex(h.support)
    let child=podRig.partIndex(h.load)
    var prior:Pose
    for k in 0..<podRig.steps:
      let t=Tick(k*podRig.stepTicks)
      let part=motion.rigidPose(child,t)
      let local=inverse(motion.rigidPose(parent,t)).value*part
      var delta=0'f32
      if k>0:
        for i in 0..2:
          for j in 0..2:
            let change=local.cols[i][j]-prior.cols[i][j]
            delta+=change*change
      prior=local
      let c=camera(t)
      s.control(h.load,t,sqrt(delta/2)*48000/podRig.stepTicks.float32,
        listener(c.eye,c.aim),Point[World](part.translationPart))
  writeFile(dest/"motors.json",$s.cueSheet)

proc run() =
  if paramCount()!=3:quit "scout_bot_player TAKE.json proof|film DEST"
  let motion=podRig.readRigid(paramStr(1))
  let dest=paramStr(3)
  createDir(dest)
  motion.score(dest)
  proc view(t:Tick):Exposure =
    let c=camera(t)
    result=composeShot(t,c.eye,c.aim)
    result.photograph(lens(51,24,8),metres(length((c.eye-c.aim).rawVec3)),samplePupilOnce=true)
    result.light.illuminate(sunlight(worldDirection(-0.76,0.86,0.58),vec3(3.32,3.15,2.86),degrees(9)),sky,2)
    result.light.film=fmAgXPunchy
    result.light.exposure=1.22
    result.art.placeSet(stage)
    for i,b in podRig.parts:
      let m=root().child(b.name,motion.rigidPose(i,t))
      case b.name
      of "core":result.art.housing(m)
      of "sensor":result.art.head(m)
      else:result.art.plates(m,b,if b.name.endsWith(".R"):1'f32 else: -1'f32)
  let device=getEnv("SCULPT_GPU","7900 XTX")
  let preset=take(640,8,12,height=360).finalRender
  case paramStr(2)
  of "proof":
    for f in [0,18,24,42,56,72,94,114,138,150,156,167]:
      let shot:Composition=view
      @[shot].renderGpuSurvey(dest / $f,f,device,preset)
  of "film":
    edit(view).renderGpuFinal(dest/"film",0,frameCount,device,preset,pipeline=true,overlap=true)
  else:quit "Expected proof or film"

run()
