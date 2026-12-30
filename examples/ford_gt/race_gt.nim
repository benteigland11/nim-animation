## Track version, sharing the GT study's baked rig and body panels.
import std/strutils
import sculpt/[compose,auto_body]
import ./[timing,circuit,light]
from ./apex_gt import apexRig,apexUpperBody,apexGrounding,apexInnerStyle
export apexRig,apexUpperBody,apexGrounding

import ./[coachwork,vault,actuators,forge,pumps]
from ../breakwater/foundry import rx,ry,rz,casework,cowl,fairing,joint,piston
from sculpt/mech_kit import hydraulicRam
from sculpt/industrial import stopRecoil

type RunnerDirector* = proc(poses:var seq[Pose],trays:var array[2,Pose],crown:var Pose)
  ## Take over the solved body after the baked acting. Trays carry the exhausts
  ## behind each boot. Crown turns the helmet in the torso frame.

proc emitRunner*(art:var Sculpture,site:Mount,take:RigidTake,gp:GroundedRigPlan,
                 t:Tick,glassMat:Finish,raceSec:float32,
                 roadOverride=false,runMetres=0'f32,steerRad=0'f32,launchRig=true,
                 axle=identity[Local,Local](),direct:RunnerDirector=nil,
                 coat="#8E1811") =
  template wheelRunAt(x:float32):float32 =
    (if roadOverride:runMetres else:rolling(raceSec,x))
  let spec = fordGtSpec()
  let tSec = float32(int64(t)) / 48000.0'f32
  var poses = solveGroundedPose(gp,apexRig,take,t,apexUpperBody).poses
  let crush=squat(raceSec)
  let tuck=phase(raceSec,2.73,3.26)*(1-phase(raceSec,3.55,4.27))
  let extend=phase(raceSec,3.52,4.09)*(1-phase(raceSec,4.10,4.69))
  let whip=phase(raceSec,3.27,3.88)*(1-phase(raceSec,4.05,4.92))
  let recoil=stopRecoil(raceSec-touch,4.2,9)
  let spreadK=phase(tSec,1.28,2.28)
  let unfold=phase(tSec,1.65,3.34)
  let separate=phase(raceSec,2.48,2.83)
  let release=phase(raceSec,2.48,2.86)
  let stride=phase(raceSec,3.94,4.17)*(1-phase(raceSec,4.24,4.56))
  # The free leg stays folded while the opposite toe takes the first load.
  let split=splitReach(raceSec)
  let reach=phase(raceSec,4.33,4.73)
  let pitchIn=phase(raceSec,4.26,4.87)*(1-phase(raceSec,4.98,5.77))
  let loadSide=phase(raceSec,4.43,4.85)*(1-phase(raceSec,4.87,5.34))
  var trays:array[2,Pose]
  for sign in [-1'f32,1]:
    let tag=if sign>0:".R" else:".L"
    let spread=moveBy(sign*0.116*spreadK+sign*0.325*tuck+sign*0.45*extend,0,-sign*0.213*spreadK)
    let foot=apexRig.partIndex("boot" & tag)
    let shin=apexRig.partIndex("leg" & tag)
    poses[foot]=spread*poses[foot]
    # Last few millimetres of the boot swivel index against a flat shoe.
    if tSec>=2.4:
      let p=poses[foot].translationPart
      let settle=phase(tSec,2.4,2.92)
      let residual=arcsin(poseDir(poses[foot],vec3(0,0,1))[1])
      poses[foot]=moveBy(p[0],p[1]+(0.10-p[1])*settle,p[2])*
        pitch(radians(-residual*settle))*moveBy(-p[0],-p[1],-p[2])*poses[foot]
    poses[shin]=spread*moveBy(0,0.060*spreadK+0.049*tuck+0.052*extend,0.18*spreadK+0.31*crush+0.10*extend+0.18*stride)*poses[shin]
    # Fold each thigh into the chest, then lead with the opposite heel.
    let thigh=around(poses[shin].translationPart+vec3(0,0.48,0),
      rz(sign*(19*tuck+12*extend))*rx(-(56+sign*15)*tuck+sign*31*extend))
    poses[shin]=thigh*poses[shin]
    poses[foot]=thigh*around(poses[foot].translationPart+vec3(0,0.39,0),
      rx(67*tuck-18*sign*extend))*poses[foot]
    # The ankle stays on the shoe. Knees travel forward and out as the
    # dampers shorten, leaving a pocket for the descending cockpit.
    let ankle=poses[foot].translationPart
    poses[shin]=around(ankle,rz(-sign*17*crush)*rx(14*crush))*poses[shin]
    let lead=sign<0
    let dz=stepZ(raceSec,sign)
    let lift=if lead:0'f32 else:bootLift(raceSec)
    let offset=moveBy(sign*0.08*split,lift,dz)
    poses[foot]=offset*poses[foot]
    trays[ord(not lead)]=poses[foot]
    let angle=if lead:19*reach*(1-phase(raceSec,touch,leadHeel))
              else:35*reach*(1-phase(raceSec,catchToe,catchHeel))
    if angle>0:poses[foot]=toeRoll(poses[foot],angle)
    let shinAngle=if lead: -13*split+10*crush else:11*split+10*lift
    let rise=poses[foot].translationPart[1]-ankle[1]-lift
    poses[shin]=moveBy(sign*(0.085*split+(if lead:0.14*loadSide else:0.0)),rise+(if lead:0.023 else:0.081)*split,0)*offset*around(ankle,rx(shinAngle))*poses[shin]
    let pivot=poses[apexRig.partIndex("arm" & tag)].translationPart+vec3(sign*0.26,0.29,0)
    let adjust=cooling(raceSec,0.15+0.21*sign)
    let swing=around(pivot,rz(sign*(3.6*adjust+26*tuck+(58+sign*21)*extend+24*pitchIn))*rx(52*tuck-sign*36*extend+sign*32*pitchIn))
    for link in ["arm","forearm"]:
      let i=apexRig.partIndex(link & tag)
      let c=poses[i].translationPart
      let upper=link=="arm"
      let elbow=(if upper:0'f32 else:39+sign*8-20*crush+sign*9*phase(raceSec,5.35,6.46)+7.5*adjust)
      poses[i]=moveBy(sign*(0.46*separate-0.39*unfold+0.43*extend),0.54*extend+0.13*tuck*phase(raceSec,3.31,3.61),-sign*0.19*extend)*swing*moveBy(sign*((if upper:0.43'f32 else:0.38'f32)*unfold+0.22*crush),0.33*crush,
        (if upper: -0.23'f32 else: -0.14'f32)*unfold+0.34*crush)*moveBy(c[0],c[1],c[2])*
        rx(elbow*unfold+(if upper:0.0 else:38.0*tuck))*moveBy(-c[0],-c[1],-c[2])*poses[i]
  # Transfer load about the pelvis while the tire blocks stay planted.
  let checkLeft=phase(raceSec,5.94,6.69)*(1-phase(raceSec,6.98,8.11))
  let square=phase(raceSec,7.64,8.49)
  let breathe=cooling(raceSec)
  let carry=moveBy(-0.058*checkLeft+0.028*square,0.034*breathe,0)*
    around(vec3(0,1.53,0),ry(-5.2*checkLeft+2.6*square)*rz(2.4*checkLeft-1.2*square)*rx(-1.85*breathe))
  let brace=carry*moveBy(-0.135*loadSide,-0.535*crush-0.012*recoil+0.05*loadSide,0.12*crush+0.12*pitchIn)*moveBy(0,1.62,0)*
    ry(12*pitchIn)*rx(19*crush+recoil*2+11*pitchIn)*rz(-4*crush+9*loadSide)*moveBy(0,-1.62,0)
  let torsoPivot=poses[apexRig.partIndex("torso")].translationPart
  let pirouette=around(torsoPivot,ry(36*whip-24*tuck)*rx(25*tuck-14*extend)*rz(16*whip))
  for name in apexUpperBody:
    let i=apexRig.partIndex(name)
    poses[i]=brace*pirouette*poses[i]
  var crown=identity[Local,Local]()
  if direct!=nil:direct(poses,trays,crown)
  var redPaint = leMansRedPaint(stripeHalfWidth=0.158,stripeGap=0.035,roadWear=1)
  redPaint.base=hexColor(coat)
  let darkTrim = carbonTrimFinish()
  let chromeMat = exhaustChromeFinish()
  let tireMat = tireRubberFinish()
  let rimMat = forgedAlloyFinish()
  let rotorMat = brakeRotorFinish()
  let caliperMat = caliperRedFinish()
  let brassMat = enamel(vec3(0.76'f32, 0.58'f32, 0.22'f32), metal = 0.94'f32, roughness = 0.20'f32).turnedSteel

  # 1) Exposed inner mechanical chassis skeleton, hinge collars, chrome hydraulic pistons & hoses.
  let openMech = tSec >= 1.15'f32
  let trRoot = site.child("apex_gt", identity[Local, Local]())
  let pieceStart = art.pieces.len
  art.cladPoseTable(trRoot, apexRig, poses, apexInnerStyle(showActuators = openMech))
  # Replace automatic under-sole `boot` struts/hoses with proper instep-mounted ankle pistons & hoses.
  if openMech:
    var writeIdx = pieceStart
    for ri in pieceStart ..< art.pieces.len:
      let pid = art.pieces[ri].id.string
      if ("/strut_" in pid or "/hose_" in pid) and "_boot." in pid:
        continue
      if writeIdx != ri:
        art.pieces[writeIdx] = art.pieces[ri]
      inc writeIdx
    art.pieces.setLen(writeIdx)
    let hoseMat = enamel(vec3(0.05'f32, 0.055'f32, 0.06'f32), metal = 0.08'f32, roughness = 0.52'f32)
    for sgn in [-1'f32, 1'f32]:
      let tag = if sgn > 0'f32: ".R" else: ".L"
      let legPose = poses[apexRig.partIndex("leg" & tag)]
      let bootPose = poses[apexRig.partIndex("boot" & tag)]
      let shinLug = posePoint(legPose, vec3(sgn * 0.12'f32, -0.10'f32, -0.34'f32))
      let instepLug = posePoint(bootPose, vec3(sgn * 0.12'f32, -0.07'f32, -0.10'f32))
      art.emitTelescopingStrut(trRoot, "ankle_strut" & tag,
                               shinLug, instepLug, restLength = 0.42'f32, rodRadius = 0.015'f32,
                               barrelFinish = darkTrim, rodFinish = chromeMat, collarFinish = brassMat)
      let hoseA = posePoint(legPose, vec3(-sgn * 0.11'f32, 0.08'f32, -0.44'f32))
      let hoseB = posePoint(bootPose, vec3(-sgn * 0.11'f32, -0.05'f32, 0.06'f32))
      let bowDir = poseDir(legPose, vec3(-sgn * 0.4'f32, 1.0'f32, 0.0'f32))
      art.emitServiceHoseLink(trRoot, "ankle_hose" & tag,
                              hoseA, hoseB, bowDir, stockLength = 0.52'f32, radius = 0.014'f32,
                              hoseFinish = hoseMat, fittingFinish = brassMat, ribs = 16)

  template carrierRestMount(partName: string, extraXform: Pose,
                            base:Pose=identity[Local,Local]()): Mount =
    let idx = apexRig.partIndex(partName)
    let rc = apexRig.parts[idx].center
    trRoot.child(partName & "_body",
      base * poses[idx] * extraXform * moveBy(-rc[0], -rc[1], -rc[2]))

  # Actuator time controls the leg and shoulder hinges.
  let sLeg   = smoothstep(1.15'f32, 1.85'f32, tSec)
  let sTorso = smoothstep(1.35'f32, 2.85'f32, tSec)
  let sArm   = smoothstep(1.85'f32, 3.45'f32, tSec)
  let chassisIdx = apexRig.partIndex("chassis")
  let torsoIdx = apexRig.partIndex("torso")
  let chassisMount = trRoot.child("chassis_frame", poses[chassisIdx])
  let torsoMount = trRoot.child("torso_frame", poses[torsoIdx])
  let chassisRest = carrierRestMount("chassis", identity[Local, Local]())

  if launchRig:art.pushOff(chassisRest,raceSec)
  if tSec < 1.25'f32:
    art.put(chassisRest, "underpan", fordGtUnderpan(), darkTrim)

  # Keep the canopy and tub together. The motor lifts clear of the rear
  # bulkhead before sliding forward onto its own dorsal rails.
  let rack=phase(raceSec,2.56,3.13)
  let torsoCoreRest = carrierRestMount("torso",moveBy(0,0.79*rack,0.74*sTorso+0.10*extend))
  art.emitFordGtCockpit(torsoCoreRest, darkTrim = darkTrim)
  art.spine(torsoCoreRest,raceSec)
  art.radiatorBack(torsoCoreRest,raceSec)
  art.emitFordGtGreenhouse(torsoCoreRest, redPaint = redPaint, darkTrim = darkTrim, glassMat = glassMat)
  let deck=phase(raceSec,2.25,2.73)*(1-phase(raceSec,2.85,3.42))
  let liftPack=phase(raceSec,2.53,3.16)
  let engShift = moveBy(0,1.42*liftPack,2.09*phase(raceSec,2.81,3.89))
  let torsoEngRest = carrierRestMount("torso", engShift)
  art.emitFordGtEngineBay(torsoEngRest, darkTrim = darkTrim)
  art.emitFordGtClamshell(torsoEngRest.child("tilt",moveBy(0,0.103*liftPack,0)*
    around(vec3(0,0.92,-0.55),rx(18*deck))),redPaint=redPaint,darkTrim=darkTrim,glassMat=glassMat)

  # Sculpted athletic pelvis skirt, V-tapered ab plates & titanium collar armor (visible once standing!)
  # Bearings and rods bridge the separated plates throughout the travel.
  if liftPack>0.01:
    for side in [-1'f32,1]:
      let low=posePoint(poses[torsoIdx],vec3(side*0.29,0.37+0.65*rack,-0.39))
      let high=posePoint(poses[torsoIdx]*engShift,vec3(side*0.29,0.34,-1.94))
      art.piston(trRoot,low,high,0.061)
  if sLeg>0.09:
    art.casework(chassisMount,cowl,joint,0,-0.07,0.068,0.79,0.336,0.412)
    for sign in [-1'f32,1]:
      art.casework(chassisMount,fairing,lacquer,sign*0.292,-0.134,0.24,0.32,0.337,0.269,rz(28*sign))
  art.breast(torsoMount,sTorso,raceSec)
  # Draw the hood down a flat guide between the tub and the breastplate.
  # Only the chin turns over. Its splitter must pass in front of the iris.
  let retract=phase(raceSec,3.12,3.84)
  let chestHoodRest=carrierRestMount("torso",moveBy(0,0.221*phase(raceSec,2.78,3.28),-0.71*retract))
  let swingNose=phase(raceSec,3.13,4.51)
  let sweep=phase(raceSec,2.68,3.49)*(1-phase(raceSec,3.64,4.50))
  let unlatch=phase(raceSec,2.455,2.635)*(1-phase(raceSec,2.78,3.07))
  let chinTrack=moveBy(0,-1.57*swingNose-0.58*sweep-0.045*unlatch*phase(raceSec,2.50,2.65),
                      -1.45*swingNose+0.25*sweep+0.07*unlatch)*
    around(vec3(0,0.30,1.96),rx(94*swingNose))
  let chestNoseRest=carrierRestMount("torso",chinTrack)
  art.emitFordGtHood(chestHoodRest, redPaint = redPaint, darkTrim = darkTrim)
  if sweep>0.01 or swingNose>0.1:
    for sign in [-1'f32,1]:
      let lug=posePoint(chinTrack,vec3(sign*0.48,0.30,1.96))-apexRig.parts[torsoIdx].center
      art.piston(torsoMount,vec3(sign*0.44,-0.16,0.39),lug+vec3(0,0.394,0),0.052)
  art.emitFordGtNose(chestNoseRest, redPaint = redPaint, darkTrim = darkTrim)

  art.radiator(chestNoseRest,raceSec)
  art.lockChin(chestNoseRest,raceSec)
  art.scavengers(chestNoseRest.child("ford_gt_nose",moveBy(0,0,0)),raceSec)
  art.manifolds(chestNoseRest,raceSec)
  # 4) LEGS, BOOTS, ARMS, FOREARMS & DOOR-WINGS (Mirrored Starboard / Port)
  for sgn in [-1'f32, 1'f32]:
    let tag = if sgn > 0'f32: ".R" else: ".L"
    let legName = "leg" & tag
    let bootName = "boot" & tag
    let armName = "arm" & tag
    let forearmName = "forearm" & tag
    let wingName = "wing" & tag

    # 4a) LEG: Rear Quarter Haunch + Ruby Ring Taillight + Rear 19" 10-Spoke BBS Wheel + Mecha Leg Armor
    let legIdx = apexRig.partIndex(legName)
    let legMount = trRoot.child(legName & "_detail", poses[legIdx])
    # The hub and the quarter share a carriage. The brake backing plate
    # stays inboard of the tyre even at full knee flexion.
    let rqShift=moveBy(sgn*(0.127*release+0.13*extend+0.111*crush),0.027*sLeg+0.21*crush,0.366*sLeg+0.22*crush)
    let rwShift=rqShift
    let legRqRest = carrierRestMount(legName, rqShift)
    let legWheelRest = carrierRestMount(legName, rwShift, axle)
    let tail=tailAt(sgn,raceSec)
    if release>0.92:
      art.piston(legMount,vec3(sgn*0.12,0,0),vec3(sgn*(0.085+0.127*release+0.13*extend+0.111*crush),0.21*crush,-0.285+0.366*sLeg+0.22*crush),0.075)
    if raceSec>2.16:
      for k in [-1'f32,1]:
        let pin=vec3(sgn*0.79,0.602+k*0.094,-2.15)
        art.hydraulicRam(legRqRest,"swing" & $k,vec3(sgn*0.923,0.602+k*0.097,-2.045),
          posePoint(tail.panel,pin),0.045,0.028,3,false,6,lacquer,chromeMat,brassMat)
    art.emitFordGtRearQuarter(legRqRest,sideSign=sgn,redPaint=redPaint,
      darkTrim=darkTrim,glassMat=glassMat,tailPose=tail.panel,bumperPose=tail.blade)
    art.archLocks(legRqRest,sgn,true)
    let rWheelSite = legWheelRest.child("wheel_R" & (if sgn > 0'f32: "R" else: "L"),
      moveBy(sgn * spec.rearHalfTrack, spec.rearTireRadius, spec.rearAxleZ))
    art.addAutoWheel(rWheelSite, "assy",
                     outerR = spec.rearTireRadius, width = spec.rearTireWidth, sideSign = sgn,
                     tireMat = tireMat, rimMat = rimMat, rotorMat = rotorMat,
                     caliperMat = caliperMat, wheelAngleRad = (wheelRunAt(sgn*spec.rearHalfTrack)/spec.rearTireRadius))
    art.hubLocks(rWheelSite,sgn,spec.rearTireWidth,raceSec,true)
    # 4b) BOOT: Split Venturi Diffuser Half + Rolled Stainless Exhaust Tip + Flat Armored Sole
    let bootIdx = apexRig.partIndex(bootName)
    let bootMount = trRoot.child(bootName & "_armor", poses[bootIdx])
    # Keep the exhaust tray level on its own bearing as the toe rolls.
    let bootCentre=apexRig.parts[bootIdx].center
    let bootRest=trRoot.child(bootName & "_body",trays[ord(sgn>0)]*
      moveBy(sgn*0.08*sLeg,0.026*sLeg,0.736*sLeg)*ry(90*sgn*sLeg)*
      moveBy(-bootCentre[0],-bootCentre[1],-bootCentre[2]))
    art.emitFordGtDiffuserHalf(bootRest, sideSign = sgn, darkTrim = darkTrim, chromeMat = chromeMat)
    # Wait for the exhaust tray to swing behind the heel before the
    # shin plating seats. Telescoping femur links follow both hip sockets.
    let dressed=phase(raceSec,2.946,3.23)
    art.greave(legMount,bootMount,sgn,dressed,raceSec)
    if dressed>0.06:
      let hip=posePoint(poses[chassisIdx],vec3(0.24*sgn,0,0.03))
      let knee=posePoint(poses[legIdx],vec3(0,-0.12,0.29))
      art.piston(trRoot,hip,knee,0.139)
      for edge in [-1'f32,1]:
        let d=vec3(edge*0.108,0,0.078)
        art.piston(trRoot,hip+d,knee+d,0.049)
      # The last stage extends only as the diffuser clears the heel.
      let reach=phase(raceSec,3.06,3.20)
      art.piston(bootMount,vec3(0,-0.06,0.14),vec3(-sgn*0.083,-0.108,0.186+0.164*reach),0.070)
      art.piston(legMount,vec3(sgn*0.09,0,0.14),vec3(sgn*(0.232+0.13*extend),0,0.106),0.071)
    let armIdx=apexRig.partIndex(armName)
    let arm=trRoot.child(armName & "_casting",poses[armIdx])
    if sArm>0.06:
      art.casework(arm,fairing,joint,0,0,0,0.34,0.324,0.66)
      for j in [-1'f32,1]:
        art.piston(arm,vec3(j*0.11,-0.16,-0.264),vec3(j*0.14,-0.158,0.241),0.041)
    if separate>0.18:
      let socket=posePoint(poses[torsoIdx],vec3(0.43*sgn,-0.11,0.33))
      let ball=posePoint(poses[armIdx],vec3(0,0,0.09))
      art.piston(trRoot,socket,ball,0.143)
      art.sleeve(trRoot,socket,ball,sgn,raceSec)
      for j in [-1'f32,1]:
        let d=poseDir(poses[torsoIdx],vec3(0,-0.098,j*0.106))
        art.piston(trRoot,socket+d,ball+d,0.056)
    art.ribBank(arm,sgn,raceSec)
    # A single trunnion through the hub carries both arch and wheel.
    # Index outboard first, before rotating the long headlamp fairing.
    let index=phase(raceSec,2.49,2.94)
    let rollOver=phase(raceSec,3.03,4.41)
    let spindle=vec3(sgn*(spec.frontHalfTrack-0.395),spec.frontTireRadius-0.34,spec.frontAxleZ-0.685)
    let armOffset=moveBy(sgn*(0.182*index+0.125*tuck),-0.07*sArm,-0.76*sArm)*
      around(spindle,rx(132*rollOver))
    let armFenderRest=carrierRestMount(armName,armOffset)
    let armWheelRest=carrierRestMount(armName,armOffset,axle)
    if index>0.88:
      let hub=posePoint(armOffset,spindle)
      art.piston(arm,vec3(sgn*0.09,0,0),hub-vec3(sgn*0.205,0,0),0.098)
      for j in [-1'f32,1]:
        art.piston(arm,vec3(sgn*0.12,0,j*0.23),hub+vec3(-sgn*0.192,0,j*0.11),0.048)
    art.emitFordGtFrontFender(armFenderRest, sideSign = sgn, redPaint = redPaint,
                              darkTrim = darkTrim, glassMat = glassMat)
    art.extractor(armFenderRest,sgn,raceSec)
    art.shoulder(armFenderRest,sgn,raceSec)
    art.archLocks(armFenderRest,sgn,false)
    let fWheelSite = armWheelRest.child("wheel_F" & (if sgn > 0'f32: "R" else: "L"),
      moveBy(sgn * spec.frontHalfTrack, spec.frontTireRadius, spec.frontAxleZ)*yaw(radians(if roadOverride:steerRad else:steering(raceSec))))
    art.addAutoWheel(fWheelSite, "assy",
                     outerR = spec.frontTireRadius, width = spec.frontTireWidth, sideSign = sgn,
                     tireMat = tireMat, rimMat = rimMat, rotorMat = rotorMat,
                     caliperMat = caliperMat, wheelAngleRad = (wheelRunAt(sgn*spec.frontHalfTrack)/spec.frontTireRadius))

    art.hubLocks(fWheelSite,sgn,spec.frontTireWidth,raceSec,false)
    # 4d) FOREARM: Brushed-Titanium Skeletal Forearm + Crimson Bracer + Articulated Robotic Hand
    let forearmIdx = apexRig.partIndex(forearmName)
    let forearmMount = trRoot.child(forearmName & "_hand", poses[forearmIdx])
    if sArm>0.22:
      art.gauntlet(forearmMount,sgn,phase(raceSec,4.53,5.65),raceSec)
    # Each door clears the canopy before sweeping behind the shoulder bearing.
    let w=phase(tSec,1.55+0.09*sgn,3.21+0.09*sgn)
    let open=phase(raceSec,1.79,2.21)
    let flare=open*(1-phase(raceSec,3.22,3.91))
    let window=phase(raceSec,1.89+sgn*0.05,2.54)*(1-phase(raceSec,3.86,4.56))
    let glassShift=moveBy(sgn*0.107*window,-0.261*window,0)
    let passHand=phase(raceSec,3.47,3.73)*(1-phase(raceSec,3.83,4.05))
    let clearArch=phase(raceSec,2.87,3.12)*(1-phase(raceSec,3.16,3.38))
    let wingPose=poses[torsoIdx]*
      moveBy(sgn*(0.82+0.06*open+0.54*separate+0.76*extend+0.08*flare),0.20+0.69*open+0.58*w+0.82*extend+0.09*clearArch,-0.55-0.06*clearArch+0.934*w+0.54*extend+0.44*passHand)*
      rx(25*flare)*rz(14*sgn*flare)*rx(84*sTorso)*ry(67*sgn*w)*rx(-38*w)*rz(-11*sgn*w)*
      moveBy(-sgn*0.82,-0.54,-0.065)
    art.emitFordGtDoor(trRoot.child(wingName & "_foil",wingPose),sgn,redPaint,darkTrim,glassMat,glassShift)
    art.wingBank(trRoot.child(wingName & "_foil",wingPose),sgn,raceSec)
    art.sillMark(trRoot.child(wingName & "_foil",wingPose),sgn)
    if open>0.08:
      art.hydraulicRam(trRoot,"wingLift" & tag,posePoint(poses[apexRig.partIndex(wingName)],vec3(0,0,0.05)),
        posePoint(wingPose,vec3(sgn*0.83,0.42,-0.24)),0.096,0.057,5,true,9,lacquer,chromeMat,brassMat)
  art.helmet(torsoMount.child("lift",crown*moveBy(0,-0.035,0.025+0.465*(1-phase(raceSec,4.12,4.67)))),tSec+0.32*(1-phase(raceSec,4.62,5.26)),raceSec)

proc buildRaceScene*(take: RigidTake,
                       glassMat = autoGlassFinish()): ComposedScene =
  var gp = apexGrounding()
  gp.setApproach(proc(t:Tick):Vec3 = vec3(0,0,0))
  gp.weightEvents.setLen(0)
  let tarmacMat = weatheredAsphaltFinish()

  let autoLook=trackLight()
  let leftStrike=shoeMark(touch,-1)
  let rightStrike=shoeMark(catchToe,1)
  let leftScrub=shoeMark(5.12,-1)
  let rightScrub=shoeMark(5.12,1)
  let savedTake = take
  let savedGp = gp
  let savedGlass = glassMat

  result = composeScene("apex_gt"):
    look autoLook
    set:
      yard size = 240.0, finish = tarmacMat, centerZ = -2.0
    fx:
      opticalPrint printStock(streak=0.055,span=0.025,contrast=1.065,cool=0.18)
      burst sec(screenTime(catchToe)), (rightStrike[0], 0.14, rightStrike[2]), dustRadius = 1.55, dustDensity = 0.092, dustDuration = 1.05, foleyTag = "touch_R", impulse = 2.2
      burst sec(screenTime(touch)), (leftStrike[0], 0.14, leftStrike[2]), dustRadius = 1.55, dustDensity = 0.092, dustDuration = 1.05, foleyTag = "touch_L", impulse = 2.2
      burst sec(screenTime(5.12)), (rightScrub[0], 0.12, rightScrub[2]), dustRadius = 1.35, dustDensity = 0.068, dustDuration = 1.0, foleyTag = "skid_R", impulse = 0.9
      burst sec(screenTime(5.12)), (leftScrub[0], 0.12, leftScrub[2]), dustRadius = 1.35, dustDensity = 0.068, dustDuration = 1.0, foleyTag = "skid_L", impulse = 0.9
    cameras:
      cut "corner exit", at = sec(0), eye = lens(true), aim = lens(false), mm = 25.5, fstop = 5.6
    layer:
      ex.art.addCircuit()
      let s=actionTime(ctx.tick)
      ex.art.scrape(s)
      let car=root().child("run",raceFrame(s)*raceAttitude(s))
      ex.art.emitRunner(car,savedTake,savedGp,rigTime(s),savedGlass,s)
  result.transformers.add TransformerBinding(name:"GT",recipe:apexRig,take:take,
    ground:savedGp,upperBodyParts: @apexUpperBody,site:root())

