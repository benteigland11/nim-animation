## Direct a change of attention on any bound actor. Times are absolute seconds
## on the 48 kHz performance clock. All functions can be sampled out of order.
import std/math
import ./embodiment
export embodiment

type
  FocusChange* = object
    first,last,headMark:Point[World]
    onset,saccade,lag,turn,follow:float32
  ActingPose* = object
    body*:BodyPose
    mark*:Point[World]
    crown*:Pose

func accent*(base:Expression,amount:float32,controls:varargs[tuple[unit:Muscle,weight:float32]]):Expression =
  ## Layer an authored muscle group over a face or a sampled speech track.
  ## Signed contributions saturate at the anatomical range.
  base.validate()
  if not (amount>=0 and amount<=1):raise newException(ValueError,"Invalid accent envelope")
  result=base
  for (unit,w) in controls:
    if not (w >= -1 and w<=1):raise newException(ValueError,"Invalid weight for " & $unit)
    result[unit]=clamp(result[unit]+amount*w,0'f32,1'f32)

func shiftFocus*(first,last:Point[World],onset:float32,follow=0.62'f32,
                 lag=0.085'f32,turn=0.48'f32,saccade=0.091'f32):FocusChange =
  ## Eye-level shoulder origin, looking along +Z. Follow controls the share
  ## of the gaze angle taken up by the head. Zero gives an eye-only shift.
  for mark in [first,last]:
    if not isFinite(mark.rawVec3) or mark.z<=0.11:
      raise newException(ValueError,"Place gaze targets in front of the eyes")
  if not (follow>=0 and follow<=1 and lag>=0 and turn>0 and saccade>0 and
      isFinite(onset+lag+turn+saccade)):
    raise newException(ValueError,"Invalid gaze timing")
  FocusChange(first:first,last:last,headMark:last,onset:onset,follow:follow,lag:lag,turn:turn,saccade:saccade)

func pursue*(change:FocusChange,headMark:Point[World]):FocusChange =
  ## Keep the eyes on the current target while steering the head toward
  ## an earlier sample. Pass both marks in the same shoulder coordinates.
  if not isFinite(headMark.rawVec3) or headMark.z<=0.11:
    raise newException(ValueError,"Place the head target in front of the eyes")
  result=change
  result.headMark=headMark

func sightBlend(a,b:Point[World],w:float32):Point[World] =
  if w==0:return a
  if w==1:return b
  let depth=a.z+(b.z-a.z)*w
  Point[World](a.rawVec3*((1-w)*depth/a.z)+b.rawVec3*(w*depth/b.z))

func divert*(change:FocusChange,target:Point[World],eyes,head:float32):FocusChange =
  ## Divert a pursuit to another moving target, using separate [0,1]
  ## weights for the eyes and head. Both destinations are in the same
  ## shoulder frame. Retain the original acquisition time and head lag.
  if not (eyes in 0'f32..1'f32 and head in 0'f32..1'f32 and
          isFinite(target.rawVec3) and target.z>0.11 and
          change.last.z>0.11 and change.headMark.z>0.11):
    raise newException(ValueError,"Expected forward targets and eye/head weights in [0,1]")
  result=change
  result.last=sightBlend(change.last,target,eyes)
  result.headMark=sightBlend(change.headMark,target,head)

func directLook*(change:FocusChange,role:Performer,t:Tick,face:Expression,
                 response=Reaction(),pitchOffset=0'f32,bank=0'f32,lean=0'f32,yawOffset=0'f32,
                 pitchShare=1'f32):ActingPose =
  ## Pitch and roll offsets in radians, forward lean in metres. Scale just
  ## the vertical part of gaze following, preserving turns and acting offsets.
  if not (pitchShare>=0 and pitchShare<=1):
    raise newException(ValueError,"Expected head pitch share between zero and one")
  let a = float32(int64(t))/48000-change.onset
  let eyes = (role.eyes[0]+role.eyes[1])*0.5
  let eyeBeat = ease(0,change.saccade,a)
  let headBeat = ease(change.lag,change.lag+change.turn,a)
  let l = change.first.rawVec3
  let r = change.last.rawVec3
  result.mark = Point[World](l+(r-l)*eyeBeat)
  let center = vec3(0,0,eyes[2])
  let start = lineTo(center,l)
  let stop = lineTo(center,change.headMark.rawVec3)
  let gain = change.follow*Turn/360
  let az = yawOffset+gain*(start.yaw+(stop.yaw-start.yaw)*headBeat)
  let tilt = pitchOffset-gain*pitchShare*(start.pitch+(stop.pitch-start.pitch)*headBeat)
  result.crown = moveBy(0,-eyes[1],0)
  let pivot = moveBy(0,0,lean)*yaw(radians(az))*pitch(radians(tilt))*roll(radians(bank))
  result.body = response.directBody(face,pivot*result.crown,eyes)
  result.body.collar = moveBy(0,0,lean*0.57)*result.body.collar

func glance*(pose:ActingPose,t:Tick,target:Point[World],onset,hold:float32,
             travel=0.083'f32):ActingPose =
  ## Briefly acquire a second world mark and return to the moving primary
  ## mark. Interpolate sightlines at equal depth so near/far changes don't
  ## put most of the rotation into a single frame. Times in seconds.
  let a = pose.mark.rawVec3
  let b = target.rawVec3
  if not (isFinite(a) and isFinite(b) and min(a[2],b[2])>0.11 and
          isFinite(onset+2*travel+hold) and hold>=0 and travel>0):
    raise newException(ValueError,"Expected two forward marks and a finite glance")
  result = pose
  let elapsed = float32(int64(t))/48000-onset
  let w = beat(0,travel,travel+hold,2*travel+hold,elapsed)
  result.mark=sightBlend(pose.mark,target,w)

func mouthCorners*(pose:ActingPose,left,right:float32):ActingPose =
  ## Independent signed pulls, in [-1,1]. Positive lifts the corner.
  if not (left >= -1 and left<=1 and right >= -1 and right<=1):
    raise newException(ValueError,"Mouth corner drive outside [-1,1]")
  result=pose
  result.body.cornerPull=[right,left]

type ActingTrack* = proc(t:Tick):ActingPose {.closure,noSideEffect.}

func followThrough*(track:ActingTrack,role:Performer,t:Tick,
                    softness=0.75'f32):ActingPose =
  ## Short causal response, always evaluated from the authored track.
  ## Sampling on the performance clock keeps it independent of output FPS.
  if not (softness>=0 and softness<=1) or int64(t)<low(int64)+5760:
    raise newException(ValueError,"Invalid soft-tissue response")
  result=track(t)
  if softness==0:return
  # Only movement that reaches the face should excite a delayed cheek
  # response. Keep the original controls available for further direction.
  func resolved(body:BodyPose):BodyPose =
    result=body
    result.face=body.face.resolveExpression
  let now = result.body.resolved
  let prev = track(Tick(int64(t)-1920)).body.resolved
  let older = track(Tick(int64(t)-3840)).body.resolved
  let oldest = track(Tick(int64(t)-5760)).body.resolved
  let inv = inverse(now.head)
  if inv.issues.len>0:raise newException(ValueError,"Invalid head pose")
  for side in 0..1:
    # A cheek catches up with its mouth corner and lower lid over 120 ms.
    let lid = if side==0:closeR else:closeL
    let squint = if side==0:narrowR else:narrowL
    func load(body:BodyPose):float32 =
      0.61*body.cornerPull[side]+0.35*body.face[corners]+0.58*body.face[squint]+
        0.20*body.face[lid]+0.27*body.response.brace
    result.body.cheekLag[side] = softness*(0.45*(load(prev)-load(now))+
      0.26*(load(older)-load(now))+0.09*(load(oldest)-load(now)))
    # Second differences at two material points include rotational inertia.
    # Constant-velocity translation has no effect. Bound travel to 1.2 mm.
    let eye = role.eyes[side]
    let anchor = localPoint(eye[0]*1.29,eye[1]-0.043,eye[2]+0.005)
    template at(body:BodyPose):Vec3 = apply(body.head,anchor).rawVec3
    let dv = at(now)-at(prev)
    let earlier = at(prev)-at(older)
    let oldestStep = at(older)-at(oldest)
    let recoil = (earlier-dv)*0.42+(oldestStep-earlier)*0.19
    let local = apply(inv.value,Direction[Local](recoil)).rawVec3
    result.body.recoil[side]=local*(softness*min(1'f32,0.0012'f32/max(1e-8'f32,length(local))))

type
  SightCue*[T:enum] = tuple[at:float32,target:T]
  SightTrack*[T:enum] = object
    first:T
    changes:seq[SightCue[T]]
    turn,lag,travel:float32

func sightTrack*[T:enum](first:T,changes:openArray[SightCue[T]],
                         turn=0.45'f32,lag=0.08'f32,travel=0.085'f32):SightTrack[T] =
  ## A const declaration checks timing before rendering. Cues name actors
  ## or props, whose world positions can change on every sample.
  if not (turn>0 and lag>=0 and travel>0 and isFinite(turn+lag+travel)):
    raise newException(ValueError,"Invalid attention timing")
  result=SightTrack[T](first:first,turn:turn,lag:lag,travel:travel)
  for i,cue in changes:
    if not isFinite(cue.at) or (i>0 and cue.at-changes[i-1].at<max(turn+lag,travel)):
      raise newException(ValueError,"Allow each gaze shift to finish before the next cue")
    result.changes.add cue

func sightAt*[T:enum](lane:SightTrack[T],site:Mount,marks:array[T,Point[World]],
                      t:Tick,follow=0.72'f32):FocusChange =
  ## Reuse directLook's shoulder frame for a rotated or translated performer.
  ## Resolve only active targets. An earlier partner may now be behind us.
  let sec=float32(int64(t))/48000
  var current=lane.first
  for cue in lane.changes:
    if cue.at>sec:break
    if sec<cue.at+max(lane.turn+lane.lag,lane.travel):
      return shiftFocus(Point[World](site.localize(marks[current]).rawVec3),
        Point[World](site.localize(marks[cue.target]).rawVec3),
        cue.at,follow,lane.lag,lane.turn,lane.travel)
    current=cue.target
  let hold=Point[World](site.localize(marks[current]).rawVec3)
  shiftFocus(hold,hold,0,follow)

func eyeMark*(site:Mount,actor:Performer,pose:ActingPose):Point[World] =
  ## Use the actual posed midpoint to resolve mutual looks without a
  ## feedback loop. Resolve the bodies first and the eye targets second.
  let centre=(actor.eyes[0]+actor.eyes[1])*0.5
  site.worldPoint(apply(pose.body.head,Point[Local](centre)))

func stageTarget*(site:Mount,change:FocusChange,t:Tick):Point[World] =
  let w=ease(0,change.saccade,float32(int64(t))/48000-change.onset)
  site.worldPoint(Point[Local](change.first.rawVec3*(1-w)+change.last.rawVec3*w))

func ensembleTargets*[Seat,Mark:enum](sites:array[Seat,Mount], roles:array[Seat,Performer],
    poses:array[Seat,ActingPose], lanes:array[Seat,SightTrack[Mark]],
    actors:array[Seat,Mark], marks:array[Mark,Point[World]], t:Tick):array[Seat,Point[World]] =
  ## Second pass after directLook. Freeze all posed eye positions before
  ## resolving any look, including mutual looks and three-way cycles.
  ## Actor slots override rehearsal marks. Prop slots stay in world space.
  var posed=marks
  var bound:array[Mark,bool]
  for seat in Seat:
    let dest=actors[seat]
    if bound[dest] or roles[seat].isNil:
      raise newException(ValueError,"Each performer needs a distinct eye mark and a role")
    bound[dest]=true
    posed[dest]=sites[seat].eyeMark(roles[seat],poses[seat])
  for seat in Seat:
    let site=sites[seat]
    result[seat]=site.stageTarget(lanes[seat].sightAt(site,posed,t),t)

func limitGaze*(site:Mount,role:Performer,pose:ActingPose,target:Point[World],
                horizontal=degrees(21),vertical=degrees(14)):Point[World] =
  ## Keep the eyes inside an elliptical cone while the head catches up.
  ## Preserve both the exact settled mark inside the cone and viewing distance.
  if not (horizontal.toFloat32>0 and horizontal.toFloat32<90 and
          vertical.toFloat32>0 and vertical.toFloat32<90):
    raise newException(ValueError,"Expected ocular half angles between zero and ninety degrees")
  let head=site.child("eyeFrame",pose.body.head)
  let centre=(role.eyes[0]+role.eyes[1])*0.5
  let d=head.localize(target).rawVec3-centre
  if not isFinite(d) or d[2]<=0:
    raise newException(ValueError,"Eye mark must be forward of the posed head")
  let x=d[0]/tan(horizontal.toFloat32*Turn/360)
  let y=d[1]/tan(vertical.toFloat32*Turn/360)
  let z=sqrt(x*x+y*y)
  if z<=d[2]:return target
  head.worldPoint(Point[Local](centre+unit(vec3(d[0],d[1],z))*length(d)))
