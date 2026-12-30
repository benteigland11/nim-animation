## Actor-local tissue and postural response for the adult film cast, in metres.
## An absolute-time cue can be sampled in any order, including shutter samples.
import std/math
import ./casting
export casting

type
  Recognition* = object
    onset:Tick
    strength,hold,restraint:float32
  Reaction* = object
    startle*,brace*,breath*,release*,swallow*,settle*,voicing*:float32
  BodyPose* = object
    head*,collar*,hinge*:Pose
    face*:Expression
    tongue*:TonguePose
    response*:Reaction
    # Anatomical right (-X), then left (+X), indexed like the eye sockets.
    cornerPull*:array[2,float32]
    cheekLag*:array[2,float32]
    recoil*:array[2,Vec3]
    clavicles*:array[2,Vec3] ## Right and left outer clavicle travel in collar space, m.

func recognize*(at:Tick,intensity=1'f32):Recognition =
  if not (intensity>=0 and intensity<=1):raise newException(ValueError,"Expected recognition intensity in [0,1]")
  Recognition(onset:at,strength:intensity)

func holdBreath*(cue:Recognition,seconds:float32):Recognition =
  if not (seconds>=0 and seconds<=30):raise newException(ValueError,"Expected 0..30 seconds of held breath")
  result=cue
  result.hold=seconds

func suppressFear*(cue:Recognition,intensity:float32):Recognition =
  if not (intensity>=0 and intensity<=1):raise newException(ValueError,"Expected restraint in [0,1]")
  result=cue
  result.restraint=intensity

func respond*(cue:Recognition,t:Tick):Reaction =
  let a = float32((float64(int64(t))-float64(int64(cue.onset)))/48000)
  let letGo = 0.33+cue.hold
  let s = cue.strength
  result.startle = s*beat(0,0.155,0.22,0.62,a)*(1-0.32*cue.restraint)
  result.brace = s*cue.restraint*beat(0.17,0.46,letGo+0.22,letGo+1.15,a)
  result.breath = s*beat(0.022,0.33,letGo,letGo+0.76,a)
  result.release = s*beat(letGo,letGo+0.21,letGo+0.25,letGo+0.71,a)
  result.swallow = s*cue.restraint*beat(letGo-0.15,letGo+0.04,letGo+0.095,letGo+0.33,a)
  result.settle = s*beat(0.14,0.68,letGo+0.56,letGo+1.36,a)

func reflexOpening*(r:Reaction):float32 =
  0.068*r.startle+0.038*r.release

func directBody*(r:Reaction,face:Expression,head:Pose,eyeCenter:Vec3):BodyPose =
  ## Parent frame at the shoulders. The head transform includes the crown offset.
  face.validate()
  for value in [r.startle,r.brace,r.breath,r.release,r.swallow,r.settle,r.voicing]:
    if not (value>=0 and value<=1):raise newException(ValueError,"Invalid reaction weight")
  if not (isFinite(eyeCenter) and isFinite(head)):raise newException(ValueError,"Nonfinite actor transform")
  result.response=r
  result.face=face
  template drive(channel:Muscle,amount:float32) =
    result.face[channel]=clamp(result.face[channel]+amount,0'f32,1'f32)
  drive(innerL,0.46*r.startle+0.14*r.brace)
  drive(innerR,0.38*r.startle+0.085*r.brace)
  drive(downL,0.21*r.brace-0.14*r.startle)
  drive(downR,0.30*r.brace-0.16*r.startle)
  drive(narrowL,0.066*r.brace+0.045*r.release)
  drive(narrowR,0.12*r.brace+0.042*r.release)
  drive(breatheL,0.37*r.breath+0.14*r.release)
  drive(breatheR,0.31*r.breath+0.14*r.release)
  drive(seal,0.37*r.brace-0.40*r.startle-0.13*r.release)
  drive(partLips,r.reflexOpening)
  drive(roundLips,0.075*r.release)
  let lift = 0.0056*r.breath+0.0016*r.brace
  let lean = -0.006*r.startle+0.005*r.settle
  result.collar = moveBy(0,lift,lean)*yaw(radians(0.066*r.settle))*roll(radians(-0.014*r.brace))
  result.head = moveBy(0,lift*0.58-0.0017*r.release,lean-0.003*r.startle)*
    roll(radians(-0.023*r.brace+0.011*r.release))*pitch(radians(0.009*r.brace-0.020*r.startle))*head
  # A small extra hinge rotation augments the authored lip-opening unit.
  let y = eyeCenter[1]-0.014
  let z = eyeCenter[2]-0.076
  let angle = (0.012*r.startle+0.006*r.release)*(1-face[partLips])
  result.hinge = moveBy(0,y,z)*pitch(radians(angle))*moveBy(0,-y,-z)

func bell(x,y,rx,ry:float32):float32 {.inline.} =
  let d = (x/rx)^2+(y/ry)^2
  if d>8:0'f32 else:exp(-d)

func cornerStroke*(side:range[0..1]):Vec3 =
  ## Head-local excursion at the centre of a full independent corner pull.
  vec3((2*side.float32-1)*0.0019,0.0039,-0.0011)

proc solve(cage:var ControlCage,e:Expression,orbits:array[2,Pose],
           body:BodyPose,eyes:array[2,Vec3],neck:Pose,fit:ref FaceAnatomy) =
  let r = body.response
  let n = cage.vertices.len
  var targets,field,sums = newSeq[Vec3](n)
  var softness,weights = newSeq[float32](n)
  let center = (eyes[0]+eyes[1])*0.5
  let lateral=e.lateralFreedom
  for i,p in cage.vertices.mpairs:
    let q = cage.varying[i]
    let side = if q[0]>0:1'f32 else: -1'f32
    let x = abs(q[0]-center[0])
    let y = center[1]-q[1]
    let z = q[2]-center[2]
    let front = ease(-0.057,-0.006,z)
    let index = ord(side>0)
    template dist(anchor:untyped,x0,y0,w,h:float32):float32 =
      (if fit==nil:bell(x-x0,y-y0,w,h) else:bell(q[0]-anchor[0],q[1]-anchor[1],w,h))
    template half:untyped=fit.side[index]
    let orbit = dist(half.eye,0.029,0,0.019,0.010)
    let mouth = dist(fit.mouth,0,0.067,0.024,0.011)
    let mobility=if fit==nil:1'f32 else:half.mobility
    let pad = dist(half.cheek,0.036,0.033,0.021,0.021)
    let masseter = dist(half.jaw,0.052,0.065,0.019,0.031)*ease(-0.077,-0.041,z)
    let mentalis = dist(fit.chin,0,0.088,0.022,0.016)
    let corner = dist(half.seam[5],0.022,0.063,0.014,0.013)
    let lower = ease(0.066,0.081,y)*ease(-0.059,0.001,z)
    let pull = (if side>0:e[narrowL] else:e[narrowR])
    let lid = (if side>0:e[closeL] else:e[closeR])
    let cornerDrive = body.cornerPull[index]
    let compress = 0.58*pull+0.35*e[corners]+0.20*lid+0.27*r.brace+
      0.61*cornerDrive+body.cheekLag[index]
    # The damped vocal envelope loads the jaw muscle as it closes.
    let speaking=r.voicing*ease(0.32,0,e[partLips])
    let tighten = e[seal]*0.47+0.76*r.brace+0.18*speaking
    # Lift the cheek toward the outer orbit. Redistribute thickness from
    # the lower pad to its upper edge as it shortens.
    let bulge = (dist(half.highCheek,0.037,0.023,0.021,0.014)-
                 dist(half.lowCheek,0.036,0.047,0.021,0.014))*compress*mobility
    let drag = pad*mobility*(0.0030*compress-0.0011*r.startle-0.0007*r.release+0.00068*r.voicing)
    let stretch = corner*(0.0018*r.startle+0.00045*r.brace)
    let chin = mentalis*(0.00145*tighten-0.001*r.release)
    let cheek = vec3(side*(stretch+0.31*drag+0.0009*bulge),
      drag+chin-corner*(0.0021*r.startle+0.0034*r.brace+0.0014*r.release),
      0.0016*bulge+0.46*chin-0.48*stretch)
    let clench = vec3(side*0.0019,0.0008,0.0005)*(masseter*tighten)
    let jaw = (apply(body.hinge,Point[Local](p)).rawVec3-p)*lower
    let upper = ease(0.001,-0.004,y)
    let lidLift = orbit*upper*(1-lid)*0.0014*r.startle
    # Move both lips together at the commissure. The central seal, eye
    # margins and nose bridge stay outside the soft-tissue inertia field.
    let seam = corner*ease(0.004,0.019,x)*cornerDrive*lateral
    let curl = cornerStroke(index)*seam
    let jowl = bell(x-0.043,y-0.074,0.018,0.024)
    let loose = max(pad,jowl)*(1-orbit)*(1-mouth)*ease(0.011,0.027,x)
    let secondary = body.recoil[index]*(loose*mobility)
    targets[i] = (cheek+vec3(0,lidLift,0)+curl+secondary)*front+clench+jaw
    # Allow contraction from the authored units to spread beyond their
    # sparse painted supports. Protect eyelid and mouth closure constraints.
    let mobile = max(pad,max(mentalis,masseter))
    softness[i] = min(0.86'f32,1.35*mobile*mobility)*(1-orbit)*(1-mouth)*ease(-0.064,-0.012,z)
    field[i] = targets[i]+(p-q)*front
    # Anchor the base of the neck in collar space. The throat moves locally.
    let rootWeight = ease(0.037,0.135,y)*ease(-0.016,-0.051,z)
    if rootWeight>0:
      let attached = apply(neck,Point[Local](p)).rawVec3
      # Shorten and round the upper trapezius on the elevated side.
      # Transform the clavicle vector back into head space, just as for
      # the root. Keep the airway and the opposite shoulder independent.
      let excursion=body.clavicles[index]
      let trap=ease(0.078,0.136,y)*ease(0.012,0.058,x)*ease(0.034,-0.006,q[2])
      let travel=vec3(excursion[0]*0.14+side*max(0'f32,excursion[1])*0.115,
                      excursion[1]*0.27,excursion[2]*0.24)
      let pull=apply(neck,Direction[Local](travel)).rawVec3
      p = p+(attached-p)*rootWeight+pull*trap
      let tendon = bell(x-0.032+0.18*(y-0.097),y-0.098,0.006,0.04)
      p[2] += rootWeight*(0.002*tendon*r.brace+
        0.0011*bell(x,y-0.107+0.005*r.voicing,0.014,0.02)*r.voicing+
        0.0035*bell(x,y-0.112+0.014*r.swallow,0.012,0.017)*r.swallow)
  # Screened Laplacian relaxation of displacement on welded quad edges.
  # Rest lengths weight the springs. The solve restarts at every sample.
  let initial = field
  template gather(points:untyped) =
    for i in 0..<n:
      sums[i]=default(Vec3)
      weights[i]=0
    for f in cage.faces:
      for k,a in f:
        let b = f[(k+1) mod f.len]
        let w = 1/max(0.001'f32,length(cage.varying[a]-cage.varying[b]))
        sums[a]=sums[a]+points[b]*w
        sums[b]=sums[b]+points[a]*w
        weights[a]+=w
        weights[b]+=w
  for step in 0..<5:
    gather(field)
    for i in 0..<n:
      if weights[i]>0:
        field[i]=initial[i]+(sums[i]*(1/weights[i])-initial[i])*softness[i]
  # Spread the sharp lateral cheek transition under the malar pad. Keep
  # eyelids, nostrils and mouth out of the contour relaxation.
  for step in 0..<3:
    gather(cage.vertices)
    for i,p in cage.vertices.mpairs:
      let q = cage.varying[i]
      let malar = ease(0.040,0.058,abs(q[0]))*ease(0.008,0.038,q[2])*
        bell(0,center[1]-q[1]-0.033,1,0.032)
      if weights[i]>0:p=p+(sums[i]*(1/weights[i])-p)*(0.61*malar)
  for i,p in cage.vertices.mpairs:
    p = p+targets[i]+(field[i]-initial[i])
    # Follow the rotating corneal cap with a smooth correction along the
    # eye radius. Ignore recessed socket geometry behind the lid margins.
    let eye = if p[0]<center[0]:0 else:1
    let globe = apply(orbits[eye],localPoint(0,0,0)).rawVec3
    let d = p-globe
    let dist = length(d)
    if d[2]>0.004 and dist>0.010 and dist<0.018:
      let axis = apply(orbits[eye],Direction[Local](vec3(0,0,1))).rawVec3
      let cap = cornealDepth(length(cross(d,axis)))
      let drift = globeRadius+cap+0.00019-dist
      let influence = ease(0.010,0.0125,dist)*ease(0.018,0.014,dist)
      p = p+d*(clamp(drift,-0.00012'f32,0.00072'f32)*influence/dist)

proc reactionMotion*(role:Performer,body:BodyPose,neutralCrown:Pose):TissueMotion =
  ## Share the same neck root, breathing and throat displacement with clothing.
  let eyes = role.eyes
  let inv = inverse(body.head)
  if inv.issues.len>0:raise newException(ValueError,"Invalid head pose")
  let neck = inv.value*body.collar*neutralCrown
  result = proc(cage:var ControlCage,e:Expression,orbits:array[2,Pose]) =
    solve(cage,e,orbits,body,eyes,neck,role.anatomy)

proc addReaction*(art:var Sculpture,parent:Mount,actor:CastFace,body:BodyPose,
                  mark:Point[World],neutralCrown:Pose,hairLoad=HairLoad()) =
  ## Parent is the common local origin for the torso, crown and head pose.
  ## The eye mark remains fixed in world space during recoil.
  art.addCastHead(parent.child("cast",body.head),actor,body.face,mark,
    motion=actor.role.reactionMotion(body,neutralCrown),hinge=body.hinge,hairLoad=hairLoad,tongue=body.tongue)

func shoulderGuard*(body:BodyPose,halfWidth=0.17'f32,drop=0.155'f32):proc(p:Vec3):float32 {.closure.} =
  ## Smooth shoulder and collar proxy in the same crown frame as the groom.
  ## Use an exact wardrobe SDF instead for prominent contact with a prop.
  if halfWidth notin 0.10'f32..0.32'f32 or drop notin 0.08'f32..0.32'f32:
    raise newException(ValueError,"Invalid shoulder dimensions")
  let inv=inverse(body.collar)
  if inv.issues.len>0:raise newException(ValueError,"Singular collar pose")
  let relative=inv.value*body.head
  result=proc(p:Vec3):float32 =
    let q=apply(relative,Point[Local](p)).rawVec3
    let x=abs(q[0])
    let y=q[1]+drop
    let z=q[2]+0.031
    # Rounded cross sections blend the clavicle into the upper back.
    let top=y+0.33*(x-0.114)+0.22*z
    let shell=length(vec3(max(0'f32,x-halfWidth+0.071),
       max(0'f32,top+0.078),z*0.78))-0.078
    let collar=max(q[1]+0.096+0.39*q[2],length(vec3(q[0],0,q[2]+0.018))-0.073)
    min(collar,shell)
