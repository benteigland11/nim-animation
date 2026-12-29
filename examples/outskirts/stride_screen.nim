## One performance for all cameras and the post-motor gait trace.
import std/[os,strutils,math]
import sculpt/recovery
import ./arm_pass, ./passage, ./principals, ./steady, ./regain
from ./ensemble import builds
from ./fitting_check import fitReadings

proc trace(who:Player,take:BalanceTake) =
  let style=styles[who]
  func mark(t:Tick):WalkBeat=take.recoveryBeat(style,t)
  let drive=driveSkeleton(style,builds[who],mark,stopTick,take.recoveryMotors)
  echo "time,phase,side,hy,hz,ay,az,thigh,knee,pitch,hx,ax,force,stop,solez,pressure,speed"
  for i in 0..int(int64(stopTick) div bodyStep):
    let t=Tick(i*bodyStep)
    let f=take.balanceAt(t)
    let m=drive.motorFrame(t)
    doAssert m.normal==f.normal and not m.reachStop
    for j,l in drive.drivenBeat(t).gait.legs:
      let u=l.knee-l.hip
      let v=l.ankle-l.knee
      let a=arctan2(u[2],-u[1])
      var row= @[$(int64(t)/48000),$f.stridePhase,$j]
      for x in [l.hip[1]*1000,l.hip[2]*1000,l.ankle[1]*1000,l.ankle[2]*1000,
          radToDeg(a),radToDeg(a-arctan2(v[2],-v[1])),radToDeg(l.pitch),
          l.hip[0]*1000,l.ankle[0]*1000,f.normal[j].float32,ord(m.reachStop).float32,
          f.soles[j][2]*1000,f.pressure[1].float32*1000,f.state.velocity[1].float32]:
        row.add $x
      echo row.join(",")

proc checkFit(rig:Walker,who:Player) =
  echo "frame,back_mm,front_mm,ankle_mm,knee_mm,chest_mm,waist_mm,coatGap_mm,handGap_mm"
  for n in 62..87:
    let t=Tick(n*2000)
    let d=rig.sampleDrape(t)
    let body=lowerBody(rig.beatAt(t),d,rig.tissue.sampleLegs(t))
    let shell=rig.pants.dressedLegs(body,t)
    let tape=shell.trouserTape
    var row= @[$n,$d.hemOverhang(shell),$d.hemOverhang(shell,true),$tape.cuffMm,$tape.kneeMm]
    for j in [12,waistRow]:
      row.add $(1000*length((d.garment[j*drapeCols]-d.body[j*drapeCols]).rawVec3))
    let z=fitReadings(rig,who,t)
    row.add $(1000*z.coat)
    row.add $(1000*z.hand)
    echo row.join(",")

proc tracePanels(rig:Walker,who:Player,cut:string) =
  # Project corresponding garment and body stations onto the two side
  # axes in collar space. The final four distances use rendered surfaces.
  echo "actor,frame,cut,rib_R_mm,waist_R_mm,hem_R_mm,rib_L_mm,waist_L_mm,hem_L_mm,hand_to_trousers_mm,top_to_trousers_mm,right_hand_to_top_mm,left_hand_to_top_mm"
  for n in 52..77:
    let t=Tick(n*2000)
    let d=rig.sampleDrape(t)
    var hands:array[2,float32]
    let gap=rig.fitReadings(who,t,addr hands)
    let back=inverse(rig.actingAt(t).body.collar).value
    var row= @[$who,$n,cut]
    for c in [drapeCols div 4,3*drapeCols div 4]:
      let angle= -2*PI.float32*c.float32/drapeCols
      let radial=vec3(sin(angle),0,cos(angle))
      for j in [12,waistRow,drapeRows]:
        let i=j*drapeCols+c
        let body=apply(back,d.body[i]).rawVec3*1000
        let cloth=apply(back,d.garment[i]).rawVec3*1000
        row.add formatFloat(dot(cloth-body,radial),ffDecimal,3)
    for distance in [gap.hand,gap.coat,hands[0],hands[1]]:
      row.add $(distance*1000)
    echo row.join(",")

proc traceCaps(rig:Walker,who:Player,cut:string) =
  echo "actor,frame,cut,side,warp,turn_deg"
  for n in 52..77:
    var art:Sculpture
    art.addWalker(who,Tick(n*2000),rig)
    var found=0
    for piece in art.pieces:
      for side in [-1,1]:
        if piece.id.string.endsWith("/tailoring/sleeve" & $side):
          inc found
          for col,turn in piece.mesh.capTurns:
            echo who,",",n,",",cut,",",side,",",col,",",turn
    doAssert found==2

proc traceChest(rig:Walker) =
  echo "frame,row,sternum_mm,pec_R_mm,pec_L_mm,spine_mm,blade_R_mm,blade_L_mm"
  for n in 52..103:
    let section=rig.actor.torsoSection(Tick(n*2000))
    for row,d in section.thoraxProfile:
      echo n,",",row,",",d.sternum,",",d.pectoralR,",",d.pectoralL,",",
        d.spine,",",d.bladeR,",",d.bladeL

proc armTrace(rig:Walker,take:BalanceTake) =
  # Sample the same posed chain and palm mount that the clay renderer uses.
  echo "frame,side,phase,upper,elbow,wrist,palm,reach,outward_mm,ankle_mm,curl,thumb,index,middle,ring,little"
  for k in 0..<durationFrames*5:
    let t=Tick(k*400)
    let w=rig.beatAt(t)
    let skeleton=rig.actor.bonesAt(t)
    let anchors=rig.actor.handAnchors(skeleton)
    for i,arm in skeleton.arm:
      let mount=w.swingingWrist(anchors,i==1)
      let palm=apply(mount,localPoint(0,0.055,0)).rawVec3-arm[2]
      let a=arm[1]-arm[0]
      let b=arm[2]-arm[1]
      template tilt(d:Vec3):float32=radToDeg(arctan2(d[2],-d[1]))
      echo k/5,",",i,",",take.balanceAt(t).stridePhase,",",tilt(a),",",tilt(b)-tilt(a),
        ",",tilt(palm)-tilt(b),",",tilt(palm),",",(a[2]+b[2])/(length(a)+length(b)),
        ",",1000*(2*i.float32-1)*(a[0]+b[0]),",",1000*(w.gait.legs[i].ankle-w.gait.pelvis)[2],
        ",",w.walkingCurl(i==1),",",w.digitFollow[i].join(",")

when isMainModule:
  let args=commandLineParams()
  if args.len<2 or (args[0] notin ["--trace","--fit","--panels","--caps","--thorax","--arms"] and args.len<4):
    quit "stride_screen folder actor width workers [frames] | --trace actor | --fit actor | --panels actor | --caps actor | --thorax actor | --arms actor"
  let who=Player(parseInt(args[1]))
  let chain=if getEnv("ARM_CONTROL")=="1":SwingChain() else:swingChain()
  let plan=walkingIntent(manners[who],cycle=measuredStep,chain=chain)
  let take=armPass(who,plan)
  doAssert take.balanceAt(stopTick).phase!=lost and int64(take.lastBalanceTick)==int64(stopTick)
  if args[0]=="--trace":trace(who,take)
  else:
    let form=getEnv("FORM_STUDY")=="1" and args[0] notin ["--fit","--panels","--caps"]
    let free=steadyBody(who,take,frameCount=durationFrames)
    if args[0]=="--arms":
      free.armTrace(take)
      quit(0)
    if args[0]=="--thorax":
      free.traceChest()
      quit(0)
    let control=getEnv("FIT_CONTROL")=="1"
    let cut=if control:"old" elif getEnv("FIT_CONTROL")=="panels":"final" else:"profiles"
    let looks=if control:originalStreet
              elif getEnv("FIT_CONTROL")=="panels":panelStudy
              else:streetClothes
    let actor=if form:free else:free.dressed(looks)
    if form:doAssert actor.wardrobe==nil and actor.pants==nil
    if args[0]=="--fit":
      actor.checkFit(who)
      quit(0)
    if args[0]=="--caps":
      actor.traceCaps(who,cut)
      quit(0)
    if args[0]=="--panels":
      actor.tracePanels(who,cut)
      quit(0)
    let angle=if getEnv("OBLIQUE")=="1": -0.78'f32
              elif getEnv("REVERSE")=="1": -2.36'f32
              elif getEnv("BACK")=="1":PI.float32
              elif getEnv("FRONT")=="1":0'f32 else: -1.53'f32
    renderReturn(who,actor,args,angle,upperBody=getEnv("UPPER")=="1",formStudy=form)
