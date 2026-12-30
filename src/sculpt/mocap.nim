## Cast a recorded human performance on a machine, as giant-robot films do: a
## stunt performer blocks the fight, animators slow it for size, take the soft
## human axes out and stretch the contrast between poses, then weight goes on top.
## Hand the result to `enlist` and the ragdoll supplies that weight.
##
## `readClip` a BVH file, `stunt` a stretch of it on a Build, read `punches` for the
## moments to aim, and pass `wants` as the motion.
import std/[math,algorithm]
import ./compose
import ./brawl
import ./ragdoll
import ../../cg/data_capture_clip_nim/src/capture_clip_lib as capture
export capture.readClip,capture.Clip,capture.seconds,capture.bursts,capture.jointIndex

const cmuUnit* = 0.0254/0.45 ## Metres per unit in BVH conversions of the CMU library.

type
  Marker* = enum hips,chestMark,headMark,hipMark,kneeMark,ankleMark,toeMark,shoulderMark,elbowMark,wristMark
  Punch* = object
    ## One recorded stroke of a fist, on the machine's own clock.
    side*:RigSide
    start*,hit*,stop*:float32
    way*:Vec3        ## World direction the fist travels as it lands.
    speed*:float32   ## Metres per second at the machine's size, before any retiming.
  Stunt* = ref object
    clip:Clip
    build:Build
    joints:array[Marker,array[2,int]]
    mirror:bool
    first,past:float64
    size,slow,stiff:float32
    heading:float32            ## Turns the clip to face where it is told.
    origin:array[2,float64]
    at:Vec3
    sole,flat:array[2,float64] ## Recorded ankle height and foot slope when standing.
    spread:Vec3
    clock:seq[float32]         ## Machine seconds at each even step of the clip.
    punches*:seq[Punch]

func froude*(height:float32,human=1.75'f32):float32=sqrt(height/human)
  ## How much slower gravity makes the same move at this height. A 270 foot robot
  ## comes out at 6.9. The animators of Pacific Rim: Uprising settled on one seventh.

func shiftTo(p:Vec3):Pose=moveBy(p[0],p[1],p[2])
func v3(a:Vec):Vec3=vec3(a[0].float32,a[1].float32,a[2].float32)
func frame(u,n:Vec3):Pose =
  let x=unit(u)
  let y=unit(n-x*dot(n,x))
  let z=cross(x,y)
  fromColumns[Local,Local]([x[0],x[1],x[2],0'f32],[y[0],y[1],y[2],0'f32],[z[0],z[1],z[2],0'f32],[0'f32,0,0,1])

type Body=object
  ## The performer at one instant, mirrored and turned, still human size.
  at:array[Marker,array[2,Vec3]]
  pelvis,chest,head:Pose
  bend:array[2,array[2,Vec3]]  ## Hinge pin of the arm, then the leg, by side.

func turned(s:Stunt,v:Vec3):Vec3 =
  let q=if s.mirror:vec3(-v[0],v[1],v[2]) else:v
  spin(0,s.heading,0).point(q)
func posed(s:Stunt,m:Turn):Pose =
  ## A rotation seen in the mirror keeps its handedness.
  let k=if s.mirror: -1'f32 else:1'f32
  let r=fromColumns[Local,Local](
    [m[0][0].float32,k*m[1][0].float32,k*m[2][0].float32,0'f32],
    [k*m[0][1].float32,m[1][1].float32,m[2][1].float32,0'f32],
    [k*m[0][2].float32,m[1][2].float32,m[2][2].float32,0'f32],[0'f32,0,0,1])
  spin(0,s.heading,0)*r

func other(s:Stunt,side:int):int=(if s.mirror:1-side else:side)
func bodyAt(s:Stunt,τ:float64):Body =
  let p=s.clip.stanceAt(τ)
  for m in Marker:
    for side in 0..1:
      var v=p.at[s.joints[m][s.other(side)]].v3
      v[0]-=s.origin[0].float32
      v[2]-=s.origin[1].float32
      result.at[m][side]=s.turned(v)
  result.pelvis=s.posed(p.turn[s.joints[hips][0]])
  result.chest=s.posed(p.turn[s.joints[chestMark][0]])
  result.head=s.posed(p.turn[s.joints[headMark][0]])
  for side in 0..1:
    for leg,(root,mid) in [(shoulderMark,elbowMark),(hipMark,kneeMark)]:
      let who=s.joints[root][s.other(side)]
      let bone=s.clip.joints[s.joints[mid][s.other(side)]].offset.v3
      let pin=cross(bone,vec3(0,0,(if leg==1: -1'f32 else:1'f32)))
      let q=p.turn[who].apply([pin[0].float64,pin[1].float64,pin[2].float64]).v3
      # A pin is an axis. It flips in a mirror where a direction would not.
      result.bend[leg][side]=(if s.mirror:s.turned(q)*(-1'f32) else:s.turned(q))

func angles(p:Pose):Vec3 =
  ## Pitch, yaw and roll in degrees, in the order `spin` applies them.
  let z=p.aim(vec3(0,0,1))
  let x=p.aim(vec3(1,0,0))
  let y=p.aim(vec3(0,1,0))
  vec3(radToDeg(arcsin(clamp(-z[1],-1'f32,1'f32))),radToDeg(arctan2(z[0],z[2])),radToDeg(arctan2(x[1],y[1])))
func eased(p:Pose,stiff:float32):Pose =
  ## A steel spine twists on a bearing. It bends far less than a person's.
  let a=p.angles
  spin(a[0]*(1-0.6'f32*stiff),a[1],a[2]*(1-stiff))

func clipTime(s:Stunt,t:float32):float64 =
  if t<=0:return s.first+t.float64/s.slow
  if t>=s.clock[^1]:return s.past+(t-s.clock[^1]).float64/s.slow
  let k=max(1,s.clock.upperBound(t))
  let u=(t-s.clock[k-1])/max(1e-6'f32,s.clock[k]-s.clock[k-1])
  s.first+(s.past-s.first)*(k.float32-1+u).float64/s.clock.high.float64
func machineTime(s:Stunt,τ:float64):float32 =
  let x=clamp((τ-s.first)/(s.past-s.first),0.0,1.0)*s.clock.high.float64
  let k=min(int(x),s.clock.high-1)
  s.clock[k]+(s.clock[k+1]-s.clock[k])*(x-k.float64).float32

func seconds*(s:Stunt):float32=s.clock[^1]

proc carryAt*(s:Stunt,t:float32):Carry =
  ## The performance on this machine at t seconds, in world space.
  let k=s.build.bones
  let p=s.bodyAt(clamp(s.clipTime(t),0.0,s.clip.seconds))
  let mid=(k.hip[port]+k.hip[starboard])*0.5
  var middle=(p.at[hipMark][0]+p.at[hipMark][1])*0.5
  let ground=(s.sole[0]+s.sole[1]).float32*0.5
  let high=k.ankle[port][1]+(middle[1]-ground)*s.size
  middle=vec3(middle[0]*s.size+s.at[0],high+s.at[1],middle[2]*s.size+s.at[2])
  let pelvis=p.pelvis.eased(s.stiff*0.6'f32)
  result.pelvis=shiftTo(middle)*pelvis*shiftTo(-mid)
  let chest=pelvis*(p.pelvis.invert*p.chest).eased(s.stiff)
  result.chest=shiftTo(result.pelvis.point(k.waist))*chest*shiftTo(-k.waist)
  let head=chest*(p.chest.invert*p.head).eased(s.stiff*0.5'f32)
  result.head=shiftTo(result.chest.point(k.neck))*head*shiftTo(-k.neck)
  for side in RigSide:
    let i=ord(side)
    # Arms keep the performer's angles, so a jab stays a jab on longer arms.
    let u=p.at[elbowMark][i]-p.at[shoulderMark][i]
    let v=p.at[wristMark][i]-p.at[elbowMark][i]
    let plane=cross(unit(u),unit(v))
    let pin=plane+unit(p.bend[0][i])*0.12'f32
    let rest=vec3(-1,0,0)
    let u0=k.elbow[side]-k.shoulder[side]
    let v0=k.wrist[side]-k.elbow[side]
    let arm=frame(u,pin)*frame(u0,rest).invert
    let fore=frame(v,pin)*frame(v0,rest).invert
    result.arm[side]=shiftTo(result.chest.point(k.shoulder[side]))*arm*shiftTo(-k.shoulder[side])
    result.fore[side]=shiftTo(result.arm[side].point(k.elbow[side]))*fore*shiftTo(-k.elbow[side])
    result.hand[side]=result.fore[side]
    # Feet keep the performer's marks, so they plant and push where a person's do.
    let foot=p.at[ankleMark][i]
    let lift=max(0'f32,(foot[1]-s.sole[i].float32)*s.size)
    let goal=vec3(foot[0]*s.size+s.at[0],k.ankle[side][1]+lift+s.at[1],foot[2]*s.size+s.at[2])+s.spread*side.outward
    let toes=p.at[toeMark][i]-foot
    let slope=radToDeg(arctan2(toes[1],hypot(toes[0],toes[2])))-s.flat[i].float32
    let yaw=radToDeg(arctan2(toes[0],toes[2]))
    let bent=clamp(-slope,-40'f32,55'f32)*smoothstep(0.02,0.12,lift/k.ankle[side][1])
    let hip=result.pelvis.point(k.hip[side])
    let pole=hip+(p.at[kneeMark][i]-(p.at[hipMark][i]+p.at[ankleMark][i])*0.5)*(4*s.size)+result.pelvis.aim(vec3(0,-0.5,0.4))
    let leg=limb(k.hip[side],k.knee[side],k.ankle[side],result.pelvis,hip,goal,pole,0)
    result.thigh[side]=leg.upper
    result.shin[side]=leg.lower
    result.foot[side]=shiftTo(leg.tip)*spin(bent,yaw,0)*shiftTo(-k.ankle[side])
    result.planted[side]=lift<0.05'f32*k.ankle[side][1]+0.02

proc stunt*(clip:Clip,b:Build,first,past:float64,at=vec3(0,0,0),facing=0'f32,contrast=0.35'f32,
            stiff=0.5'f32,pace=1'f32,mirror=false,fast=3.2,
            names=[["Hips","Hips"],["Spine1","Spine1"],["Head","Head"],["RightUpLeg","LeftUpLeg"],["RightLeg","LeftLeg"],
              ["RightFoot","LeftFoot"],["RightToeBase","LeftToeBase"],["RightArm","LeftArm"],
              ["RightForeArm","LeftForeArm"],["RightHand","LeftHand"]]):Stunt =
  ## Cast clip seconds `first` to `past` on a machine. It starts with its hips over `at`
  ## and fights towards `facing`, degrees about Y from +Z.
  ## Time stretches by the square root of size, then `pace` speeds it up again for
  ## the screen: 1 is honest, 1.3 a strong machine, 2 a toy.
  ## `contrast` lingers on the poses and snaps between them. 0 keeps the performer's
  ## rhythm, and no stroke ever runs more than half again its honest speed. `stiff` takes bend out of the spine, 0 is a person, 1 a girder.
  ## `fast` is the hand speed, in human metres per second, that counts as a punch.
  if not (first>=0 and past>first+0.05 and past<=clip.seconds+1e-6):
    raise newException(ValueError,"Stunt needs a stretch inside the clip")
  if not (contrast in 0'f32..1'f32 and stiff in 0'f32..1'f32 and pace in 0.3'f32..3'f32):
    raise newException(ValueError,"Stunt contrast and stiffness run 0 to 1, pace 0.3 to 3")
  let s=Stunt(clip:clip,build:b,first:first,past:past,mirror:mirror,stiff:stiff,at:at)
  for m in Marker:
    for i in 0..1:s.joints[m][i]=clip.jointIndex(names[ord(m)][i])
  # The first frame of many clips is a calibration pose.
  let calm=min(0.05,clip.seconds)
  let span=clip.stanceAt(calm)
  func reach(p:capture.Stance,a,b:int):float32=length(p.at[a].v3-p.at[b].v3)
  let human=reach(span,s.joints[hipMark][0],s.joints[kneeMark][0])+reach(span,s.joints[kneeMark][0],s.joints[ankleMark][0])
  let k=b.bones
  let limbs=length(k.hip[port]-k.knee[port])+length(k.knee[port]-k.ankle[port])
  s.size=limbs/human
  s.slow=froude(b.height)/pace
  # Where the soles are, from the lowest tenth of the clip.
  for i in 0..1:
    var low:seq[tuple[y,slope:float64]]
    for n in 0..200:
      let p=clip.stanceAt(calm+(clip.seconds-calm)*n.float64/200)
      let a=p.at[s.joints[ankleMark][s.other(i)]]
      let q=p.at[s.joints[toeMark][s.other(i)]]
      low.add (a[1],radToDeg(arctan2(q[1]-a[1],hypot(q[0]-a[0],q[2]-a[2]))))
    low.sort
    s.sole[i]=low[20].y
    s.flat[i]=low[20].slope
  # A fighter looks at what they hit. Turn the clip by where the head points.
  var hits:array[2,seq[Burst]]
  var way=vec3(0,0,0)
  let chest=s.joints[chestMark][0]
  let face=s.joints[headMark][0]
  for n in 0..60:
    let z=clip.stanceAt(first+(past-first)*n.float64/60).turn[face].apply([0.0,0,1])
    way=way+vec3(z[0].float32,0,z[2].float32)
  way=unit(way)
  for i in 0..1:
    let fist=s.joints[wristMark][s.other(i)]
    for h in clip.bursts(fist,fast,relativeTo=chest,first=first,past=past):
      # Out counts. Loading up and coming home do not.
      let d=clip.stanceAt(h.peak+0.03).at[fist].v3-clip.stanceAt(h.peak-0.03).at[fist].v3
      if dot(unit(d),way)>0.1:hits[i].add h
  let start=clip.stanceAt(first)
  if mirror:way[0]= -way[0]
  s.heading=facing-radToDeg(arctan2(way[0],way[2]))
  let root=(start.at[s.joints[hipMark][0]].v3+start.at[s.joints[hipMark][1]].v3)*0.5
  s.origin=[root[0].float64,root[2].float64]
  # Wide hips stand wide. One fixed shift, so a planted foot never skates.
  let p=s.bodyAt(first)
  var across=p.at[hipMark][1]-p.at[hipMark][0]
  let wide=length(across)
  across[1]=0
  s.spread=unit(across)*max(0'f32,(k.hip[starboard][0]-k.hip[port][0]-wide*s.size)*0.5'f32)
  # Milk the contrast: slow where the body is quiet, quick where it is not.
  const steps=240
  var life:array[steps,float32]
  for n in 0..<steps:
    let τ=first+(past-first)*(n.float64+0.5)/steps
    for m in [wristMark,ankleMark]:
      for i in 0..1:life[n]+=clip.speedAt(s.joints[m][i],τ,window=0.08).float32
    life[n]+=2*clip.speedAt(s.joints[chestMark][0],τ,window=0.08).float32
  let usual=sum(life)/steps
  var linger:array[steps,float32]
  for n in 0..<steps:
    # Look a little either side, so the clock itself has no corners.
    var e,w=0'f32
    for d in -8..8:
      let g=exp(-(d*d).float32/30)
      e+=g*life[clamp(n+d,0,steps-1)]
      w+=g
    linger[n]=pow(clamp(e/w/usual,0.1'f32,8'f32),-contrast)
  # A heavy arm hurried more than half again looks like a toy's. Fast strokes stop
  # there, and the poses around them pay the rest of the time.
  const hurry=1/1.5'f32
  var (lo,hi)=(0'f32,20'f32)
  for pass in 0..40:
    let k=(lo+hi)/2
    var total=0'f32
    for x in linger:total+=max(k*x,hurry)
    if total<steps.float32:lo=k else:hi=k
  let each=((past-first)*s.slow.float64/steps).float32
  s.clock= @[0'f32]
  for x in linger:s.clock.add s.clock[^1]+max(hi*x,hurry)*each
  for i in 0..1:
    for h in hits[i]:
      let a=s.bodyAt(h.peak-0.03).at[wristMark][i]
      let z=s.bodyAt(h.peak+0.03).at[wristMark][i]
      # A fist is spent a little after it is fastest. That is where the target stands.
      s.punches.add Punch(side:RigSide(i),start:s.machineTime(h.start),hit:s.machineTime(min(h.stop,h.peak+0.045)),
        stop:s.machineTime(h.stop),way:unit(z-a),speed:h.speed.float32*s.size/s.slow)
  s.punches.sort(proc(a,b:Punch):int=cmp(a.hit,b.hit))
  s

proc wants*(s:Stunt,since=0'f32):Motion=(proc(t:float32):Carry=s.carryAt(t+since))
  ## The performance as the motion `enlist` chases.

proc hands*(a,b:Motion,start,stop:float32):Motion =
  ## Hand one motion to the next between two times: a clip to authored marks, or
  ## a stagger back into a recorded guard.
  if stop<=start:raise newException(ValueError,"A handover takes time")
  proc(t:float32):Carry =
    let u=smoothstep(start,stop,t)
    if u<=0:return a(t)
    result=b(t)
    if u>=1:return
    let was=a(t)
    result.pelvis=was.pelvis.settle(result.pelvis,u)
    result.chest=was.chest.settle(result.chest,u)
    result.head=was.head.settle(result.head,u)
    for s in RigSide:
      result.thigh[s]=was.thigh[s].settle(result.thigh[s],u)
      result.shin[s]=was.shin[s].settle(result.shin[s],u)
      result.foot[s]=was.foot[s].settle(result.foot[s],u)
      result.arm[s]=was.arm[s].settle(result.arm[s],u)
      result.fore[s]=was.fore[s].settle(result.fore[s],u)
      result.hand[s]=was.hand[s].settle(result.hand[s],u)

proc aimed*(p:var FightPlan,b:Build,s:Stunt,target:string,spot:Vec3,begin=0'f32,force=0'f32,least=0'f32) =
  ## Send every recorded punch at a point on the other machine. The performer
  ## boxed the air: this closes the last metre while the clip keeps its timing.
  for h in s.punches:
    let t=h.hit-begin
    if h.speed<least or t<=0 or t>p.seconds:continue
    p.punch(b,h.side,max(0'f32,h.start-begin+(h.hit-h.start)*0.35),t+(h.hit-h.start)*0.3,target,spot,h.speed*1.5,force)
