## Seekable camera blocking. World Y is up. Slide right, rise and advance in
## metres. Positive arc moves the camera to the right around the actor.
import std/math
import ./cinema

type
  Support* {.pure.} = enum tripod, shoulder, handheld
  Framing*[A:enum] = object
    active*:bool
    subject*:A
    x*,y*,mm*,stop*,follow*,arc*,rise*,advance*:float32
    support*:Support
  Travel* = object
    slide*,rise*,advance*,arc*,pan*,tilt*:float32
  CameraTrack*[A:enum] = object
    frame*:Framing[A]
    moves:seq[tuple[first,last:float32,by:Travel]]
    racks:seq[tuple[first,last:float32,src,dst:A]]
  ScreenMark* = tuple[x,y,depth:float32]
  FramingIssue* = enum offScreen, lowHeadroom, obstructed, axisCrossed, reversedOrder
  Blocker* = tuple[centre:Point[World],radius:float32]
  CameraSample* = object
    eye*,aim*:Point[World]
    focus*,mm*,stop*,gate*:float32

func framing*[A:enum](subject:A,x=0.5'f32,y=0.38'f32,mm=60'f32,stop=5.6'f32,
    follow=0'f32,arc=0'f32,rise=0'f32,advance=0'f32,support=Support.tripod):Framing[A] =
  ## x,y are the desired eye position in the image, measured from top left.
  ## follow=0 holds the opening mark, 1 follows every change of pose.
  if not (x in 0'f32..1'f32 and y in 0'f32..1'f32 and follow in 0'f32..1'f32 and
      isFinite(arc) and isFinite(rise) and isFinite(advance)):
    raise newException(ValueError,"Check eye position, follow and camera offsets")
  discard lens(mm,18,stop)
  Framing[A](active:true,subject:subject,x:x,y:y,mm:mm,stop:stop,follow:follow,
    arc:arc,rise:rise,advance:advance,support:support)

func travelBy*(slide=0'f32,rise=0'f32,advance=0'f32,arc=0'f32,pan=0'f32,tilt=0'f32):Travel =
  for v in [slide,rise,advance,arc,pan,tilt]:
    if not isFinite(v):raise newException(ValueError,"Nonfinite camera move")
  Travel(slide:slide,rise:rise,advance:advance,arc:arc,pan:pan,tilt:tilt)

func checkRange(first,last:float32) =
  if not (first>=0 and last>first and isFinite(last)):
    raise newException(ValueError,"Expected a forward camera interval in seconds")

func addTravel*(track:var CameraTrack,first,last:float32,by:Travel) =
  checkRange(first,last)
  track.moves.add (first,last,by)

func addRack*[A](track:var CameraTrack[A],first,last:float32,src,dst:A) =
  checkRange(first,last)
  if src==dst or (track.racks.len>0 and
      (first<track.racks[^1].last or src!=track.racks[^1].dst)):
    raise newException(ValueError,"Focus pulls must connect in time and change subject")
  track.racks.add (first,last,src,dst)

func subjects*[A](track:CameraTrack[A]):set[A] =
  if track.frame.active:result.incl track.frame.subject
  for r in track.racks:
    result.incl r.src
    result.incl r.dst

func focusSubjectAt*[A](track:CameraTrack[A],seconds:float32):A =
  ## Use the nearest end of the focus pull for editorial continuity.
  if not track.frame.active:raise newException(ValueError,"No subject for continuity")
  result=track.frame.subject
  for r in track.racks:
    if seconds < (r.first+r.last)*0.5'f32:return r.src
    result=r.dst

func motionAt*(track:CameraTrack,s:float32):Travel =
  for m in track.moves:
    let u=ease(m.first,m.last,s)
    result.slide+=u*m.by.slide
    result.rise+=u*m.by.rise
    result.advance+=u*m.by.advance
    result.arc+=u*m.by.arc
    result.pan+=u*m.by.pan
    result.tilt+=u*m.by.tilt
  # Band-limited shoulder sway, evaluated on the scene clock even on a seek.
  let gain=[0'f32,1,2.5][ord(track.frame.support)]
  result.pan+=gain*(0.072*sin(2.1*s)+0.019*sin(7.4*s))
  result.tilt+=gain*(0.055*sin(2.7*s)+0.014*sin(8.3*s))
  result.rise+=gain*0.002*sin(3.1*s)

func rightOf(axis:Vec3):Vec3 = unit(cross(axis,vec3(0,1,0)))

func cameraAtMark*[A](track:CameraTrack[A],base:Point[World],opening,current:array[A,Point[World]],
    seconds:float32,aspect:float32,push=0'f32,gate=18'f32):CameraSample =
  ## Anchor on the opening pose to avoid recentering on every blink or nod.
  let f=track.frame
  if not f.active or not (aspect>0 and isFinite(aspect) and gate>0 and isFinite(gate) and
      isFinite(seconds) and isFinite(push)):
    raise newException(ValueError,"Expected framing and a valid camera clock and gate")
  let m=track.motionAt(seconds)
  let pivot=opening[f.subject].rawVec3
  let target=pivot+(current[f.subject].rawVec3-pivot)*f.follow
  let offset=base.rawVec3-pivot
  let theta=degToRad(f.arc+m.arc)
  let around=vec3(offset[0]*cos(theta)+offset[2]*sin(theta),offset[1],
                  offset[2]*cos(theta)-offset[0]*sin(theta))
  let toward=unit(around)*(-1'f32)
  let eye=pivot+around+rightOf(toward)*m.slide+vec3(0,f.rise+m.rise,0)+
          toward*(f.advance+m.advance+push)
  let delta=target-eye
  if dot(delta,toward)<=f.mm*0.001'f32:raise newException(ValueError,"Camera crosses subject")
  # Invert the thin-lens projection. Rebuild a level basis at each iteration,
  # using subject depth for composition so a rack retains natural breathing.
  var axis=unit(delta)
  for i in 0..5:
    let side=rightOf(axis)
    let up=cross(side,axis)
    let scale=(dot(delta,axis)-f.mm*0.001'f32)*gate/f.mm
    axis=unit(delta-side*((f.x-0.5)*aspect*scale)-up*((0.5-f.y)*scale))
  let side=rightOf(axis)
  axis=unit(axis+side*tan(degToRad(m.pan))+cross(side,axis)*tan(degToRad(m.tilt)))
  template depth(a:A):float32 = dot(current[a].rawVec3-eye,axis)
  var focus=depth(f.subject)
  for r in track.racks:
    focus=pullFocus(metres(depth(r.src)),metres(depth(r.dst)),ease(r.first,r.last,seconds)).toFloat32
    if seconds<r.last:break
  if not (focus>f.mm*0.001'f32 and isFinite(focus)):
    raise newException(ValueError,"Focus mark behind lens")
  CameraSample(eye:Point[World](eye),aim:Point[World](eye+axis),mm:f.mm,stop:f.stop,gate:gate,focus:focus)

proc applyCamera*(s:var Exposure,c:CameraSample) =
  s.art.camera.eye=c.eye
  s.art.camera.target=c.aim
  s.art.camera.up=worldDirection(0,1,0)
  s.photograph(lens(c.mm,c.gate,c.stop),metres(c.focus),samplePupilOnce=true)

func screenMark*(c:CameraSample,p:Point[World],aspect:float32):ScreenMark =
  let axis=unit(c.aim.rawVec3-c.eye.rawVec3)
  let side=rightOf(axis)
  let delta=p.rawVec3-c.eye.rawVec3
  let d=dot(delta,axis)
  if not (aspect>0 and isFinite(aspect)):raise newException(ValueError,"Invalid aspect")
  if d<=0:return (-1'f32,-1'f32,d)
  let h=d*c.gate/c.mm*(1-c.mm*0.001'f32/c.focus)
  (0.5'f32+dot(side,delta)/(h*aspect),0.5'f32-dot(cross(side,axis),delta)/h,d)

func inspectFrame*(c:CameraSample,eyes,crown:Point[World],aspect:float32,
                   obstacles:openArray[Blocker]=[],margin=0.02'f32):set[FramingIssue] =
  let mark=c.screenMark(eyes,aspect)
  if mark.x<0 or mark.x>1 or mark.y<0 or mark.y>1:result.incl offScreen
  if c.screenMark(crown,aspect).y<margin:result.incl lowHeadroom
  let ray=eyes.rawVec3-c.eye.rawVec3
  if length(ray)>0:
    for b in obstacles:
      if not (b.radius>0 and isFinite(b.radius)):raise newException(ValueError,"Invalid blocker radius")
      let v=b.centre.rawVec3-c.eye.rawVec3
      let t=clamp(dot(v,ray)/dot(ray,ray),0'f32,1'f32)
      if length(v-ray*t)<b.radius:result.incl obstructed

func checkAxis*(before,after:CameraSample,a,b:Point[World]):set[FramingIssue] =
  ## Check the same directed line of action on both sides of a cut.
  func side(c:CameraSample):float32 = cross(b.rawVec3-a.rawVec3,c.eye.rawVec3-a.rawVec3)[1]
  if side(before)*side(after)<0:result.incl axisCrossed
  func order(c:CameraSample):float32 =
    let x=c.screenMark(a,1)
    let y=c.screenMark(b,1)
    if min(x.depth,y.depth)>0:result=x.x-y.x
  if order(before)*order(after)<0:result.incl reversedOrder

func scoutGrid*[A](base:Framing[A],focals,arcs:openArray[float32]):seq[Framing[A]] =
  ## Each cell is a real framing ready for the shot. Sweep orbit by row, lens by column.
  if not base.active or focals.len==0 or arcs.len==0:raise newException(ValueError,"Empty camera survey")
  for arc in arcs:
    for mm in focals:
      result.add framing(base.subject,base.x,base.y,mm,base.stop,base.follow,
                         arc,base.rise,base.advance,base.support)
