## A call already in progress. The phone, fingers and sleeve share one wrist
## target on the acting clock, even while the opposite hand is carrying a load.
import ./[staging,handling,grasp,eyewear]

type
  Handset* = ref object
    side:int
    receiver,hand:Pose
    grip:HandModel
    shell:seq[tuple[id:string,mesh:Mesh,finish:Finish,pose:Pose]]
  CallPose* = object
    device*,palm*:Pose

func earSide*(phone:Handset):int=phone.side

proc fitHandset*(role:Performer,left=false,glasses:SpectacleFit=nil):Handset =
  let frame=if glasses!=nil:glasses else:fitSpectacles(role)
  let side=int(left)
  let ear=frame.earSeats[side]
  # Mirror the complete grip about the fitted ear, including thumb opposition.
  let mount=translation[Local,Local](ear)*stretch(if left: -1'f32 else:1'f32,1,1)
  let receiver=mount*moveBy(-0.019,-0.023,-0.010)*pitch(radians(-0.78))
  let hand=mount*moveBy(-0.0495,-0.118,0.157)*pitch(radians(-1.15))*yaw(radians(1.5707963))
  var fingers=defaultHumanHandPose()
  fingers.thumbMeta=joint(-4,-22,9)
  fingers.thumbProx=joint(4)
  fingers.thumbDist=joint(8)
  fingers.indexProx=joint(-2,-4,0)
  fingers.indexMid=joint(9)
  fingers.middleProx=joint(-1,-4,0)
  fingers.middleMid=joint(12)
  fingers.ringProx=joint(-3,1,0)
  fingers.ringMid=joint(14)
  fingers.pinkyProx=joint(-2,3,0)
  fingers.pinkyMid=joint(5)
  result=Handset(side:side,receiver:receiver,hand:hand,grip:castHand(fingers,1))
  tuckWrist(result.grip.flesh)
  # Seat the soft pads on the nearest case face. Solve once in device
  # space so head turns cannot accumulate any surface drift.
  let intoCase=inverse(receiver).value*hand
  let intoPalm=inverse(intoCase).value
  result.grip.flesh=result.grip.flesh.deform(proc(v:Point[Local],s,t:float32):Point[Local] =
    var p=apply(intoCase,v).rawVec3
    let back= -0.005'f32-p[0]
    let edge=abs(p[2])-0.035'f32
    if p[1] < -0.135 or p[1]>0.013 or max(back,edge)>=0:return v
    if max(back,edge) < -0.003:raise newException(ValueError,"Blocked handset grip")
    if back>=edge:p[0]= -0.005
    else:p[2]=if p[2]<0: -0.035 else:0.035
    apply(intoPalm,Point[Local](p)))
  # Receiver at local zero, dark glass facing inward. The projecting camera
  # rings and side key distinguish the rear even in a silhouette.
  let metal=enamel(vec3(0.126,0.144,0.147),0.79,0.29)
  let slate=enamel(vec3(0.022,0.042,0.052),0.32,0.48)
  let glass=enamel(vec3(0.005,0.009,0.016),0.36,0.14)
  template layer(id:string,x,y,z,w,h,b,r:float32,finish:Finish)=
    result.shell.add (id,blockMesh(vec3(w,h,b),metres(r),5),finish,moveBy(x,y,z))
  layer("rim",0,-0.061,0,0.009,0.148,0.070,0.004,metal)
  layer("back",-0.004,-0.061,0,0.002,0.143,0.065,0.0009,slate)
  layer("screen",0.004,-0.061,0,0.002,0.144,0.066,0.0009,glass)
  layer("key",0,-0.038,0.035,0.003,0.019,0.0016,0.0007,metal)
  for i in 0..1:
    let at=moveBy(-0.005,-0.0005-i.float32*0.017,-0.020)
    result.shell.add ("ring" & $i,ball(0.0077),metal,at*stretch(0.29,1,1))
    result.shell.add ("lens" & $i,ball(0.0059),glass,at*moveBy(-0.0012,0,0)*stretch(0.23,1,1))

func atEar*(phone:Handset,head:Pose):CallPose =
  CallPose(device:head*phone.receiver,palm:head*phone.hand)

func holdPhone*(pose:var StagePose,phone:Handset,note:ActingPose,build:TorsoBuild,grade:TorsoGrade) =
  let i=phone.side
  if pose.reach[i]>0:raise newException(ValueError,"Phone requires a free hand")
  let wrist=apply(pose.body.placement*phone.atEar(note.body.head).palm,localPoint(0,-0.022,0)).rawVec3
  pose.body.stance.shoulders[i]=shoulderPose(0.01,0.06).coupleShoulder(1)
  let (socket,span)=pose.body.stance.reachSpan(build,i==1,grade)
  let local=apply(inverse(pose.body.placement*note.body.collar).value,Point[Local](wrist)).rawVec3
  let distance=length(local-socket)/span
  if distance<0.35:
    # Retract and drop the clavicle as the face turns toward the receiver.
    let load=clamp((0.35-distance)*9,0'f32,1'f32)
    pose.body.stance.shoulders[i]=shoulderPose(0.01-0.21*load,0.06-0.37*load).coupleShoulder(1)
  pose.body.stance.arms[i]=pose.body.solveWrist(build,grade,note.body.collar,wrist,i==1,0.185)
  pose.wrists[i]=wrist
  pose.reach[i]=1
  pose.forces[i]=vec3(0,-1.73,0)

proc addHandset*(art:var Sculpture,site:Mount,phone:Handset,head:Pose,skin:Finish) =
  let at=phone.atEar(head)
  art.addHand(site.child("palm" & $phone.side,at.palm),phone.grip,skin)
  let socket=site.child("handset",at.device)
  for piece in phone.shell:
    art.put(socket,piece.id,piece.mesh,piece.finish,piece.pose)
