## Solt smooths the front of the uniform, releases it and looks up.
import std/math
import sculpt/[cinema,tailoring,handrig,fingerdrive]
import ./ensemble, ./principals, ./fitting

func handPath(t:Tick):tuple[hand:Pose,pole:Point[Local]] =
  let time=int64(t).float32/48000
  let lift=ease(0.08,0.78,time)-ease(1.54,2.17,time)
  let touch=ease(0.47,0.87,time)-ease(1.39,1.68,time)
  let slide=ease(0.87,1.37,time)
  let turn=stanceAt(avenSolt,t).turn
  let space=moveBy(0,0,-0.023)*yaw(radians(turn))*moveBy(0,0,0.023)
  let x= -0.167+0.017*lift+0.009*slide*lift
  let y= -0.585+0.227*lift-0.065*slide*lift
  let z=0.184+0.063*lift-(0.1824-0.022*slide-0.0104*ease(0.85,1.18,time)-0.003*ease(1.21,1.4,time))*touch
  result.hand=space*moveBy(x,y,z)*yaw(radians(Turn/2-0.57-0.20*touch))*roll(radians(1.72-0.88*lift))*
    pitch(radians(-0.22*(1-lift)))*stretch(-1,1,1)
  result.pole=apply(space,localPoint(-0.354,-0.64,0.151))

func smoothCoat*(t:Tick):tuple[hand:Pose,pole:Point[Local]] =
  # A rigid palm lacks the yielding wrist of the driven version.
  result=handPath(t)
  let seconds=int64(t).float32/48000
  let landing=ease(0.72,0.90,seconds)-ease(0.95,1.10,seconds)
  result.hand=moveBy(0,0,0.0049*landing)*result.hand

func relaxed():HumanHandPose =
  var p=defaultHumanHandPose()
  p.thumbMeta=joint(6,-2,3)
  p.indexProx=joint(3,-10,0)
  p.middleMid=joint(2)
  p.ringProx=joint(2,7,1)
  p.ringMid=joint(5)
  p.pinkyProx=joint(2,12,0)
  p.pinkyMid=joint(8)
  p

proc palm*():HandModel=castHand(relaxed(),1)

func tension*(t:Tick):array[5,float32] =
  # Prepare the thumb and index first, allow the little finger to trail.
  # Leave a little flex at first touch, then spread against resistance.
  let seconds=int64(t).float32/48000
  for i in 0..4:
    let phase=i.float32
    let unfold=ease(0.12+phase*0.038,0.84+phase*0.034,seconds)
    let relax=ease(1.52-phase*0.019,2.19-phase*0.034,seconds)
    let flex=[0.01'f32,0.63,0.59,0.335,0.005][i]
    let trail=ease(0.94,1.35,seconds)*[0'f32,0.0,0.12,0.24,0.42][i]
    let stroke=flex+trail
    result[i]=(1-unfold)*(0.70+phase*0.05)+unfold*(stroke*(1-relax)+relax*(0.50+phase*0.11))

func press(t:Tick):tuple[hand:Pose,pole:Point[Local]] =
  result=handPath(t)
  let seconds=int64(t).float32/48000
  let load=ease(0.4,0.81,seconds)-ease(1.43,1.74,seconds)
  result.hand=result.hand*moveBy(0,0.007,0)*pitch(radians(0.16*load))*
    yaw(radians(-0.129*load))*moveBy(0,-0.007,0)
  result.pole=result.pole+localOffset(0,0,-0.055*load)
  result.hand=moveBy(0,0,load*(0.0014+0.0024*ease(0.93,1.15,seconds)))*result.hand

const smoothing* = fingerPlan:
  thumb 20,18,10,3,7
  index 18,28,13,-7
  middle 21,31,14,1
  ring 24,34,16,6
  little 28,36,18,11

proc responsiveReach*(contact=true):SleeveReach =
  let open=palm()
  result=prepareReach(open.flesh,press,contact=contact)
  result.articulate(open.flesh,driveHand(relaxed(),smoothing,tension).bendTargets,tension)

proc torqueReach*(contact=true):SleeveReach =
  result=prepareReach(palm().flesh,press,contact=contact)
  result.actuate(driveHand(relaxed(),smoothing,tension))

proc study(hand:HandModel,t:Tick,d:DrapeFrame,angle:float32):Exposure =
  result=fitting(avenSolt,t,angle,d)
  let collar=direction(avenSolt,castList[avenSolt].role,t).body.collar
  let site=root().child("right",collar*d.reachedHand)
  var model=hand
  model.flesh=d.tuckWrist(hand.flesh)
  result.art.addHand(site,model,castSkin(vec3(0.165,0.082,0.046)))

func movement(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  # Unsigned distance between the same point on the two render meshes.
  let mm=length(p.varying)*1000
  let blue=vec3(0.028,0.074,0.125)
  let cyan=vec3(0.019,0.49,0.54)
  let gold=vec3(1,0.51,0.034)
  let red=vec3(1,0.07,0.012)
  let a=ease(0,1,mm)
  let b=ease(1,3,mm)
  let c=ease(3,6,mm)
  s.dye=((blue*(1-a)+cyan*a)*(1-b)+gold*b)*(1-c)+red*c
  s.emission=s.dye*0.16

func background(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.018,0.027,0.044)*(1+0.82*d.rawVec3[1])

proc field(t:Tick,d,control:DrapeFrame):Exposure =
  # Display both tubes and the coat without skin, facings or trim.
  # Hold pose, rest pattern, gravity and the contact surface fixed.
  let body=direction(avenSolt,castList[avenSolt].role,t).body
  var live,base:Sculpture
  live.dressPlayer(avenSolt,t,body,d)
  base.dressPlayer(avenSolt,t,body,control)
  result=composeShot(t,worldPoint(0,-0.26,1.69),worldPoint(0,-0.374,0))
  result.photograph(lens(58,26,11),metres(1.65))
  result.light.film=fmAgXPunchy
  result.light.illuminate(sunlight(worldDirection(-0.57,0.52,0.64),
    vec3(2.2,2.44,2.68),degrees(12)),background,2)
  let heat=enamel(vec3(1,1,1),0,0.75).coated(shader=movement)
  for i,piece in live.pieces:
    if piece.id.string notin ["/coat","/tailoring/sleeve-1","/tailoring/sleeve1"]:continue
    let mesh=piece.mesh
    let other=base.pieces[i].mesh
    doAssert piece.id.string==base.pieces[i].id.string and mesh.uv==other.uv
    for j,q in mesh.vertices:mesh.varying[j]=(q-other.vertices[j]).rawVec3
    result.art.put(root(),"panel" & $i,mesh,heat,body.collar)
  doAssert result.art.pieces.len==3

when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  from ../../cg/modeling_mesh_clearance_nim/src/mesh_clearance_lib import meshClearance
  proc clearances(pose:Exposure):array[3,float32] =
    # Check actual deformed vertices. Exclude the sewn-in upper sleeve
    # from the free forearm and keep raised details separate from the shell.
    type SurfaceMesh=tuple[points:seq[Vec3],faces:seq[array[3,int32]]]
    var coat,details,palm,arm:SurfaceMesh
    proc includePart(m:var SurfaceMesh,p:Piece,forearm=false) =
      let offset=int32(m.points.len)
      for v in p.mesh.vertices:m.points.add apply(p.toWorld,v).rawVec3
      for f in p.mesh.triangles:
        if forearm and p.mesh.uv[f[0]][1]<7'f32/12:continue
        m.faces.add [f[0]+offset,f[1]+offset,f[2]+offset]
    for p in pose.art.pieces:
      let id=p.id.string
      case id
      of "/coat":coat.includePart(p)
      of "/right/flesh":palm.includePart(p)
      of "/tailoring/sleeve-1":arm.includePart(p,true)
      of "/tailoring/side-1/sleeve":arm.includePart(p,true)
      else:
        if id.startsWith("/tailoring/cuff/"):arm.includePart(p)
        elif id.startsWith("/tailoring/") and not id.contains("sleeve"):
          details.includePart(p)
    proc gap(a,b:SurfaceMesh):float32 =
      meshClearance(a.points,a.faces,b.points,b.faces).distance.float32*1000
    [gap(coat,palm),gap(details,palm),min(gap(coat,arm),gap(details,arm))]

  let args=commandLineParams()
  let hand=palm()
  let enabled="--free" notin args
  var cloth=tailoredSleeves
  if "--flat" in args:cloth.reserve=0
  let rig=wardrobeRig(avenSolt,torqueReach(enabled),cloth=cloth)
  let angle=if "--side" in args: -0.52'f32 else:0.105'f32
  let reference=if "--map" in args or "--gaps" in args:wardrobeRig(avenSolt,torqueReach(false),cloth=cloth) else:nil
  proc shot(t:Tick):Exposure=
    let d=rig.sampleDrape(t)
    if "--map" in args:return field(t,d,reference.sampleDrape(t))
    result=study(hand,t,d,angle)
    if "--elbow" in args:
      result.art.camera.target=worldPoint(-0.212,-0.35,0.075)
      result.art.camera.eye=worldPoint(-0.464,-0.243,1.27)
      result.photograph(lens(65,26,12),metres(1.24))
    elif "--detail" in args:
      let seconds=int64(t).float32/48000
      let reach=ease(0.04,0.79,seconds)-ease(1.44,2.18,seconds)
      let sweep=ease(1.28,1.70,seconds)-ease(1.77,2.20,seconds)
      let low=1-ease(0.15,0.59,seconds)+ease(1.75,2.12,seconds)
      let aim=worldPoint(-0.098-0.016*reach+0.09*sweep+0.035*ease(1.8,2.16,seconds),
        -0.455+0.115*reach-0.008*low-
        0.037*ease(0.96,1.37,seconds)*reach,0.17-0.078*reach)
      result.art.camera.target=aim
      result.art.camera.eye=aim+Direction[World](vec3(-0.32+0.17*low,0.095-0.35*low,1.21))
      result.photograph(lens(78,26,14),metres(1.22))
    else:
      # Keep the moving elbow in frame on the outward swing.
      result.art.camera.target=worldPoint(-0.046,-0.226,0)
      result.photograph(lens(53,26,7.1),metres(1.66))
  if "--motors" in args:
    echo "tick,axis,angle_rad,speed_rad_s,motor_Nm,contact_Nm"
    for tick in countup(0,53*2000,drapeStep):
      for i,s in rig.jointTrace(Tick(tick)):
        echo tick,",",i,",",s.angle,",",s.speed,",",s.motor,",",s.contact
  elif "--folds" in args:
    echo "frame,side,ring,column,travel_mm"
    for n in 0..53:
      let d=rig.sampleDrape(Tick(n*2000))
      for side in 0..1:
        for i,x in d.sleeveProfile(side==1):
          echo n,",",side,",",i div cloth.columns,",",i mod cloth.columns,",",x*1000
  elif args.len==0 or args == @["--free"] or "--gaps" in args:
    if "--gaps" in args:
      echo "frame,hand_pairs,sleeve_pairs,max_extension,guard_overlap_mm,hand_coat_mm,hand_trim_mm,forearm_mm,max_travel_mm,sleeve_travel_mm,wrist_dx_mm,wrist_dy_mm,wrist_dz_mm,thumb_mm,index_mm,middle_mm,ring_mm,little_mm"
    for n in 0..53:
      let t=Tick(n*2000)
      let d=rig.sampleDrape(t)
      let m=d.report.metrics
      if "--gaps" in args:
        let gap=clearances(study(hand,t,d,angle))
        let base=reference.sampleDrape(t)
        var travel=0'f32
        for i,q in d.garment:travel=max(travel,length(q-base.garment[i])*1000)
        let wrist=(d.wristYield[0]-base.wristYield[0])*1000
        var sleeve=0'f32
        for i,q in d.sleevePoints[0]:
          sleeve=max(sleeve,length(q-base.sleevePoints[0][i])*1000)
        var digits=""
        for i,v in d.tips:digits.add "," & $(length(v-base.tips[i])*1000)
        echo n,",",d.handContacts,",",d.sleeveContacts,",",m.maxStretch,",",
          m.maxPenetration*1000,",",gap[0],",",gap[1],",",gap[2],",",travel,",",sleeve,",",wrist[0],",",wrist[1],",",wrist[2],digits
      else:
        var finger=0'f32
        for f in d.joints:finger=max(finger,abs(f.contact))
        echo n," ",d.handContacts," ",d.sleeveContacts," ",m.maxStretch," ",m.maxPenetration*1000," ",length(d.wristYield[0])*1000," ",finger*1000," ",m.stretchByKind[low(m.stretchByKind)]
  else:
    if args.len<4:quit "reach folder width samples workers [frame ...] [--side] [--detail|--elbow] [--flat] [--free] [--map]"
    createDir(args[0])
    let width=parseInt(args[1])
    let cfg=take(width,parseInt(args[2]),parseInt(args[3]),height=width*6 div 5)
    let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
    for n in 0..53:
      if args.len>4 and args[4][0]!='-' and $n notin args[4..^1]:continue
      let name=args[0]/align($n,4,'0')
      let picture=expose(shot,n,cfg,finish=clean)
      picture.writeFrame(name)
      echo name
