## Fight choreography for heavy machines. Direct two bodies with weight marks,
## planted steps, true-gravity leaps and strikes that land on an exact tick.
## Every sample is addressable in isolation, so picture, camera and sound share it.
import std/[math,strformat]
import ./[forms,rigid,motion]
from ./vehicle_shell import matrixToQuat
from ./industrial import stopRecoil
import ../mesh/rig except Pose
export rigid

const gravity* = 9.81'f32

# ---- Marks: velocity-continuous motion with authored impacts ----------------
type
  MarkKind* = enum
    flow  ## Carry speed through the mark. Never overshoots it.
    rest  ## Arrive and leave at zero speed.
    slam  ## Accelerate into the mark and stop dead. The end of a blow.
  Mark* = object
    t*:float32
    v*:Vec3
    kind*:MarkKind
  Line* = object
    marks:seq[Mark]
    arrive,leave:seq[Vec3]

func mark*(t:float32,x,y,z:float32,kind=flow):Mark = Mark(t:t,v:vec3(x,y,z),kind:kind)

func line*(marks:varargs[Mark]):Line =
  ## Monotone cubic through timed vectors. Give at least one mark.
  if marks.len==0:raise newException(ValueError,"A line needs a mark")
  for i,m in marks:
    if not (isFinite(m.t) and isFinite(m.v)) or (i>0 and m.t<=marks[i-1].t):
      raise newException(ValueError,"Marks need finite values at increasing times")
    result.marks.add m
  let n=marks.len
  result.arrive.setLen n
  result.leave.setLen n
  let keys=result.marks
  func slope(i:int):Vec3=(keys[i+1].v-keys[i].v)*(1/(keys[i+1].t-keys[i].t))
  for i in 0..<n:
    case marks[i].kind
    of rest:discard
    of slam:
      if i>0:result.arrive[i]=slope(i-1)*2.35'f32
    of flow:
      if i in 1..<n-1:
        let a=slope(i-1)
        let b=slope(i)
        for k in 0..2:
          if a[k]*b[k]>0:
            result.arrive[i][k]=2*a[k]*b[k]/(a[k]+b[k])
        result.leave[i]=result.arrive[i]

func at*(l:Line,t:float32):Vec3 =
  let m=l.marks
  if t<=m[0].t:return m[0].v
  for i in 1..m.high:
    if t<m[i].t:
      let h=m[i].t-m[i-1].t
      let u=(t-m[i-1].t)/h
      let s=1-u
      return m[i-1].v*(s*s*(1+2*u))+m[i].v*(u*u*(3-2*u))+
        l.leave[i-1]*(h*u*s*s)-l.arrive[i]*(h*u*u*s)
  m[^1].v

# ---- Fighters ---------------------------------------------------------------
type
  Skeleton* = object
    ## Joints of a standing machine, soles on y=0, facing +Z, origin between the feet.
    waist*,neck*:Vec3
    hip*,knee*,ankle*,shoulder*,elbow*,wrist*:array[RigSide,Vec3]
    toe*:float32       ## Ankle to toe tip, metres.
    knuckle*:float32   ## Wrist to striking face, metres.
    legGive*,armGive*:float32 ## Telescoping share of the first link. 0 is a rigid bone.
    shell*:array[RigSide,seq[Vec3]] ## Standing points of armour hung on each shin. The heel
                                    ## rises rather than let a kneel push them through the road.
  Step* = object
    touch*,span*,yaw*,lift*:float32
    at*:Vec3           ## Ground point below the ankle.
    air*:bool          ## Belongs to a leap. The foot tucks under the body.
  Leap* = object
    off*,land*:float32
  Skid* = object
    start*,stop*:float32
    travel*:Vec3
  Ground* = proc(x,z,t:float32):float32 {.closure,gcsafe,raises:[],noSideEffect.}
    ## Road height under a point. Nil is flat ground at 0.
  Goal* = proc(t:float32):Vec3 {.closure,gcsafe,raises:[].}
  Reach* = object
    start*,hit*,hold*,back*:float32
    goal*:Goal         ## World point for the knuckles.
    arc*:Vec3          ## World bow of the path, for hooks and overhand blows.
    open*:bool         ## A palm or grab. Bring the wrist itself to the point.
  Blow* = object
    ## A landed hit. Force points where the body is driven.
    t*:float32
    force*:Vec3        ## Direction times degrees of chest rotation.
    twist*:float32     ## Signed degrees about the spine.
  Fighter* = object
    bones*:Skeleton
    root*:Line         ## Pelvis: x, height change from standing, z.
    turn*:Line         ## Whole body: pitch, heading, roll in degrees.
    chest*,head*:Line  ## Relative pitch, twist, roll in degrees.
    guard*:array[RigSide,Line] ## Wrist from shoulder: outward, up, forward. Metres.
    steps*:array[RigSide,seq[Step]]
    tuck*:Vec3         ## Foot shift during a leap: outward, up, forward.
    leaps*:seq[Leap]
    skids*:seq[Skid]
    reaches*:array[RigSide,seq[Reach]]
    blows*:seq[Blow]
    ring*:tuple[hz,decay:float32] ## Chassis recoil. Heavy machines ring slowly.
    idle*:float32      ## Degrees of slow breathing sway.
    ground*:Ground     ## Soles and shin armour stand on this.
  Carry* = object
    ## Rigid moves from the standing machine to this instant, in world space.
    ## Multiply any standing part by the carry of its bone.
    pelvis*,chest*,head*:Pose
    thigh*,shin*,foot*,arm*,fore*,hand*:array[RigSide,Pose]
    short*:array[RigSide,float32]   ## Metres a hand misses its goal.
    strain*:array[RigSide,float32]  ## Metres a leg misses its mark.
    planted*:array[RigSide,bool]

func outward*(s:RigSide):float32=(if s==port: -1'f32 else:1'f32)
func mix(a,b:Vec3,u:float32):Vec3=a+(b-a)*u
func shiftBy(p:Vec3):Pose=moveBy(p[0],p[1],p[2])
func deg(d:float32):Radians=radians(d*Turn/360)
func spin*(pitchDeg,yawDeg,rollDeg:float32):Pose=yaw(deg(yawDeg))*pitch(deg(pitchDeg))*roll(deg(rollDeg))
func spin(v:Vec3):Pose=spin(v[0],v[1],v[2])
func about*(c:Vec3,r:Pose):Pose=shiftBy(c)*r*shiftBy(-c)
func point*(p:Pose,v:Vec3):Vec3=apply(p,localPoint(v[0],v[1],v[2])).rawVec3
func aim*(p:Pose,v:Vec3):Vec3=p.point(v)-p.translationPart

func invert*(p:Pose):Pose =
  ## Inverse of a rotation, translation and uniform scale.
  let c=p.cols
  let s=1/(c[0][0]*c[0][0]+c[0][1]*c[0][1]+c[0][2]*c[0][2])
  let t=vec3(c[3][0],c[3][1],c[3][2])
  func row(i:int):Vec3=vec3(c[i][0],c[i][1],c[i][2])*s
  fromColumns[Local,Local](
    [row(0)[0],row(1)[0],row(2)[0],0'f32],[row(0)[1],row(1)[1],row(2)[1],0'f32],
    [row(0)[2],row(1)[2],row(2)[2],0'f32],
    [-dot(row(0),t),-dot(row(1),t),-dot(row(2),t),1'f32])

func settle*(a,b:Pose,u:float32):Pose =
  ## Blend two rigid poses along the short arc. Hands a baked take to live direction.
  if u<=0:return a
  if u>=1:return b
  let q=slerp(matrixToQuat(a),matrixToQuat(b),u.float64)
  result=shiftBy(mix(a.translationPart,b.translationPart,u))*quatToAffine[Local,Local](
    when compiles(q.value):q.value else:q)

func swing(a,b:Vec3):Pose =
  let x=unit(a)
  let y=unit(b)
  let axis=cross(x,y)
  let s=length(axis)
  if s<1e-6:
    if dot(x,y)>0:return moveBy(0,0,0)
    let side=cross(x,if abs(x[0])<0.85:vec3(1,0,0) else:vec3(0,0,1))
    return quatToAffine[Local,Local](quatFromAxisAngle(side,PI).value)
  quatToAffine[Local,Local](quatFromAxisAngle(axis,arctan2(s,dot(x,y)).float64).value)

func turning(p:Pose):Pose=shiftBy(-p.translationPart)*p

func ease(a,b,t:float32):float32 =
  let u=clamp((t-a)/(b-a),0'f32,1'f32)
  u*u*(3-2*u)
func skidAt*(f:Fighter,t:float32):Vec3 =
  ## Friction-braked slide shared by the body and both feet.
  for s in f.skids:
    let u=clamp((t-s.start)/(s.stop-s.start),0'f32,1'f32)
    result=result+s.travel*(1-(1-u)*(1-u))

func airborne*(f:Fighter,t:float32):bool =
  for l in f.leaps:
    if t>l.off and t<l.land:return true

func rootAt*(f:Fighter,t:float32):Vec3 =
  ## In a leap only gravity shapes the height and the ground speed is constant.
  for l in f.leaps:
    if t>l.off and t<l.land:
      let a=f.root.at(l.off)+f.skidAt(l.off)
      let b=f.root.at(l.land)+f.skidAt(l.land)
      let u=(t-l.off)/(l.land-l.off)
      return a+(b-a)*u+vec3(0,0.5*gravity*(t-l.off)*(l.land-t),0)
  f.root.at(t)+f.skidAt(t)

func groundAt(f:Fighter,p:Vec3,t:float32):float32 =
  if f.ground==nil:0'f32 else:f.ground(p[0],p[2],t)

type FootState = tuple[p:Vec3,yaw,tip,tuck:float32,down:bool]
func footAt(f:Fighter,side:RigSide,t:float32):FootState =
  let steps=f.steps[side]
  if steps.len==0:raise newException(ValueError,"Each foot needs an opening step")
  var k=0
  while k<steps.high and t>steps[k+1].touch-steps[k+1].span:inc k
  let b=steps[k]
  let slide=f.skidAt(t)
  if k==0 or t>=b.touch:
    let p=b.at+slide
    return (p+vec3(0,f.groundAt(p,t),0),b.yaw,0'f32,0'f32,true)
  let a=steps[k-1]
  let u=clamp((t-b.touch+b.span)/b.span,0'f32,1'f32)
  let w=ease(0,1,u)
  result.p=mix(a.at+vec3(0,f.groundAt(a.at+slide,t),0),b.at+vec3(0,f.groundAt(b.at+slide,t),0),w)+slide
  result.yaw=a.yaw+(b.yaw-a.yaw)*w
  # Peel the heel, carry the toe through and set the heel down first.
  result.tip=21*ease(0,0.22,u)*(1-ease(0.25,0.62,u))-13*ease(0.5,0.8,u)*(1-ease(0.86,1,u))
  if b.air:result.tuck=ease(0,0.2,u)*(1-ease(0.68,1,u))
  else:result.p[1]+=b.lift*16*u*u*(1-u)*(1-u)

func limb*(rootRest,midRest,endRest:Vec3,parent:Pose,root,goal,pole:Vec3,give:float32):
    tuple[upper,lower:Pose,tip:Vec3,miss:float32] =
  let l1=length(midRest-rootRest)
  let l2=length(endRest-midRest)
  let d=length(goal-root)
  let reach=0.992'f32
  let a=clamp(max(l1,d/reach-l2),l1,l1*(1+give))
  let short=max(abs(a-l2)*1.02'f32+0.01'f32,min(d,(a+l2)*reach))
  let to=root+unit(goal-root)*short
  let ik=solveTwoLinkIk(root,to,pole,a.float64,l2.float64).value
  let mid=ik.elbowPos
  let turn=parent.turning
  let r1=swing(turn.aim(midRest-rootRest),mid-root)*turn
  # A sliding first link stays on its joint and draws its ram out of the socket.
  result.upper=shiftBy(mid)*r1*shiftBy(-midRest)
  let r2=swing(r1.aim(endRest-midRest),ik.endPos-mid)*r1
  result.lower=shiftBy(mid)*r2*shiftBy(-midRest)
  result.tip=result.lower.point(endRest)
  result.miss=length(goal-result.tip)

func recoilAt*(f:Fighter,t:float32,delay=0'f32):tuple[lean:Vec3,twist:float32] =
  for b in f.blows:
    let r=stopRecoil(t-b.t-delay,f.ring.hz,f.ring.decay)
    result.lean=result.lean+b.force*r
    result.twist+=b.twist*r

func torsoAt*(f:Fighter,t:float32):tuple[pelvis,chest,head:Pose] =
  ## Body without limbs. An opponent can aim at this with no circular solve.
  let b=f.bones
  var root=f.rootAt(t)
  if not f.airborne(t):
    # Keep the pelvis inside the reach of whichever feet carry it.
    let turn=spin(f.turn.at(t))
    for side in RigSide:
      let foot=f.footAt(side,t)
      if not foot.down:continue
      let l=length(b.knee[side]-b.hip[side])*(1+b.legGive)+length(b.ankle[side]-b.knee[side])
      let hip=b.waist+root+turn.aim(b.hip[side]-b.waist)
      let d=vec3(foot.p[0]-hip[0],0,foot.p[2]-hip[2])
      let room=sqrt(max(0.01'f32,(0.985'f32*l)*(0.985'f32*l)-dot(d,d)))
      let over=hip[1]-(b.ankle[side][1]+foot.p[1]+room)
      # Round the corner, so the knee never snaps straight.
      const k=0.11'f32
      root[1]-=0.5'f32*(over+sqrt(over*over+k*k))-(if over < -6*k:0.5'f32*(over+sqrt(over*over+k*k)) else:0'f32)
  result.pelvis=shiftBy(root)*b.waist.about(spin(f.turn.at(t)))
  let sway=vec3(0.62*sin(1.31*t),0.8*sin(0.83*t+0.7),0.45*sin(1.07*t+2))*f.idle
  let hit=f.recoilAt(t)
  let c=f.chest.at(t)+sway+vec3(0,hit.twist,0)
  result.chest=result.pelvis*b.waist.about(spin(c))
  let pivot=result.chest.point(b.waist)
  let deg=length(hit.lean)
  if deg>1e-4:
    let axis=cross(vec3(0,1,0),unit(hit.lean))
    if length(axis)>1e-4:
      result.chest=pivot.about(quatToAffine[Local,Local](
        quatFromAxisAngle(axis,(deg*Turn/360).float64).value))*result.chest
  # The neck gives a moment after the chest.
  let late=f.recoilAt(t,0.045)
  let face=f.head.at(t)
  let chin=result.chest.turning.invert.aim(late.lean)
  result.head=result.chest*b.neck.about(spin(face+vec3(-0.9*chin[2],0.7*late.twist,-0.9*chin[0])))

func pressure(r:Reach,t:float32):float32 =
  if t<=r.start or t>=r.back:return 0
  if t<r.hit:
    let u=(t-r.start)/(r.hit-r.start)
    return u*u*(1.65'f32-0.65'f32*u)
  if t<=r.hold:return 1
  1-ease(r.hold,r.back,t)

func shellDepth(f:Fighter,side:RigSide,shin:Pose,t:float32):float32 =
  ## How far the shin's armour is under the road. Positive when buried.
  for q in f.bones.shell[side]:
    let p=shin.point(q)
    if p[1]<0.6'f32:result=max(result,min(0'f32,q[1])+min(0'f32,f.groundAt(p,t))-p[1])

proc solveAt(f:Fighter,t,raised:float32):Carry =
  let b=f.bones
  var body=f.torsoAt(t)
  if raised>0:
    let up=shiftBy(vec3(0,raised,0))
    body.pelvis=up*body.pelvis
    body.chest=up*body.chest
    body.head=up*body.head
  result.pelvis=body.pelvis
  result.chest=body.chest
  result.head=body.head
  let facing=spin(0,f.turn.at(t)[1],0)
  for side in RigSide:
    let s=side.outward
    let foot=f.footAt(side,t)
    result.planted[side]=foot.down
    let toeDrop=abs(sin(foot.tip*Turn/360'f32))*b.toe
    var ankle=foot.p+vec3(0,b.ankle[side][1]+toeDrop,0)
    var shoe=spin(foot.tip,foot.yaw,0)
    if foot.tuck>0:
      let hung=body.pelvis.point(b.ankle[side]+vec3(s*f.tuck[0],f.tuck[1],f.tuck[2]))
      ankle=mix(ankle,hung,foot.tuck)
      shoe=settle(shoe,body.pelvis.turning,foot.tuck)
    let hip=body.pelvis.point(b.hip[side])
    let knee=hip+body.pelvis.aim(vec3(s*0.24'f32,-0.55,1.5))
    var leg=limb(b.hip[side],b.knee[side],b.ankle[side],body.pelvis,hip,ankle,knee,b.legGive)
    if b.shell[side].len>0 and foot.tuck<=0:
      var rise=toeDrop
      for pass in 0..4:
        let deep=f.shellDepth(side,leg.lower,t)
        if deep<0.004:break
        rise=min(rise+deep*1.05'f32,b.toe*0.94'f32)
        ankle[1]=foot.p[1]+b.ankle[side][1]+rise
        leg=limb(b.hip[side],b.knee[side],b.ankle[side],body.pelvis,hip,ankle,knee,b.legGive)
      if rise>toeDrop:
        let tip=arcsin(rise/b.toe)*360/Turn
        shoe=spin((if foot.tip<0: -tip else:tip),foot.yaw,0)
    result.thigh[side]=leg.upper
    result.shin[side]=leg.lower
    result.strain[side]=if foot.down:leg.miss else:0
    result.foot[side]=shiftBy(leg.tip)*shoe*shiftBy(-b.ankle[side])

    let socket=body.chest.point(b.shoulder[side])
    let g=f.guard[side].at(t)
    var wrist=body.chest.point(b.shoulder[side]+vec3(s*g[0],g[1],g[2]))
    var struck=0'f32
    var mark=wrist
    let pole=socket+body.chest.aim(vec3(s*1.15'f32,-1.0,-0.62))
    template solve(to:Vec3):untyped =
      limb(b.shoulder[side],b.elbow[side],b.wrist[side],body.chest,socket,to,pole,b.armGive)
    for r in f.reaches[side]:
      let w=r.pressure(t)
      if w<=0:continue
      let target=r.goal(t)
      var stop=target
      if not r.open:
        # The fist runs on past the wrist along the forearm, wherever that bends to.
        stop=target-unit(target-socket)*b.knuckle
        for pass in 0..3:
          let trial=solve(stop)
          let wristAt=trial.tip
          let fist=wristAt+unit(wristAt-trial.lower.point(b.elbow[side]))*b.knuckle
          stop=stop+(target-fist)*0.8'f32
      wrist=mix(wrist,stop,w)+r.arc*(4*w*(1-w))
      if w>=1:
        struck=1
        mark=stop
    let arm=solve(wrist)
    result.arm[side]=arm.upper
    result.fore[side]=arm.lower
    result.hand[side]=arm.lower
    if struck>0:result.short[side]=length(arm.tip-mark)

proc carryAt*(f:Fighter,t:float32):Carry =
  ## The whole pose. A crouch goes only as deep as the shin armour allows.
  var raised=0'f32
  for pass in 0..5:
    result=f.solveAt(t,raised)
    var deep=0'f32
    for side in RigSide:deep=max(deep,f.shellDepth(side,result.shin[side],t))
    if deep<0.01:break
    raised+=deep*1.15'f32

proc lookAt*(c:var Carry,f:Fighter,target:Vec3,amount=1'f32) =
  ## Turn the helmet to an eyeline within the neck's stops, chest first.
  let n=f.bones.neck
  let d=unit(c.chest.turning.invert.aim(target-c.chest.point(n)))
  let side=clamp(arctan2(d[0],d[2])*360/Turn,-58'f32,58'f32)
  let lift=clamp(-arcsin(clamp(d[1],-1'f32,1'f32))*360/Turn,-42'f32,38'f32)
  c.head=c.head.settle(c.chest*n.about(spin(lift,side,0)),clamp(amount,0'f32,1'f32))

func knuckles*(f:Fighter,c:Carry,side:RigSide):Vec3 =
  ## World striking point in front of the solved wrist.
  let w=c.fore[side].point(f.bones.wrist[side])
  let e=c.fore[side].point(f.bones.elbow[side])
  w+unit(w-e)*f.bones.knuckle

func outerPoints*(points:openArray[Vec3]):seq[Vec3] =
  ## The outermost points of a cloud in 98 directions. Enough shell for ground tests.
  if points.len==0:return
  var best:array[98,tuple[reach:float32,at:Vec3]]
  for b in best.mitems:b.reach= -1e9
  for p in points:
    var k=0
    for x in -2..2:
      for y in -2..2:
        for z in -2..2:
          if max(abs(x),max(abs(y),abs(z)))<2:continue
          let d=(p[0]*x.float32+p[1]*y.float32+p[2]*z.float32)/sqrt(float32(x*x+y*y+z*z))
          if d>best[k].reach:best[k]=(d,p)
          inc k
  for b in best:
    if b.at notin result:result.add b.at

# ---- Authoring --------------------------------------------------------------
func step*(touch,x,z,yaw:float32,span=0.42'f32,lift=0.34'f32):Step =
  Step(touch:touch,span:span,yaw:yaw,lift:lift,at:vec3(x,0,z))

proc stand*(f:var Fighter,x,z,yaw:float32,width=0'f32,stagger=0'f32) =
  ## Opening stance. Width and stagger add to the standing skeleton, port foot leading.
  for side in RigSide:
    let a=f.bones.ankle[side]
    let p=spin(0,yaw,0).point(vec3(a[0]+side.outward*width,0,a[2]-side.outward*stagger))
    f.steps[side]= @[step(-1,x+p[0],z+p[2],yaw,0)]

proc pace*(f:var Fighter,side:RigSide,touch,x,z,yaw:float32,span=0.42'f32,lift=0.34'f32) =
  if f.steps[side].len>0 and touch-span<f.steps[side][^1].touch:
    raise newException(ValueError,&"Foot leaves at {touch-span:.2f}s before it lands at {f.steps[side][^1].touch:.2f}s")
  var s=step(touch,x,z,yaw,span,lift)
  s.at=s.at-f.skidAt(touch)
  f.steps[side].add s

proc slide*(f:var Fighter,start,stop:float32,travel:Vec3) =
  ## Skid body and soles together. Declare slides before later marks and steps,
  ## which stay in plain world coordinates.
  if stop<=start:raise newException(ValueError,"A slide needs time to stop")
  f.skids.add Skid(start:start,stop:stop,travel:travel)

proc travel*(f:var Fighter,marks:varargs[Mark]) =
  ## Pelvis path in world metres: x, height change from standing, z.
  var keys:seq[Mark]
  for m in marks:
    var k=m
    k.v=m.v-f.skidAt(m.t)
    keys.add k
  f.root=line(keys)

proc leap*(f:var Fighter,off,land:float32,feet:array[RigSide,tuple[x,z,yaw,lag:float32]]) =
  ## Height comes from gravity and air time alone. Lag lands a foot late.
  if land<=off:raise newException(ValueError,"A leap must land after takeoff")
  f.leaps.add Leap(off:off,land:land)
  for side in RigSide:
    let p=feet[side]
    let touch=land+p.lag
    var s=step(touch,p.x,p.z,p.yaw,touch-off,0)
    s.at=s.at-f.skidAt(touch)
    s.air=true
    f.steps[side].add s

proc strike*(f:var Fighter,side:RigSide,hit:float32,goal:Goal,windup=0.24'f32,
             hold=0.06'f32,back=0.4'f32,arc=vec3(0,0,0),open=false) =
  if windup<=0 or back<=0 or hold<0:raise newException(ValueError,"Invalid strike timing")
  f.reaches[side].add Reach(start:hit-windup,hit:hit,hold:hit+hold,back:hit+hold+back,
    goal:goal,arc:arc,open:open)

proc strike*(f:var Fighter,side:RigSide,hit:float32,at:Vec3,windup=0.24'f32,
             hold=0.06'f32,back=0.4'f32,arc=vec3(0,0,0),open=false) =
  let p=at
  f.strike(side,hit,(proc(t:float32):Vec3 {.closure,gcsafe,raises:[].}=p),windup,hold,back,arc,open)

proc takeBlow*(f:var Fighter,t:float32,force:Vec3,twist=0'f32) =
  f.blows.add Blow(t:t,force:force,twist:twist)

type BrawlIssue* = object
  code*,message*:string
  t*:float32

proc auditBrawl*(f:Fighter,first,past:float32,hz=48,maxGs=6'f32,slack=0.12'f32,
                 floor= -0.02'f32):seq[BrawlIssue] =
  ## Missed contacts, overstretched legs, buried joints and motion no
  ## force explains. Speed changes at a blow, takeoff or landing are expected.
  let dt=1'f32/hz.float32
  template flag(c,m:string,at:float32) = result.add BrawlIssue(code:c,message:m,t:at)
  func explained(t:float32):bool =
    for b in f.blows:
      if abs(t-b.t)<3*dt:return true
    for l in f.leaps:
      if abs(t-l.off)<3*dt or abs(t-l.land)<3*dt:return true
    for s in f.skids:
      if abs(t-s.start)<3*dt:return true
  for i in 0..int((past-first)*hz.float32):
    let t=first+i.float32*dt
    let c=f.carryAt(t)
    for side in RigSide:
      if c.short[side]>slack:flag("SHORT_REACH",&"{side} hand stops {c.short[side]:.2f} m short",t)
      if c.strain[side]>0.03:flag("FOOT_PULLED",&"{side} sole leaves its mark by {c.strain[side]:.2f} m",t)
      for p in [c.fore[side].point(f.bones.wrist[side]),c.fore[side].point(f.bones.elbow[side]),
                c.shin[side].point(f.bones.knee[side])]:
        if p[1]<floor+min(0'f32,f.groundAt(p,t)):flag("BURIED",&"{side} joint {p[1]:.2f} m below the ground",t)
      let deep=f.shellDepth(side,c.shin[side],t)
      if deep> -floor*3:flag("BURIED",&"{side} shin armour {deep:.2f} m below the ground",t)
    let a=f.rootAt(t-dt)
    let m=f.rootAt(t)
    let z=f.rootAt(t+dt)
    let g=length(a+z-m*2)/(dt*dt)/gravity
    if g>maxGs and not explained(t):flag("UNFORCED",&"pelvis turns at {g:.1f} g with nothing hitting it",t)
