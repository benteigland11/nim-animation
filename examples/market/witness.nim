## Corin sees the scarf lift, tries to catch the hem and follows it out.
import std/math
import sculpt/[subtext,tailoring,snatch,dynamics]
import ../outskirts/principals
import ./launch

const
  eyeLevel* = vec3(0.146,1.523,-1.02)
  witnessBuild* = TorsoBuild.longWaisted
  duration* = 96000
  stride=400

type
  Marks* = seq[Vec3]
  ActingNote* = proc(focus:FocusChange,role:Performer,t:Tick,response:Reaction,
                     lean:float32):ActingPose {.closure,noSideEffect.}
  Witness* = object
    note:ActingNote
    posture:StanceTrack
    offset*:proc(t:Tick):Vec3 {.noSideEffect.}
    target*:HandTrack
    gesture*:Snatch
    cues*:Marks
    drape*:DrapeRig
    actor*:CastFace
    alert*:bool

func secondsAt*(t:Tick):float32=int64(t).float32/48000
func reach*(s:float32):float32=beat(0.501,0.972,1.089,1.83,s)

proc observe*(scarf:Drape,centre=false):Marks =
  ## Record the centre line in the actor's eye-level frame at 120 Hz.
  for k in countup(0,duration,stride):
    let f=scarf.sim.sample(Tick(start+k))
    if centre:
      result.add scarf.sheet.pointAt(f,0.5,0.5).rawVec3-eyeLevel
      continue
    var target=vec3(0,0,0)
    for j in 0..8:
      target=target+scarf.sheet.pointAt(f,0.32+j.float32*0.045,0.5).rawVec3*(1'f32/9)
    result.add target-eyeLevel

func aim*(cues:Marks,t:Tick):Vec3 =
  let a=clamp(int64(t),0'i64,duration.int64)
  let i=int(a div stride)
  let b=cues[i]
  b+(cues[min(i+1,cues.high)]-b)*((a mod stride).float32/stride.float32)

func stance*(t:Tick):Stance =
  let s=t.secondsAt
  let lift=s.reach
  let turn=ease(1.15,1.97,s)
  Stance(turn: -0.114-0.036*lift+0.466*turn,bank:0.014+0.028*lift-0.044*turn,
    incline:0.027+0.044*lift-0.038*turn,
    arms:[ArmPose(swing:0.08+0.22*lift,bend:0.15,outward:0.044),
          ArmPose(swing:0.15-0.09*turn,bend:0.24+0.083*lift,outward:0.04)])

func look*(cues:Marks,role:Performer,t:Tick,alert:bool,note:ActingNote,posture:StanceTrack):ActingPose =
  let s=t.secondsAt
  let read=worldPoint(-0.172,-0.24,0.59)
  let signal=cues.aim(Tick(int64(t)-1350))
  let pick=shiftFocus(read,Point[World](signal),0.386,follow=0.768,
    lag=0.073,turn=0.364,saccade=0.089).pursue(Point[World](cues.aim(Tick(int64(t)-4230))))
  let intake=beat(0.414,0.81,1.146,1.706,s)
  let flinch=beat(0.516,0.794,0.874,1.232,s)
  let shift=ease(1.22,1.84,s)
  let spent=ease(1.566,1.96,s)
  let response=Reaction(startle:0.68*flinch,brace:0.24*s.reach,breath:0.79*intake,release:0.36*spent)
  let lean=0.027*s.reach-0.004*shift
  if note!=nil:
    result=note(pick,role,t,response,lean)
  else:
    let blink=beat(1.144,1.204,1.232,1.325,s)
    var face=expression(blink=blink,press=0.16*(1-intake),jaw=0.101*intake+0.02*spent,smile=0.247*spent,inhale=0.45*intake)
    face=face.accent(flinch,(wideL,0.31'f32),(wideR,0.254'f32),(outerL,0.64'f32),(outerR,0.51'f32))
    face=face.accent(shift,(narrowR,0.206'f32),(narrowL,0.25'f32),(innerR,0.32'f32))
    let strain=if alert:beat(0.658,0.921,1.012,1.218,s) else:0'f32
    let duck=if alert:beat(1.041,1.219,1.251,1.534,s) else:0'f32
    let recover=if alert:beat(1.173,1.338,1.381,1.674,s) else:0'f32
    let relief=if alert:ease(1.401,1.805,s) else:0'f32
    if alert:
      face=face.accent(strain,(innerL,0.72'f32),(innerR,0.44'f32),(wideR,0.28'f32),
        (wideL,0.16'f32),(partLips,0.095'f32),(roundLips,0.13'f32))
      face=face.accent(duck,(downL,0.61'f32),(downR,0.43'f32),(partLips,-0.16'f32),
        (seal,0.23'f32),(closeR,0.19'f32))
      face=face.accent(relief,(corners,0.25'f32),(narrowL,0.18'f32),(outerR,0.37'f32))
    result=pick.directLook(role,t,face,response,bank= -0.039+0.078*shift-0.068*strain+0.069*relief,
      pitchOffset=0.056*(1-intake)-0.055*shift+0.039*duck-0.028*strain-0.092*recover,
      yawOffset= -0.052*s.reach+0.088*relief,
      lean=lean)
    result=result.mouthCorners(0.42*spent-0.13*flinch-0.35*strain+0.22*relief,0.154*spent+0.14*relief)
  let q=posture(t).shift
  let travel=moveBy(q[0],q[1],q[2])
  result.body.collar=travel*result.body.collar
  result.body.head=travel*result.body.head

func acting*(w:Witness,t:Tick):ActingPose =
  let role=w.actor.role
  let cues=w.cues
  let alert=w.alert
  let note=w.note
  let posture=w.posture
  func gestures(at:Tick):ActingPose=cues.look(role,at,alert,note,posture)
  result=followThrough(gestures,role,t,0.61)
  result.mark=Point[World](result.mark.rawVec3+eyeLevel)

func attempt*(t:Tick):tuple[hand:Pose,pole:Point[Local]] =
  let s=t.secondsAt
  let lift=s.reach
  let sweep=beat(0.84,1.23,1.41,1.9,s)
  let turn=stance(t).turn
  let local=moveBy(0,0,-0.025)*yaw(radians(turn))*moveBy(0,0,0.025)
  let x= -0.187-0.058*lift+0.136*sweep
  let y= -0.533+0.446*lift
  let z=0.206+0.195*lift
  result.hand=local*moveBy(x,y,z)*yaw(radians(0.12+0.348*sweep))*
    pitch(radians(1.72-1.026*lift))*roll(radians(-0.32-0.055*sweep))*yaw(radians(1.58+0.726*lift-0.26*sweep))*stretch(-1,1,1)
  result.pole=apply(local,localPoint(-0.436,-0.623,0.13))

const missedHem* = snatchCue(0.487,0.891,0.919,1.216,1.295,1.824)

func catchAttempt*(t:Tick):tuple[hand:Pose,pole:Point[Local]] =
  result=attempt(t)
  let s=t.secondsAt
  let turn=beat(0.632,0.961,1.024,1.324,s)
  let fall=beat(1.054,1.358,1.404,1.864,s)
  result.hand=result.hand*moveBy(0,-0.017,0)*yaw(radians(-0.49*turn+0.24*fall))*
    roll(radians(0.082*turn-0.135*fall))*moveBy(0,0.017,0)

const edgeCue* = snatchCue(0.535,0.765,0.778,0.964,1.051,1.824).pinchEdge

func chaseHem*(t:Tick):Vec3 =
  # The hem crosses the frame toward her left. Continue past the miss,
  # then unwind before she inspects her palm.
  let s=t.secondsAt
  let across=beat(0.74,0.902,0.92,1.136,s)
  let up=beat(0.74,0.842,0.851,1.013,s)
  vec3(0.096*across,0.048*up-0.017*across,0.021*up-0.033*across)

func intercept*(t:Tick):tuple[hand:Pose,pole:Point[Local]] =
  result=catchAttempt(t)
  let s=t.secondsAt
  let blade=beat(0.661,0.821,0.865,1.105,s)
  let follow=beat(0.757,0.961,0.983,1.155,s)
  let lift=beat(0.68,0.782,0.816,0.987,s)
  result.hand=translation[Local,Local](chaseHem(t))*result.hand*moveBy(0,-0.017,0)*yaw(radians(0.33*blade-0.13*follow))*
    roll(radians(-0.06*follow))*pitch(radians(0.13*lift+0.115*follow))*moveBy(0,0.017,0)
  result.pole=localPoint(result.pole.x-0.057*blade,result.pole.y+0.094*follow,result.pole.z)

proc fingers*(t:Tick,alert=false,gesture=missedHem):HandModel =
  if alert:return castHand(gesture.sample(t.secondsAt).pose,1)
  let s=t.secondsAt
  let open=beat(0.485,0.913,1.056,1.374,s)
  let close=beat(1.07,1.33,1.47,2.02,s)
  let curl=1-open+0.64*close
  var h=defaultHumanHandPose()
  h.thumbMeta=joint(12*curl-6*open, 14*open, 4)
  h.indexProx=joint(16*curl,-3+9*open,0)
  h.indexMid=joint(19*curl)
  h.middleProx=joint(16*curl)
  h.middleMid=joint(22*curl)
  h.ringProx=joint(18*curl,3-4*open,1)
  h.ringMid=joint(6+20*curl)
  h.pinkyProx=joint(22*curl,7-5*open,0)
  h.pinkyMid=joint(8+21*curl)
  castHand(h,1)

proc castWitness*(marks:Marks,alert=false,note:ActingNote=nil,posture:StanceTrack=stance,
                  target:HandTrack=catchAttempt,gesture=missedHem,
                  offset:proc(t:Tick):Vec3 {.noSideEffect.}=nil):Witness =
  let actor=castList[corinDace]
  let role=actor.role
  func performance(t:Tick):TorsoPose =
    let body=marks.look(role,t,alert,note,posture).body
    TorsoPose(stance:posture(t),collar:body.collar,
      breath:body.response.breath,brace:body.response.brace)
  var poses:seq[TorsoPose]
  for i in countup(0,duration,drapeStep):poses.add performance(Tick(i))
  func track(t:Tick):TorsoPose =
    let i=int64(t) div drapeStep
    if int64(t) mod drapeStep==0 and i in 0..poses.high:poses[i]
    else:performance(t)
  let sleeve=prepareReach(fingers(Tick(0),alert,gesture).flesh,(if alert:target else:attempt),contact=false)
  Witness(actor:actor,offset:offset,target:target,gesture:gesture,alert:alert,cues:marks,note:note,posture:posture,drape:prepareDrape(shawl,witnessBuild,track,sleeve))

let restingHand=fingers(Tick(0))

proc appear*(art:var Sculpture,w:Witness,t:Tick,wide=false) =
  let base=root().child("weaver",moveBy(eyeLevel[0],eyeLevel[1],eyeLevel[2]))
  let note=w.acting(t)
  let body=note.body
  let frame=w.drape.sampleDrape(t)
  art.dressTorso(base,shawl,body.response.breath,body.response.brace,body.collar,
    build=witnessBuild,stance=settleSleeves(w.posture,t,witnessBuild),drape=frame)
  art.addReaction(base,w.actor,body,note.mark,note.crown)
  var hand=t.fingers(w.alert,w.gesture)
  hand.flesh=frame.tuckWrist(hand.flesh)
  art.addHand(base.child("grasp",body.collar*frame.reachedHand),hand,wornSkin(vec3(0.365,0.188,0.132)))
  if wide:
    # The wider angle sees below the coat. Place the relaxed hand at the
    # centre of the actual opposite cuff, including its animated folds.
    var center=vec3(0,0,0)
    var count=0
    for piece in art.pieces:
      if piece.id.string=="/weaver/tailoring/sleeve1":
        for i,uv in piece.mesh.uv:
          if uv[1]==1:
            center=center+piece.mesh.vertices[i].rawVec3
            inc count
    if count==0:raise newException(ValueError,"Missing left sleeve rim")
    center=center*(1'f32/count.float32)
    let arm=w.posture(t).arms[1]
    let handPose=moveBy(center[0],center[1],center[2])*
      pitch(radians(Turn/2-0.24-arm.swing-arm.bend))*roll(radians(0.054+0.91*arm.bend))*
      yaw(radians(-1.18))*moveBy(0,0.017,0)
    art.addHand(base.child("rest",body.collar*handPose),restingHand,wornSkin(vec3(0.365,0.188,0.132)))
    let lower=patch(76,16,proc(u,v:float32):Point[Local]=
      let a=Turn*u
      let r=0.149+0.105*v+0.011*sin(11*a+0.93*v)+0.007*cos(18*a+v*3)
      localPoint(r*sin(a),-0.711-0.708*v,-0.032+(0.394+0.43*v)*r*cos(a)),true)
    art.put(base,"skirt",lower,enamel(vec3(0.039,0.049,0.043),0,0.84,sheen=0.15),body.collar)
